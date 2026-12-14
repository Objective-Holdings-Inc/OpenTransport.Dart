// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
/// Bindings to the Rust core in `native/src/lib.rs`.
///
/// Each call copies its buffers before it returns. The caller keeps and frees
/// those buffers. Completions are posted to the isolate port, never through a
/// callback pointer.
@DefaultAsset('package:open_transport_native/src/native/ot_ffi.dart')
library;

import 'dart:ffi';

import 'package:ffi/ffi.dart';

/// `bool Dart_PostCObject(Dart_Port, Dart_CObject*)`.
typedef DartPostCObject = Int8 Function(Int64 port, Pointer<Dart_CObject>);

/// Starts the runtime on first use.
///
/// `post` is a process-lifetime function pointer. It is stored and not freed.
@Native<Int32 Function(Pointer<NativeFunction<DartPostCObject>>, Int64)>(
  symbol: 'ot_init',
)
external int otInit(Pointer<NativeFunction<DartPostCObject>> post, int port);

/// Live sessions and streams. Zero before [otInit].
@Native<Int64 Function()>(symbol: 'ot_handle_count')
external int otHandleCount();

/// Opens a session. Pointers are copied before this returns.
///
/// On success the completion handle is the session and the payload is the
/// control-stream handle (native-endian `i64`).
@Native<
  Void Function(
    Int64,
    Int64,
    Pointer<Utf8>,
    Pointer<Utf8>,
    Pointer<Uint8>,
    Int64,
    Int32,
    Pointer<Uint8>,
    Int64,
    Int64,
    Int64,
  )
>(symbol: 'ot_connect')
external void otConnect(
  int port,
  int request,
  Pointer<Utf8> url,
  Pointer<Utf8> connectHost,
  Pointer<Uint8> hashes,
  int hashesLen,
  int allowAnyCertificate,
  Pointer<Uint8> headers,
  int headersLen,
  int idleMs,
  int keepAliveMs,
);

/// Completes with the peer-close record. No buffer crosses this call.
@Native<Void Function(Int64, Int64, Int64)>(symbol: 'ot_wait_closed')
external void otWaitClosed(int port, int request, int session);

/// Opens a bidirectional stream on [session].
@Native<Void Function(Int64, Int64, Int64)>(symbol: 'ot_open_bi')
external void otOpenBi(int port, int request, int session);

/// Writes [len] bytes. The bytes are copied before this returns.
@Native<Void Function(Int64, Int64, Int64, Pointer<Uint8>, Int64)>(
  symbol: 'ot_write',
)
external void otWrite(
  int port,
  int request,
  int stream,
  Pointer<Uint8> data,
  int len,
);

/// Reads the next chunk from [stream].
@Native<Void Function(Int64, Int64, Int64)>(symbol: 'ot_read')
external void otRead(int port, int request, int stream);

/// Finishes the send side. The receive side stays readable.
@Native<Void Function(Int64)>(symbol: 'ot_finish')
external void otFinish(int stream);

/// Abandons an in-flight read. A stream with no read waiting is unchanged.
@Native<Void Function(Int64)>(symbol: 'ot_cancel_read')
external void otCancelRead(int stream);

/// Abandons an in-flight write so its send lock is released.
@Native<Void Function(Int64)>(symbol: 'ot_cancel_write')
external void otCancelWrite(int stream);

/// Resets both directions with an application code.
@Native<Void Function(Int64, Int64, Int64, Int64)>(symbol: 'ot_reset')
external void otReset(int port, int request, int stream, int code);

/// Drops [stream]. The default path resets both directions with `cancel`.
@Native<Void Function(Int64)>(symbol: 'ot_stream_free')
external void otStreamFree(int stream);

/// Closes [session]. [reason] is copied before this returns.
///
/// Invalid arguments return an error and do not close and do not read a
/// rejected pointer.
@Native<Int32 Function(Int64, Int64, Pointer<Uint8>, Int64)>(symbol: 'ot_close')
external int otClose(
  int session,
  int code,
  Pointer<Uint8> reason,
  int reasonLen,
);

/// Allocates a finalizer token holding [handle].
///
/// The core allocates and frees every token with one allocator. Pass the token to exactly one of
/// [otTokenFree], [otFinalizeSession] or [otFinalizeStream].
@Native<Pointer<Int64> Function(Int64)>(symbol: 'ot_token_new')
external Pointer<Int64> otTokenNew(int handle);

/// Frees a token without releasing its handle. A null, low, or misaligned token is ignored.
@Native<Void Function(Pointer<Int64>)>(symbol: 'ot_token_free')
external void otTokenFree(Pointer<Int64> token);

/// Live finalizer tokens: a diagnostic for tests and leak checks, not a control a binding acts on.
@Native<Int64 Function()>(symbol: 'ot_token_count')
external int otTokenCount();

/// Frees a session token from [otTokenNew] and releases that session.
///
/// It does not call Dart. A null, low, or misaligned token is ignored and not freed.
@Native<Void Function(Pointer<Void>)>(symbol: 'ot_finalize_session')
external void otFinalizeSession(Pointer<Void> token);

/// Frees a stream token from [otTokenNew] and releases that stream.
///
/// Ownership matches [otFinalizeSession].
@Native<Void Function(Pointer<Void>)>(symbol: 'ot_finalize_stream')
external void otFinalizeStream(Pointer<Void> token);
