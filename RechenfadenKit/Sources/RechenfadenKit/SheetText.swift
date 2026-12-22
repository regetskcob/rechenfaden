// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Daniel Bocksteger (@regetskcob), https://github.com/regetskcob

import Foundation

public extension Sheet {
    /// Reads a whole sheet, one line of text each: "Name: Rechnung". "# Name" starts a group, "[Stk]" at the end sets the unit of the result.
    init(title: String, text: String) {
        self.init(title: title, lines: [])
        for row in text.split(separator: "\n") {
            if row.hasPrefix("# ") { lines.append(Line(name: String(row.dropFirst(2)))); continue }
            var row = String(row), unit: [Atom] = []
            if let match = row.firstMatch(of: /\s*\[(.+)\]$/) {
                unit = [.unit(String(match.output.1))]
                row.removeSubrange(match.range)
            }
            let reading = TextReader.read(row, in: self)
            lines.append(Line(name: reading.name, atoms: reading.atoms + unit))
        }
    }

    /// What a new user finds, with the introduction on top.
    static func starters() -> [Sheet] { [Tour.sheet()] + examples() + largeExamples().filter { $0.title == "Badsanierung" } }

    /// Everything there is to try out, from small to large.
    static func gallery() -> [Sheet] { [Tour.sheet()] + examples() + largeExamples() }

    /// Large sheets to try things out with. Every number is an example.
    static func largeExamples() -> [Sheet] {
        var home = Sheet(title: "Einfamilienhaus", text: house)
        // The monthly rate comes last, but the project is what it is about.
        home.pinned = home.lines.first { $0.name == "Projektkosten" }?.id
        return [Sheet(title: "Gartenhaus", text: gardenHouse), Sheet(title: "Badsanierung", text: bathroom), home]
    }
}

private let gardenHouse = """
Länge: 4 m
Breite: 3 m
Wandhöhe: 2,3 m
Giebelhöhe: 0,8 m
Grundfläche: Länge × Breite
Wandfläche: (Länge + Breite) × 2 × Wandhöhe + Breite × Giebelhöhe
# Fundament
Plattendicke: 15 cm
Kiesschicht: 20 cm
Plattenüberstand: 10 cm
Betonpreis: 145 €/m³
Kiespreis: 38 €/m³
Plattenfläche: (Länge + 2 × Plattenüberstand) × (Breite + 2 × Plattenüberstand)
Beton: Plattenfläche × Plattendicke
Kies: Plattenfläche × Kiesschicht
Fundamentkosten: Beton × Betonpreis + Kies × Kiespreis
# Wände
Bohlenbreite: 12 cm
Bohlenlänge: 4 m
Tür und Fenster: 3,2 m²
Wandverschnitt: 12 %
Bohlenpreis: 9,80 €/Stk
Nettowand: Wandfläche − Tür und Fenster
Bohlen: aufrunden((Nettowand + Wandverschnitt) ÷ (Bohlenlänge × Bohlenbreite)) [Stk]
Wandkosten: Bohlen × Bohlenpreis
# Dach
Dachüberstand: 30 cm
Sparrenabstand: 60 cm
Fläche je Paket: 3 m²
Schindelpreis: 34,90 €/Stk
Sparrenpreis: 14,50 €/Stk
Dachschräge: √((Breite ÷ 2)² + Giebelhöhe²) + Dachüberstand
Dachfläche: Dachschräge × (Länge + 2 × Dachüberstand) × 2
Schindelpakete: aufrunden(Dachfläche ÷ Fläche je Paket) [Stk]
Sparren: (aufrunden(Länge ÷ Sparrenabstand) + 1) × 2 [Stk]
Dachkosten: Schindelpakete × Schindelpreis + Sparren × Sparrenpreis
# Anstrich
Fläche je Dose: 6 m²
Anstriche: 2
Dosenpreis: 29,90 €/Stk
Dosen: aufrunden(Nettowand × Anstriche ÷ Fläche je Dose) [Stk]
Anstrichkosten: Dosen × Dosenpreis
# Kosten
Montagezeit: 24 h
Stundensatz: 48 €/h
Montage: Montagezeit × Stundensatz
Material: Fundamentkosten + Wandkosten + Dachkosten + Anstrichkosten
Rücklage: 8 %
Gesamtkosten: Material + Montage + Rücklage
"""

