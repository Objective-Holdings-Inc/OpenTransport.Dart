// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
import 'package:open_transport/session.dart';

/// The operations of `conformance/scenarios/session.catalog.json` this slice opens.
final class DeskCatalog implements OperationCatalog {
  /// Builds the desk catalog of version 2.1.
  DeskCatalog()
    : _operations = {
        'v1/items/get/{id}': _op('v1/items/get/{id}', CallShape.unary, [
          const ParameterSlot('id', SlotKind.uuid),
        ], const []),
        'v1/items/at/{index}/{day}': _op(
          'v1/items/at/{index}/{day}',
          CallShape.unary,
          const [
            ParameterSlot('index', SlotKind.int32),
            ParameterSlot('day', SlotKind.date),
          ],
          const [],
        ),
        'v1/items': _op('v1/items', CallShape.unary, const [], const []),
        'v1/items/link': _op(
          'v1/items/link',
          CallShape.unary,
          const [],
          const [],
        ),
        'v1/items/client': _op(
          'v1/items/client',
          CallShape.clientChannel,
          const [],
          const [],
        ),
        'v1/items/watch/{id}': _op(
          'v1/items/watch/{id}',
          CallShape.serverStream,
          [const ParameterSlot('id', SlotKind.uuid)],
          const [],
        ),
        'v1/items/chat/{id}': _op('v1/items/chat/{id}', CallShape.duplex, [
          const ParameterSlot('id', SlotKind.uuid),
        ], const []),
        'v1/items/notify': _op(
          'v1/items/notify',
          CallShape.push,
          const [],
          const [],
        ),
        'v1/items/remove/{id}': _op('v1/items/remove/{id}', CallShape.unary, [
          const ParameterSlot('id', SlotKind.uuid),
        ], const []),
        'v1/items/upload': _op(
          'v1/items/upload',
          CallShape.clientStream,
          const [],
          const [],
        ),
        'v1/alerts/client': _op(
          'v1/alerts/client',
          CallShape.clientChannel,
          const [],
          const ['admin'],
        ),
        'v1/alerts/alert': _op(
          'v1/alerts/alert',
          CallShape.push,
          const [],
          const ['admin'],
        ),
        'v1/alerts/raise': _op(
          'v1/alerts/raise',
          CallShape.unary,
          const [],
          const ['admin'],
        ),
        'v1/boards/open/{id}': _op(
          'v1/boards/open/{id}',
          CallShape.duplex,
          [const ParameterSlot('id', SlotKind.nullableUuid)],
          const ['member'],
        ),
        'v1/echo': _op('v1/echo', CallShape.unary, const [], const ['member']),
        // The operations of hub `public`, which the catalog marks anonymous (OT-CAT-120): the hub lifts the role gate.
        'v1/public/welcome': _op(
          'v1/public/welcome',
          CallShape.unary,
          const [],
          const [],
        ),
        // The operations of hub `local`, which list the session pair only (OT-CAT-061) and carry no role gate.
        'v1/local/latest': _op(
          'v1/local/latest',
          CallShape.unary,
          const [],
          const [],
        ),
        'v1/local/follow': _op(
          'v1/local/follow',
          CallShape.serverStream,
          const [],
          const [],
        ),
        'v1/local/collect': _op(
          'v1/local/collect',
          CallShape.clientStream,
          const [],
          const [],
        ),
      };

  final Map<String, OperationDescriptor> _operations;

  @override
  String get version => '2.1';

  @override
  OperationDescriptor? tryGet(String key) => _operations[key];

  static OperationDescriptor _op(
    String key,
    CallShape shape,
    List<ParameterSlot> parameters,
    List<String> roles,
  ) => OperationDescriptor(
    key: key,
    shape: shape,
    parameters: parameters,
    roles: roles,
  );
}
