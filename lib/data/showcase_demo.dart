import '../models/feed_card.dart';
import '../models/order_status.dart';
import '../models/public_order.dart';

/// Гостевая витрина — **вымышленный пример**, как выглядит работа
/// сервиса. Реальные заказы, имена и аватары без входа не показываются:
/// это было бы распространение персональных данных без отдельного согласия
/// (ст. 10.1 152-ФЗ), и сервер их больше не отдаёт. Экраны обязаны помечать
/// всё отсюда как пример; счётчиков «выполнено / в работе» нет намеренно —
/// выдуманная статистика была бы недостоверной рекламой.
///
/// Даты — относительно текущего момента, чтобы пример не «старел».
abstract final class ShowcaseDemo {
  static List<FeedCard> cards() => [for (final o in _orders()) o.card];

  static PublicOrder? order(int id) {
    for (final o in _orders()) {
      if (o.id == id) return o;
    }
    return null;
  }

  static List<PublicOrder> _orders() {
    final now = DateTime.now();
    DateTime ago(int days, [int hours = 0]) =>
        now.subtract(Duration(days: days, hours: hours));

    return [
      PublicOrder(
        card: const FeedCard(
          id: 1,
          status: OrderStatus.inspecting,
          car: 'Toyota Camry 2018+',
          city: 'Москва',
          budgetMax: 2600000,
          executorName: 'Алексей П.',
          executorCompleted: 34,
          assessed: 11,
          total: 17,
          carIndex: 3,
        ),
        requirements: const [
          'Один владелец',
          'Без ДТП',
          'Пробег до 120 000 км',
        ],
        carsInspected: 2,
        carsRejected: 2,
        timeline: [
          TimelineStep(title: 'Заказ размещён', at: ago(6), done: true),
          const TimelineStep(title: 'Исполнитель назначен', done: true),
          const TimelineStep(title: 'Осмотры на месте', done: false),
        ],
      ),
      PublicOrder(
        card: const FeedCard(
          id: 2,
          status: OrderStatus.completed,
          car: 'Kia Sportage 2020+',
          city: 'Казань',
          budgetMin: 2200000,
          budgetMax: 2800000,
          executorName: 'Руслан Г.',
          executorCompleted: 58,
          assessed: 17,
          total: 17,
          carIndex: 4,
        ),
        requirements: const ['Полный привод', 'Сервисная история'],
        carsInspected: 4,
        carsRejected: 3,
        timeline: [
          TimelineStep(title: 'Заказ размещён', at: ago(19), done: true),
          const TimelineStep(title: 'Исполнитель назначен', done: true),
          const TimelineStep(title: 'Осмотры на месте', done: true),
          TimelineStep(title: 'Сделка закрыта', at: ago(5, 3), done: true),
        ],
      ),
      PublicOrder(
        card: const FeedCard(
          id: 3,
          status: OrderStatus.sourcing,
          car: 'Volkswagen Tiguan 2019+',
          city: 'Санкт-Петербург',
          budgetMax: 3200000,
          executorName: 'Игорь С.',
          executorCompleted: 21,
        ),
        requirements: const ['Не такси', 'Родной пробег'],
        timeline: [
          TimelineStep(title: 'Заказ размещён', at: ago(2), done: true),
          const TimelineStep(title: 'Исполнитель назначен', done: true),
        ],
      ),
      PublicOrder(
        card: const FeedCard(
          id: 4,
          status: OrderStatus.completed,
          car: 'Hyundai Solaris 2017+',
          city: 'Екатеринбург',
          budgetMax: 1300000,
          executorName: 'Дмитрий В.',
          executorCompleted: 12,
          assessed: 17,
          total: 17,
          carIndex: 2,
        ),
        requirements: const ['Механика', 'Без окраса кузова'],
        carsInspected: 2,
        carsRejected: 1,
        timeline: [
          TimelineStep(title: 'Заказ размещён', at: ago(26), done: true),
          const TimelineStep(title: 'Исполнитель назначен', done: true),
          const TimelineStep(title: 'Осмотры на месте', done: true),
          TimelineStep(title: 'Сделка закрыта', at: ago(14, 6), done: true),
        ],
      ),
      PublicOrder(
        card: const FeedCard(
          id: 5,
          status: OrderStatus.inspecting,
          car: 'Skoda Octavia 2019+',
          city: 'Новосибирск',
          budgetMin: 1600000,
          budgetMax: 2100000,
          executorName: 'Павел Н.',
          executorCompleted: 46,
          assessed: 4,
          total: 17,
          carIndex: 1,
        ),
        requirements: const ['Лифтбэк', 'Автомат DSG с обслуживанием'],
        timeline: [
          TimelineStep(title: 'Заказ размещён', at: ago(3), done: true),
          const TimelineStep(title: 'Исполнитель назначен', done: true),
          const TimelineStep(title: 'Осмотры на месте', done: false),
        ],
      ),
    ];
  }
}
