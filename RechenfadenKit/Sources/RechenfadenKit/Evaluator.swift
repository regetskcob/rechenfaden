// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Daniel Bocksteger (@regetskcob), https://github.com/regetskcob

import Foundation

public enum CalculationError: Error, Hashable, Sendable {
    case cycle(String), missingSource, emptySource(String), failingSource(String)
    case mismatch(String, String), divisionByZero, negativeRoot, missingNumber, parenthesis, noResult, tooManyValues

    public var message: String {
        switch self {
        case .cycle(let name): "Kreisbezug über \(name)"
        case .missingSource: "Quelle fehlt"
        case .emptySource(let name): "\(name) ist noch leer"
        case .failingSource(let name): "\(name) prüfen"
        case .mismatch(let a, let b): "\(a) und \(b) passen nicht zusammen"
        case .divisionByZero: "Teilen durch null"
        case .negativeRoot: "Wurzel aus negativer Zahl"
        case .missingNumber: "Hier fehlt eine Zahl"
        case .parenthesis: "Klammer prüfen"
        case .noResult: "Kein Ergebnis"
        case .tooManyValues: "Zu viele Werte in der Klammer"
        }
    }
}

public enum Outcome: Hashable, Sendable {
    case value(Quantity), empty, failure(CalculationError)

    public var quantity: Quantity? { if case .value(let q) = self { q } else { nil } }
    public var text: String { quantity?.text ?? "" }
    public var error: String? { if case .failure(let e) = self { e.message } else { nil } }
}

/// Evaluates all lines of a sheet once.
public struct Evaluator: Sendable {
    private let results: [UUID: Outcome]
    /// Plain measures keep the unit they were typed in: 14,5 cm, not 0,145 m.
    private let typed: [UUID: String]
    /// Chosen by the user.
    private let units: [UUID: String]

    public init(_ sheet: Sheet) {
        var pass = Pass(sheet: sheet)
        for line in sheet.lines { _ = pass.evaluate(line.id) }
        results = pass.done
        var typed: [UUID: String] = [:]
        for line in sheet.lines {
            guard let (value, unit) = line.typedMeasure else { continue }
            typed[line.id] = NumberText.string(value, money: NumberText.isMoney(value, unit: unit)) + " " + unit
        }
        self.typed = typed
        units = Dictionary(sheet.lines.compactMap { line in line.unit.map { (line.id, $0) } }) { first, _ in first }
    }

    public func text(_ id: UUID) -> String { converted(result(id).quantity, for: id) ?? typed[id] ?? result(id).text }

    /// Number and unit apart, for columns on paper. Amounts always show their cents, so points and commas stand below each other.
    public func columns(_ id: UUID) -> (number: String, unit: String) {
        let parts = text(id).split(separator: " ", maxSplits: 1).map(String.init)
        guard let number = parts.first else { return ("", "") }
        let unit = parts.count > 1 ? parts[1] : ""
        return (unit.hasPrefix("€") && number.allSatisfy { $0.isNumber || $0 == "." || $0 == "−" } ? number + ",00" : number, unit)
    }

    /// Another value of the same kind, written like the result of this line.
    public func text(_ quantity: Quantity, like id: UUID) -> String { converted(quantity, for: id) ?? quantity.text }

    /// `nil` without a chosen unit, or when the result no longer has that kind of unit.
    private func converted(_ quantity: Quantity?, for id: UUID) -> String? {
        guard let quantity, let unit = units[id], let value = quantity.value(in: unit) else { return nil }
        return NumberText.string(value, maxDecimals: 3) + " " + unit
    }
    public func result(_ id: UUID) -> Outcome { results[id] ?? .empty }

    /// Evaluates an expression that is not part of the sheet yet.
    public func evaluate(_ atoms: [Atom], in sheet: Sheet) -> Outcome {
        Parser.run(atoms) { sheet.imported($0)?.result ?? Pass.dependency($0, result: results[$0], sheet: sheet) }
    }

