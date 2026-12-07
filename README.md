# booking-mobile

[![CI](https://github.com/Kurtis-H/booking-mobile/actions/workflows/ci.yml/badge.svg)](https://github.com/Kurtis-H/booking-mobile/actions/workflows/ci.yml)

A Flutter (Android) app for buying event seats, built on the booking API from [api-performance-lab](https://github.com/Kurtis-H/api-performance-lab). It does the same job as the web app [booking-web](https://github.com/Kurtis-H/booking-web) (all but its help chat), and it is the mobile target for the Appium and Maestro side of my test framework comparison.

| Events | Seat map | Seat taken first | Order |
|---|---|---|---|
| ![Event list with a color band and date per event](test/goldens/images/event_list.png) | ![Theater seat map in sections, three seats selected and some sold](test/goldens/images/seat_map.png) | ![The seat map after someone else took a seat, with the message](test/goldens/images/seat_taken.png) | ![Order confirmation as a ticket](test/goldens/images/order_confirmation.png) |

These are the app's golden test images, so they always show the current build.

More screens, all golden images too:

| | | | |
|---|---|---|---|
| **Hold**<br>![Seats held for you, with the countdown](test/goldens/images/seat_map_held.png) | **Add-ons and promo**<br>![Parking and a drink added, with a promo code](test/goldens/images/event_add_ons.png) | **Shop**<br>![Merch in the basket](test/goldens/images/shop.png) | **Shop switched off**<br>![The shop closed by its feature flag](test/goldens/images/shop_closed.png) |
| **Sold out**<br>![An event with no seats left](test/goldens/images/sold_out.png) | **My orders**<br>![A buyer's orders](test/goldens/images/my_orders.png) | **Cancel**<br>![The confirm dialog before cancelling](test/goldens/images/cancel_dialog.png) | **Cancelled**<br>![A cancelled and refunded order](test/goldens/images/order_cancelled.png) |
| **Sign in**<br>![Sign in with an email and password](test/goldens/images/sign_in.png) | **Create an account**<br>![Creating an account, with the password rule broken](test/goldens/images/create_account.png) | **Plain venue**<br>![A venue with no sections](test/goldens/images/seat_map_plain.png) |  |

## What it does

* **Sign in with an email and password**, or create an account (name, email, a password of at least 12 characters, with the rule shown before you type). Sign-up emails a code, and the account is made when it's pasted in; the app says "Check your email" whether or not the email already has an account, so it can't be used to find out who has one (pentest BP-13). A wrong email and a wrong password get the same message, and too many attempts say when to try again. The session is kept in memory only, so it goes when the app closes, and signing out ends it on the server too. If the session ends elsewhere (it expires, or the password is changed), the app signs you out and the sign-in screen says why. Testers can still use an API key, behind "Use an API key instead (for testers)". Email fields offer the password manager (autofill hints).
* Browse upcoming events a page at a time, with seats left and sold-out events marked.
* Pick up to 10 seats on a seat map, see the total, and buy them (signing in first if needed).
* Hold your seats for 10 minutes while you decide, with a countdown and a Release button. A hold is picked up again when you reopen the event. Seats someone else holds show a clock and can't be picked, and when a hold runs out the app says so.
* Venues are laid out in sections (Orchestra, Mezzanine, Balcony), each a price tier with its own color, as on the website. Rows stay on one line and a wide section scrolls sideways, with the row letters pinned. Sold seats stay in place as darker seats marked with an X (not just a different color), so rows keep their shape.
* Add parking or drink vouchers to your seats, and buy merch from the Shop (the storefront icon) with no ticket. Steppers stop at each item's limit and at what's left. Signed in, apply a promo code: the API prices it before you pay, a code it refuses says why, and changing the seats re-prices it.
* **Pay by card** when the API's `card_checkout` flag is on: test cards only, from a fake processor, with a US shipping address when the order has merch. Declines, a wrong security code and an expired card each get their own message, and the card number is never shown back. Orders show the card's brand and last 4 digits.
* See your orders and open any of them. Each shows a reference such as `BK-7Q4M-2X9C` to quote to support, and any parking, merch or promo discount bought on the website.
* Cancel an order for a full refund, until 24 hours before its first event. The screen shows the deadline, and a confirm dialog says what happens (the refund, seats back on sale, can't be undone) before anything changes. Cancelled orders are marked in My orders; after the deadline the app points to support and the reference.
* Show event times as the venue sees them: "Thu, Jan 14, 2027, 7:00 PM MST", whatever zone the phone is in (`lib/logic/venue_time.dart`, with the US daylight saving rules written out and tested on both sides of each change).
* Handle what goes wrong on a phone: someone else buys your seat first (409), rate limits (429, using `Retry-After`), an expired session (401), missing events (404), and being offline. Every case has a clear message and a way forward.
* Never buy twice: every try of the same basket sends the same `Idempotency-Key` (`lib/logic/checkout_key.dart`), so a second tap on Buy after a lost answer gets the first order back instead of a second charge ([api-performance-lab docs/idempotency.md](https://github.com/Kurtis-H/api-performance-lab/blob/main/docs/idempotency.md)).
* **Buy while offline.** A checkout that can't reach the API is saved with its `Idempotency-Key` and placed when the API can be reached: tried every 15 seconds and from "Try now" on My orders, oldest first. Because the key stays the same, a try that did reach the API and only lost its answer gets that order back, not a second one. My orders says where each saved order stands: waiting, placed as order #, or not placed and why (sold out, a refused code). It gives up after 10 minutes, since the seats won't have been kept, so nobody is charged by surprise later. Card details are never saved on the phone, so a card checkout isn't queued and says to try again online. Signing out forgets saved orders, so they can never be placed for the next person to sign in (`lib/logic/pending_orders.dart`).
* Follows the API's feature flags: when the shop or promo codes are switched off, or rolled out to some buyers, the app hides them for buyers who don't have them, and explains if one is switched off mid-order.
* Accessible: each seat is announced as "Seat R2-5, $30.00" with its selected state, and tap targets and text contrast are checked by the tests.

## How it's tested

| Layer | Tool | What it checks |
|---|---|---|
| Unit | `flutter_test` | Seat selection rules, money and date formatting, error messages, the API client (status codes, `Retry-After`, bad bodies, network failures) |
| Widget | `flutter_test` + an in-memory fake API | Every screen through the whole app: paging, buying, losing a seat to another buyer, rate limits, offline and retry. Sign-in: both fields required, the same message for a wrong password and an unknown email, the lock message, email case and spaces, sign-out ending the session on the server, creating an account (rule broken, then made), a taken email, a session ended elsewhere, API keys |
| Golden | `matchesGoldenFile`, with the real fonts | Every key screen on a phone-sized view, and the seat map plain and in sections, pixel for pixel. Fixed data (`FakeBackend.showcase`) keeps them stable |
| Accessibility | `meetsGuideline`, semantics matchers | Screen-reader labels and states, 48dp tap targets, WCAG text contrast |
| Integration | `integration_test` on an Android emulator | The real app against the **real** API and Postgres, including a seat sold to someone else mid-purchase |
| End to end | Maestro on the same emulator | Black-box flows a tester would write: buy seats (signing in with the demo account), sign-in errors (empty fields, a wrong password, an unknown API key), the 10-seat limit |
| Release build | `flutter_test` on the Android config, plus CI checks on the release APK | Release builds allow no plain HTTP and keep no backups. CI checks that a release build without a key fails, and that the release APK isn't debug-signed and doesn't contain the demo key, email or password |
| Consumer contract | Pact (V4 file format) | What this app needs from the API: 36 interactions checked against the app's own client, including sign-in, sign-up and its confirmation, sign-out and an ended session. The API's CI replays them against the real API |

Unit and widget tests need at least 80% line coverage (`tool/check_coverage.dart`).

The fake API in `test/support/fake_backend.dart` follows the real API's rules (401, 404, 409), so widget tests are fast and offline, while the emulator job proves the app works against the real thing.

Seats carry a semantics `identifier` (`seat-R1-1`), which Android exposes as a resource id, so Maestro and Appium can find them without relying on on-screen text.

## Run it

You need Flutter (stable) and, for the emulator tests, the booking API running on your machine (from api-performance-lab: `scripts/serve.sh`).

```bash
flutter pub get
flutter test                       # unit, widget, golden and accessibility tests
flutter run --dart-define=API_URL=http://10.0.2.2:8000     # Android emulator -> your machine
flutter test integration_test --dart-define=API_URL=http://10.0.2.2:8000
maestro test .maestro              # with the app installed on the emulator
```

Sign in as `user1@example.test` to `user200@example.test` with the password `booking-demo-password`, or tap "Use the demo account" (debug and profile builds only). Testers can open "Use an API key instead" and use `key-user-1` to `key-user-200`. All of these are public test data.

### Release builds

A release build needs a signing key, and there is no fallback to the debug key. Create one once and keep it out of git (`key.properties`, `*.jks` and `*.keystore` are already ignored):

```bash
keytool -genkeypair -keystore android/app/release.jks -alias release -keyalg RSA -keysize 2048 -validity 10000
cat > android/key.properties <<EOF
storePassword=<the store password>
keyPassword=<the key password>
keyAlias=release
storeFile=release.jks
EOF
flutter build apk --release --dart-define=API_URL=https://<your API>
```

Release builds only talk HTTPS, so `API_URL` must be an `https://` address. Plain HTTP to the emulator host and localhost is allowed in debug and profile builds only.

## CI

Every push and pull request runs:

* **Analyze, unit, widget and golden tests:** `dart format` check, `flutter analyze`, tests with the coverage gate (including the consumer contract, which must match the committed `pacts/` file), and a self-test of the integration-run script with fake `flutter` and `adb` commands
* **Build the Android app:** a debug APK, then the release checks. A release build without a key must fail, and a release APK built with a throwaway key must be signed with that key and must not contain the demo key
* **Integration tests and Maestro on an emulator:** starts Postgres and the booking API, boots an Android 14 emulator, runs `integration_test` through [`tool/run_integration_tests.sh`](tool/run_integration_tests.sh), then installs the APK and runs every Maestro flow
* **Release size and cold start** (on main, weekly and on demand; it's a benchmark against booking-rn, not a check on each change): a release APK for x86_64 only, timed over ten cold starts with Android's own `am start -W` (the median is the number to compare) ([`tool/measure_startup.sh`](tool/measure_startup.sh)), on the same emulator settings as [booking-rn](https://github.com/Kurtis-H/booking-rn), the React Native version, so the two compare fairly ([the comparison](https://github.com/Kurtis-H/booking-rn#compared-with-the-flutter-app))
* **CodeQL** for the workflows (CodeQL doesn't analyze Dart), and Dependabot for pub, Gradle and Actions

Gradle's dependencies and a booted emulator snapshot are cached between runs, and a newer push to a pull request cancels its older run.

## How this was built

I wrote this without a local Flutter SDK, so GitHub Actions did the compiling: a one-off bootstrap workflow ran `flutter create` for the Android project, upgraded dependencies, generated the golden image and formatted the code, then committed the results back to the branch. Every later change was checked by CI on the pull request.

## Golden tests

`test/goldens/` compares 14 screens and states, and 2 seat-map states, with approved images, rendered with Inter and Material Icons. Flutter tests draw text as blocks by default, which would hide any change to type, so `flutter_test_config.dart` loads the real fonts for that folder. Flutter is pinned (3.50.1) in CI, because goldens are only comparable on one version.

To change the look on purpose, run the CI workflow by hand with "Make new golden screenshots" ticked. It also regenerates the consumer contract, uploads both as an artifact and prints them to the log. Review the images and commit them.

The first goldens of the redesign found a real bug: after someone else took seat A-1, the app hid it, so row A shifted and no longer lined up with the rows behind it. Sold seats are now drawn in place.

## Consumer contract

[`test/contract/booking_api_contract_test.dart`](test/contract/booking_api_contract_test.dart) runs the app's own `BookingApi` against a stub for each call the app makes. It checks the exact request sent (method, path, query, headers, body) and that the response parses, then writes [`pacts/booking-mobile-booking-api.json`](pacts/booking-mobile-booking-api.json). [api-performance-lab](https://github.com/Kurtis-H/api-performance-lab) replays that file against the real API with Pact's official verifier on every API change.

* **Why not a Pact library for Dart?** `pact_dart` pins `http ^0.13` (this app uses `^1.2`), hasn't had a release in 19 months, and can't inject ids from provider states. So [`pact_writer.dart`](test/contract/pact_writer.dart) writes the standard Pact V4 file itself. The official verifier would reject a malformed file, so the API's job checks the format too.
* **Consumer-specific on purpose.** This app shows `#<seat id>` when an order item has no label, so its contract doesn't require `label`. booking-web's does. If the API stopped sending labels, booking-web's contract would fail and this one would pass.
* CI fails if the committed contract is out of date.

## When an emulator run gets stuck

Very rarely (once in 42 CI runs so far), an integration test on the CI emulator hangs instead of failing: [#14](https://github.com/Kurtis-H/booking-mobile/issues/14). So:

* Each integration test marks the step it's on, and a [watchdog](integration_test/support/watchdog.dart) logs a `WATCHDOG:` line to logcat if one step takes over 60 s, with the frame scheduler's state.
* The run script watches logcat for that line. It then saves a screenshot, frame stats, a thread dump and logcat into `diagnostics/` while the emulator is still stuck, prints a summary in the job log, and retries once. A run with a real test failure is never retried.

## Planted bug for test-sensitivity runs

[framework-showdown](https://github.com/Kurtis-H/framework-showdown) needs to prove its suites can fail. Building with `--dart-define=PLANTED_BUG=total` switches on one bug in [`lib/logic/planted_bug.dart`](lib/logic/planted_bug.dart): the order total counts only the first seat. It's off unless set at build time.

## Security

[mobile-security-lab](https://github.com/Kurtis-H/mobile-security-lab) scans every build of the release APK with MobSF and checks its findings. All five are fixed here: release signing (MS-01), plain HTTP in release builds (MS-02), the demo key in the release binary (MS-03), backups (MS-04), and installing on Android versions that no longer get security updates (MS-05): the app now needs Android 10 or later.

## Known gaps

* Android only for now. Adding iOS means generating the iOS project and running the emulator job on a macOS runner (free for public repos), plus an iOS simulator for Maestro.
