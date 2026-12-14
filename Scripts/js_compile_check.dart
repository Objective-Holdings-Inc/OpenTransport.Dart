// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
// The entry point of the dart2js compile gate: `dart compile js -o <output> Scripts/js_compile_check.dart`.
//
// dart2js is not a supported run target (AGENTS.md, rule 4): on JavaScript `ensureExactIntegers()` makes every reader
// and writer refuse. But Flutter's web build always also builds the dart2js fallback of a `--wasm` build, so every
// library a Flutter web application imports must still COMPILE with dart2js. A 64-bit integer literal that
// JavaScript cannot represent is a compile error there (it once broke `RefreshSchedule.maxMicroseconds`). This file
// imports the libraries of the published packages a web application uses; CI compiles it and fails on any error.
// It is never run.
import 'package:open_transport/decimal.dart';
import 'package:open_transport/open_transport.dart';
import 'package:open_transport/session.dart';
import 'package:open_transport_web/open_transport_web.dart';
import 'package:open_transport_websocket/open_transport_websocket.dart';

void main() {
  // Referenced only so that every import is used (the analyzer requires it); the compiler judges every library of the
  // import closure either way, not just these symbols.
  final entries = <Object>[
    parseDecimalText,
    ensureExactIntegers,
    RefreshSchedule.maxMicroseconds,
    connectBrowserSession,
    connectWebSocketSession,
  ];
  print(entries.length);
}
