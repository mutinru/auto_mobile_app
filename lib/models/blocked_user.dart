import 'user_summary.dart';

/// Строка «Заблокированные» (BlockedUserResource): кого и когда.
class BlockedUser {
  const BlockedUser({required this.user, required this.blockedAt});

  final UserSummary user;
  final DateTime blockedAt;

  factory BlockedUser.fromJson(Map<String, dynamic> json) => BlockedUser(
    user: UserSummary.fromJson(json['user'] as Map<String, dynamic>),
    blockedAt: DateTime.parse(json['blocked_at'] as String).toLocal(),
  );
}
