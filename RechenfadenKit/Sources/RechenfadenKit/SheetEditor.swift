// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Daniel Bocksteger (@regetskcob), https://github.com/regetskcob

import Foundation

/// What the slider needs to know about the number it moves.
public struct Knob: Hashable, Sendable {
    public var line: UUID
    /// Index of the number's first digit.
    public var start: Int
    public var step: Double
    public var maximum: Double
    /// The line whose result the curve shows.
    public var target: UUID?
    /// The target's value when the knob was opened, for the difference.
    public var baseline: Double?
}

/// A sheet plus the editing state. A value type, so undo is a copy.
public struct SheetEditor: Hashable, Sendable {
    public private(set) var sheet: Sheet
    public private(set) var selection: UUID
    public private(set) var cursor: Int
    /// Explains side effects the user did not ask for directly.
    public private(set) var notice: String?

    public init(_ sheet: Sheet) {
        var sheet = sheet
        if sheet.lines.isEmpty { sheet.lines = [Line()] }
        sheet.tintSources()
        self.sheet = sheet
        let last = sheet.lines[sheet.lines.count - 1]
        selection = last.id
        cursor = last.atoms.count
    }

    private var index: Int { sheet.index(of: selection) ?? 0 }
    public var line: Line { sheet.lines[index] }
    private var previous: Atom? { cursor > 0 ? line.atoms[cursor - 1] : nil }
    public var awaitsOperand: Bool { previous?.expectsOperand ?? true }

    // MARK: Selection

    /// The canvas shows the results of a collapsed group, so selecting one there leaves the group closed.
    public mutating func select(_ id: UUID, cursor: Int? = nil, opensGroup: Bool = true) {
        guard let line = sheet.line(id) else { return }
        selection = id
        self.cursor = min(max(cursor ?? line.atoms.count, 0), line.atoms.count)
        notice = nil
        if opensGroup { reveal(id) }
    }

    public mutating func moveCursor(to position: Int) { cursor = min(max(position, 0), line.atoms.count) }

    /// One step left or right. Nothing can be typed between a function and its bracket, so that gap is skipped.
    public mutating func stepCursor(_ step: Int) {
        moveCursor(to: cursor + step)
        if cursor > 0, cursor < line.atoms.count, line.atoms[cursor - 1].isFunction, line.atoms[cursor] == .open { moveCursor(to: cursor + step) }
    }

    public mutating func selectNeighbour(_ offset: Int) {
        let lines = sheet.visibleLines
        guard let current = lines.firstIndex(where: { $0.id == selection }), lines.indices.contains(current + offset) else { return }
        select(lines[current + offset].id)
    }

    public mutating func tintSources() { sheet.tintSources() }
    public mutating func clearNotice() { notice = nil }

    // MARK: Typing

    public mutating func insert(_ atom: Atom) {
        notice = nil
        // Typing needs the whole calculation in view.
        if !line.isBlank { reveal(selection) }
        let previous = previous
        switch atom {
        case .operation(let operation):
            if line.atoms.isEmpty && operation != .subtract {
                guard let above = sheet.lines[..<index].last(where: { !$0.atoms.isEmpty }) else { return }
                put([.reference(above.id), atom])
            } else if previous?.isOperation == true {
                sheet.lines[index].atoms[cursor - 1] = atom
            } else if cursor == 0 && operation != .subtract { return } else if !awaitsOperand || operation == .subtract { put([atom]) }
        case .digit(","):
            let number = Self.number(in: line.atoms, at: cursor)
            if line.atoms[number].contains(.digit(",")) { return }
            if previous?.isDigit == true { put([atom]) } else if awaitsOperand { put(Atom.digits("0,")) }
        case .digit:
            put(previous.map { !$0.isDigit && !$0.expectsOperand } == true ? [.operation(.multiply), atom] : [atom])
        case .unit:
            guard let previous, !previous.expectsOperand else { return }
            if previous.isUnit { sheet.lines[index].atoms[cursor - 1] = atom } else { put([atom]) }
        case .percent, .squared, .close:
            if !awaitsOperand { put([atom]) }
        case .separator:
            if !awaitsOperand, isInFunction { put([atom]) }
        case .reference, .external, .open, .root, .roundUp, .roundDown, .round, .minimum, .maximum:
            put(awaitsOperand ? [atom] : [.operation(.multiply), atom])
        }
    }

