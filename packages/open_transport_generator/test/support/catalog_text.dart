// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
import 'dart:convert';

import 'package:open_transport_generator/open_transport_generator.dart';
import 'package:test/test.dart';

/// A catalog around [types] (JSON text of the entries).
String catalogOf(
  String types, {
  String services = '[]',
  String title = 't',
  String version = '1.0',
}) =>
    '{"format":"1.0","info":{"title":"$title","version":"1.0"},"types":[$types],"services":$services}'
        .replaceFirst('"version":"1.0"', '"version":"$version"');

/// The text of an object entry; [extra] is JSON text of more keys, ending with a comma.
String object(String name, String members, {String extra = ''}) =>
    '{"name":"$name","entry":"object",$extra"members":[$members]}';

/// The text of a member.
String member(String name, String type, int position, {String extra = ''}) =>
    '{"name":"$name","type":"$type","position":$position$extra}';

/// One unary POST that names [requestType] as a request, so a `clientDefault` on that type is request-only (OT-CAT-111).
String requestService(String requestType, {String responseType = 'Ack'}) =>
    '[{"id":"demo","mount":"demo","hubs":[],"operations":[{"name":"Send","pattern":"send","shape":"unary","method":"POST","transports":["rest","websocket","webtransport"],"parameters":[],"request":"$requestType","response":"$responseType","problems":[]}]}]';

/// One session GET whose path names a single parameter.
String sessionGetService(String paramName, String paramType) =>
    '[{"id":"demo","pattern":"v1","mount":"demo","hubs":[],"operations":[{"name":"Get","pattern":"get/{$paramName}","shape":"unary","method":"GET","transports":["rest","websocket","webtransport"],"parameters":[{"name":"$paramName","type":"$paramType"}],"response":"Ack","problems":[]}]}]';

/// One hub with [operations] JSON array text.
String sessionHubService(String operations) =>
    '[{"id":"demo","pattern":"v1","mount":"demo","hubs":[{"id":"notes","pattern":"notes","operations":$operations}],"operations":[]}]';

/// What the generator says about a refused catalog: `code path` per finding.
List<String> refused(String text, {List<String> uses = const []}) {
  try {
    readCatalog(withClosedUses(text, uses));
  } on CatalogRefusal catch (e) {
    return [for (final f in e.findings) '${f.code} ${f.path}'];
  }
  fail('the catalog was accepted');
}

/// The catalog [text] with the entries [uses] as its `closedUses` (OT-CAT-004); [text] is a JSON object.
String withClosedUses(String text, List<String> uses) => uses.isEmpty
    ? text
    : '${text.substring(0, text.lastIndexOf('}'))},"closedUses":${jsonEncode(uses)}}';

/// A type expression [depth] levels deep, lists and maps mixed by [seed]: every seed gives another expression, so a
/// class of such members shares no helper or alias between them.
String distinctNested(int depth, int seed) {
  final open = StringBuffer();
  for (var i = 0; i < depth; i++) {
    open.write(((seed >> (i % 20)) + i) % 3 == 0 ? 'map<' : 'list<');
  }
  return '$open${seed.isEven ? 'int32' : 'string'}${'>' * depth}';
}

/// One object `Box` with [count] members, each [depth] levels deep and each different.
String boxOfDeepMembers(int count, int depth) => catalogOf(
  object(
    'Box',
    [
      for (var i = 0; i < count; i++)
        member(
          'm${i.toString().padLeft(3, '0')}',
          distinctNested(depth, i * 7919 + 13),
          i,
        ),
    ].join(','),
  ),
);

/// [classes] objects, each with 22 distinct members of 64 levels: about 8,100 characters of type text, just under the
/// limit of one class, and about 4 MB of generated source each.
String classesAtLimit(int classes) => catalogOf(
  [
    for (var c = 0; c < classes; c++)
      object(
        'Box${c.toString().padLeft(4, '0')}',
        [
          for (var i = 0; i < 22; i++)
            member(
              'm${i.toString().padLeft(2, '0')}',
              distinctNested(64, c * 100003 + i * 7919 + 13),
              i,
            ),
        ].join(','),
      ),
  ].join(','),
);
