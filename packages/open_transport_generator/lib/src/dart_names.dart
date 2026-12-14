// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
/// The reserved words of Dart (`catalog.md` OT-CAT-093) and the lowercase names of core types that a field of that
/// name would hide inside a class body (`final int int;` does not compile; the catalog does not list them yet). A wire member or enum member of one of these names
/// cannot be generated (the generator never renames: `catalog.md` section 10).
const Set<String> dartReservedMemberNames = {
  'assert',
  'await',
  'bool',
  'break',
  'case',
  'catch',
  'class',
  'const',
  'continue',
  'default',
  'do',
  'double',
  'dynamic',
  'else',
  'enum',
  'extends',
  'false',
  'final',
  'finally',
  'for',
  'if',
  'in',
  'int',
  'is',
  'new',
  'null',
  'num',
  'rethrow',
  'return',
  'super',
  'switch',
  'this',
  'throw',
  'true',
  'try',
  'var',
  'void',
  'while',
  'with',
  'yield',
};

/// The names a generated library declares or imports and refers to unqualified, beyond the list of
/// `catalog.md` OT-CAT-091: the runtime of `package:open_transport` and the names of `package:dart_mappable` that its
/// builder's output uses. A type of one of these names would hide the runtime inside the generated library.
const Set<String> generatedLibraryNames = {
  'ClassCopyWith',
  'ClassCopyWithBase',
  'ClassMapperBase',
  'Completer',
  'CopyWithData',
  'DateTimeToWire',
  'DecodingData',
  'DecimalRounding',
  'Field',
  'FieldCopyWithData',
  'GenerateMethods',
  'JsonArray',
  'JsonBoolean',
  'JsonInteger',
  'JsonNull',
  'JsonNumber',
  'JsonNumberReader',
  'JsonObject',
  'JsonReader',
  'JsonString',
  'JsonWriter',
  'ChainedHook',
  'ListCopyWith',
  'LocalDateToDart',
  'MapCopyWith',
  'MapKeyOrder',
  'MapperContainer',
  'MappingHook',
  'MapperException',
  'MappableFields',
  'MessagePackReader',
  'MessagePackWriter',
  'ObjectCopyWith',
  'OffsetDateTimeToDart',
  'SerializationRefused',
  'Then',
  'BooleanSlotValue',
  'DateSlotValue',
  'DateTimeSlotValue',
  'DuplexStream',
  'Error',
  'FrameBytes',
  'FrameType',
  'Future',
  'Int128SlotValue',
  'Int16SlotValue',
  'Int32SlotValue',
  'Int64SlotValue',
  'Int8SlotValue',
  'NullSlotValue',
  'Open',
  'OpenParameter',
  'Problem',
  'ProtocolCodec',
  'SessionClient',
  'SessionClientChannel',
  'SessionCodecKind',
  'SessionFrame',
  'SessionFrameRead',
  'SessionFrames',
  'StackTrace',
  'StateError',
  'Stream',
  'StreamController',
  'StreamResetCode',
  'StreamSubscription',
  'StringSlotValue',
  'TimeSlotValue',
  'Uint128SlotValue',
  'Uint16SlotValue',
  'Uint32SlotValue',
  'Uint64SlotValue',
  'Uint8SlotValue',
  'UriValue',
  'UuidSlotValue',
  'WireDuration',
  'WireEnums',
  'WireException',
  'WireReason',
};

/// The suffixes of the names a generated file declares for a type `N`: the codec and what `dart_mappable` builds.
const List<String> generatedNameSuffixes = [
  'Codec',
  'Mapper',
  'Mappable',
  'CopyWith',
  'ValueCopy',
];

/// The snake case file name of a type name: a `_` before an upper-case letter that follows a lower-case letter or a
/// digit, or that is followed by a lower-case letter after another upper-case letter; then lower case.
String snakeCase(String name) {
  final out = StringBuffer();
  for (var i = 0; i < name.length; i++) {
    final c = name[i];
    final isUpper = c != c.toLowerCase();
    if (isUpper && i > 0) {
      final previous = name[i - 1];
      final previousIsUpper = previous != previous.toLowerCase();
      final nextIsLower =
          i + 1 < name.length &&
          name[i + 1] == name[i + 1].toLowerCase() &&
          name[i + 1] != name[i + 1].toUpperCase();
      if (!previousIsUpper || nextIsLower) {
        out.write('_');
      }
    }
    out.write(c.toLowerCase());
  }
  return out.toString();
}

/// `name` with its first letter lowered: the Dart name of a member or an enum constant.
String lowerFirst(String name) =>
    name.isEmpty ? name : name[0].toLowerCase() + name.substring(1);

/// `name` with its first letter raised.
String upperFirst(String name) =>
    name.isEmpty ? name : name[0].toUpperCase() + name.substring(1);

/// Capitalises each hyphen-separated part of a service or hub id (`catalog.md` section 10).
String pascal(String id) => id.split('-').map(upperFirst).join();

/// Capitalised core types of Dart that a type parameter must not hide, because the generated code or the mapper part files
/// name them (the lower-case ones, `int` and the rest, cannot be a parameter name at all).
const Set<String> dartCoreTypeNames = {
  'BigInt',
  'Comparable',
  'DateTime',
  'Iterator',
  'Never',
  'Null',
  'Record',
  'RegExp',
  'Sink',
  'StackTrace',
  'StringBuffer',
  'Symbol',
  'Uri',
};
