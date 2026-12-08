// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
// ignore_for_file: type=lint
// ignore_for_file: invalid_use_of_protected_member
// ignore_for_file: unused_element, unnecessary_cast, override_on_non_overriding_member
// ignore_for_file: strict_raw_type, inference_failure_on_untyped_parameter

part of 'account_stream_message.dart';

class AccountAuthorizeMapper extends ClassMapperBase<AccountAuthorize> {
  AccountAuthorizeMapper._();

  static AccountAuthorizeMapper? _instance;
  static AccountAuthorizeMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = AccountAuthorizeMapper._());
      AccountStreamMessageMapper.ensureInitialized();
    }
    return _instance!;
  }

  @override
  final String id = 'AccountAuthorize';

  static UuidValue _$accountId(AccountAuthorize v) => v.accountId;
  static const Field<AccountAuthorize, UuidValue> _f$accountId = Field(
    'accountId',
    _$accountId,
    hook: SerializationRefused(),
  );
  static UriValue _$authorizeUrl(AccountAuthorize v) => v.authorizeUrl;
  static const Field<AccountAuthorize, UriValue> _f$authorizeUrl = Field(
    'authorizeUrl',
    _$authorizeUrl,
    hook: SerializationRefused(),
  );

  @override
  final MappableFields<AccountAuthorize> fields = const {
    #accountId: _f$accountId,
    #authorizeUrl: _f$authorizeUrl,
  };

  @override
  final MappingHook hook = const SerializationRefused();
  @override
  final MappingHook superHook = const SerializationRefused();

  static AccountAuthorize _instantiate(DecodingData data) {
    return AccountAuthorize(
      accountId: data.dec(_f$accountId),
      authorizeUrl: data.dec(_f$authorizeUrl),
    );
  }

  @override
  final Function instantiate = _instantiate;
}

mixin AccountAuthorizeMappable {
  AccountAuthorizeCopyWith<AccountAuthorize, AccountAuthorize, AccountAuthorize>
  get copyWith =>
      _AccountAuthorizeCopyWithImpl<AccountAuthorize, AccountAuthorize>(
        this as AccountAuthorize,
        $identity,
        $identity,
      );
  @override
  String toString() {
    return AccountAuthorizeMapper.ensureInitialized().stringifyValue(
      this as AccountAuthorize,
    );
  }

  @override
  bool operator ==(Object other) {
    return AccountAuthorizeMapper.ensureInitialized().equalsValue(
      this as AccountAuthorize,
      other,
    );
  }

  @override
  int get hashCode {
    return AccountAuthorizeMapper.ensureInitialized().hashValue(
      this as AccountAuthorize,
    );
  }
}

extension AccountAuthorizeValueCopy<$R, $Out>
    on ObjectCopyWith<$R, AccountAuthorize, $Out> {
  AccountAuthorizeCopyWith<$R, AccountAuthorize, $Out>
  get $asAccountAuthorize =>
      $base.as((v, t, t2) => _AccountAuthorizeCopyWithImpl<$R, $Out>(v, t, t2));
}

abstract class AccountAuthorizeCopyWith<$R, $In extends AccountAuthorize, $Out>
    implements AccountStreamMessageCopyWith<$R, $In, $Out> {
  @override
  $R call({UuidValue? accountId, UriValue? authorizeUrl});
  AccountAuthorizeCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  );
}

class _AccountAuthorizeCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, AccountAuthorize, $Out>
    implements AccountAuthorizeCopyWith<$R, AccountAuthorize, $Out> {
  _AccountAuthorizeCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<AccountAuthorize> $mapper =
      AccountAuthorizeMapper.ensureInitialized();
  @override
  $R call({UuidValue? accountId, UriValue? authorizeUrl}) => $apply(
    FieldCopyWithData({
      if (accountId != null) #accountId: accountId,
      if (authorizeUrl != null) #authorizeUrl: authorizeUrl,
    }),
  );
  @override
  AccountAuthorize $make(CopyWithData data) => AccountAuthorize(
    accountId: data.get(#accountId, or: $value.accountId),
    authorizeUrl: data.get(#authorizeUrl, or: $value.authorizeUrl),
  );

  @override
  AccountAuthorizeCopyWith<$R2, AccountAuthorize, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  ) => _AccountAuthorizeCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

class AccountStreamMessageMapper extends ClassMapperBase<AccountStreamMessage> {
  AccountStreamMessageMapper._();

  static AccountStreamMessageMapper? _instance;
  static AccountStreamMessageMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = AccountStreamMessageMapper._());
      AccountAuthorizeMapper.ensureInitialized();
      AccountConnectMapper.ensureInitialized();
      AccountOpenMapper.ensureInitialized();
      AccountRefusedMapper.ensureInitialized();
      AccountRemoveMapper.ensureInitialized();
      AccountSnapshotMapper.ensureInitialized();
    }
    return _instance!;
  }

  @override
  final String id = 'AccountStreamMessage';

  @override
  final MappableFields<AccountStreamMessage> fields = const {};

  @override
  final MappingHook hook = const SerializationRefused();
  static AccountStreamMessage _instantiate(DecodingData data) {
    throw MapperException.missingConstructor('AccountStreamMessage');
  }

  @override
  final Function instantiate = _instantiate;
}

