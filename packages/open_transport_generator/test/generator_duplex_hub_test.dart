// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
// What the generator writes for `duplex-hub.catalog.json` of the specification (catalog.md, the first hub of a consumer:
// a duplex hub with one typed stream union, no push): the files, the typed duplex handle, the union and the enums.
@TestOn('vm')
library;

import 'package:open_transport_generator/open_transport_generator.dart';
import 'package:test/test.dart';

import 'support/spec_files.dart';

void main() {
  late Map<String, String> files;

  setUpAll(() async {
    files = generateCatalog(
      readCatalog(await readSpecFile('duplex-hub.catalog.json')),
      library: 'duplex_hub',
    );
  });

  test('one file per type, the hub client, the problem class and the barrel; no service client', () {
    expect(files.keys.toList()..sort(), [
      'account_state.dart',
      'account_stream_message.dart',
      'account_summary.dart',
      'connector_kind.dart',
      'connectors_hub_client.dart',
      'duplex_hub.dart',
      'duplex_hub_problem.dart',
      'serialization_refused.dart',
    ]);
  });

  test('Stream is a typed duplex call: the union goes out and comes back', () {
    final client = files['connectors_hub_client.dart']!;
    expect(client, contains('final class ConnectorsHubClient'));
    expect(
      client,
      contains('Future<StreamCall> stream() async'),
      reason: 'the operation named like the local `stream` is a method',
    );
    expect(client, contains("const Open('v1/connectors/stream', [])"));
    expect(client, contains('Future<void> send(AccountStreamMessage request)'));
    expect(client, contains('Stream<AccountStreamMessage> get replies'));
    expect(client, contains('Future<void> close()'));
    expect(client, contains('throw DuplexHubProblem.from('));
  });

  test('the hub has no push, so it has no client channel', () {
    final client = files['connectors_hub_client.dart']!;
    expect(client, isNot(contains('openClientChannel')));
    expect(client, isNot(contains('ConnectorsHubChannel')));
    expect(client, isNot(contains('ConnectorsHubPush')));
  });

  test('the union is a sealed class of six cases, the enums are Dart enums, int64 and uuid are exact', () {
    final union = files['account_stream_message.dart']!;
    expect(union, contains('sealed class AccountStreamMessage'));
    for (final name in [
      'AccountAuthorize',
      'AccountConnect',
      'AccountOpen',
      'AccountRefused',
      'AccountRemove',
      'AccountSnapshot',
    ]) {
      expect(
        union,
        contains('final class $name extends AccountStreamMessage'),
        reason: name,
      );
    }
    expect(union, contains('abstract final class AccountStreamMessageCodec'));
    expect(union, contains('final UuidValue? accountId;'));
    expect(
      files['account_state.dart'],
      contains('enum AccountState'),
      reason: 'int32 underlying',
    );
    expect(files['connector_kind.dart'], contains('enum ConnectorKind'));
    final summary = files['account_summary.dart']!;
    expect(summary, contains('final int ageMicroseconds;'));
    expect(summary, contains('final UuidValue id;'));
  });

  test('the client file of a duplex-only hub carries the stream helpers and none of the unary shape', () {
    final client = files['connectors_hub_client.dart']!;
    expect(client, isNot(contains('_requireFrame')));
    expect(client, isNot(contains('_readMessage')));
    expect(client, contains('_readStream'));
    expect(client, contains('_throwProblem'));
  });
}
