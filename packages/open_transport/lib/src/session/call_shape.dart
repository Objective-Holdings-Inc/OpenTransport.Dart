/// The operation shapes of spec/session.md section 5.3.
enum CallShape {
  /// A unary call.
  unary,

  /// A server stream.
  serverStream,

  /// A client stream.
  clientStream,

  /// A duplex call, a record hub's `Open` included.
  duplex,

  /// A `push` operation; an `OPEN` of it is 405 (OT-SES-310).
  push,

  /// A hub's client channel, key `<hub path>/client`.
  clientChannel,
}
