import 'package:booking_mobile/api/models.dart';
import 'package:booking_mobile/app.dart';
import 'package:booking_mobile/logic/errors.dart';
import 'package:booking_mobile/api/booking_api.dart';
import 'package:booking_mobile/screens/shop_screen.dart';
import 'package:booking_mobile/widgets/payment_fields.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fake_backend.dart';
import 'support/harness.dart';

const buyer = 'key-user-1';
Finder byKey(String key) => find.byKey(ValueKey(key));

Future<void> showKey(WidgetTester tester, String key) async {
  await tester.scrollUntilVisible(byKey(key), 200, scrollable: find.byType(Scrollable).first);
  await tester.ensureVisible(byKey(key));
  await tester.pumpAndSettle();
}

Future<void> type(WidgetTester tester, String key, String text) async {
  await showKey(tester, key);
  await tester.enterText(byKey(key), text);
  await tester.pump();
}

Future<void> fillCard(WidgetTester tester,
    {String number = '4242 4242 4242 4242', String expiry = '12/30', String cvc = '123'}) async {
  await type(tester, 'card-number', number);
  await type(tester, 'card-expiry', expiry);
  await type(tester, 'card-cvc', cvc);
}

FakeBackend checkoutOn() => FakeBackend()..setFlag('card_checkout', true);

bool buyEnabled(WidgetTester tester, String label) =>
    tester.widget<FilledButton>(find.widgetWithText(FilledButton, label)).onPressed != null;

