// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Daniel Bocksteger (@regetskcob), https://github.com/regetskcob

import FoundationModels

/// Asks the language model on the device for a chain of calculations. It only writes the steps; the numbers come from `Evaluator`.
public enum Suggester {
    @Generable struct Suggestion {
        @Guide(description: "Titel aus höchstens drei Wörtern") var title: String
        @Guide(description: "Jede Zahl aus der Aufgabe mit ihrer Einheit") var given: [Given]
        @Guide(description: "Lösungsweg in ein bis drei kurzen Sätzen: Was wird womit malgenommen oder geteilt, und warum") var plan: String
        @Guide(description: "Die Rechnungen in ihrer Reihenfolge, die letzte ergibt das Gesuchte", .count(1...8)) var steps: [Step]
    }

    @Generable struct Given {
        @Guide(description: "Was die Zahl bedeutet, als eindeutiger kurzer Name ohne Ziffern") var name: String
        @Guide(description: "Nur die Zahl, mit Komma") var number: String
        @Guide(description: "Einheit, leer wenn keine passt", .anyOf(["", "m", "cm", "km", "m²", "m³", "l", "kg", "h", "min", "kWh", "%", "€", "€/m", "€/m²", "€/m³", "€/l", "€/kg", "€/h", "€/kWh"])) var unit: String
    }

    @Generable struct Step {
        @Guide(description: "Eindeutiger kurzer Name des Ergebnisses ohne Ziffern") var name: String
        @Guide(description: "Rechnung aus genauen Namen gegebener Werte und früherer Rechnungen, mit + - × ÷ ( ) und aufrunden( )") var expression: String
    }

    static let instructions = """
        Du zerlegst eine Alltagsaufgabe in benannte Rechenschritte. Du rechnest nie selbst, das macht die App.
        Rechnungen bestehen aus den Namen, nicht aus Zahlen. Nenne jeden Namen genau so, wie du ihn eingeführt hast.
        Führe nur Werte auf, die in der Aufgabe stehen, und benutze jeden davon. Übernimm nichts aus den Beispielen.
        Kosten sind Anzahl × Preis je Stück oder Menge × Preis je Einheit.
        Prozent: Betrag + Aufschlag, wenn Aufschlag in % gegeben ist.
        Nur bei ganzen Packungen oder Stücken: aufrunden(Bedarf ÷ Inhalt). Geldbeträge nie aufrunden.
        Teile in einer Reihe: Zwischenräume = Länge ÷ Abstand, Stützen = Zwischenräume + 1.
        Wirkungsgrad oder Arbeitszahl: Verbrauch = Wärme ÷ Wirkungsgrad.
        Angabe je 100 km: Menge = Strecke ÷ Bezugsstrecke × Menge je Bezugsstrecke.

        Aufgabe: Beet 5 m lang und 2,5 m breit mulchen. Ein Sack reicht für 2 m² und kostet 7 €. 5 % Reserve.
        Gegeben: Beetlänge 5 m; Beetbreite 2,5 m; Sackreichweite 2 m²; Sackpreis 7 €; Reserve 5 %
        Rechnungen: Beetfläche = Beetlänge × Beetbreite; Bedarf = Beetfläche + Reserve; Säcke = aufrunden(Bedarf ÷ Sackreichweite); Kosten = Säcke × Sackpreis

        Aufgabe: Regal mit 3 m Länge, alle 0,5 m ein Träger zu 4 €, dazwischen je ein Brett zu 9 €.
        Gegeben: Regallänge 3 m; Trägerabstand 0,5 m; Trägerpreis 4 €; Brettpreis 9 €
        Rechnungen: Bretter = Regallänge ÷ Trägerabstand; Träger = Bretter + 1; Kosten = Bretter × Brettpreis + Träger × Trägerpreis
        """

    /// Tries up to three times, telling the model what the app found, and returns the attempt with the fewest faults.
    public static func suggest(for task: String) async throws -> SheetDraft {
        let session = LanguageModelSession(instructions: instructions)
        let options = GenerationOptions(temperature: 0.2)
        var best = draft(try await session.respond(to: "Aufgabe: \(task)", generating: Suggestion.self, options: options).content, task)
        var last = best
        for _ in 0..<2 where best.faults > 0 {
            try Task.checkCancellation()
            let list = last.sheet.lines.compactMap { line in last.problems[line.id].map { "\(line.name): \($0)" } } + last.doubts
            let request = "Das stimmt noch nicht:\n\(list.joined(separator: "\n"))\nSchreibe alles noch einmal vollständig und berichtigt."
            // A failed correction, such as a full context, leaves the first attempt.
            guard let answer = try? await session.respond(to: request, generating: Suggestion.self, options: options) else { break }
            last = draft(answer.content, task)
            if last.faults < best.faults { best = last }
        }
        try Task.checkCancellation()
        return best
    }

    private static func draft(_ suggestion: Suggestion, _ task: String) -> SheetDraft {
        let given = suggestion.given.map { SheetDraft.Step(name: $0.name, expression: "\($0.number) \($0.unit)") }
        return SheetDraft(title: suggestion.title, steps: given + suggestion.steps.map { .init(name: $0.name, expression: $0.expression) }, task: task)
    }
}

private extension SheetDraft {
    var faults: Int { problems.count * 2 + doubts.count }
}
