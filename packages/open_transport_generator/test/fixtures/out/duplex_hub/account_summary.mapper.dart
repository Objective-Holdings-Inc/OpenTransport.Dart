// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
// ignore_for_file: type=lint
// ignore_for_file: invalid_use_of_protected_member
// ignore_for_file: unused_element, unnecessary_cast, override_on_non_overriding_member
// ignore_for_file: strict_raw_type, inference_failure_on_untyped_parameter

part of 'account_summary.dart';

class AccountSummaryMapper extends ClassMapperBase<AccountSummary> {
  AccountSummaryMapper._();

  static AccountSummaryMapper? _instance;
  static AccountSummaryMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = AccountSummaryMapper._());
    }
    return _instance!;
  }

  @override
  final String id = 'AccountSummary';

  static int _$ageMicroseconds(AccountSummary v) => v.ageMicroseconds;
  static const Field<AccountSummary, int> _f$ageMicroseconds = Field(
    'ageMicroseconds',
    _$ageMicroseconds,
    hook: SerializationRefused(),
  );
  static UuidValue _$id(AccountSummary v) => v.id;
  static const Field<AccountSummary, UuidValue> _f$id = Field(
    'id',
    _$id,
    hook: SerializationRefused(),
  );
  static ConnectorKind _$kind(AccountSummary v) => v.kind;
  static const Field<AccountSummary, ConnectorKind> _f$kind = Field(
    'kind',
    _$kind,
    hook: SerializationRefused(),
  );
  static String _$label(AccountSummary v) => v.label;
  static const Field<AccountSummary, String> _f$label = Field(
    'label',
    _$label,
    hook: SerializationRefused(),
  );
  static AccountState _$state(AccountSummary v) => v.state;
  static const Field<AccountSummary, AccountState> _f$state = Field(
    'state',
    _$state,
    hook: SerializationRefused(),
  );

  @override
  final MappableFields<AccountSummary> fields = const {
    #ageMicroseconds: _f$ageMicroseconds,
    #id: _f$id,
    #kind: _f$kind,
    #label: _f$label,
    #state: _f$state,
  };

  @override
  final MappingHook hook = const SerializationRefused();
  static AccountSummary _instantiate(DecodingData data) {
    return AccountSummary(
      ageMicroseconds: data.dec(_f$ageMicroseconds),
      id: data.dec(_f$id),
      kind: data.dec(_f$kind),
      label: data.dec(_f$label),
      state: data.dec(_f$state),
    );
  }

  @override
  final Function instantiate = _instantiate;
}

mixin AccountSummaryMappable {
  AccountSummaryCopyWith<AccountSummary, AccountSummary, AccountSummary>
  get copyWith => _AccountSummaryCopyWithImpl<AccountSummary, AccountSummary>(
    this as AccountSummary,
    $identity,
    $identity,
  );
  @override
  String toString() {
    return AccountSummaryMapper.ensureInitialized().stringifyValue(
      this as AccountSummary,
    );
  }

  @override
  bool operator ==(Object other) {
    return AccountSummaryMapper.ensureInitialized().equalsValue(
      this as AccountSummary,
      other,
    );
  }

  @override
  int get hashCode {
    return AccountSummaryMapper.ensureInitialized().hashValue(
      this as AccountSummary,
    );
  }
}

extension AccountSummaryValueCopy<$R, $Out>
    on ObjectCopyWith<$R, AccountSummary, $Out> {
  AccountSummaryCopyWith<$R, AccountSummary, $Out> get $asAccountSummary =>
      $base.as((v, t, t2) => _AccountSummaryCopyWithImpl<$R, $Out>(v, t, t2));
}

abstract class AccountSummaryCopyWith<$R, $In extends AccountSummary, $Out>
    implements ClassCopyWith<$R, $In, $Out> {
  $R call({
    int? ageMicroseconds,
    UuidValue? id,
    ConnectorKind? kind,
    String? label,
    AccountState? state,
  });
  AccountSummaryCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  );
}

class _AccountSummaryCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, AccountSummary, $Out>
    implements AccountSummaryCopyWith<$R, AccountSummary, $Out> {
  _AccountSummaryCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<AccountSummary> $mapper =
      AccountSummaryMapper.ensureInitialized();
  @override
  $R call({
    int? ageMicroseconds,
    UuidValue? id,
    ConnectorKind? kind,
    String? label,
    AccountState? state,
  }) => $apply(
    FieldCopyWithData({
      if (ageMicroseconds != null) #ageMicroseconds: ageMicroseconds,
      if (id != null) #id: id,
      if (kind != null) #kind: kind,
      if (label != null) #label: label,
      if (state != null) #state: state,
    }),
  );
  @override
  AccountSummary $make(CopyWithData data) => AccountSummary(
    ageMicroseconds: data.get(#ageMicroseconds, or: $value.ageMicroseconds),
    id: data.get(#id, or: $value.id),
    kind: data.get(#kind, or: $value.kind),
    label: data.get(#label, or: $value.label),
    state: data.get(#state, or: $value.state),
  );

  @override
  AccountSummaryCopyWith<$R2, AccountSummary, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  ) => _AccountSummaryCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

