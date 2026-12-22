// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Daniel Bocksteger (@regetskcob), https://github.com/regetskcob

import Foundation

/// The first steps, done on a real sheet. Each step counts as done once the sheet shows it, however the user got there.
public enum Tour: Int, CaseIterable, Sendable {
    case turnNumber, followColours, pullThread, addNumber

    public static func sheet() -> Sheet {
        Sheet(title: "Wandfarbe", text: """
        Länge: 5 m
        Breite: 4 m
        Höhe: 2,5 m
        Wandfläche: (Länge + Breite) × 2 × Höhe
        Anstriche: 2
        Fläche je Eimer: 35 m²
        Eimer: aufrunden(Wandfläche × Anstriche ÷ Fläche je Eimer) [Stk]
        Preis je Eimer: 39,90 €/Stk
        Farbe: Eimer × Preis je Eimer
        Zubehör: 25 €
        Gesamt: Farbe
        """)
    }

    /// Whether a sheet is the untouched introduction, not just one of the same name.
    public static func matches(_ sheet: Sheet) -> Bool { sheet.reads(like: Self.sheet()) }

    /// `start` is the sheet as it was when the step began.
    public func isDone(from start: Sheet, now: SheetEditor) -> Bool {
        func line(_ name: String) -> Line? { now.sheet.lines.first { $0.name == name } }
        switch self {
        case .turnNumber:
            guard let length = line("Länge") else { return true }
            return length.atoms != start.line(length.id)?.atoms
        case .followColours:
            guard let bucket = line("Eimer") else { return true }
            return now.selection == bucket.id
        case .pullThread:
            guard let total = line("Gesamt"), let extra = line("Zubehör") else { return true }
            return total.references.contains(extra.id)
        case .addNumber:
            return now.sheet.lines.count { !$0.atoms.isEmpty } > start.lines.count { !$0.atoms.isEmpty }
        }
    }

    /// The line that has to be in view for the step to make sense.
    public func line(in sheet: Sheet) -> UUID? {
        let name = switch self { case .turnNumber: "Länge"; case .followColours: "Eimer"; case .pullThread: "Zubehör"; case .addNumber: "" }
        return name.isEmpty ? sheet.lines.last?.id : sheet.lines.first { $0.name == name }?.id
    }

    /// Whether something has to be typed. Until then the keypad would only cover the results.
    public var needsKeys: Bool { self == .addNumber }

    public var next: Tour? { Tour(rawValue: rawValue + 1) }
}
