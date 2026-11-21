import '../models/blocked_user.dart';
import '../models/complaint.dart';

/// Жалобы и блокировки (Google Play, политика UGC). Жаловаться можно только
/// на то, что видишь (чужое сервер не найдёт — 404); блокировка действует в
/// обе стороны и только на новые заказы и отклики — идущий заказ она не
/// прекращает.
abstract class SafetyRepository {
  /// Повтор, пока прежняя жалоба на тот же объект открыта, сервер не
  /// заводит заново — отдаёт её же.
  Future<Complaint> complain({
    required ComplaintSubject subject,
    required int subjectId,
    required ComplaintReason reason,
    String? text,
  });

  /// Повтор безвреден.
  Future<void> block(int userId);

  Future<void> unblock(int userId);

  /// Кого заблокировал я, свежие сверху.
  Future<List<BlockedUser>> fetchBlocked();
}
