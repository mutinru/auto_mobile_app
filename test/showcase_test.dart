import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:auto_podbor_mobile/data/showcase_demo.dart';
import 'package:auto_podbor_mobile/models/order_status.dart';
import 'package:auto_podbor_mobile/screens/public_feed_screen.dart';
import 'package:auto_podbor_mobile/theme/app_theme.dart';

/// Гостевая витрина — вымышленный пример (ст. 10.1 152-ФЗ: реальные заказы
/// и имена без входа не показываем). Тест держит пометки «пример» и то,
/// что витрина собрана из [ShowcaseDemo], а не из сети.
void main() {
  Widget app({ThemeData? theme}) => MaterialApp(
    theme: theme ?? AppTheme.dark,
    home: PublicFeedScreen(onPlaceOrder: () {}, onRepeatSelection: () {}),
  );

  const notice =
      'Это пример: так выглядит работа сервиса. Заказы и исполнители '
      'вымышлены.';

  testWidgets('лента помечена как пример, счётчиков нет', (tester) async {
    await tester.pumpWidget(app());

    expect(find.text(notice), findsOneWidget);
    // подпись над заголовком DetailHead пишет заглавными
    expect(find.text('ПРИМЕР · БЕЗ РЕГИСТРАЦИИ'), findsOneWidget);
    // выдуманная статистика была бы недостоверной рекламой
    expect(find.text('заказов выполнено'), findsNothing);
    expect(find.text('осмотров проведено'), findsNothing);

    final first = ShowcaseDemo.cards().first;
    expect(find.text(first.car), findsOneWidget);
    // у каждой видимой карточки — своя пометка
    final cards = find.byWidgetPredicate(
      (w) => w is InkWell && w.borderRadius == BorderRadius.circular(15),
    );
    expect(
      find.text('ПРИМЕР').evaluate().length,
      cards.evaluate().length,
    );
  });

  testWidgets('вкладки делят пример на «в работе» и «выполнены»', (
    tester,
  ) async {
    await tester.pumpWidget(app());
    final cards = ShowcaseDemo.cards();
    final done = cards.firstWhere((c) => c.status == OrderStatus.completed);
    final open = cards.firstWhere((c) => c.status != OrderStatus.completed);

    await tester.tap(find.text('Выполнены'));
    await tester.pumpAndSettle();
    expect(find.text(done.car), findsOneWidget);
    expect(find.text(open.car), findsNothing);

    await tester.tap(find.text('В работе'));
    await tester.pumpAndSettle();
    expect(find.text(open.car), findsOneWidget);
    expect(find.text(done.car), findsNothing);
  });

  testWidgets('карточка открывает пример заказа с той же пометкой', (
    tester,
  ) async {
    await tester.pumpWidget(app(theme: AppTheme.light));
    final first = ShowcaseDemo.cards().first;

    await tester.tap(find.text(first.car));
    await tester.pumpAndSettle();

    expect(
      find.text('пример заказа · ${first.status.label}'.toUpperCase()),
      findsOneWidget,
    );
    expect(find.text(notice), findsOneWidget);
    expect(find.text('Хочу такой же подбор'), findsOneWidget);
  });

  test('у каждой карточки есть подробности', () {
    for (final card in ShowcaseDemo.cards()) {
      expect(ShowcaseDemo.order(card.id), isNotNull, reason: card.car);
    }
  });
}
