import 'dart:ui' show Rect;

import '../models/inspection_overview.dart';
import '../models/inspection_panel.dart';
import '../models/not_checked_reason.dart';
import '../models/panel_condition.dart';
import '../models/panel_status.dart';
import '../models/photo_slot.dart';

/// Действие осмотра в очереди ([InspectionOutbox]): исполнитель уже видит его
/// результат, сервер — ещё нет. Хранится в JSON на диске, поэтому
/// переживает перезапуск приложения.
sealed class InspectionOp {
  const InspectionOp({required this.id, required this.panelId});

  /// Номер действия в очереди — по нему очередь снимает отправленное.
  final int id;

  /// Код пункта. null — медиа самого осмотра, как на сервере: фото без
  /// пункта — общий вид машины, голосовая заметка — итог.
  final String? panelId;

  /// Действие не уходит на сервер: черновик снимка ждёт «Закрасить и загрузить».
  bool get held => false;

  /// Файл действия в папке очереди (фото, запись) — удаляется вместе с ним.
  String? get file => null;

  Map<String, dynamic> toJson();

  static InspectionOp fromJson(Map<String, dynamic> j) {
    final id = j['id'] as int;
    final panel = j['panel'] as String?;
    return switch (j['type'] as String) {
      'condition' => SetConditionOp(
        id: id,
        panelId: panel!,
        condition: panelConditionFromApi(j['condition'] as String)!,
      ),
      'not_checked' => SetNotCheckedOp(
        id: id,
        panelId: panel!,
        reason: NotCheckedReason.fromApi(j['reason'] as String)!,
        comment: j['comment'] as String?,
      ),
      'defect' => SetDefectOp(
        id: id,
        panelId: panel!,
        defectId: j['defect_id'] as int,
        label: j['label'] as String,
        on: j['on'] as bool,
      ),
      'add_photo' => AddPhotoOp(
        id: id,
        panelId: panel,
        clientId: j['client_id'] as String,
        path: j['path'] as String,
        source: j['source'] == 'gallery'
            ? PhotoSource.gallery
            : PhotoSource.camera,
        takenAt: j['taken_at'] as String?,
        slot: PhotoSlot.fromApi(j['slot'] as String?),
        draft: j['draft'] as bool? ?? false,
        prepared: j['prepared'] as bool? ?? false,
        plateBoxes: [
          for (final b in (j['plate_boxes'] as List? ?? const []))
            _rect(b as List),
        ],
        replacesPhotoId: j['replaces_photo_id'] as int?,
        replacesClientId: j['replaces_client_id'] as String?,
      ),
      'delete_photo' => DeletePhotoOp(
        id: id,
        panelId: panel,
        photoId: j['photo_id'] as int?,
        clientId: j['client_id'] as String?,
      ),
      'set_audio' => SetAudioOp(
        id: id,
        panelId: panel,
        path: j['path'] as String,
        seconds: j['seconds'] as int,
      ),
      'delete_audio' => DeleteAudioOp(id: id, panelId: panel),
      final t => throw FormatException('Неизвестное действие осмотра: $t'),
    };
  }

  Map<String, dynamic> _base(String type) => {
    'id': id,
    'panel': panelId,
    'type': type,
  };
}

Rect _rect(List<dynamic> b) => Rect.fromLTRB(
  (b[0] as num).toDouble(),
  (b[1] as num).toDouble(),
  (b[2] as num).toDouble(),
  (b[3] as num).toDouble(),
);

class SetConditionOp extends InspectionOp {
  const SetConditionOp({
    required super.id,
    required String super.panelId,
    required this.condition,
  });

  final PanelCondition condition;

  @override
  Map<String, dynamic> toJson() => {
    ..._base('condition'),
    'condition': condition.apiValue,
  };
}

/// «Не проверено» вместо оценки (тест-драйв). Отменяет [SetConditionOp]
/// того же пункта и отменяется им — как на сервере.
class SetNotCheckedOp extends InspectionOp {
  const SetNotCheckedOp({
    required super.id,
    required String super.panelId,
    required this.reason,
    this.comment,
  });

  final NotCheckedReason reason;
  final String? comment;

  @override
  Map<String, dynamic> toJson() => {
    ..._base('not_checked'),
    'reason': reason.apiValue,
    'comment': ?comment,
  };
}

/// Поставить или снять дефект — явным состоянием (PUT/DELETE), как №6.
class SetDefectOp extends InspectionOp {
  const SetDefectOp({
    required super.id,
    required String super.panelId,
    required this.defectId,
    required this.label,
    required this.on,
  });

  final int defectId;
  final String label;
  final bool on;

  @override
  Map<String, dynamic> toJson() => {
    ..._base('defect'),
    'defect_id': defectId,
    'label': label,
    'on': on,
  };
}

