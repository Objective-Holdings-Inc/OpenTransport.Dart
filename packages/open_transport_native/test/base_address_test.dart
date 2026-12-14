// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
@TestOn('vm')
library;

import 'dart:io';

import 'package:open_transport/session.dart';
import 'package:open_transport_native/open_transport_native.dart';
import 'package:test/test.dart';

/// The VM reads `OT_BASE_ADDRESS` from the process environment unless a map is passed. Every test
/// passes its own map, so nothing here depends on, or changes, the environment of the test process.
void main() {
  final explicit = Uri.parse('https://explicit.example.test/hub');
  const environment = 'https://env.example.test/hub';
  const configured = 'https://config.example.test/hub';

  test('the environment overrides the configured value', () {
    expect(
      nativeBaseAddress(
        configured: configured,
        environment: const {'OT_BASE_ADDRESS': environment},
      ),
      Uri.parse(environment),
    );
  });

  test(
    'the explicit Uri overrides the environment and the configured value',
    () {
      expect(
        nativeBaseAddress(
          explicit: explicit,
          configured: configured,
          environment: const {'OT_BASE_ADDRESS': environment},
        ),
        same(explicit),
      );
    },
  );

  test('the configured value is used when the environment has no name', () {
    expect(
      nativeBaseAddress(
        configured: configured,
        environment: const {'OTHER': 'x'},
      ),
      Uri.parse(configured),
    );
  });

  test('nothing injected fails and names the three sources', () {
    expect(
      () => nativeBaseAddress(environment: const {}),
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

  test('a blank environment value falls through to the configured value', () {
    expect(
      nativeBaseAddress(
        configured: configured,
        environment: const {'OT_BASE_ADDRESS': ' \n'},
      ),
      Uri.parse(configured),
    );
  });

  test('an invalid environment value fails naming OT_BASE_ADDRESS and does not fall through', () {
    expect(
      () => nativeBaseAddress(
        configured: configured,
        environment: const {'OT_BASE_ADDRESS': 'http://env.example.test/hub'},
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

  // Dart cannot set an environment variable of its own process, so the real `Platform.environment`
  // path is exercised in a child process that is started with an environment of its own.
  group('the process environment, read in a child process', () {
    Future<String> run(Map<String, String> environment) async {
      final result = await Process.run(Platform.resolvedExecutable, [
        'run',
        'test/support/print_base_address.dart',
      ], environment: environment);
      expect(result.exitCode, 0, reason: '${result.stderr}');
      return (result.stdout as String).trim();
    }

    test('OT_BASE_ADDRESS is the address, and two children differ', () async {
      final first = await run(const {
        'OT_BASE_ADDRESS': 'https://first.example.test/hub',
      });
      final second = await run(const {
        'OT_BASE_ADDRESS': 'https://second.example.test/hub',
      });
      expect(first, 'https://first.example.test/hub');
      expect(second, 'https://second.example.test/hub');
    });

    test(
      'a blank OT_BASE_ADDRESS is not set and the failure names the sources',
      () async {
        final output = await run(const {'OT_BASE_ADDRESS': ' '});
        expect(
          output,
          allOf(
            startsWith('refused: '),
            contains('OT_BASE_ADDRESS'),
            contains('OpenTransport:BaseAddress'),
          ),
        );
      },
    );
  });

  test('two uses with different environments do not interfere', () {
    final a = nativeBaseAddress(
      environment: const {'OT_BASE_ADDRESS': 'https://a.example.test/x'},
    );
    final b = nativeBaseAddress(
      environment: const {'OT_BASE_ADDRESS': 'https://b.example.test/x'},
    );
    final aAgain = nativeBaseAddress(
      environment: const {'OT_BASE_ADDRESS': 'https://a.example.test/x'},
    );
    expect(a, Uri.parse('https://a.example.test/x'));
    expect(b, Uri.parse('https://b.example.test/x'));
    expect(aAgain, a);
  });
}
