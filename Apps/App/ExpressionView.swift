// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Daniel Bocksteger (@regetskcob), https://github.com/regetskcob

import GameController
import SwiftUI
import RechenfadenKit

/// The expression of a line as separate pieces, drawn like a formula in Numbers: every source is a capsule in its own
/// color, brackets are shaded areas. Numbers can be turned, sources opened.
struct ExpressionView: View {
    @Environment(AppModel.self) private var model
    let line: Line
    var compact = false
    /// For a typed number that stands for its own result.
    var valueFont: Font?
    /// Stands at the right end of the last row if there is room.
    var result: AnyView?

    private var cursor: Int? { !compact && line.id == model.editor.selection ? model.editor.cursor : nil }
    private var font: Font { if let valueFont { valueFont } else { compact ? .system(.footnote, design: .rounded) : PaperSize.expression } }
    private var height: Double { compact ? 20 : PaperSize.token }
    private var padding: Double { compact ? 5 : PaperSize.tokenPadding }

    /// Only this number, in the font around it.
    var only: Range<Int>?

    var body: some View {
        if let only { number(only) } else { formula }
    }

    private var formula: some View {
        content(FormulaPart.parts(of: line.atoms), end: line.atoms.count, result: result)
            .font(font)
            .lineLimit(1)
            .frame(minHeight: compact ? 20 : PaperSize.line, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
            .coordinateSpace(.named(Self.space))
            .onPreferenceChange(Targets.self) { [$targets] in $targets.wrappedValue = $0 }
            .contentShape(.rect)
            .onTapGesture { point in
                model.select(line.id, cursor: compact ? nil : CursorTarget.position(at: point, in: targets), opensGroup: !compact)
            }
    }

    private static let space = "formula"
    @State private var targets: [CursorTarget] = []

    /// Reports where a piece sits, so a tap finds the nearest gap.
    private func target(_ before: Int, _ after: Int, inside: ClosedRange<Int>? = nil) -> some View {
        GeometryReader { Color.clear.preference(key: Targets.self, value: compact ? [] : [CursorTarget(frame: $0.frame(in: .named(Self.space)), before: before, after: after, inside: inside)]) }
    }

    private func content(_ clusters: [[FormulaPart]], end: Int, result: AnyView? = nil) -> some View {
        FormulaRows(line: height) {
            ForEach(Array(clusters.enumerated()), id: \.element.first?.id) { number, cluster in
                ForEach(cluster) { view(for: $0).layoutValue(key: Cluster.self, value: number) }
            }
            // An open bracket at the end shows the cursor itself.
            if cursor == end, end == 0 || !line.atoms[end - 1].isDigit, clusters.last?.last.map({ $0.content != nil && $0.contentEnd == end }) != true {
                CursorView().layoutValue(key: Cluster.self, value: max(0, clusters.count - 1))
            }
            if let result { result.lineLimit(3).layoutValue(key: Cluster.self, value: -1) }
        }
    }

    // Erased, because a bracket contains expressions again.
    private func view(for part: FormulaPart) -> AnyView {
        let index = part.range.lowerBound
        guard part.content != nil || !line.atoms[index].isDigit else {
            return AnyView(number(part.range).frame(height: valueFont == nil ? height : nil))
        }
        return AnyView(HStack(alignment: .top, spacing: 0) {
            if cursor == index, index == 0 || !line.atoms[index - 1].isDigit { CursorView().frame(height: height) }
            if let inner = part.content { block(part, inner) } else {
                view(for: line.atoms[index], at: index).frame(height: valueFont == nil ? height : nil)
            }
        })
    }

    /// A bracket. When it does not fit into one row, its content goes below the name, indented.
    private func block(_ part: FormulaPart, _ inner: [[FormulaPart]]) -> some View {
        let start = part.range.lowerBound
        return BlockLayout(padding: padding + 1, indent: compact ? 4 : padding + 6) {
            if part.isFunction {
                HStack(spacing: 0) {
                    Text(symbol(line.atoms[start])).fontWeight(.medium)
                    if cursor == start + 1 { CursorView() }
                }
                .padding(.leading, padding + 2).padding(.trailing, padding)
                .frame(height: height)
                .background(target(start, start + 2))
            }
            content(inner, end: part.contentEnd)
        }
        .background(Color.primary.opacity(0.07), in: .rect(cornerRadius: height / 2))
        .background(target(start, part.range.upperBound, inside: min(part.contentEnd, start + (part.isFunction ? 2 : 1))...part.contentEnd))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(part.isFunction ? symbol(line.atoms[start]) : "Klammer")
    }

    private func number(_ range: Range<Int>) -> some View {
        let active = model.knob?.line == line.id && model.knob?.start == range.lowerBound
        let split = cursor.flatMap { (range.lowerBound...range.upperBound).contains($0) ? $0 : nil }
        return HStack(spacing: 0) {
            if let split {
                Text(text(range.lowerBound..<split))
                CursorView()
                Text(text(split..<range.upperBound))
            } else {
                Text(text(range))
            }
        }
        .monospacedDigit()
        .overlay(alignment: .bottom) {
            Capsule().fill(active ? Color.accentColor : .secondary.opacity(0.5)).frame(height: active ? 2 : 1)
        }
        .background(target(range.lowerBound, range.upperBound))
        .contentShape(.rect.inset(by: -8))
        .onTapGesture(coordinateSpace: .named(Self.space)) { point in
            model.openKnob(line: line.id, at: range.lowerBound, cursor: digit(at: point, in: range), opensGroup: !compact)
        }
        .gesture(Pan(horizontalOnly: true, pencil: !compact) { phase in
            switch phase {
            case .began: model.openKnob(line: line.id, at: range.lowerBound, opensGroup: !compact); scrubStart = model.knobValue
            case .moved(let offset): model.turnKnob(to: scrubStart + (offset.width / 4).rounded() * (model.knob?.step ?? 0))
            case .ended: model.releaseKnob()
            }
        })
        .hoverEffect()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(text(range))
        .accessibilityHint("Wert verstellen")
        .accessibilityAdjustableAction { direction in
            model.openKnob(line: line.id, at: range.lowerBound, opensGroup: !compact)
            model.turnKnob(to: model.knobValue + (direction == .increment ? 1 : -1) * (model.knob?.step ?? 0))
            model.releaseKnob()
        }
    }

    @State private var scrubStart = 0.0

    /// With a keyboard at hand, the gap between two digits that was clicked. A finger alone always gets the end.
    private func digit(at point: CGPoint, in range: Range<Int>) -> Int? {
        #if targetEnvironment(macCatalyst)
        let hasKeyboard = true
        #else
        let hasKeyboard = GCKeyboard.coalesced != nil
        #endif
        guard !compact, hasKeyboard, let frame = targets.first(where: { $0.before == range.lowerBound && $0.after == range.upperBound && $0.inside == nil })?.frame else { return nil }
        return CursorTarget.digit(at: point.x, in: frame, of: range)
    }

    private func text(_ range: Range<Int>) -> String { model.sheet.expressionText(Array(line.atoms[range])) }

    @ViewBuilder private func view(for atom: Atom, at index: Int) -> some View {
        if let source = atom.referenced {
            SourceCapsule(name: model.sheet.name(of: source), tint: model.sheet.line(source)?.tint, height: height - 4, padding: padding)
                .background(target(index, index + 1))
        } else if let source = atom.imported {
            let entry = model.sheet.imported(source)
            SourceCapsule(name: (entry?.isGone == true ? "⚠︎ " : "↗ ") + symbol(atom), tint: nil, height: height - 4, padding: padding)
                .background(target(index, index + 1))
                .accessibilityLabel("\(symbol(atom)), aus einem anderen Blatt")
        } else {
            Text(atom.isOperation ? symbol(atom).trimmingCharacters(in: .whitespaces) : symbol(atom))
                .foregroundStyle(atom.isOperation ? .primary : .secondary)
                .padding(.horizontal, atom.isOperation ? padding * 0.7 : 0)
                .background(target(index, index + 1))
        }
    }

    private func symbol(_ atom: Atom) -> String { model.sheet.expressionText([atom]) }
}

/// Another line inside a formula.
private struct SourceCapsule: View {
    let name: String, tint: Int?, height: Double, padding: Double

