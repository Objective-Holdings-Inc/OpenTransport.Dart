@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';

import '../../tool/spec_locator.dart';

void main() {
  const sessionInSlice = {
    'ready',
    'connect-json-codec',
    'connect-without-protocol',
    'connect-unknown-protocol',
    'connect-answer-not-offered',
    'connect-query-refused',
    'authorization-header-refused',
    'connect-path-case',
    'connect-origin-refused',
    'hello-version-mismatch',
    'hello-minor-differs',
    'hello-malformed-version',
    'first-stream-not-hello',
    'second-hello-stream',
    'authenticate-refused',
    'handshake-timeout',
    'stream-before-ready',
    'second-authenticate',
    'auth-expired',
    'revoked',
    'drain',
    'control-stream-ended',
    'control-stream-unknown-frame',
    'datagram-refused',
  };

  const sessionLaterSlice = {
    'client-close',
    'unidirectional-stream-refused',
    'server-opened-stream-refused',
    'anonymous-session',
    'server-keep-alive',
  };

  const refreshInSlice = {
    'refresh-keeps-session-hot',
    'expiry-without-refresh',
    'refresh-within-grace',
    'refresh-other-subject-closes',
    'refresh-other-issuer-closes',
    'refresh-stale-token',
    'refresh-replayed-token',
    'refresh-expired-token',
    'refresh-policy-refused',
    'refresh-during-unary',
    'refresh-promotes-roles',
    'refresh-too-soon',
    'refresh-flood',
    'refresh-before-ready',
    'token-without-expiry-gets-the-cap',
    'client-schedules-refresh',
    'client-refresh-failed',
    'refresh-old-iat',
    'client-refresh-backoff',
    'client-new-token-after-stale',
    'refresh-expired-in-tolerance',
    'refresh-zero-lifetime',
    'authenticate-expired-in-tolerance',
    'authenticate-zero-lifetime',
    'refresh-demotes-ends-stream',
  };

  const refreshLaterSlice = {
    'refresh-websocket-fallback',
    'refresh-during-record-stream',
    'refresh-demote-unary-finishes',
  };

  test('OT-SES session.json in-slice ids are known', () {
    _assertFile('session.json', sessionInSlice, sessionLaterSlice);
  });

  test('OT-SES refresh.json in-slice ids are known', () {
    _assertFile('refresh.json', refreshInSlice, refreshLaterSlice);
  });
}

void _assertFile(String file, Set<String> inSlice, Set<String> laterSlice) {
  final root = locateSpec(Directory.current);
  final document = jsonDecode(
    File('${root.path}/conformance/scenarios/$file').readAsStringSync(),
  ) as Map<String, Object?>;
  final ids = <String>{
    for (final scenario in document['scenarios']! as List<Object?>)
      (scenario! as Map<String, Object?>)['id']! as String,
  };
  for (final id in ids) {
    expect(
      inSlice.contains(id) || laterSlice.contains(id),
      isTrue,
      reason: '$file::$id is not classified for this slice',
    );
  }
  for (final id in inSlice) {
    expect(
      ids.contains(id),
      isTrue,
      reason: '$file is missing in-slice id $id',
    );
  }
  for (final id in laterSlice) {
    expect(
      ids.contains(id),
      isTrue,
      reason: '$file is missing later-slice id $id',
    );
  }
}
