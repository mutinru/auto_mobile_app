import 'dart:async';

import 'package:flutter/material.dart';

import '../models/inspection_panel.dart';
import '../state/inspection_store.dart';
import '../theme/app_colors.dart';
import '../theme/app_theme.dart';
import '../widgets/app_ui.dart';
import '../widgets/photo_viewer.dart';
import '../widgets/inspection_problems_sheet.dart';
import '../widgets/inspection_schematic.dart';
import '../widgets/inspection_sync.dart';
import '../widgets/progress_summary.dart';
import 'inspection_summary_screen.dart';
import 'overview_photos_screen.dart';
import 'panel_detail_screen.dart';
import 'panel_list_view.dart';

/// Экраны 06 и 07 макета — «схема» и «список» под одним переключателем.
class InspectionOverviewScreen extends StatefulWidget {
  const InspectionOverviewScreen({
    super.key,
    required this.store,
    this.onSendReport,
    this.sendLabel = 'Отправить отчёт клиенту',
  });

  final InspectionStore store;

  /// Подпись главной кнопки сводки — см. [InspectionSummaryScreen.sendLabel].
  final String sendLabel;

  /// Пробрасывается в [InspectionSummaryScreen] — см. там.
  final VoidCallback? onSendReport;

  @override
  State<InspectionOverviewScreen> createState() =>
      _InspectionOverviewScreenState();
}

class _InspectionOverviewScreenState extends State<InspectionOverviewScreen> {
  int _tab = 0;
  StreamSubscription<String>? _rejections;

  @override
  void initState() {
    super.initState();
    _rejections = listenRejections(this, widget.store);
    widget.store.load();
  }

  @override
  void dispose() {
    _rejections?.cancel();
    super.dispose();
  }

  Future<void> _openPanel(String panelId) async {
    final exit = await Navigator.of(context).push<PanelExit>(
      MaterialPageRoute(
        builder: (_) =>
            PanelDetailScreen(store: widget.store, panelId: panelId),
      ),
    );
    if (!mounted) return;
    setState(() {});
    if (exit == PanelExit.finish) await _finish();
  }

  /// «Завершить осмотр»: всё готово — сразу сводка, иначе шторка с тем, что
  /// осталось. Раньше экран молча возвращался на схему, и следующее нажатие
  /// уводило в недоделанную деталь без объяснений.
  Future<void> _finish() async {
    final store = widget.store;
    if (store.isReportComplete) return _openSummary();
    final ready = await showInspectionProblems(context, store);
    if (ready && mounted) await _openSummary();
  }

  Future<void> _openSummary() => Navigator.of(context).push(
    MaterialPageRoute(
      builder: (_) => InspectionSummaryScreen(
        store: widget.store,
        onSendReport: widget.onSendReport,
        sendLabel: widget.sendLabel,
      ),
    ),
  );

