// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
@TestOn('vm')
library;

import 'dart:async';

import 'package:open_transport/session.dart';
import 'package:open_transport_web/open_transport_web.dart';
import 'package:test/test.dart';

import 'support/fake_browser.dart';

/// `DuplexStream.whenPeerReset` of the browser stream (issue 98). In a file of its own: `browser_duplex_test.dart` has a
/// test that waits for the garbage collector, which a test that leaves streams behind before it can delay.
void main() {
  late FakeBrowser fake;

  setUp(() {
    fake = FakeBrowser()..selectedProtocol = ProtocolTokens.messagePack;
  });

  tearDown(() {
    fake.completeClose(const BrowserCloseInfo(closeCode: 0, reason: ''));
  });

  test('whenPeerReset completes with the code of a peer reset, and not for a FIN or a local reset (issue 98)', () async {
    final session = await openFake(fake);
    final finished = await session.openStream();
    final fin = fake.created.last;
    var finishedDone = false;
    unawaited(finished.whenPeerReset.then((_) => finishedDone = true));
    final finRead = finished.read();
    fin.completeRead(const BrowserReadResult.end());
    expect(await finRead, isNull);
    await _flush();
    expect(finishedDone, isFalse, reason: 'a FIN is no reset');

    final local = await session.openStream();
    var localDone = false;
    unawaited(local.whenPeerReset.then((_) => localDone = true));
    await local.reset(StreamResetCode.refused);
    await _flush();
    expect(localDone, isFalse, reason: 'this side reset it');

    final reset = await session.openStream();
    final peer = fake.created.last;
    StreamResetCode? seen;
    unawaited(reset.whenPeerReset.then((code) => seen = code));
    final resetRead = reset.read();
    peer.completeRead(const BrowserReadResult.reset(2));
    expect(await resetRead, isNull);
    await _flush();
    expect(seen, StreamResetCode.frameError);
  });
}

Future<void> _flush() async {
  await Future<void>.delayed(Duration.zero);
  await Future<void>.delayed(Duration.zero);
}
