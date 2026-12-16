import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:auto_podbor_mobile/data/api_client.dart';
import 'package:auto_podbor_mobile/data/api_exception.dart';
import 'package:auto_podbor_mobile/data/api_inspection_repository.dart';
import 'package:auto_podbor_mobile/data/auth_service.dart';
import 'package:auto_podbor_mobile/data/inspection_cache.dart';
import 'package:auto_podbor_mobile/data/inspection_repository.dart';
import 'package:auto_podbor_mobile/data/mock_inspection_repository.dart';
import 'package:auto_podbor_mobile/models/current_user.dart';
import 'package:auto_podbor_mobile/models/inspection_panel.dart';
import 'package:auto_podbor_mobile/models/panel_condition.dart';
import 'package:auto_podbor_mobile/models/panel_status.dart';
import 'package:auto_podbor_mobile/state/inspection_op.dart';
import 'package:auto_podbor_mobile/state/inspection_outbox.dart';
import 'package:auto_podbor_mobile/state/inspection_store.dart';

/// Сервер осмотра, у которого можно выключить сеть и отказать действию.
class _Server extends MockInspectionRepository {
  _Server() : super.blank();

  bool offline = false;

  /// Отказ (422) на оценку — например, отчёт уже заморожен.
  bool rejectConditions = false;

  /// Новая редакция документов не принята — сервер отвечает 428 на всё.
  bool legalRequired = false;

  /// Фото сохраняется, но ответ теряется (тайм-аут) — один раз.
  bool loseNextPhotoResponse = false;

  final calls = <String>[];

  /// Осмотр отдаётся из копии (сети не было при открытии).
  bool fromCopy = false;

  @override
  Future<InspectionSnapshot> fetchInspection() async {
    final s = await super.fetchInspection();
    return (
      car: s.car,
      // копии, как от настоящего API: мок правит свои пункты на месте, и
      // стор иначе увидел бы ответ сервера раньше, чем тот пришёл
      panels: [for (final p in s.panels) p.copy()],
      overview: s.overview,
      summaryAudio: s.summaryAudio,
      offline: fromCopy,
    );
  }

  Future<void> _net(String call) async {
    if (offline) throw http.ClientException('no network');
    if (legalRequired) {
      throw ApiException(428, '{"code":"legal_consent_required"}');
    }
    calls.add(call);
  }

  @override
  Future<InspectionPanel> updateCondition(
    String panelId,
    PanelCondition condition,
  ) async {
    await _net('condition $panelId ${condition.apiValue}');
    if (rejectConditions) {
      throw ApiException(422, '{"message":"Отчёт уже у заказчика"}');
    }
    return super.updateCondition(panelId, condition);
  }

  @override
  Future<InspectionPanel> setDefect(
    String panelId,
    int defectId, {
    required bool on,
  }) async {
    await _net('defect $panelId $defectId $on');
    return super.setDefect(panelId, defectId, on: on);
  }

  @override
  Future<InspectionPanel> uploadPhoto(
    String panelId,
    String filePath, {
    String? clientId,
    PhotoSource source = PhotoSource.camera,
    String? takenAt,
    bool prepared = false,
    int? replaces,
  }) async {
    await photoGate;
    await _net(replaces == null ? 'photo $panelId' : 'replace $replaces');
    final panel = await super.uploadPhoto(
      panelId,
      filePath,
      clientId: clientId,
      source: source,
      takenAt: takenAt,
      replaces: replaces,
    );
    if (loseNextPhotoResponse) {
      loseNextPhotoResponse = false;
      throw TimeoutException('ответ потерялся');
    }
    return panel;
  }

  @override
  Future<InspectionPanel> deletePhoto(int photoId) async {
    await _net('delete photo $photoId');
    return super.deletePhoto(photoId);
  }

  /// Пока не завершится — загрузка заметки «идёт».
  Future<void>? audioGate;

  /// То же для снимков.
  Future<void>? photoGate;

  /// Как настоящий multipart: файла нет — FileSystemException.
  @override
  Future<InspectionPanel> uploadAudioNote(
    String panelId,
    String filePath,
    int durationSeconds,
  ) async {
    await audioGate;
    await _net('audio $panelId');
    await File(filePath).length();
    return (await super.uploadAudioNote(
      panelId,
      filePath,
      durationSeconds,
    )).copy();
  }
}

