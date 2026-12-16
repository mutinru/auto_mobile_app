import 'dart:async';

import 'dart:ui' show Rect;

import 'package:flutter/foundation.dart';

import '../data/inspection_repository.dart';
import '../models/car.dart';
import '../models/defect_def.dart';
import '../models/inspection_overview.dart';
import '../models/inspection_panel.dart';
import '../models/not_checked_reason.dart';
import '../models/panel_condition.dart';
import '../models/panel_status.dart';
import '../models/photo_slot.dart';
import '../widgets/api_error.dart';
import 'inspection_op.dart';
import 'inspection_outbox.dart';

/// Единственный источник правды для экрана осмотра в рамках сессии.
///
/// Детали — те, что подтвердил сервер, плюс действия очереди поверх
/// ([applyPending]). Мутации не ждут сеть (ревью №12): действие ложится в
/// [InspectionOutbox] и сразу видно, очередь отправит его, когда будет
/// связь, а ответ сервера (деталь целиком) заменит локальный расчёт.
/// Отказ сервера приходит в [rejections].
class InspectionStore extends ChangeNotifier {
  InspectionStore(
    this._repository, {
    this.readOnly = false,
    InspectionOutbox? outbox,
  }) : _outbox = readOnly
           ? null
           : (outbox ?? InspectionOutbox.memory(_repository)) {
    _outbox?.addListener(_onOutboxChanged);
    _events = _outbox?.events.listen(_onOutboxEvent);
  }

  final InspectionRepository _repository;

  /// Осмотр только для просмотра: заказчик подбора смотрит кандидата, сервер
  /// запись ему не разрешит (403). Экраны гасят все мутации.
  final bool readOnly;

  final InspectionOutbox? _outbox;
  StreamSubscription<OutboxEvent>? _events;

  Car? _car;

  /// Детали, как их отдал сервер (или копия на телефоне).
  List<InspectionPanel> _confirmed = const [];

  /// [_confirmed] с действиями очереди поверх — то, что видит исполнитель.
  List<InspectionPanel> _panels = const [];

  /// Медиа самого осмотра (не пункты): общий вид машины и голосовой итог —
  /// подтверждённые сервером и с очередью поверх.
  InspectionOverview _confirmedOverview = InspectionOverview();
  InspectionOverview _overview = InspectionOverview();
  SummaryAudio? _confirmedSummary;
  SummaryAudio? _summary;
  List<DefectDef> _defectCatalog = const [];

  /// код пункта -> метки доступных дефектов в порядке каталога; строится
  /// один раз при [load], экран детали читает его на каждой перерисовке.
  Map<String, List<String>> _defectsByPanel = const {};
  bool _loading = false;
  String? _loadError;
  bool _offline = false;

  final _rejections = StreamController<String>.broadcast();

  /// «Не сохранилось: <деталь> — <причина>»: сервер отказал действию из
  /// очереди (заказчик уже оплатил отчёт, лимит фото). Экран показывает
  /// снекбар; стор сам перечитывает осмотр.
  Stream<String> get rejections => _rejections.stream;

  /// Осмотр открыт из копии на телефоне: сети не было.
  bool get isOffline => _offline;

  /// Сколько действий ещё не на сервере.
  int get pendingCount => _outbox?.pendingCount ?? 0;

  /// Очередь ждёт сеть (последняя попытка не прошла).
  bool get isWaitingForNetwork => _outbox?.state == OutboxState.waiting;

  /// Отчёт можно отправлять: всё заполнено и уже на сервере.
  bool get canSendReport => isReportComplete && pendingCount == 0;

  void _recompute() {
    final pending = _outbox?.pending ?? const <InspectionOp>[];
    _panels = applyPending(_confirmed, pending);
    _overview = applyPendingOverview(_confirmedOverview, pending);
    _summary = applyPendingSummary(_confirmedSummary, pending);
  }

  void _apply(InspectionSnapshot snapshot) {
    _car = snapshot.car;
    _confirmed = snapshot.panels;
    _confirmedOverview = snapshot.overview;
    _confirmedSummary = snapshot.summaryAudio;
    _offline = snapshot.offline;
  }

