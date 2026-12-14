// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
@TestOn('vm || wasm')
library;

import 'package:open_transport/session.dart';
import 'package:test/test.dart';

import 'support/desk_catalog.dart';
import 'support/fixture_validator.dart';
import 'support/harness.dart';

void main() {
  test('OT-SES-021 defaults are 30 s idle and 10 s keep-alive', () {
    final server = SessionOptions()..validate();
    expect(
      server.idleTimeout,
      const Duration(seconds: SessionLimits.idleTimeoutSeconds),
    );
    expect(
      server.keepAliveInterval,
      const Duration(seconds: SessionLimits.keepAliveIntervalSeconds),
    );
    final client = SessionClientOptions(catalogVersion: '2.1')..validate();
    expect(client.idleTimeout, server.idleTimeout);
    expect(client.keepAliveInterval, server.keepAliveInterval);
  });

  test('OT-SES-021 idleTimeout 29999 ms is refused', () {
    _refuseIdle(const Duration(milliseconds: 29999));
    _refuseClient(idleTimeout: const Duration(milliseconds: 29999));
  });

  test('OT-SES-021 idleTimeout 30000 ms is accepted', () {
    _acceptIdle(const Duration(milliseconds: 30000));
  });

  test('OT-SES-021 idleTimeout 3600000 ms is accepted', () {
    _acceptIdle(const Duration(milliseconds: 3600000));
  });

  test('OT-SES-021 idleTimeout 3600001 ms is refused', () {
    _refuseIdle(const Duration(milliseconds: 3600001));
    _refuseClient(idleTimeout: const Duration(milliseconds: 3600001));
  });

  test('OT-SES-021 keepAliveInterval 999 ms is refused', () {
    _refuseKeepAlive(const Duration(milliseconds: 999));
    _refuseClient(keepAliveInterval: const Duration(milliseconds: 999));
  });

  test('OT-SES-021 keepAliveInterval 1000 ms is accepted', () {
    _acceptKeepAlive(const Duration(milliseconds: 1000));
  });

  test('OT-SES-021 keepAliveInterval 10000 ms is accepted', () {
    _acceptKeepAlive(const Duration(milliseconds: 10000));
  });

  test('OT-SES-021 keepAliveInterval 10001 ms is refused', () {
    _refuseKeepAlive(const Duration(milliseconds: 10001));
    _refuseClient(keepAliveInterval: const Duration(milliseconds: 10001));
  });

  test('OT-SES-021 Duration.zero is refused', () {
    _refuseIdle(Duration.zero);
    _refuseKeepAlive(Duration.zero);
    _refuseClient(idleTimeout: Duration.zero);
    _refuseClient(keepAliveInterval: Duration.zero);
  });

  test('OT-SES-021 idleTimeout below the floor is refused before serve', () {
    expect(
      () => SessionServer(
        transport: MemoryDuplexPair().server,
        options: SessionOptions(
          idleTimeout: const Duration(milliseconds: 29999),
        ),
        validator: FixtureValidator(),
        catalog: DeskCatalog(),
      ),
      _throwsNamed('idleTimeout'),
    );
  });

  test(
    'OT-SES-021 keepAliveInterval above the maximum is refused before serve',
    () {
      expect(
        () => SessionServer(
          transport: MemoryDuplexPair().server,
          options: SessionOptions(
            keepAliveInterval: const Duration(milliseconds: 10001),
          ),
          validator: FixtureValidator(),
          catalog: DeskCatalog(),
        ),
        _throwsNamed('keepAliveInterval'),
      );
    },
  );

  test(
    'OT-SES-021 a quiet interval is not a session frame or a REFRESH',
    () async {
      final harness = SessionHarness.startReady();
      addTearDown(harness.dispose);
      await harness.handshake();
      harness.time.advance(
        const Duration(seconds: SessionLimits.keepAliveIntervalSeconds),
      );
      expect(harness.server.closeCode, isNull);
      expect(harness.server.isReady, isTrue);
      harness.time.advance(
        const Duration(seconds: SessionLimits.refreshMinIntervalSeconds),
      );
      await harness.writeRefresh('member-renewed');
      expect((await harness.readControl())?.type, FrameType.refreshed);
      expect(harness.server.closeCode, isNull);
    },
  );
}

Matcher _throwsNamed(String name) =>
    throwsA(isA<ArgumentError>().having((e) => e.name, 'name', name));

void _acceptIdle(Duration idleTimeout) {
  SessionOptions(idleTimeout: idleTimeout).validate();
  SessionClientOptions(
    catalogVersion: '2.1',
    idleTimeout: idleTimeout,
  ).validate();
}

void _acceptKeepAlive(Duration keepAliveInterval) {
  SessionOptions(keepAliveInterval: keepAliveInterval).validate();
  SessionClientOptions(
    catalogVersion: '2.1',
    keepAliveInterval: keepAliveInterval,
  ).validate();
}

void _refuseIdle(Duration idleTimeout) {
  expect(
    () => SessionOptions(idleTimeout: idleTimeout).validate(),
    _throwsNamed('idleTimeout'),
  );
}

void _refuseKeepAlive(Duration keepAliveInterval) {
  expect(
    () => SessionOptions(keepAliveInterval: keepAliveInterval).validate(),
    _throwsNamed('keepAliveInterval'),
  );
}

void _refuseClient({Duration? idleTimeout, Duration? keepAliveInterval}) {
  expect(
    () => SessionClientOptions(
      catalogVersion: '2.1',
      idleTimeout:
          idleTimeout ??
          const Duration(seconds: SessionLimits.idleTimeoutSeconds),
      keepAliveInterval:
          keepAliveInterval ??
          const Duration(seconds: SessionLimits.keepAliveIntervalSeconds),
    ).validate(),
    throwsA(
      isA<ArgumentError>().having(
        (e) => e.name,
        'name',
        idleTimeout != null ? 'idleTimeout' : 'keepAliveInterval',
      ),
    ),
  );
  expect(
    () => SessionClient(
      transport: MemoryDuplexPair().client,
      options: SessionClientOptions(
        catalogVersion: '2.1',
        idleTimeout:
            idleTimeout ??
            const Duration(seconds: SessionLimits.idleTimeoutSeconds),
        keepAliveInterval:
            keepAliveInterval ??
            const Duration(seconds: SessionLimits.keepAliveIntervalSeconds),
      ),
      tokens: (_) async => 'member',
    ),
    throwsA(
      isA<ArgumentError>().having(
        (e) => e.name,
        'name',
        idleTimeout != null ? 'idleTimeout' : 'keepAliveInterval',
      ),
    ),
  );
}
