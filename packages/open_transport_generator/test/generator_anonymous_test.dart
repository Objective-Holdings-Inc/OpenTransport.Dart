// The anonymous-operation marker (`security.roles: null`, OT-CAT-120 and 121) in the generated session clients: the
// signature of a client does not change, and the doc comment of a marked operation says that a session opened with no
// token may call it.
@TestOn('vm')
library;

import 'package:open_transport_generator/open_transport_generator.dart';
import 'package:test/test.dart';

import 'support/spec_files.dart';

/// The doc line the generator writes on the method of an anonymous operation.
const String marker =
    '  /// Anonymous: a session opened with no token may call this operation (OT-CAT-120).\n';

void main() {
  late Map<String, String> files;
  String file(String name) => files[name]!;

  setUpAll(() async {
    files = generateCatalog(
      readCatalog(await readSpecFile('anonymous.catalog.json')),
      library: 'anonymous',
    );
  });

  test('the method of each anonymous session operation has the marker line right above its signature', () {
    // Chat (duplex), Upload (client-stream) and Watch (server-stream) of the hub lobby, Register (unary) of the
    // service public, Hello (unary) of the hub welcome, Health (unary) of the service members.
    expect(
      file('lobby_hub_client.dart'),
      contains('$marker  Future<ChatCall> chat() async'),
    );
    expect(
      file('lobby_hub_client.dart'),
      contains('$marker  Future<Ack> upload(Stream<Tick> request) async'),
    );
    expect(
      file('lobby_hub_client.dart'),
      contains('$marker  Stream<Tick> watch(Ack request) async*'),
    );
    expect(
      file('public_client.dart'),
      contains('$marker  Future<Ack> register(SignUp request) async'),
    );
    expect(
      file('welcome_hub_client.dart'),
      contains('$marker  Future<Ack> hello() async'),
    );
    expect(
      file('members_client.dart'),
      contains('$marker  Future<Ack> health() async'),
    );
  });

  test('a marker line is written once per anonymous session operation and nowhere else', () {
    // lobby: Chat, Upload, Watch (Notify is a push and is never anonymous); public: Register (Ping is REST-only, so it
    // has no method); welcome: Hello (Whoami is not marked); members: Health; account: none.
    expect(marker.allMatches(file('lobby_hub_client.dart')), hasLength(3));
    expect(marker.allMatches(file('public_client.dart')), hasLength(1));
    expect(marker.allMatches(file('welcome_hub_client.dart')), hasLength(1));
    expect(marker.allMatches(file('members_client.dart')), hasLength(1));
    expect(file('account_hub_client.dart'), isNot(contains(marker)));
    expect(file('public_client.dart'), isNot(contains('Future<String> ping(')));
  });

  test(
    'an operation the catalog does not mark has no marker line above it',
    () {
      expect(
        file('public_client.dart'),
        contains('\n  Future<String> status() async'),
      );
      expect(
        file('public_client.dart'),
        isNot(contains('$marker  Future<String> status()')),
      );
      expect(
        file('welcome_hub_client.dart'),
        isNot(contains('$marker  Future<Ack> whoami()')),
      );
    },
  );
}
