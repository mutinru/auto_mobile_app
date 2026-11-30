/// Почему пункт осмотра не проверен — вместо оценки. Отметить так можно
/// только пункт с `skippable` (тест-драйв: продавец отказал, машина не на
/// ходу). Совпадает с App\Enums\NotCheckedReason на бекенде.
enum NotCheckedReason {
  sellerRefused('seller_refused', 'Продавец отказал'),
  notDrivable('not_drivable', 'Машина не на ходу'),
  noDrivingAccess('no_driving_access', 'Нет допуска к управлению'),
  other('other', 'Другое');

  const NotCheckedReason(this.apiValue, this.label);

  final String apiValue;
  final String label;

  /// «Другое» без пояснения ничего не скажет заказчику — сервер требует
  /// комментарий (иначе 422).
  bool get requiresComment => this == NotCheckedReason.other;

  /// Неизвестный код (новее приложения) — «Другое»: пункт всё равно не
  /// проверен, пояснение придёт комментарием.
  static NotCheckedReason? fromApi(String? value) => value == null
      ? null
      : NotCheckedReason.values.firstWhere(
          (r) => r.apiValue == value,
          orElse: () => NotCheckedReason.other,
        );
}
