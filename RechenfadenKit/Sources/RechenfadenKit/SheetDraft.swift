// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Daniel Bocksteger (@regetskcob), https://github.com/regetskcob

import Foundation

/// A calculation written as named steps in plain text, turned into a sheet and checked.
public struct SheetDraft: Hashable, Sendable {
    public struct Step: Hashable, Sendable {
        public var name: String, expression: String
        public init(name: String, expression: String) { self.name = name; self.expression = expression }
    }

    public private(set) var sheet: Sheet
    /// Lines the app cannot calculate, with the reason in words the user understands.
    public private(set) var problems: [UUID: String] = [:]
    /// Signs that the chain misses the task although it can be calculated.
    public private(set) var doubts: [String] = []

    /// `task` is the text the steps were made from.
    public init(title: String, steps: [Step], task: String = "") {
        var lines: [Line] = [], expressions: [String] = [], names = Set<String>()
        for step in steps {
            let name = step.name.trimmingCharacters(in: .whitespacesAndNewlines), expression = step.expression.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty, !expression.isEmpty, names.insert(name.lowercased()).inserted else { continue }
            lines.append(Line(name: name)); expressions.append(expression)
        }
        // Every step knows all others, so their order does not matter.
        let known = lines
        for index in lines.indices {
            let id = lines[index].id
            // "Fläche = Länge × Breite" repeats the name.
            let text = expressions[index].split(separator: "=").last ?? ""
            let (atoms, ignored) = TextReader.expression(text, known: known)
            lines[index].atoms = atoms
            if atoms.contains(.reference(id)) {
                problems[id] = "Die Zeile bezieht sich auf sich selbst."
            } else if !ignored.isEmpty {
                problems[id] = "Unbekannt: \(ignored.joined(separator: ", "))."
            }
        }
        sheet = Sheet(title: title.isEmpty ? "Vorschlag" : title, lines: lines)
        let evaluator = Evaluator(sheet)
        for line in lines where problems[line.id] == nil {
            let result = evaluator.result(line.id)
            if result.quantity == nil { problems[line.id] = result.error ?? "Die Zeile ergibt keinen Wert." }
        }
        findDoubts(task)
    }

    private mutating func findDoubts(_ task: String) {
        let used = Set(sheet.lines.flatMap(\.references))
        let calculations = sheet.lines.filter { !$0.references.isEmpty }
        for line in sheet.lines.dropLast() where line.references.isEmpty && !used.contains(line.id) {
            doubts.append("„\(line.name)“ wird nirgends verwendet.")
        }
        if calculations.isEmpty { doubts.append("Es fehlt eine Rechnung.") }
        guard !task.isEmpty else { return }
        // The same measure may be written in another unit: 15 cm or 0,15 m.
        func same(_ a: Double, _ b: Double) -> Bool { [1, 100, 1000, 0.01, 0.001].contains { abs(a * $0 - b) < 1e-9 } }
        let written = sheet.lines.flatMap { Self.numbers(in: sheet.expressionText($0.atoms)) }, wanted = Self.numbers(in: task)
        for number in wanted where !written.contains(where: { same($0, number) }) {
            doubts.append("Die Zahl \(NumberText.string(number)) aus der Aufgabe kommt nicht vor.")
        }
        for line in sheet.lines where line.references.isEmpty {
            for number in Self.numbers(in: sheet.expressionText(line.atoms)) where !wanted.contains(where: { same($0, number) }) {
                doubts.append("„\(line.name)“ steht nicht als Zahl in der Aufgabe.")
            }
        }
        // A wrong step gives itself away by its unit: l·€ or 1/m.
        let evaluator = Evaluator(sheet)
        for line in calculations {
            guard let unit = evaluator.result(line.id).quantity?.unitText else { continue }
            if unit.contains("·") || unit.hasPrefix("1/") || (unit.contains("€") && (unit.contains("€²") || unit.contains("/€"))) {
                doubts.append("„\(line.name)“ hat die unsinnige Einheit \(unit).")
            }
        }
    }

    private static func numbers(in text: String) -> [Double] {
        text.matches(of: /\d[\d.]*(?:,\d+)?/).compactMap {
            Double($0.output.replacingOccurrences(of: ".", with: "").replacingOccurrences(of: ",", with: "."))
        }
    }
}