private let bathroom = """
Raumlänge: 3,4 m
Raumbreite: 2,6 m
Raumhöhe: 2,5 m
Türfläche: 1,8 m²
Fensterfläche: 1,2 m²
Bodenfläche: Raumlänge × Raumbreite
Umfang: (Raumlänge + Raumbreite) × 2
Wandfläche: Umfang × Raumhöhe − Türfläche − Fensterfläche
# Abbruch
Abbruchpreis: 22 €/m²
Container: 320 €
Abbruchkosten: (Bodenfläche + Wandfläche) × Abbruchpreis + Container
# Boden
Bodenfliese Länge: 60 cm
Bodenfliese Breite: 30 cm
Bodenverschnitt: 10 %
Fliesen je Karton: 6 Stk
Kartonpreis: 48,50 €/Stk
Bodenfliesen: aufrunden((Bodenfläche + Bodenverschnitt) ÷ (Bodenfliese Länge × Bodenfliese Breite)) [Stk]
Kartons: aufrunden(Bodenfliesen ÷ Fliesen je Karton) [Stk]
Bodenkosten: Kartons × Kartonpreis
# Wand
Fliesenhöhe: 2,1 m
Wandfliese Länge: 40 cm
Wandfliese Breite: 25 cm
Wandverschnitt: 12 %
Wandfliesenpreis: 1,95 €/Stk
Geflieste Wand: Umfang × Fliesenhöhe − Türfläche − Fensterfläche
Wandfliesen: aufrunden((Geflieste Wand + Wandverschnitt) ÷ (Wandfliese Länge × Wandfliese Breite)) [Stk]
Wandkosten: Wandfliesen × Wandfliesenpreis
# Kleber und Fugen
Fläche je Sack: 5 m²
Kleberpreis: 18,90 €/Stk
Fläche je Eimer: 8 m²
Fugenpreis: 14,50 €/Stk
Klebefläche: Bodenfläche + Geflieste Wand
Klebersäcke: aufrunden(Klebefläche ÷ Fläche je Sack) [Stk]
Fugeneimer: aufrunden(Klebefläche ÷ Fläche je Eimer) [Stk]
Kleberkosten: Klebersäcke × Kleberpreis + Fugeneimer × Fugenpreis
# Abdichtung
Duschlänge: 1,2 m
Duschbreite: 0,9 m
Duschhöhe: 2,2 m
Abdichtpreis: 16,50 €/m²
Abdichtfläche: Duschlänge × Duschbreite + (Duschlänge + Duschbreite) × Duschhöhe
Abdichtkosten: Abdichtfläche × Abdichtpreis
# Sanitär
Waschtisch: 420 €
WC: 380 €
Duschwanne: 510 €
Armaturen: 640 €
Rohrlänge: 18 m
Rohrpreis: 12,80 €/m
Rohrkosten: Rohrlänge × Rohrpreis
Sanitärkosten: Waschtisch + WC + Duschwanne + Armaturen + Rohrkosten
# Elektro
Leuchten: 5 Stk
Leuchtenpreis: 64 €/Stk
Steckdosen: 4 Stk
Steckdosenpreis: 28 €/Stk
Elektrokosten: Leuchten × Leuchtenpreis + Steckdosen × Steckdosenpreis
# Arbeitszeit
Fläche je Stunde: 1,6 m²
Fliesenstunden: Klebefläche ÷ Fläche je Stunde × 1 h
Sanitärstunden: 26 h
Elektrostunden: 9 h
Stundensatz: 58 €/h
Lohnkosten: (Fliesenstunden + Sanitärstunden + Elektrostunden) × Stundensatz
# Summe
Material: Bodenkosten + Wandkosten + Kleberkosten + Abdichtkosten + Sanitärkosten + Elektrokosten
Handwerk: Abbruchkosten + Lohnkosten
Puffer: 10 %
Netto: Material + Handwerk + Puffer
Mehrwertsteuer: 19 %
Brutto: Netto + Mehrwertsteuer
"""

