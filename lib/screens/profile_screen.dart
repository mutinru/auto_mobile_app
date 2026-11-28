import 'package:flutter/material.dart';

import '../data/auth_service.dart';
import '../data/profile_repository.dart';
import '../state/order_store.dart';
import '../state/verification_status.dart';
import '../widgets/account_confirm.dart';
import '../widgets/api_error.dart';
import '../widgets/app_ui.dart';
import 'profile/account_rows.dart';
import 'profile/app_rows.dart';
import 'profile/profile_head.dart';
import 'profile/roles_section.dart';
import 'settings_screen.dart';

/// Экран 03 из car-marketplace-experiment.html — «профиль · две роли».
/// Точка входа после логина: аккаунт один, роли не выбираются, доступ к
/// выполнению заказов открывается верификацией — если сервер её требует.
class ProfileScreen extends StatefulWidget {
  const ProfileScreen({
    super.key,
    required this.auth,
    required this.store,
    required this.verification,
    required this.onMyOrders,
    required this.onNearbyOrders,
    required this.onLogout,
    required this.onDeleteAccount,
  });

  final AuthService auth;

  final OrderStore store;

  /// Статус верификации на всю сессию — общий с «Заказами рядом».
  final VerificationStatus verification;

  /// Переход в разделы. Они подменяют профиль, а не ложатся поверх —
  /// навигацией разделов управляет main.dart.
  final VoidCallback onMyOrders;
  final VoidCallback onNearbyOrders;

  /// Сессия уже стёрта — корень приложения возвращает к вопросу о намерении.
  final Future<void> Function() onLogout;

  /// Удалить аккаунт (DELETE /me). Ошибку — идут заказы, нет сети —
  /// пробрасывает: её показывает профиль, пользователь остаётся вошедшим.
  final Future<void> Function() onDeleteAccount;

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  late final _profile = ProfileRepository.of(widget.auth);

  /// Идёт удаление аккаунта — строка не нажимается второй раз.
  bool _deleting = false;

  @override
  void initState() {
    super.initState();
    widget.store.loadMyOrders();
    widget.store.loadAssignedOrders();
    // рейтинг мог измениться с прошлого входа
    widget.auth.refreshUser();
    // без сводки считаем верификацию необязательной и пункт про неё не
    // показываем — сервер всё равно проверит отклик сам
    widget.verification.ensureLoaded();
  }

  /// Выход — с подтверждением: строка стоит в конце списка.
  Future<void> _confirmLogout() async {
    if (await confirmLogout(context)) await widget.onLogout();
  }

  /// Удаление аккаунта — с подтверждением ([confirmDeleteAccount]).
  Future<void> _confirmDeleteAccount() async {
    final ok = await confirmDeleteAccount(
      context,
      paidAccess: widget.auth.user?.executorAccess?.hasPaidAccess ?? false,
    );
    if (!ok || !mounted) return;

    setState(() => _deleting = true);
    try {
      await widget.onDeleteAccount();
    } catch (e) {
      if (mounted) showApiError(context, e);
    } finally {
      if (mounted) setState(() => _deleting = false);
    }
  }

  void _openSettings() {
    if (widget.auth.user == null) return;
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => SettingsScreen(
          auth: widget.auth,
          cities: widget.store.cities,
          locator: widget.store.locator,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([
        widget.auth,
        widget.store,
        widget.verification,
      ]),
      builder: (context, _) => Scaffold(
        body: SafeArea(
          child: Column(
            children: [
              DetailHead(
                title: 'Профиль',
                eyebrow: 'аккаунт',
                // профиль открывается с витрины — без этого с него
                // некуда вернуться
                onBack: backIfCanPop(context),
                trailing: SquareIconButton(
                  icon: Icons.settings_outlined,
                  onTap: _openSettings,
                ),
              ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(22, 4, 22, 18),
                  children: [
                    ProfileHead(user: widget.auth.user, profile: _profile),
                    const SizedBox(height: 14),
                    ProfileRolesSection(
                      auth: widget.auth,
                      store: widget.store,
                      verification: widget.verification,
                      onMyOrders: widget.onMyOrders,
                      onNearbyOrders: widget.onNearbyOrders,
                    ),
                    const SizedBox(height: 10),
                    ProfileAccountRows(
                      auth: widget.auth,
                      profile: _profile,
                      store: widget.store,
                      onMyOrders: widget.onMyOrders,
                    ),
                    ProfileAppRows(
                      auth: widget.auth,
                      deleting: _deleting,
                      onLogout: _confirmLogout,
                      onDeleteAccount: _confirmDeleteAccount,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
