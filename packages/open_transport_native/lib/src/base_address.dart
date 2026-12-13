// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
import 'dart:io';

import 'package:open_transport/session.dart';

/// The base address on the Dart VM: [explicit], else the environment variable
/// `OT_BASE_ADDRESS`, else [configured] (the value of `OpenTransport:BaseAddress` that the host
/// passes in).
///
/// The environment is `Platform.environment` unless [environment] is given, so a test or a host
/// that runs two clients passes its own map. Nothing is cached. Throws [BaseAddressException]
/// naming the three sources when none is set; there is no default host and no default port.
/// [BaseAddress.resolve] judges the address (scheme `https` or `wss`, `ws` only for a loopback
/// host, no userinfo, query, fragment or port 0).
/// Pass the result as `url` of `connectNativeSession`.
Uri nativeBaseAddress({
  Uri? explicit,
  String? configured,
  Map<String, String>? environment,
}) => BaseAddress.resolve(
  explicit: explicit,
  environment:
      (environment ?? Platform.environment)[BaseAddress.environmentName],
  configured: configured,
);
