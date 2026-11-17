import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/nearby_filter.dart';
import '../models/order_kind.dart';
import '../util/money.dart';
import 'nearby_filter_store.dart';
import 'order_store.dart';

/// Запрос ленты «Заказы рядом» (ревью №16): фильтр шторки, «Мало откликов»,
/// точка устройства для «Ближе ко мне» и расстояния. Фильтрует и листает
/// сервер — контроллер лишь решает, когда и с чем звать
/// `OrderStore.loadAvailableOrders`. Шторки, отклик и переходы — у экрана.
///
/// Первый запрос — только когда фильтр готов ([NearbyFilterStore.prepare]:
/// город по GPS не дольше 5 с), и пока стор ждёт GPS (в том числе после
/// «Сбросить»), запросов нет: лента уходит одним запросом с итоговым
/// фильтром.
///
/// Экран создаёт контроллер в `initState` и зовёт [start], закрывает —
/// [dispose].
class NearbyFeedController extends ChangeNotifier {
  /// [filters] — стор фильтров сессии; null — свой, без города по GPS
  /// (закрывается вместе с контроллером).
  NearbyFeedController(this.store, {NearbyFilterStore? filters})
    : filters = filters ?? NearbyFilterStore(),
      _ownsFilters = filters == null;

  final OrderStore store;
  final NearbyFilterStore filters;
  final bool _ownsFilters;

  (double, double)? _here;
  bool _nearUnavailable = false;

  /// Параметры последнего запроса ленты: стор фильтров уведомляет и без
  /// смены фильтра (загрузка из хранилища, город по GPS) — лишний запрос
  /// не шлём.
  String? _lastQuery;

  /// Номер последнего [reload]: пока он ждал геопозицию, мог начаться
  /// следующий — устаревший не шлёт запрос.
  int _reloadToken = 0;

  bool _disposed = false;

  /// Только заказы с малым числом откликов — живёт в сторе фильтров.
  bool get fewResponsesOnly => filters.fewResponses;

  /// Фильтр ещё не готов к запросу (ждём город по GPS) — экран рисует
  /// спиннер, а не «заказов нет».
  bool get isPreparing => !filters.isPrepared || filters.isWaitingGps;

  /// Точка устройства для «· 8 км»; null — без геопозиции, только город.
  (double, double)? get here => _here;

  /// «Ближе ко мне», а геопозиции нет — лента пришла «новыми», об этом
  /// строка над списком.
  bool get nearUnavailable => _nearUnavailable;

  /// Подписка на фильтры, первая страница и точка устройства. Первую
  /// страницу запрашивает уведомление [NearbyFilterStore.prepare]; стор уже
  /// готов (экран открыт повторно) — сразу.
  void start() {
    filters.addListener(reload);
    if (filters.isPrepared) {
      reload();
    } else {
      unawaited(filters.prepare());
    }
    locate();
  }

  /// Фильтрует и листает сервер: сменился фильтр — первая страница заново.
  /// «Ближе ко мне» — с точкой устройства: удачу локатор кеширует, ждём её
  /// только в первый раз.
  Future<void> reload() async {
    // итоговый фильтр придёт уведомлением стора — тогда и запрос
    if (isPreparing) return;
    final token = ++_reloadToken;
    var filter = filters.filter;
    final nearest = filter.sort == NearbySort.nearest;
    if (nearest) {
      final here = _here ?? await store.locator?.position();
      if (_disposed || token != _reloadToken) return;
      if (here != null) _here = here;
      filter = filter.copyWith(near: () => here);
    }
    final unavailable = nearest && filter.near == null;
    if (unavailable != _nearUnavailable) {
      _nearUnavailable = unavailable;
      notifyListeners();
    }
    final few = filters.fewResponses;
    final query = filter.toQuery(fewResponses: few);
    if (query == _lastQuery) return;
    _lastQuery = query;
    store.loadAvailableOrders(filter: filter, fewResponses: few);
  }

  /// Запрос уйдёт по уведомлению стора фильтров.
  void setFewResponses(bool value) => filters.setFewResponses(value);

  Future<void> locate() async {
    final here = await store.locator?.position();
    if (here == null || _disposed) return;
    _here = here;
    notifyListeners();
  }

  /// Город по GPS, если ленту опустошил только он, — тогда пустая лента
  /// объясняется городом и предлагает все города, а не «сбросить фильтры».
  String? get onlyAutoCity {
    final f = filters.filter;
    if (!filters.isAutoCity || filters.fewResponses) return null;
    if (f.cities.length != 1 || f.activeCount != 1) return null;
    return f.cities.first;
  }

  /// Снять всё, кроме сортировки, город — по GPS ([NearbyFilterStore.reset]):
  /// запрос уйдёт один, когда город определится (не дольше 5 с).
  void resetFilters() => unawaited(filters.reset());

  /// Показать все города: снять город фильтра.
  void showAllCities() =>
      filters.set(filters.filter.copyWith(cities: const {}));

  /// Включённые фильтры шторки — чипами с крестиком под шапкой, чтобы было
  /// видно, почему список короткий. Вторая часть — фильтр без этого чипа.
  List<(String, NearbyFilter)> activeChips() {
    final f = filters.filter;
    return [
      if (f.kind != null)
        (
          f.kind!.isInspection ? 'Осмотр' : 'Подбор',
          f.copyWith(kind: () => null),
        ),
      for (final city in f.cities)
        (city, f.copyWith(cities: {...f.cities}..remove(city))),
      if (f.when != NearbyWhen.any)
        (f.when.label, f.copyWith(when: NearbyWhen.any)),
      if (f.minPrice != null)
        ('от ${money(f.minPrice!)} ₽', f.copyWith(minPrice: () => null)),
      for (final brand in f.brands)
        (brand, f.copyWith(brands: {...f.brands}..remove(brand))),
    ];
  }

  @override
  void dispose() {
    _disposed = true;
    filters.removeListener(reload);
    if (_ownsFilters) filters.dispose();
    super.dispose();
  }
}
