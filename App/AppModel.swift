// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Daniel Bocksteger (@regetskcob), https://github.com/regetskcob

import Foundation
import Observation
import SwiftUI
import RechenfadenKit

enum SheetView: String { case paper, canvas }
/// How the cards on the canvas write their formulas.
enum FormulaStyle: String { case simple, math }

@Observable
final class AppModel {
    private(set) var sheets: [Sheet]
    private(set) var editor: SheetEditor
    private(set) var evaluator: Evaluator
    private(set) var knob: Knob?
    private(set) var curve: [SheetEditor.CurvePoint] = []

    var view: SheetView { didSet { UserDefaults.standard.set(view.rawValue, forKey: "view") } }
    var formulas = UserDefaults.standard.string(forKey: "formulas").flatMap(FormulaStyle.init) ?? .simple { didSet { UserDefaults.standard.set(formulas.rawValue, forKey: "formulas") } }
    /// The keypad can be folded away while looking at the canvas on a small screen.
    var padOpen = true
    var secondLayer = false
    var textEntry: String? { didSet { choices = choices.filter { $0.counts(in: textEntry ?? "", sheet) } } }
    /// Lines picked from the suggestions. Their names may exist more than once.
    private var choices: [TextReader.Choice] = []
    var isNaming = false
    var isRetitling = false
    var isSuggesting = false
    /// Stays due until it was closed once, also when the app is quit in between.
    var welcome: Welcome? {
        didSet {
            guard welcome == nil, oldValue != nil else { return }
            UserDefaults.standard.removeObject(forKey: Self.welcomeKey)
            // Without a file the next start would count as the first one again.
            saveSoon()
        }
    }
    private static let welcomeKey = "welcomeIsDue"
    /// During the introduction the keypad waits until it is needed, so the results stay in view.
    var padRests = false
    var isLaserOpen = false
    var isSupporting = false
    /// The sheet that is about to leave the app.
    var sharing: Sheet?
    var isPickingSource = false
    let canvasZoom = CanvasZoom()
    let laser = LaserMeter()
    /// Fast input from a keyboard is taken as a measured value.
    var takesTypedReadings = UserDefaults.standard.bool(forKey: "typedReadings") { didSet { UserDefaults.standard.set(takesTypedReadings, forKey: "typedReadings") } }
    var alert: String?

    private var undoStack: [SheetEditor] = []
    private var redoStack: [SheetEditor] = []
    private var lastMerge: String?
    private let store: SheetStore
    private var saving: Task<Void, Never>?
    /// Off while the stored sheets exist but could not be read, so nothing overwrites them.
    private var canSave = true
    let cloud: CloudSync

    init(store: SheetStore = SheetStore(url: .applicationSupportDirectory.appending(path: "Rechenfaden/blaetter.json"))) {
        self.store = store
        cloud = CloudSync(file: store.url.deletingLastPathComponent().appending(path: "abgleich.json"))
        var loaded: [Sheet]?
        var problem: String?
        do { loaded = try store.load() } catch SheetStore.Failure.unreadable {
            canSave = false
            problem = "Die gespeicherten Blätter lassen sich gerade nicht lesen. Sie bleiben unberührt, bis dahin wird nichts gesichert. Schließe die App und öffne sie noch einmal."
        } catch {
            problem = "Die gespeicherten Blätter ließen sich nicht lesen. Die Datei liegt unverändert neben der neuen. (\(error.localizedDescription))"
        }
        let sheets = loaded.flatMap { $0.isEmpty ? nil : $0 } ?? Sheet.starters()
        let last = UserDefaults.standard.string(forKey: "sheet").flatMap(UUID.init)
        let editor = SheetEditor(sheets.first { $0.id == last } ?? sheets.first { !$0.isTemplate } ?? sheets[0])
        self.sheets = sheets
        self.editor = editor
        evaluator = Evaluator(editor.sheet)
        view = UserDefaults.standard.string(forKey: "view").flatMap(SheetView.init) ?? .paper
        alert = problem
        if loaded == nil, problem == nil { UserDefaults.standard.set(true, forKey: Self.welcomeKey) }
        if UserDefaults.standard.bool(forKey: Self.welcomeKey) { welcome = .start }
        if canSave { cloud.start(for: self, fresh: loaded == nil) }
        laser.onReading = { [weak self] reading in self?.edit { $0.measure(reading) } }
    }

