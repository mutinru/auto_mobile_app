import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/nearby_filter.dart';
import 'city_locator.dart';

/// Фильтры, сортировка и «Мало откликов» экрана «Заказы рядом». Один на
/// сессию входа (`OrderSession.nearbyFilters`): переживают закрытие экрана
/// и уход в другой раздел, но не перезапуск приложения и не выход — на
/// устройство не пишутся. После запуска лента снова начинается с города по
/// GPS.
///
/// Первую ленту экран запрашивает только после [prepare]: город по GPS
/// ждём не дольше [gpsWait], чтобы ушёл один запрос — сразу с городом (или
/// по всем городам, если он не определился), а не «все города, потом свой».
/// Город, определённый прогревом при запуске (`CityLocator.warmUp`), берётся
/// без ожидания.
///
/// Пока пользователь сам не выбирал город, в фильтре город по GPS. Он —
/// значение по умолчанию: правки других фильтров его не трогают, а
/// [reset] возвращает к нему. Выбором считается только набор городов,
/// отличный от города по GPS (другой город, снятый чип, «Показать все
/// города»), — тогда GPS в фильтр не вмешивается, пока набор снова не
/// совпадёт с городом по GPS.
class NearbyFilterStore extends ChangeNotifier {
  /// [locator] — город по GPS; без него (виджет-тесты) — все города, и
  /// лента готова сразу. [gpsWait] меняют только тесты.
  NearbyFilterStore({this._locator, this.gpsWait = defaultGpsWait});

  /// Сколько ждать города по GPS перед запросом ленты. Не дождались —
  /// запрос по всем городам; город, пришедший позже, подставится сам
  /// (если пользователь город не выбирал) — вторым запросом.
  static const defaultGpsWait = Duration(seconds: 5);
  final Duration gpsWait;

  final CityLocator? _locator;

  NearbyFilter _filter = const NearbyFilter();
  NearbyFilter get filter => _filter;

  /// Быстрый фильтр «Мало откликов» с экрана — не часть шторки, но живёт
  /// столько же, сколько она.
  bool get fewResponses => _fewResponses;
  bool _fewResponses = false;

  /// Город выбран пользователем — тогда GPS фильтр не трогает.
  bool get cityChosen => _cityChosen;
  bool _cityChosen = false;

  /// Город по GPS, когда он известен (пусто — ещё не определён или GPS не
  /// дал точку). К нему возвращает [reset].
  Set<String> get gpsCities => _gpsCities;
  Set<String> _gpsCities = const {};

  /// Город в фильтре подставлен по GPS, а не выбран пользователем.
  bool get isAutoCity => _autoCity;
  bool _autoCity = false;

  /// [prepare] завершён: фильтр готов к первому запросу ленты.
  bool get isPrepared => _prepared;
  bool _prepared = false;
  Future<void>? _preparing;

  /// Ждём город по GPS ([prepare] или [reset]) — экран рисует спиннер, а
  /// запрос ленты ждёт итогового фильтра.
  bool get isWaitingGps => _waiting > 0;
  int _waiting = 0;

  bool _disposed = false;

  /// Перед первой лентой сессии: город по GPS не дольше [gpsWait]. Один раз
  /// на стор — повторное открытие экрана не ждёт. По завершении — одно
  /// уведомление с готовым фильтром.
  Future<void> prepare() => _preparing ??= _prepare();

  Future<void> _prepare() async {
    final city = await _awaitGpsCity();
    if (_disposed) return;
    if (city != null && !_cityChosen && _filter.cities.isEmpty) {
      _filter = _filter.copyWith(cities: {city});
      _autoCity = true;
    }
    _prepared = true;
    _notify();
  }

  /// Город по GPS для шторки фильтров: при заходе на экран он мог не
  /// определиться (таймаут, нет точки) — открытие шторки пробует снова.
  /// Удачу [CityLocator] кеширует, так что повтор ничего не стоит.
  /// Подставляет город в фильтр, если пользователь город не выбирал.
  /// Возвращает города по GPS; пусто — не определился.
  Future<Set<String>> locate() async {
    final city = await _locator?.detect();
    if (city == null || _disposed) return _gpsCities;
    _gpsCities = {city.name};
    if (!_cityChosen && !setEquals(_filter.cities, _gpsCities)) {
      _filter = _filter.copyWith(cities: _gpsCities);
      _autoCity = true;
      _notify();
    }
    return _gpsCities;
  }

  /// Новый фильтр от пользователя. [from] — фильтр, от которого он
  /// отталкивался (что было в шторке при открытии): изменились ли города,
  /// решаем по нему — пока шторка открыта, GPS мог подставить город, и
  /// без [from] его отсутствие в [next] сочлось бы снятым чипом.
  void set(NearbyFilter next, {NearbyFilter? from}) {
    if (!_cityChosen && setEquals(next.cities, (from ?? _filter).cities)) {
      // город не трогали — остаётся тот, что дал GPS (или пока никакого)
      next = next.copyWith(cities: _filter.cities);
    } else {
      // совпал с городом по GPS — снова умолчание, а не выбор
      _cityChosen = !setEquals(next.cities, _gpsCities);
    }
    _autoCity = !_cityChosen && next.cities.isNotEmpty;
    _filter = next;
    _notify();
  }

  void setFewResponses(bool value) {
    if (value == _fewResponses) return;
    _fewResponses = value;
    _notify();
  }

  /// «Сбросить»: снять все фильтры и «Мало откликов», город — по GPS,
  /// сортировку оставить (она ничего не прячет). Город ещё не известен —
  /// ждём его, как [prepare], и уведомляем один раз итоговым фильтром:
  /// лента уходит одним запросом.
  Future<void> reset() async {
    if (_gpsCities.isEmpty) await _awaitGpsCity();
    if (_disposed) return;
    _fewResponses = false;
    _filter = NearbyFilter(sort: _filter.sort, cities: _gpsCities);
    _cityChosen = false;
    _autoCity = _gpsCities.isNotEmpty;
    _notify();
  }

  /// Город по GPS, но не дольше [gpsWait]. Не дождались — null, а ответ,
  /// пришедший позже, подставляется сам ([_lateCity]). На время ожидания
  /// [isWaitingGps].
  Future<String?> _awaitGpsCity() async {
    final locator = _locator;
    if (locator == null) return null;
    _waiting++;
    _notify();
    try {
      final detection = locator.detect();
      var late = false;
      final city = await detection.timeout(
        gpsWait,
        onTimeout: () {
          late = true;
          return null;
        },
      );
      if (late) {
        unawaited(
          detection.then((c) {
            if (c != null) _lateCity(c.name);
          }),
        );
      }
      if (city != null) _gpsCities = {city.name};
      return city?.name;
    } finally {
      _waiting--;
    }
  }

  /// Город по GPS пришёл после [gpsWait]: лента уже ушла по всем городам.
  /// Подставляем его, только если пользователь город не выбирал и фильтр
  /// по городу пуст, — тогда уйдёт второй запрос.
  void _lateCity(String city) {
    if (_disposed) return;
    _gpsCities = {city};
    if (_cityChosen || _filter.cities.isNotEmpty) return;
    _filter = _filter.copyWith(cities: _gpsCities);
    _autoCity = true;
    _notify();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
