// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Daniel Bocksteger (@regetskcob), https://github.com/regetskcob

import Foundation

/// Reads a line written as text: "Rabatt: 5 % von Dielen".
public enum TextReader {
    public struct Reading: Hashable, Sendable {
        public var name: String
        public var atoms: [Atom]
    }

    private static let words: [(String, Atom)] = [
        ("geteilt durch", .operation(.divide)), ("durch", .operation(.divide)), ("mal", .operation(.multiply)),
        ("von", .operation(.multiply)), ("plus", .operation(.add)), ("und", .operation(.add)),
        ("minus", .operation(.subtract)), ("weniger", .operation(.subtract)), ("prozent", .percent), ("x", .operation(.multiply)),
    ]
    private static let signs: [Character: Atom] = [
        "*": .operation(.multiply), "×": .operation(.multiply), "·": .operation(.multiply), "+": .operation(.add),
        "-": .operation(.subtract), "–": .operation(.subtract), "−": .operation(.subtract), "/": .operation(.divide),
        "÷": .operation(.divide), ":": .operation(.divide), "%": .percent, "²": .squared,
    ]
    private static let units: [(String, String)] = [
        ("euro pro quadratmeter", "€/m²"), ("euro pro stunde", "€/h"), ("€/kwh", "€/kWh"), ("€/m²", "€/m²"), ("€/m2", "€/m²"),
        ("€/qm", "€/m²"), ("€/m³", "€/m³"), ("€/l", "€/l"), ("€/km", "€/km"), ("€/stk", "€/Stk"), ("€/stück", "€/Stk"), ("€/stunde", "€/h"), ("€/std", "€/h"), ("kubikmeter", "m³"), ("m³", "m³"), ("m3", "m³"),
        ("kilometer", "km"), ("km", "km"), ("liter", "l"), ("l", "l"), ("€/kg", "€/kg"), ("€/g", "€/g"), ("€/t", "€/t"), ("€/tonne", "€/t"), ("€/h", "€/h"), ("€/m", "€/m"), ("quadratmeter", "m²"), ("minuten", "min"), ("stunden", "h"),
        ("stunde", "h"), ("meter", "m"), ("stück", "Stk"), ("euro", "€"), ("kwh", "kWh"), ("stk", "Stk"), ("std", "h"),
        ("min", "min"), ("m²", "m²"), ("m2", "m²"), ("qm", "m²"), ("kilogramm", "kg"), ("gramm", "g"), ("tonnen", "t"), ("kg", "kg"), ("cm", "cm"), ("mm", "mm"), ("millimeter", "mm"), ("zentimeter", "cm"), ("€", "€"), ("m", "m"), ("h", "h"), ("g", "g"), ("t", "t"),
    ]

    private static let functions: [Atom] = [.roundDown, .round, .minimum, .maximum]

    public static func read(_ text: String, in sheet: Sheet) -> Reading {
        let known = sheet.lines.filter { !$0.name.isEmpty && !$0.atoms.isEmpty }
        var name = "", rest = Substring(text.trimmingCharacters(in: .whitespacesAndNewlines))
        // A colon after a word names the line; after a number it divides.
        if let split = rest.firstIndex(where: { $0 == ":" || $0 == "=" }), rest[..<split].contains(where: \.isLetter), !(rest.first?.isNumber ?? false),
           rest[split] == ":" || !isCalculation(rest[..<split], known: known) {
            name = rest[..<split].trimmingCharacters(in: .whitespaces)
            rest = rest[rest.index(after: split)...]
        }
        // Shared text carries its results: "Länge × Breite = 24 m²".
        let sides = rest.split(separator: "=").filter { !$0.allSatisfy(\.isWhitespace) }
        rest = sides.first ?? ""
        // "19 % auf Gesamt" means Gesamt + 19 %.
        if let match = rest.firstMatch(of: /^\s*([\d.,]+\s*(?:%|[Pp]rozent))\s+auf\s+(.+)$/) {
            rest = Substring(match.output.2 + " + " + match.output.1)
        }
        return Reading(name: name, atoms: expression(rest, known: known, statesResult: sides.count > 1).atoms)
    }

    /// Whether the text in front of an "=" already calculates with lines of the sheet, instead of naming a new one.
    private static func isCalculation(_ text: Substring, known: [Line]) -> Bool {
        let (atoms, ignored) = expression(text, known: known)
        return ignored.isEmpty && atoms.contains { $0.isOperation || $0 == .root || $0.isFunction || $0 == .squared }
    }

