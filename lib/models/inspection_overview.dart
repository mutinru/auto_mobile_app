import 'inspection_panel.dart';
import 'photo_slot.dart';

/// Общий вид машины в осмотре — фото осмотра, а не пункта: по одному на
/// ракурс ([PhotoSlot]) и до [extraLimit] дополнительных. Ракурс «спереди»
/// — обложка отчёта. Зеркалит InspectionOverviewResource на бекенде.
class InspectionOverview {
  InspectionOverview({List<PanelPhoto>? photos, this.extraLimit = 4})
    : photos = photos ?? <PanelPhoto>[];

  /// Ракурсы, затем дополнительные — в порядке, который отдал сервер.
  final List<PanelPhoto> photos;

  /// Сколько фото без ракурса можно добавить.
  final int extraLimit;

  PanelPhoto? photoFor(PhotoSlot slot) =>
      photos.where((p) => p.slot == slot).firstOrNull;

  List<PanelPhoto> get extras => photos.where((p) => p.slot == null).toList();

  bool get canAddExtra => extras.length < extraLimit;

  /// Обложка отчёта: спереди, иначе первое фото.
  PanelPhoto? get cover => photoFor(PhotoSlot.front) ?? photos.firstOrNull;

  bool get isEmpty => photos.isEmpty;

  /// Всего мест: ракурсы и дополнительные.
  int get capacity => PhotoSlot.values.length + extraLimit;

  /// Независимая копия — очередь накладывает действия на неё.
  InspectionOverview copy() =>
      InspectionOverview(photos: [...photos], extraLimit: extraLimit);

  /// Снимок ракурса заменяет прежний, как на сервере; дополнительный —
  /// в конец, ракурсы — перед дополнительными по порядку [PhotoSlot].
  void add(PanelPhoto photo) {
    final slot = photo.slot;
    if (slot != null) photos.removeWhere((p) => p.slot == slot);
    photos.add(photo);
    photos.sort((a, b) => _order(a).compareTo(_order(b)));
  }

  static int _order(PanelPhoto p) => p.slot?.index ?? PhotoSlot.values.length;

  factory InspectionOverview.fromJson(Map<String, dynamic>? json) =>
      InspectionOverview(
        photos: [
          for (final p in (json?['photos'] as List? ?? const []))
            PanelPhoto.fromJson(p as Map<String, dynamic>),
        ],
        extraLimit: json?['extra_limit'] as int? ?? 4,
      );
}

/// Голосовой итог исполнителя — заметка осмотра, одна на осмотр.
/// [url] — подписанная ссылка (живёт около часа) или файл на телефоне, пока
/// запись в очереди ([isPending]).
class SummaryAudio {
  const SummaryAudio({required this.url, required this.seconds});

  final String url;
  final int seconds;

  bool get isPending => !url.startsWith('http');

  factory SummaryAudio.fromJson(Map<String, dynamic> json) => SummaryAudio(
    url: mediaUrl(json['url'] as String)!,
    seconds: json['duration_seconds'] as int,
  );

  static SummaryAudio? maybe(Object? json) =>
      json is Map<String, dynamic> ? SummaryAudio.fromJson(json) : null;
}
