/// A `DuplexSession` that can close its side of the transport with no session close code (OT-SES-264).
///
/// A client that loses its connection (its control stream is lost to a failure of its own transport, or a write of a frame
/// of the control stream fails) must not write a close code: it ends the session as a lost connection. A transport that
/// implements this interface does that in `loseConnection`; the `SessionClient` checks for it. A transport that does not
/// is ended by the client with `cancelPending`, and the client reports the session closed `going-away` itself.
///
/// Implementing it is optional: a `DuplexSession` of a third party that does not is unaffected.
abstract interface class LostConnection {
  /// Closes this side of the transport with no session close code, as a connection that is gone: sets the close code
  /// `going-away` (so a transport that was not closed reports it, OT-SES-242), completes `whenClosed`, ends the reads that
  /// are pending, and writes nothing more. It does nothing when the session is closed already.
  void loseConnection();
}
