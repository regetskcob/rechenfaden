// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Daniel Bocksteger (@regetskcob), https://github.com/regetskcob

import SwiftUI
import RechenfadenKit

struct PaperView: View {
    @Environment(AppModel.self) private var model
    @FocusState private var naming: UUID?
    /// A glass card above the canvas, only as tall as its content.
    var floating = false
    @State private var content = 0.0
    @State private var drag = RowDrag()
    private let corner = 20.0

    var body: some View {
        ScrollViewReader { proxy in
            sized(list)
                .overlay { RowLanding(model: model, drag: drag, proxy: proxy) }
                .onChange(of: model.editor.selection, initial: true) { reveal(proxy) }
                .onChange(of: model.knob == nil) { reveal(proxy) }
                .onChange(of: model.tourPointer) {
                    guard let line = model.tour?.step?.line(in: model.sheet) else { return }
                    withAnimation { proxy.scrollTo(line, anchor: .center) }
                }
                // The paper may only just have appeared.
                .task {
                    guard let line = model.tour?.step?.line(in: model.sheet), model.tour?.sheet == model.sheet.id else { return }
                    try? await Task.sleep(for: .milliseconds(250))
                    withAnimation { proxy.scrollTo(line, anchor: .center) }
                }
                .onChange(of: model.sheet.id) { reveal(proxy) }
                // The keyboard takes longer than the panel to come and go.
                .onChange(of: model.textEntry == nil) { reveal(proxy, after: 450) }
                // Pinning the total takes room from the list.
                .onChange(of: model.sheet.pinned) { reveal(proxy) }
                .onChange(of: naming) {
                    model.isNaming = naming != nil
                    if let naming, naming != model.editor.selection { model.edit { $0.select(naming) } }
                }
                // A click into a calculation, or a jump to another line, ends the typing of a name.
                .onChange(of: model.keyRequests) { naming = nil }
                .onChange(of: model.editor.selection) { if naming != model.editor.selection, model.headingToName == nil { naming = nil } }
                .onDisappear { model.isNaming = false }
                .task(id: model.headingToName) {
                    guard let id = model.headingToName else { return }
                    // The row has to be on screen before it can take the focus.
                    try? await Task.sleep(for: .milliseconds(350))
                    guard !Task.isCancelled else { return }
                    naming = id
                }
                .onReceive(NotificationCenter.default.publisher(for: UITextField.textDidBeginEditingNotification)) { note in
                    guard model.headingToName != nil else { return }
                    model.headingToName = nil
                    // Typing replaces the placeholder name.
                    (note.object as? UITextField)?.selectAll(nil)
                }
        }
    }

    private var list: some View {
        let lines = model.sheet.scrollingLines
        return List {
            ForEach(lines) { line in
                LineRow(line: line, naming: $naming)
                    .padding(.horizontal, PaperSize.side).padding(.vertical, PaperSize.above)
                    .contentShape(.rect)
                    .modifier(RowDragging(line: line, drag: drag))
                    .id(line.id)
                    // The whole row takes drops, so it brings its own margins.
                    .listRowInsets(EdgeInsets())
                    .alignmentGuide(.listRowSeparatorLeading) { _ in CGFloat(PaperSize.side) }
                    .alignmentGuide(.listRowSeparatorTrailing) { $0.width - PaperSize.side }
                    .listRowBackground(rowBackground(line, first: line.id == lines.first?.id, last: line.id == lines.last?.id))
                    .listRowSeparator(line.id == lines.last?.id ? .hidden : .automatic, edges: .bottom)
                    .listRowSeparator(floating && line.id == lines.first?.id ? .hidden : .automatic, edges: .top)
                    .swipeActions { Button("Löschen", systemImage: "trash", role: .destructive) { model.edit { $0.delete(line.id) } } }
                    .lineContextMenu(line)
            }
        }
        .scrollContentBackground(.hidden)
        .environment(\.defaultMinListRowHeight, 10)
    }

