@TestOn('vm')
library;

import 'dart:convert';

import 'package:test/test.dart';

import '../check_bundle_no_default_address.dart';

List<int> _utf16Le(String text) {
  final out = <int>[];
  for (final unit in text.codeUnits) {
    out
      ..add(unit & 0xff)
      ..add((unit >> 8) & 0xff);
  }
  return out;
}

void main() {
  test('detects hardcoded localhost, loopback, and fixed-port URLs', () {
    const samples = {
      'a localhost URL': [
        'https://localhost/hub',
        'wss://api.LOCALHOST/hub',
        'ws://localhost/desk-ws',
        'https://a!b@localhost/',
        "https://a'b@localhost/",
      ],
      'a localhost host with fixed port': [
        'localhost:4433',
        'api.LOCALHOST:8443',
      ],
      'an IPv4 loopback or wildcard address': [
        'https://127.0.0.1/hub',
        '"0.0.0.0"',
      ],
      'an IPv6 loopback or wildcard URL': [
        'https://[::1]/hub',
        'wss://[::]/hub',
        'ws://[0:0:0:0:0:0:0:0]/x',
        'ws://[::0]/x',
        'ws://[::ffff:0:0]/x',
        'https://[0:0:0:0:0:0:0:1]/hub',
        'ws://[0::1]/x',
        'ws://[::0001]/x',
        'wss://[::ffff:7f00:1]/hub',
        'ws://[0:0:0:0:0:ffff:7f00:1]/x',
        'ws://[::ffff:7f12:3456]/x',
        'https://[::ffff:127.0.0.1]/hub',
        'ws://[0:0:0:0:0:ffff::]/x',
      ],
      'a fixed port in a URL': [
        'https://example.test:4433/hub',
        'wss://example.test:8443/desk-ws',
        'https://[2001:db8::1]:4433/hub',
      ],
    };
    for (final entry in samples.entries) {
      for (final sample in entry.value) {
        expect(
          scanBundleBytes(utf8.encode(sample)),
          contains(startsWith('${entry.key}:')),
          reason: sample,
        );
      }
    }
  });

  test('detects default addresses adjacent to binary bytes', () {
    final adjacentCases = <String, List<int>>{
      'wss://localhost followed by 0x30': [
        ...utf8.encode('wss://localhost'),
        0x30,
      ],
      'wss://localhost followed by 0x41': [
        ...utf8.encode('wss://localhost'),
        0x41,
      ],
      '0x30 followed by 127.0.0.1': [0x30, ...utf8.encode('127.0.0.1')],
      '127.0.0.1 followed by 0x30': [...utf8.encode('127.0.0.1'), 0x30],
      '0x30 around 0.0.0.0': [0x30, ...utf8.encode('0.0.0.0'), 0x39],
    };
    for (final entry in adjacentCases.entries) {
      expect(scanBundleBytes(entry.value), isNotEmpty, reason: entry.key);
    }
  });

  test(
    'detects UTF-16LE encoded default addresses at even and odd offsets',
    () {
      final samples = [
        'https://localhost:4433/hub',
        'wss://localhost/ws',
        '127.0.0.1',
        'wss://[::1]/ws',
      ];
      for (final sample in samples) {
        expect(
          scanBundleBytes(_utf16Le(sample)),
          isNotEmpty,
          reason: 'even-offset UTF-16LE: $sample',
        );
        expect(
          scanBundleBytes([0xff, ..._utf16Le(sample)]),
          isNotEmpty,
          reason: 'odd-offset UTF-16LE: $sample',
        );
      }
    },
  );

  test('allows bare loopback check strings, binary gaps, and port 0 URLs', () {
    const allowed = [
      'if (host == "localhost" || host.endsWith(".localhost")) return true;',
      'https://example.test/hub',
      'https://example.test:0/hub',
      'OT_BASE_ADDRESS',
      'OpenTransport:BaseAddress',
    ];
    for (final sample in allowed) {
      expect(scanBundleBytes(utf8.encode(sample)), isEmpty, reason: sample);
    }
    // Binary bytes separating `://` from a later bare `'localhost'` check must not match.
    expect(
      scanBundleBytes([
        ...utf8.encode('://'),
        0x00,
        0x01,
        0x02,
        ...utf8.encode('localhost'),
      ]),
      isEmpty,
    );
  });

  group('required markers', () {
    test('parses --require-marker flags and file paths', () {
      final parsed = parseBundleScannerArgs([
        '--require-marker',
        'OT_BASE_ADDRESS',
        '--require-marker=WebTransport requires an https URL',
        'build/wasm_compile_check.wasm',
        'build/wasm_compile_check.mjs',
      ]);
      expect(parsed.requiredMarkers, [
        'OT_BASE_ADDRESS',
        'WebTransport requires an https URL',
      ]);
      expect(parsed.files, [
        'build/wasm_compile_check.wasm',
        'build/wasm_compile_check.mjs',
      ]);
    });

    test('rejects malformed CLI arguments', () {
      expect(() => parseBundleScannerArgs(const []), throwsFormatException);
      expect(
        () => parseBundleScannerArgs(const ['--require-marker']),
        throwsFormatException,
      );
      expect(
        () => parseBundleScannerArgs(const ['--require-marker', 'x']),
        throwsFormatException,
      );
      expect(
        () => parseBundleScannerArgs(const ['--unknown', 'bundle.js']),
        throwsFormatException,
      );
    });

    test('detects required markers in Latin-1 and UTF-16LE payloads', () {
      const marker = 'OT_BASE_ADDRESS';
      expect(
        bundleBytesContainMarker(utf8.encode('x $marker y'), marker),
        isTrue,
      );
      expect(bundleBytesContainMarker(_utf16Le(marker), marker), isTrue);
      expect(
        bundleBytesContainMarker([0xaa, ..._utf16Le(marker)], marker),
        isTrue,
      );
      expect(
        bundleBytesContainMarker(utf8.encode('stub only'), marker),
        isFalse,
      );
    });

    test(
      'fails loudly when a required marker is missing (tree-shaken stub)',
      () {
        final problems = checkBundlePayloads(
          {'stub.js': utf8.encode('console.log(7);')},
          requiredMarkers: const ['OT_BASE_ADDRESS'],
        );
        expect(problems, contains(contains('missing required marker')));

        final clean = checkBundlePayloads(
          {
            'app.wasm': _utf16Le('OT_BASE_ADDRESS'),
            'app.mjs': utf8.encode('export function instantiate() {}'),
          },
          requiredMarkers: const ['OT_BASE_ADDRESS'],
        );
        expect(clean, isEmpty);
      },
    );
  });
}
