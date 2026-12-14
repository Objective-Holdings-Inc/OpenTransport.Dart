// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
/// An `AccountStreamMessage` that is not `sealed`: the generated `switch` over it is not exhaustive.
library;

import 'package:collection/collection.dart';
import 'package:open_transport/open_transport.dart';
import 'package:uuid/uuid_value.dart';

import '../existing_contracts.dart' show AccountSummary, ConnectorKind;

export '../existing_contracts.dart'
    hide
        AccountAuthorize,
        AccountConnect,
        AccountOpen,
        AccountRefused,
        AccountRemove,
        AccountSnapshot,
        AccountStreamMessage;

/// The union, not `sealed`.
abstract class AccountStreamMessage {
  /// Creates a message.
  const AccountStreamMessage();
}

/// The server asks the user to authorize an account at a URL.
final class AccountAuthorize extends AccountStreamMessage {
  /// Creates the request.
  const AccountAuthorize({required this.accountId, required this.authorizeUrl});

  /// The account.
  final UuidValue accountId;

  /// Where the user authorizes.
  final UriValue authorizeUrl;

  @override
  bool operator ==(Object other) =>
      other is AccountAuthorize &&
      other.accountId == accountId &&
      other.authorizeUrl == authorizeUrl;

  @override
  int get hashCode => Object.hash(accountId, authorizeUrl);
}

/// The client asks to connect a new account.
final class AccountConnect extends AccountStreamMessage {
  /// Creates the request.
  const AccountConnect({required this.kind, required this.label});

  /// The kind of connector.
  final ConnectorKind kind;

  /// The label of the new account.
  final String label;

  @override
  bool operator ==(Object other) =>
      other is AccountConnect && other.kind == kind && other.label == label;

  @override
  int get hashCode => Object.hash(kind, label);
}

/// The client opens the stream; the server answers with a snapshot.
final class AccountOpen extends AccountStreamMessage {
  /// Creates the request.
  const AccountOpen();

  @override
  bool operator ==(Object other) => other is AccountOpen;

  @override
  int get hashCode => (AccountOpen).hashCode;
}

/// The server refused a request of the client and keeps the stream.
final class AccountRefused extends AccountStreamMessage {
  /// Creates the refusal.
  const AccountRefused({required this.accountId, required this.reason});

  /// The account the request named, if any.
  final UuidValue? accountId;

  /// Why.
  final String reason;

  @override
  bool operator ==(Object other) =>
      other is AccountRefused &&
      other.accountId == accountId &&
      other.reason == reason;

  @override
  int get hashCode => Object.hash(accountId, reason);
}

/// The client asks to remove an account.
final class AccountRemove extends AccountStreamMessage {
  /// Creates the request.
  const AccountRemove({required this.accountId});

  /// The account.
  final UuidValue accountId;

  @override
  bool operator ==(Object other) =>
      other is AccountRemove && other.accountId == accountId;

  @override
  int get hashCode => accountId.hashCode;
}

/// The server sends every account of the caller.
final class AccountSnapshot extends AccountStreamMessage {
  /// Creates the snapshot.
  const AccountSnapshot({required this.accounts});

  /// The accounts.
  final List<AccountSummary> accounts;

  @override
  bool operator ==(Object other) =>
      other is AccountSnapshot &&
      const ListEquality<AccountSummary>().equals(other.accounts, accounts);

  @override
  int get hashCode => const ListEquality<AccountSummary>().hash(accounts);
}
