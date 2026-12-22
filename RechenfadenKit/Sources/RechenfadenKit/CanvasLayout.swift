// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Daniel Bocksteger (@regetskcob), https://github.com/regetskcob

import Foundation

/// Places cards by depth: inputs at the top, results at the bottom.
public enum CanvasLayout {
    /// Cards are as tall as their formula. `cardHeight` stands in until one has been measured.
    public typealias Heights = [UUID: Double]
    /// Between two rows of cards.
    static let rowGap = 32.0
    public static let cardWidth = 168.0, cardHeight = 88.0, rowHeight = 120.0, gap = 16.0

    static let headerHeight = 44.0, padding = 14.0
    /// Between two groups side by side.
    static let laneGap = 28.0

    /// The area of one group, drawn behind its cards.
    public struct Section: Hashable, Sendable, Identifiable {
        public var id: UUID
        public var cards: [UUID]
        /// `x` is the centre, `y` the top edge, as for cards.
        public var origin: CardPosition
        public var width: Double, height: Double
    }

    /// Lines with a card of their own. A collapsed group is represented by its results.
    static func shown(in sheet: Sheet, including selected: UUID?) -> [Line] {
        let results = sheet.lines.filter { $0.isHeading && $0.isCollapsed }.flatMap { sheet.outcomes(of: $0.id).map(\.id) }
        let hidden = sheet.hidden.subtracting(results)
        return sheet.lines.filter { (!$0.atoms.isEmpty && !hidden.contains($0.id)) || ($0.id == selected && !$0.isHeading) }
    }

    /// How many cards lie side by side in a group, and how many groups side by side.
    public struct Grid: Hashable, Sendable {
        public var columns: Int, lanes: Int
        public init(columns: Int, lanes: Int = 1) { self.columns = max(1, columns); self.lanes = max(1, lanes) }
    }

    /// A group or a loose run between groups, laid out on its own around x = 0.
    private struct Block {
        var heading: UUID?
        var lines: [Line]
        var places: [UUID: CardPosition] = [:]
        var width = 0.0, height = 0.0
    }

    private static func blocks(of shown: [Line], in sheet: Sheet, columns: Int, heights: Heights) -> [Block] {
        var blocks: [Block] = []
        let homes = homes(in: sheet)
        for line in shown {
            let heading = homes[line.id]
            if let last = blocks.last, last.heading == heading { blocks[blocks.count - 1].lines.append(line) } else { blocks.append(Block(heading: heading, lines: [line])) }
        }
        return blocks.map { block in
            var block = block, y = block.heading == nil ? 0 : headerHeight
            for row in rows(of: block.lines, in: sheet, columns: columns) {
                for (offset, line) in row.enumerated() {
                    block.places[line.id] = CardPosition(x: (Double(offset) - Double(row.count - 1) / 2) * (cardWidth + gap), y: y)
                }
                block.width = max(block.width, Double(row.count) * (cardWidth + gap) - gap)
                y += (row.map { heights[$0.id] ?? cardHeight }.max() ?? cardHeight) + rowGap
            }
            if block.heading != nil { y += padding; block.width += 2 * padding }
            block.height = y
            return block
        }
    }

    private static func homes(in sheet: Sheet) -> [UUID: UUID] {
        Dictionary(sheet.lines.filter(\.isHeading).flatMap { heading in sheet.group(of: heading.id).map { ($0.id, heading.id) } }, uniquingKeysWith: { a, _ in a })
    }

    /// One lane stacks the blocks in sheet order. With more, a block goes to the lane where it can sit highest,
    /// but never above what it builds on, so that threads lead downwards.
    private static func arrange(_ blocks: [Block], in sheet: Sheet, lanes: Int) -> [UUID: CardPosition] {
        let top = 16.0
        var result: [UUID: CardPosition] = [:]
        func put(_ block: Block, x: Double, y: Double) {
            for (id, place) in block.places { result[id] = CardPosition(x: x + place.x, y: y + place.y) }
        }
        guard lanes > 1 else {
            var y = top
            for block in blocks { put(block, x: 0, y: y); y += block.height }
            return result
        }
        let sources = sources(of: blocks, in: sheet), step = (blocks.map(\.width).max() ?? 0) + laneGap
        var ends = Array(repeating: top, count: lanes), bottoms: [Int: Double] = [:]
        func centre(_ lane: Int) -> Double { (Double(lane) - Double(lanes - 1) / 2) * step }
        for band in bands(sources) {
            for index in band {
                let block = blocks[index], earliest = sources[index].compactMap { bottoms[$0] }.max() ?? top
                // A block alone on its level, such as the common basis or the total, sits in the middle.
                let choices = band.count == 1 ? [Array(Set([(lanes - 1) / 2, lanes / 2]))] : (0..<lanes).map { [$0] }
                let spots = choices.map { taken in (taken: taken, y: taken.map { ends[$0] }.reduce(earliest, max)) }
                guard let spot = spots.min(by: { $0.y < $1.y }) else { continue }
                put(block, x: spot.taken.map(centre).reduce(0, +) / Double(spot.taken.count), y: spot.y)
                bottoms[index] = spot.y + block.height
                for lane in spot.taken { ends[lane] = spot.y + block.height }
            }
        }
        // Unused lanes must not push the rest out of the middle.
        let edges = result.values.map(\.x)
        let shift = ((edges.min() ?? 0) + (edges.max() ?? 0)) / 2
        return result.mapValues { CardPosition(x: $0.x - shift, y: $0.y) }
    }

