// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Daniel Bocksteger (@regetskcob), https://github.com/regetskcob

import SwiftUI
import RechenfadenKit

@main
struct RechenfadenApp: App {
    @State private var model = AppModel()
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .onChange(of: phase) { if phase == .active { model.cloud.refresh() } else { model.saveNow() } }
                // Quitting on the Mac need not pass through another phase.
                .onReceive(NotificationCenter.default.publisher(for: UIApplication.willTerminateNotification)) { _ in model.saveNow() }
        }
        // No `defaultSize`: on the Mac it snaps the window back after every resize (seen with SDK 27.3).
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Neues Blatt") { model.addSheet() }.keyboardShortcut("n")
                Menu("Beispiel öffnen") { ForEach(Sheet.gallery()) { sheet in Button(sheet.title) { model.openExample(sheet) } } }
                Button("Rechnung beschreiben …") { model.isSuggesting = true }.keyboardShortcut("b", modifiers: [.command, .shift])
                Button("Blatt umbenennen …") { model.isRetitling = true }
                Button("Blatt duplizieren") { model.duplicateSheet(model.sheet.id) }.keyboardShortcut("d", modifiers: [.command, .shift])
                Button("Als Vorlage sichern") { model.saveTemplate(from: model.sheet.id) }.disabled(model.sheet.isTemplate)
                Menu("Neu aus Vorlage") { ForEach(model.templates) { sheet in Button(sheet.title) { model.duplicateSheet(sheet.id) } } }.disabled(model.templates.isEmpty)
                Button("Teilen …") { model.sharing = model.sheet }.keyboardShortcut("e", modifiers: [.command, .shift])
            }
            CommandGroup(replacing: .undoRedo) {
                Button("Widerrufen") { model.undo() }.keyboardShortcut("z").disabled(!model.canUndo)
                Button("Wiederholen") { model.redo() }.keyboardShortcut("z", modifiers: [.command, .shift]).disabled(!model.canRedo)
            }
            CommandGroup(replacing: .help) {
                Button("Einführung und Beispiele") { model.welcome = .start }
                Button("Rechenfaden unterstützen …") { model.isSupporting = true }
            }
            CommandMenu("Rechnung") {
                Button("Neue Zahl") { model.edit { $0.appendLine() } }.keyboardShortcut("n", modifiers: [.command, .shift])
                Button("Neue Gruppe") { model.addGroup() }.keyboardShortcut("g", modifiers: [.command, .shift])
                Button("Wert aus anderem Blatt …") { model.isPickingSource = true }.keyboardShortcut("l", modifiers: [.command, .shift])
                PinButton().environment(model)
                Button("Als Text eingeben") { model.openText() }.keyboardShortcut("t")
                Button("Zeile duplizieren") { model.edit { $0.duplicate($0.selection) } }.keyboardShortcut("d")
                Button("Zeile löschen") { model.edit { $0.delete($0.selection) } }.keyboardShortcut(.delete)
                Button("Hilfsrechnungen abtrennen") { if let group = model.splittableGroup { model.splitHelpers(of: group) } }
                    .disabled(model.splittableGroup == nil)
                Divider()
                Button("Lasermessgerät …") { model.isLaserOpen = true }
                Button("Messen") { model.laser.measure() }.keyboardShortcut("m", modifiers: [.command, .shift]).disabled(model.laser.state != .ready)
                Divider()
                Button("Zettel zeigen") { model.view = .paper }.keyboardShortcut("1")
                Button("Fläche zeigen") { model.view = .canvas }.keyboardShortcut("2")
                Picker("Formeln der Fläche", selection: $model.formulas) {
                    Text("Einfach").tag(FormulaStyle.simple)
                    Text("Mathematisch").tag(FormulaStyle.math)
                }
                Button("Vergrößern") { model.canvasZoom.step(1.25) }.keyboardShortcut("+")
                Button("Verkleinern") { model.canvasZoom.step(0.8) }.keyboardShortcut("-")
                Button("Originalgröße") { model.canvasZoom.showOriginal() }.keyboardShortcut("0")
                Button("Alles zeigen") { model.canvasZoom.showAll() }.keyboardShortcut("9")
                Button("Fläche ordnen") { model.edit { $0.tidy() } }.keyboardShortcut("o", modifiers: [.command, .shift])
            }
        }
    }
}
