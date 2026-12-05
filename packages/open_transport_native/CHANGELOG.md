# Changelog

## 0.1.0

- `nativeBaseAddress` takes the connect address from an explicit `Uri`, else the environment variable
  `OT_BASE_ADDRESS`, else the configuration value `OpenTransport:BaseAddress` the host passes in, and throws
  `BaseAddressException` naming the three when none is set, and the rule of `BaseAddress` judges the value that is set
  (issue 31). There is no default host and no default
  port; nothing is cached. `test/handle_accounting_test.dart` no longer dials a fixed loopback address and port.
