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

/// A screen tall enough that the whole page is built, so "not shown" means
/// not there at all rather than not scrolled to yet.
void tall(WidgetTester tester) {
  tester.view.physicalSize = const Size(412 * 2, 3000 * 2);
  tester.view.devicePixelRatio = 2;
  addTearDown(tester.view.reset);
}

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
      tall(tester);
      await pumpApp(tester, signedInAs: buyer, home: eventHome(1));
      await tester.tap(byKey('seat-R1-1'));
      await tester.pumpAndSettle();
      expect(byKey('more-1'), findsOneWidget);
      expect(byKey('promo-open'), findsOneWidget);
    });

    testWidgets('shop off: no Shop button and no add-ons, but seats still sell', (tester) async {
      tall(tester);
      final backend = FakeBackend()..setFlag('shop', false);
      await pumpApp(tester, backend: backend, signedInAs: buyer, home: eventHome(1));
      expect(byKey('more-1'), findsNothing);
      await tester.tap(byKey('seat-R1-1'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Buy 1 seat'));
      await tester.pumpAndSettle();
      expect(backend.orders.single['products'], isEmpty);
    });

    testWidgets('shop off: the events list has no Shop button', (tester) async {
      await pumpApp(tester, backend: FakeBackend()..setFlag('shop', false), signedInAs: buyer);
      expect(find.byTooltip('Shop'), findsNothing);
      expect(find.byTooltip('My orders'), findsOneWidget);
    });

    testWidgets('shop off: opening the shop says it is closed', (tester) async {
      final backend = FakeBackend()..setFlag('shop', false);
      await pumpApp(tester, backend: backend, home: const ShopScreen());
      expect(byKey('shop-closed'), findsOneWidget);
      expect(find.text('Tour T-shirt'), findsNothing);
    });

    testWidgets('promo codes off: no code field', (tester) async {
      tall(tester);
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

      await app.session.signInWithKey(buyer);
      await tester.pumpAndSettle();
      expect(find.byTooltip('Shop'), findsOneWidget);

      app.session.signOut();
      await tester.pumpAndSettle();
      expect(find.byTooltip('Shop'), findsNothing);

      await app.session.signInWithKey('key-user-2'); // not in the rollout either
      await tester.pumpAndSettle();
      expect(find.byTooltip('Shop'), findsNothing);
    });

    testWidgets('switched off mid-order: says so, catches up, and the seat still sells',
        (tester) async {
      tall(tester);
      final app = await pumpApp(tester, signedInAs: buyer, home: eventHome(1));
      await tester.tap(byKey('seat-R1-1'));
      await tester.pumpAndSettle();
      await tapKey(tester, 'more-1');
      expect(find.text('1 seat · 1 add-on'), findsOneWidget);
      app.backend.setFlag('shop', false); // switched off while choosing

      await tester.tap(find.text('Buy 1 seat'));
      await tester.pumpAndSettle();
      expect(app.backend.orders, isEmpty);
      expect(find.textContaining('The shop has closed for now'), findsOneWidget);
      expect(byKey('more-1'), findsNothing);
      // Out of the summary too: it was "1 seat · 1 add-on".
      expect(find.text('1 seat · 1 add-on'), findsNothing);

      await tester.tap(find.text('Buy 1 seat'));
      await tester.pumpAndSettle();
      expect(app.backend.orders.single['products'], isEmpty);
    });

    test('a 403 gets words a buyer can act on', () {
      expect(
        orderErrorMessage(const ApiException(403, "Using promo codes isn't available to you yet")),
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
