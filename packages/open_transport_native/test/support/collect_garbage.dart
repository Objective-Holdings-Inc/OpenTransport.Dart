import 'dart:developer';
import 'dart:isolate';

import 'package:vm_service/vm_service_io.dart';

/// Runs a full garbage collection of this isolate group through the VM service.
///
/// The service is started on a port the OS chooses and stopped again before this returns. A full
/// collection clears every weak reference to an unreachable object and runs native finalizers.
Future<void> collectGarbage() async {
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
    await service.getAllocationProfile(isolate, gc: true);
  } finally {
    await service.dispose();
    // The default of `enable` is false: this stops the service.
    await Service.controlWebServer();
  }
}
