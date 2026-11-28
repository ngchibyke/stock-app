import 'package:flutter_test/flutter_test.dart';
import 'package:market/core/ui/springy.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/pump_app.dart';

Future<void> _pump(
  WidgetTester tester, {
  VoidCallback? onPressed,
  bool enabled = true,
  bool reduceMotion = false,
}) => pumpApp(
  tester,
  Center(
    child: Springy(
      enabled: enabled,
      child: FilledButton(
        style: FilledButton.styleFrom(minimumSize: const Size(120, 48)),
        onPressed: onPressed,
        child: const Text('Go'),
      ),
    ),
  ),
  disableAnimations: reduceMotion,
);

double _scale(WidgetTester tester) =>
    tester.widget<AnimatedScale>(find.byType(AnimatedScale)).scale;

Future<TestGesture> _down(WidgetTester tester) async {
  final g = await tester.startGesture(tester.getCenter(find.text('Go')));
  await tester.pump();
  return g;
}

void main() {
  testWidgets('squashes_on_touch_and_the_button_still_fires', (tester) async {
    var taps = 0;
    await _pump(tester, onPressed: () => taps++);
    final g = await _down(tester);
    expect(_scale(tester), 0.96);
    await g.up();
    await tester.pumpAndSettle();
    expect(_scale(tester), 1);
    expect(taps, 1);
  });

  testWidgets('lets_go_when_the_finger_drags_away', (tester) async {
    await _pump(tester, onPressed: () {});
    final g = await _down(tester);
    await g.moveBy(const Offset(0, 60));
    await tester.pump();
    expect(_scale(tester), 1);
    await g.up();
  });

  testWidgets('reduced_motion_stays_still', (tester) async {
    await _pump(tester, onPressed: () {}, reduceMotion: true);
    final g = await _down(tester);
    expect(_scale(tester), 1);
    await g.up();
  });

  testWidgets('a_disabled_button_stays_still_without_being_told', (
    tester,
  ) async {
    for (final button in <Widget>[
      const FilledButton(onPressed: null, child: Text('Go')),
      const TextButton(onPressed: null, child: Text('Go')),
      const IconButton(onPressed: null, icon: Text('Go')),
      const FloatingActionButton(onPressed: null, child: Text('Go')),
    ]) {
      await pumpApp(tester, Center(child: Springy(child: button)));
      final g = await _down(tester);
      expect(
        tester
            .widget<AnimatedScale>(
              find
                  .descendant(
                    of: find.byType(Springy),
                    matching: find.byType(AnimatedScale),
                  )
                  .first,
            )
            .scale,
        1,
        reason: '$button',
      );
      await g.up();
    }
  });

  testWidgets('disabled_stays_still', (tester) async {
    await _pump(tester, enabled: false);
    final g = await _down(tester);
    expect(_scale(tester), 1);
    await g.up();
  });
}
