import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:auto_podbor_mobile/data/mock_backend.dart';
import 'package:auto_podbor_mobile/data/mock_fixtures.dart';
import 'package:auto_podbor_mobile/data/mock_executor_access_repository.dart';
import 'package:auto_podbor_mobile/data/mock_order_repository.dart';
import 'package:auto_podbor_mobile/data/mock_payment_repository.dart';
import 'package:auto_podbor_mobile/data/mock_verification_repository.dart';
import 'package:auto_podbor_mobile/models/available_page.dart';
import 'package:auto_podbor_mobile/models/executor_access.dart';
import 'package:auto_podbor_mobile/models/nearby_filter.dart';
import 'package:auto_podbor_mobile/models/notification_type.dart';
import 'package:auto_podbor_mobile/models/order_action.dart';
import 'package:auto_podbor_mobile/models/order_response_status.dart';
import 'package:auto_podbor_mobile/models/payment.dart';
import 'package:auto_podbor_mobile/models/push_target.dart';
import 'package:auto_podbor_mobile/payments/payment_flow.dart';
import 'package:auto_podbor_mobile/payments/payment_sdk.dart';
import 'package:auto_podbor_mobile/screens/executor_access_screen.dart';
import 'package:auto_podbor_mobile/screens/nearby_orders_screen.dart';
import 'package:auto_podbor_mobile/state/verification_status.dart';
import 'package:auto_podbor_mobile/theme/app_theme.dart';

import 'support/stores.dart';

/// Лента, где все заказы — платного города без доступа (`executor_access:
/// locked`, `meta.locked`), как ответ сервера исполнителю без подписки.
class _LockedFeed extends MockOrderRepository {
  _LockedFeed([this.state = ExecutorAccessState.locked]);

  final ExecutorAccessState state;

  /// Сколько раз лента запрашивалась — перечитывание после резерва.
  int fetches = 0;

  @override
  Future<AvailablePage> fetchAvailableOrders({
    NearbyFilter filter = const NearbyFilter(),
    bool fewResponses = false,
    int page = 1,
  }) async {
    fetches++;
    final p = await super.fetchAvailableOrders(
      filter: filter,
      fewResponses: fewResponses,
      page: page,
    );
    return AvailablePage(
      items: [
        for (final o in p.items) o.copyWith(executorAccess: state),
      ],
      page: p.page,
      hasMore: p.hasMore,
      total: p.total,
      all: p.all,
      cityFacets: p.cityFacets,
      brandFacets: p.brandFacets,
      locked: p.items.length,
    );
  }
}

class _Sdk implements PaymentSdk {
  int calls = 0;

  @override
  Future<SdkTokenResult> tokenize(Payment payment) async {
    calls++;
    return const SdkToken('tok', 'bank_card');
  }

  @override
  Future<void> confirm(
    Payment payment, {
    required String url,
    required String methodType,
  }) async {}
}

