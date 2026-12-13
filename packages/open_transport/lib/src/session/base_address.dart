// Copyright (c) 2026 Objective Holdings Inc.
// SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
// Source-available, not open source. Use is subject to LICENSE.md in the repository root.
/// The one place the address of an OpenTransport service comes from.
///
/// OpenTransport chooses no default host and no default port. The address is injected, by one of
/// three sources, in this order:
///
/// 1. an explicit `Uri`, passed to the connector or to [resolve];
/// 2. the environment variable [environmentName] (the VM; a page has no environment, so the
///    browser package reads the `--dart-define` of the same name, which is fixed when the page is
///    built);
/// 3. the configuration value [configurationName], a plain string the host passes in.
///
/// The first source that is set wins. A string that is empty or only whitespace is not set. A
/// source that is set is judged by one rule, and a refusal does not fall through to the next
/// source:
///
/// * the scheme is `https` or `wss`; `ws` is accepted only for a loopback host (an address that
///   came from outside must not turn a session into cleartext to a remote host, where the
///   `AUTHENTICATE` credential would travel in the clear); `http`, `ftp` and any other scheme are
///   refused;
/// * there is a host, no userinfo, no query, no fragment, and the port is not 0 (a port is the
///   one the host bound and reported, never 0);
/// * a string carries no control character (a trailing newline included); spaces around it are
///   trimmed. A zero port is judged on the text of a string: `Uri` drops it from a `ws` or `wss`
///   address while it parses, so an explicit `Uri` of those schemes cannot carry one.
///
/// The rule is the one of OpenTransport.NET. The Dart connectors take `https` only today
/// (`connectNativeSession`, `connectBrowserSession`) and refuse the rest themselves; this rule is
/// what a later WebSocket path may rely on. A refusal names the source and never shows the value
/// or its host. Nothing is cached: every call reads only its arguments.
abstract final class BaseAddress {
  /// The environment variable, and the `--dart-define` of a page, that carries the address.
  static const String environmentName = 'OT_BASE_ADDRESS';

  /// The configuration value, a key of the host's own configuration, that carries the address.
  static const String configurationName = 'OpenTransport:BaseAddress';

  /// The address from [explicit], else [environment] (the value of [environmentName]), else
  /// [configured] (the value of [configurationName]).
  ///
  /// An empty or whitespace-only [environment] or [configured] counts as not set, because an
  /// absent `--dart-define` reads as the empty string. Throws [BaseAddressException] when no
  /// source is set, or when the first source that is set breaks the rule of [BaseAddress].
  static Uri resolve({Uri? explicit, String? environment, String? configured}) {
    if (explicit != null) {
      return _checked(explicit, 'the Uri argument');
    }
    if (_isSet(environment)) {
      return _parsed(environment!, 'the environment variable $environmentName');
    }
    if (_isSet(configured)) {
      return _parsed(configured!, 'the configuration value $configurationName');
    }
    throw const BaseAddressException(
      'No base address was injected. Pass a Uri, set the environment variable '
      '$environmentName, or set the configuration value $configurationName. '
      'OpenTransport chooses no default host and no default port.',
    );
  }

  static bool _isSet(String? value) => value != null && value.trim().isNotEmpty;

  static Uri _parsed(String value, String source) {
    for (final unit in value.codeUnits) {
      if (unit < 0x20 || (unit >= 0x7f && unit <= 0x9f)) {
        throw _refused(source, 'it contains a control character');
      }
    }
    final text = value.trim();
    final uri = Uri.tryParse(text);
    if (uri == null) {
      throw _refused(source, 'it is not a URI');
    }
    // `Uri` drops a zero port from a `ws` or `wss` address, so a string is judged on its text.
    if (_authorityPort(text) case final port? when int.parse(port) == 0) {
      throw _refused(source, 'its port must not be 0');
    }
    return _checked(uri, source);
  }

  /// The digits of the port in the authority of [text], or null when it has none.
  static String? _authorityPort(String text) {
    final match = _portPattern.firstMatch(text);
    return match?.group(1);
  }

  static final RegExp _portPattern = RegExp(
    r'^[^:/?#]+://(?:[^/?#@]*@)?(?:\[[^\]/?#]*\]|[^/?#:\[\]]*):([0-9]+)(?:[/?#]|$)',
  );

  static Uri _checked(Uri uri, String source) {
    if (!uri.hasScheme) {
      throw _refused(source, 'it is not an absolute URI');
    }
    switch (uri.scheme) {
      case 'https' || 'wss':
        break;
      case 'ws' when _isLoopback(uri.host):
        break;
      case 'ws':
        throw _refused(source, 'ws is allowed only for a loopback host');
      default:
        throw _refused(source, 'its scheme must be https or wss');
    }
    if (uri.host.isEmpty) {
      throw _refused(source, 'it has no host');
    }
    if (uri.userInfo.isNotEmpty) {
      throw _refused(source, 'it must not carry credentials');
    }
    if (uri.hasQuery || uri.hasFragment) {
      throw _refused(source, 'it must not have a query or a fragment');
    }
    if (uri.hasPort && uri.port == 0) {
      throw _refused(source, 'its port must not be 0');
    }
    return uri;
  }

  static BaseAddressException _refused(String source, String reason) =>
      BaseAddressException(
        '$source is refused: $reason. The value is not shown, because it may '
        'carry a credential.',
      );

  /// Whether [host] (as `Uri.host` gives it: lower case, no brackets) is a loopback host: the
  /// name `localhost` or a name under it, an IPv4 address in `127.0.0.0/8`, `::1`, or an
  /// IPv4-mapped `127.0.0.0/8` address.
  static bool _isLoopback(String host) {
    if (host == 'localhost' || host.endsWith('.localhost')) {
      return true;
    }
    if (host.contains(':')) {
      if (host.contains('%')) {
        return false;
      }
      final bytes = Uri.parseIPv6Address(host);
      final upperZero = bytes.take(10).every((b) => b == 0);
      final isOne =
          bytes[10] == 0 &&
          bytes[11] == 0 &&
          bytes[12] == 0 &&
          bytes[13] == 0 &&
          bytes[14] == 0 &&
          bytes[15] == 1;
      final isMappedIPv4Loopback =
          bytes[10] == 0xff && bytes[11] == 0xff && bytes[12] == 127;
      return upperZero && (isOne || isMappedIPv4Loopback);
    }
    final parts = host.split('.');
    return parts.length == 4 &&
        parts.every(_octet.hasMatch) &&
        parts.every((p) => int.parse(p) <= 255) &&
        parts.first == '127';
  }

  static final RegExp _octet = RegExp(r'^[0-9]{1,3}$');
}

/// No base address was injected, or the one that was breaks the rule of [BaseAddress].
final class BaseAddressException implements Exception {
  /// A failure described by [message], which names the sources and never carries the value.
  const BaseAddressException(this.message);

  /// The failure text.
  final String message;

  @override
  String toString() => 'BaseAddressException: $message';
}
