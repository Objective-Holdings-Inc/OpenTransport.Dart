// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
/// The DTOs of the duplex hub of the generator tests, written by hand: no `dart_mappable`, no generator. A class here is
/// what an application keeps in a package of its own; the generated codecs and the client are written against it
/// (`types_library: package:existing_contracts/existing_contracts.dart`).
library;

export 'src/account_grant.dart';
export 'src/account_index.dart';
export 'src/account_rights.dart';
export 'src/account_state.dart';
export 'src/account_stream_message.dart';
export 'src/account_summary.dart';
export 'src/connector_kind.dart';
export 'src/scope_mask.dart';
