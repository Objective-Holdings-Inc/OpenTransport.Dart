// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
/// Wire member names of the protocol objects, in D17 position order.
abstract final class ProtocolShapes {
  /// `Hello`.
  static const List<String> hello = ['version'];

  /// `Authenticate`.
  static const List<String> authenticate = ['token'];

  /// `Authenticated`.
  static const List<String> authenticated = ['expiresIn'];

  /// `Refresh`.
  static const List<String> refresh = ['token'];

  /// `Refreshed`.
  static const List<String> refreshed = ['expiresIn'];

  /// `Open`.
  static const List<String> open = ['operation', 'parameters'];

  /// `Push`.
  static const List<String> push = ['operation', 'value'];

  /// `Problem`.
  static const List<String> problem = [
    'detail',
    'errors',
    'status',
    'title',
    'type',
  ];

  /// `ProblemError`.
  static const List<String> problemError = ['message', 'path'];

  /// `Tick`.
  static const List<String> tick = ['count'];

  /// `Item`.
  static const List<String> item = ['id', 'text'];

  /// An object with no members.
  static const List<String> empty = [];

  /// `BoardOutput` case ids in rank order.
  static const List<String> boardOutput = [
    'board',
    'boardDeleted',
    'boardRejected',
  ];

  /// `Board`.
  static const List<String> board = ['id', 'title', 'votes'];

  /// `BoardInput` case ids in rank order.
  static const List<String> boardInput = ['boardDelete', 'boardPatch'];

  /// `BoardPatch`.
  static const List<String> boardPatch = ['title', 'votes'];
}
