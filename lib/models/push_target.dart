import 'notification_type.dart';
import 'order_kind.dart';

/// Куда ведёт тап по пушу. Разбирается из `data` FCM-сообщения: у пушей о
/// заказе это те же поля, что у записи ленты (OrderNotification::toFcm на
/// бекенде), у чата — `type: chat_message`. Все значения в data — строки.
sealed class PushTarget {
  const PushTarget();

  /// null — пуш непонятного вида: тап просто откроет приложение.
  static PushTarget? fromData(Map<String, dynamic> data) {
    final type = data['type'] as String?;
    if (type == 'chat_message') {
      return data['conversation_type'] == 'support'
          ? const SupportChatTarget()
          : null;
    }
    // подписка на новые заказы: один заказ или сводка — в ленту «Заказы
    // рядом», заказ там сверху (свободный заказ отдельным экраном не
    // открывается — отклик прямо из ленты)
    if (type == 'new_order' || type == 'new_orders') {
      return const NearbyOrdersTarget();
    }

    final notificationType = notificationTypeFromApi(type);
    // доступ к заказам: заказа нет — экран тарифов и покупок
    if (notificationType.opensExecutorAccess) {
      return ExecutorAccessTarget(
        notificationId: data['notification_id'] as String?,
      );
    }
    final orderId = int.tryParse('${data['order_id']}');
    if (orderId == null || notificationType == NotificationType.unknown) {
      return null;
    }
    final role = data['viewer_role'] as String?;
    return OrderTarget(
      type: notificationType,
      orderId: orderId,
      orderKind: orderKindFromApi(data['order_kind'] as String?),
      viewerIsCustomer: role == null
          ? notificationType.defaultViewerIsCustomer
          : role == 'customer',
      notificationId: data['notification_id'] as String?,
    );
  }
}

/// Пуш о заказе — открыть заказ и отметить запись ленты прочитанной.
class OrderTarget extends PushTarget {
  const OrderTarget({
    required this.type,
    required this.orderId,
    required this.orderKind,
    required this.viewerIsCustomer,
    this.notificationId,
  });

  final NotificationType type;
  final int orderId;
  final OrderKind orderKind;
  final bool viewerIsCustomer;

  /// id записи ленты (тот же, что в GET /notifications).
  final String? notificationId;

  /// Отклонённый или сорвавший срок исполнитель заказ уже не видит — ведём в ленту.
  bool get opensOrder => type.opensOrder;
}

/// Ответ поддержки — открыть чат поддержки.
class SupportChatTarget extends PushTarget {
  const SupportChatTarget();
}

/// Пуш подписки на новые заказы — открыть «Заказы рядом».
class NearbyOrdersTarget extends PushTarget {
  const NearbyOrdersTarget();
}

/// Пуш о доступе к заказам (платный город, конец подписки, пакет) — открыть
/// «Доступ к заказам».
class ExecutorAccessTarget extends PushTarget {
  const ExecutorAccessTarget({this.notificationId});

  final String? notificationId;
}
