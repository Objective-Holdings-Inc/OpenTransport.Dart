// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
import 'catalog_model.dart';
import 'dart_names.dart';
import 'finding.dart';
import 'service_rules.dart';
import 'text_safety.dart';
import 'wire_calls.dart';

/// The Pascal name of the generated library id (`client_defaults` → `ClientDefaults`).
String pascalLibrary(String library) =>
    library.split(RegExp(r'[-_]')).map(upperFirst).join();

/// The generated client class of a service id.
String serviceClientName(String id) => '${pascal(id)}Client';

/// The generated client class of a hub id.
String hubClientName(String id) => '${pascal(id)}HubClient';

/// The snake-case file of a generated client class.
String clientFileName(String className) => '${snakeCase(className)}.dart';

/// Session operations of a service or hub (REST-only operations are omitted), by composed path then name, so
/// the output does not depend on the order of the catalog (issue 46).
Iterable<OperationDecl> sessionOperations(Iterable<OperationDecl> operations) =>
    _ordered(operations.where((o) => o.isSession && o.shape != 'push'));

/// Push operations of a hub, by composed path then name.
Iterable<OperationDecl> pushOperations(Iterable<OperationDecl> operations) =>
    _ordered(operations.where((o) => o.isSession && o.shape == 'push'));

List<OperationDecl> _ordered(Iterable<OperationDecl> operations) =>
    operations.toList()..sort((a, b) {
      final byPath = a.composedPath.compareTo(b.composedPath);
      return byPath != 0 ? byPath : a.name.compareTo(b.name);
    });

/// Whether the catalog has any session client to emit.
bool hasSessionClients(Catalog catalog) => catalog.services.any(
  (s) => sessionOperations(s.operations).isNotEmpty || s.hubs.isNotEmpty,
);

/// Claims generated client names in [owners]; throws [CatalogRefusal] on a collision.
void claimClientNames(
  Catalog catalog,
  String library,
  Map<String, String> owners,
) {
  if (!hasSessionClients(catalog)) {
    return;
  }
  void claim(String name, String path, String identity) {
    final other = owners[name];
    if (other != null && other != identity) {
      throw CatalogRefusal([
        Finding(
          'generated-name-collision',
          path,
          'the generated name $name of $identity is also the name of $other',
        ),
      ]);
    }
    owners[name] = identity;
  }

  claim(
    '${pascalLibrary(library)}Problem',
    '',
    'the problem type of library $library',
  );
  for (final service in catalog.services) {
    if (sessionOperations(service.operations).isNotEmpty) {
      claim(
        serviceClientName(service.id),
        pointer(service.path, 'id'),
        'the client of service ${service.id}',
      );
      for (final op in sessionOperations(service.operations)) {
        if (op.shape == 'duplex') {
          claim(
            '${pascal(op.name)}Call',
            pointer(op.path, 'name'),
            'the duplex call of ${op.name}',
          );
        }
      }
    }
    for (final hub in service.hubs) {
      claim(
        hubClientName(hub.id),
        pointer(hub.path, 'id'),
        'the client of hub ${hub.id}',
      );
      if (pushOperations(hub.operations).isNotEmpty) {
        claim(
          '${pascal(hub.id)}HubChannel',
          pointer(hub.path, 'id'),
          'the client channel of hub ${hub.id}',
        );
        claim(
          '${pascal(hub.id)}HubPush',
          pointer(hub.path, 'id'),
          'the push type of hub ${hub.id}',
        );
      }
      for (final push in pushOperations(hub.operations)) {
        claim(
          '${pascal(hub.id)}Hub${push.name}',
          pointer(push.path, 'name'),
          'the push ${push.name} of hub ${hub.id}',
        );
      }
      for (final op in sessionOperations(hub.operations)) {
        if (op.shape == 'duplex' &&
            !(hub.record != null && op.name == 'Open')) {
          claim(
            '${pascal(op.name)}Call',
            pointer(op.path, 'name'),
            'the duplex call of ${op.name}',
          );
        }
      }
      final record = hub.record;
      if (record != null) {
        claim(
          '${record.type}Handle',
          '${pointer(hub.path, 'record')}/type',
          'the record handle of ${record.type}',
        );
      }
    }
  }
}

/// Locals and members every generated session method introduces.
const Set<String> _emitterLocals = {
  'session',
  'stream',
  'request',
  'frame',
  'channel',
};

/// Refuses names that hide emitter locals. A path parameter kind needs no check: the catalog check (OT-CAT-062)
/// refuses every kind the session has no slot for, so every path parameter that reaches the emitter has one.
void checkClientEmission(Catalog catalog) {
  final findings = <Finding>[];
  void add(String code, String path, String message) {
    findings.add(Finding(code, path, message));
  }

  void checkOp(OperationDecl op, {required bool hubHasPush}) {
    if (!op.isSession || op.shape == 'push') {
      return;
    }
    // The method of an operation is a member of the client class: it may not be the field `session` or the method
    // `openClientChannel`. A local of the method body (`stream`) only shadows the method's own name, which the body
    // never calls.
    final lowered = lowerFirst(op.name);
    if (lowered == 'session' ||
        (hubHasPush && lowered == 'openClientChannel')) {
      add(
        'generated-name-collision',
        pointer(op.path, 'name'),
        "the operation name '${op.name}' is the generated ${lowered == 'session' ? 'field' : 'method'} '$lowered'",
      );
    }
    for (var i = 0; i < op.parameters.length; i++) {
      final p = op.parameters[i];
      final paramPath = pointer(pointer(op.path, 'parameters'), i);
      if (_emitterLocals.contains(p.name)) {
        add(
          'generated-name-collision',
          '$paramPath/name',
          "the path parameter '${p.name}' is a local of every generated session method",
        );
      }
    }
  }

  for (final service in catalog.services) {
    for (final op in sessionOperations(service.operations)) {
      checkOp(op, hubHasPush: false);
    }
    for (final hub in service.hubs) {
      final hubHasPush = pushOperations(hub.operations).isNotEmpty;
      for (final op in sessionOperations(hub.operations)) {
        checkOp(op, hubHasPush: hubHasPush);
      }
    }
  }
  if (findings.isNotEmpty) {
    throw CatalogRefusal(findings);
  }
}

