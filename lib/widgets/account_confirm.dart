import 'package:flutter/material.dart';

import '../theme/app_colors.dart';

/// Подтверждения выхода и удаления аккаунта — общие для профиля и экрана
/// «Условия изменились»: тексты пересказывают правила сервера, расходиться
/// им нельзя.

/// Подтверждение опасного действия: «Отмена» или [action] цветом дефекта.
Future<bool> confirmDanger(
  BuildContext context, {
  required String title,
  required String text,
  required String action,
}) async {
  final c = context.colors;
  final ok = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      backgroundColor: c.bg1,
      title: Text(title, style: TextStyle(color: c.text1, fontSize: 17)),
      content: Text(text, style: TextStyle(color: c.text2, fontSize: 13.5)),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: Text('Отмена', style: TextStyle(color: c.text2)),
        ),
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(true),
          child: Text(
            action,
            style: TextStyle(color: c.defectText, fontWeight: FontWeight.w600),
          ),
        ),
      ],
    ),
  );
  return ok == true;
}

/// Выход — с подтверждением: задеть строку случайно легко.
Future<bool> confirmLogout(BuildContext context) => confirmDanger(
  context,
  title: 'Выйти из аккаунта?',
  text: 'Чтобы вернуться, понадобится код из Telegram или звонка.',
  action: 'Выйти',
);

/// Удаление аккаунта — необратимо. Google Play требует эту кнопку в
/// приложении; что удаляется — решает сервер (AccountDeletion), текст
/// пересказывает его правило.
///
/// [paidAccess] — идёт подписка или есть заказы в пакете: доступ пропадёт
/// вместе с аккаунтом, оплаченный остаток сервер возвращает сам
/// (`EntitlementRefund::refundAll`, оферта п. 4.5.11).
Future<bool> confirmDeleteAccount(
  BuildContext context, {
  bool paidAccess = false,
}) => confirmDanger(
  context,
  title: 'Удалить аккаунт?',
  text:
      'Имя, телефон, фото и реквизиты будут удалены без возможности '
      'восстановления. Завершённые заказы, отчёты и отзывы останутся '
      'без вашего имени. Открытые заказы без исполнителя отменятся.'
      '${paidAccess ? '\n\nОплаченный доступ к заказам прекратится, неиспользованный остаток '
                'вернётся на карту автоматически: подписка — по дням, пакет — по заказам.' : ''}',
  action: 'Удалить',
);
