// The Huffman code table below is transcribed from RFC 7541, Appendix B.
// Copyright (c) 2015 IETF Trust and the persons identified as the document authors. All rights reserved.
// Code Components of an RFC are licensed under the BSD License of the IETF Trust's Legal Provisions; the
// text is in THIRD-PARTY-NOTICES.md.

import 'dart:convert';
import 'dart:typed_data';

/// An HPACK decoding error (RFC 7541).
final class HpackException implements Exception {
  /// Creates an HPACK decoding error with [message].
  const HpackException(this.message);

  /// The error description.
  final String message;

  @override
  String toString() => 'HpackException: $message';
}

/// Minimal HPACK encoder (RFC 7541 section 6.2.2: literal header field without indexing).
abstract final class HpackEncoder {
  /// Encodes [headers] as an HPACK header block without using the dynamic table.
  static Uint8List encode(List<(String, String)> headers) {
    final out = BytesBuilder(copy: false);
    for (final (name, value) in headers) {
      out.addByte(0x00); // Literal Header Field without Indexing — New Name
      final nameBytes = latin1.encode(name);
      _writeInt(out, nameBytes.length, 7, 0x00);
      out.add(nameBytes);
      final valueBytes = latin1.encode(value);
      _writeInt(out, valueBytes.length, 7, 0x00);
      out.add(valueBytes);
    }
    return out.takeBytes();
  }

  static void _writeInt(BytesBuilder out, int value, int prefixBits, int mask) {
    final maxPrefix = (1 << prefixBits) - 1;
    if (value < maxPrefix) {
      out.addByte(mask | value);
      return;
    }
    out.addByte(mask | maxPrefix);
    var rem = value - maxPrefix;
    while (rem >= 128) {
      out.addByte((rem & 0x7F) | 0x80);
      rem >>= 7;
    }
    out.addByte(rem);
  }
}

/// Full RFC 7541 HPACK decoder for HTTP/2 response header blocks.
final class HpackDecoder {
  /// Creates a decoder whose dynamic table size limit starts at [maxTableSize] bytes (default 4096).
  HpackDecoder({int maxTableSize = 4096})
    : _protocolMaxTableSize = maxTableSize,
      _maxTableSize = maxTableSize;

  final int _protocolMaxTableSize;
  int _maxTableSize;
  int _currentTableSize = 0;
  final List<(String, String, int)> _dynamicTable = [];

  /// Decodes one complete HPACK header block into `(name, value)` pairs in wire order.
  ///
  /// Strings are decoded as Latin-1 (1 byte per code unit) so wire byte lengths are preserved
  /// without UTF-8 fallback or BOM stripping.
  List<(String, String)> decode(Uint8List block) {
    final headers = <(String, String)>[];
    var offset = 0;
    var allowTableSizeUpdate = true;

    while (offset < block.length) {
      final first = block[offset];
      if ((first & 0x80) != 0) {
        // Indexed Header Field (RFC 7541 section 6.1)
        allowTableSizeUpdate = false;
        final (index, next) = _readInt(block, offset, 7);
        offset = next;
        if (index == 0) {
          throw const HpackException('indexed header field has index 0');
        }
        headers.add(_lookup(index));
      } else if ((first & 0x40) != 0) {
        // Literal Header Field with Incremental Indexing (RFC 7541 section 6.2.1)
        allowTableSizeUpdate = false;
        final (nameIndex, afterIdx) = _readInt(block, offset, 6);
        offset = afterIdx;
        final String name;
        final int nameLen;
        if (nameIndex == 0) {
          (name, nameLen, offset) = _readString(block, offset);
        } else {
          name = _lookup(nameIndex).$1;
          nameLen = name.length;
        }
        final String value;
        final int valueLen;
        (value, valueLen, offset) = _readString(block, offset);
        headers.add((name, value));
        _insertDynamic(name, value, nameLen + valueLen + 32);
      } else if ((first & 0x20) != 0) {
        // Dynamic Table Size Update (RFC 7541 section 6.3)
        if (!allowTableSizeUpdate) {
          throw const HpackException(
            'dynamic table size update must appear at the start of a header block',
          );
        }
        final (newSize, next) = _readInt(block, offset, 5);
        offset = next;
        if (newSize > _protocolMaxTableSize) {
          throw const HpackException(
            'dynamic table size update exceeds SETTINGS_HEADER_TABLE_SIZE',
          );
        }
        _maxTableSize = newSize;
        _evictToFit();
      } else {
        // Literal Header Field without Indexing (0000xxxx) or Never Indexed (0001xxxx)
        allowTableSizeUpdate = false;
        final (nameIndex, afterIdx) = _readInt(block, offset, 4);
        offset = afterIdx;
        final String name;
        if (nameIndex == 0) {
          (name, _, offset) = _readString(block, offset);
        } else {
          name = _lookup(nameIndex).$1;
        }
        final String value;
        (value, _, offset) = _readString(block, offset);
        headers.add((name, value));
      }
    }
    return headers;
  }

