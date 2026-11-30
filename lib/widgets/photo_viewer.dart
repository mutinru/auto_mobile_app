import 'dart:io';

import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import '../theme/app_theme.dart';
import 'api_error.dart';
import 'confirm_sheet.dart';
import 'ui/buttons.dart';

/// Одно фото на весь экран: табличка VIN, одометр. [thumbUrl] — превью,
/// которое видно, пока грузится полный кадр.
void openPhotoViewer(BuildContext context, String url, {String? thumbUrl}) =>
    openPhotoGallery(
      context,
      [url],
      thumbUrls: thumbUrl == null ? null : [thumbUrl],
    );

/// Фото на весь экран с листанием, начиная с [initialIndex]. С [onDelete]
/// — кнопка «Удалить» (исполнитель на идущем осмотре): после удаления
/// просмотр закрывается, деталь уже подменена ответом сервера.
/// [thumbUrls] — превью тех же фото по порядку (подложка до полного кадра).
void openPhotoGallery(
  BuildContext context,
  List<String> urls, {
  List<String>? thumbUrls,
  List<String?>? captions,
  int initialIndex = 0,
  Future<void> Function(int index)? onDelete,
  void Function(int index)? onMaskPlate,
}) {
  Navigator.of(context).push(
    MaterialPageRoute(
      builder: (_) => PhotoViewer(
        urls: urls,
        thumbUrls: thumbUrls,
        captions: captions,
        initialIndex: initialIndex,
        onDelete: onDelete,
        onMaskPlate: onMaskPlate,
      ),
    ),
  );
}

/// Фото на весь экран, с масштабированием и листанием: деталь в отчёте и
/// на осмотре, табличка VIN. Ссылки подписанные, Bearer не нужен.
class PhotoViewer extends StatefulWidget {
  const PhotoViewer({
    super.key,
    required this.urls,
    this.thumbUrls,
    this.captions,
    this.initialIndex = 0,
    this.onDelete,
    this.onMaskPlate,
  }) : assert(thumbUrls == null || thumbUrls.length == urls.length);

  final List<String> urls;

  /// Превью тех же фото: из плиток они уже в кеше, поэтому снимок виден
  /// сразу, а резкость догружается.
  final List<String>? thumbUrls;

  /// Подписи под кадром по порядку (снимок из галереи, ревью №33); null —
  /// без подписи.
  final List<String?>? captions;
  final int initialIndex;
  final Future<void> Function(int index)? onDelete;

  /// «Скрыть номер» (исполнитель на идущем осмотре): просмотр закрывается,
  /// открывается экран закрашивания для этого снимка.
  final void Function(int index)? onMaskPlate;

  @override
  State<PhotoViewer> createState() => _PhotoViewerState();
}

