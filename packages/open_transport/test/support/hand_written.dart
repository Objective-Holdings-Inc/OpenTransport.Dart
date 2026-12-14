// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
// Code written by hand in the shape the generator will emit (slice S5): one reader and one writer per
// type and wire, built only from the object primitives of the readers and writers, with the wire names
// (JSON) and the member counts (MessagePack) as constants. The tests and the benchmark use it to prove
// the primitives are enough for generated code.
import 'package:open_transport/open_transport.dart';

/// The wire names of `Flat5` in position order (OT-WIRE-523).
const List<String> flat5Names = ['alpha', 'beta', 'delta', 'epsilon', 'gamma'];

/// The object type `Flat5` of the fixture.
final class Flat5 {
  /// Creates a `Flat5`.
  const Flat5(this.alpha, this.beta, this.delta, this.epsilon, this.gamma);

  /// Position 0.
  final int alpha;

  /// Position 1.
  final String? beta;

  /// Position 2.
  final Float16 delta;

  /// Position 3.
  final int? epsilon;

  /// Position 4.
  final String gamma;

  @override
  bool operator ==(Object other) =>
      other is Flat5 &&
      other.alpha == alpha &&
      other.beta == beta &&
      other.delta == delta &&
      other.epsilon == epsilon &&
      other.gamma == gamma;

  @override
  int get hashCode => Object.hash(alpha, beta, delta, epsilon, gamma);
}

/// Writes [value] as a JSON object (OT-WIRE-525); returns the reason of the first refusal.
WireReason writeFlat5(JsonWriter w, Flat5 value) {
  var reason = w.writeObjectStart();
  if (reason != WireReason.none) {
    return reason;
  }
  reason = w.writeMemberName('alpha');
  if (reason != WireReason.none) {
    return reason;
  }
  reason = w.writeInt32(value.alpha);
  if (reason != WireReason.none) {
    return reason;
  }
  reason = w.writeMemberName('beta');
  if (reason != WireReason.none) {
    return reason;
  }
  if (value.beta == null) {
    w.writeNull();
  } else {
    reason = w.writeString(value.beta!);
    if (reason != WireReason.none) {
      return reason;
    }
  }
  reason = w.writeMemberName('delta');
  if (reason != WireReason.none) {
    return reason;
  }
  reason = w.writeBinary16(value.delta);
  if (reason != WireReason.none) {
    return reason;
  }
  reason = w.writeMemberName('epsilon');
  if (reason != WireReason.none) {
    return reason;
  }
  if (value.epsilon == null) {
    w.writeNull();
  } else {
    reason = w.writeInt32(value.epsilon!);
    if (reason != WireReason.none) {
      return reason;
    }
  }
  reason = w.writeMemberName('gamma');
  if (reason != WireReason.none) {
    return reason;
  }
  reason = w.writeString(value.gamma);
  if (reason != WireReason.none) {
    return reason;
  }
  w.writeObjectEnd();
  return WireReason.none;
}

/// Reads a `Flat5`; null after a refusal, with the reason on [r].
Flat5? readFlat5(JsonReader r) {
  if (!r.beginObject() || !r.readMemberName(flat5Names, 0)) {
    return null;
  }
  final alpha = r.readInt32();
  if (alpha == null || !r.readMemberName(flat5Names, 1)) {
    return null;
  }
  String? beta;
  if (!r.consumeNull()) {
    beta = r.readString();
    if (beta == null) {
      return null;
    }
  }
  if (!r.readMemberName(flat5Names, 2)) {
    return null;
  }
  final delta = r.readBinary16();
  if (delta == null || !r.readMemberName(flat5Names, 3)) {
    return null;
  }
  int? epsilon;
  if (!r.consumeNull()) {
    epsilon = r.readInt32();
    if (epsilon == null) {
      return null;
    }
  }
  if (!r.readMemberName(flat5Names, 4)) {
    return null;
  }
  final gamma = r.readString();
  if (gamma == null || !r.endObject(flat5Names)) {
    return null;
  }
  return Flat5(alpha, beta, delta, epsilon, gamma);
}

