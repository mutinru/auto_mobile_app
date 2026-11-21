import '../models/blocked_user.dart';
import '../models/complaint.dart';
import '../models/user_summary.dart';
import 'mock_backend.dart';
import 'safety_repository.dart';

/// Жалобы и блокировки для тестов: в памяти мира [MockBackend].
class MockSafetyRepository implements SafetyRepository {
  MockSafetyRepository(this.backend);

  final MockBackend backend;

  /// Поданные жалобы — тесты проверяют, что ушло.
  final List<
    ({ComplaintSubject subject, int id, ComplaintReason reason, String? text})
  >
  complaints = [];

  final Map<int, BlockedUser> _blocked = {};

  /// Кого можно найти по id для списка «Заблокированные».
  UserSummary Function(int id) userById = (id) =>
      UserSummary(id: id, name: 'Пользователь $id');

  @override
  Future<Complaint> complain({
    required ComplaintSubject subject,
    required int subjectId,
    required ComplaintReason reason,
    String? text,
  }) async {
    complaints.add((
      subject: subject,
      id: subjectId,
      reason: reason,
      text: text,
    ));
    return Complaint(id: complaints.length, status: ComplaintStatus.open);
  }

  @override
  Future<void> block(int userId) async {
    _blocked[userId] ??= BlockedUser(
      user: userById(userId),
      blockedAt: DateTime.now(),
    );
  }

  @override
  Future<void> unblock(int userId) async => _blocked.remove(userId);

  @override
  Future<List<BlockedUser>> fetchBlocked() async =>
      _blocked.values.toList().reversed.toList();
}
