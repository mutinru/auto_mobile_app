import '../models/available_page.dart';
import '../models/inspection_verdict.dart';
import '../models/library_inspection.dart';
import '../models/nearby_filter.dart';
import '../models/order.dart';
import '../models/order_car.dart';
import '../models/order_page.dart';
import '../models/payout.dart';
import '../models/vin_kind.dart';
import '../models/time_slot.dart';

/// Заказы: списки, создание, отклики, кандидаты, осмотр, покупка, оплата
/// исполнителю и спор, отзыв по заказу. Две реализации: [MockOrderRepository]
/// для тестов и [ApiOrderRepository] поверх Laravel API. Отзывы исполнителя,
/// отчёты по VIN, платежи и настройки — свои репозитории (ревью №39): новый
/// метод API — в репозиторий своего домена, не сюда.
abstract class OrderRepository {
  /// Активные «Мои заказы» — целиком (по ним идёт опрос).
  Future<List<Order>> fetchMyOrders();

  /// Завершённые «Мои заказы» — страницами, от последнего закрытого.
  Future<OrderPage> fetchMyFinishedOrders({int page = 1});

  /// Лента «Заказы рядом»: фильтр, сортировка и страницы — на сервере.
  Future<AvailablePage> fetchAvailableOrders({
    NearbyFilter filter = const NearbyFilter(),
    bool fewResponses = false,
    int page = 1,
  });

  /// Сколько заказов под фильтром — счётчик «Показать N» в шторке.
  Future<int> countAvailableOrders({
    NearbyFilter filter = const NearbyFilter(),
    bool fewResponses = false,
  });

  /// Активные заказы, где пользователь — назначенный исполнитель (и
  /// закрытые подборы, где он ещё дозавершает осмотр).
  Future<List<Order>> fetchAssignedOrders();

  /// Завершённые «Взятые заказы» — страницами.
  Future<OrderPage> fetchAssignedFinishedOrders({int page = 1});
  Future<Order> fetchOrder(int id);

  Future<Order> createOrder({
    required String brand,
    required String model,
    int? yearFrom,
    int? mileageTo,
    int? budgetMin,
    int? budgetMax,
    List<String> cities = const [],
    List<String> requirements = const [],
    String? comment,
  });

  /// Разовый осмотр конкретной машины: бекенд заводит заказ и его
  /// единственную Car в одной транзакции (order-types.html, кадр 03).
  Future<Order> createInspectionOrder({
    required String brand,
    required String model,
    required int year,
    int? mileageKm,
    required String city,
    required String address,
    required DateTime inspectOn,
    required TimeSlot timeSlot,
    required int askingPrice,
    String? inspectTime,
    String? vin,
    String? listingUrl,
    String? sellerPhone,
    String? comment,
    String? cityId,
    double? lat,
    double? lon,
    int? addressPrecision,
  });

  /// Завершить разовый осмотр вердиктом (исполнитель).
  Future<Order> completeInspection(
    int orderId, {
    required InspectionVerdict verdict,
    String? comment,
  });

  /// [payout] — реквизиты при первом отклике на разовый осмотр: сервер
  /// сохранит их в профиль и дальше не спросит.
  Future<Order> respondToOrder(
    int orderId, {
    required int proposedPrice,
    String? message,
    Payout? payout,
  });

  /// Исполнитель отзывает свой ждущий отклик (`OrderAction.withdrawResponse`):
  /// освобождает место в остатке пакета; на этот заказ — снова только после
  /// переноса даты.
  Future<Order> withdrawResponse(int orderId);

  /// Исполнитель отказывается от разового осмотра (до «отчёт готов»):
  /// заказ возвращается к остальным откликам.
  Future<Order> declineOrder(int orderId);

  /// Заказчик сообщает, что оплатил исполнителю напрямую.
  Future<Order> markPaymentSent(int orderId);

  /// Исполнитель подтверждает оплату — заказчик получает отчёт.
  Future<Order> confirmPayment(int orderId);

  /// Спор об оплате — любая сторона, причина обязательна.
  Future<Order> openDispute(int orderId, {required String reason});

  Future<Order> acceptResponse(int orderId, int responseId);

  /// Исполнитель подбора завершает осмотр кандидата [carId] вердиктом:
  /// осмотр — completed, заказ остаётся в поиске, заказчику — уведомление.
  Future<Order> completeCandidate(
    int orderId,
    int carId, {
    required InspectionVerdict verdict,
    String? comment,
  });

