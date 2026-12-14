// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
import 'dart:typed_data';

import 'package:uuid/uuid_value.dart';

import '../serialization/json_reader.dart';
import '../serialization/json_writer.dart';
import '../serialization/message_pack_reader.dart';
import '../serialization/message_pack_writer.dart';
import '../serialization/wire_reason.dart';
import 'authenticate.dart';
import 'authenticated.dart';
import 'call_shape.dart';
import 'hello.dart';
import 'open.dart';
import 'operation_descriptor.dart';
import 'problem.dart';
import 'protocol_shapes.dart';
import 'push.dart';
import 'refresh.dart';
import 'refreshed.dart';
import 'session_codec_kind.dart';
import 'slot_kind.dart';
import 'slot_value.dart';

/// Strict codecs of the protocol objects of spec/session.md section 3.3.
///
/// Payloads are one value in the session codec (OT-SES-103); bytes after the value are
/// [WireReason.trailingBytes] on MessagePack and [WireReason.syntax] on JSON.
abstract final class ProtocolCodec {
  /// Writes a [Hello].
  static WireReason writeHello(
    SessionCodecKind codec,
    Hello value,
    void Function(Uint8List bytes) take,
  ) => _writeStringObject(codec, ProtocolShapes.hello, value.version, take);

  /// Reads a [Hello].
  static ProtocolValue<Hello> readHello(
    SessionCodecKind codec,
    Uint8List payload,
  ) {
    final text = _readStringObject(codec, ProtocolShapes.hello, payload);
    if (text.reason != WireReason.none) {
      return ProtocolValue.refuse(text.reason);
    }
    return ProtocolValue.ok(Hello(text.value!));
  }

  /// Writes an [Authenticate].
  static WireReason writeAuthenticate(
    SessionCodecKind codec,
    Authenticate value,
    void Function(Uint8List bytes) take,
  ) => _writeNullableStringObject(
    codec,
    ProtocolShapes.authenticate,
    value.token,
    take,
  );

  /// Reads an [Authenticate].
  static ProtocolValue<Authenticate> readAuthenticate(
    SessionCodecKind codec,
    Uint8List payload,
  ) {
    final text = _readNullableStringObject(
      codec,
      ProtocolShapes.authenticate,
      payload,
    );
    if (text.reason != WireReason.none) {
      return ProtocolValue.refuse(text.reason);
    }
    return ProtocolValue.ok(Authenticate(text.value));
  }

  /// Writes an [Authenticated].
  static WireReason writeAuthenticated(
    SessionCodecKind codec,
    Authenticated value,
    void Function(Uint8List bytes) take,
  ) => _writeDurationObject(
    codec,
    ProtocolShapes.authenticated,
    value.expiresInMicroseconds,
    take,
  );

  /// Reads an [Authenticated].
  static ProtocolValue<Authenticated> readAuthenticated(
    SessionCodecKind codec,
    Uint8List payload,
  ) {
    final duration = _readDurationObject(
      codec,
      ProtocolShapes.authenticated,
      payload,
    );
    if (duration.reason != WireReason.none) {
      return ProtocolValue.refuse(duration.reason);
    }
    return ProtocolValue.ok(Authenticated(duration.value));
  }

  /// Writes a [Refresh].
  static WireReason writeRefresh(
    SessionCodecKind codec,
    Refresh value,
    void Function(Uint8List bytes) take,
  ) => _writeStringObject(codec, ProtocolShapes.refresh, value.token, take);

  /// Reads a [Refresh].
  static ProtocolValue<Refresh> readRefresh(
    SessionCodecKind codec,
    Uint8List payload,
  ) {
    final text = _readStringObject(codec, ProtocolShapes.refresh, payload);
    if (text.reason != WireReason.none) {
      return ProtocolValue.refuse(text.reason);
    }
    return ProtocolValue.ok(Refresh(text.value!));
  }

  /// Writes a [Refreshed].
  static WireReason writeRefreshed(
    SessionCodecKind codec,
    Refreshed value,
    void Function(Uint8List bytes) take,
  ) => _writeDurationObject(
    codec,
    ProtocolShapes.refreshed,
    value.expiresInMicroseconds,
    take,
  );

  /// Reads a [Refreshed].
  static ProtocolValue<Refreshed> readRefreshed(
    SessionCodecKind codec,
    Uint8List payload,
  ) {
    final duration = _readDurationObject(
      codec,
      ProtocolShapes.refreshed,
      payload,
    );
    if (duration.reason != WireReason.none) {
      return ProtocolValue.refuse(duration.reason);
    }
    return ProtocolValue.ok(Refreshed(duration.value));
  }

