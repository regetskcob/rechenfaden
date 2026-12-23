// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Daniel Bocksteger (@regetskcob), https://github.com/regetskcob

import SwiftUI
import UniformTypeIdentifiers
import RechenfadenKit

/// Chooses what leaves the app and in which form, with a look at the result.
struct ShareView: View {
    @Environment(\.dismiss) private var dismiss
    let sheet: Sheet

    enum Format: String, CaseIterable { case pdf = "PDF", image = "Bild", text = "Text" }
    private struct Choice: Hashable { var format = Format.pdf, group: UUID?, showsSteps = true }
    private struct Output { var choice: Choice; var file: URL?; var pages: [UIImage] = []; var text = "" }

    @State private var choice = Choice()
    @State private var output: Output?
    @State private var problem: String?
    @State private var isExporting = false
    @State private var height = 0.0
    @Environment(\.horizontalSizeClass) private var sizeClass

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Format", selection: $choice.format) { ForEach(Format.allCases, id: \.self) { Text($0.rawValue).tag($0) } }
                        .pickerStyle(.segmented).labelsHidden()
                    if !groups.isEmpty {
                        Picker("Inhalt", selection: $choice.group) {
                            Text("Ganzes Blatt").tag(UUID?.none)
                            ForEach(groups) { Text("Nur \($0.name)").tag(Optional($0.id)) }
                        }
                    }
                    Toggle("Rechenweg zeigen", isOn: $choice.showsSteps)
                }
                // The page lies directly on the background, without a card around it.
                Section("Vorschau") { preview }
            }
            .onGeometryChange(for: Double.self) { $0.size.height } action: { height = $0 }
            .navigationTitle("Teilen").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Schließen", systemImage: "xmark") { dismiss() } }
                #if targetEnvironment(macCatalyst)
                // The share menu of the Mac cannot save a file.
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Sichern", systemImage: "square.and.arrow.down") { isExporting = true }.disabled(ready?.file == nil)
                }
                #endif
                ToolbarItem(placement: .confirmationAction) { share }
            }
        }
        // Room for a whole page, the usual size of a dialog shows only its top.
        .presentationSizing(.page)
        .task(id: choice) { make() }
        .sheet(isPresented: $isExporting) { if let file = ready?.file { Exporter(file: file) } }
    }

    private var groups: [Line] { sheet.lines.filter { $0.isHeading && !sheet.group(of: $0.id).isEmpty } }
    /// Never hands out what belongs to an earlier choice.
    private var ready: Output? { output?.choice == choice ? output : nil }

    @ViewBuilder private var share: some View {
        if let ready, let file = ready.file, choice.format != .text {
            ShareLink(item: file, preview: SharePreview(sheet.title, image: Image(uiImage: ready.pages.first ?? UIImage())))
        } else if let ready, choice.format == .text {
            ShareLink(item: ready.text)
        } else {
            Button("Teilen", systemImage: "square.and.arrow.up") {}.disabled(true)
        }
    }

    @ViewBuilder private var preview: some View {
        if let problem { Text(problem).foregroundStyle(.red) } else if let output {
            if output.choice.format == .text {
                Text(output.text).font(.callout).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
            } else {
                ForEach(output.pages.indices, id: \.self) { index in
                    let page = output.pages[index]
                    Image(uiImage: page).resizable().scaledToFit()
                        .shadow(color: .black.opacity(0.18), radius: 5, y: 2)
                        .frame(maxWidth: .infinity, maxHeight: limit(for: page))
                        .listRowInsets(EdgeInsets(top: 6, leading: 0, bottom: 14, trailing: 0))
                        .listRowBackground(Color.clear).listRowSeparator(.hidden)
                        .accessibilityLabel(output.choice.format == .pdf ? "Seite \(index + 1) von \(output.pages.count)" : "Bild der Rechnung")
                }
            }
        }
    }

    /// In a wide dialog a whole page fits below the options. A long strip keeps its width instead.
    private func limit(for page: UIImage) -> CGFloat? {
        guard sizeClass == .regular, height > 0, page.size.height / page.size.width < 1.5 else { return nil }
        return max(320, height - 230)
    }

    private func make() {
        problem = nil
        var result = Output(choice: choice)
        do {
            switch choice.format {
            case .text:
                result.text = sheet.plainText(group: choice.group, showsSteps: choice.showsSteps)
                result.file = try SharedPaper.write(Data(result.text.utf8), title: sheet.title, as: .plainText)
            case .image:
                let image = try SharedPaper(sheet: sheet, group: choice.group, showsSteps: choice.showsSteps).image()
                result.pages = [image.picture]
                result.file = try SharedPaper.write(image.png, title: sheet.title, as: .png)
            case .pdf:
                let document = try SharedPaper(sheet: sheet, group: choice.group, showsSteps: choice.showsSteps).pdf()
                result.pages = document.pages
                result.file = try SharedPaper.write(document.data, title: sheet.title, as: .pdf)
            }
            output = result
        } catch { problem = "Das hat nicht geklappt: \(error.localizedDescription)" }
    }
}

/// Saves a copy where the user wants it.
private struct Exporter: UIViewControllerRepresentable {
    let file: URL
    func makeUIViewController(context: Context) -> UIDocumentPickerViewController { UIDocumentPickerViewController(forExporting: [file], asCopy: true) }
    func updateUIViewController(_ controller: UIDocumentPickerViewController, context: Context) {}
}
