// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Daniel Bocksteger (@regetskcob), https://github.com/regetskcob

import Foundation
import Testing
@testable import RechenfadenKit

/// The example with everything in one group, as it was before the helpers got their own.
private func terrace() -> SheetEditor {
    var sheet = Sheet.examples()[0]
    let first = sheet.lines.firstIndex { $0.name == "Hilfsrechnungen" }!, second = sheet.lines.firstIndex { $0.name == "Einkaufszettel" }!
    sheet.lines[first] = sheet.lines.remove(at: second)
    return SheetEditor(sheet)
}
private extension SheetEditor {
    func id(_ name: String) -> UUID { sheet.lines.first { $0.name == name }!.id }
    func result(_ name: String) -> String { let r = Evaluator(sheet).result(id(name)); return r.error ?? r.text }
    var current: String { let r = Evaluator(sheet).result(selection); return r.error ?? r.text }
    mutating func type(_ atoms: Atom...) { atoms.forEach { insert($0) } }
}

@Suite struct Calculation {
    @Test func exampleSheets() {
        let e = terrace()
        #expect(e.result("Fläche") == "24 m²")
        #expect(e.result("Dielen") == "1.248 €")
        #expect(e.result("Zuschlag") == "124,80 €")
        #expect(Evaluator(e.sheet).text(e.id("Dielenbreite")) == "14,5 cm")
        #expect(e.result("Leistenreihen") == "11")
        #expect(e.result("Leisten") == "17 Stk")
        #expect(e.result("Stelzlager") == "143 Stk")
        #expect(e.result("Schrauben") == "924 Stk")
        #expect(e.result("Dielen nötig") == "46 Stk")
        #expect(e.result("Pakete") == "12")
        #expect(e.result("Gesamt") == "1.816,80 €")
        let power = SheetEditor(Sheet.examples()[1])
        #expect(power.result("Im Jahr") == "1.142 €")
        #expect(power.result("Abschlag") == "95,17 €")
    }

    @Test(arguments: [
        ("Rabatt: 5 % von Dielen", "62,40 €"), ("19 % auf Gesamt", "2.161,99 €"), ("20 % von 480 €", "96 €"),
        ("3 Stunden mal 45 €/h", "135 €"), ("Miete 400 € Strom 60 €", "460 €"), ("1.250,50 € / 2", "625,25 €"),
        ("6 m + 50 cm", "6,5 m"), ("12 € durch 0", "Teilen durch null"), ("(2 + 3) mal 4", "20"), ("100 € - 10 %", "90 €"),
        ("√(16 m²)", "4 m"), ("1 / 3", "0,333333"), ("-5 + 2", "−3"), ("2 + 3 * 4", "14"), ("10 : 4", "2,5"), ("3²", "9"),
        ("Fläche + Dielen", "m² und € passen nicht zusammen"), ("1.5 * 2", "3"), ("7", "7"), ("aufrunden(7 / 2)", "4"), ("aufrunden(6 / 2)", "3"), ("aufrunden(0,3 / 0,1)", "3"), ("√(0 - 4)", "Wurzel aus negativer Zahl"),
    ])
    func text(_ input: String, _ expected: String) {
        let e = terrace(), reading = TextReader.read(input, in: e.sheet)
        let outcome = Evaluator(e.sheet).evaluate(reading.atoms, in: e.sheet)
        #expect((outcome.error ?? outcome.text) == expected)
    }

    @Test func readsNames() {
        let sheet = terrace().sheet
        #expect(TextReader.read("Lieferung: 79 €", in: sheet).name == "Lieferung")
        #expect(TextReader.read("10 : 4", in: sheet).name == "")
        #expect(TextReader.read("nur Text", in: sheet).atoms.isEmpty)
    }

    @Test func cyclesAreReportedNotFollowed() {
        let a = UUID(), b = UUID()
        let sheet = Sheet(title: "", lines: [Line(id: a, atoms: [.reference(b)]), Line(id: b, atoms: [.reference(a)])])
        #expect(Evaluator(sheet).result(a).error?.hasPrefix("Kreisbezug") == true)
    }

    @Test func manyDiamondsStayFast() {
        var lines = [Line(atoms: Atom.digits("1"))]
        for _ in 0..<60 { let p = lines.last!.id; lines.append(Line(atoms: [.reference(p), .operation(.add), .reference(p)])) }
        #expect(Evaluator(Sheet(title: "", lines: lines)).result(lines.last!.id).quantity?.value == pow(2, 60))
    }
}

@Suite struct Editing {
    @Test func resultFillsGapThenContinues() {
        var e = terrace()
        e.use(e.id("Gesamt")); e.type(.operation(.divide), .digit("2"))
        #expect(e.current == "908,40 €")
        e.newLine(); e.insert(.operation(.multiply))
        #expect(e.line.atoms.count == 2)
    }

    @Test func tapOnFinishedLineStartsNewOne() {
        var e = terrace()
        e.select(e.id("Breite")); e.use(e.id("Gesamt"))
        #expect(e.current == "1.816,80 €")
        #expect(e.result("Breite") == "4 m")
    }

    @Test func numberChangesFlowThrough() throws {
        var e = terrace()
        let knob = try #require(e.knob(line: e.id("Breite"), at: 0))
        #expect(knob.maximum == 8)
        #expect(knob.target == e.id("Gesamt"))
        e.setNumber(line: knob.line, at: knob.start, to: 5)
        #expect(e.result("Gesamt") == "2.271 €")
        let curve = e.curve(for: knob)
        #expect(curve.count == 41)
        #expect(abs(curve.last!.y - 3633.6) < 0.001)
    }

    @Test func shoppingListRoundsUp() {
        var e = terrace()
        e.setNumber(line: e.id("Dielen pro Paket"), at: 0, to: 5)
        #expect(e.result("Pakete") == "10")
        e.setNumber(line: e.id("Verschnitt"), at: 0, to: 0)
        #expect(e.result("Dielen nötig") == "42 Stk")
        #expect(e.result("Gesamt") == "1.692 €")
    }

    @Test func curveCanShowAnotherResult() throws {
        let e = terrace(), knob = try #require(e.knob(line: e.id("Breite"), at: 0))
        #expect(e.sheet.targets(of: knob.line) == ["Gesamt", "Pakete", "Leisten", "Stelzlager", "Schrauben"].map(e.id))
        #expect(e.knob(knob, showing: e.id("Pakete")).baseline == 12)
    }

    @Test func clearingKeepsValueForUsers() {
        var e = terrace()
        e.select(e.id("Fläche")); e.clear()
        #expect(e.result("Gesamt") == "1.816,80 €")
        #expect(e.notice == "Fläche geleert. Dielen, Unterbau und Dielen nötig behalten 24 m² als festen Wert.")
    }

    @Test func deletingKeepsValueForUsers() {
        var e = terrace()
        e.delete(e.id("Dielen"))
        #expect(e.result("Gesamt") == "1.816,80 €")
    }

    @Test func refusesCycles() {
        var e = terrace()
        let before = e.sheet
        e.link(e.id("Gesamt"), to: e.id("Länge"))
        #expect(e.sheet == before)
        #expect(e.notice?.contains("Kreis") == true)
    }

    @Test func linkingAddsOrMultiplies() {
        var e = terrace()
        e.link(e.id("Länge"), to: e.id("Breite"))
        #expect(e.result("Breite") == "10 m")
        e = terrace()
        e.link(e.id("Dielen"), to: e.id("Fläche"))
        #expect(e.notice != nil)
    }

    @Test func constantsAreShownOnce() {
        func once(_ atoms: Atom...) -> Bool {
            var e = SheetEditor(Sheet(title: ""))
            atoms.forEach { e.insert($0) }
            return Evaluator(e.sheet).repeatsInput(e.sheet.line(e.selection)!, in: e.sheet)
        }
        #expect(once(.digit("4"), .unit("m")))
        #expect(once(.digit("4"), .digit("0"), .unit("cm")))
        #expect(once(.digit("1"), .digit("0"), .percent))
        #expect(once(.digit("1"), .digit("2"), .digit("0"), .digit("0"), .unit("€")))
        #expect(once(.digit("2"), .digit(","))) // still typing
        #expect(!once(.digit("2"), .operation(.multiply), .digit("3")))
        #expect(!once(.root, .digit("9")))
        #expect(!once())
        let e = terrace()
        #expect(!Evaluator(e.sheet).repeatsInput(e.sheet.line(e.id("Fläche"))!, in: e.sheet))
    }

    @Test func equalMeasuresCanBeCoupled() {
        var e = terrace()
        let width = e.id("Breite"), batten = e.id("Leistenlänge")
        #expect(e.canCouple(width, to: batten))
        #expect(!e.canCouple(e.id("Länge"), to: batten)) // 6 m, not 4 m
        #expect(!e.canCouple(width, to: width))
        #expect(!e.canCouple(e.id("Schrauben je Kreuzung"), to: e.id("Dielen pro Paket")))
        #expect(!e.canCouple(width, to: e.id("Fläche"))) // a calculation, not a typed number

        var product = e, sum = e
        product.link(width, to: batten, by: .multiply)
        #expect(product.result("Leistenlänge") == "16 m²")
        sum.link(width, to: batten)
        #expect(sum.result("Leistenlänge") == "8 m")

        e.couple(width, to: batten)
        #expect(e.result("Leistenlänge") == "4 m")
        #expect(e.sheet.sources(of: batten) == [width])
        #expect(!e.canCouple(batten, to: width)) // would go round in a circle
        e.select(width, cursor: 1)
        e.type(.digit("5"))
        e.moveCursor(to: 1)
        e.backspace() // 4 m became 5 m
        #expect(e.result("Breite") == "5 m")
        #expect(e.result("Leistenlänge") == "5 m")
    }

    @Test func unlinkFreezes() {
        var e = terrace()
        e.unlink(line: e.id("Dielen"), at: 0)
        #expect(e.result("Dielen") == "1.248 €")
        #expect(e.sheet.line(e.id("Dielen"))!.references.isEmpty)
    }

    @Test func typingRules() {
        var e = SheetEditor(Sheet(title: ""))
        e.type(.digit(","), .digit("5"), .digit(","), .operation(.add), .operation(.multiply), .digit("4"))
        #expect(e.current == "2")
        e.backspace(); e.backspace()
        #expect(e.current == "0,5")
        e.type(.unit("m"), .unit("€"))
        #expect(e.current == "0,50 €")
        e.moveCursor(to: 0); e.insert(.operation(.divide))
        #expect(e.current == "0,50 €")
    }

