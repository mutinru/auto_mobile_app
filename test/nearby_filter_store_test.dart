import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

import 'package:auto_podbor_mobile/data/city_repository.dart';
import 'package:auto_podbor_mobile/data/location_service.dart';
import 'package:auto_podbor_mobile/models/city.dart';
import 'package:auto_podbor_mobile/models/nearby_filter.dart';
import 'package:auto_podbor_mobile/models/order_kind.dart';
import 'package:auto_podbor_mobile/state/city_locator.dart';
import 'package:auto_podbor_mobile/state/nearby_filter_store.dart';

/// GPS без плагина: [point] — что «вернул GPS», [gate] — придержать ответ.
class _Location implements LocationService {
  _Location(this.point, {this.granted = true});

  /// Не final: GPS может ответить со второй попытки.
  (double, double)? point;
  final bool granted;
  Completer<void>? gate;
  int calls = 0;

  @override
  Future<bool> isGranted() async => granted;

  @override
  Future<(double, double)?> current() async {
    calls++;
    await gate?.future;
    return point;
  }

  @override
  Future<LocationProblem?> problem() async => null;

  @override
  Future<void> openSettings(LocationProblem problem) async {}
}

/// Ближайший город — всегда Казань.
class _Cities implements CityRepository {
  @override
  Future<City?> nearest(double lat, double lon) async => const City(
    id: 'kazan',
    name: 'Казань',
    region: 'Респ Татарстан',
    lat: 55.79,
    lon: 49.12,
  );

  @override
  Future<List<City>> search(String query) async => const [];
}

/// Ожидание GPS в тестах — миллисекунды, а не 5 секунд.
const _wait = Duration(milliseconds: 50);

