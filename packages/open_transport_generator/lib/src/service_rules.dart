import 'catalog_model.dart';
import 'dart_names.dart';
import 'finding.dart';

/// The kinds of a path parameter that need no declared type (OT-CAT-062).
const Set<String> pathKinds = {
  'int8',
  'int16',
  'int32',
  'int64',
  'int128',
  'uint8',
  'uint16',
  'uint32',
  'uint64',
  'uint128',
  'boolean',
  'string',
  'uuid',
  'date',
  'time',
  'datetime',
};

/// The transport lists OT-CAT-061 allows, in this order.
const List<List<String>> transportSets = [
  ['rest'],
  ['rest', 'websocket', 'webtransport'],
  ['websocket', 'webtransport'],
];

final RegExp _pathPattern = RegExp(
  r'^([A-Za-z0-9][A-Za-z0-9._-]*|\{[a-z][A-Za-z0-9]*\})(/([A-Za-z0-9][A-Za-z0-9._-]*|\{[a-z][A-Za-z0-9]*\}))*$',
);

final RegExp _mountPattern = RegExp(
  r'^\.?[A-Za-z0-9][A-Za-z0-9._-]*(/\.?[A-Za-z0-9][A-Za-z0-9._-]*)*$',
);

final RegExp _pathParam = RegExp(r'\{([a-z][A-Za-z0-9]*)\}');

/// The route with every `{name}` replaced by `{}`; literals keep their case.
String routeNormalize(String route) => route.replaceAll(_pathParam, '{}');

/// The route as a template, folded to lower case.
String routeFold(String route) => routeNormalize(route).toLowerCase();

/// The names of the `{name}` parameters of a route, in order.
List<String> routeNames(String route) => [
  for (final m in _pathParam.allMatches(route)) m.group(1)!,
];

/// Joins non-empty path segments with `/`.
String joinPath(Iterable<String?> segments) =>
    segments.where((s) => s != null && s.isNotEmpty).join('/');

/// Members C# or Dart define on every object (OT-CAT-092), as lowered names.
const Set<String> catalogReservedMemberNames = {
  'equals',
  'getHashCode',
  'toString',
  'getType',
  'referenceEquals',
  'memberwiseClone',
  'finalize',
  'equalityContract',
  'deconstruct',
  'printMembers',
  'hashCode',
  'runtimeType',
  'noSuchMethod',
  'copyWith',
  'identical',
  'print',
};

/// The core type identifiers of Dart that a lowered operation name must not hide (OT-CAT-093).
const Set<String> dartCoreTypeIdentifiers = {
  'bool',
  'double',
  'dynamic',
  'int',
  'num',
};

/// The names of the parameters that a generator adds to the method of every operation (OT-CAT-095): a path parameter of
/// one of these names is refused at its name, whether or not the operation has a request or lists the session transports.
const Set<String> generatorAddedParameterNames = {
  'request',
  'cancellationToken',
  'call',
  'session',
};

/// The reserved words of Dart plus `await` and `yield` (OT-CAT-093).
const Set<String> dartReservedWords = {
  'assert',
  'await',
  'break',
  'case',
  'catch',
  'class',
  'const',
  'continue',
  'default',
  'do',
  'else',
  'enum',
  'extends',
  'false',
  'final',
  'finally',
  'for',
  'if',
  'in',
  'is',
  'new',
  'null',
  'rethrow',
  'return',
  'super',
  'switch',
  'this',
  'throw',
  'true',
  'try',
  'var',
  'void',
  'while',
  'with',
  'yield',
};

/// The rules of spec/catalog.md sections 7 and 8 over the services of a shape-valid catalog.
final class ServiceRules {
  /// Creates the rules.
  ServiceRules(this._add, this._resolve, this._typeOf, this._declaredNames);

  final void Function(String code, String path, String message) _add;
  final TypeRef? Function(String text, String path) _resolve;
  final TypeDecl? Function(String name) _typeOf;
  final Iterable<String> _declaredNames;

  final Map<ObjectDecl, bool> _lacksUuidIdOf = {};
  final Map<UnionDecl, Set<String>> _caseTypes = {};
  final Map<String, String> _composedPaths = {};
  final Map<String, String> _foldedPaths = {};
  final Map<String, String> _mounts = {};

