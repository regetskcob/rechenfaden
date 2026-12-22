// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Daniel Bocksteger (@regetskcob), https://github.com/regetskcob

import Foundation

/// What letting go of a dragged line over another one means: near an edge it moves there, in the middle both get linked.
public enum RowDrop: Equatable, Sendable {
    case before, onto, after

    public static func at(_ y: Double, height: Double, links: Bool, sorts: Bool = true) -> RowDrop? {
        guard sorts else { return links ? .onto : nil }
        guard links else { return y < height / 2 ? .before : .after }
        let edge = min(18, height * 0.27)
        return y < edge ? .before : y > height - edge ? .after : .onto
    }
}

public extension Sheet {
    /// Whether dropping one line onto another can link them. Headings have no result, and nothing may depend on itself.
    func canLink(_ source: UUID, to target: UUID) -> Bool {
        guard source != target, let from = line(source), let to = line(target) else { return false }
        return !from.atoms.isEmpty && !to.isHeading && !dependents(of: target).contains(source)
    }
}

public extension SheetEditor {
    /// Moves a line next to another one that is in view. A pinned total stays below all others.
    mutating func move(_ id: UUID, _ place: RowDrop, _ row: UUID) {
        let rows = sheet.scrollingLines
        guard place != .onto, id != row, id != sheet.pinned else { return }
        let end = sheet.pinned.flatMap { $0 == sheet.lines.last?.id ? $0 : nil }
        guard row != sheet.pinned, let index = rows.firstIndex(where: { $0.id == row }) else { move(id, before: end); return }
        move(id, before: place == .before ? row : rows.indices.contains(index + 1) ? rows[index + 1].id : end)
    }
}
