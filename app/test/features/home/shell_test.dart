import 'package:flutter_test/flutter_test.dart';
import 'package:market/core/config/app_config.dart';
import 'package:market/core/strings.dart';
import 'package:market/features/market/market_page.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/app_harness.dart';
import '../../support/fakes.dart';

Future<AppHarness> _openApp(
  WidgetTester tester, {
  Size? size,
  AppConfig config = AppConfig.empty,
}) async {
  final h = AppHarness(store: MemorySessionStore('tok'), config: config);
  h.adapter
    ..reply(200, testMe)
    // The address book opens on an empty list.
    ..reply(200, <Object>[]);
  await h.pump(tester);
  if (size != null) tester.view.physicalSize = size;
  await settle(tester);
  return h;
}

void main() {
  testWidgets('the_shell_shows_the_market_first', (tester) async {
    await _openApp(tester);

    expect(find.byType(MarketPage), findsOneWidget);
    expect(find.byType(NavigationBar), findsOneWidget);
  });

  testWidgets('choosing_a_tab_bounces_its_icon', (tester) async {
    await _openApp(tester);
    bool moving() => tester
        .widgetList<Transform>(
          find.descendant(
            of: find.byType(NavigationBar),
            matching: find.byKey(const Key('wobble')),
          ),
        )
        .any((t) => !t.transform.isIdentity());
    expect(moving(), isFalse);

    await tester.tap(find.text(Strings.tabAccount));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(moving(), isTrue);
    await settle(tester, frames: 30);
    expect(moving(), isFalse);
  });

  testWidgets('the_account_row_opens_the_address_book', (tester) async {
    await _openApp(tester);
    await tester.tap(find.text(Strings.tabAccount));
    await settle(tester);

    await tester.tap(find.text(Strings.addresses));
    await settle(tester);
    expect(find.text(Strings.addressesEmptyTitle), findsOneWidget);
  });

  testWidgets('the_shell_keeps_each_tabs_state_when_switching', (tester) async {
    await _openApp(
      tester,
      size: const Size(400, 300),
      config: const AppConfig(
        termsUrl: 'https://example.com/terms',
        privacyUrl: 'https://example.com/privacy',
        supportEmail: 'help@example.com',
      ),
    );
    await tester.tap(find.text(Strings.tabAccount));
    await settle(tester);

    final scrollable = find.byType(Scrollable).first;
    await tester.drag(scrollable, const Offset(0, -150));
    await settle(tester);
    final offset = tester.state<ScrollableState>(scrollable).position.pixels;
    expect(offset, greaterThan(0));

    await tester.tap(find.text(Strings.tabMarket));
    await settle(tester);
    expect(find.byType(MarketPage), findsOneWidget);

    await tester.tap(find.text(Strings.tabAccount));
    await settle(tester);
    expect(
      tester
          .state<ScrollableState>(find.byType(Scrollable).first)
          .position
          .pixels,
      offset,
    );
  });

  testWidgets('tabs_have_labels_and_48dp_targets', (tester) async {
    final semantics = tester.ensureSemantics();
    await _openApp(tester);

    for (final label in [Strings.tabMarket, Strings.tabAccount]) {
      expect(find.text(label), findsOneWidget);
      final target = find.ancestor(
        of: find.text(label),
        matching: find.byType(NavigationDestination),
      );
      final size = tester.getSize(target.first);
      expect(size.height, greaterThanOrEqualTo(48), reason: label);
      expect(size.width, greaterThanOrEqualTo(48), reason: label);
      expect(find.bySemanticsLabel(RegExp(label)), findsWidgets);
    }
    semantics.dispose();
  });

  testWidgets('text_at_200_percent_does_not_overflow', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2.0;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await _openApp(tester, size: const Size(320, 640));

    expect(tester.takeException(), isNull);
    expect(find.byType(MarketPage), findsOneWidget);
    await tester.tap(find.text(Strings.tabAccount));
    await settle(tester);
    expect(tester.takeException(), isNull);
  });
}
