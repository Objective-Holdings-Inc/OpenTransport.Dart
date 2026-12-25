// Checks compiled browser bundles (dart2js `.js` or dart2wasm `.wasm` + `.mjs`) for any default
// localhost, loopback, wildcard, or fixed-port URL (Section G, issue 17).
//
// Usage:
//   dart Scripts/check_bundle_no_default_address.dart [--require-marker <text>]... <file> [<file> ...]
//
// How it scans:
// - Decodes each file as Latin-1 (covering ASCII / UTF-8 text in `.js`/`.mjs` and 1-byte string
//   constants in `.wasm`) and as UTF-16LE at both even and odd byte offsets (covering 2-byte string
//   constants in `.wasm` data segments).
// - Omits text word/digit boundary assertions around binary-adjacent tokens so neighbouring `.wasm`
//   bytes (such as `0x30` or `0x41`) cannot hide a match, while restricting URL authority patterns
//   to URL-safe ASCII characters so binary gaps between an unrelated `://` and
//   `BaseAddress._isLoopback`'s bare `'localhost'` check do not false-positive.
// - `--require-marker <text>` (repeatable) fails if any marker is absent from all scanned files,
//   preventing vacuous passes when a compiler tree-shakes the library bodies away.
//
// Limitations (tripwire, not a proof):
// - Does not catch strings split or assembled at run time, shorthand/decimal/hex IPv4 literals
//   (such as `127.1`, `2130706433`, or `0x7f000001`), IPv4-compatible/zone-ID IPv6 forms (such as
//   `[::1%25lo]`, `[::7f00:1]`, or unbracketed IPv6 literals), or compressed/obfuscated payloads.
//   Runtime behaviour is proven by the `BaseAddress` and connector tests.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// Parsed CLI arguments for `check_bundle_no_default_address.dart`.
final class BundleScannerArgs {
  /// Creates parsed arguments with [files] to scan and [requiredMarkers] that must appear.
  const BundleScannerArgs({required this.files, required this.requiredMarkers});

  /// Bundle files to scan.
  final List<String> files;

  /// Markers that must appear in at least one scanned file.
  final List<String> requiredMarkers;
}

/// Parses CLI arguments (`[--require-marker <text>]... <file> [<file> ...]`).
BundleScannerArgs parseBundleScannerArgs(List<String> args) {
  final files = <String>[];
  final requiredMarkers = <String>[];
  var index = 0;
  while (index < args.length) {
    final arg = args[index];
    if (arg == '--require-marker') {
      if (index + 1 >= args.length || args[index + 1].isEmpty) {
        throw const FormatException('missing value after --require-marker');
      }
      requiredMarkers.add(args[index + 1]);
      index += 2;
      continue;
    }
    if (arg.startsWith('--require-marker=')) {
      final value = arg.substring('--require-marker='.length);
      if (value.isEmpty) {
        throw const FormatException('empty value for --require-marker');
      }
      requiredMarkers.add(value);
      index++;
      continue;
    }
    if (arg.startsWith('-')) {
      throw FormatException('unrecognized option: $arg');
    }
    files.add(arg);
    index++;
  }
  if (files.isEmpty) {
    throw const FormatException('at least one bundle file is required');
  }
  return BundleScannerArgs(files: files, requiredMarkers: requiredMarkers);
}

const String _urlUserinfoChar = r"[A-Za-z0-9._~:%!$&'()*+,;=\-]";

/// Patterns that indicate a hardcoded default host or fixed port in a compiled bundle.
final Map<String, RegExp> forbiddenBundlePatterns = {
  'a localhost URL': RegExp(
    '://(?:$_urlUserinfoChar*@)?[A-Za-z0-9._~%\\-]*localhost',
    caseSensitive: false,
  ),
  'a localhost host with fixed port': RegExp(
    r'localhost:(?!0+(?!\d))\d+',
    caseSensitive: false,
  ),
  'an IPv4 loopback or wildcard address': RegExp(
    r'127(?:\.\d{1,3}){3}|0\.0\.0\.0',
  ),
  'an IPv6 loopback or wildcard URL': RegExp(
    r'\[(?:'
    r'(?:(?:0{1,4}:)*0{1,4})?::(?:0{1,4}:)*0{0,3}[01]?'
    r'|(?:0{1,4}:){7}0{0,3}[01]'
    r'|(?:(?:(?:0{1,4}:)*0{1,4})?::(?:0{1,4}:)*|(?:0{1,4}:){5})ffff:(?:0{1,4}:0{1,4}|0\.0\.0\.0|7f[0-9a-f]{2}:[0-9a-f]{1,4}|127(?:\.\d{1,3}){3})'
    r'|(?:0{1,4}:){5}ffff::'
    r')\]',
    caseSensitive: false,
  ),
  'a fixed port in a URL': RegExp(
    '(?:https?|wss?)://(?:$_urlUserinfoChar*@)?(?:\\[[0-9A-Fa-f:.]*\\]|[A-Za-z0-9._~%\\-]*):(?!0+(?!\\d))\\d+',
    caseSensitive: false,
  ),
};

