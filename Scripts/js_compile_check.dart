// The entry point of the browser bundle compile-and-scan gates:
//   dart compile js -o build/js_compile_check.js Scripts/js_compile_check.dart
//   dart compile wasm -o build/wasm_compile_check.wasm Scripts/js_compile_check.dart
//
// dart2js is not a supported run target (AGENTS.md, rule 4): on JavaScript `ensureExactIntegers()` makes every reader
// and writer refuse. But Flutter's web build always also builds the dart2js fallback of a `--wasm` build, so every
// library a Flutter web application imports must still COMPILE with dart2js (a 64-bit integer literal that
// JavaScript cannot represent is a compile error there, which once broke `RefreshSchedule.maxMicroseconds`).
// Both compiled bundles are then scanned by `Scripts/check_bundle_no_default_address.dart` with `--require-marker`
// checks to verify that the real base-address and connector implementations survived tree-shaking and contain no
// hardcoded default host or fixed port. This program is compiled only and never run.
import 'package:open_transport/decimal.dart';
import 'package:open_transport/open_transport.dart';
import 'package:open_transport/session.dart';
import 'package:open_transport_web/open_transport_web.dart';
import 'package:open_transport_websocket/open_transport_websocket.dart';

Future<void> main(List<String> args) async {
  // Branch on runtime-opaque `args` and pass runtime values into real calls so neither dart2js
  // nor dart2wasm can fold the branch or tree-shake the base-address and connector bodies away.
  if (args.isEmpty) {
    return;
  }
  final input = args.first;
  print(parseDecimalText(input));
  ensureExactIntegers();
  print(RefreshSchedule.maxMicroseconds);
  final resolved = BaseAddress.resolve(
    environment: args.length > 1 ? args[1] : null,
    configured: input,
  );
  final browserUri = browserBaseAddress(configured: input);
  final wsSession = await connectWebSocketSession(
    url: resolved,
    codec: SessionCodecKind.messagePack,
  );
  final webSession = await connectBrowserSession(
    url: browserUri,
    codec: SessionCodecKind.messagePack,
  );
  print('${wsSession.hashCode}:${webSession.hashCode}');
}
