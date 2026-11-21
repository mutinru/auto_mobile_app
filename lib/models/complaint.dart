/// На что жалоба — зеркало App\Enums\ComplaintSubject на бекенде. Что
/// автор видит и может обжаловать, решает сервер (чужое — 404).
enum ComplaintSubject {
  user('user'),
  order('order'),
  response('response'),
  review('review'),
  inspection('inspection');

  const ComplaintSubject(this.apiValue);

  final String apiValue;

  /// Заголовок шторки жалобы.
  String get title => switch (this) {
    ComplaintSubject.user => 'Пожаловаться на пользователя',
    ComplaintSubject.order => 'Пожаловаться на заказ',
    ComplaintSubject.response => 'Пожаловаться на отклик',
    ComplaintSubject.review => 'Пожаловаться на отзыв',
    ComplaintSubject.inspection => 'Пожаловаться на отчёт',
  };
}

/// Причина жалобы — зеркало App\Enums\ComplaintReason. При [other] сервер
/// требует текст.
enum ComplaintReason {
  fraud('fraud', 'Мошенничество'),
  abuse('abuse', 'Оскорбления и угрозы'),
  spam('spam', 'Спам и реклама'),
  falseReport('false_report', 'Недостоверный отчёт'),
  inappropriatePhotos('inappropriate_photos', 'Неуместные фото'),
  other('other', 'Другое');

  const ComplaintReason(this.apiValue, this.label);

  final String apiValue;
  final String label;

  /// Причины, уместные для объекта: «недостоверный отчёт» и «фото» — только
  /// у отчёта, остальные — у всех.
  static List<ComplaintReason> forSubject(ComplaintSubject subject) => [
    fraud,
    abuse,
    spam,
    if (subject == ComplaintSubject.inspection) ...[
      falseReport,
      inappropriatePhotos,
    ],
    other,
  ];
}

/// Статус жалобы — зеркало App\Enums\ComplaintStatus. [unknown] — значение,
/// о котором эта сборка не знает.
enum ComplaintStatus { open, resolved, rejected, unknown }

ComplaintStatus complaintStatusFromApi(String? value) => switch (value) {
  'open' => ComplaintStatus.open,
  'resolved' => ComplaintStatus.resolved,
  'rejected' => ComplaintStatus.rejected,
  _ => ComplaintStatus.unknown,
};

/// Поданная жалоба (ComplaintResource): номер и статус. Какую меру приняли,
/// автору не сообщают.
class Complaint {
  const Complaint({required this.id, required this.status});

  final int id;
  final ComplaintStatus status;

  factory Complaint.fromJson(Map<String, dynamic> json) => Complaint(
    id: json['id'] as int,
    status: complaintStatusFromApi(json['status'] as String?),
  );
}
