import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../config/support_config.dart';
import '../data/app_build.dart';
import '../data/play_update.dart';
import '../state/app_update.dart';
import '../theme/app_colors.dart';
import '../widgets/app_ui.dart';

/// Пакет магазина-установщика Google Play.
const googlePlayInstaller = 'com.android.vending';

/// Страница приложения в Google Play.
Uri playPage(String packageName) =>
    Uri.https('play.google.com', '/store/apps/details', {'id': packageName});

/// «Обновите приложение» (ревью №11): встаёт вместо всего приложения, когда
/// сервер сказал, что сборка устарела ([AppUpdate]). Ни «Назад», ни
/// навигации — только обновиться или написать в поддержку.
///
/// Поставили из Google Play — окно обновления Play ([PlayUpdate], immediate)
/// открывается само; закрыли его — «Обновить» откроет снова. Play ещё не
/// видит новую сборку (кеш магазина, раскатка не на 100%) — «Обновить» ведёт
/// на страницу приложения. Поставили не из Play (APK вручную) — только
/// страница; на iOS страницы в App Store ещё нет — без кнопки.
class UpdateRequiredScreen extends StatefulWidget {
  const UpdateRequiredScreen({
    super.key,
    this.appBuild,
    this.android,
    this.playUpdate,
  });

  /// Сборка; null — [AppBuild.info].
  final AppBuildInfo? appBuild;

  /// Платформа для тестов; null — настоящая.
  final bool? android;

  /// Обновление из Play; null — [PluginPlayUpdate].
  final PlayUpdate? playUpdate;

  @override
  State<UpdateRequiredScreen> createState() => _UpdateRequiredScreenState();
}

class _UpdateRequiredScreenState extends State<UpdateRequiredScreen>
    with WidgetsBindingObserver {
  late final AppBuildInfo? _info = widget.appBuild ?? AppBuild.info;
  late final PlayUpdate _play = widget.playUpdate ?? const PluginPlayUpdate();
  late final bool _android = widget.android ?? (!kIsWeb && Platform.isAndroid);

  /// Поставлено из Google Play — можно обновить поверх приложения.
  late final bool _fromPlay =
      _android && _info?.installerStore == googlePlayInstaller;

  /// Идёт проверка или окно обновления Play: кнопка ждёт, чтобы двойное
  /// нажатие не запустило обновление дважды.
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    if (_fromPlay) {
      WidgetsBinding.instance.addObserver(this);
      _updateInPlay(openPageIfNone: false);
    }
  }

  @override
  void dispose() {
    if (_fromPlay) WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// Свернули приложение посреди обновления — Google велит продолжить его
  /// при возврате, иначе человек застрянет на этом экране.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && !_busy) {
      _updateInPlay(openPageIfNone: false, onlyInProgress: true);
    }
  }

  /// Спросить Play и, если обновление есть, открыть его окно. Play
  /// обновления не видит — по нажатию кнопки ведём на страницу приложения.
  Future<void> _updateInPlay({
    required bool openPageIfNone,
    bool onlyInProgress = false,
  }) async {
    if (_busy) return;
    setState(() => _busy = true);
    var openPage = false;
    try {
      final state = await _play.check();
      final start = onlyInProgress
          ? state == PlayUpdateState.inProgress
          : state != PlayUpdateState.none;
      if (start) {
        final outcome = await _play.startImmediate();
        openPage = openPageIfNone && outcome == PlayUpdateOutcome.failed;
      } else {
        openPage = openPageIfNone;
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (openPage && mounted) await _openPlayPage();
  }

  Future<void> _openPlayPage() => _open(playPage(_info!.packageName));

  Future<void> _open(Uri uri) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    var ok = false;
    try {
      ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      ok = false;
    }
    if (!ok) {
      messenger?.showSnackBar(
        const SnackBar(content: Text('Не удалось открыть ссылку')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final canUpdate = _android && _info != null;

    return PopScope(
      canPop: false,
      child: Scaffold(
        backgroundColor: c.bg0,
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 20),
            child: Column(
              children: [
                const Spacer(),
                Icon(Icons.system_update_rounded, size: 56, color: c.text2),
                const SizedBox(height: 18),
                Text(
                  'Обновите приложение',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                    color: c.text1,
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  canUpdate
                      ? 'Эта версия больше не поддерживается. Новая — уже '
                            'в Google Play, заказы и отчёты сохранятся.'
                      : 'Эта версия больше не поддерживается. Установите '
                            'новую из магазина приложений.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 14, height: 1.4, color: c.text2),
                ),
                const Spacer(),
                if (canUpdate) ...[
                  CtaPrimary(
                    label: _fromPlay ? 'Обновить' : 'Обновить в Google Play',
                    icon: Icons.download_rounded,
                    loading: _busy,
                    onPressed: _fromPlay
                        ? () => _updateInPlay(openPageIfNone: true)
                        : _openPlayPage,
                  ),
                  const SizedBox(height: 10),
                ],
                CtaGhost(
                  label: 'Написать в поддержку',
                  onPressed: () => _open(SupportConfig.telegramUri),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Над навигатором (`MaterialApp.builder`): сборка устарела — вместо всего
/// приложения [UpdateRequiredScreen], ни «Назад», ни пуш его не обойдут.
class UpdateGate extends StatelessWidget {
  const UpdateGate({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: AppUpdate.required,
    builder: (_, required, _) =>
        required ? const UpdateRequiredScreen() : child,
  );
}