  (String, String) _lookup(int index) {
    if (index < 1) {
      throw const HpackException('HPACK table index out of range');
    }
    if (index <= _staticTable.length) {
      return _staticTable[index - 1];
    }
    final dynIndex = index - _staticTable.length - 1;
    if (dynIndex >= _dynamicTable.length) {
      throw const HpackException('HPACK dynamic table index out of range');
    }
    final entry = _dynamicTable[dynIndex];
    return (entry.$1, entry.$2);
  }

  void _insertDynamic(String name, String value, int entrySize) {
    if (entrySize > _maxTableSize) {
      _dynamicTable.clear();
      _currentTableSize = 0;
      return;
    }
    while (_currentTableSize + entrySize > _maxTableSize &&
        _dynamicTable.isNotEmpty) {
      final removed = _dynamicTable.removeLast();
      _currentTableSize -= removed.$3;
    }
    _dynamicTable.insert(0, (name, value, entrySize));
    _currentTableSize += entrySize;
  }

  void _evictToFit() {
    while (_currentTableSize > _maxTableSize && _dynamicTable.isNotEmpty) {
      final removed = _dynamicTable.removeLast();
      _currentTableSize -= removed.$3;
    }
  }

  static (int, int) _readInt(Uint8List block, int offset, int prefixBits) {
    var pos = offset;
    if (pos >= block.length) {
      throw const HpackException('truncated HPACK integer');
    }
    final maxPrefix = (1 << prefixBits) - 1;
    var value = block[pos++] & maxPrefix;
    if (value < maxPrefix) {
      return (value, pos);
    }
    var shift = 0;
    while (true) {
      if (pos >= block.length) {
        throw const HpackException('truncated HPACK integer continuation');
      }
      final b = block[pos++];
      if (shift > 28) {
        throw const HpackException('HPACK integer overflow');
      }
      value += (b & 0x7F) << shift;
      if ((b & 0x80) == 0) {
        return (value, pos);
      }
      shift += 7;
    }
  }

  static (String, int, int) _readString(Uint8List block, int offset) {
    if (offset >= block.length) {
      throw const HpackException('truncated HPACK string');
    }
    final huffman = (block[offset] & 0x80) != 0;
    final (length, start) = _readInt(block, offset, 7);
    if (length < 0 || start + length > block.length) {
      throw const HpackException('truncated HPACK string payload');
    }
    final raw = Uint8List.sublistView(block, start, start + length);
    final bytes = huffman ? _Huffman.decode(raw) : raw;
    return (latin1.decode(bytes), bytes.length, start + length);
  }
}