    @Test func reorderingKeepsResults() {
        var e = terrace()
        e.move(e.id("Länge"), before: e.id("Verschnitt"))
        #expect(e.sheet.lines.prefix(3).map(\.name) == ["Breite", "Fläche", "Länge"])
        e.move(e.id("Länge"), before: e.id("Breite"))
        #expect(e.sheet.lines[0].name == "Länge")
        #expect(e.result("Gesamt") == "1.816,80 €")
    }

    @Test func typingNamesIntoAFormula() {
        func enter(_ text: String, into name: String = "Gesamt", at cursor: Int = .max) -> SheetEditor {
            var e = SheetEditor(Tour.sheet())
            e.select(e.id(name)); e.moveCursor(to: cursor); e.enter(text)
            return e
        }
        func formula(_ e: SheetEditor) -> String { e.sheet.expressionText(e.line.atoms) }
        #expect(formula(enter("Zubehör")) == "Farbe + Zubehör")
        #expect(enter("zubehör").result("Gesamt") == "144,70 €")
        #expect(formula(enter("+ Zubehör")) == "Farbe + Zubehör")
        #expect(formula(enter("mal Anstriche")) == "Farbe × Anstriche")
        #expect(formula(enter("- Zubehör")) == "Farbe − Zubehör")
        #expect(formula(enter("Zubehör", at: 0)) == "Zubehör + Farbe")
        // A number stays whole.
        #expect(formula(enter("Farbe", into: "Zubehör", at: 1)) == "25 € + Farbe")
        // An operation goes on with what is there, also with the cursor in front of it.
        #expect(formula(enter("mal Anstriche", at: 0)) == "Farbe × Anstriche")
        // It also replaces an operation that waits for its value.
        var waiting = SheetEditor(Tour.sheet())
        waiting.select(waiting.id("Gesamt")); waiting.insert(.operation(.multiply)); waiting.enter("+ Zubehör")
        #expect(formula(waiting) == "Farbe + Zubehör")
        // Named text, whole calculations and circles get a line of their own.
        for text in ["Rabatt: 5 % von Farbe", "3 mal 4", "Gesamt", "Länge mal Breite", "19 % auf Farbe"] {
            let e = enter(text)
            #expect(e.sheet.lines.count == 12)
            #expect(e.sheet.lines[10].atoms.count == 1)
        }
    }

    @Test func namesThatExistTwice() {
        var e = SheetEditor(Tour.sheet())
        let first = e.id("Breite"), second = e.id("Höhe")
        e.rename(second, to: "Breite")
        func choice(_ id: UUID, after text: String) -> TextReader.Choice { .init(e.sheet.line(id)!, after: text, in: e.sheet) }
        var one = e
        one.select(e.id("Länge")); one.enter("Breite", choosing: [choice(second, after: "")])
        #expect(one.line.references == [second])
        // Each mention has a choice of its own.
        var both = e
        both.select(e.id("Länge")); both.enter("+ Breite + Breite", choosing: [choice(first, after: "+ "), choice(second, after: "+ Breite + ")])
        #expect(both.line.references == [first, second])
        // Without a choice it is the first one, but never the line itself.
        e.select(first); e.enter("Breite")
        #expect(e.line.references == [second])
        #expect(e.selection == first)
        #expect(!choice(second, after: "").counts(in: "Brei", e.sheet))
    }

    @Test func unusualNames() {
        for name in ["Zubehör ", "Mischung 1:3", "a = b"] {
            var e = SheetEditor(Tour.sheet())
            let extra = e.id("Zubehör")
            e.rename(extra, to: name)
            e.select(e.id("Gesamt")); e.enter("+ " + name + " ")
            #expect(e.line.references.contains(extra), "\(name)")
            #expect(e.sheet.lines.count == 11)
        }
    }

    @Test func completingNames() {
        let sheet = Tour.sheet()
        func names(_ text: String) -> [String]? { TextReader.completion(of: text, in: sheet)?.lines.map(\.name) }
        #expect(names("zub") == ["Zubehör"])
        #expect(names("Farbe + zubeho") == ["Zubehör"])
        #expect(names("Preis je E") == ["Preis je Eimer"])
        #expect(names("Rabatt: 5 % von Far") == ["Farbe"])
        #expect(names("Eim") == ["Eimer", "Fläche je Eimer", "Preis je Eimer"])
        #expect(TextReader.completion(of: "+ Zub", in: sheet)?.waits == true)
        #expect(TextReader.completion(of: "Rabatt: 5 % von Far", in: sheet)?.waits == true)
        // Prose, not a value.
        #expect(TextReader.completion(of: "200 € für die Wand", in: sheet)?.waits == false)
        #expect(names("Zubehör") == nil)
        #expect(names("3 m") == nil)
        #expect(names("Quark") == nil)
        #expect(names("") == nil)
    }

    @Test func droppingARow() {
        #expect(RowDrop.at(5, height: 66, links: true) == .before)
        #expect(RowDrop.at(33, height: 66, links: true) == .onto)
        #expect(RowDrop.at(60, height: 66, links: true) == .after)
        #expect(RowDrop.at(30, height: 66, links: false) == .before)
        #expect(RowDrop.at(36, height: 66, links: false) == .after)
        #expect(RowDrop.at(5, height: 66, links: true, sorts: false) == .onto)
        #expect(RowDrop.at(5, height: 66, links: false, sorts: false) == nil)

        var e = SheetEditor(Tour.sheet())
        #expect(e.sheet.canLink(e.id("Zubehör"), to: e.id("Gesamt")))
        #expect(!e.sheet.canLink(e.id("Gesamt"), to: e.id("Farbe")))
        #expect(!e.sheet.canLink(e.id("Farbe"), to: e.id("Farbe")))
        e.move(e.id("Zubehör"), .before, e.id("Länge"))
        #expect(e.sheet.lines[0].name == "Zubehör")
        e.move(e.id("Zubehör"), .after, e.id("Breite"))
        #expect(e.sheet.lines.prefix(3).map(\.name) == ["Länge", "Breite", "Zubehör"])
        // A pinned total stays last.
        e.togglePin()
        e.move(e.id("Länge"), .after, e.id("Farbe"))
        e.move(e.id("Breite"), .before, e.id("Gesamt"))
        e.move(e.id("Gesamt"), .before, e.id("Höhe"))
        #expect(e.sheet.lines.suffix(3).map(\.name) == ["Länge", "Breite", "Gesamt"])
    }

    @Test func cursorSurvivesEverything() {
        var e = terrace()
        e.moveCursor(to: 99); e.backspace(); e.backspace(); e.clear()
        for line in e.sheet.lines { e.delete(line.id) }
        #expect(e.sheet.lines.count == 1)
        e.backspace(); e.clear()
        #expect(e.cursor == 0)
    }
}

@Suite struct Groups {
    @Test func collapsedGroupShowsOnlyItsResults() {
        var e = terrace()
        let group = e.id("Einkaufszettel")
        #expect(e.sheet.outcomes(of: group).map(\.name) == ["Pakete", "Leisten", "Stelzlager", "Schrauben"])
        #expect(e.sheet.visibleLines.map(\.name) == ["Länge", "Breite", "Fläche", "Verschnitt", "Dielen", "Zuschlag", "Unterbau", "Gesamt", "Einkaufszettel", ""])
        e.toggleGroup(group)
        #expect(e.sheet.hidden.isEmpty)
    }

    @Test func helpersGetTheirOwnGroup() {
        var e = terrace()
        e.splitHelpers(of: e.id("Einkaufszettel"))
        #expect(e.sheet.lines.map(\.name) == Sheet.examples()[0].lines.map(\.name))
        let helpers = e.id("Hilfsrechnungen"), results = e.id("Einkaufszettel")
        #expect(e.sheet.group(of: results).map(\.name) == ["Pakete", "Leisten", "Stelzlager", "Schrauben"])
        #expect(e.sheet.outcomes(of: helpers).map(\.name) == ["Dielen nötig", "Leistenreihen", "Dielenreihen"])
        #expect(e.sheet.hidden.count == 14)
        #expect(e.result("Schrauben") == "924 Stk")
        // Nothing is left to split off.
        #expect(e.sheet.helpers(of: helpers).isEmpty && e.sheet.helpers(of: results).isEmpty)
        let before = e.sheet
        e.splitHelpers(of: results); e.splitHelpers(of: helpers)
        #expect(e.sheet == before)
        for open in [false, true] {
            if open { e.toggleGroup(helpers); e.toggleGroup(results) }
            let areas = CanvasLayout.sections(for: e.sheet, positions: CanvasLayout.positions(for: e.sheet, columns: 4))
            #expect(areas.map(\.id) == [helpers, results])
            #expect(areas[0].origin.y + areas[0].height <= areas[1].origin.y)
        }
    }

    @Test func workingInsideOpensTheGroup() {
        var e = terrace()
        e.select(e.id("Leisten"))
        #expect(e.sheet.hidden.isEmpty)
        e.toggleGroup(e.id("Einkaufszettel"))
        #expect(e.selection == e.id("Einkaufszettel"))
        // Typing below a collapsed group neither opens it nor vanishes into it.
        e.appendLine(); e.insert(.digit("7")); e.newLine(); e.insert(.digit("8"))
        #expect(e.sheet.visibleLines.count == 11)
        e.selectNeighbour(-1); e.clear(); e.backspace()
        #expect(e.sheet.visibleLines.count == 10)
        #expect(e.sheet.lines.last?.atoms == [.digit("8")])
    }

    @Test func canvasWorksOnResultsOfAClosedGroup() {
        var e = terrace()
        e.select(e.id("Leisten"), opensGroup: false)
        #expect(e.sheet.visibleLines.count == 10)
        e.link(e.id("Breite"), to: e.id("Leisten"))
        #expect(e.result("Leisten") == "68 Stk·m")
        #expect(e.sheet.outcomes(of: e.id("Einkaufszettel")).map(\.name) == ["Pakete", "Leisten", "Stelzlager", "Schrauben"])
        #expect(e.sheet.visibleLines.count == 10)
    }

    @Test func typingOpensAClosedGroup() {
        var e = terrace()
        e.select(e.id("Leisten"), opensGroup: false)
        e.insert(.operation(.multiply)); e.insert(.digit("2"))
        #expect(e.result("Leisten") == "34 Stk")
        #expect(!e.sheet.line(e.id("Einkaufszettel"))!.isCollapsed)
    }

