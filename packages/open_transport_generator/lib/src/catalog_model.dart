/// A resolved type expression of a catalog (`catalog.md` section 5).
sealed class TypeRef {
  const TypeRef();

  /// The expression with every type parameter of [bound] replaced by its argument.
  TypeRef substitute(Map<String, TypeRef> bound);

  /// The canonical text, the only form (no space anywhere).
  @override
  String toString();

  @override
  bool operator ==(Object other) =>
      other is TypeRef && other.toString() == toString();

  @override
  int get hashCode => toString().hashCode;
}

/// One of the 27 leaf kinds.
final class KindRef extends TypeRef {
  /// Creates the kind [kind].
  const KindRef(this.kind);

  /// The kind id, for example `int32` or `uuid`.
  final String kind;

  @override
  TypeRef substitute(Map<String, TypeRef> bound) => this;

  @override
  String toString() => kind;
}

/// `list<T>`.
final class ListRef extends TypeRef {
  /// Creates a list of [item].
  const ListRef(this.item);

  /// The element type.
  final TypeRef item;

  @override
  TypeRef substitute(Map<String, TypeRef> bound) =>
      ListRef(item.substitute(bound));

  @override
  String toString() => 'list<$item>';
}

/// `map<V>` (string keys) or `map<uuid,V>`.
final class MapRef extends TypeRef {
  /// Creates a map to [value] with uuid keys when [uuidKey].
  const MapRef(this.value, {required this.uuidKey});

  /// The value type.
  final TypeRef value;

  /// Whether the keys are uuids; otherwise they are strings.
  final bool uuidKey;

  @override
  TypeRef substitute(Map<String, TypeRef> bound) =>
      MapRef(value.substitute(bound), uuidKey: uuidKey);

  @override
  String toString() => uuidKey ? 'map<uuid,$value>' : 'map<$value>';
}

/// `nullable<T>`.
final class NullableRef extends TypeRef {
  /// Creates a nullable [item].
  const NullableRef(this.item);

  /// The inner type, never nullable.
  final TypeRef item;

  @override
  TypeRef substitute(Map<String, TypeRef> bound) =>
      NullableRef(item.substitute(bound));

  @override
  String toString() => 'nullable<$item>';
}

/// The name of a declared type, with its arguments when it is a closed use of a template.
final class DeclRef extends TypeRef {
  /// Creates a use of the type [name] with [args].
  const DeclRef(this.name, [this.args = const []]);

  /// The type's name.
  final String name;

  /// The type arguments, empty for a plain type.
  final List<TypeRef> args;

  @override
  TypeRef substitute(Map<String, TypeRef> bound) => args.isEmpty
      ? this
      : DeclRef(name, [for (final a in args) a.substitute(bound)]);

  @override
  String toString() => args.isEmpty ? name : '$name<${args.join(',')}>';
}

/// A type parameter of the enclosing template.
final class ParamRef extends TypeRef {
  /// Creates a use of the parameter [name].
  const ParamRef(this.name);

  /// The parameter's name.
  final String name;

  @override
  TypeRef substitute(Map<String, TypeRef> bound) => bound[name] ?? this;

  @override
  String toString() => name;
}

/// A member of an object or a union's base level.
final class MemberDecl {
  /// Creates a member.
  const MemberDecl({
    required this.name,
    required this.type,
    required this.position,
    required this.order,
    required this.description,
    required this.obsolete,
    required this.path,
    this.hasClientDefault = false,
    this.clientDefault,
  });

  /// The wire name.
  final String name;

  /// The member's type, with type parameters as [ParamRef].
  final TypeRef type;

  /// The position the catalog carries (OT-WIRE-524).
  final int position;

  /// The explicit order within the level, or null.
  final int? order;

  /// Free text, or null.
  final String? description;

  /// The obsolescence message, or null.
  final String? obsolete;

  /// The JSON pointer of the member.
  final String path;

  /// Whether the catalog writes `clientDefault` on this member (OT-CAT-110), JSON null included.
  final bool hasClientDefault;

  /// The constant, when [hasClientDefault]: a [bool], a [BigInt], a [String], or null of a nullable member.
  final Object? clientDefault;
}

/// A type entry.
sealed class TypeDecl {
  const TypeDecl({
    required this.name,
    required this.description,
    required this.obsolete,
    required this.path,
  });

  /// The type's name.
  final String name;

  /// Free text, or null.
  final String? description;

  /// The obsolescence message, or null.
  final String? obsolete;

