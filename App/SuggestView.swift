// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Daniel Bocksteger (@regetskcob), https://github.com/regetskcob

import FoundationModels
import SwiftUI
import RechenfadenKit

/// A task in words becomes a proposed chain, shown for checking before it turns into a sheet.
struct SuggestView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let adopted: () -> Void

    @State private var task = ""
    @State private var draft: SheetDraft?
    @State private var failure: String?
    @State private var working: Task<Void, Never>?
    @FocusState private var focused: Bool

    private let ready = Sheet.gallery()
    private let examples = [
        "Zimmer 4,5 m mal 3,8 m mit Laminat auslegen. Ein Paket reicht für 2,2 m² und kostet 28 €. 8 % Verschnitt.",
        "Rechnung 142 € plus 10 % Trinkgeld, geteilt durch 5 Personen.",
    ]

    var body: some View {
        NavigationStack {
            Form {
                if let obstacle { Section { Label(obstacle, systemImage: "exclamationmark.triangle") } }
                Section {
                    TextField("Aufgabe", text: $task, prompt: Text("Was willst du ausrechnen?"), axis: .vertical)
                        .lineLimit(3...8).focused($focused).labelsHidden()
                    if working != nil {
                        HStack { ProgressView(); Text("Rechenkette wird entworfen …").foregroundStyle(.secondary); Spacer(); Button("Abbrechen") { stop() } }
                    } else {
                        Button(draft == nil ? "Kette vorschlagen" : "Neu vorschlagen", systemImage: "sparkles") { start() }
                            .disabled(obstacle != nil || task.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                } footer: { Text("Der Vorschlag entsteht auf diesem Gerät. Gerechnet wird in der App.") }
                if let failure { Section { Text(failure).foregroundStyle(.red) } }
                if let draft { preview(draft) } else if working == nil {
                    Section("Beispiele") { ForEach(examples, id: \.self) { example in Button(example) { task = example }.foregroundStyle(.primary) } }
                    Section("Fertige Rechnungen") {
                        ForEach(ready) { sheet in
                            Button { model.adopt(sheet); dismiss(); adopted() } label: {
                                HStack {
                                    Text(sheet.title).foregroundStyle(.primary)
                                    Spacer()
                                    Text(sheet.title == ready[0].title ? "Einführung" : "\(sheet.lines.count { !$0.atoms.isEmpty }) Werte").foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Rechnung beschreiben")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Schließen", systemImage: "xmark") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Übernehmen", systemImage: "checkmark") {
                        guard let draft else { return }
                        model.adopt(draft.sheet); dismiss(); adopted()
                    }
                    .disabled(draft == nil || working != nil)
                }
            }
        }
        #if targetEnvironment(macCatalyst)
        .frame(minWidth: 540, minHeight: 600)
        #endif
        .onAppear { focused = true }
        .onDisappear { stop() }
    }

    @ViewBuilder private func preview(_ draft: SheetDraft) -> some View {
        let evaluator = Evaluator(draft.sheet)
        Section(draft.sheet.title) {
            ForEach(draft.sheet.lines) { line in
                VStack(alignment: .leading, spacing: 2) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(line.name)
                        Spacer()
                        Text(evaluator.text(line.id)).font(.system(.body, design: .rounded, weight: .semibold))
                    }
                    if !line.references.isEmpty { Text(draft.sheet.expressionText(line.atoms)).font(.subheadline).foregroundStyle(.secondary) }
                    if let problem = draft.problems[line.id] { Text(problem).font(.footnote).foregroundStyle(.red) }
                }
            }
        }
        Section {
            ForEach(draft.doubts, id: \.self) { Label($0, systemImage: "exclamationmark.circle") }
        } header: { if !draft.doubts.isEmpty { Text("Auffällig") } } footer: {
            Text("Prüfe den Rechenweg, bevor du ihn übernimmst. Danach lässt sich jede Zeile ändern.")
        }
    }

    private func start() {
        focused = false
        draft = nil
        failure = nil
        let task = task
        working = Task {
            do {
                let result = try await Suggester.suggest(for: task)
                if !Task.isCancelled { draft = result; working = nil }
            } catch {
                if !Task.isCancelled { failure = "Das hat nicht geklappt: \(error.localizedDescription)"; working = nil }
            }
        }
    }

    private func stop() { working?.cancel(); working = nil }

    /// Why this device cannot make suggestions, if so.
    private var obstacle: String? {
        switch SystemLanguageModel.default.availability {
        case .available: nil
        case .unavailable(.appleIntelligenceNotEnabled): "Schalte Apple Intelligence in den Einstellungen ein, um Vorschläge zu bekommen."
        case .unavailable(.modelNotReady): "Apple Intelligence wird noch geladen. Versuche es später noch einmal."
        case .unavailable: "Dieses Gerät unterstützt Apple Intelligence nicht."
        }
    }
}
