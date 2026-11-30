import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

import 'package:auto_podbor_mobile/data/mock_inspection_repository.dart';
import 'package:auto_podbor_mobile/data/plate_tools.dart';
import 'package:auto_podbor_mobile/models/inspection_panel.dart';
import 'package:auto_podbor_mobile/models/inspection_verdict.dart';
import 'package:auto_podbor_mobile/models/photo_slot.dart';
import 'package:auto_podbor_mobile/screens/inspection_report_screen.dart';
import 'package:auto_podbor_mobile/screens/inspection_summary_screen.dart';
import 'package:auto_podbor_mobile/screens/overview_photos_screen.dart';
import 'package:auto_podbor_mobile/screens/plate_mask_screen.dart';
import 'package:auto_podbor_mobile/state/inspection_store.dart';
import 'package:auto_podbor_mobile/theme/app_theme.dart';
import 'package:auto_podbor_mobile/widgets/inspection_photo_capture.dart';

/// «Номер на фото»: снимок с номером не уходит, пока исполнитель не нажмёт
/// «Закрасить и загрузить»; «Номера в кадре нет» только снимает рамки. ML Kit и сжатие
/// подменены ([PlateTools]) — в тестах плагинов нет.
void main() {
  const found = Rect.fromLTRB(0.3, 0.6, 0.7, 0.7);
  final prepare = PlateTools.prepare;
  final detect = PlateTools.detect;
  final mask = PlateTools.mask;
  final size = PlateTools.size;
  final masked = <List<Rect>>[];
  late String photo;
  late InspectionStore store;

  setUp(() async {
    final dir = Directory.systemTemp.createTempSync('plate');
    photo = '${dir.path}/front.png';
    File(
      photo,
    ).writeAsBytesSync(img.encodePng(img.Image(width: 40, height: 30)));
    masked.clear();
    PlateTools.prepare = (p) async => p;
    PlateTools.size = (_) async => const Size(400, 300);
    PlateTools.detect = (_) async => const [found];
    PlateTools.mask = (p, boxes) async {
      masked.add(boxes);
      return p;
    };
  });

  tearDown(() {
    PlateTools.prepare = prepare;
    PlateTools.detect = detect;
    PlateTools.mask = mask;
    PlateTools.size = size;
  });

  /// Стор — в зоне теста: созданный в setUp повиснет в часах testWidgets.
  Future<String> draft() async {
    store = InspectionStore(MockInspectionRepository.blank());
    await store.load();
    return (await store.addPhotoDraft(null, photo, slot: PhotoSlot.front))!;
  }

  Future<void> open(WidgetTester tester, String clientId) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark,
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => openPlateCheck(
                context,
                store,
                clientId,
                title: 'Общий вид · спереди',
              ),
              child: const Text('открыть'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('открыть'));
    await tester.pumpAndSettle();
  }

  testWidgets(
    'найденный номер закрашивается и уходит по «Закрасить и загрузить»',
    (
      tester,
    ) async {
      final clientId = await draft();
      await open(tester, clientId);

      expect(find.text('Номер на фото'), findsOneWidget);
      expect(find.textContaining('Номер найден'), findsOneWidget);
      expect(find.byKey(const ValueKey('plate-box-0')), findsOneWidget);
      // до «Закрасить и загрузить» снимок — черновик
      expect(store.drafts, hasLength(1));

      await tester.tap(find.byKey(const ValueKey('plate-upload')));
      await tester.pumpAndSettle();

      expect(masked.single, [found]);
      expect(find.text('Номер на фото'), findsNothing);
      expect(store.drafts, isEmpty);
      expect(store.queuedPhoto(clientId), isNull);
    },
  );

  testWidgets('рамка идёт за пальцем, даже если сдвигов больше, чем кадров', (
    tester,
  ) async {
    final clientId = await draft();
    await open(tester, clientId);

    final box = find.byKey(const ValueKey('plate-box-0'));
    final gesture = await tester.startGesture(tester.getCenter(box));
    // за порог начала перетаскивания
    await gesture.moveBy(const Offset(0, 40));
    await tester.pump();
    final before = tester.getTopLeft(box);

    // пять сдвигов между двумя отрисовками — как частый сенсор телефона
    for (var k = 0; k < 5; k++) {
      await gesture.moveBy(const Offset(0, 6));
    }
    await tester.pump();
    await gesture.up();

    expect(tester.getTopLeft(box).dy - before.dy, closeTo(30, 0.5));
  });

  testWidgets('уголок тянется пальцем и снаружи рамки', (tester) async {
    final clientId = await draft();
    await open(tester, clientId);

    final box = find.byKey(const ValueKey('plate-box-0'));
    // палец — за углом рамки, на внешней части кружка
    final gesture = await tester.startGesture(
      tester.getBottomRight(box) + const Offset(14, 14),
    );
    // за порог начала перетаскивания
    await gesture.moveBy(const Offset(40, 0));
    await tester.pump();
    final started = tester.getSize(box);
    await gesture.moveBy(const Offset(30, 20));
    await tester.pump();
    await gesture.up();

    expect(tester.getSize(box).width - started.width, closeTo(30, 0.5));
    expect(tester.getSize(box).height - started.height, closeTo(20, 0.5));
  });

  testWidgets('«Номера в кадре нет» не отправляет и отменяется', (
    tester,
  ) async {
    final clientId = await draft();
    await open(tester, clientId);

    await tester.tap(find.byKey(const ValueKey('plate-none')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('plate-box-0')), findsNothing);
    expect(find.text('Загрузить без закрашивания'), findsOneWidget);
    // случайное нажатие ничего не отправило
    expect(store.drafts, hasLength(1));

    // передумал — рамка вернулась
    await tester.tap(find.byKey(const ValueKey('plate-none')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('plate-box-0')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('plate-none')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('plate-upload')));
    await tester.pumpAndSettle();

    // без рамок — без закрашивания, но уже сжатым файлом
    expect(masked, isEmpty);
    expect(store.drafts, isEmpty);
  });

  testWidgets('закрыли без «Закрасить и загрузить» — черновик с рамками ждёт', (
    tester,
  ) async {
    final clientId = await draft();
    await open(tester, clientId);

    await tester.tap(find.byKey(const ValueKey('plate-add')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('plate-box-1')), findsOneWidget);

    await tester.tap(find.byIcon(Icons.arrow_back));
    await tester.pumpAndSettle();

    final op = store.queuedPhoto(clientId)!;
    expect(op.draft, isTrue);
    expect(op.plateBoxes, hasLength(2));
    expect(store.pendingCount, 1);
    expect(store.canSendReport, isFalse);
  });

  testWidgets('общий вид: четыре ракурса и дополнительные', (tester) async {
    await draft();
    await store.uploadOverviewPhoto(PhotoSlot.left, photo);
    tester.view.physicalSize = const Size(1080, 4000);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark,
        home: OverviewPhotosScreen(store: store),
      ),
    );
    await tester.pumpAndSettle();

    for (final slot in PhotoSlot.values) {
      expect(find.text(slot.label), findsOneWidget);
    }
    expect(find.text('0/4'), findsOneWidget);
    // черновик спереди — с пометкой
    expect(find.text('номер?'), findsOneWidget);
    expect(find.byKey(const ValueKey('overview-extra-add')), findsOneWidget);
  });

  testWidgets('сводка: черновик держит отчёт, итог голосом — по желанию', (
    tester,
  ) async {
    await draft();
    tester.view.physicalSize = const Size(1080, 4000);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark,
        home: InspectionSummaryScreen(store: store, onSendReport: () {}),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('ПРОВЕРЬТЕ НОМЕР'), findsOneWidget);
    expect(find.text('Общий вид · спереди'), findsOneWidget);
    expect(find.textContaining('снимки не уйдут'), findsOneWidget);
    expect(find.text('ИТОГ ГОЛОСОМ'), findsOneWidget);
  });

  testWidgets('отчёт: обложка общего вида и итог голосом под вердиктом', (
    tester,
  ) async {
    final repo = MockInspectionRepository();
    await repo.uploadOverviewPhoto(photo, slot: PhotoSlot.rear);
    await repo.uploadOverviewPhoto(photo, slot: PhotoSlot.front);
    await repo.uploadSummaryAudio(photo, 42);
    final report = InspectionStore(repo, readOnly: true);
    tester.view.physicalSize = const Size(1080, 4000);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark,
        home: InspectionReportScreen.purchased(
          store: report,
          title: 'Toyota Camry',
          verdict: InspectionVerdict.recommended,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('ОБЩИЙ ВИД'), findsOneWidget);
    expect(find.text('2 фото'), findsOneWidget);
    expect(find.byKey(const ValueKey('report-cover')), findsOneWidget);
    expect(find.byKey(const ValueKey('report-summary-audio')), findsOneWidget);
    expect(find.textContaining('Итог голосом'), findsOneWidget);
  });

  group('после снимка', () {
    var detectCalls = 0;

    /// Снимок пункта [panelId] — как после камеры, без плагина выбора.
    Future<void> shoot(WidgetTester tester, String panelId) async {
      store = InspectionStore(MockInspectionRepository.blank());
      await store.load();
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.5;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark,
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => addInspectionPhoto(
                  context,
                  store,
                  (path: photo, source: PhotoSource.camera, takenAt: null),
                  panelId: panelId,
                  title: 'Деталь',
                ),
                child: const Text('снять'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('снять'));
      await tester.pumpAndSettle();
    }

    setUp(() {
      detectCalls = 0;
      final stub = PlateTools.detect;
      PlateTools.detect = (p) {
        detectCalls++;
        return stub(p);
      };
    });

    testWidgets('дверь без номера — снимок уходит, экран не открывается', (
      tester,
    ) async {
      PlateTools.detect = (_) async {
        detectCalls++;
        return const [];
      };
      await shoot(tester, 'front_left_door');

      expect(detectCalls, 1);
      expect(find.text('Номер на фото'), findsNothing);
      expect(store.drafts, isEmpty);
      expect(store.panelById('front_left_door').photos, hasLength(1));
    });

    testWidgets('номер на снимке двери — сразу «Номер на фото»', (
      tester,
    ) async {
      await shoot(tester, 'front_left_door');

      expect(find.text('Номер на фото'), findsOneWidget);
      expect(find.textContaining('Номер найден'), findsOneWidget);
      // до «Закрасить и загрузить» снимок — черновик
      expect(store.drafts, hasLength(1));
    });

    testWidgets('бампер — экран без предварительного поиска', (tester) async {
      PlateTools.detect = (_) async {
        detectCalls++;
        return const [];
      };
      await shoot(tester, 'front_bumper');

      // ищет только сам экран, черновик ждёт решения исполнителя
      expect(detectCalls, 1);
      expect(find.text('Номер на фото'), findsOneWidget);
      expect(store.drafts, hasLength(1));
    });

    testWidgets('распознавание упало — снимок уходит, как раньше', (
      tester,
    ) async {
      PlateTools.detect = (_) async => throw Exception('ML Kit');
      await shoot(tester, 'front_left_door');

      expect(find.text('Номер на фото'), findsNothing);
      expect(store.drafts, isEmpty);
    });
  });
}