  /// The JSON pointer of the entry.
  final String path;
}

/// An `object` entry, a template when it has [parameters].
final class ObjectDecl extends TypeDecl {
  /// Creates an object entry.
  const ObjectDecl({
    required super.name,
    required super.description,
    required super.obsolete,
    required super.path,
    required this.parent,
    required this.parameters,
    required this.isAbstract,
    required this.members,
  });

  /// The base type (a [DeclRef] to an abstract object or a union), or null.
  final DeclRef? parent;

  /// The type parameter names, empty for a plain type.
  final List<String> parameters;

  /// Whether no value of the type exists.
  final bool isAbstract;

  /// The members this type declares itself, in document order.
  final List<MemberDecl> members;
}

/// A declared enum value.
final class EnumValue {
  /// Creates an enum value.
  const EnumValue({
    required this.name,
    required this.value,
    required this.description,
    required this.obsolete,
  });

  /// The member name as written (its first letter is lowered in Dart).
  final String name;

  /// The value, read losslessly.
  final BigInt value;

  /// Free text, or null.
  final String? description;

  /// The obsolescence message, or null.
  final String? obsolete;
}

/// An `enum` entry, `flags` when [isFlags].
final class EnumDecl extends TypeDecl {
  /// Creates an enum entry.
  const EnumDecl({
    required super.name,
    required super.description,
    required super.obsolete,
    required super.path,
    required this.underlying,
    required this.isFlags,
    required this.values,
  });

  /// The underlying integer kind.
  final String underlying;

  /// Whether the type is a flags type.
  final bool isFlags;

  /// The declared values, ascending by value and then by name: the catalog does not order them.
  final List<EnumValue> values;
}

/// A case of a union.
final class UnionCase {
  /// Creates a case.
  const UnionCase({required this.id, required this.type, required this.tag});

  /// The case id, the content of `$type` on JSON.
  final String id;

  /// The name of the case's object type.
  final String type;

  /// The tag, the rank of [id] among the case ids by UTF-8 bytes.
  final int tag;
}

/// A `union` entry.
final class UnionDecl extends TypeDecl {
  /// Creates a union entry.
  const UnionDecl({
    required super.name,
    required super.description,
    required super.obsolete,
    required super.path,
    required this.members,
    required this.cases,
  });

  /// The members of the union's own base level, in document order.
  final List<MemberDecl> members;

  /// The cases, ascending by tag.
  final List<UnionCase> cases;
}

/// A member of a type's whole chain with its type as it is for one closed use.
final class WireMember {
  /// Creates a wire member.
  const WireMember(this.decl, this.owner, this.type);

  /// The declaration (name, position, docs).
  final MemberDecl decl;

  /// The name of the type that declares it.
  final String owner;

  /// The member type with the closed use's arguments substituted.
  final TypeRef type;
}

/// A validated catalog, ready for the emitter.
final class Catalog {
  /// Creates a catalog; only the reader builds one.
  Catalog({
    required this.title,
    required this.apiVersion,
    required this.format,
    required this.types,
    required this.services,
    required this.closedUses,
  }) : _byName = {for (final t in types) t.name: t};

  /// `info.title`.
  final String title;

  /// `info.version`.
  final String apiVersion;

  /// The catalog format, for example `1.0`.
  final String format;

  /// Every type entry in document order.
  final List<TypeDecl> types;

  /// The services in document order.
  final List<ServiceDecl> services;

  /// The number of services.
  int get serviceCount => services.length;

  /// Every closed use of a template, ascending by text, with the uses its closing met.
  final List<DeclRef> closedUses;

  final Map<String, TypeDecl> _byName;

  /// The type named [name], or null.
  TypeDecl? type(String name) => _byName[name];

  /// The members of the whole chain of [name] used with [args], root first, in position order: the members of the
  /// parents with the parents' arguments substituted, then the type's own.
  List<WireMember> wireMembers(String name, [List<TypeRef> args = const []]) {
    // The chain is walked from the type up to its top, so the depth of a chain is no depth of the stack; the levels
    // are then joined top first and sorted once (positions are ranks over the whole chain, so they are unique).
    final levels = <List<WireMember>>[];
    var currentName = name;
    var currentArgs = args;
    final visited = <String>{};
    while (true) {
      if (!visited.add(currentName)) {
        throw StateError('$name has a parent cycle');
      }
      final decl = _byName[currentName];
      switch (decl) {
        case UnionDecl():
          levels.add([
            for (final m in decl.members) WireMember(m, decl.name, m.type),
          ]);
        case ObjectDecl():
          final bound = {
            for (var i = 0; i < decl.parameters.length; i++)
              decl.parameters[i]: currentArgs[i],
          };
          levels.add([
            for (final m in decl.members)
              WireMember(m, decl.name, m.type.substitute(bound)),
          ]);
          final parent = decl.parent;
          if (parent != null) {
            currentName = parent.name;
            currentArgs = [for (final a in parent.args) a.substitute(bound)];
            continue;
          }
        default:
          throw StateError('$currentName has no members');
      }
      return [for (final level in levels.reversed) ...level]
        ..sort((a, b) => a.decl.position.compareTo(b.decl.position));
    }
  }
}

