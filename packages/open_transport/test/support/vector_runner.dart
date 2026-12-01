import 'dart:convert';
import 'dart:typed_data';

import 'package:open_transport/open_transport.dart';

import 'catalog.dart';
import 'kind_codecs.dart';
import 'slot_codecs.dart';
import 'vector_file.dart';

/// The outcome counts of one kind in one file.
final class KindCounts {
  /// Cases that ran and passed.
  int passed = 0;

  /// Cases marked `pending-owner`: reported with their ids, not run.
  int pending = 0;

  /// Cases of a kind this package does not implement: counted, not run.
  int outOfScope = 0;

  /// Cases that ran and failed.
  int failed = 0;

  /// Of the passed cases, those whose MessagePack side was not run (the layout is pending the owner).
  int jsonOnly = 0;
}

/// What running one vector file did: every case is passed, pending-owner, out-of-scope or failed,
/// so a skipped case can never be mistaken for a passed one.
final class FileReport {
  /// Starts an empty report for the file [name].
  FileReport(this.name);

  /// The file name.
  final String name;

  /// The number of cases in the file.
  int total = 0;

  /// The number of cases that passed.
  int passed = 0;

  /// The ids of the pending-owner cases.
  final List<String> pendingIds = [];

  /// The pending-owner cases by the reason they were not run.
  final Map<String, int> pendingReasons = {};

  /// The number of passed cases whose MessagePack side was not run: an object, a union or a `json`
  /// tree, whose MessagePack layout is pending the owner (P15). Their JSON side passed.
  int jsonOnly = 0;

  /// The number of out-of-scope cases.
  int outOfScope = 0;

  /// The out-of-scope cases by the reason they are out of scope, so that none is skipped silently.
  final Map<String, int> outOfScopeReasons = {};

  /// One message per failed case.
  final List<String> failures = [];

  /// The counts by kind.
  final Map<String, KindCounts> byKind = {};

  /// The number of pending-owner cases.
  int get pending => pendingIds.length;

  KindCounts _kind(String kind) => byKind.putIfAbsent(kind, KindCounts.new);

  void _pending(String id, String reason) {
    pendingIds.add(id);
    pendingReasons.update(reason, (n) => n + 1, ifAbsent: () => 1);
  }

  /// A multi-line summary: the file totals, then each kind.
  String summary() {
    final text = StringBuffer(
      '${name.padRight(20)} total ${'$total'.padLeft(4)}  passed ${'$passed'.padLeft(4)}  '
      'pending-owner ${'$pending'.padLeft(3)}  out-of-scope ${'$outOfScope'.padLeft(4)}  '
      'failed ${'${failures.length}'.padLeft(3)}',
    );
    for (final kind in byKind.keys.toList()..sort()) {
      final c = byKind[kind]!;
      text.write(
        '\n    ${kind.padRight(12)} passed ${'${c.passed}'.padLeft(3)}  '
        'pending-owner ${'${c.pending}'.padLeft(3)}  out-of-scope ${'${c.outOfScope}'.padLeft(3)}  '
        'failed ${'${c.failed}'.padLeft(3)}',
      );
    }
    for (final entry in outOfScopeReasons.entries) {
      text.write('\n    out-of-scope (${entry.value}): ${entry.key}');
    }
    for (final entry in pendingReasons.entries) {
      text.write('\n    pending-owner (${entry.value}): ${entry.key}');
    }
    if (jsonOnly > 0) {
      text.write(
        '\n    passed on the JSON side only ($jsonOnly): the MessagePack side of an object, '
        'union or json tree is pending the owner (P15) and was not run',
      );
    }
    if (pendingIds.isNotEmpty) {
      text.write('\n    pending-owner ids: ${pendingIds.join(', ')}');
    }
    return text.toString();
  }
}

/// The reason of the cases the file itself marks `status: pending-owner`.
const String markedPendingReason =
    'marked pending-owner in the file (P15, the MessagePack layout of objects and unions)';

/// The reason of the MessagePack refusals of an object, a union or a `json` tree that the file does not
/// mark: their layout is pending the owner, so their MessagePack side is not built (owner-thread decision).
const String msgPackPendingReason =
    'MessagePack wire of an object, union or json tree: layout pending the owner (not built in this slice)';

/// Runs every case of a vector file against the codecs, with the fixture [catalog] for the object,
/// enum, flags and union slots of `objects.json`. Every case ends in exactly one outcome: passed,
/// pending-owner (the owner has not answered), out-of-scope (a kind these codecs do not implement) or
/// failed.
FileReport runVectorFile(VectorFile file, {Catalog? catalog}) {
  final report = FileReport(file.name);
  for (final vector in file.cases) {
    report.total++;
    final counts = report._kind(vector.kind);
    final codec = vector.op != null
        ? null
        : slotCodec(vector.kind, vector.slot, catalog);
    if (vector.status == 'pending-owner') {
      report._pending(vector.id, markedPendingReason);
      counts.pending++;
    } else if (_outOfScopeReason(vector, codec) case final reason?) {
      report.outOfScope++;
      report.outOfScopeReasons.update(reason, (n) => n + 1, ifAbsent: () => 1);
      counts.outOfScope++;
    } else if (vector.expect == 'refuse' &&
        vector.wire == 'msgpack' &&
        codec != null &&
        !codec.hasMsgPack) {
      report._pending(vector.id, msgPackPendingReason);
      counts.pending++;
    } else {
      final failure = _execute(vector, codec);
      if (failure == null) {
        report.passed++;
        counts.passed++;
        if (codec != null && !codec.hasMsgPack && _hasMsgPackSide(vector)) {
          report.jsonOnly++;
          counts.jsonOnly++;
        }
      } else {
        report.failures.add('${vector.id}: $failure');
        counts.failed++;
      }
    }
  }
  return report;
}

