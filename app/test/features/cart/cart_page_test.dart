import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:market/core/api/api_error.dart';
import 'package:market/core/format/money.dart';
import 'package:market/core/paths.dart';
import 'package:market/core/strings.dart';
import 'package:market/features/buy/buy_strings.dart';
import 'package:market/core/theme/theme.dart';
import 'package:market/features/cart/cart.dart';
import 'package:market/features/cart/cart_button.dart';
import 'package:market/features/cart/cart_repository.dart';
import 'package:market/router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/app_harness.dart';
import '../../support/fake_cart_repository.dart';
import '../../support/fakes.dart';
import '../../support/hold.dart';

/// Opens the app signed in on the cart page, with [repo] as the server.
Future<AppHarness> _open(WidgetTester tester, FakeCartRepository repo) async {
  final h = AppHarness(store: MemorySessionStore('tok'), cart: repo);
  h.adapter.reply(200, testMe);
  await h.pump(tester);
  h.container(tester).read(routerProvider).push(cartPath);
  await settle(tester);
  return h;
}

Finder _inLine(String variantId, Finder f) => find.descendant(
  of: find.byKey(ValueKey('cart-line-$variantId')),
  matching: f,
);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('page_groups_by_store', (tester) async {
    await _open(
      tester,
      FakeCartRepository([
        fakeLine('a', product: 'Ankara dress'),
        fakeLine(
          'b',
          product: 'iPhone 12',
          storeId: 's2',
          store: 'Bola Phones',
        ),
        fakeLine('c', product: 'Head tie'),
      ]),
    );
    expect(find.text('Ada Fashion'), findsOneWidget);
    expect(find.text('Bola Phones'), findsOneWidget);
    // Ada's two lines sit under her heading, before Bola's.
    final ada = tester.getTopLeft(find.text('Ada Fashion')).dy;
    final bola = tester.getTopLeft(find.text('Bola Phones')).dy;
    expect(
      tester.getTopLeft(find.text('Head tie')).dy,
      inExclusiveRange(ada, bola),
    );
    expect(tester.getTopLeft(find.text('iPhone 12')).dy, greaterThan(bola));
    expect(find.text('Size: M'), findsNWidgets(3));
  });

  testWidgets('stepper_updates_via_the_server_answer', (tester) async {
    final repo = FakeCartRepository([
      fakeLine('a', unit: 1500000, quantity: 1),
    ]);
    await _open(tester, repo);
    await tester.tap(
      _inLine('a', find.bySemanticsLabel(Strings.increaseQuantity)),
    );
    await settle(tester);
    expect(repo.sets, [('a', 2)]);
    expect(_inLine('a', find.text('2')), findsOneWidget);
    expect(_inLine('a', find.text(formatNaira(3000000))), findsOneWidget);
  });

  testWidgets('a_line_gone_from_the_server_says_so', (tester) async {
    // 404: the product was unpublished or its store closed since the cart
    // loaded. "Try again" would never work.
    final repo = FakeCartRepository([fakeLine('a', quantity: 1)]);
    await _open(tester, repo);
    repo.failWith = ApiError(status: 404, code: 'not_found', message: '');
    await tester.tap(
      _inLine('a', find.bySemanticsLabel(Strings.increaseQuantity)),
    );
    await settle(tester);
    expect(find.text(Strings.noLongerBuyable), findsOneWidget);
    expect(find.text(Strings.cartUpdateFailed), findsNothing);
  });

  Finder bin() =>
      find.bySemanticsLabel(Strings.removeItemLabel('Ankara dress'));

  Future<FakeCartRepository> removed(
    WidgetTester tester, {
    int quantity = 1,
  }) async {
    final repo = FakeCartRepository([
      fakeLine('a', product: 'Ankara dress', quantity: quantity),
    ]);
    await _open(tester, repo);
    await hold(tester, bin());
    await settle(tester);
    return repo;
  }

  testWidgets('holding_the_bin_removes_and_offers_undo', (tester) async {
    final repo = await removed(tester);
    expect(repo.sets, [('a', 0)]);
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.text(Strings.removedItem('Ankara dress')), findsOneWidget);

    await tester.tap(find.text(Strings.undo));
    await settle(tester);
    expect(repo.sets.last, ('a', 1));
    expect(find.text('Ankara dress'), findsOneWidget);
  });

  testWidgets('a_short_tap_on_the_bin_removes_nothing', (tester) async {
    final repo = FakeCartRepository([fakeLine('a', product: 'Ankara dress')]);
    await _open(tester, repo);
    await tester.tap(bin());
    await settle(tester);
    expect(repo.sets, isEmpty);
    expect(find.text(Strings.holdToRemove), findsOneWidget);
  });

  testWidgets('assistive_removal_still_confirms', (tester) async {
    final semantics = tester.ensureSemantics();
    final repo = FakeCartRepository([fakeLine('a', product: 'Ankara dress')]);
    await _open(tester, repo);
    final node = find.semantics.byLabel(
      Strings.removeItemLabel('Ankara dress'),
    );

    tester.semantics.tap(node);
    await settle(tester);
    expect(
      find.text(Strings.removeItemQuestion('Ankara dress')),
      findsOneWidget,
    );
    await tester.tap(find.text(Strings.cancel));
    await settle(tester);
    expect(repo.sets, isEmpty);

    tester.semantics.tap(node);
    await settle(tester);
    await tester.tap(find.widgetWithText(FilledButton, Strings.remove));
    await settle(tester);
    expect(repo.sets, [('a', 0)]);
    expect(find.text(Strings.undo), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('a_failed_undo_says_so', (tester) async {
    final repo = await removed(tester);
    repo.failWith = ApiError(status: 500, code: 'internal', message: '');
    await tester.tap(find.text(Strings.undo));
    await settle(tester, frames: 30);
    expect(find.text(Strings.cartUpdateFailed), findsOneWidget);
  });

  testWidgets('a_failed_removal_offers_no_undo', (tester) async {
    final repo = FakeCartRepository([fakeLine('a', product: 'Ankara dress')])
      ..failWith = ApiError(status: 500, code: 'internal', message: '');
    await _open(tester, repo);
    await hold(tester, bin());
    await settle(tester);
    expect(find.text(Strings.undo), findsNothing);
    expect(find.text(Strings.cartUpdateFailed), findsOneWidget);
  });

  testWidgets('the_undo_message_goes_away', (tester) async {
    await removed(tester);
    await tester.pump(const Duration(seconds: 7));
    await tester.pumpAndSettle();
    expect(find.text(Strings.undo), findsNothing);
  });

  testWidgets('unavailable_line_is_marked_and_removable', (tester) async {
    final repo = FakeCartRepository([
      fakeLine('a', product: 'Ankara dress'),
      fakeLine('b', product: 'Old bag', available: false),
    ]);
    await _open(tester, repo);
    expect(_inLine('b', find.text(Strings.noLongerAvailable)), findsOneWidget);
    expect(_inLine('a', find.text(Strings.noLongerAvailable)), findsNothing);
    // No stepper on a line that cannot be bought.
    expect(
      _inLine('b', find.bySemanticsLabel(Strings.increaseQuantity)),
      findsNothing,
    );

    await hold(tester, _inLine('b', find.text(Strings.remove)));
    await settle(tester);
    expect(find.text(Strings.undo), findsNothing);
    expect(repo.sets, [('b', 0)]);
    expect(find.text('Old bag'), findsNothing);
  });

  testWidgets('total_is_the_server_total', (tester) async {
    final repo = FakeCartRepository([fakeLine('a', unit: 1500000, quantity: 2)])
      // Not what the lines add up to: the page must show the server's number.
      ..totalFor = (_) => 2999900;
    await _open(tester, repo);
    expect(find.text(formatNaira(2999900)), findsOneWidget);
    // Checkout is a real button now.
    expect(find.text(BuyStrings.checkout), findsOneWidget);
  });

  testWidgets('empty_state_leads_to_the_market', (tester) async {
    await _open(tester, FakeCartRepository());
    expect(find.text(Strings.cartEmptyTitle), findsOneWidget);
    await tester.tap(find.text(Strings.goToMarket));
    await settle(tester);
    expect(find.text(Strings.cartEmptyTitle), findsNothing);
  });

  testWidgets('the_first_load_does_not_shake_the_badge', (tester) async {
    final notifier = _Reloading();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [cartProvider.overrideWith(() => notifier)],
        child: MaterialApp(
          theme: lightTheme(),
          home: const Scaffold(body: Center(child: CartButton())),
        ),
      ),
    );
    await tester.pump();
    // Signed out and empty, then the real cart loads.
    notifier.reload();
    await tester.pump();
    notifier.next.complete(
      Cart(items: [fakeLine('a', quantity: 2)], totalKobo: 0),
    );
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    for (final w in tester.widgetList<Transform>(
      find.byKey(const Key('wobble')),
    )) {
      expect(w.transform.isIdentity(), isTrue);
    }
    expect(find.text('2'), findsOneWidget);
  });

  testWidgets('badge_label_reads_the_count', (tester) async {
    Future<void> show(Cart cart) async {
      await tester.pumpWidget(
        ProviderScope(
          key: UniqueKey(),
          overrides: [cartProvider.overrideWith(() => _Fixed(cart))],
          child: MaterialApp(
            theme: lightTheme(),
            home: const Scaffold(body: Center(child: CartButton())),
          ),
        ),
      );
      await tester.pump();
    }

    await show(const Cart(items: [], totalKobo: 0));
    expect(find.bySemanticsLabel(Strings.cartLabel(0)), findsOneWidget);
    expect(find.byKey(const Key('cart-badge')), findsNothing);

    await show(
      Cart(
        items: [
          fakeLine('a', quantity: 2),
          fakeLine('b', available: false),
          fakeLine('c'),
        ],
        totalKobo: 0,
      ),
    );
    expect(find.bySemanticsLabel(Strings.cartLabel(3)), findsOneWidget);
    expect(find.text('3'), findsOneWidget);
    expect(
      tester.getSize(find.byType(CartButton)).height,
      greaterThanOrEqualTo(48),
    );
    expect(Strings.cartLabel(1), 'Cart, 1 item');
  });
}

class _Reloading extends CartNotifier {
  final next = Completer<Cart>();
  bool _again = false;

  void reload() {
    _again = true;
    ref.invalidateSelf();
  }

  @override
  Future<Cart> build() async => _again ? await next.future : Cart.empty;
}

class _Fixed extends CartNotifier {
  _Fixed(this.cart);
  final Cart cart;

  @override
  Future<Cart> build() async => cart;
}