/// The client source files of [catalog], keyed by file name, in a fixed order.
Map<String, String> emitClients(
  Catalog catalog, {
  required String library,
  required String Function() header,
  required String Function(String typeName) fileOf,
  String? typesLibrary,
}) {
  if (!hasSessionClients(catalog)) {
    return const {};
  }
  final files = <String, String>{};
  final problemClass = '${pascalLibrary(library)}Problem';
  final problemFile = '${library}_problem.dart';
  files[problemFile] = _problemFile(header(), problemClass);
  for (final service in catalog.services) {
    if (sessionOperations(service.operations).isNotEmpty) {
      final name = serviceClientName(service.id);
      files[clientFileName(name)] = _serviceFile(
        catalog,
        header: header(),
        problemClass: problemClass,
        problemFile: problemFile,
        fileOf: fileOf,
        typesLibrary: typesLibrary,
        service: service,
        className: name,
      );
    }
    for (final hub in service.hubs) {
      final name = hubClientName(hub.id);
      files[clientFileName(name)] = _hubFile(
        catalog,
        header: header(),
        problemClass: problemClass,
        problemFile: problemFile,
        fileOf: fileOf,
        typesLibrary: typesLibrary,
        service: service,
        hub: hub,
        className: name,
      );
    }
  }
  return files;
}

String _problemFile(String header, String className) =>
    '''
$header
import 'package:open_transport/session.dart';

/// A session [Problem] of this catalog, thrown by a generated client.
final class $className implements Exception {
  /// Wraps [problem].
  const $className(this.problem);

  /// Wraps [problem].
  factory $className.from(Problem problem) => $className(problem);

  /// The session problem.
  final Problem problem;

  @override
  String toString() => '$className: \${problem.title} (\${problem.status})';
}
''';

String _serviceFile(
  Catalog catalog, {
  required String header,
  required String problemClass,
  required String problemFile,
  required String Function(String typeName) fileOf,
  required String? typesLibrary,
  required ServiceDecl service,
  required String className,
}) => _clientFile(
  catalog,
  header: header,
  problemClass: problemClass,
  problemFile: problemFile,
  fileOf: fileOf,
  typesLibrary: typesLibrary,
  className: className,
  doc: 'The session client of service `${service.id}`.',
  operations: sessionOperations(service.operations).toList(),
  hub: null,
  service: service,
);

String _hubFile(
  Catalog catalog, {
  required String header,
  required String problemClass,
  required String problemFile,
  required String Function(String typeName) fileOf,
  required String? typesLibrary,
  required ServiceDecl service,
  required HubDecl hub,
  required String className,
}) => _clientFile(
  catalog,
  header: header,
  problemClass: problemClass,
  problemFile: problemFile,
  fileOf: fileOf,
  typesLibrary: typesLibrary,
  className: className,
  doc: 'The session client of hub `${hub.id}`.',
  operations: sessionOperations(hub.operations).toList(),
  hub: hub,
  service: service,
);

