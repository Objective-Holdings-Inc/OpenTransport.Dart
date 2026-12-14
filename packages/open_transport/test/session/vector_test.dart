@TestOn('vm || wasm')
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:open_transport/session.dart';
import 'package:test/test.dart';
import 'package:uuid/uuid_value.dart';

import '../support/spec_source_loader.dart';
import 'support/desk_catalog.dart';
import 'support/hex.dart';

void main() {
  test('OT-SES-100 OT-SES-106 replay session.json', () async {
    final source = await openSpecSource();
    final document =
        jsonDecode(await source.read('session.json')) as Map<String, Object?>;
    final catalog = DeskCatalog();
    var ran = 0;
    for (final raw in document['cases']! as List<Object?>) {
      _runCase(raw! as Map<String, Object?>, catalog);
      ran++;
    }
    // The count is the one the manifest plans for the file (so a spec that adds a case fails here until it is run).
    final manifest =
        jsonDecode(await source.read('manifest.json')) as Map<String, Object?>;
    final entries = (manifest['session']! as List<Object?>)
        .cast<Map<String, Object?>>();
    final planned =
        entries.singleWhere(
              (entry) => entry['file'] == 'session.json',
            )['cases']!
            as int;
    expect(
      ran,
      planned,
      reason: 'the manifest plans $planned session.json cases, ran $ran',
    );
  });

  test('OT-SES-100 non-shortest length is refused', () {
    final reason = FrameCodec.tryRead(
      parseHex('1140029101'),
      SessionTransportKind.webTransport,
      SessionLimits.messagePayload,
    ).reason;
    expect(reason, FrameReason.nonShortest);
  });

  test(
    'OT-SES-101 length above the limit is frame-too-large before the payload',
    () {
      final reason = FrameCodec.tryRead(
        parseHex('1180400001'),
        SessionTransportKind.webTransport,
        SessionLimits.messagePayload,
      ).reason;
      expect(reason, FrameReason.frameTooLarge);
    },
  );

  test('OT-SES-102 cut payload is under-read', () {
    final reason = FrameCodec.tryRead(
      parseHex('110591a3'),
      SessionTransportKind.webTransport,
      SessionLimits.messagePayload,
    ).reason;
    expect(reason, FrameReason.underRead);
  });

  test('OT-SES-103 END with a payload is frame-length', () {
    final reason = FrameCodec.tryRead(
      parseHex('120100'),
      SessionTransportKind.webTransport,
      SessionLimits.messagePayload,
    ).reason;
    expect(reason, FrameReason.frameLength);
  });

  test('OT-SES-104 unknown type is unknown-frame', () {
    final reason = FrameCodec.tryRead(
      parseHex('00'),
      SessionTransportKind.webTransport,
      SessionLimits.messagePayload,
    ).reason;
    expect(reason, FrameReason.unknownFrame);
  });

  test('OT-SES-105 RESET on WebTransport is frame-order', () {
    final reason = FrameCodec.tryRead(
      parseHex('200100'),
      SessionTransportKind.webTransport,
      SessionLimits.messagePayload,
    ).reason;
    expect(reason, FrameReason.frameOrder);
  });

  test('OT-SES-106 non-shortest beats frame-length', () {
    final reason = FrameCodec.tryRead(
      parseHex('124000'),
      SessionTransportKind.webTransport,
      SessionLimits.messagePayload,
    ).reason;
    expect(reason, FrameReason.nonShortest);
  });

  test('OT-SES-900 websocket extra bytes are frame-length', () {
    final reason = WebsocketMessage.tryRead(
      parseHex('01120000'),
      SessionLimits.messagePayload,
    ).reason;
    expect(reason, FrameReason.frameLength);
  });
}

