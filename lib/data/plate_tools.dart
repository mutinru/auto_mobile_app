import 'dart:io';
import 'dart:ui' as ui;

import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../util/plate_boxes.dart';
import '../util/plate_mask.dart';
import '../widgets/vin_capture.dart' show recognizeLines;
import 'http_transport.dart';
import 'photo_upload.dart';

/// Инструменты экрана «Номер на фото». Поля — функции, чтобы виджет-тесты
/// подменяли плагины (сжатие, ML Kit), которых в тестах нет.
abstract final class PlateTools {
  /// Сжатая копия снимка с вшитым поворотом — её размечают и закрашивают,
  /// она же уходит на сервер (второй раз не пережимается).
  static Future<String> Function(String path) prepare = compressForUpload;

  /// Рамки номеров на снимке, в долях кадра; не нашлось — пусто.
  static Future<List<ui.Rect>> Function(String path) detect = _detect;

  /// Закрасить рамки — путь к новому файлу.
  static Future<String> Function(String path, List<ui.Rect> boxes) mask =
      maskPlates;

  /// Снимок с сервера — во временный файл: закрашенная копия заменит его.
  static Future<String> Function(String url) download = _download;

  /// Размер снимка в пикселях — рамки хранятся в долях кадра.
  static Future<ui.Size> Function(String path) size = imageSize;

  static Future<List<ui.Rect>> _detect(String path) async {
    final lines = await recognizeLines(path);
    if (lines == null || lines.isEmpty) return const [];
    return findPlateBoxes(lines, await imageSize(path));
  }

  /// Размер снимка без полного декодирования.
  static Future<ui.Size> imageSize(String path) async {
    final buffer = await ui.ImmutableBuffer.fromFilePath(path);
    final descriptor = await ui.ImageDescriptor.encoded(buffer);
    final size = ui.Size(
      descriptor.width.toDouble(),
      descriptor.height.toDouble(),
    );
    descriptor.dispose();
    buffer.dispose();
    return size;
  }

  /// Подписанная ссылка — без токена; сеть — только через [HttpTransport].
  static Future<String> _download(String url) async {
    final response = await HttpTransport.send(
      http.Request('GET', Uri.parse(url)),
      timeout: HttpTransport.uploadTimeout,
    );
    if (response.statusCode != 200) {
      throw HttpException('снимок не скачался (${response.statusCode})');
    }
    final dir = await getTemporaryDirectory();
    final file = File(
      '${dir.path}/plate_${DateTime.now().microsecondsSinceEpoch}.jpg',
    );
    await file.writeAsBytes(response.bodyBytes, flush: true);
    return file.path;
  }
}