  /// The mounts by the folded routes they take (the mount, and the mount with `-ws`).
  final Map<String, ({String mount, String path})> _mountRoutes = {};
  final List<(String name, String path)> _clientNames = [];
  final Set<String> _serviceIds = {};
  final Set<String> _reservedRoutes = {};

  /// The hub roots by their folded route, with the pointer of the pattern that took it (OT-CAT-070).
  final Map<String, String> _hubRoots = {};

  /// The lengths of the reserved routes: a path is below one only at a prefix of one of these lengths.
  final Set<int> _reservedRouteLengths = {};

  /// Runs every service rule and returns the services when the document is still usable.
  List<ServiceDecl> run(List<RawService> services) {
    for (final service in services) {
      for (final hub in service.hubs) {
        final route = routeFold(
          joinPath([service.pattern, hub.pattern, 'client']),
        );
        _reservedRoutes.add(route);
        _reservedRouteLengths.add(route.length);
      }
    }

    final ids = <String, String>{};
    final decls = <ServiceDecl>[];
    for (final service in services) {
      if (!ids.containsKey(service.id)) {
        ids[service.id] = service.path;
      } else {
        _add(
          'duplicate-service-id',
          pointer(service.path, 'id'),
          "the service id '${service.id}' is already used at ${ids[service.id]}",
        );
      }
      decls.add(_checkService(service));
    }
    _checkMountsAgainstPaths();
    _checkGeneratedNames();
    return decls;
  }

  void _checkMountsAgainstPaths() {
    final folded = <String, String>{};
    for (final entry in _composedPaths.entries) {
      folded.putIfAbsent(routeFold(entry.key), () => entry.value);
    }
    for (final mount in _mounts.entries) {
      for (final route in [mount.key, '${mount.key}-ws']) {
        final restPath = folded[routeFold(route)];
        if (restPath != null) {
          _add(
            'duplicate-mount',
            pointer(mount.value, 'mount'),
            "the route '$route' of the session at '${mount.key}' is also the REST path of $restPath, compared without regard to case (OT-CAT-070)",
          );
        }
      }
    }
  }

  void _checkGeneratedNames() {
    final seen = <String, String>{};
    for (final name in _declaredNames) {
      seen.putIfAbsent(name.toLowerCase(), () => "the type '$name'");
    }
    for (final (name, path) in _clientNames) {
      final key = name.toLowerCase();
      final other = seen[key];
      if (other != null) {
        _add(
          'generated-name-collision',
          path,
          "the generated client name '$name' is already the name (in any case) of $other (OT-CAT-091)",
        );
      } else {
        seen[key] = 'the client generated at $path';
      }
    }
  }