    /// The blocks that each block takes values from.
    private static func sources(of blocks: [Block], in sheet: Sheet) -> [Set<Int>] {
        let home = Dictionary(uniqueKeysWithValues: blocks.enumerated().flatMap { index, block in block.lines.map { ($0.id, index) } })
        let shown = Set(home.keys)
        return blocks.enumerated().map { index, block in
            Set(block.lines.flatMap { sheet.sources(of: $0.id, among: shown) }.compactMap { home[$0] }).subtracting([index])
        }
    }

    /// Blocks by depth. What has no thread at all comes last.
    private static func bands(_ sources: [Set<Int>]) -> [[Int]] {
        let used = sources.reduce(into: Set<Int>()) { $0.formUnion($1) }
        var depths: [Int: Int] = [:]
        func depth(_ index: Int, _ path: Set<Int>) -> Int {
            if let known = depths[index] { return known }
            let result = sources[index].subtracting(path).map { depth($0, path.union([index])) + 1 }.max() ?? 0
            depths[index] = result
            return result
        }
        let levels = Dictionary(grouping: sources.indices) { sources[$0].isEmpty && !used.contains($0) ? Int.max : depth($0, [$0]) }
        return levels.keys.sorted().map { levels[$0]! }
    }

    /// Where every card goes; within a group, inputs come first.
    public static func positions(for sheet: Sheet, columns: Int, lanes: Int = 1, including selected: UUID? = nil, heights: Heights = [:]) -> [UUID: CardPosition] {
        let shown = shown(in: sheet, including: selected), grid = Grid(columns: columns, lanes: lanes)
        return settled(arrange(blocks(of: shown, in: sheet, columns: grid.columns, heights: heights), in: sheet, lanes: grid.lanes), shown, in: sheet, heights: heights)
    }

    /// Cards placed by hand stay where they are.
    private static func settled(_ arranged: [UUID: CardPosition], _ shown: [Line], in sheet: Sheet, heights: Heights) -> [UUID: CardPosition] {
        guard shown.contains(where: { $0.position != nil }) else { return arranged }
        var result = arranged
        // Cards that never got a place, such as those of a group just opened, go below the placed ones.
        if let bottom = shown.compactMap({ line in line.position.map { $0.y + (heights[line.id] ?? cardHeight) } }).max() {
            let free = shown.filter { $0.position == nil }.compactMap { result[$0.id]?.y }
            let shift = bottom + rowGap + headerHeight + padding - (free.min() ?? 0)
            for line in shown where line.position == nil { result[line.id]?.y += shift }
        }
        for line in shown { if let fixed = line.position { result[line.id] = fixed } }
        return spread(result, in: sheet, heights: heights)
    }

    /// Cards placed by hand keep their place, unless one above has grown into them.
    private static func spread(_ positions: [UUID: CardPosition], in sheet: Sheet, heights: Heights) -> [UUID: CardPosition] {
        var result = positions
        let homes = homes(in: sheet)
        let order = positions.sorted { ($0.value.y, $0.value.x) < ($1.value.y, $1.value.x) }
        for (index, card) in order.enumerated() {
            for above in order[..<index] where above.value.y + cardHeight <= card.value.y && abs(above.value.x - card.value.x) < cardWidth {
                let wanted = homes[above.key] == homes[card.key] ? gap : gap + headerHeight + padding
                let space = min(wanted, card.value.y - above.value.y - cardHeight)
                result[card.key]!.y = max(result[card.key]!.y, result[above.key]!.y + (heights[above.key] ?? cardHeight) + space)
            }
        }
        return result
    }