    @Test func cardsOnlyNameWhatIsShown() {
        var e = terrace()
        func origins(_ name: String) -> [String]? {
            let shown = Set(CanvasLayout.positions(for: e.sheet, columns: 2).keys)
            return e.sheet.origins(of: e.id(name), among: shown)?.map(\.name)
        }
        #expect(origins("Leisten") == ["Länge", "Breite"])
        #expect(origins("Pakete") == ["Fläche", "Verschnitt"])
        #expect(origins("Gesamt") == nil)
        e.toggleGroup(e.id("Einkaufszettel"))
        #expect(origins("Leisten") == nil)
    }

    @Test func everythingFitsIntoView() {
        var e = terrace()
        e.toggleGroup(e.id("Einkaufszettel"))
        let fit = CanvasLayout.fit(e.sheet, columns: 3, width: 800, height: 700)
        let size = CanvasLayout.extent(of: CanvasLayout.positions(for: e.sheet, columns: fit.grid.columns, lanes: fit.grid.lanes))
        #expect(size.width * fit.scale <= 800.001 && size.height * fit.scale <= 700.001)
        #expect(fit.scale > 0.4)
        #expect(CanvasLayout.fit(e.sheet, columns: 3, width: 9000, height: 9000).scale == 1)
    }

    @Test func draftBecomesASheet() {
        let task = "Zimmer 4,5 m mal 3,8 m, Paket 2,2 m² für 28 €, 8 % Verschnitt"
        let draft = SheetDraft(title: "Laminat", steps: [
            .init(name: "Kosten", expression: "Pakete × Preis je Paket"), .init(name: "Länge", expression: "4,5 m"), .init(name: "Breite", expression: "3,8 m"),
            .init(name: "Verschnitt", expression: "8 %"), .init(name: "Inhalt", expression: "2,2 m²"), .init(name: "Preis je Paket", expression: "28 €"),
            .init(name: "Fläche", expression: "Fläche = Länge * Breite"), .init(name: "Pakete", expression: "aufrunden((Fläche + Verschnitt) / Inhalt)"),
        ], task: task)
        #expect(draft.problems.isEmpty)
        #expect(Evaluator(draft.sheet).result(draft.sheet.lines[0].id).text == "252 €")
    }

    @Test func draftReportsWhatItCannotUse() {
        let draft = SheetDraft(title: "", steps: [
            .init(name: "Länge", expression: "5 m"), .init(name: "Rest", expression: "Länge × Höhe"), .init(name: "Kreis", expression: "Kreis + 1"),
        ], task: "Länge 5 m und 7 Stück")
        #expect(draft.problems.count == 2)
        #expect(draft.doubts.contains { $0.contains("7") })
    }

    @Test func looseCardsWaitAtTheBottom() {
        var e = terrace()
        let before = CanvasLayout.positions(for: e.sheet, columns: 2)
        e.insert(.digit("7"))
        let after = CanvasLayout.positions(for: e.sheet, columns: 2)
        #expect(before.allSatisfy { after[$0.key] == $0.value })
        #expect(after[e.selection]!.y > before.values.map(\.y).max()!)
    }

    @Test func arrowKeysSkipHiddenLines() {
        var e = terrace()
        e.selectNeighbour(-1)
        #expect(e.selection == e.id("Einkaufszettel"))
        e.selectNeighbour(-1)
        #expect(e.selection == e.id("Gesamt"))
    }

    @Test func collapsedGroupMovesAsOne() {
        var e = terrace()
        e.move(e.id("Einkaufszettel"), before: e.id("Länge"))
        #expect(e.sheet.lines.prefix(3).map(\.name) == ["Einkaufszettel", "Dielenlänge", "Dielenbreite"])
        #expect(e.result("Schrauben") == "924 Stk")
    }

    @Test func threadsLookThroughHiddenLines() {
        let e = terrace(), shown = Set(CanvasLayout.positions(for: e.sheet, columns: 2).keys)
        #expect(Set(e.sheet.sources(of: e.id("Pakete"), among: shown)) == [e.id("Fläche"), e.id("Verschnitt")])
    }
}

@Suite struct Cursor {
    /// aufrunden((a + b) ÷ c) drawn in two rows below the name.
    private let targets = [
        CursorTarget(frame: CGRect(x: 0, y: 0, width: 200, height: 70), before: 0, after: 10, inside: 2...9),
        CursorTarget(frame: CGRect(x: 0, y: 0, width: 70, height: 20), before: 0, after: 2),
        CursorTarget(frame: CGRect(x: 10, y: 24, width: 120, height: 20), before: 2, after: 7, inside: 3...6),
        CursorTarget(frame: CGRect(x: 15, y: 24, width: 40, height: 20), before: 3, after: 4),
        CursorTarget(frame: CGRect(x: 55, y: 24, width: 20, height: 20), before: 4, after: 5),
        CursorTarget(frame: CGRect(x: 75, y: 24, width: 50, height: 20), before: 5, after: 6),
        CursorTarget(frame: CGRect(x: 10, y: 47, width: 20, height: 20), before: 7, after: 8),
        CursorTarget(frame: CGRect(x: 30, y: 47, width: 50, height: 20), before: 8, after: 9),
    ]
    private func position(_ x: Double, _ y: Double) -> Int? { CursorTarget.position(at: CGPoint(x: x, y: y), in: targets) }

    @Test func tapFindsTheNearestGap() {
        #expect(position(5, 10) == 0)
        #expect(position(60, 10) == 2)
        #expect(position(20, 30) == 3)
        #expect(position(50, 30) == 4)
        #expect(position(120, 30) == 6)
        #expect(position(128, 30) == 6)
        #expect(position(150, 30) == 7)
        #expect(position(150, 55) == 9)
        #expect(position(230, 55) == 10)
        #expect(CursorTarget.position(at: .zero, in: []) == nil)
    }

    @Test func clickFindsTheGapBetweenDigits() {
        let frame = CGRect(x: 10, y: 0, width: 40, height: 20)
        #expect([0, 11, 21, 34, 49, 90].map { CursorTarget.digit(at: $0, in: frame, of: 3..<7) } == [3, 3, 4, 5, 7, 7])
        #expect(CursorTarget.digit(at: 5, in: .zero, of: 3..<7) == 7)
    }

    @Test func deletesBehindTheCursor() {
        var e = SheetEditor(Sheet(title: "", lines: [Line(atoms: Atom.digits("123"))]))
        e.moveCursor(to: 1)
        e.deleteForward()
        #expect(e.line.atoms == Atom.digits("13") && e.cursor == 1)
        e.moveCursor(to: .max)
        e.deleteForward()
        #expect(e.line.atoms == Atom.digits("13"))
    }

    @Test func stepsSkipTheGapBehindRoundUp() {
        var e = SheetEditor(Sheet(title: "", lines: [Line(atoms: [.roundUp, .open, .digit("2"), .close])]))
        e.moveCursor(to: 0)
        e.stepCursor(1)
        #expect(e.cursor == 2)
        e.stepCursor(-1)
        #expect(e.cursor == 0)
    }
}

@Suite struct NewGroups {
    @Test func startsAtTheSelectedLine() {
        let a = Line(name: "a", atoms: [.digit("1")]), b = Line(name: "b", atoms: [.digit("2")]), blank = Line()
        var e = SheetEditor(Sheet(title: "", lines: [a, b, blank]))
        e.select(b.id)
        let heading = e.newGroup(name: "Neu")
        #expect(e.selection == heading)
        #expect(e.sheet.group(of: heading).map(\.id) == [b.id])
        e.enterGroup()
        #expect(e.selection == b.id)
        // With a heading selected the new group goes to the end, and what is typed next belongs to it.
        e.select(heading)
        let second = e.newGroup(name: "Zweite")
        e.enterGroup()
        e.insert(.digit("3"))
        #expect(e.sheet.group(of: second).count == 1)
        #expect(e.sheet.group(of: heading).map(\.id) == [b.id])
    }

    @Test func worksBelowACollapsedGroup() {
        var ending = Line(name: "c", atoms: [.digit("1")])
        ending.endsGroup = true
        var e = SheetEditor(Sheet(title: "", lines: [Line(name: "Alt"), Line(name: "b", atoms: [.digit("2")]), ending]))
        e.select(ending.id)
        let heading = e.newGroup(name: "Neu")
        #expect(e.sheet.group(of: heading).map(\.id) == [ending.id])
    }
}

@Suite struct Mathematics {
    /// The formula in one line: fractions as {a | b}.
    private func written(_ e: SheetEditor, _ atoms: [Atom]) -> String {
        let evaluator = Evaluator(e.sheet)
        func text(_ node: MathNode) -> String {
            switch node {
            case .atoms(let range): e.sheet.expressionText(Array(atoms[range]))
            case .text(let text): " \(text) "
            case .row(let items): items.map(text).joined()
            case .fraction(let a, let b): "{\(text(a)) | \(text(b))}"
            case .ceiling(let a): "⌈\(text(a))⌉"
            case .floor(let a): "⌊\(text(a))⌋"
            case .call(let name, let values): "\(name)(\(values.map(text).joined(separator: "; ")))"
            case .root(let a): "√[\(text(a))]"
            case .brackets(let a): "(\(text(a)))"
            case .square(let a): "\(text(a))²"
            case .gap: "□"
            }
        }
        let node = MathNode.node(for: atoms) { evaluator.evaluate(Array(atoms[$0]), in: e.sheet).quantity?.isPercent == true }
        let clustered = node.clusters.joined().map(text).joined()
        #expect(clustered == text(node))
        return text(node).replacingOccurrences(of: "  ", with: " ").trimmingCharacters(in: .whitespaces)
    }

    @Test func terraceFormulas() {
        let e = terrace()
        func formula(_ name: String) -> String { written(e, e.sheet.line(e.id(name))!.atoms) }
        #expect(formula("Dielen nötig") == "⌈{Fläche · ( 1 + Verschnitt) | Dielenlänge · Dielenbreite}⌉ Stk")
        #expect(formula("Leisten") == "⌈{Leistenreihen · Länge | Leistenlänge}⌉ Stk")
        #expect(formula("Stelzlager") == "(⌈{Länge | Lagerabstand}⌉ + 1) · Leistenreihen Stk")
        #expect(formula("Gesamt") == "Dielen + Zuschlag + Unterbau")
        #expect(formula("Zuschlag") == "Verschnitt · Dielen")
    }

