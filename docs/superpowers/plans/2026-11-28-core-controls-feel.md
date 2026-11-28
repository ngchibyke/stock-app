# Core Controls That Feel Alive: Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Elastic press feedback, state-morphing buttons, a rolling stepper, a reacting cart badge and hold-to-remove with Undo.

**Architecture:** Small shared widgets in `app/lib/core/ui/` built on Flutter's own animation classes. Existing screens are changed only where they call these controls.

**Tech Stack:** Flutter (`C:\src\flutter\bin\flutter.bat`), `material_ui`, Riverpod, `flutter_test`.

**Spec:** `docs/superpowers/specs/2026-11-28-core-controls-feel-design.md`

## Global Constraints

- No new package dependencies.
- Colours and spacing come from `context.tokens` and `Tokens`; no new colours.
- Press scale 0.96; press-in 90 ms `Curves.easeOut`; release 300 ms `Curves.easeOutBack`. Actions are never delayed by an animation, and no screen change waits for one.
- Reduced motion (`MediaQuery.disableAnimationsOf`): no squash, wobble, roll or halo. The hold fill stays.
- Hold duration 800 ms. Success tick shows for 1200 ms.
- Haptics: light on primary actions, selection tick on the stepper, medium when a hold completes.
- Tap targets at least 48 dp (`Tokens.minTap`). All user-facing copy lives in `Strings`.
- Run every command from `app/`. If `*.g.dart` files are missing, run `C:\src\flutter\bin\dart.bat run build_runner build` first.
- Work on branch `feat/core-controls`. The uncommitted Stallway rename must not end up in these commits. Commit steps run only if the owner has agreed to commits. No attribution lines in commit messages.

## Review Focus

- Reduced motion on: Flutter shortens `AnimationController` durations, so a hold must still take 800 ms (`AnimationBehavior.preserve`). Test in Task 4.
- A finger that starts on a hold control and scrolls the list must remove nothing. Test in Task 4.
- Undo pressed after the buyer re-added the item must not overwrite the newer quantity. Test in Task 5.
- Undo pressed after sign-out, or after another account signs in, must change no cart. Test in Task 5.
- The cart's first load must not wobble the badge. Test in Task 3.

---

### Task 1: Springy press

**Files:**
- Create: `lib/core/ui/springy.dart`, `test/core/ui/springy_test.dart`
- Modify: `lib/core/ui/pressable.dart`, `test/core/ui/pressable_test.dart`
- Modify (wrap each filled, tonal and outlined button): `lib/core/ui/states.dart`, `lib/features/addresses/address_list_page.dart`, `lib/features/cart/cart_page.dart`, `lib/features/location/location_banner.dart`, `lib/features/market/room/room_page.dart`, `lib/features/product/product_page.dart`

**Interfaces:**
- Produces: `class Springy extends StatefulWidget { const Springy({super.key, required Widget child, bool enabled = true}); }` — watches pointers with a `Listener` (never joins the gesture arena) and scales with `AnimatedScale`. It lets go on pointer up, cancel, or movement beyond `kTouchSlop`.

- [ ] **Step 1: Write the failing tests.** In `springy_test.dart`, with a `FilledButton` inside `Springy` (use `pumpApp`), reading `tester.widget<AnimatedScale>(find.byType(AnimatedScale)).scale`:
  - `squashes_on_touch_and_the_button_still_fires`: 0.96 while down; 1 after up; tap count 1.
  - `lets_go_when_the_finger_drags_away`: after `moveBy(Offset(0, 60))`, scale 1.
  - `reduced_motion_stays_still`: scale 1 while down.
  - `disabled_stays_still`: `enabled: false`, scale 1 while down.

  In `pressable_test.dart` change the pressed expectation from 0.97 to 0.96.
- [ ] **Step 2:** `flutter test test/core/ui` — expect FAIL (`Springy` undefined).
- [ ] **Step 3:** Implement `Springy`; make `Pressable` use it for scale (keeping its own tint, semantics and haptic); wrap the buttons listed above, passing `enabled: false` where `onPressed` is null.
- [ ] **Step 4:** `flutter test` — expect all pass.
- [ ] **Step 5:** Commit `feat: springy press on buttons and tappables`.

