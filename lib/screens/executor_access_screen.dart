import 'package:flutter/material.dart';

import '../data/api_client.dart';
import '../data/auth_service.dart';
import '../data/executor_access_repository.dart';
import '../data/legal_repository.dart';
import '../data/payment_repository.dart';
import '../models/executor_access.dart';
import '../models/legal_text.dart';
import '../payments/payment_flow.dart';
import 'legal_document_screen.dart';
import '../state/order_store.dart';
import '../theme/app_colors.dart';
import '../util/money.dart';
import '../util/ru_date.dart';
import '../util/ru_plural.dart';
import '../widgets/api_error.dart';
import '../widgets/app_ui.dart';
import '../widgets/confirm_sheet.dart';

/// Открыть «Доступ к заказам» — из профиля, плашки ленты, карточки «По
/// подписке» и уведомлений о доступе.
Future<void> openExecutorAccess(
  BuildContext context, {
  required OrderStore store,
  AuthService? auth,
}) => Navigator.of(context).push(
  MaterialPageRoute(
    builder: (_) => ExecutorAccessScreen(
      repository: store.executorAccess,
      payments: store.payments,
      auth: auth,
      legal: auth == null ? null : ApiLegalRepository(ApiClient(auth)),
    ),
  ),
);

/// «Доступ к заказам»: в платных городах откликаются по подписке, пакету или
/// бесплатным назначениям. Сводка — из профиля (`CurrentUser.executorAccess`),
/// тарифы и покупки — с сервера, цен приложение не знает. Оплата — тем же
/// [runPayment], что у отчётов по VIN; возврат остатка считает сервер.
class ExecutorAccessScreen extends StatefulWidget {
  const ExecutorAccessScreen({
    super.key,
    required this.repository,
    required this.payments,
    this.auth,
    this.legal,
  });

  final ExecutorAccessRepository repository;
  final PaymentRepository payments;

  /// Сводка в шапке и её обновление после покупки. null — без сводки (тесты).
  final AuthService? auth;

  /// Тексты документов: ссылка на условия (п. 4.5 соглашения). null — без
  /// ссылки (тесты).
  final LegalRepository? legal;

  @override
  State<ExecutorAccessScreen> createState() => _ExecutorAccessScreenState();
}

class _ExecutorAccessScreenState extends State<ExecutorAccessScreen> {
  List<ExecutorPlan> _plans = const [];
  List<ExecutorEntitlement> _entitlements = const [];
  bool _loading = true;
  String? _error;

