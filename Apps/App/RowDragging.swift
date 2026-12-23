// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Daniel Bocksteger (@regetskcob), https://github.com/regetskcob

import SwiftUI
import UniformTypeIdentifiers
import RechenfadenKit

extension UTType {
    /// Only for drags inside the app. Text fields and other apps do not take it.
    static let sheetLine = UTType(exportedAs: "de.kalkar-it.rechenfaden.line")
}

/// Where a line dragged through the list would land.
@Observable final class RowDrag {
    struct Landing: Equatable { let row: UUID, place: RowDrop }

    var landing: Landing?
    /// Where the rows are in the window: the list reaches below the title bar, the surface above it does not.
    /// They change with every bit of scrolling, so nothing redraws for them.
    @ObservationIgnored var frames: [UUID: CGRect] = [:]
    /// The pinned total. On its own, because its row in the list may leave only after this one has come.
    @ObservationIgnored var pinned: CGRect?
    @ObservationIgnored var visible = 0.0...0.0
    @ObservationIgnored var lastScroll = 0.0
}

/// A held line can be let go between two others to sort it, or on another one to link both like a thread does.
/// The list's own `onMove` only knows the gaps.
struct RowDragging: ViewModifier {
    @Environment(AppModel.self) private var model
    let line: Line
    let drag: RowDrag
    var pinned = false
    /// The last frame, for a row that comes back to the same place.
    @State private var frame: CGRect?

    private func keep(_ frame: CGRect?) { if pinned { drag.pinned = frame } else { drag.frames[line.id] = frame } }
    private var place: RowDrop? { drag.landing?.row == line.id ? drag.landing?.place : nil }

    func body(content: Content) -> some View {
        content
            // Lifted off the paper the row is a card already.
            .contentShape([.dragPreview, .contextMenuPreview], Self.card)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame = $0; keep($0) }
            .onAppear { if let frame { keep(frame) } }
            .onDisappear { keep(nil) }
            .overlay { if let place { mark(place).allowsHitTesting(false) } }
            .onDrag {
                // The list also asks the rows a drag passes over, so only the drag itself knows which line is held.
                let item = NSItemProvider(), name = Data(line.id.uuidString.utf8)
                item.registerDataRepresentation(forTypeIdentifier: UTType.sheetLine.identifier, visibility: .ownProcess) { $0(name, nil); return nil }
                item.suggestedName = line.id.uuidString
                return item
            } preview: { preview }
            .sensoryFeedback(.selection, trigger: place) { $1 == .onto }
            .accessibilityAction(named: "Nach oben bewegen") { shift(-1) }
            .accessibilityAction(named: "Nach unten bewegen") { shift(1) }
    }

    /// The held line as a card of its own, small enough to see the row below it.
    private var preview: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                SourceDot(line: line)
                Text(model.sheet.name(of: line.id)).font(.subheadline).foregroundStyle(.secondary)
            }
            Text(model.evaluator.text(line.id)).font(.title3.weight(.semibold)).monospacedDigit()
        }
        .lineLimit(1)
        .padding(.horizontal, 16).padding(.vertical, 12)
        .frame(minWidth: 170, maxWidth: 300, alignment: .leading)
        .fixedSize()
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: Self.card)
        .overlay { Self.card.strokeBorder(.separator, lineWidth: 0.5) }
        .contentShape(.dragPreview, Self.card)
    }

    private static let card = RoundedRectangle(cornerRadius: 16)

    @ViewBuilder private func mark(_ place: RowDrop) -> some View {
        switch place {
        case .before: Capsule().fill(.tint).frame(height: 3).frame(maxHeight: .infinity, alignment: .top)
        case .after: Capsule().fill(.tint).frame(height: 3).frame(maxHeight: .infinity, alignment: .bottom)
        case .onto:
            RoundedRectangle(cornerRadius: 12).fill(.tint.opacity(0.12))
                .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(.tint, lineWidth: 2) }
                .overlay(alignment: .topTrailing) {
                    Label("Verknüpfen", systemImage: "link").font(.caption.weight(.semibold)).foregroundStyle(Color(uiColor: .systemBackground))
                        .padding(.horizontal, 9).padding(.vertical, 4)
                        .background(.tint, in: .capsule).padding(6)
                }
                .padding(2)
        }
    }

    private func shift(_ step: Int) {
        let rows = model.sheet.scrollingLines
        guard let index = rows.firstIndex(where: { $0.id == line.id }), rows.indices.contains(index + step) else { return }
        model.edit { $0.move(line.id, step < 0 ? .before : .after, rows[index + step].id) }
    }
}

