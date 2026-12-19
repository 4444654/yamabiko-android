import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yamabiko_trial/glass.dart';
import 'package:yamabiko_trial/widgets.dart';

class _Picker extends StatefulWidget {
  const _Picker();
  @override
  State<_Picker> createState() => _PickerState();
}

class _PickerState extends State<_Picker> {
  int _v = 0;

  @override
  Widget build(BuildContext context) {
    return SegmentedControl<int>(
      values: const [0, 1],
      labels: const ['A', 'B'],
      value: _v,
      onChanged: (v) => setState(() => _v = v),
    );
  }
}

void main() {
  testWidgets('the segmented control lens travels to the chosen segment', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Center(child: SizedBox(width: 304, child: _Picker())),
        ),
      ),
    );
    AnimatedPositioned lens() =>
        tester.widget<AnimatedPositioned>(find.byType(AnimatedPositioned));
    expect(find.byType(GlassLens), findsOneWidget);
    expect(lens().left, 0);

    await tester.tap(find.text('B'));
    await tester.pumpAndSettle();

    // 304 wide, 3px padding and a 0.5px border each side: two segments of 148.5.
    expect(lens().left, closeTo(148.5, 0.01));
  });
}
