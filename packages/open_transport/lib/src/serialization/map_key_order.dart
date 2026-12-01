/// The order of map keys on the wire (OT-WIRE-511): ascending by the unsigned bytes of the keys'
/// UTF-8 encoding, which is the order of their Unicode code points.
///
/// A Dart `String` compares by UTF-16 code unit, which differs for a supplementary character against
/// U+E000 to U+FFFF, so a writer that sorts the keys of a `Map` sorts with [compare].
abstract final class MapKeyOrder {
  /// Compares two well-formed keys by the UTF-8 bytes they encode to, without encoding them:
  /// negative when [left] sorts first, zero when the keys are equal, positive when [right] sorts
  /// first.
  static int compare(String left, String right) {
    final shortest = left.length < right.length ? left.length : right.length;
    for (var i = 0; i < shortest; i++) {
      var a = left.codeUnitAt(i);
      var b = right.codeUnitAt(i);
      if (a == b) {
        continue;
      }
      if (a >= 0xd800 && b >= 0xd800) {
        // Surrogates (the supplementary planes) sort after U+E000 to U+FFFF in UTF-8, so lift them
        // above it.
        a = a >= 0xe000 ? a - 0x800 : a + 0x2000;
        b = b >= 0xe000 ? b - 0x800 : b + 0x2000;
      }
      return a < b ? -1 : 1;
    }
    return left.length.compareTo(right.length);
  }
}
