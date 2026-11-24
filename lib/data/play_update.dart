import 'package:flutter/foundation.dart';
import 'package:in_app_update/in_app_update.dart';

/// Что Google Play знает об обновлении этого приложения.
enum PlayUpdateState {
  /// Есть сборка новее, и её можно поставить поверх приложения (immediate).
  available,

  /// Обновление уже запускали, и оно не доустановилось (свернули
  /// приложение) — Google велит продолжить его.
  inProgress,

  /// Обновления нет, Play ещё не узнал о новой сборке (кеш магазина,
  /// раскатка не на 100%) или приложение поставлено не из Play.
  none,
}

/// Чем кончилось окно обновления Google Play.
enum PlayUpdateOutcome {
  /// Обновление принято; обычно процесс к этому моменту уже перезапущен.
  done,

  /// Пользователь закрыл окно.
  denied,

  /// Play не смог обновить.
  failed,
}

/// Обновление из Google Play поверх приложения (In-App Updates, режим
/// immediate). Решение «обновляться обязательно» принимает сервер
/// (`min_build`, 426 — [AppUpdate]); Play только доставляет сборку.
/// Работает только у поставленных из Play: остальным [check] отдаёт
/// [PlayUpdateState.none].
abstract class PlayUpdate {
  const PlayUpdate();

  Future<PlayUpdateState> check();

  Future<PlayUpdateOutcome> startImmediate();
}

/// [PlayUpdate] на плагине `in_app_update`. Сбой плагина (приложение не
/// из Play, Play API недоступен) экран не роняет: проверка — «нет
/// обновления», запуск — [PlayUpdateOutcome.failed].
class PluginPlayUpdate extends PlayUpdate {
  const PluginPlayUpdate();

  @override
  Future<PlayUpdateState> check() async {
    try {
      final info = await InAppUpdate.checkForUpdate();
      return switch (info.updateAvailability) {
        UpdateAvailability.developerTriggeredUpdateInProgress =>
          PlayUpdateState.inProgress,
        UpdateAvailability.updateAvailable when info.immediateUpdateAllowed =>
          PlayUpdateState.available,
        _ => PlayUpdateState.none,
      };
    } catch (e) {
      debugPrint('Проверка обновления в Google Play не удалась: $e');
      return PlayUpdateState.none;
    }
  }

  @override
  Future<PlayUpdateOutcome> startImmediate() async {
    try {
      return switch (await InAppUpdate.performImmediateUpdate()) {
        AppUpdateResult.success => PlayUpdateOutcome.done,
        AppUpdateResult.userDeniedUpdate => PlayUpdateOutcome.denied,
        AppUpdateResult.inAppUpdateFailed => PlayUpdateOutcome.failed,
      };
    } catch (e) {
      debugPrint('Обновление из Google Play не запустилось: $e');
      return PlayUpdateOutcome.failed;
    }
  }
}
