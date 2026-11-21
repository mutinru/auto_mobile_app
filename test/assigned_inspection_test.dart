import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:auto_podbor_mobile/data/mock_inspection_repository.dart';
import 'package:auto_podbor_mobile/data/mock_order_repository.dart';
import 'package:auto_podbor_mobile/models/order.dart';
import 'package:auto_podbor_mobile/models/order_status.dart';
import 'package:auto_podbor_mobile/models/panel_condition.dart';
import 'package:auto_podbor_mobile/screens/assigned_inspection_screen.dart';
import 'package:auto_podbor_mobile/screens/inspection_summary_screen.dart';
import 'package:auto_podbor_mobile/state/inspection_store.dart';
import 'package:auto_podbor_mobile/theme/app_theme.dart';

import 'support/stores.dart';

/// Мок, в котором осмотр уже начат: штатный мок не двигает статус
/// при startInspection.
class _InspectingRepository extends MockOrderRepository {
  @override
  Future<Order> fetchOrder(int id) async {
    final order = await super.fetchOrder(id);
    return order.status == OrderStatus.scheduled
        ? MockOrderRepository.withActions(
            order.copyWith(status: OrderStatus.inspecting),
          )
        : order;
  }
}

/// Мок, в котором отчёт нового исполнителя на проверке у сервиса, а с
/// [rework] — возвращён на доработку.
class _ReviewRepository extends MockOrderRepository {
  _ReviewRepository({this.rework});

  final ReportRework? rework;

  @override
  Future<Order> fetchOrder(int id) async {
    final order = await super.fetchOrder(id);
    return MockOrderRepository.withActions(
      order.copyWith(
        status: OrderStatus.reportReview,
        reportModerated: true,
        reportRework: rework,
        executorDeadlineAt: DateTime.now().add(const Duration(hours: 20)),
      ),
    );
  }
}

/// Разовый осмотр в интерфейсе исполнителя.
void main() {
  Widget app(int orderId, [MockOrderRepository? repo]) => MaterialApp(
    theme: AppTheme.dark,
    home: AssignedInspectionScreen(
      store: mockStore(
        orders: repo ?? MockOrderRepository(),
      ),
      orderId: orderId,
    ),
  );

  testWidgets('назначенный осмотр: гонорар, заказчик и «Начать осмотр»', (
    tester,
  ) async {
    await tester.pumpWidget(app(2051));
    await tester.pumpAndSettle();

    expect(find.text('Начать осмотр'), findsOneWidget);
    expect(find.text('Ваш гонорар'), findsOneWidget);
    expect(find.text('Андрей С.'), findsOneWidget);
    expect(find.text('+79161234567'), findsOneWidget);
    // экран исполнителя — без цены заказчика и выбора откликов
    expect(find.text('Ваша цена'), findsNothing);
    expect(find.text('Выбрать'), findsNothing);
  });

  testWidgets('завершённый осмотр: вердикт и никаких кнопок', (tester) async {
    await tester.pumpWidget(app(2047));
    await tester.pumpAndSettle();

    expect(find.text('Не рекомендую'), findsOneWidget);
    expect(find.text('Начать осмотр'), findsNothing);
    expect(find.text('Завершить осмотр'), findsNothing);
  });

  testWidgets('на осмотре: продолжить и отказаться, без «Завершить»', (
    tester,
  ) async {
    await tester.pumpWidget(app(2051, _InspectingRepository()));
    await tester.pumpAndSettle();

    expect(find.text('Продолжить осмотр'), findsOneWidget);
    expect(find.text('Отказаться от заказа'), findsOneWidget);
    // вердикт — только из сводки, когда оценены все пункты
    expect(find.text('Завершить осмотр'), findsNothing);
  });

  testWidgets('«Отправить отчёт клиенту» в сводке ведёт к вердикту', (
    tester,
  ) async {
    final store = InspectionStore(MockInspectionRepository());
    await store.load();
    for (final panel in store.panels) {
      await store.applyCondition(panel.id, PanelCondition.good);
    }
    var sent = false;

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark,
        home: InspectionSummaryScreen(
          store: store,
          onSendReport: () => sent = true,
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Отправить отчёт клиенту'));
    expect(sent, isTrue);
  });

  testWidgets('отчёт на проверке: пояснение и никаких кнопок', (tester) async {
    await tester.pumpWidget(app(2051, _ReviewRepository()));
    await tester.pumpAndSettle();

    // шапка-плашка и секция; пояснение — одно
    expect(find.text('ОТЧЁТ НА ПРОВЕРКЕ'), findsNWidgets(2));
    expect(
      find.textContaining('Первые отчёты новых исполнителей'),
      findsOneWidget,
    );
    expect(find.text('Исправить отчёт'), findsNothing);
    expect(find.text('Отказаться от заказа'), findsNothing);
  });

  testWidgets('отчёт вернули: причина и «Исправить отчёт»', (tester) async {
    await tester.pumpWidget(
      app(
        2051,
        _ReviewRepository(
          rework: const ReportRework(reason: 'Нет фото салона'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('ОТЧЁТ НА ДОРАБОТКЕ'), findsOneWidget);
    expect(find.textContaining('Нет фото салона'), findsOneWidget);
    expect(find.text('Исправить отчёт'), findsOneWidget);
  });
}
