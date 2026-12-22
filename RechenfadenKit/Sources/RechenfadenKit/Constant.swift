// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Daniel Bocksteger (@regetskcob), https://github.com/regetskcob

import Foundation

extension Line {
    /// Just a typed number, perhaps with a sign and a unit. There is nothing to calculate.
    public var isConstant: Bool {
        let rest = atoms.first == .operation(.subtract) ? atoms.dropFirst() : atoms[...]
        return rest.contains(where: \.isDigit) && rest.allSatisfy { $0.isDigit || $0.isUnit || $0 == .percent }
    }
}

extension Evaluator {
    /// Whether the result would only repeat what was typed. 90 min that come out as 1,5 h are worth showing.
    public func repeatsInput(_ line: Line, in sheet: Sheet) -> Bool {
        guard line.isConstant, result(line.id).error == nil else { return false }
        func unit(_ text: String) -> String { text.filter { !$0.isNumber && !$0.isWhitespace && !".,−-".contains($0) } }
        return unit(text(line.id)) == unit(sheet.expressionText(line.atoms))
    }
}
