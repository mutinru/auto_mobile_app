import '../models/blocked_user.dart';
import '../models/complaint.dart';
import 'api_client.dart';
import 'json_list.dart';
import 'safety_repository.dart';

/// Жалобы (POST /complaints) и блокировки (/users/{id}/block, /me/blocks).
class ApiSafetyRepository implements SafetyRepository {
  ApiSafetyRepository(this._client);

  final ApiClient _client;

  @override
  Future<Complaint> complain({
    required ComplaintSubject subject,
    required int subjectId,
    required ComplaintReason reason,
    String? text,
  }) async {
    final json = await _client.post('/complaints', {
      'subject_type': subject.apiValue,
      'subject_id': subjectId,
      'reason': reason.apiValue,
      'text': ?text,
    });
    return Complaint.fromJson(json['data'] as Map<String, dynamic>);
  }

  @override
  Future<void> block(int userId) => _client.post('/users/$userId/block', {});

  @override
  Future<void> unblock(int userId) => _client.delete('/users/$userId/block');

  @override
  Future<List<BlockedUser>> fetchBlocked() async {
    final json = await _client.get('/me/blocks');
    return parseList(json['data'], BlockedUser.fromJson, what: 'блокировка');
  }
}