    @ViewBuilder private func sized(_ list: some View) -> some View {
        if floating {
            VStack(spacing: 0) {
                list.listStyle(.plain)
                    .contentMargins(.vertical, 6, for: .scrollContent)
                    .scrollEdgeEffectHidden()
                    .scrollBounceBehavior(.basedOnSize)
                    .onScrollGeometryChange(for: Double.self) { $0.contentSize.height + $0.contentInsets.top + $0.contentInsets.bottom } action: { content = $1 }
                    .frame(maxHeight: max(80, content))
                if let total = model.sheet.pinnedLine {
                    Divider()
                    pinnedRow(total)
                }
            }
                .background(Color(uiColor: .secondarySystemGroupedBackground).opacity(0.6))
                .clipShape(.rect(cornerRadius: corner))
                .glassEffect(.regular, in: .rect(cornerRadius: corner))
        } else {
            list.listStyle(.insetGrouped)
                .contentMargins(.top, 8, for: .scrollContent)
                #if targetEnvironment(macCatalyst)
                // The list's own margins come out uneven here, so the space is outside of it.
                .contentMargins(.horizontal, 0, for: .scrollContent)
                .padding(.horizontal, 10)
                #endif
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    if let total = model.sheet.pinnedLine {
                        pinnedRow(total)
                            .background(Color(uiColor: .secondarySystemGroupedBackground), in: .rect(cornerRadius: corner))
                            .clipShape(.rect(cornerRadius: corner))
                            .shadow(color: .black.opacity(0.12), radius: 8, y: 2)
                            .padding(.horizontal, 16).padding(.bottom, 8)
                    }
                }
        }
    }

    private func pinnedRow(_ line: Line) -> some View {
        LineRow(line: line, naming: $naming)
            .padding(.horizontal, PaperSize.side).padding(.vertical, PaperSize.above + 2)
            .background { if line.id == model.editor.selection { Color.accentColor.opacity(0.10) } else if let tint = model.tints[line.id] { tint.opacity(0.13) } }
            .contentShape(.rect)
            .modifier(RowDragging(line: line, drag: drag, pinned: true))
            .lineContextMenu(line)
    }

    private func rowBackground(_ line: Line, first: Bool, last: Bool) -> some View {
        #if targetEnvironment(macCatalyst)
        // Without margins of its own the list no longer rounds its corners.
        let top = first && !floating ? 12.0 : 0, bottom = last && !floating ? 12.0 : 0
        let shape = UnevenRoundedRectangle(topLeadingRadius: top, bottomLeadingRadius: bottom, bottomTrailingRadius: bottom, topTrailingRadius: top)
        #else
        let shape = Rectangle()
        #endif
        return shape.fill(floating ? .clear : Color(uiColor: .secondarySystemGroupedBackground).opacity(0.86))
            .overlay { if line.id == model.editor.selection { shape.fill(Color.accentColor.opacity(0.10)) } else if let tint = model.tints[line.id] { shape.fill(tint.opacity(0.13)) } }
    }

    private func reveal(_ proxy: ScrollViewProxy, after delay: Int = 80) {
        // The panel changes its height in the same update; scroll once it has settled.
        Task {
            try? await Task.sleep(for: .milliseconds(delay))
            withAnimation { proxy.scrollTo(model.editor.selection) }
        }
    }
}

private extension View {
    /// On the Mac a right click opens the menu. Under a finger it would open while the row is held to drag it,
    /// right where the row is dragged to, and letting go would choose from it. There the selected row has a button.
    @ViewBuilder func lineContextMenu(_ line: Line) -> some View {
        #if targetEnvironment(macCatalyst)
        contextMenu { LineMenu(line: line) }
        #else
        self
        #endif
    }
}

private struct LineMenuButton: View {
    let line: Line

    var body: some View {
        Menu { LineMenu(line: line) } label: {
            Image(systemName: "ellipsis").font(.body.weight(.semibold)).foregroundStyle(.tint)
                .frame(width: 44, height: 40, alignment: .trailing).contentShape(.rect)
        }
        .buttonStyle(.plain)
        // Selecting a row must not make it taller.
        .padding(.vertical, -14)
        .accessibilityLabel("Zeile bearbeiten")
    }
}

struct LineMenu: View {
    @Environment(AppModel.self) private var model
    let line: Line

    var body: some View {
        let result = model.evaluator.text(line.id)
        if !result.isEmpty {
            Button("Mit Ergebnis weiterrechnen", systemImage: "arrow.turn.down.right") { model.edit { $0.use(line.id) } }
            Button("Ergebnis kopieren", systemImage: "doc.on.doc") { UIPasteboard.general.string = result }
        }
        LinkMenu(line: line)
        UnitMenu(line: line)
        if !line.isHeading {
            Button("Neue Gruppe ab hier", systemImage: "rectangle.badge.plus") { model.addGroup(at: line.id) }
        }
        if !line.references.isEmpty {
            Menu("Verweise", systemImage: "link") {
                ForEach(line.references, id: \.self) { source in
                    Menu(model.sheet.name(of: source)) {
                        Button("Anzeigen", systemImage: "arrow.up") { model.select(source) }
                        Button("Verweis lösen", systemImage: "link.badge.plus") {
                            if let index = line.atoms.firstIndex(of: .reference(source)) { model.edit { $0.unlink(line: line.id, at: index) } }
                        }
                    }
                }
            }
        }
        ForEach(line.imports.compactMap(model.sheet.imported)) { entry in
            Menu(entry.name, systemImage: "arrow.up.forward.square") {
                if entry.isGone { Text("Quelle gelöscht, der letzte Wert bleibt") } else {
                    Button("Blatt öffnen", systemImage: "doc") { model.open(entry.sheet); if let source = entry.line { model.select(source) } }
                }
                Button("Als festen Wert übernehmen", systemImage: "number") {
                    if let index = line.atoms.firstIndex(of: .external(entry.id)) { model.edit { $0.unlink(line: line.id, at: index) } }
                }
            }
        }
        if line.id == model.sheet.pinned || model.sheet.pinnedLine == nil && line.id == model.sheet.lastLine?.id { PinButton() }
        SplitButton(heading: line.id)
        Button("Duplizieren", systemImage: "plus.square.on.square") { model.edit { $0.duplicate(line.id) } }
        Button("Löschen", systemImage: "trash", role: .destructive) { model.edit { $0.delete(line.id) } }
    }
}

