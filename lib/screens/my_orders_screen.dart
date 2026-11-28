import 'package:flutter/material.dart';

import '../data/auth_service.dart';
import '../models/order.dart';
import '../models/order_kind.dart';
import '../state/notification_scope.dart';
import '../models/order_status.dart';
import '../state/order_store.dart';
import '../state/paged_orders.dart';
import '../theme/app_colors.dart';
import '../widgets/app_ui.dart';
import '../widgets/load_more.dart';
import '../widgets/order_card.dart';
import '../widgets/notification_bell.dart';
import '../widgets/order_kind_sheet.dart';
import '../widgets/unread_badge.dart';
import 'auto_refresh.dart';
import 'inspection_report_screen.dart';
import 'new_inspection_screen.dart';
import 'new_order_screen.dart';
import 'notifications_screen.dart';
import 'order_routes.dart';

/// Экран 02 макета — «мои заказы».
class MyOrdersScreen extends StatefulWidget {
  const MyOrdersScreen({
    super.key,
    required this.store,
    this.auth,
    this.asExecutor = false,
    this.onProfile,
    this.onFindOrders,
  });

  final OrderStore store;
  final AuthService? auth;

  /// true — показываем заказы, где пользователь исполнитель
  /// (GET /orders/assigned), иначе его собственные заказы.
  final bool asExecutor;

  /// Иконка профиля в шапке. null — иконки нет.
  final VoidCallback? onProfile;

  /// «Найти заказы рядом» на пустых «Активных» исполнителя. null — кнопки нет.
  final VoidCallback? onFindOrders;

  @override
  State<MyOrdersScreen> createState() => _MyOrdersScreenState();
}

