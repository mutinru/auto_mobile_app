import 'dart:math';
import 'dart:ui';

import '../widgets/vin_frame.dart' show OcrLine;

/// Буквы российских номеров — те, что пишутся одинаково кириллицей и
/// латиницей. ML Kit (латиница) читает их латинскими.
const _cyrillicToLatin = {
  'А': 'A', 'В': 'B', 'Е': 'E', 'К': 'K', 'М': 'M', 'Н': 'H', //
  'О': 'O', 'Р': 'P', 'С': 'C', 'Т': 'T', 'У': 'Y', 'Х': 'X',
};

/// Номер: буква, три цифры, две буквы (А123ВС). Распознавание путает O и 0 —
/// они допускаются в обе стороны. Регион ищется отдельно: он часто
/// отдельной строкой.
final _plate = RegExp('[ABEKMHOPCTYX0][0-9O]{3}[ABEKMHOPCTYX0]{2}');

/// Регион (77, 177) с «RUS» или без — справа от номера.
final _region = RegExp(r'^[0-9O]{2,3}(RUS)?$');

String _normalize(String text) {
  final upper = text.toUpperCase();
  final buffer = StringBuffer();
  for (final ch in upper.split('')) {
    final latin = _cyrillicToLatin[ch] ?? ch;
    if (RegExp('[A-Z0-9]').hasMatch(latin)) buffer.write(latin);
  }
  return buffer.toString();
}

/// Рамки номеров на снимке размером [image] — по строкам распознанного
/// текста. Доли кадра (0…1), с запасом по краям: рамка закрывает номер
/// целиком, даже если распознавание обрезало край. Пусто — номер не найден
/// (его выделяют руками или отмечают «Номера в кадре нет»).
List<Rect> findPlateBoxes(List<OcrLine> lines, Size image) {
  if (image.width <= 0 || image.height <= 0) return const [];
  final boxes = <Rect>[];
  for (final line in lines) {
    if (!_plate.hasMatch(_normalize(line.text))) continue;
    var box = line.box;
    // регион справа, примерно на той же высоте
    for (final other in lines) {
      if (identical(other, line) || !_region.hasMatch(_normalize(other.text))) {
        continue;
      }
      final b = other.box;
      final sameRow =
          b.center.dy > box.top - box.height * 0.5 &&
          b.center.dy < box.bottom + box.height * 0.5;
      final nextTo =
          b.left > box.right - box.height &&
          b.left < box.right + box.height * 2;
      if (sameRow && nextTo) box = box.expandToInclude(b);
    }
    final padded = Rect.fromLTRB(
      box.left - box.width * 0.15,
      box.top - box.height * 0.35,
      box.right + box.width * 0.15,
      box.bottom + box.height * 0.35,
    );
    boxes.add(_normalized(padded, image));
  }
  return boxes;
}

Rect _normalized(Rect r, Size image) => Rect.fromLTRB(
  max(0, r.left / image.width),
  max(0, r.top / image.height),
  min(1, r.right / image.width),
  min(1, r.bottom / image.height),
);
