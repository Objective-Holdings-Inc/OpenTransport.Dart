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
  /// When [abandon] completes, a write that is waiting for space ends without enqueueing
  /// or taking the frame and throws `SessionCancelled`.
  Future<void> write(
    Uint8List frame, {
    bool terminal = false,
    Future<void>? abandon,
  });

  /// Reads one complete frame, or null when this direction ended: the peer finished it, the peer reset the stream
  /// ([peerReset]), the binding refused the stream ([refusal]), or the read was cancelled ([cancelRead]) or the session
  /// closed.
  Future<Uint8List?> read();

  /// Completes a pending [read] with null without finishing the peer.
  void cancelRead();

  /// Finishes this direction (WebTransport FIN).
  ///
  /// Server-capable bindings do not block on peer flow-control credit in [finish], so completing a
  /// bounded terminal write does not stall after the terminal frame has been accepted (OT-SES-944).
  Future<void> finish();

  /// Resets the stream with [code]. After [finish] the reset stops the peer's sending alone (`STOP_SENDING` on WebTransport, a
  /// `RESET` on the WebSocket): what was written and finished is delivered (OT-SES-500, OT-SES-332).
  Future<void> reset(StreamResetCode code);

  /// The reset code when the peer reset the stream. Never a reset that this side asked for, and never the reset of a
  /// frame that this side's binding refused (see [refusal]).
  StreamResetCode? get peerReset;

  /// The code with which this binding reset the stream after it refused a frame itself (too large, held past a limit, a
  /// stream that ends in the middle of a frame, a frame after the peer's `END`), or the code that tells why a read ended because the
  /// session is closing under a refusal (a server that refuses a message over its budget: `overloaded`). Never the peer's reset and never a reset
  /// that the caller of [reset] asked for. A reader whose read ended null learns from it why: `SessionFrames.read` reports
  /// it as a refusal. Null for a stream that is not refused, and for a stream that never refuses a frame (the in-memory
  /// stream).
  StreamResetCode? get refusal;

  /// Completes with the code when the peer resets the stream, and at most once. It never completes for a finish: a reset
  /// that comes after the peer finished its direction completes it all the same. The in-memory and WebSocket streams
  /// complete it when the reset arrives; a WebTransport stream (native, browser) when a read or a write of this side meets
  /// the peer's `RESET_STREAM` or `STOP_SENDING`: a session server on such a binding keeps a read pending for it, and the native
  /// and browser bindings are client-only today. A stream that the peer never resets leaves it pending.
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
  ///
  /// The session is closed ([closeCode] is set) before the future ends. A binding that tears its streams down while it
  /// closes (the browser's) may end the future with the failure of that teardown when it was something other than the
  /// transport having ended a stream: the failure is reported, not swallowed, and the close itself is done.
  Future<void> close(SessionCloseCode code);

  /// The close code when the session has closed.
  SessionCloseCode? get closeCode;

  /// Completes when [closeCode] is set.
  Future<void> get whenClosed;

  /// Completes pending [DuplexStream.read] calls and [acceptStreams] without
  /// setting [closeCode]. Dispose uses this so a blocked control read cannot hang.
  void cancelPending();
}
