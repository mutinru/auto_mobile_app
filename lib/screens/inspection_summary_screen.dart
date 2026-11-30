import 'dart:async';

import 'package:flutter/material.dart';

import '../models/inspection_panel.dart';
import '../state/inspection_op.dart';
import '../state/inspection_store.dart';
import '../theme/app_colors.dart';
import '../widgets/app_ui.dart';
import '../widgets/audio_note.dart';
import '../widgets/inspection_report_parts.dart';
import 'panel_detail_screen.dart';
import 'plate_mask_screen.dart';

/// Экран 09 макета — «сводка и отчёт».
class InspectionSummaryScreen extends StatelessWidget {
  const InspectionSummaryScreen({
    super.key,
    required this.store,
    this.onSendReport,
    this.sendLabel = 'Отправить отчёт клиенту',
  });

  /// У подбора — «Завершить осмотр»: итог по кандидату, заказ не закрывается.
  final String sendLabel;

  final InspectionStore store;

  /// Главная кнопка сводки ведёт к вердикту: у разового осмотра —
  /// [AssignedInspectionScreen], у подбора — итог кандидата в
  /// [OrderDetailScreen]. Без колбэка (только просмотр) кнопка ничего не делает.
  final VoidCallback? onSendReport;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final panels = store.panels;
        final defective = defectivePanels(panels);
        final incomplete = store.readOnly
            ? const <InspectionPanel>[]
            : store.incompletePanels;
        final drafts = store.readOnly ? const <AddPhotoOp>[] : store.drafts;

        return Scaffold(
          body: SafeArea(
            child: Column(
              children: [
                DetailHead(
                  title: 'Сводка',
                  eyebrow: 'осмотр завершён',
                  onBack: () => Navigator.of(context).pop(),
                  trailing: DetailPos(
                    '${store.evaluatedCount}/${store.totalCount}',
                  ),
                ),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(22, 6, 22, 18),
                    children: [
                      if (incomplete.isNotEmpty) ...[
                        SectionHead(
                          'Не хватает',
                          extra: '${incomplete.length}',
                        ),
                        for (final p in incomplete)
                          _IncompleteItem(
                            panel: p,
                            onTap: () => Navigator.of(context).push(
                              MaterialPageRoute(
                                // «Готово» вернёт сюда, а не поведёт по всем
                                // деталям подряд
                                builder: (_) => PanelDetailScreen(
                                  store: store,
                                  panelId: p.id,
                                  fixMode: true,
                                ),
                              ),
                            ),
                          ),
                        const SizedBox(height: 22),
                      ],
                      // черновики: номер не проверен — без «Закрасить и загрузить» снимок
                      // не уйдёт, а отчёт не отправится
                      if (drafts.isNotEmpty) ...[
                        SectionHead(
                          'Проверьте номер',
                          extra: '${drafts.length}',
                        ),
                        for (final d in drafts)
                          _DraftItem(
                            title: _draftTitle(d),
                            onTap: () => unawaited(
                              openPlateCheck(
                                context,
                                store,
                                d.clientId,
                                title: _draftTitle(d),
                              ),
                            ),
                          ),
                        const SizedBox(height: 22),
                      ],
                      ReportScoreCard(panels: panels),
                      const SizedBox(height: 12),
                      ReportStats(panels: panels),

                      const SizedBox(height: 22),
                      const SectionHead('Найденные дефекты'),
                      if (defective.isEmpty)
                        Padding(
                          padding: EdgeInsets.symmetric(vertical: 12),
                          child: Text(
                            'Дефекты не отмечены',
                            style: TextStyle(
                              fontSize: 12,
                              color: context.colors.text3,
                            ),
                          ),
                        )
                      else
                        for (final p in defective) ReportDefectItem(panel: p),
                      // итог голосом — рядом с вердиктом в отчёте; одна
                      // запись на осмотр, по желанию
                      if (!store.readOnly) ...[
                        const SizedBox(height: 22),
                        const SectionHead('Итог голосом', extra: 'по желанию'),
                        AudioNoteEditor(
                          key: const ValueKey('summary-audio'),
                          seed: 'summary',
                          url: store.summaryAudio?.url,
                          seconds: store.summaryAudio?.seconds,
                          readOnly: false,
                          onRecorded: store.uploadSummaryAudio,
                          onDelete: store.deleteSummaryAudio,
                        ),
                      ],
                    ],
                  ),
                ),
                // без onSendReport отправлять нечего (осмотр только смотрят) —
                // нижней панели нет, а не пустая кнопка. «Скачать PDF» и
                // подпись клиента из макета 09 не перенесены (QA №9)
                if (onSendReport case final send?)
                  BottomCta(
                    children: [
                      // отчёт — только по тому, что уже на сервере: иначе
                      // заказчик получил бы его без снимков из очереди
                      if (store.pendingCount > 0)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: Text(
                            drafts.length == store.pendingCount
                                ? 'Проверьте номер на фото — без этого '
                                      'снимки не уйдут (${drafts.length})'
                                : store.isWaitingForNetwork
                                ? 'Нет связи — отчёт отправится, когда '
                                      'сохранятся все изменения '
                                      '(${store.pendingCount})'
                                : 'Сначала сохраним изменения '
                                      '(${store.pendingCount})…',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 12.5,
                              color: context.colors.text3,
                            ),
                          ),
                        ),
                      CtaPrimary(
                        label: sendLabel,
                        icon: Icons.send,
                        // то же правило проверит сервер при отправке
                        onPressed: store.canSendReport ? send : null,
                      ),
                    ],
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  String _draftTitle(AddPhotoOp draft) =>
      store.photoTitle(panelId: draft.panelId, slot: draft.slot);
}

/// Фото ждёт проверки номера; тап — экран «Номер на фото».
class _DraftItem extends StatelessWidget {
  const _DraftItem({required this.title, required this.onTap});

  final String title;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        margin: const EdgeInsets.only(bottom: 6),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: context.colors.bg1,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          children: [
            Icon(
              Icons.blur_on_outlined,
              size: 16,
              color: context.colors.progressText,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w500,
                      color: context.colors.text1,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'номер на фото не проверен',
                    style: TextStyle(
                      fontSize: 11,
                      color: context.colors.progressText,
                    ),
                  ),
                ],
              ),
            ),
            Icon(Icons.chevron_right, size: 14, color: context.colors.text3),
          ],
        ),
      ),
    );
  }
}

/// Деталь, которой для отчёта не хватает фото или дефекта; тап — к ней.
class _IncompleteItem extends StatelessWidget {
  const _IncompleteItem({required this.panel, required this.onTap});

  final InspectionPanel panel;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        margin: const EdgeInsets.only(top: 6),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: context.colors.bg1,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          children: [
            Icon(
              Icons.error_outline,
              size: 16,
              color: context.colors.progressText,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                panel.name,
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w500,
                  color: context.colors.text1,
                ),
              ),
            ),
            Text(
              panel.missingLabel ?? '',
              style: TextStyle(
                fontSize: 11,
                color: context.colors.progressText,
              ),
            ),
            const SizedBox(width: 6),
            Icon(Icons.chevron_right, size: 14, color: context.colors.text3),
          ],
        ),
      ),
    );
  }
}
