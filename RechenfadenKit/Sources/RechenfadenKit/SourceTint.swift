// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Daniel Bocksteger (@regetskcob), https://github.com/regetskcob

import Foundation

/// The colors of lines that other lines use. Ten hues far apart, then the same ones in a deeper shade.
public enum SourceTint {
    /// Degrees, in an order in which neighbours differ clearly.
    static let hues = [212.0, 28, 280, 135, 355, 178, 48, 325, 82, 245]
    public static let count = hues.count * 2

    public static func hue(_ tint: Int) -> Double { hues[tint % hues.count] / 360 }
    public static func isDeep(_ tint: Int) -> Bool { tint / hues.count % 2 == 1 }

    static func distance(_ a: Int, _ b: Int) -> Double {
        let gap = abs(hues[a % hues.count] - hues[b % hues.count])
        return min(gap, 360 - gap) + (isDeep(a) == isDeep(b) ? 0 : 20)
    }
}

extension Sheet {
    /// Gives every line that others use a color of its own and leaves the ones already given alone.
    /// Colors only repeat once all are taken; lines in the same formula get hues far apart.
    public mutating func tintSources() {
        let formulas = lines.map { Set($0.references) }, used = Set(formulas.joined())
        guard lines.contains(where: { used.contains($0.id) && $0.tint == nil }) else { return }
        for row in lines.indices where lines[row].tint == nil && used.contains(lines[row].id) {
            let id = lines[row].id
            let together = formulas.filter { $0.contains(id) }.reduce(into: Set<UUID>()) { $0.formUnion($1) }
            let neighbours = lines.filter { together.contains($0.id) }.compactMap(\.tint)
            var uses = [Int](repeating: 0, count: SourceTint.count)
            for case let tint? in lines.map(\.tint) { uses[tint % SourceTint.count] += 1 }
            let least = uses.min() ?? 0
            let free = uses.indices.filter { uses[$0] == least }
            // The clear shades first.
            let choices = free.contains { !SourceTint.isDeep($0) } ? free.filter { !SourceTint.isDeep($0) } : free
            func room(_ tint: Int) -> Double { neighbours.map { SourceTint.distance($0, tint) }.min() ?? 360 }
            lines[row].tint = choices.reduce(choices[0]) { room($1) > room($0) ? $1 : $0 }
        }
    }
}