String _clientFile(
  Catalog catalog, {
  required String header,
  required String problemClass,
  required String problemFile,
  required String Function(String typeName) fileOf,
  required String? typesLibrary,
  required String className,
  required String doc,
  required List<OperationDecl> operations,
  required HubDecl? hub,
  required ServiceDecl service,
}) {
  final types = <String>{};
  final usesUuid = _collectTypes(
    operations,
    hub,
    types,
    withRecord: typesLibrary == null,
  );
  final writes = <TypeRef>{};
  final reads = <TypeRef>{};
  var needsAsync = false;
  var needsUnary = false;
  var needsStream = false;
  var needsMessage = false;
  for (final op in operations) {
    if (op.request != null) {
      writes.add(op.request!);
    }
    reads.add(op.response);
    switch (op.shape) {
      case 'unary':
      case 'client-stream':
        needsUnary = true;
        needsMessage = true;
        if (op.shape == 'client-stream') {
          needsAsync = true;
        }
      case 'server-stream':
        needsStream = true;
        needsAsync = true;
      case 'duplex':
        needsStream = true;
        needsAsync = true;
        if (hub?.record != null && op.name == 'Open') {
          needsMessage = true;
        }
    }
  }
  if (hub != null) {
    for (final push in pushOperations(hub.operations)) {
      reads.add(push.response);
      needsAsync = true;
    }
    if (hub.record != null) {
      needsMessage = true;
      needsStream = true;
      needsAsync = true;
    }
  }
  // Against existing types the generated files hold the codecs only: a client imports the file of a type for its codec,
  // and names the types through the library that has them.
  final codecTypes = {
    for (final t in [...writes, ...reads]) ..._codecTypes(t),
  };
  final relative = {
    "import '$problemFile';",
    for (final name in typesLibrary == null ? types : codecTypes)
      "import '${fileOf(name)}.dart';",
  }.toList()..sort();
  final imports = [
    if (needsAsync) "import 'dart:async';",
    "import 'dart:typed_data';",
    ...[
      "import 'package:open_transport/open_transport.dart';",
      "import 'package:open_transport/session.dart';",
      if (usesUuid) "import 'package:uuid/uuid_value.dart';",
      if (typesLibrary != null && types.isNotEmpty)
        "import '$typesLibrary' show ${(types.toList()..sort()).join(', ')};",
    ]..sort(),
    ...relative,
  ];
  final out = StringBuffer(header)
    ..writeln()
    ..writeln(imports.join('\n'))
    ..writeln()
    ..writeln('/// $doc')
    ..writeln('final class $className {')
    ..writeln('  /// Builds a client over an already-handshaken [session].')
    ..writeln('  const $className(this.session);')
    ..writeln()
    ..writeln('  /// The session.')
    ..writeln('  final SessionClient session;');
  for (final op in operations) {
    out
      ..writeln()
      ..write(_operationMethod(catalog, op, hub));
  }
  if (hub != null && pushOperations(hub.operations).isNotEmpty) {
    out
      ..writeln()
      ..write(_channelMethod(service, hub));
  }
  out.writeln('}');
  if (hub != null) {
    if (pushOperations(hub.operations).isNotEmpty) {
      out
        ..writeln()
        ..write(_channelTypes(hub, problemClass));
    }
    if (hub.record != null) {
      out
        ..writeln()
        ..write(_recordHandle(hub));
    }
    // The `Open` of a record hub returns the record handle; any other duplex operation, an `Open` of a hub
    // without a record included, returns its own call handle.
    for (final op in operations.where(
      (o) => o.shape == 'duplex' && !(hub.record != null && o.name == 'Open'),
    )) {
      out
        ..writeln()
        ..write(_duplexHandle(op));
    }
  } else {
    for (final op in operations.where((o) => o.shape == 'duplex')) {
      out
        ..writeln()
        ..write(_duplexHandle(op));
    }
  }
  out
    ..writeln()
    ..write(_codecHelpers(writes: writes, reads: reads))
    ..writeln()
    ..write(
      _frameHelpers(
        problemClass,
        needsMessage: needsMessage,
        needsUnary: needsUnary,
        needsStream: needsStream,
        needsProblem:
            needsMessage ||
            needsUnary ||
            needsStream ||
            (hub != null && pushOperations(hub.operations).isNotEmpty),
      ),
    );
  return out.toString();
}

/// The types whose codec class a client calls to write or read a value of [t]: the type itself, and the item of a
/// collection or nullable; never the arguments of a closed generic, which the codec of the template names.
Iterable<String> _codecTypes(TypeRef t) => switch (t) {
  DeclRef(:final name) => [name],
  ListRef(:final item) => _codecTypes(item),
  MapRef(:final value) => _codecTypes(value),
  NullableRef(:final item) => _codecTypes(item),
  KindRef() || ParamRef() => const [],
};

/// Collects into [types] the names of the types a client mentions; [withRecord] adds the record and patch types of a
/// record hub, whose files the generated client imports although its text names neither (the handle is written over the
/// types of the `Open` operation).
bool _collectTypes(
  List<OperationDecl> operations,
  HubDecl? hub,
  Set<String> types, {
  required bool withRecord,
}) {
  var usesUuid = false;
  void note(TypeRef? t) {
    if (t == null) {
      return;
    }
    switch (t) {
      case KindRef(:final kind):
        usesUuid |= kind == 'uuid';
      case ListRef(:final item):
        note(item);
      case MapRef(:final value, :final uuidKey):
        usesUuid |= uuidKey;
        note(value);
      case NullableRef(:final item):
        note(item);
      case DeclRef(:final name, :final args):
        types.add(name);
        args.forEach(note);
      case ParamRef():
        break;
    }
  }

  void noteOp(OperationDecl op) {
    note(op.request);
    note(op.response);
    for (final p in op.parameters) {
      note(p.type);
      if (p.type is KindRef && (p.type as KindRef).kind == 'uuid') {
        usesUuid = true;
      }
    }
  }

  operations.forEach(noteOp);
  if (hub != null) {
    pushOperations(hub.operations).forEach(noteOp);
    final record = hub.record;
    if (record != null) {
      if (withRecord) {
        types
          ..add(record.type)
          ..add(record.patch);
      }
      usesUuid = true;
    }
  }
  return usesUuid;
}

String _openCall(String key, String args) =>
    args.isEmpty ? 'const Open($key, [])' : 'Open($key, [$args])';

