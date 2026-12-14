// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
/// The session layer of `spec/session.md` over an abstract duplex transport.
///
/// Serialization stays in `package:open_transport/open_transport.dart` (design lock D10). This
/// library is the Dart twin of `OpenTransport.Session`: handshake, refresh, drain, `OPEN`, and the
/// frame codec over a control stream, opened streams and datagrams. It does not bind QUIC or
/// WebTransport.
library;

export 'src/serialization/local_date.dart' show LocalDate;
export 'src/serialization/wire_reason.dart' show WireReason;
export 'src/session/session.dart';
