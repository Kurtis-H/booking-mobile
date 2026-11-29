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
  await tester.scrollUntilVisible(byKey(key), 200, scrollable: find.byType(Scrollable).first);
  await tester.ensureVisible(byKey(key));
  await tester.pumpAndSettle();
  await tester.tap(byKey(key));
  await tester.pumpAndSettle();
}

void main() {
  group('feature flags', () {
    testWidgets('everything on: the shop, add-ons and promo codes are offered', (tester) async {
      await pumpApp(tester, signedInAs: buyer, home: eventHome(1));
      await tester.tap(byKey('seat-R1-1'));
      await tester.pumpAndSettle();
      expect(byKey('more-1'), findsOneWidget);
      expect(byKey('promo-open'), findsOneWidget);
    });

    testWidgets('shop off: no Shop button and no add-ons, but seats still sell', (tester) async {
      final backend = FakeBackend()..setFlag('shop', false);
      final app = await pumpApp(tester, backend: backend, signedInAs: buyer);
      expect(find.byTooltip('Shop'), findsNothing);

      await tester.pumpWidget(BookingApp(session: app.session, home: eventHome(1)));
      await tester.pumpAndSettle();
      expect(byKey('more-1'), findsNothing);
      await tester.tap(byKey('seat-R1-1'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Buy 1 seat'));
      await tester.pumpAndSettle();
      expect(backend.orders.single['products'], isEmpty);
    });

    testWidgets('shop off: opening the shop says it is closed', (tester) async {
      final backend = FakeBackend()..setFlag('shop', false);
      final app = await pumpApp(tester, backend: backend);
      await tester.pumpWidget(BookingApp(session: app.session, home: const ShopScreen()));
      await tester.pumpAndSettle();
      expect(byKey('shop-closed'), findsOneWidget);
      expect(find.text('Tour T-shirt'), findsNothing);
    });

    testWidgets('promo codes off: no code field', (tester) async {
      final backend = FakeBackend()..setFlag('promo_codes', false);
      await pumpApp(tester, backend: backend, signedInAs: buyer, home: eventHome(1));
      await tester.tap(byKey('seat-R1-1'));
      await tester.pumpAndSettle();
      expect(byKey('promo-open'), findsNothing);
      expect(byKey('more-1'), findsOneWidget);
    });

    testWidgets('a rollout answers per buyer, and signing in asks again', (tester) async {
      final backend = FakeBackend()..setFlag('shop', true, onlyFor: {buyer});
      final app = await pumpApp(tester, backend: backend);
      expect(find.byTooltip('Shop'), findsNothing); // a visitor: not in the rollout

      await app.session.signIn(buyer);
      await tester.pumpAndSettle();
      expect(find.byTooltip('Shop'), findsOneWidget);

      app.session.signOut();
      await tester.pumpAndSettle();
      expect(find.byTooltip('Shop'), findsNothing);

      await app.session.signIn('key-user-2'); // not in the rollout either
      await tester.pumpAndSettle();
      expect(find.byTooltip('Shop'), findsNothing);
    });

    testWidgets('switched off mid-order: says so, catches up, and the seat still sells',
        (tester) async {
      final app = await pumpApp(tester, signedInAs: buyer, home: eventHome(1));
      await tester.tap(byKey('seat-R1-1'));
      await tester.pumpAndSettle();
      await tapKey(tester, 'more-1');
      app.backend.setFlag('shop', false); // switched off while choosing

      await tester.tap(find.text('Buy 1 seat'));
      await tester.pumpAndSettle();
      expect(app.backend.orders, isEmpty);
      expect(find.textContaining('The shop has closed for now'), findsOneWidget);
      expect(byKey('more-1'), findsNothing);
      expect(find.textContaining('add-on'), findsNothing); // out of the summary too

      await tester.tap(find.text('Buy 1 seat'));
      await tester.pumpAndSettle();
      expect(app.backend.orders.single['products'], isEmpty);
    });

    test('a 403 gets words a buyer can act on', () {
      expect(
        orderErrorMessage(const ApiException(
            403, "Using promo codes isn't available to you yet")),
        "Promo codes can't be used right now. Remove the code to place your order.",
      );
      expect(
        orderErrorMessage(const ApiException(
            403, "Buying products (merch and event add-ons) isn't available to you yet")),
        startsWith('The shop has closed for now'),
      );
    });
  });
}
