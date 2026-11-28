import 'package:flutter_test/flutter_test.dart';
import 'package:market/core/ui/spring_dialog.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/pump_app.dart';

Future<List<bool?>> _open(WidgetTester tester, {bool still = false}) async {
  final answers = <bool?>[];
  await pumpApp(
    tester,
    Builder(
      builder: (context) => TextButton(
        onPressed: () async => answers.add(
          await showSpringDialog<bool>(
            context: context,
            builder: (context) => AlertDialog(
              title: const Text('Sure?'),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(context).pop(true),
                  child: const Text('Yes'),
                ),
              ],
            ),
          ),
        ),
        child: const Text('Ask'),
      ),
    ),
    disableAnimations: still,
  );
  await tester.tap(find.text('Ask'));
  await tester.pump();
  return answers;
}

Finder get _scale => find.byKey(const Key('spring-dialog-scale'));

void main() {
  testWidgets('it_returns_the_popped_value', (tester) async {
    final answers = await _open(tester);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Yes'));
    await tester.pumpAndSettle();
    expect(answers, [true]);
  });

  testWidgets('it_leaves_as_quickly_as_a_stock_popup', (tester) async {
    await _open(tester);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Yes'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 160));
    await tester.pump();
    expect(find.text('Sure?'), findsNothing);
  });

  testWidgets('tapping_outside_closes_it', (tester) async {
    final answers = await _open(tester);
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    expect(find.text('Sure?'), findsNothing);
    expect(answers, [null]);
  });

  testWidgets('it_scales_in', (tester) async {
    await _open(tester);
    await tester.pump(const Duration(milliseconds: 30));
    expect(
      tester.widget<ScaleTransition>(_scale).scale.value,
      allOf(greaterThanOrEqualTo(0.9), lessThan(1)),
    );
    await tester.pumpAndSettle();
    expect(tester.widget<ScaleTransition>(_scale).scale.value, 1);
  });

  testWidgets('reduced_motion_only_fades', (tester) async {
    await _open(tester, still: true);
    expect(_scale, findsNothing);
    await tester.pumpAndSettle();
    expect(find.text('Sure?'), findsOneWidget);
  });
}