String _decodeUtf16Le(List<int> bytes, int offset) {
  final count = (bytes.length - offset) ~/ 2;
  if (count <= 0) {
    return '';
  }
  final units = Uint16List(count);
  for (var i = 0; i < count; i++) {
    final pos = offset + i * 2;
    units[i] = (bytes[pos] & 0xff) | ((bytes[pos + 1] & 0xff) << 8);
  }
  return String.fromCharCodes(units);
}

List<String> _decodeBundleViews(List<int> bytes) => [
  latin1.decode(bytes, allowInvalid: true),
  if (bytes.length >= 2) _decodeUtf16Le(bytes, 0),
  if (bytes.length >= 3) _decodeUtf16Le(bytes, 1),
];

/// Returns every finding (`<kind>: <match>`) in [text].
List<String> scanBundleText(String text) {
  final findings = <String>[];
  for (final entry in forbiddenBundlePatterns.entries) {
    for (final match in entry.value.allMatches(text)) {
      findings.add('${entry.key}: ${match.group(0)}');
    }
  }
  return findings;
}

/// Scans [bytes] across Latin-1 and both UTF-16LE byte alignments and returns every finding.
List<String> scanBundleBytes(List<int> bytes) {
  final findings = <String>[];
  for (final view in _decodeBundleViews(bytes)) {
    findings.addAll(scanBundleText(view));
  }
  return findings;
}

/// Returns whether [bytes] contain [marker] in Latin-1 or either UTF-16LE byte alignment.
bool bundleBytesContainMarker(List<int> bytes, String marker) =>
    _decodeBundleViews(bytes).any((view) => view.contains(marker));

/// Checks every `(label, bytes)` entry in [payloads] for forbidden default addresses and verifies
/// that each entry in [requiredMarkers] appears in at least one payload.
List<String> checkBundlePayloads(
  Map<String, List<int>> payloads, {
  List<String> requiredMarkers = const [],
}) {
  final problems = <String>[];
  final remainingMarkers = List<String>.of(requiredMarkers);
  for (final entry in payloads.entries) {
    final views = _decodeBundleViews(entry.value);
    for (final view in views) {
      for (final finding in scanBundleText(view)) {
        problems.add('${entry.key}: $finding');
      }
      remainingMarkers.removeWhere(view.contains);
    }
  }
  for (final missing in remainingMarkers) {
    problems.add(
      'missing required marker (code may have been tree-shaken): $missing',
    );
  }
  return problems;
}

void main(List<String> args) {
  final BundleScannerArgs parsed;
  try {
    parsed = parseBundleScannerArgs(args);
  } on FormatException catch (error) {
    stderr
      ..writeln('check_bundle_no_default_address: ${error.message}')
      ..writeln(
        'usage: dart Scripts/check_bundle_no_default_address.dart [--require-marker <text>]... <file> [<file> ...]',
      );
    exitCode = 64;
    return;
  }

  final payloads = <String, List<int>>{};
  for (final path in parsed.files) {
    final file = File(path);
    if (!file.existsSync()) {
      stderr.writeln('bundle file not found: $path');
      exitCode = 2;
      return;
    }
    payloads[path] = file.readAsBytesSync();
  }

  final problems = checkBundlePayloads(
    payloads,
    requiredMarkers: parsed.requiredMarkers,
  );
  if (problems.isNotEmpty) {
    problems.forEach(stderr.writeln);
    exitCode = 1;
    return;
  }
  stdout.writeln(
    'check_bundle_no_default_address: ok (${parsed.files.length} file(s) clean, ${parsed.requiredMarkers.length} marker(s) verified)',
  );
}