String _operationMethod(Catalog catalog, OperationDecl op, HubDecl? hub) {
  final method = lowerFirst(op.name);
  final params = _methodParams(op, hub);
  final args = _openParams(catalog, op, hub);
  final key = dartString(op.composedPath);
  final open = _openCall(key, args);
  final doc = _opDoc(op);
  if (hub?.record != null && op.name == 'Open' && op.shape == 'duplex') {
    final handle = '${hub!.record!.type}Handle';
    return '''
$doc  Future<$handle> $method({UuidValue? id}) async {
    final stream = await session.openCall(Open($key, [
      OpenParameter('id', id == null ? NullSlotValue.instance : UuidSlotValue(id)),
    ]));
    final snapshot = await _readMessage(session, stream, _read${mangleType(op.response)});
    return $handle(session, stream, snapshot);
  }
''';
  }
  switch (op.shape) {
    case 'unary':
      final requestWrite = op.request == null
          ? ''
          : '''
    await stream.write(FrameBytes.encode(SessionFrame(FrameType.message, _write${mangleType(op.request!)}(session.codec, request))));
''';
      return '''
$doc  Future<${dartTypeOf(op.response)}> $method($params) async {
    final stream = await session.openCall($open);
$requestWrite    await stream.write(FrameBytes.encode(SessionFrame.end));
    await stream.finish();
    return _readUnary(session, stream, _read${mangleType(op.response)});
  }
''';
    case 'server-stream':
      final requestWrite = op.request == null
          ? ''
          : '''
    await stream.write(FrameBytes.encode(SessionFrame(FrameType.message, _write${mangleType(op.request!)}(session.codec, request))));
''';
      return '''
$doc  Stream<${dartTypeOf(op.response)}> $method($params) async* {
    final stream = await session.openCall($open);
$requestWrite    await stream.write(FrameBytes.encode(SessionFrame.end));
    await stream.finish();
    yield* _readStream(session, stream, _read${mangleType(op.response)});
  }
''';
    case 'client-stream':
      final streamFirst = params.isEmpty
          ? 'Stream<${dartTypeOf(op.request!)}> request'
          : '$params, Stream<${dartTypeOf(op.request!)}> request';
      return '''
$doc  Future<${dartTypeOf(op.response)}> $method($streamFirst) async {
    final stream = await session.openCall($open);
    await for (final frame in request) {
      await stream.write(FrameBytes.encode(SessionFrame(FrameType.message, _write${mangleType(op.request!)}(session.codec, frame))));
    }
    await stream.write(FrameBytes.encode(SessionFrame.end));
    await stream.finish();
    return _readUnary(session, stream, _read${mangleType(op.response)});
  }
''';
    case 'duplex':
      final handle = '${pascal(op.name)}Call';
      return '''
$doc  Future<$handle> $method($params) async {
    final stream = await session.openCall($open);
    return $handle(session, stream);
  }
''';
    default:
      return '';
  }
}

String _opDoc(OperationDecl op) {
  final text = op.summary ?? op.description;
  final lines = [
    if (text != null)
      '  /// ${docEscape(visible(text)).split(RegExp(r'\r\n|[\r\n]')).join('\n  /// ')}\n',
    // The marker is documentation only: no signature changes and no call is refused on the client (OT-CAT-120).
    if (op.anonymous) '  /// Anonymous: a session opened with no token may call this operation (OT-CAT-120).\n',
  ];
  return lines.join('  ///\n');
}

String _methodParams(OperationDecl op, HubDecl? hub) {
  final slots = [
    for (final p in op.parameters)
      if (!(hub?.record != null && op.name == 'Open' && p.name == 'id'))
        '${dartTypeOf(p.type)} ${p.name}',
  ];
  if (op.request != null &&
      (op.shape == 'unary' || op.shape == 'server-stream')) {
    slots.add('${dartTypeOf(op.request!)} request');
  }
  return slots.join(', ');
}

String _openParams(Catalog catalog, OperationDecl op, HubDecl? hub) {
  if (hub?.record != null && op.name == 'Open') {
    return '';
  }
  return [
    for (final p in op.parameters)
      'OpenParameter(${dartString(p.name)}, ${_slotValue(catalog, p)})',
  ].join(', ');
}

/// The slot class of each kind a path parameter can have, and of the underlying kind of an enum.
const Map<String, String> _slotClasses = {
  'uuid': 'UuidSlotValue',
  'boolean': 'BooleanSlotValue',
  'int8': 'Int8SlotValue',
  'int16': 'Int16SlotValue',
  'int32': 'Int32SlotValue',
  'int64': 'Int64SlotValue',
  'int128': 'Int128SlotValue',
  'uint8': 'Uint8SlotValue',
  'uint16': 'Uint16SlotValue',
  'uint32': 'Uint32SlotValue',
  'uint64': 'Uint64SlotValue',
  'uint128': 'Uint128SlotValue',
  'string': 'StringSlotValue',
  'date': 'DateSlotValue',
  'time': 'TimeSlotValue',
  'datetime': 'DateTimeSlotValue',
};

String _slotValue(Catalog catalog, PathParameterDecl p) {
  final type = p.type;
  switch (type) {
    case KindRef(:final kind):
      final slot = _slotClasses[kind];
      if (slot == null) {
        throw StateError('no session slot for path kind $kind');
      }
      return '$slot(${p.name})';
    case DeclRef(:final name):
      final decl = catalog.type(name);
      if (decl is EnumDecl) {
        final integer = decl.isFlags
            ? '${p.name}.bits'
            : 'switch (${p.name}) { ${[for (final v in decl.values) '$name.${lowerFirst(v.name)} => ${intLiteral(v.value)}'].join(', ')} }';
        final value = decl.underlying == 'uint64'
            ? 'Uint64.fromBits($integer)'
            : integer;
        return '${_slotClasses[decl.underlying]!}($value)';
      }
      throw StateError('no session slot for path type $type');
    default:
      throw StateError('no session slot for path type $type');
  }
}

