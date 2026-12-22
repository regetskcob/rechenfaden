import SwiftUI
import RechenfadenKit

/// Takes hardware keys, copy and paste while no text field is active.
struct KeyCatcher: UIViewRepresentable {
    let model: AppModel
    let active: Bool

    func makeUIView(context: Context) -> CatcherView { CatcherView(model: model) }

    func updateUIView(_ view: CatcherView, context: Context) {
        view.active = active
        // After the current update, so a text field that is just closing has let go.
        Task { view.claim() }
    }

    final class CatcherView: UIView {
        let model: AppModel
        var active = false
        private var burst = KeyBurst()
        private var waiting: Task<Void, Never>?

        init(model: AppModel) { self.model = model; super.init(frame: .zero) }
        @available(*, unavailable) required init?(coder: NSCoder) { fatalError("not used") }

        override var canBecomeFirstResponder: Bool { true }
        override func didMoveToWindow() { super.didMoveToWindow(); Task { claim() } }
        func claim() { if active, window != nil, !isFirstResponder { becomeFirstResponder() } }

        override func canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool {
            switch action {
            case #selector(copy(_:)): !model.evaluator.text(model.editor.selection).isEmpty
            case #selector(paste(_:)): UIPasteboard.general.hasStrings
            default: false
            }
        }
        override func copy(_ sender: Any?) { UIPasteboard.general.string = model.evaluator.text(model.editor.selection) }
        override func paste(_ sender: Any?) { if let text = UIPasteboard.general.string { model.paste(text) } }

        // Arrow keys would otherwise move the system focus instead of the cursor.
        override var keyCommands: [UIKeyCommand]? {
            [UIKeyCommand.inputLeftArrow, UIKeyCommand.inputRightArrow, UIKeyCommand.inputUpArrow, UIKeyCommand.inputDownArrow].map {
                let command = UIKeyCommand(input: $0, modifierFlags: [], action: #selector(arrow(_:)))
                command.wantsPriorityOverSystemBehavior = true
                return command
            }
        }

        @objc private func arrow(_ command: UIKeyCommand) {
            endBurst()
            switch command.input {
            case UIKeyCommand.inputLeftArrow: model.edit { $0.stepCursor(-1) }
            case UIKeyCommand.inputRightArrow: model.edit { $0.stepCursor(1) }
            case UIKeyCommand.inputUpArrow: model.edit { $0.selectNeighbour(-1) }
            default: model.edit { $0.selectNeighbour(1) }
            }
        }

        override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
            let unhandled = presses.filter { press in press.key.map { !collect($0, at: press.timestamp) } ?? true }
            if !unhandled.isEmpty { super.pressesBegan(unhandled, with: event) }
        }

        /// Holds characters back for a moment, until it is clear whether a device or a person types them.
        private func collect(_ key: UIKey, at time: TimeInterval) -> Bool {
            let plain = key.modifierFlags.isDisjoint(with: [.command, .control, .alternate])
            let isReturn = [.keyboardReturnOrEnter, .keypadEnter].contains(key.keyCode)
            guard model.takesTypedReadings, plain, let character = isReturn ? "\n" : key.characters.first, burst.accepts(character) else {
                endBurst()
                return handle(key)
            }
            if let earlier = burst.add(character, at: time) { settle(earlier) }
            if isReturn { endBurst(); return true }
            waiting?.cancel()
            waiting = Task { [weak self] in
                try? await Task.sleep(for: .seconds(KeyBurst.pause))
                if !Task.isCancelled { self?.endBurst() }
            }
            return true
        }

        private func endBurst() {
            waiting?.cancel()
            if !burst.isEmpty { settle(burst.finish()) }
        }

        private func settle(_ outcome: KeyBurst.Outcome) {
            switch outcome {
            case .measured(let reading):
                // A connected device that also types has already delivered this value.
                if model.laser.state != .ready { model.edit { $0.measure(reading) } }
            case .typed(let text):
                for character in text { if character == "\n" { model.edit { $0.newLine() } } else { _ = handle(character, all: String(character)) } }
            }
        }

        private func handle(_ key: UIKey) -> Bool {
            if key.modifierFlags.contains(.command) || key.modifierFlags.contains(.control) { return false }
            switch key.keyCode {
            case .keyboardReturnOrEnter, .keypadEnter: model.edit { $0.newLine() }; return true
            case .keyboardDeleteOrBackspace: model.edit { $0.backspace() }; return true
            case .keyboardEscape: model.closeKnob(); return true
            default: break
            }
            return key.characters.first.map { handle($0, all: key.characters) } ?? false
        }

        private func handle(_ character: Character, all characters: String) -> Bool {
            switch character {
            case "0"..."9": model.press(.digit(String(character)))
            case ",", ".": model.press(.digit(","))
            case "+": model.press(.operation(.add))
            case "-", "−": model.press(.operation(.subtract))
            case "*", "×": model.press(.operation(.multiply))
            case "/", ":", "÷": model.press(.operation(.divide))
            case "%": model.press(.percent)
            case "(": model.press(.open)
            case ")": model.press(.close)
            case "²", "^": model.press(.squared)
            case "√": model.press(.root)
            case "€": model.press(.unit("€"))
            case "=": model.edit { $0.newLine() }
            case "m" where afterNumber, "h" where afterNumber: model.press(.unit(String(character)))
            default:
                guard character.isLetter else { return false }
                model.openText(characters)
            }
            return true
        }

        private var afterNumber: Bool {
            let cursor = model.editor.cursor
            return cursor > 0 && model.editor.line.atoms[cursor - 1].isDigit
        }
    }
}
