// The widget tests run against FakeBackend. The contract in pacts/ is what
// this app expects from the real API, and the API's own CI checks the real
// API against it. This test replays the same contract against the fake, so
// the fake can't quietly drift from the API the contract describes: the same
// status for every interaction, and the same fields, of the same JSON types,
// in every success body.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'support/fake_backend.dart';

typedef Json = Map<String, Object?>;

/// The contract's made-up buyers, as the fake's seeded ones.
const keys = {'key-user-98': 'key-user-1', 'key-user-99': 'key-user-2'};
const buyer = {'X-API-Key': 'key-user-1'};

/// The contract's account, which the states below create in the fake.
const email = 'buyer@example.test';
const password = 'correct horse battery staple';

Future<http.Response> send(
  http.Client client,
  String method,
  String path, {
  Map<String, String> headers = const {},
  Object? body,
}) async {
  final request = http.Request(method, Uri.parse('http://fake$path'))..headers.addAll(headers);
  if (body != null) {
    request.headers['Content-Type'] = 'application/json';
    request.body = jsonEncode(body);
  }
  return http.Response.fromStream(await client.send(request));
}

Future<Json> ok(Future<http.Response> response) async {
  final r = await response;
  expect(r.statusCode, inInclusiveRange(200, 299), reason: 'setting up the state: ${r.body}');
  return jsonDecode(r.body) as Json;
}

/// An account made as a buyer makes one: sign-up, then the code from the email.
Future<Json> signUp(FakeBackend fake, http.Client client) =>
    ok(send(client, 'POST', '/auth/signup/confirm',
        body: {'token': fake.pendingSignUp(email, 'Ada', password)}));

/// Put the fake into a provider state; returns the values the contract fills in.
Future<Map<String, Object>> given(FakeBackend fake, http.Client client, String? state) async {
  const eventId = 1;
  const seatId = 1;
  switch (state) {
    case null:
    case 'events exist':
    case 'an event with available seats exists':
      return {'eventId': eventId, 'seatId': seatId};
    case 'the shop has products':
      final addOns = jsonDecode((await send(client, 'GET', '/events/$eventId/products')).body)
          as List<Object?>;
      final merch =
          jsonDecode((await send(client, 'GET', '/products?limit=100')).body) as List<Object?>;
      final inStock = merch.cast<Json>().firstWhere((p) => p['stock_left'] != 0);
      return {
        'eventId': eventId,
        'seatId': seatId,
        'productId': (addOns.first! as Json)['id']!,
        'merchId': inStock['id']!,
      };
    case 'a seat has already been sold':
      fake.sellBehindTheScenes(seatId);
      return {'eventId': eventId, 'seatId': seatId};
    case 'the buyer holds a seat':
      await ok(send(client, 'PUT', '/events/$eventId/hold', headers: buyer, body: {
        'seat_ids': [seatId],
      }));
      fake.holdBehindTheScenes(2);
      return {'eventId': eventId, 'seatId': seatId, 'rivalSeatId': 2};
    case 'the buyer has an order':
      final order = await ok(send(client, 'POST', '/orders', headers: buyer, body: {
        'seat_ids': [seatId],
      }));
      return {'eventId': eventId, 'orderId': order['id']!};
    case 'a buyer has an account':
      await signUp(fake, client);
      return {'email': email};
    case 'card checkout is on':
      fake.setFlag('card_checkout', true);
      return {};
    case 'no account uses an email':
      return {'email': 'new@example.test'};
    case 'a sign-up is waiting on its email':
      return {'token': fake.pendingSignUp('new@example.test', 'Ada', password)};
    case 'a buyer is signed in':
      return {'token': (await signUp(fake, client))['token']!};
    case 'a buyer has signed out':
      final token = (await signUp(fake, client))['token']! as String;
      final out =
          await send(client, 'POST', '/auth/logout', headers: {'Authorization': 'Bearer $token'});
      expect(out.statusCode, 204);
      return {'token': token};
  }
  throw StateError('No setup for the provider state "$state": add it here');
}

String fill(String expression, Map<String, Object> values) =>
    expression.replaceAllMapped(RegExp(r'\$\{(\w+)\}'), (m) {
      final value = values[m.group(1)];
      if (value == null) throw StateError('The state gives no value for ${m.group(0)}');
      return '$value';
    });

