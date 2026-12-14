// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
// OT-WIRE-420 to 422: a `uri` is the text of an absolute URI with an authority, read and written as it is. The
// shared vectors (`wire.json`, `uri.*`) prove the codecs; this file proves what they leave to the Dart type:
// that the text is kept beside a normalizing `Uri`, that equality is the equality of the text, the order of the
// faults of one token, the bound, and that `Uri.parse` builds every text of the grammar.
/// The VM and dart2wasm are the supported targets (design lock D4); dart2js is unsupported for 1.0.
@TestOn('vm || wasm')
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:open_transport/open_transport.dart';
import 'package:test/test.dart';

Uint8List _msgPack(UriValue value) {
  final writer = MessagePackWriter()..writeUri(value);
  return writer.toBytes();
}

Uint8List _json(UriValue value) {
  final writer = JsonWriter()..writeUri(value);
  return writer.toBytes();
}

/// The `str` header of [length] bytes in its shortest form, then [payload].
Uint8List _str(int length, List<int> payload) {
  final header = length < 32
      ? [0xa0 + length]
      : length < 256
      ? [0xd9, length]
      : length < 65536
      ? [0xda, length >> 8, length & 0xff]
      : [
          0xdb,
          length >> 24,
          length >> 16 & 0xff,
          length >> 8 & 0xff,
          length & 0xff,
        ];
  return Uint8List.fromList([...header, ...payload]);
}

({UriValue? value, WireReason reason}) _readMsgPack(Uint8List bytes) {
  final reader = MessagePackReader(bytes);
  final value = reader.readUri();
  return (
    value: value,
    reason: value == null ? reader.reason : reader.finish(),
  );
}

({UriValue? value, WireReason reason}) _readJson(List<int> bytes) {
  final reader = JsonReader(Uint8List.fromList(bytes));
  final value = reader.readUri();
  return (
    value: value,
    reason: value == null ? reader.reason : reader.finish(),
  );
}

WireReason _parseReason(String text) {
  try {
    UriValue.parse(text);
  } on WireException catch (e) {
    return e.reason;
  }
  return WireReason.none;
}

/// The bound of a `uri` text in bytes (OT-WIRE-421).
const int _bound = 8192;

