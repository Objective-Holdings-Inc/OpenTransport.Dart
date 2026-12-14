// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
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