### Task 2: Main button with success state

**Files:**
- Create: `lib/core/ui/drawn_check.dart`
- Modify: `lib/core/ui/states.dart` (`LoadingButton`), `lib/features/product/product_page.dart`
- Test: `test/core/ui/states_test.dart`, `test/features/product/product_page_test.dart`

**Interfaces:**
- Consumes: `Springy`.
- Produces: `LoadingButton({required String label, required VoidCallback? onPressed, bool loading = false, bool done = false})`; `DrawnCheck({double size = 24, required Color color})`, which strokes itself over 300 ms and is complete at once with reduced motion.

- [ ] **Step 1: Write the failing tests.**
  - `states_test.dart`: `done_shows_a_tick_and_stays_tappable` (`done: true` → one `DrawnCheck`, button size equal to idle size, tap calls `onPressed`); `done_with_reduced_motion_has_no_halo` (no widget with `Key('success-halo')`; with motion on there is one); `loading_wins_over_done` (both true → no `DrawnCheck`, tap does nothing).
  - `product_page_test.dart`: `add_shows_a_tick_then_the_label_returns` (after a successful add and `pump(const Duration(milliseconds: 400))`, one `DrawnCheck`; after `pump(const Duration(milliseconds: 1300))` and settle, none, and `_add` is found); `a_failed_add_shows_no_tick`; `leaving_during_the_tick_throws_nothing`. Change the `_add` finder to `find.widgetWithText(LoadingButton, Strings.addToCart)` if the label is wrapped.
- [ ] **Step 2:** Run both files — expect FAIL (`done` undefined).
- [ ] **Step 3:** Implement. Label, spinner and tick swap in an `AnimatedSwitcher` with an upward slide and fade (200 ms; zero with reduced motion); the idle label stays laid out invisibly to hold the size. The halo is one outward ring in the button's colour, 450 ms, ignoring pointers. `LoadingButton` gives a light haptic on tap. On the product page use `LoadingButton` for "Add to cart" (keep the minimum height `Tokens.minTap + 4` and `_addKey` for the flying bag), remove the page's own `HapticFeedback.lightImpact()`, and hold `done` with a 1200 ms `Timer` that is cancelled in `dispose` and at the start of the next add.
- [ ] **Step 4:** `flutter test` — expect all pass.
- [ ] **Step 5:** Commit `feat: add-to-cart button draws a tick`.

### Task 3: Rolling stepper and reacting badge

**Files:**
- Create: `lib/core/ui/rolling_number.dart`, `lib/core/ui/wobble.dart`, `test/core/ui/rolling_number_test.dart`, `test/core/ui/wobble_test.dart`
- Modify: `lib/features/cart/cart_page.dart` (`_Stepper`), `lib/features/cart/cart_button.dart`

**Interfaces:**
- Produces: `RollingNumber({required int value, TextStyle? style})` — a rise rolls upward, a fall rolls downward, 220 ms.
- Produces: `enum WobbleEffect { shake, pulse }`; `Wobble({required int? trigger, required Widget child, WobbleEffect effect = WobbleEffect.shake})` — plays once (450 ms) when `trigger` changes between two non-null values. The running transform has `Key('wobble')`.

- [ ] **Step 1: Write the failing tests.**
  - `rolling_number_test.dart`: `shows_both_numbers_mid_roll_then_only_the_new_one`; `reduced_motion_swaps_at_once` (after one `pump`, old text gone).
  - `wobble_test.dart`: `first_value_does_not_move`, `null_to_a_value_does_not_move`, `a_change_moves_then_rests` (`tester.hasRunningAnimations` true, then false after settle), `reduced_motion_never_moves`.
