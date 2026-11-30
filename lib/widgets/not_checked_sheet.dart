import 'package:flutter/material.dart';

import '../models/not_checked_reason.dart';
import 'app_sheet.dart';
import 'app_ui.dart';

/// Выбор «не проверено»: причина и пояснение.
typedef NotCheckedChoice = ({NotCheckedReason reason, String? comment});

/// Отметить пункт «не проверено» (тест-драйв не состоялся). Действие ляжет
/// в очередь осмотра — лист сеть не ждёт, только возвращает выбор. null —
/// закрыли без выбора. [reason]/[comment] — текущая отметка, если уже стоит.
Future<NotCheckedChoice?> showNotCheckedSheet(
  BuildContext context, {
  required String panelName,
  NotCheckedReason? reason,
  String? comment,
}) => showAppSheet<NotCheckedChoice>(
  context,
  (context) => NotCheckedSheet(
    panelName: panelName,
    reason: reason,
    comment: comment,
  ),
);

class NotCheckedSheet extends StatefulWidget {
  const NotCheckedSheet({
    super.key,
    required this.panelName,
    this.reason,
    this.comment,
  });

  final String panelName;
  final NotCheckedReason? reason;
  final String? comment;

  @override
  State<NotCheckedSheet> createState() => _NotCheckedSheetState();
}

class _NotCheckedSheetState extends State<NotCheckedSheet> {
  /// Как правило бекенда (InspectionPanelController::update).
  static const _maxLength = 300;

  late final _controller = TextEditingController(text: widget.comment);
  late NotCheckedReason? _reason = widget.reason;

  @override
  void initState() {
    super.initState();
    _controller.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  String get _text => _controller.text.trim();

  bool get _canSave =>
      _reason != null && (!_reason!.requiresComment || _text.isNotEmpty);

  @override
  Widget build(BuildContext context) {
    return SheetFrame(
      title: '${widget.panelName}: не проверено',
      subtitle:
          'Заказчик увидит причину в отчёте. Если поездка всё-таки '
          'состоится — просто поставьте оценку.',
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final reason in NotCheckedReason.values)
              AppChip(
                key: ValueKey('not-checked-${reason.apiValue}'),
                label: reason.label,
                on: _reason == reason,
                onTap: () => setState(() => _reason = reason),
              ),
          ],
        ),
        const SizedBox(height: 14),
        FieldBoxInput(
          label: 'Пояснение',
          controller: _controller,
          hint: _reason?.requiresComment ?? false
              ? 'Почему не удалось проверить'
              : 'Подробности — по желанию',
          optional: !(_reason?.requiresComment ?? false),
          maxLines: 3,
          minHeight: 80,
          maxLength: _maxLength,
        ),
        CtaPrimary(
          label: 'Отметить',
          onPressed: _canSave
              ? () => Navigator.of(context).pop((
                  reason: _reason!,
                  comment: _text.isEmpty ? null : _text,
                ))
              : null,
        ),
      ],
    );
  }
}
