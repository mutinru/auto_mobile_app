import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

import 'package:auto_podbor_mobile/models/photo_slot.dart';
import 'package:auto_podbor_mobile/util/plate_boxes.dart';
import 'package:auto_podbor_mobile/util/plate_mask.dart';

/// Поиск номера в распознанном тексте и закрашивание: без ML Kit — по
/// строкам, как их отдаёт распознавание.
void main() {
  const image = Size(1000, 800);

  test('номер одной строкой — рамка с запасом, в долях кадра', () {
    final boxes = findPlateBoxes([
      (text: 'A123BC 77', box: const Rect.fromLTWH(400, 500, 200, 40)),
      (text: 'TOYOTA', box: const Rect.fromLTWH(420, 300, 160, 30)),
    ], image);

    expect(boxes, hasLength(1));
    final b = boxes.single;
    expect(b.left, lessThan(0.4));
    expect(b.right, greaterThan(0.6));
    expect(b.top, lessThan(500 / 800));
    expect(b.bottom, greaterThan(540 / 800));
    expect(b.left, greaterThanOrEqualTo(0));
    expect(b.right, lessThanOrEqualTo(1));
  });

  test('кириллица, путаница O и 0, регион отдельной строкой', () {
    final boxes = findPlateBoxes([
      (text: 'о 1О3 мх', box: const Rect.fromLTWH(100, 100, 150, 40)),
      (text: '777 RUS', box: const Rect.fromLTWH(255, 98, 50, 40)),
      // регион далеко — не от этого номера
      (text: '99', box: const Rect.fromLTWH(900, 600, 30, 30)),
    ], image);

    expect(boxes, hasLength(1));
    // регион справа вошёл в рамку
    expect(boxes.single.right, greaterThan(305 / 1000));
    expect(boxes.single.right, lessThan(0.5));
  });

  test('нет номера — пусто', () {
    expect(
      findPlateBoxes([
        (text: 'КАМРИ 2.5', box: const Rect.fromLTWH(0, 0, 100, 20)),
        (text: '12345', box: const Rect.fromLTWH(0, 40, 100, 20)),
      ], image),
      isEmpty,
    );
    expect(findPlateBoxes(const [], image), isEmpty);
  });

  test('номер ждут бамперы и ракурсы спереди и сзади', () {
    expect(expectsPlate(panelId: 'front_bumper'), isTrue);
    expect(expectsPlate(panelId: 'rear_bumper'), isTrue);
    expect(expectsPlate(slot: PhotoSlot.front), isTrue);
    expect(expectsPlate(slot: PhotoSlot.rear), isTrue);
    expect(expectsPlate(panelId: 'hood'), isFalse);
    expect(expectsPlate(slot: PhotoSlot.left), isFalse);
    expect(expectsPlate(), isFalse);
  });

  test('пикселизация меняет только рамку, внутри — крупные блоки', () {
    final picture = img.Image(width: 100, height: 80);
    for (var y = 0; y < 80; y++) {
      for (var x = 0; x < 100; x++) {
        picture.setPixelRgb(x, y, x * 2, y * 3, (x + y) % 256);
      }
    }
    final before = picture.clone();

    pixelate(picture, const Rect.fromLTRB(0.2, 0.25, 0.6, 0.75));

    // снаружи — как было
    expect(picture.getPixel(5, 5), before.getPixel(5, 5));
    expect(picture.getPixel(90, 70), before.getPixel(90, 70));
    // внутри — блок одного цвета: соседние пиксели совпадают
    expect(picture.getPixel(21, 21), picture.getPixel(22, 22));
    expect(picture.getPixel(21, 21), isNot(before.getPixel(21, 21)));
  });
}