    /// Whether the innermost open bracket in front of the cursor belongs to a function.
    public var isInFunction: Bool {
        var depth = 0
        for position in line.atoms[..<cursor].indices.reversed() {
            if line.atoms[position] == .close { depth += 1 }
            guard line.atoms[position] == .open else { continue }
            if depth == 0 { return position > 0 && line.atoms[position - 1].isFunction }
            depth -= 1
        }
        return false
    }

    private mutating func put(_ atoms: [Atom]) {
        let isNew = line.isBlank
        sheet.lines[index].atoms.insert(contentsOf: atoms, at: cursor)
        cursor += atoms.count
        if isNew { stayBelowCollapsedGroup() }
    }

    public mutating func backspace() {
        notice = nil
        if !line.isBlank { reveal(selection) }
        if line.atoms.isEmpty { delete(selection); return }
        guard cursor > 0 else { return }
        sheet.lines[index].atoms.remove(at: cursor - 1)
        cursor -= 1
    }

    /// Removes what stands behind the cursor.
    public mutating func deleteForward() {
        let before = cursor
        stepCursor(1)
        if cursor > before { backspace() }
    }

    /// Empties the line. Lines that used its result keep the value.
    public mutating func clear() {
        if line.atoms.isEmpty { delete(selection); return }
        let id = selection
        let message = freezeUsers(of: id, action: "geleert")
        sheet.lines[index].atoms = []
        cursor = 0
        notice = message
    }

    public mutating func delete(_ id: UUID) {
        guard let position = sheet.index(of: id) else { return }
        let message = freezeUsers(of: id, action: "gelöscht")
        let visible = sheet.visibleLines
        let above = visible.firstIndex { $0.id == id }.flatMap { $0 > 0 ? visible[$0 - 1].id : nil }
        let removed = sheet.lines.remove(at: position)
        if sheet.pinned == id { sheet.pinned = nil }
        if removed.endsGroup, sheet.lines.indices.contains(position) { sheet.lines[position].endsGroup = true }
        if sheet.lines.isEmpty { sheet.lines = [Line()] }
        if id == selection || sheet.line(selection) == nil { select(above ?? sheet.lines[0].id) } else { moveCursor(to: cursor) }
        notice = message
    }

    private mutating func freezeUsers(of id: UUID, action: String) -> String? {
        let users = sheet.lines.filter { $0.references.contains(id) }
        guard !users.isEmpty else { return nil }
        let name = sheet.name(of: id), names = users.map { sheet.name(of: $0.id) }
        let evaluator = Evaluator(sheet), result = evaluator.result(id), frozen = Self.frozen(result)
        for user in users {
            guard let position = sheet.index(of: user.id) else { continue }
            sheet.lines[position].atoms = user.atoms.flatMap { $0 == .reference(id) ? frozen : [$0] }
        }
        let value = result.quantity.map { evaluator.text($0, like: id) } ?? "0"
        return "\(name) \(action). \(names.formatted(.list(type: .and).locale(NumberText.locale))) \(users.count > 1 ? "behalten" : "behält") \(value) als festen Wert."
    }

    static func frozen(_ outcome: Outcome) -> [Atom] {
        guard let quantity = outcome.quantity else { return Atom.digits("0") }
        let unit = quantity.unitText
        let tail: [Atom] = quantity.isPercent ? [.percent] : unit.isEmpty ? [] : [.unit(unit)]
        let atoms = Atom.digits(for: quantity.value) + tail
        return quantity.value < 0 ? [.open, .operation(.subtract)] + atoms + [.close] : atoms
    }

    // MARK: Lines

    /// Goes to the next empty line or creates one below. The heading of a group is no place to type in.
    public mutating func newLine() {
        notice = nil
        let next = index + 1
        if sheet.lines.indices.contains(next), sheet.lines[next].atoms.isEmpty, sheet.group(of: sheet.lines[next].id).isEmpty { select(sheet.lines[next].id); return }
        select(insertLine(Line(), after: selection))
    }

    /// Selects the empty last line or appends one.
    public mutating func appendLine() {
        let last = sheet.lines[sheet.lines.count - 1]
        select(last.isBlank ? last.id : insertLine(Line(), after: last.id))
    }