  ServiceDecl _checkService(RawService service) {
    final path = service.path;
    final servicePattern = service.pattern;
    if (servicePattern != null && !_pathPattern.hasMatch(servicePattern)) {
      _add(
        'invalid-pattern',
        pointer(path, 'pattern'),
        "'$servicePattern' is not a path pattern (OT-CAT-070)",
      );
    }
    final mount = service.mount;
    if (mount != null && !_mountPattern.hasMatch(mount)) {
      _add(
        'invalid-pattern',
        pointer(path, 'mount'),
        "'$mount' is not a relative path of literal segments with no leading or trailing '/' (OT-CAT-070)",
      );
    }
    if (mount != null) {
      for (final route in [mount, '$mount-ws']) {
        final other = _mountRoutes[routeFold(route)];
        if (other != null) {
          _add(
            'duplicate-mount',
            pointer(path, 'mount'),
            "the mount '$mount' collides with the mount '${other.mount}' of ${other.path} on the route '$route', compared without regard to case: the server cannot route two services to one endpoint (OT-CAT-070)",
          );
          break;
        }
      }
      if (!_mounts.containsKey(mount)) {
        _mounts[mount] = path;
        // The first mount to take a route keeps it, so a later one is told of the first.
        for (final route in [mount, '$mount-ws']) {
          _mountRoutes.putIfAbsent(
            routeFold(route),
            () => (mount: mount, path: path),
          );
        }
      }
    }
    if (_serviceIds.add(service.id)) {
      _clientNames.add(('${pascal(service.id)}Client', pointer(path, 'id')));
    }
    var sessionOperations = 0;
    final names = <String, String>{};
    final operations = <OperationDecl>[];
    for (final operation in service.operations) {
      sessionOperations += _checkOperation(
        operation,
        servicePattern,
        null,
        inHub: false,
        hubHasPush: false,
        names: names,
        clientName: '${pascal(service.id)}Client',
      );
      _checkAnonymous(
        operation,
        effectiveRoles: service.security?.roles,
        inRecordHub: false,
      );
      operations.add(_operationDecl(operation, servicePattern, null));
    }
    final hubIds = <String, String>{};
    final hubs = <HubDecl>[];
    for (final hub in service.hubs) {
      final hubPath = hub.path;
      if (hubIds.containsKey(hub.id)) {
        _add(
          'duplicate-hub-id',
          pointer(hubPath, 'id'),
          "the hub id '${hub.id}' is already used at ${hubIds[hub.id]}",
        );
      } else {
        hubIds[hub.id] = hubPath;
        _clientNames.add((
          '${pascal(hub.id)}HubClient',
          pointer(hubPath, 'id'),
        ));
      }
      final hubPattern = hub.pattern;
      if (_reservedRoutes.contains(
        routeFold(joinPath([servicePattern, hubPattern])),
      )) {
        _add(
          'reserved-pattern',
          pointer(hubPath, 'pattern'),
          "the hub root '${joinPath([servicePattern, hubPattern])}' is the route of the client channel of another hub, which is reserved (OT-CAT-061)",
        );
      }
      // A hub is identified by its root path: compared as a route template and without regard to case, across the services
      // of the catalog (OT-CAT-070).
      final rootFold = routeFold(joinPath([servicePattern, hubPattern]));
      final rootOwner = _hubRoots[rootFold];
      if (rootOwner != null) {
        _add(
          'duplicate-path',
          pointer(hubPath, 'pattern'),
          "the hub root '${joinPath([servicePattern, hubPattern])}' is the root of $rootOwner, compared as a route template and without regard to case: a hub is identified by its root path (OT-CAT-070)",
        );
      } else {
        _hubRoots[rootFold] = hubPath;
      }
      if (!_pathPattern.hasMatch(hubPattern)) {
        _add(
          'invalid-pattern',
          pointer(hubPath, 'pattern'),
          "'$hubPattern' is not a path pattern (OT-CAT-070)",
        );
      }
      final hubNames = <String, String>{};
      final hubOperations = <OperationDecl>[];
      for (final operation in hub.operations) {
        sessionOperations += _checkOperation(
          operation,
          servicePattern,
          hubPattern,
          inHub: true,
          hubHasPush: hub.operations.any((o) => o.shape == 'push'),
          names: hubNames,
          clientName: '${pascal(hub.id)}HubClient',
        );
        _checkAnonymous(
          operation,
          effectiveRoles: (hub.security ?? service.security)?.roles,
          inRecordHub: hub.record != null,
        );
        hubOperations.add(
          _operationDecl(operation, servicePattern, hubPattern),
        );
      }
      if (hub.record != null) {
        _checkRecord(hub);
      }
      hubs.add(
        HubDecl(
          id: hub.id,
          pattern: hub.pattern,
          security: hub.security,
          record: hub.record,
          operations: hubOperations,
          description: hub.description,
          obsolete: hub.obsolete,
          path: hub.path,
        ),
      );
    }
    if (sessionOperations > 0 && mount == null) {
      _add(
        'mount-required',
        path,
        "service '${service.id}' has $sessionOperations operation(s) on the session transports and declares no mount (OT-CAT-061)",
      );
    }
    return ServiceDecl(
      id: service.id,
      pattern: service.pattern,
      mount: service.mount,
      security: service.security,
      hubs: hubs,
      operations: operations,
      description: service.description,
      obsolete: service.obsolete,
      path: service.path,
    );
  }

