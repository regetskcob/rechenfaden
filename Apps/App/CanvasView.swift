// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Daniel Bocksteger (@regetskcob), https://github.com/regetskcob

import SwiftUI
import RechenfadenKit

struct CanvasView: View {
    @Environment(AppModel.self) private var model
    let wide: Bool
    /// What the floating paper covers on the left.
    var leading = 0.0
    /// The buttons at the bottom stay clear of the cards.
    private let buttons = BarButtonStyle.height + 24

    private typealias L = CanvasLayout

    var body: some View {
        GeometryReader { frame in canvas(frame.size, frame.safeAreaInsets) }
            .overlay(alignment: .bottomTrailing) {
                VStack(alignment: .trailing, spacing: 0) {
                    if wide { TourCard(wide: true).padding(.horizontal, 14) }
                    controls
                }
            }
            .onAppear { if !wide { model.padOpen = false } }
            .onDisappear { model.padOpen = true }
    }

    private func canvas(_ size: CGSize, _ covered: EdgeInsets) -> some View {
        let zoom = model.canvasZoom, selection = model.editor.selection
        let usual = min(4, max(2, Int((size.width - leading - 16) / (L.cardWidth + L.gap))))
        // A very wide window has room for groups side by side at full size.
        let group = Double(usual) * (L.cardWidth + L.gap) + 56
        let normal = L.Grid(columns: usual, lanes: Int((size.width - leading) / group))
        let grid = zoom.isDragging ? zoom.grid ?? normal : zoom.fits ? L.fit(model.sheet, columns: usual, including: selection, heights: zoom.heights, width: size.width - leading, height: size.height - buttons).grid : zoom.grid ?? normal
        let positions = L.positions(for: model.sheet, columns: grid.columns, lanes: grid.lanes, including: selection, heights: zoom.heights)
        let extent = L.extent(of: positions, heights: zoom.heights)
        let cards = Dictionary(uniqueKeysWithValues: positions.map { ($0, CGRect(x: extent.width / 2 + $1.x - L.cardWidth / 2, y: $1.y, width: L.cardWidth, height: zoom.heights[$0] ?? L.cardHeight)) })
        // The smallest scale is about the cards as they lie now, "show all" may arrange them anew.
        let whole = min(1, (size.width - leading) / extent.width, (size.height - buttons) / extent.height)
        return ZoomCanvas(
            zoom: zoom, size: CGSize(width: extent.width, height: extent.height),
            insets: EdgeInsets(top: covered.top, leading: leading, bottom: covered.bottom + buttons, trailing: 0),
            hidesBar: wide, grid: grid, fitting: max(0.05, whole), cards: Array(cards.values),
            content: ChainView(grid: grid, middle: extent.width / 2, zoom: zoom).environment(model)
        )
        .id(model.sheet.id)
        .ignoresSafeArea(edges: .vertical)
        .onChange(of: selection) { reveal(cards[selection]) }
        .onChange(of: model.padOpen) { reveal(cards[selection]) }
    }

    private func reveal(_ card: CGRect?) {
        let zoom = model.canvasZoom
        guard let card, !zoom.isDragging, !zoom.fits else { return }
        Task {
            // Until the keypad has made room.
            try? await Task.sleep(for: .milliseconds(80))
            zoom.reveal(card)
        }
    }

    private var controls: some View {
        ViewThatFits(in: .horizontal) {
            buttonRow(short: false, switches: wide)
            buttonRow(short: true, switches: wide)
            buttonRow(short: true, switches: false)
        }
            .padding(14)
            // Only beside the paper.
            .padding(.leading, leading)
    }

