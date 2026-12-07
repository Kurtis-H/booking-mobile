import 'dart:async';
import 'dart:convert';

import 'package:booking_mobile/api/booking_api.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'fake_cards.dart';

/// An in-memory stand-in for the booking API that follows the real API's
/// rules: 401 for unknown keys, 404 for unknown ids, 409 for taken seats.
class FakeBackend {
  FakeBackend({int events = 30, int seatsPerEvent = 24}) {
    for (var e = 1; e <= events; e++) {
      this.events.add({
        'id': e,
        'name': 'Event $e',
        'venue': 'Venue ${(e - 1) % 3 + 1}',
        'starts_at': DateTime.utc(2027, 1, e + 1, 19).toIso8601String(),
        'time_zone': 'America/Denver',
      });
      for (var n = 0; n < seatsPerEvent; n++) {
        seats.add({
          'id': seats.length + 1,
          'event': e,
          'label': 'R${n ~/ 12 + 1}-${n % 12 + 1}',
          'price_cents': 2500 + (n ~/ 12) * 500,
          'status': 'available',
        });
      }
    }
  }

  /// Named events and a three-section theater for event 1, like the
  /// website's visual tests. Used by the golden (screenshot) tests.
  factory FakeBackend.showcase() => FakeBackend(events: 0).._fillShowcase();

  void _fillShowcase() {
    const names = [
      ('Jazz at the Grand', 'The Grand Theater', 86),
      ('Spring Symphony', 'Riverside Hall', 40),
      ('Comedy Night', 'The Blue Room', 12),
      ('Indie Showcase', 'Civic Arena', 0),
      ('Film Score Live', 'The Grand Theater', 64),
      ('Acoustic Sessions', 'Riverside Hall', 3),
    ];
    for (final (i, (name, venue, seatCount)) in names.indexed) {
      final id = i + 1;
      events.add({
        'id': id,
        'name': name,
        'venue': venue,
        'starts_at': DateTime.utc(2027, 3, 12 + i * 3, 19, 30).toIso8601String(),
        'time_zone': 'America/Denver',
      });
      if (id == 1) {
        _addLayout(id, const [
          ('Orchestra', 3, 14, 9000),
          ('Mezzanine', 2, 12, 6500),
          ('Balcony', 2, 10, 4000),
        ]);
      } else {
        for (var n = 1; n <= seatCount; n++) {
          seats.add({
            'id': seats.length + 1,
            'event': id,
            'label': 'S-$n',
            'price_cents': 3500,
            'status': 'available',
          });
        }
      }
    }
    _holdForSomeoneElse();
  }

  void _holdForSomeoneElse() =>
      // Someone else holds C-5, far into the future, so the map always shows a held seat.
      holdBehindTheScenes(seatId('C-5'), until: DateTime.utc(2100));

  void _addLayout(int eventId, List<(String, int, int, int)> sections) {
    const letters = 'ABCDEFGHJKLMNPQRSTUVWXYZ';
    var row = 0;
    for (final (section, rows, perRow, price) in sections) {
      for (var r = 0; r < rows; r++) {
        final letter = letters[row++];
        for (var n = 1; n <= perRow; n++) {
          seats.add({
            'id': seats.length + 1,
            'event': eventId,
            'label': '$letter-$n',
            'price_cents': price,
            // A few seats are already sold, as on the website's screenshots.
            'status': (letter == 'A' && n >= 6 && n <= 8) || (letter == 'D' && n <= 4)
                ? 'sold'
                : 'available',
            'section': section,
            'row': letter,
            'number': n,
          });
        }
      }
    }
  }

  static const validKeys = {'key-user-1', 'key-user-2'};

  /// The real API's seed data: every demo account uses this password.
  static const demoPassword = 'booking-demo-password';
  static const loginFailed = 'Email or password is incorrect';

  /// Email -> account. The demo accounts act as the demo keys' buyers.
  final accounts = <String, ({String owner, String name, String password})>{
    'user1@example.test': (owner: 'key-user-1', name: 'User 1', password: demoPassword),
    'user2@example.test': (owner: 'key-user-2', name: 'User 2', password: demoPassword),
  };

  /// Session token -> whose it is. Signing out revokes it.
  final sessions = <String, ({String owner, bool revoked})>{};

  /// Failed sign-ins per email; the account locks after 5.
  final loginFailures = <String, int>{};

  /// The real API's sign-up answers (app/routes/auth.py).
  static const checkEmail = 'Check your email to finish signing up. The link works for 24 hours.';
  static const badLink =
      'That sign-up link is wrong, used or expired. Sign up again for a new one.';