    @discardableResult
    private mutating func insertLine(_ line: Line, after id: UUID) -> UUID {
        var line = line
        // Once cards were placed by hand, a new one goes below all others.
        let placed = sheet.lines.compactMap(\.position)
        if !placed.isEmpty { line.position = CardPosition(x: 0, y: (placed.map(\.y).max() ?? 0) + CanvasLayout.rowHeight) }
        sheet.lines.insert(line, at: (sheet.index(of: id) ?? sheet.lines.count - 1) + 1)
        return line.id
    }

    public mutating func duplicate(_ id: UUID) {
        guard let line = sheet.line(id) else { return }
        var copy = Line(name: line.name.isEmpty ? "" : line.name + " Kopie", atoms: line.atoms)
        copy.unit = line.unit
        select(insertLine(copy, after: id))
    }

    /// Shows the result in another unit, or in the usual one with `nil`.
    public mutating func setUnit(_ unit: String?, of id: UUID) {
        if let row = sheet.index(of: id) { sheet.lines[row].unit = unit }
    }

    /// Moves a line in front of another one, or to the end. A collapsed heading takes its group along.
    public mutating func move(_ id: UUID, before target: UUID?) {
        guard id != target, let line = sheet.line(id) else { return }
        var moving: Set<UUID> = [id]
        if line.isHeading, line.isCollapsed { moving.formUnion(sheet.group(of: id).map(\.id)) }
        guard target.map({ !moving.contains($0) }) ?? true else { return }
        var block = sheet.lines.filter { moving.contains($0.id) }
        block[0].endsGroup = false
        sheet.lines.removeAll { moving.contains($0.id) }
        sheet.lines.insert(contentsOf: block, at: target.flatMap { sheet.index(of: $0) } ?? sheet.lines.count)
        reveal(id)
    }

    // MARK: Pinned total

    /// Keeps the last calculated line in view, or lets go of the one that is pinned.
    public mutating func togglePin() { sheet.pinned = sheet.pinnedLine == nil ? sheet.lastLine?.id : nil }

    // MARK: Groups

    public mutating func toggleGroup(_ heading: UUID) {
        guard let row = sheet.index(of: heading), sheet.lines[row].isHeading else { return }
        sheet.lines[row].isCollapsed.toggle()
        // The group has a different size now, so its cards look for a new place together.
        for line in sheet.group(of: heading) { if let i = sheet.index(of: line.id) { sheet.lines[i].position = nil } }
        // The selection must not disappear inside the group.
        if sheet.hidden.contains(selection) { select(heading) }
    }

    /// Moves everything that only leads to the results of a group into a group of its own above it.
    public mutating func splitHelpers(of heading: UUID) {
        let helpers = sheet.helpers(of: heading), ids = Set(helpers.map(\.id))
        guard !helpers.isEmpty, let title = sheet.line(heading) else { return }
        // Both groups have a new size, so their cards look for a new place.
        for line in sheet.group(of: heading) { if let i = sheet.index(of: line.id) { sheet.lines[i].position = nil } }
        let block = sheet.lines.filter { ids.contains($0.id) }
        sheet.lines.removeAll { ids.contains($0.id) }
        guard let row = sheet.index(of: heading) else { return }
        sheet.lines.insert(contentsOf: [Line(name: Sheet.helpersName, isCollapsed: title.isCollapsed)] + block, at: row)
    }

    public mutating func insertHeading(before id: UUID, name: String) {
        guard let row = sheet.index(of: id) else { return }
        sheet.lines[row].endsGroup = false
        let heading = Line(name: name)
        sheet.lines.insert(heading, at: row)
        // The new group looks for a place of its own.
        for line in sheet.group(of: heading.id) { if let i = sheet.index(of: line.id) { sheet.lines[i].position = nil } }
    }

    /// Starts a group at the selected line, or below everything when a heading is selected. Returns its heading.
    public mutating func newGroup(name: String) -> UUID {
        notice = nil
        if line.isHeading { appendLine() }
        insertHeading(before: selection, name: name)
        select(sheet.lines[index - 1].id)
        return selection
    }

    /// From a heading into its group.
    public mutating func enterGroup() {
        guard line.isHeading, sheet.lines.indices.contains(index + 1), !line.isCollapsed else { return }
        select(sheet.lines[index + 1].id)
    }

