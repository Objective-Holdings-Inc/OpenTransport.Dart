/// Strict, hard-coded OpenTransport serialization for Dart native and dart2wasm.
///
/// This library holds the numeric core: the IEEE 754 value types (integers of 64 and 128 bits,
/// binary16, binary32 and binary128 floats, decimal32, decimal64 and decimal128), the exact
/// decimal arithmetic, and the strict MessagePack and JSON number readers and writers. Every type
/// has exactly one wire form; a reader refuses every other form with a named `WireReason`, and
/// nothing is configurable (design lock D10).
///
/// The package targets the Dart VM and dart2wasm. A debug build compiled with dart2js is not a
/// correctness target: `ensureExactIntegers` refuses to start there.
library;

export 'src/serialization/decimal128.dart' show Decimal128;
export 'src/serialization/decimal32.dart' show Decimal32;
export 'src/serialization/decimal64.dart' show Decimal64;
export 'src/serialization/exact_integers.dart' show ensureExactIntegers;
export 'src/serialization/float128.dart' show Float128;
export 'src/serialization/float16.dart' show Float16;
export 'src/serialization/float32.dart' show Float32;
export 'src/serialization/int128.dart' show Int128;
export 'src/serialization/json_number_reader.dart' show JsonNumberReader;
export 'src/serialization/json_number_writer.dart' show JsonNumberWriter;
export 'src/serialization/message_pack_reader.dart' show MessagePackReader;
export 'src/serialization/message_pack_writer.dart' show MessagePackWriter;
export 'src/serialization/rounding_mode.dart' show DecimalRounding;
export 'src/serialization/uint128.dart' show Uint128;
export 'src/serialization/uint64.dart' show Uint64;
export 'src/serialization/wire_duration.dart' show WireDuration;
export 'src/serialization/wire_exception.dart' show WireException;
export 'src/serialization/wire_reason.dart' show WireReason;
