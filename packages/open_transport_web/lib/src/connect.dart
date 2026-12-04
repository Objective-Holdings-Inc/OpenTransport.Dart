import 'dart:typed_data';

import 'package:open_transport/session.dart';

import 'browser_transport.dart';
import 'lifetime.dart';
import 'session.dart';
import 'web_stub.dart' if (dart.library.js_interop) 'web_js.dart' as impl;

export 'browser_transport.dart';
export 'close_map.dart';
export 'lifetime.dart';
export 'session.dart' show BrowserConnectException, openBrowserSession;

/// Opens a WebTransport session on the browser `WebTransport` API.
///
/// The control stream is the first bidirectional stream opened after `ready`.
/// Certificate hash pinning stays available through [serverCertificateHashes].
/// CONNECT headers, `connectHost`, and skipping certificate checks are not
/// properties of the browser API and are not taken here.
Future<DuplexSession> connectBrowserSession({
  required Uri url,
  required SessionCodecKind codec,
  List<Uint8List> serverCertificateHashes = const [],
  Duration idleTimeout = const Duration(
    seconds: SessionLimits.idleTimeoutSeconds,
  ),
  Duration keepAliveInterval = const Duration(
    seconds: SessionLimits.keepAliveIntervalSeconds,
  ),
  Duration connectTimeout = const Duration(seconds: 15),
  BrowserTransportFactory? open,
  BrowserLifetime? lifetime,
}) => openBrowserSession(
  url: url,
  codec: codec,
  open: open ?? impl.openBrowserTransport,
  lifetime: lifetime ?? const FinalizerBrowserLifetime(),
  serverCertificateHashes: serverCertificateHashes,
  idleTimeout: idleTimeout,
  keepAliveInterval: keepAliveInterval,
  connectTimeout: connectTimeout,
);