/// Доступ к заказам платных городов (бекенд: App\Executors): правило и
/// суммы — с сервера, приложение только показывает и ведёт на тарифы.
void main() {
  test('разбор: сводка, состояние заказа, уведомления', () {
    final summary = ExecutorAccessSummary.fromJson({
      'trial_total': 5,
      'trial_left': 2,
      'subscription_until': '2026-12-11T09:00:00+00:00',
      'pack_left': 0,
    });
    expect(summary.hasSubscription, isTrue);
    expect(summary.hasPaidAccess, isTrue);
    expect(ExecutorAccessState.fromApi('locked'), ExecutorAccessState.locked);
    expect(ExecutorAccessState.fromApi('новое'), ExecutorAccessState.unknown);
    expect(ExecutorAccessState.fromApi(null), isNull);
    expect(
      notificationTypeFromApi('city_paid_soon').opensExecutorAccess,
      isTrue,
    );
    expect(
      PushTarget.fromData({'type': 'pack_last_order', 'notification_id': 'n1'}),
      isA<ExecutorAccessTarget>(),
    );
  });

  test('резерв и отзыв отклика: разбор', () {
    final summary = ExecutorAccessSummary.fromJson({
      'trial_total': 5,
      'trial_left': 1,
      'subscription_until': null,
      'pack_left': 2,
      'reserved': 2,
    });
    expect(summary.reserved, 2);
    expect(summary.available, 1);
    // сервер старше резерва — поля нет, занятых нет
    expect(
      ExecutorAccessSummary.fromJson({
        'trial_left': 1,
        'pack_left': 0,
      }).available,
      1,
    );
    expect(
      ExecutorAccessState.fromApi('reserved'),
      ExecutorAccessState.reserved,
    );
    expect(
      orderResponseStatusFromApi('withdrawn'),
      OrderResponseStatus.withdrawn,
    );
    expect(OrderResponseStatus.withdrawn.isActive, isFalse);
    expect(OrderResponseStatus.withdrawn.allowsNewResponse, isFalse);
    expect(orderActionsFromApi({'withdraw_response': true}), {
      OrderAction.withdrawResponse,
    });
  });

  Widget screen(MockBackend backend) => MaterialApp(
    theme: AppTheme.dark,
    home: ExecutorAccessScreen(
      repository: MockExecutorAccessRepository(backend),
      payments: MockPaymentRepository(backend),
    ),
  );

  testWidgets('тарифы, покупка пакета формой SDK и возврат остатка', (
    tester,
  ) async {
    final sdk = _Sdk();
    PaymentFlow.sdk = sdk;
    addTearDown(() => PaymentFlow.sdk = const YooKassaSdk());
    final backend = MockBackend()..executorAccessPaidInstantly = false;

    await tester.pumpWidget(screen(backend));
    await tester.pumpAndSettle();
    expect(find.text('1 месяц · 100 ₽'), findsOneWidget);
    expect(find.text('Пакет на 5 заказов · 100 ₽'), findsOneWidget);

    await tester.tap(find.text('Пакет на 5 заказов · 100 ₽'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Оплатить'));
    await tester.pumpAndSettle();

    expect(sdk.calls, 1);
    expect(backend.entitlements.single.status, EntitlementStatus.active);
    await tester.scrollUntilVisible(find.text('осталось 5 из 5'), 100);
    expect(find.text('осталось 5 из 5'), findsOneWidget);

    // снекбар «Доступ оплачен» закрывает низ экрана — ждём, пока уйдёт
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Отказаться и вернуть 100 ₽'),
      100,
    );
    await tester.tap(find.text('Отказаться и вернуть 100 ₽'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Отказаться'));
    await tester.pumpAndSettle();

    expect(backend.entitlements.single.status, EntitlementStatus.refunded);
    await tester.scrollUntilVisible(find.text('возвращено 100 ₽'), 100);
    expect(find.text('возвращено 100 ₽'), findsOneWidget);
  });

  testWidgets('лента без доступа: плашка, значок и отклик ведёт на тарифы', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark,
        home: NearbyOrdersScreen(
          store: mockStore(orders: _LockedFeed()),
          verification: VerificationStatus(
            MockVerificationRepository(passed: 4, required: true),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Заказы по подписке · Тарифы'), findsOneWidget);
    expect(find.text('ПО ПОДПИСКЕ'), findsWidgets);

    await tester.tap(find.text('Откликнуться · тарифы').first);
    await tester.pumpAndSettle();
    expect(find.text('Доступ к заказам'), findsOneWidget);
  });

  testWidgets('всё занято откликами: значок и кнопка ведёт на тарифы', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark,
        home: NearbyOrdersScreen(
          store: mockStore(orders: _LockedFeed(ExecutorAccessState.reserved)),
          verification: VerificationStatus(
            MockVerificationRepository(passed: 4, required: true),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('ЗАНЯТЫ ОТКЛИКАМИ'), findsWidgets);
    await tester.tap(find.text('Все заказы заняты откликами · тарифы').first);
    await tester.pumpAndSettle();
    expect(find.text('Доступ к заказам'), findsOneWidget);
  });

  testWidgets('свой отклик в ленте отзывается с подтверждением', (
    tester,
  ) async {
    final repo = MockOrderRepository();
    final store = mockStore(orders: repo);
    final first = (await repo.fetchAvailableOrders()).items.first;
    await repo.respondToOrder(first.id, proposedPrice: 3000);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark,
        home: NearbyOrdersScreen(
          store: store,
          verification: VerificationStatus(
            MockVerificationRepository(passed: 4, required: true),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Вы откликнулись · отозвать'));
    await tester.pumpAndSettle();
    expect(find.text('Отозвать отклик?'), findsOneWidget);
    await tester.tap(find.text('Отозвать'));
    await tester.pumpAndSettle();

    expect(find.text('Отклик отозван'), findsWidgets);
    expect(find.text('Вы откликнулись · отозвать'), findsNothing);
    final updated = await repo.fetchOrder(first.id);
    expect(
      updated.responses
          .firstWhere((r) => r.executor.id == MockFixtures.me.id)
          .status,
      OrderResponseStatus.withdrawn,
    );
  });

  testWidgets('отзыв отклика на платный заказ перечитывает ленту', (
    tester,
  ) async {
    // тот же фильтр: обычный reload() ленты запрос пропустил бы, а значки
    // остальных карточек (резерв) считает сервер
    final repo = _LockedFeed(ExecutorAccessState.trial);
    final first = (await repo.fetchAvailableOrders()).items.first;
    await repo.respondToOrder(first.id, proposedPrice: 3000);
    repo.fetches = 0;

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark,
        home: NearbyOrdersScreen(
          store: mockStore(orders: repo),
          verification: VerificationStatus(
            MockVerificationRepository(passed: 4, required: true),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final before = repo.fetches;

    await tester.tap(find.text('Вы откликнулись · отозвать'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Отозвать'));
    await tester.pumpAndSettle();

    expect(repo.fetches, before + 1);
  });
}
