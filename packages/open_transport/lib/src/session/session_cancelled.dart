/// Thrown when a session handshake, read or refresh is cancelled.
final class SessionCancelled implements Exception {
  /// Creates a cancellation.
  const SessionCancelled();

  @override
  String toString() => 'SessionCancelled';
}
