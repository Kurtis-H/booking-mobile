import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:http/http.dart' as http;

import 'models.dart';

/// An error from the booking API, or a failure to reach it (statusCode 0).
class ApiException implements Exception {
  const ApiException(this.statusCode, this.message, {this.retryAfterSeconds});

  final int statusCode;
  final String message;
  final int? retryAfterSeconds;

  bool get isOffline => statusCode == 0;

  @override
  String toString() => 'ApiException($statusCode, $message)';
}

/// How many times to ask again while an earlier try of the same order is still being placed.
const stillPlacingTries = 4;

/// The API is still placing an earlier try of this order (same idempotency key).
bool isStillBeingPlaced(ApiException e) =>
    e.statusCode == 409 && e.message.contains('still being placed');

/// Merch per request; the API's maximum.
const merchPage = 100;

/// A guard against a server that keeps sending "next": 100 pages is 10,000 items.
const maxMerchPages = 100;

final _nextLink = RegExp(r';\s*rel="?next"?');
final _afterParam = RegExp(r'[?&]after=(\d+)');

/// The `after` cursor from a `Link: </products?limit=100&after=42>; rel="next"`
/// header, or null on the last page. Only the cursor is taken: the app builds
/// the next URL itself rather than following a URL from a response. A cursor
/// that doesn't move forward also ends paging, so a bad server can't loop us.
int? nextMerchCursor(String? link, int current) {
  if (link == null) return null;
  for (final part in link.split(',')) {
    if (!_nextLink.hasMatch(part)) continue;
    final digits = _afterParam.firstMatch(part)?.group(1);
    final after = digits == null || digits.length > 15 ? null : int.tryParse(digits);
    return after != null && after > current ? after : null;
  }
  return null;
}

/// Typed client for the booking API (api-performance-lab).
class BookingApi {
  BookingApi(
      {required this.baseUrl, http.Client? client, this.timeout = const Duration(seconds: 15)})
      : _client = client ?? http.Client();

  /// On the Android emulator, 10.0.2.2 is the host machine.
  static const defaultBaseUrl =
      String.fromEnvironment('API_URL', defaultValue: 'http://10.0.2.2:8000');

  final String baseUrl;
  final Duration timeout;
  final http.Client _client;

  /// The signed-in session, sent as `Authorization: Bearer` on every request
  /// that doesn't pass an API key. Set by [Session]; kept in memory only.
  String? sessionToken;

  /// Called when the API refuses [sessionToken] (it expired, or was ended
  /// elsewhere, such as by a password change).
  void Function()? onSessionEnded;

  /// Sign in with an email and password. Starts a session on the server.
  Future<SignedIn> login(String email, String password) async => SignedIn.fromJson(
        await _send('POST', '/auth/login', body: {'email': email, 'password': password}) as Json,
      );

  /// Start a sign-up. The API answers the same whether or not the email has
  /// an account; the account is made when the emailed code is used. Returns
  /// what to tell the person.
  Future<String> signUp(String name, String email, String password) async =>
      ((await _send('POST', '/auth/signup',
          body: {'name': name, 'email': email, 'password': password}) as Json)['detail'] as String);

  /// Finish a sign-up with the code from its email, and sign in.
  Future<SignedIn> confirmSignUp(String token) async => SignedIn.fromJson(
        await _send('POST', '/auth/signup/confirm', body: {'token': token}) as Json,
      );

  /// End this session on the server, so the token stops working everywhere.
  Future<void> logout(String token) => _send('POST', '/auth/logout', bearer: token);

  Future<EventPage> listEvents({required int limit, required int offset}) async =>
      EventPage.fromJson(await _send('GET', '/events?limit=$limit&offset=$offset') as Json);

  Future<EventSummary> getEvent(int id) async =>
      EventSummary.fromJson(await _send('GET', '/events/$id') as Json);

  /// Seats with this status: "available" (free for anyone), "held" (someone
  /// holds them, possibly you) or "sold".
  Future<List<Seat>> listSeats(
    int eventId, {
    required int limit,
    required int offset,
    String status = 'available',
  }) async {
    final filter = status == 'available' ? '' : '&status=$status';
    final page =
        await _send('GET', '/events/$eventId/seats?limit=$limit&offset=$offset$filter') as Json;
    return (page['items'] as List<dynamic>).map((s) => Seat.fromJson(s as Json)).toList();
  }