    @Test func orderOfOperations() {
        let e = terrace()
        let a = Atom.digit("2"), b = Atom.digit("3"), c = Atom.digit("4")
        #expect(written(e, [a, .operation(.divide), b, .operation(.multiply), c]) == "{2 | 3} · 4")
        #expect(written(e, [a, .operation(.divide), b, .operation(.divide), c]) == "{{2 | 3} | 4}")
        #expect(written(e, [a, .operation(.subtract), .open, b, .operation(.subtract), c, .close]) == "2 − (3 − 4)")
        #expect(written(e, [.open, a, .operation(.divide), b, .close, .squared]) == "({2 | 3})²")
        #expect(written(e, [.open, a, .operation(.add), b, .close, .squared]) == "(2 + 3)²")
        #expect(written(e, [.root, .open, a, .operation(.add), b, .close]) == "√[2 + 3]")
        #expect(written(e, [a, .operation(.divide)]) == "{2 | □}")
        #expect(written(e, [a, .operation(.add), b, .operation(.subtract), c, .percent]) == "(2 + 3) · ( 1 − 4 %)")
        #expect(written(e, []) == "□")
    }

    @Test func tallCardsMakeRoom() {
        var e = terrace()
        e.toggleGroup(e.id("Einkaufszettel"))
        let heights = Dictionary(uniqueKeysWithValues: e.sheet.lines.enumerated().map { ($1.id, 60 + Double($0 * 37 % 120)) })
        func overlaps() -> Bool {
            let cards = Array(CanvasLayout.positions(for: e.sheet, columns: 3, heights: heights))
            return cards.contains { a in cards.contains { b in
                a.key != b.key && abs(a.value.x - b.value.x) < CanvasLayout.cardWidth && a.value.y <= b.value.y && a.value.y + heights[a.key]! > b.value.y
            } }
        }
        #expect(!overlaps())
        // Also when all cards were placed by hand while they were smaller.
        let layout = CanvasLayout.positions(for: e.sheet, columns: 3)
        e.place(e.id("Breite"), at: layout[e.id("Breite")]!, layout: layout)
        #expect(!overlaps())
    }
}

@Suite struct Tints {
    @Test func everySourceHasItsOwnColor() {
        var e = terrace()
        let used = Set(e.sheet.lines.flatMap(\.references))
        let tints = e.sheet.lines.filter { used.contains($0.id) }.compactMap(\.tint)
        #expect(tints.count == used.count && Set(tints).count == used.count)
        #expect(e.sheet.lines.allSatisfy { used.contains($0.id) || $0.tint == nil })
        for line in e.sheet.lines {
            let own = line.references.compactMap { e.sheet.line($0)?.tint }
            for a in own { for b in own where a != b { #expect(SourceTint.distance(a, b) >= 20, "\(line.name)") } }
        }
        // Colors stay when a new source comes in above.
        let before = Dictionary(uniqueKeysWithValues: e.sheet.lines.map { ($0.id, $0.tint) })
        e.link(e.id("Gesamt"), to: e.id("Schrauben"))
        e.tintSources()
        #expect(e.sheet.line(e.id("Gesamt"))?.tint != nil)
        #expect(e.sheet.lines.allSatisfy { $0.name == "Gesamt" || before[$0.id] == $0.tint })
    }

    @Test func moreSourcesThanColors() {
        var sheet = Sheet(title: "", lines: (0..<50).map { Line(name: "\($0)", atoms: [.digit("1")]) })
        sheet.lines.append(Line(atoms: sheet.lines.map { .reference($0.id) }))
        sheet.tintSources()
        #expect(Set(sheet.lines.compactMap(\.tint)).count == SourceTint.count)
    }
}

@Suite struct Formulas {
    @Test func bracketsHoldTheirContent() {
        let e = terrace(), atoms = e.sheet.line(e.id("Dielen nötig"))!.atoms
        let parts = FormulaPart.parts(of: atoms)
        // aufrunden((Fläche + Verschnitt) ÷ (Dielenlänge × Dielenbreite)) Stk
        #expect(parts.map(\.count) == [2])
        #expect(parts[0][0].isFunction && parts[0][0].range == 0..<(atoms.count - 1))
        let inner = parts[0][0].content!
        #expect(inner.map(\.count) == [1, 2])
        #expect(inner[1][1].content?.map(\.count) == [1, 2])
    }

    /// Whatever is typed, balanced or not, every atom is drawn once and in order.
    @Test func everyAtomAppearsOnce() {
        func leaves(_ parts: [[FormulaPart]]) -> [Int] {
            parts.joined().flatMap { part -> [Int] in
                guard let content = part.content else { return Array(part.range) }
                let opening = part.range.lowerBound..<(part.range.lowerBound + (part.isFunction ? 2 : 1))
                return Array(opening) + leaves(content) + Array(part.contentEnd..<part.range.upperBound)
            }
        }
        let samples: [[Atom]] = [
            [], [.close], [.open], [.roundUp], [.roundUp, .open], [.open, .digit("1"), .digit("2"), .operation(.add)],
            [.digit("1"), .close, .operation(.add), .open, .open, .digit("2"), .close, .unit("m")],
            [.root, .open, .digit("9"), .close, .squared, .operation(.divide), .digit("3"), .percent],
        ] + Sheet.examples().flatMap(\.lines).map(\.atoms)
        for atoms in samples { #expect(leaves(FormulaPart.parts(of: atoms)) == Array(atoms.indices)) }
    }
}

@Suite struct Cards {
    @Test func layoutFollowsDepth() {
        let e = terrace(), p = CanvasLayout.positions(for: e.sheet, columns: 2)
        #expect(p.count == 12)
        #expect(p[e.id("Pakete")] != nil && p[e.id("Dielen nötig")] == nil)
        #expect(p[e.id("Länge")]!.y < p[e.id("Fläche")]!.y)
        #expect(p[e.id("Zuschlag")]!.y < p[e.id("Gesamt")]!.y)
    }

    @Test func groupsGetTheirOwnArea() throws {
        var e = terrace()
        for open in [false, true] {
            if open { e.toggleGroup(e.id("Einkaufszettel")) }
            let p = CanvasLayout.positions(for: e.sheet, columns: 2)
            let area = try #require(CanvasLayout.sections(for: e.sheet, positions: p).first)
            #expect(area.cards.count == (open ? 14 : 4))
            #expect(area.origin.y > p[e.id("Gesamt")]!.y + CanvasLayout.cardHeight)
            #expect(area.width <= 390)
        }
    }

    @Test func movingFixesAndTidyReleases() {
        var e = terrace()
        e.place(e.id("Breite"), at: CardPosition(x: 5, y: 300), layout: CanvasLayout.positions(for: e.sheet, columns: 2))
        #expect(CanvasLayout.positions(for: e.sheet, columns: 2).keys.allSatisfy { e.sheet.line($0)?.position != nil })
        e.tidy()
        #expect(e.sheet.lines.allSatisfy { $0.position == nil })
    }
}

@Suite struct Storage {
    private func file() -> URL { FileManager.default.temporaryDirectory.appending(path: "zf-\(UUID().uuidString)/blaetter.json") }

    @Test func roundTrip() throws {
        let store = SheetStore(url: file()), sheets = Sheet.examples()
        defer { try? FileManager.default.removeItem(at: store.url.deletingLastPathComponent()) }
        #expect(try store.load() == nil)
        try store.save(sheets)
        #expect(try store.load() == sheets)
    }

    /// Files saved by earlier versions. Add one with every change to the format, never edit or remove one.
    @Test func opensFilesOfAllEarlierVersions() throws {
        let folder = try #require(Bundle.module.url(forResource: "Fixtures", withExtension: nil))
        let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
        #expect(!files.isEmpty)
        for file in files {
            let sheets = try #require(try SheetStore(url: file).load(), "\(file.lastPathComponent)")
            let terrace = SheetEditor(try #require(sheets.first { $0.title == "Terrasse" }))
            #expect(terrace.result("Fläche").hasSuffix(" m²"), "\(file.lastPathComponent)")
        }
    }

    /// Fails as soon as someone adds a field without a default for files that lack it.
    @Test func everyLaterFieldMayBeMissing() throws {
        let store = SheetStore(url: file()), folder = store.url.deletingLastPathComponent()
        defer { try? FileManager.default.removeItem(at: folder) }
        var sheets = Sheet.examples()
        for i in sheets[0].lines.indices { sheets[0].lines[i].position = CardPosition(x: 1, y: 2) }
        try store.save(sheets)
        var root = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: store.url)) as? [String: Any])
        root["sheets"] = (root["sheets"] as? [[String: Any]])?.map { sheet in
            var sheet = sheet.filter { ["id", "title", "lines"].contains($0.key) }
            sheet["lines"] = (sheet["lines"] as? [[String: Any]])?.map { $0.filter { ["id", "name", "atoms"].contains($0.key) } }
            return sheet
        }
        root["version"] = nil
        try JSONSerialization.data(withJSONObject: root).write(to: store.url)
        #expect(try store.load()?.map(\.title) == ["Terrasse", "Stromkosten"])
    }

    /// The stored spelling of every atom. A changed line here means older files would no longer open.
    @Test func atomsKeepTheirStoredForm() throws {
        let id = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
        let atoms: [Atom] = [.digit("1"), .operation(.add), .operation(.subtract), .operation(.multiply), .operation(.divide),
                             .reference(id), .unit("m"), .percent, .squared, .root, .roundUp, .open, .close,
                             .roundDown, .round, .minimum, .maximum, .separator, .external(id)]
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        #expect(String(decoding: try encoder.encode(atoms), as: UTF8.self) == #"[{"digit":{"_0":"1"}},{"operation":{"_0":"+"}},{"operation":{"_0":"−"}},{"operation":{"_0":"×"}},{"operation":{"_0":"÷"}},{"reference":{"_0":"\#(id)"}},{"unit":{"_0":"m"}},{"percent":{}},{"squared":{}},{"root":{}},{"roundUp":{}},{"open":{}},{"close":{}},{"roundDown":{}},{"round":{}},{"minimum":{}},{"maximum":{}},{"separator":{}},{"external":{"_0":"\#(id)"}}]"#)
    }

    @Test func brokenFileIsKept() throws {
        let store = SheetStore(url: file()), folder = store.url.deletingLastPathComponent()
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data("kaputt".utf8).write(to: store.url)
        #expect(throws: (any Error).self) { try store.load() }
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).count == 1)
    }
}

