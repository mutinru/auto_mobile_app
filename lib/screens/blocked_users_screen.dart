import 'package:flutter/material.dart';

import '../data/safety_repository.dart';
import '../models/blocked_user.dart';
import '../theme/app_colors.dart';
import '../util/ru_date.dart';
import '../widgets/api_error.dart';
import '../widgets/app_ui.dart';

/// «Заблокированные»: кого заблокировал пользователь (GET /me/blocks), с
/// «Разблокировать». Блокировка — в обе стороны и только на новые заказы и
/// отклики; список — только то, что прислал сервер.
class BlockedUsersScreen extends StatefulWidget {
  const BlockedUsersScreen({super.key, required this.repository});

  final SafetyRepository repository;

  @override
  State<BlockedUsersScreen> createState() => _BlockedUsersScreenState();
}

class _BlockedUsersScreenState extends State<BlockedUsersScreen> {
  List<BlockedUser>? _blocked;
  bool _loading = false;
  String? _error;

  /// Кого сейчас разблокируем — кнопка в строке крутится.
  final Set<int> _unblocking = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final list = await widget.repository.fetchBlocked();
      if (mounted) setState(() => _blocked = list);
    } catch (e) {
      if (mounted) setState(() => _error = apiErrorText(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _unblock(BlockedUser row) async {
    setState(() => _unblocking.add(row.user.id));
    try {
      await widget.repository.unblock(row.user.id);
      if (!mounted) return;
      setState(
        () => _blocked = [
          for (final b in _blocked ?? const <BlockedUser>[])
            if (b.user.id != row.user.id) b,
        ],
      );
    } catch (e) {
      if (mounted) showApiError(context, e);
    } finally {
      if (mounted) setState(() => _unblocking.remove(row.user.id));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            DetailHead(
              title: 'Заблокированные',
              eyebrow: 'аккаунт',
              onBack: backIfCanPop(context),
            ),
            Expanded(child: _body()),
          ],
        ),
      ),
    );
  }

  Widget _body() {
    final c = context.colors;
    final blocked = _blocked;
    if (blocked == null) {
      if (_error != null && !_loading) {
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 22),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                'Не удалось загрузить список',
                style: TextStyle(fontSize: 14, color: c.text1),
              ),
              const SizedBox(height: 6),
              Text(
                _error!,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 11.5, color: c.text3),
              ),
              const SizedBox(height: 10),
              CtaGhost(label: 'Повторить', onPressed: _load),
            ],
          ),
        );
      }
      return const Center(child: CircularProgressIndicator());
    }

    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
        children: [
          Text(
            'Вы и заблокированный не видите новые заказы и отклики друг друга. '
            'Заказы, которые уже шли, продолжаются.',
            style: TextStyle(fontSize: 12, color: c.text2, height: 1.4),
          ),
          const SizedBox(height: 14),
          if (blocked.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 30),
              child: Text(
                'Вы никого не блокировали',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 14, color: c.text3),
              ),
            ),
          for (final row in blocked)
            Container(
              key: ValueKey('blocked-${row.user.id}'),
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
              decoration: BoxDecoration(
                color: c.bg1,
                border: Border.all(color: c.line),
                borderRadius: BorderRadius.circular(15),
              ),
              child: Row(
                children: [
                  Avatar(
                    initialsOf(row.user.name),
                    size: 36,
                    url: row.user.avatarUrl,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          row.user.name,
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                            color: c.text1,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'с ${dayMonth(row.blockedAt)}',
                          style: TextStyle(fontSize: 11, color: c.text3),
                        ),
                      ],
                    ),
                  ),
                  TextButton(
                    onPressed: _unblocking.contains(row.user.id)
                        ? null
                        : () => _unblock(row),
                    child: const Text('Разблокировать'),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