  /// Writes a [Problem].
  static WireReason writeProblem(
    SessionCodecKind codec,
    Problem value,
    void Function(Uint8List bytes) take,
  ) {
    if (codec == SessionCodecKind.messagePack) {
      final writer = MessagePackWriter();
      var reason = writer.writeArrayHeader(ProtocolShapes.problem.length);
      if (reason != WireReason.none) {
        return reason;
      }
      if (value.detail == null) {
        writer.writeNull();
      } else {
        reason = writer.writeString(value.detail!);
        if (reason != WireReason.none) {
          return reason;
        }
      }
      reason = writer.writeArrayHeader(value.errors.length);
      if (reason != WireReason.none) {
        return reason;
      }
      for (final error in value.errors) {
        reason = writer.writeArrayHeader(ProtocolShapes.problemError.length);
        if (reason != WireReason.none) {
          return reason;
        }
        reason = writer.writeString(error.message);
        if (reason != WireReason.none) {
          return reason;
        }
        reason = writer.writeString(error.path);
        writer.endContainer();
        if (reason != WireReason.none) {
          return reason;
        }
      }
      writer.endContainer();
      reason = writer.writeInt32(value.status);
      if (reason != WireReason.none) {
        return reason;
      }
      reason = writer.writeString(value.title);
      if (reason != WireReason.none) {
        return reason;
      }
      reason = writer.writeString(value.type);
      writer.endContainer();
      if (reason != WireReason.none) {
        return reason;
      }
      take(writer.toBytes());
      return WireReason.none;
    }
    final json = JsonWriter();
    var start = json.writeObjectStart();
    if (start != WireReason.none) {
      return start;
    }
    start = json.writeMemberName(ProtocolShapes.problem[0]);
    if (start != WireReason.none) {
      return start;
    }
    if (value.detail == null) {
      json.writeNull();
    } else {
      start = json.writeString(value.detail!);
      if (start != WireReason.none) {
        return start;
      }
    }
    start = json.writeMemberName(ProtocolShapes.problem[1]);
    if (start != WireReason.none) {
      return start;
    }
    start = json.writeArrayStart();
    if (start != WireReason.none) {
      return start;
    }
    for (final error in value.errors) {
      start = json.writeObjectStart();
      if (start != WireReason.none) {
        return start;
      }
      start = json.writeMemberName(ProtocolShapes.problemError[0]);
      if (start != WireReason.none) {
        return start;
      }
      start = json.writeString(error.message);
      if (start != WireReason.none) {
        return start;
      }
      start = json.writeMemberName(ProtocolShapes.problemError[1]);
      if (start != WireReason.none) {
        return start;
      }
      start = json.writeString(error.path);
      if (start != WireReason.none) {
        return start;
      }
      json.writeObjectEnd();
    }
    json.writeArrayEnd();
    start = json.writeMemberName(ProtocolShapes.problem[2]);
    if (start != WireReason.none) {
      return start;
    }
    start = json.writeInt32(value.status);
    if (start != WireReason.none) {
      return start;
    }
    start = json.writeMemberName(ProtocolShapes.problem[3]);
    if (start != WireReason.none) {
      return start;
    }
    start = json.writeString(value.title);
    if (start != WireReason.none) {
      return start;
    }
    start = json.writeMemberName(ProtocolShapes.problem[4]);
    if (start != WireReason.none) {
      return start;
    }
    start = json.writeString(value.type);
    json.writeObjectEnd();
    if (start != WireReason.none) {
      return start;
    }
    take(json.toBytes());
    return WireReason.none;
  }

  /// Reads a [Problem].
  static ProtocolValue<Problem> readProblem(
    SessionCodecKind codec,
    Uint8List payload,
  ) {
    if (codec == SessionCodecKind.messagePack) {
      final reader = MessagePackReader(payload);
      if (!reader.beginObject(ProtocolShapes.problem.length)) {
        return ProtocolValue.refuse(reader.reason);
      }
      String? detail;
      if (!reader.consumeNull()) {
        detail = reader.readString();
        if (detail == null) {
          return ProtocolValue.refuse(reader.reason);
        }
      }
      final errorCount = reader.readArrayHeader();
      if (errorCount == null) {
        return ProtocolValue.refuse(reader.reason);
      }
      final errors = <ProblemError>[];
      for (var i = 0; i < errorCount; i++) {
        if (!reader.beginObject(ProtocolShapes.problemError.length)) {
          return ProtocolValue.refuse(reader.reason);
        }
        final message = reader.readString();
        final path = reader.readString();
        reader.endContainer();
        if (message == null || path == null) {
          return ProtocolValue.refuse(reader.reason);
        }
        errors.add(ProblemError(message: message, path: path));
      }
      reader.endContainer();
      final status = reader.readInt32();
      final title = reader.readString();
      final type = reader.readString();
      reader.endContainer();
      if (status == null || title == null || type == null) {
        return ProtocolValue.refuse(reader.reason);
      }
      final finish = reader.finish();
      if (finish != WireReason.none) {
        return ProtocolValue.refuse(finish);
      }
      return ProtocolValue.ok(
        Problem(
          detail: detail,
          errors: errors,
          status: status,
          title: title,
          type: type,
        ),
      );
    }
    final json = JsonReader(payload);
    if (!json.beginObject()) {
      return ProtocolValue.refuse(json.reason);
    }
    if (!json.readMemberName(ProtocolShapes.problem, 0)) {
      return ProtocolValue.refuse(json.reason);
    }
    String? detail;
    if (!json.consumeNull()) {
      detail = json.readString();
      if (detail == null) {
        return ProtocolValue.refuse(json.reason);
      }
    }
    if (!json.readMemberName(ProtocolShapes.problem, 1)) {
      return ProtocolValue.refuse(json.reason);
    }
    final hasItems = json.readArrayStart();
    if (hasItems == null) {
      return ProtocolValue.refuse(json.reason);
    }
    final errors = <ProblemError>[];
    var more = hasItems;
    while (more) {
      if (!json.beginObject()) {
        return ProtocolValue.refuse(json.reason);
      }
      if (!json.readMemberName(ProtocolShapes.problemError, 0)) {
        return ProtocolValue.refuse(json.reason);
      }
      final message = json.readString();
      if (message == null) {
        return ProtocolValue.refuse(json.reason);
      }
      if (!json.readMemberName(ProtocolShapes.problemError, 1)) {
        return ProtocolValue.refuse(json.reason);
      }
      final path = json.readString();
      if (path == null) {
        return ProtocolValue.refuse(json.reason);
      }
      if (!json.endObject(ProtocolShapes.problemError)) {
        return ProtocolValue.refuse(json.reason);
      }
      errors.add(ProblemError(message: message, path: path));
      final next = json.readArrayNext();
      if (next == null) {
        return ProtocolValue.refuse(json.reason);
      }
      more = next;
    }
    if (!json.readMemberName(ProtocolShapes.problem, 2)) {
      return ProtocolValue.refuse(json.reason);
    }
    final status = json.readInt32();
    if (status == null) {
      return ProtocolValue.refuse(json.reason);
    }
    if (!json.readMemberName(ProtocolShapes.problem, 3)) {
      return ProtocolValue.refuse(json.reason);
    }
    final title = json.readString();
    if (title == null) {
      return ProtocolValue.refuse(json.reason);
    }
    if (!json.readMemberName(ProtocolShapes.problem, 4)) {
      return ProtocolValue.refuse(json.reason);
    }
    final type = json.readString();
    if (type == null) {
      return ProtocolValue.refuse(json.reason);
    }
    if (!json.endObject(ProtocolShapes.problem)) {
      return ProtocolValue.refuse(json.reason);
    }
    final finish = json.finish();
    if (finish != WireReason.none) {
      return ProtocolValue.refuse(finish);
    }
    return ProtocolValue.ok(
      Problem(
        detail: detail,
        errors: errors,
        status: status,
        title: title,
        type: type,
      ),
    );
  }

