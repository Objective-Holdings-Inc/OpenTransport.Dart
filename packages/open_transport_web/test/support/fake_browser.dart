import 'dart:async';
import 'dart:typed_data';

import 'package:open_transport/session.dart';
import 'package:open_transport_web/open_transport_web.dart';

/// A [BrowserTransport] that records calls and yields queued chunks.
final class FakeBrowser implements BrowserTransport {
  /// Creates a fake that completes [ready] immediately.
  FakeBrowser();

  /// Bidirectional streams this fake has opened, control first.
  final List<FakeStream> created = [];

  /// Session closes: closeCode, reason.
  final List<(int, String)> closes = [];

  /// Incoming server-opened bidirectional streams.
  final StreamController<void> incomingBidi = StreamController<void>();

  /// Incoming unidirectional streams.
  final StreamController<void> incomingUni = StreamController<void>();

  /// Incoming datagrams. Never delivered as session datagrams.
  final StreamController<void> datagramsIn = StreamController<void>();

  Completer<void>? readyHeld;
  Completer<void>? createHeld;
  Completer<BrowserCloseInfo>? _closed;
  BrowserCloseInfo? _closeInfo;
  var holdReady = false;
  var holdCreate = false;

  /// The [FakeStream.cancelReaderError] of the streams created from now on.
  Error? nextCancelReaderError;
  String? selectedProtocol;

  @override
  Future<void> get ready {
    if (holdReady) {
      readyHeld = Completer<void>();
      return readyHeld!.future;
    }
    return Future<void>.value();
  }

  @override
  String? get protocol => selectedProtocol;

  @override
  Stream<void> get incomingBidirectional => incomingBidi.stream;

  @override
  Stream<void> get incomingUnidirectional => incomingUni.stream;

  @override
  Stream<void> get incomingDatagrams => datagramsIn.stream;

  @override
  Future<BrowserBidiStream> createBidirectionalStream() async {
    if (holdCreate) {
      createHeld = Completer<void>();
      await createHeld!.future;
    }
    final stream = FakeStream()..cancelReaderError = nextCancelReaderError;
    created.add(stream);
    return stream;
  }

  @override
  void close({required int closeCode, required String reason}) {
    closes.add((closeCode, reason));
    _closeInfo ??= BrowserCloseInfo(closeCode: closeCode, reason: reason);
    final closed = _closed;
    if (closed != null && !closed.isCompleted) {
      closed.complete(_closeInfo!);
    }
  }

  @override
  Future<BrowserCloseInfo> get closed {
    final info = _closeInfo;
    if (info != null) {
      return Future<BrowserCloseInfo>.value(info);
    }
    return (_closed ??= Completer<BrowserCloseInfo>()).future;
  }

  /// Completes [closed] as a peer close.
  void completeClose(BrowserCloseInfo info) {
    _closeInfo ??= info;
    final closed = _closed;
    if (closed != null && !closed.isCompleted) {
      closed.complete(info);
    }
  }
}

/// One fake bidirectional stream.
final class FakeStream implements BrowserBidiStream {
  /// Creates an idle stream.
  FakeStream();

  /// Chunks the next [readChunk] will yield, in order.
  final List<BrowserReadResult> inbound = [];

  /// Bytes written.
  final List<Uint8List> writes = [];

  /// Whether [finishWriter] ran.
  var writerFinished = false;

  /// Whether [cancelReader] ran.
  var readerCancelled = false;

  /// The code last passed to [cancelReader].
  int? readerCancelCode;

  /// The code last passed to [abortWriter].
  int? writerAbortCode;

  /// When true, [write] waits for [completeWrite].
  var holdWrite = false;

  Completer<BrowserReadResult>? _read;
  Completer<void>? _write;

  /// Completes a blocked [readChunk].
  void completeRead(BrowserReadResult result) {
    final read = _read;
    if (read != null && !read.isCompleted) {
      read.complete(result);
      return;
    }
    inbound.add(result);
  }

  /// Completes a blocked [write].
  void completeWrite() {
    final write = _write;
    if (write != null && !write.isCompleted) {
      write.complete();
    }
  }

  /// When set, [write] fails with it (the peer stopped the stream, or any other failure of the writer).
  Object? writeError;

  @override
  Future<void> write(Uint8List bytes) {
    final failure = writeError;
    if (failure != null) {
      return Future<void>.error(failure);
    }
    writes.add(Uint8List.fromList(bytes));
    if (!holdWrite) {
      return Future<void>.value();
    }
    final write = Completer<void>();
    _write = write;
    return write.future;
  }

  /// When set, [readChunk] fails with it: a failure that is not the transport having ended the stream.
  Error? readError;

  @override
  Future<BrowserReadResult> readChunk() {
    final failure = readError;
    if (failure != null) {
      return Future<BrowserReadResult>.error(failure);
    }
    if (inbound.isNotEmpty) {
      return Future<BrowserReadResult>.value(inbound.removeAt(0));
    }
    final read = Completer<BrowserReadResult>();
    _read = read;
    return read.future;
  }

  @override
  Future<void> finishWriter() async {
    writerFinished = true;
  }

  /// When set, [cancelReader] throws it after it ended a pending read: a failure that is not the transport having ended
  /// the reader.
  Error? cancelReaderError;

  @override
  Future<void> cancelReader({int? streamErrorCode}) async {
    readerCancelled = true;
    readerCancelCode = streamErrorCode;
    final read = _read;
    if (read != null && !read.isCompleted) {
      read.complete(const BrowserReadResult.end());
    }
    final failure = cancelReaderError;
    if (failure != null) {
      throw failure;
    }
  }

  /// When set, [abortWriter] throws it: a failure that is not the transport having ended the writer.
  Error? abortWriterError;

  @override
  Future<void> abortWriter(int streamErrorCode) async {
    writerAbortCode = streamErrorCode;
    final failure = abortWriterError;
    if (failure != null) {
      throw failure;
    }
    final write = _write;
    if (write != null && !write.isCompleted) {
      write.complete();
    }
  }
}

/// A [BrowserLifetime] tests use to simulate a dropped session.
final class RecordingLifetime implements BrowserLifetime {
  /// Creates a lifetime that records [bind] and [release].
  RecordingLifetime();

  /// The transport last passed to [bind].
  BrowserTransport? transport;

  /// Whether [release] ran.
  var released = false;

  @override
  void bind(Object owner, BrowserTransport transport) {
    this.transport = transport;
  }

  @override
  void release(Object owner) {
    released = true;
    transport = null;
  }

  /// Runs the finalizer path: close with no session code.
  void drop() {
    transport?.close(closeCode: 0, reason: '');
    transport = null;
  }
}

/// Opens a session on [fake].
Future<DuplexSession> openFake(
  FakeBrowser fake, {
  Uri? url,
  Duration? idleTimeout,
  Duration? keepAliveInterval,
  Duration? connectTimeout,
  BrowserLifetime lifetime = const NoBrowserLifetime(),
}) => openBrowserSession(
  url: url ?? Uri.parse('https://example.com/session'),
  codec: SessionCodecKind.messagePack,
  open: ({
    required Uri url,
    required List<Uint8List> serverCertificateHashes,
    required List<String> protocols,
  }) async => fake,
  lifetime: lifetime,
  idleTimeout:
      idleTimeout ?? const Duration(seconds: SessionLimits.idleTimeoutSeconds),
  keepAliveInterval:
      keepAliveInterval ??
      const Duration(seconds: SessionLimits.keepAliveIntervalSeconds),
  connectTimeout: connectTimeout ?? const Duration(seconds: 15),
);
