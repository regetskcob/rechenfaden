// dart format width=120
// App-Flow: nimmt die Bildschirme einer App der Reihe nach auf und merkt sich, welcher
// Bildschirm von welchem aus geöffnet wird. Aus den Bildern und dieser Liste baut
// `werkbank app-flow` eine Flow-Seite (build/app_flow/index.html).
//
// Im App-Repo: integration_test/app_flow.dart (bewusst ohne _test, damit `werkbank
// devicetest` den Ablauf nicht auf echten Geräten startet) mit
//
//   import '../tool/werkbank/lib/app_flow.dart';
//   void main() => appFlow((f) async {
//     await app.main();
//     await f.shot('menu', 'Hauptmenü');
//     if (await f.tapText('Einstellungen')) await f.shot('settings', 'Einstellungen', from: 'menu', kind: 'sheet');
//     await f.back();
//   });
//
// Gilt die Regel „die App nur über ihre Oberfläche bedienen“: Fehlt ein Knopf, meldet
// tap… false und der Ablauf geht weiter, statt abzubrechen.
//
// Flutter 3.50 meldet material.dart als veraltet. Der Ersatz material_ui ist nicht in jedem
// Projekt eine Abhängigkeit, deshalb bleibt der Import und der Hinweis ist hier aus.
// ignore_for_file: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

// Für die Abläufe: Finder ohne eigenen Import von flutter_test.
export 'package:flutter_test/flutter_test.dart' show Finder, find;

/// Art eines Bildschirms; bestimmt die Farbe auf der Flow-Seite.
const kFlowKinds = ['screen', 'sheet', 'dialog', 'mode'];

/// Startet den Ablauf [body] als Integrationstest.
void appFlow(Future<void> Function(AppFlow f) body, {String name = 'App-Flow'}) {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(name, (t) async {
    final f = AppFlow._(binding, t);
    // Ohne Semantik finden tapLabel und texts() Symbolknöpfe nicht.
    final semantics = t.ensureSemantics();
    try {
      await body(f);
      // App abbauen und laufende Bilder-Rückrufe (Ton, Animationen) auslaufen lassen; sonst
      // scheitert der Test am Ende und der Treiber verwirft die Liste der Bildschirme.
      await t.pumpWidget(const SizedBox());
      for (var i = 0; i < 50 && t.binding.transientCallbackCount > 0; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
    } finally {
      // Die Bilder liegen schon in reportData (takeScreenshot): ergänzen, nicht ersetzen.
      binding.reportData = {...?binding.reportData, 'app_flow': f._screens};
      semantics.dispose();
    }
  }, timeout: const Timeout(Duration(minutes: 30)));
}

class AppFlow {
  AppFlow._(this.binding, this.t);
  final IntegrationTestWidgetsFlutterBinding binding;
  final WidgetTester t;
  final List<Map<String, Object?>> _screens = [];

  /// Zuletzt aufgenommener Bildschirm; Standard für `from`.
  String? current;

  /// Lässt die App [ms] Millisekunden laufen. Kein pumpAndSettle: Spiele und Animationen
  /// kommen nie zur Ruhe.
  Future<void> wait([int ms = 1200]) async {
    for (var i = 0; i < ms ~/ 100; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
  }

  /// Nimmt den Bildschirm als [id] auf. [from] ist der Bildschirm, von dem aus er geöffnet
  /// wurde (Standard: der zuletzt aufgenommene), [via] der Knopf dorthin, [kind] eine von
  /// [kFlowKinds], [note] ein kurzer Hinweis (etwa „nur Endlosspiel“).
  Future<void> shot(String id, String title, {String? from, String? via, String kind = 'screen', String? note}) async {
    assert(kFlowKinds.contains(kind), 'kind: $kind');
    await wait(800);
    await binding.takeScreenshot(id);
    _screens.add({'id': id, 'title': title, 'from': from ?? current, 'via': via, 'kind': kind, 'note': note});
    current = id;
    // ignore: avoid_print
    print('APPFLOW $id: ${texts().take(30).join(' | ')}');
  }

  /// Sichtbare Texte, zum Finden der Knöpfe beim Schreiben eines Ablaufs.
  List<String> texts() => [
    for (final e in find.byType(Text).hitTestable().evaluate())
      if ((e.widget as Text).data case final String s when s.trim().isNotEmpty) s,
  ];

  /// Tippt das erste sichtbare Element von [finder] an; false, wenn es keins gibt.
  Future<bool> tap(Finder finder, {int ms = 1200, bool long = false}) async {
    final hit = finder.hitTestable();
    if (hit.evaluate().isEmpty) {
      // ignore: avoid_print
      print('APPFLOW nicht gefunden: $finder');
      return false;
    }
    long ? await t.longPress(hit.first) : await t.tap(hit.first, warnIfMissed: false);
    await wait(ms);
    return true;
  }

  Future<bool> tapText(String text, {int ms = 1200, bool long = false}) => tap(find.text(text), ms: ms, long: long);
  Future<bool> tapTextContaining(String text, {int ms = 1200}) => tap(find.textContaining(text), ms: ms);
  Future<bool> tapTooltip(String tooltip, {int ms = 1200, bool long = false}) =>
      tap(find.byTooltip(tooltip), ms: ms, long: long);
  Future<bool> tapIcon(IconData icon, {int ms = 1200}) => tap(find.byIcon(icon), ms: ms);

  /// Tippt das Element mit der Bedienhilfen-Beschriftung [label] an (Symbolknöpfe ohne Text).
  Future<bool> tapLabel(String label, {int ms = 1200, bool long = false}) =>
      tap(find.bySemanticsLabel(label), ms: ms, long: long);

  /// Tippt an eine Stelle des Bildschirms (logische Pixel).
  Future<void> tapAt(Offset p, {int ms = 1200}) async {
    await t.tapAt(p);
    await wait(ms);
  }

  /// Schließt das oberste Blatt, den obersten Dialog oder die oberste Seite.
  Future<void> back({int ms = 1000}) async {
    final navs = find.byType(Navigator);
    if (navs.evaluate().isNotEmpty) await t.state<NavigatorState>(navs.last).maybePop();
    await wait(ms);
  }
}
