// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
import 'dart:io';

import 'package:open_transport_generator/open_transport_generator.dart';

Future<void> main(List<String> arguments) async {
  exitCode = await runGenerator(arguments, out: stdout, err: stderr);
}
