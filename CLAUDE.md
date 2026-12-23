# Rechenfaden

Rechner für iPhone, iPad und Mac (Catalyst): Zettel und Fläche zeigen dieselbe Rechnung.

- `project.yml` ist die Quelle, das Xcode-Projekt entsteht mit `xcodegen generate`.
- Rechnen, Bearbeiten, Kartenlayout und Speichern liegen in `RechenfadenKit` und haben Tests. `Apps/App` enthält nur Oberfläche.
- Lasermessgerät: Verbindung in `Apps/App/LaserMeter.swift`, Pakete (`LaserDialect`) und Übernahme im Kit.
  Die Protokolle stammen aus offenen Projekten, nicht von den Herstellern. Im Simulator gibt es statt Bluetooth Übungsgeräte.
- Trinkgeld: Ablauf in `TipJar` (Kit), StoreKit in `Apps/App/SupportView.swift`, gleich wie in Blende. Schaltet nichts frei und fragt nie von selbst. In der App kein Link auf Spendenseiten. Zum Ausprobieren `Config/Rechenfaden.storekit` im Schema wählen.
- Ablage nach `tool/werkbank/STANDARD.md` (Native Apps), Store- und TestFlight-Texte in `store/ios/`.
- Prüfen: `tool/release.sh verify` (Ordner, Tests, Bau für iOS und Mac).
- Öffentliches Repo unter MIT: nichts Privates und keine Schlüssel. Das Entwicklerteam steht nur in `Config/Local.xcconfig` (nicht im Git).
- Neue Dateien bekommen oben den zweizeiligen Lizenz-Header wie die vorhandenen (SPDX MIT, @regetskcob). JSON und Bilder nicht.
- Aufbau und Entscheidungen stehen im GitHub-Wiki. Bei neuen Entscheidungen dort nachtragen.
- Texte der Oberfläche deutsch, Code und Kommentare englisch, Commits deutsch.

## Gespeicherte Blätter müssen sich immer öffnen lassen

- Neue Felder in `Line` oder `Sheet` nur mit `decodeIfPresent` und Standardwert lesen.
- Fälle von `Atom` und `Operation` nie umbenennen oder entfernen, ihr Name steht in den Dateien.
- Bei jeder Änderung am Format eine Datei der bisherigen Fassung nach
  `RechenfadenKit/Tests/RechenfadenKitTests/Fixtures` legen. Vorhandene Dateien dort nie ändern oder löschen.

## Einheiten, Verweise auf andere Blätter, Teilen

- Gerechnet wird in Grundeinheiten. `Line.unit` ändert nur die Anzeige. `Quantity.unit` merkt sich die sichtbare Einheit fürs Runden, sonst würden aus 14,6 cm 0 m.
- Werte aus anderen Blättern stehen als `Import` im Blatt, mit dem letzten bekannten Wert. `Workbook.refreshed` bringt sie auf den Stand und erkennt Kreise. Jedes Gerät macht das selbst, es ist keine Änderung für iCloud.
- Vorlagen sind Blätter mit `isTemplate`. Alles, was Blätter auflistet, muss sie aussortieren.
- PDF und Bild zeichnet `SharedPaper`. Zahl und Einheit haben eigene Spalten, alle Zahlen dieselbe Größe, Beträge immer mit Cent (`Evaluator.columns`).

## Fläche und Formeln

- Die Fläche liegt in einer `UIScrollView` (`ZoomCanvas`), weil SwiftUIs `ScrollView` nicht zoomt. Fäden als `Path` zeichnen, ein großes `Canvas` wird verkleinert abgeschnitten.
- Formeln: `FormulaPart` zerlegt in Klammern und Blöcke (Ansicht „Einfach“), `MathNode` in Brüche und ⌈ ⌉ („Mathematisch“). Farben je Variable vergibt `SourceTint` einmalig, sie stehen in `Line.tint`.
- Klick in eine Formel: `CursorTarget` (Kit) sucht die nächste Stelle. Kapseln haben kein eigenes Menü, weil das Zeilenmenü der Liste es verdeckt.
- Karten sind so hoch wie ihre Formel. Gemessene Höhen liegen in `ZoomCanvas.heights` und gehen in `CanvasLayout` ein, nie mit fester Kartenhöhe rechnen.
- Maße und Schriften des Zettels stehen in `PaperSize`, am Mac deutlich feiner als auf iPhone und iPad.
- Gruppen liegen nebeneinander, wo Platz ist (`CanvasLayout.Grid`: Karten je Gruppe, Gruppen je Reihe). Unter 50 % Zoom zeigen Karten nur Name und Ergebnis und behalten ihre Größe.
- Faden: Die Karte selbst erkennt Züge, die auf ihrem Kreis beginnen (`grip`), weil sie die Berührung oft statt des Kreises bekommt.

## Beispiele und Einführung

- Beispiele stehen als Text in `SheetText.swift`, die Schritte der Einführung in `Tour.swift`. Ein Schritt gilt als erledigt, sobald das Blatt es zeigt, egal auf welchem Weg.
- Jeder Hinweis holt seine Zeile selbst ins Bild (`Tour.line(in:)`).

## iCloud

- Schalter `ICLOUD_SYNC` in `project.yml`, dazu die Dateien in `Config/Entitlements/`. Er steht auf `NO`, solange der Container nicht angelegt ist.
- `SyncBook` (Kit, mit Tests) entscheidet, `CloudSync` führt aus. Oberste Regel: Keine Rechnung geht verloren, im Zweifel gibt es eine Kopie zu viel.
- Ändert sich das Format so, dass ältere Fassungen etwas verlieren würden, `CloudSync.format` erhöhen.
