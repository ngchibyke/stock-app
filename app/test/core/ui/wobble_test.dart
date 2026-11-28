import 'package:flutter_test/flutter_test.dart';
import 'package:market/core/ui/wobble.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/pump_app.dart';

Future<void> _show(WidgetTester tester, int? trigger, {bool still = false}) =>
    pumpApp(
      tester,
      Center(
        child: Wobble(
          trigger: trigger,
          child: const SizedBox.square(dimension: 24),
        ),
      ),
      disableAnimations: still,
    );

void main() {
  testWidgets('first_value_does_not_move', (tester) async {
    await _show(tester, 3);
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets('null_to_a_value_does_not_move', (tester) async {
    await _show(tester, null);
    await _show(tester, 3);
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets('a_change_moves_then_rests', (tester) async {
    await _show(tester, 3);
    await _show(tester, 4);
    await tester.pump(const Duration(milliseconds: 60));
    expect(tester.hasRunningAnimations, isTrue);
    final moving = tester.widget<Transform>(find.byKey(const Key('wobble')));
    expect(moving.transform.isIdentity(), isFalse);
    await tester.pumpAndSettle();
    final resting = tester.widget<Transform>(find.byKey(const Key('wobble')));
    expect(resting.transform.isIdentity(), isTrue);
  });

  testWidgets('reduced_motion_never_moves', (tester) async {
    await _show(tester, 3, still: true);
    await _show(tester, 4, still: true);
    await tester.pump(const Duration(milliseconds: 60));
    expect(tester.hasRunningAnimations, isFalse);
  });
}