  /// Writes an [Open].
  static WireReason writeOpen(
    SessionCodecKind codec,
    Open value,
    void Function(Uint8List bytes) take,
  ) {
    final names = [for (final p in value.parameters) p.name];
    if (codec == SessionCodecKind.messagePack) {
      final writer = MessagePackWriter();
      var reason = writer.writeArrayHeader(ProtocolShapes.open.length);
      if (reason != WireReason.none) {
        return reason;
      }
      reason = writer.writeString(value.operation);
      if (reason != WireReason.none) {
        return reason;
      }
      reason = writer.writeArrayHeader(names.length);
      if (reason != WireReason.none) {
        return reason;
      }
      for (final parameter in value.parameters) {
        reason = _writeSlotMp(writer, parameter.value);
        if (reason != WireReason.none) {
          return reason;
        }
      }
      writer
        ..endContainer()
        ..endContainer();
      take(writer.toBytes());
      return WireReason.none;
    }
    final json = JsonWriter();
    var start = json.writeObjectStart();
    if (start != WireReason.none) {
      return start;
    }
    start = json.writeMemberName(ProtocolShapes.open[0]);
    if (start != WireReason.none) {
      return start;
    }
    start = json.writeString(value.operation);
    if (start != WireReason.none) {
      return start;
    }
    start = json.writeMemberName(ProtocolShapes.open[1]);
    if (start != WireReason.none) {
      return start;
    }
    start = json.writeObjectStart();
    if (start != WireReason.none) {
      return start;
    }
    for (var i = 0; i < value.parameters.length; i++) {
      start = json.writeMemberName(names[i]);
      if (start != WireReason.none) {
        return start;
      }
      start = _writeSlotJson(json, value.parameters[i].value);
      if (start != WireReason.none) {
        return start;
      }
    }
    json
      ..writeObjectEnd()
      ..writeObjectEnd();
    take(json.toBytes());
    return WireReason.none;
  }

  /// Reads an [Open] using [catalog] for the parameter types (OT-SES-110).
  ///
  /// A `push` key is [OpenRead.push] before parameters are read (OT-SES-310).
  static OpenRead readOpen(
    SessionCodecKind codec,
    Uint8List payload,
    OperationCatalog catalog,
  ) {
    if (codec == SessionCodecKind.messagePack) {
      final reader = MessagePackReader(payload);
      if (!reader.beginObject(ProtocolShapes.open.length)) {
        return OpenRead.refuse(reader.reason);
      }
      final operation = reader.readString();
      if (operation == null) {
        return OpenRead.refuse(reader.reason);
      }
      final descriptor = catalog.tryGet(operation);
      if (descriptor == null) {
        return const OpenRead.unknown();
      }
      if (descriptor.shape == CallShape.push) {
        return const OpenRead.push();
      }
      if (!reader.beginObject(descriptor.parameters.length)) {
        return OpenRead.refuse(reader.reason);
      }
      final parameters = <OpenParameter>[];
      for (final slot in descriptor.parameters) {
        final value = _readSlotMp(reader, slot.kind);
        if (value.reason != WireReason.none) {
          return OpenRead.refuse(value.reason);
        }
        parameters.add(OpenParameter(slot.name, value.value!));
      }
      reader
        ..endContainer()
        ..endContainer();
      final finish = reader.finish();
      if (finish != WireReason.none) {
        return OpenRead.refuse(finish);
      }
      return OpenRead.ok(Open(operation, parameters));
    }
    final json = JsonReader(payload);
    if (!json.beginObject()) {
      return OpenRead.refuse(json.reason);
    }
    if (!json.readMemberName(ProtocolShapes.open, 0)) {
      return OpenRead.refuse(json.reason);
    }
    final operation = json.readString();
    if (operation == null) {
      return OpenRead.refuse(json.reason);
    }
    final descriptor = catalog.tryGet(operation);
    if (descriptor == null) {
      return const OpenRead.unknown();
    }
    if (descriptor.shape == CallShape.push) {
      return const OpenRead.push();
    }
    if (!json.readMemberName(ProtocolShapes.open, 1)) {
      return OpenRead.refuse(json.reason);
    }
    if (!json.beginObject()) {
      return OpenRead.refuse(json.reason);
    }
    final names = [for (final slot in descriptor.parameters) slot.name];
    final parameters = <OpenParameter>[];
    for (var i = 0; i < descriptor.parameters.length; i++) {
      if (names.isNotEmpty && !json.readMemberName(names, i)) {
        return OpenRead.refuse(json.reason);
      }
      final value = _readSlotJson(json, descriptor.parameters[i].kind);
      if (value.reason != WireReason.none) {
        return OpenRead.refuse(value.reason);
      }
      parameters.add(OpenParameter(names[i], value.value!));
    }
    if (!json.endObject(names) || !json.endObject(ProtocolShapes.open)) {
      return OpenRead.refuse(json.reason);
    }
    final finish = json.finish();
    if (finish != WireReason.none) {
      return OpenRead.refuse(finish);
    }
    return OpenRead.ok(Open(operation, parameters));
  }

