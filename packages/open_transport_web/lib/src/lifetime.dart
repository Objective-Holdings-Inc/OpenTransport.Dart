// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
import 'browser_transport.dart';

/// Binds a Dart object to a [BrowserTransport] so a missed [BrowserLifetime.release]
/// still closes the browser session.
abstract interface class BrowserLifetime {
  /// Arms the finalizer for [owner].
  void bind(Object owner, BrowserTransport transport);

  /// Detaches the finalizer. A second call is a no-op.
  void release(Object owner);
}

/// A no-op lifetime for tests that do not attach a finalizer.
final class NoBrowserLifetime implements BrowserLifetime {
  /// Creates a lifetime that records nothing.
  const NoBrowserLifetime();

  @override
  void bind(Object owner, BrowserTransport transport) {}

  @override
  void release(Object owner) {}
}

/// Closes the browser transport when the Dart session is collected.
///
/// Package C owns native FFI finalizers. This is a `dart:core` [Finalizer] on
/// the JS WebTransport object. `WebTransport.close` runs with no session code
/// (`going-away`). Call `DuplexSession.close` in the ordinary path; GC is a
/// last resort.
final class FinalizerBrowserLifetime implements BrowserLifetime {
  /// Creates a lifetime that uses [Finalizer].
  const FinalizerBrowserLifetime();

  static final Finalizer<BrowserTransport> _finalizer = Finalizer(_close);

  static void _close(BrowserTransport transport) {
    transport.close(closeCode: 0, reason: '');
  }

  @override
  void bind(Object owner, BrowserTransport transport) {
    _finalizer.attach(owner, transport, detach: owner);
  }

  @override
  void release(Object owner) {
    _finalizer.detach(owner);
  }
}
