// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Daniel Bocksteger (@regetskcob), https://github.com/regetskcob

import SwiftUI
import RechenfadenKit

/// A pointer needs no finger-sized keys, and most typing on a Mac happens on its keyboard.
enum KeySize {
    #if targetEnvironment(macCatalyst)
    static let height = 32.0, gap = 5.0, padding = 9.0, corner = 24.0, width = 290.0
    static let hint = 9.0, main = Font.TextStyle.body, word = Font.TextStyle.footnote
    #else
    static let height = 50.0, gap = 8.0, padding = 12.0, corner = 34.0, width = 480.0
    static let hint = 11.0, main = Font.TextStyle.title2, word = Font.TextStyle.callout
    #endif
}

struct Keypad: View {
    @Environment(AppModel.self) private var model
    let foldable: Bool

    struct Key: Identifiable {
        enum Style { case digit, function, main }
        let id: String
        var symbol: String?
        var style = Style.function
        var label: String
        var second: (text: String, label: String, action: () -> Void)?
        let action: () -> Void
    }

    var body: some View {
        VStack(spacing: 8) {
            if foldable {
                Button("Ziffernblock schließen", systemImage: "chevron.compact.down") { model.padOpen = false }
                    .labelStyle(.iconOnly).font(.title2).frame(maxWidth: .infinity, minHeight: 28).contentShape(.rect).buttonStyle(.plain)
            }
            Grid(horizontalSpacing: KeySize.gap, verticalSpacing: KeySize.gap) {
                ForEach(rows.indices, id: \.self) { row in
                    GridRow { ForEach(rows[row]) { KeyView(key: $0, shifted: model.secondLayer) } }
                }
            }
        }
    }

    private func digit(_ d: String, _ second: String, _ label: String, _ atoms: Atom...) -> Key {
        Key(id: d, style: .digit, label: d == "," ? "Komma" : d,
            second: (second, label, { model.edit { e in atoms.forEach { e.insert($0) } }; model.secondLayer = false }), action: { model.press(.digit(d)) })
    }

    private var rows: [[Key]] { [first, second, third, fourth] }

    private var first: [Key] {
        [
            digit("7", "(", "Klammer auf", .open), digit("8", ")", "Klammer zu", .close), digit("9", "√", "Wurzel", .root),
            Key(id: "÷", label: "geteilt durch", second: ("rund.", "Runden", { model.press(.round, .open) })) { model.press(.operation(.divide)) },
            Key(id: "⌫", symbol: "delete.left", label: "Löschen",
                second: ("alles", "Zeile leeren", { model.edit { $0.clear() }; model.secondLayer = false })) { model.edit { $0.backspace() } },
        ]
    }

    private var second: [Key] {
        [
            digit("4", "€", "Euro", .unit("€")), digit("5", "m", "Meter", .unit("m")), digit("6", "m²", "Quadratmeter", .unit("m²")),
            Key(id: "×", label: "mal", second: ("²", "Quadrat", { model.press(.squared) })) { model.press(.operation(.multiply)) },
            Key(id: "%", label: "Prozent", second: ("min", "Kleinster Wert", { model.press(.minimum, .open) })) { model.press(.percent) },
        ]
    }

    private var third: [Key] {
        [
            digit("1", "h", "Stunden", .unit("h")), digit("2", "kg", "Kilogramm", .unit("kg")), digit("3", "kWh", "Kilowattstunden", .unit("kWh")),
            Key(id: "−", label: "minus", second: ("abr.", "Abrunden", { model.press(.roundDown, .open) })) { model.press(.operation(.subtract)) },
            Key(id: "Abc", label: "Als Text eingeben", second: ("max", "Größter Wert", { model.press(.maximum, .open) })) { model.openText() },
        ]
    }

    private var fourth: [Key] {
        [
            digit("0", "Stk", "Stück", .unit("Stk")), digit(",", "€/m²", "Euro pro Quadratmeter", .unit("€/m²")),
            Key(id: "Ebene", symbol: model.secondLayer ? "shift.fill" : "shift", label: "Zweite Ebene") { model.secondLayer.toggle() },
            Key(id: "+", label: "plus", second: ("aufr.", "Aufrunden", { model.press(.roundUp, .open) })) { model.press(.operation(.add)) },
            Key(id: "↵", symbol: "return", style: .main, label: "Neue Zeile", second: ("a;b", "Nächster Wert in der Klammer", { model.press(.separator) })) { model.edit { $0.newLine() } },
        ]
    }
}

