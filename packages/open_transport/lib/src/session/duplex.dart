// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
import 'dart:typed_data';

import 'session_close_code.dart';
import 'session_codec_kind.dart';
import 'session_transport_kind.dart';
import 'stream_reset_code.dart';

/// One bidirectional stream of an abstract duplex session: the control stream or a client-opened
/// operation stream.
///
/// Bytes are whole frames. The WebTransport binding is a later slice.
abstract interface class DuplexStream {
  /// Writes one complete frame.
  ///
  /// [terminal] may use the one slot a transport reserves for a terminal frame, so a
  /// `PROBLEM` is not stuck behind a peer that has stopped reading (OT-SES-351, section 14).
  /// When [abandon] completes, a write that is waiting for space ends without enqueueing.
  Future<void> write(
    Uint8List frame, {
    bool terminal = false,
    Future<void>? abandon,
  });

  /// Reads one complete frame, or null when the peer finished this direction.
  Future<Uint8List?> read();

  /// Completes a pending [read] with null without finishing the peer.
  void cancelRead();

  /// Finishes this direction (WebTransport FIN).
  Future<void> finish();

  /// Resets the stream with [code]. After [finish] the reset stops the peer's sending alone (`STOP_SENDING` on WebTransport, a
  /// `RESET` on the WebSocket): what was written and finished is delivered (OT-SES-500, OT-SES-332).
  Future<void> reset(StreamResetCode code);

  /// The reset code when the peer reset the stream.
  StreamResetCode? get peerReset;

  /// Completes with the code when the peer resets the stream, and at most once. It never completes for a finish: a reset
  /// that comes after the peer finished its direction completes it all the same. The in-memory and WebSocket streams
  /// complete it when the reset arrives; a WebTransport stream (native, browser) when a read or a write of this side meets
  /// the peer's `RESET_STREAM` or `STOP_SENDING`. A stream that the peer never resets leaves it pending.
  Future<StreamResetCode> get whenPeerReset;
}

/// An abstract duplex session: a control stream, client-opened bidirectional streams, and datagrams.
///
/// There is no native QUIC or WebTransport dependency. A datagram, a unidirectional stream or a
/// server-opened stream is a protocol violation (OT-SES-020).
abstract interface class DuplexSession {
  /// The session transport.
  SessionTransportKind get transport;

  /// The session codec named by the chosen protocol token.
  SessionCodecKind get codec;

  /// The control stream, already open.
  DuplexStream get control;

  /// Opens a bidirectional stream the client owns.
  Future<DuplexStream> openStream();

  /// The streams the peer opened. A server-opened stream is a defect of the transport binding.
  Stream<DuplexStream> acceptStreams();

  /// Sends a datagram. The session layer must refuse it (OT-SES-020).
  Future<void> sendDatagram(Uint8List payload);

  /// Raised when a datagram arrives. The session layer closes the session.
  Stream<Uint8List> get datagrams;

  /// Closes the session with [code] and the code's name as the reason (OT-SES-240).
  Future<void> close(SessionCloseCode code);

  /// The close code when the session has closed.
  SessionCloseCode? get closeCode;

  /// Completes when [closeCode] is set.
  Future<void> get whenClosed;

  /// Completes pending [DuplexStream.read] calls and [acceptStreams] without
  /// setting [closeCode]. Dispose uses this so a blocked control read cannot hang.
  void cancelPending();
}