    /// A line typed right below a collapsed group must not vanish into it.
    private mutating func stayBelowCollapsedGroup() {
        if sheet.hidden.contains(selection) { sheet.lines[index].endsGroup = true }
    }

    /// Opens the group around a line that is being worked on.
    private mutating func reveal(_ id: UUID) {
        guard sheet.hidden.contains(id), let heading = sheet.heading(of: id), let row = sheet.index(of: heading.id) else { return }
        sheet.lines[row].isCollapsed = false
    }

    public mutating func rename(_ id: UUID, to name: String) {
        if let position = sheet.index(of: id) { sheet.lines[position].name = name }
        reveal(id)
    }

    public mutating func retitle(_ title: String) { sheet.title = title }

    /// Adds a line written as text; fills the current one if it is still blank.
    public mutating func add(_ reading: TextReader.Reading) {
        guard !reading.atoms.isEmpty else { return }
        if !line.isBlank { select(insertLine(Line(), after: selection)) }
        sheet.lines[index].name = reading.name
        sheet.lines[index].atoms = reading.atoms
        cursor = reading.atoms.count
        notice = nil
        stayBelowCollapsedGroup()
    }

    /// Takes typed text. A name, or text that goes on with the calculation, lands at the cursor of the selected formula.
    /// Everything else becomes a line of its own. `choices` are lines picked by hand, for names that exist more than once.
    public mutating func enter(_ text: String, choosing choices: [TextReader.Choice] = []) {
        let reading = TextReader.read(text, in: sheet, choosing: choices, without: selection)
        guard !reading.atoms.isEmpty else { return }
        let leading = TextReader.leadingOperation(text)
        let blocked = sheet.dependents(of: selection).union([selection])
        guard reading.name.isEmpty, !line.atoms.isEmpty, !reading.atoms.contains(where: { $0.referenced.map(blocked.contains) ?? false }),
              awaitsOperand || leading != nil || reading.atoms.count == 1 && reading.atoms[0].referenced != nil else { add(reading); return }
        // "mal Breite" goes on with what is there, also when the cursor stands in front of it.
        if leading != nil, cursor == 0 { cursor = line.atoms.count }
        // As on the keypad, a new operation takes the place of the one that is waiting.
        if leading != nil, previous?.isOperation == true { sheet.lines[index].atoms.remove(at: cursor - 1); cursor -= 1 }
        // Never into the middle of a number, and not between it and its unit.
        if previous?.isDigit == true { cursor = Self.number(in: line.atoms, at: cursor).upperBound }
        while !awaitsOperand, cursor < line.atoms.count, line.atoms[cursor].isUnit || [.percent, .squared].contains(line.atoms[cursor]) { cursor += 1 }
        let evaluator = Evaluator(sheet), joint = Atom.operation(Self.joint(evaluator.result(selection).quantity, evaluator.evaluate(reading.atoms, in: sheet).quantity))
        var atoms = reading.atoms
        if !awaitsOperand, atoms[0].isOperation != true { atoms.insert(leading ?? joint, at: 0) }
        if cursor < line.atoms.count, let last = atoms.last, !last.expectsOperand {
            let next = line.atoms[cursor]
            if !next.isOperation, !next.isUnit, ![.close, .separator, .percent, .squared].contains(next) { atoms.append(joint) }
        }
        reveal(selection)
        put(atoms)
        notice = nil
    }

    /// Takes a result from a measuring device and goes on to the next field.
    ///
    /// A gap in the calculation takes it. A line that is nothing but a value of the same kind gets the new one.
    /// In any other place the value gets a line of its own and never changes a finished calculation.
    public mutating func measure(_ reading: LaserReading) {
        let value = Atom.digits(for: reading.value) + [.unit(reading.unit)]
        if Self.isPlain(line, like: reading.unit) {
            sheet.lines[index].atoms = value
        } else if awaitsOperand, !line.atoms.isEmpty || isEmptyField(line) {
            put(value)
        } else {
            if !line.atoms.isEmpty { newLine() } else if line.isHeading { appendLine() }
            cursor = 0
            put(value)
            newLine()
            return
        }
        notice = nil
        if let next = nextField(for: reading.unit) { select(next) } else { appendLine() }
    }

