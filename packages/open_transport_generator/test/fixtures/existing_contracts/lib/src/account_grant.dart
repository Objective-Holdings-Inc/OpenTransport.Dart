import 'account_rights.dart';
import 'scope_mask.dart';

/// What an account allows: two flags types as members.
final class AccountGrant {
  /// Builds a grant.
  const AccountGrant({required this.rights, required this.scope});

  /// The rights.
  final AccountRights rights;

  /// The scope.
  final ScopeMask scope;

  @override
  bool operator ==(Object other) =>
      other is AccountGrant && other.rights == rights && other.scope == scope;

  @override
  int get hashCode => Object.hash(rights, scope);

  @override
  String toString() => 'AccountGrant($rights, $scope)';
}