/// Загрузка снимка: [clientId] — ключ повтора на сервере (`client_id`).
/// Без пункта — фото общего вида ([slot] — ракурс или дополнительное).
/// С [replacesPhotoId]/[replacesClientId] — замена снимка закрашенной копией
/// одним действием (`replaces` на сервере), а не «загрузить + удалить».
class AddPhotoOp extends InspectionOp {
  const AddPhotoOp({
    required super.id,
    required super.panelId,
    required this.clientId,
    required this.path,
    this.source = PhotoSource.camera,
    this.takenAt,
    this.slot,
    this.draft = false,
    this.prepared = false,
    this.plateBoxes = const [],
    this.replacesPhotoId,
    this.replacesClientId,
  }) : assert(replacesPhotoId == null || replacesClientId == null);

  final String clientId;
  final String path;

  /// Камера или галерея (ревью №33) и дата съёмки из EXIF галереи.
  final PhotoSource source;
  final String? takenAt;

  /// Ракурс общего вида.
  final PhotoSlot? slot;

  /// Черновик: номер не проверен — снимок не уходит, пока исполнитель не
  /// нажмёт «Закрасить и загрузить» на экране «Номер на фото».
  final bool draft;

  /// Файл уже сжат и номер на нём закрашен — отправить как есть.
  final bool prepared;

  /// Рамки номера в долях кадра (0…1) — экран «Номер на фото» вернёт их,
  /// если черновик открыть снова.
  final List<Rect> plateBoxes;

  /// Какой снимок заменяет: серверный id или, пока тот сам в очереди и id
  /// не известен, его ключ (id найдётся при отправке, как у удаления).
  final int? replacesPhotoId;
  final String? replacesClientId;

  /// Замена: копия встаёт на место прежнего снимка.
  bool get replaces => replacesPhotoId != null || replacesClientId != null;

  /// Это тот снимок, который заменяют.
  bool replacesPhoto(PanelPhoto p) =>
      (replacesPhotoId != null && p.id == replacesPhotoId) ||
      (replacesClientId != null && p.clientId == replacesClientId);

  @override
  bool get held => draft;

  @override
  String get file => path;

  AddPhotoOp copyWith({
    String? path,
    bool? draft,
    bool? prepared,
    List<Rect>? plateBoxes,
  }) => AddPhotoOp(
    id: id,
    panelId: panelId,
    clientId: clientId,
    path: path ?? this.path,
    source: source,
    takenAt: takenAt,
    slot: slot,
    draft: draft ?? this.draft,
    prepared: prepared ?? this.prepared,
    plateBoxes: plateBoxes ?? this.plateBoxes,
    replacesPhotoId: replacesPhotoId,
    replacesClientId: replacesClientId,
  );

  PanelPhoto get pendingPhoto => PanelPhoto.pending(
    clientId: clientId,
    path: path,
    source: source,
    takenAt: takenAt,
    slot: slot,
    awaitsPlateCheck: draft,
  );

  @override
  Map<String, dynamic> toJson() => {
    ..._base('add_photo'),
    'client_id': clientId,
    'path': path,
    'source': source.apiValue,
    'taken_at': ?takenAt,
    'slot': ?slot?.apiValue,
    if (draft) 'draft': true,
    if (prepared) 'prepared': true,
    if (plateBoxes.isNotEmpty)
      'plate_boxes': [
        for (final b in plateBoxes) [b.left, b.top, b.right, b.bottom],
      ],
    'replaces_photo_id': ?replacesPhotoId,
    'replaces_client_id': ?replacesClientId,
  };
}

/// Удаление снимка: серверный [photoId] или, если снимок ушёл из очереди
/// и id ещё не известен, его [clientId].
class DeletePhotoOp extends InspectionOp {
  const DeletePhotoOp({
    required super.id,
    required super.panelId,
    this.photoId,
    this.clientId,
  }) : assert(photoId != null || clientId != null);

  final int? photoId;
  final String? clientId;

  @override
  Map<String, dynamic> toJson() => {
    ..._base('delete_photo'),
    'photo_id': ?photoId,
    'client_id': ?clientId,
  };
}

class SetAudioOp extends InspectionOp {
  const SetAudioOp({
    required super.id,
    required super.panelId,
    required this.path,
    required this.seconds,
  });

  final String path;
  final int seconds;

  @override
  String get file => path;

  @override
  Map<String, dynamic> toJson() => {
    ..._base('set_audio'),
    'path': path,
    'seconds': seconds,
  };
}

class DeleteAudioOp extends InspectionOp {
  const DeleteAudioOp({required super.id, required super.panelId});

  @override
  Map<String, dynamic> toJson() => _base('delete_audio');
}