/// A service of the catalog (`catalog.md` section 7).
final class ServiceDecl {
  /// Creates a service.
  const ServiceDecl({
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
  final List<HubDecl> hubs;

  /// The service's own operations in document order.
  final List<OperationDecl> operations;

  /// Free text, or null.
  final String? description;

  /// The obsolescence message, or null.
  final String? obsolete;

  /// The JSON pointer of the service.
  final String path;
}

/// A hub of a service.
final class HubDecl {
  /// Creates a hub.
  const HubDecl({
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
  final List<OperationDecl> operations;

  /// Free text, or null.
  final String? description;

  /// The obsolescence message, or null.
  final String? obsolete;

  /// The JSON pointer of the hub.
  final String path;
}

/// A record hub's type and patch (`catalog.md` OT-CAT-080).
final class RecordDecl {
  /// Creates a record marker.
  const RecordDecl({required this.type, required this.patch});

  /// The record object type name.
  final String type;

  /// The patch object type name.
  final String patch;
}

/// The `security` object as written (`catalog.md` 8.2, OT-CAT-100).
///
/// Absent `security` is not this type (`null` on the owner). Present `security` is this object:
/// [roles] `null` is anonymous (operation only), empty is deny-all, and a non-empty list is any-of.
final class SecurityDecl {
  /// Creates a security object as written.
  const SecurityDecl({this.roles});

  /// The `roles` value: `null` is anonymous, `[]` is deny-all, otherwise the listed roles.
  final List<String>? roles;
}

/// One operation (`catalog.md` OT-CAT-060 to 064).
final class OperationDecl {
  /// Creates an operation.
  const OperationDecl({
    required this.name,
    required this.pattern,
    required this.shape,
    required this.method,
    required this.transports,
    required this.parameters,
    required this.request,
    required this.response,
    required this.problems,
    required this.summary,
    required this.description,
    required this.obsolete,
    required this.security,
    required this.path,
    required this.composedPath,
  });

  /// The operation name; the generated method is this with the first letter lowered.
  final String name;

  /// The path segment; empty means exactly the parent path.
  final String pattern;

  /// The call shape: `unary`, `server-stream`, `client-stream`, `duplex`, or `push`.
  final String shape;

  /// The HTTP method of the REST projection: present exactly when the operation lists `rest` (OT-CAT-060).
  final String? method;

  /// Where the operation is served, in catalog order.
  final List<String> transports;

  /// The path parameters in brace order.
  final List<PathParameterDecl> parameters;

  /// The request type, or null when the operation has no body.
  final TypeRef? request;

  /// The response type.
  final TypeRef response;

  /// The listed problem statuses; 405 and 500 are implied.
  final List<int> problems;

  /// A short summary, or null.
  final String? summary;

  /// Free text, or null.
  final String? description;

  /// The obsolescence message, or null.
  final String? obsolete;

  /// The operation's `security` as written, or null when omitted (inherit; OT-CAT-100, OT-CAT-121).
  final SecurityDecl? security;

  /// Whether the catalog marks the operation anonymous (`security.roles: null`, OT-CAT-120): a session
  /// or a REST request without a principal can call it. The marker never changes a signature.
  bool get anonymous => security != null && security!.roles == null;

  /// The JSON pointer of the operation.
  final String path;

  /// The joined service, hub and operation patterns.
  final String composedPath;

  /// Whether the operation is served on the session pair.
  bool get isSession => transports.contains('websocket');
}

/// A path parameter; never nullable.
final class PathParameterDecl {
  /// Creates a path parameter.
  const PathParameterDecl({
    required this.name,
    required this.type,
    required this.description,
  });

  /// The name, the same text as in the braces.
  final String name;

  /// The parameter type.
  final TypeRef type;

  /// Free text, or null.
  final String? description;
}
