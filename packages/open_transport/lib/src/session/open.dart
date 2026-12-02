import 'slot_value.dart';

/// The `Open` protocol object: the operation key and its parameters (OT-SES-300, OT-SES-110).
final class Open {
  /// Builds an open. [operation] is compared byte for byte (OT-SES-301).
  const Open(this.operation, this.parameters);

  /// The operation key.
  final String operation;

  /// The parameter values in catalog order.
  final List<OpenParameter> parameters;
}

/// One named parameter of an `OPEN`.
final class OpenParameter {
  /// Builds a parameter.
  const OpenParameter(this.name, this.value);

  /// The catalog name.
  final String name;

  /// The value.
  final SlotValue value;
}
