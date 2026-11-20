import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:auto_podbor_mobile/data/api_exception.dart';
import 'package:auto_podbor_mobile/data/auth_service.dart';
import 'package:auto_podbor_mobile/data/legal_repository.dart';
import 'package:auto_podbor_mobile/models/current_user.dart';
import 'package:auto_podbor_mobile/models/legal_acceptance.dart';
import 'package:auto_podbor_mobile/models/legal_text.dart';
import 'package:auto_podbor_mobile/screens/legal_document_screen.dart';
import 'package:auto_podbor_mobile/screens/legal_update_screen.dart';
import 'package:auto_podbor_mobile/theme/app_theme.dart';

class _FakeLegal implements LegalRepository {
  final requests = <LegalDocument>[];

  @override
  Future<LegalText> fetch(LegalDocument doc) async {
    requests.add(doc);
    return LegalText.fromJson({'title': doc.title, 'blocks': []});
  }
}

CurrentUser _user({required bool needs}) => CurrentUser(
  id: 1,
  name: 'Максим',
  legal: LegalAcceptance(
    acceptedVersion: '2026-11-13',
    currentVersion: '2026-11-20',
    needsAcceptance: needs,
  ),
);

/// Повторное согласие (этап 1 плана подписки): `legal` из /me и 428 включают
/// экран «Условия изменились», ответ с принятой редакцией его снимает.
void main() {
  group('AuthService.needsLegalAcceptance', () {
    test('по legal из профиля, только с сессией', () {
      final auth = AuthService();
      auth.debugSetUser(_user(needs: true));
      expect(auth.needsLegalAcceptance, isFalse, reason: 'без токена');

      auth.debugSetToken('t');
      expect(auth.needsLegalAcceptance, isTrue);

      auth.applyUser(_user(needs: false));
      expect(auth.needsLegalAcceptance, isFalse);
    });

    test(
      '428 ставит флаг, профиль без legal его не снимает, 401 — снимает',
      () {
        final auth = AuthService()..debugSetToken('t');
        auth.requireLegalAcceptance();
        expect(auth.needsLegalAcceptance, isTrue);

        auth.applyUser(const CurrentUser(id: 1, name: 'Максим'));
        expect(auth.needsLegalAcceptance, isTrue);

        auth.expireSession();
        expect(auth.needsLegalAcceptance, isFalse);
      },
    );
  });

  group('LegalUpdateScreen', () {
    late _FakeLegal legal;
    late List<String> calls;
    Object? deleteError;

    setUp(() {
      legal = _FakeLegal();
      calls = [];
      deleteError = null;
    });

    Future<void> pump(WidgetTester tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.75;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: LegalUpdateScreen(
            repository: legal,
            edition: '2026-11-20',
            onAccept: () async => calls.add('accept'),
            onLogout: () async => calls.add('logout'),
            onDeleteAccount: () async {
              calls.add('delete');
              final e = deleteError;
              if (e != null) throw e;
            },
          ),
        ),
      );
    }

    testWidgets('редакция, три документа, «Принимаю»', (tester) async {
      await pump(tester);

      expect(find.text('Условия изменились'), findsOneWidget);
      expect(find.text('Редакция от 20 ноября 2026'), findsOneWidget);
      for (final doc in LegalDocument.values) {
        expect(find.text(doc.title), findsOneWidget);
      }

      await tester.tap(find.text('Принимаю'));
      await tester.pumpAndSettle();
      expect(calls, ['accept']);
    });

    testWidgets('документ открывается своим экраном', (tester) async {
      await pump(tester);

      await tester.tap(find.text(LegalDocument.privacy.title));
      await tester.pumpAndSettle();

      expect(find.byType(LegalDocumentScreen), findsOneWidget);
      expect(legal.requests, [LegalDocument.privacy]);
    });

    testWidgets('«Назад» экран не закрывает', (tester) async {
      await pump(tester);

      final popped = await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();

      expect(popped, isTrue);
      expect(find.text('Условия изменились'), findsOneWidget);
    });

    testWidgets('выход и удаление — с подтверждением', (tester) async {
      await pump(tester);

      await tester.tap(find.text('Выйти'));
      await tester.pumpAndSettle();
      expect(find.text('Выйти из аккаунта?'), findsOneWidget);
      await tester.tap(find.text('Отмена'));
      await tester.pumpAndSettle();
      expect(calls, isEmpty);

      await tester.tap(find.text('Удалить аккаунт'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Удалить'));
      await tester.pumpAndSettle();
      expect(calls, ['delete']);
    });

    testWidgets('удаление не прошло (идут заказы) — причина на экране', (
      tester,
    ) async {
      deleteError = ApiException(
        422,
        '{"message":"Сначала завершите заказы","orders":[]}',
      );
      await pump(tester);

      await tester.tap(find.text('Удалить аккаунт'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Удалить'));
      await tester.pumpAndSettle();

      expect(find.text('Сначала завершите заказы'), findsOneWidget);
      expect(find.text('Условия изменились'), findsOneWidget);
    });
  });
}