/// Takes what is let go over the paper. A list keeps drops from its rows and from the views around it,
/// so this lies above it, lets every touch through and only answers to drags.
struct RowLanding: UIViewRepresentable {
    let model: AppModel
    let drag: RowDrag
    let proxy: ScrollViewProxy

    func makeUIView(context: Context) -> Surface {
        let surface = Surface()
        surface.addInteraction(UIDropInteraction(delegate: surface))
        return surface
    }

    func updateUIView(_ surface: Surface, context: Context) { surface.target = self }

    final class Surface: UIView, UIDropInteractionDelegate {
        var target: RowLanding?

        override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
            // A drag has an event type of its own that UIKit does not name.
            switch event?.type {
            case .touches, .motion, .remoteControl, .presses, .scroll, .hover, .transform: nil
            default: super.hitTest(point, with: event)
            }
        }

        private func held(_ session: UIDropSession) -> UUID? { session.items.first?.itemProvider.suggestedName.flatMap(UUID.init) }
        private func place(_ session: UIDropSession) -> CGPoint { convert(session.location(in: self), to: nil) }

        func dropInteraction(_: UIDropInteraction, canHandle session: UIDropSession) -> Bool {
            session.hasItemsConforming(toTypeIdentifiers: [UTType.sheetLine.identifier])
        }

        func dropInteraction(_: UIDropInteraction, sessionDidUpdate session: UIDropSession) -> UIDropProposal {
            guard let target, let held = held(session) else { return UIDropProposal(operation: .cancel) }
            return UIDropProposal(operation: target.update(held, at: place(session), visible: convert(bounds, to: nil)) ? .move : .cancel)
        }

        func dropInteraction(_: UIDropInteraction, sessionDidExit _: UIDropSession) { target?.drag.landing = nil }
        func dropInteraction(_: UIDropInteraction, sessionDidEnd _: UIDropSession) { target?.drag.landing = nil }
        func dropInteraction(_: UIDropInteraction, performDrop session: UIDropSession) { if let held = held(session) { target?.perform(held, at: place(session)) } }
    }

    private var pinnedTop: Double { drag.pinned.map { Double($0.minY) } ?? drag.visible.upperBound }

    private func landing(of held: UUID, at point: CGPoint) -> RowDrag.Landing? {
        guard model.sheet.line(held) != nil else { return nil }
        let pinned = model.sheet.pinned
        // The pinned total lies above the lines that scroll.
        let under = model.sheet.scrollingLines.first { line in
            guard let frame = drag.frames[line.id] else { return false }
            return frame.minY <= point.y && point.y < frame.maxY
        }
        let row = point.y >= pinnedTop ? pinned : under?.id
        guard let row, row != held, let frame = row == pinned ? drag.pinned : drag.frames[row] else { return nil }
        return RowDrop.at(point.y - frame.minY, height: frame.height, links: model.sheet.canLink(held, to: row), sorts: held != pinned)
            .map { RowDrag.Landing(row: row, place: $0) }
    }

    /// Near the upper or lower edge the list moves on, one row at a time.
    private func scroll(at point: CGPoint) {
        let now = ProcessInfo.processInfo.systemUptime, step = point.y < drag.visible.lowerBound + 36 ? -1 : point.y > pinnedTop - 36 && point.y < pinnedTop ? 1 : 0
        guard step != 0, now - drag.lastScroll > 0.3 else { return }
        let rows = model.sheet.scrollingLines.map(\.id)
        let edge = step < 0 ? rows.firstIndex { (drag.frames[$0]?.minY ?? -.infinity) >= drag.visible.lowerBound - 1 } : rows.lastIndex { (drag.frames[$0]?.maxY ?? .infinity) <= pinnedTop + 1 }
        guard let edge, rows.indices.contains(edge + step) else { return }
        drag.lastScroll = now
        withAnimation(.linear(duration: 0.3)) { proxy.scrollTo(rows[edge + step], anchor: step < 0 ? .top : .bottom) }
    }

    /// Whether letting go here would do something.
    private func update(_ held: UUID, at point: CGPoint, visible: CGRect) -> Bool {
        drag.visible = visible.minY...visible.maxY
        scroll(at: point)
        let next = landing(of: held, at: point)
        if drag.landing != next { drag.landing = next }
        return next != nil
    }

    private func perform(_ held: UUID, at point: CGPoint) {
        guard let landing = landing(of: held, at: point) else { return }
        drag.landing = nil
        if landing.place == .onto { model.join(held, to: landing.row) } else {
            withAnimation(.snappy) { model.edit { $0.move(held, landing.place, landing.row) } }
        }
    }
}
