import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import 'api/booking_api.dart';
import 'api/models.dart';
import 'logic/pending_orders.dart';

/// Who is signed in. People sign in with an email and password, which starts
/// a session on the server; the API client sends it with every request. The
/// session is kept in memory only, so it goes when the app is closed, and
/// signing out ends it on the server too. Testers can still use an API key.
class Session extends ChangeNotifier {
  Session(this.api) {
    api.onSessionEnded = _sessionEnded;
    pending = PendingOrders(
      send: (o) => api.createOrder(
        o.seatIds,
        _apiKey,
        products: o.products,
        promoCode: o.promoCode,
        idempotencyKey: o.key,
      ),
    );
  }

  /// Checkouts saved while offline (logic/pending_orders.dart). Cleared on
  /// sign-out: a saved order must never be placed for whoever signs in next.
  late final PendingOrders pending;

  @override
  void dispose() {
    pending.dispose();
    super.dispose();
  }

  /// A demo account from the API's seed data, for the demo button. Null in
  /// release builds: the compiler drops the strings, so they aren't shipped in
  /// the APK (mobile-security-lab MS-03).
  static const String? demoEmail = kReleaseMode ? null : 'user1@example.test';
  static const String? demoPassword = kReleaseMode ? null : 'booking-demo-password';

  static const sessionEnded = 'Your session has ended. Please sign in again.';
  static const minPasswordLength = 12;

  final BookingApi api;
  String? _apiKey;

  /// Why you were signed out, when it wasn't by choice.
  String? notice;

  /// A tester's API key, to pass the API client. Null otherwise: signed in
  /// with a session (the client sends that itself), or signed out.
  String? get apiKey => _apiKey;
  bool get isSignedIn => _apiKey != null || api.sessionToken != null;
  bool get usesSession => api.sessionToken != null;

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

  /// Sign in with an email and password.
  Future<void> signIn(String email, String password) async {
    if (email.trim().isEmpty || password.isEmpty) {
      throw const SignInException('Enter your email and password.');
    }
    await _start(() => api.login(email, password));
  }

  /// Start a sign-up: the API emails a code (or, for an email that already
  /// has an account, a note saying so). The answer is the same either way.
  Future<void> signUp(String name, String email, String password) async {
    if (name.trim().isEmpty || email.trim().isEmpty || password.isEmpty) {
      throw const SignInException('Enter your name, email and a password.');
    }
    try {
      await api.signUp(name.trim(), email, password);
    } on ApiException catch (e) {
      throw SignInException(signInErrorMessage(e));
    }
  }

  /// Finish a sign-up with the code from the email, and sign in.
  Future<void> confirmSignUp(String code) async {
    final trimmed = code.trim();
    if (trimmed.isEmpty) throw const SignInException('Paste the code from the email.');
    // The API's own shape for a code; anything else was mis-pasted.
    if (!RegExp(r'^[A-Za-z0-9_-]{20,100}$').hasMatch(trimmed)) {
      throw const SignInException("That code isn't right. Copy it from the email again.");
    }
    await _start(() => api.confirmSignUp(trimmed));
  }

  Future<void> _start(Future<SignedIn> Function() call) async {
    final SignedIn signedIn;
    try {
      signedIn = await call();
    } on ApiException catch (e) {
      throw SignInException(signInErrorMessage(e));
    }
    _apiKey = null;
    api.sessionToken = signedIn.token;
    notice = null;
    notifyListeners();
    await refreshFlags();
  }

  /// For testers: checks the key with a cheap authenticated call first.
  Future<void> signInWithKey(String key) async {
    final trimmed = key.trim();
    if (trimmed.isEmpty) throw const SignInException('Enter an API key.');
    try {
      await api.listOrders(trimmed);
    } on ApiException catch (e) {
      if (e.statusCode == 401) throw const SignInException("That API key wasn't recognized.");
      throw const SignInException("We couldn't reach the booking service. Please try again.");
    }
    api.sessionToken = null;
    _apiKey = trimmed;
    notice = null;
    notifyListeners();
    await refreshFlags();
  }

  void signOut() {
    final token = api.sessionToken;
    // Already signed out, such as by a session that ended: keep the notice.
    if (token == null && _apiKey == null) return;
    if (token != null) {
      // End it on the server too. If that fails (offline), it's gone from the
      // app anyway, and expires on its own.
      unawaited(_endOnServer(token));
    }
    api.sessionToken = null;
    _apiKey = null;
    notice = null;
    pending.forgetAll();
    notifyListeners();
    unawaited(refreshFlags());
  }

  Future<void> _endOnServer(String token) async {
    try {
      await api.logout(token);
    } on ApiException {
      // Nothing more to do.
    }
  }

  void _sessionEnded() {
    if (api.sessionToken == null) return;
    api.sessionToken = null;
    notice = sessionEnded;
    notifyListeners();
  }
}

/// The message to show when signing in or creating an account fails.
String signInErrorMessage(ApiException e) {
  if (e.statusCode == 429) {
    final seconds = e.retryAfterSeconds;
    if (seconds == null) return 'Too many attempts. Please try again later.';
    final minutes = (seconds / 60).ceil();
    return 'Too many attempts. Please try again in $minutes ${minutes == 1 ? 'minute' : 'minutes'}.';
  }
  // 400, 401 and 409 are written for people: a password rule, "Email or
  // password is incorrect", a sign-up code that's no good, "That email has
  // an account now".
  if (const {400, 401, 409}.contains(e.statusCode)) return e.message;
  if (e.statusCode == 422) return 'Check the email address and try again.';
  return "We couldn't reach the booking service. Please try again.";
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
