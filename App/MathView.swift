// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Daniel Bocksteger (@regetskcob), https://github.com/regetskcob

import SwiftUI
import RechenfadenKit

/// The formula of a card in mathematical notation. Gets smaller until it fits the card.
struct MathView: View {
    @Environment(AppModel.self) private var model
    let line: Line

    var body: some View {
        let atoms = line.atoms, evaluator = model.evaluator, sheet = model.sheet
        let node = MathNode.node(for: atoms) { evaluator.evaluate(Array(atoms[$0]), in: sheet).quantity?.isPercent == true }
        ViewThatFits(in: .horizontal) {
            ForEach([15, 13.5, 12, 10.5, 9, 8, 7, 6], id: \.self) { size in
                MathRows(width: CanvasLayout.cardWidth - 28) {
                    ForEach(Array(node.clusters.enumerated()), id: \.offset) { row($1) }
                }
                .font(.system(size: size, design: .serif))
                .environment(\.mathSize, size)
            }
        }
        .lineLimit(1)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(sheet.expressionText(atoms))
    }

    private func row(_ nodes: [MathNode]) -> some View {
        HStack(alignment: .mathAxis, spacing: 0) { ForEach(Array(nodes.enumerated()), id: \.offset) { view($1) } }.fixedSize()
    }

    // Erased, because nodes contain nodes.
    private func view(_ node: MathNode) -> AnyView {
        switch node {
        case .atoms(let range): AnyView(leaf(range))
        case .text(let text): AnyView(Text(text == "1" ? text : "\u{2009}\(text)\u{2009}"))
        case .row(let nodes): AnyView(row(nodes))
        case .fraction(let top, let bottom): AnyView(
            VStack(spacing: 2) {
                view(top)
                Rectangle().fill(.primary).frame(height: 0.8).alignmentGuide(.mathAxis) { $0[VerticalAlignment.center] }
                view(bottom)
            }
            .fixedSize()
            .padding(.horizontal, 2)
        )
        case .ceiling(let inner): AnyView(Fence(kind: .ceiling) { view(inner) })
        case .floor(let inner): AnyView(Fence(kind: .floor) { view(inner) })
        case .call(let name, let values): AnyView(HStack(alignment: .mathAxis, spacing: 0) {
            Text(name)
            Fence(kind: .round) {
                HStack(alignment: .mathAxis, spacing: 0) {
                    ForEach(Array(values.enumerated()), id: \.offset) { index, value in
                        if index > 0 { Text(";\u{2009}") }
                        view(value)
                    }
                }
            }
        })
        case .brackets(let inner): AnyView(Fence(kind: .round) { view(inner) })
        case .root(let inner): AnyView(Fence(kind: .root) { view(inner) })
        case .square(let inner): AnyView(HStack(alignment: .top, spacing: 0) { view(inner); Text("2").modifier(Raised()) })
        case .gap: AnyView(RoundedRectangle(cornerRadius: 2).strokeBorder(.secondary, style: StrokeStyle(lineWidth: 1, dash: [2, 2])).frame(width: 9, height: 11))
        }
    }

    @ViewBuilder private func leaf(_ range: Range<Int>) -> some View {
        let atom = line.atoms[range.lowerBound]
        if atom.isDigit { ExpressionView(line: line, compact: true, only: range) } else if let source = atom.referenced {
            Text(model.sheet.name(of: source)).italic()
                .foregroundStyle((model.sheet.line(source)?.color ?? .accentColor).mix(with: .primary, by: 0.35))
        } else if atom.imported != nil {
            Text("↗\u{2009}" + model.sheet.expressionText([atom])).italic().foregroundStyle(Color.accentColor.mix(with: .primary, by: 0.35))
        } else {
            Text(model.sheet.expressionText([atom]).replacingOccurrences(of: " ", with: "\u{2009}"))
        }
    }
}

private struct Raised: ViewModifier {
    @Environment(\.mathSize) private var size
    func body(content: Content) -> some View { content.font(.system(size: size * 0.7, design: .serif)) }
}

private extension EnvironmentValues { @Entry var mathSize = 14.0 }

private nonisolated extension VerticalAlignment {
    enum MathAxis: AlignmentID { static func defaultValue(in d: ViewDimensions) -> CGFloat { d[VerticalAlignment.center] } }
    /// The height of the fraction bar, where + and = sit too.
    static let mathAxis = VerticalAlignment(MathAxis.self)
}

