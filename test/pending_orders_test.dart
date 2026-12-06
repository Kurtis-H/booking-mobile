import 'package:booking_mobile/api/booking_api.dart';
import 'package:booking_mobile/app.dart';
import 'package:booking_mobile/api/models.dart';
import 'package:booking_mobile/logic/clock.dart';
import 'package:booking_mobile/logic/pending_orders.dart';
import 'package:booking_mobile/screens/orders_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fake_backend.dart';
import 'support/harness.dart';

/// Checkouts saved while offline are placed once, later, or not at all, and
/// the buyer always knows which.

Order _order(int id) =>
    Order(id: id, totalCents: 100, createdAt: DateTime.utc(2026, 12, 6), items: const []);

const _offline = ApiException(0, 'Network unreachable');

void main() {
  var now = DateTime.utc(2026, 12, 6, 12);
  setUp(() {
    now = DateTime.utc(2026, 12, 6, 12);
    clockNow = () => now;
  });
  tearDown(() => clockNow = DateTime.now);

  group('PendingOrders', () {
    test('places a saved order once the API can be reached', () async {
      final keys = <String>[];
      final pending = PendingOrders(send: (o) async {
        keys.add(o.key);
        return _order(7);
      });
      pending.save(key: 'k1', seatIds: [1, 2]);
      await pending.sendWaiting();
      expect(pending.all.single.status, PendingStatus.placed);
      expect(pending.all.single.order!.id, 7);
      expect(keys, ['k1']);
      pending.dispose();
    });

    test('still offline: keeps it, then sends it with the same key', () async {
      final keys = <String>[];
      var online = false;
      final pending = PendingOrders(send: (o) async {
        keys.add(o.key);
        if (!online) throw _offline;
        return _order(8);
      });
      pending.save(key: 'k1', seatIds: [1]);
      await pending.sendWaiting();
      expect(pending.all.single.status, PendingStatus.waiting);
      online = true;
      await pending.sendWaiting();
      expect(pending.all.single.status, PendingStatus.placed);
      expect(keys, ['k1', 'k1']);
      expect(pending.all.single.attempts, 2);
      pending.dispose();
    });

    test('a refusal is final, in words the buyer understands', () async {
      final pending = PendingOrders(
          send: (_) async => throw const ApiException(409, 'One or more seats are already taken'));
      pending.save(key: 'k1', seatIds: [1]);
      await pending.sendWaiting();
      expect(pending.all.single.status, PendingStatus.failed);
      expect(pending.all.single.problem, isNotEmpty);
      await pending.sendWaiting();
      expect(pending.all.single.attempts, 1); // never sent again
      pending.dispose();
    });

    test('too long offline: given up on, never sent', () async {
      var sent = 0;
      final pending = PendingOrders(send: (_) async {
        sent += 1;
        return _order(9);
      });
      pending.save(key: 'k1', seatIds: [1]);
      now = now.add(const Duration(minutes: 11));
      await pending.sendWaiting();
      expect(pending.all.single.status, PendingStatus.failed);
      expect(pending.all.single.problem, PendingOrders.tooLate);
      expect(sent, 0);
      pending.dispose();
    });

    test('oldest first, and the rest wait while the first can not get through', () async {
      final tried = <String>[];
      final pending = PendingOrders(send: (o) async {
        tried.add(o.key);
        throw _offline;
      });
      pending
        ..save(key: 'first', seatIds: [1])
        ..save(key: 'second', seatIds: [2]);
      await pending.sendWaiting();
      expect(tried, ['first']);
      expect(pending.all.map((o) => o.status), [PendingStatus.waiting, PendingStatus.waiting]);
      pending.dispose();
    });

    test('a second tap on Buy that goes through settles the saved copy', () async {
      var sent = 0;
      final pending = PendingOrders(send: (_) async {
        sent += 1;
        return _order(11);
      });
      pending.save(key: 'k1', seatIds: [1]);
      pending.markPlaced('k1', _order(11));
      await pending.sendWaiting();
      expect(pending.all.single.status, PendingStatus.placed);
      expect(sent, 0);
      pending.dispose();
    });

    test('saving the same checkout twice keeps one', () {
      final pending = PendingOrders(send: (_) async => _order(1));
      pending
        ..save(key: 'k1', seatIds: [1])
        ..save(key: 'k1', seatIds: [1]);
      expect(pending.all, hasLength(1));
      pending.dispose();
    });

    test('tries again by itself while any wait', () async {
      var online = false;
      final pending = PendingOrders(
        interval: const Duration(milliseconds: 20),
        send: (_) async {
          if (!online) throw _offline;
          return _order(10);
        },
      );
      pending.save(key: 'k1', seatIds: [1]);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      online = true;
      await Future<void>.delayed(const Duration(milliseconds: 80));
      expect(pending.all.single.status, PendingStatus.placed);
      pending.dispose();
    });
  });

  testWidgets('offline at Buy: saved, then placed once when back online', (tester) async {
    final backend = FakeBackend();
    final app =
        await pumpApp(tester, backend: backend, signedInAs: 'key-user-1', home: eventHome(1));
    await tester.tap(find.byKey(const ValueKey('seat-R1-1')));
    await tester.pump();
    backend.offline = true;
    await tester.tap(find.text('Buy 1 seat'));
    await tester.pumpAndSettle();
    expect(find.text(PendingOrders.saved), findsOneWidget);
    expect(app.session.pending.all.single.status, PendingStatus.waiting);

    backend.offline = false;
    await tester.runAsync(() => app.session.pending.sendWaiting());
    await tester.pumpAndSettle();
    expect(app.session.pending.all.single.status, PendingStatus.placed);
    expect(backend.orders.where((o) => o['owner'] == 'key-user-1'), hasLength(1));

    await tester.pumpWidget(BookingApp(session: app.session, home: const OrdersScreen()));
    await tester.pumpAndSettle();
    expect(find.textContaining('placed as order #'), findsOneWidget);
  });

  testWidgets('signing out forgets saved orders, so the next buyer never pays for them',
      (tester) async {
    final backend = FakeBackend();
    final app =
        await pumpApp(tester, backend: backend, signedInAs: 'key-user-1', home: eventHome(1));
    await tester.tap(find.byKey(const ValueKey('seat-R1-1')));
    await tester.pump();
    backend.offline = true;
    await tester.tap(find.text('Buy 1 seat'));
    await tester.pumpAndSettle();
    expect(app.session.pending.all, hasLength(1));

    app.session.signOut();
    backend.offline = false;
    await app.session.signInWithKey('key-user-2');
    await tester.runAsync(() => app.session.pending.sendWaiting());
    expect(app.session.pending.all, isEmpty);
    expect(backend.orders, isEmpty);
  });
}
