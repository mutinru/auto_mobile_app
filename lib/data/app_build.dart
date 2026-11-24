import 'package:flutter/foundation.dart';
import 'package:package_info_plus/package_info_plus.dart';

/// Сборка, в которой работает приложение: номер (`versionCode` /
/// `CFBundleVersion`, задаёт `make` через `--build-number`), пакет и
/// магазин, из которого её поставили. Читается один раз в `main` до
/// первого кадра ([load]); без плагина (тесты) или при сбое номер
/// неизвестен, и проверка обновления молчит.
abstract final class AppBuild {
  static AppBuildInfo? _info;

  /// Номер сборки; null — неизвестен.
  static int? get number => _info?.number;

  static AppBuildInfo? get info => _info;

  static Future<void> load() async {
    try {
      final p = await PackageInfo.fromPlatform();
      _info = AppBuildInfo(
        number: int.tryParse(p.buildNumber),
        version: p.version,
        packageName: p.packageName,
        installerStore: p.installerStore,
      );
    } catch (_) {
      _info = null;
    }
  }

  @visibleForTesting
  static set debugInfo(AppBuildInfo? info) => _info = info;
}

@immutable
class AppBuildInfo {
  const AppBuildInfo({
    required this.number,
    required this.packageName,
    this.version,
    this.installerStore,
  });

  final int? number;

  /// Название версии (`versionName`, «1.0.0» из `pubspec.yaml`). Сборки
  /// различает не оно, а [number].
  final String? version;
  final String packageName;

  /// Пакет магазина-установщика: `com.android.vending` — Google Play,
  /// `ru.vk.store` — RuStore; null — поставили APK вручную или iOS.
  final String? installerStore;

  /// «Версия 1.0.0 (412)» — внизу профиля, чтобы человек мог назвать сборку
  /// поддержке; в скобках [number], его сервер сравнивает с `min_build`.
  /// Ничего не известно — null.
  String? get label {
    final name = version?.isNotEmpty == true ? version : null;
    if (name == null && number == null) return null;
    return [
      'Версия',
      ?name,
      if (number != null) '($number)',
    ].join(' ');
  }
}
