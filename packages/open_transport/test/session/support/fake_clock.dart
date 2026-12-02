import 'package:open_transport/session.dart';

/// A [SessionClock] tests advance. Timers fire when [advance] reaches their due time.
final class FakeSessionClock implements SessionClock {
  /// Starts at [utcNow].
  FakeSessionClock(this._utcNow);

  DateTime _utcNow;
  final List<_FakeTimer> _timers = [];
  final List<void Function()> _queued = [];

  @override
  DateTime get utcNow => _utcNow;

  @override
  SessionTimer schedule(Duration delay, void Function() callback) {
    final timer = _FakeTimer(callback);
    final due = delay < Duration.zero ? Duration.zero : delay;
    timer.due = _utcNow.add(due);
    _timers.add(timer);
    return timer;
  }

  /// Advances the clock by [delta] and, when [invoke] is true, fires every timer
  /// that is due. A cancel between collect and invoke does not drop a queued
  /// callback: that is the OT-SES-225 race an accepted refresh must survive.
  void advance(Duration delta, {bool invoke = true}) {
    _utcNow = _utcNow.add(delta);
    for (final timer in _timers) {
      timer.collectDue(_utcNow, _queued);
    }
    if (invoke) {
      invokeQueued();
    }
  }

  /// Runs callbacks `advance` collected while `invoke` was false.
  void invokeQueued() {
    final fire = List<void Function()>.of(_queued);
    _queued.clear();
    for (final callback in fire) {
      callback();
    }
  }

  /// Timers that are still waiting for [advance]. A cancelled timer is not counted.
  int get pendingTimers => _timers.where((timer) => timer.pending).length;
}

final class _FakeTimer implements SessionTimer {
  _FakeTimer(this._callback);

  final void Function() _callback;
  DateTime? due;
  bool _cancelled = false;

  bool get pending => !_cancelled && due != null;

  void collectDue(DateTime now, List<void Function()> fire) {
    final at = due;
    if (_cancelled || at == null || at.isAfter(now)) {
      return;
    }
    fire.add(_callback);
    due = null;
  }

  @override
  void cancel() {
    _cancelled = true;
    due = null;
  }
}
