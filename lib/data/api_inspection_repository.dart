import '../models/car.dart';
import '../widgets/api_error.dart';
import '../models/defect_def.dart';
import '../models/inspection_overview.dart';
import '../models/inspection_panel.dart';
import '../models/not_checked_reason.dart';
import '../models/panel_condition.dart';
import '../models/photo_slot.dart';
import 'package:http/http.dart' as http;

import 'api_client.dart';
import 'inspection_cache.dart';
import 'inspection_repository.dart';
import 'photo_upload.dart';

/// Реализация поверх Laravel API (routes/api.php).
///
/// id осмотра всегда приходит от экрана (кандидат заказа). Значения по
/// умолчанию нет намеренно: забытый id молча открыл бы чужой осмотр.
class ApiInspectionRepository implements InspectionRepository {
  ApiInspectionRepository(this._client, {required this.inspectionId});

  final ApiClient _client;
  final int inspectionId;

  /// Каталог дефектов общий для всех осмотров и меняется только сидером на
  /// бекенде — держим одну копию на процесс и переспрашиваем по ETag (304).
  static List<DefectDef>? _catalog;
  static String? _catalogEtag;

  /// Без сети — копия с телефона ([InspectionCache]), если есть: осмотр
  /// в паркинге не встаёт, а действия уйдут очередью.
  @override
  Future<InspectionSnapshot> fetchInspection() async {
    Map<String, dynamic> data;
    var offline = false;
    try {
      final json = await _client.get('/inspections/$inspectionId');
      data = json['data'] as Map<String, dynamic>;
      await InspectionCache.saveInspection(inspectionId, data);
    } catch (e) {
      final cached = isNetworkError(e)
          ? await InspectionCache.loadInspection(inspectionId)
          : null;
      if (cached == null) rethrow;
      data = cached;
      offline = true;
    }
    final car = Car.fromJson(data['car'] as Map<String, dynamic>);
    final panels = (data['panels'] as List)
        .map((p) => InspectionPanel.fromJson(p as Map<String, dynamic>))
        .toList();
    return (
      car: car,
      panels: panels,
      overview: InspectionOverview.fromJson(
        data['overview'] as Map<String, dynamic>?,
      ),
      summaryAudio: SummaryAudio.maybe(data['summary_audio']),
      offline: offline,
    );
  }

  @override
  Future<List<DefectDef>> fetchDefectCatalog() async {
    if (_catalog == null) {
      // копия с диска — и без сети, и как основа для 304
      final saved = await InspectionCache.loadDefects();
      if (saved != null) {
        _catalog = _parseDefects(saved.data);
        _catalogEtag = saved.etag;
      }
    }
    try {
      final fresh = await _client.getIfChanged('/defects', etag: _catalogEtag);
      if (fresh != null) {
        final data = fresh.json['data'] as List;
        _catalog = _parseDefects(data);
        _catalogEtag = fresh.etag;
        await InspectionCache.saveDefects(data, fresh.etag);
      }
    } catch (e) {
      if (_catalog == null || !isNetworkError(e)) rethrow;
    }
    return _catalog!;
  }

  static List<DefectDef> _parseDefects(List<dynamic> data) => [
    for (final d in data) DefectDef.fromJson(d as Map<String, dynamic>),
  ];

  /// Деталь из ответа мутации — в копию осмотра, чтобы та не отставала.
  Future<InspectionPanel> _panel(Map<String, dynamic> json) async {
    final data = json['data'] as Map<String, dynamic>;
    await InspectionCache.savePanel(inspectionId, data);
    return InspectionPanel.fromJson(data);
  }

  @override
  Future<InspectionPanel> updateCondition(
    String panelId,
    PanelCondition condition,
  ) async {
    final json = await _client.patch(
      '/inspections/$inspectionId/panels/$panelId',
      {'condition': condition.apiValue},
    );
    return _panel(json);
  }

  @override
  Future<InspectionPanel> markNotChecked(
    String panelId,
    NotCheckedReason reason,
    String? comment,
  ) async {
    final json = await _client.patch(
      '/inspections/$inspectionId/panels/$panelId',
      {'not_checked_reason': reason.apiValue, 'not_checked_comment': ?comment},
    );
    return _panel(json);
  }

