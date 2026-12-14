import 'dart:typed_data';

import '../serialization/json_reader.dart';
import '../serialization/message_pack_reader.dart';
import '../serialization/wire_reason.dart';
import 'problem.dart';
import 'protocol_codec.dart';
import 'protocol_shapes.dart';
import 'session_codec_kind.dart';

/// Reads the members of a [Problem] from [payload] in the form of [codec], with no judgement of its `type`: the reader
/// [ProtocolCodec.readProblem] refuses a type that OT-SES-412 reserves, and a server that must tell that refusal from a
/// malformed payload reads it here. Not exported.
ProtocolValue<Problem> readProblemMembers(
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