    /// Short, only the most used button keeps its title.
    /// Without switches, one button changes between the two kinds of formulas.
    private func buttonRow(short: Bool, switches: Bool) -> some View {
        let zoom = model.canvasZoom
        return HStack(spacing: 6) {
            if switches {
                HStack(spacing: 0) {
                    formulaButton("Einfach", .simple)
                    formulaButton("Mathematisch", .math)
                }
                .background(.quaternary.opacity(0.6), in: .capsule)
                .accessibilityElement(children: .contain).accessibilityLabel("Formeln")
            } else {
                let math = model.formulas == .math
                Button(math ? "Einfache Formeln" : "Mathematische Formeln", systemImage: math ? "list.bullet.rectangle" : "function") { withAnimation(.snappy) { model.formulas = math ? .simple : .math } }
                    .labelStyle(.iconOnly).buttonStyle(BarButtonStyle(isIcon: true)).help(math ? "Einfache Formeln" : "Mathematische Formeln")
            }
            Button(zoom.fits ? "Originalgröße" : "Alles zeigen", systemImage: zoom.fits ? "1.magnifyingglass" : "arrow.down.right.and.arrow.up.left") {
                if zoom.fits { zoom.showOriginal() } else { zoom.showAll() }
            }
            .labelStyle(.iconOnly).buttonStyle(BarButtonStyle(isIcon: true)).help(zoom.fits ? "Originalgröße" : "Alles zeigen")
            if model.sheet.lines.contains(where: { $0.position != nil }) {
                titled(tidy, short: short).help("Ordnen")
            }
            titled(newGroup, short: short).help("Neue Gruppe")
            Button("Neue Zahl", systemImage: "plus") { model.edit { $0.appendLine() }; model.padOpen = true }.fixedSize()
        }
        .buttonStyle(BarButtonStyle())
        .padding(5)
        // Clear glass alone lets cards and threads shine through the titles.
        .background(Color(.systemBackground).opacity(0.7), in: .capsule)
        .glassEffect(.regular, in: .capsule)
    }

    private func formulaButton(_ title: String, _ style: FormulaStyle) -> some View {
        let isOn = model.formulas == style
        return Button(title) { withAnimation(.snappy) { model.formulas = style } }
            .fixedSize()
            .buttonStyle(BarButtonStyle(fill: isOn ? .selected : .none))
            .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

private extension CanvasView {
    @ViewBuilder func titled(_ button: some View, short: Bool) -> some View {
        if short { button.labelStyle(.iconOnly).buttonStyle(BarButtonStyle(isIcon: true)) } else { button.fixedSize() }
    }
    var tidy: some View { Button("Ordnen", systemImage: "rectangle.3.group") { withAnimation(.snappy) { model.edit { $0.tidy() } } } }
    var newGroup: some View { Button("Neue Gruppe", systemImage: "rectangle.badge.plus") { model.addGroup() } }
}

/// All buttons of the bar below the canvas: one height, and one least width for those with a title.
private struct BarButtonStyle: ButtonStyle {
    enum Fill { case none, plain, selected }
    var fill = Fill.plain
    var isIcon = false

    #if targetEnvironment(macCatalyst)
    static let height = 32.0, titleWidth = 132.0, font = Font.system(size: 13, weight: .medium)
    #else
    static let height = 44.0, titleWidth = 116.0, font = Font.subheadline.weight(.medium)
    #endif

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Self.font).lineLimit(1)
            .padding(.horizontal, isIcon ? 0 : 12)
            .frame(minWidth: isIcon ? Self.height : Self.titleWidth)
            .frame(height: Self.height)
            .background {
                switch fill {
                case .none: Color.clear
                case .plain: Capsule().fill(.quaternary.opacity(0.6))
                case .selected: Capsule().fill(Color(.systemBackground)).shadow(color: .black.opacity(0.15), radius: 2, y: 1)
                }
            }
            .contentShape(.capsule)
            .hoverEffect(.highlight)
            .opacity(configuration.isPressed ? 0.5 : 1)
    }
}

/// The cards, groups and threads at their original size. Lives inside the zooming scroll view.
private struct ChainView: View {
    @Environment(AppModel.self) private var model
    let grid: CanvasLayout.Grid
    /// The line that positions are measured from.
    let middle: Double
    let zoom: CanvasZoom

    @State private var dragStart: CardPosition?
    /// The thread being pulled from a card.
    @State private var pull: (source: UUID, end: CGPoint)?

    private typealias L = CanvasLayout

