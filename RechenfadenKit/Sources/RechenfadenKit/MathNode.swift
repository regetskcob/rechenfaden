// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Daniel Bocksteger (@regetskcob), https://github.com/regetskcob

import Foundation

/// An expression the way it is written by hand: fractions instead of ÷, ⌈ ⌉ and ⌊ ⌋ for rounding up and down.
public indirect enum MathNode: Hashable, Sendable {
    /// A number, a source, a unit or a percent sign of the line.
    case atoms(Range<Int>)
    /// An operation, or a number the notation adds.
    case text(String)
    case row([MathNode])
    case fraction(MathNode, MathNode)
    case ceiling(MathNode), floor(MathNode), root(MathNode), brackets(MathNode), square(MathNode)
    /// A function by its name, with its values.
    case call(String, [MathNode])
    /// An operand that is still to be typed.
    case gap

    /// The pieces between which a long formula may wrap; each starts with its operation.
    public var clusters: [[MathNode]] {
        guard case .row(let items) = self else { return [[self]] }
        var result: [[MathNode]] = []
        func add(_ item: MathNode, starts: Bool) {
            if starts || result.isEmpty { result.append([item]) } else { result[result.count - 1].append(item) }
        }
        for item in items {
            if case .text(let text) = item { add(item, starts: text != "−" || result.last?.last.map { if case .text = $0 { false } else { true } } ?? true) }
            else if case .row = item { for (offset, part) in item.clusters.enumerated() { for (index, node) in part.enumerated() { add(node, starts: offset > 0 && index == 0) } } }
            else { add(item, starts: false) }
        }
        return result
    }

    /// `isPercent` tells whether a range of the atoms comes to a share: Fläche + 10 % is Fläche · (1 + 10 %).
    public static func node(for atoms: [Atom], isPercent: @escaping (Range<Int>) -> Bool) -> MathNode {
        Writer(atoms: atoms, isPercent: isPercent).sum(FormulaPart.parts(of: atoms)[...]).node
    }

    private struct Writer {
        let atoms: [Atom]
        let isPercent: (Range<Int>) -> Bool

        /// `isSum` when it needs brackets as a factor.
        func sum(_ clusters: ArraySlice<[FormulaPart]>) -> (node: MathNode, isSum: Bool) {
            var items: [MathNode] = [], terms = 0, product: MathNode?, sign: Operation?
            var begin = clusters.first?.first?.range.lowerBound ?? 0, productStart = begin

            func close(at end: Int) {
                guard let term = product ?? (sign == nil ? nil : .gap) else { return }
                if let sign, terms > 0 {
                    let signPlace = productStart - 1
                    if product != nil, isPercent(productStart..<end), !isPercent(begin..<signPlace) {
                        let left = terms > 1 ? MathNode.brackets(row(items)) : row(items)
                        items = [left, .text("·"), .brackets(row([.text("1"), .text(sign.rawValue), term]))]
                        terms = 1
                    } else { items += [.text(sign.rawValue), term]; terms += 1 }
                } else {
                    items += sign == nil ? [term] : [.text(sign!.rawValue), term]
                    terms += 1
                }
                product = nil; sign = nil
            }

            for cluster in clusters {
                guard let first = cluster.first else { continue }
                let start = first.range.lowerBound
                guard first.content == nil, case .operation(let operation) = atoms[start] else {
                    let value = operand(cluster[...])
                    product = product.map { row([$0, .text("·"), value]) } ?? value
                    if product == value { productStart = start }
                    continue
                }
                let rest = cluster.dropFirst()
                switch operation {
                case .add, .subtract:
                    close(at: start)
                    if items.isEmpty { begin = start }
                    sign = operation; productStart = start + 1
                    product = rest.isEmpty ? nil : operand(rest)
                case .multiply: product = row([product ?? .gap, .text("·"), operand(rest)])
                case .divide: product = .fraction(bare(product ?? .gap), bare(operand(rest)))
                }
            }
            close(at: clusters.last?.last?.range.upperBound ?? begin)
            return (items.isEmpty ? .gap : row(items), terms > 1)
        }

        private func operand(_ parts: ArraySlice<FormulaPart>) -> MathNode {
            guard let first = parts.first else { return .gap }
            let atom = atoms[first.range.lowerBound], rest = parts.dropFirst()
            if first.content == nil {
                switch atom {
                case .operation(let sign): return row([.text(sign.rawValue), operand(rest)])
                case .root: return .root(bare(operand(rest)))
                default: if atom.isFunction { return function(atom, [bare(operand(rest))]) }
                }
            }
            var result = MathNode.atoms(first.range), needsBrackets = false
            if let content = first.content {
                let inner = sum(content[...])
                if first.isFunction { result = function(atom, values(content)) } else {
                    result = inner.node
                    if case .row = inner.node { needsBrackets = !inner.isSum }
                    if case .fraction = inner.node { needsBrackets = true }
                    if inner.isSum { result = .brackets(inner.node) }
                }
            }
            for part in rest {
                if atoms[part.range.lowerBound] == .squared {
                    result = .square(needsBrackets ? .brackets(result) : result); needsBrackets = false
                } else { result = row([result, .atoms(part.range)]) }
            }
            return result
        }

        private func function(_ atom: Atom, _ values: [MathNode]) -> MathNode {
            if values.count == 1, atom == .roundUp { return .ceiling(values[0]) }
            if values.count == 1, atom == .roundDown { return .floor(values[0]) }
            return .call(atom.functionName ?? "", values)
        }

        /// The values of a function, parted at the semicolons.
        private func values(_ content: [[FormulaPart]]) -> [MathNode] {
            var groups: [[[FormulaPart]]] = [[]]
            for cluster in content {
                let ends = cluster.last.map { $0.content == nil && atoms[$0.range.lowerBound] == .separator } ?? false
                let parts = ends ? Array(cluster.dropLast()) : cluster
                if !parts.isEmpty { groups[groups.count - 1].append(parts) }
                if ends { groups.append([]) }
            }
            return groups.map { sum($0[...]).node }
        }

        /// Fraction bar, root and ⌈ ⌉ group by themselves.
        private func bare(_ node: MathNode) -> MathNode { if case .brackets(let inner) = node { inner } else { node } }

        private func row(_ items: [MathNode]) -> MathNode {
            let flat = items.flatMap { item -> [MathNode] in if case .row(let inner) = item { inner } else { [item] } }
            return flat.count == 1 ? flat[0] : .row(flat)
        }
    }
}