    var sheet: Sheet { editor.sheet }
    var canUndo: Bool { !undoStack.isEmpty }
    var canRedo: Bool { !redoStack.isEmpty }
    /// A hardware keyboard drives the calculator unless a text field needs it.
    var catchesKeys: Bool { !isNaming && !isRetitling && !isSuggesting && welcome == nil && !isLaserOpen && !isSupporting && sharing == nil && !isPickingSource && textEntry == nil && alert == nil }

    // MARK: Introduction

    /// `step` is `nil` once all steps are done.
    struct TourState { let sheet: UUID; var step: Tour?; var start: Sheet }
    var tour: TourState?
    /// Counts up whenever the line of the current step should come into view.
    private(set) var tourPointer = 0
    private var advancing: Task<Void, Never>?

    /// `wide` when paper and canvas are both in view.
    func pointOut(wide: Bool) {
        if tour?.step == .pullThread {
            if !wide, view == .canvas { padOpen = false }
            if wide || view == .canvas { canvasZoom.showAll() }
        } else if !wide { view = .paper }
        tourPointer += 1
    }

    private func beginTour(on sheet: Sheet) {
        // The first step is about the first line.
        if let first = sheet.lines.first?.id { editor.select(first) }
        tour = TourState(sheet: sheet.id, step: .turnNumber, start: sheet)
        padRests = true
    }

    var hidesPad: Bool { padRests && tour?.sheet == sheet.id && tour?.step?.needsKeys == false }

    /// Uses the sheet that is there from the start, as long as nobody has changed it.
    func startTour() {
        view = .paper
        // The sheet may be open already, with the wheel or text field of another line.
        closeKnob()
        textEntry = nil
        guard let ready = unchanged(Tour.sheet()) else { adopt(Tour.sheet()); return }
        open(ready.id)
        beginTour(on: ready)
        tourPointer += 1
    }

    /// Goes back to an example that is still unchanged instead of adding it twice.
    func openExample(_ example: Sheet) {
        guard !Tour.matches(example) else { startTour(); return }
        if let same = unchanged(example) { open(same.id) } else { adopt(example) }
    }

    /// The examples that are not in the list already.
    var furtherExamples: [Sheet] { Self.gallery.filter { unchanged($0) == nil } }
    private static let gallery = Sheet.gallery()

    private func unchanged(_ example: Sheet) -> Sheet? {
        // `adopt` ends a sheet with an empty line.
        var adopted = example
        adopted.lines.append(Line())
        return sheets.first { !$0.isTemplate && ($0.reads(like: example) || $0.reads(like: adopted)) }
    }

    private func advanceTour() {
        advancing?.cancel()
        guard let current = tour, let step = current.step, current.sheet == sheet.id, step.isDone(from: current.start, now: editor) else { return }
        // Time to look at the result, and nothing moves while a number is still being dragged.
        advancing = Task {
            try? await Task.sleep(for: .seconds(1.2))
            guard !Task.isCancelled, tour?.step == step, tour?.sheet == sheet.id else { return }
            withAnimation(.snappy) { tour = TourState(sheet: current.sheet, step: step.next, start: sheet) }
            tourPointer += 1
            // It may have been done already.
            advanceTour()
        }
    }

    // MARK: Editing

    /// Runs one change. Changes with the same `merge` key in a row become a single undo step.
    func edit(merge: String? = nil, keepsKnob: Bool = false, _ change: (inout SheetEditor) -> Void) {
        var next = editor
        change(&next)
        next.tintSources()
        if !keepsKnob { closeKnob() }
        guard next != editor else { return }
        if next.sheet != editor.sheet {
            if merge == nil || merge != lastMerge { undoStack.append(editor) }
            if undoStack.count > 200 { undoStack.removeFirst() }
            redoStack = []
            lastMerge = merge
        } else {
            lastMerge = nil
        }
        apply(next)
    }

