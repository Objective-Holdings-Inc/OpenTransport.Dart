// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
import 'package:open_transport/session.dart';

/// The base address in a page: [explicit], else the `--dart-define=OT_BASE_ADDRESS=<uri>` the
/// page was built with, else [configured] (the value of `OpenTransport:BaseAddress` that the host
/// page passes in).
///
/// A page has no process environment, so the define stands where the VM reads the environment
/// variable of the same name. A `--dart-define` is fixed when the page is built: a page that needs
/// a value it learns at run time (a session, a deployment) passes it as [explicit] or
/// [configured]. The page's own origin (`Uri.base`, `window.location`) is never used: the host
/// page injects the address.
///
/// [BaseAddress.resolve] judges the address (scheme `https` or `wss`, `ws` only for a loopback
/// host, no userinfo, query, fragment or port 0). Throws [BaseAddressException] naming the three
/// sources when none is set; there is no default host and no default port. Pass the result as
/// `url` of `connectBrowserSession`.
///
/// [injected] is the value of the define. It exists only so a test can give another value; a page
/// never passes it, because its default is the define the page was built with.
Uri browserBaseAddress({
  Uri? explicit,
  String? configured,
  String injected = const String.fromEnvironment('OT_BASE_ADDRESS'),
}) => BaseAddress.resolve(
  explicit: explicit,
  environment: injected,
  configured: configured,
);
