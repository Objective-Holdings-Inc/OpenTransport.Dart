import 'call_shape.dart';
import 'parameter_slot.dart';

/// One operation or client channel of the session's service, as the catalog describes it.
final class OperationDescriptor {
  /// Builds a descriptor.
  ///
  /// [roles] is the effective `security.roles`: `null` means anonymous (no authentication or role
  /// gate; never a client channel or a `push`, OT-CAT-120), empty means fail-closed deny-all, and
  /// non-empty requires an authenticated principal holding at least one listed role (OT-SES-312,
  /// OT-SES-316). [parameters] and [roles] are copied.
  OperationDescriptor({
    required this.key,
    required this.shape,
    required List<ParameterSlot> parameters,
    required List<String>? roles,
    this.hubKey,
  }) : parameters = List<ParameterSlot>.unmodifiable(
         List<ParameterSlot>.of(parameters),
       ),
       roles = roles == null
           ? null
           : List<String>.unmodifiable(List<String>.of(roles)) {
    if (roles == null &&
        (shape == CallShape.clientChannel || shape == CallShape.push)) {
      throw ArgumentError.value(
        roles,
        'roles',
        'A client channel and a push are never anonymous (OT-CAT-120).',
      );
    }
  }

  /// The composed path.
  final String key;

  /// The shape.
  final CallShape shape;

  /// The parameters in catalog order.
  final List<ParameterSlot> parameters;

  /// The effective roles; `null` means anonymous and empty means deny-all (OT-SES-312, OT-SES-316).
  final List<String>? roles;

  /// The hub path of a `push` operation and of a client channel: the key of the hub's client channel without `/client`
  /// (OT-SES-610). Null for every other operation.
  final String? hubKey;

  /// Whether this stream lives on across a refresh and must be re-judged (OT-SES-253).
  bool get isLongLived =>
      shape == CallShape.serverStream ||
      shape == CallShape.duplex ||
      shape == CallShape.clientChannel;
}

/// The operations of one service mount.
abstract interface class OperationCatalog {
  /// The catalog `info.version` the server writes in `HELLO`.
  String get version;

  /// Looks up an operation key byte for byte (OT-SES-301).
  OperationDescriptor? tryGet(String key);
}