class _PhotoViewerState extends State<PhotoViewer> {
  late final PageController _pages = PageController(
    initialPage: widget.initialIndex,
  );
  late int _index = widget.initialIndex;
  bool _deleting = false;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  Future<void> _delete() async {
    final onDelete = widget.onDelete!;
    final confirmed = await showConfirmSheet(
      context,
      title: 'Удалить фото?',
      text: 'Снимок пропадёт из отчёта по этой детали.',
      confirmLabel: 'Удалить',
    );
    if (!confirmed || !mounted) return;

    setState(() => _deleting = true);
    try {
      await onDelete(_index);
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      if (mounted) showApiError(context, e);
    } finally {
      if (mounted) setState(() => _deleting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final buttonStyle = IconButton.styleFrom(
      backgroundColor: context.colors.bg1,
      foregroundColor: context.colors.text1,
    );
    return Scaffold(
      backgroundColor: context.colors.bg0,
      body: SafeArea(
        child: Stack(
          children: [
            Positioned.fill(
              child: PageView.builder(
                controller: _pages,
                itemCount: widget.urls.length,
                onPageChanged: (i) => setState(() => _index = i),
                itemBuilder: (context, i) => InteractiveViewer(
                  maxScale: 5,
                  child: Center(
                    child: widget.urls[i].startsWith('/')
                        // снимок из очереди осмотра — ещё файл на телефоне
                        ? Image.file(File(widget.urls[i]), fit: BoxFit.contain)
                        : Image.network(
                            widget.urls[i],
                            fit: BoxFit.contain,
                            frameBuilder: (context, child, frame, _) {
                              final thumb = widget.thumbUrls?[i];
                              if (frame != null || thumb == null) return child;
                              return SizedBox.expand(
                                child: Image.network(
                                  thumb,
                                  fit: BoxFit.contain,
                                  // нет превью — ждём полный кадр, как раньше
                                  errorBuilder: (_, _, _) =>
                                      const SizedBox.shrink(),
                                ),
                              );
                            },
                            errorBuilder: (_, _, _) => Icon(
                              Icons.broken_image_outlined,
                              size: 32,
                              color: context.colors.text3,
                            ),
                          ),
                  ),
                ),
              ),
            ),
            Positioned(
              top: 12,
              left: 14,
              child: IconButton(
                tooltip: 'Закрыть',
                onPressed: () => Navigator.of(context).pop(),
                icon: const Icon(Icons.close, size: 18),
                style: buttonStyle,
              ),
            ),
            if (widget.urls.length > 1)
              Positioned(
                top: 22,
                left: 0,
                right: 0,
                child: IgnorePointer(
                  child: Text(
                    '${_index + 1} / ${widget.urls.length}',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontFamily: AppTheme.monoFamily,
                      fontSize: 12.5,
                      color: context.colors.text2,
                    ),
                  ),
                ),
              ),
            // подпись снимка и «Скрыть номер» — внизу, под пальцем: иконка
            // без подписи у корзины не читалась как действие
            if (widget.captions?.elementAtOrNull(_index) != null ||
                widget.onMaskPlate != null)
              Positioned(
                left: 16,
                right: 16,
                bottom: 20,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (widget.captions?.elementAtOrNull(_index)
                        case final caption?)
                      IgnorePointer(
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.6),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            caption,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontSize: 13,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ),
                    if (widget.onMaskPlate case final onMaskPlate?) ...[
                      const SizedBox(height: 12),
                      CtaFlat(
                        key: const ValueKey('viewer-mask-plate'),
                        label: 'Скрыть номер',
                        icon: Icons.blur_on_outlined,
                        onPressed: _deleting
                            ? null
                            : () {
                                Navigator.of(context).pop();
                                onMaskPlate(_index);
                              },
                      ),
                    ],
                  ],
                ),
              ),
            if (widget.onDelete != null)
              Positioned(
                top: 12,
                right: 14,
                child: IconButton(
                  tooltip: 'Удалить фото',
                  onPressed: _deleting ? null : _delete,
                  icon: _deleting
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.delete_outline, size: 18),
                  style: buttonStyle,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// «VIN ··· 100111 · фото таблички» — по тапу снимок на весь экран.
class VinPlateRow extends StatelessWidget {
  const VinPlateRow({
    super.key,
    required this.vinMasked,
    required this.photoUrl,
    this.thumbUrl,
  });

  final String vinMasked;
  final String photoUrl;
  final String? thumbUrl;

  @override
  Widget build(BuildContext context) => PhotoFactRow(
    value: 'VIN $vinMasked',
    caption: 'фото таблички',
    photoUrl: photoUrl,
    thumbUrl: thumbUrl,
  );
}

/// Факт, снятый на осмотре, и его фото: «148 000 км · фото одометра».
/// По тапу снимок на весь экран; без фото (старые осмотры) — просто факт.
class PhotoFactRow extends StatelessWidget {
  const PhotoFactRow({
    super.key,
    required this.value,
    required this.caption,
    required this.photoUrl,
    this.thumbUrl,
  });

  final String value;
  final String caption;
  final String? photoUrl;

  /// Превью фото — подложка просмотра, пока грузится полный кадр.
  final String? thumbUrl;

  @override
  Widget build(BuildContext context) {
    final url = photoUrl;
    return InkWell(
      onTap: url == null
          ? null
          : () => openPhotoViewer(context, url, thumbUrl: thumbUrl),
      borderRadius: BorderRadius.circular(13),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
        decoration: BoxDecoration(
          color: context.colors.bg1,
          border: Border.all(color: context.colors.line),
          borderRadius: BorderRadius.circular(13),
        ),
        child: Row(
          children: [
            Icon(
              url == null ? Icons.speed_outlined : Icons.photo_camera_outlined,
              size: 17,
              color: context.colors.text2,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                value,
                style: TextStyle(
                  fontFamily: AppTheme.monoFamily,
                  fontSize: 12.5,
                  color: context.colors.text1,
                ),
              ),
            ),
            if (url != null) ...[
              Text(
                caption,
                style: TextStyle(fontSize: 12, color: context.colors.text3),
              ),
              Icon(Icons.chevron_right, size: 16, color: context.colors.text3),
            ],
          ],
        ),
      ),
    );
  }
}