mixin AccountStreamMessageMappable {
  AccountStreamMessageCopyWith<
    AccountStreamMessage,
    AccountStreamMessage,
    AccountStreamMessage
  >
  get copyWith;
}

abstract class AccountStreamMessageCopyWith<
  $R,
  $In extends AccountStreamMessage,
  $Out
>
    implements ClassCopyWith<$R, $In, $Out> {
  $R call();
  AccountStreamMessageCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  );
}

class AccountConnectMapper extends ClassMapperBase<AccountConnect> {
  AccountConnectMapper._();

  static AccountConnectMapper? _instance;
  static AccountConnectMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = AccountConnectMapper._());
      AccountStreamMessageMapper.ensureInitialized();
    }
    return _instance!;
  }

  @override
  final String id = 'AccountConnect';

  static ConnectorKind _$kind(AccountConnect v) => v.kind;
  static const Field<AccountConnect, ConnectorKind> _f$kind = Field(
    'kind',
    _$kind,
    hook: SerializationRefused(),
  );
  static String _$label(AccountConnect v) => v.label;
  static const Field<AccountConnect, String> _f$label = Field(
    'label',
    _$label,
    hook: SerializationRefused(),
  );

  @override
  final MappableFields<AccountConnect> fields = const {
    #kind: _f$kind,
    #label: _f$label,
  };

  @override
  final MappingHook hook = const SerializationRefused();
  @override
  final MappingHook superHook = const SerializationRefused();

  static AccountConnect _instantiate(DecodingData data) {
    return AccountConnect(kind: data.dec(_f$kind), label: data.dec(_f$label));
  }

  @override
  final Function instantiate = _instantiate;
}

mixin AccountConnectMappable {
  AccountConnectCopyWith<AccountConnect, AccountConnect, AccountConnect>
  get copyWith => _AccountConnectCopyWithImpl<AccountConnect, AccountConnect>(
    this as AccountConnect,
    $identity,
    $identity,
  );
  @override
  String toString() {
    return AccountConnectMapper.ensureInitialized().stringifyValue(
      this as AccountConnect,
    );
  }

  @override
  bool operator ==(Object other) {
    return AccountConnectMapper.ensureInitialized().equalsValue(
      this as AccountConnect,
      other,
    );
  }

  @override
  int get hashCode {
    return AccountConnectMapper.ensureInitialized().hashValue(
      this as AccountConnect,
    );
  }
}

extension AccountConnectValueCopy<$R, $Out>
    on ObjectCopyWith<$R, AccountConnect, $Out> {
  AccountConnectCopyWith<$R, AccountConnect, $Out> get $asAccountConnect =>
      $base.as((v, t, t2) => _AccountConnectCopyWithImpl<$R, $Out>(v, t, t2));
}

abstract class AccountConnectCopyWith<$R, $In extends AccountConnect, $Out>
    implements AccountStreamMessageCopyWith<$R, $In, $Out> {
  @override
  $R call({ConnectorKind? kind, String? label});
  AccountConnectCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  );
}

