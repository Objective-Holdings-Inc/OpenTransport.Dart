import 'dart:typed_data';

import 'package:open_transport/session.dart';

import 'native/ffi_transport.dart';
import 'native/native_transport.dart';
import 'session/native_duplex.dart';

export 'base_address.dart';
export 'native/native_status.dart';
export 'native/native_transport.dart';
export 'session/native_duplex.dart'
    show NativeConnectException, NoNativeLifetime, openNativeSession;
export 'session/peer_close.dart';

/// Opens a WebTransport session on the Rust core.
///
/// [url] is the only address used. It is injected: there is no default host and no default port.
/// Take it from `nativeBaseAddress` (an explicit `Uri`, else `OT_BASE_ADDRESS`, else the
/// configuration value `OpenTransport:BaseAddress`). It reaches the core exactly as given.
///
/// [dangerousAllowAnyCertificate] skips certificate name and chain checks.
/// It is off by default and is for tests. Certificate hash pinning stays
/// available through [serverCertificateHashes]. The control stream is the
/// first bidirectional stream opened on connect.
///
/// Before a WebTransport session is established (before HTTP/3 `CONNECT`
/// succeeds and before any `HELLO` or application frame is sent), the native
/// core performs a bounded retry strictly when the peer aborts the initial
/// HTTP/3 `CONNECT` stream with `H3_SETTINGS_ERROR` (`0x109` / 265): on
/// `RESET_STREAM` while awaiting the `CONNECT` response, or on `STOP_SENDING`
/// while the `CONNECT` request is still being written (once the request write
/// completes, only `RESET_STREAM` triggers retry). It makes up to 3 total
/// attempts (2 retries) with 25 ms then 75 ms backoff, all within the single
/// [connectTimeout] budget. Connection-level `CONNECTION_CLOSE` (`0x109` or
/// any other code), non-265 errors, non-2xx responses, post-session failures,
/// and timeouts are never retried.
Future<DuplexSession> connectNativeSession({
  required Uri url,
  required SessionCodecKind codec,
  List<Uint8List> serverCertificateHashes = const [],
  bool dangerousAllowAnyCertificate = false,
  String? connectHost,
  Map<String, String> headers = const {},
  Duration idleTimeout = const Duration(
    seconds: SessionLimits.idleTimeoutSeconds,
  ),
  Duration keepAliveInterval = const Duration(
    seconds: SessionLimits.keepAliveIntervalSeconds,
  ),
  Duration connectTimeout = const Duration(seconds: 15),
  NativeTransport? transport,
  NativeLifetime? lifetime,
}) => openNativeSession(
  url: url,
  codec: codec,
  transport: transport ?? FfiNativeTransport.instance,
  lifetime: lifetime ?? FfiNativeTransport.lifetime,
  serverCertificateHashes: serverCertificateHashes,
  dangerousAllowAnyCertificate: dangerousAllowAnyCertificate,
  connectHost: connectHost,
  headers: headers,
  idleTimeout: idleTimeout,
  keepAliveInterval: keepAliveInterval,
  connectTimeout: connectTimeout,
);
