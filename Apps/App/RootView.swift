// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Daniel Bocksteger (@regetskcob), https://github.com/regetskcob

import SwiftUI
import RechenfadenKit

struct RootView: View {
    @Environment(AppModel.self) private var model
    @State private var column = NavigationSplitViewColumn.detail
    @State private var deleting: Sheet?
    @State private var sidebar = NavigationSplitViewVisibility.automatic
    /// An upright iPad has no room for the sidebar next to paper and canvas.
    @State private var upright = false
    @State private var width = 0.0
    @AppStorage("showsExamples") private var showsExamples = true

    var body: some View {
        @Bindable var model = model
        NavigationSplitView(columnVisibility: $sidebar, preferredCompactColumn: $column) {
            List(selection: Binding(get: { model.sheet.id }, set: { if let id = $0 { model.open(id); showDetail() } })) {
                ForEach(model.sheets.filter { !$0.isTemplate }) { sheet in
                    row(sheet)
                        .tag(sheet.id)
                        #if !targetEnvironment(macCatalyst)
                        // The list reports no selection for the sheet that is already open, so rows take the tap themselves.
                        .onTapGesture { model.open(sheet.id); showDetail() }
                        .accessibilityAddTraits(.isButton)
                        #endif
                        .swipeActions { Button("Löschen", systemImage: "trash", role: .destructive) { deleting = sheet } }
                        .contextMenu {
                            Button("Umbenennen", systemImage: "pencil") { model.open(sheet.id); model.isRetitling = true }
                            Button("Duplizieren", systemImage: "plus.square.on.square") { model.duplicateSheet(sheet.id); showDetail() }
                            Button("Als Vorlage sichern", systemImage: "doc.badge.plus") { model.saveTemplate(from: sheet.id) }
                            Button("Teilen …", systemImage: "square.and.arrow.up") { model.sharing = sheet }
                            Button("Löschen", systemImage: "trash", role: .destructive) { deleting = sheet }
                        }
                }
                if !model.templates.isEmpty {
                    Section("Vorlagen") { ForEach(model.templates) { template($0) } }
                }
                let examples = model.furtherExamples
                if !examples.isEmpty {
                    Section("Beispiele", isExpanded: $showsExamples) { ForEach(examples) { example($0) } }
                }
            }
            .safeAreaInset(edge: .bottom) { CloudStatus(status: model.cloud.status) }
            .navigationTitle("Blätter")
            .navigationSplitViewColumnWidth(min: 260, ideal: 280, max: 340)
            .toolbar {
                Button("Rechnung beschreiben", systemImage: "sparkles") { model.isSuggesting = true }
                Button("Neues Blatt", systemImage: "plus") { model.addSheet(); showDetail() }
            }
        } detail: {
            SheetScreen()
        }
        #if !targetEnvironment(macCatalyst)
        .onGeometryChange(for: CGSize.self) { $0.size } action: { size in
            // The keyboard takes height only. It must not make an upright iPad look like a wide one.
            guard size.width != width else { return }
            width = size.width
            upright = size.height > size.width
        }
        .onChange(of: upright, initial: true) { sidebar = upright ? .detailOnly : .all }
        #endif
        .sheet(isPresented: $model.isSuggesting) { SuggestView { showDetail() } }
        .sheet(item: $model.welcome) { WelcomeView($0) { showDetail() } }
        .sheet(item: $model.sharing) { ShareView(sheet: $0) }
        .sheet(isPresented: $model.isPickingSource) { SourcePicker() }
        .sheet(isPresented: $model.isLaserOpen) { LaserView() }
        .sheet(isPresented: $model.isSupporting) { SupportView() }
        .task { model.laser.resume(); TipStore.startListening() }
        .confirmationDialog(
            "„\(deleting?.title ?? "")“ löschen?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
            titleVisibility: .visible, presenting: deleting
        ) { sheet in
            Button("Löschen", role: .destructive) { model.deleteSheet(sheet.id) }
        } message: { sheet in
            let users = Workbook.users(of: sheet.id, in: model.sheets)
            Text("Das lässt sich nicht widerrufen." + (users.isEmpty ? "" : " \(users.formatted(.list(type: .and).locale(NumberText.locale))) \(users.count > 1 ? "rechnen" : "rechnet") damit und \(users.count > 1 ? "behalten" : "behält") den letzten Wert."))
        }
        .alert(
            model.joining.map { "\(model.sheet.name(of: $0.source)) und \(model.sheet.name(of: $0.target)) sind gleich groß" } ?? "",
            isPresented: Binding(get: { model.joining != nil }, set: { if !$0 { model.joining = nil } }), presenting: model.joining
        ) { joining in
            Button("Koppeln") { model.edit { $0.couple(joining.source, to: joining.target) } }
            // Two shares of something do not add up without a base.
            if model.evaluator.result(joining.target).quantity?.isPercent != true {
                Button("Addieren (\(model.preview(joining, by: .add)))") { model.edit { $0.link(joining.source, to: joining.target, by: .add) } }
            }
            Button("Malnehmen (\(model.preview(joining, by: .multiply)))") { model.edit { $0.link(joining.source, to: joining.target, by: .multiply) } }
            Button("Abbrechen", role: .cancel) {}
        } message: { joining in
            Text("Gekoppelt übernimmt \(model.sheet.name(of: joining.target)) künftig immer den Wert von \(model.sheet.name(of: joining.source)).")
        }
        .alert("Hinweis", isPresented: Binding(get: { model.alert != nil }, set: { if !$0 { model.alert = nil } })) {
            Button("OK") {}
        } message: { Text(model.alert ?? "") }
        #if targetEnvironment(macCatalyst)
        .onAppear {
            for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
                scene.sizeRestrictions?.minimumSize = CGSize(width: 720, height: 640)
            }
        }
        #endif
    }

    /// Starts a new sheet. A button instead of a selectable row, so walking through the list with arrow keys creates nothing.
    private func template(_ sheet: Sheet) -> some View {
        Button { model.duplicateSheet(sheet.id); showDetail() } label: {
            HStack {
                Label(sheet.title, systemImage: "doc.on.doc").foregroundStyle(.primary)
                Spacer()
                Image(systemName: "plus.circle.fill").foregroundStyle(.tint)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .selectionDisabled()
        .accessibilityHint("Neues Blatt aus dieser Vorlage")
        .swipeActions { Button("Löschen", systemImage: "trash", role: .destructive) { deleting = sheet } }
        .contextMenu {
            Button("Neues Blatt daraus", systemImage: "plus") { model.duplicateSheet(sheet.id); showDetail() }
            Button("Vorlage bearbeiten", systemImage: "pencil") { model.open(sheet.id); showDetail() }
            Button("Umbenennen", systemImage: "character.cursor.ibeam") { model.open(sheet.id); model.isRetitling = true }
            Button("Löschen", systemImage: "trash", role: .destructive) { deleting = sheet }
        }
    }

    private func example(_ sheet: Sheet) -> some View {
        Button {
            // Read anew: a sheet that is opened twice must not end up with one identity.
            if let fresh = Sheet.gallery().first(where: { $0.title == sheet.title }) { model.openExample(fresh); showDetail() }
        } label: {
            HStack {
                Label(sheet.title, systemImage: "book").foregroundStyle(.primary)
                Spacer()
                Text("\(sheet.lines.count { !$0.atoms.isEmpty }) Werte").font(.subheadline).foregroundStyle(.secondary)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .selectionDisabled()
    }

    private func showDetail() {
        column = .detail
        if upright { withAnimation { sidebar = .detailOnly } }
    }

    private func row(_ sheet: Sheet) -> some View {
        let evaluator = Evaluator(sheet)
        let last = sheet.total(evaluator)
        return VStack(alignment: .leading, spacing: 2) {
            Text(sheet.title)
            Text(last.map { "\(sheet.name(of: $0.id)) \(evaluator.result($0.id).error ?? evaluator.text($0.id))" } ?? "Leer")
                .font(.subheadline).foregroundStyle(.secondary)
        }
        .padding(.vertical, 2)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(.rect)
    }
}

/// One sheet: the paper floats above the canvas when there is room, otherwise one of them is shown.
struct SheetScreen: View {
    @Environment(AppModel.self) private var model
    @State private var width = 0.0
    @State private var title = ""

    /// Changes to a template should not happen unnoticed.
    private var heading: String { model.sheet.isTemplate ? "\(model.sheet.title) (Vorlage)" : model.sheet.title }
    private var wide: Bool { width >= 760 }
    private let margin = 12.0

    var body: some View {
        @Bindable var model = model
        Group {
            if wide {
                let column = min(PaperSize.column, width * 0.42)
                CanvasView(wide: true, leading: column + 2 * margin)
                    .overlay(alignment: .topLeading) {
                        VStack(spacing: margin) {
                            PaperView(floating: true)
                            Spacer(minLength: 0)
                            InputPanel(foldable: false).padding(.horizontal, -10)
                        }
                        .frame(width: column)
                        .padding(.leading, margin)
                    }
            } else if model.view == .paper {
                PaperView().safeAreaInset(edge: .bottom, spacing: 0) { VStack(spacing: 0) { TourCard(wide: false).padding(.horizontal).padding(.bottom, 8); InputPanel(foldable: false) } }
            } else {
                CanvasView(wide: false).safeAreaInset(edge: .bottom, spacing: 0) { VStack(spacing: 0) { TourCard(wide: false).padding(.horizontal).padding(.bottom, 8); InputPanel(foldable: true) } }
            }
        }
        .background { Wash().ignoresSafeArea() }
        .background { KeyCatcher(model: model, active: model.catchesKeys, requests: model.keyRequests) }
        .background { EdgeOnlyBackSwipe() }
        .onGeometryChange(for: Double.self) { $0.size.width } action: { width = $0 }
        .navigationTitle(heading)
        .navigationBarTitleDisplayMode(.inline)
        // The title stays set, the window list and the back button use it.
        .toolbar(removing: wide ? .title : nil)
        .toolbarBackgroundVisibility(wide ? .hidden : .automatic, for: .navigationBar)
        .toolbar {
            if wide {
                // Right above the paper instead of in the middle of the canvas.
                ToolbarItem(placement: .topBarLeading) {
                    Button { model.isRetitling = true } label: {
                        Text(heading).font(.headline).lineLimit(1).truncationMode(.tail).frame(maxWidth: 220).padding(.horizontal, 6)
                    }
                    .help("Umbenennen").accessibilityHint("Umbenennen")
                }
            } else {
                // The system's own title takes as much room as it likes and pushes the view switch into an overflow menu.
                ToolbarItem(placement: .principal) {
                    Menu {
                        Button("Wiederholen", systemImage: "arrow.uturn.forward") { model.redo() }.disabled(!model.canRedo)
                        actions
                    } label: {
                        HStack(spacing: 5) {
                            Text(heading).font(.headline).lineLimit(1).minimumScaleFactor(0.85)
                            Image(systemName: "chevron.down.circle.fill").font(.footnote).symbolRenderingMode(.hierarchical).foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: max(100, width - 262))
                    }
                    .tint(.primary)
                }
            }
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button("Widerrufen", systemImage: "arrow.uturn.backward") { model.undo() }.disabled(!model.canUndo)
                // On a phone it would push the view switch into an overflow menu, so it sits in the title menu.
                if wide {
                    Button("Wiederholen", systemImage: "arrow.uturn.forward") { model.redo() }.disabled(!model.canRedo)
                }
            }
            if wide {
                ToolbarSpacer(.fixed, placement: .topBarTrailing)
                ToolbarItem(placement: .topBarTrailing) { Menu("Mehr", systemImage: "ellipsis") { actions } }
            } else {
                ToolbarSpacer(.fixed, placement: .topBarTrailing)
                ToolbarItem(placement: .topBarTrailing) {
                    Picker("Ansicht", selection: $model.view) {
                        Label("Zettel", systemImage: "list.bullet").tag(SheetView.paper)
                        Label("Fläche", systemImage: "point.3.connected.trianglepath.dotted").tag(SheetView.canvas)
                    }
                    .pickerStyle(.segmented)
                    .labelStyle(.iconOnly)
                    .frame(width: 104)
                }
                .sharedBackgroundVisibility(.hidden)
            }
        }
        .onChange(of: model.isRetitling) { if model.isRetitling { title = model.sheet.title } }
        .alert("Blatt umbenennen", isPresented: $model.isRetitling) {
            TextField("Name", text: $title)
            Button("Abbrechen", role: .cancel) {}
            Button("Sichern") {
                let name = title.trimmingCharacters(in: .whitespaces)
                if !name.isEmpty { model.edit { $0.retitle(name) } }
            }
        }
    }
}

private extension SheetScreen {
    @ViewBuilder var actions: some View {
        Button("Umbenennen", systemImage: "pencil") { model.isRetitling = true }
        Button("Neue Gruppe", systemImage: "rectangle.badge.plus") { model.addGroup() }
        if let line = model.sheet.line(model.editor.selection) { UnitMenu(line: line) }
        Button("Wert aus anderem Blatt …", systemImage: "arrow.up.forward.square") { model.isPickingSource = true }
        PinButton()
        if let group = model.splittableGroup { SplitButton(heading: group) }
        Button("Rechnung beschreiben", systemImage: "sparkles") { model.isSuggesting = true }
        Button("Lasermessgerät", systemImage: "ruler") { model.isLaserOpen = true }
        Button("Beispiele", systemImage: "book") { model.welcome = .examples }
        Button("Einführung", systemImage: "questionmark.circle") { model.welcome = .start }
        Button("Rechenfaden unterstützen", systemImage: "heart") { model.isSupporting = true }
        Divider()
        Button(model.sheet.isTemplate ? "Neues Blatt daraus" : "Blatt duplizieren", systemImage: "plus.square.on.square") { model.duplicateSheet(model.sheet.id) }
        if !model.sheet.isTemplate { Button("Als Vorlage sichern", systemImage: "doc.badge.plus") { model.saveTemplate(from: model.sheet.id) } }
        Button("Teilen …", systemImage: "square.and.arrow.up") { model.sharing = model.sheet }
    }
}

/// Soft colour behind the glass, so the glass has something to refract.
struct Wash: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let dark = scheme == .dark
        let base = dark ? Color.black : Color(uiColor: .systemGroupedBackground)
        MeshGradient(width: 3, height: 3, points: [
            [0, 0], [0.5, 0], [1, 0], [0, 0.5], [0.5, 0.5], [1, 0.5], [0, 1], [0.5, 1], [1, 1],
        ], colors: [
            base, base, base.mix(with: .blue, by: dark ? 0.35 : 0.22),
            base.mix(with: .teal, by: dark ? 0.25 : 0.18), base, base,
            base, base, base.mix(with: .indigo, by: dark ? 0.35 : 0.2),
        ])
        .accessibilityHidden(true)
    }
}
