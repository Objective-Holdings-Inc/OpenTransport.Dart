// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
// A session slot for every path kind of OT-CAT-062, names the emitter introduces, and a hub with no push must not
// grow a client channel.
@TestOn('vm')
library;

import 'package:open_transport_generator/open_transport_generator.dart';
import 'package:test/test.dart';

import 'support/catalog_text.dart';
import 'support/spec_files.dart';

void main() {
  test('every path kind of OT-CAT-062 has a session slot', () {
    const slots = {
      'int8': ('int', 'Int8SlotValue(p)'),
      'int16': ('int', 'Int16SlotValue(p)'),
      'int32': ('int', 'Int32SlotValue(p)'),
      'int64': ('int', 'Int64SlotValue(p)'),
      'int128': ('Int128', 'Int128SlotValue(p)'),
      'uint8': ('int', 'Uint8SlotValue(p)'),
      'uint16': ('int', 'Uint16SlotValue(p)'),
      'uint32': ('int', 'Uint32SlotValue(p)'),
      'uint64': ('Uint64', 'Uint64SlotValue(p)'),
      'uint128': ('Uint128', 'Uint128SlotValue(p)'),
      'boolean': ('bool', 'BooleanSlotValue(p)'),
      'string': ('String', 'StringSlotValue(p)'),
      'uuid': ('UuidValue', 'UuidSlotValue(p)'),
      'date': ('LocalDate', 'DateSlotValue(p)'),
      'time': ('LocalTime', 'TimeSlotValue(p)'),
      'datetime': ('OffsetDateTime', 'DateTimeSlotValue(p)'),
    };
    for (final MapEntry(key: kind, value: (type, slot)) in slots.entries) {
      final client = generateCatalog(
        readCatalog(
          catalogOf(object('Ack', ''), services: sessionGetService('p', kind)),
        ),
        library: 'api',
      )['demo_client.dart']!;
      expect(client, contains('Future<Ack> get($type p)'), reason: kind);
      expect(client, contains("OpenParameter('p', $slot)"), reason: kind);
    }
  });

  test('an enum of every underlying kind is its integer in the slot of that kind', () {
    const slots = {
      'int8': 'Int8SlotValue(switch (p) { Level.a => 1, Level.b => 2 })',
      'int16': 'Int16SlotValue(switch (p) { Level.a => 1, Level.b => 2 })',
      'int32': 'Int32SlotValue(switch (p) { Level.a => 1, Level.b => 2 })',
      'int64': 'Int64SlotValue(switch (p) { Level.a => 1, Level.b => 2 })',
      'uint8': 'Uint8SlotValue(switch (p) { Level.a => 1, Level.b => 2 })',
      'uint16': 'Uint16SlotValue(switch (p) { Level.a => 1, Level.b => 2 })',
      'uint32': 'Uint32SlotValue(switch (p) { Level.a => 1, Level.b => 2 })',
      'uint64': 'Uint64SlotValue(Uint64.fromBits(switch (p) { Level.a => 1, Level.b => 2 }))',
    };
    for (final MapEntry(key: underlying, value: slot) in slots.entries) {
      final client = generateCatalog(
        readCatalog(
          catalogOf(
            '${object('Ack', '')},'
            '{"name":"Level","entry":"enum","underlying":"$underlying","members":[{"name":"A","value":1},{"name":"B","value":2}]}',
            services: sessionGetService('p', 'Level'),
          ),
        ),
        library: 'api',
      )['demo_client.dart']!;
      expect(client, contains('Future<Ack> get(Level p)'), reason: underlying);
      expect(
        _squash(client),
        contains(_squash("OpenParameter('p', $slot)")),
        reason: underlying,
      );
    }
  });

  test('a uint64 enum value above the int64 range is written as its bits', () {
    final client = generateCatalog(
      readCatalog(
        catalogOf(
          '${object('Ack', '')},'
          '{"name":"Level","entry":"enum","underlying":"uint64","members":[{"name":"A","value":1},{"name":"B","value":18446744073709551615}]}',
          services: sessionGetService('p', 'Level'),
        ),
      ),
      library: 'api',
    )['demo_client.dart']!;
    expect(
      _squash(client),
      contains(
        _squash(
          'Uint64SlotValue(Uint64.fromBits(switch (p) { Level.a => 1, Level.b => 0xffffffff << 32 | 0xffffffff }))',
        ),
      ),
    );
  });

  test('a flags type is the integer of its bits in the slot of its underlying kind', () {
    const slots = {
      'int8': 'Int8SlotValue(p.bits)',
      'uint16': 'Uint16SlotValue(p.bits)',
      'uint64': 'Uint64SlotValue(Uint64.fromBits(p.bits))',
    };
    for (final MapEntry(key: underlying, value: slot) in slots.entries) {
      final client = generateCatalog(
        readCatalog(
          catalogOf(
            '${object('Ack', '')},'
            '{"name":"Mask","entry":"enum","underlying":"$underlying","flags":true,"members":[{"name":"A","value":1},{"name":"B","value":2}]}',
            services: sessionGetService('p', 'Mask'),
          ),
        ),
        library: 'api',
      )['demo_client.dart']!;
      expect(
        _squash(client),
        contains(_squash("OpenParameter('p', $slot)")),
        reason: underlying,
      );
    }
  });

  test('a kind outside OT-CAT-062 never reaches the emitter: the catalog check refuses it', () {
    for (final kind in [
      'binary16',
      'binary32',
      'binary64',
      'binary128',
      'decimal32',
      'decimal64',
      'decimal128',
      'bytes',
      'duration',
      'json',
      'list<int32>',
      'Ack',
    ]) {
      expect(
        refused(
          catalogOf(object('Ack', ''), services: sessionGetService('p', kind)),
        ),
        ['invalid-parameter-type /services/0/operations/0/parameters/0/type'],
        reason: kind,
      );
    }
  });

  test(
    'a refused path parameter beside a slottable operation writes no client',
    () {
      expect(refused(catalogOf(object('Ack', ''), services: _mixedService)), [
        'invalid-parameter-type /services/0/operations/1/parameters/0/type',
      ]);
    },
  );

  test('an emitter local as a path parameter name, and Session as an operation name, are refused before write', () {
    for (final name in ['session', 'stream', 'request', 'frame', 'channel']) {
      expect(
        _refusedAtGenerate(
          catalogOf(
            object('Ack', ''),
            services: sessionGetService(name, 'uuid'),
          ),
        ),
        ['generated-name-collision /services/0/operations/0/parameters/0/name'],
        reason: name,
      );
    }
    expect(
      _refusedAtGenerate(
        catalogOf(
          object('Ack', ''),
          services:
              '[{"id":"demo","pattern":"v1","mount":"demo","hubs":[],"operations":[{'
              '"name":"Session","pattern":"once","shape":"unary","method":"GET",'
              '"transports":["rest","websocket","webtransport"],"parameters":[],'
              '"response":"Ack","problems":[]}]}]',
        ),
      ),
      ['generated-name-collision /services/0/operations/0/name'],
    );
    expect(
      _refusedAtGenerate(
        catalogOf(
          object('Ack', ''),
          services: sessionHubService('''
            [{"name":"OpenClientChannel","pattern":"once","shape":"unary","method":"GET",
              "transports":["rest","websocket","webtransport"],"parameters":[],
              "response":"Ack","problems":[]},
             {"name":"Ping","pattern":"ping","shape":"push","method":"GET",
              "transports":["websocket","webtransport"],"parameters":[],
              "request":"Ack","response":"Ack","problems":[]}]'''),
        ),
      ),
      ['generated-name-collision /services/0/hubs/0/operations/0/name'],
    );
  });

  test('an operation named like a local of the emitted method is a method name, not a collision', () {
    // A local of a method shadows nothing it uses: `Future<StreamCall> stream()` opens `final stream`.
    for (final name in ['Stream', 'Request', 'Frame', 'Channel']) {
      final files = generateCatalog(
        readCatalog(
          catalogOf(
            object('Ack', ''),
            services: sessionHubService('''
              [{"name":"$name","pattern":"call","shape":"duplex","method":"GET",
                "transports":["websocket","webtransport"],"parameters":[],
                "request":"Ack","response":"Ack","problems":[]}]'''),
          ),
        ),
        library: 'api',
      );
      expect(
        files['notes_hub_client.dart'],
        contains('Future<${name}Call> ${name.toLowerCase()}() async'),
        reason: name,
      );
    }
  });

  for (final withPush in [false, true]) {
    test(
      'a duplex operation named Open on a hub without a record has its call handle${withPush ? ' (with a push)' : ''}',
      () {
        final push = withPush
            ? ''',{"name":"Notify","pattern":"notify","shape":"push","method":"GET",
                "transports":["websocket","webtransport"],"parameters":[],
                "request":"Ack","response":"Ack","problems":[]}'''
            : '';
        final client = generateCatalog(
          readCatalog(
            catalogOf(
              object('Ack', ''),
              services: sessionHubService('''
              [{"name":"Open","pattern":"open","shape":"duplex","method":"GET",
                "transports":["websocket","webtransport"],"parameters":[],
                "request":"Ack","response":"Ack","problems":[]}$push]'''),
            ),
          ),
          library: 'api',
        )['notes_hub_client.dart']!;
        expect(client, contains('Future<OpenCall> open() async'));
        expect(client, contains('final class OpenCall {'));
      },
    );
  }

  test(
    'an operation summary is escaped for dartdoc: no reference, no directive',
    () {
      final client = generateCatalog(
        readCatalog(
          catalogOf(
            object('Ack', ''),
            services: sessionHubService('''
              [{"name":"Call","pattern":"call","shape":"duplex","method":"GET",
                "transports":["websocket","webtransport"],"parameters":[],
                "summary":"Sends [Ack] to <b>it</b>; {@template x}",
                "request":"Ack","response":"Ack","problems":[]}]'''),
          ),
        ),
        library: 'api',
      )['notes_hub_client.dart']!;
      expect(
        client,
        contains(r'/// Sends \[Ack\] to \<b\>it\</b\>; {&#64;template x}'),
      );
    },
  );

  test('two catalogs that differ only in operation order emit the same client files', () {
    const ops = [
      '''{"name":"Watch","pattern":"watch","shape":"duplex","method":"GET",
          "transports":["websocket","webtransport"],"parameters":[],"request":"Ack","response":"Ack","problems":[]}''',
      '''{"name":"Chat","pattern":"chat","shape":"duplex","method":"GET",
          "transports":["websocket","webtransport"],"parameters":[],"request":"Ack","response":"Ack","problems":[]}''',
      '''{"name":"Alert","pattern":"alert","shape":"push","method":"GET",
          "transports":["websocket","webtransport"],"parameters":[],"request":"Ack","response":"Ack","problems":[]}''',
      '''{"name":"Beep","pattern":"beep","shape":"push","method":"GET",
          "transports":["websocket","webtransport"],"parameters":[],"request":"Ack","response":"Ack","problems":[]}''',
    ];
    Map<String, String> emit(List<String> order) => generateCatalog(
      readCatalog(
        catalogOf(
          object('Ack', ''),
          services: sessionHubService('[${order.join(',')}]'),
        ),
      ),
      library: 'api',
    );
    final forward = emit(ops);
    final backward = emit(ops.reversed.toList());
    expect(backward, forward);
    final client = forward['notes_hub_client.dart']!;
    expect(
      client.indexOf('Future<ChatCall> chat()'),
      lessThan(client.indexOf('Future<WatchCall> watch()')),
      reason: 'by composed path',
    );
  });

  test('a client file declares no helper that nothing calls', () {
    // dart analyze reports an unused private helper as a warning, so a hub with only duplex or server-stream
    // operations must not carry the helpers of the unary shape.
    String hub(String operations) =>
        catalogOf(object('Ack', ''), services: sessionHubService(operations));
    String op(String shape, String pattern) =>
        '''{"name":"Op${pattern.toUpperCase()}","pattern":"$pattern","shape":"$shape","method":"${shape == 'duplex' ? 'GET' : 'POST'}",
            "transports":${shape == 'duplex' ? '["websocket","webtransport"]' : '["rest","websocket","webtransport"]'},"parameters":[],
            "request":"Ack","response":"Ack","problems":[]}''';
    final catalogs = {
      'duplex only': hub('[${op('duplex', 'd')}]'),
      'server-stream only': hub('[${op('server-stream', 's')}]'),
      'duplex and server-stream': hub(
        '[${op('duplex', 'd')},${op('server-stream', 's')}]',
      ),
      'unary': hub('[${op('unary', 'u')}]'),
      'client-stream': hub('[${op('client-stream', 'c')}]'),
      'unary and a push': hub(
        '[${op('unary', 'u')},${op('push', 'p').replaceAll('"POST"', '"GET"').replaceAll('["rest","websocket","webtransport"]', '["websocket","webtransport"]')}]',
      ),
    };
    for (final MapEntry(key: name, value: text) in catalogs.entries) {
      final client = generateCatalog(
        readCatalog(text),
        library: 'api',
      )['notes_hub_client.dart']!;
      // A top-level declaration: a return type (digits included, `Uint8List`) and a private name.
      final helpers = RegExp(
        r'^[A-Za-z0-9<>?, ]+ (_[A-Za-z0-9]+)(?:<T>)?\(',
        multiLine: true,
      ).allMatches(client).map((m) => m[1]!).toSet();
      expect(helpers, isNotEmpty, reason: name);
      expect(
        helpers.where((h) => h.startsWith('_write')),
        isNotEmpty,
        reason: '$name: the _write helpers are checked too',
      );
      for (final helper in helpers) {
        expect(
          RegExp('\\b$helper\\b').allMatches(client).length,
          greaterThan(1),
          reason: '$name: $helper is declared and never called',
        );
      }
      // The converse: every private function the file calls is declared in it.
      final called = RegExp(r'(?<![.\w])(_[a-z][A-Za-z0-9]*)(?:<[^>()]*>)?\(')
          .allMatches(client)
          .map((m) => m[1]!)
          .toSet();
      expect(
        called.difference(helpers),
        isEmpty,
        reason: '$name: called and not declared',
      );
    }
  });

  test('a type-level name the emitter uses is still refused before write', () {
    expect(refused(catalogOf(object('SessionClient', ''))), [
      'reserved-type-name /types/0/name',
    ]);
  });

  test('a type named like a slot class of the runtime is refused', () {
    for (final name in const [
      'BooleanSlotValue',
      'DateSlotValue',
      'DateTimeSlotValue',
      'Int128SlotValue',
      'Int16SlotValue',
      'Int32SlotValue',
      'Int64SlotValue',
      'Int8SlotValue',
      'NullSlotValue',
      'StringSlotValue',
      'TimeSlotValue',
      'Uint128SlotValue',
      'Uint16SlotValue',
      'Uint32SlotValue',
      'Uint64SlotValue',
      'Uint8SlotValue',
      'UuidSlotValue',
    ]) {
      expect(refused(catalogOf(object(name, ''))), [
        'reserved-type-name /types/0/name',
      ], reason: name);
    }
  });

  test('a hub with no push does not emit a client channel', () {
    final files = generateCatalog(
      readCatalog(
        catalogOf(
          object('Ack', ''),
          services: sessionHubService('''
            [{"name":"Get","pattern":"get/{id}","shape":"unary","method":"GET",
              "transports":["rest","websocket","webtransport"],
              "parameters":[{"name":"id","type":"uuid"}],
              "response":"Ack","problems":[]}]'''),
        ),
      ),
      library: 'api',
    );
    final notes = files['notes_hub_client.dart']!;
    expect(notes, isNot(contains('openClientChannel')));
    expect(notes, isNot(contains('NotesHubChannel')));
    expect(notes, contains('Future<Ack> get(UuidValue id) async'));
  });

  test('a hub with a push emits openClientChannel', () {
    final files = generateCatalog(
      readCatalog(
        catalogOf(
          object('Ack', ''),
          services: sessionHubService('''
            [{"name":"Get","pattern":"get/{id}","shape":"unary","method":"GET",
              "transports":["rest","websocket","webtransport"],
              "parameters":[{"name":"id","type":"uuid"}],
              "response":"Ack","problems":[]},
             {"name":"Ping","pattern":"ping","shape":"push","method":"GET",
              "transports":["websocket","webtransport"],"parameters":[],
              "request":"Ack","response":"Ack","problems":[]}]'''),
        ),
      ),
      library: 'api',
    );
    final notes = files['notes_hub_client.dart']!;
    expect(
      notes,
      contains('Future<NotesHubChannel> openClientChannel() async'),
    );
    expect(notes, contains('sealed class NotesHubPush'));
  });

  test('a unary, server-stream and client-stream operation of a hub that lists the session pair only has a client method over the session', () async {
    final files = generateCatalog(
      readCatalog(await readSpecFile('session-only-hub.catalog.json')),
      library: 'meters',
    );
    final hub = _squash(files['readings_hub_client.dart']!);
    // Session key from the composed path, one OPEN, the frames of the shape; no REST client exists to carry them.
    expect(
      hub,
      contains(
        _squash(
          """
Stream<Reading> follow(Subscription request) async* {
  final stream = await session.openCall(const Open('v1/readings/follow', []));""",
        ),
      ),
    );
    expect(
      hub,
      contains(
        _squash(
          """
Future<Reading> latest() async {
  final stream = await session.openCall(const Open('v1/readings/latest', []));""",
        ),
      ),
    );
    expect(
      hub,
      contains(
        _squash(
          """
Future<Reading> submit(Stream<Reading> request) async {
  final stream = await session.openCall(const Open('v1/readings/submit', []));""",
        ),
      ),
    );
    // The operation of the same hub that is also exposed as REST keeps its session method, and the duplex its handle.
    expect(hub, contains(_squash('Future<Reading> total() async')));
    expect(hub, contains(_squash('Future<WatchCall> watch() async')));
    // Outside a hub the operation that lists rest only has no method; the one that lists the session pair too has.
    final service = files['meters_client.dart']!;
    expect(service, contains('Future<Reading> status() async'));
    expect(service, isNot(contains('health')));
  });
}

