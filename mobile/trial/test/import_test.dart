import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:yamabiko_trial/app_state.dart';
import 'package:yamabiko_trial/models.dart';
import 'package:yamabiko_trial/pages/import_page.dart';

Widget _hostApp() => MaterialApp(
  home: Scaffold(
    body: Builder(
      builder: (context) => TextButton(
        onPressed: () => Navigator.of(context).push(
          MaterialPageRoute<void>(builder: (_) => const ImportNodePage()),
        ),
        child: const Text('open'),
      ),
    ),
  ),
);

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    AppState.instance.nodes = [];
    AppState.instance.activeIndex = 0;
  });

  test('AppState.addNodes appends in batch and skips exact duplicates', () async {
    final nodes = NodeConfig.fromLinks(
      'tsubasa://k1@198.51.100.1:12364?look=quic&sni=www.example.com#JP\n'
      'tsubasa://k2@198.51.100.2:12364?look=quic&sni=www.example.com#DE\n'
      'tsubasa://k3@198.51.100.3:12364?look=quic&sni=www.example.com#US',
    );
    expect(await AppState.instance.addNodes(nodes, skipDuplicates: true), 3);
    expect(AppState.instance.nodes.map((n) => n.name).toList(), ['JP', 'DE', 'US']);
    expect(AppState.instance.activeIndex, 0);

    // Re-importing with one new node only adds the new one.
    final more = NodeConfig.fromLinks(
      'tsubasa://k1@198.51.100.1:12364?look=quic&sni=www.example.com#JP\n'
      'tsubasa://k4@198.51.100.4:12364?look=quic&sni=www.example.com#SG',
    );
    expect(await AppState.instance.addNodes(more, skipDuplicates: true), 1);
    expect(AppState.instance.nodes.map((n) => n.name).toList(), [
      'JP',
      'DE',
      'US',
      'SG',
    ]);
  });

  testWidgets('ImportNodePage previews and imports multiple links', (
    tester,
  ) async {
    await tester.pumpWidget(_hostApp());
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    const pasted =
        'tsubasa://k1@198.51.100.1:12364?look=quic&sni=www.example.com#JP\n'
        'tsubasa://k2@198.51.100.2:12364?look=quic&sni=www.example.com#DE\n'
        'tsubasa://k3@198.51.100.3:12364?look=quic&sni=www.example.com#US';

    await tester.enterText(find.byType(TextField).first, pasted);
    await tester.pump();

    expect(find.text('已识别 3 个节点'), findsOneWidget);
    expect(find.text('导入（3）'), findsOneWidget);
    expect(find.text('备注名称（可选）'), findsNothing);

    await tester.tap(find.text('导入（3）'));
    await tester.pumpAndSettle();

    expect(find.byType(ImportNodePage), findsNothing);
    expect(find.text('已导入 3 个节点'), findsOneWidget);
    expect(AppState.instance.nodes.map((n) => n.name).toList(), ['JP', 'DE', 'US']);
    expect(AppState.instance.nodes.map((n) => n.server).toList(), [
      '198.51.100.1:12364',
      '198.51.100.2:12364',
      '198.51.100.3:12364',
    ]);
  });

  testWidgets('ImportNodePage skips already-saved nodes in a batch', (
    tester,
  ) async {
    AppState.instance.nodes = NodeConfig.fromLinks(
      'tsubasa://k1@198.51.100.1:12364?look=quic&sni=www.example.com#JP',
    );
    await tester.pumpWidget(_hostApp());
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    const pasted =
        'tsubasa://k1@198.51.100.1:12364?look=quic&sni=www.example.com#JP\n'
        'tsubasa://k2@198.51.100.2:12364?look=quic&sni=www.example.com#DE\n'
        'tsubasa://k3@198.51.100.3:12364?look=quic&sni=www.example.com#US';

    await tester.enterText(find.byType(TextField).first, pasted);
    await tester.pump();

    expect(find.text('已识别 3 个节点 · 跳过 1 个重复'), findsOneWidget);
    expect(find.text('已存在'), findsOneWidget);
    expect(find.text('导入（2）'), findsOneWidget);

    await tester.tap(find.text('导入（2）'));
    await tester.pumpAndSettle();

    expect(find.text('已导入 2 个节点，跳过 1 个重复'), findsOneWidget);
    expect(AppState.instance.nodes.map((n) => n.name).toList(), ['JP', 'DE', 'US']);
  });

  testWidgets('ImportNodePage applies custom remark for a single link', (
    tester,
  ) async {
    await tester.pumpWidget(_hostApp());
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byType(TextField).at(0),
      'tsubasa://k1@198.51.100.1:12364?look=quic&sni=www.example.com#JP',
    );
    await tester.enterText(find.byType(TextField).at(1), '东京主力');
    await tester.pump();

    expect(find.text('已识别 1 个节点'), findsOneWidget);
    await tester.tap(find.text('导入'));
    await tester.pumpAndSettle();

    expect(AppState.instance.nodes, hasLength(1));
    expect(AppState.instance.nodes.first.name, '东京主力');
  });
}
