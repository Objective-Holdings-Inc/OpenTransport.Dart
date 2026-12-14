// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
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
/// The service is started on a port the OS chooses when it is not running, and stopped again only then:
/// a service a test runner or a debugger enabled stays on.
Future<bool> collectGarbageUntil(
  bool Function() done, {
  int attempts = 5,
}) async {
  final wasRunning = (await Service.getInfo()).serverUri != null;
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
    if (!wasRunning) {
      // The default of `enable` is false: this stops the service this call started.
      await Service.controlWebServer();
    }
  }
}
