import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:auto_podbor_mobile/data/mock_backend.dart';
import 'package:auto_podbor_mobile/data/mock_safety_repository.dart';
import 'package:auto_podbor_mobile/models/complaint.dart';
import 'package:auto_podbor_mobile/models/notification_type.dart';
import 'package:auto_podbor_mobile/models/order_response.dart';
import 'package:auto_podbor_mobile/models/review.dart';
import 'package:auto_podbor_mobile/models/selection_close_reason.dart';
import 'package:auto_podbor_mobile/screens/blocked_users_screen.dart';
import 'package:auto_podbor_mobile/theme/app_theme.dart';
import 'package:auto_podbor_mobile/widgets/app_ui.dart';
import 'package:auto_podbor_mobile/widgets/complaint_sheet.dart';
import 'package:auto_podbor_mobile/widgets/response_card.dart';

/// Жалобы и блокировки (бекенд: POST /complaints, /users/{id}/block,
/// GET /me/blocks; Google Play UGC): причины — зеркало ComplaintReason,
/// «Другое» требует текст, блокировка — с подтверждением, скрытое
/// модератором — пометкой.
void main() {
  Widget host(Widget child) => MaterialApp(
    theme: AppTheme.light,
    home: Scaffold(body: child),
  );

  test('зеркала энамов', () {
    expect(ComplaintReason.falseReport.apiValue, 'false_report');
    expect(
      ComplaintReason.forSubject(ComplaintSubject.user),
      isNot(contains(ComplaintReason.falseReport)),
    );
    expect(
      ComplaintReason.forSubject(ComplaintSubject.inspection),
      contains(ComplaintReason.inappropriatePhotos),
    );
    expect(complaintStatusFromApi('resolved'), ComplaintStatus.resolved);
    expect(complaintStatusFromApi('новый'), ComplaintStatus.unknown);
    expect(
      notificationTypeFromApi('complaint_resolved'),
      NotificationType.complaintResolved,
    );
    expect(
      selectionCloseReasonFromApi('account_suspended'),
      SelectionCloseReason.accountSuspended,
    );
  });

  testWidgets('жалоба: причина, «Другое» требует текст', (tester) async {
    final repo = MockSafetyRepository(MockBackend());
    await tester.pumpWidget(
      host(
        Builder(
          builder: (context) => TextButton(
            onPressed: () => showComplaintSheet(
              context,
              repository: repo,
              subject: ComplaintSubject.review,
              subjectId: 42,
            ),
            child: const Text('открыть'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('открыть'));
    await tester.pumpAndSettle();

    expect(find.text('Пожаловаться на отзыв'), findsOneWidget);
    // у отзыва нет «Недостоверного отчёта»
    expect(find.text('Недостоверный отчёт'), findsNothing);

    final send = find.widgetWithText(CtaPrimary, 'Отправить');
    await tester.tap(find.byKey(const ValueKey('complaint-reason-other')));
    await tester.pump();
    await tester.tap(send);
    await tester.pump();
    expect(repo.complaints, isEmpty, reason: '«Другое» без текста не уходит');

    await tester.enterText(find.byType(TextField), 'Пишет чужой телефон');
    await tester.pump();
    await tester.tap(send);
    await tester.pumpAndSettle();

    expect(repo.complaints, hasLength(1));
    expect(repo.complaints.single.subject, ComplaintSubject.review);
    expect(repo.complaints.single.id, 42);
    expect(repo.complaints.single.reason, ComplaintReason.other);
    expect(repo.complaints.single.text, 'Пишет чужой телефон');
    expect(find.textContaining('Жалоба №1 отправлена'), findsOneWidget);
  });

  testWidgets('меню у отклика: блокировка с подтверждением', (tester) async {
    final repo = MockSafetyRepository(MockBackend())
      ..userById = (id) => _response.executor;
    var blocked = 0;
    await tester.pumpWidget(
      host(
        ResponseCard(
          response: _response,
          askingPrice: null,
          menu: UserMenuButton(
            repository: repo,
            userId: _response.executor.id,
            userName: _response.executor.name,
            complaintSubject: ComplaintSubject.response,
            complaintId: _response.id,
            onBlocked: () => blocked++,
          ),
        ),
      ),
    );

    await tester.tap(
      find.byKey(ValueKey('user-menu-${_response.executor.id}')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Заблокировать'));
    await tester.pumpAndSettle();
    expect(find.textContaining('продолжатся'), findsOneWidget);
    await tester.tap(find.text('Заблокировать').last);
    await tester.pumpAndSettle();

    expect(blocked, 1);
    expect(await repo.fetchBlocked(), hasLength(1));
  });

  testWidgets('скрытый модератором отклик — пометка вместо текста', (
    tester,
  ) async {
    await tester.pumpWidget(
      host(
        ResponseCard(
          response: OrderResponse.fromJson({
            ..._responseJson,
            'message': null,
            'hidden': true,
          }),
          askingPrice: null,
        ),
      ),
    );
    expect(find.text(hiddenByModeratorText), findsOneWidget);
  });

  test('отзыв: флаг скрытия с сервера', () {
    final review = Review.fromJson({
      'id': 1,
      'rating': 1,
      'text': null,
      'hidden': true,
      'editable_until': '2026-11-12T09:00:00Z',
      'created_at': '2026-11-11T09:00:00Z',
    });
    expect(review.hidden, isTrue);
  });

  testWidgets('«Заблокированные»: список и разблокировка', (tester) async {
    final repo = MockSafetyRepository(MockBackend())
      ..userById = (id) => _response.executor;
    await repo.block(_response.executor.id);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: BlockedUsersScreen(repository: repo),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text(_response.executor.name), findsOneWidget);

    await tester.tap(find.text('Разблокировать'));
    await tester.pumpAndSettle();
    expect(find.text('Вы никого не блокировали'), findsOneWidget);
    expect(await repo.fetchBlocked(), isEmpty);
  });
}

const _responseJson = {
  'id': 7,
  'status': 'pending',
  'proposed_price': 5000,
  'message': 'Готов завтра',
  'executor': {
    'id': 15,
    'name': 'Максим К.',
    'avatar_url': null,
    'rating': 4.8,
    'reviews_count': 12,
    'completed_orders_count': 20,
  },
  'created_at': '2026-11-11T09:00:00Z',
};

final _response = OrderResponse.fromJson(_responseJson);