/// Static table of RFC 7541 Appendix A (1-indexed: entry 1 is at index 0).
const List<(String, String)> _staticTable = [
  (':authority', ''),
  (':method', 'GET'),
  (':method', 'POST'),
  (':path', '/'),
  (':path', '/index.html'),
  (':scheme', 'http'),
  (':scheme', 'https'),
  (':status', '200'),
  (':status', '204'),
  (':status', '206'),
  (':status', '304'),
  (':status', '400'),
  (':status', '404'),
  (':status', '500'),
  ('accept-charset', ''),
  ('accept-encoding', 'gzip, deflate'),
  ('accept-language', ''),
  ('accept-ranges', ''),
  ('accept', ''),
  ('access-control-allow-origin', ''),
  ('age', ''),
  ('allow', ''),
  ('authorization', ''),
  ('cache-control', ''),
  ('content-disposition', ''),
  ('content-encoding', ''),
  ('content-language', ''),
  ('content-length', ''),
  ('content-location', ''),
  ('content-range', ''),
  ('content-type', ''),
  ('cookie', ''),
  ('date', ''),
  ('etag', ''),
  ('expect', ''),
  ('expires', ''),
  ('from', ''),
  ('host', ''),
  ('if-match', ''),
  ('if-modified-since', ''),
  ('if-none-match', ''),
  ('if-range', ''),
  ('if-unmodified-since', ''),
  ('last-modified', ''),
  ('link', ''),
  ('location', ''),
  ('max-forwards', ''),
  ('proxy-authenticate', ''),
  ('proxy-authorization', ''),
  ('range', ''),
  ('referer', ''),
  ('refresh', ''),
  ('retry-after', ''),
  ('server', ''),
  ('set-cookie', ''),
  ('strict-transport-security', ''),
  ('transfer-encoding', ''),
  ('user-agent', ''),
  ('vary', ''),
  ('via', ''),
  ('www-authenticate', ''),
];

/// HPACK Huffman decoder (RFC 7541 Appendix B).
abstract final class _Huffman {
  static const int _eos = 256;

