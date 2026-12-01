/// The optional seam between the OpenTransport `uuid` kind and `UuidValue` of `package:uuid`.
///
/// Application code holds identifiers as `UuidValue`; the wire codecs of `package:open_transport`
/// hold them as `WireUuid`, a plain value over the 16 bytes that depends on no uuid package. This
/// package is the only place the two meet, so the codecs never import `package:uuid`.
///
/// Both conversions go through the canonical lowercase text, so the wire grammar decides what is a
/// uuid: a `UuidValue` that holds anything else (uppercase, braces, no hyphens, which
/// `UuidValue.raw` allows) is refused with a `WireException`, never normalised.
library;

import 'package:open_transport/open_transport.dart';
import 'package:uuid/uuid_value.dart';

/// Converts a wire uuid to the `UuidValue` of application code.
extension WireUuidToUuidValue on WireUuid {
  /// The same 128 bits as a `UuidValue`.
  UuidValue toUuidValue() => UuidValue.fromString(toString());
}

/// Converts the `UuidValue` of application code to a wire uuid.
extension UuidValueToWireUuid on UuidValue {
  /// The same 128 bits as a `WireUuid`. Throws a `WireException` (`non-canonical-text`) when this
  /// value does not hold the canonical lowercase text.
  WireUuid toWireUuid() => WireUuid.parse(uuid);
}
