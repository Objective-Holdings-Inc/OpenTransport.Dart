import 'package:open_transport/session.dart';

/// The operations of `conformance/scenarios/session.catalog.json` this slice opens.
///
/// Effective `security.roles` (OT-CAT-121): the service is `["member"]`; `items` and `local`
/// inherit it; `alerts` is `["admin"]`; `public` is deny-all `[]` with `Welcome`, `Feed` and
/// `Submit` overriding to anonymous (`null`).
final class DeskCatalog implements OperationCatalog {
  /// Builds the desk catalog of version 2.1.
  DeskCatalog()
    : _operations = {
        'v1/items/get/{id}': _op('v1/items/get/{id}', CallShape.unary, [
          const ParameterSlot('id', SlotKind.uuid),
        ], _member),
        'v1/items/at/{index}/{day}': _op(
          'v1/items/at/{index}/{day}',
          CallShape.unary,
          const [
            ParameterSlot('index', SlotKind.int32),
            ParameterSlot('day', SlotKind.date),
          ],
          _member,
        ),
        'v1/items': _op('v1/items', CallShape.unary, const [], _member),
        'v1/items/link': _op(
          'v1/items/link',
          CallShape.unary,
          const [],
          _member,
        ),
        'v1/items/audit': _op(
          'v1/items/audit',
          CallShape.unary,
          const [],
          _admin,
        ),
        'v1/items/client': _op(
          'v1/items/client',
          CallShape.clientChannel,
          const [],
          _member,
        ),
        'v1/items/watch/{id}': _op(
          'v1/items/watch/{id}',
          CallShape.serverStream,
          [const ParameterSlot('id', SlotKind.uuid)],
          _member,
        ),
        'v1/items/chat/{id}': _op('v1/items/chat/{id}', CallShape.duplex, [
          const ParameterSlot('id', SlotKind.uuid),
        ], _member),
        'v1/items/notify': _op(
          'v1/items/notify',
          CallShape.push,
          const [],
          _member,
        ),
        'v1/items/remove/{id}': _op('v1/items/remove/{id}', CallShape.unary, [
          const ParameterSlot('id', SlotKind.uuid),
        ], _member),
        'v1/items/upload': _op(
          'v1/items/upload',
          CallShape.clientStream,
          const [],
          _member,
        ),
        'v1/alerts/client': _op(
          'v1/alerts/client',
          CallShape.clientChannel,
          const [],
          _admin,
        ),
        'v1/alerts/alert': _op(
          'v1/alerts/alert',
          CallShape.push,
          const [],
          _admin,
        ),
        'v1/alerts/raise': _op(
          'v1/alerts/raise',
          CallShape.unary,
          const [],
          _admin,
        ),
        'v1/boards/open/{id}': _op('v1/boards/open/{id}', CallShape.duplex, [
          const ParameterSlot('id', SlotKind.nullableUuid),
        ], _member),
        'v1/echo': _op('v1/echo', CallShape.unary, const [], _member),
        'v1/public/welcome': _op(
          'v1/public/welcome',
          CallShape.unary,
          const [],
          null,
        ),
        'v1/public/feed': _op(
          'v1/public/feed',
          CallShape.serverStream,
          const [],
          null,
        ),
        'v1/public/submit': _op(
          'v1/public/submit',
          CallShape.unary,
          const [],
          null,
        ),
        'v1/public/locked': _op(
          'v1/public/locked',
          CallShape.unary,
          const [],
          _denyAll,
        ),
        'v1/public/announce': _op(
          'v1/public/announce',
          CallShape.push,
          const [],
          _denyAll,
        ),
        'v1/public/client': _op(
          'v1/public/client',
          CallShape.clientChannel,
          const [],
          _denyAll,
        ),
        'v1/local/latest': _op(
          'v1/local/latest',
          CallShape.unary,
          const [],
          _member,
        ),
        'v1/local/follow': _op(
          'v1/local/follow',
          CallShape.serverStream,
          const [],
          _member,
        ),
        'v1/local/collect': _op(
          'v1/local/collect',
          CallShape.clientStream,
          const [],
          _member,
        ),
      };

  static const List<String> _member = ['member'];
  static const List<String> _admin = ['admin'];
  static const List<String> _denyAll = [];

  final Map<String, OperationDescriptor> _operations;

  @override
  String get version => '2.1';

  @override
  OperationDescriptor? tryGet(String key) => _operations[key];

  static OperationDescriptor _op(
    String key,
    CallShape shape,
    List<ParameterSlot> parameters,
    List<String>? roles,
  ) => OperationDescriptor(
    key: key,
    shape: shape,
    parameters: parameters,
    roles: roles,
    hubKey: shape == CallShape.push || shape == CallShape.clientChannel
        ? key.substring(0, key.lastIndexOf('/'))
        : null,
  );
}