String _channelMethod(ServiceDecl service, HubDecl hub) {
  final channelType = '${pascal(hub.id)}HubChannel';
  final key = dartString(joinPath([service.pattern, hub.pattern, 'client']));
  final pushes = [
    for (final p in pushOperations(hub.operations)) dartString(p.composedPath),
  ].join(', ');
  return '''
  /// Opens the client channel of this hub and writes `END` (OT-SES-610).
  Future<$channelType> openClientChannel() async {
    final channel = await session.openClientChannel($key, {${pushes.isEmpty ? '' : pushes}});
    return $channelType(session, channel);
  }
''';
}

String _channelTypes(HubDecl hub, String problemClass) {
  final channelType = '${pascal(hub.id)}HubChannel';
  final pushType = '${pascal(hub.id)}HubPush';
  final pushes = pushOperations(hub.operations).toList();
  final out = StringBuffer();
  if (pushes.isNotEmpty) {
    out
      ..writeln('/// A server-to-client push of hub `${hub.id}`.')
      ..writeln('sealed class $pushType {')
      ..writeln('  const $pushType();')
      ..writeln('}');
    for (final push in pushes) {
      final name = '${pascal(hub.id)}Hub${push.name}';
      out
        ..writeln()
        ..writeln('/// The `${push.name}` push of hub `${hub.id}`.')
        ..writeln('final class $name extends $pushType {')
        ..writeln('  /// Builds a push of [value].')
        ..writeln('  const $name(this.value);')
        ..writeln()
        ..writeln('  /// The encoded response of the push.')
        ..writeln('  final ${dartTypeOf(push.response)} value;')
        ..writeln('}');
    }
    out.writeln();
  }
  out
    ..writeln('/// The client channel of hub `${hub.id}`.')
    ..writeln('final class $channelType {')
    ..writeln('  /// Builds a channel over an already-opened stream.')
    ..writeln('  const $channelType(this.session, this.channel);')
    ..writeln()
    ..writeln('  /// The session.')
    ..writeln('  final SessionClient session;')
    ..writeln()
    ..writeln('  /// The session client channel.')
    ..writeln('  final SessionClientChannel channel;');
  if (pushes.isNotEmpty) {
    final cases = [
      for (final push in pushes)
        '        ${dartString(push.composedPath)} => ${pascal(hub.id)}Hub${push.name}(_read${mangleType(push.response)}(session.codec, push.value!.value)),',
    ].join('\n');
    out
      ..writeln()
      ..writeln('  /// Typed pushes of this hub, until `END`.')
      ..writeln('  ///')
      ..writeln(
        '  /// The channel is read only while the subscription is not paused (OT-SES-351). A paused subscription',
      )
      ..writeln('  /// keeps the channel open until it is cancelled.')
      ..writeln('  Stream<$pushType> get pushes {')
      ..writeln('    var cancelled = false;')
      ..writeln('    var finished = false;')
      ..writeln('    Completer<void>? paused;')
      ..writeln('    late final StreamController<$pushType> controller;')
      ..writeln('    Future<void> pump() async {')
      ..writeln('      try {')
      ..writeln('        while (!cancelled && !controller.isClosed) {')
      ..writeln('          final gate = paused;')
      ..writeln('          if (gate != null) {')
      ..writeln('            await gate.future;')
      ..writeln('            continue;')
      ..writeln('          }')
      ..writeln('          final read = await channel.read();')
      ..writeln('          if (cancelled || controller.isClosed) {')
      ..writeln('            return;')
      ..writeln('          }')
      ..writeln('          if (read.refused) {')
      ..writeln("            throw StateError('frame-error');")
      ..writeln('          }')
      ..writeln('          if (read.peerReset != null) {')
      ..writeln('            throw StateError(read.peerReset!.reason);')
      ..writeln('          }')
      ..writeln('          final frame = read.frame;')
      ..writeln('          if (frame == null) {')
      ..writeln(
        '            await channel.stream.reset(StreamResetCode.frameError);',
      )
      ..writeln("            throw StateError('missing-end');")
      ..writeln('          }')
      ..writeln('          if (frame.type == FrameType.end) {')
      ..writeln('            finished = true;')
      ..writeln('            return;')
      ..writeln('          }')
      ..writeln('          if (frame.type == FrameType.problem) {')
      ..writeln(
        '            await _throwProblem(session, channel.stream, frame.payload);',
      )
      ..writeln('          }')
      ..writeln(
        '          final push = ProtocolCodec.readPush(session.codec, frame.payload);',
      )
      ..writeln(
        '          if (push.reason != WireReason.none || push.value == null) {',
      )
      ..writeln(
        '            await channel.stream.reset(StreamResetCode.frameError);',
      )
      ..writeln('            throw StateError(push.reason.code);')
      ..writeln('          }')
      ..writeln('          controller.add(switch (push.value!.operation) {')
      ..writeln(cases)
      ..writeln("            _ => throw StateError('an unknown push'),")
      ..writeln('          });')
      ..writeln('        }')
      ..writeln('      } on Object catch (e, st) {')
      ..writeln('        if (!cancelled && !controller.isClosed) {')
      ..writeln('          controller.addError(e, st);')
      ..writeln('        }')
      ..writeln('      } finally {')
      ..writeln('        if (!controller.isClosed) {')
      ..writeln('          await controller.close();')
      ..writeln('        }')
      ..writeln('      }')
      ..writeln('    }')
      ..writeln('    controller = StreamController<$pushType>(')
      ..writeln('      onListen: pump,')
      ..writeln('      onPause: () {')
      ..writeln('        paused ??= Completer<void>();')
      ..writeln('      },')
      ..writeln('      onResume: () {')
      ..writeln('        paused?.complete();')
      ..writeln('        paused = null;')
      ..writeln('      },')
      ..writeln('      onCancel: () async {')
      ..writeln('        cancelled = true;')
      ..writeln('        paused?.complete();')
      ..writeln('        paused = null;')
      ..writeln('        if (!finished) {')
      ..writeln('          await channel.stream.reset(StreamResetCode.cancel);')
      ..writeln('        }')
      ..writeln('      },')
      ..writeln('    );')
      ..writeln('    return controller.stream;')
      ..writeln('  }');
  }
  out.writeln('}');
  return out.toString();
}

