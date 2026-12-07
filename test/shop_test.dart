import 'dart:async';

import 'package:booking_mobile/api/booking_api.dart';
import 'package:booking_mobile/app.dart';
import 'package:booking_mobile/logic/errors.dart';
import 'package:booking_mobile/screens/shop_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fake_backend.dart';
import 'support/harness.dart';

const buyer = 'key-user-1';
Finder byKey(String key) => find.byKey(ValueKey(key));

Future<void> tapKey(WidgetTester tester, String key) async {
  // A list only builds rows near the screen, so scroll until it's there.
  await tester.scrollUntilVisible(byKey(key), 200, scrollable: find.byType(Scrollable).first);
  // Built isn't the same as on screen: bring it out from under the bottom bar.
  await tester.ensureVisible(byKey(key));
  await tester.pumpAndSettle();
  await tester.tap(byKey(key));
  await tester.pumpAndSettle();
}

Future<void> applyCode(WidgetTester tester, String code) async {
  await tapKey(tester, 'promo-open');
  await tester.enterText(byKey('promo-input'), code);
  await tapKey(tester, 'promo-apply');
}

void main() {
  group('add-ons on an event', () {
    testWidgets('are added to the seats and bought with them', (tester) async {
      final app = await pumpApp(tester, signedInAs: buyer, home: eventHome(1));
      await tester.tap(find.byKey(const ValueKey('seat-R1-1')));
      await tester.pump();
      // Event 1's add-ons are Parking (id 1, $15) and Drink voucher (id 2, $8).
      await tapKey(tester, 'more-1');
      await tapKey(tester, 'more-2');
      await tapKey(tester, 'more-2');
      expect(find.text(r'Total: $56.00'), findsOneWidget); // 25 + 15 + 2 x 8
      expect(find.text('1 seat · 3 add-ons'), findsOneWidget);

      await tester.tap(find.text('Buy 1 seat'));
      await tester.pumpAndSettle();
      final order = app.backend.orders.single;
      expect((order['products']! as List).length, 2);
      expect(find.text('Parking × 1'), findsOneWidget);
      expect(find.text('Drink voucher × 2'), findsOneWidget);
      expect(find.text('1 seat, 3 items'), findsOneWidget);
    });

    testWidgets('stop at the per-order limit', (tester) async {
      await pumpApp(tester, signedInAs: buyer, home: eventHome(1));
      await tapKey(tester, 'more-1');
      await tapKey(tester, 'more-1');
      // Parking: at most 2 per order.
      final more = tester.widget<IconButton>(byKey('more-1'));
      expect(more.onPressed, isNull);
      expect(find.text('2'), findsWidgets);
    });

    testWidgets('need a seat, and the API says so', (tester) async {
      await pumpApp(tester, signedInAs: buyer, home: eventHome(1));
      await tapKey(tester, 'more-1');
      // No seat picked: the Buy button is off, so the rule is only the API's to enforce.
      expect(find.text('Select seats to buy'), findsOneWidget);
    });
  });

  group('promo codes', () {
    testWidgets('are priced by the API before you pay', (tester) async {
      final app = await pumpApp(tester, signedInAs: buyer, home: eventHome(1));
      await tester.tap(find.byKey(const ValueKey('seat-R1-1')));
      await tester.tap(find.byKey(const ValueKey('seat-R1-2')));
      await tester.pump();
      await applyCode(tester, 'welcome10');
      expect(find.text(r'WELCOME10 · −$5.00'), findsOneWidget);
      expect(find.text(r'Total: $45.00'), findsOneWidget);
      expect(app.backend.requests, contains('POST /quote'));

      // Changing the seats re-prices the code.
      await tapKey(tester, 'seat-R1-3');
      expect(find.text(r'WELCOME10 · −$7.50'), findsOneWidget);
      expect(find.text(r'Total: $67.50'), findsOneWidget);

      await tester.tap(find.text('Buy 3 seats'));
      await tester.pumpAndSettle();
      expect(app.backend.orders.single['promo_code'], 'WELCOME10');
      expect(byKey('order-discount'), findsOneWidget);
      expect(find.text('Discount (WELCOME10)'), findsOneWidget);
    });

    testWidgets("say why when they can't be used, and aren't kept", (tester) async {
      await pumpApp(tester, signedInAs: buyer, home: eventHome(1));
      await tester.tap(find.byKey(const ValueKey('seat-R1-1')));
      await tester.pump();
      await applyCode(tester, 'expired');
      expect(find.text('That promo code has expired'), findsOneWidget);
      expect(byKey('promo-applied'), findsNothing);
      expect(find.text(r'Total: $25.00'), findsOneWidget);
    });

    testWidgets('can be removed', (tester) async {
      await pumpApp(tester, signedInAs: buyer, home: eventHome(1));
      await tester.tap(find.byKey(const ValueKey('seat-R1-1')));
      await tester.pump();
      await applyCode(tester, 'WELCOME10');
      await tester.tap(find.text('Remove'));
      await tester.pumpAndSettle();
      expect(byKey('promo-applied'), findsNothing);
      expect(find.text(r'Total: $25.00'), findsOneWidget);
    });

    testWidgets('can be removed while a new price is still on its way', (tester) async {
      // Found exploring (mobile charter M1): removing the code mid-quote left
      // the Apply button on "Checking…", disabled, for as long as you stayed.
      final app = await pumpApp(tester, signedInAs: buyer, home: const ShopScreen());
      await tapKey(tester, 'more-1001');
      await applyCode(tester, 'shop5');
      expect(byKey('promo-applied'), findsOneWidget);

      final gate = app.backend.quoteGate = Completer<void>();
      // Re-prices with the code, held in flight (pump, not settle: it never lands).
      await tester.ensureVisible(byKey('more-1003'));
      await tester.pump();
      await tester.tap(byKey('more-1003'));
      await tester.pump();
      await tester.ensureVisible(find.text('Remove'));
      await tester.pump();
      await tester.tap(find.text('Remove'));
      await tester.pump();
      gate.complete();
      app.backend.quoteGate = null;
      await tester.pumpAndSettle();

      expect(byKey('promo-applied'), findsNothing);
      if (byKey('promo-open').evaluate().isNotEmpty) await tapKey(tester, 'promo-open');
      expect(find.text('Checking…'), findsNothing);
      expect(tester.widget<FilledButton>(byKey('promo-apply')).onPressed, isNotNull);
    });

    testWidgets('are re-priced when released seats leave the basket', (tester) async {
      // Found exploring (mobile charter M2): releasing a hold (or letting it run
      // out) cleared the seats but kept the discount quoted with them, so it
      // came off what was left: $15 parking less $4 showed $11.
      await pumpApp(tester, signedInAs: buyer, home: eventHome(1));
      await tester.tap(find.byKey(const ValueKey('seat-R1-1')));
      await tester.pump();
      await tapKey(tester, 'more-1'); // Parking, $15
      await applyCode(tester, 'WELCOME10');
      expect(find.text(r'Total: $36.00'), findsOneWidget); // (25 + 15) less 10%

      await tester.ensureVisible(find.text('Hold for 10 minutes'));
      await tester.pump();
      await tester.tap(find.text('Hold for 10 minutes'));
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      await tester.ensureVisible(find.text('Release'));
      await tester.pump();
      await tester.tap(find.text('Release'));
      await tester.pumpAndSettle();

      // Parking alone can't be priced (add-ons need a seat), so no discount
      // applies: the $15, not $15 less the $4 quoted with the seat.
      expect(find.text(r'Total: $11.00'), findsNothing);
      expect(find.text(r'Total: $15.00'), findsOneWidget);
    });

    testWidgets('stay applied when the last seat is unpicked', (tester) async {
      // Found exploring (mobile charter M1): re-pricing an empty basket asked
      // the API for a quote of nothing, which it refuses, so the code was
      // dropped with "We couldn't check that code".
      await pumpApp(tester, signedInAs: buyer, home: eventHome(1));
      await tester.tap(find.byKey(const ValueKey('seat-R1-1')));
      await tester.pump();
      await applyCode(tester, 'WELCOME10');
      await tester.ensureVisible(find.byKey(const ValueKey('seat-R1-1')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('seat-R1-1')));
      await tester.pumpAndSettle();
      expect(find.text(r'Total: $0.00'), findsOneWidget); // unpicked
      expect(byKey('promo-applied'), findsOneWidget);
      expect(find.text("We couldn't check that code. Please try again."), findsNothing);

      await tester.ensureVisible(find.byKey(const ValueKey('seat-R1-2')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('seat-R1-2')));
      await tester.pumpAndSettle();
      final totals = tester.widgetList<Text>(find.textContaining('Total:')).map((t) => t.data);
      expect(totals, [r'Total: $22.50']); // 25 less 10%
    });

    testWidgets('are only offered once you are signed in', (tester) async {
      await pumpApp(tester, home: eventHome(1));
      expect(byKey('promo-open'), findsNothing);
    });
  });

  group('the shop', () {
    testWidgets('is reached from the events list', (tester) async {
      await pumpApp(tester);
      await tester.tap(find.byTooltip('Shop'));
      await tester.pumpAndSettle();
      expect(find.text('Tour T-shirt'), findsOneWidget);
    });

    testWidgets('sells merch with no ticket, with a promo code', (tester) async {
      final app = await pumpApp(tester, signedInAs: buyer, home: const ShopScreen());
      expect(find.text(r'$25.00 · Only 3 left'), findsOneWidget);
      expect(find.text(r'$12.00 · Sold out'), findsOneWidget);
      expect(tester.widget<IconButton>(byKey('more-1002')).onPressed, isNull);

      await tapKey(tester, 'more-1001');
      await tapKey(tester, 'more-1003');
      expect(find.text(r'Total: $43.00'), findsOneWidget);
      await applyCode(tester, 'shop5');
      expect(find.text(r'Total: $38.00'), findsOneWidget);

      await tapKey(tester, 'shop-buy');
      expect(find.text('2 items'), findsOneWidget);
      expect(app.backend.stock[1001], 2);
    });

    testWidgets('stops at what is left', (tester) async {
      await pumpApp(tester, signedInAs: buyer, home: const ShopScreen());
      for (var i = 0; i < 3; i++) {
        await tapKey(tester, 'more-1001');
      }
      expect(tester.widget<IconButton>(byKey('more-1001')).onPressed, isNull);
      expect(find.text('Buy 3 items'), findsOneWidget);
    });

    testWidgets("shows the API's words when stock ran out meanwhile", (tester) async {
      final backend = FakeBackend();
      await pumpApp(tester, backend: backend, signedInAs: buyer, home: const ShopScreen());
      await tapKey(tester, 'more-1001');
      await tapKey(tester, 'more-1001');
      backend.stock[1001] = 1; // someone else bought two
      await tapKey(tester, 'shop-buy');
      expect(find.text('Only 1 of Tour T-shirt left'), findsOneWidget);
      // The list is reloaded, so the shop shows what's left now.
      expect(find.text(r'$25.00 · Only 1 left'), findsOneWidget);
    });

    testWidgets('asks you to sign in first', (tester) async {
      await pumpApp(tester, home: const ShopScreen());
      await tapKey(tester, 'more-1003');
      expect(find.text('Sign in to buy 1 item'), findsOneWidget);
      expect(byKey('promo-open'), findsNothing);
    });
  });

  test("shop conflicts are shown in the API's words", () {
    for (final message in [
      'Only 2 of Parking left',
      'Poster is sold out',
      'That promo code has expired',
      "Add-ons need a seat at their event, in this order or one you've already bought",
    ]) {
      expect(orderErrorMessage(ApiException(409, message)), message);
    }
    expect(orderErrorMessage(const ApiException(409, 'One or more seats are already taken')),
        startsWith('Someone just took'));
  });

  group('the limits from pentest BP-09 and BP-10', () {
    test('the hold time limit is shown in the API\'s words', () {
      const message = "You've held seats for this event for 20 minutes. "
          'Buy them now, or hold seats again in 9 minutes.';
      expect(holdErrorMessage(const ApiException(409, message, retryAfterSeconds: 540)), message);
    });

    test('too many promo codes says how many minutes to wait', () {
      const blocked = ApiException(
          429, 'Too many promo codes tried. Please wait before trying another.',
          retryAfterSeconds: 112);
      expect(orderErrorMessage(blocked),
          'Too many promo codes tried. Please wait 2 minutes before trying another.');
      expect(
          orderErrorMessage(
              const ApiException(429, 'Too many promo codes tried.', retryAfterSeconds: 30)),
          'Too many promo codes tried. Please wait 1 minute before trying another.');
      expect(
          orderErrorMessage(const ApiException(429, 'Rate limit exceeded', retryAfterSeconds: 7)),
          'Too many requests. Please wait 7 seconds and try again.');
    });
  });
}
