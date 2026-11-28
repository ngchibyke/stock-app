import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:market/core/ui/hold_button.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/hold.dart';
import '../../support/pump_app.dart';

class _Calls {
  int held = 0;
  int assisted = 0;
}

Widget _button(_Calls calls, {bool enabled = true}) => HoldButton(
  semanticLabel: 'Remove bag',
  hint: 'Hold to remove',
  onHeld: enabled ? () => calls.held++ : null,
  onAssistive: enabled ? () => calls.assisted++ : null,
  child: const SizedBox.square(dimension: 20),
);

Future<_Calls> _pump(
  WidgetTester tester, {
  bool enabled = true,
  bool still = false,
  bool assistive = false,
}) async {
  final calls = _Calls();
  await pumpApp(
    tester,
    Builder(
      builder: (context) => MediaQuery(
        data: MediaQuery.of(context).copyWith(accessibleNavigation: assistive),
        child: Center(child: _button(calls, enabled: enabled)),
      ),
    ),
    disableAnimations: still,
  );
  return calls;
}

Finder get _control => find.byType(HoldButton);

Future<TestGesture> _press(WidgetTester tester) async {
  final g = await tester.startGesture(tester.getCenter(_control));
  await tester.pump(const Duration(milliseconds: 150));
  return g;
}

void main() {
  testWidgets('a_full_hold_fires_once', (tester) async {
    final calls = await _pump(tester);
    final g = await _press(tester);
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(calls.held, 1);
    await g.up();
    await tester.pumpAndSettle();
    expect(calls.held, 1);
    expect(find.text('Hold to remove'), findsNothing);
  });

  testWidgets('it_can_be_held_again', (tester) async {
    final calls = await _pump(tester);
    await hold(tester, _control);
    await tester.pumpAndSettle();
    await hold(tester, _control);
    expect(calls.held, 2);
  });

  testWidgets('early_release_fires_nothing_and_shows_the_hint', (tester) async {
    final calls = await _pump(tester);
    final g = await _press(tester);
    await tester.pump(const Duration(milliseconds: 400));
    await g.up();
    await tester.pumpAndSettle();
    expect(calls.held, 0);
    expect(find.text('Hold to remove'), findsOneWidget);
  });

  testWidgets('reduced_motion_still_needs_800_ms', (tester) async {
    // The platform flag is what shortens animation controllers; the
    // MediaQuery value alone would not catch a lost safeguard.
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    final calls = await _pump(tester, still: true);
    final g = await _press(tester);
    await tester.pump(const Duration(milliseconds: 400));
    expect(calls.held, 0);
    await tester.pump(const Duration(milliseconds: 450));
    expect(calls.held, 1);
    await g.up();
  });

  testWidgets('scrolling_from_the_control_removes_nothing', (tester) async {
    final calls = _Calls();
    await pumpApp(
      tester,
      ListView(
        children: [
          const SizedBox(height: 300),
          Center(child: _button(calls)),
          const SizedBox(height: 900),
        ],
      ),
    );
    final g = await tester.startGesture(tester.getCenter(_control));
    await tester.pump(const Duration(milliseconds: 150));
    await g.moveBy(const Offset(0, -50));
    await g.moveBy(const Offset(0, -50));
    await tester.pump(const Duration(seconds: 1));
    await g.up();
    await tester.pumpAndSettle();
    expect(calls.held, 0);
  });

  testWidgets('assistive_tap_asks_instead', (tester) async {
    final calls = await _pump(tester, assistive: true);
    await tester.tap(_control);
    await tester.pumpAndSettle();
    expect(calls.assisted, 1);
    expect(calls.held, 0);
  });

  testWidgets('semantics_action_asks_instead', (tester) async {
    final semantics = tester.ensureSemantics();
    final calls = await _pump(tester);
    tester.semantics.tap(find.semantics.byLabel('Remove bag'));
    await tester.pump();
    expect(calls.assisted, 1);
    expect(calls.held, 0);
    semantics.dispose();
  });

  testWidgets('the_keyboard_asks_instead', (tester) async {
    final calls = await _pump(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(calls.assisted, 1);
    expect(calls.held, 0);
  });

  testWidgets('a_hold_never_passes_to_a_different_item', (tester) async {
    final held = <String>[];
    Future<void> show(String name) => pumpApp(
      tester,
      Center(
        child: HoldButton(
          semanticLabel: 'Remove $name',
          hint: 'Hold to remove',
          onHeld: () => held.add(name),
          onAssistive: () {},
          child: const SizedBox.square(dimension: 20),
        ),
      ),
    );
    await show('bag');
    final g = await _press(tester);
    await tester.pump(const Duration(milliseconds: 300));
    await show('shoe');
    await tester.pump(const Duration(seconds: 1));
    await g.up();
    await tester.pumpAndSettle();
    expect(held, isEmpty);
  });

  testWidgets('disabled_does_nothing', (tester) async {
    final calls = await _pump(tester, enabled: false);
    await hold(tester, _control);
    await tester.pumpAndSettle();
    expect(calls.held + calls.assisted, 0);
    expect(find.text('Hold to remove'), findsNothing);
  });

  testWidgets('is_at_least_48_dp', (tester) async {
    await _pump(tester);
    final size = tester.getSize(_control);
    expect(size.width, greaterThanOrEqualTo(48));
    expect(size.height, greaterThanOrEqualTo(48));
  });
}