    /// The next line below that waits for a measured value. Finished calculations are passed over. A group ends the
    /// search, because the values in it are often fixed ones, such as the width of a board.
    private func nextField(for unit: String) -> UUID? {
        let lines = sheet.visibleLines
        guard let row = lines.firstIndex(where: { $0.id == selection }) else { return nil }
        for line in lines[(row + 1)...] {
            if isEmptyField(line) || line.atoms.last?.expectsOperand == true { return line.id }
            if line.isHeading { return nil }
            if !line.name.isEmpty, Self.isPlain(line, like: unit) { return line.id }
        }
        return nil
    }

    /// A name still without a value, as opposed to the heading of a group.
    private func isEmptyField(_ line: Line) -> Bool { line.isHeading && sheet.group(of: line.id).isEmpty }

    private static func isPlain(_ line: Line, like unit: String) -> Bool {
        guard let last = line.atoms.last, last == .unit(unit) || (unit == "m" && last == .unit("cm")), line.atoms.count > 1 else { return false }
        return line.atoms.dropLast().allSatisfy(\.isDigit)
    }

    // MARK: References

    /// Tapping a result: fills the gap in the current line, or continues calculating in a new one.
    public mutating func use(_ id: UUID) {
        if id != selection, awaitsOperand {
            if refuseCycle(from: id, into: selection) { return }
            insert(.reference(id))
        } else {
            let last = sheet.lines[sheet.lines.count - 1]
            select(last.isBlank && last.id != id ? last.id : insertLine(Line(), after: last.id))
            insert(.reference(id))
        }
    }

    /// Takes a value from another sheet: into the gap of the current calculation, or as a named line of its own.
    /// `line` is `nil` for the total. The value itself comes with `Workbook.refreshed`.
    public mutating func use(_ source: Sheet, line: UUID?) {
        let known = sheet.imports.first { $0.sheet == source.id && $0.line == line }
        let entry = known ?? Import(sheet: source.id, line: line, name: source.title + (line.map { " › " + source.name(of: $0) } ?? ""))
        if known == nil { sheet.imports.append(entry) }
        if !self.line.atoms.isEmpty, awaitsOperand { insert(.external(entry.id)); return }
        if !self.line.isBlank, !isEmptyField(self.line) { appendLine() }
        cursor = 0
        if self.line.name.isEmpty { sheet.lines[index].name = line.map { source.name(of: $0) } ?? source.title }
        sheet.lines[index].unit = (line ?? source.total()?.id).flatMap { source.line($0)?.unit }
        put([.external(entry.id)])
        stayBelowCollapsedGroup()
    }

    public mutating func setImports(_ imports: [Import]) { sheet.imports = imports }

    /// Whether the target is just a typed number that equals the source, so the thread may mean "take over the value".
    public func canCouple(_ source: UUID, to target: UUID) -> Bool {
        guard source != target, sheet.line(target)?.isConstant == true, !sheet.dependents(of: target).contains(source) else { return false }
        let evaluator = Evaluator(sheet)
        guard let a = evaluator.result(source).quantity, let b = evaluator.result(target).quantity else { return false }
        return a.isPercent == b.isPercent && Parser.sameDimensions(a, b) && abs(a.value - b.value) <= 1e-9 * max(1, abs(a.value))
    }

    /// The target gives up its own number and follows the source from now on.
    public mutating func couple(_ source: UUID, to target: UUID) {
        guard source != target, let position = sheet.index(of: target), !refuseCycle(from: source, into: target) else { return }
        sheet.lines[position].atoms = [.reference(source)]
        select(target, opensGroup: false)
    }

    /// Dragging a thread from one card to another. Unless told otherwise, same units add up and everything else multiplies.
    public mutating func link(_ source: UUID, to target: UUID, by operation: Operation? = nil) {
        guard source != target, let position = sheet.index(of: target), !refuseCycle(from: source, into: target) else { return }
        let evaluator = Evaluator(sheet)
        var atoms = sheet.lines[position].atoms
        if let last = atoms.last, !last.expectsOperand {
            atoms.append(.operation(operation ?? Self.joint(evaluator.result(target).quantity, evaluator.result(source).quantity)))
        }
        atoms.append(.reference(source))
        sheet.lines[position].atoms = atoms
        select(target, opensGroup: false)
    }

    private static func joint(_ a: Quantity?, _ b: Quantity?) -> Operation {
        guard let a, let b, !a.isPercent, !b.isPercent else { return .multiply }
        return Parser.sameDimensions(a, b) ? .add : .multiply
    }