/// Фильтры «Заказов рядом» живут сессию и ждут город по GPS перед первой
/// лентой — один запрос, а не «все города, потом свой».
void main() {
  NearbyFilterStore store(_Location location) => NearbyFilterStore(
    locator: CityLocator(_Cities(), location),
    gpsWait: _wait,
  );

  test('prepare: город по GPS в фильтре, готово одним уведомлением', () async {
    final s = store(_Location((55.79, 49.12)));
    final ready = <bool>[];
    s.addListener(() => ready.add(s.isPrepared && !s.isWaitingGps));

    expect(s.isPrepared, isFalse);
    await s.prepare();

    expect(s.filter.cities, {'Казань'});
    expect(s.isAutoCity, isTrue);
    expect(s.gpsCities, {'Казань'});
    // начало ожидания (спиннер) и готовность — фильтр готов только раз
    expect(ready.where((r) => r), hasLength(1));
  });

  test(
    'город от прогрева — без ожидания, GPS второй раз не спрашивается',
    () async {
      final location = _Location((55.79, 49.12));
      final locator = CityLocator(_Cities(), location);
      await locator.warmUp();

      final s = NearbyFilterStore(locator: locator, gpsWait: _wait);
      await s.prepare();
      expect(s.filter.cities, {'Казань'});
      expect(location.calls, 1);
    },
  );

  test(
    'prepare один раз на стор — повторное открытие экрана не ждёт',
    () async {
      final location = _Location((55.79, 49.12));
      final s = store(location);
      await s.prepare();
      await s.prepare();
      expect(location.calls, 1);
    },
  );

  test('GPS не дал точку — все города', () async {
    final s = store(_Location(null));
    await s.prepare();
    expect(s.isPrepared, isTrue);
    expect(s.filter.isEmpty, isTrue);
    expect(s.isAutoCity, isFalse);
  });

  test('без локатора — готово сразу, по всем городам', () async {
    final s = NearbyFilterStore();
    await s.prepare();
    expect(s.isPrepared, isTrue);
    expect(s.filter.cities, isEmpty);
  });

  test('GPS молчит дольше ожидания — все города, поздний город подставится '
      'одним уведомлением', () async {
    final location = _Location((55.79, 49.12))..gate = Completer();
    final s = store(location);
    await s.prepare();
    expect(s.isPrepared, isTrue);
    expect(s.filter.cities, isEmpty);

    var notified = 0;
    s.addListener(() => notified++);
    location.gate!.complete();
    await pumpEventQueue();
    expect(s.filter.cities, {'Казань'});
    expect(s.isAutoCity, isTrue);
    expect(notified, 1);
  });

  test('поздний город не трогает выбранный пользователем', () async {
    final location = _Location((55.79, 49.12))..gate = Completer();
    final s = store(location);
    await s.prepare();
    s.set(const NearbyFilter(cities: {'Москва'}));

    location.gate!.complete();
    await pumpEventQueue();
    expect(s.filter.cities, {'Москва'});
    expect(s.cityChosen, isTrue);
    expect(s.gpsCities, {'Казань'});
  });

  test('«Показать» без смены города — город остаётся автоматическим', () async {
    final s = store(_Location((55.79, 49.12)));
    await s.prepare();
    s.set(s.filter.copyWith(brands: const {'Kia'}));
    expect(s.filter.cities, {'Казань'});
    expect(s.filter.brands, {'Kia'});
    expect(s.isAutoCity, isTrue);
    expect(s.cityChosen, isFalse);
  });

  test(
    'GPS ответил, пока открыта шторка, — город не считается снятым',
    () async {
      final location = _Location(null);
      final s = store(location);
      await s.prepare();
      final opened = s.filter; // шторку открыли без города
      location.point = (55.79, 49.12);
      await s.locate(); // шторка спросила GPS снова — город пришёл
      s.set(opened.copyWith(brands: const {'Kia'}), from: opened);
      expect(s.filter.cities, {'Казань'});
      expect(s.isAutoCity, isTrue);
    },
  );

  test('снятый город — свой выбор, GPS больше не вмешивается', () async {
    final s = store(_Location((55.79, 49.12)));
    await s.prepare();
    s.set(s.filter.copyWith(cities: const {}));
    expect(s.filter.cities, isEmpty);
    expect(s.isAutoCity, isFalse);
    expect(s.cityChosen, isTrue);

    await s.locate();
    expect(s.filter.cities, isEmpty);
  });

  test('GPS не ответил при заходе — locate() пробует снова', () async {
    final location = _Location(null);
    final s = store(location);
    await s.prepare();
    expect(s.filter.cities, isEmpty);

    location.point = (55.79, 49.12);
    expect(await s.locate(), {'Казань'});
    expect(s.filter.cities, {'Казань'});
    expect(s.isAutoCity, isTrue);
  });

  test('locate() при своём городе фильтр не трогает', () async {
    final s = store(_Location((55.79, 49.12)));
    await s.prepare();
    s.set(const NearbyFilter(cities: {'Тула'}));
    expect(await s.locate(), {'Казань'});
    expect(s.filter.cities, {'Тула'});
    expect(s.cityChosen, isTrue);
  });

  group('«Сбросить»', () {
    test(
      'сортировка остаётся, город — по GPS, «Мало откликов» снято',
      () async {
        final s = store(_Location((55.79, 49.12)));
        await s.prepare();
        s.set(
          const NearbyFilter(
            kind: OrderKind.selection,
            cities: {'Тула'},
            when: NearbyWhen.week,
            minPrice: 5000,
            brands: {'Kia'},
            sort: NearbySort.priceDesc,
          ),
        );
        s.setFewResponses(true);

        await s.reset();

        expect(s.filter.sort, NearbySort.priceDesc);
        expect(s.filter.cities, {'Казань'});
        expect(s.filter.activeCount, 1); // только город
        expect(s.fewResponses, isFalse);
        expect(s.cityChosen, isFalse);
        expect(s.isAutoCity, isTrue);
      },
    );

    test('город известен — одно уведомление', () async {
      final s = store(_Location((55.79, 49.12)));
      await s.prepare();
      s.set(const NearbyFilter(cities: {'Тула'}));
      var notified = 0;
      s.addListener(() => notified++);
      await s.reset();
      expect(notified, 1);
    });

    test('город не был известен — ждёт GPS, итог одним уведомлением '
        'с городом', () async {
      final location = _Location(null);
      final s = store(location);
      await s.prepare();
      s.set(const NearbyFilter(kind: OrderKind.inspection));

      location.point = (55.79, 49.12);
      final filters = <NearbyFilter>[];
      s.addListener(() {
        if (!s.isWaitingGps) filters.add(s.filter);
      });
      await s.reset();

      expect(filters, hasLength(1));
      expect(filters.single.cities, {'Казань'});
      expect(filters.single.kind, isNull);
    });

    test('GPS не ответил — все города', () async {
      final s = store(_Location(null));
      await s.prepare();
      s.set(const NearbyFilter(cities: {'Тула'}));
      await s.reset();
      expect(s.filter.cities, isEmpty);
      expect(s.cityChosen, isFalse);
    });
  });

  group('CityLocator.warmUp', () {
    test('без разрешения GPS не трогает', () async {
      final location = _Location((55.79, 49.12), granted: false);
      await CityLocator(_Cities(), location).warmUp();
      expect(location.calls, 0);
    });

    test(
      'с разрешением — город готов, detect() не спрашивает GPS снова',
      () async {
        final location = _Location((55.79, 49.12));
        final locator = CityLocator(_Cities(), location);
        await locator.warmUp();
        expect(location.calls, 1);
        expect((await locator.detect())?.name, 'Казань');
        expect(location.calls, 1);
      },
    );
  });
}
