// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Daniel Bocksteger (@regetskcob), https://github.com/regetskcob

import Foundation

public enum Operation: String, Codable, Sendable, CaseIterable {
    case add = "+", subtract = "−", multiply = "×", divide = "÷"
}

/// The smallest editable piece of an expression. Digits stay single so the cursor can sit between them.
public enum Atom: Codable, Hashable, Sendable {
    case digit(String)
    case operation(Operation)
    case reference(UUID)
    case unit(String)
    case percent, squared, root, roundUp, open, close
    case roundDown, round, minimum, maximum
    /// Between the values of a function: max(Bedarf; 3).
    case separator
    /// A value from another sheet, by the identity of its `Import`.
    case external(UUID)

    public var isDigit: Bool { if case .digit = self { true } else { false } }
    public var isUnit: Bool { if case .unit = self { true } else { false } }
    public var isOperation: Bool { if case .operation = self { true } else { false } }
    public var imported: UUID? { if case .external(let id) = self { id } else { nil } }
    public var referenced: UUID? { if case .reference(let id) = self { id } else { nil } }

    /// An operand has to follow this atom.
    public var expectsOperand: Bool { isOperation || self == .open || self == .root || self == .separator || isFunction }
    public var isFunction: Bool { functionName != nil }

    /// Functions stand in front of a bracket.
    public var functionName: String? {
        switch self {
        case .roundUp: "aufrunden"
        case .roundDown: "abrunden"
        case .round: "runden"
        case .minimum: "min"
        case .maximum: "max"
        default: nil
        }
    }

    public static func digits(_ text: String) -> [Atom] { text.map { .digit(String($0)) } }

    /// Digits for a value, without grouping, at most six decimals.
    public static func digits(for value: Double) -> [Atom] {
        guard value.isFinite else { return digits("0") }
        let text = abs(value).formatted(.number.grouping(.never).precision(.fractionLength(0...6)).locale(NumberText.locale))
        return digits(text)
    }
}

public struct CardPosition: Codable, Hashable, Sendable {
    /// Horizontal distance of the card's centre from the middle of the canvas.
    public var x: Double
    /// Top edge.
    public var y: Double
    public init(x: Double, y: Double) { self.x = x; self.y = y }
}

public struct Line: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID
    public var name: String
    public var atoms: [Atom]
    /// Set once the user has moved cards by hand; nil means automatic layout.
    public var position: CardPosition?

    /// Only for headings: the group below shows nothing but its results.
    public var isCollapsed: Bool
    /// The first line typed below a collapsed group. It and what follows stay out of that group.
    public var endsGroup = false
    /// See `SourceTint`. Kept in the file, so a line does not change its color when others come and go.
    public var tint: Int?
    /// The unit the user wants to see the result in. Calculating goes on in base units.
    public var unit: String?

    public init(id: UUID = UUID(), name: String = "", atoms: [Atom] = [], position: CardPosition? = nil, isCollapsed: Bool = false) {
        self.id = id; self.name = name; self.atoms = atoms; self.position = position; self.isCollapsed = isCollapsed
    }

    /// Fields added later are optional in the file, so older sheets stay readable.
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        atoms = try c.decode([Atom].self, forKey: .atoms)
        position = try c.decodeIfPresent(CardPosition.self, forKey: .position)
        isCollapsed = try c.decodeIfPresent(Bool.self, forKey: .isCollapsed) ?? false
        endsGroup = try c.decodeIfPresent(Bool.self, forKey: .endsGroup) ?? false
        tint = try c.decodeIfPresent(Int.self, forKey: .tint).map { max(0, $0) }
        unit = try c.decodeIfPresent(String.self, forKey: .unit)
    }

    /// A name without a calculation structures the sheet, like "Einkaufszettel".
    public var isHeading: Bool { !name.isEmpty && atoms.isEmpty }
    public var isBlank: Bool { name.isEmpty && atoms.isEmpty }
    public var imports: [UUID] { atoms.compactMap(\.imported) }
    public var references: [UUID] {
        var seen = Set<UUID>()
        return atoms.compactMap(\.referenced).filter { seen.insert($0).inserted }
    }
}