    private mutating func refuseCycle(from source: UUID, into target: UUID) -> Bool {
        guard sheet.dependents(of: target).contains(source) else { return false }
        notice = "Das ergäbe einen Kreis: \(sheet.name(of: source)) hängt schon von \(sheet.name(of: target)) ab."
        return true
    }

    /// Replaces a reference by its current value.
    public mutating func unlink(line id: UUID, at position: Int) {
        guard let row = sheet.index(of: id), sheet.lines[row].atoms.indices.contains(position),
              case let atom = sheet.lines[row].atoms[position], atom.referenced ?? atom.imported != nil else { return }
        let frozen = Self.frozen(Evaluator(sheet).evaluate([atom], in: sheet))
        sheet.lines[row].atoms.replaceSubrange(position...position, with: frozen)
        select(id, cursor: position + frozen.count)
        notice = "Verweis gelöst. Hier steht jetzt ein fester Wert."
    }

    // MARK: Numbers

    /// Range of the digits around `position`; empty if there are none.
    public static func number(in atoms: [Atom], at position: Int) -> Range<Int> {
        var lower = min(max(position, 0), atoms.count), upper = lower
        while lower > 0, atoms[lower - 1].isDigit { lower -= 1 }
        while upper < atoms.count, atoms[upper].isDigit { upper += 1 }
        return lower..<upper
    }

    public func value(line id: UUID, at start: Int) -> Double? {
        guard let atoms = sheet.line(id)?.atoms else { return nil }
        let range = Self.number(in: atoms, at: start)
        guard !range.isEmpty else { return nil }
        return Parser.number(atoms[range].map { if case .digit(let d) = $0 { d } else { "" } }.joined())
    }

    public func knob(line id: UUID, at start: Int) -> Knob? {
        guard let value = value(line: id, at: start), (value * 2).isFinite, let atoms = sheet.line(id)?.atoms else { return nil }
        let step: Double = value > 0 && value < 1 ? 0.01 : value < 20 ? 0.1 : value < 200 ? 1 : pow(10, floor(log10(value)) - 1)
        let target = sheet.target(of: id)
        return Knob(
            line: id, start: Self.number(in: atoms, at: start).lowerBound, step: step,
            maximum: value == 0 ? 10 : (value * 2 / step).rounded(.up) * step, target: target,
            baseline: target.flatMap { Evaluator(sheet).result($0).quantity?.value }
        )
    }

    /// Shows another end of the chain for the same number.
    public func knob(_ knob: Knob, showing target: UUID) -> Knob {
        var knob = knob
        knob.target = target
        knob.baseline = Evaluator(sheet).result(target).quantity?.value
        return knob
    }

    public mutating func setNumber(line id: UUID, at start: Int, to value: Double) {
        guard let row = sheet.index(of: id) else { return }
        let range = Self.number(in: sheet.lines[row].atoms, at: start)
        guard !range.isEmpty else { return }
        let digits = Atom.digits(for: max(0, value))
        sheet.lines[row].atoms.replaceSubrange(range, with: digits)
        select(id, cursor: range.lowerBound + digits.count, opensGroup: false)
    }

    public struct CurvePoint: Hashable, Sendable, Identifiable {
        public var x: Double, y: Double
        public var id: Double { x }
    }

    /// The target's result over the whole range of the knob.
    public func curve(for knob: Knob, samples: Int = 40) -> [CurvePoint] {
        guard let target = knob.target else { return [] }
        return (0...samples).compactMap { step in
            var copy = self
            let x = knob.maximum * Double(step) / Double(samples)
            copy.setNumber(line: knob.line, at: knob.start, to: x)
            return Evaluator(copy.sheet).result(target).quantity.map { CurvePoint(x: x, y: $0.value) }
        }
    }

    // MARK: Cards

    /// Moving the first card fixes the automatic layout of all others.
    public mutating func place(_ id: UUID, at position: CardPosition, layout: [UUID: CardPosition]) {
        for row in sheet.lines.indices where sheet.lines[row].position == nil { sheet.lines[row].position = layout[sheet.lines[row].id] }
        if let row = sheet.index(of: id) { sheet.lines[row].position = CardPosition(x: position.x, y: max(0, position.y)) }
    }

    public mutating func tidy() { for row in sheet.lines.indices { sheet.lines[row].position = nil } }
}