  /// Your hold on this event's seats, or null if you hold none.
  Future<Hold?> getHold(int eventId, String? apiKey) async {
    try {
      return Hold.fromJson(await _send('GET', '/events/$eventId/hold', apiKey: apiKey) as Json);
    } on ApiException catch (e) {
      if (e.statusCode == 404) return null;
      rethrow;
    }
  }

  /// Hold these seats (replacing any you hold for the event) and restart the timer.
  Future<Hold> holdSeats(int eventId, List<int> seatIds, String? apiKey) async => Hold.fromJson(
        await _send('PUT', '/events/$eventId/hold', body: {'seat_ids': seatIds}, apiKey: apiKey)
            as Json,
      );

  Future<void> releaseHold(int eventId, String? apiKey) =>
      _send('DELETE', '/events/$eventId/hold', apiKey: apiKey);

  /// Buy seats, and optionally products (product id -> quantity) with a promo code.
  ///
  /// With card checkout on, pay with [card], and give [shipTo] for merch. The
  /// card goes in this request only: never in a quote, never stored.
  ///
  /// With an [idempotencyKey] (see CheckoutKey), a retry of the same checkout
  /// can't place a second order. If an earlier try is still being placed, this
  /// waits as the API asks and tries again, up to [stillPlacingTries] times.
  Future<Order> createOrder(
    List<int> seatIds,
    String? apiKey, {
    Map<int, int> products = const {},
    String? promoCode,
    CardDetails? card,
    ShippingAddress? shipTo,
    String? idempotencyKey,
  }) async {
    final body = {
      ..._basket(seatIds, products, promoCode),
      if (card != null) 'payment': card.toJson(),
      if (shipTo != null) 'shipping_address': shipTo.toJson(),
    };
    for (var attempt = 1;; attempt++) {
      try {
        return Order.fromJson(
          await _send('POST', '/orders', body: body, apiKey: apiKey, idempotencyKey: idempotencyKey)
              as Json,
        );
      } on ApiException catch (e) {
        final again =
            idempotencyKey != null && isStillBeingPlaced(e) && attempt < stillPlacingTries;
        if (!again) rethrow;
        await Future<void>.delayed(stillPlacingWait * min(e.retryAfterSeconds ?? 1, 5));
      }
    }
  }

  /// How long one Retry-After second is while waiting for an earlier try; shorter in tests.
  Duration stillPlacingWait = const Duration(seconds: 1);

  /// What a basket would cost, promo code applied, without buying it.
  Future<Quote> quote(
    List<int> seatIds,
    String? apiKey, {
    Map<int, int> products = const {},
    String? promoCode,
  }) async =>
      Quote.fromJson(
        await _send('POST', '/quote', body: _basket(seatIds, products, promoCode), apiKey: apiKey)
            as Json,
      );

  /// An event's add-ons: parking, drink vouchers and so on.
  Future<List<Product>> eventProducts(int eventId) async =>
      ((await _send('GET', '/events/$eventId/products')) as List<dynamic>)
          .map((p) => Product.fromJson(p as Json))
          .toList();

  /// Merch, sold without a ticket.
  /// All merch, following the API's pages (see [nextMerchCursor]).
  Future<List<Product>> merch() async {
    final items = <Product>[];
    var after = 0;
    for (var page = 1;; page++) {
      String? link;
      final body = await _send('GET', '/products?limit=$merchPage&after=$after',
          onHeaders: (headers) => link = headers['link']);
      items.addAll((body as List<dynamic>).map((p) => Product.fromJson(p as Json)));
      final next = nextMerchCursor(link, after);
      if (next == null) return items;
      if (page >= maxMerchPages) {
        throw const ApiException(0, 'The shop has more merch than this app can show.');
      }
      after = next;
    }
  }

