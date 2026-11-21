import '../models/executor_access.dart';
import 'api_client.dart';
import 'executor_access_repository.dart';
import 'json_list.dart';

/// Доступ к заказам (/executor/*).
class ApiExecutorAccessRepository implements ExecutorAccessRepository {
  ApiExecutorAccessRepository(this._client);

  final ApiClient _client;

  @override
  Future<List<ExecutorPlan>> fetchPlans() async {
    final json = await _client.get('/executor/plans');
    return parseList(json['data'], ExecutorPlan.fromJson, what: 'тариф');
  }

  @override
  Future<ExecutorEntitlement> purchase(String planCode) async {
    final json = await _client.post(
      '/executor/plans/${Uri.encodeComponent(planCode)}/purchase',
    );
    return ExecutorEntitlement.fromJson(json['data'] as Map<String, dynamic>);
  }

  @override
  Future<List<ExecutorEntitlement>> fetchEntitlements() async {
    final json = await _client.get('/executor/entitlements');
    return parseList(
      json['data'],
      ExecutorEntitlement.fromJson,
      what: 'покупка доступа',
    );
  }

  @override
  Future<ExecutorEntitlement> fetchEntitlement(int id) async {
    final json = await _client.get('/executor/entitlements/$id');
    return ExecutorEntitlement.fromJson(json['data'] as Map<String, dynamic>);
  }

  @override
  Future<ExecutorEntitlement> refund(int id) async {
    final json = await _client.post('/executor/entitlements/$id/refund');
    return ExecutorEntitlement.fromJson(json['data'] as Map<String, dynamic>);
  }
}
