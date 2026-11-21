import 'order_response_status.dart';
import 'user_summary.dart';

class OrderResponse {
  const OrderResponse({
    required this.id,
    required this.status,
    required this.proposedPrice,
    required this.executor,
    this.message,
    this.hidden = false,
  });

  final int id;
  final OrderResponseStatus status;
  final int proposedPrice;
  final String? message;

  /// Текст скрыт модератором по жалобе; выбрать исполнителя всё равно можно.
  final bool hidden;
  final UserSummary executor;

  factory OrderResponse.fromJson(Map<String, dynamic> json) => OrderResponse(
    id: json['id'] as int,
    status: orderResponseStatusFromApi(json['status'] as String),
    proposedPrice: json['proposed_price'] as int,
    message: json['message'] as String?,
    hidden: json['hidden'] as bool? ?? false,
    executor: UserSummary.fromJson(json['executor'] as Map<String, dynamic>),
  );
}