/// Writes [value] as a MessagePack array of its five members in position order (OT-WIRE-520).
WireReason writeFlat5MsgPack(MessagePackWriter w, Flat5 value) {
  var reason = w.writeArrayHeader(5);
  if (reason != WireReason.none) {
    return reason;
  }
  reason = w.writeInt32(value.alpha);
  if (reason != WireReason.none) {
    return reason;
  }
  if (value.beta == null) {
    w.writeNull();
  } else {
    reason = w.writeString(value.beta!);
    if (reason != WireReason.none) {
      return reason;
    }
  }
  reason = w.writeBinary16(value.delta);
  if (reason != WireReason.none) {
    return reason;
  }
  if (value.epsilon == null) {
    w.writeNull();
  } else {
    reason = w.writeInt32(value.epsilon!);
    if (reason != WireReason.none) {
      return reason;
    }
  }
  reason = w.writeString(value.gamma);
  if (reason != WireReason.none) {
    return reason;
  }
  w.endContainer();
  return WireReason.none;
}

/// Reads a `Flat5` from MessagePack; null after a refusal, with the reason on [r].
Flat5? readFlat5MsgPack(MessagePackReader r) {
  if (!r.beginObject(5)) {
    return null;
  }
  final alpha = r.readInt32();
  if (alpha == null) {
    return null;
  }
  String? beta;
  if (!r.consumeNull()) {
    beta = r.readString();
    if (beta == null) {
      return null;
    }
  }
  final delta = r.readBinary16();
  if (delta == null) {
    return null;
  }
  int? epsilon;
  if (!r.consumeNull()) {
    epsilon = r.readInt32();
    if (epsilon == null) {
      return null;
    }
  }
  final gamma = r.readString();
  if (gamma == null) {
    return null;
  }
  r.endContainer();
  return Flat5(alpha, beta, delta, epsilon, gamma);
}

/// The wire names of `Wide20`: twenty members, `m00` to `m19`.
const List<String> wide20Names = [
  'm00',
  'm01',
  'm02',
  'm03',
  'm04',
  'm05',
  'm06',
  'm07',
  'm08',
  'm09',
  'm10',
  'm11',
  'm12',
  'm13',
  'm14',
  'm15',
  'm16',
  'm17',
  'm18',
  'm19',
];

/// An object type of 20 members: the even ones are int32, the odd ones strings.
final class Wide20 {
  /// Creates a `Wide20` from its ten integers and ten strings, in member order.
  const Wide20(this.numbers, this.texts);

  /// The members m00, m02, ... m18.
  final List<int> numbers;

  /// The members m01, m03, ... m19.
  final List<String> texts;

  @override
  bool operator ==(Object other) =>
      other is Wide20 &&
      other.numbers.length == numbers.length &&
      other.texts.length == texts.length &&
      [for (var i = 0; i < numbers.length; i++) numbers[i] == other.numbers[i]]
          .every((same) => same) &&
      [for (var i = 0; i < texts.length; i++) texts[i] == other.texts[i]]
          .every((same) => same);

  @override
  int get hashCode =>
      Object.hash(Object.hashAll(numbers), Object.hashAll(texts));
}

