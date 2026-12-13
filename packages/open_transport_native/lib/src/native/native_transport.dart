// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
import 'dart:ffi';
import 'dart:typed_data';

import 'native_status.dart';

/// One completion from the native core, or from a test double.
final class NativeReply {
  /// A completion with [status], [handle] and an optional payload.
  const NativeReply(this.status, this.handle, this.data);

  /// The status word (`NativeStatus`).
  final int status;

  /// A session handle, a stream handle, an HTTP status, or a reset code.
  final int handle;

  /// Payload bytes. Null when the completion carries none.
  final Uint8List? data;
}

/// The byte pipe the session adapter drives.
///
/// A test passes its own implementation. The production caller uses the Rust core.
/// The transport copies every buffer before its method returns, then completes later.
abstract interface class NativeTransport {
  /// Opens a session. On success [NativeReply.handle] is the session and [NativeReply.data]
  /// is the control-stream handle as a native-endian `i64`.
  Future<NativeReply> connect({
    required String url,
    required String? connectHost,
    required Uint8List hashes,
    required bool allowAnyCertificate,
    required Uint8List headers,
    required int idleMs,
    required int keepAliveMs,
  });

  /// Completes when the session ends, with a peer-close payload.
  Future<NativeReply> waitClosed(int session);

  /// Opens a bidirectional stream. [NativeReply.handle] is the stream.
  Future<NativeReply> openBi(int session);

  /// Writes [bytes] on [stream]. One write is in flight per stream.
  Future<NativeReply> write(int stream, Uint8List bytes);

  /// Reads the next chunk from [stream].
  Future<NativeReply> read(int stream);

  /// Finishes the send side of [stream].
  void finish(int stream);

  /// Abandons an in-flight [read]. A stream with no read waiting is unchanged.
  void cancelRead(int stream);

  /// Abandons an in-flight [write] so its send lock is released.
  void cancelWrite(int stream);

  /// Resets both directions of [stream] with an application [code].
  Future<NativeReply> reset(int stream, int code);

  /// Drops [stream]. The default path resets both directions with `cancel`.
  void streamFree(int stream);

  /// Closes [session] with an application [code] and a UTF-8 [reason].
  ///
  /// Returns [NativeStatus.ok] when the handle was removed, or [NativeStatus.error]
  /// when the arguments or the handle were refused. A refusal does not close.
  int close(int session, int code, Uint8List reason);

  /// Live native sessions and streams.
  int handleCount();

  /// Completions that have not been delivered.
  int get pending;
}

/// Binds a Dart object to a native handle so a missed [NativeLifetime.release] still
/// drops the handle.
///
/// The token is one `i64` that the native core allocates and frees with its own allocator. The
/// native finalizer frees it and does not call Dart. [release] detaches that finalizer and hands
/// the token back to the core to free, so the callback does not run.
abstract interface class NativeLifetime {
  /// Arms the finalizer for [owner]. [session] selects the session or stream entry point.
  void bind(Finalizable owner, int handle, {required bool session});

  /// Detaches the finalizer and frees the token. A second call is a no-op.
  void release(Finalizable owner);
}