@Test func newLineSparesHeading() {
    var e = terrace()
    e.select(e.id("Gesamt"))
    e.newLine()
    e.type(.digit("5"))
    #expect(e.sheet.line(e.id("Einkaufszettel"))?.isHeading == true)
}

@Suite struct Laser {
    /// Captured from devices, published with the projects named in `LaserDialect`.
    private let leica = "408cb14070e53e3d000000000900180000 0022c0"
    private let length = "c055100608ba01b4591140000000000000000012"
    private let area = "c055101200dc0095ecb63f780b943f24289e3fda"
    private let firstSide = "c055100e01dc0000000000780b943f000000000e"
    private let tracking = "c055100a08bc01b7d1e83f4a0c823fb7d1e83f8a"
    private let reply = "00100209b801000000000000000000000000ce"

    private func bytes(_ hex: String) -> Data {
        let digits = Array(hex.filter { $0 != " " })
        return Data(stride(from: 0, to: digits.count, by: 2).map { UInt8(String(digits[$0...($0 + 1)]), radix: 16)! })
    }
    private func texts(_ dialect: LaserDialect, _ packets: Data...) -> [String] {
        var decoder = LaserDecoder(dialect)
        return packets.flatMap { decoder.feed($0) }.compactMap { if case .reading(let r) = $0 { r.text } else { nil } }
    }

    @Test func readsLeicaX() throws {
        var decoder = LaserDecoder(.leicaX)
        guard case .reading(let reading)? = decoder.feed(bytes(leica)).first else { Issue.record("no reading"); return }
        #expect(reading.text == "5,548 m")
        #expect(abs(try #require(reading.inclination) - 2.672) < 0.01)
        #expect(reading.counter == 34)
        // CoreBluetooth may hand over a slice, whose indices do not start at zero.
        #expect(texts(.leicaX, (Data([1, 2]) + bytes(leica)).dropFirst(2)) == ["5,548 m"])
    }