void _runCase(Map<String, Object?> element, OperationCatalog catalog) {
  final id = element['id']! as String;
  final expectKind = element['expect']! as String;
  final transport = element['transport'] == 'websocket'
      ? SessionTransportKind.webSocket
      : SessionTransportKind.webTransport;
  final hex = element['hex']! as String;
  final bytes = parseHex(hex);
  var limit = SessionLimits.messagePayload;
  if (element['limit'] is int) {
    limit = element['limit']! as int;
  }
  if (expectKind == 'refuse') {
    final wanted = element['reason']! as String;
    final reason = transport == SessionTransportKind.webSocket
        ? WebsocketMessage.tryRead(bytes, limit).reason
        : FrameCodec.tryRead(bytes, transport, limit).reason;
    expect(reason.code, wanted, reason: id);
    return;
  }
  final frameJson = element['frame']! as Map<String, Object?>;
  final typeName = frameJson['type']! as String;
  if (frameJson['payloadLength'] is int) {
    final length = frameJson['payloadLength']! as int;
    final written = FrameBytes.encode(
      SessionFrame(_mapType(typeName), Uint8List(length)),
    );
    expect(formatHex(written), hex, reason: '$id length golden write');
    final read = FrameCodec.tryRead(bytes, transport, limit);
    expect(read.reason, FrameReason.none, reason: id);
    expect(read.frame!.payload.length, length, reason: id);
    return;
  }
  if (transport == SessionTransportKind.webSocket) {
    final read = WebsocketMessage.tryRead(bytes, limit);
    expect(read.reason, FrameReason.none, reason: id);
    expect(read.frame, isNotNull, reason: id);
    expect(read.streamId, element['stream']! as int, reason: id);
    final written = WebsocketMessage.write(read.streamId, read.frame!);
    expect(formatHex(written), hex, reason: '$id websocket write');
    if (element.containsKey('codec')) {
      _encodeGolden(element, catalog, hex, id);
      _decodeGolden(element, read.frame!, catalog, id);
    }
    return;
  }
  final read = FrameCodec.tryRead(bytes, transport, limit);
  expect(read.reason, FrameReason.none, reason: id);
  expect(read.frame, isNotNull, reason: id);
  expect(read.consumed, bytes.length, reason: id);
  expect(read.frame!.type, _mapType(typeName), reason: id);
  expect(
    formatHex(FrameCodec.write(read.frame!)),
    hex,
    reason: '$id raw write',
  );
  if (element.containsKey('codec') || frameJson.containsKey('value')) {
    _encodeGolden(element, catalog, hex, id);
    _decodeGolden(element, read.frame!, catalog, id);
  }
}

void _encodeGolden(
  Map<String, Object?> element,
  OperationCatalog catalog,
  String hex,
  String id,
) {
  final frameJson = element['frame']! as Map<String, Object?>;
  final typeName = frameJson['type']! as String;
  final codec = element['codec'] == 'json'
      ? SessionCodecKind.json
      : SessionCodecKind.messagePack;
  if (typeName == 'drain' || typeName == 'end') {
    final empty = FrameBytes.encode(
      typeName == 'drain' ? SessionFrame.drain : SessionFrame.end,
    );
    expect(formatHex(empty), hex, reason: '$id empty frame');
    return;
  }
  if (typeName == 'reset') {
    final code = frameJson['code'] == 'cancel'
        ? StreamResetCode.cancel
        : StreamResetCode.internalError;
    final reset = SessionFrame.reset(code);
    if (element['transport'] == 'websocket') {
      final stream = element['stream']! as int;
      expect(
        formatHex(WebsocketMessage.write(stream, reset)),
        hex,
        reason: '$id reset write',
      );
    } else {
      expect(
        formatHex(FrameBytes.encode(reset)),
        hex,
        reason: '$id reset write',
      );
    }
    return;
  }
  final value = frameJson['value']! as Map<String, Object?>;
  Uint8List? payload;
  final reason = _writeValue(codec, typeName, value, catalog, (bytes) {
    payload = bytes;
  });
  expect(reason, WireReason.none, reason: '$id encode ${reason.code}');
  final encoded = FrameBytes.encode(SessionFrame(_mapType(typeName), payload!));
  if (element['transport'] == 'websocket') {
    final stream = element['stream']! as int;
    expect(
      formatHex(
        WebsocketMessage.write(
          stream,
          SessionFrame(_mapType(typeName), payload!),
        ),
      ),
      hex,
      reason: '$id encoded websocket',
    );
    return;
  }
  expect(formatHex(encoded), hex, reason: '$id encoded');
}

