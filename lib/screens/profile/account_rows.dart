import 'package:flutter/material.dart';

import '../../data/auth_service.dart';
import '../../data/profile_repository.dart';
import '../../models/order.dart';
import '../../state/order_store.dart';
import '../../widgets/change_phone_sheet.dart';
import '../../widgets/payout_sheet.dart';
import '../../widgets/phone_input.dart';
import '../blocked_users_screen.dart';
import '../new_inspection_screen.dart';
import '../payments_screen.dart';
import '../vin_report_screen.dart';
import 'settings_row.dart';

/// Данные аккаунта: номер телефона, реквизиты для выплат, купленные отчёты,
/// платежи с чеками.
class ProfileAccountRows extends StatelessWidget {
  const ProfileAccountRows({
    super.key,
    required this.auth,
    required this.profile,
    required this.store,
    required this.onMyOrders,
  });

  final AuthService auth;
  final ProfileRepository profile;
  final OrderStore store;

  /// После заказа осмотра из «Купленных отчётов» — в «Мои заказы».
  final VoidCallback onMyOrders;

  /// «Заказать осмотр» с пустых «Купленных отчётов»: отчёт по VIN
  /// предлагает форма осмотра. Заказ создан — закрываем отчёты и ведём в
  /// «Мои заказы», как после формы с витрины.
  Future<void> _orderInspection(NavigatorState navigator) async {
    final created = await navigator.push<Order>(
      MaterialPageRoute(
        builder: (_) => NewInspectionScreen(store: store, auth: auth),
      ),
    );
    if (created == null || !navigator.mounted) return;
    navigator.pop();
    onMyOrders();
  }

  @override
  Widget build(BuildContext context) {
    final user = auth.user;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // телефон — логин, поэтому смена через код на новый номер
        SettingsRow(
          icon: Icons.phone_outlined,
          label: 'Номер телефона',
          trailing: SettingsValue(
            user?.phone != null ? formatPhone(user!.phone!) : 'не указан',
          ),
          onTap: user == null
              ? null
              : () => showChangePhoneSheet(
                  context,
                  currentPhone: user.phone,
                  onRequest: profile.requestPhoneChange,
                  onConfirm: profile.confirmPhoneChange,
                ),
        ),

        // разовый осмотр оплачивается напрямую исполнителю;
        // при первом отклике реквизиты спросит и форма отклика
        SettingsRow(
          icon: Icons.account_balance_wallet_outlined,
          label: 'Реквизиты для выплат',
          trailing: SettingsValue(user?.payout?.shortLabel ?? 'не указаны'),
          onTap: () => showPayoutSheet(
            context,
            initial: user?.payout,
            onSave: profile.updatePayout,
          ),
        ),

        // готовые отчёты по VIN, купленные при заказе осмотра
        SettingsRow(
          icon: Icons.fact_check_outlined,
          label: 'Купленные отчёты',
          trailing: const SettingsChevron(),
          onTap: () {
            final navigator = Navigator.of(context);
            final screen = VinReportsScreen(
              repository: store.vinReports,
              auth: auth,
              onOrderInspection: () => _orderInspection(navigator),
            );
            navigator.push(MaterialPageRoute(builder: (_) => screen));
          },
        ),

        // оплаты размещения и отчётов — с чеками об оплате
        SettingsRow(
          icon: Icons.receipt_long_outlined,
          label: 'Платежи и чеки',
          trailing: const SettingsChevron(),
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => PaymentsScreen(repository: store.payments),
            ),
          ),
        ),
        SettingsRow(
          icon: Icons.block_outlined,
          label: 'Заблокированные',
          trailing: const SettingsChevron(),
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => BlockedUsersScreen(repository: store.safety),
            ),
          ),
        ),
      ],
    );
  }
}
