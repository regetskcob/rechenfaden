// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Daniel Bocksteger (@regetskcob), https://github.com/regetskcob

import SwiftUI
import RechenfadenKit

/// What the welcome opens with.
enum Welcome: String, Identifiable {
    case start, examples
    var id: String { rawValue }
}

/// Says in three pictures what the app is about, then lets the user choose how to begin.
struct WelcomeView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    /// Brings the chosen sheet into view.
    let opened: () -> Void
    @State private var page = 0
    @State private var path: [Welcome]

    init(_ welcome: Welcome, opened: @escaping () -> Void) {
        self.opened = opened
        _path = State(initialValue: welcome == .examples ? [.examples] : [])
        _page = State(initialValue: welcome == .examples ? Self.choice : 0)
    }

    private static let choice = 3
    private let ready = Sheet.gallery()

    var body: some View {
        NavigationStack(path: $path) {
            VStack(spacing: 0) {
                TabView(selection: $page) {
                    WelcomePage(title: "Rechnen wie auf einem Zettel", text: "Gib deinen Zahlen Namen und Einheiten und rechne mit ihnen weiter.") { PaperPicture(length: 5) }.tag(0)
                    WelcomePage(title: "Alles rechnet mit", text: "Ändere eine Zahl, und jedes Ergebnis, das auf ihr aufbaut, stimmt sofort wieder.") { ChangingPicture() }.tag(1)
                    WelcomePage(title: "Dieselbe Rechnung als Kette", text: "Auf der Fläche ist jeder Wert eine Karte. Fäden zeigen, was woraus entsteht.") { ChainPicture() }.tag(2)
                    choices.tag(Self.choice)
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
                footer
            }
            .background { Wash().ignoresSafeArea() }
            .toolbar {
                if page == Self.choice {
                    ToolbarItem(placement: .cancellationAction) { Button("Schließen", systemImage: "xmark") { dismiss() } }
                } else {
                    ToolbarItem(placement: .topBarTrailing) { Button("Überspringen") { turn(to: Self.choice) } }
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: Welcome.self) { _ in
                List { ExampleRows(sheets: ready) { model.openExample($0); dismiss(); opened() } }
                    .navigationTitle("Beispiele").navigationBarTitleDisplayMode(.inline)
            }
        }
        #if targetEnvironment(macCatalyst)
        .frame(minWidth: 540, minHeight: 600)
        #endif
    }

    private func turn(to next: Int) { withAnimation(.snappy) { page = next } }

    /// Keeps its height on the last page, so nothing jumps.
    private var footer: some View {
        VStack(spacing: 18) {
            HStack(spacing: 8) {
                ForEach(0...Self.choice, id: \.self) { Circle().fill($0 == page ? Color.accentColor : .secondary.opacity(0.35)).frame(width: 7, height: 7) }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Seite \(page + 1) von \(Self.choice + 1)")
            Button { turn(to: page + 1) } label: { Text("Weiter").font(.headline).frame(maxWidth: 320).padding(.vertical, 6) }
                .buttonStyle(.glassProminent).keyboardShortcut(.defaultAction)
                .opacity(page == Self.choice ? 0 : 1).disabled(page == Self.choice).accessibilityHidden(page == Self.choice)
        }
        .padding(.horizontal, 24).padding(.bottom, 20).padding(.top, 8)
    }

    private var choices: some View {
        ScrollView {
            VStack(spacing: 12) {
                Text("Womit möchtest du anfangen?").font(.title.bold()).multilineTextAlignment(.center).padding(.vertical, 16)
                    .accessibilityAddTraits(.isHeader)
                choice("Kurz zeigen lassen", "Vier kleine Schritte an einer echten Rechnung", "hand.draw") { model.startTour(); dismiss(); opened() }
                choice("Beispiel ansehen", "Von den Stromkosten bis zum Einfamilienhaus", "books.vertical") { path = [.examples] }
                choice("Leeres Blatt", "Gleich selbst losrechnen", "square.and.pencil") { model.addSheet(); dismiss(); opened() }
            }
            .frame(maxWidth: 460)
            .padding(.horizontal, 24)
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
    }

    private func choice(_ title: String, _ text: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: symbol).font(.title2).foregroundStyle(.tint).frame(width: 36)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.headline)
                    Text(text).font(.subheadline).foregroundStyle(.secondary)
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
            }
            .padding(16)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 24))
    }
}

/// All sheets there are to try out.
struct ExampleRows: View {
    /// Kept by the view around it. Reading them again would give every row a new identity.
    let sheets: [Sheet]
    let open: (Sheet) -> Void

