// Consumer contract: what booking-mobile needs from the booking API.
//
// Each test runs the app's own BookingApi against a stub that answers with the
// interaction's example response. It checks the client sent exactly the
// recorded request and could read the response, then the interaction is
// written to pacts/booking-mobile-booking-api.json. api-performance-lab's CI
// replays that file against the real API, so an API change that would break
// this app fails the API's own pull request.
//
// Only fields the app reads are in the contract. Unlike the web app, this one
// copes with an order item that has no seat label (it shows "#<seat id>"), so
// its contract doesn't require one (the fallback is tested in models_test.dart).
import 'dart:convert';

import 'package:booking_mobile/api/booking_api.dart';
import 'package:booking_mobile/api/models.dart';
import 'package:booking_mobile/screens/event_screen.dart' show seatsPerPage;
import 'package:booking_mobile/screens/events_screen.dart' show eventsPerPage;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'pact_writer.dart';

// The provider's states create orders for this buyer; 99 is a different buyer.
const buyer = 'key-user-98';
const otherBuyer = 'key-user-99';

// api-performance-lab's sign-in states make a fresh account with this password,
// and hand back its email or session token.
const password = 'correct horse battery staple';
const session = 'a-session-token';
const bearer = {'Authorization': 'Bearer $session'};
const bearerFromState = {'Authorization': r'Bearer ${token}'};
const sendsJson = {...acceptJson, 'Content-Type': 'application/json'};

final signedIn = {'token': session, 'expires_at': '2026-11-30T04:00:00.000000+00:00'};
final signedInRules = {r'$.token': anyType, r'$.expires_at': anyType};

/// The client, signed in with [session].
BookingApi withSession(BookingApi api) => api..sessionToken = session;

final pact = PactFile('booking-mobile', 'booking-api');

final event = {
  'id': 1,
  'name': 'Summer concert',
  'venue': 'Main hall',
  'starts_at': '2027-06-01T19:00:00+00:00',
  'available_seats': 4,
};
Map<String, Map<String, Object>> eventRules(String at) => {
      '$at.id': integer,
      '$at.name': anyType,
      '$at.venue': anyType,
      '$at.starts_at': anyType,
      '$at.available_seats': integer,
    };

final order = {
  'id': 1,
  'reference': 'BK-7Q4M-2X9C',
  'total_cents': 3500,
  'created_at': '2026-11-27T16:00:00+00:00',
  'items': [
    {'seat_id': 1, 'price_cents': 3500},
  ],
};
Map<String, Map<String, Object>> orderRules(String at) => {
      '$at.id': integer,
      '$at.reference': regex(r'^BK-[2-9A-HJKMNP-Z]{4}-[2-9A-HJKMNP-Z]{4}$'),
      '$at.total_cents': integer,
      '$at.created_at': anyType,
      // Zero or more: a merch-only order has no seats. The example still shows one.
      '$at.items': eachLikeOrNone(),
      '$at.items[*].seat_id': integer,
      '$at.items[*].price_cents': integer,
    };

final errorBody = {'detail': 'Something went wrong'};
final errorRules = {r'$.detail': anyType};

const acceptJson = {'Accept': 'application/json'};

/// Runs [call] against a stub answering with [i]'s example response, checks the
/// request the client sent, and records [i] for the contract file.
Future<T> recorded<T>(Interaction i, Future<T> Function(BookingApi api) call) async {
  http.Request? sent;
  final api = BookingApi(
    baseUrl: 'http://contract.test',
    client: MockClient((request) async {
      sent = request;
      return http.Response(jsonEncode(i.responseBody), i.status,
          headers: {'content-type': 'application/json'});
    }),
  );
  try {
    return await call(api);
  } finally {
    final request = sent;
    expect(request, isNotNull, reason: 'the client made no request');
    expect(request!.method, i.method);
    expect(request.url.path, i.path);
    expect(request.url.queryParameters, i.query);
    for (final header in i.headers.entries) {
      expect(request.headers[header.key], startsWith(header.value), reason: header.key);
    }
    if (i.body != null) expect(jsonDecode(request.body), i.body);
    pact.add(i);
  }
}

