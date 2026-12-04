import 'package:hooks/hooks.dart';
import 'package:native_toolchain_rust/native_toolchain_rust.dart';

/// Builds the Rust WebTransport core in `native/` for the target platform.
void main(List<String> args) async {
  await build(args, (input, output) async {
    await const RustBuilder(assetName: 'src/native/ot_ffi.dart')
        .run(input: input, output: output);
  });
}
