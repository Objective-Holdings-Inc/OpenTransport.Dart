// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
import 'dart:convert';

import 'spec_source.dart';

/// One case of a vector file (`vectors/README.md`, "Case format").
final class VectorCase {
  VectorCase._(this.file, this._json);

  /// The file the case comes from.
  final String file;

  final Map<String, Object?> _json;

  String get id => _json['id']! as String;
  String get kind => _json['kind']! as String;
  String get expect => _json['expect']! as String;
  String? get slot => _json['slot'] as String?;
  String? get status => _json['status'] as String?;
  String? get wire => _json['wire'] as String?;
  String? get input => _json['input'] as String?;
  String? get inputHex => _json['inputHex'] as String?;
  String? get reason => _json['reason'] as String?;
  String? get msgpack => _json['msgpack'] as String?;
  String? get json => _json['json'] as String?;
  String? get op => _json['op'] as String?;
  String? get mode => _json['mode'] as String?;
  String? get from => _json['from'] as String?;
  String? get to => _json['to'] as String?;
  Map<String, Object?>? get value => _asMap(_json['value']);
  Map<String, Object?>? get foldedValue => _asMap(_json['foldedValue']);
  Map<String, Object?>? get result => _asMap(_json['result']);
  List<Map<String, Object?>>? get operands {
    final list = _json['operands'] as List<Object?>?;
    return list?.map((e) => _asMap(e)!).toList();
  }

  static Map<String, Object?>? _asMap(Object? value) =>
      value == null ? null : (value as Map<String, Object?>);
}

/// A vector file read from the spec.
final class VectorFile {
  VectorFile._(this.name, this.cases);

  /// Reads the vector file [name] from [source].
  static Future<VectorFile> load(SpecSource source, String name) async {
    final decoded = jsonDecode(await source.read(name)) as Map<String, Object?>;
    final cases = (decoded['cases']! as List<Object?>)
        .map((e) => VectorCase._(name, e! as Map<String, Object?>))
        .toList();
    return VectorFile._(name, cases);
  }

  /// The file name, for example `ieee.json`.
  final String name;

  /// Every case, in file order.
  final List<VectorCase> cases;
}
