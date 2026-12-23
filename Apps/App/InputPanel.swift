// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Daniel Bocksteger (@regetskcob), https://github.com/regetskcob

import SwiftUI
import RechenfadenKit

/// The floating glass panel: number wheel, keypad or text entry.
struct InputPanel: View {
    @Environment(AppModel.self) private var model
    /// On the small canvas the keypad only opens on request.
    let foldable: Bool

    var body: some View {
        // The system keyboard needs the room while a name is typed.
        if !model.isNaming {
            VStack(spacing: 8) {
                if let notice = model.editor.notice { NoticeView(text: notice) }
                if model.laser.isInUse { LaserBar() }
                if (model.hidesPad && model.textEntry == nil || foldable && !model.padOpen) && model.knob == nil { folded } else {
                    VStack(spacing: 12) {
                        if model.knob != nil { KnobView() }
                        if model.textEntry != nil { TextEntryView() } else if !model.hidesPad, !foldable || model.padOpen { Keypad(foldable: foldable) }
                    }
                    .padding(KeySize.padding)
                    .glassEffect(.regular, in: .rect(cornerRadius: KeySize.corner))
                }
            }
            .frame(maxWidth: model.textEntry == nil ? KeySize.width : 480)
            .padding(.horizontal, 10)
            .padding(.bottom, 8)
            .animation(.snappy(duration: 0.25), value: model.knob == nil)
            .animation(.snappy(duration: 0.25), value: model.padOpen)
            .animation(.snappy(duration: 0.25), value: model.hidesPad)
            .animation(.snappy(duration: 0.25), value: model.editor.notice)
            .animation(.snappy(duration: 0.25), value: model.laser.isInUse)
        }
    }

    @ViewBuilder private var folded: some View {
        let label = Label("\(model.sheet.name(of: model.editor.selection)) bearbeiten", systemImage: "keyboard")
            .lineLimit(1).frame(maxWidth: .infinity).padding(.vertical, 6)
        // Next to a hint of the introduction it must not look like the thing to do.
        if model.hidesPad { Button(action: openPad) { label }.buttonStyle(.glass) } else {
            Button(action: openPad) { label.foregroundStyle(Color(uiColor: .systemBackground)) }.buttonStyle(.glassProminent)
        }
    }

    private func openPad() { model.padOpen = true; model.padRests = false }
}

private struct NoticeView: View {
    @Environment(AppModel.self) private var model
    let text: String

    var body: some View {
        Text(text).font(.footnote).frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 18).padding(.vertical, 12)
            .glassEffect(.regular, in: .rect(cornerRadius: 22))
            .onTapGesture { dismiss() }
            .task(id: text) {
                try? await Task.sleep(for: .seconds(7))
                if !Task.isCancelled { dismiss() }
            }
            .onAppear { AccessibilityNotification.Announcement(text).post() }
    }

    private func dismiss() { model.edit(keepsKnob: true) { $0.clearNotice() } }
}

// MARK: - Text

private struct TextEntryView: View {
    @Environment(AppModel.self) private var model
    @FocusState private var focused: Bool