String _recordHandle(HubDecl hub) {
  final record = hub.record!;
  final open = hub.operations.firstWhere((o) => o.name == 'Open');
  final handle = '${record.type}Handle';
  final snapshotType = dartTypeOf(open.response);
  final patchType = dartTypeOf(open.request!);
  final read = '_read${mangleType(open.response)}';
  final write = '_write${mangleType(open.request!)}';
  return '''
/// An open record of `$snapshotType`: the first snapshot, later changes, and typed edits.
///
/// One reader owns the stream. [edit] only writes. [dispose] resets the stream with `cancel` (OT-SES-705).
///
/// The stream is read only while [changes] has a listener that is not paused (OT-SES-351), so a paused or
/// cancelled subscription keeps the stream open until [dispose], and a handle dropped without [dispose] holds
/// one stream for the life of the session: backpressure by design.
final class $handle {
  /// Builds a handle positioned after the first snapshot.
  $handle(this.session, DuplexStream stream, this.snapshot)
      : _stream = stream {
    // The handlers add to `_changes` without an `isClosed` guard: that is safe because [dispose] cancels
    // `_reader` before it closes `_changes`, and the reader's done event is the last it delivers.
    _reader = _readStream(session, stream, $read).listen(
      _changes.add,
      onError: _changes.addError,
      onDone: _changes.close,
    )..pause();
  }

  /// The session.
  final SessionClient session;

  final DuplexStream _stream;
  late final StreamController<$snapshotType> _changes = StreamController(
    onListen: () => _reader.resume(),
    onPause: () => _reader.pause(),
    onResume: () => _reader.resume(),
    // The spec does not say what cancelling a subscription means for the record (OpenTransport issue 59).
    // The reader stays paused: the stream stays open and bounded, and only [dispose] resets it.
    onCancel: () => _reader.pause(),
  );
  late final StreamSubscription<$snapshotType> _reader;

  /// The first snapshot.
  final $snapshotType snapshot;

  /// Later snapshots (OT-SES-701). The stream is single-subscription. Cancelling the subscription stops the
  /// reading but does not reset the stream (OpenTransport issue 59): [edit] still writes, and [dispose] resets.
  Stream<$snapshotType> get changes => _changes.stream;

  /// Writes one edit. The next snapshot arrives on [changes] (OT-SES-701).
  Future<void> edit($patchType patch) =>
      _stream.write(FrameBytes.encode(SessionFrame(FrameType.message, $write(session.codec, patch))));

  /// Stops following the record: reset `cancel` (OT-SES-705).
  Future<void> dispose() async {
    await _reader.cancel();
    if (!_changes.isClosed) {
      final closed = _changes.close();
      // A paused listener gets the done event only when it resumes, so it is not awaited.
      if (_changes.hasListener && !_changes.isPaused) {
        await closed;
      }
    }
  }
}
''';
}

String _duplexHandle(OperationDecl op) {
  final handle = '${pascal(op.name)}Call';
  return '''
/// One duplex call of `${op.name}`.
final class $handle {
  /// Builds a call over an already-opened stream.
  const $handle(this.session, this.stream);

  /// The session.
  final SessionClient session;

  /// The duplex stream.
  final DuplexStream stream;

  /// Writes one request frame.
  Future<void> send(${dartTypeOf(op.request!)} request) =>
      stream.write(FrameBytes.encode(SessionFrame(FrameType.message, _write${mangleType(op.request!)}(session.codec, request))));

  /// Response frames until `END`.
  Stream<${dartTypeOf(op.response)}> get replies =>
      _readStream(session, stream, _read${mangleType(op.response)});

  /// Writes `END` and finishes this direction (OT-SES-330).
  Future<void> close() async {
    await stream.write(FrameBytes.encode(SessionFrame.end));
    await stream.finish();
  }
}
''';
}

String _codecHelpers({
  required Set<TypeRef> writes,
  required Set<TypeRef> reads,
}) {
  final out = StringBuffer();
  final seenWrite = <String>{};
  final seenRead = <String>{};
  final orderedWrites = writes.toList()
    ..sort((a, b) => a.toString().compareTo(b.toString()));
  final orderedReads = reads.toList()
    ..sort((a, b) => a.toString().compareTo(b.toString()));
  for (final t in orderedWrites) {
    final tag = mangleType(t);
    if (!seenWrite.add(tag)) {
      continue;
    }
    out.writeln(_writeHelper(t, tag));
  }
  for (final t in orderedReads) {
    final tag = mangleType(t);
    if (!seenRead.add(tag)) {
      continue;
    }
    out.writeln(_readHelper(t, tag));
  }
  return out.toString();
}