void _decodeGolden(
  Map<String, Object?> element,
  SessionFrame frame,
  OperationCatalog catalog,
  String id,
) {
  final frameJson = element['frame']! as Map<String, Object?>;
  final typeName = frameJson['type']! as String;
  final codec = element['codec'] == 'json'
      ? SessionCodecKind.json
      : SessionCodecKind.messagePack;
  final value = frameJson['value'];
  switch (typeName) {
    case 'hello':
      final read = ProtocolCodec.readHello(codec, frame.payload);
      expect(read.reason, WireReason.none, reason: id);
      expect(
        read.value!.version,
        (value! as Map<String, Object?>)['version'],
        reason: id,
      );
    case 'authenticate':
      final read = ProtocolCodec.readAuthenticate(codec, frame.payload);
      expect(read.reason, WireReason.none, reason: id);
      expect(
        read.value!.token,
        (value! as Map<String, Object?>)['token'],
        reason: id,
      );
    case 'authenticated':
      final read = ProtocolCodec.readAuthenticated(codec, frame.payload);
      expect(read.reason, WireReason.none, reason: id);
      expect(
        read.value!.expiresInMicroseconds,
        (value! as Map<String, Object?>)['expiresIn'],
        reason: id,
      );
    case 'refresh':
      final read = ProtocolCodec.readRefresh(codec, frame.payload);
      expect(read.reason, WireReason.none, reason: id);
      expect(
        read.value!.token,
        (value! as Map<String, Object?>)['token'],
        reason: id,
      );
    case 'refreshed':
      final read = ProtocolCodec.readRefreshed(codec, frame.payload);
      expect(read.reason, WireReason.none, reason: id);
      expect(
        read.value!.expiresInMicroseconds,
        (value! as Map<String, Object?>)['expiresIn'],
        reason: id,
      );
    case 'problem':
      final read = ProtocolCodec.readProblem(codec, frame.payload);
      expect(read.reason, WireReason.none, reason: id);
      final wanted = value! as Map<String, Object?>;
      expect(read.value!.status, wanted['status'], reason: id);
      expect(read.value!.title, wanted['title'], reason: id);
    case 'open':
      final read = ProtocolCodec.readOpen(codec, frame.payload, catalog);
      expect(read.reason, WireReason.none, reason: id);
      expect(read.isPush, isFalse, reason: id);
      expect(
        read.value!.operation,
        (value! as Map<String, Object?>)['operation'],
        reason: id,
      );
    default:
      break;
  }
}

WireReason _writeValue(
  SessionCodecKind codec,
  String typeName,
  Map<String, Object?> value,
  OperationCatalog catalog,
  void Function(Uint8List bytes) take,
) {
  switch (typeName) {
    case 'hello':
      return ProtocolCodec.writeHello(
        codec,
        Hello(value['version']! as String),
        take,
      );
    case 'authenticate':
      return ProtocolCodec.writeAuthenticate(
        codec,
        Authenticate(value['token'] as String?),
        take,
      );
    case 'authenticated':
      return ProtocolCodec.writeAuthenticated(
        codec,
        Authenticated(value['expiresIn']! as int),
        take,
      );
    case 'refresh':
      return ProtocolCodec.writeRefresh(
        codec,
        Refresh(value['token']! as String),
        take,
      );
    case 'refreshed':
      return ProtocolCodec.writeRefreshed(
        codec,
        Refreshed(value['expiresIn']! as int),
        take,
      );
    case 'open':
      return ProtocolCodec.writeOpen(codec, _readOpen(value, catalog), take);
    case 'message':
      return _writeMessage(codec, value, take);
    case 'problem':
      return ProtocolCodec.writeProblem(codec, _readProblem(value), take);
    case 'push':
      final inner = value['value']! as Map<String, Object?>;
      return ProtocolCodec.writePushTick(
        codec,
        value['operation']! as String,
        inner['count']! as int,
        take,
      );
    default:
      throw StateError('unknown golden type $typeName');
  }
}