  int _checkOperation(
    RawOperation operation,
    String? servicePattern,
    String? hubPattern, {
    required bool inHub,
    required bool hubHasPush,
    required Map<String, String> names,
    required String clientName,
  }) {
    final path = operation.path;
    final name = operation.name;
    final folded = name.toLowerCase();
    final sameName = names[folded];
    if (sameName != null) {
      _add(
        sameName == name ? 'duplicate-operation-name' : 'name-case-collision',
        pointer(path, 'name'),
        sameName == name
            ? "the operation name '$name' is used twice in one scope"
            : "the operation name '$name' differs from '$sameName' only in case: both would be one method name in generated code (OT-CAT-010)",
      );
    } else {
      names[folded] = name;
    }
    _checkOperationName(
      name,
      pointer(path, 'name'),
      clientName,
      hubHasPush: hubHasPush,
      isPush: operation.shape == 'push',
    );
    final pattern = operation.pattern;
    if (pattern.isNotEmpty && !_pathPattern.hasMatch(pattern)) {
      _add(
        'invalid-pattern',
        pointer(path, 'pattern'),
        "'$pattern' is not a path pattern (OT-CAT-070)",
      );
    }
    final composed = joinPath([servicePattern, hubPattern, pattern]);
    _checkComposedPath(composed, path);
    if (!inHub && operation.shape == 'push') {
      _add(
        'push-outside-hub',
        pointer(path, 'shape'),
        "'$name' is a push operation of a service: a push travels on the client channel of a hub, so it is declared in a hub (OT-CAT-061)",
      );
    }
    _checkParameters(operation, composed);
    _checkFrames(operation);
    return _checkTransports(operation, inHub) ? 1 : 0;
  }

  /// The rules of an anonymous operation (OT-CAT-120 and 121). The marker is on the operation alone, so the roles of
  /// its hub, else of its service, are what OT-CAT-121 judges. Each finding is at the pointer of the marker.
  void _checkAnonymous(
    RawOperation operation, {
    required List<String>? effectiveRoles,
    required bool inRecordHub,
  }) {
    if (!operation.anonymous) {
      return;
    }
    final marker = pointer(pointer(operation.path, 'security'), 'anonymous');
    if (operation.shape == 'push') {
      _add(
        'anonymous-on-push',
        marker,
        "'${operation.name}' is a push operation: the server calls a push and no client does, and it travels on the client channel of its hub, which is never anonymous (OT-CAT-120)",
      );
    }
    if (inRecordHub) {
      _add(
        'anonymous-on-record',
        marker,
        "'${operation.name}' is an operation of a record hub: the read and write checks of a record judge the principal of the session, which an anonymous caller has none of (OT-CAT-120)",
      );
    }
    if (effectiveRoles != null && effectiveRoles.isNotEmpty) {
      _add(
        'anonymous-with-roles',
        marker,
        "'${operation.name}' is anonymous and its effective roles are ${effectiveRoles.join(', ')}: an anonymous caller holds no role, so nobody could call it (OT-CAT-121)",
      );
    }
  }

  /// Whether [folded] is a reserved route or below one: it, or a prefix of it that ends before a `/`. Only the lengths of
  /// the reserved routes are tried, so a path of many segments costs nothing when there are few lengths.
  bool _isReservedRoute(String folded) {
    if (_reservedRoutes.contains(folded)) {
      return true;
    }
    for (final length in _reservedRouteLengths) {
      if (length < folded.length &&
          folded.codeUnitAt(length) == 0x2f &&
          _reservedRoutes.contains(folded.substring(0, length))) {
        return true;
      }
    }
    return false;
  }

  void _checkComposedPath(String composed, String path) {
    final template = routeNormalize(composed);
    final folded = routeFold(composed);
    if (_isReservedRoute(folded)) {
      _add(
        'reserved-pattern',
        pointer(path, 'pattern'),
        "the composed path '$composed' is the route of a hub's client channel or below it: the channel is protocol and a server-to-client call is a push operation, compared without regard to case (OT-CAT-061)",
      );
    }
    if (_composedPaths.containsKey(template)) {
      _add(
        'duplicate-path',
        pointer(path, 'pattern'),
        "the composed path '$composed' is the route '$template' of ${_composedPaths[template]}: parameter names do not tell routes apart (OT-CAT-070)",
      );
    } else {
      _composedPaths[template] = path;
      if (_foldedPaths.containsKey(folded)) {
        _add(
          'path-case-collision',
          pointer(path, 'pattern'),
          "the composed path '$composed' differs from the route '${_foldedPaths[folded]}' only in case: matching is ordinal, but a server that folds case would take them for one route (OT-CAT-070)",
        );
      } else {
        _foldedPaths[folded] = template;
      }
    }
  }

