// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
import 'dart:async';
import 'dart:typed_data';

import 'package:open_transport/session.dart';

/// A [DuplexSession] that forwards every member to [inner]. A test decorator extends it and
/// overrides the members it changes.
base class ForwardingDuplexSession implements DuplexSession {
  /// Wraps [inner].
  ForwardingDuplexSession(this.inner);

  /// The session every member goes to unless a subclass overrides it.
  final DuplexSession inner;

  @override
  SessionTransportKind get transport => inner.transport;

  @override
  SessionCodecKind get codec => inner.codec;

  @override
  DuplexStream get control => inner.control;

  @override
  Future<DuplexStream> openStream() => inner.openStream();

  @override
  Stream<DuplexStream> acceptStreams() => inner.acceptStreams();

  @override
  Future<void> sendDatagram(Uint8List payload) => inner.sendDatagram(payload);

  @override
  Stream<Uint8List> get datagrams => inner.datagrams;

  @override
  Future<void> close(SessionCloseCode code) => inner.close(code);

  @override
  SessionCloseCode? get closeCode => inner.closeCode;

  @override
  Future<void> get whenClosed => inner.whenClosed;

  @override
  void cancelPending() => inner.cancelPending();
}

/// A [DuplexStream] that forwards every member to [inner]. A test decorator extends it and overrides
/// the members it changes.
base class ForwardingDuplexStream implements DuplexStream {
  /// Wraps [inner].
  ForwardingDuplexStream(this.inner);

  /// The stream every member goes to unless a subclass overrides it.
  final DuplexStream inner;

  @override
  Future<void> write(
    Uint8List frame, {
    bool terminal = false,
    Future<void>? abandon,
  }) => inner.write(frame, terminal: terminal, abandon: abandon);

  @override
  Future<Uint8List?> read() => inner.read();

  @override
  void cancelRead() => inner.cancelRead();

  @override
  Future<void> finish() => inner.finish();

  @override
  Future<void> reset(StreamResetCode code) => inner.reset(code);

  @override
  StreamResetCode? get peerReset => inner.peerReset;

  @override
  Future<StreamResetCode> get whenPeerReset => inner.whenPeerReset;
}

/// A [DuplexSession] whose `close` does not end until [release], and whose streams are still
/// accepted meanwhile: a transport that awaits before it ends stream acceptance. `cancelPending` does
/// nothing; the close ends the pending reads and accepts, as it does on a transport.
final class HoldingCloseSession extends ForwardingDuplexSession {
  /// Wraps the session the server would use.
  HoldingCloseSession(super.inner);

  final Completer<void> _entered = Completer<void>();
  final Completer<void> _gate = Completer<void>();

  /// Completes when `close` has been called and is waiting.
  Future<void> get entered => _entered.future;

  /// Lets the held `close` go on.
  void release() {
    if (!_gate.isCompleted) {
      _gate.complete();
    }
  }

  @override
  Future<void> close(SessionCloseCode code) async {
    if (!_entered.isCompleted) {
      _entered.complete();
    }
    await _gate.future;
    await inner.close(code);
  }

  /// Ends nothing until the close goes on: acceptance of streams ends with the close.
  @override
  void cancelPending() {}
}

/// A [DuplexSession] whose `close` throws, and that counts `cancelPending`.
final class ThrowingCloseSession extends ForwardingDuplexSession {
  /// Wraps the session the server would use.
  ThrowingCloseSession(super.inner);

  /// How many times `cancelPending` was called.
  int cancelPendingCalls = 0;

  @override
  Future<void> close(SessionCloseCode code) async =>
      throw StateError('The transport cannot close.');

  @override
  void cancelPending() {
    cancelPendingCalls++;
    inner.cancelPending();
  }
}