/// Whether the case has a MessagePack side: bytes to compare, or a write that both writers refuse.
bool _hasMsgPackSide(VectorCase vector) =>
    vector.msgpack != null || vector.expect == 'write-refuse';

/// Why this package does not run the case, or null when it does.
String? _outOfScopeReason(VectorCase vector, KindCodec? codec) {
  if (vector.file == 'decimal-arith.json') {
    return vector.from == 'fixed96' || vector.to == 'fixed96'
        ? 'fixed96 has no Dart type (the shape of System.Decimal: a 96-bit coefficient with a scale of 0 to 28)'
        : null;
  }
  return codec == null
      ? 'the slot ${vector.slot ?? vector.kind} is not implemented in this slice'
      : null;
}

String? _execute(VectorCase vector, KindCodec? codec) {
  try {
    return vector.op != null
        ? _executeArithmetic(vector)
        : _executeWire(vector, codec!);
  } on WireException catch (e) {
    return 'unexpected refusal: $e';
  } on FormatException catch (e) {
    return 'the runner could not run the case: $e';
  } on Object catch (e, stack) {
    // Any other exception or error is a failed case with its id, never an abort of the group.
    return 'unexpected ${e.runtimeType}: $e\n${stack.toString().split('\n').take(4).join('\n')}';
  }
}

String? _executeWire(VectorCase vector, KindCodec codec) {
  switch (vector.expect) {
    case 'golden':
      return _golden(vector, codec, vector.value!, vector.value!);
    case 'write-fold':
      return _golden(vector, codec, vector.value!, vector.foldedValue!);
    case 'refuse':
      return _refuse(vector, codec);
    case 'write-refuse':
      return _writeRefuse(vector, codec);
    default:
      return 'unknown expectation ${vector.expect}';
  }
}

/// write(value) is the bytes and the text; read of them is the read-back value (the value itself,
/// or the fold of it).
String? _golden(
  VectorCase vector,
  KindCodec codec,
  Map<String, Object?> value,
  Map<String, Object?> readBack,
) {
  final written = codec.parse(value);
  final expected = codec.parse(readBack);
  if (vector.msgpack != null && codec.hasMsgPack) {
    final out = codec.toMsgPack(written);
    if (out.reason != WireReason.none) {
      return 'msgpack write refused: ${out.reason.code}';
    }
    final hex = bytesToHex(out.bytes!);
    if (hex != vector.msgpack) {
      return 'msgpack write gave $hex, expected ${vector.msgpack}';
    }
    final read = codec.fromMsgPack(hexToBytes(vector.msgpack!));
    if (read.reason != WireReason.none) {
      return 'msgpack read refused the golden: ${read.reason.code}';
    }
    if (!codec.same(read.value!, expected)) {
      return 'msgpack read gave another value: ${read.value}';
    }
  }
  if (vector.json != null) {
    final out = codec.toJson(written);
    if (out.reason != WireReason.none) {
      return 'json write refused: ${out.reason.code}';
    }
    final text = utf8.decode(out.bytes!);
    if (text != vector.json) {
      return 'json write gave $text, expected ${vector.json}';
    }
    final read = codec.fromJson(Uint8List.fromList(utf8.encode(vector.json!)));
    if (read.reason != WireReason.none) {
      return 'json read refused the golden: ${read.reason.code}';
    }
    if (!codec.same(read.value!, expected)) {
      return 'json read gave another value: ${read.value}';
    }
  }
  return null;
}

String? _refuse(VectorCase vector, KindCodec codec) {
  final ReadResult result;
  if (vector.wire == 'msgpack') {
    result = codec.fromMsgPack(hexToBytes(vector.input!));
  } else {
    final input = vector.inputHex != null
        ? hexToBytes(vector.inputHex!)
        : Uint8List.fromList(utf8.encode(vector.input!));
    result = codec.fromJson(input);
  }
  if (result.reason.code != vector.reason) {
    return '${vector.wire} read gave ${result.reason.code}, expected ${vector.reason}';
  }
  return result.value == null
      ? null
      : 'the refused read still returned a value';
}

