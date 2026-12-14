// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
import 'dart:io';

/// Finds the checkout of the `OpenTransport` specification repository: the environment variable
/// `OPENTRANSPORT_SPEC` when it is set, otherwise a folder named `OpenTransport` beside this
/// repository. The search walks up from [start], so a worktree under `.worktrees` finds the sibling
/// of the main checkout. A spec checkout is a folder that holds `vectors/manifest.json`.
///
/// Throws a [StateError] that names every path it tried when it finds none: a missing spec is a
/// failure, never a skip.
Directory locateSpec(Directory start) {
  final tried = <String>[];
  final configured = Platform.environment['OPENTRANSPORT_SPEC'];
  if (configured != null && configured.isNotEmpty) {
    final directory = Directory(configured);
    if (_isSpec(directory)) {
      return directory;
    }
    tried.add('$configured (OPENTRANSPORT_SPEC)');
    throw StateError(_message(tried));
  }
  var current = start.absolute;
  while (true) {
    final candidate = Directory(
      '${current.path}${Platform.pathSeparator}OpenTransport',
    );
    if (_isSpec(candidate)) {
      return candidate;
    }
    tried.add(candidate.path);
    final parent = current.parent;
    if (parent.path == current.path) {
      throw StateError(_message(tried));
    }
    current = parent;
  }
}

bool _isSpec(Directory directory) => File(
  '${directory.path}${Platform.pathSeparator}vectors${Platform.pathSeparator}manifest.json',
).existsSync();

String _message(List<String> tried) =>
    'The OpenTransport spec repository was not found. Set OPENTRANSPORT_SPEC to its checkout, or '
    'clone it as a sibling folder named OpenTransport. Tried:\n  ${tried.join('\n  ')}';
