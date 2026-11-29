import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import 'api/booking_api.dart';
import 'api/models.dart';

/// Who is signed in. The booking API identifies buyers by API key; the demo
/// keys are public test data.
class Session extends ChangeNotifier {
  Session(this.api);

  /// A test buyer's key, for the demo button. Null in release builds: the
  /// compiler drops the string entirely, so it isn't shipped in the APK
  /// (mobile-security-lab MS-03).
  static const String? demoKey = kReleaseMode ? null : 'key-user-1';

  final BookingApi api;
  String? _apiKey;

  String? get apiKey => _apiKey;
  bool get isSignedIn => _apiKey != null;

  /// Which features are on for this buyer. Everything counts as on until the
  /// API says otherwise, or if it can't be asked: the API refuses a switched
  /// off feature itself, so the worst case is an order refused with a message.
  Flags flags = Flags.allOn;

  /// Ask the API again: at launch, on sign-in and sign-out, and after an
  /// order is refused because a feature was switched off.
  Future<void> refreshFlags() async {
    try {
      flags = await api.flags(_apiKey);
      notifyListeners();
    } on ApiException {
      // Keep what we had.
    }
  }

  /// Checks the key with a cheap authenticated call before accepting it.
  Future<void> signIn(String key) async {
    final trimmed = key.trim();
    if (trimmed.isEmpty) throw const SignInException('Enter an API key.');
    try {
      await api.listOrders(trimmed);
    } on ApiException catch (e) {
      if (e.statusCode == 401) throw const SignInException("That API key wasn't recognized.");
      throw const SignInException("We couldn't reach the booking service. Please try again.");
    }
    _apiKey = trimmed;
    notifyListeners();
    await refreshFlags();
  }

  void signOut() {
    _apiKey = null;
    notifyListeners();
    unawaited(refreshFlags());
  }
}

class SignInException implements Exception {
  const SignInException(this.message);
  final String message;
}

/// Makes the session (and its API client) available to every screen.
class SessionScope extends InheritedNotifier<Session> {
  const SessionScope({super.key, required Session session, required super.child})
      : super(notifier: session);

  static Session of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<SessionScope>();
    assert(scope != null, 'No SessionScope above this widget');
    return scope!.notifier!;
  }
}