  /// Writes a `PUSH` whose `value` is already encoded in [codec] (OT-SES-611).
  ///
  /// The catalog `request` of a push is not carried.
  static WireReason writePush(
    SessionCodecKind codec,
    String operation,
    Uint8List value,
    void Function(Uint8List bytes) take,
  ) {
    if (codec == SessionCodecKind.messagePack) {
      final writer = MessagePackWriter();
      var reason = writer.writeArrayHeader(ProtocolShapes.push.length);
      if (reason != WireReason.none) {
        return reason;
      }
      reason = writer.writeString(operation);
      if (reason != WireReason.none) {
        return reason;
      }
      writer
        ..writeEncodedValue(value)
        ..endContainer();
      take(writer.toBytes());
      return WireReason.none;
    }
    final json = JsonWriter();
    var start = json.writeObjectStart();
    if (start != WireReason.none) {
      return start;
    }
    start = json.writeMemberName(ProtocolShapes.push[0]);
    if (start != WireReason.none) {
      return start;
    }
    start = json.writeString(operation);
    if (start != WireReason.none) {
      return start;
    }
    start = json.writeMemberName(ProtocolShapes.push[1]);
    if (start != WireReason.none) {
      return start;
    }
    json
      ..writeEncodedValue(value)
      ..writeObjectEnd();
    take(json.toBytes());
    return WireReason.none;
  }

  /// Reads a `PUSH`. The value bytes are the encoded response, consumed with the JSON-tree reader
  /// so a value past the depth ceiling is [WireReason.depth] (OT-SES-611, OT-SES-613).
  static ProtocolValue<Push> readPush(
    SessionCodecKind codec,
    Uint8List payload,
  ) {
    if (codec == SessionCodecKind.messagePack) {
      final reader = MessagePackReader(payload);
      if (!reader.beginObject(ProtocolShapes.push.length)) {
        return ProtocolValue.refuse(reader.reason);
      }
      final operation = reader.readString();
      if (operation == null) {
        return ProtocolValue.refuse(reader.reason);
      }
      final start = reader.position;
      if (reader.readJsonValue() == null) {
        return ProtocolValue.refuse(reader.reason);
      }
      final raw = Uint8List.sublistView(payload, start, reader.position);
      reader.endContainer();
      final finish = reader.finish();
      if (finish != WireReason.none) {
        return ProtocolValue.refuse(finish);
      }
      return ProtocolValue.ok(Push(operation, raw));
    }
    final json = JsonReader(payload);
    if (!json.beginObject()) {
      return ProtocolValue.refuse(json.reason);
    }
    if (!json.readMemberName(ProtocolShapes.push, 0)) {
      return ProtocolValue.refuse(json.reason);
    }
    final operation = json.readString();
    if (operation == null) {
      return ProtocolValue.refuse(json.reason);
    }
    if (!json.readMemberName(ProtocolShapes.push, 1)) {
      return ProtocolValue.refuse(json.reason);
    }
    final start = json.position;
    if (json.readJsonValue() == null) {
      return ProtocolValue.refuse(json.reason);
    }
    final raw = Uint8List.sublistView(payload, start, json.position);
    if (!json.endObject(ProtocolShapes.push)) {
      return ProtocolValue.refuse(json.reason);
    }
    final finish = json.finish();
    if (finish != WireReason.none) {
      return ProtocolValue.refuse(finish);
    }
    return ProtocolValue.ok(Push(operation, raw));
  }

  /// Writes a `PUSH` of a `Tick` value.
  static WireReason writePushTick(
    SessionCodecKind codec,
    String operation,
    int count,
    void Function(Uint8List bytes) take,
  ) {
    if (codec == SessionCodecKind.messagePack) {
      final writer = MessagePackWriter();
      var reason = writer.writeArrayHeader(ProtocolShapes.push.length);
      if (reason != WireReason.none) {
        return reason;
      }
      reason = writer.writeString(operation);
      if (reason != WireReason.none) {
        return reason;
      }
      reason = writer.writeArrayHeader(ProtocolShapes.tick.length);
      if (reason != WireReason.none) {
        return reason;
      }
      writer
        ..writeInt64(count)
        ..endContainer()
        ..endContainer();
      take(writer.toBytes());
      return WireReason.none;
    }
    final json = JsonWriter();
    var start = json.writeObjectStart();
    if (start != WireReason.none) {
      return start;
    }
    start = json.writeMemberName(ProtocolShapes.push[0]);
    if (start != WireReason.none) {
      return start;
    }
    start = json.writeString(operation);
    if (start != WireReason.none) {
      return start;
    }
    start = json.writeMemberName(ProtocolShapes.push[1]);
    if (start != WireReason.none) {
      return start;
    }
    start = json.writeObjectStart();
    if (start != WireReason.none) {
      return start;
    }
    start = json.writeMemberName(ProtocolShapes.tick[0]);
    if (start != WireReason.none) {
      return start;
    }
    json
      ..writeInt64(count)
      ..writeObjectEnd()
      ..writeObjectEnd();
    take(json.toBytes());
    return WireReason.none;
  }

  /// Writes an Item MESSAGE payload (id, text).
  static WireReason writeItem(
    SessionCodecKind codec,
    UuidValue id,
    String text,
    void Function(Uint8List bytes) take,
  ) {
    if (codec == SessionCodecKind.messagePack) {
      final writer = MessagePackWriter();
      var reason = writer.writeArrayHeader(ProtocolShapes.item.length);
      if (reason != WireReason.none) {
        return reason;
      }
      reason = writer.writeUuid(id);
      if (reason != WireReason.none) {
        return reason;
      }
      reason = writer.writeString(text);
      writer.endContainer();
      if (reason != WireReason.none) {
        return reason;
      }
      take(writer.toBytes());
      return WireReason.none;
    }
    final json = JsonWriter();
    var start = json.writeObjectStart();
    if (start != WireReason.none) {
      return start;
    }
    start = json.writeMemberName(ProtocolShapes.item[0]);
    if (start != WireReason.none) {
      return start;
    }
    start = json.writeUuid(id);
    if (start != WireReason.none) {
      return start;
    }
    start = json.writeMemberName(ProtocolShapes.item[1]);
    if (start != WireReason.none) {
      return start;
    }
    start = json.writeString(text);
    json.writeObjectEnd();
    if (start != WireReason.none) {
      return start;
    }
    take(json.toBytes());
    return WireReason.none;
  }

