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
