/// The state of an account.
enum AccountState {
  /// Waiting for the user.
  pending,

  /// In use.
  connected,

  /// Needs the user again.
  expired,

  /// Cannot be used.
  failed,
}