String _writeHelper(TypeRef t, String tag) {
  final dart = dartTypeOf(t);
  return '''
Uint8List _write$tag(SessionCodecKind codec, $dart value) {
  switch (codec) {
    case SessionCodecKind.json:
      final w = JsonWriter();
      ${_writeOn(t, 'w', 'value', json: true)}
      return w.toBytes();
    case SessionCodecKind.messagePack:
      final w = MessagePackWriter();
      ${_writeOn(t, 'w', 'value', json: false)}
      return w.toBytes();
  }
}
''';
}

String _readHelper(TypeRef t, String tag) {
  final dart = dartTypeOf(t);
  return '''
$dart _read$tag(SessionCodecKind codec, Uint8List bytes) {
  switch (codec) {
    case SessionCodecKind.json:
      return ${_readOn(t, 'JsonReader(bytes)', json: true)};
    case SessionCodecKind.messagePack:
      return ${_readOn(t, 'MessagePackReader(bytes)', json: false)};
  }
}
''';
}

String _writeOn(TypeRef t, String writer, String value, {required bool json}) {
  switch (t) {
    case KindRef(:final kind):
      final call = writeCall(kind, writer, value);
      return writerRefuses(kind)
          ? "final reason = $call;\n      if (reason != WireReason.none) {\n        throw StateError('$kind did not encode: \${reason.code}');\n      }"
          : '$call;';
    case DeclRef():
      final codec = '${codecNameOf(t)}.write${json ? 'Json' : 'MessagePack'}';
      return "final reason = $codec($writer, $value);\n      if (reason != WireReason.none) {\n        throw StateError('$t did not encode: \${reason.code}');\n      }";
    case NullableRef(:final item):
      return 'if ($value == null) { $writer.writeNull(); } else { ${_writeOn(item, writer, '$value!', json: json)} }';
    case ListRef(:final item):
      final start = json
          ? '$writer.writeArrayStart()'
          : '$writer.writeArrayHeader($value.length)';
      final end = json ? '$writer.writeArrayEnd();' : '$writer.endContainer();';
      return "final reason = $start;\n      if (reason != WireReason.none) {\n        throw StateError('$t did not encode: \${reason.code}');\n      }\n      for (final item in $value) {\n        ${_writeOn(item, writer, 'item', json: json)}\n      }\n      $end";
    case MapRef(value: final item, :final uuidKey):
      return _writeMap(t, writer, value, json, uuidKey, item);
    default:
      return "throw StateError('no codec for $t');";
  }
}

String _writeMap(
  TypeRef t,
  String writer,
  String map,
  bool json,
  bool uuidKey,
  TypeRef item,
) {
  final start = json
      ? '$writer.writeObjectStart()'
      : '$writer.writeMapHeader($map.length)';
  final end = json ? '$writer.writeObjectEnd();' : '$writer.endContainer();';
  final compare = uuidKey ? 'MapKeyOrder.compareUuid' : 'MapKeyOrder.compare';
  final keyWrite = uuidKey
      ? '$writer.writeMapUuidKey(entry.key)'
      : '$writer.writeMapKey(entry.key)';
  return "final reason = $start;\n      if (reason != WireReason.none) {\n        throw StateError('$t did not encode: \${reason.code}');\n      }\n      final entries = $map.entries.toList()\n        ..sort((a, b) => $compare(a.key, b.key));\n      for (final entry in entries) {\n        final keyReason = $keyWrite;\n        if (keyReason != WireReason.none) {\n          throw StateError('$t did not encode: \${keyReason.code}');\n        }\n        ${_writeOn(item, writer, 'entry.value', json: json)}\n      }\n      $end";
}

String _readOn(TypeRef t, String reader, {required bool json}) {
  switch (t) {
    case KindRef(:final kind):
      return '${readCall(kind, reader)} ?? (throw StateError(\'$kind did not decode\'))';
    case DeclRef():
      final wire = json ? 'Json' : 'MessagePack';
      return '${codecNameOf(t)}.read$wire($reader) ?? (throw StateError(\'$t did not decode\'))';
    case NullableRef(:final item):
      return '$reader.consumeNull() ? null : ${_readOn(item, reader, json: json)}';
    case ListRef(:final item):
      final dart = dartTypeOf(item);
      if (json) {
        return '() { final r = $reader; var more = r.readArrayStart(); if (more == null) { throw StateError(\'$t did not decode\'); } final items = <$dart>[]; while (more!) { items.add(${_readOn(item, 'r', json: true)}); more = r.readArrayNext(); if (more == null) { throw StateError(\'$t did not decode\'); } } return List<$dart>.unmodifiable(items); }()';
      }
      return '() { final r = $reader; final count = r.readArrayHeader(); if (count == null) { throw StateError(\'$t did not decode\'); } final items = <$dart>[]; for (var i = 0; i < count; i++) { items.add(${_readOn(item, 'r', json: false)}); } r.endContainer(); return List<$dart>.unmodifiable(items); }()';
    case MapRef(:final value, :final uuidKey):
      final keyType = uuidKey ? 'UuidValue' : 'String';
      final dart = dartTypeOf(value);
      final readKey = uuidKey ? 'r.readMapUuidKey()' : 'r.readMapKey()';
      if (json) {
        return '() { final r = $reader; var more = r.readObjectStart(); if (more == null) { throw StateError(\'$t did not decode\'); } final items = <$keyType, $dart>{}; while (more!) { final key = $readKey; if (key == null) { throw StateError(\'$t did not decode\'); } items[key] = ${_readOn(value, 'r', json: true)}; more = r.readObjectNext(); if (more == null) { throw StateError(\'$t did not decode\'); } } return Map<$keyType, $dart>.unmodifiable(items); }()';
      }
      return '() { final r = $reader; final count = r.readMapHeader(); if (count == null) { throw StateError(\'$t did not decode\'); } final items = <$keyType, $dart>{}; for (var i = 0; i < count; i++) { final key = $readKey; if (key == null) { throw StateError(\'$t did not decode\'); } items[key] = ${_readOn(value, 'r', json: false)}; } r.endContainer(); return Map<$keyType, $dart>.unmodifiable(items); }()';
    default:
      return "(throw StateError('no codec for $t'))";
  }
}

