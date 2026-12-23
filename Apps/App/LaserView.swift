// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Daniel Bocksteger (@regetskcob), https://github.com/regetskcob

import SwiftUI
import RechenfadenKit

/// Finds and connects the measuring device. The log shows what the device really sends.
struct LaserView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    private var laser: LaserMeter { model.laser }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    status
                    if let problem = laser.problem { Label(problem, systemImage: "exclamationmark.triangle").foregroundStyle(.red) }
                } footer: {
                    Text("Für Leica DISTO, Bosch GLM und PLR sowie STABILA mit Bluetooth. Jeder Messwert landet sofort in der Rechnung, auch wenn du am Gerät auslöst.")
                }
                if !laser.devices.isEmpty, laser.state == .searching {
                    Section("Gefunden") { ForEach(laser.devices) { device in Button(device.name) { laser.connect(device.id) } } }
                }
                if laser.state != .ready { hints }
                keyboard
                if !laser.log.isEmpty { log }
            }
            .formStyle(.grouped)
            .navigationTitle("Lasermessgerät")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Schließen", systemImage: "xmark") { dismiss() } }
            }
        }
        #if targetEnvironment(macCatalyst)
        .frame(minWidth: 540, minHeight: 600)
        #endif
        .onDisappear { laser.stopSearch() }
    }

    @ViewBuilder private var status: some View {
        switch laser.state {
        case .off:
            Button("Gerät suchen", systemImage: "magnifyingglass") { laser.search() }
        case .searching:
            HStack { ProgressView(); Text("Suche nach Geräten …").foregroundStyle(.secondary); Spacer(); Button("Abbrechen") { laser.stopSearch() } }
        case .connecting:
            HStack { ProgressView(); Text("Warte auf \(laser.name) …").foregroundStyle(.secondary); Spacer(); Button("Abbrechen") { laser.disconnect() } }
        case .blocked(let reason):
            Label(reason, systemImage: "exclamationmark.triangle")
            #if targetEnvironment(simulator)
            Button("Übungsgerät Leica", systemImage: "ruler") { laser.startPractice(.leicaX) }
            Button("Übungsgerät Bosch", systemImage: "ruler") { laser.startPractice(.boschGLM) }
            #endif
        case .ready:
            LabeledContent {
                if let battery = laser.battery { Text("Batterie \(battery) %") }
            } label: { Label(laser.name, systemImage: "checkmark.circle.fill") }
            if let last = laser.last { LabeledContent("Letzter Messwert", value: last.text) }
            Button { laser.measure() } label: {
                HStack { Label("Jetzt messen", systemImage: "ruler"); if laser.isMeasuring { Spacer(); ProgressView() } }
            }
            .disabled(laser.isMeasuring)
            Button("Verbindung trennen", role: .destructive) { laser.disconnect() }
        }
    }

    private var hints: some View {
        Section("Wenn es nicht erscheint") {
            Text("Schalte das Gerät ein, sodass das Bluetooth-Symbol zu sehen ist.")
            Text("Schließe die App des Herstellers, etwa DISTO Plan oder MeasureOn. Das Gerät spricht immer nur mit einer App.")
            Text("Bestätige die Kopplung, wenn das System danach fragt.")
            Text("Leica: Schalte „Autosend“ am Gerät aus, sonst kommt jeder Wert zusätzlich als Tastatureingabe.")
            Text("Bosch: Schalte das Gerät aus und wieder ein, wenn es sich verbindet, aber nichts sendet. Modelle mit älterem Bluetooth, etwa der GLM 100 C, erreicht die App nicht.")
        }
        .font(.subheadline)
    }

    private var keyboard: some View {
        @Bindable var model = model
        return Section {
            Toggle("Werte vom Tastaturmodus annehmen", isOn: $model.takesTypedReadings)
        } header: { Text("Tastaturmodus") } footer: {
            Text("Für Geräte, die Messwerte wie eine Tastatur tippen, etwa STABILA LD 530 BT. Kopple sie in den Bluetooth-Einstellungen des Systems und schließe diese Ansicht. Eine Dezimalzahl ohne Einheit gilt als Meter.")
        }
    }

    private var log: some View {
        Section {
            ForEach(laser.log.suffix(40).reversed()) { entry in
                HStack(alignment: .firstTextBaseline) {
                    Text(entry.time, format: .dateTime.hour().minute().second()).foregroundStyle(.secondary)
                    Text(entry.text)
                }
                .font(.caption.monospaced())
            }
        } header: {
            HStack { Text("Protokoll"); Spacer(); ShareLink("Teilen", item: laser.logText).labelStyle(.iconOnly) }
        }
    }
}

/// Sits above the keypad while a device is connected.
struct LaserBar: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let laser = model.laser
        HStack(spacing: 12) {
            Button { model.isLaserOpen = true } label: {
                VStack(alignment: .leading, spacing: 0) {
                    Text(laser.state == .ready ? laser.name : "Warte auf \(laser.name)").font(.caption).foregroundStyle(.secondary)
                    Text(laser.problem ?? laser.last?.text ?? "Bereit").font(.system(.callout, design: .rounded, weight: .semibold))
                        .monospacedDigit().contentTransition(.numericText())
                }
                .lineLimit(2).frame(maxWidth: .infinity, alignment: .leading).contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityHint("Öffnet die Verbindung zum Lasermessgerät")
            Button { laser.measure() } label: {
                Label("Messen", systemImage: "ruler").foregroundStyle(Color(uiColor: .systemBackground)).opacity(laser.isMeasuring ? 0 : 1)
                    .overlay { if laser.isMeasuring { ProgressView() } }
            }
            .accessibilityLabel(laser.isMeasuring ? "Misst" : "Messen")
            .buttonStyle(.borderedProminent).buttonBorderShape(.capsule)
            .disabled(laser.state != .ready || laser.isMeasuring)
        }
        .padding(.leading, 20).padding(.trailing, 10).padding(.vertical, 8)
        .glassEffect(.regular, in: .capsule)
        .sensoryFeedback(.success, trigger: laser.last)
        .animation(.snappy, value: laser.last)
    }
}
