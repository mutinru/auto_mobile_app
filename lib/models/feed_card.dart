import '../models/order_status.dart';

/// Карточка гостевой витрины. Витрина — вымышленный пример
/// ([ShowcaseDemo]): реальные заказы и исполнители без входа не
/// показываются (ст. 10.1 152-ФЗ), сервер их не отдаёт.
class FeedCard {
  const FeedCard({
    required this.id,
    required this.status,
    required this.car,
    this.city,
    this.budgetMin,
    this.budgetMax,
    this.executorName,
    this.executorCompleted,
    this.assessed,
    this.total,
    this.carIndex,
  });

  final int id;
  final OrderStatus status;
  final String car;
  final String? city;

  /// без потолка («15 млн+») max = null, тогда показываем «от min»
  final int? budgetMin;
  final int? budgetMax;
  final String? executorName;
  final int? executorCompleted;

  /// прогресс последнего осмотра, если он начат
  final int? assessed;
  final int? total;
  final int? carIndex;

  bool get hasProgress => total != null && total! > 0;
  double get progressFraction => hasProgress ? (assessed ?? 0) / total! : 0;
}