  void _onOutboxChanged() {
    _recompute();
    notifyListeners();
  }

  void _onOutboxEvent(OutboxEvent event) {
    switch (event) {
      case PanelConfirmed(:final panel):
        final i = _confirmed.indexWhere((p) => p.id == panel.id);
        if (i == -1) return;
        _confirmed = [..._confirmed]..[i] = panel;
        _onOutboxChanged();
        // сервер ответил — сеть вернулась: копию заменит свежий осмотр
        if (_offline) unawaited(_refresh());
      case OverviewConfirmed(:final overview):
        _confirmedOverview = overview;
        _onOutboxChanged();
        if (_offline) unawaited(_refresh());
      case SummaryConfirmed(:final audio):
        _confirmedSummary = audio;
        _onOutboxChanged();
        if (_offline) unawaited(_refresh());
      case OpRejected(:final panelId, :final message):
        final name = panelId == null
            ? 'Общий вид или итог'
            : _confirmed
                  .where((p) => p.id == panelId)
                  .map((p) => p.name)
                  .firstOrNull;
        _rejections.add(
          name == null
              ? 'Не сохранилось: $message'
              : 'Не сохранилось: $name — $message',
        );
        unawaited(_refresh());
      case RefreshNeeded():
        unawaited(_refresh());
    }
  }

  /// Перечитать осмотр с сервера без спиннера (плашка «показана
  /// сохранённая копия»). Сети всё ещё нет — останется копия.
  Future<void> refresh() => _refresh();

  /// Тихо перечитать осмотр (без спиннера): после отказа сервера.
  Future<void> _refresh() async {
    try {
      final snapshot = await _repository.fetchInspection();
      if (snapshot.offline) return;
      _apply(snapshot);
      _onOutboxChanged();
    } catch (_) {
      // не вышло — останется то, что было
    }
  }

  @override
  void dispose() {
    _outbox?.removeListener(_onOutboxChanged);
    _events?.cancel();
    _rejections.close();
    super.dispose();
  }

  Car? get car => _car;

  /// Общий вид машины (ракурсы и дополнительные фото) с очередью поверх.
  InspectionOverview get overview => _overview;

  /// Голосовой итог исполнителя; файл на телефоне, пока не отправлен.
  SummaryAudio? get summaryAudio => _summary;

  /// Черновики снимков: номер не проверен, на сервер не уходят — отчёт не
  /// отправить, пока они есть (они в очереди).
  List<AddPhotoOp> get drafts => _outbox?.drafts ?? const [];

  /// Что снято: «Передний бампер», «Общий вид · спереди» — для черновиков
  /// и экрана «Номер на фото».
  String photoTitle({String? panelId, PhotoSlot? slot}) {
    if (panelId == null) {
      return slot == null
          ? 'Общий вид'
          : 'Общий вид · ${slot.label.toLowerCase()}';
    }
    return _panels.where((p) => p.id == panelId).firstOrNull?.name ?? panelId;
  }

  /// Неотправленный снимок по ключу — экран «Номер на фото» берёт из него
  /// файл и прежние рамки.
  AddPhotoOp? queuedPhoto(String clientId) => _outbox?.queuedPhoto(clientId);

  /// Текст ошибки загрузки — без него экран остался бы на спиннере:
  /// гейт там ещё и на car == null.
  String? get loadError => _loadError;
  List<InspectionPanel> get panels => List.unmodifiable(_panels);

  /// Чипы дефектов для пункта: доступные ему плюс уже отмеченные вне списка
  /// (каталог могли поменять после отметки — снять такой дефект сервер даёт).
  List<String> defectLabelsFor(InspectionPanel panel) {
    final allowed = _defectsByPanel[panel.id] ?? const <String>[];
    final stale = panel.defects.where((d) => !allowed.contains(d));
    return stale.isEmpty ? allowed : [...allowed, ...stale];
  }

  bool get isLoading => _loading;

  int get totalCount => _panels.length;
  int get evaluatedCount =>
      _panels.where((p) => p.status != PanelStatus.none).length;
  int get remainingCount => totalCount - evaluatedCount;

