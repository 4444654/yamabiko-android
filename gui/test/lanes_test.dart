// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:yamabiko_gui/main.dart';
import 'package:yamabiko_gui/namespage.dart';
import 'package:yamabiko_gui/rail.dart';
import 'package:yamabiko_gui/theme.dart';

import 'board_test.dart' show bigWindow;
import 'names_test.dart' as names show Fake;

const String previewDir = String.fromEnvironment('PREVIEW');

const lanes = [
  Lane(name: 'media', exit: 'osaka', on: 'osaka', loss: 0.031),
  Lane(name: 'work', exit: 'kobe', closed: true, refused: 4),
  Lane(name: 'games', exit: 'sendai', on: 'tokyo'),
];

void main() {
  test('a status lists the lanes, and a lane is set through the core',
      () async {
    final s = Status.fromJson({
      'active': 'tokyo',
      'exits': ['tokyo', 'osaka'],
      'lanes': [
        {'name': 'media', 'exit': 'osaka', 'on': 'osaka', 'loss': 0.031},
        {'name': 'work', 'exit': 'kobe', 'closed': true, 'refused': 4},
      ],
    });
    expect(s.lanes.map((l) => l.name), ['media', 'work']);
    expect(s.lanes[0].service, Service.normal);
    expect(s.lanes[1].closed, isTrue);
    expect(s.lanes[1].service, Service.suspended);
    expect(
        Status.fromJson({
          'active': 'a',
          'exits': ['a']
        }).lanes,
        isEmpty);

    http.Request? asked;
    final api = Api('http://127.0.0.1:9301', client: MockClient((r) async {
      asked = r;
      return http.Response(
          jsonEncode({
            'active': 'tokyo',
            'exits': ['tokyo', 'osaka'],
            'lanes': [
              {'name': 'work', 'exit': 'osaka', 'on': 'osaka'}
            ],
          }),
          200);
    }));
    addTearDown(api.close);
    final after = await api.switchLane('work', 'osaka');
    expect(asked!.method, 'POST');
    expect(asked!.url.path, '/switch');
    expect(asked!.url.queryParameters, {'exit': 'osaka', 'lane': 'work'});
    expect(after.lanes.single.on, 'osaka');

    final deaf = Api('http://127.0.0.1:9301',
        client: MockClient((r) async => http.Response(
            'could not reach kobe (no session in 20s); still on osaka', 502)));
    addTearDown(deaf.close);
    await expectLater(deaf.switchLane('work', 'kobe'),
        throwsA(predicate((e) => '$e'.startsWith('could not reach'))));
  });

  testWidgets('the board shows each lane, and sets one to the node chosen',
      (tester) async {
    bigWindow(tester, const Size(900, 500));
    final set = <(String, String)>[];
    Widget board({String? busy}) => MaterialApp(
        theme: buildTheme(const Look(0, false)),
        home: Scaffold(
            body: Center(
                child: SizedBox(
                    width: 760,
                    child: RepaintBoundary(
                        key: const Key('lanes'),
                        child: LaneBoard(lanes,
                            exits: const ['tokyo', 'osaka', 'kobe'],
                            busy: busy,
                            onSet: (l, e) => set.add((l, e))))))));
    await tester.pumpWidget(board());
    expect(find.text('media'), findsOneWidget);
    expect(find.text('In service'), findsOneWidget);
    expect(find.text('3.1 % lost'), findsOneWidget);
    expect(find.text('Closed: kobe has not answered'), findsOneWidget);
    expect(find.text('At tokyo until sendai answers'), findsOneWidget);
    // A node the configuration no longer lists is still shown as what the lane is set to.
    expect(find.text('sendai'), findsOneWidget);
    if (previewDir.isNotEmpty) {
      await tester.runAsync(() async {
        final b = tester.firstRenderObject<RenderRepaintBoundary>(
            find.byKey(const Key('lanes')));
        final img = await b.toImage();
        final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
        File('$previewDir/lanes.png')
          ..parent.createSync(recursive: true)
          ..writeAsBytesSync(bytes!.buffer.asUint8List());
      });
    }

    await tester.tap(find.byKey(const ValueKey('lane:media')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('kobe').last);
    await tester.pumpAndSettle();
    expect(set, [('media', 'kobe')]);
    // The node it is set to already: nothing is asked.
    await tester.tap(find.byKey(const ValueKey('lane:media')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('osaka').last);
    await tester.pumpAndSettle();
    expect(set.length, 1);
    // While a lane is being set its choice gives way to a mark of work in hand, and the others wait.
    await tester.pumpWidget(board(busy: 'media'));
    await tester.pump();
    expect(find.byKey(const ValueKey('lane:media')), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(
        tester
            .widget<DropdownButton<String>>(
                find.byKey(const ValueKey('lane:work')))
            .onChanged,
        isNull);
  });

  testWidgets(
      'a rule may name a lane, and the page says which lane a name took',
      (tester) async {
    bigWindow(tester, const Size(1180, 1400));
    final f = names.Fake();
    f.fields = {
      'route_rules': ['suffix,example.org,media', 'suffix,example.com,direct'],
      'lanes': {'media': 'osaka', 'work': 'kobe'},
      'names_auto': true,
    };
    f.rep = NamesReport.fromJson({
      'enabled': true,
      'stats': <String, dynamic>{},
      'recent': [
        {
          'at': '2026-12-16T06:00:00Z',
          'name': 'www.example.org',
          'verdict': 'proxy',
          'lane': 'media',
          'by': 'suffix,example.org,media',
          'addrs': ['203.0.113.4'],
          'count': 2
        },
      ],
    });
    await tester.pumpWidget(f.page());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(tester.takeException(), isNull);
    expect(find.text('Tunnel · media'), findsOneWidget);
    // The rule shows its lane, and the choice offers the lanes beside the verdicts.
    final choice = find.byWidgetPredicate(
        (w) => w is DropdownButton<String> && w.value == 'media');
    expect(choice, findsOneWidget);
    expect(
        tester
            .widget<DropdownButton<String>>(choice)
            .items!
            .map((i) => i.value),
        ['direct', 'proxy', 'block', 'media', 'work']);
    // Edited and saved, the rule still names its lane.
    await tester.enterText(
        find.byKey(const ValueKey('rule-value-1')), 'example.net');
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('save-rules')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(f.saved.single['route_rules'],
        ['suffix,example.org,media', 'suffix,example.net,direct']);
    expect(f.saved.single['lanes'], {'media': 'osaka', 'work': 'kobe'});
  });

  testWidgets('the form reads the lanes and writes them back', (tester) async {
    bigWindow(tester, const Size(1600, 2400));
    Map<String, dynamic>? posted;
    final api = Api('http://127.0.0.1:9301', client: MockClient((r) async {
      if (r.url.path == '/config/fields' && r.method == 'POST') {
        posted = jsonDecode(r.body) as Map<String, dynamic>;
        return http.Response('saved', 200);
      }
      return http.Response(
          jsonEncode({
            'active': 'tokyo',
            'lanes': {'media': 'osaka'},
            'tun_mtu': 1380,
            'mtu': 1452,
            'fec_gen': 16,
            'fec_min': 1,
            'paths': 1,
          }),
          200);
    }));
    addTearDown(api.close);
    await tester
        .pumpWidget(MaterialApp(home: Scaffold(body: SettingsView(api: api))));
    await tester.pumpAndSettle();
    final box = find.byWidgetPredicate((w) =>
        w is TextField &&
        (w.decoration?.labelText ?? '').startsWith('Lanes, one'));
    expect(box, findsOneWidget);
    expect(tester.widget<TextField>(box).controller!.text, 'media = osaka');
    await tester.enterText(box, 'media = osaka\nwork=kobe');
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();
    expect(posted?['lanes'], {'media': 'osaka', 'work': 'kobe'});
    // A line that is no lane is said, and nothing is sent.
    posted = null;
    await tester.enterText(box, 'media');
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();
    expect(posted, isNull);
    expect(find.textContaining('is not a lane'), findsOneWidget);
    // With none left the key goes, so the config has no [lanes].
    await tester.enterText(box, '');
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();
    expect(posted, isNotNull);
    expect(posted!.containsKey('lanes'), isFalse);
  });
}