class _AccountConnectCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, AccountConnect, $Out>
    implements AccountConnectCopyWith<$R, AccountConnect, $Out> {
  _AccountConnectCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<AccountConnect> $mapper =
      AccountConnectMapper.ensureInitialized();
  @override
  $R call({ConnectorKind? kind, String? label}) => $apply(
    FieldCopyWithData({
      if (kind != null) #kind: kind,
      if (label != null) #label: label,
    }),
  );
  @override
  AccountConnect $make(CopyWithData data) => AccountConnect(
    kind: data.get(#kind, or: $value.kind),
    label: data.get(#label, or: $value.label),
  );

  @override
  AccountConnectCopyWith<$R2, AccountConnect, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  ) => _AccountConnectCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

class AccountOpenMapper extends ClassMapperBase<AccountOpen> {
  AccountOpenMapper._();

  static AccountOpenMapper? _instance;
  static AccountOpenMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = AccountOpenMapper._());
      AccountStreamMessageMapper.ensureInitialized();
    }
    return _instance!;
  }

  @override
  final String id = 'AccountOpen';

  @override
  final MappableFields<AccountOpen> fields = const {};

  @override
  final MappingHook hook = const SerializationRefused();
  @override
  final MappingHook superHook = const SerializationRefused();

  static AccountOpen _instantiate(DecodingData data) {
    return AccountOpen();
  }

  @override
  final Function instantiate = _instantiate;
}

mixin AccountOpenMappable {
  AccountOpenCopyWith<AccountOpen, AccountOpen, AccountOpen> get copyWith =>
      _AccountOpenCopyWithImpl<AccountOpen, AccountOpen>(
        this as AccountOpen,
        $identity,
        $identity,
      );
  @override
  String toString() {
    return AccountOpenMapper.ensureInitialized().stringifyValue(
      this as AccountOpen,
    );
  }

  @override
  bool operator ==(Object other) {
    return AccountOpenMapper.ensureInitialized().equalsValue(
      this as AccountOpen,
      other,
    );
  }

  @override
  int get hashCode {
    return AccountOpenMapper.ensureInitialized().hashValue(this as AccountOpen);
  }
}

extension AccountOpenValueCopy<$R, $Out>
    on ObjectCopyWith<$R, AccountOpen, $Out> {
  AccountOpenCopyWith<$R, AccountOpen, $Out> get $asAccountOpen =>
      $base.as((v, t, t2) => _AccountOpenCopyWithImpl<$R, $Out>(v, t, t2));
}

abstract class AccountOpenCopyWith<$R, $In extends AccountOpen, $Out>
    implements AccountStreamMessageCopyWith<$R, $In, $Out> {
  @override
  $R call();
  AccountOpenCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t);
}

class _AccountOpenCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, AccountOpen, $Out>
    implements AccountOpenCopyWith<$R, AccountOpen, $Out> {
  _AccountOpenCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<AccountOpen> $mapper =
      AccountOpenMapper.ensureInitialized();
  @override
  $R call() => $apply(FieldCopyWithData({}));
  @override
  AccountOpen $make(CopyWithData data) => AccountOpen();

  @override
  AccountOpenCopyWith<$R2, AccountOpen, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  ) => _AccountOpenCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

class AccountRefusedMapper extends ClassMapperBase<AccountRefused> {
  AccountRefusedMapper._();

  static AccountRefusedMapper? _instance;
  static AccountRefusedMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = AccountRefusedMapper._());
      AccountStreamMessageMapper.ensureInitialized();
    }
    return _instance!;
  }

  @override
  final String id = 'AccountRefused';

  static UuidValue? _$accountId(AccountRefused v) => v.accountId;
  static const Field<AccountRefused, UuidValue> _f$accountId = Field(
    'accountId',
    _$accountId,
    hook: SerializationRefused(),
  );
  static String _$reason(AccountRefused v) => v.reason;
  static const Field<AccountRefused, String> _f$reason = Field(
    'reason',
    _$reason,
    hook: SerializationRefused(),
  );

  @override
  final MappableFields<AccountRefused> fields = const {
    #accountId: _f$accountId,
    #reason: _f$reason,
  };

  @override
  final MappingHook hook = const SerializationRefused();
  @override
  final MappingHook superHook = const SerializationRefused();

  static AccountRefused _instantiate(DecodingData data) {
    return AccountRefused(
      accountId: data.dec(_f$accountId),
      reason: data.dec(_f$reason),
    );
  }

  @override
  final Function instantiate = _instantiate;
}