    @Test func readsLeicaD() { #expect(texts(.leicaD, Data([0, 0, 0x80, 0x3f]), Data([0, 0, 0x80])) == ["1 m"]) }

    @Test func refusesImpossibleValues() {
        for value in [Float.nan, .infinity, -1, 0, 1e9] {
            let head = withUnsafeBytes(of: value.bitPattern.littleEndian) { Data($0) }
            var x = LaserDecoder(.leicaX), d = LaserDecoder(.leicaD)
            #expect(x.feed(head + bytes(leica).dropFirst(4)) == [.failed])
            #expect(d.feed(head) == [.failed])
        }
    }

    @Test func readsBosch() {
        #expect(texts(.boschGLM, bytes(reply), bytes(length), bytes(firstSide), bytes(area), bytes(tracking)) == ["2,271 m", "1,429 m²"])
    }

    @Test func joinsSplitBoschFrames() {
        let frame = bytes(length)
        #expect(texts(.boschGLM, frame.prefix(2), frame.dropFirst(2).prefix(9), frame.dropFirst(11) + bytes(area)) == ["2,271 m", "1,429 m²"])
        #expect(texts(.boschGLM, bytes("ffc055") + frame) == ["2,271 m"])
    }

    @Test func refusesDamagedBoschFrame() {
        var frame = bytes(length)
        frame[9] ^= 1
        #expect(texts(.boschGLM, frame, bytes(area)) == ["1,429 m²"])
    }

    @Test func readsReplyOfPLR() {
        let packet: [UInt8] = [0, 4, 0x20, 0x4e, 0, 0]
        #expect(texts(.boschPLR, Data(packet + [LaserDialect.checksum(packet)])) == ["1 m"])
    }

    /// Known good commands from the projects named in `LaserDialect`.
    @Test func writesBoschCommands() {
        #expect(LaserDialect.boschGLM.start == [bytes("c0550201001a")])
        #expect(LaserDialect.boschGLM.trigger.first == bytes("c05601001e"))
    }

    @Test(arguments: [("5.746 m", "5,746 m"), ("5,746", "5,746 m"), ("5746 mm", "5,746 m"), ("12.5 m2", "12,5 m²"), ("3.1 m³", "3,1 m³"), ("5746", nil), ("5.7 ft", nil), ("5'7", nil), ("", nil)])
    func readsTypedValue(_ text: String, _ expected: String?) { #expect(LaserReading(typed: text)?.text == expected) }

    @Test func tellsDeviceFromPerson() {
        func type(_ text: String, every gap: Double) -> [KeyBurst.Outcome] {
            var burst = KeyBurst(), outcomes: [KeyBurst.Outcome] = []
            for (i, c) in text.enumerated() { if let o = burst.add(c, at: Double(i) * gap) { outcomes.append(o) } }
            return outcomes + [burst.finish()]
        }
        #expect(type("5.746\n", every: 0.03) == [.measured(LaserReading(5.746)!)])
        #expect(type("5.746\n", every: 0.3) == "5.746\n".map { .typed(String($0)) })
        #expect(type("2,5", every: 0.03) == [.typed("2,5")])
        #expect(!KeyBurst().accepts("m"))
    }

    @Test(arguments: LaserDialect.allCases) func practiceSoundsReal(_ dialect: LaserDialect) {
        #expect(texts(dialect, dialect.practicePacket(metres: 2.5, counter: 7)) == ["2,5 m"])
    }

    @Test func goesToNextField() {
        var e = SheetEditor(Sheet(title: "T", lines: [
            Line(name: "Länge", atoms: Atom.digits("1") + [.unit("m")]),
            Line(name: "Kosten", atoms: Atom.digits("5") + [.unit("€")]),
            Line(name: "Höhe", atoms: Atom.digits("2") + [.unit("m")]),
            Line(name: "Doppelt", atoms: Atom.digits("2") + [.operation(.multiply)]),
            Line(name: "Tiefe"),
            Line(name: "Fest"), Line(name: "Dielenbreite", atoms: Atom.digits("14,5") + [.unit("cm")]),
        ]))
        e.select(e.id("Länge"))
        for (value, next) in [(3.0, "Höhe"), (2.5, "Doppelt"), (1.5, "Tiefe")] {
            e.measure(LaserReading(value)!)
            #expect(e.selection == e.id(next))
        }
        e.measure(LaserReading(0.5)!)
        #expect(e.line.isBlank)
        #expect(["Länge", "Kosten", "Höhe", "Doppelt", "Tiefe", "Dielenbreite"].map { Evaluator(e.sheet).text(e.id($0)) } == ["3 m", "5 €", "2,5 m", "3 m", "0,5 m", "14,5 cm"])
    }

    @Test func areaOnlyReplacesArea() {
        var e = terrace()
        e.select(e.id("Länge"))
        e.measure(LaserReading(12.5, unit: "m²")!)
        #expect(e.result("Länge") == "6 m")
        #expect(e.sheet.lines.contains { $0.atoms == Atom.digits("12,5") + [.unit("m²")] })
    }

    @Test func replacesLengthsInTurn() {
        var e = terrace()
        e.select(e.id("Länge"))
        e.measure(LaserReading(5.5)!)
        #expect(e.selection == e.id("Breite"))
        e.measure(LaserReading(3.2)!)
        #expect(e.result("Fläche") == "17,6 m²")
        #expect(e.line.isBlank)
        // Nothing left to replace: further values are added.
        let count = e.sheet.lines.filter { !$0.atoms.isEmpty }.count
        e.measure(LaserReading(1)!); e.measure(LaserReading(2)!)
        #expect(e.sheet.lines.filter { !$0.atoms.isEmpty }.count == count + 2)
        #expect(e.result("Fläche") == "17,6 m²")
    }

    @Test func keepsEarlierMeasurements() {
        var e = terrace()
        e.appendLine()
        e.measure(LaserReading(1.5)!)
        e.select(e.id("Breite"))
        e.measure(LaserReading(3)!); e.measure(LaserReading(2)!)
        let texts = e.sheet.lines.filter { $0.name.isEmpty && !$0.atoms.isEmpty }.map { Evaluator(e.sheet).text($0.id) }
        #expect(texts == ["1,5 m", "2 m"])
    }

    @Test func fillsGapInCalculation() {
        var e = SheetEditor(Sheet(title: "T"))
        e.type(.digit("2"), .operation(.multiply))
        e.measure(LaserReading(1.25)!)
        #expect(Evaluator(e.sheet).text(e.sheet.lines[0].id) == "2,5 m")
        #expect(e.line.isBlank)
        e.measure(LaserReading(4)!)
        #expect(e.sheet.lines.count == 3)
        #expect(Evaluator(e.sheet).text(e.sheet.lines[0].id) == "2,5 m")
        #expect(Evaluator(e.sheet).text(e.sheet.lines[1].id) == "4 m")
    }

    @Test func leavesFinishedCalculationsAndHeadingsAlone() {
        for name in ["Gesamt", "Dielen", "Verschnitt", "Einkaufszettel"] {
            var e = terrace()
            let before = e.sheet.lines.filter { !$0.isBlank }
            e.select(e.id(name))
            e.measure(LaserReading(2.5)!)
            #expect(before.allSatisfy { old in e.sheet.line(old.id)?.atoms == old.atoms }, "\(name)")
            #expect(e.sheet.lines.count { $0.atoms == Atom.digits("2,5") + [.unit("m")] } == 1, "\(name)")
        }
    }
}

@Suite struct LargeExamples {
    @Test func calculateWithoutErrors() {
        for sheet in Sheet.largeExamples() {
            let evaluator = Evaluator(sheet)
            for line in sheet.lines where !line.atoms.isEmpty { #expect(evaluator.result(line.id).error == nil, "\(sheet.title): \(line.name)") }
        }
    }

    @Test func readsSquareAfterName() {
        let sheet = Sheet(title: "T", text: "Höhe: 3 m\nBreite: 4 m\nSchräge: √(Höhe² + Breite²)\n# Teile\nBretter: aufrunden(Schräge ÷ 2 m) [Stk]")
        let evaluator = Evaluator(sheet)
        #expect(evaluator.text(sheet.lines[2].id) == "5 m")
        #expect(sheet.lines[3].isHeading)
        #expect(evaluator.text(sheet.lines[4].id) == "3 Stk")
    }
}

@Suite struct Lanes {
    private let house = Sheet.largeExamples()[2]

    @Test func groupsLieSideBySideWithoutTouching() {
        for sheet in Sheet.largeExamples() {
            for lanes in 1...6 {
                let positions = CanvasLayout.positions(for: sheet, columns: 3, lanes: lanes)
                let areas = CanvasLayout.sections(for: sheet, positions: positions)
                #expect(areas.count == sheet.lines.filter(\.isHeading).count)
                for (index, a) in areas.enumerated() {
                    for b in areas[(index + 1)...] {
                        #expect(abs(a.origin.x - b.origin.x) >= (a.width + b.width) / 2 || a.origin.y + a.height <= b.origin.y || b.origin.y + b.height <= a.origin.y)
                    }
                }
            }
        }
    }

    @Test func groupsBelowWhatTheyBuildOn() {
        let positions = CanvasLayout.positions(for: house, columns: 3, lanes: 4)
        for line in house.lines { for source in line.references { #expect(positions[source]!.y < positions[line.id]!.y) } }
    }

    @Test func largeChainStaysReadable() {
        let fit = CanvasLayout.fit(house, columns: 4, width: 850, height: 780)
        #expect(fit.grid.lanes > 1)
        let ribbon = CanvasLayout.extent(of: CanvasLayout.positions(for: house, columns: 4))
        #expect(fit.scale > 1.8 * min(850 / ribbon.width, 780 / ribbon.height))
    }
}

/// Several devices and a cloud that only knows the last version of each sheet, like the real one.
@Suite struct Syncing {
    final class Cloud { var records: [UUID: (sheet: Sheet, version: Int)] = [:] }

    struct Device {
        let cloud: Cloud
        var sheets: [Sheet]
        var book = SyncBook()
        var seen: [UUID: Int] = [:], pending: Set<UUID> = [], deleting: Set<UUID> = []

        init(_ cloud: Cloud, _ sheets: [Sheet]) { self.cloud = cloud; self.sheets = sheets }

        mutating func apply(_ steps: [SyncBook.Step]) {
            for step in steps {
                switch step {
                case .put(let sheet, let old):
                    if let index = sheets.firstIndex(where: { $0.id == old ?? sheet.id }) { sheets[index] = sheet } else { sheets.insert(sheet, at: 0) }
                case .remove(let id): sheets.removeAll { $0.id == id }
                case .send(let id): pending.insert(id)
                case .keepAfterAll(let id): deleting.remove(id)
                }
            }
        }

        mutating func fetch() {
            for (id, record) in cloud.records where seen[id] != record.version {
                seen[id] = record.version
                apply(book.receive(record.sheet, sheets: sheets, deleting: deleting))
            }
            for id in seen.keys where cloud.records[id] == nil {
                seen[id] = nil
                apply(book.receiveDeletion(of: id, sheets: sheets))
            }
        }

        mutating func sync() {
            fetch()
            pending.formUnion(book.unsent(sheets))
            for id in deleting { cloud.records[id] = nil; seen[id] = nil; book.forget(id) }
            for id in pending {
                guard let sheet = sheets.first(where: { $0.id == id }) else { continue }
                let version = (cloud.records[id]?.version ?? 0) + 1
                cloud.records[id] = (sheet, version); seen[id] = version
                book.sent(sheet)
            }
            pending = []; deleting = []
        }

        mutating func change(_ title: String, number: String, at time: Double) {
            let index = sheets.firstIndex { $0.title == title }!
            sheets[index].lines[0].atoms = Atom.digits(number) + [.unit("m")]
            sheets[index].modified = Date(timeIntervalSince1970: time)
            pending.insert(sheets[index].id)
        }
        mutating func delete(_ title: String) {
            let id = sheets.first { $0.title == title }!.id
            sheets.removeAll { $0.id == id }
            deleting.insert(id); pending.remove(id)
        }
        func first(_ title: String) -> String? { sheets.first { $0.title == title }.map { Evaluator($0).text($0.lines[0].id) } }
        var titles: [String] { sheets.map(\.title).sorted() }
    }

    private func pair() -> (Device, Device) {
        let cloud = Cloud()
        var a = Device(cloud, Sheet.examples()), b = Device(cloud, Sheet.examples())
        a.sync(); b.sync(); a.sync()
        return (a, b)
    }

    @Test func pinnedTotalReachesTheOtherDevice() {
        var (a, b) = pair()
        let total = a.sheets[0].lines[1].id, id = a.sheets[0].id
        a.sheets[0].pinned = total; a.sheets[0].modified = .distantFuture; a.pending.insert(id)
        a.sync(); b.sync()
        #expect(b.sheets.first { $0.id == id }?.pinned == total)
        #expect(b.sheets.count == 2)
    }

    @Test func examplesOfTwoDevicesBecomeOne() {
        let (a, b) = pair()
        #expect(a.titles == ["Stromkosten", "Terrasse"])
        #expect(b.titles == a.titles)
        #expect(Set(a.sheets.map(\.id)) == Set(b.sheets.map(\.id)))
    }

    @Test func changesTravelBothWays() {
        var (a, b) = pair()
        a.change("Terrasse", number: "7", at: 2e9); a.sync(); b.sync()
        #expect(b.first("Terrasse") == "7 m")
        b.change("Terrasse", number: "8", at: 1); b.sync(); a.sync()
        // Even with a clock that is wrong: only one side has changed.
        #expect(a.first("Terrasse") == "8 m")
        #expect(a.titles.count == 2)
    }

    @Test func bothVersionsSurviveAConflict() {
        for newer in ["a", "b"] {
            var (a, b) = pair()
            a.change("Terrasse", number: "7", at: newer == "a" ? 3e9 : 2e9)
            b.change("Terrasse", number: "8", at: newer == "a" ? 2e9 : 3e9)
            a.sync(); b.sync(); a.sync(); b.sync()
            for device in [a, b] {
                #expect(device.titles == ["Stromkosten", "Terrasse", "Terrasse (andere Fassung)"])
                #expect(device.first("Terrasse") == (newer == "a" ? "7 m" : "8 m"))
                #expect(device.first("Terrasse (andere Fassung)") == (newer == "a" ? "8 m" : "7 m"))
            }
        }
    }

    @Test func foldingAGroupMakesNoCopy() {
        var (a, b) = pair()
        let index = b.sheets.firstIndex { $0.title == "Terrasse" }!
        for line in b.sheets[index].lines.indices { b.sheets[index].lines[line].isCollapsed.toggle() }
        b.sheets[index].modified = Date(timeIntervalSince1970: 3e9)
        b.pending.insert(b.sheets[index].id)
        a.change("Terrasse", number: "7", at: 2e9)
        a.sync(); b.sync(); a.sync()
        #expect(a.titles.count == 2 && b.titles.count == 2)
        #expect(a.first("Terrasse") == "7 m" && b.first("Terrasse") == "7 m")
    }

    @Test func deletingTravelsButNeverTakesAChange() {
        var (a, b) = pair()
        a.delete("Stromkosten"); a.sync(); b.sync()
        #expect(b.titles == ["Terrasse"])
        // Deleted here, changed there: the change wins, whoever comes first.
        a.delete("Terrasse"); b.change("Terrasse", number: "9", at: 2e9)
        a.sync(); b.sync(); a.sync()
        #expect(a.first("Terrasse") == "9 m" && b.first("Terrasse") == "9 m")
        a.delete("Terrasse"); b.change("Terrasse", number: "5", at: 3e9)
        b.sync(); a.sync(); b.sync()
        #expect(a.first("Terrasse") == "5 m" && b.first("Terrasse") == "5 m")
    }

    @Test func emptySheetsStayHere() {
        #expect(SyncBook().unsent([Sheet(title: "Neues Blatt")]).isEmpty)
    }

    @Test func settlesDown() {
        var (a, b) = pair()
        a.change("Terrasse", number: "7", at: 2e9); b.change("Terrasse", number: "8", at: 3e9)
        for _ in 0..<4 { a.sync(); b.sync() }
        let versions = a.cloud.records.mapValues(\.version)
        for _ in 0..<3 { a.sync(); b.sync() }
        #expect(a.cloud.records.mapValues(\.version) == versions)
    }
}

@Suite struct Introduction {
    @Test func everyStepCanBeDone() throws {
        var e = SheetEditor(Tour.sheet()), start = e.sheet
        #expect(e.result("Eimer") == "3 Stk" && e.result("Gesamt") == "119,70 €")
        for step in Tour.allCases { #expect(!step.isDone(from: start, now: e), "\(step)") }

        let length = try #require(e.sheet.index(of: e.id("Länge")))
        var sheet = e.sheet
        sheet.lines[length].atoms = Atom.digits("9") + [.unit("m")]
        e = SheetEditor(sheet)
        #expect(Tour.turnNumber.isDone(from: start, now: e))
        #expect(e.result("Eimer") == "4 Stk")

        e.select(e.id("Eimer"))
        #expect(Tour.followColours.isDone(from: start, now: e))

        e.link(e.id("Zubehör"), to: e.id("Gesamt"), by: .add)
        #expect(Tour.pullThread.isDone(from: start, now: e))
        #expect(e.result("Gesamt") == "184,60 €")

        start = e.sheet
        e.appendLine(); e.type(.digit("5"))
        #expect(Tour.addNumber.isDone(from: start, now: e))
        #expect(Tour.addNumber.next == nil)
        #expect(Tour.allCases.filter(\.needsKeys) == [.addNumber])
    }

    @Test func allExamplesCalculate() {
        for sheet in Sheet.gallery() + Sheet.starters() {
            let evaluator = Evaluator(sheet)
            for line in sheet.lines where !line.atoms.isEmpty { #expect(evaluator.result(line.id).error == nil, "\(sheet.title): \(line.name)") }
        }
    }
}

@Suite struct Safeguards {
    @Test func aFileThatCannotBeOpenedStaysInPlace() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "rechenfaden-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        // A folder in place of the file exists but cannot be read as one.
        let url = folder.appending(path: "blaetter.json")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        #expect(throws: SheetStore.Failure.unreadable) { try SheetStore(url: url).load() }
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path) == ["blaetter.json"])
    }

    @Test func onlyTheIntroductionItselfCounts() {
        #expect(Tour.matches(Tour.sheet()))
        #expect(!Tour.matches(Sheet(title: Tour.sheet().title, text: "Fläche: 20 m²")))
    }
}

@Suite struct PinnedTotal {
    @Test func lastCalculatedLineStaysInViewAndTheRestScrolls() throws {
        var editor = SheetEditor(Sheet(title: "Test", text: "A: 2 €\nB: 3 €\nSumme: A + B"))
        editor.appendLine()
        editor.togglePin()
        let total = try #require(editor.sheet.pinnedLine)
        #expect(total.name == "Summe")
        #expect(!editor.sheet.scrollingLines.contains { $0.id == total.id })
        // New lines go above it on the paper.
        editor.appendLine()
        #expect(editor.sheet.pinnedLine?.id == total.id)
        #expect(editor.sheet.scrollingLines.count == editor.sheet.lines.count - 1)
        editor.togglePin()
        #expect(editor.sheet.pinned == nil && editor.sheet.scrollingLines == editor.sheet.visibleLines)
    }

    @Test func deletingTheTotalLetsGoOfIt() throws {
        var editor = SheetEditor(Sheet(title: "Test", text: "A: 2 €\nB: 3 €"))
        editor.togglePin()
        editor.delete(try #require(editor.sheet.pinned))
        #expect(editor.sheet.pinned == nil)
    }

    @Test func emptySheetHasNothingToPin() {
        var editor = SheetEditor(Sheet(title: "Leer"))
        editor.togglePin()
        #expect(editor.sheet.pinned == nil)
    }

    @Test func isSavedWithTheSheet() throws {
        var sheet = Sheet.examples()[0]
        sheet.pinned = sheet.lastLine?.id
        #expect(sheet.pinned != nil)
        #expect(try JSONDecoder().decode(Sheet.self, from: JSONEncoder().encode(sheet)) == sheet)
    }
}

@Suite struct WrittenByHand {
    @Test(arguments: [
        ("3x4 m", "12 m"), ("2,5m x3m", "7,5 m²"), ("2X3", "6"), ("8 mm + 1 cm", "0,018 m"), ("3 Stück mal 12 €/Stück", "36 €"),
        ("2 Stunden mal 45 €/Stunde", "90 €"), ("5 + 5 = 10", "10"), ("=5+5", "10"), ("Fläche: 3x4 m = 12 m", "12 m"),
    ])
    func understands(_ text: String, _ expected: String) {
        let sheet = Sheet(title: "")
        #expect(Evaluator(sheet).evaluate(TextReader.read(text, in: sheet).atoms, in: sheet).text == expected)
    }

    /// Shared text states the results, which must not be counted again.
    @Test func sharedTextComesBackTheSame() {
        for sheet in Sheet.gallery() {
            var editor = SheetEditor(Sheet(title: ""))
            for row in sheet.plainText().split(whereSeparator: \.isNewline) { editor.add(TextReader.read(String(row), in: editor.sheet)) }
            let before = Evaluator(sheet), after = Evaluator(editor.sheet)
            for line in sheet.lines where !line.atoms.isEmpty {
                let copy = editor.sheet.lines.last { $0.name == line.name }
                #expect(copy.map { after.text($0.id) } == before.text(line.id), "\(sheet.title): \(line.name)")
            }
        }
    }

    @Test func resultBehindACalculationWithoutName() {
        let sheet = Sheet(title: "", text: "Länge: 5 m\nBreite: 4 m")
        let shared = TextReader.read("Länge × Breite = 20 m²", in: sheet), named = TextReader.read("Fläche = Länge × Breite", in: sheet)
        #expect(shared.name.isEmpty && named.name == "Fläche")
        #expect(shared.atoms == named.atoms && shared.atoms.count == 3)
    }

    @Test func endlessNumberHasNoKnob() {
        let line = Line(atoms: Atom.digits(String(repeating: "9", count: 400)))
        #expect(SheetEditor(Sheet(title: "", lines: [line])).knob(line: line.id, at: 0) == nil)
    }
}

@Suite struct RoundingAndUnits {
    @Test(arguments: [("39,9 €/Stk", "39,90 €/Stk"), ("52 €/m²", "52 €/m²"), ("0,3123 €/kWh", "0,3123 €/kWh"), ("0,3 €/kWh", "0,30 €/kWh"), ("33 € / 2 m²", "16,50 €/m²")])
    func pricesLookLikeAmounts(_ input: String, _ expected: String) {
        let sheet = Sheet(title: "", lines: [Line(atoms: TextReader.read(input, in: Sheet(title: "", lines: [])).atoms)])
        #expect(Evaluator(sheet).text(sheet.lines[0].id) == expected)
    }

    @Test(arguments: [
        ("abrunden(7 / 2)", "3"), ("runden(7 / 2)", "4"), ("runden(-2,5)", "−3"), ("runden(10 € / 3; 2)", "3,33 €"), ("aufrunden(10 / 3; 1)", "3,4"),
        ("abrunden(1234; -2)", "1.200"), ("abrunden(0,3 / 0,1)", "3"), ("max(2; 3)", "3"), ("min(2; 3; 1)", "1"), ("max(4 m; 50 cm)", "4 m"),
        ("max(2 Stk; 3)", "3 Stk"), ("max(2; 3) × 2", "6"), ("max(7)", "7"), ("max(1 m²; 3 €)", "m² und € passen nicht zusammen"),
        ("runden(1; 2; 3)", "Zu viele Werte in der Klammer"), ("aufrunden(2,5)²", "9"), ("aufrunden(3,2) cm", "4"),
        // Prose and the unit are no functions.
        ("3 Runden mal 400 m", "1.200 m"), ("90 min", "1,5 h"), ("90 min + 1 h", "2,5 h"),
        ("2 m³ / 40 l", "50"), ("10 l * 145 €/m³", "1,45 €"), ("1 m³ + 500 l", "1,5 m³"), ("500 l + 1 m³", "1.500 l"), ("4 * 40 l", "160 l"),
        ("100 € + max(5 %; 3 %)", "105 €"), ("runden(12,6 %)", "13 %"), ("max(50 %; 0,2)", "0,5"), ("5 t mal 20 €/t", "100 €"),
        ("250 g * 4", "1 kg"), ("1 t + 5 kg", "1.005 kg"),
    ])
    func text(_ input: String, _ expected: String) {
        let sheet = Sheet(title: "", lines: [Line()]), atoms = TextReader.read(input, in: sheet).atoms
        let outcome = Evaluator(sheet).evaluate(atoms, in: sheet)
        #expect((outcome.error ?? outcome.text) == expected)
        #expect(TextReader.read(sheet.expressionText(atoms), in: sheet).atoms == atoms)
    }

    /// Rounding happens in the unit the user sees, not in metres, kilograms and hours.
    @Test(arguments: [
        ("runden(14,6 cm)", 0.15), ("abrunden(80 cm)", 0.8), ("runden(2 × 14,64 cm; 1)", 0.293), ("aufrunden(1,4 km)", 2000), ("runden(250,4 g)", 0.25),
        ("runden(90,4 min)", 1.5), ("runden(14,6 cm + 1 m)", 1.15), ("aufrunden(120 cm × 90 cm)", 2), ("aufrunden(2,2 m)", 3), ("max(runden(14,6 cm); 1 cm)", 0.15),
    ])
    func roundsInTheTypedUnit(_ input: String, _ expected: Double) throws {
        let sheet = Sheet(title: "", lines: [Line()])
        let value = try #require(Evaluator(sheet).evaluate(TextReader.read(input, in: sheet).atoms, in: sheet).quantity?.value)
        #expect(abs(value - expected) < 1e-9)
    }

    @Test func roundsComputedLinesAsShown() {
        let sheet = Sheet(title: "", text: "Fahrzeit: 3 × 90 min\nStunden: aufrunden(Fahrzeit)")
        #expect(Evaluator(sheet).text(sheet.lines[1].id) == "5 h")
    }

    @Test func aFailingTotalIsNotReplaced() throws {
        let broken = Sheet(title: "Quelle", text: "Schrauben: 45 €\nGesamt: Schrauben + 3 m")
        var user = SheetEditor(Sheet(title: "Ziel"))
        user.use(broken, line: nil)
        let ready = try #require(Workbook.refreshed([broken, user.sheet]).last)
        #expect(Evaluator(ready).result(ready.lines[0].id).error == "Quelle prüfen")
    }

    @Test(arguments: [
        ("Gesamt: 45 €\nRest: 5 m² + 2 m", "Gesamt"), ("Preis: 45 €\nGesamt: Preis + 3 m", "Gesamt"), ("Preis: 45 €\nZwei: Preis + 3 m\nGesamt: Zwei × 2", "Gesamt"),
        ("Länge: 3 m\nGesamt: Länge + 2 kg", "Gesamt"), ("Kaputt: 5 € + 3 m\nGesamt: 45 €", "Gesamt"),
    ])
    func totalIgnoresFailingNotes(_ text: String, _ name: String) {
        #expect(Sheet(title: "", text: text).total()?.name == name)
    }

    @Test func overviewKeepsFailingGroups() {
        let sheet = Sheet(title: "", text: "# Dach\nDachkosten: 5 € + 3 m\n# Keller\nKellerkosten: 7 €\n# Maße\nBreite: 3 m")
        #expect(sheet.overview(Evaluator(sheet)).map(\.heading.name) == ["Dach", "Keller"])
    }

    @Test func roundsSourcesInTheirUnit() throws {
        var source = SheetEditor(Sheet(title: "Quelle", text: "Länge: 6,02 m\nAbstand: Länge ÷ 8\nGanz: runden(Abstand)\nBreite: 14,6 cm"))
        source.setUnit("cm", of: source.id("Abstand"))
        #expect(abs((Evaluator(source.sheet).result(source.id("Ganz")).quantity?.value ?? 0) - 0.75) < 1e-9)
        // Also from another sheet.
        var user = SheetEditor(Sheet(title: "Ziel"))
        user.insert(.round); user.insert(.open)
        user.use(source.sheet, line: source.id("Breite"))
        let ready = try #require(Workbook.refreshed([source.sheet, user.sheet]).last)
        #expect(abs((Evaluator(ready).result(ready.lines[0].id).quantity?.value ?? 0) - 0.15) < 1e-9)
        #expect(try JSONDecoder().decode(Sheet.self, from: JSONEncoder().encode(ready)) == ready)
    }

    @Test(arguments: [("122729 €", "122.729,00", "€"), ("3826,49 €", "3.826,49", "€"), ("0 € - 5 €", "−5,00", "€"), ("85 €/m²", "85,00", "€/m²"), ("0,3123 €/kWh", "0,3123", "€/kWh"), ("11 m", "11", "m"), ("5 %", "5", "%"), ("27", "27", "")])
    func paperHasColumns(_ input: String, _ number: String, _ unit: String) {
        let sheet = Sheet(title: "", lines: [Line(atoms: TextReader.read(input, in: Sheet(title: "", lines: [])).atoms)])
        let columns = Evaluator(sheet).columns(sheet.lines[0].id)
        #expect(columns.number == number && columns.unit == unit)
    }

    @Test func overviewListsWhatGroupsComeTo() throws {
        let house = try #require(Sheet.gallery().first { $0.title == "Einfamilienhaus" }), evaluator = Evaluator(house)
        let groups = house.overview(evaluator)
        #expect(groups.count > 1)
        #expect(groups.allSatisfy { group in !group.results.isEmpty && group.results.allSatisfy { evaluator.result($0.id).quantity?.unitText == "€" } })
        let plain = Sheet(title: "", text: "# Raum\nLänge: 4 m\nFläche: Länge × 3 m")
        #expect(plain.overview(Evaluator(plain)).map { $0.results.map(\.name) } == [["Fläche"]])
    }

    @Test func aDoseKeepsItsUnit() {
        #expect(Quantity(5, ["l": 1]).unitChoices == ["l", "m³"])
        let sheet = Sheet(title: "", text: "Menge: 20 l\nBecken: 4 m³\nDosis: Menge ÷ Becken")
        #expect(Evaluator(sheet).text(sheet.lines[2].id) == "5 l/m³")
    }

    @Test func resultShowsInTheChosenUnit() throws {
        var e = SheetEditor(Sheet(title: "", text: "Länge: 6 m\nFelder: 8\nAbstand: Länge ÷ Felder\nDoppelt: Abstand × 2"))
        let gap = e.id("Abstand")
        #expect(Evaluator(e.sheet).result(gap).quantity?.unitChoices == ["mm", "cm", "m", "km"])
        e.setUnit("cm", of: gap)
        #expect(Evaluator(e.sheet).text(gap) == "75 cm")
        #expect(Evaluator(e.sheet).text(e.id("Doppelt")) == "1,5 m")
        #expect(Evaluator(e.sheet).text(Quantity(0.1, ["m": 1]), like: gap) == "10 cm")
        #expect(e.sheet.plainText().contains("Abstand: Länge ÷ Felder = 75 cm"))
        let stored = try JSONDecoder().decode(Sheet.self, from: JSONEncoder().encode(e.sheet))
        #expect(stored == e.sheet)
        // The line may come to something else later.
        e.select(e.id("Länge")); e.backspace(); e.insert(.unit("€"))
        #expect(Evaluator(e.sheet).text(gap) == "0,75 €")
        // A typed value in another unit is worth showing.
        var typed = SheetEditor(Sheet(title: "", text: "Breite: 14,5 cm"))
        typed.setUnit("mm", of: typed.id("Breite"))
        #expect(Evaluator(typed.sheet).text(typed.id("Breite")) == "145 mm")
        #expect(!Evaluator(typed.sheet).repeatsInput(typed.sheet.lines[0], in: typed.sheet))
    }

    @Test func separatorOnlyInsideFunctions() {
        var e = SheetEditor(Sheet(title: "", lines: [Line()]))
        e.insert(.digit("2")); e.insert(.separator)
        #expect(e.line.atoms == [.digit("2")])
        e.clear()
        for atom: Atom in [.maximum, .open, .open, .digit("2"), .separator, .close, .separator, .separator, .digit("3"), .close, .separator] { e.insert(atom) }
        #expect(e.line.atoms == [.maximum, .open, .open, .digit("2"), .close, .separator, .digit("3"), .close])
        #expect(Evaluator(e.sheet).text(e.selection) == "3")
        e.moveCursor(to: 0); e.stepCursor(1)
        #expect(e.cursor == 2)
    }

    @Test func notation() {
        func node(_ text: String) -> MathNode {
            let sheet = Sheet(title: "", lines: [Line()])
            return MathNode.node(for: TextReader.read(text, in: sheet).atoms) { _ in false }
        }
        #expect(node("abrunden(7)") == .floor(.atoms(2..<3)))
        #expect(node("max(7; 3 + 1)") == .call("max", [.atoms(2..<3), .row([.atoms(4..<5), .text("+"), .atoms(6..<7)])]))
        #expect(node("aufrunden(7; 1)") == .call("aufrunden", [.atoms(2..<3), .atoms(4..<5)]))
    }
}

@Suite struct CopiesAndExcerpts {
    @Test func copyStandsOnItsOwn() {
        var original = Sheet.examples()[0]
        original.pinned = original.lastLine?.id
        let copy = original.copy(title: "Terrasse 2", isTemplate: true)
        #expect(copy.isTemplate && !original.isTemplate)
        #expect(Set(copy.lines.map(\.id)).isDisjoint(with: original.lines.map(\.id)))
        #expect(Set(copy.lines.flatMap(\.references)).isSubset(of: copy.lines.map(\.id)))
        #expect(copy.pinnedLine?.name == original.pinnedLine?.name)
        let a = Evaluator(original), b = Evaluator(copy)
        #expect(original.lines.map { a.text($0.id) } == copy.lines.map { b.text($0.id) })
    }

    @Test func aGroupWithoutItsSteps() throws {
        let sheet = Sheet.examples()[0], list = try #require(sheet.lines.first { $0.name == "Einkaufszettel" })
        #expect(sheet.plainText(group: list.id, showsSteps: false) == "Terrasse\n\nEinkaufszettel\nPakete: 12\nLeisten: 17 Stk\nStelzlager: 143 Stk\nSchrauben: 924 Stk")
    }
}

@Suite struct LinkedSheets {
    /// Bad and Küche feed Haus, Haus feeds Jahr.
    private func sheets() -> [Sheet] {
        let bath = Sheet(title: "Bad", text: "Fläche: 10 m²\nPreis: 50 €/m²\nKosten: Fläche × Preis")
        let kitchen = Sheet(title: "Küche", text: "Kosten: 300 €")
        var house = SheetEditor(Sheet(title: "Haus"))
        house.use(bath, line: nil); house.use(kitchen, line: nil)
        house.appendLine(); house.rename(house.selection, to: "Gesamt")
        house.insert(.reference(house.id("Bad"))); house.insert(.operation(.add)); house.insert(.reference(house.id("Küche")))
        var year = SheetEditor(Sheet(title: "Jahr"))
        year.use(house.sheet, line: house.id("Gesamt")); year.insert(.operation(.multiply)); year.insert(.digit("2"))
        return Workbook.refreshed([year.sheet, house.sheet, bath, kitchen])
    }
    private func total(_ sheet: Sheet) -> String { sheet.total().map { let e = Evaluator(sheet); return e.result($0.id).error ?? e.text($0.id) } ?? "" }

    @Test func aChangeRunsThroughTheChain() {
        var all = sheets()
        #expect(all.map(total) == ["1.600 €", "800 €", "500 €", "300 €"])
        #expect(all[0].lines[0].name == "Gesamt")
        #expect(all[0].expressionText(all[0].lines[0].atoms) == "Haus › Gesamt × 2")
        var bath = SheetEditor(all[2])
        bath.setNumber(line: bath.id("Fläche"), at: 0, to: 20)
        bath.retitle("Bad oben")
        all[2] = bath.sheet
        all = Workbook.refreshed(all)
        #expect(all.map(total) == ["2.600 €", "1.300 €", "1.000 €", "300 €"])
        #expect(all[1].imports.map(\.name) == ["Bad oben", "Küche"])
        // Another line becomes the total.
        all[2].pinned = bath.id("Preis")
        #expect(Evaluator(Workbook.refreshed(all)[1]).result(all[1].lines[0].id).text == "50 €/m²")
    }

    @Test func aDeletedSourceLeavesItsValue() throws {
        let all = sheets(), left = Workbook.refreshed(Array(all.dropLast(2)))
        #expect(left.map(total) == ["1.600 €", "800 €"])
        #expect(left[1].imports.map(\.isGone) == [true, true])
        #expect(Workbook.refreshed(left + all.suffix(2))[1].imports.map(\.isGone) == [false, false])
        #expect(Workbook.users(of: all[2].id, in: all) == ["Haus"])
        let stored = try JSONDecoder().decode([Sheet].self, from: JSONEncoder().encode(left))
        #expect(stored == left)
    }

    @Test func circlesAreReportedNotFollowed() {
        var all = sheets()
        #expect(Workbook.does(all[0].id, dependOn: all[2].id, in: all))
        #expect(!Workbook.does(all[2].id, dependOn: all[0].id, in: all))
        var bath = SheetEditor(all[2])
        bath.use(all[0], line: nil)
        all[2] = bath.sheet
        all = Workbook.refreshed(all)
        #expect(Evaluator(all[2]).result(all[2].lines.last!.id).error?.hasPrefix("Kreisbezug") == true)
        #expect(Evaluator(all[0]).result(all[0].lines[0].id).error?.hasPrefix("Kreisbezug") == true)
    }

    @Test func aSourceWithoutResult() {
        let empty = Sheet(title: "Leer")
        var e = SheetEditor(Sheet(title: "Ziel"))
        e.use(empty, line: nil)
        let all = Workbook.refreshed([e.sheet, empty])
        #expect(Evaluator(all[0]).result(e.selection).error == "Leer prüfen")
    }

    @Test func fillsTheGapAndLetsGo() {
        let all = sheets()
        var e = SheetEditor(Sheet(title: "", text: "Puffer: 100 €"))
        e.insert(.operation(.add)); e.use(all[3], line: nil); e.use(all[3], line: nil)
        #expect(e.sheet.lines.count == 2 && e.sheet.imports.count == 1)
        e = SheetEditor(Workbook.refreshed([e.sheet] + all)[0])
        #expect(e.result("Puffer") == "400 €")
        e.unlink(line: e.id("Puffer"), at: 5)
        #expect(e.sheet.expressionText(e.sheet.lines[0].atoms) == "100 € + 300 €")
        e.delete(e.sheet.lines[1].id)
        #expect(Workbook.refreshed([e.sheet] + all)[0].imports.isEmpty)
    }

    @Test func linksFollowATwin() {
        let all = sheets(), twin = all[2].copy(title: "Bad")
        let house = Workbook.relinked(all[1], from: all[2], to: twin)
        #expect(total(Workbook.refreshed([house, twin, all[3]])[0]) == "800 €")
        #expect(!house.sameContent(as: all[1]))
    }
}
