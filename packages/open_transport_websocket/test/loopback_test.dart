// Against the OpenTransport.NET WebSocket host (`MapOpenTransportWebSocket`), started by this test on
// loopback port 0 from test/host. Skips unless OPENTRANSPORT_NET names a checkout of OpenTransport.NET;
// with it set, a missing dotnet, a bad checkout or a failed build fails.
@TestOn('vm')
@Tags(['live'])
library;

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:open_transport/session.dart';
import 'package:open_transport_websocket/open_transport_websocket.dart';
import 'package:test/test.dart';
import 'package:uuid/uuid_value.dart';

import 'support/host.dart';

const _codec = SessionCodecKind.messagePack;
final _itemId = UuidValue.fromString('0b9e3f2a-4c1d-4e8f-9a7b-1c2d3e4f5a6b');

/// "desk" as a MessagePack fixstr: what the host's handler answers.
final Uint8List _desk = Uint8List.fromList([0xA4, 0x64, 0x65, 0x73, 0x6B]);

Future<String> _member(bool forceRefresh) async => 'member';

/// "welcome" as a MessagePack fixstr: what the host answers to the anonymous operation.
final Uint8List _welcome = Uint8List.fromList([
  0xA7,
  0x77,
  0x65,
  0x6C,
  0x63,
  0x6F,
  0x6D,
  0x65,
]);

/// Connects to [url] and completes `HELLO` and `AUTHENTICATE`. A null [tokens] is an anonymous session.
Future<(DuplexSession, SessionClient)> _connect(
  Uri url, {
  AccessTokenProvider? tokens = _member,
  List<Uint8List> serverCertificateHashes = const [],
}) async {
  final duplex = await connectWebSocketSession(
    url: url,
    codec: _codec,
    serverCertificateHashes: serverCertificateHashes,
  );
  final client = SessionClient(
    transport: duplex,
    options: SessionClientOptions(
      catalogVersion: '2.1',
      enableAutoRefresh: false,
    ),
    tokens: tokens,
  );
  await client.handshake();
  expect(duplex.closeCode, isNull);
  expect(client.lifetime, isNotNull);
  return (duplex, client);
}

/// Opens `v1/items/get/{id}` and reads its `MESSAGE` and `END`.
Future<void> _unary(SessionClient client) async {
  final stream = await client.openCall(
    Open('v1/items/get/{id}', [OpenParameter('id', UuidSlotValue(_itemId))]),
  );
  final message = await SessionFrames.read(
    stream,
    SessionTransportKind.webSocket,
  );
  expect(message.frame?.type, FrameType.message);
  expect(message.frame!.payload, _desk);
  final end = await SessionFrames.read(stream, SessionTransportKind.webSocket);
  expect(end.frame?.type, FrameType.end);
  expect(await stream.read(), isNull);
}

Future<void> _close(DuplexSession duplex, SessionClient client) async {
  await client.dispose();
  await duplex.close(SessionCloseCode.done);
}