  static const List<int> _codes = [
    0xFFC00000,
    0xFFFFB000,
    0xFFFFFE20,
    0xFFFFFE30,
    0xFFFFFE40,
    0xFFFFFE50,
    0xFFFFFE60,
    0xFFFFFE70,
    0xFFFFFE80,
    0xFFFFEA00,
    0xFFFFFFF0,
    0xFFFFFE90,
    0xFFFFFEA0,
    0xFFFFFFF4,
    0xFFFFFEB0,
    0xFFFFFEC0,
    0xFFFFFED0,
    0xFFFFFEE0,
    0xFFFFFEF0,
    0xFFFFFF00,
    0xFFFFFF10,
    0xFFFFFF20,
    0xFFFFFFF8,
    0xFFFFFF30,
    0xFFFFFF40,
    0xFFFFFF50,
    0xFFFFFF60,
    0xFFFFFF70,
    0xFFFFFF80,
    0xFFFFFF90,
    0xFFFFFFA0,
    0xFFFFFFB0,
    0x50000000,
    0xFE000000,
    0xFE400000,
    0xFFA00000,
    0xFFC80000,
    0x54000000,
    0xF8000000,
    0xFF400000,
    0xFE800000,
    0xFEC00000,
    0xF9000000,
    0xFF600000,
    0xFA000000,
    0x58000000,
    0x5C000000,
    0x60000000,
    0x00000000,
    0x08000000,
    0x10000000,
    0x64000000,
    0x68000000,
    0x6C000000,
    0x70000000,
    0x74000000,
    0x78000000,
    0x7C000000,
    0xB8000000,
    0xFB000000,
    0xFFF80000,
    0x80000000,
    0xFFB00000,
    0xFF000000,
    0xFFD00000,
    0x84000000,
    0xBA000000,
    0xBC000000,
    0xBE000000,
    0xC0000000,
    0xC2000000,
    0xC4000000,
    0xC6000000,
    0xC8000000,
    0xCA000000,
    0xCC000000,
    0xCE000000,
    0xD0000000,
    0xD2000000,
    0xD4000000,
    0xD6000000,
    0xD8000000,
    0xDA000000,
    0xDC000000,
    0xDE000000,
    0xE0000000,
    0xE2000000,
    0xE4000000,
    0xFC000000,
    0xE6000000,
    0xFD000000,
    0xFFD80000,
    0xFFFE0000,
    0xFFE00000,
    0xFFF00000,
    0x88000000,
    0xFFFA0000,
    0x18000000,
    0x8C000000,
    0x20000000,
    0x90000000,
    0x28000000,
    0x94000000,
    0x98000000,
    0x9C000000,
    0x30000000,
    0xE8000000,
    0xEA000000,
    0xA0000000,
    0xA4000000,
    0xA8000000,
    0x38000000,
    0xAC000000,
    0xEC000000,
    0xB0000000,
    0x40000000,
    0x48000000,
    0xB4000000,
    0xEE000000,
    0xF0000000,
    0xF2000000,
    0xF4000000,
    0xF6000000,
    0xFFFC0000,
    0xFF800000,
    0xFFF40000,
    0xFFE80000,
    0xFFFFFFC0,
    0xFFFE6000,
    0xFFFF4800,
    0xFFFE7000,
    0xFFFE8000,
    0xFFFF4C00,
    0xFFFF5000,
    0xFFFF5400,
    0xFFFFB200,
    0xFFFF5800,
    0xFFFFB400,
    0xFFFFB600,
    0xFFFFB800,
    0xFFFFBA00,
    0xFFFFBC00,
    0xFFFFEB00,
    0xFFFFBE00,
    0xFFFFEC00,
    0xFFFFED00,
    0xFFFF5C00,
    0xFFFFC000,
    0xFFFFEE00,
    0xFFFFC200,
    0xFFFFC400,
    0xFFFFC600,
    0xFFFFC800,
    0xFFFEE000,
    0xFFFF6000,
    0xFFFFCA00,
    0xFFFF6400,
    0xFFFFCC00,
    0xFFFFCE00,
    0xFFFFEF00,
    0xFFFF6800,
    0xFFFEE800,
    0xFFFE9000,
    0xFFFF6C00,
    0xFFFF7000,
    0xFFFFD000,
    0xFFFFD200,
    0xFFFEF000,
    0xFFFFD400,
    0xFFFF7400,
    0xFFFF7800,
    0xFFFFF000,
    0xFFFEF800,
    0xFFFF7C00,
    0xFFFFD600,
    0xFFFFD800,
    0xFFFF0000,
    0xFFFF0800,
    0xFFFF8000,
    0xFFFF1000,
    0xFFFFDA00,
    0xFFFF8400,
    0xFFFFDC00,
    0xFFFFDE00,
    0xFFFEA000,
    0xFFFF8800,
    0xFFFF8C00,
    0xFFFF9000,
    0xFFFFE000,
    0xFFFF9400,
    0xFFFF9800,
    0xFFFFE200,
    0xFFFFF800,
    0xFFFFF840,
    0xFFFEB000,
    0xFFFE2000,
    0xFFFF9C00,
    0xFFFFE400,
    0xFFFFA000,
    0xFFFFF600,
    0xFFFFF880,
    0xFFFFF8C0,
    0xFFFFF900,
    0xFFFFFBC0,
    0xFFFFFBE0,
    0xFFFFF940,
    0xFFFFF100,
    0xFFFFF680,
    0xFFFE4000,
    0xFFFF1800,
    0xFFFFF980,
    0xFFFFFC00,
    0xFFFFFC20,
    0xFFFFF9C0,
    0xFFFFFC40,
    0xFFFFF200,
    0xFFFF2000,
    0xFFFF2800,
    0xFFFFFA00,
    0xFFFFFA40,
    0xFFFFFFD0,
    0xFFFFFC60,
    0xFFFFFC80,
    0xFFFFFCA0,
    0xFFFEC000,
    0xFFFFF300,
    0xFFFED000,
    0xFFFF3000,
    0xFFFFA400,
    0xFFFF3800,
    0xFFFF4000,
    0xFFFFE600,
    0xFFFFA800,
    0xFFFFAC00,
    0xFFFFF700,
    0xFFFFF780,
    0xFFFFF400,
    0xFFFFF500,
    0xFFFFFA80,
    0xFFFFE800,
    0xFFFFFAC0,
    0xFFFFFCC0,
    0xFFFFFB00,
    0xFFFFFB40,
    0xFFFFFCE0,
    0xFFFFFD00,
    0xFFFFFD20,
    0xFFFFFD40,
    0xFFFFFD60,
    0xFFFFFFE0,
    0xFFFFFD80,
    0xFFFFFDA0,
    0xFFFFFDC0,
    0xFFFFFDE0,
    0xFFFFFE00,
    0xFFFFFB80,
    0xFFFFFFFC,
  ];