void main() {
  const fender = 'front_right_fender';
  const hood = 'hood';
  late Directory root;

  setUp(() {
    root = Directory.systemTemp.createTempSync('outbox');
    // повтор по таймеру тестам не нужен — отправку зовём сами
    InspectionOutbox.retryDelay = (_) => const Duration(hours: 1);
  });
  tearDown(() => root.deleteSync(recursive: true));

  Future<InspectionOutboxes> registry(
    _Server server, {
    int user = 7,
  }) async {
    final r = InspectionOutboxes(
      repositoryFor: (_) => server,
      currentUser: () async => user,
      root: root,
    );
    await r.init();
    return r;
  }

  File photoFile(String name) =>
      File('${root.path}/$name.jpg')..writeAsBytesSync([1, 2, 3]);

  Future<InspectionStore> openStore(
    _Server server,
    InspectionOutbox outbox,
  ) async {
    final store = InspectionStore(server, outbox: outbox);
    await store.load();
    return store;
  }

  test(
    'без сети действия видны сразу и уходят по порядку, когда сеть есть',
    () async {
      final server = _Server();
      final outbox = (await registry(server)).forInspection(1);
      final store = await openStore(server, outbox);
      server.offline = true;

      await store.applyCondition(fender, PanelCondition.needsRepair);
      await store.uploadPhoto(fender, photoFile('a').path);
      await store.toggleDefect(fender, 'Вмятина');

      final panel = store.panelById(fender);
      expect(panel.status, PanelStatus.defect);
      expect(panel.photos.single.isPending, isTrue);
      expect(panel.defects, contains('Вмятина'));
      expect(panel.missing, isEmpty, reason: 'фото и дефект уже есть');
      expect(store.pendingCount, 3);
      expect(store.isWaitingForNetwork, isTrue);
      expect(store.canSendReport, isFalse);

      server.offline = false;
      await outbox.flush();

      expect(server.calls, [
        'condition $fender needs_repair',
        'photo $fender',
        'defect $fender 3 true',
      ]);
      expect(store.pendingCount, 0);
      final saved = store.panelById(fender);
      expect(saved.photos.single.isPending, isFalse);
      expect(saved.photos.single.id, greaterThan(0));
      expect(saved.defects, contains('Вмятина'));
    },
  );

  test(
    'повторы схлопываются: последняя оценка, последнее состояние дефекта',
    () async {
      final server = _Server();
      final outbox = (await registry(server)).forInspection(1);
      final store = await openStore(server, outbox);
      server.offline = true;

      await store.applyCondition(hood, PanelCondition.good);
      await store.applyCondition(hood, PanelCondition.satisfactory);
      await store.toggleDefect(fender, 'Вмятина');
      await store.toggleDefect(fender, 'Вмятина');

      expect(outbox.pending, hasLength(2));
      expect(store.panelById(hood).condition, PanelCondition.satisfactory);
      expect(store.panelById(hood).missing, {InspectionPanel.missingPhoto});
      expect(store.panelById(fender).defects, isNot(contains('Вмятина')));

      server.offline = false;
      await outbox.flush();
      expect(server.calls, [
        'condition $hood satisfactory',
        'defect $fender 3 false',
      ]);
    },
  );

  test('удаление неотправленного фото — без запроса, файл стёрт', () async {
    final server = _Server();
    final outbox = (await registry(server)).forInspection(1);
    final store = await openStore(server, outbox);
    server.offline = true;

    await store.uploadPhoto(fender, photoFile('b').path);
    final pending = store.panelById(fender).photos.single;
    expect(File(pending.localPath!).existsSync(), isTrue);

    await store.deletePhoto(fender, pending);

    expect(store.panelById(fender).photos, isEmpty);
    expect(store.pendingCount, 0);
    expect(File(pending.localPath!).existsSync(), isFalse);
    server.offline = false;
    await outbox.flush();
    expect(server.calls, isEmpty);
  });

  test(
    'потерянный ответ загрузки: повтор с тем же ключом не дублирует фото',
    () async {
      final server = _Server()..loseNextPhotoResponse = true;
      final outbox = (await registry(server)).forInspection(1);
      final store = await openStore(server, outbox);

      await store.uploadPhoto(fender, photoFile('c').path);
      expect(store.pendingCount, 1, reason: 'исход неизвестен — повторим');

      await outbox.flush();

      expect(server.calls, ['photo $fender', 'photo $fender']);
      expect(store.pendingCount, 0);
      expect(store.panelById(fender).photos, hasLength(1));
    },
  );

  test(
    'потерянный ответ и перечитанный осмотр: снимок не двоится, пока ждёт повтора',
    () async {
      final server = _Server()..loseNextPhotoResponse = true;
      final outbox = (await registry(server)).forInspection(1);
      final store = await openStore(server, outbox);

      await store.uploadPhoto(fender, photoFile('d').path);
      // сервер снимок сохранил, действие ещё в очереди
      await store.refresh();

      expect(store.pendingCount, 1);
      expect(store.panelById(fender).photos, hasLength(1));
    },
  );

  group('«Скрыть номер» у загруженного снимка', () {
    Future<(InspectionStore, InspectionOutbox)> withPhotos(
      _Server server,
      int count,
    ) async {
      final outbox = (await registry(server)).forInspection(1);
      final store = await openStore(server, outbox);
      for (var i = 0; i < count; i++) {
        await store.uploadPhoto(fender, photoFile('p$i').path);
      }
      server.calls.clear();
      return (store, outbox);
    }

    test(
      'одно действие замены вместо «загрузить + удалить», на том же месте',
      () async {
        final server = _Server();
        final (store, outbox) = await withPhotos(server, 3);
        final old = store.panelById(fender).photos[1];

        await store.replaceWithMasked(fender, old, photoFile('masked').path);
        await outbox.flush();

        expect(server.calls, ['replace ${old.id}']);
        final photos = store.panelById(fender).photos;
        expect(photos, hasLength(3));
        expect(photos[1].id, isNot(old.id));
        expect(photos.where((p) => p.id == old.id), isEmpty);
      },
    );

    test('без сети копия сразу на месте снимка, второй плитки нет', () async {
      final server = _Server();
      final (store, outbox) = await withPhotos(server, 2);
      final old = store.panelById(fender).photos.first;
      server.offline = true;

      await store.replaceWithMasked(fender, old, photoFile('masked').path);

      final photos = store.panelById(fender).photos;
      expect(photos, hasLength(2));
      expect(photos.first.isPending, isTrue);
      expect(outbox.pending.whereType<DeletePhotoOp>(), isEmpty);
    });

    test('снимок как раз уходит — замена найдёт его id по ключу', () async {
      final server = _Server();
      final outbox = (await registry(server)).forInspection(1);
      final store = await openStore(server, outbox);
      final gate = Completer<void>();
      server.photoGate = gate.future;

      unawaited(store.uploadPhoto(fender, photoFile('orig').path));
      // копия файла в очередь — настоящий диск: ждём, пока снимок уходит
      while (outbox.state != OutboxState.sending) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      final sending = store.panelById(fender).photos.single;
      expect(sending.isPending, isTrue);

      await store.replaceWithMasked(fender, sending, photoFile('m').path);
      gate.complete();
      await outbox.flush();

      final photos = store.panelById(fender).photos;
      expect(photos, hasLength(1));
      expect(server.calls.last, startsWith('replace '));
      expect(store.pendingCount, 0);
    });

    test('повторное закрашивание — новый файл, прежний стёрт', () async {
      final server = _Server()..offline = true;
      final outbox = (await registry(server)).forInspection(1);
      final store = await openStore(server, outbox);
      await store.uploadPhoto(fender, photoFile('orig').path);
      final clientId = outbox.pending.whereType<AddPhotoOp>().single.clientId;

      await outbox.updateQueuedPhoto(
        clientId,
        maskedPath: photoFile('m1').path,
      );
      final first = outbox.queuedPhoto(clientId)!.path;
      await outbox.updateQueuedPhoto(
        clientId,
        maskedPath: photoFile('m2').path,
      );
      final second = outbox.queuedPhoto(clientId)!.path;

      // экран кеширует картинку по пути: под тем же именем осталась бы прежняя
      expect(second, isNot(first));
      expect(File(first).existsSync(), isFalse);
      expect(File(second).existsSync(), isTrue);
    });
  });

  group('голосовая заметка', () {
    File recording(String name) =>
        File('${root.path}/$name.m4a')..writeAsBytesSync(List.filled(64, 1));

    test(
      'запись в очереди, когда Future кончился: файл диктофона можно стереть',
      () async {
        final server = _Server()..offline = true;
        final outbox = (await registry(server)).forInspection(1);
        final store = await openStore(server, outbox);
        final file = recording('note');

        await store.uploadAudioNote(hood, file.path, 12);
        // так делает редактор сразу после сохранения
        file.deleteSync();

        final op = outbox.pending.whereType<SetAudioOp>().single;
        expect(File(op.path).existsSync(), isTrue);
        expect(store.panelById(hood).audioNoteSeconds, 12);

        server.offline = false;
        await outbox.flush();
        expect(server.calls, ['audio $hood']);
        expect(store.pendingCount, 0);
        expect(store.panelById(hood).audioNoteUrl, startsWith('http'));
      },
    );

    test('сеть не ждём: Future кончается, пока отправка идёт', () async {
      final server = _Server();
      final outbox = (await registry(server)).forInspection(1);
      final store = await openStore(server, outbox);
      final gate = Completer<void>();
      server.audioGate = gate.future;

      await store.uploadAudioNote(hood, recording('slow').path, 5);
      expect(store.pendingCount, 1, reason: 'запрос ещё на сервере');

      gate.complete();
      await outbox.flush();
      expect(store.pendingCount, 0);
    });

    test(
      'файл не скопировался — исключение, прежняя заметка на месте',
      () async {
        final server = _Server()..offline = true;
        final outbox = (await registry(server)).forInspection(1);
        final store = await openStore(server, outbox);
        await store.uploadAudioNote(hood, recording('first').path, 8);

        await expectLater(
          store.uploadAudioNote(hood, '${root.path}/нет.m4a', 3),
          throwsA(isA<FileSystemException>()),
        );

        expect(outbox.pending.whereType<SetAudioOp>().single.seconds, 8);
        expect(store.panelById(hood).audioNoteSeconds, 8);
      },
    );

    test('ответ сервера без промежутка: заметка не пропадает', () async {
      final server = _Server();
      final outbox = (await registry(server)).forInspection(1);
      final store = await openStore(server, outbox);
      final seen = <int?>[];
      store.addListener(
        () => seen.add(store.panelById(hood).audioNoteSeconds),
      );

      await store.uploadAudioNote(hood, recording('live').path, 9);
      await outbox.flush();

      expect(store.panelById(hood).audioNoteUrl, startsWith('http'));
      expect(seen, isNotEmpty);
      expect(seen, everyElement(9));
    });
  });

  test(
    'отказ сервера: действие снято, деталь перечитана, причина — снекбару',
    () async {
      final server = _Server()..rejectConditions = true;
      final outbox = (await registry(server)).forInspection(1);
      final store = await openStore(server, outbox);
      final messages = <String>[];
      store.rejections.listen(messages.add);

      await store.applyCondition(hood, PanelCondition.good);
      await pumpEventQueue();

      expect(store.pendingCount, 0);
      expect(store.panelById(hood).condition, isNull);
      expect(messages, ['Не сохранилось: Капот — Отчёт уже у заказчика']);
    },
  );

  test(
    'не принята новая редакция (428): очередь на паузе, фото не потеряно',
    () async {
      final server = _Server()..legalRequired = true;
      final outbox = (await registry(server)).forInspection(1);
      final store = await openStore(server, outbox);
      final messages = <String>[];
      store.rejections.listen(messages.add);

      await store.uploadPhoto(fender, photoFile('l').path);
      await pumpEventQueue();

      expect(outbox.state, OutboxState.paused);
      expect(store.pendingCount, 1);
      expect(messages, isEmpty, reason: '428 — не отказ');

      // «Принимаю» — main.dart зовёт flushAll
      server.legalRequired = false;
      await outbox.flush();

      expect(server.calls, ['photo $fender']);
      expect(store.pendingCount, 0);
      expect(store.panelById(fender).photos, hasLength(1));
    },
  );

  test('очередь переживает перезапуск и уходит после входа', () async {
    final server = _Server();
    final store = await openStore(
      server,
      (await registry(server)).forInspection(1),
    );
    server.offline = true;
    await store.applyCondition(hood, PanelCondition.good);
    await store.uploadPhoto(hood, photoFile('d').path);

    // приложение убито; новый запуск — новый реестр с той же папкой
    server.offline = false;
    final after = await registry(server);
    await after.resumeAll();
    await after.forInspection(1).flush();

    expect(server.calls, ['condition $hood good', 'photo $hood']);
    expect(after.forInspection(1).pendingCount, 0);
    final queues = Directory('${root.path}/inspection_outbox');
    expect(
      queues.existsSync() ? queues.listSync() : const [],
      isEmpty,
      reason: 'долг погашен: ни очереди, ни её файлов',
    );
  });

  test('чужую очередь (вошёл другой) не отправляет', () async {
    final server = _Server();
    final store = await openStore(
      server,
      (await registry(server)).forInspection(1),
    );
    server.offline = true;
    await store.applyCondition(hood, PanelCondition.good);
    server.offline = false;

    final other = await registry(server, user: 99);
    await other.resumeAll();
    await other.forInspection(1).flush();

    expect(server.calls, isEmpty);
    expect(other.forInspection(1).state, OutboxState.paused);
    expect(other.forInspection(1).pendingCount, 1);
  });

  test(
    'открыт из копии: первый ответ сервера возвращает свежий осмотр',
    () async {
      final server = _Server()..fromCopy = true;
      final store = await openStore(
        server,
        (await registry(server)).forInspection(1),
      );
      expect(store.isOffline, isTrue);

      server.fromCopy = false;
      await store.applyCondition(hood, PanelCondition.good);
      await pumpEventQueue();

      expect(store.isOffline, isFalse);
    },
  );

  test('applyPending не трогает подтверждённые детали', () {
    final confirmed = [
      InspectionPanel(
        id: hood,
        name: 'Капот',
        zone: 'Перед',
        status: PanelStatus.none,
        missing: {InspectionPanel.missingCondition},
      ),
    ];
    final shown = applyPending(confirmed, const [
      SetConditionOp(
        id: 1,
        panelId: hood,
        condition: PanelCondition.needsRepair,
      ),
    ]);

    expect(shown.single.status, PanelStatus.defect);
    expect(shown.single.missing, {
      InspectionPanel.missingPhoto,
      InspectionPanel.missingDefect,
    });
    expect(confirmed.single.condition, isNull);
    expect(confirmed.single.missing, {InspectionPanel.missingCondition});
  });

  group('копия осмотра', () {
    setUp(() {
      InspectionCache.debugRoot = root;
      InspectionCache.debugReset();
    });
    tearDown(() {
      InspectionCache.debugRoot = null;
      InspectionCache.debugReset();
    });

    Map<String, dynamic> panelJson(String condition) => {
      'id': hood,
      'name': 'Капот',
      'zone': 'Перед',
      'status': 'ok',
      'condition': condition,
      'defects': <dynamic>[],
      'photo_count': 0,
      'max_photos': 5,
      'photos': <dynamic>[],
      'missing': <dynamic>[],
    };

    final inspection = {
      'data': {
        'car': {
          'brand': 'Kia',
          'model': 'Rio',
          'year': 2020,
          'vin_masked': '··· 1234',
        },
        'panels': [panelJson('good')],
      },
    };

    AuthService auth() => AuthService()
      ..debugSetToken('t')
      ..debugSetUser(const CurrentUser(id: 7, name: 'И', email: 'i@e.ru'));

    Future<T> net<T>(Future<T> Function() body, {required bool online}) =>
        http.runWithClient(
          body,
          () => MockClient((r) async {
            if (!online) throw http.ClientException('no network');
            if (r.url.path.endsWith('/panels/$hood')) {
              return http.Response(
                jsonEncode({'data': panelJson('needs_repair')}),
                200,
                headers: {'content-type': 'application/json; charset=utf-8'},
              );
            }
            return http.Response(
              jsonEncode(inspection),
              200,
              headers: {'content-type': 'application/json; charset=utf-8'},
            );
          }),
        );

    test(
      'без сети осмотр открывается из копии, ответы мутаций её правят',
      () async {
        final repo = ApiInspectionRepository(
          ApiClient(auth()),
          inspectionId: 5,
        );

        final fresh = await net(repo.fetchInspection, online: true);
        expect(fresh.offline, isFalse);

        await net(
          () => repo.updateCondition(hood, PanelCondition.needsRepair),
          online: true,
        );

        final cached = await net(repo.fetchInspection, online: false);
        expect(cached.offline, isTrue);
        expect(cached.car.model, 'Rio');
        expect(cached.panels.single.condition, PanelCondition.needsRepair);
      },
    );

    test('без сети и без копии — ошибка, как раньше', () async {
      final repo = ApiInspectionRepository(ApiClient(auth()), inspectionId: 6);

      await expectLater(
        net(repo.fetchInspection, online: false),
        throwsA(isA<http.ClientException>()),
      );
    });
  });
}
