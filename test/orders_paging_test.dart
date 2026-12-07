import 'package:booking_mobile/screens/orders_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fake_backend.dart';
import 'support/harness.dart';

const buyer = 'key-user-1';

/// [count] past orders for [owner], oldest first, as the API would store them.
void seedOrders(FakeBackend backend, String owner, int count) {
  for (var i = 0; i < count; i++) {
    final id = backend.orders.length + 1;
    backend.orders.add({
      'id': id,
      'reference': FakeBackend.referenceFor(id),
      'owner': owner,
      'status': 'paid',
      'refund_cents': 0,
      'products': <Object>[],
      'discount_cents': 0,
      'total_cents': 2500,
      'created_at': DateTime.utc(2026, 1, 1).add(Duration(days: i)).toIso8601String(),
      'items': [
        {'seat_id': 100000 + id, 'label': 'R1-1', 'price_cents': 2500},
      ],
    });
  }
}

void main() {
  // Found exploring (mobile charter M3): the list asked for 50 orders once and
  // stopped, so anyone with more couldn't see, or cancel, their older ones.
  testWidgets('every order can be reached, not just the newest 50', (tester) async {
    final backend = FakeBackend();
    seedOrders(backend, buyer, 55);
    await pumpApp(tester, backend: backend, signedInAs: buyer, home: const OrdersScreen());
    await tester.pumpAndSettle();

    final list = find.byType(Scrollable).last;
    await tester.scrollUntilVisible(find.byKey(const ValueKey('orders-more')), 400,
        scrollable: list);
    await tester.tap(find.byKey(const ValueKey('orders-more')));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Order #1'), 400, scrollable: list);
    expect(find.text('Order #1'), findsOneWidget);
    // Each order once: the second page continues the first.
    expect(backend.orders.length, 55);
  });

  testWidgets('offers no more when every order is shown', (tester) async {
    final backend = FakeBackend();
    seedOrders(backend, buyer, 3);
    await pumpApp(tester, backend: backend, signedInAs: buyer, home: const OrdersScreen());
    await tester.pumpAndSettle();
    expect(find.text('Order #1'), findsOneWidget);
    expect(find.byKey(const ValueKey('orders-more')), findsNothing);
  });
}
