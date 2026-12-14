// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
/// A browser WebTransport binding of an OpenTransport duplex session.
///
/// The native FFI binding is a separate package. This library wraps the
/// browser `WebTransport` API as a `DuplexSession`.
library;

export 'src/connect.dart';