  /// The request body for an order or a quote. Empty parts are left out, so a
  /// seats-only order is the same request the app always sent.
  static Json _basket(List<int> seatIds, Map<int, int> products, String? promoCode) => {
        if (seatIds.isNotEmpty) 'seat_ids': seatIds,
        if (products.isNotEmpty)
          'products': [
            for (final entry in products.entries)
              if (entry.value > 0) {'product_id': entry.key, 'quantity': entry.value},
          ],
        if (promoCode != null && promoCode.isNotEmpty) 'promo_code': promoCode,
      };

  /// Which features are on: for this buyer with a key, for any visitor without.
  Future<Flags> flags(String? apiKey) async =>
      Flags.fromJson(await _send('GET', '/flags', apiKey: apiKey) as Json);

  /// How many orders [listOrders] asks for at a time.
  static const ordersPerPage = 50;

  /// Your orders, newest first, a page at a time: [offset] skips that many.
  Future<List<Order>> listOrders(String? apiKey, {int offset = 0}) async {
    final query = offset == 0 ? '' : '&offset=$offset';
    final page =
        await _send('GET', '/orders?limit=$ordersPerPage$query', apiKey: apiKey) as Json;
    return (page['items'] as List<dynamic>).map((o) => Order.fromJson(o as Json)).toList();
  }

  Future<Order> getOrder(int id, String? apiKey) async =>
      Order.fromJson(await _send('GET', '/orders/$id', apiKey: apiKey) as Json);

  /// Cancel your order for a full refund (until 24 hours before its first event).
  Future<Order> cancelOrder(int id, String? apiKey) async =>
      Order.fromJson(await _send('POST', '/orders/$id/cancel', apiKey: apiKey) as Json);

  /// Who a request is from, for every method that takes one: [apiKey] is a
  /// tester's API key; null means the signed-in session, if there is one.
  /// [bearer]: this session token instead of the current one.
  Future<Object?> _send(
    String method,
    String path, {
    Object? body,
    String? apiKey,
    String? bearer,
    String? idempotencyKey,
    void Function(Map<String, String> headers)? onHeaders,
  }) async {
    final request = http.Request(method, Uri.parse('$baseUrl$path'))
      ..headers['Accept'] = 'application/json';
    if (idempotencyKey != null) request.headers['Idempotency-Key'] = idempotencyKey;
    final session = bearer ?? sessionToken;
    if (apiKey != null) {
      request.headers['X-API-Key'] = apiKey;
    } else if (session != null) {
      request.headers['Authorization'] = 'Bearer $session';
    }
    if (body != null) {
      request.headers['Content-Type'] = 'application/json';
      request.body = jsonEncode(body);
    }

    final http.Response response;
    try {
      response = await http.Response.fromStream(await _client.send(request).timeout(timeout));
    } on SocketException {
      throw const ApiException(0, 'Network unreachable');
    } on TimeoutException {
      throw const ApiException(0, 'The request timed out');
    } on http.ClientException {
      throw const ApiException(0, 'Network unreachable');
    }

    if (response.statusCode == 401 &&
        bearer == null &&
        request.headers.containsKey('Authorization')) {
      onSessionEnded?.call();
    }
    if (response.statusCode == 204) return null;
    if (response.statusCode >= 200 && response.statusCode < 300) {
      onHeaders?.call(response.headers);
      return jsonDecode(utf8.decode(response.bodyBytes));
    }
    throw _toException(response);
  }

  ApiException _toException(http.Response response) {
    var message = response.reasonPhrase ?? 'Request failed (${response.statusCode})';
    try {
      final detail = (jsonDecode(response.body) as Json)['detail'];
      if (detail is String) {
        message = detail;
      } else if (detail is List) {
        message = 'Some of the details sent were not valid.';
      }
    } on FormatException {
      // Not JSON; keep the reason phrase.
    } on TypeError {
      // JSON but not an object; keep the reason phrase.
    }
    final retryAfter = int.tryParse(response.headers['retry-after'] ?? '');
    return ApiException(
      response.statusCode,
      message,
      retryAfterSeconds: (retryAfter != null && retryAfter > 0) ? retryAfter : null,
    );
  }

  void close() => _client.close();
}
