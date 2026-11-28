import 'package:flutter_test/flutter_test.dart';
import 'package:market/core/ui/pop_chip.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/pump_app.dart';

Future<void> _show(WidgetTester tester, bool selected, {bool still = false}) =>
    pumpApp(
      tester,
      Center(
        child: PopChip(
          selected: selected,
          child: const SizedBox.square(dimension: 40),
        ),
      ),
      disableAnimations: still,
    );

Future<bool> _moves(WidgetTester tester) async {
  await tester.pump(const Duration(milliseconds: 200));
  final t = tester.widget<Transform>(find.byKey(const Key('wobble')));
  final moved = !t.transform.isIdentity();
  await tester.pumpAndSettle();
  return moved;
}

void main() {
  testWidgets('first_build_does_not_pop', (tester) async {
    await _show(tester, true);
    expect(await _moves(tester), isFalse);
  });

  testWidgets('becoming_selected_pops_once', (tester) async {
    await _show(tester, false);
    await _show(tester, true);
    expect(await _moves(tester), isTrue);
    await _show(tester, true);
    expect(await _moves(tester), isFalse);
  });

  testWidgets('deselecting_does_not_pop', (tester) async {
    await _show(tester, true);
    await _show(tester, false);
    expect(await _moves(tester), isFalse);
  });

  testWidgets('reduced_motion_never_pops', (tester) async {
    await _show(tester, false, still: true);
    await _show(tester, true, still: true);
    expect(await _moves(tester), isFalse);
  });
}
