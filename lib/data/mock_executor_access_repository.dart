import '../models/executor_access.dart';
import 'api_exception.dart';
import 'executor_access_repository.dart';
import 'mock_backend.dart';

/// Доступ к заказам для тестов — поведение сервера над [MockBackend]:
/// с [MockBackend.executorAccessPaidInstantly] покупка оплачена сразу, иначе
/// ждёт платежа формой SDK (`MockBackend.settle` её активирует). Возврат —
/// вся сумма из `refundAmountNow`.
class MockExecutorAccessRepository implements ExecutorAccessRepository {
  MockExecutorAccessRepository(this.backend);

  final MockBackend backend;

  @override
  Future<List<ExecutorPlan>> fetchPlans() async =>
      List.of(backend.executorPlans);

  @override
  Future<ExecutorEntitlement> purchase(String planCode) async {
    final plan = backend.executorPlans
        .where((p) => p.code == planCode)
        .firstOrNull;
    if (plan == null) throw ApiException(404, '{"message":"Тариф не найден"}');
    return backend.startEntitlement(plan);
  }

  @override
  Future<List<ExecutorEntitlement>> fetchEntitlements() async =>
      List.of(backend.entitlements);

  @override
  Future<ExecutorEntitlement> fetchEntitlement(int id) async =>
      backend.entitlements.firstWhere((e) => e.id == id);

  @override
  Future<ExecutorEntitlement> refund(int id) async {
    final e = await fetchEntitlement(id);
    if (!e.isActive || e.refundAmountNow == null) {
      throw ApiException(422, '{"message":"Эту покупку вернуть нельзя"}');
    }
    return backend.replaceEntitlement(
      ExecutorEntitlement(
        id: e.id,
        kind: e.kind,
        status: EntitlementStatus.refunded,
        title: e.title,
        price: e.price,
        ordersTotal: e.ordersTotal,
        ordersLeft: 0,
        startsAt: e.startsAt,
        endsAt: e.endsAt,
        paidAt: e.paidAt,
        refundedAt: DateTime.now(),
        refundAmount: e.refundAmountNow,
      ),
    );
  }
}