mixin AccountRefusedMappable {
  AccountRefusedCopyWith<AccountRefused, AccountRefused, AccountRefused>
  get copyWith => _AccountRefusedCopyWithImpl<AccountRefused, AccountRefused>(
    this as AccountRefused,
    $identity,
    $identity,
  );
  @override
  String toString() {
    return AccountRefusedMapper.ensureInitialized().stringifyValue(
      this as AccountRefused,
    );
  }

  @override
  bool operator ==(Object other) {
    return AccountRefusedMapper.ensureInitialized().equalsValue(
      this as AccountRefused,
      other,
    );
  }

  @override
  int get hashCode {
    return AccountRefusedMapper.ensureInitialized().hashValue(
      this as AccountRefused,
    );
  }
}

extension AccountRefusedValueCopy<$R, $Out>
    on ObjectCopyWith<$R, AccountRefused, $Out> {
  AccountRefusedCopyWith<$R, AccountRefused, $Out> get $asAccountRefused =>
      $base.as((v, t, t2) => _AccountRefusedCopyWithImpl<$R, $Out>(v, t, t2));
}

abstract class AccountRefusedCopyWith<$R, $In extends AccountRefused, $Out>
    implements AccountStreamMessageCopyWith<$R, $In, $Out> {
  @override
  $R call({UuidValue? accountId, String? reason});
  AccountRefusedCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  );
}

class _AccountRefusedCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, AccountRefused, $Out>
    implements AccountRefusedCopyWith<$R, AccountRefused, $Out> {
  _AccountRefusedCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<AccountRefused> $mapper =
      AccountRefusedMapper.ensureInitialized();
  @override
  $R call({Object? accountId = $none, String? reason}) => $apply(
    FieldCopyWithData({
      if (accountId != $none) #accountId: accountId,
      if (reason != null) #reason: reason,
    }),
  );
  @override
  AccountRefused $make(CopyWithData data) => AccountRefused(
    accountId: data.get(#accountId, or: $value.accountId),
    reason: data.get(#reason, or: $value.reason),
  );

  @override
  AccountRefusedCopyWith<$R2, AccountRefused, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  ) => _AccountRefusedCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

class AccountRemoveMapper extends ClassMapperBase<AccountRemove> {
  AccountRemoveMapper._();

  static AccountRemoveMapper? _instance;
  static AccountRemoveMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = AccountRemoveMapper._());
      AccountStreamMessageMapper.ensureInitialized();
    }
    return _instance!;
  }

  @override
  final String id = 'AccountRemove';

  static UuidValue _$accountId(AccountRemove v) => v.accountId;
  static const Field<AccountRemove, UuidValue> _f$accountId = Field(
    'accountId',
    _$accountId,
    hook: SerializationRefused(),
  );

  @override
  final MappableFields<AccountRemove> fields = const {#accountId: _f$accountId};

  @override
  final MappingHook hook = const SerializationRefused();
  @override
  final MappingHook superHook = const SerializationRefused();

  static AccountRemove _instantiate(DecodingData data) {
    return AccountRemove(accountId: data.dec(_f$accountId));
  }

  @override
  final Function instantiate = _instantiate;
}

mixin AccountRemoveMappable {
  AccountRemoveCopyWith<AccountRemove, AccountRemove, AccountRemove>
  get copyWith => _AccountRemoveCopyWithImpl<AccountRemove, AccountRemove>(
    this as AccountRemove,
    $identity,
    $identity,
  );
  @override
  String toString() {
    return AccountRemoveMapper.ensureInitialized().stringifyValue(
      this as AccountRemove,
    );
  }

  @override
  bool operator ==(Object other) {
    return AccountRemoveMapper.ensureInitialized().equalsValue(
      this as AccountRemove,
      other,
    );
  }

  @override
  int get hashCode {
    return AccountRemoveMapper.ensureInitialized().hashValue(
      this as AccountRemove,
    );
  }
}

extension AccountRemoveValueCopy<$R, $Out>
    on ObjectCopyWith<$R, AccountRemove, $Out> {
  AccountRemoveCopyWith<$R, AccountRemove, $Out> get $asAccountRemove =>
      $base.as((v, t, t2) => _AccountRemoveCopyWithImpl<$R, $Out>(v, t, t2));
}

abstract class AccountRemoveCopyWith<$R, $In extends AccountRemove, $Out>
    implements AccountStreamMessageCopyWith<$R, $In, $Out> {
  @override
  $R call({UuidValue? accountId});
  AccountRemoveCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t);
}