    var body: some View {
        let text = model.textEntry ?? ""
        let reading = TextReader.read(model.typed.text, in: model.sheet)
        let own = model.editor.selection, offers = TextReader.completion(of: text, in: model.sheet, without: own)?.lines ?? []
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                TextField(isFormula ? "Name oder Rechnung" : "Rabatt: 5 % von Dielen", text: Binding(get: { text }, set: { model.textEntry = $0 }))
                    .textFieldStyle(.plain).font(.title3).focused($focused).submitLabel(.done)
                    .autocorrectionDisabled()
                    .onSubmit { model.submitText(); if model.textEntry != nil { focused = true } }
                Button("Schließen", systemImage: "xmark") { model.textEntry = nil }
                    .labelStyle(.iconOnly).buttonStyle(.bordered).buttonBorderShape(.circle)
            }
            if !offers.isEmpty { names(offers) }
            if reading.atoms.isEmpty {
                if offers.isEmpty, isFormula, text.isEmpty { names(model.sheet.lines.filter { !$0.name.isEmpty && model.sheet.canLink($0.id, to: own) }) } else if offers.isEmpty { ScrollView(.horizontal) {
                    HStack {
                        ForEach(examples, id: \.self) { example in
                            Button(example) { model.textEntry = example }.buttonStyle(.bordered).buttonBorderShape(.capsule)
                        }
                    }
                }
                .scrollIndicators(.hidden)
                }
            } else {
                let trial = trial, outcome = trial.outcome
                HStack(alignment: .firstTextBaseline) {
                    Text(trial.text)
                        .font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
                    Spacer()
                    Text(outcome.error ?? outcome.text).font(.system(.headline, design: .rounded))
                        .foregroundStyle(outcome.error == nil ? Color.primary : .red)
                    Button { model.submitText() } label: { Text("Übernehmen").foregroundStyle(Color(uiColor: .systemBackground)) }.buttonStyle(.borderedProminent).buttonBorderShape(.capsule)
                }
            }
        }
        .padding(6)
        .onAppear { focused = true }
        .onExitCommandIfAvailable { model.textEntry = nil }
    }

    /// Whether there is a calculation the text can go into.
    private var isFormula: Bool { !model.editor.line.atoms.isEmpty }

    private func names(_ lines: [Line]) -> some View {
        ScrollView(.horizontal) {
            HStack {
                ForEach(lines) { line in
                    Button { model.complete(with: line) } label: { HStack(spacing: 6) { SourceDot(line: line); Text(line.name) } }
                        .buttonStyle(.bordered).buttonBorderShape(.capsule).tint(line.color)
                        .foregroundStyle(Color.primary)
                }
            }
        }
        .scrollIndicators(.hidden)
    }

    /// The line as it would be, so it is clear whether the text goes into the formula or below it.
    private var trial: (text: String, outcome: Outcome) {
        var editor = model.editor
        let typed = model.typed
        editor.enter(typed.text, choosing: typed.choices)
        let line = editor.line, name = line.name.isEmpty ? "" : line.name + ": "
        return (name + editor.sheet.expressionText(line.atoms), Evaluator(editor.sheet).evaluate(line.atoms, in: editor.sheet))
    }

    private var examples: [String] {
        let evaluator = model.evaluator
        let money = model.sheet.lines.last { !$0.name.isEmpty && evaluator.result($0.id).quantity?.unitText == "€" }
        return (money.map { ["19 % auf \($0.name)", "Rabatt: 5 % von \($0.name)"] } ?? []) + ["3 Stunden mal 45 €/h", "aufrunden(46 / 4)", "max(2; 46 / 4)", "runden(10 € / 3; 2)"]
    }
}

private extension View {
    @ViewBuilder func onExitCommandIfAvailable(_ action: @escaping () -> Void) -> some View {
        onKeyPress(.escape) { action(); return .handled }
    }
}

// MARK: - Knob