  /// Writes a BoardOutput `board` case.
  static WireReason writeBoard(
    SessionCodecKind codec,
    UuidValue id,
    String title,
    int votes,
    void Function(Uint8List bytes) take,
  ) {
    if (codec == SessionCodecKind.messagePack) {
      final writer = MessagePackWriter();
      var reason = writer.writeUnionStart(0, ProtocolShapes.board.length);
      if (reason != WireReason.none) {
        return reason;
      }
      reason = writer.writeUuid(id);
      if (reason != WireReason.none) {
        return reason;
      }
      reason = writer.writeString(title);
      if (reason != WireReason.none) {
        return reason;
      }
      reason = writer.writeInt32(votes);
      writer.endContainer();
      if (reason != WireReason.none) {
        return reason;
      }
      take(writer.toBytes());
      return WireReason.none;
    }
    final json = JsonWriter();
    var start = json.writeUnionStart(ProtocolShapes.boardOutput[0]);
    if (start != WireReason.none) {
      return start;
    }
    start = json.writeMemberName(ProtocolShapes.board[0]);
    if (start != WireReason.none) {
      return start;
    }
    start = json.writeUuid(id);
    if (start != WireReason.none) {
      return start;
    }
    start = json.writeMemberName(ProtocolShapes.board[1]);
    if (start != WireReason.none) {
      return start;
    }
    start = json.writeString(title);
    if (start != WireReason.none) {
      return start;
    }
    start = json.writeMemberName(ProtocolShapes.board[2]);
    if (start != WireReason.none) {
      return start;
    }
    start = json.writeInt32(votes);
    json.writeObjectEnd();
    if (start != WireReason.none) {
      return start;
    }
    take(json.toBytes());
    return WireReason.none;
  }

  /// Writes a BoardInput `boardPatch` case.
  static WireReason writeBoardPatch(
    SessionCodecKind codec,
    String? title,
    int? votes,
    void Function(Uint8List bytes) take,
  ) {
    if (codec == SessionCodecKind.messagePack) {
      final writer = MessagePackWriter();
      var reason = writer.writeUnionStart(1, ProtocolShapes.boardPatch.length);
      if (reason != WireReason.none) {
        return reason;
      }
      if (title == null) {
        writer.writeNull();
      } else {
        reason = writer.writeString(title);
        if (reason != WireReason.none) {
          return reason;
        }
      }
      if (votes == null) {
        writer.writeNull();
      } else {
        reason = writer.writeInt32(votes);
        if (reason != WireReason.none) {
          return reason;
        }
      }
      writer.endContainer();
      take(writer.toBytes());
      return WireReason.none;
    }
    final json = JsonWriter();
    var start = json.writeUnionStart(ProtocolShapes.boardInput[1]);
    if (start != WireReason.none) {
      return start;
    }
    start = json.writeMemberName(ProtocolShapes.boardPatch[0]);
    if (start != WireReason.none) {
      return start;
    }
    if (title == null) {
      json.writeNull();
    } else {
      start = json.writeString(title);
      if (start != WireReason.none) {
        return start;
      }
    }
    start = json.writeMemberName(ProtocolShapes.boardPatch[1]);
    if (start != WireReason.none) {
      return start;
    }
    if (votes == null) {
      json.writeNull();
    } else {
      start = json.writeInt32(votes);
      if (start != WireReason.none) {
        return start;
      }
    }
    json.writeObjectEnd();
    take(json.toBytes());
    return WireReason.none;
  }

  /// Writes a `Tick` MESSAGE payload.
  static WireReason writeTick(
    SessionCodecKind codec,
    int count,
    void Function(Uint8List bytes) take,
  ) => _writeDurationObject(codec, ProtocolShapes.tick, count, take);

  /// Writes an empty object MESSAGE payload.
  static WireReason writeEmpty(
    SessionCodecKind codec,
    void Function(Uint8List bytes) take,
  ) {
    if (codec == SessionCodecKind.messagePack) {
      final writer = MessagePackWriter();
      final reason = writer.writeArrayHeader(0);
      writer.endContainer();
      if (reason != WireReason.none) {
        return reason;
      }
      take(writer.toBytes());
      return WireReason.none;
    }
    final json = JsonWriter();
    final start = json.writeObjectStart();
    json.writeObjectEnd();
    if (start != WireReason.none) {
      return start;
    }
    take(json.toBytes());
    return WireReason.none;
  }

  static WireReason _writeStringObject(
    SessionCodecKind codec,
    List<String> names,
    String value,
    void Function(Uint8List bytes) take,
  ) {
    if (codec == SessionCodecKind.messagePack) {
      final writer = MessagePackWriter();
      var reason = writer.writeArrayHeader(names.length);
      if (reason != WireReason.none) {
        return reason;
      }
      reason = writer.writeString(value);
      writer.endContainer();
      if (reason != WireReason.none) {
        return reason;
      }
      take(writer.toBytes());
      return WireReason.none;
    }
    final json = JsonWriter();
    var start = json.writeObjectStart();
    if (start != WireReason.none) {
      return start;
    }
    start = json.writeMemberName(names[0]);
    if (start != WireReason.none) {
      return start;
    }
    start = json.writeString(value);
    json.writeObjectEnd();
    if (start != WireReason.none) {
      return start;
    }
    take(json.toBytes());
    return WireReason.none;
  }

