import 'dart:async';

import 'package:flutter/material.dart';

import '../models/inspection_panel.dart';
import '../models/photo_slot.dart';
import '../state/inspection_store.dart';
import '../theme/app_colors.dart';
import '../widgets/app_ui.dart';
import '../widgets/inspection_photo_capture.dart';
import '../widgets/inspection_sync.dart';
import '../widgets/pending_photo_tile.dart';
import '../widgets/photo_source_badge.dart';
import '../widgets/photo_viewer.dart';
import 'plate_mask_screen.dart';

/// Общий вид машины: четыре ракурса (спереди — обложка отчёта) и
/// дополнительные фото. По желанию — отчёт отправляется и без них. Снимок
/// ракурса заменяет прежний; спереди и сзади сначала «Номер на фото» (на
/// остальных — если найден номер).
class OverviewPhotosScreen extends StatefulWidget {
  const OverviewPhotosScreen({super.key, required this.store});

  final InspectionStore store;

  @override
  State<OverviewPhotosScreen> createState() => _OverviewPhotosScreenState();
}

class _OverviewPhotosScreenState extends State<OverviewPhotosScreen> {
  StreamSubscription<String>? _rejections;

  InspectionStore get _store => widget.store;

  @override
  void initState() {
    super.initState();
    _rejections = listenRejections(this, _store);
  }

  @override
  void dispose() {
    _rejections?.cancel();
    super.dispose();
  }

  String _title(PhotoSlot? slot) =>
      slot == null ? 'Общий вид' : 'Общий вид · ${slot.label.toLowerCase()}';

  Future<void> _shoot(PhotoSlot? slot) =>
      captureInspectionPhoto(context, _store, slot: slot, title: _title(slot));

  void _open(PanelPhoto photo) {
    final clientId = photo.clientId;
    if (photo.awaitsPlateCheck && clientId != null && !_store.readOnly) {
      unawaited(
        openPlateCheck(context, _store, clientId, title: _title(photo.slot)),
      );
      return;
    }
    final photos = _store.overview.photos;
    openPhotoGallery(
      context,
      [for (final p in photos) p.url],
      thumbUrls: [for (final p in photos) p.thumbUrl],
      captions: [
        for (final p in photos)
          [
            p.slot?.label ?? 'Дополнительно',
            ?photoSourceCaption(p),
          ].join(' · '),
      ],
      initialIndex: photos.indexOf(photo),
      onDelete: _store.readOnly
          ? null
          : (i) => _store.deleteOverviewPhoto(photos[i]),
      onMaskPlate: _store.readOnly ? null : (i) => _maskPlate(photos[i]),
    );
  }

