import '../models/executor_access.dart';

/// Доступ исполнителя к заказам платных городов: тарифы, покупка, свои
/// покупки и отказ с возвратом остатка. Сводка — в профиле
/// (`CurrentUser.executorAccess`), оплату покупки проводит PaymentFlow.
abstract class ExecutorAccessRepository {
  /// Тарифы, которые сейчас продаются.
  Future<List<ExecutorPlan>> fetchPlans();

  /// Купить тариф или продолжить начатую покупку. С заглушкой оплаты —
  /// сразу оплачено; с провайдером — неоплаченная с [ExecutorEntitlement.payment].
  Future<ExecutorEntitlement> purchase(String planCode);

  /// Свои покупки, новые сверху.
  Future<List<ExecutorEntitlement>> fetchEntitlements();

  Future<ExecutorEntitlement> fetchEntitlement(int id);

  /// Отказаться и вернуть остаток: доступ по покупке прекращается сразу.
  Future<ExecutorEntitlement> refund(int id);
}
