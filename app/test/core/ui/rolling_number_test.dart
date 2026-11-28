import 'package:flutter_test/flutter_test.dart';
import 'package:market/core/ui/rolling_number.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/pump_app.dart';

Future<void> _show(WidgetTester tester, int value, {bool still = false}) =>
    pumpApp(
      tester,
      Center(child: RollingNumber(value: value)),
      disableAnimations: still,
    );

void main() {
  testWidgets('shows_both_numbers_mid_roll_then_only_the_new_one', (
    tester,
  ) async {
    await _show(tester, 1);
    await _show(tester, 2);
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('1'), findsOneWidget);
    expect(find.text('2'), findsOneWidget);
    await tester.pumpAndSettle();
    expect(find.text('1'), findsNothing);
    expect(find.text('2'), findsOneWidget);
  });

  testWidgets('a_rise_enters_from_below_and_a_fall_from_above', (tester) async {
    await _show(tester, 5);
    final rest = tester.getCenter(find.text('5')).dy;
    await _show(tester, 6);
    await tester.pump(const Duration(milliseconds: 50));
    expect(tester.getCenter(find.text('6')).dy, greaterThan(rest));
    await tester.pumpAndSettle();
    await _show(tester, 4);
    await tester.pump(const Duration(milliseconds: 50));
    expect(tester.getCenter(find.text('4')).dy, lessThan(rest));
    await tester.pumpAndSettle();
  });

  testWidgets('reduced_motion_swaps_at_once', (tester) async {
    await _show(tester, 1, still: true);
    await _show(tester, 2, still: true);
    await tester.pump();
    expect(find.text('1'), findsNothing);
    expect(find.text('2'), findsOneWidget);
  });
}
