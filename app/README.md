# market (the phone app)

The Flutter app for Android and iOS. It talks to the server in `../server`.

Today it does: sign-up and sign-in, the **market** (a map you pan and pinch, a camera flight into a store's room, a plain list with search), product pages, the cart and checkout, orders and tracking, chat with sellers and their teams, the whole selling area (stores, branches, team, products with a guided camera, orders), and Privacy and data (download your data, delete your account).

## Status: not yet run on a device

**The app has NOT been run on a real device or an emulator.** None exists on
the machine it was built on, and the Android SDK licences are not accepted
there. What has been done:

- the unit and widget tests pass (`flutter test`);
- the real-server wire checks passed (`test/wire`, see below): the app's real
  network code was driven against a real running server, including the market
  path (search, product, sizes, cart totals, the store's plot and its room).

What a first run on a device should check:

- sign-up with a real SMS code, end to end;
- the keyboard and autofill behaviour on each form;
- the code boxes with the system one-time-code suggestion;
- text at 200 percent;
- the shell and the account page;
- the market device checklist below;
- the selling checklist below;
- the buying checklist below.

## Selling

The selling area (`lib/features/sell/`, design `docs/superpowers/specs/2026-11-26-07e2-selling-app-design.md`)
starts from Account: **Sell on Abuja Market** for someone with no seller side, **My stores** for a
seller or team member. Nothing in it has been run on a device. What a device run should check:

- the guided camera on a real phone: permission prompt wording, the square frame against the real
  picture, tap to focus, flash, and a denied permission falling back to the gallery;
- a photo of about 4000 px from a mid-range phone is cut, shrunk and uploaded in a few seconds
  without the screen freezing (it runs in an isolate);
- the NIN field: numeric keyboard, no suggestions or autofill, cleared when the app goes to the
  background;
- the identity selfie: **no provider SDK is plugged in**, so `UnavailableSelfieCapture` answers
  "could not be taken" until one is. Run with `--dart-define=IDENTITY_FAKE=true` against a server
  using its fake provider to see the whole flow;
- entering a buyer's handover code, and the lock message after repeated wrong codes;
- the collect notice before turning collect on.

## Buying

The buying screens (`lib/features/buy/`, design `docs/superpowers/specs/2026-11-26-07e3-buying-app-design.md`)
start from the cart's Checkout button and from Account (My orders, Notices). Nothing in them has been run on
a device, and no real payment or push has ever been sent. A device run should check:

- a sandbox payment end to end through the real webview: the provider's page, a 3-D Secure step, and the
  return to the app closing the view (the return page comes from `GET /app/config` as `payment_return_url`);
  the webview opens any https page (banks move between hosts) and refuses every other scheme;
- the result screens: paid, pending after the two-minute wait, failed, and that "paid" only ever shows after
  the server says so;
- the handover code on the order screen: Android keeps the window out of screenshots and the recent-apps
  picture while it shows (`FLAG_SECURE`, `MainActivity.kt`); iOS has no equivalent set up yet;
- push: the explanation dialog after the first paid order, the system permission, and a notice arriving. The
  app has no Firebase project files, so `Firebase.initializeApp()` fails quietly and push stays off until the
  owner adds `google-services.json` and `GoogleService-Info.plist` and the Android Gradle plugin (a go-live
  step), and the server's `FCM_SERVICE_ACCOUNT_FILE`;
- stock changing between the options and Pay (409 `allocation_changed`): the options refresh and nothing is
  charged.

## Privacy and data

Account, Privacy and data (`lib/features/privacy/`, design `docs/superpowers/specs/2026-11-26-08-data-rights-design.md`)
lets a person take a copy of their data and delete their account. Nothing in it has been run on a device. A device
run should check:

- **Download my data:** ask with the password, see "being put together", come back after a few minutes and
  tap Save or share. The system share sheet opens with `my-data.json`; saving it to Files or Drive works, and
  the app keeps no copy. The file opens as readable JSON and holds your own data only.
- **Delete my account:** the explanation, then the password. With an open order, report, store or payout the page
  lists what to finish, in words. Otherwise the app moves to the waiting screen with the date, and nothing else
  can be opened. Killing and reopening the app, or signing in again, still lands on that screen. "Keep my account"
  brings everything back. Signing in on another phone is signed out when the request is made.
- text at 200%, TalkBack and VoiceOver on both flows, and a very slow connection during the request.

## Chat

The chat screens (`lib/features/chat/`, design `docs/superpowers/specs/2026-11-26-07e4-chat-app-design.md`)
start from "Ask the seller" on a product, "Message the seller" on a paid order, Account (Messages) and the
Chats tab in the Sell area. The server decides everything: the app shows what it is told (delivered, held,
blocked, a suggested rewrite) and never judges text itself. Nothing in them has been run on a device, and the
real tone model has not been called (the wire check uses a scripted one), so how well it judges is untested. A device run should check:

- the live link: a message from the other side arrives without a refresh; switching the phone to flight mode
  and back shows "Reconnecting" and then catches up with nothing twice (polling every 5 s fills the gap);
- the keyboard and the composer on a small phone, at 200% text, with TalkBack and VoiceOver;
- a blocked message (the plain-words reason, the strike count, Edit puts the text back) and a muted sender
  (the composer is replaced by one line);
- the team side: an owner, a manager and a staff member each see the same conversation, a buyer never sees
  which member wrote, and a staff member who has not passed the identity check is told to do so before
  answering;
- a push for a new message opens that conversation.

## The market

The market screen is drawn from art, not from widgets: a low-resolution
`base.jpg`, map tiles at three zoom levels, and for each store type a room
photo with a grayscale depth map. A `MarketSource` gives the app the layout
(plots, districts, which store stands where) and each room's products.

**Placeholder art.** Until the real art exists (plan 7f) the app ships flat,
obviously-fake art in `assets/market/`, made by a seeded generator:

```
dart run tool/placeholder_art.dart
```

It writes the tiles, `base.jpg`, `layout.json` and every room's image, depth
map and `room.json`. The same seed always gives the same files.

**Remote art.** When `/app/config` returns an `assets` block with an https
`base_url` and a `version` (one plain path segment), the app loads art from
`<base_url>/<version>/` (same file layout as `assets/market/`) and caches it on
disk; otherwise it uses the bundled art. Publish a new version under a new
folder rather than overwriting one: the version is the cache key.

**Placement.** Until the server places stores (plan 7d), the app fills plots
in plot order with active stores sorted by slug.

**Tiers.** A frame-time monitor watches the flight and room drags and steps
down, never up, when the phone cannot keep up:

- `full`: the camera flight and the depth room with its shader;
- `reduced`: the flight, and a flat room that only drifts;
- `fade`: a short fade between the market and a flat room.

The tier is remembered per phone. Reduced motion (the system setting) always
draws as `fade`, without changing the stored tier.

**The list view** (the list button, or the search bar) is the same catalog as
a plain list with search, categories and stores: the way to shop for anyone
who does not want the map, and with TalkBack.

### Device checklist

Run on a real mid-range Android phone (2 to 3 GB of RAM), profile build
(`flutter run --profile`, or a signed release build; a release build needs the upload key,
see `docs/release/release-howto.md`), signed in, on 4G not Wi-Fi:

- [ ] First view of the market under 1.5 s from opening the tab (the base image
      first, then tiles sharpen).
- [ ] The flight into a store with the performance overlay on
      (`flutter run --profile`, then press `P`): no long red bars; note
      the tier it ends on.
- [ ] Room drag: the depth shifts and settles back; products stay on their
      shelves and open on tap.
- [ ] Data used in a ten-minute session of browsing (Android settings, data
      usage for the app): write the number down.
- [ ] TalkBack: every store dot is read with its name, the list button and the
      search are reachable, and a whole purchase-to-cart is possible from the
      list view alone.
- [ ] Text at 200 percent: the list, product page and cart still read; nothing
      is cut off.
- [ ] Reduced motion (Remove animations in Accessibility): a fade instead of a
      flight, no drift in the room.
- [ ] Airplane mode after one visit: the market shows from cache with the
      offline line; opening a room shows its error with a retry.

### Controls checklist

On the same phone, release build:

- [ ] Buttons, chips, rows and tabs squash on touch and spring back.
- [ ] "Add to cart" shows the spinner, draws a tick and one halo, then returns.
- [ ] The cart number rolls and the bag and badge move; nothing moves while the
      app is first loading.
- [ ] Holding the bin removes after the red sweep; letting go early does not;
      Undo puts the item back.
- [ ] Scrolling the cart or address list with a finger on a bin removes nothing.
- [ ] A wrong form entry shakes the field once; code digits pop in.
- [ ] Popups spring in.
- [ ] TalkBack: removing a cart item and deleting an address ask first.
- [ ] Remove animations on: no squash, wobble or roll; the hold still takes
      its full time.
- [ ] No dropped frames with the performance overlay on.

## Releasing

The name, ids and icons live in `brand.json`: `dart run tool/apply_brand.dart` applies them to Android and iOS, and `--check` (CI) fails if a platform file has drifted. A release build is signed with the upload key or it does not build, and it refuses to start pointed at a missing, non-https or development address. Everything else (the manual release workflow, the secrets, the store forms, the merged device checklist) is in `docs/release/`: start with `release-howto.md`. **The release workflow has never run, and nothing has been run on an iPhone.** `docs/release/go-live-costs-and-placeholders.md` lists what to pay for and every placeholder to replace.

## Platform floors

- Android `minSdk` 26
- iOS deployment target 15.0

## Install the toolchain

1. Install Flutter stable 3.50.1 (the version the app was built and tested
   with) and put its `bin` folder on your PATH.
2. For Android, install the Android SDK (Android Studio is the easy way) and
   accept the licences yourself with `flutter doctor --android-licenses`.
3. For iOS (macOS only), install Xcode and CocoaPods.
4. Run `flutter doctor` and fix what it reports.

## Run it

From this folder:

```
flutter pub get
dart run build_runner build --delete-conflicting-outputs
flutter run --dart-define=API_BASE_URL=http://10.0.2.2:8080
```

`API_BASE_URL` is the address of the server. An Android emulator reaches the
computer it runs on as `http://10.0.2.2:8080`. The app refuses plain http to
any other address, even in a debug build, so a real phone cannot use
`http://192.168.x.x`: either forward the port over USB (`adb reverse
tcp:8080 tcp:8080`, then `API_BASE_URL=http://localhost:8080`) or point it
at an https server. For local testing
start the server with `OTP_DEV_ECHO=1` so it prints each one-time code to its
stdout instead of sending an SMS.

## Test it

```
flutter analyze
dart format --output=none --set-exit-if-changed .
flutter test
```

Files ending `.g.dart` are generated by `build_runner` and are not committed:
run `dart run build_runner build --delete-conflicting-outputs` after a fresh
checkout and whenever an annotated model changes.

## Project structure

```
lib/
  main.dart            entry point
  app.dart             the root widget (theme, router, the start-up gate)
  router.dart          every route, and the redirects that depend on the session
  core/
    api/               the HTTP client and the typed API errors
    config/            /app/config, the update notice and maintenance gate
    format/            phone and text formatting
    links/             safe links to outside pages
    session/           sign-in state and secure token storage
    theme/             palette, type and the light and dark themes
    ui/                shared widgets (buttons, fields, code boxes, chips)
  features/
    auth/              sign-up, sign-in, phone code, password recovery
    account/           the account page
    addresses/         the address book and the area-council picker
    home/              the signed-in shell
    market/            the market map, the camera flight, rooms and art
    list/              the list view, search and the store page
    product/           the product page
    cart/              the cart and its button
test/                  mirrors lib/; test/wire holds the real-server checks
tool/                  the placeholder art generator
```

## Wire check

The unit tests use a fake HTTP adapter, so they cannot prove the wire contract.
`test/wire/wire_check_test.dart` drives the app's real network code against a
real running server. It is skipped unless both environment variables below are
set, so the normal `flutter test` stays offline.

1. Create a scratch database (never the development one) and start the server
   from `../server` (the server reads the market layout from
   `MARKET_LAYOUT_DIR`, default `market`, relative to where it is started)
   with `APP_ENV=development`, `OTP_DEV_ECHO=1`, that
   database's `DATABASE_URL`, two different generated `FIELD_KEY` and
   `INDEX_KEY` values, and its stdout redirected to a log file. With
   `OTP_DEV_ECHO=1` the server prints each one-time code to stdout.
2. From this folder, set `WIRE_BASE_URL` (for example `http://127.0.0.1:8080`)
   and `WIRE_OTP_LOG` (the path of that log file), then run:

```
flutter test test/wire/wire_check_test.dart
```

**The market wire check** (`test/wire/market_wire_test.dart`) also needs a
store with products and a plot. Apply the seed to the same scratch database first (it is
safe to apply twice), then run it:

```
docker exec -i market-db psql -U market -d <scratch db> < test/wire/fixtures/market_seed.sql
flutter test test/wire/market_wire_test.dart
```

It signs up a fresh buyer, searches for the seeded dress, checks its two sizes
and prices, adds it to the cart and checks the server's total, then loads the
market (`GET /market`) and the store's room (`GET /stores/{slug}/room`)
through the app's market code. The seed puts its store in the fashion district
on plot `fashion-1` (a `store_plots` row), so it stands on the map. The seed's store
has dummy encrypted fields: it is good for browsing and the cart, not for
checkout.

**The selling wire check** (`test/wire/sell_wire_test.dart`) walks the seller's path:
an access code, the identity check, a store, branches, a team member and their
invitation, products and orders. Start the server as above with the server's fake
identity provider (`IDENTITY_PROVIDER=fake` and a `NIN_INDEX_KEY`, see
`server/.env.example`), and also set `WIRE_DATABASE_URL` to the scratch database's
URL: the check promotes one fresh account to Owner there so it can issue an access
code, and does nothing else with the database. It uses a new NIN each run (a NIN
that has passed is taken for good). It cannot go through a payout verification
(no bank lookup locally), a photo upload (no photo store locally) or a paid order
(no payment locally), so those are covered by the widget tests and by the server's
own tests only.

**The chat wire check** (`test/wire/chat_wire_test.dart`) drives the real chat repository and socket: a
buyer asks about a product, the owner sees it (the buyer stays anonymous), answers, the buyer's socket
receives the answer, history catches up by sequence number, read marks clear the unread count and a stranger
gets 404. It also checks the owner's inbox notice (it carries the conversation id and fixed words, never the
buyer's text) and the moderation states: a rewrite offer sent by its id, a held message (pending for the sender
only) and a blocked one with a strike. It needs the same server setup and `WIRE_DATABASE_URL` as the selling
check (the fake identity provider) plus `TONE_PROVIDER=fake` (development only: the tone check goes by marker,
`[[mild]]` rewrite, `[[serious]]` block, `[[down]]` outage; it is used only with no `ANTHROPIC_API_KEY`, and
production refuses to start without that key). It inserts one active store and product directly in the scratch
database, because there is no photo store locally.

**The privacy wire check** (`test/wire/privacy_wire_test.dart`) runs the whole path against a real server: a wrong
password is refused, a deletion request gates the account (403 `deletion_pending`), cancelling restores it, a
data export is requested, built by the server's own job and downloaded, and a second request is the same file.
Then the person asks again, the check moves the deletion date into the past in the scratch database (standing in
for 30 days), and the server's job erases the account: the session ends, sign-in is refused and the number can
sign up again. The jobs run once a minute, so it takes about two minutes. It needs `WIRE_DATABASE_URL` as the
selling and chat checks do.

**The buying wire check** (`test/wire/buy_wire_test.dart`) goes as far as a local server allows: the
payment return page in the app config, an address, delivery options for an empty cart (the server refuses it
with `cart_empty`), orders, the inbox and push registration. Start the server with `PUBLIC_REDIRECT_URL` set.
A real checkout needs a payment provider and an active store, so it, the webview and push are not covered
end to end.

The check refuses any `WIRE_BASE_URL` whose host is not `localhost`,
`127.0.0.1` or `[::1]`: it signs people up and asks for SMS codes, so it must
never run against a shared, staging or live server. There is no override.

Each run creates test accounts and addresses in the scratch database and uses
fresh phone numbers, so it can be repeated against the same scratch database.
Run one check at a time: the code reader takes the latest code in the log.
The log file holds one-time codes, so keep it outside the repository and
delete it, and drop the scratch database, when finished.
