// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
@TestOn('vm || wasm')
library;

import 'dart:async';

import 'package:open_transport/session.dart';
import 'package:test/test.dart';

/// The longest wait a host timer takes: a browser `setTimeout` fires a longer one at once, so on
/// dart2wasm a wait above it would run its callback straight away.
const _hostMaximum = Duration(milliseconds: 0x7fffffff);

/// A zone whose timers are recorded and fired by the test, and that refuses to let a wait above
/// [_hostMaximum] wait, as the host does.
final class _TimerLog {
  final List<Duration> requested = [];
  final List<_RecordedTimer> timers = [];

  Timer create(
    Zone self,
    ZoneDelegate parent,
    Zone zone,
    Duration duration,
    void Function() callback,
  ) {
    requested.add(duration);
    final timer = _RecordedTimer(callback);
    timers.add(timer);
    if (duration > _hostMaximum) {
      // The host fires a wait it cannot take at once.
      timer.fire();
    }
    return timer;
  }

  /// Fires the oldest timer that has not fired or been cancelled.
  void fireNext() => timers.firstWhere((timer) => timer.isActive).fire();
}

final class _RecordedTimer implements Timer {
  _RecordedTimer(this._callback);

  final void Function() _callback;
  bool _active = true;

  @override
  bool get isActive => _active;

  @override
  int get tick => 0;

  @override
  void cancel() => _active = false;

  void fire() {
    if (!_active) {
      return;
    }
    _active = false;
    _callback();
  }
}

SessionTimer _schedule(
  _TimerLog log,
  Duration delay,
  void Function() callback,
) => runZoned(
  () => const SystemSessionClock().schedule(delay, callback),
  zoneSpecification: ZoneSpecification(createTimer: log.create),
);

void main() {
  test('a wait above the host maximum does not fire at once (issue 89)', () {
    final log = _TimerLog();
    var fired = 0;
    _schedule(log, const Duration(days: 40), () => fired++);
    expect(fired, 0);
    expect(log.requested, isNotEmpty);
    expect(log.requested, everyElement(lessThanOrEqualTo(_hostMaximum)));
  });

  test('chunks of a long wait add up to the wait and fire once, at the end '
      '(issue 89)', () {
    final log = _TimerLog();
    var fired = 0;
    const delay = Duration(days: 60);
    _schedule(log, delay, () => fired++);
    while (fired == 0) {
      expect(log.timers.any((timer) => timer.isActive), isTrue);
      log.fireNext();
    }
    expect(fired, 1);
    expect(log.requested, everyElement(lessThanOrEqualTo(_hostMaximum)));
    expect(log.requested.fold(Duration.zero, (sum, part) => sum + part), delay);
    expect(log.timers.any((timer) => timer.isActive), isFalse);
  });

  test('a wait of exactly the host maximum is one timer (issue 89)', () {
    final log = _TimerLog();
    var fired = 0;
    _schedule(log, _hostMaximum, () => fired++);
    expect(log.requested, [_hostMaximum]);
    log.fireNext();
    expect(fired, 1);
  });

  test('cancelling a long wait between chunks stops the chain (issue 89)', () {
    final log = _TimerLog();
    var fired = 0;
    final timer = _schedule(log, const Duration(days: 90), () => fired++);
    log.fireNext();
    timer.cancel();
    expect(log.timers.any((t) => t.isActive), isFalse);
    expect(fired, 0);
  });

  test('a negative wait still fires as a timer of zero (issue 89)', () {
    final log = _TimerLog();
    var fired = 0;
    _schedule(log, const Duration(seconds: -5), () => fired++);
    expect(log.requested, [Duration.zero]);
    log.fireNext();
    expect(fired, 1);
  });
}
