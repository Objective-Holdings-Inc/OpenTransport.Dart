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
  SessionTimer schedule(Duration delay, void Function() callback) {
    final due = delay < Duration.zero ? Duration.zero : delay;
    return _SystemTimer(Timer(due, callback));
  }
}

final class _SystemTimer implements SessionTimer {
  _SystemTimer(this._timer);

  final Timer _timer;

  @override
  void cancel() => _timer.cancel();
}