void main() {
  group('the text is the value', () {
    // `Uri.parse` lower-cases the scheme and the host, drops a default port and decodes `%7e`.
    const normalizing = [
      'HTTP://EXAMPLE.com/a%7e',
      'http://[2001:DB8::1]:80/',
      'https://example.com:443/',
      'http://a/%7E',
    ];

    for (final text in normalizing) {
      test('$text is written as it was read, on both wires', () {
        final value = UriValue.parse(text);
        expect(
          value.uri.toString(),
          isNot(text),
          reason: 'the test needs a text that Uri.parse normalizes',
        );
        expect(value.text, text);
        expect(value.toString(), text);

        final packed = _msgPack(value);
        expect(packed, [
          ...(text.length < 32 ? [0xa0 + text.length] : [0xd9, text.length]),
          ...ascii.encode(text),
        ]);
        final fromPacked = _readMsgPack(packed);
        expect(fromPacked.reason, WireReason.none);
        expect(fromPacked.value!.text, text);
        expect(_msgPack(fromPacked.value!), packed);

        final json = _json(value);
        expect(utf8.decode(json), '"$text"');
        final fromJson = _readJson(json);
        expect(fromJson.reason, WireReason.none);
        expect(fromJson.value!.text, text);
        expect(_json(fromJson.value!), json);
      });
    }

    test(
      'two texts that RFC 3986 section 6 calls equivalent are two values',
      () {
        const pairs = [
          ('HTTP://Example.com', 'http://example.com'),
          ('http://a/%7e', 'http://a/~'),
          ('http://a/%7E', 'http://a/%7e'),
          ('https://example.com', 'https://example.com/'),
          ('http://a:80/', 'http://a/'),
        ];
        for (final (first, second) in pairs) {
          final a = UriValue.parse(first);
          final b = UriValue.parse(second);
          expect(a, isNot(b), reason: '$first and $second');
          expect(a.hashCode == b.hashCode, isFalse);
        }
        expect(UriValue.parse('ab://b'), UriValue.parse('ab://b'));
        expect(
          UriValue.parse('ab://b').hashCode,
          UriValue.parse('ab://b').hashCode,
        );
      },
    );

    test(
      'the Uri of a value is the parse of its text and is not the value',
      () {
        final value = UriValue.parse('HTTP://EXAMPLE.com:8080/a%7e?q=1#f');
        expect(value.uri.scheme, 'http');
        expect(value.uri.host, 'example.com');
        expect(value.uri.port, 8080);
        expect(value.uri.query, 'q=1');
        expect(value.uri.fragment, 'f');
        expect(value.text, 'HTTP://EXAMPLE.com:8080/a%7e?q=1#f');
      },
    );
  });

  group('what the check accepts and refuses is of syntax only', () {
    // OT-WIRE-420: a consumer allow-lists the scheme and the host after its own parse.
    const accepted = [
      'javascript://example.com/%0aalert(1)',
      'http://127.1/',
      'http://0x7f.1/',
      'http://0/',
      'http://4294967296/',
      'http://a//b',
      'http://a/x/%2e%2e/admin',
      'http://a/x/./y',
      'http://[::ffff:192.0.2.1]/',
      'http://a/%00%0d%0a',
      'ssh://example.com:2/r.git',
      'ab://b',
    ];
    for (final text in accepted) {
      test('accepts $text', () {
        expect(UriValue.parse(text).text, text);
      });
    }

    const refused = [
      'http://u@a/',
      'https://good.example@evil.example/',
      'javascript:void(0)',
      'mailto:a@b',
      'urn:isbn:1',
      '/a/b',
      '//example.com/a',
      'http:/a/b',
      'http:///',
      'a://b',
      'file://example.com/p',
      'FILE://h',
      'Data://h',
      'http://example.com:/',
      'http://a:65536/',
      'http://a_b/',
      'http://a%41/',
      'http://[v1.x]/',
      'http://[::1',
      'http://a/a b',
      'http://a/é',
      'http://a/%4',
    ];
    for (final text in refused) {
      test('refuses $text as non-canonical-text', () {
        expect(_parseReason(text), WireReason.nonCanonicalText);
      });
    }
  });

  group('the faults of one token are judged in the order of OT-WIRE-421', () {
    final longText = 'ab://b/${'a' * (_bound - 7)}';
    final overLongText = '${longText}a';

    test('a text of 8,192 bytes is accepted and one of 8,193 is too long', () {
      expect(utf8.encode(longText), hasLength(8192));
      final value = UriValue.parse(longText);
      expect(_readMsgPack(_msgPack(value)).value, value);
      expect(_readJson(_json(value)).value, value);

      expect(_parseReason(overLongText), WireReason.tooLong);
      final msgPack = _readMsgPack(_str(8193, ascii.encode(overLongText)));
      expect(msgPack.value, isNull);
      expect(msgPack.reason, WireReason.tooLong);
      final json = _readJson(utf8.encode('"$overLongText"'));
      expect(json.value, isNull);
      expect(json.reason, WireReason.tooLong);
    });

    test('MessagePack: too-long is judged on the declared length, before UTF-8 and the grammar', () {
      // 9,000 bytes that are neither UTF-8 nor a grammar text.
      expect(
        _readMsgPack(_str(9000, List.filled(9000, 0xff))).reason,
        WireReason.tooLong,
      );
      // The same with a space: the bound first, then the grammar.
      expect(
        _readMsgPack(_str(9000, List.filled(9000, 0x20))).reason,
        WireReason.tooLong,
      );
    });

    test('MessagePack: a header that declares more bytes than are left is under-read, and a longer header than needed is not-shortest', () {
      expect(
        _readMsgPack(_str(9000, List.filled(8, 0x61))).reason,
        WireReason.underRead,
      );
      expect(
        _readMsgPack(Uint8List.fromList([0xd9, 0x03, 0x61, 0x62, 0x63])).reason,
        WireReason.nonShortest,
      );
    });

    test('MessagePack: invalid UTF-8 within the bound is invalid-utf8, then the grammar', () {
      expect(
        _readMsgPack(_str(8, [...ascii.encode('ab://b/'), 0xff])).reason,
        WireReason.invalidUtf8,
      );
      expect(
        _readMsgPack(_str(8, ascii.encode('ab://b/ '))).reason,
        WireReason.nonCanonicalText,
      );
    });

    test('JSON: the first fault in the bytes, then an escape, then too-long, then the grammar', () {
      final body = 'a' * 9000;
      // 9,000 bytes with invalid UTF-8 at the last byte.
      expect(
        _readJson([0x22, ...ascii.encode('ab://b/$body'), 0xff, 0x22]).reason,
        WireReason.invalidUtf8,
      );
      // An escape wins over the bound: it is judged before the length.
      expect(
        _readJson(utf8.encode('"ab://b/$body\\n"')).reason,
        WireReason.nonCanonicalText,
      );
      // An escape that OT-WIRE-022 never writes, and one it does, are both non-canonical here.
      expect(
        _readJson(utf8.encode(r'"ab:\/\/b"')).reason,
        WireReason.nonCanonicalText,
      );
      expect(
        _readJson(utf8.encode(r'"ab:\u002f/b"')).reason,
        WireReason.nonCanonicalText,
      );
      expect(
        _readJson(utf8.encode(r'"ab://b/\"x"')).reason,
        WireReason.nonCanonicalText,
      );
      // A raw control character is syntax, as for every string.
      expect(_readJson([0x22, 0x61, 0x0a, 0x22]).reason, WireReason.syntax);
      // Only too long.
      expect(
        _readJson(utf8.encode('"ab://b/$body"')).reason,
        WireReason.tooLong,
      );
      // Only outside the grammar.
      expect(
        _readJson(utf8.encode('"/a/b"')).reason,
        WireReason.nonCanonicalText,
      );
      expect(_readJson(utf8.encode('""')).reason, WireReason.nonCanonicalText);
    });

    test('a token that is not a string is wrong-type, and null is null-not-allowed', () {
      expect(
        _readMsgPack(Uint8List.fromList([0x01])).reason,
        WireReason.wrongType,
      );
      expect(
        _readMsgPack(Uint8List.fromList([0xc4, 0x01, 0x61])).reason,
        WireReason.wrongType,
      );
      expect(
        _readMsgPack(Uint8List.fromList([0xc0])).reason,
        WireReason.nullNotAllowed,
      );
      expect(_readJson(utf8.encode('1')).reason, WireReason.wrongType);
      expect(_readJson(utf8.encode('null')).reason, WireReason.nullNotAllowed);
    });

    test('a writer refuses the texts a reader refuses, in the same order, where the value is built', () {
      expect(_parseReason('a\ud800'), WireReason.unpairedSurrogate);
      expect(_parseReason('\ud800${' ' * 9000}'), WireReason.unpairedSurrogate);
      expect(_parseReason('é' * 5000), WireReason.tooLong);
      expect(_parseReason('é'), WireReason.nonCanonicalText);
      expect(_parseReason(''), WireReason.nonCanonicalText);
    });

    test('a refusal does not carry the text: a user name or a token never reaches a message', () {
      const secret = 'S3cretPassw0rd';
      for (final text in [
        'https://svc:$secret@api.example/',
        'https://api.example/a b?access_token=$secret',
      ]) {
        try {
          UriValue.parse(text);
          fail('$text was accepted');
        } on WireException catch (e) {
          expect(e.message, isNot(contains(secret)));
          expect(e.toString(), isNot(contains(secret)));
        }
      }
    });
  });

  group('Uri.parse builds every text of the grammar (OT-WIRE-422)', () {
    // The tripwire of `tools/UriHoldCheck` on this SDK: a text the grammar accepts that `Uri.parse` refuses is a
    // defect to report against the specification, never a reason to refuse it here with another reason.
    final schemes = [
      'http',
      'HTTPS',
      'ws',
      'wss',
      'ftp',
      'gopher',
      'telnet',
      'nntp',
      'ldap',
      'ssh',
      'javascript',
      'blob',
      'jar',
      'resource',
      'view-source',
      'a+b',
      'A.b-c0',
      'ab',
      'x' * 64,
    ];
    final hosts = [
      'example',
      'a',
      '127.1',
      '0x7f.1',
      '0',
      '4294967296',
      '999.999.999.999',
      '1.2.3.4',
      'a-b.c-d',
      '${'a' * 63}.b',
      ['a' * 63, 'b' * 63, 'c' * 63, 'd' * 61].join('.'),
      '[2001:db8:0:0:0:0:0:1]',
      '[2::]',
      '[1::]',
      '[::ffff:192.0.2.1]',
      '[1:2:3:4:5:6:7:8]',
      '[1:2:3:4:5:6:1.2.3.4]',
      '[2001:DB8::1]',
      '[1::2:3:4:5:6:7]',
    ];
    final ports = [
      '',
      ':0',
      ':80',
      ':00080',
      ':65535',
      ':${'0' * 3000}7',
      ':${'0' * 9}',
    ];
    final paths = [
      '',
      '/',
      '/a/b',
      '//b',
      '/x/%2e%2e/y',
      '/x/./y',
      '/%7e%7E',
      "/!\$&'()*+,;=:@-._~",
      '/%00%0d%0a',
      '/%C3%A9',
    ];
    final tails = ['', '?', '?q=1&r=%2F', '#', '#top', '?a/b?c#d/e?f', '#%41'];

    test('every combination parses and keeps its text', () {
      var count = 0;
      for (final scheme in schemes) {
        for (final host in hosts) {
          for (final port in ports) {
            for (final path in paths) {
              for (final tail in tails) {
                final text = '$scheme://$host$port$path$tail';
                if (utf8.encode(text).length > 8192) {
                  continue;
                }
                final UriValue value;
                try {
                  value = UriValue.parse(text);
                } on WireException catch (e) {
                  fail('$text: the grammar refused it with ${e.reason.code}');
                } on FormatException catch (e) {
                  fail('$text: Uri.parse refused a text of the grammar: $e');
                }
                if (value.text != text ||
                    value.uri.scheme != scheme.toLowerCase()) {
                  fail('$text: the value holds ${value.text} and ${value.uri}');
                }
                count++;
              }
            }
          }
        }
      }
      expect(count, greaterThan(100000));
    });
  });
}