  void _checkOperationName(
    String name,
    String path,
    String clientName, {
    required bool hubHasPush,
    required bool isPush,
  }) {
    final lowered = lowerFirst(name);
    // OT-CAT-095: a name that the catalog chooses is not one that a generator adds to a client. The push itself is never a
    // method of the client, so it is not refused for its own name.
    if (!isPush && lowered == 'session') {
      _add(
        'generated-name-collision',
        path,
        "the operation name '$name' is, with its first letter lowered, the field 'session' that a generated Dart client holds (OT-CAT-095)",
      );
    } else if (!isPush && hubHasPush && name == 'OpenClientChannel') {
      _add(
        'generated-name-collision',
        path,
        "the operation name '$name' is the method that a generated client of a hub with a push opens the client channel with (OT-CAT-095)",
      );
    }
    if (dartReservedWords.contains(lowered)) {
      _add(
        'reserved-word',
        path,
        "the operation name '$name' is, with its first letter lowered, a reserved word of Dart: the generated method would not compile (OT-CAT-093)",
      );
    } else if (dartCoreTypeIdentifiers.contains(lowered)) {
      _add(
        'reserved-word',
        path,
        "the operation name '$name' is, with its first letter lowered, the name of a core type of Dart, which a method of that name hides inside the generated client (OT-CAT-093)",
      );
    } else if (catalogReservedMemberNames.contains(lowered)) {
      _add(
        'reserved-member-name',
        path,
        "the operation name '$name' is a member that C# or Dart defines on every object: the generated client method would clash with it (OT-CAT-092)",
      );
    } else if (name == clientName) {
      _add(
        'member-named-as-its-type',
        path,
        "the operation name '$name' is the name of its generated client: a C# method cannot have the name of its class (CS0542) (OT-CAT-092)",
      );
    }
  }

  void _checkParameters(RawOperation operation, String composed) {
    final path = operation.path;
    final braces = routeNames(composed);
    final names = [for (final p in operation.parameters) p.name];
    if (braces.toSet().length != braces.length) {
      _add(
        'duplicate-path-parameter',
        pointer(path, 'parameters'),
        "the path '$composed' names a parameter twice: a generated method would have two parameters of one name (OT-CAT-062)",
      );
    } else if (!_sameOrder(braces, names)) {
      _add(
        'path-parameter-mismatch',
        pointer(path, 'parameters'),
        "the path '$composed' has the braces [${braces.join(', ')}] and the parameters are [${names.join(', ')}]: they must match in order (OT-CAT-062)",
      );
    }
    for (var k = 0; k < operation.parameters.length; k++) {
      final param = operation.parameters[k];
      if (generatorAddedParameterNames.contains(param.name)) {
        _add(
          'reserved-parameter-name',
          '${pointer(pointer(path, 'parameters'), k)}/name',
          "the path parameter '${param.name}' is a parameter that every generated method of an operation adds itself: the method would have two parameters of one name (OT-CAT-095)",
        );
      }
      if (dartReservedWords.contains(param.name)) {
        _add(
          'reserved-word',
          '${pointer(pointer(path, 'parameters'), k)}/name',
          "the path parameter '${param.name}' is a reserved word of Dart (OT-CAT-093)",
        );
      } else if (dartCoreTypeIdentifiers.contains(param.name)) {
        _add(
          'reserved-word',
          '${pointer(pointer(path, 'parameters'), k)}/name',
          "the path parameter '${param.name}' has the name of a core type of Dart, which a parameter of that name hides inside the generated method (OT-CAT-093)",
        );
      }
      final typePath = '${pointer(pointer(path, 'parameters'), k)}/type';
      final expression = _resolve(param.typeText, typePath);
      if (expression == null) {
        continue;
      }
      final allowed = switch (expression) {
        KindRef(:final kind) => pathKinds.contains(kind),
        DeclRef(:final args) when args.isEmpty =>
          _typeOf(expression.name) is EnumDecl,
        _ => false,
      };
      if (!allowed) {
        _add(
          'invalid-parameter-type',
          typePath,
          "'$expression' has no canonical text in a URL path: use an integer kind, boolean, string, uuid, date, time, datetime or an enum (OT-CAT-062)",
        );
      }
    }
  }

