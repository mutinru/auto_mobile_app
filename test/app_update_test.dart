import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:auto_podbor_mobile/data/api_client.dart';
import 'package:auto_podbor_mobile/data/app_build.dart';
import 'package:auto_podbor_mobile/data/auth_service.dart';
import 'package:auto_podbor_mobile/data/http_transport.dart';
import 'package:auto_podbor_mobile/data/play_update.dart';
import 'package:auto_podbor_mobile/models/client_config.dart';
import 'package:auto_podbor_mobile/screens/update_required_screen.dart';
import 'package:auto_podbor_mobile/state/app_update.dart';
import 'package:auto_podbor_mobile/theme/app_theme.dart';

/// Принудительное обновление (ревью №11): номер сборки в каждом запросе,
/// min_build из /config и 426 включают экран обновления.
void main() {
  const build87 = AppBuildInfo(number: 87, packageName: 'com.bitnebit.app');

  setUp(() {
    AppUpdate.debugReset();
    AppBuild.debugInfo = build87;
  });
  tearDown(() {
    AppUpdate.debugReset();
    AppBuild.debugInfo = null;
  });

  http.Response config(int minBuild) => http.Response(
    jsonEncode({
      'data': {'min_build': minBuild},
    }),
    200,
    headers: {'content-type': 'application/json; charset=utf-8'},
  );

  Future<T> withServer<T>(
    Future<http.Response> Function(http.Request) handler,
    Future<T> Function() body,
  ) => http.runWithClient(body, () => MockClient(handler));

  test('ClientConfig разбирает min_build, без поля — 0', () {
    expect(ClientConfig.fromJson({'min_build': 120}).minBuild, 120);
    expect(ClientConfig.fromJson({}).minBuild, 0);
  });

  test(
    'каждый запрос несёт номер сборки, неизвестный — без заголовка',
    () async {
      final seen = <String?>[];
      Future<http.Response> handler(http.Request r) async {
        seen.add(r.headers[HttpTransport.buildHeader]);
        return http.Response('{}', 200);
      }

      await withServer(
        handler,
        () => HttpTransport.request('GET', Uri.parse('http://x/api/ping')),
      );
      AppBuild.debugInfo = null;
      await withServer(
        handler,
        () => HttpTransport.request('GET', Uri.parse('http://x/api/ping')),
      );

      expect(seen, ['87', null]);
    },
  );

  test('ответ 426 включает экран обновления', () async {
    await withServer(
      (_) async => http.Response('{"min_build":120}', 426),
      () => HttpTransport.request('GET', Uri.parse('http://x/api/me')),
    );

    expect(AppUpdate.required.value, isTrue);
  });

  group('проверка при запуске', () {
    Future<void> check(Future<http.Response> Function(http.Request) h) =>
        withServer(h, () => AppUpdate.checkOnStart(ApiClient(AuthService())));

    test('min_build выше своей сборки — обновиться', () async {
      await check((_) async => config(88));
      expect(AppUpdate.required.value, isTrue);
    });

    test('своя сборка не старее — работаем', () async {
      await check((_) async => config(87));
      expect(AppUpdate.required.value, isFalse);
    });

    test('нет сети — не блокируем', () async {
      await check((_) async => throw const SocketLikeException());
      expect(AppUpdate.required.value, isFalse);
    });

    test('номер своей сборки неизвестен — не блокируем', () async {
      AppBuild.debugInfo = null;
      await check((_) async => config(1000));
      expect(AppUpdate.required.value, isFalse);
    });
  });

  test('подпись версии: название и номер сборки', () {
    const pkg = 'com.bitnebit.app';
    expect(
      const AppBuildInfo(number: 412, version: '1.0.0', packageName: pkg).label,
      'Версия 1.0.0 (412)',
    );
    expect(
      const AppBuildInfo(number: 412, packageName: pkg).label,
      'Версия (412)',
    );
    expect(
      const AppBuildInfo(
        number: null,
        version: '1.0.0',
        packageName: pkg,
      ).label,
      'Версия 1.0.0',
    );
    expect(const AppBuildInfo(number: null, packageName: pkg).label, isNull);
  });

  test('ссылка на страницу приложения в Google Play', () {
    expect(
      playPage('com.bitnebit.app').toString(),
      'https://play.google.com/store/apps/details?id=com.bitnebit.app',
    );
  });

  Widget app({required Widget home}) => MaterialApp(
    theme: AppTheme.light,
    builder: (_, child) => UpdateGate(child: child!),
    home: home,
  );

  testWidgets('экран обновления встаёт поверх приложения', (tester) async {
    await tester.pumpWidget(app(home: const Text('Мои заказы')));
    expect(find.text('Мои заказы'), findsOneWidget);

    AppUpdate.markRequired();
    await tester.pump();

    expect(find.text('Мои заказы'), findsNothing);
    expect(find.text('Обновите приложение'), findsOneWidget);
    expect(find.text('Написать в поддержку'), findsOneWidget);
  });

  group('обновление из Google Play', () {
    const fromPlay = AppBuildInfo(
      number: 87,
      packageName: 'com.bitnebit.app',
      installerStore: 'com.android.vending',
    );

    Widget screen(FakePlayUpdate play, {AppBuildInfo info = fromPlay}) => app(
      home: UpdateRequiredScreen(
        android: true,
        appBuild: info,
        playUpdate: play,
      ),
    );

    testWidgets('обновление есть — окно Play открывается само, один раз', (
      tester,
    ) async {
      final play = FakePlayUpdate(PlayUpdateState.available);
      await tester.pumpWidget(screen(play));
      await tester.pump();
      await tester.pump();

      expect(play.checks, 1);
      expect(play.starts, 1);
      expect(find.text('Обновить'), findsOneWidget);
      expect(find.text('Обновить в Google Play'), findsNothing);
    });

    testWidgets('закрыли окно Play — «Обновить» открывает его снова', (
      tester,
    ) async {
      final play = FakePlayUpdate(
        PlayUpdateState.available,
        outcome: PlayUpdateOutcome.denied,
      );
      await tester.pumpWidget(screen(play));
      await tester.pump();
      await tester.pump();
      expect(play.starts, 1);
      expect(find.text('Обновите приложение'), findsOneWidget);

      await tester.tap(find.text('Обновить'));
      await tester.pump();
      await tester.pump();

      expect(play.checks, 2);
      expect(play.starts, 2);
    });

    testWidgets('Play обновления не видит — окно не открывается', (
      tester,
    ) async {
      final play = FakePlayUpdate(PlayUpdateState.none);
      await tester.pumpWidget(screen(play));
      await tester.pump();
      await tester.pump();

      expect(play.checks, 1);
      expect(play.starts, 0);
      expect(find.text('Обновить'), findsOneWidget);
    });

    testWidgets('вернулись посреди обновления — Play продолжает его', (
      tester,
    ) async {
      final play = FakePlayUpdate(PlayUpdateState.none);
      await tester.pumpWidget(screen(play));
      await tester.pump();
      await tester.pump();
      expect(play.starts, 0);

      play.state = PlayUpdateState.inProgress;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      await tester.pump();

      expect(play.starts, 1);
    });

    testWidgets('возврат без идущего обновления окно не открывает', (
      tester,
    ) async {
      final play = FakePlayUpdate(
        PlayUpdateState.available,
        outcome: PlayUpdateOutcome.denied,
      );
      await tester.pumpWidget(screen(play));
      await tester.pump();
      await tester.pump();
      expect(play.starts, 1);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      await tester.pump();

      expect(play.starts, 1);
    });

    testWidgets('APK вручную — Play не трогаем, ссылка на страницу', (
      tester,
    ) async {
      final play = FakePlayUpdate(PlayUpdateState.available);
      await tester.pumpWidget(screen(play, info: build87));
      await tester.pump();

      expect(play.checks, 0);
      expect(find.text('Обновить в Google Play'), findsOneWidget);
    });

    testWidgets('iOS — без кнопки обновления', (tester) async {
      final play = FakePlayUpdate(PlayUpdateState.available);
      await tester.pumpWidget(
        app(
          home: UpdateRequiredScreen(
            android: false,
            appBuild: fromPlay,
            playUpdate: play,
          ),
        ),
      );
      await tester.pump();

      expect(play.checks, 0);
      expect(find.textContaining('Обновить'), findsNothing);
      expect(find.text('Написать в поддержку'), findsOneWidget);
    });
  });
}

class FakePlayUpdate extends PlayUpdate {
  FakePlayUpdate(this.state, {this.outcome = PlayUpdateOutcome.done});

  PlayUpdateState state;
  final PlayUpdateOutcome outcome;
  int checks = 0;
  int starts = 0;

  @override
  Future<PlayUpdateState> check() async {
    checks++;
    return state;
  }

  @override
  Future<PlayUpdateOutcome> startImmediate() async {
    starts++;
    return outcome;
  }
}

class SocketLikeException implements Exception {
  const SocketLikeException();
}
