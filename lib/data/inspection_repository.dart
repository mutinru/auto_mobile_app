import '../models/car.dart';
import '../models/defect_def.dart';
import '../models/inspection_overview.dart';
import '../models/inspection_panel.dart';
import '../models/not_checked_reason.dart';
import '../models/panel_condition.dart';
import '../models/photo_slot.dart';

/// [offline] — сети нет, осмотр взят из копии на телефоне
/// (`InspectionCache`): фото с сервера в ней не откроются. [overview] и
/// [summaryAudio] — медиа уровня осмотра (общий вид машины и голосовой
/// итог), не пункты.
typedef InspectionSnapshot = ({
  Car car,
  List<InspectionPanel> panels,
  InspectionOverview overview,
  SummaryAudio? summaryAudio,
  bool offline,
});

/// Источник данных осмотра. Две реализации:
/// [MockInspectionRepository] — для UI-разработки без бекенда,
/// [ApiInspectionRepository] — Laravel API поверх http.
///
/// Мутации (updateCondition/setDefect) возвращают обновлённую
/// [InspectionPanel] целиком — InspectionStore просто подменяет её в
/// списке, не дублируя на клиенте логику вычисления статуса.
abstract class InspectionRepository {
  Future<InspectionSnapshot> fetchInspection();
  Future<List<DefectDef>> fetchDefectCatalog();
  Future<InspectionPanel> updateCondition(
    String panelId,
    PanelCondition condition,
  );

  /// «Не проверено» вместо оценки — только пункт со `skippable`
  /// (тест-драйв). Снимает оценку и дефекты; оценка снимает отметку.
  /// [comment] обязателен при [NotCheckedReason.other] (иначе 422).
  Future<InspectionPanel> markNotChecked(
    String panelId,
    NotCheckedReason reason,
    String? comment,
  );

  /// Поставить ([on]) или снять дефект — явным состоянием, а не
  /// переключателем: повтор после обрыва связи не снимет только что
  /// поставленный дефект.
  Future<InspectionPanel> setDefect(
    String panelId,
    int defectId, {
    required bool on,
  });

  /// Загрузить снимок детали (multipart). Возвращает обновлённую деталь.
  /// [clientId] — ключ повтора: сервер не создаст второе фото с тем же.
  /// [prepared] — файл уже сжат (и номер на нём закрашен): второй раз не
  /// пережимать. [replaces] — id снимка, который этот заменяет (закрашенный
  /// номер): сервер ставит его на место прежнего, без проверки лимита.
  Future<InspectionPanel> uploadPhoto(
    String panelId,
    String filePath, {
    String? clientId,
    PhotoSource source = PhotoSource.camera,
    String? takenAt,
    bool prepared = false,
    int? replaces,
  });

  /// Снимок общего вида машины: с [slot] — ракурс (заменяет прежний), без —
  /// дополнительное фото. Возвращает общий вид целиком. [replaces] — как у
  /// [uploadPhoto].
  Future<InspectionOverview> uploadOverviewPhoto(
    String filePath, {
    PhotoSlot? slot,
    String? clientId,
    PhotoSource source = PhotoSource.camera,
    String? takenAt,
    bool prepared = false,
    int? replaces,
  });

  Future<InspectionOverview> deleteOverviewPhoto(int photoId);

  /// Голосовой итог исполнителя — один на осмотр, новый заменяет прежний.
  Future<SummaryAudio> uploadSummaryAudio(String filePath, int durationSeconds);

  Future<void> deleteSummaryAudio();

  /// Загрузить или заменить голосовую заметку детали (одна на деталь).
  /// Длительность считает клиент — сервер аудио не разбирает.
  Future<InspectionPanel> uploadAudioNote(
    String panelId,
    String filePath,
    int durationSeconds,
  );

  Future<InspectionPanel> deleteAudioNote(String panelId);

  /// Удалить снимок детали. Возвращает обновлённую деталь (с пересчитанным
  /// missing). Сервер пускает только исполнителя идущего осмотра.
  Future<InspectionPanel> deletePhoto(int photoId);
}
