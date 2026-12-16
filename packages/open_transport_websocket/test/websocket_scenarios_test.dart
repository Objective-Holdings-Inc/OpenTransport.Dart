// The scenarios of `conformance/scenarios/websocket.json` and the Dart column: every one is walked by a test of this package, or is
// classified out of scope with the reason. Owner decision Q5 (2026-12-17, confirmed 2026-12-18, issue 128): "Option 2: client only".
// The Dart WebSocket binding is client-only for `beta.1`; the server half and the 22 scenarios whose subject is a server are deferred
// to `next-version` and judged by no Dart code, with issue 128 open as the record. A scenario that the spec adds, or whose subject
// changes, fails here until it is classified.
@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';

import '../../open_transport/tool/spec_locator.dart';

/// The scenarios this package walks, with the test that does it (a client, or both sides of a connection).
const Map<String, String> _walked = {
  'ws-stream-ids': 'websocket_duplex_test.dart: ws-stream-ids (OT-SES-900, OT-SES-901, OT-SES-910)',
  'ws-reset-stragglers': 'websocket_duplex_test.dart: after a local RESET the id is discarded until the answer, then it is over',
  'ws-reset-for-an-id-never-opened-closes-the-client': 'websocket_duplex_test.dart: a RESET for an id that was never opened closes the session protocol-violation',
  'ws-client-reset-awaiting-answer-cap-closes-overloaded': 'websocket_reset_cap_test.dart: OT-SES-923: ids that wait for the answer to a RESET',
  'ws-client-reset-after-the-terminal-frame-of-an-open-record-holds-no-id': 'websocket_reset_cap_test.dart: OT-SES-923: a reset after the peer\'s terminal frame waits for nothing',
  'ws-close-answered-while-a-frame-write-is-held': 'io_port_test.dart: ws-close-answered-while-a-frame-write-is-held (OT-SES-942, OT-SES-241)',
};

/// Owner decision Q5 (2026-12-17, confirmed 2026-12-18) on issue 128, quoted.
const String _reason =
    'Option 2: client only (owner decision Q5, 2026-12-17, confirmed 2026-12-18, issue 128): '
    'the Dart WebSocket binding is client-only for beta.1; the server half and server-subject '
    'scenarios are deferred to next-version';

void main() {
  test('every scenario of websocket.json is walked by this package or is a server subject that the owner put out of scope (issue 128)', () {
    final document = jsonDecode(
      File(
        '${locateSpec(Directory.current).path}/conformance/scenarios/websocket.json',
      ).readAsStringSync(),
    ) as Map<String, Object?>;
    final scenarios = [
      for (final raw in document['scenarios']! as List<Object?>)
        raw! as Map<String, Object?>,
    ];
    final outOfScope = <String, String>{};
    final unclassified = <String>[];
    for (final scenario in scenarios) {
      final id = scenario['id']! as String;
      if (_walked.containsKey(id)) {
        expect(
          scenario['subject'],
          isNot('server'),
          reason: '$id is walked, so its subject is not a server',
        );
      } else if (scenario['subject'] == 'server') {
        outOfScope[id] = _reason;
      } else {
        unclassified.add(id);
      }
    }
    expect(unclassified, isEmpty, reason: 'not walked and no server subject');
    expect(
      [
        for (final id in _walked.keys)
          if (!scenarios.any((s) => s['id'] == id)) id,
      ],
      isEmpty,
      reason: 'a walked id that websocket.json does not hold',
    );
    // The 22 server subjects of the spec at the pin: the number of the deferral of issue 128.
    expect(outOfScope, hasLength(22));
  });
}
