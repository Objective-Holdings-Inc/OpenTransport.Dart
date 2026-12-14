// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
/// Generates immutable Dart types, the strict OpenTransport codecs, and typed session clients from a catalog.
///
/// The command line is `dart run open_transport_generator:generate --config open_transport.yaml`; this library is
/// the same pipeline as functions: `readCatalog` checks a catalog, `generateCatalog` returns the text of every file.
library;

export 'src/catalog_model.dart';
export 'src/catalog_reader.dart' show readCatalog, readCatalogBytes;
export 'src/cli.dart' show runGenerator;
export 'src/config.dart' show GeneratorConfig;
export 'src/finding.dart' show CatalogRefusal, Finding;
export 'src/generator.dart' show generateCatalog, generatedMarker;
export 'src/lossless_json.dart' show NonIntegerNumber, parseLosslessJson;