/// Set `$.a[0].b` in decoded JSON (the paths Pact's generators use).
void setAt(Object? target, String path, Object value) {
  final steps = RegExp(r'([^.\[\]]+)|\[(\d+)\]')
      .allMatches(path.substring(2))
      .map<Object>((m) => m.group(2) != null ? int.parse(m.group(2)!) : m.group(1)!)
      .toList();
  var node = target;
  for (final (i, step) in steps.indexed) {
    final last = i == steps.length - 1;
    if (step is int) {
      final list = node! as List<Object?>;
      if (last) {
        list[step] = value;
      } else {
        node = list[step];
      }
    } else {
      final map = node! as Map<String, Object?>;
      if (last) {
        map[step as String] = value;
      } else {
        node = map[step];
      }
    }
  }
}

String kind(Object? v) => switch (v) {
      null => 'null',
      List<Object?>() => 'array',
      Map<String, Object?>() => 'object',
      num() => 'number',
      String() => 'string',
      bool() => 'bool',
      _ => v.runtimeType.toString(),
    };

/// Every field the contract's body has, the fake's has too, with the same JSON
/// type (null either side is allowed: the contract shows one example).
void expectSameShape(Object? actual, Object? expected, [String where = 'body']) {
  if (expected == null || actual == null) return;
  expect(kind(actual), kind(expected), reason: where);
  if (expected is List<Object?>) {
    final items = actual as List<Object?>;
    if (expected.isNotEmpty && items.isNotEmpty) {
      expectSameShape(items.first, expected.first, '$where[0]');
    }
    return;
  }
  if (expected is Map<String, Object?>) {
    final fields = actual as Map<String, Object?>;
    for (final MapEntry(:key, :value) in expected.entries) {
      expect(fields.containsKey(key), isTrue, reason: '$where has "$key"');
      expectSameShape(fields[key], value, '$where.$key');
    }
  }
}

void main() {
  final contract =
      jsonDecode(File('pacts/booking-mobile-booking-api.json').readAsStringSync()) as Json;
  final interactions = (contract['interactions']! as List<Object?>).cast<Json>();

  group('the fake API keeps the contract', () {
    for (final interaction in interactions) {
      test(interaction['description']! as String, () async {
        final fake = FakeBackend();
        final client = fake.client();
        final request = interaction['request']! as Json;
        final response = interaction['response']! as Json;
        final states = (interaction['providerStates'] as List<Object?>?) ?? const [];
        // Every state the interaction names, in order; their values together.
        final values = <String, Object>{};
        for (final state in states.isEmpty ? const <Object?>[null] : states) {
          final name = state == null ? null : (state as Json)['name'] as String?;
          values.addAll(await given(fake, client, name));
        }
        final generators = (request['generators'] as Json?) ?? const {};

        var path = request['path']! as String;
        if (generators['path'] case final Json g) path = fill(g['expression']! as String, values);
        final query = [
          for (final MapEntry(:key, :value)
              in ((request['query'] as Json?) ?? const <String, Object?>{}).entries)
            for (final v in value! as List<Object?>) '$key=${Uri.encodeQueryComponent('$v')}',
        ].join('&');

        final headers = <String, String>{};
        for (final MapEntry(:key, :value)
            in ((request['headers'] as Json?) ?? const <String, Object?>{}).entries) {
          final first = (value! as List<Object?>).first! as String;
          headers[key] = keys[first] ?? first;
        }
        if (generators['header'] case final Json g) {
          for (final MapEntry(:key, :value) in g.entries) {
            headers[key] = fill((value! as Json)['expression']! as String, values);
          }
        }

        Object? body;
        if (request['body'] case final Json b) {
          body = jsonDecode(jsonEncode(b['content']));
          if (generators['body'] case final Json g) {
            for (final MapEntry(:key, :value) in g.entries) {
              final filled = fill((value! as Json)['expression']! as String, values);
              setAt(body, key, int.tryParse(filled) ?? filled);
            }
          }
        }

        final call = http.Request(request['method']! as String,
            Uri.parse('http://fake$path${query.isEmpty ? '' : '?$query'}'))
          ..headers.addAll(headers);
        if (body != null) call.body = jsonEncode(body);
        final got = await http.Response.fromStream(await client.send(call));

        final status = response['status']! as int;
        expect(got.statusCode, status, reason: got.body);
        if (response['body'] case final Json b when status < 400) {
          expectSameShape(jsonDecode(got.body), b['content']);
        }
      });
    }
  });
}
