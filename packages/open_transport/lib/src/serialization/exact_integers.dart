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
/// OpenTransport targets Dart native and dart2wasm (design lock D15). A debug build compiled with
/// dart2js is not a correctness target: its `int` is a double and cannot hold the 64-bit and
/// wider kinds, so the readers, writers and the 64-bit and wider value types refuse to start there
/// with this error instead of returning a wrong value. Every reader and writer calls this when it
/// is created; an application may call it from `main` to fail before it does any work.
void ensureExactIntegers() {
  if (!_intsAreExact) {
    throw UnsupportedError(
      'OpenTransport needs a 64-bit int: use the Dart VM or dart2wasm. '
      'dart2js (debug builds) cannot hold the 64-bit and wider kinds exactly and is not supported.',
    );
  }
}
