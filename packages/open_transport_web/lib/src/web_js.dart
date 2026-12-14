import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

import 'browser_transport.dart';

/// Opens a [BrowserTransport] on the page's `WebTransport` constructor.
Future<BrowserTransport> openBrowserTransport({
  required Uri url,
  required List<Uint8List> serverCertificateHashes,
  required List<String> protocols,
}) async {
  if (!web.window.has('WebTransport')) {
    throw UnsupportedError('WebTransport is not on this page');
  }
  final options = web.WebTransportOptions();
  if (serverCertificateHashes.isNotEmpty) {
    final hashes = <web.WebTransportHash>[
      for (final hash in serverCertificateHashes)
        web.WebTransportHash(algorithm: 'sha-256', value: hash.toJS),
    ];
    options.serverCertificateHashes = hashes.toJS;
  }
  final jsProtocols = [for (final token in protocols) token.toJS];
  options.setProperty('protocols'.toJS, jsProtocols.toJS);
  return _JsTransport(web.WebTransport(url.toString(), options));
}

final class _JsTransport implements BrowserTransport {
  _JsTransport(this._transport)
    : incomingBidirectional = _signals(_transport.incomingBidirectionalStreams),
      incomingUnidirectional = _signals(
        _transport.incomingUnidirectionalStreams,
      ),
      incomingDatagrams = _signals(_transport.datagrams.readable);

  final web.WebTransport _transport;

  @override
  final Stream<void> incomingBidirectional;

  @override
  final Stream<void> incomingUnidirectional;

  @override
  final Stream<void> incomingDatagrams;

  @override
  Future<void> get ready async {
    await _transport.ready.toDart;
  }

  @override
  String? get protocol {
    final value = _transport.getProperty('protocol'.toJS);
    if (value.isUndefinedOrNull || !value.isA<JSString>()) {
      return null;
    }
    final text = (value as JSString).toDart;
    return text.isEmpty ? null : text;
  }

  @override
  Future<BrowserBidiStream> createBidirectionalStream() async {
    final bi = await _transport.createBidirectionalStream().toDart;
    return _JsStream(bi);
  }

  @override
  void close({required int closeCode, required String reason}) {
    try {
      _transport.close(
        web.WebTransportCloseInfo(closeCode: closeCode, reason: reason),
      );
    } on Object {
      // The transport is already closed.
    }
  }

  @override
  Future<BrowserCloseInfo> get closed async {
    try {
      final info = await _transport.closed.toDart;
      return BrowserCloseInfo(closeCode: info.closeCode, reason: info.reason);
    } on Object {
      return const BrowserCloseInfo(closeCode: 0, reason: '');
    }
  }
}

final class _JsStream implements BrowserBidiStream {
  _JsStream(web.WebTransportBidirectionalStream bi)
    : _writer = (bi.writable as web.WritableStream).getWriter(),
      _reader = web.ReadableStreamDefaultReader(
        bi.readable as web.ReadableStream,
      );

  final web.WritableStreamDefaultWriter _writer;
  final web.ReadableStreamDefaultReader _reader;

  @override
  Future<void> write(Uint8List bytes) async {
    try {
      await _writer.write(bytes.toJS).toDart;
    } on Object catch (error) {
      // A `WebTransportError` that names a stream code is the peer's `STOP_SENDING`; any other failure is that failure.
      final code = _streamErrorCode(error);
      if (code != null) {
        throw BrowserStreamResetException(code);
      }
      rethrow;
    }
  }

  @override
  Future<BrowserReadResult> readChunk() async {
    try {
      final result = await _reader.read().toDart;
      if (result.done) {
        return const BrowserReadResult.end();
      }
      final bytes = _bytes(result.value);
      if (bytes == null) {
        return const BrowserReadResult.end();
      }
      return BrowserReadResult.data(bytes);
    } on Object catch (error) {
      final code = _streamErrorCode(error);
      if (code != null) {
        return BrowserReadResult.reset(code);
      }
      if (_isTransportError(error)) {
        // The transport ended the stream or the session with no code of the peer: the stream is over.
        return const BrowserReadResult.end();
      }
      rethrow;
    }
  }

  @override
  Future<void> finishWriter() async {
    await _writer.close().toDart;
  }

  @override
  Future<void> cancelReader({int? streamErrorCode}) async {
    try {
      await _reader.cancel(_reset(streamErrorCode)).toDart;
    } on Object catch (error) {
      // A readable side that the transport already errored (the peer's reset, the end of the session) rejects its
      // cancellation with that error (WHATWG Streams, ReadableStreamCancel): the side is gone, which is what the caller
      // asked for. Any other failure is not that case.
      if (!_isTransportError(error)) {
        rethrow;
      }
    }
  }

  @override
  Future<void> abortWriter(int streamErrorCode) async {
    try {
      await _writer.abort(_reset(streamErrorCode)).toDart;
    } on Object catch (error) {
      // A writable side that the transport is already erroring rejects its abort with that error (WHATWG Streams,
      // WritableStreamAbort): the side is gone, which is what the caller asked for. Any other failure is not that case.
      if (!_isTransportError(error)) {
        rethrow;
      }
    }
  }
}

Stream<void> _signals(web.ReadableStream stream) {
  final controller = StreamController<void>();
  unawaited(() async {
    try {
      final reader = web.ReadableStreamDefaultReader(stream);
      while (!controller.isClosed) {
        final result = await reader.read().toDart;
        if (result.done) {
          break;
        }
        controller.add(null);
      }
    } on Object {
      // The transport already ended.
    } finally {
      await controller.close();
    }
  }());
  return controller.stream;
}

JSAny? _reset(int? streamErrorCode) {
  if (streamErrorCode == null) {
    return null;
  }
  return web.WebTransportError(
    'reset',
    web.WebTransportErrorOptions(
      source: 'stream',
      streamErrorCode: streamErrorCode,
    ),
  );
}

Uint8List? _bytes(JSAny? value) {
  if (value == null || value.isUndefinedOrNull) {
    return null;
  }
  if (value.isA<JSUint8Array>()) {
    return (value as JSUint8Array).toDart;
  }
  if (value.isA<JSArrayBuffer>()) {
    return (value as JSArrayBuffer).toDart.asUint8List();
  }
  return null;
}

/// Whether [error] is how the transport ended a stream or the session: a `WebTransportError` (the peer's reset, a connection
/// error), or the `AbortError` with which closing the session errors its streams (the WebTransport specification, cleanup
/// of the transport).
bool _isTransportError(Object error) {
  final JSAny any;
  try {
    any = error as JSAny;
  } on Object {
    return false;
  }
  if (any.isA<web.WebTransportError>()) {
    return true;
  }
  if (!any.isA<web.DOMException>()) {
    return false;
  }
  return (any as web.DOMException).name == 'AbortError';
}

int? _streamErrorCode(Object error) {
  final JSAny any;
  try {
    any = error as JSAny;
  } on Object {
    return null;
  }
  if (any.isA<web.WebTransportError>()) {
    return (any as web.WebTransportError).streamErrorCode;
  }
  if (!any.isA<JSObject>()) {
    return null;
  }
  final code = (any as JSObject).getProperty('streamErrorCode'.toJS);
  if (code.isA<JSNumber>()) {
    return (code as JSNumber).toDartInt;
  }
  return null;
}
