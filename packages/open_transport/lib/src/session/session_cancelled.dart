/// Thrown when a session handshake, read or refresh is cancelled.
final class SessionCancelled implements Exception {
  /// Creates a cancellation, with the [cause] when a failure ended the session instead of the caller or the peer.
  const SessionCancelled({this.cause});

  /// The failure that ended the session when there was one: the transport that could not close it, for example. It is the
  /// failure itself, so it can hold text that the transport wrote: [toString] names its type and leaves the rest out, as
  /// a client never puts text of the peer or of a transport in a message (OT-SES-402, OT-SES-404).
  final Object? cause;

  @override
  String toString() {
    final cause = this.cause;
    return cause == null
        ? 'SessionCancelled'
        : 'SessionCancelled (the cause is a ${cause.runtimeType})';
  }
}