String _frameHelpers(
  String problemClass, {
  required bool needsMessage,
  required bool needsUnary,
  required bool needsStream,
  required bool needsProblem,
}) {
  final out = StringBuffer();
  if (needsProblem) {
    out.writeln('''
Future<Never> _throwProblem(
  SessionClient session,
  DuplexStream stream,
  Uint8List payload,
) async {
  final read = ProtocolCodec.readProblem(session.codec, payload);
  if (read.reason != WireReason.none || read.value == null) {
    await stream.reset(StreamResetCode.frameError);
    throw StateError(read.reason.code);
  }
  if (!read.value!.hasAllowedStatus) {
    await stream.reset(StreamResetCode.frameError);
    throw StateError(WireReason.range.code);
  }
  throw $problemClass.from(read.value!);
}
''');
  }
  if (needsMessage) {
    out.writeln('''
Future<SessionFrame> _requireFrame(
  SessionClient session,
  DuplexStream stream,
) async {
  final read = await SessionFrames.read(stream, session.transport);
  if (read.refused) {
    throw StateError('frame-error');
  }
  if (read.peerReset != null) {
    throw StateError(read.peerReset!.reason);
  }
  final frame = read.frame;
  if (frame == null) {
    await stream.reset(StreamResetCode.frameError);
    throw StateError('missing-end');
  }
  return frame;
}
''');
  }
  if (needsMessage) {
    out.writeln('''
Future<T> _readMessage<T>(
  SessionClient session,
  DuplexStream stream,
  T Function(SessionCodecKind, Uint8List) decode,
) async {
  final frame = await _requireFrame(session, stream);
  if (frame.type == FrameType.problem) {
    await _throwProblem(session, stream, frame.payload);
  }
  if (frame.type != FrameType.message) {
    await stream.reset(StreamResetCode.frameError);
    throw StateError('expected a message, got \${frame.type.name}');
  }
  try {
    return decode(session.codec, frame.payload);
  } on Object catch (e, st) {
    await stream.reset(StreamResetCode.frameError);
    Error.throwWithStackTrace(e, st);
  }
}
''');
  }
  if (needsUnary) {
    out.writeln('''
Future<T> _readUnary<T>(
  SessionClient session,
  DuplexStream stream,
  T Function(SessionCodecKind, Uint8List) decode,
) async {
  final value = await _readMessage(session, stream, decode);
  final end = await _requireFrame(session, stream);
  if (end.type == FrameType.problem) {
    await _throwProblem(session, stream, end.payload);
  }
  if (end.type != FrameType.end) {
    await stream.reset(StreamResetCode.frameError);
    throw StateError('expected end, got \${end.type.name}');
  }
  return value;
}
''');
  }
  if (needsStream) {
    out.writeln('''
Stream<T> _readStream<T>(
  SessionClient session,
  DuplexStream stream,
  T Function(SessionCodecKind, Uint8List) decode,
) {
  var cancelled = false;
  var finished = false;
  Completer<void>? paused;
  late final StreamController<T> controller;
  Future<void> pump() async {
    try {
      while (!cancelled && !controller.isClosed) {
        final gate = paused;
        if (gate != null) {
          await gate.future;
          continue;
        }
        final read = await SessionFrames.read(stream, session.transport);
        if (cancelled || controller.isClosed) {
          return;
        }
        if (read.refused) {
          throw StateError('frame-error');
        }
        if (read.peerReset != null) {
          throw StateError(read.peerReset!.reason);
        }
        final frame = read.frame;
        if (frame == null) {
          await stream.reset(StreamResetCode.frameError);
          throw StateError('missing-end');
        }
        if (frame.type == FrameType.end) {
          finished = true;
          return;
        }
        if (frame.type == FrameType.problem) {
          await _throwProblem(session, stream, frame.payload);
        }
        if (frame.type != FrameType.message) {
          await stream.reset(StreamResetCode.frameError);
          throw StateError('expected a message, got \${frame.type.name}');
        }
        late final T value;
        try {
          value = decode(session.codec, frame.payload);
        } on Object catch (e, st) {
          await stream.reset(StreamResetCode.frameError);
          Error.throwWithStackTrace(e, st);
        }
        controller.add(value);
      }
    } on Object catch (e, st) {
      if (!cancelled && !controller.isClosed) {
        controller.addError(e, st);
      }
    } finally {
      if (!controller.isClosed) {
        await controller.close();
      }
    }
  }

  controller = StreamController<T>(
    onListen: pump,
    onPause: () {
      paused ??= Completer<void>();
    },
    onResume: () {
      paused?.complete();
      paused = null;
    },
    onCancel: () async {
      cancelled = true;
      paused?.complete();
      paused = null;
      if (!finished) {
        await stream.reset(StreamResetCode.cancel);
      }
    },
  );
  return controller.stream;
}
''');
  }
  return out.toString();
}