  static WireReason _writeNullableStringObject(
    SessionCodecKind codec,
    List<String> names,
    String? value,
    void Function(Uint8List bytes) take,
  ) {
    if (codec == SessionCodecKind.messagePack) {
      final writer = MessagePackWriter();
      var reason = writer.writeArrayHeader(names.length);
      if (reason != WireReason.none) {
        return reason;
      }
      if (value == null) {
        writer.writeNull();
      } else {
        reason = writer.writeString(value);
      }
      writer.endContainer();
      if (reason != WireReason.none) {
        return reason;
      }
      take(writer.toBytes());
      return WireReason.none;
    }
    final json = JsonWriter();
    var start = json.writeObjectStart();
    if (start != WireReason.none) {
      return start;
    }
    start = json.writeMemberName(names[0]);
    if (start != WireReason.none) {
      return start;
    }
    if (value == null) {
      json.writeNull();
    } else {
      start = json.writeString(value);
    }
    json.writeObjectEnd();
    if (start != WireReason.none) {
      return start;
    }
    take(json.toBytes());
    return WireReason.none;
  }

  static WireReason _writeDurationObject(
    SessionCodecKind codec,
    List<String> names,
    int microseconds,
    void Function(Uint8List bytes) take,
  ) {
    if (codec == SessionCodecKind.messagePack) {
      final writer = MessagePackWriter();
      final reason = writer.writeArrayHeader(names.length);
      if (reason != WireReason.none) {
        return reason;
      }
      writer
        ..writeInt64(microseconds)
        ..endContainer();
      take(writer.toBytes());
      return WireReason.none;
    }
    final json = JsonWriter();
    var start = json.writeObjectStart();
    if (start != WireReason.none) {
      return start;
    }
    start = json.writeMemberName(names[0]);
    if (start != WireReason.none) {
      return start;
    }
    json
      ..writeInt64(microseconds)
      ..writeObjectEnd();
    take(json.toBytes());
    return WireReason.none;
  }

  static ProtocolValue<String> _readStringObject(
    SessionCodecKind codec,
    List<String> names,
    Uint8List payload,
  ) {
    if (codec == SessionCodecKind.messagePack) {
      final reader = MessagePackReader(payload);
      if (!reader.beginObject(names.length)) {
        return ProtocolValue.refuse(reader.reason);
      }
      final value = reader.readString();
      reader.endContainer();
      if (value == null) {
        return ProtocolValue.refuse(reader.reason);
      }
      final finish = reader.finish();
      if (finish != WireReason.none) {
        return ProtocolValue.refuse(finish);
      }
      return ProtocolValue.ok(value);
    }
    final json = JsonReader(payload);
    if (!json.beginObject() || !json.readMemberName(names, 0)) {
      return ProtocolValue.refuse(json.reason);
    }
    final value = json.readString();
    if (value == null || !json.endObject(names)) {
      return ProtocolValue.refuse(json.reason);
    }
    final finish = json.finish();
    if (finish != WireReason.none) {
      return ProtocolValue.refuse(finish);
    }
    return ProtocolValue.ok(value);
  }

  static ProtocolValue<String?> _readNullableStringObject(
    SessionCodecKind codec,
    List<String> names,
    Uint8List payload,
  ) {
    if (codec == SessionCodecKind.messagePack) {
      final reader = MessagePackReader(payload);
      if (!reader.beginObject(names.length)) {
        return ProtocolValue.refuse(reader.reason);
      }
      String? value;
      if (!reader.consumeNull()) {
        value = reader.readString();
        if (value == null) {
          return ProtocolValue.refuse(reader.reason);
        }
      }
      reader.endContainer();
      final finish = reader.finish();
      if (finish != WireReason.none) {
        return ProtocolValue.refuse(finish);
      }
      return ProtocolValue.ok(value);
    }
    final json = JsonReader(payload);
    if (!json.beginObject() || !json.readMemberName(names, 0)) {
      return ProtocolValue.refuse(json.reason);
    }
    String? value;
    if (!json.consumeNull()) {
      value = json.readString();
      if (value == null) {
        return ProtocolValue.refuse(json.reason);
      }
    }
    if (!json.endObject(names)) {
      return ProtocolValue.refuse(json.reason);
    }
    final finish = json.finish();
    if (finish != WireReason.none) {
      return ProtocolValue.refuse(finish);
    }
    return ProtocolValue.ok(value);
  }

  static ProtocolInt _readDurationObject(
    SessionCodecKind codec,
    List<String> names,
    Uint8List payload,
  ) {
    if (codec == SessionCodecKind.messagePack) {
      final reader = MessagePackReader(payload);
      if (!reader.beginObject(names.length)) {
        return ProtocolInt.refuse(reader.reason);
      }
      final value = reader.readInt64();
      reader.endContainer();
      if (value == null) {
        return ProtocolInt.refuse(reader.reason);
      }
      final finish = reader.finish();
      if (finish != WireReason.none) {
        return ProtocolInt.refuse(finish);
      }
      return ProtocolInt.ok(value);
    }
    final json = JsonReader(payload);
    if (!json.beginObject() || !json.readMemberName(names, 0)) {
      return ProtocolInt.refuse(json.reason);
    }
    final value = json.readInt64();
    if (value == null || !json.endObject(names)) {
      return ProtocolInt.refuse(json.reason);
    }
    final finish = json.finish();
    if (finish != WireReason.none) {
      return ProtocolInt.refuse(finish);
    }
    return ProtocolInt.ok(value);
  }

  static WireReason _writeSlotMp(MessagePackWriter writer, SlotValue value) {
    switch (value) {
      case NullSlotValue():
        writer.writeNull();
        return WireReason.none;
      case UuidSlotValue(:final value):
        return writer.writeUuid(value);
      case Int32SlotValue(:final value):
        return writer.writeInt32(value);
      case DateSlotValue(:final value):
        writer.writeDate(value);
        return WireReason.none;
      case StringSlotValue(:final value):
        return writer.writeString(value);
      case BooleanSlotValue(:final value):
        writer.writeBoolean(value);
        return WireReason.none;
      case Int8SlotValue(:final value):
        return writer.writeInt8(value);
      case Int16SlotValue(:final value):
        return writer.writeInt16(value);
      case Int64SlotValue(:final value):
        writer.writeInt64(value);
        return WireReason.none;
      case Int128SlotValue(:final value):
        writer.writeInt128(value);
        return WireReason.none;
      case Uint8SlotValue(:final value):
        return writer.writeUint8(value);
      case Uint16SlotValue(:final value):
        return writer.writeUint16(value);
      case Uint32SlotValue(:final value):
        return writer.writeUint32(value);
      case Uint64SlotValue(:final value):
        writer.writeUint64(value);
        return WireReason.none;
      case Uint128SlotValue(:final value):
        writer.writeUint128(value);
        return WireReason.none;
      case TimeSlotValue(:final value):
        writer.writeTime(value);
        return WireReason.none;
      case DateTimeSlotValue(:final value):
        writer.writeDateTime(value);
        return WireReason.none;
    }
  }

