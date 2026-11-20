import 'package:flutter/material.dart';

import '../data/legal_repository.dart';
import '../models/legal_text.dart';
import '../state/support_chat_scope.dart';
import '../theme/app_colors.dart';
import '../util/ru_date.dart';
import '../widgets/account_confirm.dart';
import '../widgets/api_error.dart';
import '../widgets/app_ui.dart';
import '../widgets/support_sheet.dart';
import '../widgets/unread_badge.dart';
import 'legal_document_screen.dart';

/// «Условия изменились»: вышла новая редакция документов, а вошедший её не
/// принял (`AuthService.needsLegalAcceptance`). Сервер до принятия не
/// пускает мутации (428), поэтому экран держит корень ([_RootGate]) поверх
/// стека, «Назад» его не закрывает. Без принятия можно прочитать
/// документы, написать в поддержку, выйти или удалить аккаунт — то же, что
/// пропускает сервер.
class LegalUpdateScreen extends StatefulWidget {
  const LegalUpdateScreen({
    super.key,
    required this.repository,
    required this.edition,
    required this.onAccept,
    required this.onLogout,
    required this.onDeleteAccount,
  });

  /// Тексты документов для [openLegalDocument].
  final LegalRepository repository;

  /// Редакция на сервере (`legal.current_version`); null — неизвестна
  /// (пришёл только 428), строку «Редакция от …» не рисуем.
  final String? edition;

  /// «Принимаю» — `ProfileRepository.acceptLegal`; экран снимает корень.
  final Future<void> Function() onAccept;
  final Future<void> Function() onLogout;

  /// Ошибка (идут заказы) показывается здесь же.
  final Future<void> Function() onDeleteAccount;

  @override
  State<LegalUpdateScreen> createState() => _LegalUpdateScreenState();
}

class _LegalUpdateScreenState extends State<LegalUpdateScreen> {
  bool _busy = false;

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
    } catch (e) {
      if (mounted) showApiError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _logout() async {
    if (await confirmLogout(context)) await _run(widget.onLogout);
  }

  Future<void> _deleteAccount() async {
    if (await confirmDeleteAccount(context)) await _run(widget.onDeleteAccount);
  }

  void _openSupport() {
    final scope = SupportChatScope.maybeOf(context);
    if (scope != null) pushSupportChat(Navigator.of(context), scope);
  }

  String? get _editionLabel {
    final raw = widget.edition;
    final date = raw == null ? null : DateTime.tryParse(raw);
    return date == null ? null : 'Редакция от ${dayMonth(date)} ${date.year}';
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final edition = _editionLabel;
    final hasSupport = SupportChatScope.maybeOf(context) != null;

    return PopScope(
      canPop: false,
      child: Scaffold(
        backgroundColor: c.bg0,
        body: SafeArea(
          child: Column(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(24, 48, 24, 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Icon(Icons.gavel_rounded, size: 52, color: c.text2),
                      const SizedBox(height: 18),
                      Text(
                        'Условия изменились',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w700,
                          color: c.text1,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        'Мы обновили документы сервиса. Чтобы продолжить '
                        'пользоваться приложением, прочитайте и примите '
                        'новую редакцию.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 14,
                          height: 1.4,
                          color: c.text2,
                        ),
                      ),
                      if (edition != null) ...[
                        const SizedBox(height: 6),
                        Text(
                          edition,
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 12.5, color: c.text3),
                        ),
                      ],
                      const SizedBox(height: 24),
                      for (final doc in LegalDocument.values)
                        _DocumentRow(
                          doc: doc,
                          onTap: () => openLegalDocument(
                            context,
                            widget.repository,
                            doc,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 0, 24, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    CtaPrimary(
                      label: 'Принимаю',
                      icon: Icons.check_rounded,
                      loading: _busy,
                      onPressed: _busy ? null : () => _run(widget.onAccept),
                    ),
                    if (hasSupport) ...[
                      const SizedBox(height: 10),
                      SupportUnreadBadge(
                        child: CtaGhost(
                          label: 'Вопрос по условиям — в поддержку',
                          onPressed: _busy ? null : _openSupport,
                        ),
                      ),
                    ],
                    const SizedBox(height: 4),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        TextButton(
                          onPressed: _busy ? null : _logout,
                          child: Text(
                            'Выйти',
                            style: TextStyle(color: c.text2),
                          ),
                        ),
                        const SizedBox(width: 8),
                        TextButton(
                          onPressed: _busy ? null : _deleteAccount,
                          child: Text(
                            'Удалить аккаунт',
                            style: TextStyle(color: c.defectText),
                          ),
                        ),
                      ],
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

/// Строка документа: название и стрелка, тап открывает текст.
class _DocumentRow extends StatelessWidget {
  const _DocumentRow({required this.doc, required this.onTap});

  final LegalDocument doc;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: c.bg1,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
            child: Row(
              children: [
                Icon(Icons.description_outlined, size: 20, color: c.text2),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    doc.title,
                    style: TextStyle(fontSize: 14, color: c.text1),
                  ),
                ),
                Icon(Icons.chevron_right_rounded, size: 20, color: c.text3),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
