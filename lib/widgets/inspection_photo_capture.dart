import 'dart:async';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../data/photo_exif.dart';
import '../models/inspection_panel.dart';
import '../models/photo_slot.dart';
import '../screens/plate_mask_screen.dart';
import '../state/inspection_store.dart';
import '../theme/app_colors.dart';

/// Снять снимок осмотра — пункта ([panelId]) или общего вида (без пункта,
/// [slot] — ракурс). Кадр, где обычно виден номер ([expectsPlate]), сначала
/// ложится черновиком и открывает «Скрыть номер»; остальные сразу уходят в
/// очередь (ревью №12): видны сразу, отказ — снекбаром ([listenRejections]).
Future<void> captureInspectionPhoto(
  BuildContext context,
  InspectionStore store, {
  String? panelId,
  PhotoSlot? slot,
  required String title,
}) async {
  final picked = await pickInspectionPhoto(context);
  if (picked == null || !context.mounted) return;

  if (expectsPlate(panelId: panelId, slot: slot)) {
    final clientId = await store.addPhotoDraft(
      panelId,
      picked.path,
      slot: slot,
      source: picked.source,
      takenAt: picked.takenAt,
    );
    if (clientId == null || !context.mounted) return;
    await openPlateCheck(context, store, clientId, title: title);
    return;
  }
  unawaited(
    panelId != null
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
          ),
  );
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