/// The same as dragging the line onto another one.
struct LinkMenu: View {
    @Environment(AppModel.self) private var model
    let line: Line

    var body: some View {
        let targets = model.sheet.lines.filter { !$0.isBlank && model.sheet.canLink(line.id, to: $0.id) }
        if !targets.isEmpty {
            Menu("Verknüpfen mit", systemImage: "point.topleft.down.to.point.bottomright.curvepath") {
                ForEach(targets) { target in Button(model.sheet.name(of: target.id)) { model.join(line.id, to: target.id) } }
            }
        }
    }
}

/// The unit a result is shown in. The calculation does not change.
struct UnitMenu: View {
    @Environment(AppModel.self) private var model
    let line: Line

    var body: some View {
        let choices = model.evaluator.result(line.id).quantity?.unitChoices ?? []
        if !choices.isEmpty {
            Menu("Ergebnis in …", systemImage: "ruler") {
                Picker("Einheit", selection: Binding(get: { line.unit.flatMap { choices.contains($0) ? $0 : nil } }, set: { unit in model.edit { $0.setUnit(unit, of: line.id) } })) {
                    Text("Automatisch").tag(String?.none)
                    ForEach(choices, id: \.self) { Text($0).tag(Optional($0)) }
                }
                .pickerStyle(.inline).labelsHidden()
            }
        }
    }
}

struct LineRow: View {
    @Environment(AppModel.self) private var model
    let line: Line
    var naming: FocusState<UUID?>.Binding
    /// The name has been tapped and takes the focus next.
    @State private var opensName = false

    var body: some View {
        let selected = line.id == model.editor.selection
        let heading = line.isHeading && !selected
        VStack(alignment: .leading, spacing: PaperSize.spacing) {
            HStack(spacing: 5) {
                SourceDot(line: line)
                name(heading: heading)
                if line.isHeading { GroupToggle(line: line, size: PaperSize.toggle) }
                #if !targetEnvironment(macCatalyst)
                if selected { LineMenuButton(line: line) }
                #endif
            }
            if line.isHeading && line.isCollapsed {
                OutcomeTiles(lines: model.sheet.outcomes(of: line.id))
            } else if !heading {
                if model.evaluator.repeatsInput(line, in: model.sheet) {
                    ConstantView(line: line).frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    ExpressionView(line: line, result: AnyView(ResultView(line: line, font: PaperSize.result)))
                }
            }
        }
        .contentShape(.rect)
        .onTapGesture { naming.wrappedValue = nil; model.select(line.id) }
    }

    private func name(heading: Bool) -> some View {
            TextField(model.sheet.name(of: line.id), text: Binding(
                get: { line.name },
                set: { name in model.edit(merge: "name-\(line.id)", keepsKnob: true) { $0.rename(line.id, to: name) } }
            ))
            .textFieldStyle(.plain)
            .font(heading ? PaperSize.heading : PaperSize.name)
            .foregroundStyle(heading ? .primary : .secondary)
            .focused(naming, equals: line.id)
            // Held down, a text field shows its magnifier. Until it is being edited, that belongs to dragging the row.
            // A field that takes no touches takes no focus either, so it has to open first.
            .allowsHitTesting(opensName || naming.wrappedValue == line.id || model.headingToName == line.id)
            .overlay { if naming.wrappedValue != line.id { Color.clear.contentShape(.rect).onTapGesture { opensName = true } } }
            .accessibilityAction { opensName = true }
            .task(id: opensName) {
                guard opensName else { return }
                try? await Task.sleep(for: .milliseconds(30))
                naming.wrappedValue = line.id
                opensName = false
            }
            .submitLabel(.done)
            .onSubmit { naming.wrappedValue = nil; if line.isHeading { model.edit { $0.enterGroup() } } }
            .accessibilityLabel("Name der Zeile")
    }
}

