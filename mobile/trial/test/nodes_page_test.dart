import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yamabiko_trial/app_state.dart';
import 'package:yamabiko_trial/models.dart';
import 'package:yamabiko_trial/pages/nodes_page.dart';

void main() {
  testWidgets('the 节点 page lays out saved nodes', (tester) async {
    AppState.instance.nodes = [
      NodeConfig(
        name: 'HK-Example',
        server: '203.0.113.45:15300',
        password: 'pw',
      ),
    ];
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: NodesPage())));
    await tester.pump();
    expect(find.text('HK-Example'), findsOneWidget);
    expect(find.text('203.0.113.45:15300'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