TypeMatcher<ApiException> apiError(int status) =>
    isA<ApiException>().having((e) => e.statusCode, 'statusCode', status);

void main() {
  tearDownAll(() => pact.write('pacts/booking-mobile-booking-api.json'));

  test('a page of upcoming events', () async {
    final page = await recorded(
      Interaction(
        description: 'a request for the first page of events',
        state: 'events exist',
        method: 'GET',
        path: '/events',
        query: {'limit': '$eventsPerPage', 'offset': '0'},
        headers: acceptJson,
        status: 200,
        responseBody: {
          'items': [event],
          'total': 30,
        },
        responseRules: {
          r'$.items': eachLike(),
          ...eventRules(r'$.items[*]'),
          r'$.total': integer,
        },
      ),
      (api) => api.listEvents(limit: eventsPerPage, offset: 0),
    );
    expect(page.items.single.availableSeats, 4);
    expect(page.total, 30);
  });

  test('one event', () async {
    final found = await recorded(
      Interaction(
        description: 'a request for an event',
        state: 'an event with available seats exists',
        method: 'GET',
        path: '/events/1',
        pathExpression: r'/events/${eventId}',
        headers: acceptJson,
        status: 200,
        responseBody: event,
        responseRules: eventRules(r'$'),
      ),
      (api) => api.getEvent(1),
    );
    expect(found.name, 'Summer concert');
  });

  test("the seat map for an event", () async {
    final seats = await recorded(
      Interaction(
        description: "a request for an event's seats",
        state: 'an event with available seats exists',
        method: 'GET',
        path: '/events/1/seats',
        pathExpression: r'/events/${eventId}/seats',
        query: {'limit': '$seatsPerPage', 'offset': '0'},
        headers: acceptJson,
        status: 200,
        responseBody: {
          'items': [
            {'id': 1, 'label': 'R1-1', 'price_cents': 3500, 'status': 'available'},
          ],
        },
        responseRules: {
          r'$.items': eachLike(),
          r'$.items[*].id': integer,
          r'$.items[*].label': anyType,
          r'$.items[*].price_cents': integer,
          r'$.items[*].status': regex('available|sold'),
        },
      ),
      (api) => api.listSeats(1, limit: seatsPerPage, offset: 0),
    );
    expect(seats.single.label, 'R1-1');
  });

  test("the sold seats of an event, so the map can show them as taken", () async {
    final sold = await recorded(
      Interaction(
        description: "a request for an event's sold seats",
        state: 'a seat has already been sold',
        method: 'GET',
        path: '/events/1/seats',
        pathExpression: r'/events/${eventId}/seats',
        query: {'limit': '$seatsPerPage', 'offset': '0', 'status': 'sold'},
        headers: acceptJson,
        status: 200,
        responseBody: {
          'items': [
            {'id': 1, 'label': 'R1-1', 'price_cents': 3500, 'status': 'sold'},
          ],
        },
        responseRules: {
          r'$.items': eachLike(),
          r'$.items[*].id': integer,
          r'$.items[*].label': anyType,
          r'$.items[*].price_cents': integer,
          r'$.items[*].status': regex('sold'),
        },
      ),
      (api) => api.listSeats(1, limit: seatsPerPage, offset: 0, status: 'sold'),
    );
    expect(sold.single.status, 'sold');
  });

  final hold = {
    'event_id': 1,
    'seat_ids': [1],
    'expires_at': '2026-11-28T16:10:00.000000+00:00',
  };
  Map<String, Map<String, Object>> holdRules() => {
        r'$.event_id': integer,
        r'$.seat_ids': eachLike(),
        r'$.seat_ids[*]': integer,
        r'$.expires_at': anyType,
      };

  test('holding a seat for a while', () async {
    final placed = await recorded(
      Interaction(
        description: 'a hold on an available seat',
        state: 'an event with available seats exists',
        method: 'PUT',
        path: '/events/1/hold',
        pathExpression: r'/events/${eventId}/hold',
        headers: {...acceptJson, 'X-API-Key': buyer, 'Content-Type': 'application/json'},
        body: {
          'seat_ids': [1],
        },
        bodyExpressions: {r'$.seat_ids[0]': r'${seatId}'},
        status: 200,
        responseBody: hold,
        responseRules: holdRules(),
      ),
      (api) => api.holdSeats(1, [1], buyer),
    );
    expect(placed.seatIds, [1]);
  });

  test("the buyer's hold, so the screen can pick it up again", () async {
    final found = await recorded(
      Interaction(
        description: "a request for the buyer's hold",
        state: 'the buyer holds a seat',
        method: 'GET',
        path: '/events/1/hold',
        pathExpression: r'/events/${eventId}/hold',
        headers: {...acceptJson, 'X-API-Key': buyer},
        status: 200,
        responseBody: hold,
        responseRules: holdRules(),
      ),
      (api) => api.getHold(1, buyer),
    );
    expect(found?.seatIds, [1]);
  });

  test('a 404 when the buyer holds nothing, which the app reads as no hold', () async {
    final found = await recorded(
      Interaction(
        description: "a request for a hold the buyer doesn't have",
        state: 'an event with available seats exists',
        method: 'GET',
        path: '/events/1/hold',
        pathExpression: r'/events/${eventId}/hold',
        headers: {...acceptJson, 'X-API-Key': buyer},
        status: 404,
        responseBody: {'detail': 'Nothing held'},
        responseRules: {r'$.detail': anyType},
      ),
      (api) => api.getHold(1, buyer),
    );
    expect(found, isNull);
  });

  test('the seats someone holds, so the map can show them', () async {
    final held = await recorded(
      Interaction(
        description: "a request for an event's held seats",
        state: 'the buyer holds a seat',
        method: 'GET',
        path: '/events/1/seats',
        pathExpression: r'/events/${eventId}/seats',
        query: {'limit': '$seatsPerPage', 'offset': '0', 'status': 'held'},
        headers: acceptJson,
        status: 200,
        responseBody: {
          'items': [
            {'id': 1, 'label': 'R1-1', 'price_cents': 3500, 'status': 'held'},
          ],
        },
        responseRules: {
          r'$.items': eachLike(),
          r'$.items[*].id': integer,
          r'$.items[*].label': anyType,
          r'$.items[*].price_cents': integer,
          r'$.items[*].status': regex('held'),
        },
      ),
      (api) => api.listSeats(1, limit: seatsPerPage, offset: 0, status: 'held'),
    );
    expect(held.single.status, 'held');
  });

  test('a 409 with a reason when another buyer holds the seat', () async {
    await expectLater(
      recorded(
        Interaction(
          description: 'an order for a seat another buyer holds',
          state: 'the buyer holds a seat',
          method: 'POST',
          path: '/orders',
          headers: {...acceptJson, 'X-API-Key': buyer, 'Content-Type': 'application/json'},
          body: {
            'seat_ids': [2],
          },
          bodyExpressions: {r'$.seat_ids[0]': r'${rivalSeatId}'},
          status: 409,
          responseBody: {'detail': 'One or more seats are held by another buyer'},
          responseRules: {r'$.detail': anyType},
        ),
        (api) => api.createOrder([2], buyer),
      ),
      throwsA(apiError(409)),
    );
  });

  test('releasing a hold', () async {
    await recorded(
      Interaction(
        description: "a request to release the buyer's hold",
        state: 'the buyer holds a seat',
        method: 'DELETE',
        path: '/events/1/hold',
        pathExpression: r'/events/${eventId}/hold',
        headers: {...acceptJson, 'X-API-Key': buyer},
        status: 204,
      ),
      (api) => api.releaseHold(1, buyer),
    );
  });

  test('buying a seat', () async {
    final placed = await recorded(
      Interaction(
        description: 'an order for an available seat',
        state: 'an event with available seats exists',
        method: 'POST',
        path: '/orders',
        headers: {...acceptJson, 'X-API-Key': buyer, 'Content-Type': 'application/json'},
        body: {
          'seat_ids': [1],
        },
        bodyExpressions: {r'$.seat_ids[0]': r'${seatId}'},
        status: 201,
        responseBody: order,
        responseRules: orderRules(r'$'),
      ),
      (api) => api.createOrder([1], buyer),
    );
    expect(placed.items.single.seatId, 1);
  });

  test('a 409 with a reason when someone else bought the seat first', () async {
    await expectLater(
      recorded(
        Interaction(
          description: 'an order for a seat that is already sold',
          state: 'a seat has already been sold',
          method: 'POST',
          path: '/orders',
          headers: {...acceptJson, 'X-API-Key': buyer, 'Content-Type': 'application/json'},
          body: {
            'seat_ids': [1],
          },
          bodyExpressions: {r'$.seat_ids[0]': r'${seatId}'},
          status: 409,
          responseBody: errorBody,
          responseRules: errorRules,
        ),
        (api) => api.createOrder([1], buyer),
      ),
      throwsA(apiError(409).having((e) => e.message, 'message', 'Something went wrong')),
    );
  });

  test("the buyer's orders", () async {
    final orders = await recorded(
      Interaction(
        description: "a request for the buyer's orders",
        state: 'the buyer has an order',
        method: 'GET',
        path: '/orders',
        query: {'limit': '50'},
        headers: {...acceptJson, 'X-API-Key': buyer},
        status: 200,
        responseBody: {
          'items': [order],
        },
        responseRules: {r'$.items': eachLike(), ...orderRules(r'$.items[*]')},
      ),
      (api) => api.listOrders(buyer),
    );
    expect(orders.single.totalCents, 3500);
  });

  test("a 401 for a key that isn't valid (the sign-in check)", () async {
    await expectLater(
      recorded(
        Interaction(
          description: 'a request for orders with an unknown key',
          method: 'GET',
          path: '/orders',
          query: {'limit': '50'},
          headers: {...acceptJson, 'X-API-Key': 'key-does-not-exist'},
          status: 401,
          responseBody: errorBody,
          responseRules: errorRules,
        ),
        (api) => api.listOrders('key-does-not-exist'),
      ),
      throwsA(apiError(401)),
    );
  });

  test("one of the buyer's orders", () async {
    final found = await recorded(
      Interaction(
        description: "a request for one of the buyer's orders",
        state: 'the buyer has an order',
        method: 'GET',
        path: '/orders/1',
        pathExpression: r'/orders/${orderId}',
        headers: {...acceptJson, 'X-API-Key': buyer},
        status: 200,
        responseBody: order,
        responseRules: orderRules(r'$'),
      ),
      (api) => api.getOrder(1, buyer),
    );
    expect(found.id, 1);
  });

  test("a 404, not someone else's order", () async {
    await expectLater(
      recorded(
        Interaction(
          description: 'a request from another buyer for that order',
          state: 'the buyer has an order',
          method: 'GET',
          path: '/orders/1',
          pathExpression: r'/orders/${orderId}',
          headers: {...acceptJson, 'X-API-Key': otherBuyer},
          status: 404,
          responseBody: errorBody,
          responseRules: errorRules,
        ),
        (api) => api.getOrder(1, otherBuyer),
      ),
      throwsA(apiError(404)),
    );
  });

  test("cancelling one of the buyer's orders", () async {
    final cancelled = await recorded(
      Interaction(
        description: 'a request from the buyer to cancel their order',
        state: 'the buyer has an order',
        method: 'POST',
        path: '/orders/1/cancel',
        pathExpression: r'/orders/${orderId}/cancel',
        headers: {...acceptJson, 'X-API-Key': buyer},
        status: 200,
        responseBody: {
          ...order,
          'status': 'cancelled',
          'cancelled_at': '2026-11-28T16:00:00+00:00',
          'refund_cents': 3500,
        },
        // status must be exactly "cancelled"; the rest is checked by type.
        responseRules: {
          ...orderRules(r'$'),
          r'$.cancelled_at': anyType,
          r'$.refund_cents': integer,
        },
      ),
      (api) => api.cancelOrder(1, buyer),
    );
    expect(cancelled.isCancelled, isTrue);
    expect(cancelled.refundCents, 3500);
  });

  // ----------------------------------------------------------------- the shop

  final product = {
    'id': 7,
    'event_id': 1,
    'name': 'Parking',
    'description': 'One car, in the venue lot',
    'category': 'parking',
    'price_cents': 1500,
    'max_per_order': 2,
  };
  // stock_left is left out: a number, or null for no limit, and a type rule
  // can't say "integer or null". The app handles both (tested in shop_test).
  Map<String, Map<String, Object>> productRules(String at) => {
        '$at.id': integer,
        '$at.name': anyType,
        '$at.description': anyType,
        '$at.category': anyType,
        '$at.price_cents': integer,
        '$at.max_per_order': integer,
      };

  test("an event's add-ons", () async {
    final products = await recorded(
      Interaction(
        description: "a request for an event's add-ons",
        state: 'the shop has products',
        method: 'GET',
        path: '/events/1/products',
        pathExpression: r'/events/${eventId}/products',
        headers: acceptJson,
        status: 200,
        responseBody: [product],
        responseRules: {r'$': eachLike(), ...productRules(r'$[*]'), r'$[*].event_id': integer},
      ),
      (api) => api.eventProducts(1),
    );
    expect(products.single.name, 'Parking');
  });

  test('the merch', () async {
    final merch = await recorded(
      Interaction(
        description: 'a request for the first page of merch',
        state: 'the shop has products',
        method: 'GET',
        path: '/products',
        query: {'limit': '$merchPage', 'after': '0'},
        headers: acceptJson,
        status: 200,
        responseBody: [
          {...product, 'id': 9, 'event_id': null, 'name': 'Poster', 'category': 'merch'},
        ],
        responseRules: {r'$': eachLike(), ...productRules(r'$[*]')},
      ),
      (api) => api.merch(),
    );
    expect(merch.single.eventId, isNull);
  });

  test('a quote with a promo code, before buying', () async {
    final quote = await recorded(
      Interaction(
        description: 'a quote for merch with a promo code',
        state: 'the shop has products',
        method: 'POST',
        path: '/quote',
        headers: {...acceptJson, 'Content-Type': 'application/json', 'X-API-Key': buyer},
        body: {
          'products': [
            {'product_id': 9, 'quantity': 1},
          ],
          'promo_code': 'WELCOME10',
        },
        bodyExpressions: {r'$.products[0].product_id': r'${merchId}'},
        status: 200,
        responseBody: {'subtotal_cents': 1200, 'discount_cents': 120, 'total_cents': 1080},
        responseRules: {
          r'$.subtotal_cents': integer,
          r'$.discount_cents': integer,
          r'$.total_cents': integer,
        },
      ),
      (api) => api.quote(const [], buyer, products: {9: 1}, promoCode: 'WELCOME10'),
    );
    expect(quote.discountCents, 120);
  });

  test("a 409 with a reason for a promo code that can't be used", () async {
    await expectLater(
      recorded(
        Interaction(
          description: 'a quote with an expired promo code',
          state: 'the shop has products',
          method: 'POST',
          path: '/quote',
          headers: {...acceptJson, 'Content-Type': 'application/json', 'X-API-Key': buyer},
          body: {
            'products': [
              {'product_id': 9, 'quantity': 1},
            ],
            'promo_code': 'EXPIRED',
          },
          bodyExpressions: {r'$.products[0].product_id': r'${merchId}'},
          status: 409,
          responseBody: errorBody,
          responseRules: errorRules,
        ),
        (api) => api.quote(const [], buyer, products: {9: 1}, promoCode: 'EXPIRED'),
      ),
      throwsA(apiError(409)),
    );
  });

  test('buying a seat with an add-on and a promo code', () async {
    final placed = await recorded(
      Interaction(
        description: 'an order for a seat, an add-on and a promo code',
        state: 'the shop has products',
        method: 'POST',
        path: '/orders',
        headers: {...acceptJson, 'Content-Type': 'application/json', 'X-API-Key': buyer},
        body: {
          'seat_ids': [1],
          'products': [
            {'product_id': 7, 'quantity': 1},
          ],
          'promo_code': 'WELCOME10',
        },
        bodyExpressions: {
          r'$.seat_ids[0]': r'${seatId}',
          r'$.products[0].product_id': r'${productId}',
        },
        status: 201,
        responseBody: {
          ...order,
          'total_cents': 4500,
          'products': [
            {'product_id': 7, 'name': 'Parking', 'quantity': 1, 'price_cents': 1500},
          ],
          'discount_cents': 500,
          'promo_code': 'WELCOME10',
        },
        responseRules: {
          ...orderRules(r'$'),
          r'$.products': eachLike(),
          r'$.products[*].product_id': integer,
          r'$.products[*].name': anyType,
          r'$.products[*].quantity': integer,
          r'$.products[*].price_cents': integer,
          r'$.discount_cents': integer,
        },
      ),
      (api) => api.createOrder([1], buyer, products: {7: 1}, promoCode: 'WELCOME10'),
    );
    expect(placed.products.single.name, 'Parking');
    expect(placed.promoCode, 'WELCOME10');
  });

  // Card checkout: the provider turns it on for these ("card checkout is on").
  const visa = CardDetails(number: '4242424242424242', expMonth: 12, expYear: 2034, cvc: '123');
  final paidByCard = {'brand': 'visa', 'last4': '4242'};
  final paidByCardRules = {r'$.payment.brand': anyType, r'$.payment.last4': anyType};

  test('paying for a seat by card', () async {
    final placed = await recorded(
      Interaction(
        description: 'an order for a seat paid by card',
        state: 'an event with available seats exists',
        alsoGiven: ['card checkout is on'],
        method: 'POST',
        path: '/orders',
        headers: {...acceptJson, 'Content-Type': 'application/json', 'X-API-Key': buyer},
        body: {
          'seat_ids': [1],
          'payment': visa.toJson(),
        },
        bodyExpressions: {r'$.seat_ids[0]': r'${seatId}'},
        status: 201,
        responseBody: {...order, 'payment': paidByCard},
        responseRules: {...orderRules(r'$'), ...paidByCardRules},
      ),
      (api) => api.createOrder([1], buyer, card: visa),
    );
    expect(placed.payment?.label, 'Visa ending 4242');
  });

  test('paying for merch by card, shipped to an address', () async {
    const shipTo = ShippingAddress(
      name: 'Ada Lovelace',
      line1: '1 Main St',
      line2: 'Apt 2',
      city: 'Eagle Mountain',
      state: 'UT',
      postalCode: '84005',
    );
    final placed = await recorded(
      Interaction(
        description: 'a merch order paid by card and shipped',
        state: 'the shop has products',
        alsoGiven: ['card checkout is on'],
        method: 'POST',
        path: '/orders',
        headers: {...acceptJson, 'Content-Type': 'application/json', 'X-API-Key': buyer},
        body: {
          'products': [
            {'product_id': 9, 'quantity': 1},
          ],
          'payment': visa.toJson(),
          'shipping_address': shipTo.toJson(),
        },
        bodyExpressions: {r'$.products[0].product_id': r'${merchId}'},
        status: 201,
        responseBody: {
          ...order,
          'total_cents': 1200,
          'items': <Object>[],
          'payment': paidByCard,
          'shipping_address': shipTo.toJson(),
        },
        responseRules: {
          ...orderRules(r'$'),
          ...paidByCardRules,
          for (final field in ['name', 'line1', 'line2', 'city', 'state', 'postal_code'])
            '\$.shipping_address.$field': anyType,
        },
      ),
      (api) => api.createOrder(const [], buyer, products: {9: 1}, card: visa, shipTo: shipTo),
    );
    expect(placed.shippingAddress?.state, 'UT');
  });

  test('a 402 with a reason for a declined card', () async {
    const declined =
        CardDetails(number: '4000000000000002', expMonth: 12, expYear: 2034, cvc: '123');
    await expectLater(
      recorded(
        Interaction(
          description: 'an order with a declined card',
          state: 'an event with available seats exists',
          alsoGiven: ['card checkout is on'],
          method: 'POST',
          path: '/orders',
          headers: {...acceptJson, 'Content-Type': 'application/json', 'X-API-Key': buyer},
          body: {
            'seat_ids': [1],
            'payment': declined.toJson(),
          },
          bodyExpressions: {r'$.seat_ids[0]': r'${seatId}'},
          status: 402,
          responseBody: errorBody,
          responseRules: errorRules,
        ),
        (api) => api.createOrder([1], buyer, card: declined),
      ),
      throwsA(isA<ApiException>().having((e) => e.statusCode, 'statusCode', 402)),
    );
  });

  // Flags are matched by type: on or off, the app reads a boolean for each.
  final flagsBody = {'shop': true, 'promo_codes': true, 'card_checkout': false};
  final flagsRules = {
    r'$.shop': anyType,
    r'$.promo_codes': anyType,
    r'$.card_checkout': anyType,
  };

  test('which features are on for a visitor', () async {
    final flags = await recorded(
      Interaction(
        description: 'a request for the flags without a key',
        method: 'GET',
        path: '/flags',
        headers: acceptJson,
        status: 200,
        responseBody: flagsBody,
        responseRules: flagsRules,
      ),
      (api) => api.flags(null),
    );
    expect(flags.shop, isTrue);
  });

  test('which features are on for a buyer (a rollout answers per buyer)', () async {
    final flags = await recorded(
      Interaction(
        description: "a request for the flags with the buyer's key",
        method: 'GET',
        path: '/flags',
        headers: {...acceptJson, 'X-API-Key': buyer},
        status: 200,
        responseBody: flagsBody,
        responseRules: flagsRules,
      ),
      (api) => api.flags(buyer),
    );
    expect(flags.promoCodes, isTrue);
  });

  test('signing in with an email and password', () async {
    final started = await recorded(
      Interaction(
        description: 'a sign-in with the right password',
        state: 'a buyer has an account',
        method: 'POST',
        path: '/auth/login',
        headers: sendsJson,
        body: {'email': 'buyer@example.test', 'password': password},
        bodyExpressions: {r'$.email': r'${email}'},
        status: 200,
        responseBody: signedIn,
        responseRules: signedInRules,
      ),
      (api) => api.login('buyer@example.test', password),
    );
    expect(started.token, session);
  });

  test('a 401 for a wrong password, with a message for people', () async {
    await expectLater(
      recorded(
        Interaction(
          description: 'a sign-in with the wrong password',
          state: 'a buyer has an account',
          method: 'POST',
          path: '/auth/login',
          headers: sendsJson,
          body: {'email': 'buyer@example.test', 'password': 'not the right password'},
          bodyExpressions: {r'$.email': r'${email}'},
          status: 401,
          responseBody: errorBody,
          responseRules: errorRules,
        ),
        (api) => api.login('buyer@example.test', 'not the right password'),
      ),
      throwsA(apiError(401)),
    );
  });

  // Sign-up answers the same whether or not the email has an account (pentest
  // BP-13), so both interactions expect this exact body.
  const checkEmail = 'Check your email to finish signing up. The link works for 24 hours.';

  test('starting a sign-up says to check your email', () async {
    final detail = await recorded(
      Interaction(
        description: 'a sign-up with a new email',
        state: 'no account uses an email',
        method: 'POST',
        path: '/auth/signup',
        headers: sendsJson,
        body: {'name': 'Ada', 'email': 'new@example.test', 'password': password},
        bodyExpressions: {r'$.email': r'${email}'},
        status: 202,
        responseBody: {'detail': checkEmail},
      ),
      (api) => api.signUp('Ada', 'new@example.test', password),
    );
    expect(detail, checkEmail);
  });

  test('a taken email gets the same answer', () async {
    final detail = await recorded(
      Interaction(
        description: 'a sign-up with an email that has an account',
        state: 'a buyer has an account',
        method: 'POST',
        path: '/auth/signup',
        headers: sendsJson,
        body: {'name': 'Ada', 'email': 'buyer@example.test', 'password': password},
        bodyExpressions: {r'$.email': r'${email}'},
        status: 202,
        responseBody: {'detail': checkEmail},
      ),
      (api) => api.signUp('Ada', 'buyer@example.test', password),
    );
    expect(detail, checkEmail);
  });

  test('the code from the email makes the account and signs you in', () async {
    final started = await recorded(
      Interaction(
        description: 'confirming a sign-up with its token',
        state: 'a sign-up is waiting on its email',
        method: 'POST',
        path: '/auth/signup/confirm',
        headers: sendsJson,
        body: {'token': 'a-signup-token-from-the-email'},
        bodyExpressions: {r'$.token': r'${token}'},
        status: 201,
        responseBody: signedIn,
        responseRules: signedInRules,
      ),
      (api) => api.confirmSignUp('a-signup-token-from-the-email'),
    );
    expect(started.token, session);
  });

  test('a wrong or used code gets a 400', () async {
    await expectLater(
      recorded(
        Interaction(
          description: 'confirming a sign-up with a token that was never issued',
          method: 'POST',
          path: '/auth/signup/confirm',
          headers: sendsJson,
          body: {'token': 'not-a-real-sign-up-token-at-all'},
          status: 400,
          responseBody: errorBody,
          responseRules: errorRules,
        ),
        (api) => api.confirmSignUp('not-a-real-sign-up-token-at-all'),
      ),
      throwsA(apiError(400)),
    );
  });

  test("a signed-in buyer's session works on the buyer's endpoints", () async {
    final orders = await recorded(
      Interaction(
        description: "a request for the buyer's orders with a session",
        state: 'a buyer is signed in',
        method: 'GET',
        path: '/orders',
        query: {'limit': '50'},
        headers: {...acceptJson, ...bearer},
        headerExpressions: bearerFromState,
        status: 200,
        responseBody: {'items': <Object>[]},
      ),
      (api) => withSession(api).listOrders(null),
    );
    expect(orders, isEmpty);
  });

  test('signing out ends the session', () async {
    await recorded(
      Interaction(
        description: 'a sign-out',
        state: 'a buyer is signed in',
        method: 'POST',
        path: '/auth/logout',
        headers: {...acceptJson, ...bearer},
        headerExpressions: bearerFromState,
        status: 204,
      ),
      (api) => api.logout(session),
    );
  });

  test('a 401 for a session that has ended', () async {
    await expectLater(
      recorded(
        Interaction(
          description: "a request for the buyer's orders with an ended session",
          state: 'a buyer has signed out',
          method: 'GET',
          path: '/orders',
          query: {'limit': '50'},
          headers: {...acceptJson, ...bearer},
          headerExpressions: bearerFromState,
          status: 401,
          responseBody: errorBody,
          responseRules: errorRules,
        ),
        (api) => withSession(api).listOrders(null),
      ),
      throwsA(apiError(401)),
    );
  });
}