/// Brackets as tall as what they hold.
private struct Fence<Content: View>: View {
    enum Kind { case ceiling, floor, round, root }
    let kind: Kind
    @ViewBuilder let content: Content
    @Environment(\.mathSize) private var size

    var body: some View {
        content
            .padding(.leading, size * (kind == .root ? 0.7 : 0.4)).padding(.trailing, size * (kind == .root ? 0.15 : 0.4))
            .padding(.top, kind == .round || kind == .floor ? 0 : 2).padding(.bottom, kind == .floor ? 2 : 0)
            .overlay { FenceShape(kind: kind, size: size).stroke(.primary, style: StrokeStyle(lineWidth: max(0.8, size / 14), lineCap: .round, lineJoin: .round)).allowsHitTesting(false) }
    }

    private nonisolated struct FenceShape: Shape {
        let kind: Kind, size: Double

        func path(in r: CGRect) -> Path {
            var p = Path()
            let near = size * 0.12, far = size * 0.32
            switch kind {
            case .ceiling:
                p.addLines([CGPoint(x: r.minX + far, y: r.minY), CGPoint(x: r.minX + near, y: r.minY), CGPoint(x: r.minX + near, y: r.maxY)])
                p.addLines([CGPoint(x: r.maxX - far, y: r.minY), CGPoint(x: r.maxX - near, y: r.minY), CGPoint(x: r.maxX - near, y: r.maxY)])
            case .floor:
                p.addLines([CGPoint(x: r.minX + far, y: r.maxY), CGPoint(x: r.minX + near, y: r.maxY), CGPoint(x: r.minX + near, y: r.minY)])
                p.addLines([CGPoint(x: r.maxX - far, y: r.maxY), CGPoint(x: r.maxX - near, y: r.maxY), CGPoint(x: r.maxX - near, y: r.minY)])
            case .round:
                p.move(to: CGPoint(x: r.minX + far, y: r.minY + 1))
                p.addQuadCurve(to: CGPoint(x: r.minX + far, y: r.maxY - 1), control: CGPoint(x: r.minX - near, y: r.midY))
                p.move(to: CGPoint(x: r.maxX - far, y: r.minY + 1))
                p.addQuadCurve(to: CGPoint(x: r.maxX - far, y: r.maxY - 1), control: CGPoint(x: r.maxX + near, y: r.midY))
            case .root:
                p.addLines([
                    CGPoint(x: r.minX + 1, y: r.midY + 1), CGPoint(x: r.minX + size * 0.2, y: r.midY), CGPoint(x: r.minX + size * 0.38, y: r.maxY - 1),
                    CGPoint(x: r.minX + size * 0.62, y: r.minY), CGPoint(x: r.maxX, y: r.minY),
                ])
            }
            return p
        }
    }
}

/// Rows of formula pieces, lined up at the fraction bars. Reports the width it really needs, so a smaller font can be tried.
private nonisolated struct MathRows: Layout {
    let width: CGFloat
    private let gap: CGFloat = 5

    private struct Row { var items: [(index: Int, x: CGFloat)] = []; var width: CGFloat = 0, above: CGFloat = 0, below: CGFloat = 0 }

    private func rows(_ subviews: Subviews) -> [Row] {
        var rows = [Row()]
        for index in subviews.indices {
            let d = subviews[index].dimensions(in: .unspecified), axis = d[VerticalAlignment.mathAxis]
            if rows[rows.count - 1].width + d.width > width + 0.5, !rows[rows.count - 1].items.isEmpty { rows.append(Row()) }
            rows[rows.count - 1].items.append((index, rows[rows.count - 1].width))
            rows[rows.count - 1].width += d.width
            rows[rows.count - 1].above = max(rows[rows.count - 1].above, axis)
            rows[rows.count - 1].below = max(rows[rows.count - 1].below, d.height - axis)
        }
        return rows
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = rows(subviews)
        return CGSize(width: rows.map(\.width).max() ?? 0, height: rows.map { $0.above + $0.below }.reduce(0, +) + CGFloat(rows.count - 1) * gap)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in rows(subviews) {
            for item in row.items {
                let axis = subviews[item.index].dimensions(in: .unspecified)[VerticalAlignment.mathAxis]
                subviews[item.index].place(at: CGPoint(x: bounds.minX + item.x, y: y + row.above - axis), proposal: .unspecified)
            }
            y += row.above + row.below + gap
        }
    }
}