Open _readOpen(Map<String, Object?> value, OperationCatalog catalog) {
  final operation = value['operation']! as String;
  final descriptor = catalog.tryGet(operation);
  expect(descriptor, isNotNull, reason: 'catalog miss $operation');
  final parametersJson = value['parameters']! as Map<String, Object?>;
  final parameters = <OpenParameter>[
    for (final slot in descriptor!.parameters)
      OpenParameter(slot.name, _readSlot(slot.kind, parametersJson[slot.name])),
  ];
  return Open(operation, parameters);
}

SlotValue _readSlot(SlotKind kind, Object? member) {
  switch (kind) {
    case SlotKind.uuid:
      return UuidSlotValue(UuidValue.fromString(member! as String));
    case SlotKind.nullableUuid:
      if (member == null) {
        return NullSlotValue.instance;
      }
      return UuidSlotValue(UuidValue.fromString(member as String));
    case SlotKind.int32:
      return Int32SlotValue(member! as int);
    case SlotKind.date:
      return DateSlotValue(LocalDate.parse(member! as String));
    case SlotKind.string:
      return StringSlotValue(member! as String);
    // Listed one by one, so a new kind is a compile error here, not a failure at run time (issue 54).
    case SlotKind.boolean ||
        SlotKind.int8 ||
        SlotKind.int16 ||
        SlotKind.int64 ||
        SlotKind.int128 ||
        SlotKind.uint8 ||
        SlotKind.uint16 ||
        SlotKind.uint32 ||
        SlotKind.uint64 ||
        SlotKind.uint128 ||
        SlotKind.time ||
        SlotKind.dateTime:
      throw StateError('no OPEN vector has a ${kind.name} parameter');
  }
}

WireReason _writeMessage(
  SessionCodecKind codec,
  Map<String, Object?> value,
  void Function(Uint8List bytes) take,
) {
  if (value.isEmpty) {
    return ProtocolCodec.writeEmpty(codec, take);
  }
  if (value.containsKey('text')) {
    return ProtocolCodec.writeItem(
      codec,
      UuidValue.fromString(value['id']! as String),
      value['text']! as String,
      take,
    );
  }
  if (value['\$type'] == 'board') {
    return ProtocolCodec.writeBoard(
      codec,
      UuidValue.fromString(value['id']! as String),
      value['title']! as String,
      value['votes']! as int,
      take,
    );
  }
  if (value['\$type'] == 'boardPatch') {
    return ProtocolCodec.writeBoardPatch(
      codec,
      value['title'] as String?,
      value['votes'] as int?,
      take,
    );
  }
  throw StateError('unknown MESSAGE value');
}

Problem _readProblem(Map<String, Object?> value) {
  final errorsJson = value['errors'] as List<Object?>? ?? const [];
  return Problem(
    detail: value['detail'] as String?,
    errors: [
      for (final error in errorsJson)
        _readProblemError(error! as Map<String, Object?>),
    ],
    status: value['status']! as int,
    title: value['title']! as String,
    type: value['type']! as String,
  );
}

ProblemError _readProblemError(Map<String, Object?> error) => ProblemError(
  message: error['message']! as String,
  path: error['path']! as String,
);

FrameType _mapType(String name) {
  switch (name) {
    case 'hello':
      return FrameType.hello;
    case 'authenticate':
      return FrameType.authenticate;
    case 'authenticated':
      return FrameType.authenticated;
    case 'drain':
      return FrameType.drain;
    case 'refresh':
      return FrameType.refresh;
    case 'refreshed':
      return FrameType.refreshed;
    case 'open':
      return FrameType.open;
    case 'message':
      return FrameType.message;
    case 'end':
      return FrameType.end;
    case 'problem':
      return FrameType.problem;
    case 'push':
      return FrameType.push;
    case 'reset':
      return FrameType.reset;
    default:
      throw StateError(name);
  }
}