public struct Sheet: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID
    public var title: String
    public var lines: [Line]
    public var modified: Date
    /// The line that stays in view below all others, usually the total. May name a line that is gone.
    public var pinned: UUID?
    /// A sheet to start new ones from.
    public var isTemplate = false
    /// Values from other sheets.
    public var imports: [Import] = []

    public init(id: UUID = UUID(), title: String, lines: [Line] = [Line()], modified: Date = .now, pinned: UUID? = nil) {
        self.id = id; self.title = title; self.lines = lines; self.modified = modified; self.pinned = pinned
    }

    /// See `Line.init(from:)`.
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        title = try c.decode(String.self, forKey: .title)
        lines = try c.decode([Line].self, forKey: .lines)
        modified = try c.decodeIfPresent(Date.self, forKey: .modified) ?? .now
        pinned = try c.decodeIfPresent(UUID.self, forKey: .pinned)
        isTemplate = try c.decodeIfPresent(Bool.self, forKey: .isTemplate) ?? false
        imports = try c.decodeIfPresent([Import].self, forKey: .imports) ?? []
    }

    public func imported(_ id: UUID) -> Import? { imports.first { $0.id == id } }

    /// The same calculation as a sheet of its own. Every line gets a new identity, and references follow.
    public func copy(title: String, isTemplate: Bool = false) -> Sheet {
        let ids = Dictionary(lines.map { ($0.id, UUID()) }) { first, _ in first }
        var copy = self
        copy.id = UUID(); copy.title = title; copy.isTemplate = isTemplate; copy.modified = .now
        copy.pinned = pinned.flatMap { ids[$0] }
        for row in copy.lines.indices {
            copy.lines[row].id = ids[lines[row].id] ?? UUID()
            copy.lines[row].atoms = lines[row].atoms.map { atom in atom.referenced.flatMap { ids[$0] }.map(Atom.reference) ?? atom }
        }
        return copy
    }

    public func line(_ id: UUID) -> Line? { lines.first { $0.id == id } }
    public func index(of id: UUID) -> Int? { lines.firstIndex { $0.id == id } }

    public func name(of id: UUID) -> String {
        guard let index = index(of: id) else { return "Unbekannt" }
        return lines[index].name.isEmpty ? "Zeile \(index + 1)" : lines[index].name
    }

    // MARK: Groups

    /// The nearest heading above a line.
    public func heading(of id: UUID) -> Line? {
        guard let index = index(of: id), !lines[index].isHeading else { return nil }
        return lines[..<index].last { $0.isHeading && group(of: $0.id).contains { $0.id == id } }
    }

    /// The lines from a heading to the next one. Blank lines stay outside, so there is always one to type in.
    public func group(of heading: UUID) -> [Line] {
        guard let index = index(of: heading), lines[index].isHeading else { return [] }
        return lines[(index + 1)...].prefix { !$0.isHeading && !$0.endsGroup }.filter { !$0.isBlank }
    }

    /// What a group comes to: the lines no other line of the group builds on.
    /// A typed number that only serves lines elsewhere is no result, unless there is nothing else.
    public func outcomes(of heading: UUID) -> [Line] {
        let group = group(of: heading), used = Set(group.flatMap(\.references)), usedAnywhere = Set(lines.flatMap(\.references))
        let ends = group.filter { !used.contains($0.id) }
        let results = ends.filter { !$0.isConstant || !usedAnywhere.contains($0.id) }
        return results.isEmpty ? ends : results
    }

    /// The lines of a group that only lead to its results. Empty when there is nothing to split off.
    public func helpers(of heading: UUID) -> [Line] {
        guard line(heading)?.name != Self.helpersName else { return [] }
        let results = Set(outcomes(of: heading).map(\.id))
        return group(of: heading).filter { !results.contains($0.id) }
    }

    static let helpersName = "Hilfsrechnungen"

    /// Lines inside collapsed groups.
    public var hidden: Set<UUID> {
        Set(lines.filter { $0.isHeading && $0.isCollapsed }.flatMap { group(of: $0.id).map(\.id) })
    }

    public var visibleLines: [Line] {
        let hidden = hidden
        return lines.filter { !hidden.contains($0.id) }
    }

    // MARK: Pinned total

    public var pinnedLine: Line? { pinned.flatMap(line) }

    /// The last line with a calculation. Blank lines below it do not count.
    public var lastLine: Line? { lines.last { !$0.atoms.isEmpty } }

    /// What scrolls above the pinned line.
    public var scrollingLines: [Line] { visibleLines.filter { $0.id != pinned } }

    /// The nearest lines out of `shown` that `id` depends on, looking through the ones in between.
    public func sources(of id: UUID, among shown: Set<UUID>) -> [UUID] {
        var found: [UUID] = [], seen: Set<UUID> = [id], queue = line(id)?.references ?? []
        while !queue.isEmpty {
            let next = queue.removeFirst()
            guard seen.insert(next).inserted else { continue }
            if shown.contains(next) { found.append(next) } else { queue += line(next)?.references ?? [] }
        }
        return found
    }

    /// For a card whose calculation uses lines that are not shown: the shown lines it comes from, in sheet order.
    /// `nil` when everything the calculation names is in view.
    public func origins(of id: UUID, among shown: Set<UUID>) -> [Line]? {
        guard let line = line(id), line.references.contains(where: { !shown.contains($0) }) else { return nil }
        let sources = Set(sources(of: id, among: shown))
        return lines.filter { sources.contains($0.id) }
    }

    // MARK: Dependencies

    /// Everything that changes when `id` changes.
    public func dependents(of id: UUID) -> Set<UUID> {
        var found = Set<UUID>(), queue = [id]
        while let next = queue.popLast() {
            for line in lines where !found.contains(line.id) && line.references.contains(next) {
                found.insert(line.id); queue.append(line.id)
            }
        }
        return found
    }

    /// Everything `id` is calculated from.
    public func sources(of id: UUID) -> Set<UUID> {
        var found = Set<UUID>(), queue = [id]
        while let next = queue.popLast() {
            for source in line(next)?.references ?? [] where found.insert(source).inserted { queue.append(source) }
        }
        return found
    }

    /// The ends of all chains that change with `id`, in sheet order.
    public func targets(of id: UUID) -> [UUID] {
        let affected = dependents(of: id)
        if affected.isEmpty {
            return line(id)?.atoms.contains(where: \.isOperation) == true ? [id] : []
        }
        let used = Set(lines.flatMap(\.references))
        return lines.map(\.id).filter { affected.contains($0) && !used.contains($0) }
    }

    /// The end that matters most: money first, otherwise the last one.
    public func target(of id: UUID) -> UUID? {
        let ends = targets(of: id), evaluator = Evaluator(self)
        return ends.last { evaluator.result($0).quantity?.unitText == "€" } ?? ends.last
    }

    /// What to share: everything, or one group with its heading.
    public func excerpt(_ heading: UUID?) -> [Line] {
        guard let heading, let line = line(heading) else { return lines.filter { !$0.isBlank } }
        return [line] + group(of: heading)
    }

    /// The groups with what they come to, for the front page of a long calculation. Amounts of money are what counts, if there are any.
    /// They are listed, not added up: a group may hold a net and a gross amount.
    public func overview(_ evaluator: Evaluator) -> [(heading: Line, results: [Line])] {
        let groups = lines.filter(\.isHeading).map { heading in (heading: heading, results: outcomes(of: heading.id).filter { evaluator.result($0.id) != .empty }) }.filter { !$0.results.isEmpty }
        func isMoney(_ line: Line) -> Bool { evaluator.result(line.id).quantity?.unitText == "€" }
        guard groups.contains(where: { $0.results.contains(where: isMoney) }) else { return groups }
        // A group that cannot be calculated must not go missing.
        return groups.map { group in (heading: group.heading, results: group.results.filter { isMoney($0) || evaluator.result($0.id).error != nil }) }.filter { !$0.results.isEmpty }
    }

    /// Plain text for sharing. Without the steps, only names and results remain.
    public func plainText(group: UUID? = nil, showsSteps: Bool = true) -> String {
        let evaluator = Evaluator(self)
        let rows = excerpt(group).map { line in
            if line.isHeading { return "\n" + line.name }
            if !showsSteps { return name(of: line.id) + ": " + (evaluator.result(line.id).error ?? evaluator.text(line.id)) }
            let expression = expressionText(line.atoms), result = evaluator.text(line.id)
            let head = line.name.isEmpty ? "" : line.name + ": "
            return head + (expression == result || result.isEmpty ? expression : expression + " = " + result)
        }
        return ([title] + rows).joined(separator: "\n")
    }

    public func expressionText(_ atoms: [Atom]) -> String {
        atoms.map { atom in
            switch atom {
            case .digit(let d): d
            case .operation(let o): " \(o.rawValue) "
            case .reference(let id): name(of: id)
            case .unit(let u): " " + u
            case .percent: " %"
            case .squared: "²"
            case .root: "√"
            case .roundUp, .roundDown, .round, .minimum, .maximum: atom.functionName ?? ""
            case .separator: "; "
            case .external(let id): imported(id)?.name ?? "Unbekannt"
            case .open: "("
            case .close: ")"
            }
        }.joined()
    }
}