    private func apply(_ next: SheetEditor) {
        let changed = next.sheet != editor.sheet
        editor = next
        defer { advanceTour() }
        guard changed else { return }
        evaluator = Evaluator(next.sheet)
        if let index = sheets.firstIndex(where: { $0.id == next.sheet.id }) {
            sheets[index] = next.sheet
            sheets[index].modified = .now
        }
        refreshLinks()
        cloud.changed(next.sheet.id)
        saveSoon()
    }

    /// Passes changed results on to the sheets that calculate with them. Every device does this for itself, so it is no change to sync.
    private func refreshLinks() {
        let fresh = Workbook.refreshed(sheets)
        guard fresh != sheets else { return }
        sheets = fresh
        guard let now = fresh.first(where: { $0.id == sheet.id }), now.imports != sheet.imports else { return }
        editor.setImports(now.imports)
        evaluator = Evaluator(editor.sheet)
    }

    func undo() { step(from: \.undoStack, to: \.redoStack) }
    func redo() { step(from: \.redoStack, to: \.undoStack) }

    private func step(from: ReferenceWritableKeyPath<AppModel, [SheetEditor]>, to: ReferenceWritableKeyPath<AppModel, [SheetEditor]>) {
        guard let state = self[keyPath: from].popLast() else { return }
        self[keyPath: to].append(editor)
        lastMerge = nil
        closeKnob()
        apply(state)
    }

    /// The colors that the selected formula gives its sources.
    var tints: [UUID: Color] {
        let sources = Set(sheet.line(editor.selection)?.references ?? [])
        return Dictionary(uniqueKeysWithValues: sheet.lines.filter { sources.contains($0.id) }.compactMap { line in line.color.map { (line.id, $0) } })
    }

    /// The group being worked on, otherwise the first one with helpers to split off.
    var splittableGroup: UUID? {
        let current = sheet.heading(of: editor.selection)?.id ?? editor.selection
        return ([current] + sheet.lines.filter(\.isHeading).map(\.id)).first { !sheet.helpers(of: $0).isEmpty }
    }

    func splitHelpers(of group: UUID) { withAnimation(.snappy) { edit { $0.splitHelpers(of: group) } } }

    /// The heading of a new group, until its name field has the focus.
    var headingToName: UUID?

    func addGroup(at line: UUID? = nil) {
        view = .paper
        edit { editor in
            if let line { editor.select(line) }
            headingToName = editor.newGroup(name: "Neue Gruppe")
        }
    }

    /// Counts up whenever the hardware keyboard should write into the calculation again.
    private(set) var keyRequests = 0

    func select(_ id: UUID, cursor: Int? = nil, opensGroup: Bool = true) { keyRequests += 1; edit { $0.select(id, cursor: cursor, opensGroup: opensGroup) } }

    /// A thread pulled onto an equal number can mean several things, so the user decides.
    struct Joining { let source, target: UUID }
    var joining: Joining?

    func join(_ source: UUID, to target: UUID) {
        if editor.canCouple(source, to: target) { joining = Joining(source: source, target: target) } else { edit { $0.link(source, to: target) } }
    }

    /// What the target would come to.
    func preview(_ joining: Joining, by operation: RechenfadenKit.Operation) -> String {
        var trial = editor
        trial.link(joining.source, to: joining.target, by: operation)
        return Evaluator(trial.sheet).text(joining.target)
    }

    func press(_ atoms: Atom...) {
        keyRequests += 1
        edit { editor in atoms.forEach { editor.insert($0) } }
        secondLayer = false
    }

    // MARK: Text

    func openText(_ start: String = "") { closeKnob(); padOpen = true; textEntry = start }

    /// What Return takes from the text field. A name that is only begun is finished where the calculation waits for a value.
    var typed: (text: String, choices: [TextReader.Choice]) {
        let text = textEntry ?? ""
        guard let offer = TextReader.completion(of: text, in: sheet, without: editor.selection), offer.waits, let first = offer.lines.first else { return (text, choices) }
        return finished(with: first, from: offer.start)
    }

    private func finished(with line: Line, from start: String.Index?) -> (text: String, choices: [TextReader.Choice]) {
        let text = textEntry ?? "", before = String(text[..<(start ?? text.endIndex)])
        return (before + line.spokenName + " ", choices + [TextReader.Choice(line, after: before, in: sheet)])
    }

