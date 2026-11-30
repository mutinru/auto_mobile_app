import '../config/api_config.dart';
import 'not_checked_reason.dart';
import 'panel_condition.dart';
import 'panel_status.dart';
import 'photo_slot.dart';

/// Откуда снимок детали (ревью №33): у снимка из галереи отчёт показывает
/// пометку и дату съёмки — заказчик сам решает, доверять ли.
enum PhotoSource {
  camera('camera'),
  gallery('gallery');

  const PhotoSource(this.apiValue);

  final String apiValue;
}

/// Снимок осмотра — пункта или общего вида машины: id — для удаления, url —
/// абсолютная подписанная ссылка, Bearer не нужен.
class PanelPhoto {
  const PanelPhoto({
    required this.id,
    required this.url,
    String? thumbUrl,
    this.clientId,
    this.localPath,
    this.source = PhotoSource.camera,
    this.takenAt,
    this.takenBeforeStart,
    this.slot,
  }) : thumbUrl = thumbUrl ?? url,
       awaitsPlateCheck = false;

  /// Ещё не отправленный снимок из очереди осмотра: файл на телефоне.
  /// [awaitsPlateCheck] — черновик: ждёт «Номер на фото» и «Закрасить и загрузить».
  const PanelPhoto.pending({
    required String this.clientId,
    required String path,
    this.source = PhotoSource.camera,
    this.takenAt,
    this.slot,
    this.awaitsPlateCheck = false,
  }) : id = 0,
       url = path,
       thumbUrl = path,
       localPath = path,
       takenBeforeStart = null;

  /// Снимок из ответа сервера (PhotoResource).
  factory PanelPhoto.fromJson(Map<String, dynamic> p) => PanelPhoto(
    id: p['id'] as int,
    url: _absolute(p['url'] as String),
    thumbUrl: mediaUrl(p['thumb_url'] as String?),
    clientId: p['client_id'] as String?,
    source: p['source'] == 'gallery' ? PhotoSource.gallery : PhotoSource.camera,
    takenAt: p['taken_at'] as String?,
    takenBeforeStart: p['taken_before_start'] as bool?,
    slot: PhotoSlot.fromApi(p['slot'] as String?),
  );

  /// Ракурс общего вида; у снимка пункта и дополнительного — null.
  final PhotoSlot? slot;

  /// Черновик: снят, но номер ещё не проверен — на сервер не уходит, пока
  /// исполнитель не нажмёт «Закрасить и загрузить» на экране «Номер на фото».
  final bool awaitsPlateCheck;

  /// С камеры или из галереи.
  final PhotoSource source;

  /// Дата съёмки из EXIF, как её отдал сервер («2025-05-03 14:03:22» и, если
  /// есть, смещение); null — неизвестна. Есть только у снимков из галереи.
  final String? takenAt;

  /// Снято раньше начала осмотра (считает сервер); null — неизвестно.
  final bool? takenBeforeStart;

  bool get fromGallery => source == PhotoSource.gallery;

  /// Серверный id; у снимка из очереди — 0.
  final int id;

  /// Ключ повтора загрузки (`client_id`): им очередь находит своё фото
  /// среди серверных.
  final String? clientId;

  /// Файл снимка, который ещё не на сервере. null — снимок с сервера.
  final String? localPath;

  bool get isPending => localPath != null;

  /// Полный кадр — для просмотра на весь экран.
  final String url;

  /// Превью до 480 px (`thumb_url`) — для плиток: полный кадр в плитке
  /// 72×72 качал бы мегабайты. Без превью — тот же [url].
  final String thumbUrl;
}

/// Пункт осмотра: деталь кузова на схеме или пункт вне её
/// (двигатель, тест-драйв, пороги, салон, окна, документы) — см. [isExtra].
///
/// Поля зеркалят InspectionPanelResource на бекенде
/// (app/Http/Resources/InspectionPanelResource.php):
/// id, name, zone, kind, status, condition, skippable, notChecked*,
/// defects, photoCount, maxPhotos, missing, audio*.
class InspectionPanel {
  /// Лимит фото детали кузова — для мока и тестов; с сервера лимит приходит
  /// у каждого пункта полем `max_photos` ([maxPhotos]).
  static const defaultMaxPhotos = 5;

  InspectionPanel({
    required this.id,
    required this.name,
    required this.zone,
    this.kind = 'body',
    required this.status,
    this.condition,
    this.skippable = false,
    this.notCheckedReason,
    this.notCheckedComment,
    Set<String>? defects,
    this.photoCount = 0,
    this.maxPhotos = defaultMaxPhotos,
    List<PanelPhoto>? photos,
    this.audioNoteSeconds,
    this.audioNoteUrl,
    Set<String>? missing,
  }) : defects = defects ?? <String>{},
       photos = photos ?? <PanelPhoto>[],
       missing = missing ?? <String>{};

  final String id;
  final String name;

  /// Зона для группировки в списке (Перед / Двери / Верх / Зад / Дополнительно).
  final String zone;

  /// body — деталь на схеме кузова, extra — кнопка в боковой колонке схемы.
  final String kind;

  bool get isExtra => kind == 'extra';

  PanelStatus status;
  PanelCondition? condition;

  /// Можно ли вместо оценки отметить «не проверено» — только тест-драйв
  /// (поездки могло не быть: продавец отказал, машина не на ходу).
  final bool skippable;

  /// «Не проверено» вместо оценки: причина и пояснение (обязательно при
  /// «Другое»). Взаимоисключающе с [condition] — правило сервера
  /// (InspectionPanel::setCondition()/markNotChecked()).
  NotCheckedReason? notCheckedReason;
  String? notCheckedComment;

  bool get isNotChecked => notCheckedReason != null;