  /// Первый неоценённый пункт в серверном порядке (кузов, затем extra) —
  /// с него схема предлагает начать или продолжить осмотр.
  InspectionPanel? get firstUnrated {
    for (final p in _panels) {
      if (p.status == PanelStatus.none) return p;
    }
    return null;
  }

  /// Оценённые пункты, которым для отчёта не хватает фото или дефекта.
  List<InspectionPanel> get incompletePanels =>
      _panels.where((p) => p.isIncomplete).toList();

  /// Куда вести исполнителя дальше: сначала неоценённые, потом недоделанные.
  InspectionPanel? get firstIncomplete {
    final unrated = firstUnrated;
    if (unrated != null) return unrated;
    for (final p in _panels) {
      if (p.isIncomplete) return p;
    }
    return null;
  }

  /// Что мешает отправить отчёт, в серверном порядке: неоценённые и
  /// недозаполненные пункты. По нему строятся шторка «Осталось исправить»
  /// и счётчик режима исправления.
  List<InspectionPanel> get problems => _panels
      .where((p) => p.status == PanelStatus.none || p.isIncomplete)
      .toList();

  /// Обычный проход «Дальше» дошёл до конца — последний пункт оценён.
  /// Дальше схема ведёт не по порядку, а к списку того, что осталось.
  bool get passFinished =>
      _panels.isNotEmpty && _panels.last.status != PanelStatus.none;

  /// Отчёт можно отправлять: всё оценено и дозаполнено (то же проверит сервер).
  bool get isReportComplete =>
      remainingCount == 0 && !_panels.any((p) => p.isIncomplete);

  /// Ошибка не пробрасывается — она в [loadError], экран рисует её с
  /// «Повторить» вместо вечного спиннера.
  Future<void> load() async {
    _loading = true;
    _loadError = null;
    notifyListeners();
    try {
      await _outbox?.ready;
      final results = await Future.wait([
        _repository.fetchInspection(),
        _repository.fetchDefectCatalog(),
      ]);
      final snapshot = results[0] as InspectionSnapshot;
      _apply(snapshot);
      _defectCatalog = results[1] as List<DefectDef>;
      _defectsByPanel = _indexDefects(_defectCatalog, _confirmed);
      _recompute();
      // долги прошлого раза — на сервер, если сеть есть
      if (!_offline) unawaited(_outbox?.flush());
    } catch (e) {
      _loadError = apiErrorText(e);
    } finally {
      _loading = false;
      notifyListeners();
    }
  }

  static Map<String, List<String>> _indexDefects(
    List<DefectDef> catalog,
    List<InspectionPanel> panels,
  ) {
    // Бекенд без привязок (поле panels не пришло) — весь каталог на всё, как раньше.
    final unscoped = catalog.every((d) => d.panelCodes.isEmpty);
    return {
      for (final p in panels)
        p.id: [
          for (final d in catalog)
            if (unscoped || d.panelCodes.contains(p.id)) d.label,
        ],
    };
  }

  InspectionPanel panelById(String id) => _panels.firstWhere((p) => p.id == id);

  int indexOf(String id) => _panels.indexWhere((p) => p.id == id);

  InspectionPanel? nextAfter(String id) {
    final i = indexOf(id);
    if (i == -1 || i + 1 >= _panels.length) return null;
    return _panels[i + 1];
  }

  void _replacePanel(InspectionPanel updated) {
    final i = _confirmed.indexWhere((p) => p.id == updated.id);
    if (i == -1) return;
    _confirmed = [..._confirmed]..[i] = updated;
    _recompute();
    notifyListeners();
  }

  /// Действие — в очередь, сразу на экран; Future закончится, когда
  /// очередь отработает (в тестах с моком — ответ уже получен). Экраны его
  /// не ждут: без сети это минуты. Без очереди (только просмотр) — прямой
  /// запрос, как раньше.
  Future<void> _queue(
    Future<void> Function(InspectionOutbox outbox) enqueue,
    Future<InspectionPanel> Function() direct,
  ) async {
    final outbox = _outbox;
    if (outbox == null) return _replacePanel(await direct());
    await enqueue(outbox);
    await outbox.flush();
  }