public extension Sheet {
    static func examples() -> [Sheet] {
        let length = Line(name: "Länge", atoms: Atom.digits("6") + [.unit("m")])
        let width = Line(name: "Breite", atoms: Atom.digits("4") + [.unit("m")])
        let area = Line(name: "Fläche", atoms: [.reference(length.id), .operation(.multiply), .reference(width.id)])
        let boards = Line(name: "Dielen", atoms: [.reference(area.id), .operation(.multiply)] + Atom.digits("52") + [.unit("€/m²")])
        let waste = Line(name: "Verschnitt", atoms: Atom.digits("10") + [.percent])
        let extra = Line(name: "Zuschlag", atoms: [.reference(waste.id), .operation(.multiply), .reference(boards.id)])
        let base = Line(name: "Unterbau", atoms: [.reference(area.id), .operation(.multiply)] + Atom.digits("18,5") + [.unit("€/m²")])
        let total = Line(name: "Gesamt", atoms: [.reference(boards.id), .operation(.add), .reference(extra.id), .operation(.add), .reference(base.id)])

        // Example measures; every number can be changed like any other.
        let boardLength = Line(name: "Dielenlänge", atoms: Atom.digits("4") + [.unit("m")])
        let boardWidth = Line(name: "Dielenbreite", atoms: Atom.digits("14,5") + [.unit("cm")])
        let pack = Line(name: "Dielen pro Paket", atoms: Atom.digits("4") + [.unit("Stk")])
        let needed = Line(name: "Dielen nötig", atoms: [
            .roundUp, .open, .open, .reference(area.id), .operation(.add), .reference(waste.id), .close,
            .operation(.divide), .open, .reference(boardLength.id), .operation(.multiply), .reference(boardWidth.id), .close, .close, .unit("Stk"),
        ])
        let packs = Line(name: "Pakete", atoms: [.roundUp, .open, .reference(needed.id), .operation(.divide), .reference(pack.id), .close])

        // The boards run along the width, the battens across them along the length.
        let battenGap = Line(name: "Leistenabstand", atoms: Atom.digits("40") + [.unit("cm")])
        let battenLength = Line(name: "Leistenlänge", atoms: Atom.digits("4") + [.unit("m")])
        let footGap = Line(name: "Lagerabstand", atoms: Atom.digits("50") + [.unit("cm")])
        let screwsEach = Line(name: "Schrauben je Kreuzung", atoms: Atom.digits("2") + [.unit("Stk")])
        let battenRows = Line(name: "Leistenreihen", atoms: [
            .roundUp, .open, .reference(width.id), .operation(.divide), .reference(battenGap.id), .close, .operation(.add),
        ] + Atom.digits("1"))
        let boardRows = Line(name: "Dielenreihen", atoms: [.roundUp, .open, .reference(length.id), .operation(.divide), .reference(boardWidth.id), .close])
        let battens = Line(name: "Leisten", atoms: [
            .roundUp, .open, .reference(battenRows.id), .operation(.multiply), .reference(length.id),
            .operation(.divide), .reference(battenLength.id), .close, .unit("Stk"),
        ])
        let feet = Line(name: "Stelzlager", atoms: [
            .open, .roundUp, .open, .reference(length.id), .operation(.divide), .reference(footGap.id), .close, .operation(.add),
        ] + Atom.digits("1") + [.close, .operation(.multiply), .reference(battenRows.id), .unit("Stk")])
        let screws = Line(name: "Schrauben", atoms: [
            .reference(boardRows.id), .operation(.multiply), .reference(battenRows.id), .operation(.multiply), .reference(screwsEach.id),
        ])

        let use = Line(name: "Verbrauch", atoms: Atom.digits("3200") + [.unit("kWh")])
        let price = Line(name: "Arbeitspreis", atoms: Atom.digits("0,31") + [.unit("€/kWh")])
        let fixed = Line(name: "Grundpreis", atoms: Atom.digits("12,5") + [.unit("€"), .operation(.multiply)] + Atom.digits("12"))
        let year = Line(name: "Im Jahr", atoms: [.reference(use.id), .operation(.multiply), .reference(price.id), .operation(.add), .reference(fixed.id)])
        let month = Line(name: "Abschlag", atoms: [.reference(year.id), .operation(.divide)] + Atom.digits("12"))
        return [
            Sheet(title: "Terrasse", lines: [
                length, width, area, waste, boards, extra, base, total,
                Line(name: helpersName, isCollapsed: true),
                boardLength, boardWidth, pack, battenLength, battenGap, footGap, screwsEach, needed, battenRows, boardRows,
                Line(name: "Einkaufszettel", isCollapsed: true),
                packs, battens, feet, screws, Line(),
            ]),
            Sheet(title: "Stromkosten", lines: [use, price, fixed, year, month, Line()]),
        ]
    }
}