/// Writes [value] as a JSON object of twenty members.
WireReason writeWide20(JsonWriter w, Wide20 value) {
  var reason = w.writeObjectStart();
  if (reason != WireReason.none) {
    return reason;
  }
  reason = w.writeMemberName('m00');
  if (reason != WireReason.none) {
    return reason;
  }
  reason = w.writeInt32(value.numbers[0]);
  if (reason != WireReason.none) {
    return reason;
  }
  reason = w.writeMemberName('m01');
  if (reason != WireReason.none) {
    return reason;
  }
  reason = w.writeString(value.texts[0]);
  if (reason != WireReason.none) {
    return reason;
  }
  reason = w.writeMemberName('m02');
  if (reason != WireReason.none) {
    return reason;
  }
  reason = w.writeInt32(value.numbers[1]);
  if (reason != WireReason.none) {
    return reason;
  }
  reason = w.writeMemberName('m03');
  if (reason != WireReason.none) {
    return reason;
  }
  reason = w.writeString(value.texts[1]);
  if (reason != WireReason.none) {
    return reason;
  }
  reason = w.writeMemberName('m04');
  if (reason != WireReason.none) {
    return reason;
  }
  reason = w.writeInt32(value.numbers[2]);
  if (reason != WireReason.none) {
    return reason;
  }
  reason = w.writeMemberName('m05');
  if (reason != WireReason.none) {
    return reason;
  }
  reason = w.writeString(value.texts[2]);
  if (reason != WireReason.none) {
    return reason;
  }
  reason = w.writeMemberName('m06');
  if (reason != WireReason.none) {
    return reason;
  }
  reason = w.writeInt32(value.numbers[3]);
  if (reason != WireReason.none) {
    return reason;
  }
  reason = w.writeMemberName('m07');
  if (reason != WireReason.none) {
    return reason;
  }
  reason = w.writeString(value.texts[3]);
  if (reason != WireReason.none) {
    return reason;
  }
  reason = w.writeMemberName('m08');
  if (reason != WireReason.none) {
    return reason;
  }
  reason = w.writeInt32(value.numbers[4]);
  if (reason != WireReason.none) {
    return reason;
  }
  reason = w.writeMemberName('m09');
  if (reason != WireReason.none) {
    return reason;
  }
  reason = w.writeString(value.texts[4]);
  if (reason != WireReason.none) {
    return reason;
  }
  reason = w.writeMemberName('m10');
  if (reason != WireReason.none) {
    return reason;
  }
  reason = w.writeInt32(value.numbers[5]);
  if (reason != WireReason.none) {
    return reason;
  }
  reason = w.writeMemberName('m11');
  if (reason != WireReason.none) {
    return reason;
  }
  reason = w.writeString(value.texts[5]);
  if (reason != WireReason.none) {
    return reason;
  }
  reason = w.writeMemberName('m12');
  if (reason != WireReason.none) {
    return reason;
  }
  reason = w.writeInt32(value.numbers[6]);
  if (reason != WireReason.none) {
    return reason;
  }
  reason = w.writeMemberName('m13');
  if (reason != WireReason.none) {
    return reason;
  }
  reason = w.writeString(value.texts[6]);
  if (reason != WireReason.none) {
    return reason;
  }
  reason = w.writeMemberName('m14');
  if (reason != WireReason.none) {
    return reason;
  }
  reason = w.writeInt32(value.numbers[7]);
  if (reason != WireReason.none) {
    return reason;
  }
  reason = w.writeMemberName('m15');
  if (reason != WireReason.none) {
    return reason;
  }
  reason = w.writeString(value.texts[7]);
  if (reason != WireReason.none) {
    return reason;
  }
  reason = w.writeMemberName('m16');
  if (reason != WireReason.none) {
    return reason;
  }
  reason = w.writeInt32(value.numbers[8]);
  if (reason != WireReason.none) {
    return reason;
  }
  reason = w.writeMemberName('m17');
  if (reason != WireReason.none) {
    return reason;
  }
  reason = w.writeString(value.texts[8]);
  if (reason != WireReason.none) {
    return reason;
  }
  reason = w.writeMemberName('m18');
  if (reason != WireReason.none) {
    return reason;
  }
  reason = w.writeInt32(value.numbers[9]);
  if (reason != WireReason.none) {
    return reason;
  }
  reason = w.writeMemberName('m19');
  if (reason != WireReason.none) {
    return reason;
  }
  reason = w.writeString(value.texts[9]);
  if (reason != WireReason.none) {
    return reason;
  }
  w.writeObjectEnd();
  return WireReason.none;
}

