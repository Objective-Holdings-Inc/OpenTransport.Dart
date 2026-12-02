// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
// ignore_for_file: type=lint
// ignore_for_file: invalid_use_of_protected_member
// ignore_for_file: unused_element, unnecessary_cast, override_on_non_overriding_member
// ignore_for_file: strict_raw_type, inference_failure_on_untyped_parameter

part of 'money.dart';

class MoneyMapper extends ClassMapperBase<Money> {
  MoneyMapper._();

  static MoneyMapper? _instance;
  static MoneyMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = MoneyMapper._());
    }
    return _instance!;
  }

  @override
  final String id = 'Money';

  static Decimal128 _$amount(Money v) => v.amount;
  static const Field<Money, Decimal128> _f$amount = Field(
    'amount',
    _$amount,
    hook: SerializationRefused(),
  );
  static List<Decimal128> _$amounts(Money v) => v.amounts;
  static const Field<Money, List<Decimal128>> _f$amounts = Field(
    'amounts',
    _$amounts,
    hook: SerializationRefused(),
  );
  static Decimal32 _$fee(Money v) => v.fee;
  static const Field<Money, Decimal32> _f$fee = Field(
    'fee',
    _$fee,
    hook: SerializationRefused(),
  );
  static Decimal128? _$maybeAmount(Money v) => v.maybeAmount;
  static const Field<Money, Decimal128> _f$maybeAmount = Field(
    'maybeAmount',
    _$maybeAmount,
    hook: SerializationRefused(),
  );
  static Decimal64 _$rate(Money v) => v.rate;
  static const Field<Money, Decimal64> _f$rate = Field(
    'rate',
    _$rate,
    hook: SerializationRefused(),
  );
  static double _$ratio(Money v) => v.ratio;
  static const Field<Money, double> _f$ratio = Field(
    'ratio',
    _$ratio,
    hook: SerializationRefused(),
  );

  @override
  final MappableFields<Money> fields = const {
    #amount: _f$amount,
    #amounts: _f$amounts,
    #fee: _f$fee,
    #maybeAmount: _f$maybeAmount,
    #rate: _f$rate,
    #ratio: _f$ratio,
  };

  @override
  final MappingHook hook = const SerializationRefused();
  static Money _instantiate(DecodingData data) {
    return Money(
      amount: data.dec(_f$amount),
      amounts: data.dec(_f$amounts),
      fee: data.dec(_f$fee),
      maybeAmount: data.dec(_f$maybeAmount),
      rate: data.dec(_f$rate),
      ratio: data.dec(_f$ratio),
    );
  }

  @override
  final Function instantiate = _instantiate;
}

mixin MoneyMappable {
  MoneyCopyWith<Money, Money, Money> get copyWith =>
      _MoneyCopyWithImpl<Money, Money>(this as Money, $identity, $identity);
  @override
  String toString() {
    return MoneyMapper.ensureInitialized().stringifyValue(this as Money);
  }

  @override
  bool operator ==(Object other) {
    return MoneyMapper.ensureInitialized().equalsValue(this as Money, other);
  }

  @override
  int get hashCode {
    return MoneyMapper.ensureInitialized().hashValue(this as Money);
  }
}

extension MoneyValueCopy<$R, $Out> on ObjectCopyWith<$R, Money, $Out> {
  MoneyCopyWith<$R, Money, $Out> get $asMoney =>
      $base.as((v, t, t2) => _MoneyCopyWithImpl<$R, $Out>(v, t, t2));
}

abstract class MoneyCopyWith<$R, $In extends Money, $Out>
    implements ClassCopyWith<$R, $In, $Out> {
  ListCopyWith<$R, Decimal128, ObjectCopyWith<$R, Decimal128, Decimal128>>
  get amounts;
  $R call({
    Decimal128? amount,
    List<Decimal128>? amounts,
    Decimal32? fee,
    Decimal128? maybeAmount,
    Decimal64? rate,
    double? ratio,
  });
  MoneyCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t);
}

class _MoneyCopyWithImpl<$R, $Out> extends ClassCopyWithBase<$R, Money, $Out>
    implements MoneyCopyWith<$R, Money, $Out> {
  _MoneyCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<Money> $mapper = MoneyMapper.ensureInitialized();
  @override
  ListCopyWith<$R, Decimal128, ObjectCopyWith<$R, Decimal128, Decimal128>>
  get amounts => ListCopyWith(
    $value.amounts,
    (v, t) => ObjectCopyWith(v, $identity, t),
    (v) => call(amounts: v),
  );
  @override
  $R call({
    Decimal128? amount,
    List<Decimal128>? amounts,
    Decimal32? fee,
    Object? maybeAmount = $none,
    Decimal64? rate,
    double? ratio,
  }) => $apply(
    FieldCopyWithData({
      if (amount != null) #amount: amount,
      if (amounts != null) #amounts: amounts,
      if (fee != null) #fee: fee,
      if (maybeAmount != $none) #maybeAmount: maybeAmount,
      if (rate != null) #rate: rate,
      if (ratio != null) #ratio: ratio,
    }),
  );
  @override
  Money $make(CopyWithData data) => Money(
    amount: data.get(#amount, or: $value.amount),
    amounts: data.get(#amounts, or: $value.amounts),
    fee: data.get(#fee, or: $value.fee),
    maybeAmount: data.get(#maybeAmount, or: $value.maybeAmount),
    rate: data.get(#rate, or: $value.rate),
    ratio: data.get(#ratio, or: $value.ratio),
  );

  @override
  MoneyCopyWith<$R2, Money, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t) =>
      _MoneyCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