  static WireReason _writeSlotJson(JsonWriter writer, SlotValue value) {
    switch (value) {
      case NullSlotValue():
        writer.writeNull();
        return WireReason.none;
      case UuidSlotValue(:final value):
        return writer.writeUuid(value);
      case Int32SlotValue(:final value):
        return writer.writeInt32(value);
      case DateSlotValue(:final value):
        writer.writeDate(value);
        return WireReason.none;
      case StringSlotValue(:final value):
        return writer.writeString(value);
      case BooleanSlotValue(:final value):
        writer.writeBoolean(value);
        return WireReason.none;
      case Int8SlotValue(:final value):
        return writer.writeInt8(value);
      case Int16SlotValue(:final value):
        return writer.writeInt16(value);
      case Int64SlotValue(:final value):
        writer.writeInt64(value);
        return WireReason.none;
      case Int128SlotValue(:final value):
        writer.writeInt128(value);
        return WireReason.none;
      case Uint8SlotValue(:final value):
        return writer.writeUint8(value);
      case Uint16SlotValue(:final value):
        return writer.writeUint16(value);
      case Uint32SlotValue(:final value):
        return writer.writeUint32(value);
      case Uint64SlotValue(:final value):
        writer.writeUint64(value);
        return WireReason.none;
      case Uint128SlotValue(:final value):
        writer.writeUint128(value);
        return WireReason.none;
      case TimeSlotValue(:final value):
        writer.writeTime(value);
        return WireReason.none;
      case DateTimeSlotValue(:final value):
        writer.writeDateTime(value);
        return WireReason.none;
    }
  }

  static ProtocolValue<SlotValue> _readSlotMp(
    MessagePackReader reader,
    SlotKind kind,
  ) {
    switch (kind) {
      case SlotKind.nullableUuid:
        if (reader.consumeNull()) {
          return const ProtocolValue.ok(NullSlotValue.instance);
        }
        final uuid = reader.readUuid();
        if (uuid == null) {
          return ProtocolValue.refuse(reader.reason);
        }
        return ProtocolValue.ok(UuidSlotValue(uuid));
      case SlotKind.uuid:
        final uuid = reader.readUuid();
        if (uuid == null) {
          return ProtocolValue.refuse(reader.reason);
        }
        return ProtocolValue.ok(UuidSlotValue(uuid));
      case SlotKind.int32:
        final number = reader.readInt32();
        if (number == null) {
          return ProtocolValue.refuse(reader.reason);
        }
        return ProtocolValue.ok(Int32SlotValue(number));
      case SlotKind.date:
        final date = reader.readDate();
        if (date == null) {
          return ProtocolValue.refuse(reader.reason);
        }
        return ProtocolValue.ok(DateSlotValue(date));
      case SlotKind.string:
        final text = reader.readString();
        if (text == null) {
          return ProtocolValue.refuse(reader.reason);
        }
        return ProtocolValue.ok(StringSlotValue(text));
      case SlotKind.boolean:
        final value = reader.readBoolean();
        if (value == null) {
          return ProtocolValue.refuse(reader.reason);
        }
        return ProtocolValue.ok(BooleanSlotValue(value));
      case SlotKind.int8:
        final value = reader.readInt8();
        if (value == null) {
          return ProtocolValue.refuse(reader.reason);
        }
        return ProtocolValue.ok(Int8SlotValue(value));
      case SlotKind.int16:
        final value = reader.readInt16();
        if (value == null) {
          return ProtocolValue.refuse(reader.reason);
        }
        return ProtocolValue.ok(Int16SlotValue(value));
      case SlotKind.int64:
        final value = reader.readInt64();
        if (value == null) {
          return ProtocolValue.refuse(reader.reason);
        }
        return ProtocolValue.ok(Int64SlotValue(value));
      case SlotKind.int128:
        final value = reader.readInt128();
        if (value == null) {
          return ProtocolValue.refuse(reader.reason);
        }
        return ProtocolValue.ok(Int128SlotValue(value));
      case SlotKind.uint8:
        final value = reader.readUint8();
        if (value == null) {
          return ProtocolValue.refuse(reader.reason);
        }
        return ProtocolValue.ok(Uint8SlotValue(value));
      case SlotKind.uint16:
        final value = reader.readUint16();
        if (value == null) {
          return ProtocolValue.refuse(reader.reason);
        }
        return ProtocolValue.ok(Uint16SlotValue(value));
      case SlotKind.uint32:
        final value = reader.readUint32();
        if (value == null) {
          return ProtocolValue.refuse(reader.reason);
        }
        return ProtocolValue.ok(Uint32SlotValue(value));
      case SlotKind.uint64:
        final value = reader.readUint64();
        if (value == null) {
          return ProtocolValue.refuse(reader.reason);
        }
        return ProtocolValue.ok(Uint64SlotValue(value));
      case SlotKind.uint128:
        final value = reader.readUint128();
        if (value == null) {
          return ProtocolValue.refuse(reader.reason);
        }
        return ProtocolValue.ok(Uint128SlotValue(value));
      case SlotKind.time:
        final value = reader.readTime();
        if (value == null) {
          return ProtocolValue.refuse(reader.reason);
        }
        return ProtocolValue.ok(TimeSlotValue(value));
      case SlotKind.dateTime:
        final value = reader.readDateTime();
        if (value == null) {
          return ProtocolValue.refuse(reader.reason);
        }
        return ProtocolValue.ok(DateTimeSlotValue(value));
    }
  }

