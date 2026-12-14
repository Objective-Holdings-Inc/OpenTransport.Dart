// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
/// One `ProblemError`: a JSON Pointer into the request and a message for the user (OT-SES-400).
final class ProblemError {
  /// Builds an error. [path] is the JSON Pointer; the empty string is the whole value.
  const ProblemError({required this.message, required this.path});

  /// The text for the user.
  final String message;

  /// The JSON Pointer (RFC 6901).
  final String path;
}

/// The RFC 9457 problem details of this protocol (OT-SES-400).
///
/// Members are in D17 order: detail, errors, status, title, type.
final class Problem {
  /// Builds a problem. A protocol problem uses the code itself as [title].
  const Problem({
    required this.status,
    required this.title,
    required this.type,
    this.detail,
    this.errors = const [],
  });

  /// A text or null.
  final String? detail;

  /// The validation errors; empty unless the problem is a validation problem.
  final List<ProblemError> errors;

  /// The HTTP status.
  final int status;

  /// A short text.
  final String title;

  /// An absolute URI.
  final String type;

  /// Whether [status] is one of the statuses OT-SES-401 names.
  bool get hasAllowedStatus =>
      status == 400 ||
      status == 401 ||
      status == 403 ||
      status == 404 ||
      status == 405 ||
      status == 409 ||
      status == 413 ||
      status == 422 ||
      status == 429 ||
      status == 500 ||
      status == 503;
}
