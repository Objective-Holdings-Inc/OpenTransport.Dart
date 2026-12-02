import 'dart:io';

import 'package:open_transport_generator/open_transport_generator.dart';

Future<void> main(List<String> arguments) async {
  exitCode = await runGenerator(arguments, out: stdout, err: stderr);
}
