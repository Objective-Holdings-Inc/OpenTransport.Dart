// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
// Prints the base address that `nativeBaseAddress()` reads from the environment of this process,
// or `refused: <message>`. `base_address_test.dart` starts it with an environment of its own.
import 'package:open_transport/session.dart';
import 'package:open_transport_native/open_transport_native.dart';

void main() {
  try {
    print(nativeBaseAddress());
  } on BaseAddressException catch (e) {
    print('refused: ${e.message}');
  }
}