/// write(value) is refused with the reason. The value types of the time kinds and `duration` hold
/// whole microseconds, so a finer value is refused where it enters, in the conversion that builds
/// the value (OT-WIRE-415), and the writers never see it.
String? _writeRefuse(VectorCase vector, KindCodec codec) {
  final Object parsed;
  try {
    parsed = codec.parse(vector.value!);
  } on WireException catch (e) {
    return e.reason.code == vector.reason
        ? null
        : 'the conversion gave ${e.reason.code}, expected ${vector.reason}';
  }
  if (codec.hasMsgPack) {
    final msgPack = codec.toMsgPack(parsed);
    if (msgPack.reason.code != vector.reason) {
      return 'msgpack write gave ${msgPack.reason.code}, expected ${vector.reason}';
    }
  }
  final json = codec.toJson(parsed);
  return json.reason.code == vector.reason
      ? null
      : 'json write gave ${json.reason.code}, expected ${vector.reason}';
}

DecimalRounding _mode(VectorCase vector) =>
    DecimalRounding.values.singleWhere((m) => m.vectorName == vector.mode);

String _describe(DecimalDatum d) =>
    '${d.negative ? '-' : ''}${d.coefficient}e${d.exponent}';

DecimalDatum _datumOfDecimal128(Decimal128 value) => (
  negative: value.isNegative,
  coefficient: value.coefficient,
  exponent: value.exponent,
);

String? _executeArithmetic(VectorCase vector) {
  final operands = vector.operands!;
  DecimalDatum result;
  try {
    result = _arithmetic(vector, operands);
  } on WireException catch (e) {
    if (vector.expect != 'write-refuse') {
      return '${vector.op} refused with ${e.reason.code}';
    }
    return e.reason.code == vector.reason
        ? null
        : '${vector.op} gave ${e.reason.code}, expected ${vector.reason}';
  }
  if (vector.expect == 'write-refuse') {
    return '${vector.op} gave ${_describe(result)}, expected the refusal ${vector.reason}';
  }
  final expected = vector.result!;
  if (vector.op == 'compare') {
    return result.exponent == int.parse(expected['int']! as String)
        ? null
        : 'compare gave ${result.exponent}';
  }
  final want = decimalDatum(expected);
  return result.negative == want.negative &&
          result.coefficient == want.coefficient &&
          result.exponent == want.exponent
      ? null
      : '${vector.op} gave ${_describe(result)}, expected ${_describe(want)}';
}

/// The datum an operation gives. For `compare` the datum field `exponent` carries the -1, 0 or 1.
DecimalDatum _arithmetic(
  VectorCase vector,
  List<Map<String, Object?>> operands,
) {
  Decimal128 operand(int index) => decimal128Of(operands[index]);
  switch (vector.op) {
    case 'add':
      return _datumOfDecimal128(operand(0).addExact(operand(1)));
    case 'subtract':
      return _datumOfDecimal128(operand(0).subtractExact(operand(1)));
    case 'multiply':
      return _datumOfDecimal128(operand(0).multiplyExact(operand(1)));
    case 'divide':
      return _datumOfDecimal128(
        operand(0).divide(operand(1), operand(2), _mode(vector)),
      );
    case 'quantize':
      return _datumOfDecimal128(operand(0).quantize(operand(1), _mode(vector)));
    case 'round':
      return _datumOfDecimal128(
        operand(0)
            .round(int.parse(operands[1]['int']! as String), _mode(vector)),
      );
    case 'compare':
      return (
        negative: false,
        coefficient: BigInt.zero,
        exponent: operand(0).compareTo(operand(1)),
      );
    case 'convert':
      return _convert(vector, operands[0]);
    default:
      throw FormatException('unknown operation ${vector.op}');
  }
}

DecimalDatum _convert(VectorCase vector, Map<String, Object?> operand) {
  switch ((vector.from, vector.to)) {
    case ('decimal128', 'decimal64'):
      final value = decimal128Of(operand).toDecimal64();
      return (
        negative: value.isNegative,
        coefficient: value.coefficient,
        exponent: value.exponent,
      );
    case ('decimal128', 'decimal32'):
      final value = decimal128Of(operand).toDecimal32();
      return (
        negative: value.isNegative,
        coefficient: value.coefficient,
        exponent: value.exponent,
      );
    case ('decimal64', 'decimal128'):
      final d = decimalDatum(operand);
      return _datumOfDecimal128(
        Decimal64.fromDatum(
          negative: d.negative,
          coefficient: d.coefficient,
          exponent: d.exponent,
        ).toDecimal128(),
      );
    case ('decimal32', 'decimal128'):
      final d = decimalDatum(operand);
      return _datumOfDecimal128(
        Decimal32.fromDatum(
          negative: d.negative,
          coefficient: d.coefficient,
          exponent: d.exponent,
        ).toDecimal128(),
      );
    case ('int128', 'decimal128'):
      return _datumOfDecimal128(
        Decimal128.fromInt128(Int128.fromBigInt(_bigInt(operand))),
      );
    case ('uint64', 'decimal128'):
      return _datumOfDecimal128(
        Decimal128.fromUint64(Uint64.fromBigInt(_bigInt(operand))),
      );
    default:
      throw FormatException(
        'unknown conversion ${vector.from} to ${vector.to}',
      );
  }
}

BigInt _bigInt(Map<String, Object?> operand) =>
    BigInt.parse(operand['int']! as String);
