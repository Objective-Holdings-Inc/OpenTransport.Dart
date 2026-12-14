// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
import 'package:hooks/hooks.dart';
import 'package:native_toolchain_rust/native_toolchain_rust.dart';

/// Builds the Rust WebTransport core in `native/` for the target platform.
void main(List<String> args) async {
  await build(args, (input, output) async {
    await const RustBuilder(assetName: 'src/native/ot_ffi.dart')
        .run(input: input, output: output);
  });
}