/// Список перечитывается сам ([AutoRefresh]): отклик, оплата или отмена
/// другой стороной видны без ухода с экрана (QA 2026-11-05 №1).
class _MyOrdersScreenState extends State<MyOrdersScreen>
    with AutoRefresh<MyOrdersScreen> {
  int _tab = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  /// Загрузка со спиннером и экраном ошибки — первая и «Повторить».
  void _load() {
    if (widget.asExecutor) {
      widget.store.loadAssignedOrders();
    } else {
      widget.store.loadMyOrders();
    }
  }

  /// Тихое перечитывание (AutoRefresh): без спиннера, ошибку бросает.
  @override
  Future<void> refresh() => widget.asExecutor
      ? widget.store.refreshAssignedOrders()
      : widget.store.refreshMyOrders();

  /// Идёт первая загрузка — опрос ей не мешает.
  @override
  bool get refreshPaused => widget.asExecutor
      ? widget.store.isLoadingAssigned
      : widget.store.isLoadingMine;

  /// Экран заказа выбирает [openOrderScreen] — тот же, что у ленты уведомлений.
  Future<void> _openOrder(Order order) async {
    await openOrderScreen(
      context,
      store: widget.store,
      auth: widget.auth,
      orderId: order.id,
      isInspection: order.isInspection,
      asExecutor: widget.asExecutor,
    );
    refreshQuietly();
  }

  /// Уведомление могло увести в заказ и сменить его статус — перечитываем.
  Future<void> _openNotifications() async {
    await openNotifications(context, store: widget.store, auth: widget.auth);
    refreshQuietly();
  }

  /// Колокольчик (есть [NotificationScope]) и профиль — справа в шапке.
  Widget? _headActions() {
    final actions = [
      if (NotificationScope.maybeOf(context) != null)
        NotificationBell(onTap: _openNotifications),
      if (widget.onProfile != null && !widget.asExecutor)
        // поддержка — в профиле, ответ оператора виден на его иконке
        SupportUnreadBadge(
          child: SquareIconButton(
            icon: Icons.person_outline,
            onTap: widget.onProfile!,
          ),
        ),
    ];
    if (actions.isEmpty) return null;
    if (actions.length == 1) return actions.single;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [actions.first, const SizedBox(width: 8), actions.last],
    );
  }

  /// «Новый заказ» открывает лист выбора вида (кадр 02).
  Future<void> _createOrder() async {
    final kind = await showOrderKindSheet(context);
    if (kind == null || !mounted) return;
    await _openOrderForm(kind);
  }

  /// Форма заказа выбранного вида — из листа или с пустых «Активных».
  Future<void> _openOrderForm(OrderKind kind) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => kind.isInspection
            ? NewInspectionScreen(store: widget.store, auth: widget.auth)
            : NewOrderScreen(store: widget.store),
      ),
    );
    refreshQuietly();
  }

  /// «Осмотреть другую машину» — новый осмотр с тем же адресом и ценой.
  Future<void> _repeatInspection(Order order) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => NewInspectionScreen(
          store: widget.store,
          basedOn: order,
          auth: widget.auth,
        ),
      ),
    );
    refreshQuietly();
  }

  /// Активный таб — секциями «Осмотры» (по дате) и «Подборы»,
  /// завершённый — единым списком (order-types.html, кадры 01 и 05).
  ///
  /// Спиннер и экран ошибки — только пока показать нечего ([loaded] пуст):
  /// загруженный список перечитывание не прячет и сбой сети не стирает.
  /// Любое состояние тянется вниз ([_pullable]).
  Widget _list(
    List<Order> orders, {
    required bool loading,
    required String? error,
    required VoidCallback onRetry,
    required Widget empty,
    Widget? footer,
  }) {
    if (error != null && orders.isEmpty) {
      return _pullable(
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 22),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                'Не удалось загрузить заказы',
                style: TextStyle(fontSize: 14, color: context.colors.text1),
              ),
              const SizedBox(height: 6),
              Text(
                error,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 11.5, color: context.colors.text3),
              ),
              const SizedBox(height: 10),
              CtaGhost(label: 'Повторить', onPressed: onRetry),
            ],
          ),
        ),
      );
    }

    if (loading && orders.isEmpty) {
      return _pullable(const Center(child: CircularProgressIndicator()));
    }

    // пустое состояние само тянется вниз: [_emptyActive], [_emptyNote]
    if (orders.isEmpty) return empty;

    final inspections = orders.where((o) => o.isInspection).toList();
    final selections = orders.where((o) => !o.isInspection).toList();
    final splitBySections =
        _tab == 0 && inspections.isNotEmpty && selections.isNotEmpty;

    return ListView(
      // короткий список тоже тянется вниз
      physics: const AlwaysScrollableScrollPhysics(),
      // .scroll-body { padding: 4px 22px 18px }
      padding: const EdgeInsets.fromLTRB(22, 4, 22, 18),
      children: [
        if (splitBySections) ...[
          const SectionHead('Осмотры', extra: 'по дате'),
          for (final order in inspections) _card(order),
          const SizedBox(height: 10),
          const SectionHead('Подборы'),
          for (final order in selections) _card(order),
        ] else
          for (final order in orders) _card(order),
        ?footer,
      ],
    );
  }

  /// Пустые «Активные». Заказчику — сразу выбор вида заказа: «Новый заказ»
  /// он нажал бы всё равно. Исполнителю — путь к ленте, иначе тупик.
  Widget _emptyActive() {
    if (!widget.asExecutor) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(22, 14, 22, 18),
        children: [OrderKindChoice(onPick: _openOrderForm)],
      );
    }
    final onFind = widget.onFindOrders;
    return _emptyNote(
      'Активных заказов нет',
      action: onFind == null
          ? null
          // залитая кнопка: текстовая без основной рядом читается как подпись
          : CtaFlat(
              label: 'Найти заказы рядом',
              icon: Icons.search,
              onPressed: onFind,
            ),
    );
  }

  Widget _emptyNote(String text, {Widget? action}) => _pullable(
    Padding(
      padding: const EdgeInsets.symmetric(horizontal: 32),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            text,
            textAlign: TextAlign.center,
            style: TextStyle(color: context.colors.text3, fontSize: 12),
          ),
          if (action != null) ...[const SizedBox(height: 12), action],
        ],
      ),
    ),
  );

  /// «Завершённые» — страницами с сервера ([OrderStore.myFinished]).
  PagedOrders get _finished => widget.asExecutor
      ? widget.store.assignedFinished
      : widget.store.myFinished;

  void _selectTab(int tab) {
    setState(() => _tab = tab);
    // первая страница — при каждом открытии вкладки, а не на каждый опрос:
    // стор живёт всю сессию, а заказ мог закрыться, пока экрана не было;
    // прежний список виден, пока идёт загрузка
    if (tab == 1 && !_finished.isLoading) _finished.load();
  }

  /// Подвал «Завершённых»: следующая страница, когда докрутили, или
  /// «Повторить» после сбоя — как в ленте «Заказы рядом».
  Widget? _finishedFooter() {
    final finished = _finished;
    if (!finished.hasMore) return null;
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Center(
        child: finished.moreError != null
            ? CtaGhost(label: 'Повторить', onPressed: finished.loadMore)
            : LoadMore(
                // новый ключ на каждую страницу — иначе initState не позовётся
                key: ValueKey(finished.version),
                onShown: finished.loadMore,
              ),
      ),
    );
  }

  /// Непрокручиваемое содержимое (пусто, ошибка, спиннер) — в прокрутку на
  /// всю высоту: без неё [RefreshIndicator] жест не поймает.
  Widget _pullable(Widget child) => LayoutBuilder(
    builder: (context, constraints) => ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      children: [SizedBox(height: constraints.maxHeight, child: child)],
    ),
  );

  Widget _card(Order order) => OrderCard(
    order: order,
    asExecutor: widget.asExecutor,
    onTap: () => _openOrder(order),
    onRepeat:
        !widget.asExecutor &&
            order.isInspection &&
            order.status == OrderStatus.completed
        ? () => _repeatInspection(order)
        : null,
    onReport: widget.auth != null && hasInspectionReport(order)
        ? () => openInspectionReport(
            context,
            widget.auth!,
            order,
            safety: widget.asExecutor ? null : widget.store.safety,
          )
        : null,
  );

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.store,
      builder: (context, _) {
        final store = widget.store;
        final source = widget.asExecutor
            ? store.assignedOrders
            : store.myOrders;
        // отчёт готов / оплата / спор — ещё активные: заказчик не получил
        // отчёт; у исполнителя — и закрытый подбор с недоделанным осмотром
        bool isDone(Order o) =>
            o.status.isFinished &&
            !(widget.asExecutor && o.hasUnfinishedInspection);
        final finished = _finished;
        final List<Order> orders;
        if (_tab == 0) {
          // в порядке сервера (осмотры по дате выезда)
          orders = source.where((o) => !isDone(o)).toList();
        } else {
          // страницы с сервера и то, что закрылось на глазах (отменили,
          // закрыли) и ещё в активном списке, — без дублей, от последнего
          // закрытого (QA 2026-11-05 №7)
          final seen = <int>{};
          orders = [
            ...source.where(isDone),
            ...finished.items,
          ].where((o) => seen.add(o.id)).toList()..sort(byClosedDesc);
        }
        // на пустых «Активных» заказчика выбор вида уже на экране —
        // «Новый заказ» внизу его бы дублировал
        final kindChoiceShown =
            !widget.asExecutor &&
            _tab == 0 &&
            orders.isEmpty &&
            !store.isLoadingMine &&
            store.mineError == null;
        final list = _tab == 0
            ? _list(
                orders,
                loading: widget.asExecutor
                    ? store.isLoadingAssigned
                    : store.isLoadingMine,
                error: widget.asExecutor
                    ? store.assignedError
                    : store.mineError,
                onRetry: _load,
                empty: _emptyActive(),
              )
            : _list(
                orders,
                loading: finished.isLoading || !finished.isLoaded,
                error: finished.error,
                onRetry: finished.load,
                empty: _emptyNote(
                  'Здесь появятся завершённые и отменённые заказы',
                ),
                footer: _finishedFooter(),
              );

        final eyebrow = widget.asExecutor
            ? 'вы исполнитель'
            : (store.myOrders.isNotEmpty
                  ? store.myOrders.first.customer.name
                  : null);

        return Scaffold(
          body: SafeArea(
            child: Column(
              children: [
                DetailHead(
                  title: widget.asExecutor ? 'Взятые заказы' : 'Мои заказы',
                  eyebrow: eyebrow,
                  onBack: backIfCanPop(context),
                  trailing: _headActions(),
                ),
                AppToggle(
                  labels: const ['Активные', 'Завершённые'],
                  activeIndex: _tab,
                  onChanged: _selectTab,
                ),
                Expanded(
                  child: RefreshIndicator(
                    // «Завершённые» опрос не трогает — тянется их страница
                    onRefresh: _tab == 1 ? finished.load : pullToRefresh,
                    child: list,
                  ),
                ),
                if (!widget.asExecutor && !kindChoiceShown)
                  BottomCta(
                    children: [
                      CtaPrimary(
                        label: 'Новый заказ',
                        icon: Icons.add,
                        onPressed: _createOrder,
                      ),
                    ],
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Последний закрытый — первым; без метки (старый сервер) — по номеру, то
/// есть по порядку создания, после помеченных.
@visibleForTesting
int byClosedDesc(Order a, Order b) {
  final (ca, cb) = (a.closedAt, b.closedAt);
  if (ca != null && cb != null && ca != cb) return cb.compareTo(ca);
  if (ca != null && cb == null) return -1;
  if (ca == null && cb != null) return 1;
  return b.id.compareTo(a.id);
}