    func submitText() {
        let typed = typed
        guard textEntry != nil, !TextReader.read(typed.text, in: sheet).atoms.isEmpty else { return }
        edit { $0.enter(typed.text, choosing: typed.choices) }
        textEntry = nil
    }

    /// Finishes the name that is being typed. On its own it goes into the formula right away.
    func complete(with line: Line) {
        guard let text = textEntry else { return }
        let start = TextReader.completion(of: text, in: sheet, without: editor.selection)?.start ?? text.endIndex
        let next = finished(with: line, from: start)
        choices = next.choices
        textEntry = next.text
        if text[..<start].allSatisfy(\.isWhitespace) { submitText() }
    }

    func paste(_ text: String) {
        let sheet = sheet
        edit { editor in
            for row in text.split(whereSeparator: \.isNewline) { editor.add(TextReader.read(String(row), in: editor.sheet)) }
        }
        if sheet == self.sheet { alert = "Im eingefügten Text steht keine Zahl." }
    }

    // MARK: Knob

    func openKnob(line: UUID, at start: Int, cursor: Int? = nil, opensGroup: Bool = true) {
        keyRequests += 1
        let range = SheetEditor.number(in: sheet.line(line)?.atoms ?? [], at: start)
        edit(keepsKnob: true) { $0.select(line, cursor: cursor ?? range.upperBound, opensGroup: opensGroup) }
        knob = editor.knob(line: line, at: start)
        curve = knob.map { editor.curve(for: $0) } ?? []
    }

    func closeKnob() { if knob != nil { knob = nil; curve = [] } }

    var knobValue: Double { knob.flatMap { editor.value(line: $0.line, at: $0.start) } ?? 0 }

    func turnKnob(to value: Double) {
        guard let knob else { return }
        let stepped = (max(0, value) / knob.step).rounded() * knob.step
        guard abs(stepped - knobValue) > knob.step / 1000 else { return }
        edit(merge: "knob-\(knob.line)-\(knob.start)-\(knobSession)", keepsKnob: true) {
            $0.setNumber(line: knob.line, at: knob.start, to: stepped)
        }
    }

    private var knobSession = 0

    /// Ends one drag; the next one is a new undo step. The range follows if the number left it.
    func releaseKnob() {
        knobSession += 1
        guard let old = knob, knobValue > old.maximum, var wider = editor.knob(line: old.line, at: old.start) else { return }
        wider.target = old.target
        wider.baseline = old.baseline
        knob = wider
        curve = editor.curve(for: wider)
    }

    func showTarget(_ id: UUID) {
        guard let current = knob else { return }
        let next = editor.knob(current, showing: id)
        knob = next
        curve = editor.curve(for: next)
    }

    // MARK: Sheets

    func open(_ id: UUID) {
        guard id != sheet.id, let next = sheets.first(where: { $0.id == id }) else { return }
        closeKnob()
        textEntry = nil
        undoStack = []; redoStack = []; lastMerge = nil
        editor = SheetEditor(next)
        evaluator = Evaluator(next)
        canvasZoom.grid = nil
        UserDefaults.standard.set(id.uuidString, forKey: "sheet")
    }

    func addSheet() {
        let new = Sheet(title: freeTitle("Neues Blatt"))
        sheets.insert(new, at: 0)
        open(new.id)
        saveSoon()
    }

    /// "Terrasse", then "Terrasse 2". Templates may share their title with a sheet.
    private func freeTitle(_ title: String, amongTemplates: Bool = false) -> String {
        let titles = Set(sheets.filter { $0.isTemplate == amongTemplates }.map(\.title))
        return titles.contains(title) ? (2...).lazy.map { "\(title) \($0)" }.first { !titles.contains($0) } ?? title : title
    }

    var templates: [Sheet] { sheets.filter(\.isTemplate) }

