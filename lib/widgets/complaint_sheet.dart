import 'package:flutter/material.dart';

import '../data/safety_repository.dart';
import '../models/complaint.dart';
import '../theme/app_colors.dart';
import 'api_error.dart';
import 'app_sheet.dart';
import 'app_ui.dart';
import 'confirm_sheet.dart';

/// Пожаловаться на пользователя, заказ, отклик, отзыв или отчёт (Google
/// Play, политика UGC). Причины — с сервера не приходят, это зеркало
/// [ComplaintReason]; при «Другое» сервер требует текст. Повтор, пока жалоба
/// открыта, сервер не заводит заново — отдаёт её же, поэтому лист просто
/// закрывается с тем же «отправлено».
Future<void> showComplaintSheet(
  BuildContext context, {
  required SafetyRepository repository,
  required ComplaintSubject subject,
  required int subjectId,
}) async {
  final complaint = await showAppSheet<Complaint>(
    context,
    (context) => ComplaintSheet(
      repository: repository,
      subject: subject,
      subjectId: subjectId,
    ),
  );
  if (complaint == null || !context.mounted) return;
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Text(
        'Жалоба №${complaint.id} отправлена. Когда её рассмотрят, придёт уведомление',
      ),
    ),
  );
}

class ComplaintSheet extends StatefulWidget {
  const ComplaintSheet({
    super.key,
    required this.repository,
    required this.subject,
    required this.subjectId,
  });

  final SafetyRepository repository;
  final ComplaintSubject subject;
  final int subjectId;

  @override
  State<ComplaintSheet> createState() => _ComplaintSheetState();
}

class _ComplaintSheetState extends State<ComplaintSheet> {
  /// Как правило бекенда (ComplaintController::store).
  static const _maxLength = 1000;

  final _controller = TextEditingController();
  ComplaintReason? _reason;
  bool _sending = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _controller.addListener(() => setState(() => _error = null));
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  String get _text => _controller.text.trim();

  bool get _canSend =>
      _reason != null && (_reason != ComplaintReason.other || _text.isNotEmpty);

  Future<void> _send() async {
    setState(() => _sending = true);
    try {
      final complaint = await widget.repository.complain(
        subject: widget.subject,
        subjectId: widget.subjectId,
        reason: _reason!,
        text: _text.isEmpty ? null : _text,
      );
      if (mounted) Navigator.of(context).pop(complaint);
    } catch (e) {
      // лист не закрываем — ввод не теряется
      if (mounted) setState(() => _error = apiErrorText(e));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return SheetFrame(
      title: widget.subject.title,
      subtitle:
          'Модератор проверит жалобу. Кто пожаловался, другой стороне не сообщаем.',
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final reason in ComplaintReason.forSubject(widget.subject))
              AppChip(
                key: ValueKey('complaint-reason-${reason.apiValue}'),
                label: reason.label,
                on: _reason == reason,
                onTap: _sending ? null : () => setState(() => _reason = reason),
              ),
          ],
        ),
        const SizedBox(height: 14),
        FieldBoxInput(
          label: 'Что случилось',
          controller: _controller,
          hint: _reason == ComplaintReason.other
              ? 'Опишите, что не так'
              : 'Подробности — по желанию',
          optional: _reason != ComplaintReason.other,
          maxLines: 4,
          minHeight: 96,
          maxLength: _maxLength,
        ),
        SheetError(_error),
        CtaPrimary(
          label: 'Отправить',
          loading: _sending,
          onPressed: _canSend ? _send : null,
        ),
      ],
    );
  }
}

/// Заблокировать пользователя с подтверждением. true — заблокирован.
/// Блокировка — только на новые заказы и отклики: идущий заказ продолжается.
Future<bool> confirmAndBlockUser(
  BuildContext context, {
  required SafetyRepository repository,
  required int userId,
  required String name,
}) async {
  final ok = await showConfirmSheet(
    context,
    title: 'Заблокировать $name?',
    text:
        'Вы перестанете видеть заказы и отклики друг друга, новых заказов между '
        'вами не будет. Заказы, которые уже идут, продолжатся — по ним '
        'пишите жалобу или в поддержку. Разблокировать — в настройках.',
    confirmLabel: 'Заблокировать',
  );
  if (!ok || !context.mounted) return false;
  try {
    await repository.block(userId);
  } catch (e) {
    if (context.mounted) showApiError(context, e);
    return false;
  }
  if (context.mounted) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text('$name заблокирован(а)')));
  }
  return true;
}

/// Кнопка «⋯» с «Пожаловаться» и «Заблокировать» у пользователя (отклик,
/// карточка исполнителя или заказчика). [complaintSubject]/[complaintId] —
/// на что жалоба: на сам отклик или на пользователя. [onBlocked] — экран
/// перечитывает данные: отклики заблокированного сервер больше не отдаёт.
class UserMenuButton extends StatelessWidget {
  const UserMenuButton({
    super.key,
    required this.repository,
    required this.userId,
    required this.userName,
    this.complaintSubject = ComplaintSubject.user,
    int? complaintId,
    this.onBlocked,
  }) : complaintId = complaintId ?? userId;

  final SafetyRepository repository;
  final int userId;
  final String userName;
  final ComplaintSubject complaintSubject;
  final int complaintId;
  final VoidCallback? onBlocked;

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<_UserMenu>(
      key: ValueKey('user-menu-$userId'),
      tooltip: 'Ещё',
      icon: Icon(Icons.more_horiz, color: context.colors.text2),
      onSelected: (choice) async {
        switch (choice) {
          case _UserMenu.complain:
            await showComplaintSheet(
              context,
              repository: repository,
              subject: complaintSubject,
              subjectId: complaintId,
            );
          case _UserMenu.block:
            final blocked = await confirmAndBlockUser(
              context,
              repository: repository,
              userId: userId,
              name: userName,
            );
            if (blocked) onBlocked?.call();
        }
      },
      itemBuilder: (context) => const [
        PopupMenuItem(value: _UserMenu.complain, child: Text('Пожаловаться')),
        PopupMenuItem(value: _UserMenu.block, child: Text('Заблокировать')),
      ],
    );
  }
}

enum _UserMenu { complain, block }

/// Кнопка «⋯» только с «Пожаловаться» — у заказа, отзыва, отчёта.
class ComplainMenuButton extends StatelessWidget {
  const ComplainMenuButton({
    super.key,
    required this.repository,
    required this.subject,
    required this.subjectId,
  });

  final SafetyRepository repository;
  final ComplaintSubject subject;
  final int subjectId;

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<int>(
      key: ValueKey('complain-menu-${subject.apiValue}-$subjectId'),
      tooltip: 'Ещё',
      icon: Icon(Icons.more_horiz, color: context.colors.text2),
      onSelected: (_) => showComplaintSheet(
        context,
        repository: repository,
        subject: subject,
        subjectId: subjectId,
      ),
      itemBuilder: (context) => const [
        PopupMenuItem(value: 0, child: Text('Пожаловаться')),
      ],
    );
  }
}

/// Пометка вместо текста, скрытого модератором по жалобе.
const hiddenByModeratorText = 'Скрыто модератором';
