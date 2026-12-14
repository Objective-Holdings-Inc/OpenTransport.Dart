// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
/// Strict, hard-coded OpenTransport serialization for Dart native and dart2wasm.
///
/// This library holds the strict value codecs: the IEEE 754 value types (integers of 64 and 128
/// bits, binary16, binary32 and binary128 floats, decimal32, decimal64 and decimal128), the exact
/// decimal arithmetic, the value types of the date, time and datetime kinds (a uuid is the `UuidValue` of
/// `package:uuid`, a map key too), and the strict
/// MessagePack and JSON readers and writers for booleans, numbers, strings, bytes, uuids, dates and
/// times, lists, maps and nullables. Every type has exactly one wire form; a reader refuses every
/// other form with a named `WireReason`, and nothing is configurable (design lock D10).
///
/// The package targets the Dart VM and dart2wasm. dart2js is unsupported for 1.0: its `int` is a
/// double, and `ensureExactIntegers` refuses there (OT-WIRE-701) when a reader or writer is created.
library;

export 'src/serialization/dart_date_time_adapter.dart'
    show DateTimeToWire, LocalDateToDart, OffsetDateTimeToDart;
export 'src/serialization/decimal128.dart' show Decimal128;
export 'src/serialization/decimal32.dart' show Decimal32;
export 'src/serialization/decimal64.dart' show Decimal64;
export 'src/serialization/exact_integers.dart' show ensureExactIntegers;
export 'src/serialization/float128.dart' show Float128;
export 'src/serialization/float16.dart' show Float16;
export 'src/serialization/float32.dart' show Float32;
export 'src/serialization/int128.dart' show Int128;
export 'src/serialization/json_number_reader.dart' show JsonNumberReader;
export 'src/serialization/json_reader.dart' show JsonReader;
export 'src/serialization/json_value.dart'
    show
        JsonArray,
        JsonBoolean,
        JsonInteger,
        JsonNull,
        JsonNumber,
        JsonObject,
        JsonString,
        JsonValue;
export 'src/serialization/json_writer.dart' show JsonWriter;
export 'src/serialization/local_date.dart' show LocalDate;
export 'src/serialization/local_time.dart' show LocalTime;
export 'src/serialization/map_key_order.dart' show MapKeyOrder;
export 'src/serialization/message_pack_reader.dart' show MessagePackReader;
export 'src/serialization/message_pack_writer.dart' show MessagePackWriter;
export 'src/serialization/offset_date_time.dart' show OffsetDateTime;
export 'src/serialization/rounding_mode.dart' show DecimalRounding;
export 'src/serialization/uint128.dart' show Uint128;
export 'src/serialization/uint64.dart' show Uint64;
export 'src/serialization/uri_value.dart' show UriValue;
export 'src/serialization/wire_duration.dart' show WireDuration;
export 'src/serialization/wire_enums.dart' show WireEnums;
export 'src/serialization/wire_exception.dart' show WireException;
export 'src/serialization/wire_reason.dart' show WireReason;
