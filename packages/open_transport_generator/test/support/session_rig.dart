// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
import 'package:open_transport/session.dart';
import 'package:test/test.dart';

import '../../../open_transport/test/session/support/harness.dart';

/// A client that has completed its handshake against the in-memory session server of the harness, serving [catalog]
/// through [handler]. [token] is the credential the client presents; [validator] judges it. The harness and the client
/// are disposed when the calling test ends.
Future<SessionClient> connectSession({
  required SessionCodecKind codec,
  required OperationCatalog catalog,
  required OperationHandler handler,
  required CredentialValidator validator,
  required String token,
}) async {
  final harness = SessionHarness.startReady(
    codec: codec,
    catalog: catalog,
    handler: handler,
    validator: validator,
  );
  addTearDown(harness.dispose);
  final session = SessionClient(
    transport: harness.duplex.client,
    options: SessionClientOptions(
      catalogVersion: '1.0',
      clock: harness.time,
      enableAutoRefresh: false,
    ),
    tokens: (_) async => token,
  );
  addTearDown(session.dispose);
  await session.handshake();
  return session;
}

/// The operations of a fixture hub, by the composed path of the catalog (the key of each descriptor).
final class HubCatalog implements OperationCatalog {
  /// Serves [operations] at catalog version 1.0.
  HubCatalog(Iterable<OperationDescriptor> operations)
    : _operations = {
        for (final operation in operations) operation.key: operation,
      };

  final Map<String, OperationDescriptor> _operations;

  @override
  String get version => '1.0';

  @override
  OperationDescriptor? tryGet(String key) => _operations[key];
}

/// Bearer tokens that each hold a fixed list of roles; any other token is refused.
final class RoleTokenValidator implements CredentialValidator {
  /// Accepts the tokens of [rolesByToken] for 300 seconds.
  RoleTokenValidator(this.rolesByToken);

  /// The roles of each accepted token.
  final Map<String, List<String>> rolesByToken;

  @override
  Future<CredentialValidation> validate(String? token, DateTime now) async {
    final roles = rolesByToken[token];
    if (roles == null) {
      return CredentialValidation.refused;
    }
    return CredentialValidation.accept(
      SessionPrincipal(
        subject: 's1',
        issuer: 'https://issuer.example',
        roles: roles,
        issuedAt: now,
      ),
      expiry: now.add(const Duration(seconds: 300)),
    );
  }
}
