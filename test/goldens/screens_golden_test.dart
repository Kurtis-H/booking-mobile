import 'package:booking_mobile/app.dart';
import 'package:booking_mobile/screens/event_screen.dart' show clockNow;
import 'package:booking_mobile/screens/order_screen.dart';
import 'package:booking_mobile/screens/orders_screen.dart';
import 'package:booking_mobile/screens/shop_screen.dart';
import 'package:booking_mobile/screens/sign_in_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/fake_backend.dart';
import '../support/harness.dart';

/// Every key screen on a phone-sized view (412x915 at 2x), compared with an
/// approved screenshot. The data is fixed (FakeBackend.showcase), so only a
/// change to the app can change a screenshot.
void phone(WidgetTester tester) {
  tester.view.physicalSize = const Size(412 * 2, 915 * 2);
  tester.view.devicePixelRatio = 2;
  addTearDown(tester.view.reset);
}

Future<void> shot(String name) =>
    expectLater(find.byType(MaterialApp), matchesGoldenFile('images/$name.png'));

void main() {
  testWidgets('event list', (tester) async {
    phone(tester);
    await pumpApp(tester, backend: FakeBackend.showcase());
    await shot('event_list');
  });

  testWidgets('seat map with seats selected', (tester) async {
    phone(tester);
    await pumpApp(tester,
        backend: FakeBackend.showcase(), signedInAs: 'key-user-1', home: eventHome(1));
    for (final seat in ['B-3', 'B-4', 'B-5']) {
      await tester.tap(find.byKey(ValueKey('seat-$seat')));
    }
    await tester.pumpAndSettle();
    await shot('seat_map');
  });

  testWidgets('seats held for you', (tester) async {
    phone(tester);
    // A fixed clock, and a hold that ends 9:41 after it, so the countdown is stable.
    final now = DateTime.utc(2026, 11, 27, 17);
    clockNow = () => now;
    addTearDown(() => clockNow = DateTime.now);
    final backend = FakeBackend.showcase()..now = () => now;
    for (final label in ['B-3', 'B-4']) {
      backend.holdBehindTheScenes(
        backend.seatId(label),
        owner: 'key-user-1',
        until: now.add(const Duration(minutes: 9, seconds: 41)),
      );
    }
    // Open the event once signed in; a running countdown never "settles".
    final app = await pumpApp(tester, backend: backend, signedInAs: 'key-user-1');
    await tester.pumpWidget(BookingApp(session: app.session, home: eventHome(1)));
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    await shot('seat_map_held');
  });

  testWidgets('seat taken by someone else first', (tester) async {
    phone(tester);
    final backend = FakeBackend.showcase();
    final app =
        await pumpApp(tester, backend: backend, signedInAs: 'key-user-1', home: eventHome(1));
    await tester.tap(find.byKey(const ValueKey('seat-A-1')));
    await tester.pump();
    app.backend.sellBehindTheScenes(1);
    await tester.tap(find.text('Buy 1 seat'));
    await tester.pumpAndSettle();
    await shot('seat_taken');
  });

  testWidgets('sold-out event', (tester) async {
    phone(tester);
    await pumpApp(tester, backend: FakeBackend.showcase(), home: eventHome(4));
    await shot('sold_out');
  });

  testWidgets('order confirmation', (tester) async {
    phone(tester);
    await pumpApp(tester,
        backend: FakeBackend.showcase(), signedInAs: 'key-user-1', home: eventHome(1));
    for (final seat in ['B-3', 'B-4']) {
      await tester.tap(find.byKey(ValueKey('seat-$seat')));
    }
    await tester.pump();
    await tester.tap(find.text('Buy 2 seats'));
    await tester.pumpAndSettle();
    await shot('order_confirmation');
  });

  testWidgets('my orders', (tester) async {
    phone(tester);
    final backend = FakeBackend.showcase();
    final app =
        await pumpApp(tester, backend: backend, signedInAs: 'key-user-1', home: eventHome(1));
    await tester.tap(find.byKey(const ValueKey('seat-C-3')));
    await tester.pump();
    await tester.tap(find.text('Buy 1 seat'));
    await tester.pumpAndSettle();
    await tester.pumpWidget(BookingApp(session: app.session, home: const OrdersScreen()));
    await tester.pumpAndSettle();
    await shot('my_orders');
  });

  testWidgets('sign in', (tester) async {
    phone(tester);
    await pumpApp(tester, backend: FakeBackend.showcase(), home: const SignInScreen());
    await shot('sign_in');
  });

  testWidgets('create an account, with a password rule broken', (tester) async {
    phone(tester);
    await pumpApp(tester, backend: FakeBackend.showcase(), home: const SignUpScreen());
    await tester.enterText(find.byKey(const ValueKey('name-field')), 'Ada Lovelace');
    await tester.enterText(find.byKey(const ValueKey('email-field')), 'ada@example.test');
    await tester.enterText(find.byKey(const ValueKey('new-password-field')), 'short');
    await tester.tap(find.widgetWithText(FilledButton, 'Create account'));
    await tester.pumpAndSettle();
    await shot('create_account');
  });

  testWidgets('cancelling an order: the confirm dialog', (tester) async {
    phone(tester);
    final backend = FakeBackend.showcase();
    final order = await backend
        .api()
        .createOrder([backend.seatId('B-3'), backend.seatId('B-4')], 'key-user-1');
    await pumpApp(tester,
        backend: backend, signedInAs: 'key-user-1', home: OrderScreen(orderId: order.id));
    await tester.tap(find.byKey(const ValueKey('cancel-order')));
    await tester.pumpAndSettle();
    await shot('cancel_dialog');
  });

  testWidgets('a cancelled order', (tester) async {
    phone(tester);
    final now = DateTime.utc(2026, 11, 27, 16, 42);
    final backend = FakeBackend.showcase()..now = () => now;
    final api = backend.api();
    final order = await api.createOrder([backend.seatId('B-3')], 'key-user-1');
    await api.cancelOrder(order.id, 'key-user-1');
    await pumpApp(tester,
        backend: backend, signedInAs: 'key-user-1', home: OrderScreen(orderId: order.id));
    await shot('order_cancelled');
  });

  testWidgets('add-ons and a promo code on an event', (tester) async {
    phone(tester);
    await pumpApp(tester,
        backend: FakeBackend.showcase(), signedInAs: 'key-user-1', home: eventHome(1));
    for (final seat in ['B-3', 'B-4']) {
      await tester.tap(find.byKey(ValueKey('seat-$seat')));
    }
    await tester.pump();
    // The add-ons are below the venue; a list only builds rows near the screen.
    await tester.scrollUntilVisible(find.byKey(const ValueKey('more-1')), 300,
        scrollable: find.byType(Scrollable).first);
    await tester.tap(find.byKey(const ValueKey('more-1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('promo-open')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('promo-input')), 'welcome10');
    await tester.tap(find.byKey(const ValueKey('promo-apply')));
    await tester.pumpAndSettle();
    // Close the keyboard focus, so the screenshot has no cursor blinking.
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.ensureVisible(find.byKey(const ValueKey('promo-applied')));
    await tester.pumpAndSettle();
    await shot('event_add_ons');
  });

  testWidgets('shop', (tester) async {
    phone(tester);
    await pumpApp(tester,
        backend: FakeBackend.showcase(), signedInAs: 'key-user-1', home: const ShopScreen());
    await tester.tap(find.byKey(const ValueKey('more-1001')));
    await tester.pumpAndSettle();
    await shot('shop');
  });

  testWidgets('shop closed by a feature flag', (tester) async {
    phone(tester);
    await pumpApp(tester,
        backend: FakeBackend.showcase()..setFlag('shop', false),
        signedInAs: 'key-user-1',
        home: const ShopScreen());
    await shot('shop_closed');
  });
}
