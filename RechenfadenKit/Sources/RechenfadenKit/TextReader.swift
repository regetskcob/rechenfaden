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

    /// A line picked by hand. Several lines may have the same name, so it counts for one mention of it.
    public struct Choice: Hashable, Sendable {
        var name: String
        var mention: Int
        var line: UUID

        /// `text` is what stands in front of the name.
        public init(_ line: Line, after text: String, in sheet: Sheet) {
            name = line.spokenName.lowercased()
            mention = TextReader.mentions(of: name, in: text, sheet)
            self.line = line.id
        }

        /// Whether the mention is still there after the text has changed.
        public func counts(in text: String, _ sheet: Sheet) -> Bool { TextReader.mentions(of: name, in: text, sheet) > mention }
    }

    private static func mentions(of name: String, in text: String, _ sheet: Sheet) -> Int {
        read(text, in: sheet).atoms.count { $0.referenced.flatMap(sheet.line)?.spokenName.lowercased() == name }
    }

    private static func named(in sheet: Sheet) -> [Line] { sheet.lines.filter { !$0.spokenName.isEmpty && !$0.atoms.isEmpty } }

    /// Without a choice a name means the first line called that, and the line being edited only if there is no other.
    public static func read(_ text: String, in sheet: Sheet, choosing choices: [Choice] = [], without own: UUID? = nil) -> Reading {
        let named = named(in: sheet), known = named.filter { $0.id != own } + named.filter { $0.id == own }
        var name = "", rest = Substring(text.trimmingCharacters(in: .whitespacesAndNewlines))
        // "Mischung 1:3" is a name as a whole.
        let whole = known.map(\.spokenName).filter { $0.contains { $0 == ":" || $0 == "=" } }.flatMap { rest.ranges(of: $0, options: .caseInsensitive) }
        func separates(_ index: String.Index) -> Bool { !whole.contains { $0.contains(index) } }
        // A colon after a word names the line; after a number it divides.
        if let split = rest.indices.first(where: { (rest[$0] == ":" || rest[$0] == "=") && separates($0) }), rest[..<split].contains(where: \.isLetter), !(rest.first?.isNumber ?? false),
           rest[split] == ":" || !isCalculation(rest[..<split], known: known) {
            name = rest[..<split].trimmingCharacters(in: .whitespaces)
            rest = rest[rest.index(after: split)...]
        }
        // Shared text carries its results: "Länge × Breite = 24 m²".
        var sides: [Substring] = [], start = rest.startIndex
        for index in rest.indices where rest[index] == "=" && separates(index) { sides.append(rest[start..<index]); start = rest.index(after: index) }
        sides.append(rest[start...])
        sides.removeAll { $0.allSatisfy(\.isWhitespace) }
        rest = sides.first ?? ""
        // "19 % auf Gesamt" means Gesamt + 19 %.
        if let match = rest.firstMatch(of: /^\s*([\d.,]+\s*(?:%|[Pp]rozent))\s+auf\s+(.+)$/) {
            rest = Substring(match.output.2 + " + " + match.output.1)
        }
        return Reading(name: name, atoms: expression(rest, known: known, choosing: choices, statesResult: sides.count > 1).atoms)
    }

    /// The operation a text starts with, to go on with a calculation: "mal Breite".
    static func leadingOperation(_ text: String) -> Atom? {
        let rest = text.drop(while: \.isWhitespace)
        if let first = rest.first, let sign = signs[first] { return sign.isOperation ? sign : nil }
        return words.first { $0.1.isOperation && prefix($0.0, of: rest) != nil }?.1
    }

    /// The name being typed at the end of a text, and the lines it could mean. `nil` while the end makes sense as it is.
    /// `waits` tells whether the calculation needs a value there. Otherwise the word may as well be prose: "200 € für die Wand".
    public static func completion(of text: String, in sheet: Sheet, without own: UUID? = nil) -> (start: String.Index, lines: [Line], waits: Bool)? {
        let named = named(in: sheet)
        let begin = text.lastIndex(of: ":").map { text.index(after: $0) } ?? text.startIndex, body = text[begin...]
        let word = body.reversed().prefix(while: \.isLetter).reversed()
        guard !word.isEmpty, expression(body, known: named).ignored.last == String(word) else { return nil }
        // The longest end that fits: names have several words.
        for start in body.indices where body[start].isLetter || body[start].isNumber {
            guard start == body.startIndex || !(body[body.index(before: start)].isLetter || body[body.index(before: start)].isNumber) else { continue }
            let typed = body[start...]
            let hits = named.filter { $0.id != own && starts($0.spokenName, with: typed) } + named.filter { $0.id != own && !starts($0.spokenName, with: typed) && $0.name.split(separator: " ").contains { starts(String($0), with: typed) } }
            guard !hits.isEmpty else { continue }
            let before = expression(body[..<start], known: named)
            return (start, hits, before.ignored.isEmpty && before.atoms.last?.expectsOperand ?? true)
        }
        return nil
    }

    private static func starts(_ name: String, with typed: Substring) -> Bool {
        name.range(of: typed, options: [.anchored, .caseInsensitive, .diacriticInsensitive]) != nil
    }

    /// Whether the text in front of an "=" already calculates with lines of the sheet, instead of naming a new one.
    private static func isCalculation(_ text: Substring, known: [Line]) -> Bool {
        let (atoms, ignored) = expression(text, known: known)
        return ignored.isEmpty && atoms.contains { $0.isOperation || $0 == .root || $0.isFunction || $0 == .squared }
    }

    /// Reads a calculation. `ignored` lists the words that have no meaning in it.
    /// With `statesResult`, the result stood behind an "=", so a unit after a bracket or a name is part of the calculation.
    static func expression(_ text: Substring, known: [Line], choosing choices: [Choice] = [], statesResult: Bool = false) -> (atoms: [Atom], ignored: [String]) {
        var rest = text, ignored: [String] = [], mentions: [String: Int] = [:]
        // Longer names first, otherwise in the given order.
        let known = known.enumerated().sorted { ($1.element.spokenName.count, $0.offset) < ($0.element.spokenName.count, $1.offset) }.map(\.element)
        var atoms: [Atom] = []
        func operand(_ new: [Atom]) {
            if let last = atoms.last, !last.expectsOperand { atoms.append(.operation(.add)) }
            atoms += new
        }

        while true {
            rest = rest.drop(while: \.isWhitespace)
            guard let first = rest.first else { break }
            if let (line, tail) = known.lazy.compactMap({ line in prefix(line.spokenName, of: rest).map { (line, $0) } }).first {
                let name = line.spokenName.lowercased(), mention = mentions[name, default: 0]
                mentions[name] = mention + 1
                let chosen = choices.last { $0.name == name && $0.mention == mention }?.line
                operand([.reference(known.first { $0.id == chosen }?.id ?? line.id)]); rest = tail; continue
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

public extension Line {
    /// The name as it is typed. Keyboards like to leave a space at the end.
    var spokenName: String { name.trimmingCharacters(in: .whitespaces) }
}

private extension Substring {
    func ranges(of word: String, options: String.CompareOptions) -> [Range<Index>] {
        var found: [Range<Index>] = [], from = startIndex
        while let range = range(of: word, options: options, range: from..<endIndex) { found.append(range); from = range.upperBound }
        return found
    }
}