    private struct Pass {
        let sheet: Sheet
        var done: [UUID: Outcome] = [:]
        var active = Set<UUID>()

        mutating func evaluate(_ id: UUID) -> Outcome {
            if let known = done[id] { return known }
            if active.contains(id) { return .failure(.cycle(sheet.name(of: id))) }
            guard let line = sheet.line(id) else { return .failure(.missingSource) }
            active.insert(id)
            var sources: [UUID: Outcome] = [:]
            for source in line.references { sources[source] = evaluate(source) }
            let sheet = sheet, known = sources
            var outcome = Parser.run(line.atoms) { sheet.imported($0)?.result ?? Pass.dependency($0, result: known[$0], sheet: sheet) }
            // Others round this result in the unit it is shown in, not in one that only stands in its formula.
            if case .value(var quantity) = outcome {
                quantity.unit = line.unit.flatMap { quantity.value(in: $0) == nil ? nil : $0 } ?? line.typedMeasure?.unit
                outcome = .value(quantity)
            }
            active.remove(id)
            done[id] = outcome
            return outcome
        }

        static func dependency(_ id: UUID, result: Outcome?, sheet: Sheet) -> Result<Quantity, CalculationError> {
            switch result {
            case .value(let quantity): .success(quantity)
            case .empty: .failure(.emptySource(sheet.name(of: id)))
            case .failure(.cycle(let name)): .failure(.cycle(name))
            case .failure(.missingSource), nil: .failure(.missingSource)
            case .failure: .failure(.failingSource(sheet.name(of: id)))
            }
        }
    }
}

/// Recursive descent over the atoms of one line.
struct Parser {
    typealias Lookup = (UUID) -> Result<Quantity, CalculationError>
    private enum Token: Equatable { case number(Double), atom(Atom) }

    private var tokens: [Token] = []
    private var position = 0
    private let lookup: Lookup

    /// An unfinished tail such as "24 ×" is ignored so the result stays live while typing.
    static func run(_ atoms: [Atom], lookup: @escaping Lookup) -> Outcome {
        var atoms = atoms
        while let last = atoms.last, last.expectsOperand { atoms.removeLast() }
        if atoms.isEmpty { return .empty }
        var parser = Parser(atoms, lookup: lookup)
        do {
            let result = try parser.sum()
            if parser.position < parser.tokens.count { throw CalculationError.parenthesis }
            return result.value.isFinite ? .value(result) : .failure(.noResult)
        } catch let error as CalculationError {
            return .failure(error)
        } catch {
            return .failure(.noResult)
        }
    }

    private init(_ atoms: [Atom], lookup: @escaping Lookup) {
        self.lookup = lookup
        var digits = ""
        for atom in atoms {
            if case .digit(let d) = atom { digits += d; continue }
            if !digits.isEmpty { tokens.append(.number(Self.number(digits))); digits = "" }
            tokens.append(.atom(atom))
        }
        if !digits.isEmpty { tokens.append(.number(Self.number(digits))) }
    }

    static func number(_ digits: String) -> Double { Double(digits.replacingOccurrences(of: ",", with: ".")) ?? 0 }

    private var current: Token? { position < tokens.count ? tokens[position] : nil }

    private mutating func take(_ atom: Atom) -> Bool {
        guard current == .atom(atom) else { return false }
        position += 1
        return true
    }

    private mutating func sum() throws -> Quantity {
        var left = try product()
        while true {
            let sign: Double
            if take(.operation(.add)) { sign = 1 } else if take(.operation(.subtract)) { sign = -1 } else { return left }
            let right = try product()
            switch (left.isPercent, right.isPercent) {
            case (true, true): left.value += sign * right.value
            case (false, true): left.value *= 1 + sign * right.value / 100
            default:
                let plain = left.plain, right = try right.aligned(to: plain)
                left = Quantity(plain.value + sign * right.value, plain.dimensions.isEmpty ? right.dimensions : plain.dimensions, unit: plain.unit ?? right.unit)
            }
        }
    }