  /// [_queue] для медиа самого осмотра: прямой путь сам применяет ответ.
  Future<void> _queueMedia(
    Future<void> Function(InspectionOutbox outbox) enqueue,
    Future<void> Function() direct,
  ) async {
    final outbox = _outbox;
    if (outbox == null) return direct();
    await enqueue(outbox);
    await outbox.flush();
  }

  Future<void> applyCondition(String panelId, PanelCondition condition) =>
      _queue(
        (o) => o.setCondition(panelId, condition),
        () => _repository.updateCondition(panelId, condition),
      );

  /// «Не проверено» вместо оценки (тест-драйв не состоялся).
  Future<void> markNotChecked(
    String panelId,
    NotCheckedReason reason,
    String? comment,
  ) => _queue(
    (o) => o.setNotChecked(panelId, reason, comment),
    () => _repository.markNotChecked(panelId, reason, comment),
  );

  /// Нажатие по дефекту на экране. Желаемое состояние — от того, что видел
  /// пользователь, на сервер уходит явное «поставить/снять» (setDefect):
  /// повтор запроса не перевернёт дефект обратно.
  Future<void> toggleDefect(String panelId, String defectLabel) {
    final defect = _defectCatalog.firstWhere((d) => d.label == defectLabel);
    final on = !panelById(panelId).defects.contains(defectLabel);
    return _queue(
      (o) => o.setDefect(panelId, defect.id, defectLabel, on: on),
      () => _repository.setDefect(panelId, defect.id, on: on),
    );
  }

  /// Снимок детали; из галереи — с датой съёмки из EXIF (ревью №33).
  Future<void> uploadPhoto(
    String panelId,
    String filePath, {
    PhotoSource source = PhotoSource.camera,
    String? takenAt,
  }) => _queue(
    (o) => o.addPhoto(panelId, filePath, source: source, takenAt: takenAt),
    () => _repository.uploadPhoto(
      panelId,
      filePath,
      source: source,
      takenAt: takenAt,
    ),
  );

  /// Голосовая заметка пункта. Future кончается, когда запись в очереди
  /// (файл скопирован, сеть не ждём): после этого редактор стирает свою
  /// запись. Не скопировалась — исключение, редактор скажет об этом.
  Future<void> uploadAudioNote(
    String panelId,
    String filePath,
    int durationSeconds,
  ) async {
    final outbox = _outbox;
    if (outbox == null) {
      return _replacePanel(
        await _repository.uploadAudioNote(panelId, filePath, durationSeconds),
      );
    }
    await outbox.setAudio(panelId, filePath, durationSeconds);
    unawaited(outbox.flush());
  }

  Future<void> deleteAudioNote(String panelId) => _queue(
    (o) => o.deleteAudio(panelId),
    () => _repository.deleteAudioNote(panelId),
  );

  /// Удалить снимок детали: серверный — по id, ещё не отправленный — из
  /// очереди.
  Future<void> deletePhoto(String panelId, PanelPhoto photo) => _queue(
    (o) => o.deletePhoto(panelId, photo),
    () => _repository.deletePhoto(photo.id),
  );

  // --- медиа осмотра: общий вид, голосовой итог, черновики -------------

  /// Снимок общего вида: с [slot] — ракурс (новый заменяет прежний), без —
  /// дополнительный.
  Future<void> uploadOverviewPhoto(
    PhotoSlot? slot,
    String filePath, {
    PhotoSource source = PhotoSource.camera,
    String? takenAt,
  }) => _queueMedia(
    (o) => o
        .addPhoto(null, filePath, slot: slot, source: source, takenAt: takenAt)
        .then((_) {}),
    () => _repository
        .uploadOverviewPhoto(
          filePath,
          slot: slot,
          source: source,
          takenAt: takenAt,
        )
        .then((overview) => _confirmOverview(overview)),
  );

  Future<void> deleteOverviewPhoto(PanelPhoto photo) => _queueMedia(
    (o) => o.deletePhoto(null, photo),
    () => _repository
        .deleteOverviewPhoto(photo.id)
        .then((overview) => _confirmOverview(overview)),
  );