    var body: some View {
        let positions = L.positions(for: model.sheet, columns: grid.columns, lanes: grid.lanes, including: model.editor.selection, heights: zoom.heights)
        let sections = L.sections(for: model.sheet, positions: positions, heights: zoom.heights)
        let lines = model.sheet.lines.filter { positions[$0.id] != nil }
        ZStack(alignment: .topLeading) {
            ForEach(sections) { area($0, positions: positions, middle: middle) }
            // Threads lie above the group areas and must not take their taps.
            threads(positions, sections, middle: middle).allowsHitTesting(false)
            CardLayout {
                ForEach(lines) { line in
                    card(line, positions: positions, middle: middle)
                        .layoutValue(key: CardOrigin.self, value: origin(positions[line.id]!, middle))
                }
            }
            // Above all cards, or on small cards the touch would go to the card instead.
            ForEach(lines) { port($0, positions, middle, zoom.scale) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    /// Drags are measured on the screen.
    private func unscaled(_ offset: CGSize) -> CGSize { CGSize(width: offset.width / zoom.scale, height: offset.height / zoom.scale) }

    private func height(_ id: UUID) -> Double { zoom.heights[id] ?? L.cardHeight }

    private func hold() { zoom.grid = grid; zoom.isDragging = true }

    private func origin(_ p: CardPosition, _ middle: Double) -> CGPoint { CGPoint(x: middle + p.x - L.cardWidth / 2, y: p.y) }

    // MARK: Groups

    private func area(_ section: L.Section, positions: [UUID: CardPosition], middle: Double) -> some View {
        let heading = model.sheet.line(section.id)
        return VStack(spacing: 0) {
            HStack {
                // Still readable when the whole chain is in view.
                Text(heading?.name ?? "").font(.system(size: min(30, max(PaperSize.title, 11 / zoom.scale)), weight: .semibold)).lineLimit(1).minimumScaleFactor(0.5)
                Spacer()
                if let heading { GroupToggle(line: heading) }
            }
            .padding(.leading, 16).padding(.trailing, 4)
            .frame(height: 44)
            .contentShape(.rect)
            // Dragging the title moves the whole group.
            .gesture(CardDrag { phase in
                switch phase {
                case .began: hold(); groupStart = positions; dragSession += 1
                case .moved(let screen):
                    guard let start = groupStart else { return }
                    let offset = unscaled(screen)
                    model.edit(merge: "group-\(dragSession)") { editor in
                        for id in section.cards {
                            guard let from = start[id] else { continue }
                            editor.place(id, at: CardPosition(x: from.x + offset.width, y: max(44, from.y + offset.height)), layout: start)
                        }
                    }
                case .ended: groupStart = nil; zoom.isDragging = false
                }
            })
            #if targetEnvironment(macCatalyst)
            .contextMenu { SplitButton(heading: section.id) }
            #endif
            Spacer(minLength: 0)
        }
        .frame(width: section.width, height: section.height)
        .background(.tint.opacity(0.07), in: .rect(cornerRadius: 30))
        .overlay { RoundedRectangle(cornerRadius: 30).strokeBorder(.tint.opacity(0.22)) }
        .offset(x: middle + section.origin.x - section.width / 2, y: section.origin.y)
    }

    @State private var groupStart: [UUID: CardPosition]?

    // MARK: Cards

    private func card(_ line: Line, positions: [UUID: CardPosition], middle: Double) -> some View {
        let selected = line.id == model.editor.selection
        let aimed = pull.map { $0.source != line.id && target(at: $0.end, positions, middle) == line.id } ?? false
        let tint = model.tints[line.id]
        return VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 5) {
                SourceDot(line: line)
                Text(model.sheet.name(of: line.id)).font(.footnote).foregroundStyle(.secondary).lineLimit(1)
            }
            let origins = model.sheet.origins(of: line.id, among: Set(positions.keys))
            if origins == nil && model.evaluator.repeatsInput(line, in: model.sheet) {
                ConstantView(line: line, compact: true, font: .system(.title3, design: .rounded, weight: .semibold))
            } else {
                if let origins {
                    // The steps in between are folded away, so name what is in view.
                    Text(origins.isEmpty ? "Rechenweg eingeklappt" : "aus \(origins.map { model.sheet.name(of: $0.id) }.joined(separator: ", "))")
                        .font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                } else if model.formulas == .math, !line.atoms.isEmpty {
                    MathView(line: line).padding(.vertical, 3)
                } else {
                    ExpressionView(line: line, compact: true)
                }
                ResultView(line: line)
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 9)
        .padding(.bottom, 4)
        .frame(width: L.cardWidth, alignment: .leading)
        // Tall enough for the summary to keep a margin.
        .frame(minHeight: 72, alignment: .leading)
        // From far away only name and result count. The card keeps its size, so nothing moves while zooming.
        .opacity(isFar ? 0 : 1).allowsHitTesting(!isFar)
        .overlay { if isFar { summary(line) } }
        .onGeometryChange(for: Double.self) { $0.size.height } action: { if abs(height(line.id) - $0) > 0.5 { zoom.heights[line.id] = $0 } }
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: .rect(cornerRadius: 22))
        .overlay { RoundedRectangle(cornerRadius: 22).strokeBorder(selected || aimed ? Color.accentColor : tint ?? Color.primary.opacity(0.08), lineWidth: selected || aimed ? 2 : tint == nil ? 0.5 : 1.5) }
        .shadow(color: .black.opacity(0.08), radius: 8, y: 3)
        .contentShape(.rect(cornerRadius: 22))
        .onTapGesture { model.select(line.id, opensGroup: false) }
        .gesture(CardDrag(port: grip(height(line.id)), pull: { drag(from: line.id, to: $0, positions, middle) }) { phase in
            switch phase {
            case .began: hold(); dragStart = positions[line.id]; model.select(line.id, opensGroup: false); dragSession += 1
            case .moved(let screen):
                guard let start = dragStart else { return }
                let offset = unscaled(screen)
                model.edit(merge: "card-\(dragSession)") {
                    $0.place(line.id, at: CardPosition(x: start.x + offset.width, y: start.y + offset.height), layout: positions)
                }
            case .ended: dragStart = nil; zoom.isDragging = false
            }
        })
        // Its port lies above the card, but the card often gets the touch.
        .gesture(ThreadPull(region: grip(height(line.id))) { drag(from: line.id, to: $0, positions, middle) })
        .gesture(ThreadPull(pencilOnly: true) { drag(from: line.id, to: $0, positions, middle) })
        #if targetEnvironment(macCatalyst)
        .contextMenu { LineMenu(line: line) }
        #endif
    }

    private var isFar: Bool { zoom.scale < 0.5 }

    private func summary(_ line: Line) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(model.sheet.name(of: line.id)).font(.system(size: 19)).foregroundStyle(.secondary).lineLimit(height(line.id) > 100 ? 3 : 1).minimumScaleFactor(0.65)
            Text(model.evaluator.repeatsInput(line, in: model.sheet) ? model.sheet.expressionText(line.atoms) : model.evaluator.text(line.id)).font(.system(size: 25, weight: .semibold, design: .rounded)).lineLimit(1).minimumScaleFactor(0.5)
        }
        // The port reaches into the lower edge.
        .padding(.horizontal, 15).padding(.top, 8).padding(.bottom, 11)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    @State private var dragSession = 0

