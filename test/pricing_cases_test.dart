// The fake backend prices promo codes the way the API does.
// test/fixtures/pricing-cases.json is a copy of the API's own cases
// (api-performance-lab, contracts/); CI fails if the copy differs from the
// API's, so both sides always run the same cases.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'support/fake_backend.dart';

void main() {
  final cases = (jsonDecode(File('test/fixtures/pricing-cases.json').readAsStringSync())
      as Map<String, dynamic>)['cases'] as List<dynamic>;

  group("the fake's promo pricing matches the API's", () {
    for (final raw in cases) {
      final c = raw as Map<String, dynamic>;
      test(c['name'] as String, () {
        final got = FakeBackend().promoFor(
          c['code'] as String?,
          c['seats_cents'] as int,
          c['products_cents'] as int,
        );
        if (c['error'] case final String error) {
          expect(got.problem, error);
        } else {
          expect(got.problem, isNull);
          expect(got.discount, c['discount_cents']);
        }
      });
    }
  });
}