  void _checkFrames(RawOperation operation) {
    final path = operation.path;
    final shape = operation.shape;
    final method = operation.method;
    final request = operation.requestText;
    final unary = shape == 'unary';
    final rest = operation.transports.contains('rest');
    // The `method` is the method of the REST route: an operation has one exactly when it lists `rest` (OT-CAT-060), at the
    // operation when it is missing and at the key when it is there.
    if (rest && method == null) {
      _add(
        'invalid-method',
        path,
        'an operation that lists rest has a method: GET, DELETE, POST or PATCH (OT-CAT-060)',
      );
    }
    if (!rest && method != null) {
      _add(
        'invalid-method',
        pointer(path, 'method'),
        "'$method' is the HTTP method of a REST route, and the operation lists no rest, so it has none: one operation has one spelling (OT-CAT-060)",
      );
    }
    if (rest &&
        (shape == 'server-stream' || shape == 'client-stream') &&
        (method == 'GET' || method == 'DELETE')) {
      _add(
        'invalid-method',
        pointer(path, 'method'),
        'a $shape operation listed on rest carries a request, and $method has no body: it uses POST or PATCH (OT-CAT-060)',
      );
    }
    if (shape == 'push') {
      if (request != null) {
        _add(
          'request-not-allowed',
          pointer(path, 'request'),
          'a push has no request: the server sends the response and the client sends nothing per call (OT-CAT-060)',
        );
      }
    } else if (unary) {
      if (rest && (method == 'GET' || method == 'DELETE') && request != null) {
        _add(
          'request-not-allowed',
          pointer(path, 'request'),
          'a unary $method has no body, so it has no request (OT-CAT-060)',
        );
      }
      if (rest && (method == 'POST' || method == 'PATCH') && request == null) {
        _add(
          'request-required',
          path,
          'a unary $method needs a request body type (OT-CAT-060)',
        );
      }
    } else if (request == null) {
      _add(
        'request-required',
        path,
        'a $shape operation needs the frame type the client sends (OT-CAT-060)',
      );
    }
    // OT-CAT-064: the request and the response of an operation, and the frames of a stream, are never null.
    if (request != null) {
      final resolved = _resolve(request, pointer(path, 'request'));
      if (resolved is NullableRef) {
        _add(
          'nullable-operation-type',
          pointer(path, 'request'),
          "'$resolved' is a nullable: the request and the response of an operation, and the frames of a stream, are never null (OT-CAT-064)",
        );
      }
    }
    final resolvedResponse = _resolve(
      operation.responseText,
      pointer(path, 'response'),
    );
    if (resolvedResponse is NullableRef) {
      _add(
        'nullable-operation-type',
        pointer(path, 'response'),
        "'$resolvedResponse' is a nullable: the request and the response of an operation, and the frames of a stream, are never null (OT-CAT-064)",
      );
    }
  }

  bool _checkTransports(RawOperation operation, bool inHub) {
    final path = operation.path;
    final shape = operation.shape;
    final transports = operation.transports;
    final text = '[${transports.join(', ')}]';
    final session = transports.contains('websocket');
    if (!transportSets.any(_sameOrderFn(transports))) {
      _add(
        'invalid-transports',
        pointer(path, 'transports'),
        "'${operation.name}' lists $text: the list is [rest], [rest, websocket, webtransport] or [websocket, webtransport], in this order (OT-CAT-061)",
      );
      return session;
    }
    final rest = transports.contains('rest');
    if (shape == 'duplex' || shape == 'push') {
      if (rest || !session) {
        _add(
          'invalid-transports',
          pointer(path, 'transports'),
          "'${operation.name}' is a $shape operation: it is served on the session pair only and is not projected to REST, it lists $text (OT-CAT-061)",
        );
      }
    } else if (!rest && !inHub) {
      _add(
        'invalid-transports',
        pointer(path, 'transports'),
        "'${operation.name}' is a $shape operation outside a hub: every client-initiated non-duplex operation outside a hub is also exposed as REST (design lock D1), it lists $text (OT-CAT-061)",
      );
    }
    if (inHub && !session) {
      _add(
        'invalid-transports',
        pointer(path, 'transports'),
        "'${operation.name}' is in a hub: a hub lives for its session connection, so its operations are on the session pair, it lists $text (OT-CAT-061)",
      );
    }
    return session;
  }