  /// Черновик снимка пункта или общего вида: номер ещё не проверен, на
  /// сервер он уйдёт только после «Закрасить и загрузить» ([finishPlateCheck]).
  /// Возвращает ключ снимка; без очереди (только просмотр) — null.
  Future<String?> addPhotoDraft(
    String? panelId,
    String filePath, {
    PhotoSlot? slot,
    PhotoSource source = PhotoSource.camera,
    String? takenAt,
  }) async {
    final outbox = _outbox;
    if (outbox == null) return null;
    return outbox.addPhoto(
      panelId,
      filePath,
      slot: slot,
      source: source,
      takenAt: takenAt,
      draft: true,
    );
  }

  /// «Закрасить и загрузить» на экране «Номер на фото»: снимок с закрашенным номером
  /// ([maskedPath]; null — номера в кадре нет, уходит как снят) выходит из
  /// черновиков в отправку.
  Future<void> finishPlateCheck(
    String clientId, {
    String? maskedPath,
    List<Rect> plateBoxes = const [],
  }) async {
    final outbox = _outbox;
    if (outbox == null) return;
    await outbox.updateQueuedPhoto(
      clientId,
      maskedPath: maskedPath,
      release: true,
      plateBoxes: plateBoxes,
    );
    // сеть не ждём: снимок уйдёт очередью
    unawaited(outbox.flush());
  }

  /// Сжатая копия черновика ([preparedPath]) вместо снятого файла: её
  /// размечают и отправляют без второго сжатия.
  Future<void> setDraftCopy(String clientId, String preparedPath) async =>
      _outbox?.updateQueuedPhoto(clientId, maskedPath: preparedPath);

  /// Экран «Номер на фото» закрыли без «Закрасить и загрузить»: черновик остаётся, рамки
  /// запоминаются до следующего раза.
  Future<void> keepDraft(String clientId, List<Rect> plateBoxes) async =>
      _outbox?.updateQueuedPhoto(clientId, plateBoxes: plateBoxes);

  /// «Скрыть номер» у снимка, который уже не черновик: ещё в очереди — файл
  /// подменяется закрашенным; уже на сервере (или как раз уходит) —
  /// закрашенная копия заменяет его одним действием (`replaces`). Раньше это
  /// были «загрузить + удалить»: на полном пункте загрузка упиралась в лимит,
  /// а удаление проходило — снимок пропадал.
  Future<void> replaceWithMasked(
    String? panelId,
    PanelPhoto photo,
    String maskedPath,
  ) async {
    final outbox = _outbox;
    if (outbox == null) return;
    final clientId = photo.clientId;
    if (photo.isPending &&
        clientId != null &&
        await outbox.updateQueuedPhoto(clientId, maskedPath: maskedPath)) {
      unawaited(outbox.flush());
      return;
    }
    await outbox.addPhoto(
      panelId,
      maskedPath,
      slot: photo.slot,
      source: photo.source,
      takenAt: photo.takenAt,
      prepared: true,
      // уходящий из очереди снимок id ещё не знает — найдётся по ключу
      replacesPhotoId: photo.isPending ? null : photo.id,
      replacesClientId: photo.isPending ? clientId : null,
    );
    unawaited(outbox.flush());
  }

  /// Голосовой итог — один на осмотр, новый заменяет прежний. Как
  /// [uploadAudioNote]: Future — до очереди, не до сервера (раньше редактор
  /// крутил спиннер, пока не уйдёт вся очередь со снимками).
  Future<void> uploadSummaryAudio(String filePath, int durationSeconds) async {
    final outbox = _outbox;
    if (outbox == null) {
      return _confirmSummary(
        await _repository.uploadSummaryAudio(filePath, durationSeconds),
      );
    }
    await outbox.setAudio(null, filePath, durationSeconds);
    unawaited(outbox.flush());
  }

  Future<void> deleteSummaryAudio() => _queueMedia(
    (o) => o.deleteAudio(null),
    () => _repository.deleteSummaryAudio().then((_) => _confirmSummary(null)),
  );

  void _confirmOverview(InspectionOverview overview) {
    _confirmedOverview = overview;
    _onOutboxChanged();
  }

  void _confirmSummary(SummaryAudio? audio) {
    _confirmedSummary = audio;
    _onOutboxChanged();
  }
}
