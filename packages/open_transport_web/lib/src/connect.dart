// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
import 'dart:typed_data';

import 'package:open_transport/session.dart';

import 'browser_transport.dart';
import 'lifetime.dart';
import 'session.dart';
import 'web_stub.dart' if (dart.library.js_interop) 'web_js.dart' as impl;

export 'base_address.dart';
export 'browser_transport.dart';
export 'close_map.dart';
export 'lifetime.dart';
export 'session.dart' show BrowserConnectException, openBrowserSession;

/// Opens a WebTransport session on the browser `WebTransport` API.
///
/// [url] is the only address used. It is injected: there is no default host and no default port,
/// and the page's own origin is not assumed. Take it from `browserBaseAddress` (an explicit `Uri`,
/// else the `OT_BASE_ADDRESS` define, else the configuration value `OpenTransport:BaseAddress`).
/// It reaches the browser exactly as given.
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