  void _checkRecord(RawHub hub) {
    final record = hub.record!;
    final hubPath = hub.path;
    final typeName = record.type;
    final patchName = record.patch;
    final recordType = _typeOf(typeName);
    if (recordType is! ObjectDecl) {
      _add(
        'unknown-type',
        '${pointer(hubPath, 'record')}/type',
        "the record type '$typeName' is not a declared object type",
      );
    } else if (recordType.isAbstract || recordType.parameters.isNotEmpty) {
      _add(
        'invalid-record-type',
        '${pointer(hubPath, 'record')}/type',
        "the record type '$typeName' must be a concrete, non-generic object type (OT-CAT-080)",
      );
    } else if (_lacksUuidId(recordType)) {
      _add(
        'invalid-record-type',
        '${pointer(hubPath, 'record')}/type',
        "the root ancestor of the record type '$typeName' declares no member 'id' of type uuid (OT-CAT-080)",
      );
    }
    final patchType = _typeOf(patchName);
    if (patchType is! ObjectDecl) {
      _add(
        'unknown-type',
        '${pointer(hubPath, 'record')}/patch',
        "the patch type '$patchName' is not a declared object type",
      );
    } else if (patchType.isAbstract || patchType.parameters.isNotEmpty) {
      _add(
        'invalid-record-type',
        '${pointer(hubPath, 'record')}/patch',
        "the patch type '$patchName' must be a concrete, non-generic object type (OT-CAT-080)",
      );
    }
    if (patchName == typeName) {
      _add(
        'invalid-record-type',
        '${pointer(hubPath, 'record')}/patch',
        "the patch type '$patchName' is the record type: a partial update is its own type, never a partly filled record (design lock D19, OT-CAT-080)",
      );
    }
    final openIndex = hub.operations.indexWhere(
      (o) => o.name == 'Open' && o.shape == 'duplex',
    );
    if (openIndex >= 0) {
      _checkOpen(hub.operations[openIndex], typeName, patchName);
    } else {
      _add(
        'record-operation-missing',
        pointer(hubPath, 'operations'),
        "the record hub '${hub.id}' has no operation named Open of shape duplex (OT-CAT-080)",
      );
    }
  }

  /// Whether the root of a record type's parent chain has no `id` member of type `uuid`; false when the chain ends in
  /// something other than an object. Each type is judged once, so the chains of many record types cost their total
  /// length.
  bool _lacksUuidId(ObjectDecl recordType) {
    final walked = <ObjectDecl>[];
    ObjectDecl current = recordType;
    bool result;
    while (true) {
      final known = _lacksUuidIdOf[current];
      if (known != null) {
        result = known;
        break;
      }
      walked.add(current);
      final parent = current.parent;
      if (parent == null) {
        result = !current.members.any(
          (m) => m.name == 'id' && m.type.toString() == 'uuid',
        );
        break;
      }
      final next = _typeOf(parent.name);
      if (next is! ObjectDecl) {
        result = false;
        break;
      }
      current = next;
    }
    for (final level in walked) {
      _lacksUuidIdOf[level] = result;
    }
    return result;
  }

  void _checkOpen(RawOperation open, String typeName, String patchName) {
    final path = open.path;
    final parameters = open.parameters;
    if (parameters.length != 1 ||
        parameters[0].name != 'id' ||
        parameters[0].typeText != 'uuid') {
      _add(
        'invalid-record-operation',
        pointer(path, 'parameters'),
        'Open takes exactly one path parameter, id of type uuid (OT-CAT-080)',
      );
    }
    if (!_carries(open.requestText, patchName)) {
      _add(
        'invalid-record-operation',
        pointer(path, 'request'),
        "the request of Open is the patch type '$patchName' or a union with a case of that type (design lock D19, OT-CAT-080)",
      );
    }
    if (!_carries(open.responseText, typeName)) {
      _add(
        'invalid-record-operation',
        pointer(path, 'response'),
        "the response of Open is the record type '$typeName' or a union with a case of that type (OT-CAT-080)",
      );
    }
  }

  bool _carries(String? expression, String typeName) {
    if (expression == typeName) {
      return true;
    }
    if (expression == null) {
      return false;
    }
    final decl = _typeOf(expression);
    if (decl is UnionDecl) {
      return _caseTypes
          .putIfAbsent(decl, () => {for (final c in decl.cases) c.type})
          .contains(typeName);
    }
    return false;
  }

