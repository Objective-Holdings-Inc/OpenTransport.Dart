// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
import 'dart:async';
import 'dart:ffi';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

import 'native_status.dart';
import 'native_transport.dart';
import 'ot_ffi.dart';

/// The Rust core behind [NativeTransport].
///
/// One receive port per isolate. Completions are `request`, `handle`, `status`
/// in host byte order, then payload. A message shorter than that header is the
/// liveness probe and is ignored.
final class FfiNativeTransport implements NativeTransport {
  FfiNativeTransport._() {
    _port = RawReceivePort(_onMessage, 'open_transport')
      ..keepIsolateAlive = false;
    if (otInit(NativeApi.postCObject, _port.sendPort.nativePort) !=
        NativeStatus.ok) {
      throw StateError('the native core failed to start');
    }
  }

  /// The process-wide core for this isolate.
  static final FfiNativeTransport instance = FfiNativeTransport._();

  /// Finalizers for sessions and streams created through [instance].
  static final NativeLifetime lifetime = _FfiLifetime();

  late final RawReceivePort _port;
  final Map<int, Completer<NativeReply>> _pending = {};
  var _next = 1;

  @override
  int get pending => _pending.length;

  @override
  int handleCount() => otHandleCount();

  @override
  Future<NativeReply> connect({
    required String url,
    required String? connectHost,
    required Uint8List hashes,
    required bool allowAnyCertificate,
    required Uint8List headers,
    required int idleMs,
    required int keepAliveMs,
  }) => _call((port, request) {
    using((arena) {
      otConnect(
        port,
        request,
        url.toNativeUtf8(allocator: arena),
        connectHost == null
            ? nullptr
            : connectHost.toNativeUtf8(allocator: arena),
        _bytes(hashes, arena),
        hashes.length,
        allowAnyCertificate ? 1 : 0,
        _bytes(headers, arena),
        headers.length,
        idleMs,
        keepAliveMs,
      );
    });
  });

  @override
  Future<NativeReply> waitClosed(int session) =>
      _call((port, request) => otWaitClosed(port, request, session));

  @override
  Future<NativeReply> openBi(int session) =>
      _call((port, request) => otOpenBi(port, request, session));

  @override
  Future<NativeReply> write(int stream, Uint8List bytes) {
    final copy = Uint8List.fromList(bytes);
    return _call((port, request) {
      using((arena) {
        otWrite(port, request, stream, _bytes(copy, arena), copy.length);
      });
    });
  }

  @override
  Future<NativeReply> read(int stream) =>
      _call((port, request) => otRead(port, request, stream));

  @override
  void finish(int stream) => otFinish(stream);

  @override
  void cancelRead(int stream) => otCancelRead(stream);

  @override
  void cancelWrite(int stream) => otCancelWrite(stream);

  @override
  Future<NativeReply> reset(int stream, int code) =>
      _call((port, request) => otReset(port, request, stream, code));

  @override
  void streamFree(int stream) => otStreamFree(stream);

  @override
  int close(int session, int code, Uint8List reason) {
    final copy = Uint8List.fromList(reason);
    return using((arena) {
      final pointer = _bytes(copy, arena);
      return otClose(session, code, pointer, copy.length);
    });
  }

  Future<NativeReply> _call(void Function(int port, int request) start) {
    final request = _next++;
    final completer = Completer<NativeReply>();
    _pending[request] = completer;
    _port.keepIsolateAlive = true;
    start(_port.sendPort.nativePort, request);
    return completer.future;
  }

  void _onMessage(Object? message) {
    if (message is! Uint8List || message.length < 20) {
      return;
    }
    final header = ByteData.sublistView(message);
    final request = header.getInt64(0, Endian.host);
    final handle = header.getInt64(8, Endian.host);
    final status = header.getInt32(16, Endian.host);
    final data = message.length > 20
        ? Uint8List.sublistView(message, 20)
        : null;
    _pending.remove(request)?.complete(NativeReply(status, handle, data));
    _port.keepIsolateAlive = _pending.isNotEmpty;
  }

  Pointer<Uint8> _bytes(Uint8List bytes, Allocator allocator) {
    if (bytes.isEmpty) {
      return nullptr;
    }
    final pointer = allocator<Uint8>(bytes.length);
    pointer.asTypedList(bytes.length).setAll(0, bytes);
    return pointer;
  }
}

final class _Token {
  _Token(this.pointer, {required this.session});

  final Pointer<Int64> pointer;
  final bool session;
  var freed = false;
}

final class _FfiLifetime implements NativeLifetime {
  final Expando<_Token> _tokens = Expando<_Token>('open_transport');
  NativeFinalizer? _sessions;
  NativeFinalizer? _streams;

  NativeFinalizer get _sessionFinalizer =>
      _sessions ??= NativeFinalizer(Native.addressOf(otFinalizeSession));

  NativeFinalizer get _streamFinalizer =>
      _streams ??= NativeFinalizer(Native.addressOf(otFinalizeStream));

  @override
  void bind(Finalizable owner, int handle, {required bool session}) {
    final token = otTokenNew(handle);
    _tokens[owner] = _Token(token, session: session);
    final pointer = token.cast<Void>();
    if (session) {
      _sessionFinalizer.attach(owner, pointer, detach: owner, externalSize: 8);
    } else {
      _streamFinalizer.attach(owner, pointer, detach: owner, externalSize: 8);
    }
  }

  @override
  void release(Finalizable owner) {
    final token = _tokens[owner];
    if (token == null || token.freed) {
      return;
    }
    token.freed = true;
    if (token.session) {
      _sessionFinalizer.detach(owner);
    } else {
      _streamFinalizer.detach(owner);
    }
    otTokenFree(token.pointer);
  }
}