void main() {
  group('card checkout off (as the API starts)', () {
    testWidgets('asks for no card, and orders go through as before', (tester) async {
      final app = await pumpApp(tester, signedInAs: buyer, home: eventHome(1));
      await tester.tap(byKey('seat-R1-1'));
      await tester.pumpAndSettle();
      expect(byKey('card-number'), findsNothing);
      await tester.tap(find.text('Buy 1 seat'));
      await tester.pumpAndSettle();
      expect(app.backend.orders.single.containsKey('payment'), isFalse);
      expect(byKey('order-payment'), findsNothing);
    });
  });

  group('card checkout on', () {
    testWidgets('waits for the card, then pays for the seat with it', (tester) async {
      final app =
          await pumpApp(tester, backend: checkoutOn(), signedInAs: buyer, home: eventHome(1));
      await tester.tap(byKey('seat-R1-1'));
      await tester.pumpAndSettle();
      expect(buyEnabled(tester, 'Buy 1 seat'), isFalse);
      expect(byKey('card-needed'), findsOneWidget);
      // Tickets aren't shipped: no address fields.
      await showKey(tester, 'card-number');
      expect(byKey('ship-line1'), findsNothing);
      expect(find.textContaining('Test cards only: use 4242 4242 4242 4242'), findsOneWidget);

      await fillCard(tester);
      expect(buyEnabled(tester, 'Buy 1 seat'), isTrue);
      await tester.tap(find.text('Buy 1 seat'));
      await tester.pumpAndSettle();
      expect(app.backend.orders.single['payment'], {'brand': 'visa', 'last4': '4242'});
      expect(find.text('Paid with Visa ending 4242'), findsOneWidget);
    });

    for (final (number, says) in [
      ('4000 0000 0000 0002', 'Your card was declined. Try another card.'),
      (
        '4000 0000 0000 0119',
        'The payment service had a problem and you were not charged. Please try again.'
      ),
      (
        '4111 1111 1111 1111',
        'This demo only takes test cards, such as 4242 4242 4242 4242. Never enter a real card.'
      ),
    ]) {
      testWidgets('says why $number is refused, and buys nothing', (tester) async {
        final app =
            await pumpApp(tester, backend: checkoutOn(), signedInAs: buyer, home: eventHome(1));
        await tester.tap(byKey('seat-R1-1'));
        await tester.pumpAndSettle();
        await fillCard(tester, number: number);
        await tester.tap(find.text('Buy 1 seat'));
        await tester.pumpAndSettle();
        expect(find.text(says), findsOneWidget);
        expect(app.backend.orders, isEmpty);
      });
    }

    testWidgets('ships merch to the address given', (tester) async {
      final app =
          await pumpApp(tester, backend: checkoutOn(), signedInAs: buyer, home: const ShopScreen());
      await showKey(tester, 'more-1001');
      await tester.tap(byKey('more-1001'));
      await tester.pumpAndSettle();
      await fillCard(tester);
      expect(tester.widget<FilledButton>(byKey('shop-buy')).onPressed, isNull); // no address yet
      await type(tester, 'ship-name', 'Ada Lovelace');
      await type(tester, 'ship-line1', '1 Main St');
      await type(tester, 'ship-city', 'Eagle Mountain');
      await type(tester, 'ship-zip', '84005');
      // Pick the state the way the field reports it: the menu builds only
      // the rows on screen, and UT is far down a list of 56.
      await showKey(tester, 'ship-state');
      tester.widget<DropdownButtonFormField<String>>(byKey('ship-state')).onChanged!('UT');
      await tester.pumpAndSettle();
      expect(tester.widget<FilledButton>(byKey('shop-buy')).onPressed, isNotNull);
      await tester.tap(byKey('shop-buy'));
      await tester.pumpAndSettle();

      final shipped = app.backend.orders.single['shipping_address']! as Map;
      expect(shipped['state'], 'UT');
      expect(
          find.text('Ships to Ada Lovelace\n1 Main St\nEagle Mountain, UT 84005'), findsOneWidget);
    });

    testWidgets('sends the card with the order only, never with a quote', (tester) async {
      final app =
          await pumpApp(tester, backend: checkoutOn(), signedInAs: buyer, home: eventHome(1));
      await tester.tap(byKey('seat-R1-1'));
      await tester.pumpAndSettle();
      await fillCard(tester);
      await showKey(tester, 'promo-open');
      await tester.tap(byKey('promo-open'));
      await tester.pumpAndSettle();
      await tester.enterText(byKey('promo-input'), 'welcome10');
      await showKey(tester, 'promo-apply');
      await tester.tap(byKey('promo-apply'));
      await tester.pumpAndSettle();
      expect(app.backend.requests, contains('POST /quote'));
      // The quote went through: the fake refuses one that carries a card.
      expect(find.textContaining('WELCOME10'), findsWidgets);
    });
  });

  group('the card form', () {
    test('reads the card the way the API takes it', () {
      final form = CardCheckoutForm();
      form.number.text = '4242-4242 4242-4242';
      form.expiry.text = '1/2031';
      form.cvc.text = '123';
      final card = form.card!;
      expect((card.number, card.expMonth, card.expYear, card.cvc),
          ('4242424242424242', 1, 2031, '123'));
      form.expiry.text = '13/30';
      expect(form.card, isNull);
      form.dispose();
    });

    test('needs an address only when something ships', () {
      final form = CardCheckoutForm()
        ..number.text = '4242424242424242'
        ..expiry.text = '12/30'
        ..cvc.text = '123';
      expect(form.ready(ships: false), isTrue);
      expect(form.ready(ships: true), isFalse);
      form
        ..name.text = 'Ada'
        ..line1.text = '1 Main St'
        ..city.text = 'Eagle Mountain'
        ..zip.text = '8400'
        ..state = 'UT';
      expect(form.ready(ships: true), isFalse); // a ZIP has 5 digits
      form.zip.text = '84005';
      expect(form.ready(ships: true), isTrue);
      form.dispose();
    });

    test('never prints the card number', () {
      const card = CardDetails(number: '4242424242424242', expMonth: 12, expYear: 2030, cvc: '123');
      expect('$card', 'CardDetails(****4242)');
    });
  });

  group('messages', () {
    test('card refusals use the API words', () {
      expect(
          orderErrorMessage(const ApiException(402, 'Your card was declined. Try another card.')),
          'Your card was declined. Try another card.');
      expect(
        orderErrorMessage(const ApiException(
            429, 'Too many cards were refused. Please wait before trying another.',
            retryAfterSeconds: 900)),
        'Too many cards were refused. Please wait 15 minutes before trying again.',
      );
    });
  });
}