/// Reads a `Wide20`; null after a refusal, with the reason on [r].
Wide20? readWide20(JsonReader r) {
  if (!r.beginObject()) {
    return null;
  }
  final numbers = <int>[];
  final texts = <String>[];
  if (!r.readMemberName(wide20Names, 0)) {
    return null;
  }
  final n00 = r.readInt32();
  if (n00 == null) {
    return null;
  }
  numbers.add(n00);
  if (!r.readMemberName(wide20Names, 1)) {
    return null;
  }
  final s01 = r.readString();
  if (s01 == null) {
    return null;
  }
  texts.add(s01);
  if (!r.readMemberName(wide20Names, 2)) {
    return null;
  }
  final n02 = r.readInt32();
  if (n02 == null) {
    return null;
  }
  numbers.add(n02);
  if (!r.readMemberName(wide20Names, 3)) {
    return null;
  }
  final s03 = r.readString();
  if (s03 == null) {
    return null;
  }
  texts.add(s03);
  if (!r.readMemberName(wide20Names, 4)) {
    return null;
  }
  final n04 = r.readInt32();
  if (n04 == null) {
    return null;
  }
  numbers.add(n04);
  if (!r.readMemberName(wide20Names, 5)) {
    return null;
  }
  final s05 = r.readString();
  if (s05 == null) {
    return null;
  }
  texts.add(s05);
  if (!r.readMemberName(wide20Names, 6)) {
    return null;
  }
  final n06 = r.readInt32();
  if (n06 == null) {
    return null;
  }
  numbers.add(n06);
  if (!r.readMemberName(wide20Names, 7)) {
    return null;
  }
  final s07 = r.readString();
  if (s07 == null) {
    return null;
  }
  texts.add(s07);
  if (!r.readMemberName(wide20Names, 8)) {
    return null;
  }
  final n08 = r.readInt32();
  if (n08 == null) {
    return null;
  }
  numbers.add(n08);
  if (!r.readMemberName(wide20Names, 9)) {
    return null;
  }
  final s09 = r.readString();
  if (s09 == null) {
    return null;
  }
  texts.add(s09);
  if (!r.readMemberName(wide20Names, 10)) {
    return null;
  }
  final n10 = r.readInt32();
  if (n10 == null) {
    return null;
  }
  numbers.add(n10);
  if (!r.readMemberName(wide20Names, 11)) {
    return null;
  }
  final s11 = r.readString();
  if (s11 == null) {
    return null;
  }
  texts.add(s11);
  if (!r.readMemberName(wide20Names, 12)) {
    return null;
  }
  final n12 = r.readInt32();
  if (n12 == null) {
    return null;
  }
  numbers.add(n12);
  if (!r.readMemberName(wide20Names, 13)) {
    return null;
  }
  final s13 = r.readString();
  if (s13 == null) {
    return null;
  }
  texts.add(s13);
  if (!r.readMemberName(wide20Names, 14)) {
    return null;
  }
  final n14 = r.readInt32();
  if (n14 == null) {
    return null;
  }
  numbers.add(n14);
  if (!r.readMemberName(wide20Names, 15)) {
    return null;
  }
  final s15 = r.readString();
  if (s15 == null) {
    return null;
  }
  texts.add(s15);
  if (!r.readMemberName(wide20Names, 16)) {
    return null;
  }
  final n16 = r.readInt32();
  if (n16 == null) {
    return null;
  }
  numbers.add(n16);
  if (!r.readMemberName(wide20Names, 17)) {
    return null;
  }
  final s17 = r.readString();
  if (s17 == null) {
    return null;
  }
  texts.add(s17);
  if (!r.readMemberName(wide20Names, 18)) {
    return null;
  }
  final n18 = r.readInt32();
  if (n18 == null) {
    return null;
  }
  numbers.add(n18);
  if (!r.readMemberName(wide20Names, 19)) {
    return null;
  }
  final s19 = r.readString();
  if (s19 == null) {
    return null;
  }
  texts.add(s19);
  return r.endObject(wide20Names) ? Wide20(numbers, texts) : null;
}

/// Writes [value] as a MessagePack array of twenty members, the numbers and the texts alternating.
WireReason writeWide20MsgPack(MessagePackWriter w, Wide20 value) {
  var reason = w.writeArrayHeader(20);
  for (var i = 0; reason == WireReason.none && i < 10; i++) {
    reason = w.writeInt32(value.numbers[i]);
    if (reason == WireReason.none) {
      reason = w.writeString(value.texts[i]);
    }
  }
  if (reason == WireReason.none) {
    w.endContainer();
  }
  return reason;
}

/// Reads a `Wide20` from MessagePack; null after a refusal, with the reason on [r].
Wide20? readWide20MsgPack(MessagePackReader r) {
  if (!r.beginObject(20)) {
    return null;
  }
  final numbers = <int>[];
  final texts = <String>[];
  for (var i = 0; i < 10; i++) {
    final number = r.readInt32();
    final text = number == null ? null : r.readString();
    if (text == null) {
      return null;
    }
    numbers.add(number!);
    texts.add(text);
  }
  r.endContainer();
  return Wide20(numbers, texts);
}

/// The case ids of the union `Shape` in tag order.
const List<String> shapeCaseIds = ['circle', 'square'];

/// The wire names of `Circle`.
const List<String> circleNames = ['label', 'radius'];

/// The wire names of `Square`.
const List<String> squareNames = ['side'];

/// The union `Shape`: a [Circle] or a [Square].
sealed class Shape {
  const Shape();
}

/// The case `circle` of `Shape`.
final class Circle extends Shape {
  /// Creates a circle.
  const Circle(this.label, this.radius);

  /// Position 0.
  final String? label;

