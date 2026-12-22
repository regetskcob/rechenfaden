// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Daniel Bocksteger (@regetskcob), https://github.com/regetskcob

import Foundation

/// An expression as nested parts for drawing: a bracket holds its content, so it can become a block of several rows.
public struct FormulaPart: Hashable, Sendable, Identifiable {
    /// The atoms this part covers.
    public var range: Range<Int>
    /// Only for brackets. Each inner array stays on one row if it can: an operator with what follows, a unit with its number.
    public var content: [[FormulaPart]]?
    /// The bracket belongs to the function in front of it.
    public var isFunction = false
    /// Where a cursor in front of the closing bracket sits.
    public var contentEnd = 0

    /// Stays the same while a number gets more digits.
    public var id: Int { range.lowerBound }

    public static func parts(of atoms: [Atom]) -> [[FormulaPart]] {
        var index = 0
        return read(atoms, &index, nested: false)
    }

    private static func read(_ atoms: [Atom], _ index: inout Int, nested: Bool) -> [[FormulaPart]] {
        var result: [[FormulaPart]] = [], joins = false
        while index < atoms.count {
            let atom = atoms[index], start = index
            if nested, atom == .close { return result }
            var part = FormulaPart(range: start..<(start + 1))
            let isFunction = atom.isFunction && start + 1 < atoms.count && atoms[start + 1] == .open
            if atom == .open || isFunction {
                index += isFunction ? 2 : 1
                part.isFunction = isFunction
                part.content = read(atoms, &index, nested: true)
                part.contentEnd = index
                // The closing bracket may not be typed yet.
                if index < atoms.count { index += 1 }
                part.range = start..<index
            } else {
                if atom.isDigit { part.range = SheetEditor.number(in: atoms, at: start) }
                index = part.range.upperBound
            }
            let trails = atom == .close || atom.isUnit || atom == .percent || atom == .squared || atom == .separator
            if joins || trails, !result.isEmpty { result[result.count - 1].append(part) } else { result.append([part]) }
            joins = part.content == nil && atom.expectsOperand && atom != .separator
        }
        return result
    }
}
