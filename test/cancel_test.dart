import 'package:booking_mobile/api/models.dart';
import 'package:booking_mobile/logic/clock.dart';
import 'package:booking_mobile/screens/order_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fake_backend.dart';
import 'support/harness.dart';

const buyer = 'key-user-1';

/// The order screen for a fresh order of these seats.
Future<({FakeBackend backend, int orderId})> openOrder(
  WidgetTester tester,
  List<int> seatIds, {
  FakeBackend? backend,
}) async {
  final fake = backend ?? FakeBackend();
  final order = await fake.api().createOrder(seatIds, buyer);
  await pumpApp(tester, backend: fake, signedInAs: buyer, home: OrderScreen(orderId: order.id));
  return (backend: fake, orderId: order.id);
}

void main() {
  tearDown(() => clockNow = DateTime.now);

  testWidgets('shows the reference to quote to support', (tester) async {
    await openOrder(tester, [1]);
    expect(find.byKey(const ValueKey('order-reference')), findsOneWidget);
    expect(find.text(FakeBackend.referenceFor(1)), findsOneWidget);
    expect(find.text('Quote this if you contact support.'), findsOneWidget);
  });

  testWidgets('asks first, then refunds and puts the seats back on sale', (tester) async {
    final app = await openOrder(tester, [1, 2]);
    expect(find.textContaining('Free cancellation until'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('cancel-order')));
    await tester.pumpAndSettle();
    // The dialog says what will happen; nothing has changed yet.
    expect(find.text('Cancel this order?'), findsOneWidget);
    expect(find.textContaining(r"You'll be refunded $50.00. Your seats go back on sale"),
        findsOneWidget);
    expect(app.backend.orders.single['status'], 'paid');

    await tester.tap(find.byKey(const ValueKey('confirm-cancel')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('order-cancelled')), findsOneWidget);
    expect(find.textContaining(r'$50.00 refunded to your card'), findsOneWidget);
    // Announced by TalkBack when it appears.
    final banner = tester.widget<Semantics>(find
        .ancestor(
            of: find.byKey(const ValueKey('order-cancelled')), matching: find.byType(Semantics))
        .first);
    expect(banner.properties.liveRegion, isTrue);
    expect(find.byKey(const ValueKey('cancel-order')), findsNothing);
    expect(app.backend.seats.where((s) => s['id'] == 1).single['status'], 'available');
  });

  // Found exploring (mobile charter M5): the event shows in venue time with
  // its zone ("7:00 PM MST"), but the deadline was in the phone's time with no
  // zone, so a buyer in New York read "until Fri, 9:00 PM" for a Sat 7 PM show
  // and saw 22 hours, not 24. Times in the phone's zone now say which zone.
  testWidgets('names the time zone of the cancellation deadline', (tester) async {
    await openOrder(tester, [1]);
    final zone = DateTime.now().timeZoneName;
    final deadline = RegExp('Free cancellation until .+ ${RegExp.escape(zone)}\\.\$');
    expect(find.textContaining(deadline), findsOneWidget);
  });

  testWidgets('can be backed out of', (tester) async {
    final app = await openOrder(tester, [1]);
    await tester.tap(find.byKey(const ValueKey('cancel-order')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Keep my order'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('cancel-order')), findsOneWidget);
    expect(app.backend.orders.single['status'], 'paid');
  });

  testWidgets('says when cancellations have closed, instead of offering the button',
      (tester) async {
    // Event 1 starts on Jan 2, 2027 at 19:00 UTC; a day before that is too late.
    clockNow = () => DateTime.utc(2027, 1, 1, 20);
    await openOrder(tester, [1]);
    expect(find.byKey(const ValueKey('cancel-closed')), findsOneWidget);
    expect(find.textContaining('contact support and quote your reference'), findsOneWidget);
    expect(find.byKey(const ValueKey('cancel-order')), findsNothing);
  });

  testWidgets("shows the API's reason when it refuses", (tester) async {
    final app = await openOrder(tester, [1]);
    await tester.tap(find.byKey(const ValueKey('cancel-order')));
    await tester.pumpAndSettle();
    // Cancelled on another device meanwhile.
    await app.backend.api().cancelOrder(app.orderId, buyer);
    await tester.tap(find.byKey(const ValueKey('confirm-cancel')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('cancel-error')), findsOneWidget);
    expect(find.text('This order is already cancelled'), findsOneWidget);
  });

  testWidgets('marks cancelled orders in My orders', (tester) async {
    final backend = FakeBackend();
    final api = backend.api();
    await api.createOrder([1], buyer);
    final gone = await api.createOrder([2], buyer);
    await api.cancelOrder(gone.id, buyer);
    await pumpApp(tester, backend: backend, signedInAs: buyer);
    await tester.tap(find.byTooltip('My orders'));
    await tester.pumpAndSettle();
    expect(find.text('Cancelled'), findsOneWidget);
    expect(find.text('\$25.00\nrefunded'), findsOneWidget);
  });

  group('Order.fromJson', () {
    test('reads an order from before references and cancelling', () {
      final order = Order.fromJson({
        'id': 1,
        'total_cents': 2500,
        'created_at': '2026-11-26T15:00:00Z',
        'items': [
          {'seat_id': 1, 'label': 'R1-1', 'price_cents': 2500},
        ],
      });
      expect(order.reference, '');
      expect(order.isCancelled, isFalse);
      expect(order.canCancelAt(DateTime.utc(2030)), isTrue); // no deadline known
      expect(order.summary, '1 seat');
    });

    test('reads products, the discount and a cancellation', () {
      final order = Order.fromJson({
        'id': 2,
        'reference': 'BK-7Q4M-2X9C',
        'total_cents': 4050,
        'created_at': '2026-11-26T15:00:00Z',
        'items': [
          {'seat_id': 1, 'label': 'A-1', 'price_cents': 3000},
        ],
        'products': [
          {'product_id': 7, 'name': 'Parking', 'quantity': 1, 'price_cents': 1500},
        ],
        'discount_cents': 450,
        'promo_code': 'WELCOME10',
        'status': 'cancelled',
        'cancel_by': '2027-01-01T19:00:00Z',
        'cancelled_at': '2026-11-27T10:00:00Z',
        'refund_cents': 4050,
      });
      expect(order.summary, '1 seat, 1 item');
      expect(order.products.single.lineCents, 1500);
      expect(order.isCancelled, isTrue);
      expect(order.canCancelAt(DateTime.utc(2026)), isFalse);
      expect(order.refundCents, 4050);
    });
  });
}