    static func sameDimensions(_ a: Quantity, _ b: Quantity) -> Bool {
        Set(a.dimensions.keys).union(b.dimensions.keys).allSatisfy { abs((a.dimensions[$0] ?? 0) - (b.dimensions[$0] ?? 0)) < 1e-9 }
    }

    private mutating func product() throws -> Quantity {
        var left = try factor()
        while true {
            if take(.operation(.multiply)) { left = try left.combined(with: factor(), sign: 1) }
            else if take(.operation(.divide)) { left = try left.combined(with: factor(), sign: -1) }
            else if startsOperand { left = try left.combined(with: factor(), sign: 1) }
            else { return left }
        }
    }

    private var startsOperand: Bool {
        switch current {
        case .number, .atom(.reference), .atom(.external), .atom(.open), .atom(.root): true
        case .atom(let atom): atom.isFunction
        default: false
        }
    }

    private mutating func factor() throws -> Quantity {
        var result = try primary()
        while true {
            if case .atom(.unit(let unit)) = current { position += 1; result = try result.combined(with: Units.quantity(unit), sign: 1) }
            else if take(.percent) { result = Quantity(result.value, isPercent: true) }
            else if take(.squared) { result = try result.combined(with: result, sign: 1) }
            else { return result }
        }
    }

    private mutating func primary() throws -> Quantity {
        if take(.operation(.subtract)) { var q = try factor(); q.value = -q.value; return q }
        if take(.root) {
            let q = try factor().plain
            if q.value < 0 { throw CalculationError.negativeRoot }
            return Quantity(q.value.squareRoot(), q.dimensions.mapValues { $0 / 2 })
        }
        if case .atom(let atom) = current, atom.isFunction {
            position += 1
            guard take(.open) else { return try Self.apply(atom, to: [factor()]) }
            var values = [try sum()]
            // The next value may still be missing.
            while take(.separator), current != nil, current != .atom(.close) { values.append(try sum()) }
            _ = take(.close)
            return try Self.apply(atom, to: values)
        }
        if take(.open) { let q = try sum(); _ = take(.close); return q }
        switch current {
        case .number(let value): position += 1; return Quantity(value)
        case .atom(.reference(let id)), .atom(.external(let id)): position += 1; return try lookup(id).get()
        default: throw CalculationError.missingNumber
        }
    }

    private static func apply(_ function: Atom, to values: [Quantity]) throws -> Quantity {
        // The larger one of 5 % and 3 % is still a percentage.
        let staysPercent = function == .minimum || function == .maximum ? values.allSatisfy(\.isPercent) : values[0].isPercent
        let values = staysPercent ? values : values.map(\.plain)
        if function == .minimum || function == .maximum {
            var best = values[0]
            for value in values.dropFirst() {
                let value = try value.aligned(to: best), dimensions = best.dimensions.isEmpty ? value.dimensions : best.dimensions
                best = Quantity(function == .minimum ? min(best.value, value.value) : max(best.value, value.value), dimensions, isPercent: staysPercent, unit: best.unit ?? value.unit)
            }
            return best
        }
        guard values.count < 3 else { throw CalculationError.tooManyValues }
        // The second value is the number of decimals.
        var scale = 1.0
        if values.count == 2 {
            guard values[1].dimensions.isEmpty else { throw CalculationError.mismatch("Nachkommastellen", values[1].unitText) }
            scale = pow(10, min(max(values[1].plain.value.rounded(), -9), 9))
        }
        let rule: FloatingPointRoundingRule = function == .roundUp ? .up : function == .roundDown ? .down : .toNearestOrAwayFromZero
        // Nine decimals first, so 12,000000000001 does not become 13.
        let step = values[0].roundingStep, scaled = values[0].value / step * scale, clean = (scaled * 1e9).rounded() / 1e9
        return Quantity(clean.rounded(rule) / scale * step, values[0].dimensions, isPercent: staysPercent, unit: values[0].unit)
    }
}
