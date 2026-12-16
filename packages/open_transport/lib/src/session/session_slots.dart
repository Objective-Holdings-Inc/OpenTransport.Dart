import 'session_options.dart';

/// The slots of the sessions a host holds at once: the session cap of OT-SES-005, the option [SessionOptions.maxSessions], all
/// transports together.
///
/// A session holds its slot from the accepted `CONNECT` or upgrade until its transport has ended, and a refused `CONNECT` or
/// upgrade holds none. The check against the cap and the taking of the slot are one step ([tryTake]), so that concurrent
/// requests never pass the cap. The cap is the one of the options: there is no second number.
///
/// This counter is scoped to a single isolate; it is not shared or synchronized across isolates. A host that runs multiple
/// isolates must coordinate its process-wide session cap externally. Release each taken [SessionSlot] in a `try`/`finally`
/// block (including if completing the HTTP upgrade or response throws) so slots are not leaked.
final class SessionSlots {
  /// Builds the slots of a host whose cap is `options.maxSessions`, which is at least 1 (OT-SES-005): a value below one is
  /// refused here, as [SessionOptions.validate] refuses it.
  SessionSlots(SessionOptions options) : maxSessions = options.maxSessions {
    if (maxSessions < 1) {
      throw ArgumentError.value(
        maxSessions,
        'maxSessions',
        'maxSessions is at least 1 and has no default (OT-SES-005).',
      );
    }
  }

  /// The number of sessions the host holds at once.
  final int maxSessions;

  int _held = 0;
  bool _draining = false;

  /// The number of slots that sessions hold.
  int get held => _held;

  /// Whether the host drains: it takes no more sessions and drains the ones it holds (OT-SES-005, OT-SES-230).
  bool get draining => _draining;

  /// The host drains: [tryTake] takes no slot from now on.
  void drain() => _draining = true;

  /// Takes a slot and returns it, or returns null when the host drains or holds [maxSessions] sessions already. The check and the
  /// taking are one step.
  SessionSlot? tryTake() {
    if (_draining || _held >= maxSessions) {
      return null;
    }
    _held++;
    return SessionSlot._(this);
  }
}

/// The slot of one session: returned once, when the transport of the session has ended.
final class SessionSlot {
  SessionSlot._(this._owner);

  final SessionSlots _owner;
  bool _released = false;

  /// Whether the slot was returned.
  bool get isReleased => _released;

  /// Returns the slot to the host. A slot is returned once: a second call is a defect of the caller, and it would raise the cap
  /// by one if it were counted.
  void release() {
    if (_released) {
      throw StateError(
        'The slot of this session was returned already (OT-SES-005).',
      );
    }
    _released = true;
    _owner._held--;
  }
}
