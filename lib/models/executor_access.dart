import 'payment.dart';

/// Чем исполнитель откликнется на заказ — `executor_access` в OrderResource.
/// Ручное зеркало `App\Enums\ExecutorAccessState` (бекенд): правило считает
/// сервер (`App\Executors\ExecutorAccess`), на клиенте не вычисляем.
enum ExecutorAccessState {
  /// Заказ не платный (опубликован в бесплатном городе).
  free('free'),

  /// Идёт подписка.
  subscription('subscription'),

  /// Остались бесплатные назначения — при выборе спишется одно.
  trial('trial'),

  /// В пакетах есть заказы — при выборе спишется один.
  pack('pack'),

  /// Бесплатные заказы или пакет есть, но каждый занят ждущим откликом на
  /// платный заказ (резерв) — новый отклик после выбора, отзыва или покупки.
  reserved('reserved'),

  /// Ничего нет — откликнуться можно только после покупки доступа.
  locked('locked'),

  /// Значение новее этой сборки.
  unknown('unknown');

  const ExecutorAccessState(this.apiValue);

  final String apiValue;

  static ExecutorAccessState? fromApi(Object? value) => value == null
      ? null
      : ExecutorAccessState.values.firstWhere(
          (s) => s.apiValue == value,
          orElse: () => ExecutorAccessState.unknown,
        );
}

/// Сводка доступа к заказам платных городов — `executor_access` в GET /me.
class ExecutorAccessSummary {
  const ExecutorAccessSummary({
    required this.trialTotal,
    required this.trialLeft,
    required this.packLeft,
    this.reserved = 0,
    this.subscriptionUntil,
  });

  /// Бесплатных назначений всего и осталось (тратят только платные заказы).
  final int trialTotal;
  final int trialLeft;

  /// Заказов в пакетах.
  final int packLeft;

  /// Сколько бесплатных и пакетных заказов занято ждущими откликами на
  /// платные заказы (без подписки откликов не больше остатка).
  final int reserved;

  /// Свободный остаток: на столько платных заказов ещё можно откликнуться.
  int get available =>
      (trialLeft + packLeft - reserved).clamp(0, trialLeft + packLeft);

  /// До какого момента идёт подписка; null — подписки нет.
  final DateTime? subscriptionUntil;

  bool get hasSubscription => subscriptionUntil != null;

  /// Есть что тратить (предупреждение при удалении аккаунта — только о купленном).
  bool get hasPaidAccess => hasSubscription || packLeft > 0;

  factory ExecutorAccessSummary.fromJson(Map<String, dynamic> json) =>
      ExecutorAccessSummary(
        trialTotal: (json['trial_total'] as num?)?.toInt() ?? 0,
        trialLeft: (json['trial_left'] as num?)?.toInt() ?? 0,
        packLeft: (json['pack_left'] as num?)?.toInt() ?? 0,
        reserved: (json['reserved'] as num?)?.toInt() ?? 0,
        subscriptionUntil: json['subscription_until'] is String
            ? DateTime.tryParse(json['subscription_until'] as String)?.toLocal()
            : null,
      );
}

/// Вид тарифа — ручное зеркало `App\Enums\ExecutorPlanKind`.
enum ExecutorPlanKind {
  period('period'),
  pack('pack'),
  unknown('unknown');

  const ExecutorPlanKind(this.apiValue);

  final String apiValue;

  static ExecutorPlanKind fromApi(Object? value) => ExecutorPlanKind.values
      .firstWhere((k) => k.apiValue == value, orElse: () => unknown);
}

/// Тариф (GET /executor/plans). Цены приложение знает только отсюда.
class ExecutorPlan {
  const ExecutorPlan({
    required this.code,
    required this.kind,
    required this.price,
    required this.title,
    this.months,
    this.orders,
  });

  /// Код тарифа — по нему покупка.
  final String code;
  final ExecutorPlanKind kind;
  final int price;

  /// «1 месяц», «пакет на 5 заказов».
  final String title;
  final int? months;
  final int? orders;

  factory ExecutorPlan.fromJson(Map<String, dynamic> json) => ExecutorPlan(
    code: json['id'] as String,
    kind: ExecutorPlanKind.fromApi(json['kind']),
    price: (json['price'] as num).toInt(),
    title: json['title'] as String? ?? '',
    months: (json['months'] as num?)?.toInt(),
    orders: (json['orders'] as num?)?.toInt(),
  );
}

/// Статус покупки доступа — константы `App\Models\ExecutorEntitlement`.
enum EntitlementStatus { pending, active, refunded, unknown }

/// Покупка доступа (GET /executor/entitlements). Остаток и сумму возврата
/// считает сервер (`App\Executors\EntitlementRefund`).
class ExecutorEntitlement {
  const ExecutorEntitlement({
    required this.id,
    required this.kind,
    required this.status,
    required this.title,
    required this.price,
    this.ordersTotal,
    this.ordersLeft,
    this.startsAt,
    this.endsAt,
    this.paidAt,
    this.granted = false,
    this.refundedAt,
    this.refundAmount,
    this.refundAmountNow,
    this.payment,
  });

  final int id;
  final ExecutorPlanKind kind;
  final EntitlementStatus status;
  final String title;
  final int price;
  final int? ordersTotal;
  final int? ordersLeft;
  final DateTime? startsAt;
  final DateTime? endsAt;
  final DateTime? paidAt;

  /// Начислено поддержкой без оплаты.
  final bool granted;
  final DateTime? refundedAt;
  final int? refundAmount;

  /// Сколько вернётся, если отказаться сейчас; null — вернуть нельзя.
  final int? refundAmountNow;

  /// Начатая оплата — только у неоплаченной покупки.
  final Payment? payment;

  bool get isActive => status == EntitlementStatus.active;
  bool get isPending => status == EntitlementStatus.pending;

  factory ExecutorEntitlement.fromJson(Map<String, dynamic> json) =>
      ExecutorEntitlement(
        id: json['id'] as int,
        kind: ExecutorPlanKind.fromApi(json['kind']),
        status: switch (json['status']) {
          'pending' => EntitlementStatus.pending,
          'active' => EntitlementStatus.active,
          'refunded' => EntitlementStatus.refunded,
          _ => EntitlementStatus.unknown,
        },
        title: json['title'] as String? ?? '',
        price: (json['price'] as num?)?.toInt() ?? 0,
        ordersTotal: (json['orders_total'] as num?)?.toInt(),
        ordersLeft: (json['orders_left'] as num?)?.toInt(),
        startsAt: _date(json['starts_at']),
        endsAt: _date(json['ends_at']),
        paidAt: _date(json['paid_at']),
        granted: json['granted'] as bool? ?? false,
        refundedAt: _date(json['refunded_at']),
        refundAmount: (json['refund_amount'] as num?)?.toInt(),
        refundAmountNow: (json['refund_amount_now'] as num?)?.toInt(),
        payment: json['payment'] is Map<String, dynamic>
            ? Payment.fromJson(json['payment'] as Map<String, dynamic>)
            : null,
      );
}

DateTime? _date(Object? value) =>
    value is String ? DateTime.tryParse(value)?.toLocal() : null;
