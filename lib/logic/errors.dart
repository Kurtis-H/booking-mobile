import '../api/booking_api.dart';

/// Turn an order failure into something a buyer can act on.
String orderErrorMessage(Object error) {
  if (error is ApiException) {
    if (error.isOffline) return "You're offline. Check your connection and try again.";
    if (error.statusCode == 409) return conflictMessage(error);
    switch (error.statusCode) {
      // Card checkout: a card or address that can't be used (400), a decline
      // (402) or the processor failing (502). The API's words are written for
      // buyers, say what to do, and never repeat the card number.
      case 400:
      case 402:
      case 502:
        return error.message;
      case 403:
        // A feature was switched off after the screen opened (GET /flags).
        if (error.message.contains('promo codes')) {
          return "Promo codes can't be used right now. Remove the code to place your order.";
        }
        if (error.message.contains('Paying by card')) {
          return "Card payment isn't available right now. Please try again.";
        }
        if (error.message.contains('Buying products')) {
          return "The shop has closed for now, so add-ons and merch can't be bought. They've been taken out of your order.";
        }
        return "That isn't available right now.";
      case 404:
        return 'One of those seats no longer exists. The seat map has been refreshed.';
      case 401:
        return 'Your session has ended. Please sign in again.';
      case 429:
        // Too many promo codes tried (pentest BP-10): the API's words, in minutes.
        if (error.message.contains('cards were refused')) {
          final rounded = ((error.retryAfterSeconds ?? 60) / 60).ceil();
          final minutes = rounded < 1 ? 1 : rounded;
          return 'Too many cards were refused. Please wait $minutes ${minutes == 1 ? 'minute' : 'minutes'} before trying again.';
        }
        if (error.message.contains('promo codes tried')) {
          final rounded = ((error.retryAfterSeconds ?? 60) / 60).ceil();
          final minutes = rounded < 1 ? 1 : rounded;
          return 'Too many promo codes tried. Please wait $minutes ${minutes == 1 ? 'minute' : 'minutes'} before trying another.';
        }
        final wait = error.retryAfterSeconds;
        return wait != null
            ? 'Too many requests. Please wait $wait seconds and try again.'
            : 'Too many requests. Please wait a moment and try again.';
    }
  }
  return 'Something went wrong placing your order. Please try again.';
}

/// Message for a screen that failed to load.
String loadErrorMessage(Object error) {
  if (error is ApiException) {
    if (error.isOffline) return "You're offline. Check your connection and try again.";
    if (error.statusCode == 404) return "We couldn't find that.";
  }
  return "We couldn't load this right now. Please try again.";
}

/// The API answers 409 for three reasons, and each needs its own words:
/// telling someone at the buyer limit that "someone took their seat" sends
/// them hunting for seats they can never buy.
String conflictMessage(ApiException error) {
  // The same checkout sent again (idempotency key): never a seat problem.
  if (isStillBeingPlaced(error)) {
    return 'Your order is still being placed. Check My orders in a moment before trying again.';
  }
  if (error.message.contains('used for a different order')) {
    return 'Your basket changed while an order was being placed. Check My orders, then try again.';
  }
  if (error.message.contains('held by another buyer')) {
    return 'Someone is holding one of those seats right now. The seat map has been refreshed, so please pick again.';
  }
  final limit = RegExp(r'at most (\d+) seats').firstMatch(error.message);
  if (limit != null) {
    return "You can have at most ${limit.group(1)} seats for one event, counting seats you've already bought and seats you're holding.";
  }
  // Shop conflicts (stock, add-ons, promo codes): the API's own words are
  // written for buyers, such as "Only 2 of Parking left".
  // The hold time limit (pentest BP-09) says when you can hold again.
  if (RegExp(r"left$|sold out$|promo code|Add-ons need|at most \d+ of |^You've held seats")
      .hasMatch(error.message)) {
    return error.message;
  }
  return 'Someone just took one of those seats. The seat map has been refreshed, so please pick again.';
}

/// A 409 about the checkout's idempotency key, not about seats or stock.
bool isCheckoutKeyConflict(ApiException error) =>
    error.statusCode == 409 &&
    (isStillBeingPlaced(error) || error.message.contains('used for a different order'));

/// What went wrong placing or changing a hold.
String holdErrorMessage(Object error) {
  if (error is ApiException) {
    if (error.isOffline) return "You're offline. Check your connection and try again.";
    if (error.statusCode == 409) return conflictMessage(error);
    if (error.statusCode == 401) return 'Your session has ended. Please sign in again.';
  }
  return "We couldn't hold those seats. Please try again.";
}

/// What went wrong cancelling an order. The API's 409s are written for buyers
/// ("This order is already cancelled"), so they're shown as they are.
String cancelErrorMessage(Object error) {
  if (error is ApiException) {
    if (error.isOffline) {
      return "You're offline, so we can't tell whether the order was cancelled. Check again when you're back online.";
    }
    if (error.statusCode == 409) return error.message;
    if (error.statusCode == 401) return 'Your session has ended. Please sign in again.';
    if (error.statusCode == 404) return "We couldn't find that order.";
  }
  return 'Something went wrong cancelling the order. Please try again.';
}
