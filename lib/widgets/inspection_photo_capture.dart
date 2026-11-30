import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../data/photo_exif.dart';
import '../data/plate_tools.dart';
import '../models/inspection_panel.dart';
import '../models/photo_slot.dart';
import '../screens/plate_mask_screen.dart';
import '../state/inspection_store.dart';
import '../theme/app_colors.dart';

/// Снять снимок осмотра — пункта ([panelId]) или общего вида (без пункта,
/// [slot] — ракурс), дальше — [addInspectionPhoto].
Future<void> captureInspectionPhoto(
  BuildContext context,
  InspectionStore store, {
  String? panelId,
  PhotoSlot? slot,
  required String title,
}) async {
  final picked = await pickInspectionPhoto(context);
  if (picked == null || !context.mounted) return;
  await addInspectionPhoto(
    context,
    store,
    picked,
    panelId: panelId,
    slot: slot,
    title: title,
  );
}

/// Снимок ложится черновиком: номер не проверен, на сервер он не уйдёт.
/// Кадр, где номер обычно виден ([expectsPlate]), сразу открывает «Номер на
/// фото». На остальных номер ищет ML Kit: нашёл — тот же экран, нет —
/// снимок уходит в очередь (ревью №12: виден сразу, отказ — снекбаром,
/// [listenRejections]). Пока идёт поиск, плитка снимка — «номер?»; ушёл
/// исполнитель с экрана — черновик ждёт в «Осталось исправить» и сводке,
/// а не уходит с номером.
Future<void> addInspectionPhoto(
  BuildContext context,
  InspectionStore store,
  ({String path, PhotoSource source, String? takenAt}) picked, {
  String? panelId,
  PhotoSlot? slot,
  required String title,
}) async {
  final clientId = await store.addPhotoDraft(
    panelId,
    picked.path,
    slot: slot,
    source: picked.source,
    takenAt: picked.takenAt,
  );
  if (clientId == null) {
    // без очереди черновиков нет — снимок уходит напрямую
    return panelId != null
        ? store.uploadPhoto(
            panelId,
            picked.path,
            source: picked.source,
            takenAt: picked.takenAt,
          )
        : store.uploadOverviewPhoto(
            slot,
            picked.path,
            source: picked.source,
            takenAt: picked.takenAt,
          );
  }
  if (!expectsPlate(panelId: panelId, slot: slot) &&
      !await _plateFound(store, clientId)) {
    return;
  }
  if (!context.mounted) return;
  await openPlateCheck(context, store, clientId, title: title);
}

/// Номер на черновике [clientId]: сжатая копия (её же потом разметят и
/// отправят) и ML Kit. Не найден — черновик уходит в отправку.
Future<bool> _plateFound(InspectionStore store, String clientId) async {
  final op = store.queuedPhoto(clientId);
  if (op == null) return false;
  String copy;
  List<Rect> boxes;
  try {
    copy = await PlateTools.prepare(op.path);
    boxes = await PlateTools.detect(copy);
  } catch (_) {
    // распознавание не сработало — снимок уходит, как раньше; номер можно
    // скрыть из просмотра
    await store.finishPlateCheck(clientId);
    return false;
  }
  if (boxes.isEmpty) {
    await store.finishPlateCheck(clientId, maskedPath: copy);
  } else {
    // рамки найдёт экран заново: так он скажет «Номер найден»
    await store.setDraftCopy(clientId, copy);
  }
  // очередь держит свою копию файла
  if (copy != op.path) await _deleteQuietly(copy);
  return boxes.isNotEmpty;
}

Future<void> _deleteQuietly(String path) async {
  try {
    await File(path).delete();
  } on FileSystemException {
    // временный файл — не страшно
  }
}

/// Снимок с камеры или из галереи. Из галереи — с датой съёмки из EXIF:
/// сжатая копия уйдёт без EXIF, а отчёт помечает такие снимки (ревью №33).
/// Без пересжатия: снимок сожмёт отправка (photo_upload.dart).
Future<({String path, PhotoSource source, String? takenAt})?>
pickInspectionPhoto(BuildContext context) async {
  final source = await showModalBottomSheet<ImageSource>(
    context: context,
    backgroundColor: context.colors.bg0,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
    ),
    builder: (context) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            leading: Icon(
              Icons.photo_camera_outlined,
              color: context.colors.text2,
            ),
            title: Text(
              'Снять камерой',
              style: TextStyle(color: context.colors.text1),
            ),
            onTap: () => Navigator.of(context).pop(ImageSource.camera),
          ),
          ListTile(
            leading: Icon(
              Icons.photo_library_outlined,
              color: context.colors.text2,
            ),
            title: Text(
              'Выбрать из галереи',
              style: TextStyle(color: context.colors.text1),
            ),
            onTap: () => Navigator.of(context).pop(ImageSource.gallery),
          ),
          const SizedBox(height: 8),
        ],
      ),
    ),
  );
  if (source == null) return null;
  final picked = await ImagePicker().pickImage(source: source);
  if (picked == null) return null;
  final gallery = source == ImageSource.gallery;
  return (
    path: picked.path,
    source: gallery ? PhotoSource.gallery : PhotoSource.camera,
    takenAt: gallery ? await photoTakenAt(picked.path) : null,
  );
}
