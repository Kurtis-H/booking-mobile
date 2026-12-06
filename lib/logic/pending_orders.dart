import 'dart:async';

import 'package:flutter/foundation.dart';

import '../api/booking_api.dart';
import '../api/models.dart';
import 'clock.dart';
import 'errors.dart';

/// Where a saved order stands.
enum PendingStatus { waiting, sending, placed, failed }

/// A checkout that couldn't reach the API, saved to send again.
///
/// It keeps its idempotency key, so every try is the same order to the API: if
/// a try did reach it and only the answer was lost, the next try gets that
/// order back instead of placing a second one (docs/idempotency.md in
/// api-performance-lab). Card details are never saved: a card checkout isn't
/// queued, and the buyer is told to try again online.
class PendingOrder {
  PendingOrder({
    required this.key,
    required this.seatIds,
    required this.products,
    required this.promoCode,
    required this.savedAt,
  });

  final String key;
  final List<int> seatIds;
  final Map<int, int> products;
  final String? promoCode;
  final DateTime savedAt;

  PendingStatus status = PendingStatus.waiting;
  int attempts = 0;

  /// Why it couldn't be placed, in words for the buyer.
  String? problem;

  /// The order, once placed.
  Order? order;
}

/// Sends one saved order. In the app this is BookingApi.createOrder.
typedef SendOrder = Future<Order> Function(PendingOrder pending);

/// Orders saved while offline, sent again when the API can be reached.
///
/// Oldest first, one at a time: the second can't take seats the first was
/// meant to get. While any wait, a timer tries every [interval]; the buyer
/// can also try at once. An order not placed within [maxAge] is given up on:
/// the seats it was for won't have been kept that long, and a buyer who
/// tapped Buy ten minutes ago shouldn't be charged by surprise now.
class PendingOrders extends ChangeNotifier {
  PendingOrders({
    required this.send,
    this.interval = const Duration(seconds: 15),
    this.maxAge = const Duration(minutes: 10),
  });

  final SendOrder send;
  final Duration interval;
  final Duration maxAge;

  static const tooLate =
      "This order wasn't placed: you were offline too long for the seats to be kept. "
      'Nothing was charged.';
  static const cardNotSaved =
      "You're offline. Card details are never saved on the phone, so try again "
      "when you're back online.";
  static const saved = "You're offline. Your order is saved and will be placed when you're back "
      'online, if the seats are still free. Nothing is charged until then.';

  final List<PendingOrder> _orders = [];
  Timer? _timer;
  bool _running = false;

  List<PendingOrder> get all => List.unmodifiable(_orders);
  bool get anyWaiting => _orders.any((o) => o.status == PendingStatus.waiting);

  /// Save a checkout that couldn't reach the API. Saving the same checkout
  /// (same key) again keeps the first.
  PendingOrder save({
    required String key,
    required List<int> seatIds,
    Map<int, int> products = const {},
    String? promoCode,
  }) {
    for (final o in _orders) {
      if (o.key == key && o.status != PendingStatus.failed) return o;
    }
    final order = PendingOrder(
      key: key,
      seatIds: List.unmodifiable(seatIds),
      products: Map.unmodifiable(products),
      promoCode: promoCode,
      savedAt: currentTime(),
    );
    _orders.add(order);
    _startTimer();
    notifyListeners();
    return order;
  }

  /// Try every waiting order now, oldest first. Stops at the first that still
  /// can't reach the API: the rest would fail the same way.
  Future<void> sendWaiting() async {
    if (_running) return;
    _running = true;
    try {
      for (final pending in _orders.where((o) => o.status == PendingStatus.waiting).toList()) {
        if (currentTime().difference(pending.savedAt) > maxAge) {
          pending
            ..status = PendingStatus.failed
            ..problem = tooLate;
          notifyListeners();
          continue;
        }
        pending
          ..status = PendingStatus.sending
          ..attempts += 1;
        notifyListeners();
        try {
          pending
            ..order = await send(pending)
            ..status = PendingStatus.placed;
        } on ApiException catch (e) {
          if (e.isOffline) {
            pending.status = PendingStatus.waiting;
            notifyListeners();
            break;
          }
          // The API answered: sold out, a refused code, signed out. Sending
          // it again would get the same answer.
          pending
            ..status = PendingStatus.failed
            ..problem = orderErrorMessage(e);
        }
        notifyListeners();
      }
    } finally {
      _running = false;
      if (!anyWaiting) _stopTimer();
    }
  }

  /// The buyer tapped Buy again and it went through: the saved copy (same
  /// key, so the same order) is done too, and won't be sent again.
  void markPlaced(String key, Order order) {
    for (final o in _orders) {
      if (o.key == key && o.status == PendingStatus.waiting) {
        o
          ..status = PendingStatus.placed
          ..order = order;
      }
    }
    if (!anyWaiting) _stopTimer();
    notifyListeners();
  }

  /// Forget every saved order, sent or not: on sign-out.
  void forgetAll() {
    _orders.clear();
    _stopTimer();
    notifyListeners();
  }

  /// Forget the placed and failed ones, once the buyer has seen them.
  void clearFinished() {
    _orders
        .removeWhere((o) => o.status == PendingStatus.placed || o.status == PendingStatus.failed);
    notifyListeners();
  }

  void _startTimer() {
    _timer ??= Timer.periodic(interval, (_) => sendWaiting());
  }

  void _stopTimer() {
    _timer?.cancel();
    _timer = null;
  }

  @override
  void dispose() {
    _stopTimer();
    super.dispose();
  }
}
