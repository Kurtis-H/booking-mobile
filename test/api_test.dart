import 'dart:convert';

import 'package:booking_mobile/api/booking_api.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'support/fake_backend.dart';

BookingApi apiReturning(http.Response response, {void Function(http.Request)? seen}) => BookingApi(
      baseUrl: 'http://x',
      client: MockClient((request) async {
        seen?.call(request);
        return response;
      }),
    );

void main() {
  merchPagingTests();

  test('sends the API key and a JSON body', () async {
    late http.Request sent;
    final api = apiReturning(
      http.Response(
        jsonEncode({
          'id': 1,
          'total_cents': 100,
          'created_at': '2026-11-26T15:00:00Z',
          'items': <Object>[]
        }),
        201,
      ),
      seen: (r) => sent = r,
    );
    await api.createOrder([4, 5], 'k');
    expect(sent.headers['X-API-Key'], 'k');
    expect(sent.headers['Content-Type'], startsWith('application/json'));
    expect(jsonDecode(sent.body), {
      'seat_ids': [4, 5]
    });
  });

  test('turns detail into the message and reads Retry-After', () async {
    final api = apiReturning(
        http.Response(jsonEncode({'detail': 'slow down'}), 429, headers: {'retry-after': '12'}));
    await expectLater(
      api.listOrders('k'),
      throwsA(
        isA<ApiException>()
            .having((e) => e.statusCode, 'status', 429)
            .having((e) => e.message, 'message', 'slow down')
            .having((e) => e.retryAfterSeconds, 'retryAfter', 12),
      ),
    );
  });

  test('summarizes validation errors', () async {
    final api = apiReturning(http.Response(
        jsonEncode({
          'detail': <Object>[
            {'loc': <Object>[]}
          ]
        }),
        422));
    await expectLater(
      api.getEvent(1),
      throwsA(isA<ApiException>()
          .having((e) => e.message, 'message', 'Some of the details sent were not valid.')),
    );
  });

  test('copes with a body that is not JSON', () async {
    final api = apiReturning(http.Response('oops', 502, reasonPhrase: 'Bad Gateway'));
    await expectLater(
      api.getEvent(1),
      throwsA(isA<ApiException>().having((e) => e.message, 'message', 'Bad Gateway')),
    );
  });

  test('network failures become offline errors', () async {
    final api = BookingApi(
        baseUrl: 'http://x', client: MockClient((_) => throw http.ClientException('down')));
    await expectLater(
        api.getEvent(1), throwsA(isA<ApiException>().having((e) => e.isOffline, 'offline', true)));
  });

  test('pages through events and seats', () async {
    final api = FakeBackend().api();
    final page = await api.listEvents(limit: 5, offset: 10);
    expect(page.items.map((e) => e.id), [11, 12, 13, 14, 15]);
    expect(page.total, 30);
    expect(await api.listSeats(1, limit: 100, offset: 0), hasLength(24));
  });
}

Map<String, Object?> _merchItem(int id) => {
      'id': id,
      'event_id': null,
      'name': 'Item $id',
      'description': '',
      'category': 'merch',
      'price_cents': 100,
      'stock_left': null,
      'max_per_order': 5,
    };

void merchPagingTests() {
  test('merch follows the Link header until the last page', () async {
    final asked = <String>[];
    final api = BookingApi(
      baseUrl: 'http://x',
      client: MockClient((request) async {
        asked.add(request.url.query);
        final after = int.parse(request.url.queryParameters['after']!);
        final page = [
          for (final id in [after + 1, after + 2])
            if (id <= 5) _merchItem(id)
        ];
        return http.Response(jsonEncode(page), 200, headers: {
          'content-type': 'application/json',
          if (after + 2 < 5) 'link': '</products?limit=100&after=${after + 2}>; rel="next"',
        });
      }),
    );
    expect((await api.merch()).map((p) => p.id), [1, 2, 3, 4, 5]);
    expect(asked, ['limit=100&after=0', 'limit=100&after=2', 'limit=100&after=4']);
  });

  test('takes only the cursor from the link, and stops if it does not move forward', () {
    expect(nextMerchCursor('<https://evil.example/products?after=9>; rel="next"', 0), 9);
    expect(nextMerchCursor('</products?limit=100&after=42>; rel="next"', 0), 42);
    expect(nextMerchCursor('</products?after=42>; rel="prev"', 0), isNull);
    expect(nextMerchCursor(null, 0), isNull);
    expect(nextMerchCursor('</products?after=7>; rel="next"', 7), isNull);
    expect(nextMerchCursor('</products?after=3>; rel="next"', 7), isNull);
    expect(nextMerchCursor('</products?after=99999999999999999999>; rel="next"', 7), isNull);
  });

  test('gives up after too many pages instead of loading forever', () async {
    var calls = 0;
    final api = BookingApi(
      baseUrl: 'http://x',
      client: MockClient((request) async {
        calls++;
        final after = int.parse(request.url.queryParameters['after']!);
        return http.Response(jsonEncode([_merchItem(after + 1)]), 200, headers: {
          'content-type': 'application/json',
          'link': '</products?after=${after + 1}>; rel="next"',
        });
      }),
    );
    await expectLater(
      api.merch(),
      throwsA(isA<ApiException>()
          .having((e) => e.message, 'message', contains('more merch than this app can show'))),
    );
    expect(calls, maxMerchPages);
  });

  test('the fake backend pages merch like the API', () async {
    final api = FakeBackend().api();
    expect((await api.merch()).map((p) => p.name), ['Tour T-shirt', 'Poster', 'Tote bag']);
  });
}
