import 'dart:convert';
import 'dart:math';

import 'package:booking_mobile/api/booking_api.dart';
import 'package:booking_mobile/app.dart';
import 'package:booking_mobile/logic/checkout_key.dart';
import 'package:booking_mobile/logic/errors.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fake_backend.dart';
import 'support/harness.dart';

/// A retried checkout never buys twice (api-performance-lab docs/idempotency.md).

Finder seatButton(String label) => find.byKey(ValueKey('seat-$label'));

final _order = jsonEncode({
  'id': 7,
  'total_cents': 100,
  'created_at': '2026-11-26T15:00:00Z',
  'items': <Object>[],
});

http.Response _stillPlacing() => http.Response(
      jsonEncode({'detail': 'This order is still being placed. Check your orders.'}),
      409,
      headers: {'retry-after': '1', 'content-type': 'application/json'},
    );

void main() {
  group('CheckoutKey', () {
    test('keeps one key for the same basket', () {
      final keys = CheckoutKey();
      final first = keys.keyFor({
        'seats': [1, 2]
      });
      expect(
          keys.keyFor({
            'seats': [1, 2]
          }),
          first);
      expect(first, matches(RegExp(r'^[0-9a-f]{32}$')));
    });

    test('makes a new key when the basket changes', () {
      final keys = CheckoutKey();
      final first = keys.keyFor({
        'seats': [1]
      });
      expect(
          keys.keyFor({
            'seats': [1, 3]
          }),
          isNot(first));
    });

    test('two checkouts get different keys', () {
      expect(CheckoutKey(random: Random(1)).keyFor({}),
          isNot(CheckoutKey(random: Random(2)).keyFor({})));
    });
  });

  group('createOrder with a key', () {
    test('sends the Idempotency-Key header', () async {
      String? sent;
      final api = BookingApi(
        baseUrl: 'http://x',
        client: MockClient((request) async {
          sent = request.headers['Idempotency-Key'];
          return http.Response(_order, 201);
        }),
      );
      await api.createOrder([1], 'k', idempotencyKey: 'abc');
      expect(sent, 'abc');
    });

    test('waits and asks again while an earlier try is still being placed', () async {
      var tries = 0;
      final api = BookingApi(
        baseUrl: 'http://x',
        client: MockClient((request) async {
          tries += 1;
          return tries < 3 ? _stillPlacing() : http.Response(_order, 201);
        }),
      )..stillPlacingWait = Duration.zero;
      final order = await api.createOrder([1], 'k', idempotencyKey: 'abc');
      expect(order.id, 7);
      expect(tries, 3);
    });

    test('gives up after a few tries', () async {
      var tries = 0;
      final api = BookingApi(
        baseUrl: 'http://x',
        client: MockClient((request) async {
          tries += 1;
          return _stillPlacing();
        }),
      )..stillPlacingWait = Duration.zero;
      await expectLater(
          api.createOrder([1], 'k', idempotencyKey: 'abc'), throwsA(isA<ApiException>()));
      expect(tries, stillPlacingTries);
    });

    test('never asks again without a key: a second try could buy twice', () async {
      var tries = 0;
      final api = BookingApi(
        baseUrl: 'http://x',
        client: MockClient((request) async {
          tries += 1;
          return _stillPlacing();
        }),
      )..stillPlacingWait = Duration.zero;
      await expectLater(api.createOrder([1], 'k'), throwsA(isA<ApiException>()));
      expect(tries, 1);
    });
  });

  group('messages', () {
    test('a key conflict is not a seat problem', () {
      const placing = ApiException(409, 'This order is still being placed. Check your orders.');
      const reused =
          ApiException(409, 'This Idempotency-Key was already used for a different order.');
      expect(orderErrorMessage(placing), contains('still being placed'));
      expect(orderErrorMessage(reused), contains('basket changed'));
      expect(isCheckoutKeyConflict(placing), isTrue);
      expect(isCheckoutKeyConflict(const ApiException(409, 'One or more seats are already taken')),
          isFalse);
    });
  });

  testWidgets('a lost answer, then a second tap on Buy: one order, not two', (tester) async {
    final backend = FakeBackend()..loseNextOrderAnswer = true;
    await pumpApp(tester, backend: backend, signedInAs: 'key-user-1', home: eventHome(1));
    await tester.tap(seatButton('R1-1'));
    await tester.pump();
    await tester.tap(find.text('Buy 1 seat'));
    await tester.pumpAndSettle();
    // The order was placed, but the app never heard: it says so and keeps the seat.
    expect(find.text(r'Total: $25.00'), findsOneWidget);
    await tester.tap(find.text('Buy 1 seat'));
    await tester.pumpAndSettle();
    expect(backend.orders.where((o) => o['owner'] == 'key-user-1'), hasLength(1));
    expect(backend.orderKeysSent, hasLength(2));
    expect(backend.orderKeysSent.toSet(), hasLength(1));
    expect(backend.orderKeysSent.first, isNotNull);
  });
}