  /// Главная кнопка ведёт по осмотру: пока проход не дошёл до конца, она
  /// открывает первый неоценённый пункт (дальше — «Дальше» в карточке),
  /// потом — шторку «Осталось исправить», когда всё готово — сводку.
  Widget _primaryAction(InspectionStore store) {
    final unrated = store.firstUnrated;
    if (unrated != null && !store.passFinished) {
      return NextStepButton(
        caption: store.evaluatedCount == 0 ? 'Начать осмотр' : 'Продолжить',
        title: unrated.name,
        onPressed: () => _openPanel(unrated.id),
      );
    }
    final problems = store.problems.length + store.drafts.length;
    if (problems > 0) {
      return NextStepButton(
        caption: 'Осталось исправить · $problems',
        title: 'Показать, что не так',
        onPressed: _finish,
      );
    }
    return NextStepButton(
      caption: 'Осмотр завершён',
      title: 'Сформировать отчёт',
      onPressed: _openSummary,
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.store,
      builder: (context, _) {
        final store = widget.store;
        if (store.loadError != null && !store.isLoading) {
          return Scaffold(
            body: SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(22),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      'Не удалось открыть осмотр',
                      style: TextStyle(
                        fontSize: 14,
                        color: context.colors.text1,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      store.loadError!,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: context.colors.text3,
                      ),
                    ),
                    const SizedBox(height: 10),
                    CtaGhost(
                      label: 'Повторить',
                      onPressed: store.load,
                    ),
                    CtaGhost(
                      label: 'Назад',
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                  ],
                ),
              ),
            ),
          );
        }
        if (store.isLoading || store.car == null) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }
        final car = store.car!;

        return Scaffold(
          body: SafeArea(
            child: Column(
              children: [
                // .head — «Назад» (в макете тут иконка авто), название, VIN и пробег.
                // Экран открывается поверх заказа: без стрелки он выглядел
                // отдельным разделом, а не шагом внутри заказа.
                Padding(
                  padding: const EdgeInsets.fromLTRB(22, 20, 22, 14),
                  child: Row(
                    children: [
                      if (Navigator.of(context).canPop())
                        SquareIconButton(
                          icon: Icons.arrow_back,
                          onTap: () => Navigator.of(context).pop(),
                        )
                      else
                        Container(
                          width: 38,
                          height: 38,
                          decoration: BoxDecoration(
                            color: context.colors.bg1,
                            borderRadius: BorderRadius.circular(11),
                          ),
                          child: Icon(
                            Icons.directions_car_filled_outlined,
                            size: 20,
                            color: context.colors.text2,
                          ),
                        ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              car.title,
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                                letterSpacing: -0.15,
                                color: context.colors.text1,
                              ),
                            ),
                            const SizedBox(height: 3),
                            // VIN снят с таблички — по тапу её фото
                            GestureDetector(
                              onTap: car.vinPhotoUrl == null
                                  ? null
                                  : () => openPhotoViewer(
                                      context,
                                      car.vinPhotoUrl!,
                                      thumbUrl: car.vinPhotoThumbUrl,
                                    ),
                              child: Row(
                                children: [
                                  Flexible(
                                    child: Text(
                                      [
                                        'VIN ${car.vinMasked}',
                                        ?car.mileageLabel,
                                      ].join(' · '),
                                      style: TextStyle(
                                        fontFamily: AppTheme.monoFamily,
                                        fontSize: 11,
                                        color: context.colors.text3,
                                      ),
                                    ),
                                  ),
                                  if (car.vinPhotoUrl != null) ...[
                                    const SizedBox(width: 5),
                                    Icon(
                                      Icons.photo_camera_outlined,
                                      size: 13,
                                      color: context.colors.text3,
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      SquareIconButton(
                        icon: _tab == 0 ? Icons.more_vert : Icons.tune,
                        onTap: () {},
                      ),
                    ],
                  ),
                ),
                AppToggle(
                  labels: const ['Схема', 'Список'],
                  activeIndex: _tab,
                  onChanged: (i) => setState(() => _tab = i),
                ),
                // Подсказка только на схеме: в списке строки и так читаются как
                // кнопки. Исполнителю — пока ничего не оценено, заказчику — всегда.
                if (_tab == 0 && (store.readOnly || store.evaluatedCount == 0))
                  _SchematicHint(
                    // одна строка: «по порядку» и так говорит зелёная кнопка внизу
                    store.readOnly
                        ? 'Нажмите на деталь, чтобы посмотреть оценку'
                        : 'Нажмите на деталь или пункт сбоку',
                  ),
                // общий вид машины — не пункт: отдельной строкой над схемой
                if (!store.readOnly || !store.overview.isEmpty)
                  _OverviewRow(
                    store: store,
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => OverviewPhotosScreen(store: store),
                      ),
                    ),
                  ),
                Expanded(
                  child: _tab == 0
                      ? Padding(
                          padding: const EdgeInsets.fromLTRB(20, 4, 20, 6),
                          child: InspectionSchematic(
                            panels: store.panels,
                            onTapPanel: _openPanel,
                          ),
                        )
                      : PanelListView(
                          panels: store.panels,
                          onTap: (InspectionPanel p) => _openPanel(p.id),
                        ),
                ),
                // под схемой: появившись, плашка не сдвигает детали под пальцем
                InspectionSyncBanner(store: store),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 22),
                  child: ProgressSummary(panels: store.panels),
                ),
                if (store.readOnly)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 12, 20, 22),
                    child: Text(
                      'Только просмотр — оценки ставит исполнитель',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 12,
                        color: context.colors.text3,
                      ),
                    ),
                  )
                else
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 12, 20, 22),
                    child: SizedBox(
                      width: double.infinity,
                      child: _primaryAction(store),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// «Общий вид · 2 из 8» — фото машины целиком (ракурсы и дополнительные).
/// Черновик с непроверенным номером — пометка: отчёт без «Закрасить и загрузить» не
/// отправить.
class _OverviewRow extends StatelessWidget {
  const _OverviewRow({required this.store, required this.onTap});

  final InspectionStore store;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final overview = store.overview;
    final drafts = overview.photos.where((p) => p.awaitsPlateCheck).length;
    final count = '${overview.photos.length} из ${overview.capacity}';
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
      child: InkWell(
        key: const ValueKey('overview-row'),
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: context.colors.bg1,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            children: [
              Icon(
                Icons.directions_car_outlined,
                size: 18,
                color: context.colors.text2,
              ),
              const SizedBox(width: 10),
              Text(
                'Общий вид',
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w500,
                  color: context.colors.text1,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  drafts > 0
                      ? 'проверьте номер · $drafts'
                      : store.readOnly
                      ? count
                      : '$count · по желанию',
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.5,
                    color: drafts > 0
                        ? context.colors.progressText
                        : context.colors.text3,
                  ),
                ),
              ),
              Icon(Icons.chevron_right, size: 16, color: context.colors.text3),
            ],
          ),
        ),
      ),
    );
  }
}

/// .schematic-hint — строка над схемой: что здесь можно нажать.
class _SchematicHint extends StatelessWidget {
  const _SchematicHint(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(22, 0, 22, 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.touch_app_outlined, size: 14, color: context.colors.text3),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              text,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: context.colors.text3),
            ),
          ),
        ],
      ),
    );
  }
}
