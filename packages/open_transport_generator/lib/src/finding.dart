// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
import 'text_safety.dart';

/// One fault of a catalog: a code of `catalog.md` section 12 and the JSON pointer of the faulty element.
final class Finding implements Comparable<Finding> {
  /// Creates a finding.
  const Finding(this.code, this.path, this.message);

  /// The code, for example `unknown-type`.
  final String code;

  /// The JSON pointer of the faulty element; the empty string is the document.
  final String path;

  /// A sentence for people; the vector run of `refusals.json` compares the code and the path.
  final String message;

  /// The order of `refusals.json`: by path, then by code.
  @override
  int compareTo(Finding other) {
    final byPath = path.compareTo(other.path);
    return byPath != 0 ? byPath : code.compareTo(other.code);
  }

  /// One line for a terminal: the pointer and the message are written with every control character escaped, because
  /// both can carry text of the catalog.
  @override
  String toString() =>
      '$code ${path.isEmpty ? '(document)' : visible(path)}: ${visible(message)}';
}

/// Thrown when a catalog is refused: carries every finding, sorted by path and code.
final class CatalogRefusal implements Exception {
  /// Creates a refusal from [findings].
  CatalogRefusal(Iterable<Finding> findings)
    : findings = List.unmodifiable(findings.toList()..sort());

  /// The findings, never empty.
  final List<Finding> findings;

  @override
  String toString() => findings.join('\n');
}

/// The JSON pointer of the child [segment] of [parent] (RFC 6901 escaping).
String pointer(String parent, Object segment) =>
    '$parent/${segment.toString().replaceAll('~', '~0').replaceAll('/', '~1')}';