  /// «Продавец отказал» или «Другое: ливень» — для отчёта и списков.
  String? get notCheckedLabel {
    final reason = notCheckedReason;
    if (reason == null) return null;
    final comment = notCheckedComment;
    if (comment == null || comment.isEmpty) return reason.label;
    return reason == NotCheckedReason.other
        ? comment
        : '${reason.label}: $comment';
  }

  final Set<String> defects;
  int photoCount;

  /// Сколько фото можно на пункт (сверх — 422). 0 — снимать нельзя:
  /// «Документы» (в ПТС и СТС персональные данные владельцев) и
  /// «Тест-драйв» (снимать нечего). Такой пункт фото не требует, блока фото
  /// у него нет ([photosAllowed]).
  final int maxPhotos;

  bool get photosAllowed => maxPhotos > 0;

  /// Снимки детали в порядке загрузки.
  final List<PanelPhoto> photos;
  int? audioNoteSeconds;

  /// Абсолютная подписанная ссылка на запись: открывается без токена,
  /// но живёт около часа — после этого осмотр надо перезагрузить.
  String? audioNoteUrl;

  /// Чего не хватает для отчёта: [missingCondition], [missingPhoto],
  /// [missingDefect]. Правило считает бекенд (InspectionPanel::missing()),
  /// клиент только показывает; старый бекенд поле не шлёт — пусто.
  Set<String> missing;

  static const missingCondition = 'condition';
  static const missingPhoto = 'photo';
  static const missingDefect = 'defect';

  /// Голосовая заметка лежит файлом на телефоне — ещё в очереди.
  bool get audioNotePending =>
      audioNoteUrl != null && !audioNoteUrl!.startsWith('http');

  /// Независимая копия: очередь накладывает свои действия на копию, а не
  /// на деталь из ответа сервера (мок-репозиторий отдаёт свои объекты).
  InspectionPanel copy() => InspectionPanel(
    id: id,
    name: name,
    zone: zone,
    kind: kind,
    status: status,
    condition: condition,
    skippable: skippable,
    notCheckedReason: notCheckedReason,
    notCheckedComment: notCheckedComment,
    defects: {...defects},
    photoCount: photoCount,
    maxPhotos: maxPhotos,
    photos: [...photos],
    audioNoteSeconds: audioNoteSeconds,
    audioNoteUrl: audioNoteUrl,
    missing: {...missing},
  );

  bool get needsPhoto => missing.contains(missingPhoto);
  bool get needsDefect => missing.contains(missingDefect);

  /// Оценена, но для отчёта не хватает фото или дефекта.
  bool get isIncomplete => condition != null && (needsPhoto || needsDefect);

  /// Чего не хватает, коротко — для списка, шторки «Осталось исправить» и
  /// сводки. null — пункт готов к отчёту.
  String? get missingLabel {
    if (isNotChecked) return null;
    if (condition == null) return 'не выбрано состояние';
    return switch ((needsPhoto, needsDefect)) {
      (true, true) => 'нужны фото и дефект',
      (true, false) => 'нужно фото',
      (false, true) => 'нужен дефект',
      (false, false) => null,
    };
  }

  /// Оценка снимает «не проверено» — поездка всё-таки была.
  void applyCondition(PanelCondition condition) {
    this.condition = condition;
    notCheckedReason = null;
    notCheckedComment = null;
    status = condition.impliedStatus;
  }

  /// «Не проверено» снимает оценку и дефекты, как сервер
  /// (InspectionPanel::markNotChecked()).
  void applyNotChecked(NotCheckedReason reason, String? comment) {
    condition = null;
    defects.clear();
    notCheckedReason = reason;
    notCheckedComment = comment;
    status = PanelStatus.notChecked;
  }

  /// Поставить или снять дефект (мок-репозиторий, как PUT/DELETE сервера):
  /// повтор ничего не меняет.
  void setDefect(String defect, {required bool on}) {
    if (!on) {
      defects.remove(defect);
    } else if (!defects.contains(defect)) {
      defects.add(defect);
    }
  }

  factory InspectionPanel.fromJson(Map<String, dynamic> json) {
    final audioNote = json['audio_note'] as Map<String, dynamic>?;
    return InspectionPanel(
      id: json['id'] as String,
      name: json['name'] as String,
      zone: json['zone'] as String,
      kind: json['kind'] as String? ?? 'body',
      status: panelStatusFromApi(json['status'] as String),
      condition: panelConditionFromApi(json['condition'] as String?),
      skippable: json['skippable'] as bool? ?? false,
      notCheckedReason: NotCheckedReason.fromApi(
        json['not_checked_reason'] as String?,
      ),
      notCheckedComment: json['not_checked_comment'] as String?,
      defects: {
        for (final d in (json['defects'] as List))
          (d as Map<String, dynamic>)['label'] as String,
      },
      photoCount: json['photo_count'] as int,
      maxPhotos: json['max_photos'] as int,
      photos: [
        for (final p in (json['photos'] as List? ?? const []))
          PanelPhoto.fromJson(p as Map<String, dynamic>),
      ],
      audioNoteSeconds: audioNote?['duration_seconds'] as int?,
      audioNoteUrl: audioNote == null
          ? null
          : _absolute(audioNote['url'] as String),
      missing: {
        for (final m in (json['missing'] as List? ?? const [])) m as String,
      },
    );
  }
}

/// Бекенд отдаёт относительную подписанную ссылку — дописываем хост.
String _absolute(String url) =>
    url.startsWith('http') ? url : '${ApiConfig.origin}$url';

/// [_absolute] для необязательной ссылки (фото таблички VIN и т. п.).
String? mediaUrl(String? url) => url == null ? null : _absolute(url);
