// dart format width=120
// Treiber für `werkbank app-flow`: schreibt die Bilder nach build/app_flow/shots/ und die
// Liste der Bildschirme nach build/app_flow/flow.json.
import 'dart:convert';
import 'dart:io';

import 'package:integration_test/integration_test_driver_extended.dart';

Future<void> main() => integrationDriver(
  onScreenshot: (name, bytes, [args]) async {
    final f = File('build/app_flow/shots/$name.png');
    await f.parent.create(recursive: true);
    await f.writeAsBytes(bytes);
    return true;
  },
  responseDataCallback: (data) async {
    final f = File('build/app_flow/flow.json');
    await f.parent.create(recursive: true);
    await f.writeAsString(const JsonEncoder.withIndent('  ').convert(data?['app_flow'] ?? const []));
  },
);