class _AccountRemoveCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, AccountRemove, $Out>
    implements AccountRemoveCopyWith<$R, AccountRemove, $Out> {
  _AccountRemoveCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<AccountRemove> $mapper =
      AccountRemoveMapper.ensureInitialized();
  @override
  $R call({UuidValue? accountId}) =>
      $apply(FieldCopyWithData({if (accountId != null) #accountId: accountId}));
  @override
  AccountRemove $make(CopyWithData data) =>
      AccountRemove(accountId: data.get(#accountId, or: $value.accountId));

  @override
  AccountRemoveCopyWith<$R2, AccountRemove, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  ) => _AccountRemoveCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

class AccountSnapshotMapper extends ClassMapperBase<AccountSnapshot> {
  AccountSnapshotMapper._();

  static AccountSnapshotMapper? _instance;
  static AccountSnapshotMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = AccountSnapshotMapper._());
      AccountStreamMessageMapper.ensureInitialized();
      AccountSummaryMapper.ensureInitialized();
    }
    return _instance!;
  }

  @override
  final String id = 'AccountSnapshot';

  static List<AccountSummary> _$accounts(AccountSnapshot v) => v.accounts;
  static const Field<AccountSnapshot, List<AccountSummary>> _f$accounts = Field(
    'accounts',
    _$accounts,
    hook: SerializationRefused(),
  );

  @override
  final MappableFields<AccountSnapshot> fields = const {#accounts: _f$accounts};

  @override
  final MappingHook hook = const SerializationRefused();
  @override
  final MappingHook superHook = const SerializationRefused();

  static AccountSnapshot _instantiate(DecodingData data) {
    return AccountSnapshot(accounts: data.dec(_f$accounts));
  }

  @override
  final Function instantiate = _instantiate;
}

mixin AccountSnapshotMappable {
  AccountSnapshotCopyWith<AccountSnapshot, AccountSnapshot, AccountSnapshot>
  get copyWith =>
      _AccountSnapshotCopyWithImpl<AccountSnapshot, AccountSnapshot>(
        this as AccountSnapshot,
        $identity,
        $identity,
      );
  @override
  String toString() {
    return AccountSnapshotMapper.ensureInitialized().stringifyValue(
      this as AccountSnapshot,
    );
  }

  @override
  bool operator ==(Object other) {
    return AccountSnapshotMapper.ensureInitialized().equalsValue(
      this as AccountSnapshot,
      other,
    );
  }

  @override
  int get hashCode {
    return AccountSnapshotMapper.ensureInitialized().hashValue(
      this as AccountSnapshot,
    );
  }
}

extension AccountSnapshotValueCopy<$R, $Out>
    on ObjectCopyWith<$R, AccountSnapshot, $Out> {
  AccountSnapshotCopyWith<$R, AccountSnapshot, $Out> get $asAccountSnapshot =>
      $base.as((v, t, t2) => _AccountSnapshotCopyWithImpl<$R, $Out>(v, t, t2));
}

abstract class AccountSnapshotCopyWith<$R, $In extends AccountSnapshot, $Out>
    implements AccountStreamMessageCopyWith<$R, $In, $Out> {
  ListCopyWith<
    $R,
    AccountSummary,
    AccountSummaryCopyWith<$R, AccountSummary, AccountSummary>
  >
  get accounts;
  @override
  $R call({List<AccountSummary>? accounts});
  AccountSnapshotCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  );
}

class _AccountSnapshotCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, AccountSnapshot, $Out>
    implements AccountSnapshotCopyWith<$R, AccountSnapshot, $Out> {
  _AccountSnapshotCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<AccountSnapshot> $mapper =
      AccountSnapshotMapper.ensureInitialized();
  @override
  ListCopyWith<
    $R,
    AccountSummary,
    AccountSummaryCopyWith<$R, AccountSummary, AccountSummary>
  >
  get accounts => ListCopyWith(
    $value.accounts,
    (v, t) => v.copyWith.$chain(t),
    (v) => call(accounts: v),
  );
  @override
  $R call({List<AccountSummary>? accounts}) =>
      $apply(FieldCopyWithData({if (accounts != null) #accounts: accounts}));
  @override
  AccountSnapshot $make(CopyWithData data) =>
      AccountSnapshot(accounts: data.get(#accounts, or: $value.accounts));

  @override
  AccountSnapshotCopyWith<$R2, AccountSnapshot, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  ) => _AccountSnapshotCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