    var body: some View {
        ForEach(sheets) { sheet in
            Button { open(sheet) } label: {
                HStack {
                    Text(sheet.title).foregroundStyle(Color.primary)
                    Spacer()
                    Text(sheet.title == sheets[0].title ? "Einführung" : "\(sheet.lines.count { !$0.atoms.isEmpty }) Werte").foregroundStyle(Color.secondary)
                }
            }
        }
    }
}

private struct WelcomePage<Picture: View>: View {
    let title: String, text: String
    @ViewBuilder let picture: Picture

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                picture.frame(height: 270).dynamicTypeSize(.large).accessibilityHidden(true).padding(.bottom, 14)
                Text(title).font(.title.bold()).accessibilityAddTraits(.isHeader)
                Text(text).font(.body).foregroundStyle(.secondary)
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: 420)
            .padding(.horizontal, 24).padding(.top, 8)
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
    }
}

// MARK: - Pictures

private enum Sample {
    static let length = Color(source: 0), width = Color(source: 1), area = Color(source: 2)
}

/// Three lines of a sheet, the way the app shows them.
private struct PaperPicture: View {
    let length: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            line("Länge", Sample.length) { value("\(length) m") }
            Divider()
            line("Breite", Sample.width) { value("4 m") }
            Divider()
            line("Fläche", Sample.area) {
                Capsuled(name: "Länge", color: Sample.length); Text("×"); Capsuled(name: "Breite", color: Sample.width)
                Spacer(minLength: 8)
                value("\(length * 4) m²").fontWeight(.semibold)
            }
        }
        .font(.system(.title3, design: .rounded))
        .padding(.horizontal, 20).padding(.vertical, 6)
        .frame(maxWidth: 330)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: .rect(cornerRadius: 24))
        .shadow(color: .black.opacity(0.1), radius: 12, y: 5)
        .frame(maxHeight: .infinity)
    }

    private func value(_ text: String) -> Text { Text(text).monospacedDigit() }

    private func line(_ name: String, _ color: Color, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 5) { Circle().fill(color).frame(width: 6, height: 6); Text(name).font(.footnote).foregroundStyle(.secondary) }
            HStack(spacing: 6) { content() }.contentTransition(.numericText())
        }
        .padding(.vertical, 12)
    }
}

private struct Capsuled: View {
    let name: String, color: Color
    var body: some View {
        Text(name).padding(.horizontal, 9).padding(.vertical, 2).background(color.opacity(0.17), in: .capsule)
            .overlay { Capsule().strokeBorder(color.opacity(0.7), lineWidth: 1) }
    }
}

/// The length changes by itself, and the area follows.
private struct ChangingPicture: View {
    @Environment(\.accessibilityReduceMotion) private var calm
    @State private var length = 5

    var body: some View {
        PaperPicture(length: length)
            .task {
                guard !calm else { length = 6; return }
                while !Task.isCancelled {
                    for next in [6, 7, 6, 5] {
                        try? await Task.sleep(for: .seconds(1.3))
                        guard !Task.isCancelled else { return }
                        withAnimation(.snappy) { length = next }
                    }
                }
            }
    }
}

/// Three cards and the threads between them.
private struct ChainPicture: View {
    private let size = CGSize(width: 320, height: 250), card = CGSize(width: 132, height: 72)
    private var left: CGPoint { CGPoint(x: 72, y: 40) }
    private var right: CGPoint { CGPoint(x: 248, y: 40) }
    private var bottom: CGPoint { CGPoint(x: 160, y: 205) }

    var body: some View {
        ZStack {
            thread(from: left).stroke(Sample.length, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
            thread(from: right).stroke(Sample.width, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
            item("Länge", "5 m", Sample.length).position(left)
            item("Breite", "4 m", Sample.width).position(right)
            item("Fläche", "20 m²", Sample.area).position(bottom)
        }
        .frame(width: size.width, height: size.height)
        .frame(maxHeight: .infinity)
    }

    private func thread(from start: CGPoint) -> Path {
        Path { path in
            let begin = CGPoint(x: start.x, y: start.y + card.height / 2), end = CGPoint(x: bottom.x, y: bottom.y - card.height / 2)
            path.move(to: begin)
            path.addCurve(to: end, control1: CGPoint(x: begin.x, y: begin.y + 50), control2: CGPoint(x: end.x, y: end.y - 50))
        }
    }

    private func item(_ name: String, _ value: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 5) { Circle().fill(color).frame(width: 6, height: 6); Text(name).font(.footnote).foregroundStyle(.secondary) }
            Text(value).font(.system(.title3, design: .rounded, weight: .semibold))
        }
        .padding(.horizontal, 14)
        .frame(width: card.width, height: card.height, alignment: .leading)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: .rect(cornerRadius: 20))
        .overlay { RoundedRectangle(cornerRadius: 20).strokeBorder(color, lineWidth: 1.5) }
        .shadow(color: .black.opacity(0.08), radius: 8, y: 3)
    }
}
