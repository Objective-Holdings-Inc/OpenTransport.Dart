import 'dart:math';
import 'dart:typed_data';

import 'package:open_transport/open_transport.dart';
import 'package:open_transport_uuid_value/open_transport_uuid_value.dart';
import 'package:test/test.dart';
import 'package:uuid/uuid_value.dart';

void main() {
  test('the two conversions are inverse and keep the wire bytes', () {
    final random = Random(3);
    for (var i = 0; i < 5000; i++) {
      final bytes = Uint8List.fromList([
        for (var j = 0; j < 16; j++) random.nextInt(256),
      ]);
      final wire = WireUuid.fromBytes(bytes);
      final value = wire.toUuidValue();
      expect(value, UuidValue.fromByteList(bytes));
      expect(value.uuid, wire.toString());
      expect(value.toWireUuid(), wire);
      final writer = MessagePackWriter()..writeUuid(value.toWireUuid());
      expect(writer.toBytes().sublist(2), bytes);
    }
  });

  test('a UuidValue that is not the canonical lowercase text is refused, never normalised', () {
    for (final text in [
      '123E4567-E89B-42D3-A456-426614174000',
      '{123e4567-e89b-42d3-a456-426614174000}',
      '123e4567e89b42d3a456426614174000',
      'urn:uuid:123e4567-e89b-42d3-a456-426614174000',
    ]) {
      expect(
        UuidValue.raw(text).toWireUuid,
        throwsA(isA<WireException>()),
        reason: text,
      );
    }
    // UuidValue.fromString lowercases, which is its own rule: the result is canonical.
    expect(
      UuidValue.fromString('123E4567-E89B-42D3-A456-426614174000')
          .toWireUuid()
          .toString(),
      '123e4567-e89b-42d3-a456-426614174000',
    );
  });
}
