// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
// OT-WIRE-402 to 405: bytes are `bin` and padded base64, uuids are fixext 16 code 0x11 and lowercase
// canonical text. `dart:convert` is used here only as an independent oracle.
/// The VM and dart2wasm are the supported targets (design lock D4); dart2js is unsupported for 1.0.
/// Chrome proves the wrong-value guard `ensureExactIntegers` in `dart2js_refusal_test.dart`.
@TestOn('vm || wasm')
library;

import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:open_transport/open_transport.dart';
import 'package:test/test.dart';
import 'package:uuid/uuid_value.dart';

import 'support/kind_codecs.dart';

Uint8List _jsonBytes(Uint8List value) {
  final writer = JsonWriter()..writeBytes(value);
  return writer.toBytes();
}

({Uint8List? value, WireReason reason}) _readJsonBytes(List<int> text) {
  final reader = JsonReader(Uint8List.fromList(text));
  final value = reader.readBytes();
  return (
    value: value != null && reader.finish() == WireReason.none ? value : null,
    reason: reader.reason,
  );
}

({UuidValue? value, WireReason reason}) _readJsonUuid(String text) {
  final reader = JsonReader(Uint8List.fromList(utf8.encode(text)));
  final value = reader.readUuid();
  return (
    value: value != null && reader.finish() == WireReason.none ? value : null,
    reason: reader.reason,
  );
}

final RegExp _canonicalUuid = RegExp(
  r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
);

