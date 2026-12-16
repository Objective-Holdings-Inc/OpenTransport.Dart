import 'protocol_tokens.dart';
import 'session_codec_kind.dart';
import 'session_slots.dart';
import 'session_transport_kind.dart';

/// A CONNECT or WebSocket upgrade as the session layer sees it (OT-SES-001, 005, 010, 012, 013).
///
/// The WebTransport binding is a later slice; this type is the check, not the transport.
final class SessionConnectRequest {
  /// Builds a request. [target] may include a query string or a fragment.
  SessionConnectRequest({
    required this.transport,
    required this.target,
    required this.offeredProtocols,
    this.origin,
    this.hasAuthorizationHeader = false,
  }) {
    final hash = target.indexOf('#');
    final withoutFragment = hash >= 0 ? target.substring(0, hash) : target;
    fragment = hash >= 0 ? target.substring(hash + 1) : null;
    final question = withoutFragment.indexOf('?');
    if (question < 0) {
      path = withoutFragment;
      query = null;
    } else {
      path = withoutFragment.substring(0, question);
      query = withoutFragment.substring(question + 1);
    }
  }

  /// The session transport.
  final SessionTransportKind transport;

  /// The request target as the client sent it.
  final String target;

  /// The path, without a query or a fragment.
  late final String path;

  /// The query string without the leading `?`, or null when there is none.
  late final String? query;

  /// The fragment without the leading `#`, or null when there is none.
  late final String? fragment;

  /// The offered protocol tokens, in preference order.
  final List<String> offeredProtocols;

  /// The `Origin`, or null.
  final String? origin;

  /// Whether the request carries an `Authorization` header (OT-SES-013).
  final bool hasAuthorizationHeader;

  /// Whether the target has a query string (the `?` is present).
  bool get hasQuery => query != null;

  /// Whether the target has a fragment (the `#` is present).
  bool get hasFragment => fragment != null;
}

/// The answer to a CONNECT or upgrade (OT-SES-005).
final class SessionConnectResponse {
  /// Builds a response. [protocol] is the chosen token on a success, and [slot] the slot that the session holds.
  SessionConnectResponse(this.status, this.protocol, {this.slot})
    : codec = protocol == null ? null : ProtocolTokens.codecOf(protocol);

  /// The slot of the accepted session, which the caller returns with `SessionSlot.release` when its transport has ended
  /// (including in a `try`/`finally` if completing the HTTP upgrade or response throws, so the slot is not leaked); null on a
  /// refusal, which holds none (OT-SES-005).
  final SessionSlot? slot;

  /// The HTTP status. A success has no body; a refusal has no body.
  final int status;

  /// The chosen protocol token, or null on a refusal.
  final String? protocol;

  /// The codec of [protocol], or null.
  final SessionCodecKind? codec;

  /// Whether the request was accepted.
  bool get accepted => status == 200 || status == 101;
}

/// The outcome of [SessionConnect.tryAcceptAnswer].
final class SessionConnectAnswer {
  /// An accepted answer of [codec].
  const SessionConnectAnswer.ok(this.codec) : accepted = true;

  /// A refused answer.
  const SessionConnectAnswer.refuse() : accepted = false, codec = null;

  /// Whether the client keeps the session.
  final bool accepted;

  /// The codec when [accepted] is true.
  final SessionCodecKind? codec;
}

/// The CONNECT and upgrade checks of spec/session.md section 2 (OT-SES-001, 005, 010, 012, 013).
abstract final class SessionConnect {
  /// Judges a CONNECT or upgrade against one service [mount].
  ///
  /// An accepted request has taken a slot of [slots], in the response: the caller returns it with `SessionSlot.release` when the
  /// transport of the session has ended, releasing `response.slot` in a `try`/`finally` if completing the HTTP upgrade or response
  /// throws so the slot is not leaked. A refused request holds none, and a request that passes every check of the request is answered 503
  /// with no body when the host drains or holds `maxSessions` sessions already (OT-SES-005).
  static SessionConnectResponse accept({
    required SessionConnectRequest request,
    required String mount,
    required List<String> allowedOrigins,
    required SessionSlots slots,
  }) {
    final expected = request.transport == SessionTransportKind.webSocket
        ? '/$mount-ws'
        : '/$mount';
    if (request.path != expected) {
      return SessionConnectResponse(404, null);
    }
    String? chosen;
    for (final token in request.offeredProtocols) {
      if (ProtocolTokens.codecOf(token) != null) {
        chosen = token;
        break;
      }
    }
    if (chosen == null) {
      return SessionConnectResponse(400, null);
    }
    if (request.origin != null) {
      var allowed = false;
      for (final origin in allowedOrigins) {
        if (origin == request.origin) {
          allowed = true;
          break;
        }
      }
      if (!allowed) {
        return SessionConnectResponse(403, null);
      }
    }
    if (request.hasQuery ||
        request.hasFragment ||
        request.hasAuthorizationHeader) {
      return SessionConnectResponse(400, null);
    }
    final slot = slots.tryTake();
    if (slot == null) {
      return SessionConnectResponse(503, null);
    }
    final status = request.transport == SessionTransportKind.webSocket
        ? 101
        : 200;
    return SessionConnectResponse(status, chosen, slot: slot);
  }

  /// Whether a client accepts the server's chosen token (OT-SES-010): it must be one the client offered.
  static SessionConnectAnswer tryAcceptAnswer(
    List<String> offered,
    String? answered,
  ) {
    if (answered == null) {
      return const SessionConnectAnswer.refuse();
    }
    final named = ProtocolTokens.codecOf(answered);
    if (named == null) {
      return const SessionConnectAnswer.refuse();
    }
    for (final token in offered) {
      if (token == answered) {
        return SessionConnectAnswer.ok(named);
      }
    }
    return const SessionConnectAnswer.refuse();
  }
}