  /// Код тарифа или id покупки, по которой идёт запрос.
  Object? _busy;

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
      final results = await Future.wait([
        widget.repository.fetchPlans(),
        widget.repository.fetchEntitlements(),
      ]);
      if (!mounted) return;
      setState(() {
        _plans = results[0] as List<ExecutorPlan>;
        _entitlements = results[1] as List<ExecutorEntitlement>;
      });
    } catch (e) {
      if (mounted) setState(() => _error = apiErrorText(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// Покупки и сводка после покупки или возврата.
  Future<void> _refresh() async {
    await Future.wait([
      _load(),
      if (widget.auth != null) widget.auth!.refreshUser(),
    ]);
  }

  /// Оферта п. 4.5.13: покупатель — физлицо (чек «Мой налог» — на физлицо).
  static const _buyerNote =
      '\n\nОплачиваете как физическое лицо, в том числе самозанятый. '
      'Условия — п. 4.5 Пользовательского соглашения.';

  Future<void> _buy(ExecutorPlan plan) async {
    final ok = await showConfirmSheet(
      context,
      title: '${_capitalized(plan.title)} — ${money(plan.price)} ₽',
      text: plan.kind == ExecutorPlanKind.period
          ? 'Подписка начнётся сразу или после текущей. Без автопродления: '
                'продлеваете сами. Неиспользованные дни можно вернуть.$_buyerNote'
          : 'Заказ из пакета списывается, только когда заказчик выбирает вас. '
                'Пока идёт подписка, пакет не тратится. Заказы не сгорают по времени.'
                '$_buyerNote',
      confirmLabel: 'Оплатить',
    );
    if (!ok || !mounted) return;
    await _pay(plan.code, () => widget.repository.purchase(plan.code));
  }

  /// Купить или продолжить оплату начатой покупки.
  Future<void> _pay(
    Object key,
    Future<ExecutorEntitlement> Function() start,
  ) async {
    setState(() => _busy = key);
    try {
      final entitlement = await start();
      if (!mounted) return;
      // с провайдером покупка приходит неоплаченной — проводим платёж
      final payment = entitlement.payment;
      if (entitlement.isPending && payment != null) {
        final outcome = await runPayment(context, widget.payments, payment);
        if (!mounted) return;
        if (outcome == PaymentOutcome.paid) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Доступ оплачен')),
          );
        }
      } else if (entitlement.isActive) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Доступ оплачен')));
      }
      await _refresh();
    } catch (e) {
      if (mounted) showApiError(context, e);
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  Future<void> _refund(ExecutorEntitlement e) async {
    final amount = e.refundAmountNow ?? 0;
    final ok = await showConfirmSheet(
      context,
      title: 'Отказаться и вернуть ${money(amount)} ₽?',
      text: e.kind == ExecutorPlanKind.period
          ? 'Подписка закончится сейчас. Возвращаем за неиспользованные дни, '
                'сегодняшний день считается использованным.'
          : 'Пакет закончится сейчас. Возвращаем за неиспользованные заказы. '
                'Взятые заказы доделываете как обычно.',
      confirmLabel: 'Отказаться',
    );
    if (!ok || !mounted) return;
    setState(() => _busy = e.id);
    try {
      await widget.repository.refund(e.id);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Деньги вернутся на карту в течение нескольких дней'),
        ),
      );
      await _refresh();
    } catch (err) {
      if (mounted) showApiError(context, err);
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = widget.auth;
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            DetailHead(
              title: 'Доступ к заказам',
              eyebrow: 'платные города',
              onBack: backIfCanPop(context),
            ),
            Expanded(
              child: RefreshIndicator(
                onRefresh: _refresh,
                child: ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(22, 4, 22, 24),
                  children: [
                    if (auth != null)
                      ListenableBuilder(
                        listenable: auth,
                        builder: (context, _) =>
                            _SummaryBox(summary: auth.user?.executorAccess),
                      )
                    else
                      const _SummaryBox(summary: null),
                    if (_loading && _plans.isEmpty)
                      const Padding(
                        padding: EdgeInsets.all(32),
                        child: Center(child: CircularProgressIndicator()),
                      )
                    else if (_error != null && _plans.isEmpty)
                      _ErrorBox(text: _error!, onRetry: _load)
                    else ...[
                      ..._planSection(
                        'Подписка',
                        ExecutorPlanKind.period,
                        'Пакет не тратится, пока идёт подписка',
                      ),
                      ..._planSection(
                        'Пакеты заказов',
                        ExecutorPlanKind.pack,
                        'Заказ списывается, когда заказчик выбирает вас',
                      ),
                      if (_entitlements.isNotEmpty) ...[
                        const SizedBox(height: 18),
                        const SectionHead('Ваши покупки'),
                        for (final e in _entitlements)
                          _EntitlementTile(
                            entitlement: e,
                            busy: _busy == e.id,
                            onRefund: _busy == null && e.refundAmountNow != null
                                ? () => _refund(e)
                                : null,
                            onPay: _busy == null && e.isPending
                                ? () => _pay(
                                    e.id,
                                    () => widget.repository.fetchEntitlement(
                                      e.id,
                                    ),
                                  )
                                : null,
                          ),
                      ],
                    ],
                    if (widget.legal case final legal?)
                      Padding(
                        padding: const EdgeInsets.only(top: 18),
                        child: TextButton(
                          onPressed: () => openLegalDocument(
                            context,
                            legal,
                            LegalDocument.terms,
                          ),
                          child: const Text(
                            'Условия подписки, пакетов и возврата — '
                            'п. 4.5 Пользовательского соглашения',
                            textAlign: TextAlign.center,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _planSection(String title, ExecutorPlanKind kind, String note) {
    final plans = _plans.where((p) => p.kind == kind).toList();
    if (plans.isEmpty) return const [];
    return [
      const SizedBox(height: 18),
      SectionHead(title),
      for (final plan in plans)
        ActionCard(
          icon: kind == ExecutorPlanKind.period
              ? Icons.event_available_outlined
              : Icons.confirmation_number_outlined,
          title: '${_capitalized(plan.title)} · ${money(plan.price)} ₽',
          subtitle: _busy == plan.code ? 'Оплата…' : note,
          onTap: _busy == null ? () => _buy(plan) : null,
        ),
    ];
  }
}

String _capitalized(String s) =>
    s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);

/// Что есть сейчас: подписка, бесплатные назначения, заказы в пакетах.
class _SummaryBox extends StatelessWidget {
  const _SummaryBox({required this.summary});

  final ExecutorAccessSummary? summary;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final s = summary;
    final lines = <String>[
      if (s != null && s.hasSubscription)
        'Подписка до ${dayMonth(s.subscriptionUntil!)}',
      if (s != null && s.trialTotal > 0)
        'Бесплатных назначений: ${s.trialLeft} из ${s.trialTotal}',
      if (s != null && s.packLeft > 0)
        'В пакетах: ${counted(s.packLeft, 'заказ', 'заказа', 'заказов')}',
      // резерв: без подписки каждый ждущий отклик на платный заказ занимает заказ
      if (s != null && !s.hasSubscription && s.reserved > 0)
        'Занято откликами: ${s.reserved}, свободно: ${s.available}',
    ];
    return Container(
      margin: const EdgeInsets.only(top: 6),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: c.bg1,
        border: Border.all(color: c.line),
        borderRadius: BorderRadius.circular(15),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final line in lines)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text(
                line,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: c.text1,
                ),
              ),
            ),
          if (lines.isNotEmpty) const SizedBox(height: 6),
          Text(
            'В платных городах откликаться можно по подписке, пакету заказов '
            'или бесплатным назначениям. Заказ списывается, только когда '
            'заказчик выбирает вас, но без подписки каждый ждущий отклик '
            'занимает один заказ — отозвать отклик можно в ленте. Конец '
            'подписки закрывает лишь новые отклики: взятые заказы доделываете '
            'как обычно.',
            style: TextStyle(fontSize: 12.5, height: 1.4, color: c.text2),
          ),
        ],
      ),
    );
  }
}

