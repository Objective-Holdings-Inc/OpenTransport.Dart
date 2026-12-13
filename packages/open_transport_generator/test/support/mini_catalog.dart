// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
/// A small catalog with an object, an enum, flags, a union with members, a template and its closed use, a uuid
/// map and every container; the unit tests, the golden files and the CLI test generate from it.
const String miniCatalog = r'''
{
  "format": "1.0",
  "info": { "title": "Mini API", "version": "1.2" },
  "types": [
    { "name": "Circle", "entry": "object", "parent": "Shape",
      "members": [ { "name": "radius", "type": "int32", "position": 1 } ] },
    { "name": "Color", "entry": "enum", "underlying": "int32",
      "members": [ { "name": "red", "value": 1 }, { "name": "green", "value": 2 } ] },
    { "name": "Library", "entry": "object",
      "members": [
        { "name": "byId", "type": "map<uuid,Note>", "position": 0 },
        { "name": "page", "type": "Page<Note>", "position": 1 }
      ] },
    { "name": "Note", "entry": "object",
      "members": [
        { "name": "author", "type": "uuid", "position": 0 },
        { "name": "maybeScore", "type": "nullable<int32>", "position": 1 },
        { "name": "tags", "type": "list<string>", "position": 2 },
        { "name": "text", "type": "string", "description": "The text of the note.", "position": 3 }
      ] },
    { "name": "Page", "entry": "object", "parameters": ["T"],
      "members": [
        { "name": "items", "type": "list<T>", "position": 0 },
        { "name": "total", "type": "int32", "position": 1 }
      ] },
    { "name": "Rights", "entry": "enum", "underlying": "uint8", "flags": true,
      "members": [ { "name": "read", "value": 1 }, { "name": "write", "value": 2 } ] },
    { "name": "Shape", "entry": "union",
      "members": [ { "name": "name", "type": "string", "position": 0 } ],
      "cases": [ { "id": "circle", "type": "Circle", "tag": 0 }, { "id": "square", "type": "Square", "tag": 1 } ] },
    { "name": "Square", "entry": "object", "parent": "Shape",
      "members": [ { "name": "side", "type": "int32", "position": 1 } ] }
  ],
  "services": []
}
''';
