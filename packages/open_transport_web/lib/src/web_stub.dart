// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
import 'dart:typed_data';

import 'browser_transport.dart';

/// The VM and other non-JS targets have no `WebTransport` constructor.
Future<BrowserTransport> openBrowserTransport({
  required Uri url,
  required List<Uint8List> serverCertificateHashes,
  required List<String> protocols,
}) {
  throw UnsupportedError(
    'connectBrowserSession requires dart.library.js_interop, '
    'or a BrowserTransportFactory ($url, ${protocols.length} protocols, '
    '${serverCertificateHashes.length} hashes)',
  );
}