- [ ] **Step 2:** Run them — expect FAIL (undefined).
- [ ] **Step 3:** Implement. `_Stepper` becomes stateful: it keeps the last quantity seen while not busy, and keeps `RollingNumber` mounted (hidden with `Visibility(maintainState: true, maintainAnimation: true, maintainSize: true)`) under the spinner, so the roll happens when the server answers. In `CartButton`, watch `c.value?.count` as a nullable int, shake the bag icon and pulse the badge; the badge keeps `Key('cart-badge')`.
- [ ] **Step 4:** `flutter test` — expect all pass.
- [ ] **Step 5:** Commit `feat: rolling quantity and reacting cart badge`.

### Task 4: Hold-to-confirm control

**Files:**
- Create: `lib/core/ui/hold_button.dart`, `test/core/ui/hold_button_test.dart`, `test/support/hold.dart`

**Interfaces:**
- Produces: `HoldButton({required String semanticLabel, required String hint, required VoidCallback? onHeld, required VoidCallback? onAssistive, required Widget child, double radius = Tokens.radius})`. `null` callbacks disable it.
- Produces: `Future<void> hold(WidgetTester tester, Finder f)` — press, pump 850 ms, release, pump.

Behaviour: a fill in `context.tokens.bad` at low opacity sweeps left to right over 800 ms (`AnimationBehavior.preserve`). Completion gives `HapticFeedback.mediumImpact()` and calls `onHeld` once. Early release eases the fill back and shows `hint` in a snackbar. Use `GestureDetector` tap-down/up/cancel so a scroll cancels the hold. A semantics tap, keyboard activation, or any tap while `MediaQuery.accessibleNavigationOf` is true calls `onAssistive` and never starts a hold.

- [ ] **Step 1: Write the failing tests:**
  - `a_full_hold_fires_once` (keep holding to 2 s: `held == 1`)
  - `early_release_fires_nothing_and_shows_the_hint` (release at 400 ms)
  - `reduced_motion_still_needs_800_ms` (`disableAnimations: true`; at 400 ms `held == 0`, at 850 ms `held == 1`)
  - `scrolling_from_the_control_removes_nothing` (inside a tall `ListView`, drag 100 dp, pump 1 s: `held == 0`)
  - `assistive_tap_asks_instead` (`accessibleNavigation: true` via `MediaQuery`: tap → `assisted == 1`, `held == 0`)
  - `semantics_action_asks_instead` (`tester.semantics.tap` on the label → `assisted == 1`)
  - `disabled_does_nothing`, `is_at_least_48_dp`
- [ ] **Step 2:** `flutter test test/core/ui/hold_button_test.dart` — expect FAIL.
- [ ] **Step 3:** Implement.
- [ ] **Step 4:** Run again — expect PASS.
- [ ] **Step 5:** Commit `feat: hold-to-confirm control`.

### Task 5: Cart removal with Undo

**Files:**
- Modify: `lib/features/cart/cart_page.dart`, `lib/features/cart/cart_repository.dart`, `lib/core/strings.dart`
- Test: `test/features/cart/cart_page_test.dart`, `test/features/cart/cart_repository_test.dart`

