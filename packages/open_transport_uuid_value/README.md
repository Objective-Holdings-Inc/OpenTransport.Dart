# open_transport_uuid_value

The optional seam between the OpenTransport `uuid` kind and `UuidValue` of `package:uuid`.

Application code holds identifiers as `UuidValue`. The wire codecs of
[`open_transport`](../open_transport) hold them as `WireUuid`, a value over the 16 bytes that depends on
no uuid package, so this package is the only place the two meet.

```dart
import 'package:open_transport_uuid_value/open_transport_uuid_value.dart';

final wire = id.toWireUuid(); // UuidValue -> WireUuid
final value = wire.toUuidValue(); // WireUuid -> UuidValue
```

Both conversions go through the canonical lowercase text. A `UuidValue` that holds anything else
(uppercase, braces, no hyphens) is refused with a `WireException`, never normalised.
