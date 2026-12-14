import 'dart:developer';
import 'dart:isolate';

import 'package:vm_service/vm_service_io.dart';

/// Runs full garbage collections of this isolate group through the VM service until [done] holds, at
/// most [attempts] times, and returns whether it held.
///
/// That native finalizers have run when a full collection returns is VM behaviour, not a documented
/// guarantee, so a test collects until the state it asserts is reached and then asserts it; a state that
/// is never reached still fails the assertion. A collection clears every weak reference to an
/// unreachable object and runs native finalizers.
///
/// The service is started on a port the OS chooses when it is not running, and is never stopped here: it
/// belongs to the whole test process, in which `dart test` runs every test file as an isolate, so a file
/// that stopped it would take it from another file that waits on a collection (issue 104). Starting a
/// service that already runs changes nothing, and it ends with the test process.
Future<bool> collectGarbageUntil(
  bool Function() done, {
  int attempts = 5,
}) async {
  final info = await Service.controlWebServer(
    enable: true,
    silenceOutput: true,
  );
  final server = info.serverWebSocketUri;
  if (server == null) {
    throw StateError('the VM service did not start');
  }
  final service = await vmServiceConnectUri(server.toString());
  try {
    final isolate = Service.getIsolateId(Isolate.current);
    if (isolate == null) {
      throw StateError('this isolate has no VM service id');
    }
    for (var i = 0; i < attempts; i++) {
      await service.getAllocationProfile(isolate, gc: true);
      if (done()) {
        return true;
      }
    }
    return false;
  } finally {
    await service.dispose();
  }
}
