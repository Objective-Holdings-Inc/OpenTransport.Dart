@TestOn('vm')
library;

import 'dart:typed_data';

import 'package:open_transport_native/src/native/ffi_transport.dart';
import 'package:open_transport_native/src/native/native_status.dart';
import 'package:test/test.dart';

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
    );
    expect(refused.status, NativeStatus.error);
    expect(transport.handleCount(), baseline);
    expect(transport.pending, 0);
  }, timeout: const Timeout(Duration(seconds: 30)));
}