private let house = """
Hauslänge: 11 m
Hausbreite: 9 m
Geschosshöhe: 2,75 m
Geschosse: 2
Grundfläche: Hauslänge × Hausbreite
Wohnfläche: Grundfläche × Geschosse × 0,8
Hausumfang: (Hauslänge + Hausbreite) × 2
Fassadenfläche: Hausumfang × Geschosshöhe × Geschosse
Rauminhalt: Grundfläche × Geschosshöhe × Geschosse
# Grundstück
Grundstücksfläche: 620 m²
Bodenpreis: 185 €/m²
Kaufpreis: Grundstücksfläche × Bodenpreis
Grunderwerbsteuer: 5 %
Notar: 2 %
Kaufnebenkosten: Kaufpreis × (Grunderwerbsteuer + Notar)
Grundstückskosten: Kaufpreis + Kaufnebenkosten
# Erdarbeiten
Arbeitsraum: 0,8 m
Grubentiefe: 0,6 m
Aushubpreis: 24 €/m³
Abfuhrpreis: 19 €/m³
Auflockerung: 25 %
Aushub: (Hauslänge + 2 × Arbeitsraum) × (Hausbreite + 2 × Arbeitsraum) × Grubentiefe
Abfuhr: Aushub + Auflockerung
Erdkosten: Aushub × Aushubpreis + Abfuhr × Abfuhrpreis
# Bodenplatte
Plattenstärke: 25 cm
Betonpreis: 260 €/m³
Bewehrungspreis: 38 €/m²
Dämmpreis: 55 €/m²
Plattenbeton: Grundfläche × Plattenstärke
Betonkosten: Plattenbeton × Betonpreis
Bewehrung und Dämmung: Grundfläche × (Bewehrungspreis + Dämmpreis)
Plattenkosten: Betonkosten + Bewehrung und Dämmung
# Mauerwerk
Steinlänge: 50 cm
Steinhöhe: 25 cm
Fensterfläche: 34 m²
Bruch: 5 %
Steine je Palette: 60 Stk
Steinpreis: 19 €/Stk
Mauerfläche: Fassadenfläche − Fensterfläche
Steine: aufrunden((Mauerfläche + Bruch) ÷ (Steinlänge × Steinhöhe)) [Stk]
Paletten: aufrunden(Steine ÷ Steine je Palette)
Mauerkosten: Paletten × Steine je Palette × Steinpreis
# Fassade
Fassadenpreis: 165 €/m²
Gerüstpreis: 14 €/m²
Fassadenkosten: Mauerfläche × Fassadenpreis + Fassadenfläche × Gerüstpreis
# Dach
Firsthöhe: 3,2 m
Dachüberstand: 60 cm
Ziegelfläche: 0,08 m²
Ziegelpreis: 2,90 €/Stk
Dachstuhlpreis: 210 €/m²
Sparrenlänge: √((Hausbreite ÷ 2)² + Firsthöhe²) + Dachüberstand
Dachfläche: Sparrenlänge × (Hauslänge + 2 × Dachüberstand) × 2
Dachziegel: aufrunden(Dachfläche ÷ Ziegelfläche) [Stk]
Dachstuhl: Dachfläche × Dachstuhlpreis
Dachkosten: Dachziegel × Ziegelpreis + Dachstuhl
# Fenster und Türen
Fensterpreis: 850 €/m²
Innentüren: 11 Stk
Türpreis: 520 €/Stk
Haustür: 4200 €
Fensterkosten: Fensterfläche × Fensterpreis
Türkosten: Innentüren × Türpreis + Haustür
Öffnungskosten: Fensterkosten + Türkosten
# Haustechnik
Wärmepumpe: 32000 €
Bodenheizung: 85 €/m²
Elektropreis: 145 €/m²
Sanitärpauschale: 34000 €
Photovoltaik: 16500 €
Heizkosten: Wärmepumpe + Wohnfläche × Bodenheizung
Elektrokosten: Wohnfläche × Elektropreis
Technikkosten: Heizkosten + Elektrokosten + Sanitärpauschale + Photovoltaik
# Innenausbau
Estrichpreis: 45 €/m²
Putzpreis: 48 €/m²
Belagpreis: 95 €/m²
Innenwände: 310 m²
Estrichkosten: Wohnfläche × Estrichpreis
Putzkosten: (Innenwände + Mauerfläche) × Putzpreis
Belagkosten: Wohnfläche × Belagpreis
Treppe: 9500 €
Ausbaukosten: Treppe + Estrichkosten + Putzkosten + Belagkosten
# Finanzierung
Baukosten: Erdkosten + Plattenkosten + Mauerkosten + Fassadenkosten + Dachkosten + Öffnungskosten + Technikkosten + Ausbaukosten
Architekt: 10 %
Reserve: 8 %
Planung: Baukosten × Architekt
Puffer: Baukosten × Reserve
Projektkosten: Grundstückskosten + Baukosten + Planung + Puffer
Eigenkapital: 150000 €
Darlehen: Projektkosten − Eigenkapital
Zinssatz: 3,6 %
Tilgung: 2 %
Jahresrate: Darlehen × (Zinssatz + Tilgung)
Monatsrate: Jahresrate ÷ 12
Kosten je Quadratmeter: Projektkosten ÷ Wohnfläche
"""
