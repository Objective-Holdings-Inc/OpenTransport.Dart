// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
/// Whether the `int` of this platform is a signed 64-bit integer with exact wrap-around.
///
/// True on the Dart VM and on dart2wasm. False on dart2js, where an `int` is a double, so
/// `9007199254740992 + 1` stays `9007199254740992` and every 64-bit and wider kind would be
/// silently wrong. The probe runs once, at first use, from values the compiler cannot fold.
final bool _intsAreExact = _probeExactIntegers();

bool _probeExactIntegers() {
  final twoPow53 = int.parse('9007199254740992');
  final maxInt = int.parse('9223372036854775807');
  return (twoPow53 + 1).toString() == '9007199254740993' && maxInt + 1 < 0;
}

/// Throws an [UnsupportedError] unless the `int` of this platform is a signed 64-bit integer.
///
/// This is how the package meets OT-WIRE-701: an implementation that cannot hold the 64-bit and wider
/// kinds exactly must refuse, with a clear error, before it reads or writes a value of them. Every
/// reader and writer calls this when it is created, and so do the factories and conversions of the
/// 64-bit and wider value types (a const `fromParts` constructor cannot); an application may call it
/// from `main` to fail before it does any work.
///
/// OpenTransport targets Dart native and dart2wasm (design lock D4). dart2js is such a platform: its
/// `int` is a double. It is unsupported for 1.0, and the browser target is dart2wasm only.
void ensureExactIntegers() {
  if (!_intsAreExact) {
    throw UnsupportedError(
      'OpenTransport needs a 64-bit int: use the Dart VM or dart2wasm. '
      'dart2js (debug builds) cannot hold the 64-bit and wider kinds exactly and is not supported.',
    );
  }
}
