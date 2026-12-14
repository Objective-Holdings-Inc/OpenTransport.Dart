import 'dart:typed_data';

/// The close info the browser `WebTransport.closed` promise yields.
final class BrowserCloseInfo {
  /// A close with [closeCode] and [reason].
  const BrowserCloseInfo({required this.closeCode, required this.reason});

  /// The application close code, or 0 when the transport ended with none.
  final int closeCode;

  /// The UTF-8 reason string. Empty when the transport ended with none.
  final String reason;
}

/// A write that failed because the peer stopped or reset the stream (`STOP_SENDING`) with the application code [code]: the
/// binding records it as the peer's reset, as it does for a read that meets it (OT-SES-201).
final class BrowserStreamResetException implements Exception {
  /// A reset with [code].
  const BrowserStreamResetException(this.code);

  /// The application code of the peer.
  final int code;

  @override
  String toString() => 'BrowserStreamResetException: code $code';
}

/// One chunk, a clean FIN, or a peer reset on a bidirectional stream.
final class BrowserReadResult {
  /// [bytes] from the readable side.
  const BrowserReadResult.data(this.bytes) : resetCode = null, done = false;

  /// The peer finished this direction.
  const BrowserReadResult.end() : bytes = null, resetCode = null, done = true;

  /// The peer reset or aborted the stream with [resetCode].
  const BrowserReadResult.reset(this.resetCode) : bytes = null, done = true;

  /// Payload bytes. Null when [done] is true.
  final Uint8List? bytes;

  /// The application reset code when the peer aborted the stream.
  final int? resetCode;

  /// Whether the readable side has ended or reset.
  final bool done;
}

/// One bidirectional WebTransport stream the adapter drives.
abstract interface class BrowserBidiStream {
  /// Writes [bytes] on the writable side. One write is in flight per stream.
  ///
  /// A write that fails because the peer stopped or reset the stream (`STOP_SENDING`, a `WebTransportError` that names a
  /// stream code) is thrown as [BrowserStreamResetException] with that code, so the binding can record the peer's reset
  /// (OT-SES-201). Every other failure, a failure of the session included, is thrown as itself. A reset that this side made
  /// is not the peer's: the exception is thrown for it too, and the binding does not record it.
  Future<void> write(Uint8List bytes);

  /// Reads the next chunk, a FIN, or a peer reset.
  Future<BrowserReadResult> readChunk();

  /// Finishes the writable side (WebTransport FIN).
  Future<void> finishWriter();

  /// Cancels the readable side. [streamErrorCode] is the application code when
  /// this is a reset. A readable side that the transport already ended is cancelled all the same; any other failure
  /// is thrown.
  Future<void> cancelReader({int? streamErrorCode});

  /// Aborts the writable side with [streamErrorCode]. A writable side that is closed or errored is aborted all the same
  /// (it does not fail); any other failure is thrown.
  Future<void> abortWriter(int streamErrorCode);
}

/// The browser `WebTransport` object, or a test double.
abstract interface class BrowserTransport {
  /// Completes when the CONNECT has succeeded.
  Future<void> get ready;

  /// The protocol the server selected, or null when the browser did not expose
  /// `WebTransport.protocol`.
  String? get protocol;

  /// Opens a bidirectional stream the client owns.
  Future<BrowserBidiStream> createBidirectionalStream();

  /// Server-opened bidirectional streams. A value is a protocol violation
  /// (OT-SES-020).
  Stream<void> get incomingBidirectional;

  /// Server-opened unidirectional streams. A value is a protocol violation
  /// (OT-SES-020).
  Stream<void> get incomingUnidirectional;

  /// Incoming datagrams. A value is a protocol violation (OT-SES-020). The
  /// adapter does not deliver them on the duplex session datagrams stream.
  Stream<void> get incomingDatagrams;

  /// Closes the session with [closeCode] and [reason].
  void close({required int closeCode, required String reason});

  /// Completes when the transport has closed.
  Future<BrowserCloseInfo> get closed;
}

/// Opens a [BrowserTransport] for [url].
typedef BrowserTransportFactory = Future<BrowserTransport> Function({
  required Uri url,
  required List<Uint8List> serverCertificateHashes,
  required List<String> protocols,
});