    /// The handle for pulling a thread. Its touch area keeps its size on the screen and lies mostly below the card.
    private func port(_ line: Line, _ positions: [UUID: CardPosition], _ middle: Double, _ zoom: Double) -> some View {
        let spot = positions[line.id] ?? CardPosition(x: 0, y: 0), above = 11 / zoom
        return Circle().fill(Color(uiColor: .secondarySystemGroupedBackground))
            .overlay { Circle().strokeBorder(line.id == model.editor.selection ? Color.accentColor : .secondary, lineWidth: 2) }
            .frame(width: 12, height: 12)
            .hoverEffect()
            .padding(.top, above - 6)
            .frame(width: 44 / zoom, height: 32 / zoom, alignment: .top)
            .contentShape(.rect)
            .gesture(ThreadPull { tip in
                guard let p = positions[line.id] else { return }
                if let tip {
                    pull = (line.id, CGPoint(x: middle + p.x - 22 / zoom + tip.x, y: p.y + height(line.id) - above + tip.y))
                } else { finishPull(positions, middle) }
            })
            .accessibilityHidden(true)
            .offset(x: middle + spot.x - 22 / zoom, y: spot.y + height(line.id) - above)
    }

    /// The part of a card, in its own coordinates, where a drag means the port.
    private func grip(_ height: Double) -> CGRect {
        CGRect(x: L.cardWidth / 2 - 22 / zoom.scale, y: height - 11 / zoom.scale, width: 44 / zoom.scale, height: 32 / zoom.scale)
    }

    /// `tip` is measured from the corner of the card.
    private func drag(from source: UUID, to tip: CGPoint?, _ positions: [UUID: CardPosition], _ middle: Double) {
        guard let position = positions[source] else { return }
        guard let tip else { return finishPull(positions, middle) }
        let corner = origin(position, middle)
        pull = (source, CGPoint(x: corner.x + tip.x, y: corner.y + tip.y))
    }

