// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
@TestOn('vm || wasm')
library;

import 'package:open_transport/session.dart';
import 'package:test/test.dart';

/// The base address contract of issue 31: an explicit `Uri`, then `OT_BASE_ADDRESS`, then the
/// configuration value `OpenTransport:BaseAddress`; none of them is a failure that names all three.
/// One rule judges every source: scheme `https` or `wss`, `ws` only for a loopback host, a host, no
/// userinfo, no query, no fragment, and no port 0. A refusal names the source, never the value.
void main() {
  final explicit = Uri.parse('https://explicit.example.test/hub');
  const environment = 'https://env.example.test/hub';
  const configured = 'https://config.example.test/hub';

  const stringSource = {
    'OT_BASE_ADDRESS': 'the environment variable OT_BASE_ADDRESS',
    'OpenTransport:BaseAddress':
        'the configuration value OpenTransport:BaseAddress',
  };

  Uri resolveFrom(String source, String value) => switch (source) {
    'OT_BASE_ADDRESS' => BaseAddress.resolve(environment: value),
    'OpenTransport:BaseAddress' => BaseAddress.resolve(configured: value),
    _ => throw ArgumentError.value(source),
  };

  String shown(String value) => value.runes
      .map(
        (r) => r < 0x20 || r == 0x7f
            ? '\\u${r.toRadixString(16).padLeft(4, '0')}'
            : String.fromCharCode(r),
      )
      .join();

  test('the three source names are the contract names', () {
    expect(BaseAddress.environmentName, 'OT_BASE_ADDRESS');
    expect(BaseAddress.configurationName, 'OpenTransport:BaseAddress');
  });

  test('no source fails and names every source', () {
    expect(
      BaseAddress.resolve,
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
  });

  test(
    'an empty or blank environment value and configured value are not set',
    () {
      for (final blank in ['', ' ', '   ', '\t', '\n', ' \r\n\t ']) {
        expect(
          () => BaseAddress.resolve(environment: blank, configured: blank),
          throwsA(
            isA<BaseAddressException>().having(
              (e) => e.message,
              'message',
              allOf(
                contains('OT_BASE_ADDRESS'),
                contains('OpenTransport:BaseAddress'),
              ),
            ),
          ),
          reason: 'blank ${blank.codeUnits}',
        );
      }
    },
  );

  test('a blank environment value falls through to the configured value', () {
    for (final blank in ['', ' ', '\t', ' \r\n ']) {
      expect(
        BaseAddress.resolve(environment: blank, configured: configured),
        Uri.parse(configured),
        reason: 'blank ${blank.codeUnits}',
      );
    }
  });

  test('a non-blank invalid environment value does not fall through', () {
    for (final invalid in [
      'http://example.test/hub',
      'not a uri',
      'https://example.test/hub\n',
    ]) {
      expect(
        () => BaseAddress.resolve(environment: invalid, configured: configured),
        throwsA(
          isA<BaseAddressException>().having(
            (e) => e.message,
            'message',
            contains('OT_BASE_ADDRESS'),
          ),
        ),
        reason: invalid,
      );
    }
  });

  test('the configured value alone is used', () {
    expect(BaseAddress.resolve(configured: configured), Uri.parse(configured));
  });

  test('the environment overrides the configured value', () {
    expect(
      BaseAddress.resolve(environment: environment, configured: configured),
      Uri.parse(environment),
    );
  });

  test('the explicit Uri overrides both', () {
    expect(
      BaseAddress.resolve(
        explicit: explicit,
        environment: environment,
        configured: configured,
      ),
      same(explicit),
    );
  });

  test('an invalid explicit Uri does not fall through to a valid source', () {
    expect(
      () => BaseAddress.resolve(
        explicit: Uri.parse('http://example.test/'),
        environment: environment,
        configured: configured,
      ),
      throwsA(
        isA<BaseAddressException>().having(
          (e) => e.message,
          'message',
          contains('Uri'),
        ),
      ),
    );
  });

  const accepted = [
    'https://example.test/hub',
    'https://example.test',
    'wss://example.test/hub',
    'https://[2001:db8::1]/hub',
    'ws://localhost/hub',
    'ws://api.localhost/hub',
    'ws://127.0.0.1/hub',
    'ws://127.8.9.10/hub',
    'ws://[::1]/hub',
    'ws://[0:0:0:0:0:0:0:1]/hub',
  ];

  const refused = [
    'http://example.test/hub',
    'ftp://example.test/hub',
    'ws://example.test/hub',
    'ws://[2001:db8::1]/hub',
    'ws://10.0.0.1/hub',
    'ws://128.0.0.1/hub',
    'ws://notlocalhost/hub',
    'ws://localhost.example.test/hub',
    'ws://127.0.0.1.example.test/hub',
    'https://user:secret@example.test/hub',
    'https://user@example.test/hub',
    'https://example.test/hub?token=abc',
    'https://example.test/hub?',
    'https://example.test/hub#x',
    'https://example.test/hub#',
    'https://example.test:0/hub',
    'example.test/hub',
    '/relative/hub',
    'https:///hub',
  ];

  // A string only: whitespace and control characters, which a Uri has already escaped, and a zero
  // port on ws or wss, which Uri drops while it parses.
  const refusedStrings = [
    'wss://example.test:0/hub',
    'ws://[::1]:0/hub',
    'https://example.test:00/hub',
    'https://example.test/hub\n',
    'https://example.test/hub\r\n',
    'https://example.test/hub\t',
    'https://example.test/\u0001hub',
    'https://example.test/hub\u007f',
    'https://exam\u0000ple.test/hub',
    'not a uri',
  ];

  group('a string source', () {
    for (final source in stringSource.keys) {
      for (final value in accepted) {
        test('$source accepts $value', () {
          expect(resolveFrom(source, value), Uri.parse(value));
        });
      }
      for (final value in [...refused, ...refusedStrings]) {
        test('$source refuses ${shown(value)}', () {
          expect(
            () => resolveFrom(source, value),
            throwsA(
              isA<BaseAddressException>().having(
                (e) => e.message,
                'message',
                contains(stringSource[source]),
              ),
            ),
          );
        });
      }
    }

    test('a value with spaces around it is trimmed and then judged', () {
      expect(
        BaseAddress.resolve(environment: '  $environment  '),
        Uri.parse(environment),
      );
      expect(
        () => BaseAddress.resolve(environment: '  http://example.test/  '),
        throwsA(isA<BaseAddressException>()),
      );
    });
  });

  group('the explicit Uri', () {
    for (final value in accepted) {
      test('accepts $value', () {
        final uri = Uri.parse(value);
        expect(BaseAddress.resolve(explicit: uri), same(uri));
      });
    }
    for (final value in refused) {
      test('refuses $value', () {
        expect(
          () => BaseAddress.resolve(explicit: Uri.parse(value)),
          throwsA(
            isA<BaseAddressException>().having(
              (e) => e.message,
              'message',
              contains('the Uri argument'),
            ),
          ),
        );
      });
    }
  });

  test(
    'a refusal names the source and shows neither the value nor its host',
    () {
      const secret = 'https://user:secret@example.test/hub?token=abc#x';
      final failures = <BaseAddressException>[];
      for (final run in [
        () => BaseAddress.resolve(explicit: Uri.parse(secret)),
        () => BaseAddress.resolve(environment: secret),
        () => BaseAddress.resolve(configured: secret),
        () => BaseAddress.resolve(environment: 'ws://remote.example.test/hub'),
      ]) {
        try {
          run();
          fail('expected a refusal');
        } on BaseAddressException catch (e) {
          failures.add(e);
        }
      }
      for (final failure in failures) {
        for (final text in [failure.message, failure.toString()]) {
          expect(text, isNot(contains('secret')));
          expect(text, isNot(contains('user')));
          expect(text, isNot(contains('example.test')));
          expect(text, isNot(contains('token')));
        }
      }
    },
  );

  test('two resolutions with different values do not interfere', () {
    final first = BaseAddress.resolve(environment: environment);
    final second = BaseAddress.resolve(configured: configured);
    final third = BaseAddress.resolve(environment: environment);
    expect(first, Uri.parse(environment));
    expect(second, Uri.parse(configured));
    expect(third, first);
  });
}