void main() {
  test('the handshake and unary calls over HTTP/2-only (RFC 8441) against the C# host, then close done', () async {
    final host = await LoopbackHost.start(
      maxSessions: 4,
      pingSeconds: 15,
      http2Only: true,
    );
    try {
      final (duplex, client) = await _connect(
        host.url,
        serverCertificateHashes: [host.certSha256!],
      );
      await _unary(client);
      await _unary(client);
      await _close(duplex, client);
      expect(await host.nextLine(), 'closed done');

      // A mismatched certificate hash is refused with no fallback.
      await expectLater(
        connectWebSocketSession(
          url: host.url,
          codec: _codec,
          serverCertificateHashes: [Uint8List(32)],
        ),
        throwsA(
          isA<WebSocketConnectException>().having(
            (e) => e.status,
            'status',
            isNull,
          ),
        ),
      );
    } finally {
      await host.stop();
    }
  }, skip: loopbackSkip());

  for (final mode in [
    'silent-tls',
    'silent-h2',
    'silent-http1',
    'silent-h1-fallback-tls',
  ]) {
    test(
      'connectTimeout aborts and closes socket on $mode without leaking',
      () async {
        final host = await LoopbackHost.start(
          maxSessions: 1,
          pingSeconds: 15,
          mode: mode,
        );
        try {
          final timeout = mode == 'silent-h1-fallback-tls'
              ? const Duration(milliseconds: 1500)
              : const Duration(milliseconds: 300);
          await expectLater(
            connectWebSocketSession(
              url: host.url,
              codec: _codec,
              connectTimeout: timeout,
              serverCertificateHashes: host.certSha256 == null
                  ? const []
                  : [host.certSha256!],
            ),
            throwsA(
              isA<WebSocketConnectException>().having(
                (e) => e.status,
                'status',
                isNull,
              ),
            ),
          );
          if (mode == 'silent-h1-fallback-tls') {
            expect(await host.nextLine(), 'fallback-accepted');
          }
          expect(await host.nextLine(), 'peer-closed');
        } finally {
          await host.stop();
        }
      },
      skip: loopbackSkip(),
    );
  }

  test('proxied wss:// stalled TLS handshake times out and closes owned RawSocket without leaking', () async {
    final host = await LoopbackHost.start(
      maxSessions: 1,
      pingSeconds: 15,
      mode: 'proxy-silent-tls',
    );
    try {
      await HttpOverrides.runZoned(
        () => expectLater(
          connectWebSocketSession(
            url: Uri.parse('wss://example.test/desk-ws'),
            codec: _codec,
            connectTimeout: const Duration(milliseconds: 500),
          ),
          throwsA(
            isA<WebSocketConnectException>().having(
              (e) => e.status,
              'status',
              isNull,
            ),
          ),
        ),
        findProxyFromEnvironment: (_, _) =>
            'PROXY ${host.url.host}:${host.url.port}',
      );
      expect(await host.nextLine(), 'tunnel-established');
      expect(await host.nextLine(), 'peer-closed');
    } finally {
      await host.stop();
    }
  }, skip: loopbackSkip());

  test('authenticated HTTP CONNECT proxy tunnels wss:// HTTP/2 with pinning, sends Proxy-Authorization only to proxy, and fails over cleanly', () async {
    final host = await LoopbackHost.start(
      maxSessions: 4,
      pingSeconds: 15,
      mode: 'proxy-h2-auth',
    );
    final directOrigin = await LoopbackHost.start(
      maxSessions: 2,
      pingSeconds: 15,
      http2Only: true,
    );
    try {
      // 1. Successful authenticated proxied wss:// RPC call.
      final (duplex, client) = await HttpOverrides.runZoned(
        () => _connect(host.url, serverCertificateHashes: [host.certSha256!]),
        findProxyFromEnvironment: (_, _) =>
            'PROXY proxyuser:p@ss:word@${host.proxyAuthority}',
      );
      expect(await host.nextLine(), 'proxy-auth-ok');
      expect(await host.nextLine(), 'origin-no-proxy-auth');
      await _unary(client);
      await _close(duplex, client);
      expect(await host.nextLine(), 'closed done');

      // 2. Multi-entry proxy failover: closed first hop falls over to DIRECT.
      final (failoverDuplex, failoverClient) = await HttpOverrides.runZoned(
        () => _connect(host.url, serverCertificateHashes: [host.certSha256!]),
        findProxyFromEnvironment: (_, _) =>
            'PROXY ${host.closedAuthority}; DIRECT',
      );
      expect(await host.nextLine(), 'origin-no-proxy-auth');
      await _unary(failoverClient);
      await _close(failoverDuplex, failoverClient);
      expect(await host.nextLine(), 'closed done');

      // 3. NO failover to DIRECT after TLS leaf pin mismatch: hop 0 tunnels to host (cert A),
      //    which fails pinning against directOrigin's cert B; DIRECT would have matched cert B.
      await HttpOverrides.runZoned(
        () => expectLater(
          connectWebSocketSession(
            url: directOrigin.url,
            codec: _codec,
            serverCertificateHashes: [directOrigin.certSha256!],
          ),
          throwsA(
            isA<WebSocketConnectException>().having(
              (e) => e.status,
              'status',
              isNull,
            ),
          ),
        ),
        findProxyFromEnvironment: (_, _) =>
            'PROXY proxyuser:p@ss:word@${host.proxyAuthority}; DIRECT',
      );
      expect(await host.nextLine(), 'proxy-auth-ok');
    } finally {
      await directOrigin.stop();
      await host.stop();
    }
  }, skip: loopbackSkip());

  test('proxy CONNECT edge cases: 403 refusal without forged status, oversized headers, early close, and stalled CONNECT timeout', () async {
    // 1. Non-200 proxy refusal (403) leaves status and refusal null.
    final refuse403 = await LoopbackHost.start(
      maxSessions: 1,
      pingSeconds: 15,
      mode: 'proxy-refuse-403',
    );
    try {
      await HttpOverrides.runZoned(
        () => expectLater(
          connectWebSocketSession(
            url: Uri.parse('wss://example.test/desk-ws'),
            codec: _codec,
          ),
          throwsA(
            isA<WebSocketConnectException>()
                .having((e) => e.status, 'status', isNull)
                .having((e) => e.refusal, 'refusal', isNull)
                .having((e) => e.message, 'message', contains('403')),
          ),
        ),
        findProxyFromEnvironment: (_, _) =>
            'PROXY ${refuse403.url.host}:${refuse403.url.port}',
      );
    } finally {
      await refuse403.stop();
    }

    // 2. Oversized proxy CONNECT response headers (> 16 KiB) fail closed and close socket.
    final oversized = await LoopbackHost.start(
      maxSessions: 1,
      pingSeconds: 15,
      mode: 'proxy-oversized-headers',
    );
    try {
      await HttpOverrides.runZoned(
        () => expectLater(
          connectWebSocketSession(
            url: Uri.parse('wss://example.test/desk-ws'),
            codec: _codec,
          ),
          throwsA(
            isA<WebSocketConnectException>()
                .having((e) => e.status, 'status', isNull)
                .having(
                  (e) => e.message,
                  'message',
                  contains('header size limit'),
                ),
          ),
        ),
        findProxyFromEnvironment: (_, _) =>
            'PROXY ${oversized.url.host}:${oversized.url.port}',
      );
      expect(await oversized.nextLine(), 'peer-closed');
    } finally {
      await oversized.stop();
    }

    // 3. Early close before \r\n\r\n fails with WebSocketConnectException.
    final earlyClose = await LoopbackHost.start(
      maxSessions: 1,
      pingSeconds: 15,
      mode: 'proxy-early-close',
    );
    try {
      await HttpOverrides.runZoned(
        () => expectLater(
          connectWebSocketSession(
            url: Uri.parse('wss://example.test/desk-ws'),
            codec: _codec,
          ),
          throwsA(
            isA<WebSocketConnectException>()
                .having((e) => e.status, 'status', isNull)
                .having(
                  (e) => e.message,
                  'message',
                  contains('closed the connection'),
                ),
          ),
        ),
        findProxyFromEnvironment: (_, _) =>
            'PROXY ${earlyClose.url.host}:${earlyClose.url.port}',
      );
    } finally {
      await earlyClose.stop();
    }

    // 4. Stalled CONNECT (proxy accepts TCP, never sends 200) times out and closes RawSocket.
    final stalled = await LoopbackHost.start(
      maxSessions: 1,
      pingSeconds: 15,
      mode: 'proxy-silent-connect',
    );
    try {
      await HttpOverrides.runZoned(
        () => expectLater(
          connectWebSocketSession(
            url: Uri.parse('wss://example.test/desk-ws'),
            codec: _codec,
            connectTimeout: const Duration(milliseconds: 400),
          ),
          throwsA(
            isA<WebSocketConnectException>().having(
              (e) => e.status,
              'status',
              isNull,
            ),
          ),
        ),
        findProxyFromEnvironment: (_, _) =>
            'PROXY ${stalled.url.host}:${stalled.url.port}',
      );
      expect(await stalled.nextLine(), 'peer-closed');
    } finally {
      await stalled.stop();
    }
  }, skip: loopbackSkip());

  test('HTTP/1.1 fallback TCP RST before 101 surfaces WebSocketConnectException with zero uncaught zone errors', () async {
    final host = await LoopbackHost.start(
      maxSessions: 1,
      pingSeconds: 15,
      mode: 'h1-reset-before-101',
    );
    try {
      final uncaught = <Object>[];
      final done = Completer<void>();
      runZonedGuarded(() async {
        try {
          await expectLater(
            connectWebSocketSession(
              url: host.url,
              codec: _codec,
              serverCertificateHashes: [host.certSha256!],
            ),
            throwsA(
              isA<WebSocketConnectException>()
                  .having((e) => e.status, 'status', isNull)
                  .having(
                    (e) => e.message,
                    'message',
                    anyOf(
                      contains('HTTP exchange failed'),
                      contains('HTTP/1.1 upgrade ended before a response'),
                    ),
                  ),
            ),
          );
          expect(await host.nextLine(), 'reset-sent');
          await Future<void>.delayed(const Duration(milliseconds: 100));
          done.complete();
        } on Object catch (e, st) {
          done.completeError(e, st);
        }
      }, (e, _) => uncaught.add(e));
      await done.future;
      expect(uncaught, isEmpty);
    } finally {
      await host.stop();
    }
  }, skip: loopbackSkip());

  test('HTTP/1.1 fallback TCP RST after 101 closes session cleanly with zero uncaught zone errors', () async {
    final host = await LoopbackHost.start(
      maxSessions: 1,
      pingSeconds: 15,
      mode: 'h1-reset-after-101',
    );
    try {
      final uncaught = <Object>[];
      final done = Completer<void>();
      runZonedGuarded(() async {
        try {
          final duplex = await connectWebSocketSession(
            url: host.url,
            codec: _codec,
            serverCertificateHashes: [host.certSha256!],
          );
          host.sendLine('reset-now');
          expect(await host.nextLine(), 'reset-sent');
          await duplex.whenClosed.timeout(const Duration(seconds: 5));
          await Future<void>.delayed(const Duration(milliseconds: 100));
          done.complete();
        } on Object catch (e, st) {
          done.completeError(e, st);
        }
      }, (e, _) => uncaught.add(e));
      await done.future;
      expect(uncaught, isEmpty);
    } finally {
      await host.stop();
    }
  }, skip: loopbackSkip());

  test('bounded 250 ms force-close tears down underlying HTTP/2 socket when peer stops reading TCP and write buffers fill', () async {
    final host = await LoopbackHost.start(
      maxSessions: 1,
      pingSeconds: 15,
      mode: 'silent-after-connect',
    );
    try {
      final duplex = await connectWebSocketSession(
        url: host.url,
        codec: _codec,
        serverCertificateHashes: [host.certSha256!],
      );
      final stream = await duplex.openStream();
      final chunk = Uint8List(64 * 1024);
      var blocked = false;
      for (var i = 0; i < 128; i++) {
        final write = stream.write(chunk);
        try {
          await write.timeout(const Duration(milliseconds: 100));
        } on TimeoutException {
          write.ignore();
          blocked = true;
          break;
        }
      }
      expect(blocked, isTrue, reason: 'TCP send buffer must saturate');

      final closeWatch = Stopwatch()..start();
      await duplex.close(SessionCloseCode.done);
      expect(
        closeWatch.elapsed,
        lessThan(const Duration(seconds: 5)),
        reason: 'close must complete within the bounded close window',
      );
      // Wait past the 250 ms force-close timer, then have the host probe TCP teardown without
      // draining its receive buffer.
      await Future<void>.delayed(const Duration(milliseconds: 400));
      host.sendLine('check-closed');
      expect(await host.nextLine(), 'peer-closed');
    } finally {
      await host.stop();
    }
  }, skip: loopbackSkip());

  test(
    'the handshake and one unary call against the C# host, then close done',
    () async {
      final host = await LoopbackHost.start(maxSessions: 4, pingSeconds: 15);
      try {
        final (duplex, client) = await _connect(host.url);
        await _unary(client);
        await _unary(client);
        await _close(duplex, client);
        expect(await host.nextLine(), 'closed done');

        // serverCertificateHashes is refused on plain ws://.
        await expectLater(
          connectWebSocketSession(
            url: host.url,
            codec: _codec,
            serverCertificateHashes: [Uint8List(32)],
          ),
          throwsArgumentError,
        );
      } finally {
        await host.stop();
      }
    },
    skip: loopbackSkip(),
  );

  test(
    'a path that is not /<mount>-ws is refused 404 (OT-SES-001, OT-SES-005)',
    () async {
      final host = await LoopbackHost.start(maxSessions: 4, pingSeconds: 15);
      try {
        await expectLater(
          connectWebSocketSession(
            url: host.url.replace(path: '/nowhere-ws'),
            codec: _codec,
          ),
          throwsA(
            isA<WebSocketConnectException>()
                .having((e) => e.status, 'status', 404)
                .having((e) => e.refusal, 'refusal', WebSocketRefusal.path),
          ),
        );
      } finally {
        await host.stop();
      }
    },
    skip: loopbackSkip(),
  );

  test('an upgrade over the session cap is refused 503 (OT-SES-005)', () async {
    final host = await LoopbackHost.start(maxSessions: 1, pingSeconds: 15);
    try {
      final (duplex, client) = await _connect(host.url);
      await expectLater(
        connectWebSocketSession(url: host.url, codec: _codec),
        throwsA(
          isA<WebSocketConnectException>()
              .having((e) => e.status, 'status', 503)
              .having(
                (e) => e.refusal,
                'refusal',
                WebSocketRefusal.unavailable,
              ),
        ),
      );
      await _unary(client);
      await _close(duplex, client);
      expect(await host.nextLine(), 'closed done');
    } finally {
      await host.stop();
    }
  }, skip: loopbackSkip());

  test('two clients talk to two hosts at once (section G, AC4)', () async {
    final hosts = await Future.wait([
      LoopbackHost.start(maxSessions: 1, pingSeconds: 15),
      LoopbackHost.start(maxSessions: 1, pingSeconds: 15),
    ]);
    try {
      expect(hosts[0].url, isNot(hosts[1].url));
      final sessions = await Future.wait([
        _connect(hosts[0].url),
        _connect(hosts[1].url),
      ]);
      await Future.wait([
        for (final (_, client) in sessions)
          for (var i = 0; i < 3; i++) _unary(client),
      ]);
      for (final (duplex, client) in sessions) {
        await _close(duplex, client);
      }
      expect(await hosts[0].nextLine(), 'closed done');
      expect(await hosts[1].nextLine(), 'closed done');
    } finally {
      await Future.wait([for (final host in hosts) host.stop()]);
    }
  }, skip: loopbackSkip());

  test(
    'the server pings keep an idle session past 30 s of silence (OT-SES-940)',
    () async {
      final host = await LoopbackHost.start(maxSessions: 1, pingSeconds: 1);
      try {
        final (duplex, client) = await _connect(host.url);
        // Longer than the 30 s silence close of both sides: only the host's pings, answered with
        // pongs, cross the connection meanwhile.
        await Future<void>.delayed(const Duration(seconds: 35));
        expect(duplex.closeCode, isNull);
        await _unary(client);
        await _close(duplex, client);
        expect(await host.nextLine(), 'closed done');
      } finally {
        await host.stop();
      }
    },
    skip: loopbackSkip(),
    timeout: const Timeout(Duration(minutes: 2)),
  );

  test('an anonymous session: a null token, a 401 on one stream, the anonymous operation after it (OT-SES-226)', () async {
    final host = await LoopbackHost.start(
      maxSessions: 1,
      pingSeconds: 15,
      allowAnonymous: true,
    );
    try {
      final (duplex, client) = await _connect(host.url, tokens: null);
      // The host reports the remaining time of the one-hour cap, a few microseconds under it.
      expect(
        client.lifetime,
        allOf(
          greaterThanOrEqualTo(const Duration(minutes: 59, seconds: 59)),
          lessThanOrEqualTo(const Duration(hours: 1)),
        ),
      );

      final refused = await client.openCall(
        Open('v1/items/get/{id}', [
          OpenParameter('id', UuidSlotValue(_itemId)),
        ]),
      );
      final problem = await SessionFrames.read(
        refused,
        SessionTransportKind.webSocket,
      );
      expect(problem.frame?.type, FrameType.problem);
      final body = ProtocolCodec.readProblem(
        _codec,
        problem.frame!.payload,
      ).value!;
      expect(body.status, 401);
      expect(body.title, 'unauthenticated');
      expect(duplex.closeCode, isNull);

      final allowed = await client.openCall(
        const Open('v1/public/welcome', []),
      );
      final message = await SessionFrames.read(
        allowed,
        SessionTransportKind.webSocket,
      );
      expect(message.frame?.type, FrameType.message);
      expect(message.frame!.payload, _welcome);
      expect(
        (await SessionFrames.read(
          allowed,
          SessionTransportKind.webSocket,
        )).frame?.type,
        FrameType.end,
      );

      await expectLater(client.refreshAuthentication(), throwsStateError);
      await _close(duplex, client);
      expect(await host.nextLine(), 'closed done');
    } finally {
      await host.stop();
    }
  }, skip: loopbackSkip());

  test('a refused refresh is a PROBLEM that keeps the session and its lifetime (OT-SES-255)', () async {
    final host = await LoopbackHost.start(maxSessions: 1, pingSeconds: 15);
    try {
      final tokens = ['member', 'refused'].iterator;
      final (duplex, client) = await _connect(
        host.url,
        tokens: (_) async => tokens.moveNext() ? tokens.current : 'refused',
      );
      final lifetime = client.lifetime;
      final refreshed = <Duration>[];
      final failed = <Problem?>[];
      client
        ..onAuthenticationRefreshed(refreshed.add)
        ..onAuthenticationRefreshFailed(failed.add);
      await expectLater(
        client.refreshAuthentication(),
        throwsA(
          isA<AuthenticationRefreshFailed>().having(
            (e) => e.problem?.status,
            'status',
            401,
          ),
        ),
      );
      expect(failed.single?.title, 'unauthenticated');
      expect(refreshed, isEmpty);
      expect(client.lifetime, lifetime);
      expect(duplex.closeCode, isNull);
      await _unary(client);
      await _close(duplex, client);
      expect(await host.nextLine(), 'closed done');
    } finally {
      await host.stop();
    }
  }, skip: loopbackSkip());

  test('a validator that never returns closes internal-error at the refresh deadline and changes nothing (OT-SES-261)', () async {
    const deadlineSeconds = 1;
    final host = await LoopbackHost.start(
      maxSessions: 1,
      pingSeconds: 15,
      refreshValidationSeconds: deadlineSeconds,
    );
    try {
      final tokens = ['member', 'stall'].iterator;
      final (duplex, client) = await _connect(
        host.url,
        tokens: (_) async => tokens.moveNext() ? tokens.current : 'stall',
      );
      final lifetime = client.lifetime;
      final refreshed = <Duration>[];
      final failed = <Problem?>[];
      client
        ..onAuthenticationRefreshed(refreshed.add)
        ..onAuthenticationRefreshFailed(failed.add);
      final elapsed = Stopwatch()..start();
      await expectLater(
        client.refreshAuthentication(),
        throwsA(isA<SessionCancelled>()),
      );
      expect(
        elapsed.elapsed,
        greaterThanOrEqualTo(const Duration(seconds: deadlineSeconds)),
        reason: 'the server waits for the deadline before it closes',
      );
      expect(
        elapsed.elapsed,
        lessThan(const Duration(seconds: 10)),
        reason: 'the 1 s deadline was applied, not the 10 s default',
      );
      expect(duplex.closeCode, SessionCloseCode.internalError);
      expect(duplex.closeCode?.reason, 'internal-error');
      expect(client.lifetime, lifetime);
      expect(refreshed, isEmpty);
      expect(
        failed,
        isEmpty,
        reason: 'no control PROBLEM follows (OT-SES-261)',
      );
      expect(await host.nextLine(), 'closed internal-error');
      await client.dispose();
    } finally {
      await host.stop();
    }
  }, skip: loopbackSkip());
}
