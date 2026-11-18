import 'feed_card.dart';
import 'order_status.dart';

/// Шаг таймлайна «Как шла работа» на карточке примера.
class TimelineStep {
  const TimelineStep({required this.title, required this.done, this.at});

  final String title;
  final bool done;
  final DateTime? at;
}

/// Подробности примера заказа из витрины — экран 02 из
/// car-marketplace-experiment.html. Вымышлен, как и вся витрина
/// ([ShowcaseDemo]).
class PublicOrder {
  const PublicOrder({
    required this.card,
    required this.timeline,
    this.requirements = const [],
    this.carsInspected = 0,
    this.carsRejected = 0,
  });

  /// та же карточка, что в ленте: машина, город, бюджет, исполнитель
  final FeedCard card;
  final List<String> requirements;
  final int carsInspected;
  final int carsRejected;
  final List<TimelineStep> timeline;

  int get id => card.id;
  OrderStatus get status => card.status;
  String get car => card.car;
  String? get city => card.city;
  int? get budgetMin => card.budgetMin;
  int? get budgetMax => card.budgetMax;
  String? get executorName => card.executorName;
  int? get executorCompleted => card.executorCompleted;
}
