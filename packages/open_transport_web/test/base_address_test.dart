// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
@TestOn('vm || browser')
library;

import 'dart:typed_data';

import 'package:open_transport/session.dart';
import 'package:open_transport_web/open_transport_web.dart';
import 'package:test/test.dart';

import 'support/fake_browser.dart';

/// A page has no process environment. The address is an explicit `Uri`, the compile-time define
/// `OT_BASE_ADDRESS` (`--dart-define`), or a configuration value the host page passes in. These
/// tests run on the VM and in the browser (dart2wasm): the platform-independent part, and the
/// connector with a test double. No lane of `dart test` can run the case of a run with a define: a
/// define reaches neither a VM test isolate nor a dart2wasm suite (`package:test` passes no compiler
/// arguments to dart2wasm), and the library does not compile with dart2js (unsupported for 1.0, design lock D4). That case
/// stays skipped here (OpenTransport.Dart issue 65, item 3).
/// The define of this test run, empty unless the suite was started with `--define=OT_BASE_ADDRESS`.
const _definedByTheRun = String.fromEnvironment('OT_BASE_ADDRESS');

/// The two tests that read the default of `injected` are about a run with no define.
final String? _skipWhenDefined = _definedByTheRun.isEmpty
    ? null
    : 'this run was started with --define=OT_BASE_ADDRESS, so the default of `injected` is that '
          'value; these tests are about a run with no define';

void main() {
  final explicit = Uri.parse('https://explicit.example.test/hub');
  const injected = 'https://env.example.test/hub';
  const configured = 'https://config.example.test/hub';

  test('the define overrides the configured value', () {
    expect(
      browserBaseAddress(injected: injected, configured: configured),
      Uri.parse(injected),
    );
  });

  test('the explicit Uri overrides the define and the configured value', () {
    expect(
      browserBaseAddress(
        explicit: explicit,
        injected: injected,
        configured: configured,
      ),
      same(explicit),
    );
  });

  test('the configured value is used when no define is given', () {
    expect(browserBaseAddress(configured: configured), Uri.parse(configured));
  }, skip: _skipWhenDefined);

  test('nothing injected fails and names the three sources', () {
    expect(
      browserBaseAddress,
      throwsA(
        isA<BaseAddressException>().having(
          (e) => e.message,
          'message',
          allOf(
            contains('Uri'),
            contains('OT_BASE_ADDRESS'),
            contains('OpenTransport:BaseAddress'),
          ),
        ),
      ),
    );
  }, skip: _skipWhenDefined);

  test(
    'the define of this run is the address',
    () {
      expect(browserBaseAddress(), Uri.parse(_definedByTheRun));
    },
    skip: _definedByTheRun.isEmpty
        ? 'no --define=OT_BASE_ADDRESS in this run; this test is about a run with one'
        : null,
  );

  test('a define that breaks the rule fails naming OT_BASE_ADDRESS and does not fall through', () {
    expect(
      () => browserBaseAddress(
        injected: 'http://env.example.test/hub',
        configured: configured,
      ),
      throwsA(
        isA<BaseAddressException>().having(
          (e) => e.message,
          'message',
          allOf(
            contains('OT_BASE_ADDRESS'),
            isNot(contains('env.example.test')),
          ),
        ),
      ),
    );
  });

  test('the connector receives exactly the injected Uri', () async {
    final seen = <Uri>[];
    final fake = FakeBrowser()..selectedProtocol = ProtocolTokens.messagePack;
    final address = browserBaseAddress(injected: injected);

    final session = await openBrowserSession(
      url: address,
      codec: SessionCodecKind.messagePack,
      open:
          ({
            required Uri url,
            required List<Uint8List> serverCertificateHashes,
            required List<String> protocols,
          }) async {
            seen.add(url);
            return fake;
          },
    );

    expect(seen, [Uri.parse(injected)]);
    expect(seen.single.toString(), injected);
    fake.completeClose(const BrowserCloseInfo(closeCode: 0, reason: ''));
    await session.close(SessionCloseCode.done);
  });

  test(
    'two sessions with different addresses each reach their own host',
    () async {
      final seen = <Uri>[];
      Future<DuplexSession> open(Uri url) async {
        final fake = FakeBrowser()
          ..selectedProtocol = ProtocolTokens.messagePack;
        return openBrowserSession(
          url: url,
          codec: SessionCodecKind.messagePack,
          open:
              ({
                required Uri url,
                required List<Uint8List> serverCertificateHashes,
                required List<String> protocols,
              }) async {
                seen.add(url);
                return fake;
              },
        );
      }

      final first = await open(browserBaseAddress(injected: injected));
      final second = await open(browserBaseAddress(configured: configured));

      expect(seen, [Uri.parse(injected), Uri.parse(configured)]);
      await first.close(SessionCloseCode.done);
      await second.close(SessionCloseCode.done);
    },
  );
}
