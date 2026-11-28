import 'package:flutter_test/flutter_test.dart';

/// Holds [f] long enough to confirm a hold control, then lets go.
Future<void> hold(WidgetTester tester, Finder f) async {
  final g = await tester.startGesture(tester.getCenter(f));
  // Past the delay before a press counts inside a scrolling list.
  await tester.pump(const Duration(milliseconds: 150));
  await tester.pump(const Duration(milliseconds: 850));
  await g.up();
  await tester.pump();
}
