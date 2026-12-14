// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
import 'dart:async';

/// A scheduled callback of a [SessionClock].
abstract interface class SessionTimer {
  /// Cancels the timer so it does not fire.
  void cancel();
}

/// The clock the handshake, expiry and refresh schedule use.
///
/// Tests inject a controllable clock; production uses [SystemSessionClock].
abstract interface class SessionClock {
  /// The current UTC instant.
  DateTime get utcNow;

  /// Schedules [callback] once after [delay]. A negative delay fires at once.
  SessionTimer schedule(Duration delay, void Function() callback);
}

/// The host clock.
final class SystemSessionClock implements SessionClock {
  /// The single system clock.
  const SystemSessionClock();

  @override
  DateTime get utcNow => DateTime.now().toUtc();

  @override
  SessionTimer schedule(Duration delay, void Function() callback) =>
      _SystemTimer(delay < Duration.zero ? Duration.zero : delay, callback);
}

/// A system timer that takes any wait. A host timer takes at most 2^31-1 ms, and a browser
/// `setTimeout` fires a longer wait at once or early, so a longer wait is a chain of timers of at most that.
final class _SystemTimer implements SessionTimer {
  _SystemTimer(Duration delay, this._callback) {
    _arm(delay);
  }

  static const Duration _longestWait = Duration(milliseconds: 0x7fffffff);

  final void Function() _callback;
  late Timer _timer;

  void _arm(Duration remaining) {
    if (remaining <= _longestWait) {
      _timer = Timer(remaining, _callback);
      return;
    }
    _timer = Timer(_longestWait, () => _arm(remaining - _longestWait));
  }

  @override
  void cancel() => _timer.cancel();
}
