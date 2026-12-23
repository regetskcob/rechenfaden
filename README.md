# Rechenfaden

Ein Rechner für iPhone, iPad und Mac, in dem Zahlen Namen haben und miteinander verbunden sind. Ändert sich eine, rechnet alles mit.

*A calculator for iPhone, iPad and Mac with named, linked numbers. The app and its documentation are in German, code and comments in English.*

![Eine Badsanierung auf dem iPad: links der Zettel mit Formeln, rechts alle Werte als verbundene Karten](docs/images/readme/ipad-kette.jpg)

## Was die App kann

- **Zettel und Fläche:** dieselbe Rechnung als Liste oder als Karten, die Fäden verbinden.
- **An Zahlen ziehen:** Der Wert ändert sich beim Ziehen, eine Kurve zeigt, was das für das Ergebnis heißt.
- **Einheiten:** m, m², €, €/m², h, kWh und mehr rechnen mit und passen auf, dass nichts Unpassendes addiert wird.
- **Ergebnis in der passenden Einheit:** ob mm, cm oder m, entscheidet ein Menü, gerechnet wird gleich weiter.
- **Runden und vergleichen:** aufrunden, abrunden, runden, min und max.
- **Werte aus anderen Blättern:** Die Summe eines Blattes rechnet in einem anderen mit und bleibt aktuell.
- **Vorlagen:** Blätter duplizieren oder als Vorlage sichern.
- **Teilen** als PDF, Bild oder Text. Lange Rechnungen bekommen eine Übersicht mit den Ergebnissen jeder Gruppe.
- **Gruppen:** Lange Rechnungen lassen sich gliedern und zuklappen.
- **Formeln** wahlweise einfach oder mathematisch mit Bruchstrichen.
- **Rechnung beschreiben:** Apples Sprachmodell auf dem Gerät schlägt einen Rechenweg vor. Gerechnet wird immer in der App.
- **Lasermessgeräte** von Leica und Bosch über Bluetooth, dazu ein Tastaturmodus. Bisher nur mit nachgebildeten Geräten geprüft, nicht mit echten.

<img src="docs/images/readme/iphone-zettel.jpg" width="300" alt="Der Zettel auf dem iPhone mit der Einführung">

## Stand

Version 0.2.0, noch nicht im App Store. Dort soll die App kostenlos erscheinen. Der Abgleich über iCloud ist gebaut, aber noch abgeschaltet und nicht mit echten Geräten erprobt.

## Bauen

Nötig sind Xcode 27 und [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```sh
xcodegen generate
open Rechenfaden.xcodeproj
```

Für echte Geräte `Config/Local.xcconfig` mit dem eigenen Entwicklerteam anlegen (`DEVELOPMENT_TEAM = ABCDE12345`) und in `project.yml` eine eigene Bundle-ID eintragen. Im Simulator geht es ohne.

Alles prüfen (Tests, Bau für iOS und Mac):

```sh
tool/check.sh
```

## Mehr

Aufbau, Dateiformat und die Entscheidungen mit ihren Gründen stehen im [Wiki](https://github.com/regetskcob/rechenfaden/wiki).

Die Protokolle der Messgeräte stammen nicht von den Herstellern, sondern aus [dsisnero/disto](https://github.com/dsisnero/disto), [emlama/glm-mcp](https://github.com/emlama/glm-mcp) und [Kriechi/ble-bosch-plr-30-c](https://github.com/Kriechi/ble-bosch-plr-30-c), alle unter MIT. Leica, DISTO, Bosch und STABILA sind Marken ihrer Inhaber, die mit diesem Projekt nichts zu tun haben.

## Unterstützen

Alle Funktionen gibt es für alle, ohne Abo, Werbung und Tracking. Wer die Entwicklung unterstützen möchte, kann mir einen Kaffee ausgeben: [buymeacoffee.com/regetskcob](https://buymeacoffee.com/regetskcob). In der App-Store-Version gibt es dafür auch ein freiwilliges Trinkgeld, es schaltet nichts frei. Selbst gebaute Fassungen zeigen es nicht.

## Lizenz

[MIT](LICENSE)