/// Keeps the total in view while the lines above it scroll.
struct PinButton: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let isPinned = model.sheet.pinnedLine != nil
        Button(isPinned ? "Letzte Zeile lösen" : "Letzte Zeile fixieren", systemImage: isPinned ? "pin.slash" : "pin") {
            withAnimation(.snappy) { model.edit { $0.togglePin() } }
        }
        .disabled(!isPinned && model.sheet.lastLine == nil)
    }
}

/// Separates the steps in between from what a group comes to.
struct SplitButton: View {
    @Environment(AppModel.self) private var model
    let heading: UUID

    var body: some View {
        if !model.sheet.helpers(of: heading).isEmpty {
            Button("Hilfsrechnungen abtrennen", systemImage: "rectangle.split.1x2") { model.splitHelpers(of: heading) }
        }
    }
}

struct GroupToggle: View {
    @Environment(AppModel.self) private var model
    let line: Line
    var size = CGSize(width: 44, height: 36)

    var body: some View {
        Button { withAnimation(.snappy) { model.edit { $0.toggleGroup(line.id) } } } label: {
            Image(systemName: "chevron.right").rotationEffect(.degrees(line.isCollapsed ? 0 : 90))
                .font(size.height < 30 ? .footnote.weight(.semibold) : .body.weight(.semibold)).foregroundStyle(.tint)
                .frame(width: size.width, height: size.height).contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(line.isCollapsed ? "Gruppe aufklappen" : "Gruppe zuklappen")
    }
}

/// What a collapsed group comes to, readable at a glance.
private struct OutcomeTiles: View {
    @Environment(AppModel.self) private var model
    let lines: [Line]

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: PaperSize.tile), spacing: PaperSize.side * 0.6)], spacing: PaperSize.side * 0.6) {
            ForEach(lines) { line in
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 5) {
                        SourceDot(line: line)
                        Text(model.sheet.name(of: line.id)).font(PaperSize.name).foregroundStyle(.secondary).lineLimit(1)
                    }
                    ResultView(line: line, font: PaperSize.result)
                }
                .frame(maxWidth: .infinity, minHeight: PaperSize.tileHeight, alignment: .leading)
                .padding(.horizontal, PaperSize.side * 0.75).padding(.vertical, PaperSize.above)
                .background(.tint.opacity(0.08), in: .rect(cornerRadius: PaperSize.tileCorner))
                .overlay { if line.id == model.editor.selection { RoundedRectangle(cornerRadius: PaperSize.tileCorner).strokeBorder(.tint, lineWidth: 1.5) } }
            }
        }
        .padding(.vertical, 4)
    }
}

/// A typed number, shown once: to turn and edit, or to tap while another line waits for a value.
struct ConstantView: View {
    @Environment(AppModel.self) private var model
    let line: Line
    var compact = false
    var font = PaperSize.expression

    var body: some View {
        if model.editor.awaitsOperand && line.id != model.editor.selection {
            ResultView(line: line, font: font).frame(minHeight: compact ? 0 : PaperSize.line)
        } else {
            ExpressionView(line: line, compact: compact, valueFont: font)
        }
    }
}

struct ResultView: View {
    @Environment(AppModel.self) private var model
    let line: Line
    var font = Font.system(.title3, design: .rounded, weight: .semibold)

    var body: some View {
        let outcome = model.evaluator.result(line.id), text = model.evaluator.text(line.id)
        if let error = outcome.error {
            Label(error, systemImage: "exclamationmark.triangle.fill")
                .font(.footnote).foregroundStyle(.red).multilineTextAlignment(.trailing)
                .frame(maxWidth: 170, alignment: .trailing)
        } else if !text.isEmpty {
            // With a gap to fill, every other result is something to tap.
            let offered = model.editor.awaitsOperand && line.id != model.editor.selection
            Button { model.edit { $0.use(line.id) } } label: {
                Text(text)
                    .font(font).monospacedDigit()
                    .underline(offered, pattern: .dot, color: .secondary)
                    .foregroundStyle(highlighted ? Color.accentColor : .primary)
                    .contentTransition(.numericText())
                    .lineLimit(1).minimumScaleFactor(0.6)
            }
            .buttonStyle(.plain)
            .hoverEffect()
            .accessibilityLabel("Ergebnis \(text)")
            .accessibilityHint("Mit diesem Ergebnis weiterrechnen")
        }
    }

    /// While a number is turned, everything that moves with it lights up.
    private var highlighted: Bool { model.knob.map { model.sheet.dependents(of: $0.line).contains(line.id) } ?? false }
}
