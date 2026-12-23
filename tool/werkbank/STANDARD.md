# Standard für App-Repos

Gilt für alle App-Repos: Flutter (Busclear, Panzergefecht, Bahnbaron, Jagdaufseher, Kalkar
kompakt, Streuwerk …), native Apps für Apple-Geräte (Blende, Kontor, Morgenausgabe,
Rechenfaden, Tourenfuchs) und alle neuen. Was davon auch für Repos ohne App gilt, steht
unter [Andere Repos](#andere-repos). Ziel: Jedes Projekt läuft gleich ab und legt gleich ab. Was ein
Projekt anders macht, steht in seiner `CLAUDE.md` und in `tool/werkbank.conf`.

## Ordnerstruktur

Jede Datei hat genau einen Ort. `werkbank layout` (Teil von `werkbank verify` und der CI)
lehnt unbekannte Einträge auf oberster Ebene und Medien außerhalb ihrer Ordner ab.

| Ordner | Inhalt |
|---|---|
| `lib/` | App-Quellcode |
| `test/` | Unit-, Widget- und Golden-Tests; Goldens in einem Unterordner `goldens/` |
| `integration_test/`, `test_driver/` | Tests auf Gerät oder Simulator, Store-Aufnahmen, Driver-Einstiege |
| `assets/` | Dateien, die in die App gebündelt werden – nur die |
| `android/`, `ios/`, `macos/`, `linux/`, `windows/`, `web/`, `tvos/`, `watchos/` | Plattformprojekte (Flutter-Standard, tvOS/watchOS über die Flutter-Forks) |
| `docs/` | Doku als Markdown; Bilder in `docs/images/<thema>/`, gedruckte Dokumente in `docs/pdf/` (Quellen und `build.sh` in `docs/pdf/<dokument>/`) |
| `tool/` | Skripte des Projekts; ein Werkzeug mit mehreren Dateien bekommt einen eigenen Ordner. `tool/werkbank/` ist die Kopie der werkbank, `tool/werkbank.conf` ihre Einstellung |
| `store/` | Alles für die Stores (Aufbau unten). Eingecheckt, außer das Projekt hält es privat – dann in `.gitignore`, und die `CLAUDE.md` sagt es |
| `site/` | Landingpage (Hugo); was sie ausliefert, liegt in `site/static/` oder `site/assets/` |
| `supabase/` | Backend (Migrationen, Funktionen, Vorlagen) |
| `build/` | Alles Erzeugte, ignoriert. `flutter clean` löscht es – was bleiben soll, gehört nicht hierhin |

Wurzeldateien: `README.md`, `CLAUDE.md`, `LICENSE`, bei offenen Projekten `CONTRIBUTING.md`,
`SECURITY.md` und `TRADEMARKS.md`, `CHANGELOG.md` (ggf. `CHANGELOG.de.md`),
`pubspec.*`, `analysis_options.yaml`, `l10n.yaml`, `dart_test.yaml`, `build.yaml`, `.mcp.json`,
`Gemfile*` (fastlane) und `package*.json` (Supabase-CLI und andere Node-Werkzeuge).
Weitere Wurzelordner nur für eigenständige Produkte neben der App (z. B. `ha-addon/`,
`box/` bei Busclear), eingetragen in `WB_TOP_EXTRA`.

### Native Apps

Apps mit XcodeGen (`project.yml`, kein `pubspec.yaml`) legen genauso ab. Statt `lib/` und der
Plattformordner haben sie:

| Ordner | Inhalt |
|---|---|
| `Apps/<Ziel>/` | je Ziel ein Ordner mit Quellen, `Info.plist`, Entitlements und Katalogen (App, Uhr, Widget, Erweiterungen); Namen überall gleich: `App` (Haupt-App), `Watch`, `TV`, `Widgets`, `ShareExtension`, `SafariExtension`, `PhotosExtension`; Code, den mehrere nutzen, in `Shared` |
| `<Name>Kit/` | Swift-Paket mit der Logik ohne Oberfläche, samt Tests. Ist das Repo selbst das Paket: `Package.swift`, `Sources/`, `Tests/` in der Wurzel |
| `Tests/`, `UITests/` | Tests, die am Xcode-Projekt hängen |
| `Config/` | Einstellungen des Projekts: `*.xcconfig`, StoreKit-Testdatei (`<App>.storekit`), Entitlements je Konfiguration in `Config/Entitlements/` |

Das Xcode-Projekt entsteht aus `project.yml` und ist ignoriert. Die Version steht nur dort
(`MARKETING_VERSION`, `CURRENT_PROJECT_VERSION: "0"`, siehe Version); `werkbank version` liest den
ersten Eintrag. Store-Archive baut `werkbank archive <Schema> <Plattform> [--upload]`.
Tests und Builds stehen in `tool/check.sh`, `tool/release.sh verify` ruft es nach der
Ordnerprüfung auf.

### Andere Repos

Pakete, Webseiten, Hardware und Einrichtung haben keine gemeinsame `verify`-Prüfung, aber
dieselben Namen: `README.md` (was es ist, wie man es benutzt), `CLAUDE.md` (Regeln für die
Arbeit daran), bei öffentlichen `LICENSE`, `docs/` für Doku mit Bildern in
`docs/images/<thema>/`, `tool/` für Skripte. In der Wurzel liegen keine Medien und keine
losen Arbeitsdateien.

### `store/`

```
store/
  ios/metadata/                    der fastlane-deliver-Baum: <de-DE|en-US>/ mit den Texten,
                                   dazu review_information/, copyright.txt, Kategorien
  ios/screenshots/<de-DE|en-US>/   fertige Screenshots, Präfix nach Gerät: iphone69_01_<name>.png, iphone63_…, ipad13_…
  ios/testflight/                  Beschreibung und „Was testen“ je Build
  ios/review/                      weitere Hinweise und Bilder für die App-Prüfung (was deliver
                                   nicht hochlädt)
  android/metadata/<de-DE|en-US>/  Texte und images/ im fastlane-supply-Format
                                   (images/phoneScreenshots/, sevenInchScreenshots/, tenInchScreenshots/,
                                   featureGraphic.png, icon.png)
  macos/screenshots/<de-DE|en-US>/   mac_01_<name>.png
  tvos/screenshots/, watchos/screenshots/   ebenso, tv_01_… und watch_01_…
  <macos|tvos>/metadata/<lang>/    nur Texte, die von ios/metadata/ abweichen
  raw/<gerät>/<de|en>/             Rohaufnahmen vor dem Rahmen (gerät: iphone, ipad, android-phone,
                                   android-tablet, mac, …); Querformat als <de|en>-land
  graphics/                        Banner, OG-Bilder und andere Store-Grafiken
  social/                          Beiträge für soziale Medien (optional)
  release/<version>/               Archiv hochgeladener Builds (immer ignoriert)
  archiv/                          alte Läufe, Sicherungen, Logs (immer ignoriert)
```

Sprachen: Store-Ordner heißen wie die Stores (`de-DE`, `en-US`), Rohaufnahmen wie die
App-Sprache (`de`, `en`).

## Ablauf

Jedes Projekt hat **einen** Einstieg `tool/release.sh <befehl>` (Vorlage:
`release.sh.example` im werkbank-Repo). Die gemeinsamen Schritte
ruft es über `tool/werkbank/bin/werkbank` auf; was nur das Projekt hat (Add-on, Box,
Watch-App, Seiten-Deploy), steht als eigener Befehl daneben.

| Befehl | Was | Quelle |
|---|---|---|
| `verify` | vor jedem Push: Layout, Übersetzungen, Format, Analyse, Tests, dann die Hooks `verify_quick_extra` und `verify_extra`; grün bei sauberem Arbeitsbaum merkt es sich den Commit (Stempel) | `werkbank verify` |
| `push [args]` | prüft HEAD mit `verify`, falls noch nicht geschehen, und pusht nur, wenn es grün ist (`--no-verify` überspringt das), danach Status `werkbank/verify` auf GitHub, damit die PR-CI ihre Prüfungen überspringt | `werkbank push` |
| `android` | signiertes AAB (baut fastlane oder ein Projektskript, nimmt `werkbank collect aab <pfad> [variante]` es auf) nach `build/release/<app>-<version>.aab`, Prüfung gegen den Debug-Schlüssel, Symbole wegsichern | `werkbank android` |
| `ios` | IPA nach `build/release/<app>-<version>.ipa`, mit `--upload` zu App Store Connect und danach in die TestFlight-Gruppen aus `WB_TF_GROUPS`; geht auch [ohne Apple-Konto in Xcode](#ohne-apple-konto-in-xcode) | `werkbank ios` |
| `changelog [--draft]` | Changelog-Abschnitt der Version in allen Sprachen fertig? `--draft` macht aus „Unreleased“ die Version | `werkbank changelog` |
| `notes [--draft]` | Release-Texte des Builds vollständig? `--draft` legt Entwürfe aus den gemergten PRs an | `werkbank notes` |
| `upload-apple <xcarchive>` | Archiv (iOS, macOS, tvOS) zu App Store Connect, mit dem API-Schlüssel oder sonst dem in Xcode angemeldeten Konto; scheitert die automatische Signatur, von Hand signiert | `werkbank upload-apple` |
| `resolved` | schlägt fehl, solange ein Store-Build `ios/**/Package.resolved` oder `macos/**/Package.resolved` geändert hat | `werkbank resolved` |
| `asc [build] [--group <name>]… [--wait <min>]` | App-Store-Connect-Texte aus `store/ios/` abgleichen (API-Schlüssel); mit Build dessen „Was testen“ auf jeder Plattform dieser Build-Nummer (iOS, macOS, tvOS, visionOS), mit `--group` (mehrfach) die TestFlight-Gruppen, bei externen Gruppen samt Beta-Review; `--wait` wartet, bis Apple den Build verarbeitet hat | `werkbank asc` |
| `upload-play [aab] [track]` | AAB mit Versionshinweisen in eine Play-Spur (Dienstkonto) | `werkbank upload-play` |
| `devicetest` | Integrationstests nacheinander auf allen angeschlossenen Geräten, Bericht in `build/devicetest/` | `werkbank devicetest` |
| `shots` | Rohaufnahmen nach `store/raw/` | Projekt (Simulator über `werkbank sim`) |
| `graphics` | aus `store/raw/` die fertigen Bilder in `store/<plattform>/…` | Projekt |
| `site` | Landingpage bauen und ausliefern | `werkbank site` (Abschnitt Landingpages) |

- **Version:** Der Name (`x.y.z`) steht nur in `pubspec.yaml`, bei nativen Apps in `project.yml`
  (`MARKETING_VERSION`), und ändert sich im selben PR wie der Changelog-Abschnitt dazu. Die
  **Build-Nummer vergibt niemand:** Sie ist die Zahl der Commits bis HEAD, wächst also mit jedem
  Merge; PRs nur für die Nummer gibt es nicht. Dafür steht in `pubspec.yaml` kein `+build` und in
  `project.yml` `CURRENT_PROJECT_VERSION: "0"` (Xcode braucht einen Wert). Store-Builds deshalb
  immer vom aktuellen `main`. Skripte lesen die Version mit `werkbank version`; wer selbst baut,
  gibt `$(wb_build_args)` an `flutter build` weiter. Denselben Commit noch einmal hochladen:
  `WB_BUILD=<höhere Zahl>`; der nächste Build muss dann wieder darüber liegen. Braucht der Code
  die Version, liest er sie zur Laufzeit (`package_info_plus`) oder bekommt sie beim Bauen
  (`--dart-define`), nie als Konstante. Steht noch eine Nummer in der Datei, gilt sie weiter.
- **Flutter-Version:** Es gilt die, die der Workflow festhält (`flutter-version`). Liegt sie unter
  `~/flutter/<version>`, nehmen alle werkbank-Befehle sie von selbst; sonst sagt `verify`, wie man
  sie holt. Eine andere Version formatiert und prüft anders, und die CI scheitert an etwas, das
  lokal grün war.
- **CI** läuft auf Pull Requests (Linux) mit denselben Schritten wie `verify --quick`; teure
  Builds (macOS, Windows) nur auf Tag oder von Hand. Release-Builds entstehen lokal.
- **Stempel statt doppelter Prüfung:** Actions-Minuten privater Repos sind knapp (3.000 im
  Monat für alle). Ein voller `verify` auf sauberem Arbeitsbaum merkt sich den Commit,
  `tool/release.sh push` setzt danach den Status `werkbank/verify` auf GitHub. Die PR-CI
  beginnt mit einem Job `gate`, der diesen Status für den Kopf des PRs abfragt; ist er da,
  überspringen die teuren Jobs (`needs: gate`, `if: ${{ !cancelled() && needs.gate.outputs.verified != 'true' }}`).
  Ohne Stempel (gewöhnliches `git push`, `push --no-verify`) läuft alles – ab und zu
  bewusst so pushen, damit auffällt, was nur auf dem CI-Runner scheitert.
  Prüft die PR-CI eines Projekts nur `verify --quick`, stempelt mit `WB_CI_VERIFY=quick`
  auch der schnelle Lauf.
  Tags gehen genauso: `werkbank push-tag <tag>` (und `werkbank release`) pushen den Tag und
  setzen den Status für den getaggten Commit, wenn `verify` genau ihn geprüft hat; das Gate
  fragt dann `github.sha` ab. Weitere lokale Prüfungen eines Projekts (etwa ein
  Container-Smoke-Test) merken sich ihren Commit mit `wb_stamp <name>`; `push` und `push-tag`
  setzen dafür `werkbank/<name>`, und der passende CI-Job fragt diesen Status ab.
  `workflow_dispatch` prüft immer voll. Das Gate zählt nur Statusmeldungen des
  Repo-Besitzers (ein persönliches Repo); kann es GitHub nicht fragen, prüft die CI voll
  (`!cancelled()`, Fehler der Abfrage gelten als „kein Stempel“). Vorlage für den Job:

  ```yaml
  permissions:
    contents: read
    statuses: read
  jobs:
    gate:
      runs-on: ubuntu-latest
      timeout-minutes: 3
      outputs:
        verified: ${{ steps.stamp.outputs.verified }}
      steps:
        - id: stamp
          env:
            GH_TOKEN: ${{ github.token }}
            SHA: ${{ github.event.pull_request.head.sha || github.sha }}
          run: |
            verified=false
            if [ "$GITHUB_EVENT_NAME" = pull_request ] || [[ "$GITHUB_REF" == refs/tags/* ]]; then
              for _ in 1 2 3; do
                state=$(gh api "repos/$GITHUB_REPOSITORY/commits/$SHA/statuses" \
                  --jq '[.[] | select(.context == "werkbank/verify" and .creator.login == "'"$GITHUB_REPOSITORY_OWNER"'")][0].state // ""' \
                  2>/dev/null || true)
                if [ "$state" = success ]; then verified=true; break; fi
                sleep 10
              done
            fi
            echo "verified=$verified" >> "$GITHUB_OUTPUT"
  ```
- **Review in zwei Stufen:** Ein bezahltes Review (Copilot, rund 26 AI Credits) bei jedem PR
  hat im November 2026 das Kontingent nach zwei Wochen aufgebraucht. Deshalb:
  - Je PR grob und lokal: Vor `tool/release.sh push` prüft die Claude-Sitzung den Diff mit
    `/code-review low` (nur wenige, sichere Befunde, also die groben Schnitzer). Kein
    Copilot-Review per Ruleset.
  - Vor dem Release einmal ausführlich: `/code-review high` über `werkbank review-range`
    (alles seit dem letzten Tag), Befunde beheben, dann `werkbank reviewed`. Der Vermerk gilt
    für genau diesen Commit. `push-tag` (und damit `release`) verweigert einen Tag ohne ihn,
    außer seit dem Review änderten sich nur Release-Dateien (Version, Changelogs,
    `config.yaml`, `store/`; Regex `WB_REVIEW_RELEASE_FILES`). Für einen Hotfix:
    `WB_NO_REVIEW=1`.
- **Ausgaben:** Erzeugtes nach `build/`, Release-Dateien nach `build/release/`, Symbole von
  `--split-debug-info` nach `~/keys/symbols/<app>/<version>/<plattform>/`.

### Release

Ein Release läuft in jedem Projekt gleich, nur die Plattformen unterscheiden sich:

```bash
tool/release.sh release --dry-run     # Plan und Prüfung, ändert nichts
tool/release.sh release [--upload]    # dann wirklich
```

| Phase | Was |
|---|---|
| Vorprüfung | sauberer `main` gleich `origin/main`, Release-Review vermerkt (`werkbank reviewed`), Abschnitt `## <version>` im `CHANGELOG.md`, Release-Texte vollständig (bei iOS/Android), dann `verify` (oder Hook `verify_release`) |
| Bauen | je Produkt und Plattform: `android` und `ios` aus der werkbank, andere über `build_<plattform>`; ein Hook `build_<plattform>` ersetzt auch den werkbank-Weg für `android`/`ios` (z. B. Watch-App im IPA, Phone- und Wear-Bundle); ein Produkt mit Hook `release_<produkt>` baut ganz selbst (z. B. per CI) |
| Hochladen | mit `--upload`: Apple über den API-Schlüssel oder das Xcode-Konto, Play über das Dienstkonto |
| Tag | `<präfix><version>` je Produkt, erst nach Bauen und Hochladen, gepusht |
| GitHub-Release | mit `WB_GH_RELEASE_REPO`: Changelog-Abschnitt als Text, Dateien aus `build/release/` |
| Seiten | `WB_RELEASE_SITES` live (siehe Landingpages) |
| Bericht | `build/release/report-<version>.md`: was passiert ist, was noch von Hand bleibt (Hook `release_manual`) |

Produkte (`WB_PRODUCTS`, Standard `app`) haben je eine Versionsdatei (`WB_VERSION_FILE_<p>`,
Standard `pubspec.yaml`), ein Tag-Präfix (`WB_TAG_PREFIX_<p>`, für die App `WB_APP_TAG_PREFIX`,
sonst `<p>-v`) und Plattformen (`WB_PLATFORMS_<p>`, für die App die vorhandenen Ordner `ios`,
`android`, `macos`). Ein Produkt, dessen Tag es schon gibt, gilt als veröffentlicht und wird
übersprungen. Der Changelog ist die eine Quelle für GitHub-Release, Seite und Store-Texte.

**Swift-Pakete (`Package.resolved`):** Ein Store-Build für iOS oder macOS (`flutter build
ipa|macos`, `xcodebuild archive`) löst die Swift-Pakete neu auf und kann
`ios/**/Package.resolved` und `macos/**/Package.resolved` umschreiben. Dann ist der Checkout
nicht mehr sauber und der nächste Release-Schritt bricht mit „uncommitted changes“ ab.
`werkbank ios` und jeder werkbank-Build in `release` prüfen das gleich danach
(`wb_resolved_guard`) und brechen vor Hochladen und Tag ab. Eigene Apple-Builds eines Projekts
(z. B. `cmd_macos`) und Hooks, die selbst hochladen (`build_<plattform>`, `release_<produkt>`),
rufen `wb_resolved_guard` zwischen Build und Upload auf; die werkbank prüft nach dem Hook nur
noch einmal und kann dann zwar den Tag, aber keinen schon erfolgten Upload mehr verhindern. Dann: die Dateien per PR committen („Swift-Pakete wie beim Store-Build
aufgelöst“) und den Build vom sauberen `main` wiederholen – der Build hat genau diese
Versionen benutzt, sie gehören ins Repo. Die Vorprüfung nennt geänderte `Package.resolved`
eigens; `werkbank resolved` prüft von Hand.

### Changelog

Jedes Projekt führt **`CHANGELOG.md`** (englisch) und **`CHANGELOG.de.md`** (deutsch), Punkt
für Punkt gleich (Sprachen: `WB_CHANGELOG_LANGS`, Standard `en de`). Aus ihm entstehen der
Text des GitHub-Release, die Änderungsseite der Landingpage (per Hugo-Mount, wie bei
Panzergefecht) und die Entwürfe der Store-Texte.

```markdown
# Changelog

Ein, zwei Sätze, was hier steht.

## Unreleased                         ← sammelt während der Arbeit (de: „Unveröffentlicht“)

## 1.9.6 – 2026-11-04                 ← Version ohne Build, ISO-Datum; Build optional: 1.9.6 (29)

### New                               ← de: Neu / Verbessert / Behoben, nur was vorkommt
- Ein Satz je Änderung, aus Sicht der Nutzer
### Improved
### Fixed
```

**Aktualisieren:** Wer etwas für Nutzer Sichtbares mergt, ergänzt es im selben PR unter
`## Unreleased` in beiden Sprachen. Vor dem Release macht `werkbank changelog --draft` daraus
`## <version> – <datum>` (ohne gesammelte Punkte: Entwurf aus den PR-Titeln, mit `ENTWURF`
markiert); das kommt per PR auf `main`. `release` verweigert sich ohne fertigen Abschnitt.

**Formulieren:** Was ändert sich für Nutzer, nicht wie es gebaut ist; keine PR-Nummern,
Klassen oder Dateinamen. Deutsch mit „du“, Englisch im selben Ton. Ein Punkt, ein Satz (zwei,
wenn es nicht anders geht). Erst das Wichtigste. Bibliotheken (Horizont, werkbank) dürfen
technisch schreiben und haben zusätzlich `### Upgrade` mit dem, was beim Wechsel zu tun ist.

### Release-Texte

Zu jedem Store-Build gehören Texte, die zum Upload fertig daliegen:

```
store/ios/testflight/whats_new_<de-DE|en-US>.txt   „Was testen“ für TestFlight, ≤ 4000 Zeichen, Aufbau unten
store/android/play-notes.txt                      ein Block je Sprache: <de-DE>…</de-DE>, je ≤ 500 Zeichen
```

Die Dateien tragen keine Build-Nummer und enthalten immer den Text des nächsten Builds; ältere
mit Nummer bleiben als Archiv liegen. Unverändert seit dem letzten App-Tag heißt: Der Text ist
alt, `notes` warnt, `notes --draft` beginnt einen neuen.

`werkbank notes --draft` legt fehlende als Entwurf aus dem Changelog-Abschnitt der Version an
(ohne ihn aus den seit dem letzten App-Tag gemergten PRs), mit der Zeile `ENTWURF`. Solange sie drinsteht,
gilt der Text als fehlend: Die PR-Titel sind englisch und technisch, die Texte schreibt
Claude oder du in Nutzersprache. `werkbank notes` prüft und legt den Play-Block in die
Zwischenablage; `upload-play` nimmt ihn mit.

**TestFlight-Texte sind überall gleich gebaut** und sprechen die Tester mit „ihr“ an, auch wenn App und Store duzen.
Hat die App Käufe, steht unter „Gut zu wissen“, dass in TestFlight nichts abgebucht wird.
Leere Teile entfallen; Englisch hat denselben Aufbau, wenn die App Englisch kann.

```
description_<lang>.txt                      whats_new_<lang>.txt
<Ein, zwei Sätze: was die App ist.>         Neu in diesem Build:
                                            • …
Zum Testen:
• …                                         Bitte ausprobieren:
                                            • …
Gut zu wissen: <Voraussetzung, Käufe>
                                            Gut zu wissen: <Käufe, Daten, Voraussetzung>
Feedback gerne per Screenshot direkt
aus TestFlight oder an <Adresse>.           Feedback gerne per Screenshot direkt aus
                                            TestFlight oder an <Adresse>.

                                            Viel Spaß beim Testen – Daniel
```

Die Beschreibung ist nicht der Store-Text, sondern höchstens rund 1000 Zeichen. Die Adresse
ist die des Produkts und dieselbe wie in `feedback_email.txt`, nie eine private.

**Inhalt der Store-Texte:** Nur was sich in der App selbst ändert, in Nutzersprache. Nicht
hinein gehören Add-on, Server, Box, Website, CI, Tests, Werkzeuge und Release-Skript; die
stehen im Changelog des jeweiligen Produkts. Neues aus einem Begleitprodukt nur, wenn die App
es selbst zeigt oder nutzt, dann aus Sicht der App. Keine Issue- oder PR-Nummern.

**Wann:** Claude schreibt beide Dateien fertig (ohne `ENTWURF`, Länge per `wc -m` geprüft) im
selben PR wie die Änderung, spätestens vor dem App-Build, und gibt den Play-Block in der
Abschlussnachricht zum Einfügen aus. Der Entwurf von `notes --draft` ist nur Rohstoff, nie das
Ergebnis für den Nutzer; ein eigener Kürzungsschritt fällt damit weg.

### Hochladen

- **Apple:** `werkbank upload-apple <archiv>` macht, was „Distribute App“ im Organizer tut.
  Ist der API-Schlüssel eingerichtet (`ASC_KEY_ID`, `ASC_ISSUER_ID`, Schlüsseldatei wie bei
  `asc`), meldet sich `xcodebuild` damit an, sonst mit dem in Xcode angemeldeten Konto. Der
  Schlüssel geht vor: Im Dezember 2026 lehnte `xcodebuild` das Xcode-Konto mit „App Store
  Connect access … is required“ ab, obwohl es im Organizer funktionierte. Ein zweiter Versuch
  folgt von selbst, falls die Verbindung abbricht.
- **Google Play:** `werkbank upload-play` lädt mit einem Dienstkonto hoch (Play Console →
  Nutzer und Berechtigungen → Dienstkonto einladen, Rechte „Releases verwalten“), Schlüssel
  unter `WB_PLAY_KEY`. Spur `WB_PLAY_TRACK` (Standard `internal`), solange die App nicht
  veröffentlicht ist `WB_PLAY_STATUS=draft`. Nur Python und openssl, kein fastlane.

#### Ohne Apple-Konto in Xcode

`ios` und `upload-apple` signieren zuerst wie immer automatisch. Nur wenn das an der Signatur
scheitert (kein Konto: „No Accounts“, API-Schlüssel ohne Recht zum Signieren in der Cloud:
„Cloud signing permission error“), geht es von selbst anders weiter. Andere Fehler, etwa beim
Übersetzen, brechen wie bisher ab.

1. **Archiv** (nur `ios`): Hat `flutter build ipa` noch ein Archiv geschafft, wird es benutzt.
   Sonst schreibt `flutter build ios --config-only` die Einstellungen (samt `ios_args`), und
   `xcodebuild archive -allowProvisioningUpdates` baut mit dem API-Schlüssel. Dabei kann Xcode wie
   beim normalen Bauen **Entwicklungs**profile und -zertifikate anlegen oder erneuern.
2. **Export** mit Signatur von Hand: das Zertifikat „Apple Distribution“ des Teams aus dem
   Schlüsselbund und je Bundle-ID (App, Widgets, Watch-App) ein App-Store-Profil auf diesem Mac,
   das dieses Zertifikat enthält und nicht abgelaufen ist. Dieser Schritt spricht nicht mit Apple.
3. **Hochladen** mit `altool` und dem API-Schlüssel, danach TestFlight wie sonst.

Fehlt ein Zertifikat oder Profil, bricht der Befehl vor dem Hochladen ab und nennt je Bundle-ID,
was fehlt oder nicht passt (keins installiert, abgelaufen, gehört zu einem anderen Zertifikat).
Die werkbank legt keine Verteilzertifikate oder App-Store-Profile an und widerruft nichts. Das
Profil legt man selbst an (developer.apple.com → Profiles → App Store Connect, mit diesem
Zertifikat) und lädt es nach `~/Library/Developer/Xcode/UserData/Provisioning Profiles/`; oder
man meldet das Konto in Xcode an (Settings → Accounts). Nach einem neuen Verteilzertifikat braucht
jede App ein neues Profil.

Wer eigene Export-Optionen übergibt (`--export-method`, `--export-options-plist`), bekommt keinen
Ersatzweg. Mac-Archive brauchen zusätzlich das Zertifikat „Mac Installer Distribution“ („3rd Party
Mac Developer Installer“).

### App Store Connect

`werkbank asc` gleicht App Store Connect mit `store/ios/` ab, über den API-Schlüssel und ohne
fastlane (nur Python und openssl). Es schreibt nur Felder, zu denen eine Datei da ist, und sagt
je Feld, was sich geändert hat; `WB_DRY_RUN=1` zeigt es nur. Bundle-ID in `WB_ASC_BUNDLE`.

```
store/ios/metadata/<lang>/name.txt, subtitle.txt, privacy_url.txt          App-Infos
store/ios/metadata/<lang>/description.txt, keywords.txt, promotional_text.txt,
                         support_url.txt, marketing_url.txt                 Version in Vorbereitung
store/ios/metadata/review_information/first_name.txt, last_name.txt,
                         email_address.txt, phone_number.txt, notes.txt      Kontakt für das Review
store/ios/testflight/description_<lang>.txt, feedback_email.txt             TestFlight-Beschreibung
store/ios/testflight/whats_new_<lang>.txt                           „Was testen“ je Build
```

**TestFlight ohne Handarbeit:** Mit `WB_TF_GROUPS='Internals Beta'` in `tool/werkbank.conf`
geht jeder Upload (`ios --upload`, `release --upload`) gleich weiter: warten, bis Apple den Build
verarbeitet hat (höchstens `WB_TF_WAIT` Minuten, Standard 30), „Was testen“ eintragen, den Build
allen genannten Gruppen geben und für externe Gruppen einmal zur Beta-Prüfung einreichen. Fehlt
eine Gruppe, legt `asc` sie intern an; externe Gruppen legt man in App Store Connect an.

Versionstexte schreibt es nur, solange in App Store Connect eine Version in Vorbereitung ist;
die Version legt man dort selbst an. Screenshots lädt es noch nicht hoch.

`werkbank asc --pull` geht den umgekehrten Weg: Es legt Texte und Screenshots der Version in
Vorbereitung unter `store/` ab, wo noch keine Datei liegt, und nennt, was abweicht. So steht im
Repo, was im Store steht, auch wenn es dort von Hand eingetragen wurde. Kontaktdaten holt es nie.

Kontaktdaten des
Reviews sind persönlich: In einem öffentlichen Repo gehören sie nicht nach `store/`, dann bleibt
`review_information/` weg und man pflegt sie in App Store Connect.

### Gerätetest

`werkbank devicetest` startet die Integrationstests mit `flutter drive --keep-app-running`
(ohne den Schalter deinstalliert Flutter die App am Ende – samt ihrer Daten) auf allen
angeschlossenen Geräten
(iPhone, iPad, Android, Mac; WLAN-Geräte zählen mit), eins nach dem anderen, und schreibt
`build/devicetest/<zeit>/report.md` mit Ergebnis, Dauer und Log je Lauf. Was ein Gerät
vorher und nachher braucht (App-Daten sichern, App beenden), stehen als Hooks
`devicetest_before`/`devicetest_after` in `werkbank.conf`. Scheitert `devicetest_before`
(etwa weil das gesperrte iPhone keine Sicherung zulässt), läuft auf dem Gerät kein Test.
Ohne Hook beendet ein Mac-Lauf die gestartete App.

### App-Flow

`werkbank app-flow` nimmt jeden Bildschirm der App im iOS-Simulator auf und baut daraus
`build/app_flow/index.html`: die Bilder als Baum, rechts von jedem Bild, was sich von dort
öffnet. Den Ablauf schreibt jedes Projekt selbst in `integration_test/app_flow.dart` (ohne
`_test`, damit `devicetest` ihn nicht auf echten Geräten startet) mit den Hilfen aus
`tool/werkbank/lib/app_flow.dart` (`shot`, `tapText`, `tapLabel`, `back` …). Der Befehl läuft
nur auf Simulatoren, weil ein Ablauf die App-Daten löschen darf. Weitere Argumente nach `--`
gehen an `flutter drive`, etwa `--dart-define` für einen eigenen Spielstand.

## Landingpages

Jede App hat ihre Landingpage in `site/` (Hugo, Horizont als Hugo-Modul, Hugo 0.154.5 wie
in allen Workflows). Bauen, Vorschau und Ausliefern sind überall gleich, nur das Ziel
unterscheidet sich. Die Seiten stehen in `WB_SITES` als `<name>=<ordner>|<baseURL>|<ziel>`:

```bash
tool/release.sh site <name|all>          # Vorschau: baut nach build/site/<ordner>/, ändert nichts
tool/release.sh site <name|all> --live   # ausliefern
```

| Ziel | Ausliefern |
|---|---|
| `blog:<unterordner>` | in den Blog (`regetskcob.github.io/static/<unterordner>/`), Push |
| `ghpages:<owner/repo>[:<domain>]` | gh-pages-Branch des Repos, mit `CNAME` und `.nojekyll`; Ordner in `WB_SITE_KEEP_<name>` bleiben stehen, wenn der Bau sie nicht hat |
| `workflow:<datei>` | startet den Deploy-Workflow des Repos (`gh workflow run`) |
| `hook` | eigene Funktion `site_deploy_<name>` (z. B. FTPS über einen Branch) |

Live geht eine Seite nur über diesen Befehl oder den Release (`WB_RELEASE_SITES`), nicht
bei jedem Push auf `main`. Nacharbeiten nach dem Bau (Weiterleitungen, Extras) stehen in
`site_post_<name>`.

Ziele der Projekte: Busclear `hook` (FTPS nach busclear.de);
Jagdaufseher `blog:jagdaufseher`; Panzergefecht `workflow:pages.yaml`; Kalkar kompakt `hook`
(FTPS über das Repo `landing-page`). `werkbank verify` baut alle `WB_SITE_DIRS` zur Prüfung.

## In-App-Käufe

Ein Schalter für alle Apps, damit kein Build aus Versehen verschenkt oder verkauft:
`--dart-define=PURCHASES=…`, gelesen als Zeichenkette mit drei Zuständen.

| Wert | Bedeutung |
|---|---|
| `true` | verkauft im App Store und bei Google Play. Jeder Store-Build setzt ihn (`tool/release.sh`, Standard `${PURCHASES:-true}`) |
| `false` | verkauft nichts und schaltet alles frei, was sonst zu kaufen ist (`PURCHASES=false tool/release.sh …`) |
| nicht gesetzt | `flutter run`, Tests, Web, Forks: die App entscheidet, darf aber nichts Bezahltes verschenken |

- Testen: TestFlight-Tester und Lizenztester in der Play Console kaufen in der Sandbox,
  kostenlos. Ein Test-Build ist also der Build, der in den Store geht; eigene Beta-Builds,
  die Testern alles schenken, gibt es nicht.
- Verschenken an Einzelne: Angebotscodes in App Store Connect, Promo-Codes in der Play Console.
- Weitergeben: `wb_android` und `wb_ios` über die Hooks `android_args`/`ios_args`
  (`purchases_define` in `werkbank.conf`), eigene Builds (macOS, tvOS, Watch) über denselben
  Hook; ein anderer Wert als `true` oder `false` bricht den Build ab.
- Was ein Kauf freischaltet und wie die App ihn merkt, steht in `docs/purchases.md` des Projekts.

## Schlüssel und Geheimnisse

Nie im Repo. Gleiche Namen in allen Projekten:

| Was | Wo |
|---|---|
| Android-Upload-Schlüssel | `~/keys/<name>-upload.jks`, verwiesen aus `android/key.properties` (ignoriert) |
| App Store Connect | `ASC_KEY_ID`, `ASC_ISSUER_ID`, Datei `ASC_KEY_PATH` (Standard `~/.appstoreconnect/private_keys/AuthKey_<id>.p8`) |
| Google Play (Upload) | Dienstkonto-JSON unter `WB_PLAY_KEY` (Standard `~/keys/<app>-play.json`) |
| Build-Werte der App (Supabase, RevenueCat, …) | `~/.config/<app>/<name>.env`, im Projekt mit `wb_env_file` geladen |

## werkbank.conf

`tool/werkbank.conf` ist eine Bash-Datei, die `werkbank` vor jedem Befehl lädt. Alles ist
optional; Vorlage: `werkbank.conf.example` im werkbank-Repo.

| Name | Standard | Wofür |
|---|---|---|
| `WB_APP` | `name` aus `pubspec.yaml` oder `project.yml` | Dateinamen der Release-Dateien, Symbolordner |
| `WB_TOP_EXTRA` | – | weitere Wurzeleinträge (Regex-Alternativen) |
| `WB_MEDIA_EXTRA` | – | weitere Medienordner (Regex, mit `/` am Ende) |
| `WB_FORMAT_PATHS` | vorhandene von `lib test integration_test test_driver` | Pfade für `dart format` |
| `WB_ANALYZE_ARGS`, `WB_TEST_ARGS` | – | zusätzliche Argumente |
| `WB_SYMBOLS_DIR` | `~/keys/symbols/<app>` | Ziel für Debug-Symbole |
| `WB_SITE_DIRS` | `site`, wenn `site/hugo.toml` da ist | Hugo-Seiten, die `verify` baut |
| `android_args`, `ios_args` | – | Funktionen, die Build-Argumente ausgeben |
| `verify_quick_extra` | – | Funktion mit weiteren Prüfungen, die auch die CI macht (läuft auch bei `--quick`) |
| `WB_APP_TAG_PREFIX` | `v` | Tag-Präfix der App-Releases (Entwürfe der Release-Texte) |
| `WB_STORE_LANGS` | `de-DE en-US` | Sprachen der Release-Texte |
| `WB_PLAY_PACKAGE`, `WB_PLAY_KEY`, `WB_PLAY_TRACK`, `WB_PLAY_STATUS` | –, `~/keys/<app>-play.json`, `internal`, `completed` | Upload zu Google Play |
| `WB_PRODUCTS`, `WB_VERSION_FILE_<p>`, `WB_TAG_PREFIX_<p>`, `WB_PLATFORMS_<p>` | `app`, `pubspec.yaml`, `<p>-v`, Plattformordner | Produkte des Release |
| `WB_CHANGELOG`, `WB_CHANGELOG_LANGS`, `WB_GH_RELEASE_REPO` | `CHANGELOG.md`, `en de`, – | Changelog (weitere Sprachen als `CHANGELOG.<lang>.md`) und Repo der GitHub-Releases |
| `WB_SITES`, `WB_RELEASE_SITES` | – | Seiten und welche der Release live stellt |
| `WB_CI_VERIFY` | `full` | was die PR-CI prüft (`quick`: dann stempelt auch `verify --quick`) |
| `release_<p>`, `build_<plattform>`, `verify_release`, `release_manual`, `site_post_<name>`, `site_deploy_<name>` | – | Hooks des Release und der Seiten |
| `WB_DEVICETEST_TARGETS` | alle `integration_test/*_test.dart` | Tests für `devicetest` |
| `devicetest_before`, `devicetest_after` | – | Funktionen je Gerät (`$1` Geräte-ID, `$2` Plattform) |
| `verify_extra` | – | Funktion mit langsamen Prüfungen (Web-Build, Server, Hugo; nicht bei `--quick`) |

## werkbank aktualisieren

Die werkbank liegt als Kopie in `tool/werkbank/`, damit Projekt und CI ohne Zugang zum
privaten werkbank-Repo laufen. Änderungen entstehen im werkbank-Repo, dann je Projekt:

```bash
~/dev/open-source/werkbank/install.sh ~/dev/<bereich>/<projekt>
```

und ein PR im Projekt. `tool/werkbank/VERSION` zeigt, welcher Stand drin ist.
