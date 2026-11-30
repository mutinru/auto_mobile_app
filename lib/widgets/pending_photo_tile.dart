import 'dart:io';

import 'package:flutter/material.dart';

import '../theme/app_colors.dart';

/// Снимок из очереди осмотра: ещё не на сервере — значок облака в углу.
/// Черновик ([draft]) — номер не проверен, снимок ждёт «Закрасить и загрузить»:
/// пометка «номер?» вместо облака.
class PendingPhotoTile extends StatelessWidget {
  const PendingPhotoTile({
    super.key,
    required this.path,
    this.draft = false,
    this.size = 72,
  });

  final String path;
  final bool draft;

  /// Сторона плитки — для размера декодирования.
  final double size;

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        Image.file(
          File(path),
          fit: BoxFit.cover,
          cacheWidth: (size * MediaQuery.devicePixelRatioOf(context)).round(),
          errorBuilder: (_, _, _) => const SizedBox.shrink(),
        ),
        Positioned(
          right: 4,
          bottom: 4,
          child: draft
              ? Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 5,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: context.colors.statusProgress,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    'номер?',
                    semanticsLabel: 'ждёт проверки номера',
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w600,
                      color: context.colors.modeWorkInk,
                    ),
                  ),
                )
              : Container(
                  padding: const EdgeInsets.all(2),
                  decoration: BoxDecoration(
                    color: Colors.black54,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Icon(
                    Icons.cloud_upload_outlined,
                    size: 12,
                    color: Colors.white,
                    semanticLabel: 'не отправлено',
                  ),
                ),
        ),
      ],
    );
  }
}
