@TestOn('vm')
library;

import 'dart:async';
import 'dart:ffi';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:open_transport_native/src/native/ffi_transport.dart';
import 'package:open_transport_native/src/native/native_status.dart';
import 'package:open_transport_native/src/native/ot_ffi.dart';
import 'package:test/test.dart';

import 'support/collect_garbage.dart';

/// Live handles and pending completions after closes and failed connects.
///
/// Run this file on its own. It loads the native core, which is process-wide.
void main() {
  test('handles and pending return to the baseline', () async {
    final transport = FfiNativeTransport.instance;
    final baseline = transport.handleCount();
    expect(transport.pending, 0);

    for (var i = 0; i < 50; i++) {
      expect(transport.close(i + 1, 0, Uint8List(0)), NativeStatus.error);
      transport.streamFree(i + 1);
    }
    expect(transport.handleCount(), baseline);
    expect(transport.pending, 0);

    for (var i = 0; i < 20; i++) {
      final reply = await transport.connect(
        url: 'https://user:secret@example.com/',
        connectHost: null,
        hashes: Uint8List(0),
        allowAnyCertificate: false,
        headers: Uint8List(0),
        idleMs: 30000,
        keepAliveMs: 10000,
        connectTimeoutMs: 15000,
      );
      expect(reply.status, NativeStatus.error);
    }
    expect(transport.handleCount(), baseline);
    expect(transport.pending, 0);

    // A name under `.invalid` never resolves (RFC 6761), so this connect fails with no host and no
    // port chosen by the test.
    final refused = await transport.connect(
      url: 'https://unresolvable.invalid/',
      connectHost: null,
      hashes: Uint8List(0),
      allowAnyCertificate: false,
      headers: Uint8List(0),
      idleMs: 30000,
      keepAliveMs: 10000,
      connectTimeoutMs: 15000,
    );
    expect(refused.status, NativeStatus.error);
    expect(transport.handleCount(), baseline);
    expect(transport.pending, 0);
  }, timeout: const Timeout(Duration(seconds: 30)));

  test('a pointer of 0x1 is refused and not read', () async {
    final transport = FfiNativeTransport.instance;
    final baseline = transport.handleCount();
    final garbage = Pointer<Uint8>.fromAddress(0x1);

    expect(otClose(1, 0, garbage, 4), NativeStatus.error);

    final url = await _connect((url, host, hashes, headers) {
      url.value = garbage.cast();
    });
    expect(url, (status: NativeStatus.error, message: _refused));
    final host = await _connect((url, host, hashes, headers) {
      host.value = garbage.cast();
    });
    expect(host, (status: NativeStatus.error, message: _refused));
    final hashes = await _connect((url, host, hashes, headers) {
      hashes.value = garbage;
    });
    expect(hashes, (status: NativeStatus.error, message: _refused));
    final headers = await _connect((url, host, hashes, headers) {
      headers.value = garbage;
    });
    expect(headers, (status: NativeStatus.error, message: _refused));

    otFinalizeSession(garbage.cast());
    otFinalizeStream(garbage.cast());
    otFinalizeSession(nullptr);
    otFinalizeStream(nullptr);
    final tokens = otTokenCount();
    otTokenFree(garbage.cast());
    otTokenFree(nullptr);
    expect(otTokenCount(), tokens);
    expect(transport.handleCount(), baseline);
  });

  test(
    'a released token is freed by the core once and not finalized again',
    () async {
      final transport = FfiNativeTransport.instance;
      final baseline = transport.handleCount();
      final tokens = otTokenCount();
      for (final session in [true, false]) {
        _bindAndRelease(session: session);
      }
      expect(otTokenCount(), tokens);
      // One full collection: nothing is left for a finalizer to free.
      await collectGarbageUntil(() => true);
      expect(otTokenCount(), tokens);
      expect(transport.handleCount(), baseline);
    },
  );

  test('an unreleased token is finalized on collection', () async {
    final transport = FfiNativeTransport.instance;
    final baseline = transport.handleCount();
    final tokens = otTokenCount();
    expect(_bindTwoAndCount(), tokens + 2);
    await collectGarbageUntil(() => otTokenCount() == tokens);
    expect(otTokenCount(), tokens);
    expect(transport.handleCount(), baseline);
  });

  test('the native core survives isolate exit and re-initialization in new isolates', () async {
    final transport = FfiNativeTransport.instance;
    final baseline = transport.handleCount();

    for (var round = 0; round < 2; round++) {
      final outcome = await Isolate.run(() async {
        final isolateTransport = FfiNativeTransport.instance;
        final reply = await isolateTransport.connect(
          url: 'https://unresolvable.invalid/',
          connectHost: null,
          hashes: Uint8List(0),
          allowAnyCertificate: false,
          headers: Uint8List(0),
          idleMs: 30000,
          keepAliveMs: 10000,
          connectTimeoutMs: 15000,
        );
        return (
          status: reply.status,
          handles: isolateTransport.handleCount(),
          pending: isolateTransport.pending,
        );
      });
      expect(outcome.status, NativeStatus.error);
      expect(outcome.handles, baseline);
      expect(outcome.pending, 0);
    }

    // The original isolate still receives completions after child isolates exit.
    final after = await transport.connect(
      url: 'https://unresolvable.invalid/',
      connectHost: null,
      hashes: Uint8List(0),
      allowAnyCertificate: false,
      headers: Uint8List(0),
      idleMs: 30000,
      keepAliveMs: 10000,
      connectTimeoutMs: 15000,
    );
    expect(after.status, NativeStatus.error);
    expect(transport.handleCount(), baseline);
    expect(transport.pending, 0);
  }, timeout: const Timeout(Duration(seconds: 30)));

  test('a token bound in a child isolate that exits without releasing is finalized', () async {
    final transport = FfiNativeTransport.instance;
    final baselineHandles = transport.handleCount();
    final baselineTokens = otTokenCount();

    final boundInChild = await Isolate.run(() {
      final owner = _Owner();
      FfiNativeTransport.lifetime.bind(owner, _neverIssued, session: true);
      return otTokenCount();
    });

    expect(boundInChild, baselineTokens + 1);
    await collectGarbageUntil(() => otTokenCount() == baselineTokens);
    expect(otTokenCount(), baselineTokens);
    expect(transport.handleCount(), baselineHandles);
  }, timeout: const Timeout(Duration(seconds: 30)));
}