/// Детали, какими их видит исполнитель: подтверждённые сервером плюс
/// действия очереди поверх. Единственное место, где статус и `missing`
/// считаются на телефоне, — и только у деталей с неотправленными
/// действиями; ответ сервера потом их заменит. [confirmed] не меняется.
List<InspectionPanel> applyPending(
  List<InspectionPanel> confirmed,
  List<InspectionOp> pending,
) {
  if (pending.isEmpty) return confirmed;
  final touched = {for (final op in pending) op.panelId};
  final byId = {
    for (final p in confirmed) p.id: touched.contains(p.id) ? p.copy() : p,
  };
  for (final op in pending) {
    final panel = byId[op.panelId];
    if (panel != null) _apply(panel, op);
  }
  for (final id in touched) {
    final panel = byId[id];
    if (panel != null) _recomputeMissing(panel);
  }
  return [for (final p in confirmed) byId[p.id]!];
}

void _apply(InspectionPanel panel, InspectionOp op) {
  switch (op) {
    case SetConditionOp(:final condition):
      panel.applyCondition(condition);
    case SetNotCheckedOp(:final reason, :final comment):
      panel.applyNotChecked(reason, comment);
    case SetDefectOp(:final label, :final on):
      panel.setDefect(label, on: on);
    case AddPhotoOp(:final clientId):
      // сервер уже вернул этот снимок (ответ пришёл раньше, чем действие
      // снято, или потерялся и осмотр перечитан) — второй плитки не нужно
      if (panel.photos.any((p) => p.clientId == clientId)) return;
      final i = op.replaces ? panel.photos.indexWhere(op.replacesPhoto) : -1;
      if (i == -1) {
        panel.photos.add(op.pendingPhoto);
      } else {
        // закрашенная копия — на месте снимка, который заменяет
        panel.photos[i] = op.pendingPhoto;
      }
      panel.photoCount = panel.photos.length;
    case DeletePhotoOp(:final photoId, :final clientId):
      panel.photos.removeWhere(
        (p) =>
            (photoId != null && p.id == photoId) ||
            (clientId != null && p.clientId == clientId),
      );
      panel.photoCount = panel.photos.length;
    case SetAudioOp(:final path, :final seconds):
      panel
        ..audioNoteUrl = path
        ..audioNoteSeconds = seconds;
    case DeleteAudioOp():
      panel
        ..audioNoteUrl = null
        ..audioNoteSeconds = null;
  }
}

/// Повтор `InspectionPanel::missing()` с бекенда.
void _recomputeMissing(InspectionPanel panel) {
  if (panel.isNotChecked) {
    panel
      ..status = PanelStatus.notChecked
      ..missing = {};
    return;
  }
  final c = panel.condition;
  if (c == null) {
    panel
      ..status = PanelStatus.none
      ..missing = {InspectionPanel.missingCondition};
    return;
  }
  panel.missing = {
    if (c.requiresPhoto && panel.photosAllowed && panel.photos.isEmpty)
      InspectionPanel.missingPhoto,
    if (c.requiresDefect && panel.defects.isEmpty)
      InspectionPanel.missingDefect,
  };
}

/// Общий вид машины, каким его видит исполнитель: подтверждённый сервером
/// плюс неотправленные снимки без пункта (как [applyPending] для пунктов).
/// [confirmed] не меняется.
InspectionOverview applyPendingOverview(
  InspectionOverview confirmed,
  List<InspectionOp> pending,
) {
  final ops = pending.where(
    (op) => op.panelId == null && (op is AddPhotoOp || op is DeletePhotoOp),
  );
  if (ops.isEmpty) return confirmed;
  final view = confirmed.copy();
  for (final op in ops) {
    switch (op) {
      case AddPhotoOp(:final clientId):
        // уже на сервере — как в [applyPending]
        if (view.photos.any((p) => p.clientId == clientId)) continue;
        final i = op.replaces ? view.photos.indexWhere(op.replacesPhoto) : -1;
        if (i == -1) {
          view.add(op.pendingPhoto);
        } else {
          view.photos[i] = op.pendingPhoto;
        }
      case DeletePhotoOp(:final photoId, :final clientId):
        view.photos.removeWhere(
          (p) =>
              (photoId != null && p.id == photoId) ||
              (clientId != null && p.clientId == clientId),
        );
      default:
    }
  }
  return view;
}

/// Голосовой итог с неотправленной записью или удалением поверх.
SummaryAudio? applyPendingSummary(
  SummaryAudio? confirmed,
  List<InspectionOp> pending,
) {
  var view = confirmed;
  for (final op in pending) {
    if (op.panelId != null) continue;
    switch (op) {
      case SetAudioOp(:final path, :final seconds):
        view = SummaryAudio(url: path, seconds: seconds);
      case DeleteAudioOp():
        view = null;
      default:
    }
  }
  return view;
}
