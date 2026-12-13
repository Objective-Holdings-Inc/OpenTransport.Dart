// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
/// The reason a wire form is refused: the result of every read and of every write that can fail.
///
/// [none] is success. Every other member is one of the closed list of reason codes of the
/// OpenTransport slot table (`spec/slots.json`, `reasons`), in the order of that list, and a test
/// pins the two together. A vector asserts the exact code, so a later rename would break every
/// runner.
enum WireReason {
  /// The value was read or written.
  none('none'),

  /// The bytes are not a well-formed MessagePack value or JSON text.
  syntax('syntax'),

  /// A token of another kind or format than the slot expects.
  wrongType('wrong-type'),

  /// The input ends before the value is complete, or a declared length exceeds the remaining bytes.
  underRead('under-read'),

  /// Bytes follow the top-level value.
  trailingBytes('trailing-bytes'),

  /// An int, str, bin, array or map header longer than the shortest one.
  nonShortest('non-shortest'),

  /// An ext code other than the slot's, an unassigned code, or a non-fixext ext format.
  extMismatch('ext-mismatch'),

  /// The slot's ext code in another fixext width.
  length('length'),

  /// A value outside the kind's range, precision or exponent range.
  range('range'),

  /// NaN or an infinity in a float or decimal slot.
  nonFinite('non-finite'),

  /// Bits that are not the canonical encoding of any datum.
  nonCanonical('non-canonical'),

  /// A decimal negative zero.
  negativeZero('negative-zero'),

  /// A text that is not the canonical text of the value it denotes.
  nonCanonicalText('non-canonical-text'),

  /// A number token, or the text of a `uri`, longer than the kind's bound.
  tooLong('too-long'),

  /// String bytes that are not well-formed UTF-8.
  invalidUtf8('invalid-utf8'),

  /// A writer-side UTF-16 string with an unpaired surrogate.
  unpairedSurrogate('unpaired-surrogate'),

  /// A key repeated in a map or object.
  duplicateKey('duplicate-key'),

  /// Map keys not in ascending UTF-8 byte order.
  unsortedKey('unsorted-key'),

  /// An object member the type does not declare.
  unknownMember('unknown-member'),

  /// A declared object member that is absent.
  missingMember('missing-member'),

  /// An object member out of the member order.
  memberOrder('member-order'),

  /// A JSON member name that contains an escape.
  escapedName('escaped-name'),

  /// An enum value the type does not declare.
  undeclaredEnum('undeclared-enum'),

  /// A flags bit outside the declared members.
  flagsMask('flags-mask'),

  /// Null in a slot that is not nullable.
  nullNotAllowed('null-not-allowed'),

  /// Nesting deeper than 64.
  depth('depth'),

  /// A writer-side time or duration value finer than one microsecond.
  subMicrosecond('sub-microsecond'),

  /// A union value whose first key is not `$type`, or whose case id is absent or undeclared.
  unionTag('union-tag'),

  /// A json-kind float whose value is an integer within int64.
  integralDouble('integral-double');

  const WireReason(this.code);

  /// The reason code of the slot table, as a vector names it (`none` for [none]).
  final String code;
}