void main() {
  test('bytes: JSON is the oracle base64 and round trips for every length', () {
    final random = Random(11);
    for (var length = 0; length < 400; length++) {
      final value = Uint8List.fromList([
        for (var i = 0; i < length; i++) random.nextInt(256),
      ]);
      final json = _jsonBytes(value);
      expect(utf8.decode(json), '"${base64.encode(value)}"');
      final read = _readJsonBytes(json);
      expect(bytesToHex(read.value!), bytesToHex(value));
      final msgPack = (MessagePackWriter()..writeBytes(value)).toBytes();
      final reader = MessagePackReader(msgPack);
      expect(bytesToHex(reader.readBytes()!), bytesToHex(value));
      expect(reader.finish(), WireReason.none);
    }
  });

  test('bytes: a text is accepted exactly when it is the canonical base64 of its bytes', () {
    final random = Random(12);
    const alphabet =
        'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/=-_ ';
    var accepted = 0;
    for (var i = 0; i < 200000; i++) {
      final length = random.nextInt(9);
      final text = String.fromCharCodes([
        for (var j = 0; j < length; j++)
          alphabet.codeUnitAt(random.nextInt(i.isEven ? 66 : alphabet.length)),
      ]);
      bool canonical;
      try {
        canonical = base64.encode(base64.decode(text)) == text;
      } on FormatException {
        canonical = false;
      }
      final read = _readJsonBytes(utf8.encode('"$text"'));
      expect(read.value != null, canonical, reason: '"$text"');
      if (read.value == null) {
        expect(read.reason, WireReason.nonCanonicalText, reason: '"$text"');
      } else {
        accepted++;
      }
    }
    expect(accepted, greaterThan(100));
  });

  test('bytes: each refusal of OT-WIRE-403 and OT-WIRE-402', () {
    expect(_readJsonBytes(utf8.encode('"QQ=="')).value, isNotNull);
    for (final text in [
      '"QQ"',
      '"QQ="',
      '"QR=="',
      '"QQ==QQ=="',
      '"=QQQ"',
      '"Q==="',
      '"-_8="',
      '"QQ =="',
      '"QQ==\\n"',
    ]) {
      expect(
        _readJsonBytes(utf8.encode(text)).reason,
        WireReason.nonCanonicalText,
        reason: text,
      );
    }
    // A JSON bytes value is a string: an array of integers is another type.
    expect(_readJsonBytes(utf8.encode('[65]')).reason, WireReason.wrongType);
    expect(_readJsonBytes(utf8.encode('65')).reason, WireReason.wrongType);
    // On MessagePack a str and an array of integers are another type.
    for (final body in [
      [0xa1, 0x41],
      [0x91, 0x41],
      [0x01],
    ]) {
      final reader = MessagePackReader(Uint8List.fromList(body));
      expect(reader.readBytes(), isNull);
      expect(reader.reason, WireReason.wrongType);
    }
  });

  test('bytes: the bin header is the shortest at every boundary', () {
    for (final length in [0, 1, 255, 256, 65535, 65536, 70000]) {
      final value = Uint8List(length);
      final written = (MessagePackWriter()..writeBytes(value)).toBytes();
      final header = length <= 255 ? 2 : (length <= 65535 ? 3 : 5);
      expect(written.length, length + header, reason: 'length $length');
      expect(
        written[0],
        length <= 255 ? 0xc4 : (length <= 65535 ? 0xc5 : 0xc6),
      );
      expect(MessagePackReader(written).readBytes()!.length, length);
    }
  });

  test('uuid: MessagePack is fixext 16 code 0x11 in RFC 9562 order, JSON is lowercase text', () {
    final random = Random(13);
    for (var i = 0; i < 20000; i++) {
      final bytes = Uint8List.fromList([
        for (var j = 0; j < 16; j++) random.nextInt(256),
      ]);
      final value = UuidValue.fromByteList(bytes);
      final text = bytesToHex(bytes);
      final canonical =
          '${text.substring(0, 8)}-${text.substring(8, 12)}-${text.substring(12, 16)}-${text.substring(16, 20)}-${text.substring(20)}';
      expect(value.uuid, canonical);
      final msgPackWriter = MessagePackWriter();
      expect(msgPackWriter.writeUuid(value), WireReason.none);
      final msgPack = msgPackWriter.toBytes();
      expect(bytesToHex(msgPack), 'd811$text');
      final reader = MessagePackReader(msgPack);
      expect(reader.readUuid(), value);
      expect(reader.finish(), WireReason.none);
      final jsonWriter = JsonWriter();
      expect(jsonWriter.writeUuid(value), WireReason.none);
      expect(utf8.decode(jsonWriter.toBytes()), '"$canonical"');
      expect(_readJsonUuid('"$canonical"').value, value);
    }
  });

  test(
    'uuid: a text is accepted exactly when it is the lowercase canonical form',
    () {
      final random = Random(14);
      const alphabet = '0123456789abcdefABCDEF-{}: urn';
      var accepted = 0;
      for (var i = 0; i < 100000; i++) {
        final base = StringBuffer();
        for (final group in [8, 4, 4, 4, 12]) {
          if (base.isNotEmpty) {
            base.write('-');
          }
          for (var j = 0; j < group; j++) {
            base.write('0123456789abcdef'[random.nextInt(16)]);
          }
        }
        var text = base.toString();
        // Mutate one position in two of three inputs.
        if (i % 3 != 0) {
          final at = random.nextInt(text.length);
          text =
              text.substring(0, at) +
              alphabet[random.nextInt(alphabet.length)] +
              text.substring(at + 1);
        }
        final read = _readJsonUuid('"$text"');
        expect(read.value != null, _canonicalUuid.hasMatch(text), reason: text);
        if (read.value == null) {
          expect(read.reason, WireReason.nonCanonicalText, reason: text);
        } else {
          accepted++;
          expect(read.value!.uuid, text);
        }
      }
      expect(accepted, greaterThan(1000));
      for (final text in [
        '123E4567-E89B-42D3-A456-426614174000',
        '{123e4567-e89b-42d3-a456-426614174000}',
        '123e4567e89b42d3a456426614174000',
        'urn:uuid:123e4567-e89b-42d3-a456-426614174000',
        '123e4567-e89b-42d3-a456-42661417400',
        '123e4567-e89b-42d3-a456-4266141740000',
        '123e4567-e89b-42d3-a456-42661417400\\u0030',
      ]) {
        final read = _readJsonUuid('"$text"');
        expect(read.value, isNull, reason: text);
        expect(read.reason, WireReason.nonCanonicalText, reason: text);
      }
    },
  );

  test('uuid: the MessagePack refusals pick the reason the header decides', () {
    WireReason read(String hex) {
      final reader = MessagePackReader(hexToBytes(hex));
      final value = reader.readUuid();
      return value == null ? reader.reason : reader.finish();
    }

    const zeros = '00000000000000000000000000000000';
    expect(read('d811$zeros'), WireReason.none);
    expect(read('d812$zeros'), WireReason.extMismatch);
    expect(read('d810$zeros'), WireReason.extMismatch);
    expect(read('d8ff$zeros'), WireReason.extMismatch);
    expect(read('d71100000000000000'), WireReason.length);
    expect(read('d611${zeros.substring(0, 8)}'), WireReason.length);
    expect(read('d5110000'), WireReason.length);
    expect(read('d41100'), WireReason.extMismatch);
    expect(read('c70f11$zeros'), WireReason.extMismatch);
    expect(read('d8${'11'}${zeros.substring(2)}'), WireReason.underRead);
    expect(
      read(
        'd92431323365343536372d653839622d343264332d613435362d343236363134313734303030',
      ),
      WireReason.wrongType,
    );
    expect(read('c0'), WireReason.nullNotAllowed);
    expect(read('c1'), WireReason.syntax);
    expect(read(''), WireReason.underRead);
    expect(read('d811${zeros}00'), WireReason.trailingBytes);
  });

  test('uuid: the writer writes the canonical form from the 128 bits however the value was built', () {
    const canonical = '123e4567-e89b-42d3-a456-426614174000';
    final built = [
      UuidValue.fromString(canonical),
      UuidValue.fromString(canonical.toUpperCase()),
      // UuidValue.raw takes the text as it is: uppercase is a valid uuid text there
      UuidValue.raw(canonical.toUpperCase()),
      UuidValue.fromByteList(hexToBytes(canonical.replaceAll('-', ''))),
      const UuidValue.raw('123E4567-e89b-42D3-a456-426614174000'),
    ];
    for (final value in built) {
      final msgPack = MessagePackWriter();
      expect(msgPack.writeUuid(value), WireReason.none);
      expect(
        bytesToHex(msgPack.toBytes()),
        'd811123e4567e89b42d3a456426614174000',
      );
      final json = JsonWriter();
      expect(json.writeUuid(value), WireReason.none);
      expect(utf8.decode(json.toBytes()), '"$canonical"');
    }
    // A value whose text is no uuid is refused and nothing is written; it is never repaired.
    for (final text in [
      '{123e4567-e89b-42d3-a456-426614174000}',
      '123e4567e89b42d3a456426614174000',
      'urn:uuid:123e4567-e89b-42d3-a456-426614174000',
      '123e4567-e89b-42d3-a456-42661417400',
      '123e4567-e89b-42d3-a456-4266141740000',
      '123e4567-e89b-42d3-a456-42661417400g',
      '123e4567_e89b-42d3-a456-426614174000',
      '',
    ]) {
      final msgPack = MessagePackWriter();
      expect(
        msgPack.writeUuid(UuidValue.raw(text)),
        WireReason.nonCanonicalText,
      );
      expect(msgPack.length, 0);
      final json = JsonWriter();
      expect(json.writeUuid(UuidValue.raw(text)), WireReason.nonCanonicalText);
      expect(json.length, 0);
    }
  });

  test('uuid: a value read is equal to, and hashes like, the value built from its canonical text', () {
    const canonical = '80000000-0000-0000-0000-00000000000a';
    final read = MessagePackReader(
      hexToBytes('d8118000000000000000000000000000000a'),
    ).readUuid();
    expect(read, UuidValue.fromString(canonical));
    expect(read.hashCode, UuidValue.fromString(canonical).hashCode);
    expect(
      read,
      UuidValue.fromByteList(hexToBytes(canonical.replaceAll('-', ''))),
    );
    expect(_readJsonUuid('"$canonical"').value, read);
  });

  test(
    'uuid: the order of the 16 bytes is the order of the canonical texts',
    () {
      // OT-WIRE-513: a key is compared by its bytes on both wires, and the text order is the same order.
      final random = Random(15);
      int byBytes(Uint8List a, Uint8List b) {
        for (var i = 0; i < 16; i++) {
          if (a[i] != b[i]) {
            return a[i] < b[i] ? -1 : 1;
          }
        }
        return 0;
      }

      Uint8List randomBytes() => Uint8List.fromList([
        for (var j = 0; j < 16; j++)
          // many equal prefixes and bytes at both ends of the range
          random.nextInt(4) == 0
              ? random.nextInt(256)
              : [0, 0x7f, 0x80, 0xff][random.nextInt(4)],
      ]);
      for (var i = 0; i < 50000; i++) {
        final a = randomBytes();
        final b = randomBytes();
        expect(
          UuidValue.fromByteList(a).uuid
              .compareTo(UuidValue.fromByteList(b).uuid)
              .sign,
          byBytes(a, b),
        );
      }
    },
  );
}
