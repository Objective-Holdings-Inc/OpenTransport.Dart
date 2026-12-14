import 'dart:async';
import 'dart:typed_data';

import 'package:open_transport/session.dart';

import 'forwarding_session.dart';

/// A [DuplexSession] whose control stream a test makes fail: a write that throws and a read that fails with an error, as a
/// transport that lost its connection does (OT-SES-264). It records what the client does with the transport. It is no
/// [LostConnection]: the client ends such a session without that member.
base class FailableControlSession extends ForwardingDuplexSession {
  /// Wraps the session the client would use.
  FailableControlSession(super.inner) {
    control = FailableStream(inner.control);
  }

  @override
  late final FailableStream control;

  /// How many streams [openStream] was asked to open.
  int openStreamCalls = 0;

  /// How many times `close` was called, that is, how often a close code was written.
  int closeCalls = 0;

  /// How many times `cancelPending` was called.
  int cancelPendingCalls = 0;

  @override
  Future<DuplexStream> openStream() {
    openStreamCalls++;
    return super.openStream();
  }

  @override
  Future<void> close(SessionCloseCode code) {
    closeCalls++;
    return super.close(code);
  }

  @override
  void cancelPending() {
    cancelPendingCalls++;
    super.cancelPending();
  }
}

/// A [FailableControlSession] that is a [LostConnection] too: it forwards to the session it wraps, which must be one.
final class LostConnectionSession extends FailableControlSession
    implements LostConnection {
  /// Wraps [inner], which is a [LostConnection] (the in-memory session is).
  LostConnectionSession(super.inner) {
    if (inner is! LostConnection) {
      throw ArgumentError.value(inner, 'inner', 'is not a LostConnection');
    }
  }

  /// How many times `loseConnection` was called.
  int loseConnectionCalls = 0;

  @override
  void loseConnection() {
    loseConnectionCalls++;
    (inner as LostConnection).loseConnection();
  }
}

/// A [LostConnectionSession] whose `loseConnection` fails with [error] (a native close that is not `ok`).
final class ThrowingLostConnectionSession extends FailableControlSession
    implements LostConnection {
  /// Wraps [inner].
  ThrowingLostConnectionSession(super.inner, this.error);

  /// What `loseConnection` throws.
  final Error error;

  @override
  void loseConnection() => throw error;
}

/// A stream that forwards to [inner] and fails when told.
final class FailableStream extends ForwardingDuplexStream {
  /// Wraps [inner].
  FailableStream(super.inner);

  /// The frame types written, in order (the first byte of each frame).
  final List<int> written = [];

  Object? _writeError;
  Completer<Uint8List?>? _pendingRead;

  /// When set, [peerReset] reports it: the peer reset (or stopped) this stream, as the transport of the client learned it.
  StreamResetCode? simulatedPeerReset;

  @override
  StreamResetCode? get peerReset => simulatedPeerReset ?? inner.peerReset;

  /// From now on a write throws [error] and writes nothing.
  void failWrites(Object error) => _writeError = error;

  /// Ends the read that is pending, or the next one, with [error]: the transport of the client lost the stream.
  void failRead(Object error) {
    final pending = _pendingRead;
    if (pending != null && !pending.isCompleted) {
      pending.completeError(error);
    } else {
      _readError = error;
    }
  }

  Object? _readError;

  @override
  Future<void> write(
    Uint8List frame, {
    bool terminal = false,
    Future<void>? abandon,
  }) {
    final error = _writeError;
    if (error != null) {
      return Future<void>.error(error);
    }
    written.add(frame[0]);
    return super.write(frame, terminal: terminal, abandon: abandon);
  }

  @override
  Future<Uint8List?> read() {
    final error = _readError;
    if (error != null) {
      return Future<Uint8List?>.error(error);
    }
    final pending = Completer<Uint8List?>();
    _pendingRead = pending;
    inner.read().then<void>(
      (value) {
        if (!pending.isCompleted) {
          pending.complete(value);
        }
      },
      onError: (Object error, StackTrace stack) {
        if (!pending.isCompleted) {
          pending.completeError(error, stack);
        }
      },
    );
    return pending.future;
  }

  @override
  void cancelRead() {
    final pending = _pendingRead;
    if (pending != null && !pending.isCompleted) {
      pending.complete(null);
    }
    inner.cancelRead();
  }
}