  static const List<int> _bitLengths = [
    13,
    23,
    28,
    28,
    28,
    28,
    28,
    28,
    28,
    24,
    30,
    28,
    28,
    30,
    28,
    28,
    28,
    28,
    28,
    28,
    28,
    28,
    30,
    28,
    28,
    28,
    28,
    28,
    28,
    28,
    28,
    28,
    6,
    10,
    10,
    12,
    13,
    6,
    8,
    11,
    10,
    10,
    8,
    11,
    8,
    6,
    6,
    6,
    5,
    5,
    5,
    6,
    6,
    6,
    6,
    6,
    6,
    6,
    7,
    8,
    15,
    6,
    12,
    10,
    13,
    6,
    7,
    7,
    7,
    7,
    7,
    7,
    7,
    7,
    7,
    7,
    7,
    7,
    7,
    7,
    7,
    7,
    7,
    7,
    7,
    7,
    7,
    7,
    8,
    7,
    8,
    13,
    19,
    13,
    14,
    6,
    15,
    5,
    6,
    5,
    6,
    5,
    6,
    6,
    6,
    5,
    7,
    7,
    6,
    6,
    6,
    5,
    6,
    7,
    6,
    5,
    5,
    6,
    7,
    7,
    7,
    7,
    7,
    15,
    11,
    14,
    13,
    28,
    20,
    22,
    20,
    20,
    22,
    22,
    22,
    23,
    22,
    23,
    23,
    23,
    23,
    23,
    24,
    23,
    24,
    24,
    22,
    23,
    24,
    23,
    23,
    23,
    23,
    21,
    22,
    23,
    22,
    23,
    23,
    24,
    22,
    21,
    20,
    22,
    22,
    23,
    23,
    21,
    23,
    22,
    22,
    24,
    21,
    22,
    23,
    23,
    21,
    21,
    22,
    21,
    23,
    22,
    23,
    23,
    20,
    22,
    22,
    22,
    23,
    22,
    22,
    23,
    26,
    26,
    20,
    19,
    22,
    23,
    22,
    25,
    26,
    26,
    26,
    27,
    27,
    26,
    24,
    25,
    19,
    21,
    26,
    27,
    27,
    26,
    27,
    24,
    21,
    21,
    26,
    26,
    28,
    27,
    27,
    27,
    20,
    24,
    20,
    21,
    22,
    21,
    21,
    23,
    22,
    22,
    25,
    25,
    24,
    24,
    26,
    23,
    26,
    27,
    26,
    26,
    27,
    27,
    27,
    27,
    27,
    28,
    27,
    27,
    27,
    27,
    27,
    26,
    30,
  ];

  static final Int32List _tree = _buildTree();

  static Int32List _buildTree() {
    final nodes = <int>[0, 0];
    for (var symbol = 0; symbol < _codes.length; symbol++) {
      final code = _codes[symbol];
      final len = _bitLengths[symbol];
      var node = 0;
      for (var i = 0; i < len; i++) {
        final bit = (code >> (31 - i)) & 1;
        final slot = (2 * node) + bit;
        if (i == len - 1) {
          nodes[slot] = ~symbol;
        } else {
          var next = nodes[slot];
          if (next == 0) {
            next = nodes.length >> 1;
            nodes
              ..[slot] = next
              ..add(0)
              ..add(0);
          }
          node = next;
        }
      }
    }
    return Int32List.fromList(nodes);
  }

  static Uint8List decode(Uint8List encoded) {
    final tree = _tree;
    final out = BytesBuilder(copy: false);
    var node = 0;
    var depth = 0;
    var paddingIsOnes = true;
    for (final byte in encoded) {
      for (var shift = 7; shift >= 0; shift--) {
        final bit = (byte >> shift) & 1;
        final child = tree[(2 * node) + bit];
        if (child == 0) {
          throw const HpackException('invalid Huffman code');
        }
        if (child < 0) {
          final symbol = ~child;
          if (symbol == _eos) {
            throw const HpackException('Huffman string contains EOS');
          }
          out.addByte(symbol);
          node = 0;
          depth = 0;
          paddingIsOnes = true;
        } else {
          node = child;
          depth++;
          paddingIsOnes = paddingIsOnes && (bit == 1);
        }
      }
    }
    if (depth > 7 || !paddingIsOnes) {
      throw const HpackException('invalid Huffman padding');
    }
    return out.takeBytes();
  }
}