  static ProtocolValue<SlotValue> _readSlotJson(
    JsonReader reader,
    SlotKind kind,
  ) {
    switch (kind) {
      case SlotKind.nullableUuid:
        if (reader.consumeNull()) {
          return const ProtocolValue.ok(NullSlotValue.instance);
        }
        final uuid = reader.readUuid();
        if (uuid == null) {
          return ProtocolValue.refuse(reader.reason);
        }
        return ProtocolValue.ok(UuidSlotValue(uuid));
      case SlotKind.uuid:
        final uuid = reader.readUuid();
        if (uuid == null) {
          return ProtocolValue.refuse(reader.reason);
        }
        return ProtocolValue.ok(UuidSlotValue(uuid));
      case SlotKind.int32:
        final number = reader.readInt32();
        if (number == null) {
          return ProtocolValue.refuse(reader.reason);
        }
        return ProtocolValue.ok(Int32SlotValue(number));
      case SlotKind.date:
        final date = reader.readDate();
        if (date == null) {
          return ProtocolValue.refuse(reader.reason);
        }
        return ProtocolValue.ok(DateSlotValue(date));
      case SlotKind.string:
        final text = reader.readString();
        if (text == null) {
          return ProtocolValue.refuse(reader.reason);
        }
        return ProtocolValue.ok(StringSlotValue(text));
      case SlotKind.boolean:
        final value = reader.readBoolean();
        if (value == null) {
          return ProtocolValue.refuse(reader.reason);
        }
        return ProtocolValue.ok(BooleanSlotValue(value));
      case SlotKind.int8:
        final value = reader.readInt8();
        if (value == null) {
          return ProtocolValue.refuse(reader.reason);
        }
        return ProtocolValue.ok(Int8SlotValue(value));
      case SlotKind.int16:
        final value = reader.readInt16();
        if (value == null) {
          return ProtocolValue.refuse(reader.reason);
        }
        return ProtocolValue.ok(Int16SlotValue(value));
      case SlotKind.int64:
        final value = reader.readInt64();
        if (value == null) {
          return ProtocolValue.refuse(reader.reason);
        }
        return ProtocolValue.ok(Int64SlotValue(value));
      case SlotKind.int128:
        final value = reader.readInt128();
        if (value == null) {
          return ProtocolValue.refuse(reader.reason);
        }
        return ProtocolValue.ok(Int128SlotValue(value));
      case SlotKind.uint8:
        final value = reader.readUint8();
        if (value == null) {
          return ProtocolValue.refuse(reader.reason);
        }
        return ProtocolValue.ok(Uint8SlotValue(value));
      case SlotKind.uint16:
        final value = reader.readUint16();
        if (value == null) {
          return ProtocolValue.refuse(reader.reason);
        }
        return ProtocolValue.ok(Uint16SlotValue(value));
      case SlotKind.uint32:
        final value = reader.readUint32();
        if (value == null) {
          return ProtocolValue.refuse(reader.reason);
        }
        return ProtocolValue.ok(Uint32SlotValue(value));
      case SlotKind.uint64:
        final value = reader.readUint64();
        if (value == null) {
          return ProtocolValue.refuse(reader.reason);
        }
        return ProtocolValue.ok(Uint64SlotValue(value));
      case SlotKind.uint128:
        final value = reader.readUint128();
        if (value == null) {
          return ProtocolValue.refuse(reader.reason);
        }
        return ProtocolValue.ok(Uint128SlotValue(value));
      case SlotKind.time:
        final value = reader.readTime();
        if (value == null) {
          return ProtocolValue.refuse(reader.reason);
        }
        return ProtocolValue.ok(TimeSlotValue(value));
      case SlotKind.dateTime:
        final value = reader.readDateTime();
        if (value == null) {
          return ProtocolValue.refuse(reader.reason);
        }
        return ProtocolValue.ok(DateTimeSlotValue(value));
    }
  }
}

/// A protocol object decode, or the first [WireReason] that refused it.
final class ProtocolValue<T> {
  /// A successful decode of [value].
  const ProtocolValue.ok(this.value) : reason = WireReason.none;

  /// A refused decode.
  const ProtocolValue.refuse(this.reason) : value = null;

  /// [WireReason.none] on success.
  final WireReason reason;

  /// The value when [reason] is [WireReason.none].
  final T? value;
}

/// The outcome of [ProtocolCodec.readOpen]: parameters are read only after the key is resolved
/// (OT-SES-110), and a `push` key is reported before those parameters (OT-SES-310).
final class OpenRead {
  /// A successful decode of [value].
  const OpenRead.ok(this.value)
    : reason = WireReason.none,
      isPush = false,
      isUnknown = false;

  /// The key names a `push` operation (405 `not-allowed`).
  const OpenRead.push()
    : reason = WireReason.none,
      value = null,
      isPush = true,
      isUnknown = false;

  /// The key names no operation of this service (404 `unknown-operation`).
  const OpenRead.unknown()
    : reason = WireReason.unknownMember,
      value = null,
      isPush = false,
      isUnknown = true;

  /// A refused decode of the parameters object.
  const OpenRead.refuse(this.reason)
    : value = null,
      isPush = false,
      isUnknown = false;

  /// [WireReason.none] on success or a `push` key.
  final WireReason reason;

  /// The `OPEN` when [reason] is [WireReason.none] and [isPush] is false.
  final Open? value;

  /// Whether the key names a `push` operation.
  final bool isPush;

  /// Whether the key names no operation of this service.
  final bool isUnknown;
}

/// An integer decode used by duration objects.
final class ProtocolInt {
  /// A successful decode of [value].
  const ProtocolInt.ok(this.value) : reason = WireReason.none;

  /// A refused decode.
  const ProtocolInt.refuse(this.reason) : value = 0;

  /// [WireReason.none] on success.
  final WireReason reason;

  /// The integer when [reason] is [WireReason.none].
  final int value;
}