  void _maskPlate(PanelPhoto photo) {
    final clientId = photo.clientId;
    unawaited(
      photo.awaitsPlateCheck && clientId != null
          ? openPlateCheck(context, _store, clientId, title: _title(photo.slot))
          : openPlateMask(
              context,
              _store,
              panelId: null,
              photo: photo,
              title: _title(photo.slot),
            ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _store,
      builder: (context, _) {
        final overview = _store.overview;
        final extras = overview.extras;
        final readOnly = _store.readOnly;
        return Scaffold(
          body: SafeArea(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                DetailHead(
                  eyebrow: 'Осмотр',
                  title: 'Общий вид',
                  onBack: () => Navigator.of(context).maybePop(),
                ),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(22, 0, 22, 22),
                    children: [
                      if (!readOnly)
                        Text(
                          'Машина целиком — по желанию. Спереди — обложка '
                          'отчёта. На снимках спереди и сзади номер '
                          'закрашивается перед отправкой.',
                          style: TextStyle(
                            fontSize: 12.5,
                            color: context.colors.text2,
                            height: 1.4,
                          ),
                        ),
                      const SizedBox(height: 16),
                      GridView.count(
                        crossAxisCount: 2,
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        mainAxisSpacing: 10,
                        crossAxisSpacing: 10,
                        childAspectRatio: 4 / 3,
                        children: [
                          for (final slot in PhotoSlot.values)
                            _SlotTile(
                              key: ValueKey('overview-slot-${slot.apiValue}'),
                              slot: slot,
                              photo: overview.photoFor(slot),
                              onOpen: _open,
                              onShoot: readOnly ? null : () => _shoot(slot),
                            ),
                        ],
                      ),
                      const SizedBox(height: 22),
                      SectionHead(
                        'Дополнительно',
                        extra: '${extras.length}/${overview.extraLimit}',
                      ),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final photo in extras)
                            _Thumb(photo: photo, onTap: () => _open(photo)),
                          if (!readOnly && overview.canAddExtra)
                            InkWell(
                              key: const ValueKey('overview-extra-add'),
                              onTap: () => _shoot(null),
                              borderRadius: BorderRadius.circular(12),
                              child: Container(
                                width: 72,
                                height: 72,
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(
                                    color: context.colors.line,
                                    width: 1.5,
                                  ),
                                ),
                                child: Icon(
                                  Icons.add,
                                  color: context.colors.text3,
                                ),
                              ),
                            ),
                          if (extras.isEmpty && readOnly)
                            Text(
                              'Нет',
                              style: TextStyle(color: context.colors.text3),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
                if (!readOnly) InspectionSyncBanner(store: _store),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Слот ракурса: подпись, снимок или приглашение снять. У снятого — кнопка
/// «Переснять» в углу (новый снимок заменит прежний).
class _SlotTile extends StatelessWidget {
  const _SlotTile({
    super.key,
    required this.slot,
    required this.photo,
    required this.onOpen,
    required this.onShoot,
  });

  final PhotoSlot slot;
  final PanelPhoto? photo;
  final ValueChanged<PanelPhoto> onOpen;
  final VoidCallback? onShoot;

  @override
  Widget build(BuildContext context) {
    final photo = this.photo;
    final radius = BorderRadius.circular(14);
    return InkWell(
      onTap: photo != null ? () => onOpen(photo) : onShoot,
      borderRadius: radius,
      child: Container(
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: context.colors.bg1,
          borderRadius: radius,
          border: photo == null
              ? Border.all(color: context.colors.line, width: 1.5)
              : null,
        ),
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (photo == null)
              Icon(
                Icons.photo_camera_outlined,
                size: 26,
                color: context.colors.text3,
              )
            else if (photo.isPending)
              PendingPhotoTile(
                path: photo.localPath!,
                draft: photo.awaitsPlateCheck,
                size: 160,
              )
            else
              Image.network(
                photo.thumbUrl,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => Icon(
                  Icons.broken_image_outlined,
                  color: context.colors.text3,
                ),
              ),
            Positioned(
              left: 8,
              top: 8,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                decoration: BoxDecoration(
                  color: context.colors.bg0.withValues(alpha: 0.85),
                  borderRadius: BorderRadius.circular(7),
                ),
                child: Text(
                  slot.label,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: context.colors.text1,
                  ),
                ),
              ),
            ),
            if (photo != null && onShoot != null)
              Positioned(
                right: 6,
                top: 6,
                child: IconButton(
                  tooltip: 'Переснять',
                  onPressed: onShoot,
                  icon: const Icon(Icons.photo_camera_outlined, size: 16),
                  style: IconButton.styleFrom(
                    backgroundColor: context.colors.bg0.withValues(alpha: 0.85),
                    foregroundColor: context.colors.text1,
                    minimumSize: const Size(32, 32),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _Thumb extends StatelessWidget {
  const _Thumb({required this.photo, required this.onTap});

  final PanelPhoto photo;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        width: 72,
        height: 72,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: context.colors.bg1,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Stack(
          fit: StackFit.expand,
          children: [
            photo.isPending
                ? PendingPhotoTile(
                    path: photo.localPath!,
                    draft: photo.awaitsPlateCheck,
                  )
                : Image.network(
                    photo.thumbUrl,
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) => Icon(
                      Icons.broken_image_outlined,
                      size: 20,
                      color: context.colors.text3,
                    ),
                  ),
            PhotoSourceBadge(photo: photo),
          ],
        ),
      ),
    );
  }
}