    /// A copy to go on with, also for starting from a template.
    func duplicateSheet(_ id: UUID) {
        guard let original = sheets.first(where: { $0.id == id }) else { return }
        let new = original.copy(title: freeTitle(original.title))
        sheets.insert(new, at: 0)
        open(new.id)
        cloud.changed(new.id)
        // The measures to change stand at the top.
        if let first = new.lines.first?.id { edit { $0.select(first) } }
        saveSoon()
    }

    /// Keeps a copy as a template; the sheet itself stays what it is.
    func saveTemplate(from id: UUID) {
        guard let original = sheets.first(where: { $0.id == id }) else { return }
        let new = original.copy(title: freeTitle(original.title, amongTemplates: true), isTemplate: true)
        sheets.append(new)
        cloud.changed(new.id)
        saveSoon()
        alert = "„\(new.title)“ liegt jetzt bei den Vorlagen unter der Blätterliste. Tippe sie dort an, um ein neues Blatt daraus zu beginnen."
    }

    /// Adds a finished sheet, with an empty line to go on.
    func adopt(_ sheet: Sheet) {
        var new = sheet
        let isTour = Tour.matches(sheet)
        new.lines.append(Line())
        sheets.insert(new, at: 0)
        open(new.id)
        cloud.changed(new.id)
        if isTour { beginTour(on: new) }
        // A finished chain is read from its beginning.
        if let first = new.lines.first?.id { edit { $0.select(first) } }
        saveSoon()
    }

    func deleteSheet(_ id: UUID) {
        cloud.deleted(id)
        dropSheet(id)
    }

    /// Takes a sheet out of the list without telling other devices.
    func dropSheet(_ id: UUID) {
        guard let index = sheets.firstIndex(where: { $0.id == id }) else { return }
        sheets.remove(at: index)
        // Templates alone leave nothing to work on.
        if sheets.allSatisfy(\.isTemplate) { sheets.insert(Sheet(title: "Neues Blatt"), at: 0) }
        if id == sheet.id, let next = sheets[min(index, sheets.count - 1)...].first(where: { !$0.isTemplate }) ?? sheets.last(where: { !$0.isTemplate }) { open(next.id) }
        refreshLinks()
        saveSoon()
    }

    /// A sheet from another device, as a new one or in place of an existing one.
    func takeOver(_ new: Sheet, replacing old: UUID?) {
        guard let index = sheets.firstIndex(where: { $0.id == old }) else { sheets.insert(new, at: 0); refreshLinks(); saveSoon(); return }
        let replaced = sheets[index]
        sheets[index] = new
        if replaced.id != new.id { relink(from: replaced, to: new) }
        defer { refreshLinks() }
        saveSoon()
        if let step = tour?.step, tour?.sheet == old { tour = TourState(sheet: new.id, step: step, start: new) }
        guard sheet.id == old else { return }
        // It is open right now: keep the place, but undoing would bring back a version nobody has any more.
        let line = editor.selection
        closeKnob()
        undoStack = []; redoStack = []; lastMerge = nil
        editor = SheetEditor(new)
        if new.line(line) != nil { editor.select(line) }
        evaluator = Evaluator(new)
        UserDefaults.standard.set(new.id.uuidString, forKey: "sheet")
    }

    private func relink(from old: Sheet, to new: Sheet) {
        for index in sheets.indices where sheets[index].imports.contains(where: { $0.sheet == old.id }) {
            sheets[index] = Workbook.relinked(sheets[index], from: old, to: new)
            if sheets[index].id == sheet.id { editor.setImports(sheets[index].imports) }
            cloud.changed(sheets[index].id)
        }
    }

    /// Once, before the first contact with iCloud.
    func backUp() {
        let copy = store.url.deletingPathExtension().appendingPathExtension("vor-icloud.json")
        if !FileManager.default.fileExists(atPath: copy.path) { try? FileManager.default.copyItem(at: store.url, to: copy) }
    }

    // MARK: Saving

    private func saveSoon() {
        saving?.cancel()
        saving = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(600))
            if !Task.isCancelled { self?.saveNow() }
        }
    }

    @discardableResult func saveNow() -> Bool {
        saving?.cancel()
        guard canSave else { return false }
        do { try store.save(sheets); return true } catch { alert = "Speichern hat nicht geklappt: \(error.localizedDescription)"; return false }
    }
}
