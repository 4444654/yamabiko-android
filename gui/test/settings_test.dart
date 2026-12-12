// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:yamabiko_gui/main.dart';

void main() {
  testWidgets('raw config cannot be saved before loading succeeds',
      (tester) async {
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final raw = Completer<http.Response>();
    final api = Api('http://127.0.0.1:9301', client: MockClient((r) async {
      if (r.url.path == '/config') return raw.future;
      return http.Response(jsonEncode(<String, dynamic>{}), 200);
    }));
    addTearDown(api.close);
    await tester
        .pumpWidget(MaterialApp(home: Scaffold(body: SettingsView(api: api))));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Raw TOML'));
    await tester.pump();
    FilledButton save() =>
        tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Save'));
    expect(save().onPressed, isNull);
    raw.complete(http.Response('unavailable', 503));
    await tester.pumpAndSettle();
    expect(save().onPressed, isNull);
    expect(find.textContaining('load failed'), findsOneWidget);
  });

  testWidgets('returning from raw config refreshes the form', (tester) async {
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    var fieldReads = 0;
    final api = Api('http://127.0.0.1:9301', client: MockClient((r) async {
      if (r.url.path == '/config/fields') {
        fieldReads++;
        return http.Response(
            jsonEncode({'active': fieldReads == 1 ? 'old' : 'updated'}), 200);
      }
      return http.Response('active = "updated"', 200);
    }));
    addTearDown(api.close);
    await tester
        .pumpWidget(MaterialApp(home: Scaffold(body: SettingsView(api: api))));
    await tester.pumpAndSettle();
    expect(find.text('old'), findsOneWidget);
    await tester.tap(find.text('Raw TOML'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Form'));
    await tester.pumpAndSettle();
    expect(fieldReads, 2);
    expect(find.text('updated'), findsOneWidget);
    expect(find.text('old'), findsNothing);
  });
}
