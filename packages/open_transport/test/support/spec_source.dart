/// Where the tests read the shared spec files from: the spec checkout on the VM, the embedded copies
/// (`tool/embed_vectors.dart`) in a browser.
abstract interface class SpecSource {
  /// A description of the place the files come from, for the test report.
  String get description;

  /// The text of the spec file [name], for example `ieee.json` or `slots.json`.
  Future<String> read(String name);
}