    private static func rows(of lines: [Line], in sheet: Sheet, columns: Int) -> [[Line]] {
        let ids = Set(lines.map(\.id))
        let sources = Dictionary(uniqueKeysWithValues: lines.map { ($0.id, sheet.sources(of: $0.id, among: ids)) })
        let used = Set(sources.values.joined())
        var depths: [UUID: Int] = [:]
        func depth(_ id: UUID, _ path: Set<UUID>) -> Int {
            if let known = depths[id] { return known }
            guard !path.contains(id) else { return 0 }
            let below = (sources[id] ?? []).map { depth($0, path.union([id])) }.max()
            let result = below.map { $0 + 1 } ?? 0
            depths[id] = result
            return result
        }
        for line in lines { _ = depth(line.id, []) }
        // Inputs sit directly above the first card that uses them.
        for line in lines where sources[line.id] == [] {
            if let first = lines.filter({ sources[$0.id]?.contains(line.id) == true }).compactMap({ depths[$0.id] }).min() { depths[line.id] = max(0, first - 1) }
        }
        // A card without any thread waits at the bottom instead of pushing others around.
        let levels = Dictionary(grouping: lines) { line in
            line.atoms.isEmpty || (line.references.isEmpty && !used.contains(line.id)) ? Int.max : depths[line.id] ?? 0
        }
        return levels.keys.sorted().flatMap { level in
            let row = levels[level] ?? []
            return stride(from: 0, to: row.count, by: columns).map { Array(row[$0..<min($0 + columns, row.count)]) }
        }
    }

    /// What it takes to show everything at once in `width` × `height`; never enlarges.
    public static func fit(_ sheet: Sheet, columns: Int, including selected: UUID? = nil, heights: Heights = [:], width: Double, height: Double) -> (scale: Double, grid: Grid) {
        let usual = Grid(columns: columns)
        guard width > 0, height > 0 else { return (1, usual) }
        let shown = shown(in: sheet, including: selected)
        func scale(_ positions: [UUID: CardPosition]) -> Double {
            let size = extent(of: positions, heights: heights)
            return min(1, width / size.width, height / size.height)
        }
        // Cards placed by hand keep their arrangement.
        guard !shown.contains(where: { $0.position != nil }) else {
            return (scale(positions(for: sheet, columns: columns, including: selected, heights: heights)), usual)
        }
        var best = (scale: 0.0, grid: usual)
        // Wider groups and groups side by side make a long chain shorter.
        for count in min(2, columns)...max(columns, 7) {
            let blocks = blocks(of: shown, in: sheet, columns: count, heights: heights)
            for lanes in 1...min(6, max(1, blocks.count)) where lanes > 1 || count >= columns {
                let found = scale(arrange(blocks, in: sheet, lanes: lanes))
                if found > best.scale * 1.03 { best = (found, Grid(columns: count, lanes: lanes)) }
            }
        }
        return best
    }

    /// Room for all cards around the centre line, with a margin for group areas.
    public static func extent(of positions: [UUID: CardPosition], heights: Heights = [:]) -> (width: Double, height: Double) {
        let reach = positions.values.map { abs($0.x) + cardWidth / 2 + 16 }.max() ?? cardWidth
        return (reach * 2, (positions.map { $1.y + (heights[$0] ?? cardHeight) }.max() ?? cardHeight) + 30)
    }

    /// The areas around the cards of each group, wherever those cards are now.
    public static func sections(for sheet: Sheet, positions: [UUID: CardPosition], heights: Heights = [:]) -> [Section] {
        sheet.lines.filter(\.isHeading).compactMap { heading in
            let cards = sheet.group(of: heading.id).map(\.id).filter { positions[$0] != nil }
            let places = cards.compactMap { positions[$0] }
            guard let left = places.map(\.x).min(), let right = places.map(\.x).max(),
                  let top = places.map(\.y).min(), let bottom = cards.map({ positions[$0]!.y + (heights[$0] ?? cardHeight) }).max() else { return nil }
            return Section(
                id: heading.id, cards: cards, origin: CardPosition(x: (left + right) / 2, y: top - headerHeight),
                width: right - left + cardWidth + 2 * padding, height: bottom - top + headerHeight + padding
            )
        }
    }

    /// A free lane beside the card that a straight thread would run behind.
    public struct Detour: Hashable, Sendable { public var x: Double, top: Double, bottom: Double }

    public static func detour(from start: CardPosition, to end: CardPosition, around cards: [(place: CardPosition, height: Double)]) -> Detour? {
        guard end.y > start.y else { return nil }
        func across(_ card: (place: CardPosition, height: Double)) -> Double { start.x + (end.x - start.x) * (card.place.y + card.height / 2 - start.y) / (end.y - start.y) }
        let hit = cards.filter { $0.place.y > start.y && $0.place.y + $0.height < end.y }.sorted { $0.place.y < $1.place.y }
            .first { abs(across($0) - $0.place.x) < cardWidth / 2 + 8 }
        guard let hit else { return nil }
        let side = across(hit) < hit.place.x ? -1.0 : 1.0
        return Detour(x: hit.place.x + side * (cardWidth / 2 + 12), top: hit.place.y, bottom: hit.place.y + hit.height)
    }
}