  OperationDecl _operationDecl(
    RawOperation operation,
    String? servicePattern,
    String? hubPattern,
  ) {
    final request = operation.requestText == null
        ? null
        : _resolve(operation.requestText!, pointer(operation.path, 'request'));
    final response =
        _resolve(operation.responseText, pointer(operation.path, 'response')) ??
        const KindRef('json');
    return OperationDecl(
      name: operation.name,
      pattern: operation.pattern,
      shape: operation.shape,
      method: operation.method,
      transports: operation.transports,
      parameters: [
        for (var i = 0; i < operation.parameters.length; i++)
          PathParameterDecl(
            name: operation.parameters[i].name,
            type:
                _resolve(
                  operation.parameters[i].typeText,
                  '${pointer(pointer(operation.path, 'parameters'), i)}/type',
                ) ??
                const KindRef('string'),
            description: operation.parameters[i].description,
          ),
      ],
      request: request,
      response: response,
      problems: operation.problems,
      summary: operation.summary,
      description: operation.description,
      obsolete: operation.obsolete,
      anonymous: operation.anonymous,
      path: operation.path,
      composedPath: joinPath([servicePattern, hubPattern, operation.pattern]),
    );
  }
}

bool _sameOrder(List<String> a, List<String> b) {
  if (a.length != b.length) {
    return false;
  }
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) {
      return false;
    }
  }
  return true;
}

bool Function(List<String>) _sameOrderFn(List<String> transports) =>
    (set) => _sameOrder(set, transports);

/// A shape-valid service as the reader parsed it.
final class RawService {
  /// Creates a service.
  RawService({
    required this.id,
    required this.pattern,
    required this.mount,
    required this.security,
    required this.hubs,
    required this.operations,
    required this.description,
    required this.obsolete,
    required this.path,
  });

  /// The service id.
  final String id;

  /// The path prefix, or null when none.
  final String? pattern;

  /// The session mount, or null when the service is REST-only.
  final String? mount;

  /// The roles, or null when absent.
  final SecurityDecl? security;

  /// The hubs in document order.
  final List<RawHub> hubs;

  /// The service's own operations in document order.
  final List<RawOperation> operations;

  /// Free text, or null.
  final String? description;

  /// The obsolescence message, or null.
  final String? obsolete;

  /// The JSON pointer of the service.
  final String path;
}

/// A shape-valid hub as the reader parsed it.
final class RawHub {
  /// Creates a hub.
  RawHub({
    required this.id,
    required this.pattern,
    required this.security,
    required this.record,
    required this.operations,
    required this.description,
    required this.obsolete,
    required this.path,
  });

  /// The hub id.
  final String id;

  /// The hub's path segment.
  final String pattern;

  /// The roles, or null when the hub inherits.
  final SecurityDecl? security;

  /// The record marker, or null.
  final RecordDecl? record;

  /// The hub's operations in document order.
  final List<RawOperation> operations;

  /// Free text, or null.
  final String? description;

  /// The obsolescence message, or null.
  final String? obsolete;

  /// The JSON pointer of the hub.
  final String path;
}

/// A shape-valid operation as the reader parsed it.
final class RawOperation {
  /// Creates an operation.
  RawOperation({
    required this.name,
    required this.pattern,
    required this.shape,
    required this.method,
    required this.transports,
    required this.parameters,
    required this.requestText,
    required this.responseText,
    required this.problems,
    required this.summary,
    required this.description,
    required this.obsolete,
    required this.anonymous,
    required this.path,
  });

  /// The operation name.
  final String name;

  /// The path segment; empty means exactly the parent path.
  final String pattern;

  /// The call shape.
  final String shape;

  /// The HTTP method of the REST projection: present exactly when the operation lists `rest` (OT-CAT-060).
  final String? method;

  /// Where the operation is served, in catalog order.
  final List<String> transports;

  /// The path parameters in brace order.
  final List<RawPathParameter> parameters;

  /// The request type text, or null when the operation has no body.
  final String? requestText;

  /// The response type text.
  final String responseText;

  /// The listed problem statuses.
  final List<int> problems;

  /// A short summary, or null.
  final String? summary;

  /// Free text, or null.
  final String? description;

  /// The obsolescence message, or null.
  final String? obsolete;

  /// Whether the operation carries `security: { "anonymous": true }` (OT-CAT-120).
  final bool anonymous;

  /// The JSON pointer of the operation.
  final String path;
}

/// A shape-valid path parameter as the reader parsed it.
final class RawPathParameter {
  /// Creates a path parameter.
  RawPathParameter({
    required this.name,
    required this.typeText,
    required this.description,
  });

  /// The name, the same text as in the braces.
  final String name;

  /// The parameter type text.
  final String typeText;

  /// Free text, or null.
  final String? description;
}
