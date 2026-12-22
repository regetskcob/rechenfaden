// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Daniel Bocksteger (@regetskcob), https://github.com/regetskcob

import SwiftUI
import RechenfadenKit

/// One step of the introduction at a time, next to the sheet it is about.
struct TourCard: View {
    @Environment(AppModel.self) private var model
    /// Whether paper and canvas are both in view.
    let wide: Bool

    var body: some View {
        if let tour = model.tour, tour.sheet == model.sheet.id {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: tour.step.map(symbol) ?? "checkmark.circle.fill").font(.title2).foregroundStyle(.tint).frame(width: 30)
                VStack(alignment: .leading, spacing: 4) {
                    Text(tour.step.map(title) ?? "Das war’s schon").font(.headline)
                    Text(tour.step.map(text) ?? "Du kannst hier weiterrechnen, ein Beispiel öffnen oder ein leeres Blatt beginnen.")
                        .font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    if let step = tour.step {
                        Button(step == .pullThread && !wide && model.view == .paper ? "Zur Fläche" : "Zeigen") { model.pointOut(wide: wide) }
                            .font(.subheadline.weight(.semibold)).buttonStyle(.borderless).padding(.top, 2)
                    } else {
                        Button("Beispiele ansehen") { model.tour = nil; model.welcome = .examples }
                            .font(.subheadline.weight(.semibold)).buttonStyle(.borderless).padding(.top, 2)
                    }
                }
                Spacer(minLength: 0)
                VStack(alignment: .trailing, spacing: 8) {
                    Button(tour.step == nil ? "Fertig" : "Einführung beenden", systemImage: "xmark") { withAnimation(.snappy) { model.tour = nil } }
                        .labelStyle(.iconOnly).buttonStyle(.borderless)
                    if let step = tour.step { Text("\(step.rawValue + 1)/\(Tour.allCases.count)").font(.caption).monospacedDigit().foregroundStyle(.secondary) }
                }
            }
            .padding(14)
            .frame(maxWidth: 440)
            .glassEffect(.regular, in: .rect(cornerRadius: 24))
            .contentTransition(.opacity)
            .accessibilityElement(children: .contain)
        }
    }

    private func symbol(_ step: Tour) -> String {
        switch step {
        case .turnNumber: "hand.draw"
        case .followColours: "paintpalette"
        case .pullThread: "point.3.connected.trianglepath.dotted"
        case .addNumber: "plus.circle"
        }
    }

    private func title(_ step: Tour) -> String {
        switch step {
        case .turnNumber: "Zieh an einer Zahl"
        case .followColours: "Sieh, woher ein Wert kommt"
        case .pullThread: "Verbinde zwei Werte"
        case .addNumber: "Rechne selbst weiter"
        }
    }

    private func text(_ step: Tour) -> String {
        switch step {
        case .turnNumber: "Zieh die 5 bei „Länge“ nach links oder rechts. Alles, was darauf aufbaut, rechnet mit."
        case .followColours: "Tippe auf die Zeile „Eimer“. Jede Farbe in der Formel gehört zu einem Wert."
        case .pullThread:
            wide || model.view == .canvas ? "Zieh vom Kreis unter „Zubehör“ einen Faden auf „Gesamt“, dann zählt es mit."
                : "Auf der Fläche ist jede Zeile eine Karte. Dort ziehst du Fäden von Wert zu Wert."
        case .addNumber: "Tippe auf \(wide || model.view == .canvas ? "„Neue Zahl“" : "die Taste ⏎") und gib etwas ein, zum Beispiel 12 €."
        }
    }
}