  /// Position 1.
  final int radius;

  @override
  bool operator ==(Object other) =>
      other is Circle && other.label == label && other.radius == radius;

  @override
  int get hashCode => Object.hash(label, radius);
}

/// The case `square` of `Shape`.
final class Square extends Shape {
  /// Creates a square.
  const Square(this.side);

  /// Position 0.
  final int side;

  @override
  bool operator ==(Object other) => other is Square && other.side == side;

  @override
  int get hashCode => side.hashCode;
}

/// Writes [value] as a union object: `$type` first, then the members of the case (OT-WIRE-530).
WireReason writeShape(JsonWriter w, Shape value) {
  switch (value) {
    case Circle():
      var reason = w.writeUnionStart('circle');
      if (reason != WireReason.none) {
        return reason;
      }
      reason = w.writeMemberName('label');
      if (reason != WireReason.none) {
        return reason;
      }
      if (value.label == null) {
        w.writeNull();
      } else {
        reason = w.writeString(value.label!);
        if (reason != WireReason.none) {
          return reason;
        }
      }
      reason = w.writeMemberName('radius');
      if (reason != WireReason.none) {
        return reason;
      }
      reason = w.writeInt32(value.radius);
      if (reason != WireReason.none) {
        return reason;
      }
    case Square():
      var reason = w.writeUnionStart('square');
      if (reason != WireReason.none) {
        return reason;
      }
      reason = w.writeMemberName('side');
      if (reason != WireReason.none) {
        return reason;
      }
      reason = w.writeInt32(value.side);
      if (reason != WireReason.none) {
        return reason;
      }
  }
  w.writeObjectEnd();
  return WireReason.none;
}

/// Reads a `Shape`; null after a refusal, with the reason on [r].
Shape? readShape(JsonReader r) {
  final tag = r.readUnionStart(shapeCaseIds);
  if (tag == null) {
    return null;
  }
  final Shape shape;
  if (tag == 0) {
    if (!r.readMemberName(circleNames, 0)) {
      return null;
    }
    String? label;
    if (!r.consumeNull()) {
      label = r.readString();
      if (label == null) {
        return null;
      }
    }
    if (!r.readMemberName(circleNames, 1)) {
      return null;
    }
    final radius = r.readInt32();
    if (radius == null || !r.endObject(circleNames)) {
      return null;
    }
    shape = Circle(label, radius);
  } else {
    if (!r.readMemberName(squareNames, 0)) {
      return null;
    }
    final side = r.readInt32();
    if (side == null || !r.endObject(squareNames)) {
      return null;
    }
    shape = Square(side);
  }
  return shape;
}

/// The number of members of each case of `Shape`, indexed by tag: `circle` has two, `square` one.
const List<int> shapeMemberCounts = [2, 1];

/// Writes [value] as a MessagePack union: the case tag, then the members of the case (OT-WIRE-530).
WireReason writeShapeMsgPack(MessagePackWriter w, Shape value) {
  switch (value) {
    case Circle():
      var reason = w.writeUnionStart(0, 2);
      if (reason != WireReason.none) {
        return reason;
      }
      if (value.label == null) {
        w.writeNull();
      } else {
        reason = w.writeString(value.label!);
        if (reason != WireReason.none) {
          return reason;
        }
      }
      reason = w.writeInt32(value.radius);
      if (reason != WireReason.none) {
        return reason;
      }
    case Square():
      var reason = w.writeUnionStart(1, 1);
      if (reason != WireReason.none) {
        return reason;
      }
      reason = w.writeInt32(value.side);
      if (reason != WireReason.none) {
        return reason;
      }
  }
  w.endContainer();
  return WireReason.none;
}

/// Reads a `Shape` from MessagePack; null after a refusal, with the reason on [r].
Shape? readShapeMsgPack(MessagePackReader r) {
  final tag = r.readUnionStart(shapeMemberCounts);
  if (tag == null) {
    return null;
  }
  final Shape shape;
  if (tag == 0) {
    String? label;
    if (!r.consumeNull()) {
      label = r.readString();
      if (label == null) {
        return null;
      }
    }
    final radius = r.readInt32();
    if (radius == null) {
      return null;
    }
    shape = Circle(label, radius);
  } else {
    final side = r.readInt32();
    if (side == null) {
      return null;
    }
    shape = Square(side);
  }
  r.endContainer();
  return shape;
}
