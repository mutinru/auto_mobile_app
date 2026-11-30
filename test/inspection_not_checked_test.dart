import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:auto_podbor_mobile/data/mock_inspection_repository.dart';
import 'package:auto_podbor_mobile/models/inspection_panel.dart';
import 'package:auto_podbor_mobile/models/not_checked_reason.dart';
import 'package:auto_podbor_mobile/models/panel_condition.dart';
import 'package:auto_podbor_mobile/models/panel_status.dart';
import 'package:auto_podbor_mobile/screens/panel_detail_screen.dart';
import 'package:auto_podbor_mobile/state/inspection_op.dart';
import 'package:auto_podbor_mobile/state/inspection_store.dart';
import 'package:auto_podbor_mobile/theme/app_theme.dart';

/// «Не проверено» вместо оценки — только у пункта со skippable (тест-драйв:
/// продавец отказал, машина не на ходу). Правило — сервер
/// (InspectionPanel::markNotChecked()), клиент повторяет его лишь в
/// applyPending поверх неотправленных действий.
void main() {
  test('снимок сервера: тест-драйв «не проверено» с причиной', () {
    final json =
        jsonDecode(
              File('test/fixtures/api/inspection.json').readAsStringSync(),
            )
            as Map<String, dynamic>;
    final panels = [
      for (final p
          in ((json['body'] as Map<String, dynamic>)['data']
                  as Map<String, dynamic>)['panels']
              as List)
        InspectionPanel.fromJson(p as Map<String, dynamic>),
    ];

    final testDrive = panels.firstWhere((p) => p.id == 'test_drive');
    expect(testDrive.skippable, isTrue);
    expect(testDrive.status, PanelStatus.notChecked);
    expect(testDrive.notCheckedReason, NotCheckedReason.other);
    expect(testDrive.notCheckedLabel, 'Нет страховки на машину');
    expect(testDrive.missingLabel, isNull);

    final interior = panels.firstWhere((p) => p.id == 'interior');
    expect(interior.maxPhotos, 8);
    expect(interior.skippable, isFalse);
    expect(panels.where((p) => p.skippable).map((p) => p.id), ['test_drive']);
  });

  test('незнакомая причина — «Другое», а не сбой разбора', () {
    expect(NotCheckedReason.fromApi('flood'), NotCheckedReason.other);
    expect(NotCheckedReason.fromApi(null), isNull);
    expect(
      NotCheckedReason.fromApi('seller_refused'),
      NotCheckedReason.sellerRefused,
    );
  });

  test(
    'отметка и оценка заменяют друг друга, отметка снимает дефекты',
    () async {
      final store = InspectionStore(MockInspectionRepository.blank());
      await store.load();

      await store.applyCondition('test_drive', PanelCondition.needsRepair);
      await store.toggleDefect('test_drive', 'Стуки подвески');
      expect(store.panelById('test_drive').defects, {'Стуки подвески'});

      await store.markNotChecked(
        'test_drive',
        NotCheckedReason.sellerRefused,
        null,
      );
      var panel = store.panelById('test_drive');
      expect(panel.status, PanelStatus.notChecked);
      expect(panel.condition, isNull);
      expect(panel.defects, isEmpty);
      expect(panel.missing, isEmpty);
      // пункт закрыт: не «осталось исправить» и не «не оценён»
      expect(store.problems.map((p) => p.id), isNot(contains('test_drive')));

      await store.applyCondition('test_drive', PanelCondition.good);
      panel = store.panelById('test_drive');
      expect(panel.status, PanelStatus.done);
      expect(panel.notCheckedReason, isNull);
      expect(panel.notCheckedComment, isNull);
    },
  );

  test('действие очереди переживает JSON и видно до ответа сервера', () {
    const op = SetNotCheckedOp(
      id: 7,
      panelId: 'test_drive',
      reason: NotCheckedReason.other,
      comment: 'Ливень',
    );
    final restored = InspectionOp.fromJson(op.toJson()) as SetNotCheckedOp;
    expect(restored.reason, NotCheckedReason.other);
    expect(restored.comment, 'Ливень');

    final confirmed = [
      InspectionPanel(
        id: 'test_drive',
        name: 'Тест-драйв',
        zone: 'Дополнительно',
        kind: 'extra',
        maxPhotos: 0,
        skippable: true,
        condition: PanelCondition.good,
        status: PanelStatus.done,
      ),
    ];
    final shown = applyPending(confirmed, [restored]).single;
    expect(shown.status, PanelStatus.notChecked);
    expect(shown.condition, isNull);
    expect(shown.notCheckedLabel, 'Ливень');
    // подтверждённая сервером деталь не тронута
    expect(confirmed.single.condition, PanelCondition.good);
  });

  Future<void> openDetail(
    WidgetTester tester,
    InspectionStore store,
    String panelId,
  ) async {
    tester.view.physicalSize = const Size(1080, 3600);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark,
        home: PanelDetailScreen(store: store, panelId: panelId),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('тест-драйв: «Не проверено» с причиной, дефекты прячутся', (
    tester,
  ) async {
    final store = InspectionStore(MockInspectionRepository.blank());
    await store.load();
    await openDetail(tester, store, 'test_drive');

    // фото нет — впечатления голосом
    expect(find.text('ФОТО'), findsNothing);
    expect(find.textContaining('голосовой заметкой'), findsOneWidget);
    expect(find.text('Стуки подвески'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('not-checked-tile')));
    await tester.pumpAndSettle();
    expect(find.text('Тест-драйв: не проверено'), findsOneWidget);

    // «Другое» без пояснения не сохранить
    await tester.tap(find.byKey(const ValueKey('not-checked-other')));
    await tester.pump();
    await tester.tap(find.text('Отметить'));
    await tester.pumpAndSettle();
    expect(find.text('Тест-драйв: не проверено'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('not-checked-seller_refused')));
    await tester.pump();
    await tester.tap(find.text('Отметить'));
    await tester.pumpAndSettle();

    expect(find.text('Тест-драйв: не проверено'), findsNothing);
    expect(find.text('Продавец отказал'), findsOneWidget);
    expect(find.text('Стуки подвески'), findsNothing);
    expect(find.textContaining('дефекты не отмечаются'), findsOneWidget);
    expect(
      store.panelById('test_drive').notCheckedReason,
      NotCheckedReason.sellerRefused,
    );
  });

  testWidgets('у детали кузова «Не проверено» нет', (tester) async {
    final store = InspectionStore(MockInspectionRepository.blank());
    await store.load();
    await openDetail(tester, store, 'hood');

    expect(find.byKey(const ValueKey('not-checked-tile')), findsNothing);
  });
}