  @override
  Future<InspectionPanel> setDefect(
    String panelId,
    int defectId, {
    required bool on,
  }) async {
    // PUT ставит, DELETE снимает — повтор того же запроса ничего не меняет
    final path = '/inspections/$inspectionId/panels/$panelId/defects/$defectId';
    final json = on ? await _client.put(path) : await _client.delete(path);
    return _panel(json);
  }

  @override
  Future<InspectionPanel> uploadPhoto(
    String panelId,
    String filePath, {
    String? clientId,
    PhotoSource source = PhotoSource.camera,
    String? takenAt,
    bool prepared = false,
    int? replaces,
  }) async => _panel(
    await _sendPhoto(
      '/inspections/$inspectionId/panels/$panelId/photos',
      filePath,
      prepared: prepared,
      fields: {
        'client_id': ?clientId,
        'source': source.apiValue,
        'taken_at': ?takenAt,
        'replaces': ?replaces?.toString(),
      },
    ),
  );

  @override
  Future<InspectionOverview> uploadOverviewPhoto(
    String filePath, {
    PhotoSlot? slot,
    String? clientId,
    PhotoSource source = PhotoSource.camera,
    String? takenAt,
    bool prepared = false,
    int? replaces,
  }) async => _overview(
    await _sendPhoto(
      '/inspections/$inspectionId/overview/photos',
      filePath,
      prepared: prepared,
      fields: {
        'slot': ?slot?.apiValue,
        'client_id': ?clientId,
        'source': source.apiValue,
        'taken_at': ?takenAt,
        'replaces': ?replaces?.toString(),
      },
    ),
  );

  @override
  Future<InspectionOverview> deleteOverviewPhoto(int photoId) async =>
      _overview(
        await _client.delete(
          '/inspections/$inspectionId/overview/photos/$photoId',
        ),
      );

  @override
  Future<SummaryAudio> uploadSummaryAudio(
    String filePath,
    int durationSeconds,
  ) async {
    final json = await _client.multipart(
      '/inspections/$inspectionId/summary-audio',
      fields: {'duration_seconds': '$durationSeconds'},
      files: [await http.MultipartFile.fromPath('audio', filePath)],
    );
    final data = json['data'] as Map<String, dynamic>;
    await InspectionCache.saveSummaryAudio(inspectionId, data);
    return SummaryAudio.fromJson(data);
  }

  @override
  Future<void> deleteSummaryAudio() async {
    await _client.delete('/inspections/$inspectionId/summary-audio');
    await InspectionCache.saveSummaryAudio(inspectionId, null);
  }

  /// Снимок — сжатой копией ([withUploadCopy]); подготовленный (уже сжат,
  /// номер закрашен) — как есть: JPEG не пережимается дважды.
  Future<Map<String, dynamic>> _sendPhoto(
    String path,
    String filePath, {
    required bool prepared,
    required Map<String, String> fields,
  }) async {
    Future<Map<String, dynamic>> send(String upload) async => _client.multipart(
      path,
      fields: fields,
      files: [await http.MultipartFile.fromPath('photo', upload)],
    );
    return prepared ? send(filePath) : withUploadCopy(filePath, send);
  }

  /// Общий вид из ответа — в копию осмотра, чтобы та не отставала.
  Future<InspectionOverview> _overview(Map<String, dynamic> json) async {
    final data = json['data'] as Map<String, dynamic>;
    await InspectionCache.saveOverview(inspectionId, data);
    return InspectionOverview.fromJson(data);
  }

  @override
  Future<InspectionPanel> uploadAudioNote(
    String panelId,
    String filePath,
    int durationSeconds,
  ) async {
    return _multipart(
      '/inspections/$inspectionId/panels/$panelId/audio-note',
      await http.MultipartFile.fromPath('audio', filePath),
      fields: {'duration_seconds': '$durationSeconds'},
    );
  }

  @override
  Future<InspectionPanel> deleteAudioNote(String panelId) async {
    final json = await _client.delete(
      '/inspections/$inspectionId/panels/$panelId/audio-note',
    );
    return _panel(json);
  }

  @override
  Future<InspectionPanel> deletePhoto(int photoId) async {
    final json = await _client.delete('/photos/$photoId');
    return _panel(json);
  }

  Future<InspectionPanel> _multipart(
    String path,
    http.MultipartFile file, {
    Map<String, String> fields = const {},
  }) async {
    final json = await _client.multipart(path, fields: fields, files: [file]);
    return _panel(json);
  }
}