/// The crate's refusal of an address below its pointer floor.
const _refused = 'pointer is not a valid address';

/// The handle table never issues 0, so a finalizer frees the token and finds no slot to release.
/// The token count shows whether the finalizer ran; a real slot needs a live session.
const _neverIssued = 0;

final class _Owner implements Finalizable {}

void _bindAndRelease({required bool session}) {
  final owner = _Owner();
  FfiNativeTransport.lifetime
    ..bind(owner, _neverIssued, session: session)
    ..release(owner)
    ..release(owner);
}

/// Binds two tokens, a session and a stream, to new owners and returns the token count read while both
/// owners are still reachable, so no collection can finalize them before the count. The owners die
/// with this frame and leave their tokens to the finalizer.
int _bindTwoAndCount() {
  final owners = [
    for (final session in [true, false]) _bind(session: session),
  ];
  final count = otTokenCount();
  if (owners.length != 2) {
    throw StateError('two owners were bound');
  }
  return count;
}

/// Binds a token to a new owner and returns the owner.
_Owner _bind({required bool session}) {
  final owner = _Owner();
  FfiNativeTransport.lifetime.bind(owner, _neverIssued, session: session);
  return owner;
}

/// Calls `ot_connect` with valid arguments, after [corrupt] has replaced one of the four pointers,
/// and returns the completion. The port is this test's own.
Future<({int status, String message})> _connect(
  void Function(
    Pointer<Pointer<Utf8>> url,
    Pointer<Pointer<Utf8>> host,
    Pointer<Pointer<Uint8>> hashes,
    Pointer<Pointer<Uint8>> headers,
  )
  corrupt,
) {
  final done = Completer<({int status, String message})>();
  final port = RawReceivePort();
  port.handler = (Object? message) {
    if (message is! Uint8List || message.length < 20) {
      return;
    }
    port.close();
    final header = ByteData.sublistView(message);
    done.complete((
      status: header.getInt32(16, Endian.host),
      message: String.fromCharCodes(message.skip(20)),
    ));
  };
  using((arena) {
    final url = arena<Pointer<Utf8>>()
      ..value = 'https://unresolvable.invalid/'.toNativeUtf8(allocator: arena);
    final host = arena<Pointer<Utf8>>()..value = nullptr;
    final hashes = arena<Pointer<Uint8>>()..value = arena<Uint8>(32);
    final headers = arena<Pointer<Uint8>>()..value = arena<Uint8>(4);
    headers.value.asTypedList(4).setAll(0, const [0x61, 0, 0x62, 0]);
    corrupt(url, host, hashes, headers);
    otConnect(
      port.sendPort.nativePort,
      1,
      url.value,
      host.value,
      hashes.value,
      32,
      0,
      headers.value,
      4,
      30000,
      10000,
      15000,
    );
  });
  return done.future;
}