    /// Reads a calculation. `ignored` lists the words that have no meaning in it.
    /// With `statesResult`, the result stood behind an "=", so a unit after a bracket or a name is part of the calculation.
    static func expression(_ text: Substring, known: [Line], statesResult: Bool = false) -> (atoms: [Atom], ignored: [String]) {
        var rest = text, ignored: [String] = []
        let known = known.sorted { $0.name.count > $1.name.count }
        var atoms: [Atom] = []
        func operand(_ new: [Atom]) {
            if let last = atoms.last, !last.expectsOperand { atoms.append(.operation(.add)) }
            atoms += new
        }

        while true {
            rest = rest.drop(while: \.isWhitespace)
            guard let first = rest.first else { break }
            if let (line, tail) = known.lazy.compactMap({ line in prefix(line.name, of: rest).map { (line, $0) } }).first {
                operand([.reference(line.id)]); rest = tail; continue
            }
            if first.isASCII, first.isNumber {
                let raw = rest.prefix { ($0.isASCII && $0.isNumber) || $0 == "." || $0 == "," }
                rest = rest[raw.endIndex...].drop(while: \.isWhitespace)
                operand(digits(String(raw)))
                if let (unit, tail) = units.lazy.compactMap({ entry in prefix(entry.0, of: rest).map { (entry.1, $0) } }).first {
                    atoms.append(.unit(unit)); rest = tail
                }
                continue
            }
            if first == "(" { operand([.open]); rest.removeFirst(); continue }
            if let tail = prefix("aufrunden", of: rest) { operand([.roundUp]); rest = tail; continue }
            // Without a bracket, "3 Runden" and "90 min" are no functions.
            if let (atom, tail) = functions.lazy.compactMap({ atom in prefix(atom.functionName ?? "", of: rest).map { (atom, $0) } }).first,
               tail.first(where: { !$0.isWhitespace }) == "(" { operand([atom]); rest = tail; continue }
            if first == ";" { if atoms.contains(.open), atoms.last?.expectsOperand == false { atoms.append(.separator) }; rest.removeFirst(); continue }
            if first == "√" { operand([.root]); rest.removeFirst(); continue }
            if first == ")" { if atoms.contains(.open) { atoms.append(.close) }; rest.removeFirst(); continue }
            // "3x4" without spaces
            if first == "x" || first == "X", rest.dropFirst().first?.isNumber == true, atoms.last?.expectsOperand == false {
                append(.operation(.multiply), to: &atoms); rest.removeFirst(); continue
            }
            if let sign = signs[first] { append(sign, to: &atoms); rest.removeFirst(); continue }
            if let (atom, tail) = words.lazy.compactMap({ entry in prefix(entry.0, of: rest).map { (entry.1, $0) } }).first {
                append(atom, to: &atoms); rest = tail; continue
            }
            // Otherwise a result has its unit already.
            if let last = atoms.last, last == .close || (statesResult && !last.expectsOperand && !last.isUnit),
               let (unit, tail) = units.lazy.compactMap({ entry in prefix(entry.0, of: rest).map { (entry.1, $0) } }).first {
                if statesResult { atoms.append(.unit(unit)) }
                rest = tail; continue
            }
            // Any other word is prose and does not count.
            let word = rest.prefix(while: \.isLetter)
            if !word.isEmpty { ignored.append(String(word)) }
            rest = word.isEmpty ? rest.dropFirst() : rest[word.endIndex...]
        }
        return (atoms, ignored)
    }

    private static func append(_ atom: Atom, to atoms: inout [Atom]) {
        if atoms.isEmpty { if atom == .operation(.subtract) { atoms.append(atom) }; return }
        if atom.isOperation, atoms.last?.isOperation == true { atoms.removeLast() }
        atoms.append(atom)
    }

    /// The rest after `word`, if it stands there as a whole word.
    private static func prefix(_ word: String, of text: Substring) -> Substring? {
        guard let range = text.range(of: word, options: [.anchored, .caseInsensitive]) else { return nil }
        let tail = text[range.upperBound...]
        if let next = tail.first, let last = word.last, last.isLetter || last.isNumber, next.isLetter || (next.isNumber && next != "²") { return nil }
        return tail
    }

    private static func digits(_ raw: String) -> [Atom] {
        var text = raw
        while let last = text.last, last == "." || last == "," { text.removeLast() }
        if text.contains(",") || text.wholeMatch(of: /\d{1,3}(\.\d{3})+/) != nil {
            text = text.replacingOccurrences(of: ".", with: "")
        } else {
            text = text.replacingOccurrences(of: ".", with: ",")
        }
        // Only the first comma counts.
        var seen = false
        text = String(text.filter { if $0 != "," { return true }; defer { seen = true }; return !seen })
        return Atom.digits(text)
    }
}