**Interfaces:**
- Consumes: `HoldButton`, `hold`.
- Produces on `CartNotifier`: `String? get ownerId` (the signed-in user's id) and `Future<void> restore(String variantId, int quantity, {required String ownerId})` — queued like `setQuantity`; does nothing unless that user is still signed in and the cart holds none of the variant.
- Produces on `Strings`: `holdToRemove = 'Hold to remove'`, `undo = 'Undo'`, `removedItem(name) => 'Removed $name'`, `removeItemLabel(name) => 'Remove $name'`.

- [ ] **Step 1: Write the failing tests.** Replace `minus_at_1_confirms_removal` with:
  - `holding_the_bin_removes_and_offers_undo`: `hold` on `find.bySemanticsLabel(Strings.removeItemLabel('Ankara dress'))` → `repo.sets == [('a', 0)]`, no dialog, `Strings.removedItem('Ankara dress')` shown; tap `Strings.undo` → sets end with `('a', 1)` and the line is back.
  - `a_short_tap_on_the_bin_removes_nothing` → `sets` empty, `Strings.holdToRemove` shown.
  - `assistive_removal_still_confirms` (semantics tap → dialog; Cancel keeps; Remove removes and offers Undo).
  - `a_failed_undo_says_so` (`repo.failWith` set before Undo → `Strings.cartUpdateFailed`).
  - `a_failed_removal_offers_no_undo`.
  - `the_undo_message_goes_away` (pump 7 s and settle → no `Strings.undo`).

  Change `unavailable_line_is_marked_and_removable` to `hold` the Remove control, and expect no `Strings.undo`. In `cart_repository_test.dart` add `restore_leaves_a_newer_quantity_alone` and `restore_does_nothing_for_another_user` (both: no extra `set` call).
- [ ] **Step 2:** `flutter test test/features/cart` — expect FAIL.
- [ ] **Step 3:** Implement. At quantity 1 the stepper's minus becomes a `HoldButton` with `Icons.delete_outline`. `onHeld` removes directly; `onAssistive` runs `_confirmRemove` first. The unavailable line's "Remove" becomes a `HoldButton` too. After a successful removal of an available line, show a 6 s snackbar with an Undo action that auto-dismisses (set `persist: false` if this `SnackBar` has it). Capture the notifier, messenger, owner id and old quantity before awaiting, so Undo works after leaving the page. Undo errors use the same messages as `_set`.
- [ ] **Step 4:** `flutter test` — expect all pass.
- [ ] **Step 5:** Commit `feat: hold to remove from cart, with undo`.

### Task 6: Hold to delete an address, and the full check

**Files:**
- Modify: `lib/features/addresses/address_list_page.dart`, `lib/core/strings.dart` (`holdToDelete = 'Hold to delete'`), `app/README.md` (device checklist)
- Test: `test/features/addresses/address_pages_test.dart`

**Interfaces:**
- Consumes: `HoldButton`, `hold`.

- [ ] **Step 1: Write the failing tests.** Find the control with `find.bySemanticsLabel(Strings.deleteAddressFor('Ada Obi'))` instead of `byTooltip`, everywhere. `delete_asks_to_confirm_and_cancel_does_nothing` uses a semantics tap. Add `holding_deletes_without_a_popup` and `a_short_tap_deletes_nothing` (`repo.removed` empty, hint shown). The two failed-delete tests use `hold`.
- [ ] **Step 2:** Run the file — expect FAIL.
- [ ] **Step 3:** Split `_confirmDelete` into `_confirmDelete` (dialog, then `_delete`) and `_delete(Address)`; replace the `IconButton` with a `HoldButton`. No Undo, and keep no copy of the address.
- [ ] **Step 4:** `flutter analyze` (expect "No issues found") and `flutter test` (expect all pass; report the skipped count and why those tests skip).
- [ ] **Step 5:** Add a README device checklist: press feel, add-to-cart tick, stepper roll, badge wobble, hold to remove while scrolling, TalkBack removal, Remove animations on, no dropped frames. Run it on the Redmi with the owner doing the tapping; record what was and was not checked.
- [ ] **Step 6:** Commit `feat: hold to delete an address`.

---

Tasks 7 to 10 cover the spec's "other controls". They run after Task 5; the
full check in Task 6 (Steps 4 and 5) is repeated after Task 10, with chips,
tabs, fields and popups added to the device checklist.

### Task 7: Press on text buttons, icon buttons and rows

**Files:**
- Modify: every `TextButton` and `IconButton` call site under `lib/` (`router.dart`, `core/ui/brand_header.dart`, `features/{addresses,auth,cart,list,location}`), and the row in `lib/features/account/account_page.dart`
- Test: `test/features/account/account_page_test.dart`, `test/core/ui/brand_header_test.dart`

**Interfaces:**
- Consumes: `Springy`.

- [ ] **Step 1: Write the failing tests:** `an_account_row_squashes_on_touch` and `the_back_button_squashes_on_touch` (the enclosing `AnimatedScale` is 0.96 while down).
- [ ] **Step 2:** Run them — expect FAIL.
- [ ] **Step 3:** Wrap each call site in `Springy`, passing `enabled: false` where the callback is null.
- [ ] **Step 4:** `flutter test` — expect all pass.
- [ ] **Step 5:** Commit `feat: springy text buttons, icon buttons and rows`.

### Task 8: Chips and tabs

**Files:**
- Create: `lib/core/ui/pop_chip.dart`, `test/core/ui/pop_chip_test.dart`
- Modify: `lib/features/list/list_page.dart`, `lib/features/product/product_page.dart`, `lib/features/home/shell.dart`, `lib/core/ui/wobble.dart`
- Test: `test/features/home/shell_test.dart`

**Interfaces:**
- Consumes: `Springy`, `Wobble`.
- Produces: `PopChip({required bool selected, required Widget child})` — a `Springy` that plays one pulse when `selected` turns true; never on first build.

- [ ] **Step 1: Write the failing tests:** `first_build_does_not_pop`, `becoming_selected_pops_once`, `deselecting_does_not_pop`, `reduced_motion_never_pops`; in `shell_test.dart`, `choosing_a_tab_bounces_its_icon` (running animation after the tap, none after settle).
- [ ] **Step 2:** Run them — expect FAIL.
- [ ] **Step 3:** Implement. Wrap both `ChoiceChip` sites in `PopChip`. Wrap each `selectedIcon` so it pulses once when its tab becomes current (a `Wobble` with `WobbleEffect.pulse` kept mounted outside the icon swap). Give the `TabBar` `indicatorAnimation: TabIndicatorAnimation.elastic`, or `linear` with reduced motion.
- [ ] **Step 4:** `flutter test` — expect all pass.
- [ ] **Step 5:** Commit `feat: chips and tabs react`.

### Task 9: Fields and code boxes

**Files:**
- Modify: `lib/core/ui/states.dart` (`AppTextField`), `lib/core/ui/code_boxes.dart`
- Test: `test/core/ui/states_test.dart`, `test/core/ui/code_boxes_test.dart`

**Interfaces:**
- Consumes: `Wobble`.

- [ ] **Step 1: Write the failing tests:** `a_new_error_shakes_once`, `the_same_error_does_not_shake_again`, `a_field_that_starts_with_an_error_stays_still`, `the_shake_keeps_focus_and_text`, `a_typed_digit_pops_into_its_box`, `reduced_motion_shows_the_digit_at_once`.
- [ ] **Step 2:** Run them — expect FAIL.
- [ ] **Step 3:** Implement. Trigger the shake from a counter that rises each time `errorText` goes from null, or from one message, to a different non-null message. The field's `State` must survive (same tree shape with and without an error). In `CodeBoxes` the digit scales in over 180 ms with `Curves.easeOutBack`.
- [ ] **Step 4:** `flutter test` — expect all pass.
- [ ] **Step 5:** Commit `feat: fields shake on errors and digits pop in`.

### Task 10: Popups spring in

**Files:**
- Create: `lib/core/ui/spring_dialog.dart`, `test/core/ui/spring_dialog_test.dart`
- Modify: `lib/features/cart/cart_page.dart`, `lib/features/addresses/address_list_page.dart`

**Interfaces:**
- Produces: `Future<T?> showSpringDialog<T>({required BuildContext context, required WidgetBuilder builder})` — dismissible barrier; scale from 0.9 with `Curves.easeOutBack` and fade over 220 ms; fade only with reduced motion.

- [ ] **Step 1: Write the failing tests:** `it_returns_the_popped_value`, `tapping_outside_closes_it`, `it_scales_in`, `reduced_motion_only_fades`.
- [ ] **Step 2:** Run them — expect FAIL.
- [ ] **Step 3:** Implement with `showGeneralDialog` and replace both `showDialog` calls.
- [ ] **Step 4:** `flutter analyze` and `flutter test` — expect no issues and all pass.
- [ ] **Step 5:** Commit `feat: popups spring in`.