/// A service whose first operation has a valid path parameter and whose second has a kind no path can hold.
const _mixedService =
    '[{"id":"demo","pattern":"v1","mount":"demo","hubs":[],"operations":['
    '{"name":"Get","pattern":"get/{id}","shape":"unary","method":"GET",'
    '"transports":["rest","websocket","webtransport"],'
    '"parameters":[{"name":"id","type":"uuid"}],'
    '"response":"Ack","problems":[]},'
    '{"name":"ByFlag","pattern":"flag/{flag}","shape":"unary","method":"GET",'
    '"transports":["rest","websocket","webtransport"],'
    '"parameters":[{"name":"flag","type":"bytes"}],'
    '"response":"Ack","problems":[]}]}]';

/// [text] without whitespace and trailing commas: the generated source is formatted, the expectations are not.
String _squash(String text) => text
    .replaceAllMapped(RegExp(r',(\s*[)}\]])'), (m) => m[1]!)
    .replaceAll(RegExp(r'\s+'), '');

List<String> _refusedAtGenerate(String text) {
  try {
    final files = generateCatalog(readCatalog(text), library: 'api');
    fail('the catalog was generated: ${files.keys.join(', ')}');
  } on CatalogRefusal catch (e) {
    return [for (final f in e.findings) '${f.code} ${f.path}'];
  }
}