class _EntitlementTile extends StatelessWidget {
  const _EntitlementTile({
    required this.entitlement,
    required this.busy,
    required this.onRefund,
    required this.onPay,
  });

  final ExecutorEntitlement entitlement;
  final bool busy;
  final VoidCallback? onRefund;
  final VoidCallback? onPay;

  String get _state {
    final e = entitlement;
    return switch (e.status) {
      EntitlementStatus.pending => 'ждёт оплаты',
      EntitlementStatus.refunded =>
        'возвращено ${money(e.refundAmount ?? 0)} ₽',
      EntitlementStatus.active when e.kind == ExecutorPlanKind.period =>
        e.startsAt != null && e.startsAt!.isAfter(DateTime.now())
            ? 'с ${dayMonth(e.startsAt!)} до ${pastDate(e.endsAt)}'
            : 'до ${pastDate(e.endsAt)}',
      EntitlementStatus.active =>
        'осталось ${e.ordersLeft ?? 0} из ${e.ordersTotal ?? 0}',
      EntitlementStatus.unknown => '',
    };
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final e = entitlement;
    final refund = e.refundAmountNow;
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(14, 12, 12, 8),
      decoration: BoxDecoration(
        color: c.bg1,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: c.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  _capitalized(e.title) + (e.granted ? ' · от поддержки' : ''),
                  style: TextStyle(fontSize: 14, color: c.text1),
                ),
              ),
              Text(
                e.granted ? 'бесплатно' : '${money(e.price)} ₽',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: c.text1,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(_state, style: TextStyle(fontSize: 12, color: c.text3)),
          if (busy)
            const Padding(
              padding: EdgeInsets.all(8),
              child: Center(
                child: SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              ),
            )
          else if (e.isPending)
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: onPay,
                child: const Text('Оплатить'),
              ),
            )
          else if (refund != null)
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: onRefund,
                child: Text('Отказаться и вернуть ${money(refund)} ₽'),
              ),
            )
          else
            const SizedBox(height: 4),
        ],
      ),
    );
  }
}

class _ErrorBox extends StatelessWidget {
  const _ErrorBox({required this.text, required this.onRetry});

  final String text;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 24),
    child: Column(
      children: [
        Text(
          text,
          textAlign: TextAlign.center,
          style: TextStyle(color: context.colors.text2),
        ),
        const SizedBox(height: 10),
        CtaGhost(label: 'Повторить', onPressed: onRetry),
      ],
    ),
  );
}
