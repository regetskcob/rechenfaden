// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Daniel Bocksteger (@regetskcob), https://github.com/regetskcob

import SwiftUI
import RechenfadenKit

/// Picks the total or a single line of another sheet as a value for this one.
struct SourcePicker: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let others = model.sheets.filter { $0.id != model.sheet.id && !$0.isTemplate }
        NavigationStack {
            List(others) { source in
                let evaluator = Evaluator(source)
                Section(source.title) {
                    if Workbook.does(source.id, dependOn: model.sheet.id, in: model.sheets) {
                        Text("Rechnet selbst mit „\(model.sheet.title)“. Das ergäbe einen Kreis.").font(.footnote).foregroundStyle(.secondary)
                    } else if let total = source.total(evaluator) {
                        row("Summe", detail: source.name(of: total.id), value: evaluator.result(total.id).error ?? evaluator.text(total.id)) { take(source, nil) }
                        DisclosureGroup("Einzelner Wert") {
                            ForEach(source.lines.filter { evaluator.result($0.id).quantity != nil }) { line in
                                row(source.name(of: line.id), value: evaluator.text(line.id)) { take(source, line.id) }
                            }
                        }
                    } else {
                        Text("Noch kein Ergebnis").foregroundStyle(.secondary)
                    }
                }
            }
            .overlay { if others.isEmpty { ContentUnavailableView("Kein anderes Blatt", systemImage: "doc", description: Text("Lege zuerst ein zweites Blatt an.")) } }
            .navigationTitle("Wert aus anderem Blatt").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Schließen", systemImage: "xmark") { dismiss() } } }
        }
    }

    private func take(_ source: Sheet, _ line: UUID?) {
        model.edit { $0.use(source, line: line) }
        dismiss()
    }

    private func row(_ name: String, detail: String? = nil, value: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                VStack(alignment: .leading) {
                    Text(name)
                    if let detail { Text(detail).font(.footnote).foregroundStyle(.secondary) }
                }
                Spacer()
                Text(value).font(.system(.body, design: .rounded)).monospacedDigit().foregroundStyle(.secondary)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}
