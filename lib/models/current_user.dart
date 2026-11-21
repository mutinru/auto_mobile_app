import 'executor_access.dart';
import 'inspection_panel.dart' show mediaUrl;
import 'legal_acceptance.dart';
import 'notification_category.dart';
import 'order_alerts.dart';
import 'payout.dart';
import 'user_summary.dart';

/// Текущий пользователь (GET /api/me).
class CurrentUser {
  const CurrentUser({
    required this.id,
    required this.name,
    this.email,
    this.phone,
    this.avatarUrl,
    this.registeredAt,
    this.rating,
    this.reviewsCount = 0,
    this.completedOrdersCount = 0,
    this.missedOrdersCount = 0,
    this.assignedFinishedCount = 0,
    this.payout,
    this.pushMuted = const {},
    this.orderAlerts = const OrderAlerts(),
    this.legal,
    this.executorAccess,
  });

  final int id;
  final String name;

  /// Почта; null — вход по телефону, почты нет.
  final String? email;

  /// `+79001234567`; null — аккаунт входит по почте и номер не привязан.
  final String? phone;

  /// Свой аватар (POST/DELETE /me/avatar); null — инициалы.
  final String? avatarUrl;
  final DateTime? registeredAt;

  /// Своя сводка исполнителя для профиля; rating == null — отзывов нет.
  final double? rating;
  final int reviewsCount;
  final int completedOrdersCount;

  /// Свои сорванные осмотры (день осмотра прошёл без отчёта).
  final int missedOrdersCount;

  /// Завершённые «Взятые заказы» — правило «завершён» считает сервер, как и
  /// для их вкладки; локально не досчитывай. Без активных по нему решаем,
  /// показывать ли вход в список в профиле.
  final int assignedFinishedCount;

  /// Свои реквизиты для оплаты разового осмотра; null — ещё не указаны,
  /// тогда форма отклика на осмотр их спросит.
  final Payout? payout;

  /// Категории, пуши которых заглушены (лента пишется всегда).
  final Set<NotificationCategory> pushMuted;

  /// Подписка на новые заказы по городам (PUT /me/order-alerts).
  final OrderAlerts orderAlerts;

  /// Принята ли текущая редакция документов; null — сервер не прислал.
  final LegalAcceptance? legal;

  /// Доступ к заказам платных городов: бесплатные назначения, подписка,
  /// остаток пакетов (`executor_access`); null — сервер не прислал.
  final ExecutorAccessSummary? executorAccess;

  /// Тот же пользователь в форме, которую понимают ExecutorStats и экран
  /// отзывов.
  UserSummary get asSummary => UserSummary(
    id: id,
    name: name,
    rating: rating,
    reviewsCount: reviewsCount,
    completedOrdersCount: completedOrdersCount,
  );

  /// «с марта 2026» — вторая строка в шапке профиля.
  String get registeredLabel {
    final d = registeredAt;
    if (d == null) return '';
    const months = [
      'января',
      'февраля',
      'марта',
      'апреля',
      'мая',
      'июня',
      'июля',
      'августа',
      'сентября',
      'октября',
      'ноября',
      'декабря',
    ];
    return 'с ${months[d.month - 1]} ${d.year}';
  }

  factory CurrentUser.fromJson(Map<String, dynamic> json) => CurrentUser(
    id: json['id'] as int,
    name: json['name'] as String,
    email: json['email'] as String?,
    phone: json['phone'] as String?,
    avatarUrl: mediaUrl(json['avatar_url'] as String?),
    registeredAt: json['registered_at'] != null
        ? DateTime.tryParse(json['registered_at'] as String)
        : null,
    // PHP отдаёт и 5, и 4.8 — num, а не double
    rating: (json['rating'] as num?)?.toDouble(),
    reviewsCount: json['reviews_count'] as int? ?? 0,
    completedOrdersCount: json['completed_orders_count'] as int? ?? 0,
    missedOrdersCount: json['missed_orders_count'] as int? ?? 0,
    assignedFinishedCount: json['assigned_finished_count'] as int? ?? 0,
    payout: json['payout'] != null
        ? Payout.fromJson(json['payout'] as Map<String, dynamic>)
        : null,
    pushMuted: {
      for (final code in (json['push_muted'] as List<dynamic>? ?? const []))
        ?NotificationCategory.fromApi(code as String),
    },
    orderAlerts: OrderAlerts.fromJson(
      json['order_alerts'] as Map<String, dynamic>?,
    ),
    legal: json['legal'] != null
        ? LegalAcceptance.fromJson(json['legal'] as Map<String, dynamic>)
        : null,
    executorAccess: json['executor_access'] is Map<String, dynamic>
        ? ExecutorAccessSummary.fromJson(
            json['executor_access'] as Map<String, dynamic>,
          )
        : null,
  );
}