  /// Sign-up token -> the sign-up waiting on it (one use).
  final signups = <String, ({String email, String name, String password})>{};

  /// Every email the fake API "sent", newest last.
  final mail = <({String to, String subject, String? token})>[];

  /// A sign-up as /auth/signup leaves it; returns the token its email carries.
  String pendingSignUp(String email, String name, String password) {
    final token = 'fake-signup-${signups.length + 1}-${DateTime.now().microsecondsSinceEpoch}';
    signups[token] = (email: email.trim().toLowerCase(), name: name, password: password);
    return token;
  }

  /// End every session, as a password change would.
  void endAllSessions() {
    for (final token in sessions.keys.toList()) {
      sessions[token] = (owner: sessions[token]!.owner, revoked: true);
    }
  }

  http.Response? _auth(http.Request request, List<String> path,
      http.Response Function(Object body, [int status, Map<String, String> headers]) json) {
    if (path.length < 2 || path.length > 3 || path[0] != 'auth') return null;
    Map<String, dynamic> body() =>
        request.body.isEmpty ? {} : jsonDecode(request.body) as Map<String, dynamic>;
    String email(Object? value) => value is String ? value.trim().toLowerCase() : '';
    http.Response started(String owner, String address, int status) {
      final token = 'fake-session-${sessions.length + 1}';
      sessions[token] = (owner: owner, revoked: false);
      return json({
        'token': token,
        'expires_at': DateTime.now().toUtc().add(const Duration(hours: 12)).toIso8601String(),
        'user': {'id': 1, 'name': accounts[address]!.name, 'email': address, 'is_support': false},
      }, status);
    }

    switch ((request.method, path.sublist(1).join('/'))) {
      case ('POST', 'login'):
        {
          final b = body();
          final address = email(b['email']);
          final password = b['password'];
          if (address.isEmpty || password is! String || password.isEmpty) {
            return json({'detail': 'Some fields are missing'}, 422);
          }
          if ((loginFailures[address] ?? 0) >= 5) {
            return json({'detail': 'Too many failed sign-ins; try again later'}, 429,
                {'retry-after': '900'});
          }
          final account = accounts[address];
          if (account == null || account.password != password) {
            // Unknown emails count too, so the lock doesn't tell who has an account.
            loginFailures[address] = (loginFailures[address] ?? 0) + 1;
            return json({'detail': loginFailed}, 401);
          }
          return started(account.owner, address, 200);
        }
      case ('POST', 'signup'):
        {
          final b = body();
          final address = email(b['email']);
          final password = b['password'];
          final name = b['name'] is String ? (b['name'] as String).trim() : '';
          if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(address) ||
              password is! String ||
              name.isEmpty) {
            return json({'detail': 'Some fields are not valid'}, 422);
          }
          if (password.length < 12) return json({'detail': 'Use at least 12 characters'}, 400);
          // The same answer either way; only the email differs (pentest BP-13).
          if (accounts.containsKey(address)) {
            mail.add((to: address, subject: 'You already have an account', token: null));
          } else {
            final token = pendingSignUp(address, name, password);
            mail.add((
              to: address,
              subject: 'Confirm your email to finish signing up',
              token: token,
            ));
          }
          return json({'detail': checkEmail}, 202);
        }
      case ('POST', 'signup/confirm'):
        {
          final token = body()['token'];
          final pending = token is String ? signups.remove(token) : null;
          if (pending == null) return json({'detail': badLink}, 400);
          if (accounts.containsKey(pending.email)) {
            return json({'detail': 'That email has an account now. Sign in instead.'}, 409);
          }
          accounts[pending.email] =
              (owner: 'account:${pending.email}', name: pending.name, password: pending.password);
          return started('account:${pending.email}', pending.email, 201);
        }
      case ('POST', 'logout'):
        {
          final token = (request.headers['authorization'] ?? request.headers['Authorization'] ?? '')
              .replaceFirst('Bearer ', '');
          final session = sessions[token];
          if (session == null) {
            return json({'detail': 'Your session has ended. Please sign in again.'}, 401);
          }
          sessions[token] = (owner: session.owner, revoked: true);
          return http.Response('', 204);
        }
    }
    return null;
  }

  /// Whose request this is: a live session's owner, or a known API key.
  String? _caller(http.Request request) {
    final authorization = request.headers['authorization'] ?? request.headers['Authorization'];
    if (authorization != null && authorization.startsWith('Bearer ')) {
      final session = sessions[authorization.substring('Bearer '.length)];
      return session != null && !session.revoked ? session.owner : null;
    }
    final key = request.headers['X-API-Key'] ?? request.headers['x-api-key'];
    return validKeys.contains(key) ? key : null;
  }

  /// Feature flags, as an admin sets them. `onlyFor` stands in for a partial
  /// rollout: those buyers have the feature, and no one else does.
  final flags = <String, ({bool enabled, Set<String>? onlyFor})>{
    'shop': (enabled: true, onlyFor: null),
    'promo_codes': (enabled: true, onlyFor: null),
    // Off as the API starts: it makes a card part of every order.
    'card_checkout': (enabled: false, onlyFor: null),
  };

  /// Refused cards per buyer, for the card-testing limit (5, as in the API).
  final cardFailures = <String, int>{};

  void setFlag(String name, bool enabled, {Set<String>? onlyFor}) =>
      flags[name] = (enabled: enabled, onlyFor: onlyFor);

  bool flagOn(String name, String? user) {
    final flag = flags[name]!;
    if (!flag.enabled) return false;
    return flag.onlyFor == null || (user != null && flag.onlyFor!.contains(user));
  }

  final events = <Map<String, Object>>[];
  final seats = <Map<String, Object>>[];
  final orders = <Map<String, Object>>[];
  final requests = <String>[];

  /// Seat id -> who holds it and until when.
  final holds = <int, ({String owner, int event, DateTime until})>{};

  static const holdFor = Duration(minutes: 10);

  /// While set, POST /quote waits for it: a quote still in flight.
  Completer<void>? quoteGate;

  /// The fake server's clock, for holds. Tests can fix it.
  DateTime Function() now = DateTime.now;

  String? heldBy(int seatId) {
    final hold = holds[seatId];
    return hold != null && hold.until.isAfter(now()) ? hold.owner : null;
  }

  /// Another buyer holds a seat, behind the app's back.
  void holdBehindTheScenes(int seatId, {String owner = 'key-user-2', DateTime? until}) {
    final seat = seats.firstWhere((s) => s['id'] == seatId);
    holds[seatId] = (
      owner: owner,
      event: seat['event']! as int,
      until: until ?? now().add(holdFor),
    );
  }

  /// The id of event 1's seat with this label, in the showcase venue.
  int seatId(String label) =>
      seats.firstWhere((s) => s['event'] == 1 && s['label'] == label)['id']! as int;

  /// End every hold now, as if the clock had run out.
  void expireHolds() {
    for (final entry in holds.entries.toList()) {
      holds[entry.key] = (
        owner: entry.value.owner,
        event: entry.value.event,
        until: now().subtract(const Duration(seconds: 1)),
      );
    }
  }

  // ------------------------------------------------------------------ shop

  /// How many of each product are left; a product missing here has no limit.
  /// Add-ons are ids 2e-1 (Parking) and 2e (Drink voucher) for event e.
  final stock = <int, int>{1001: 3, 1002: 0};
  final promoUses = <String, int>{};

  static const merchItems = [
    (id: 1001, name: 'Tour T-shirt', description: 'Soft cotton, one size', price: 2500, max: 4),
    (id: 1002, name: 'Poster', description: 'A2, signed by the house band', price: 1200, max: 4),
    (
      id: 1003,
      name: 'Tote bag',
      description: 'Canvas, with the season line-up',
      price: 1800,
      max: 4
    ),
  ];

  Map<String, Object?> _product(int id) {
    if (id > 1000) {
      final m = merchItems.firstWhere((m) => m.id == id);
      return {
        'id': id,
        'event_id': null,
        'name': m.name,
        'description': m.description,
        'category': 'merch',
        'price_cents': m.price,
        'stock_left': stock[id],
        'max_per_order': m.max,
      };
    }
    final eventId = (id + 1) ~/ 2;
    final parking = id.isOdd;
    return {
      'id': id,
      'event_id': eventId,
      'name': parking ? 'Parking' : 'Drink voucher',
      'description': parking ? 'One car, in the venue lot' : 'Any drink at the bar',
      'category': parking ? 'parking' : 'food',
      'price_cents': parking ? 1500 : 800,
      'stock_left': parking ? (stock[id] ?? 40) : null,
      'max_per_order': parking ? 2 : 10,
    };
  }

  bool _productExists(int id) =>
      merchItems.any((m) => m.id == id) ||
      (id >= 1 && id <= 2 * events.length && events.any((e) => e['id'] == (id + 1) ~/ 2));

  int? _stockLeft(int id) => _product(id)['stock_left'] as int?;

  /// The API's seeded promo codes (app/seed.py in api-performance-lab).
  static const promoCodes = <String,
      ({
    int? percentOff,
    int? amountOffCents,
    String appliesTo,
    int minTotalCents,
    int? maxUses,
    bool expired
  })>{
    'WELCOME10': (
      percentOff: 10,
      amountOffCents: null,
      appliesTo: 'all',
      minTotalCents: 0,
      maxUses: null,
      expired: false
    ),
    'SEATS20': (
      percentOff: 20,
      amountOffCents: null,
      appliesTo: 'seats',
      minTotalCents: 0,
      maxUses: 500,
      expired: false
    ),
    'SHOP5': (
      percentOff: null,
      amountOffCents: 500,
      appliesTo: 'products',
      minTotalCents: 2000,
      maxUses: null,
      expired: false
    ),
    'EXPIRED': (
      percentOff: 50,
      amountOffCents: null,
      appliesTo: 'all',
      minTotalCents: 0,
      maxUses: null,
      expired: true
    ),
  };

  /// A promo code's discount, by the API's rules (app/shop.py): codes are
  /// case-insensitive, a percentage rounds down to the cent, a fixed amount is
  /// never more than what it applies to, and the minimum counts the whole order.
  /// test/pricing_cases_test.dart checks this against the API's own cases.
  ({int discount, String? problem}) promoFor(String? code, int seatsCents, int productsCents) {
    if (code == null || code.isEmpty) return (discount: 0, problem: null);
    final upper = code.toUpperCase();
    final promo = promoCodes[upper];
    if (promo == null) return (discount: 0, problem: "That promo code isn't valid");
    if (promo.expired) return (discount: 0, problem: 'That promo code has expired');
    if (promo.maxUses case final max? when (promoUses[upper] ?? 0) >= max) {
      return (discount: 0, problem: 'That promo code has been used up');
    }
    final eligible = switch (promo.appliesTo) {
      'seats' => seatsCents,
      'products' => productsCents,
      _ => seatsCents + productsCents,
    };
    if (eligible == 0) {
      final what = promo.appliesTo == 'seats' ? 'seats' : 'add-ons and merch';
      return (discount: 0, problem: 'That promo code only applies to $what');
    }
    if (seatsCents + productsCents < promo.minTotalCents) {
      final dollars = (promo.minTotalCents / 100).toStringAsFixed(2);
      return (discount: 0, problem: 'That promo code needs an order of at least \$$dollars');
    }
    final discount = promo.percentOff != null
        ? eligible * promo.percentOff! ~/ 100
        : (promo.amountOffCents! < eligible ? promo.amountOffCents! : eligible);
    return (discount: discount, problem: null);
  }

  /// Set to make the next order fail with this status (and optional Retry-After).
  int? failNextOrderWith;

  /// Set to place the next order but lose the answer, as when the connection
  /// drops after paying: the app sees a network error.
  bool loseNextOrderAnswer = false;

  /// "owner key" -> the order placed with that Idempotency-Key, and its body.
  final orderKeys = <String, ({String body, int orderId})>{};

  /// The Idempotency-Key of every order request, in order (null when none was sent).
  final orderKeysSent = <String?>[];
  String? retryAfter;
  bool offline = false;

  BookingApi api() => BookingApi(baseUrl: 'http://fake', client: MockClient(_handle));

  /// The fake as a plain HTTP client, for tests that send their own requests
  /// (such as replaying the Pact contract against it). Base URL: http://fake.
  http.Client client() => MockClient(_handle);

  List<Map<String, Object>> _available(int eventId) => seats
      .where((s) =>
          s['event'] == eventId && s['status'] == 'available' && heldBy(s['id']! as int) == null)
      .toList();

  Map<String, Object> _seatOut(Map<String, Object> s) => {
        'id': s['id']!,
        'label': s['label']!,
        'price_cents': s['price_cents']!,
        'status': s['status']!,
        // Like an API from before venue layouts, unless the seat has them.
        for (final field in ['section', 'row', 'number'])
          if (s[field] case final value?) field: value,
      };

  void sellBehindTheScenes(int seatId) =>
      seats.firstWhere((s) => s['id'] == seatId)['status'] = 'sold';

  Future<http.Response> _handle(http.Request request) async {
    if (offline) throw http.ClientException('offline');
    requests.add('${request.method} ${request.url.path}');
    final path = request.url.pathSegments;
    final q = request.url.queryParameters;
    final limit = int.tryParse(q['limit'] ?? '') ?? 20;
    final offset = int.tryParse(q['offset'] ?? '') ?? 0;
    final key = request.headers['X-API-Key'] ??
        request.headers['x-api-key'] ??
        request.headers['authorization'] ??
        request.headers['Authorization'];
    final user = _caller(request);

    http.Response json(Object body, [int status = 200, Map<String, String> headers = const {}]) =>
        http.Response(jsonEncode(body), status,
            headers: {'content-type': 'application/json', ...headers});
    http.Response notFound(String what) => json({'detail': '$what not found'}, 404);

    if (_auth(request, path, json) case final response?) return response;

    if (request.method == 'GET' && path.length == 1 && path[0] == 'flags') {
      if (key != null && user == null) return json({'detail': 'Unknown API key'}, 401);
      return json({
        'shop': flagOn('shop', user),
        'promo_codes': flagOn('promo_codes', user),
        'card_checkout': flagOn('card_checkout', user),
      });
    }
    if (request.method == 'GET' && path.length == 1 && path[0] == 'products') {
      // Paged by id like the real API: up to `limit`, and a Link header while there's more.
      final limit = int.tryParse(q['limit'] ?? '50') ?? -1;
      final after = int.tryParse(q['after'] ?? '0') ?? -1;
      if (limit < 1 || limit > 100 || after < 0) {
        return json({
          'detail': [
            {'msg': 'invalid paging'}
          ]
        }, 422);
      }
      final rest = [
        for (final m in merchItems)
          if (m.id > after) m.id
      ];
      final page = rest.take(limit).toList();
      return json(
          [for (final id in page) _product(id)],
          200,
          {
            if (rest.length > limit)
              'link': '</products?limit=$limit&after=${page.last}>; rel="next"',
          });
    }
    if (request.method == 'GET' &&
        path.length == 3 &&
        path[0] == 'events' &&
        path[2] == 'products') {
      final id = int.tryParse(path[1]) ?? 0;
      if (!events.any((e) => e['id'] == id)) return notFound('Event');
      return json([_product(2 * id - 1), _product(2 * id)]);
    }
    if (request.method == 'POST' && path.length == 1 && path[0] == 'quote') {
      if (user == null) return json({'detail': 'Unknown API key'}, 401);
      if (quoteGate case final gate?) await gate.future;
      final quoteBody = jsonDecode(request.body) as Map<String, dynamic>;
      // A quote is only a price: its schema has no card or address.
      if (quoteBody.containsKey('payment') || quoteBody.containsKey('shipping_address')) {
        return json({
          'detail': [
            {
              'type': 'extra_forbidden',
              'loc': ['body', 'payment'],
              'msg': 'Extra inputs are not permitted'
            }
          ]
        }, 422);
      }
      final priced = _price(user, quoteBody);
      if (priced.error case final error?) return json({'detail': error.$1}, error.$2);
      return json({
        'seats_cents': priced.seatsCents,
        'products_cents': priced.productsCents,
        'subtotal_cents': priced.seatsCents + priced.productsCents,
        'discount_cents': priced.discount,
        'total_cents': priced.seatsCents + priced.productsCents - priced.discount,
      });
    }
    if (request.method == 'GET' && path.length == 1 && path[0] == 'events') {
      final page = events
          .skip(offset)
          .take(limit)
          .map((e) => {...e, 'available_seats': _available(e['id']! as int).length});
      return json(
          {'items': page.toList(), 'total': events.length, 'limit': limit, 'offset': offset});
    }
    if (path.length >= 2 &&
        path[0] == 'events' &&
        (request.method == 'GET' || (path.length == 3 && path[2] == 'hold'))) {
      final id = int.tryParse(path[1]);
      final event = events.where((e) => e['id'] == id).firstOrNull;
      if (event == null) return notFound('Event');
      if (path.length == 2) return json({...event, 'available_seats': _available(id!).length});
      if (path[2] == 'hold') {
        if (user == null) return json({'detail': 'Unknown API key'}, 401);
        final eventId = id!;
        if (request.method == 'DELETE') {
          holds.removeWhere((_, h) => h.owner == user && h.event == eventId);
          return http.Response('', 204);
        }
        if (request.method == 'GET') {
          final mine = holds.entries
              .where((e) =>
                  e.value.owner == user &&
                  e.value.event == eventId &&
                  e.value.until.isAfter(now()) &&
                  seats.any((s) => s['id'] == e.key && s['status'] == 'available'))
              .toList();
          if (mine.isEmpty) return json({'detail': "You don't hold any seats for this event"}, 404);
          return json({
            'event_id': eventId,
            'seat_ids': (mine.map((e) => e.key).toList()..sort()),
            'expires_at': mine.first.value.until.toUtc().toIso8601String(),
          });
        }
        final ids =
            ((jsonDecode(request.body) as Map<String, dynamic>)['seat_ids'] as List<dynamic>)
                .cast<int>();
        final chosen = ids
            .map((sid) => seats.where((s) => s['id'] == sid && s['event'] == eventId).firstOrNull);
        if (chosen.any((s) => s == null)) return notFound('Seat');
        if (chosen.any((s) => s!['status'] != 'available')) {
          return json({'detail': 'One or more seats are already taken'}, 409);
        }
        if (ids.any((sid) => ![null, user].contains(heldBy(sid)))) {
          return json({'detail': 'One or more seats are held by another buyer'}, 409);
        }
        holds.removeWhere((_, h) => h.owner == user && h.event == eventId);
        final until = now().add(holdFor);
        for (final sid in ids) {
          holds[sid] = (owner: user, event: eventId, until: until);
        }
        return json({
          'event_id': eventId,
          'seat_ids': ids.toList()..sort(),
          'expires_at': until.toUtc().toIso8601String(),
        });
      }
      if (path[2] == 'seats') {
        final status = q['status'] ?? 'available';
        bool matches(Map<String, Object> s) {
          final held = heldBy(s['id']! as int) != null;
          return switch (status) {
            'held' => s['status'] == 'available' && held,
            'available' => s['status'] == 'available' && !held,
            _ => s['status'] == status,
          };
        }

        final page = seats
            .where((s) => s['event'] == id && matches(s))
            .skip(offset)
            .take(limit)
            .map((s) => {..._seatOut(s), 'status': status})
            .toList();
        return json({'items': page, 'limit': limit, 'offset': offset});
      }
    }
    if (path.isNotEmpty && path[0] == 'orders') {
      if (user == null) return json({'detail': 'Unknown API key'}, 401);
      if (request.method == 'POST' && path.length == 3 && path[2] == 'cancel') {
        final order =
            orders.where((o) => o['id'] == int.tryParse(path[1]) && o['owner'] == user).firstOrNull;
        if (order == null) return notFound('Order');
        final (body, status) = _cancel(order);
        return json(body, status);
      }
      if (request.method == 'POST') {
        if (failNextOrderWith != null) {
          final status = failNextOrderWith!;
          failNextOrderWith = null;
          return json(
              {'detail': 'failed'}, status, {if (retryAfter != null) 'retry-after': retryAfter!});
        }
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        // Idempotency-Key, as the API does it (docs/idempotency.md): the same
        // key and body give back the first order; another body is refused.
        final idemKey = request.headers['Idempotency-Key'] ?? request.headers['idempotency-key'];
        orderKeysSent.add(idemKey);
        if (idemKey != null) {
          if (orderKeys['$user $idemKey'] case final earlier?) {
            if (earlier.body != request.body) {
              return json(
                  {'detail': 'This Idempotency-Key was already used for a different order.'}, 409);
            }
            final placed = orders.firstWhere((o) => o['id'] == earlier.orderId);
            return json(_public(placed), 201, {'idempotent-replayed': 'true'});
          }
        }
        final paying = _checkout(user, body);
        if (paying.error case final error?) return json({'detail': error.$1}, error.$2, error.$3);
        final ids = (body['seat_ids'] as List<dynamic>? ?? const []).cast<int>();
        final chosen = ids.map((id) => seats.where((s) => s['id'] == id).firstOrNull).toList();
        if (chosen.any((s) => s == null)) return notFound('Seat');
        final priced = _price(user, body);
        if (priced.error case final error?) return json({'detail': error.$1}, error.$2);
        if (chosen.any((s) => s!['status'] != 'available')) {
          return json({'detail': 'One or more seats are already taken'}, 409);
        }
        if (chosen.any((s) => ![null, user].contains(heldBy(s!['id']! as int)))) {
          return json({'detail': 'One or more seats are held by another buyer'}, 409);
        }
        Map<String, Object>? payment;
        if (paying.card case final card?) {
          // Merch is shipped; tickets and add-ons aren't.
          final ships = priced.lines.any((l) => l.id > 1000);
          if (ships && paying.address == null) {
            return json({'detail': 'Add a shipping address for the merch.'}, 400);
          }
          if (!ships && paying.address != null) {
            return json(
                {'detail': 'Only merch is shipped: leave out the shipping address for this order.'},
                400);
          }
          final digits = digitsOf(card['number'] as String);
          final (brand, outcome) = testCards[digits]!;
          if (outcome != 'approved') {
            final (status, detail) = declines[outcome]!;
            if (status == 402) cardFailures[user] = (cardFailures[user] ?? 0) + 1;
            return json({'detail': detail}, status);
          }
          payment = {'brand': brand, 'last4': digits.substring(digits.length - 4)};
        }
        for (final s in chosen) {
          s!['status'] = 'sold';
        }
        for (final line in priced.lines) {
          final left = _stockLeft(line.id);
          if (left != null) stock[line.id] = left - line.quantity;
        }
        if (priced.code case final code?) promoUses[code] = (promoUses[code] ?? 0) + 1;
        final starts = chosen
            .map((s) => DateTime.parse(
                events.firstWhere((e) => e['id'] == s!['event'])['starts_at']! as String))
            .toList()
          ..sort();
        final order = <String, Object>{
          'id': orders.length + 1,
          'reference': referenceFor(orders.length + 1),
          'owner': user,
          'status': 'paid',
          'refund_cents': 0,
          if (starts.isNotEmpty)
            'cancel_by': starts.first.subtract(const Duration(hours: 24)).toIso8601String(),
          'products': [
            for (final line in priced.lines)
              {
                'product_id': line.id,
                'name': _product(line.id)['name']!,
                'quantity': line.quantity,
                'price_cents': _product(line.id)['price_cents']!,
              }
          ],
          'discount_cents': priced.discount,
          if (priced.code != null) 'promo_code': priced.code!,
          'total_cents': priced.seatsCents + priced.productsCents - priced.discount,
          'created_at': DateTime.utc(2026, 11, 26, 15).toIso8601String(),
          'items': [
            for (final s in chosen)
              {'seat_id': s!['id']!, 'label': s['label']!, 'price_cents': s['price_cents']!}
          ],
          if (payment != null) 'payment': payment,
          if (paying.address case final address?) 'shipping_address': address,
        };
        orders.add(order);
        if (idemKey != null) {
          orderKeys['$user $idemKey'] = (body: request.body, orderId: order['id']! as int);
        }
        if (loseNextOrderAnswer) {
          loseNextOrderAnswer = false;
          throw http.ClientException('connection lost after the order was placed');
        }
        return json(_public(order), 201);
      }
      if (path.length == 1) {
        // Newest first, a page at a time, as the API does.
        final limit = int.tryParse(request.url.queryParameters['limit'] ?? '') ?? 20;
        final offset = int.tryParse(request.url.queryParameters['offset'] ?? '') ?? 0;
        final mine = orders
            .where((o) => o['owner'] == user)
            .toList()
            .reversed
            .skip(offset)
            .take(limit)
            .map(_public)
            .toList();
        return json({'items': mine, 'limit': limit, 'offset': offset});
      }
      final order =
          orders.where((o) => o['id'] == int.tryParse(path[1]) && o['owner'] == user).firstOrNull;
      return order == null ? notFound('Order') : json(_public(order));
    }
    return notFound('Route');
  }

  Map<String, Object> _public(Map<String, Object> o) => Map.of(o)..remove('owner');

  /// The card and address to use, checked the way the API does
  /// (app/routes/orders.py): required with card checkout on, refused with it off.
  ({
    Map<String, dynamic>? card,
    Map<String, Object>? address,
    (String, int, Map<String, String>)? error,
  }) _checkout(String user, Map<String, dynamic> body) {
    final card = body['payment'] as Map<String, dynamic>?;
    final given = body['shipping_address'] as Map<String, dynamic>?;
    if (!flagOn('card_checkout', user)) {
      if (card != null || given != null) {
        return (
          card: null,
          address: null,
          error: (
            "Paying by card at checkout, with a shipping address for merch isn't available to you yet",
            403,
            const <String, String>{},
          ),
        );
      }
      return (card: null, address: null, error: null);
    }
    if (card == null) {
      return (
        card: null,
        address: null,
        error: ('Add a card to pay with.', 400, const <String, String>{})
      );
    }
    if ((cardFailures[user] ?? 0) >= 5) {
      return (
        card: null,
        address: null,
        error: (
          'Too many cards were refused. Please wait before trying another.',
          429,
          const {'retry-after': '900'},
        ),
      );
    }
    if (cardProblem(card) case final problem?) {
      cardFailures[user] = (cardFailures[user] ?? 0) + 1;
      return (card: null, address: null, error: (problem, 400, const <String, String>{}));
    }
    Map<String, Object>? address;
    if (given != null) {
      final state = (given['state'] as String).trim().toUpperCase();
      if (!fakeUsStates.contains(state)) {
        return (
          card: null,
          address: null,
          error: ('Enter a two-letter US state code, such as UT.', 400, const <String, String>{}),
        );
      }
      final postal = (given['postal_code'] as String).trim();
      if (!RegExp(r'^\d{5}(-\d{4})?$').hasMatch(postal)) {
        return (
          card: null,
          address: null,
          error: ('Enter a ZIP code: 12345 or 12345-6789.', 400, const <String, String>{}),
        );
      }
      final line2 = (given['line2'] as String?)?.trim();
      address = {
        'name': (given['name'] as String).trim(),
        'line1': (given['line1'] as String).trim(),
        if (line2 != null && line2.isNotEmpty) 'line2': line2,
        'city': (given['city'] as String).trim(),
        'state': state,
        'postal_code': postal,
        'country': 'US',
      };
    }
    return (card: card, address: address, error: null);
  }

  /// Price a basket with the API's rules: products exist and are in stock,
  /// add-ons need a seat at their event, and the promo code can be used.
  ({
    int seatsCents,
    int productsCents,
    int discount,
    String? code,
    List<({int id, int quantity})> lines,
    (String, int)? error,
  }) _price(String user, Map<String, dynamic> body) {
    final seatIds = (body['seat_ids'] as List<dynamic>? ?? const []).cast<int>();
    final chosen = seats.where((s) => seatIds.contains(s['id'])).toList();
    final lines = [
      for (final l in (body['products'] as List<dynamic>? ?? const []))
        (id: (l as Map)['product_id'] as int, quantity: l['quantity'] as int),
    ];
    final seatsCents = chosen.fold<int>(0, (sum, s) => sum + (s['price_cents']! as int));
    ({
      int seatsCents,
      int productsCents,
      int discount,
      String? code,
      List<({int id, int quantity})> lines,
      (String, int)? error,
    }) fail(String message, [int status = 409]) => (
          seatsCents: 0,
          productsCents: 0,
          discount: 0,
          code: null,
          lines: const [],
          error: (message, status),
        );
    // The API checks flags itself: hiding a feature in the app isn't enough.
    if (lines.isNotEmpty && !flagOn('shop', user)) {
      return fail("Buying products (merch and event add-ons) isn't available to you yet", 403);
    }
    final askedCode = body['promo_code'] as String?;
    if (askedCode != null && askedCode.isNotEmpty && !flagOn('promo_codes', user)) {
      return fail("Using promo codes isn't available to you yet", 403);
    }

    if (seatIds.isEmpty && lines.isEmpty) return fail('Order at least one seat or product', 422);
    var productsCents = 0;
    for (final line in lines) {
      if (!_productExists(line.id)) return fail('Product not found', 404);
      final product = _product(line.id);
      final left = product['stock_left'] as int?;
      if (left == 0) return fail('${product['name']} is sold out');
      if (left != null && line.quantity > left) {
        return fail('Only $left of ${product['name']} left');
      }
      productsCents += (product['price_cents']! as int) * line.quantity;
      final eventId = product['event_id'] as int?;
      if (eventId != null) {
        final here = chosen.any((s) => s['event'] == eventId);
        final before = orders.any((o) =>
            o['owner'] == user &&
            o['status'] == 'paid' &&
            (o['items']! as List<Object?>).any((i) =>
                seats.firstWhere((s) => s['id'] == (i! as Map)['seat_id'])['event'] == eventId));
        if (!here && !before) {
          return fail(
              "Add-ons need a seat at their event, in this order or one you've already bought");
        }
      }
    }
    final code = (body['promo_code'] as String?)?.toUpperCase();
    final promo = promoFor(code, seatsCents, productsCents);
    if (promo.problem case final problem?) return fail(problem);
    return (
      seatsCents: seatsCents,
      productsCents: productsCents,
      discount: promo.discount,
      code: code,
      lines: lines,
      error: null,
    );
  }

  /// BK-7Q4M-2223 for order 1: real references are random; these are predictable.
  static String referenceFor(int id) =>
      'BK-7Q4M-${id.toString().padLeft(4, '0').split('').map((d) => '23456789AB'[int.parse(d)]).join()}';

  /// Cancel as the API does: refund in full, put the seats back on sale.
  (Object, int) _cancel(Map<String, Object> order) {
    if (order['status'] == 'cancelled') {
      return ({'detail': 'This order is already cancelled'}, 409);
    }
    final cancelBy = order['cancel_by'] as String?;
    if (cancelBy != null && !now().isBefore(DateTime.parse(cancelBy))) {
      return (
        {'detail': 'Cancellations close 24 hours before the event. Contact support for help.'},
        409,
      );
    }
    for (final item in order['items']! as List<Object?>) {
      final seatId = (item! as Map)['seat_id'];
      seats.firstWhere((s) => s['id'] == seatId)['status'] = 'available';
    }
    for (final line in (order['products'] as List<Object?>?) ?? const []) {
      final l = line! as Map;
      final id = l['product_id'] as int;
      final left = _stockLeft(id);
      if (left != null) stock[id] = left + (l['quantity'] as int);
    }
    order
      ..['status'] = 'cancelled'
      ..['cancelled_at'] = now().toUtc().toIso8601String()
      ..['refund_cents'] = order['total_cents']!;
    return (_public(order), 200);
  }
}