/// Tap for the main character, slide down for the small one, hold and slide sideways to move the cursor.
private struct KeyView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var scheme
    let key: Keypad.Key
    let shifted: Bool

    private enum Mode { case tap, second, cursor }
    @State private var mode: Mode?
    /// Falls back by itself when the system cancels a touch, `onEnded` stays silent then.
    @GestureState private var isTouched = false
    @State private var holding: Task<Void, Never>?
    @State private var cursorStart = 0
    @State private var startX = 0.0

    private var shiftedKey: (text: String, label: String, action: () -> Void)? { shifted ? key.second : nil }

    var body: some View {
        cap
            .gesture(press)
            .onChange(of: isTouched) { if !isTouched, mode != nil { holding?.cancel(); mode = nil } }
            .hoverEffect()
            .sensoryFeedback(trigger: mode) { old, new in feedback(old, new) }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(shiftedKey?.label ?? key.label)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { run() }
            .accessibilityActions { if let small = key.second, !shifted { Button(small.label, action: small.action) } }
    }

    private var cap: some View {
        face
            // The label changes with the layer. A touch on it would be cancelled, one on the key goes on.
            .allowsHitTesting(false)
            .lineLimit(1).minimumScaleFactor(0.7)
            .foregroundStyle(key.style == .main ? Color(uiColor: .systemBackground) : Color.primary)
            .frame(maxWidth: .infinity, minHeight: KeySize.height, maxHeight: KeySize.height)
            .background(fill, in: .capsule)
            .overlay { if mode == .second, let small = key.second { Text(small.text).font(.title3.bold()).offset(y: -6) } }
            .scaleEffect(mode == nil ? 1 : 0.94)
            .animation(.snappy(duration: 0.12), value: mode)
            .contentShape(.capsule)
    }

    private var face: some View {
        ZStack {
            if let second = key.second {
                Text(second.text).font(.system(second.text.count > 2 ? KeySize.word : KeySize.main, design: .rounded)).opacity(shifted ? 1 : 0)
            }
            VStack(spacing: 0) {
                if let small = key.second { Text(small.text).font(.system(size: KeySize.hint, design: .rounded)).foregroundStyle(key.style == .main ? AnyShapeStyle(Color(uiColor: .systemBackground).opacity(0.8)) : AnyShapeStyle(.secondary)) }
                main.offset(y: mode == .second ? 8 : 0).opacity(mode == .second ? 0.3 : 1)
            }
            .opacity(shiftedKey == nil ? 1 : 0)
        }
    }

    @ViewBuilder private var main: some View {
        if let symbol = key.symbol { Image(systemName: symbol).font(KeySize.height < 40 ? .callout : .title3) }
        else { Text(key.id).font(.system(key.id.count > 1 ? KeySize.word : KeySize.main, design: .rounded)) }
    }

    private func feedback(_ old: Mode?, _ new: Mode?) -> SensoryFeedback? {
        if old == nil { return .impact(weight: .light) }
        return new == .second || new == .cursor ? .selection : nil
    }

    /// Asks the model, because the next key may be hit before the pad has drawn the new layer.
    private func run() {
        if model.secondLayer, let second = key.second { second.action() } else { key.action() }
    }

    private var fill: AnyShapeStyle {
        switch key.style {
        case .main: AnyShapeStyle(Color.accentColor)
        case .digit: AnyShapeStyle(scheme == .dark ? Color.white.opacity(0.20) : .white.opacity(0.85))
        case .function: AnyShapeStyle(Color.gray.opacity(scheme == .dark ? 0.24 : 0.22))
        }
    }

    private var press: some Gesture {
        DragGesture(minimumDistance: 0)
            .updating($isTouched) { _, touched, _ in touched = true }
            .onChanged { drag in
                let moved = drag.translation
                if mode == nil {
                    mode = .tap
                    holding = Task {
                        try? await Task.sleep(for: .milliseconds(380))
                        if !Task.isCancelled, mode == .tap { mode = .cursor; cursorStart = model.editor.cursor; startX = latestX }
                    }
                }
                latestX = moved.width
                switch mode {
                case .cursor:
                    let target = cursorStart + Int(((moved.width - startX) / 12).rounded())
                    if target != model.editor.cursor { model.edit { $0.moveCursor(to: target) } }
                case .tap where key.second != nil && !model.secondLayer && moved.height > 16 && moved.height > abs(moved.width): mode = .second
                case .second where moved.height < 8: mode = .tap
                default: break
                }
            }
            .onEnded { drag in
                holding?.cancel()
                let finished = mode
                mode = nil
                switch finished {
                case .second: key.second?.action()
                case .tap where abs(drag.translation.width) < 40 && drag.translation.height > -40: run()
                default: break
                }
            }
    }

    @State private var latestX = 0.0
}
