import 'dart:convert';
import 'dart:math';

/// One idempotency key per checkout (api-performance-lab docs/idempotency.md).
///
/// Every try of the same basket gets the same key, so a retry after a timeout
/// or a second tap on Buy can't place a second order. A changed basket is a
/// different purchase and gets a new key. The card isn't part of the basket:
/// a buyer whose card was declined and who tries another is making the same
/// purchase, and the API frees a key when its order fails.
class CheckoutKey {
  CheckoutKey({Random? random}) : _random = random ?? Random.secure();

  final Random _random;
  String? _signature;
  String? _key;

  /// The key for this basket: the same as last time if the basket is unchanged.
  String keyFor(Object? basket) {
    final signature = jsonEncode(basket);
    if (signature != _signature || _key == null) {
      _signature = signature;
      _key = _newKey();
    }
    return _key!;
  }

  /// 32 random hex digits: within the API's 1 to 64 letters, digits, dashes or underscores.
  String _newKey() =>
      List.generate(16, (_) => _random.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
}
