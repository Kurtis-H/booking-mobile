import 'package:flutter/foundation.dart';

/// The time, for hold countdowns and cancellation deadlines. Tests move it
/// forward to run a hold out or pass a deadline.
@visibleForTesting
DateTime Function() clockNow = DateTime.now;