  /// Заказчик закрывает подбор покупкой кандидата [carId]: остальные
  /// кандидаты становятся отклонёнными, заказ — завершённым.
  Future<Order> completeSelection(int orderId, {required int carId});

  /// Исполнитель подбора сообщает, что заказчик купил кандидата [carId].
  /// Заказ не закрывается — ждёт ответа заказчика (Order.purchaseReport).
  Future<Order> reportPurchase(int orderId, {required int carId});

  /// Заказчик отвечает «нет» на сообщение о покупке. «Да» — это
  /// [completeSelection] с машиной из сообщения.
  Future<Order> declinePurchaseReport(int orderId);

  /// Заказчик выбирает другую купленную машину — пока сервер пускает
  /// (Order.purchaseEditableUntil, сутки после закрытия).
  Future<Order> changePurchase(int orderId, {required int carId});

  /// Заказчик отменяет заказ, пока сервер разрешает (Order.canCancel).
  Future<Order> cancelOrder(int orderId);

  /// Заказчик размещает разовый осмотр заново после срыва или пропущенного
  /// дня ([OrderStatus.awaitingDecision]): новая дата обязательна, цену
  /// можно поменять. Старые отклики сервер отклоняет.
  Future<Order> repostInspection(
    int orderId, {
    required DateTime inspectOn,
    required TimeSlot timeSlot,
    String? inspectTime,
    int? askingPrice,
  });

  /// Заказчик размещает подбор заново после отказа исполнителя: снова в
  /// ленте, новый срок выбора. Оплаченное размещение сервер второй раз не берёт.
  Future<Order> repostSelection(int orderId);

  /// Отзыв заказчика об исполнителе по завершённому заказу. Возвращает
  /// заказ целиком: рейтинг исполнителя и can_review пересчитал сервер.
  Future<Order> leaveReview(int orderId, {required int rating, String? text});

  /// Правка отзыва — сервер разрешает её 24 часа после создания.
  Future<Order> updateReview(int orderId, {required int rating, String? text});

  /// Завести кандидата подбора — исполнитель нашёл вариант и начинает его
  /// осмотр. Сервер создаёт машину и осмотр со всеми пунктами одной
  /// транзакцией: у вернувшейся машины уже есть [OrderCar.inspectionId].
  /// [vin] — снят с таблички вместе с фото; в одном подборе не повторяется.
  /// [odometer] — пробег по приборке с её фото. [sellerPhone] (+7XXXXXXXXXX)
  /// — заметка подборщика для себя, заказчику сервер её не отдаёт.
  Future<OrderCar> addCar(
    int orderId, {
    required String brand,
    required String model,
    required int year,
    required CapturedVin vin,
    required CapturedOdometer odometer,
    String? licensePlate,
    String? sellerPhone,
  });

  /// Свои готовые осмотры исполнителя, которые можно прикрепить к этому
  /// подбору вместо нового выезда. Что годится — решает сервер.
  Future<InspectionLibraryPage> fetchInspectionLibrary(int orderId);

  /// Прикрепить готовый осмотр к подбору: машина становится кандидатом с
  /// уже вынесенным вердиктом ([OrderCar.fromLibrary]). Подтверждение
  /// «машина ещё продаётся» спрашивает экран — сюда оно приходит уже данным.
  Future<OrderCar> attachFromLibrary(int orderId, int inspectionId);

  /// Телефон продавца кандидата — поменять или стереть (null). Только
  /// назначенный подборщик; возвращает машину с новым номером.
  Future<OrderCar> updateCarSellerPhone(
    int orderId,
    int carId,
    String? sellerPhone,
  );

  /// Начать разовый осмотр — бекенд сам создаёт все пункты (кузов и extra).
  /// [vin] с фото таблички и [odometer] с фото приборки заменяют то, что
  /// указал заказчик. У подбора отдельного старта нет — осмотр кандидата
  /// создаёт [addCar]. Возвращает id созданного осмотра.
  Future<int> startInspection(
    int orderId,
    int carId, {
    required CapturedVin vin,
    required CapturedOdometer odometer,
  });

  /// Оплатить размещение заново (заказ в awaitingPlacement, прошлая
  /// оплата не прошла). Начатая живая оплата — та же; заказ — с
  /// [Order.pendingPayment].
  Future<Order> payPlacement(int orderId);
}
