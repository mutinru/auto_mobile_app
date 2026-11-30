import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:ui' show Rect;

import 'package:image/image.dart' as img;

/// Закрасить номер на снимке: области [boxes] (доли кадра, 0…1) — крупной
/// пикселизацией, по 2 блока на высоту рамки: при более мелких по блокам
/// угадываются число и места знаков. Мягкое размытие иногда восстанавливают,
/// крупные блоки — нет. Результат — новый JPEG рядом
/// (`<path>.masked.jpg`); исходник не трогаем. Работа — в отдельном
/// изоляте: кадр 1920×1440 не должен подвешивать экран.
Future<String> maskPlates(String path, List<Rect> boxes) async {
  final out = '$path.masked.jpg';
  final regions = [
    for (final b in boxes) [b.left, b.top, b.right, b.bottom],
  ];
  await Isolate.run(() {
    final source = img.decodeImage(File(path).readAsBytesSync());
    if (source == null) throw const FormatException('снимок не прочитан');
    for (final r in regions) {
      pixelate(source, Rect.fromLTRB(r[0], r[1], r[2], r[3]));
    }
    File(out).writeAsBytesSync(img.encodeJpg(source, quality: 85));
  });
  return out;
}

/// Пикселизация области [box] (доли кадра) прямо в [image]: блоки —
/// средний цвет блока.
void pixelate(img.Image image, Rect box) {
  final left = (box.left * image.width).floor().clamp(0, image.width);
  final top = (box.top * image.height).floor().clamp(0, image.height);
  final right = (box.right * image.width).ceil().clamp(0, image.width);
  final bottom = (box.bottom * image.height).ceil().clamp(0, image.height);
  if (right <= left || bottom <= top) return;
  final block = max(8, ((bottom - top) / 2).ceil());
  for (var y = top; y < bottom; y += block) {
    for (var x = left; x < right; x += block) {
      final x2 = min(x + block, right);
      final y2 = min(y + block, bottom);
      var r = 0, g = 0, b = 0, n = 0;
      for (var yy = y; yy < y2; yy++) {
        for (var xx = x; xx < x2; xx++) {
          final p = image.getPixel(xx, yy);
          r += p.r.toInt();
          g += p.g.toInt();
          b += p.b.toInt();
          n++;
        }
      }
      final color = img.ColorRgb8(r ~/ n, g ~/ n, b ~/ n);
      img.fillRect(image, x1: x, y1: y, x2: x2 - 1, y2: y2 - 1, color: color);
    }
  }
}
