// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Daniel Bocksteger (@regetskcob), https://github.com/regetskcob

import Foundation

/// Decides what happens when sheets from other devices arrive. Knows nothing about iCloud itself.
/// The rule behind everything: no calculation gets lost, at worst there is a copy too many.
public struct SyncBook: Codable, Sendable {
    /// The version of each sheet that this device and the cloud last agreed on.
    public private(set) var agreed: [UUID: Sheet] = [:]

    public init() {}

    public enum Step: Hashable, Sendable {
        /// Take this sheet over, in place of the one with the given identity if there is one.
        case put(Sheet, replacing: UUID?)
        case remove(UUID)
        case send(UUID)
        /// It was deleted here, but has changed elsewhere since.
        case keepAfterAll(UUID)
    }

    /// `deleting` names the sheets deleted here that the cloud has not heard about yet.
    public mutating func receive(_ remote: Sheet, sheets: [Sheet], deleting: Set<UUID> = []) -> [Step] {
        let base = agreed[remote.id]
        agreed[remote.id] = remote
        if deleting.contains(remote.id) {
            if let base, base.sameContent(as: remote) { return [] }
            return [.keepAfterAll(remote.id), .put(remote, replacing: nil)]
        }
        guard let local = sheets.first(where: { $0.id == remote.id }) else {
            // Every device starts with the same examples. They should not pile up.
            let twin = sheets.first { agreed[$0.id] == nil && $0.reads(like: remote) }
            return [.put(remote, replacing: twin?.id)]
        }
        if local.sameContent(as: remote) {
            let looksTheSame = local.lines == remote.lines && local.pinned == remote.pinned && local.isTemplate == remote.isTemplate
            guard !looksTheSame, local.modified > remote.modified else { return looksTheSame ? [] : [.put(remote, replacing: local.id)] }
            return [.send(local.id)]
        }
        if let base {
            if local.sameContent(as: base) { return [.put(remote, replacing: local.id)] }
            if remote.sameContent(as: base) { return [.send(local.id)] }
        }
        // Changed in both places: the newer one keeps its place, the other one stays as a copy.
        let localWins = local.modified > remote.modified
        var copy = localWins ? remote : local
        copy.id = UUID()
        copy.title += " (andere Fassung)"
        return (localWins ? [.send(local.id)] : [.put(remote, replacing: local.id)]) + [.put(copy, replacing: nil), .send(copy.id)]
    }

    public mutating func receiveDeletion(of id: UUID, sheets: [Sheet]) -> [Step] {
        let base = agreed.removeValue(forKey: id)
        guard let local = sheets.first(where: { $0.id == id }) else { return [] }
        if let base, local.sameContent(as: base) { return [.remove(id)] }
        return [.send(id)]
    }

    public mutating func sent(_ sheet: Sheet) { agreed[sheet.id] = sheet }
    public mutating func forget(_ id: UUID) { agreed[id] = nil }
    public mutating func forgetAll() { agreed = [:] }

    /// Sheets the cloud does not know yet. Empty ones wait until there is something in them.
    public func unsent(_ sheets: [Sheet]) -> [UUID] {
        sheets.filter { agreed[$0.id] == nil && !$0.lines.allSatisfy(\.isBlank) }.map(\.id)
    }
}

extension Sheet {
    /// Same title and calculation. Folded groups, colours and places of cards do not count.
    func sameContent(as other: Sheet) -> Bool {
        title == other.title && isTemplate == other.isTemplate && links == other.links && lines.count == other.lines.count && zip(lines, other.lines).allSatisfy {
            $0.id == $1.id && $0.name == $1.name && $0.atoms == $1.atoms && $0.unit == $1.unit && $0.endsGroup == $1.endsGroup
        }
    }

    /// Where values from other sheets come from. The values themselves follow on every device.
    private var links: [UUID: [UUID?]] { Dictionary(usedImports.map { ($0.id, [$0.sheet, $0.line]) }) { first, _ in first } }

    /// Whether values come from the same places in other sheets.
    public func linksLike(_ other: Sheet) -> Bool { links == other.links }

    /// Reads the same, even if it was created separately.
    public func reads(like other: Sheet) -> Bool {
        title == other.title && isTemplate == other.isTemplate && lines.count == other.lines.count && zip(lines, other.lines).allSatisfy {
            $0.name == $1.name && expressionText($0.atoms) == other.expressionText($1.atoms)
        }
    }
}
