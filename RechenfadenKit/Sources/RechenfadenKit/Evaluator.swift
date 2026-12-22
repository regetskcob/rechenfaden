// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Daniel Bocksteger (@regetskcob), https://github.com/regetskcob

import Foundation

public enum CalculationError: Error, Hashable, Sendable {
    case cycle(String), missingSource, emptySource(String), failingSource(String)
    case mismatch(String, String), divisionByZero, negativeRoot, missingNumber, parenthesis, noResult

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

    public init(_ sheet: Sheet) {
        var pass = Pass(sheet: sheet)
        for line in sheet.lines { _ = pass.evaluate(line.id) }
        results = pass.done
        var typed: [UUID: String] = [:]
        for line in sheet.lines {
            guard case .unit(let unit)? = line.atoms.last, line.atoms.count > 1, line.atoms.dropLast().allSatisfy(\.isDigit) else { continue }
            let digits = line.atoms.dropLast().map { if case .digit(let d) = $0 { d } else { "" } }.joined()
            typed[line.id] = NumberText.string(Parser.number(digits), money: unit == "€") + " " + unit
        }
        self.typed = typed
    }

    public func text(_ id: UUID) -> String { typed[id] ?? result(id).text }
    public func result(_ id: UUID) -> Outcome { results[id] ?? .empty }

    /// Evaluates an expression that is not part of the sheet yet.
    public func evaluate(_ atoms: [Atom], in sheet: Sheet) -> Outcome {
        Parser.run(atoms) { Pass.dependency($0, result: results[$0], sheet: sheet) }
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
            let outcome = Parser.run(line.atoms) { Pass.dependency($0, result: known[$0], sheet: sheet) }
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
                let plain = left.plain
                if !plain.dimensions.isEmpty, !right.dimensions.isEmpty, !Self.sameDimensions(plain, right) {
                    throw CalculationError.mismatch(plain.unitText, right.unitText)
                }
                left = Quantity(plain.value + sign * right.value, plain.dimensions.isEmpty ? right.dimensions : plain.dimensions)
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
        case .number, .atom(.reference), .atom(.open), .atom(.root), .atom(.roundUp): true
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
        if take(.roundUp) {
            // Nine decimals first, so 12,000000000001 does not become 13.
            let q = try factor().plain
            return Quantity(((q.value * 1e9).rounded() / 1e9).rounded(.up), q.dimensions)
        }
        if take(.open) { let q = try sum(); _ = take(.close); return q }
        switch current {
        case .number(let value): position += 1; return Quantity(value)
        case .atom(.reference(let id)): position += 1; return try lookup(id).get()
        default: throw CalculationError.missingNumber
        }
    }
}
