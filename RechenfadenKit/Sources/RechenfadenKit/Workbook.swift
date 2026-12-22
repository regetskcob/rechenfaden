// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Daniel Bocksteger (@regetskcob), https://github.com/regetskcob

import Foundation

/// A value from another sheet. The last known value is kept with it, so a sheet always calculates on its own,
/// even when the source is deleted or has not arrived from iCloud yet.
public struct Import: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID
    public var sheet: UUID
    /// `nil` follows whatever is the total of that sheet.
    public var line: UUID?
    public var name: String
    public var value: Double?
    public var dimensions: [String: Double]
    public var isPercent: Bool
    /// The unit it is written in over there, for rounding.
    public var unit: String?
    /// The source is gone and the value will not change any more.
    public var isGone: Bool
    /// The other sheet calculates with this one.
    public var isCircular: Bool

    public init(id: UUID = UUID(), sheet: UUID, line: UUID?, name: String) {
        self.id = id; self.sheet = sheet; self.line = line; self.name = name
        dimensions = [:]; isPercent = false; isGone = false; isCircular = false
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        sheet = try c.decode(UUID.self, forKey: .sheet)
        line = try c.decodeIfPresent(UUID.self, forKey: .line)
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
        value = try c.decodeIfPresent(Double.self, forKey: .value)
        dimensions = try c.decodeIfPresent([String: Double].self, forKey: .dimensions) ?? [:]
        isPercent = try c.decodeIfPresent(Bool.self, forKey: .isPercent) ?? false
        unit = try c.decodeIfPresent(String.self, forKey: .unit)
        isGone = try c.decodeIfPresent(Bool.self, forKey: .isGone) ?? false
        isCircular = try c.decodeIfPresent(Bool.self, forKey: .isCircular) ?? false
    }

    var result: Result<Quantity, CalculationError> {
        if isCircular { return .failure(.cycle(name)) }
        guard let value else { return .failure(.failingSource(name)) }
        return .success(Quantity(value, dimensions, isPercent: isPercent, unit: unit))
    }

    mutating func take(_ quantity: Quantity?) {
        value = quantity?.value; dimensions = quantity?.dimensions ?? [:]; isPercent = quantity?.isPercent ?? false; unit = quantity?.unit
    }
}

extension Sheet {
    /// What the sheet comes to: the pinned line, otherwise the last amount of money, otherwise the last result.
    /// A line that cannot be calculated counts as well. Skipping it would pass off another amount as the total.
    /// Below an amount it has to deal with money itself, or any unfinished note would take the total away.
    public func total(_ evaluator: Evaluator? = nil) -> Line? {
        let evaluator = evaluator ?? Evaluator(self)
        if let pinnedLine { return pinnedLine }
        let amount = lines.lastIndex { evaluator.result($0.id).quantity?.unitText == "€" }
        let found = amount ?? lines.lastIndex { evaluator.result($0.id).quantity != nil }
        let failing = lines.lastIndex { evaluator.result($0.id).error != nil && (amount == nil || dealsWithMoney($0)) }
        return [found, failing].compactMap(\.self).max().map { lines[$0] }
    }

    /// Whether money goes into a line, directly or through the lines it uses.
    private func dealsWithMoney(_ line: Line) -> Bool {
        var seen: Set<UUID> = [line.id], queue = [line]
        while let next = queue.popLast() {
            if next.atoms.contains(where: { if case .unit(let unit) = $0 { unit.hasPrefix("€") } else { false } }) { return true }
            // Without a value nobody knows what the other sheet would have brought in.
            if next.imports.compactMap(imported).contains(where: { $0.value == nil || $0.dimensions["€"] != nil }) { return true }
            queue += next.references.filter { seen.insert($0).inserted }.compactMap { self.line($0) }
        }
        return false
    }

    /// Imports the calculation really uses.
    var usedImports: [Import] {
        let used = Set(lines.flatMap(\.imports))
        return imports.filter { used.contains($0.id) }
    }
}

/// Links between sheets.
public enum Workbook {
    /// Whether the calculation of `sheet` needs `other`, directly or through further sheets.
    public static func does(_ sheet: UUID, dependOn other: UUID, in sheets: [Sheet]) -> Bool {
        let byID = Dictionary(sheets.map { ($0.id, $0) }) { first, _ in first }
        var seen = Set<UUID>(), queue = [sheet]
        while let next = queue.popLast() {
            for source in byID[next]?.usedImports ?? [] {
                if source.sheet == other { return true }
                if seen.insert(source.sheet).inserted { queue.append(source.sheet) }
            }
        }
        return false
    }

    /// Names of the sheets that take a value from this one.
    public static func users(of sheet: UUID, in sheets: [Sheet]) -> [String] {
        sheets.filter { $0.id != sheet && $0.usedImports.contains { $0.sheet == sheet } }.map(\.title)
    }

    /// All sheets with the current values of their sources. Sources come first, so a change runs through a whole chain.
    public static func refreshed(_ sheets: [Sheet]) -> [Sheet] {
        guard sheets.contains(where: { !$0.imports.isEmpty }) else { return sheets }
        var pass = Pass(sheets: sheets)
        for sheet in sheets { pass.refresh(sheet.id) }
        return sheets.map { pass.byID[$0.id] ?? $0 }
    }

    private struct Pass {
        let sheets: [Sheet]
        var byID: [UUID: Sheet]
        var done = Set<UUID>()
        var evaluators: [UUID: Evaluator] = [:]

        init(sheets: [Sheet]) { self.sheets = sheets; byID = Dictionary(sheets.map { ($0.id, $0) }) { first, _ in first } }

        mutating func refresh(_ id: UUID) {
            guard done.insert(id).inserted, var sheet = byID[id], !sheet.imports.isEmpty else { return }
            sheet.imports = sheet.usedImports
            for index in sheet.imports.indices {
                var entry = sheet.imports[index]
                entry.isCircular = entry.sheet == id || Workbook.does(entry.sheet, dependOn: id, in: sheets)
                if !entry.isCircular {
                    refresh(entry.sheet)
                    let source = byID[entry.sheet]
                    entry.isGone = source.map { source in entry.line.map { source.line($0) == nil } ?? false } ?? true
                    if let source, !entry.isGone {
                        let evaluator = evaluators[source.id] ?? Evaluator(source)
                        evaluators[source.id] = evaluator
                        entry.name = source.title + (entry.line.map { " › " + source.name(of: $0) } ?? "")
                        entry.take((entry.line ?? source.total(evaluator)?.id).flatMap { evaluator.result($0).quantity })
                    }
                }
                sheet.imports[index] = entry
            }
            byID[id] = sheet
        }
    }

    /// When iCloud puts a sheet with another identity in place of an equal one, links follow it line by line.
    public static func relinked(_ sheet: Sheet, from old: Sheet, to new: Sheet) -> Sheet {
        var sheet = sheet
        for index in sheet.imports.indices where sheet.imports[index].sheet == old.id {
            sheet.imports[index].sheet = new.id
            guard let line = sheet.imports[index].line, new.line(line) == nil, let row = old.index(of: line), new.lines.indices.contains(row) else { continue }
            sheet.imports[index].line = new.lines[row].id
        }
        return sheet
    }
}