    private func finishPull(_ positions: [UUID: CardPosition], _ middle: Double) {
        if let pull, let target = target(at: pull.end, positions, middle), target != pull.source { model.join(pull.source, to: target) }
        pull = nil
    }

    private func target(at point: CGPoint, _ positions: [UUID: CardPosition], _ middle: Double) -> UUID? {
        positions.first { CGRect(origin: origin($0.value, middle), size: CGSize(width: L.cardWidth, height: height($0.key))).contains(point) }?.key
    }

    // MARK: Threads

    private func threads(_ positions: [UUID: CardPosition], _ sections: [L.Section], middle: Double) -> some View {
        let selection = model.editor.selection
        let up = model.sheet.sources(of: selection).union([selection]), down = model.sheet.dependents(of: selection).union([selection])
        let shown = Set(positions.keys)
        let home = Dictionary(sections.flatMap { s in s.cards.map { ($0, s) } }, uniquingKeysWith: { a, _ in a })
        // Plain paths: a `Canvas` this large gets cut off once the scroll view shrinks it.
        var resting = Path(), marked = Path(), pulled = Path()
        do {
            var entries = Set<[UUID]>()
            let obstacles = positions.map { (place: $1, height: height($0)) }
            for pass in [false, true] {
                for line in model.sheet.lines {
                    guard let end = positions[line.id] else { continue }
                    let sources = model.sheet.sources(of: line.id, among: shown).sorted { positions[$0]!.x < positions[$1]!.x }
                    for (index, source) in sources.enumerated() {
                        let start = positions[source]!
                        let lit = (down.contains(source) && down.contains(line.id)) || (up.contains(source) && up.contains(line.id))
                        guard lit == pass else { continue }
                        let shift = (Double(index) - Double(sources.count - 1) / 2) * 28
                        let from = CGPoint(x: middle + start.x, y: start.y + height(source))
                        var end = end, to = CGPoint(x: middle + end.x + shift, y: end.y)
                        // At rest a group takes one thread per source at its edge; a selection shows where it leads.
                        if !lit, let area = home[line.id], home[source]?.id != area.id {
                            guard entries.insert([source, area.id]).inserted else { continue }
                            end = area.origin
                            to = CGPoint(x: middle + area.origin.x + max(-area.width / 2 + 40, min(area.width / 2 - 40, (start.x - area.origin.x) / 2)), y: area.origin.y)
                        }
                        var path = Path()
                        path.move(to: from)
                        if let lane = L.detour(from: start, to: end, around: obstacles.filter { $0.place != start && $0.place != end }) {
                            let x = middle + lane.x
                            curve(&path, from, CGPoint(x: x, y: lane.top))
                            path.addLine(to: CGPoint(x: x, y: lane.bottom))
                            curve(&path, CGPoint(x: x, y: lane.bottom), to)
                        } else {
                            curve(&path, from, to)
                        }
                        if lit { marked.addPath(path) } else { resting.addPath(path) }
                    }
                }
            }
            if let pull, let start = positions[pull.source] {
                let from = CGPoint(x: middle + start.x, y: start.y + height(pull.source))
                pulled.move(to: from)
                curve(&pulled, from, pull.end)
            }
        }
        return ZStack(alignment: .topLeading) {
            resting.stroke(.secondary.opacity(0.35), lineWidth: 1)
            marked.stroke(Color.accentColor, lineWidth: 2)
            pulled.stroke(Color.accentColor, style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: [6, 5]))
        }
        .accessibilityHidden(true)
    }

    private func curve(_ path: inout Path, _ a: CGPoint, _ b: CGPoint) {
        let bend = max(16, abs(b.y - a.y) / 2)
        path.addCurve(to: b, control1: CGPoint(x: a.x, y: a.y + bend), control2: CGPoint(x: b.x, y: b.y - bend))
    }
}

private nonisolated struct CardOrigin: LayoutValueKey { static let defaultValue = CGPoint.zero }

/// Real frames for the cards, so touches and accessibility find them.
private nonisolated struct CardLayout: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize { proposal.replacingUnspecifiedDimensions() }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for view in subviews {
            let origin = view[CardOrigin.self]
            view.place(at: CGPoint(x: bounds.minX + origin.x, y: bounds.minY + origin.y), proposal: .unspecified)
        }
    }
}