    var body: some View {
        let color = tint.map(Color.init(source:)) ?? .accentColor, deep = tint.map(SourceTint.isDeep) ?? false
        Text(name).foregroundStyle(Color.primary).minimumScaleFactor(0.6)
            .padding(.horizontal, padding)
            .frame(height: height)
            .background(color.opacity(deep ? 0.36 : 0.17), in: .capsule)
            .overlay { Capsule().strokeBorder(color.opacity(deep ? 0.9 : 0.7), lineWidth: 1) }
            .padding(.horizontal, 1)
            .contentShape(.rect)
    }
}

extension Color {
    init(source tint: Int) {
        let deep = SourceTint.isDeep(tint)
        self.init(hue: SourceTint.hue(tint), saturation: deep ? 0.75 : 0.82, brightness: deep ? 0.6 : 0.92)
    }
}

extension Line {
    /// The color this line has in every formula.
    var color: Color? { tint.map(Color.init(source:)) }
}

/// Ties a line to its capsules in the formulas.
struct SourceDot: View {
    let line: Line
    var body: some View {
        if let color = line.color { Circle().fill(color).frame(width: 6, height: 6).accessibilityHidden(true) }
    }
}

private struct CursorView: View {
    @State private var visible = true
    var body: some View {
        Capsule().fill(Color.accentColor).frame(width: PaperSize.cursor < 20 ? 1.5 : 2, height: PaperSize.cursor).opacity(visible ? 1 : 0.15)
            .onAppear { withAnimation(.easeInOut(duration: 0.55).repeatForever()) { visible = false } }
            .accessibilityHidden(true)
    }
}

private nonisolated struct Targets: PreferenceKey {
    static let defaultValue: [CursorTarget] = []
    static func reduce(value: inout [CursorTarget], nextValue: () -> [CursorTarget]) { value += nextValue() }
}

private nonisolated struct Cluster: LayoutValueKey { static let defaultValue = 0 }

/// Rows of parts. Parts of one cluster stay together; a bracket too wide for a row of its own gets narrower and taller.
private nonisolated struct FormulaRows: Layout {
    /// Height of a plain row.
    let line: CGFloat
    private let gap: CGFloat = 3

    private struct Item { var index: Int, size: CGSize }
    private struct Row { var items: [Item] = []; var width: CGFloat = 0; var height: CGFloat = 0 }

    /// The rows, and the result with the vertical middle it gets.
    private struct Plan { var rows: [Row], height: CGFloat, result: CGSize? = nil, middle: CGFloat = 0 }

    private func plan(_ width: CGFloat, _ all: Subviews) -> Plan {
        guard let result = all.last, result[Cluster.self] == -1 else { return stacked(rows(in: width, all[...])) }
        let parts = all[..<(all.count - 1)], size = result.sizeThatFits(.init(width: min(170, width), height: nil))
        guard size.width > 0 else { return stacked(rows(in: width, parts)) }
        func complete(_ rows: [Row]) -> Plan {
            var plan = stacked(rows)
            plan.result = size
            let last = rows.last ?? Row()
            if last.width + 10 + size.width <= width + 0.5 {
                // Beside the last plain row.
                plan.middle = max(size.height / 2, plan.height - min(last.height, line) / 2)
                plan.height = max(plan.height, plan.middle + size.height / 2)
            } else {
                plan.height += size.height + 1
                plan.middle = plan.height - size.height / 2
            }
            return plan
        }
        let full = complete(rows(in: width, parts)), narrow = complete(rows(in: max(40, width - size.width - 10), parts))
        return narrow.height < full.height ? narrow : full
    }

    private func stacked(_ rows: [Row]) -> Plan {
        Plan(rows: rows, height: rows.map(\.height).reduce(0, +) + CGFloat(max(0, rows.count - 1)) * gap)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity, plan = plan(width, subviews)
        return CGSize(width: plan.result != nil && width.isFinite ? width : plan.rows.map(\.width).max() ?? 0, height: plan.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let plan = plan(bounds.width, subviews)
        if let size = plan.result { subviews.last?.place(at: CGPoint(x: bounds.maxX, y: bounds.minY + plan.middle), anchor: .trailing, proposal: .init(size)) }
        // A single row lines up with a taller result.
        var y = bounds.minY + (plan.result != nil && plan.rows.count == 1 && plan.rows[0].height <= line && plan.middle < line ? plan.middle - plan.rows[0].height / 2 : 0)
        for row in plan.rows {
            var x = bounds.minX, passedBlock = false
            for item in row.items {
                // What precedes a tall block belongs to its first row, what follows to its last.
                let isBlock = item.size.height > line * 1.5
                let top = isBlock || row.height <= line * 1.5 ? (row.height - item.size.height) / 2
                    : passedBlock ? row.height - (line + item.size.height) / 2 : (line - item.size.height) / 2
                subviews[item.index].place(at: CGPoint(x: x, y: y + top), proposal: .init(item.size))
                x += item.size.width
                passedBlock = passedBlock || isBlock
            }
            y += row.height + gap
        }
    }

    private func rows(in width: CGFloat, _ subviews: Subviews.SubSequence) -> [Row] {
        var rows = [Row()], next = subviews.startIndex
        while next < subviews.endIndex {
            let cluster = subviews[next][Cluster.self]
            var items: [Item] = []
            while next < subviews.endIndex, subviews[next][Cluster.self] == cluster {
                items.append(Item(index: next, size: subviews[next].sizeThatFits(.unspecified)))
                next += 1
            }
            var total = items.map(\.size.width).reduce(0, +)
            // Half a point of slack: the measured width is rounded when it comes back as bounds.
            if rows[rows.count - 1].width + total > width + 0.5, !rows[rows.count - 1].items.isEmpty { rows.append(Row()) }
            if total > width + 0.5, let widest = items.indices.max(by: { items[$0].size.width < items[$1].size.width }) {
                let room = max(20, width - total + items[widest].size.width)
                items[widest].size = subviews[items[widest].index].sizeThatFits(.init(width: room, height: nil))
                total = items.map(\.size.width).reduce(0, +)
            }
            rows[rows.count - 1].items += items
            rows[rows.count - 1].width += total
            rows[rows.count - 1].height = max(rows[rows.count - 1].height, items.map(\.size.height).max() ?? 0)
        }
        return rows
    }
}

/// A bracket: an optional name and the content, side by side or, for lack of width, one below the other.
private nonisolated struct BlockLayout: Layout {
    let padding: CGFloat, indent: CGFloat
    private let edge: CGFloat = 4

    private struct Plan { var size: CGSize, content: CGRect, header: CGSize }

    private func plan(_ width: CGFloat, _ subviews: Subviews) -> Plan {
        guard let content = subviews.last else { return Plan(size: .zero, content: .zero, header: .zero) }
        let header = subviews.count > 1 ? subviews[0].sizeThatFits(.unspecified) : .zero, named = subviews.count > 1
        let ideal = content.sizeThatFits(.unspecified), lead = named ? header.width : padding
        if lead + ideal.width + padding <= width + 0.5 {
            let height = max(header.height, ideal.height)
            return Plan(size: CGSize(width: lead + ideal.width + padding, height: height), content: CGRect(origin: CGPoint(x: lead, y: (height - ideal.height) / 2), size: ideal), header: header)
        }
        let left = named ? indent : padding, top = named ? header.height : edge
        let inner = content.sizeThatFits(.init(width: max(20, width - left - padding), height: nil))
        return Plan(size: CGSize(width: max(header.width, left + inner.width + padding), height: top + inner.height + edge), content: CGRect(origin: CGPoint(x: left, y: top), size: inner), header: header)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize { plan(proposal.width ?? .infinity, subviews).size }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let plan = plan(bounds.width, subviews)
        if subviews.count > 1 { subviews[0].place(at: bounds.origin, proposal: .init(plan.header)) }
        subviews.last?.place(at: CGPoint(x: bounds.minX + plan.content.minX, y: bounds.minY + plan.content.minY), proposal: .init(plan.content.size))
    }
}
