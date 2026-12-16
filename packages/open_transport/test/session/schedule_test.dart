@TestOn('vm || wasm')
library;

import 'package:open_transport/session.dart';
import 'package:test/test.dart';

import 'support/fake_clock.dart';

void main() {
  test('OT-SES-258 three hundred seconds schedules at half', () {
    final delay = RefreshSchedule.delay(
      const Duration(seconds: 300),
      const Duration(minutes: 5),
    );
    expect(delay, const Duration(seconds: 150));
  });

  test('OT-SES-258 hour uses the 0.8 L margin', () {
    final delay = RefreshSchedule.delay(
      const Duration(hours: 1),
      const Duration(minutes: 5),
    );
    expect(delay, const Duration(minutes: 48));
  });

  test('OT-SES-258 backoff is 5, 10, 20, 40, then 60', () {
    expect(RefreshSchedule.backoff(1), const Duration(seconds: 5));
    expect(RefreshSchedule.backoff(2), const Duration(seconds: 10));
    expect(RefreshSchedule.backoff(3), const Duration(seconds: 20));
    expect(RefreshSchedule.backoff(4), const Duration(seconds: 40));
    expect(RefreshSchedule.backoff(5), const Duration(seconds: 60));
    expect(RefreshSchedule.backoff(9), const Duration(seconds: 60));
  });

  test('cancelled fake timer does not fire on advance', () {
    final clock = FakeSessionClock(DateTime.utc(2026));
    var fired = 0;
    clock
      ..schedule(const Duration(seconds: 10), () {
        fired++;
      }).cancel()
      ..advance(const Duration(seconds: 150));
    expect(fired, 0);
  });

  // The constant is written as `(1 << 59) - 1` so that dart2js can compile it: a 61-bit literal is a compile error
  // there. On the VM and dart2wasm its value is the one the literal gave: a quarter of 2^61 - 1, floored.
  test(
    'the lifetime cap is a quarter of 2^61 - 1, floored, and 0.8 L fits',
    () {
      final quarter = (BigInt.one << 61) - BigInt.one;
      expect(
        BigInt.from(RefreshSchedule.maxMicroseconds),
        quarter ~/ BigInt.from(4),
      );
      expect(
        BigInt.from(RefreshSchedule.maxMicroseconds) * BigInt.from(4) <=
            (BigInt.one << 63) - BigInt.one,
        isTrue,
      );
      expect(
        RefreshSchedule.delay(
          const Duration(microseconds: RefreshSchedule.maxMicroseconds),
          Duration.zero,
        ).inMicroseconds,
        RefreshSchedule.maxMicroseconds * 4 ~/ 5,
      );
    },
  );

  test('OT-SES-111 an expiresIn above 24 hours is refused, and a lifetime that overflows the schedule arithmetic is refused', () {
    expect(RefreshSchedule.canSchedule(0), isFalse);
    expect(RefreshSchedule.canSchedule(-1), isFalse);
    expect(RefreshSchedule.canSchedule(1), isTrue);
    expect(
      RefreshSchedule.canSchedule(SessionLimits.expiresInCeilingMicroseconds),
      isTrue,
    );
    expect(
      RefreshSchedule.canSchedule(
        SessionLimits.expiresInCeilingMicroseconds + 1,
      ),
      isFalse,
    );
    expect(
      RefreshSchedule.canSchedule(RefreshSchedule.maxMicroseconds),
      isFalse,
    );
    expect(
      () => RefreshSchedule.delay(
        const Duration(microseconds: RefreshSchedule.maxMicroseconds + 1),
        const Duration(minutes: 5),
      ),
      throwsArgumentError,
    );
  });
}
