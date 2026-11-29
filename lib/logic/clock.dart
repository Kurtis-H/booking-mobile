import 'package:flutter/foundation.dart';

/// The time, for hold countdowns and cancellation deadlines. Tests replace it
/// to run a hold out or pass a deadline; the app reads it through [currentTime].
@visibleForTesting
DateTime Function() clockNow = DateTime.now;

/// What time it is, as far as the app is concerned.
DateTime currentTime() => clockNow();