private struct KnobView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if let knob = model.knob, let line = model.sheet.line(knob.line) {
            VStack(spacing: 6) {
                if let target = knob.target { header(knob, target) ; CurveView(points: model.curve, x: model.knobValue, maximum: knob.maximum) { model.evaluator.text(Quantity($0, model.evaluator.result(target).quantity?.dimensions ?? [:]), like: target) } }
                Slider(
                    value: Binding(get: { min(model.knobValue, knob.maximum) }, set: { model.turnKnob(to: $0) }), in: 0...knob.maximum
                ) { Text(label(line, knob)) } onEditingChanged: { if !$0 { model.releaseKnob() } }
                HStack {
                    Text("0")
                    Spacer()
                    Text(label(line, knob)).foregroundStyle(.primary)
                    Spacer()
                    Text(NumberText.string(knob.maximum))
                }
                .font(.system(.footnote, design: .rounded)).monospacedDigit().foregroundStyle(.secondary)
            }
            .padding(.horizontal, 8).padding(.top, 4)
            .sensoryFeedback(.selection, trigger: model.knobValue)
        }
    }

    private func label(_ line: Line, _ knob: Knob) -> String {
        let end = SheetEditor.number(in: line.atoms, at: knob.start).upperBound
        var tail = ""
        if end < line.atoms.count, line.atoms[end].isUnit || line.atoms[end] == .percent { tail = model.sheet.expressionText([line.atoms[end]]) }
        return "\(model.sheet.name(of: line.id)) \(NumberText.string(model.knobValue))\(tail)"
    }

    private func header(_ knob: Knob, _ target: UUID) -> some View {
        let ends = model.sheet.targets(of: knob.line), outcome = model.evaluator.result(target)
        return HStack(alignment: .firstTextBaseline) {
            if ends.count > 1 {
                Menu {
                    Picker("Kurve zeigt", selection: Binding(get: { target }, set: { model.showTarget($0) })) {
                        ForEach(ends, id: \.self) { Text(model.sheet.name(of: $0)).tag($0) }
                    }
                } label: {
                    HStack(spacing: 4) { Text(model.sheet.name(of: target)); Image(systemName: "chevron.up.chevron.down").imageScale(.small) }
                }
                .buttonStyle(.borderless)
            } else {
                Text(model.sheet.name(of: target)).foregroundStyle(.secondary)
            }
            Spacer()
            if let now = outcome.quantity, let before = knob.baseline, abs(now.value - before) > 1e-9 {
                let change = model.evaluator.text(Quantity(abs(now.value - before), now.dimensions, isPercent: now.isPercent), like: target)
                Text((now.value > before ? "+" : "−") + change).font(.system(.subheadline, design: .rounded)).foregroundStyle(.secondary)
            }
            Text(outcome.error ?? model.evaluator.text(target)).font(.system(.title3, design: .rounded, weight: .semibold)).monospacedDigit()
                .contentTransition(.numericText())
        }
    }
}

/// The end result over the whole range of the slider below it.
private struct CurveView: View {
    let points: [SheetEditor.CurvePoint]
    let x: Double
    let maximum: Double
    let label: (Double) -> String
    /// Half a slider thumb, so the dot stands exactly above it.
    private let inset = 16.0

    var body: some View {
        let low = min(0, points.map(\.y).min() ?? 0), high = max(low + 1e-9, points.map(\.y).max() ?? 1)
        Canvas { context, size in
            func place(_ px: Double, _ py: Double) -> CGPoint {
                CGPoint(x: inset + (size.width - 2 * inset) * px / maximum, y: size.height - 4 - (size.height - 12) * (py - low) / (high - low))
            }
            var path = Path()
            path.addLines(points.map { place($0.x, $0.y) })
            let zero = place(0, 0).y
            var area = path
            if let first = points.first, let last = points.last {
                area.addLine(to: CGPoint(x: place(last.x, 0).x, y: zero)); area.addLine(to: CGPoint(x: place(first.x, 0).x, y: zero)); area.closeSubpath()
            }
            context.fill(area, with: .color(.accentColor.opacity(0.10)))
            context.stroke(Path { $0.move(to: CGPoint(x: inset, y: zero)); $0.addLine(to: CGPoint(x: size.width - inset, y: zero)) }, with: .color(.secondary.opacity(0.4)))
            context.stroke(path, with: .color(.accentColor), style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
            guard let y = value(at: min(x, maximum)) else { return }
            let dot = place(min(x, maximum), y)
            context.stroke(Path { $0.move(to: dot); $0.addLine(to: CGPoint(x: dot.x, y: size.height)) }, with: .color(.secondary.opacity(0.6)))
            context.fill(Path(ellipseIn: CGRect(x: dot.x - 6, y: dot.y - 6, width: 12, height: 12)), with: .color(.accentColor))
        }
        .frame(height: 64)
        .overlay(alignment: .topLeading) {
            Text(label(high)).font(.caption2).foregroundStyle(.secondary).padding(.leading, inset)
        }
        .accessibilityHidden(true)
    }

    private func value(at x: Double) -> Double? {
        guard let right = points.firstIndex(where: { $0.x >= x }) else { return points.last?.y }
        guard right > 0 else { return points[0].y }
        let a = points[right - 1], b = points[right]
        return a.y + (b.y - a.y) * (x - a.x) / (b.x - a.x)
    }
}
