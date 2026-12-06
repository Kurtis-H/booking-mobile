import 'package:material_ui/material_ui.dart';

import '../api/models.dart';
import '../logic/format.dart';
import '../logic/pending_orders.dart';
import '../session.dart';
import '../theme.dart';
import '../widgets/status.dart';
import 'order_screen.dart';

class OrdersScreen extends StatefulWidget {
  const OrdersScreen({super.key});

  @override
  State<OrdersScreen> createState() => _OrdersScreenState();
}

class _OrdersScreenState extends State<OrdersScreen> {
  Future<List<Order>>? _future;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final session = SessionScope.of(context);
    _future ??= session.api.listOrders(session.apiKey);
  }

  void _refresh() {
    final session = SessionScope.of(context);
    setState(() => _future = session.api.listOrders(session.apiKey));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('My orders')),
        body: Column(
          children: [
            _PendingOrders(onPlaced: _refresh),
            Expanded(child: _list()),
          ],
        ),
      );

  Widget _list() => FutureBuilder<List<Order>>(
          future: _future,
          builder: (context, snap) {
            if (snap.hasError) return ErrorView(error: snap.error!);
            if (!snap.hasData) return const LoadingView(label: 'Loading your orders…');
            final orders = snap.data!;
            if (orders.isEmpty) {
              return const Center(child: Text("You haven't bought anything yet."));
            }
            return ListView.separated(
              padding: const EdgeInsets.all(16),
              itemCount: orders.length,
              separatorBuilder: (_, __) => const SizedBox(height: 12),
              itemBuilder: (context, i) {
                final order = orders[i];
                return Card(
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    key: ValueKey('order-${order.id}'),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(builder: (_) => OrderScreen(orderId: order.id)),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Row(
                        children: [
                          Container(
                            width: 44,
                            height: 44,
                            decoration: BoxDecoration(
                              color: Palette.accentSoft,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: const Icon(Icons.confirmation_number_outlined,
                                color: Palette.accent),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Text('Order #${order.id}',
                                        style: Theme.of(context).textTheme.titleMedium),
                                    if (order.isCancelled) ...[
                                      const SizedBox(width: 8),
                                      const _CancelledChip(),
                                    ],
                                  ],
                                ),
                                Text(
                                  '${order.summary} · ${formatDateTime(order.createdAt)}',
                                  style: const TextStyle(color: Palette.muted),
                                ),
                              ],
                            ),
                          ),
                          Text(
                            order.isCancelled
                                ? '${formatCents(order.refundCents)}\nrefunded'
                                : formatCents(order.totalCents),
                            textAlign: TextAlign.end,
                            style: TextStyle(
                              fontWeight: FontWeight.w600,
                              color: order.isCancelled ? Palette.bad : null,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            );
          },
        );
}

/// Orders saved while offline: waiting, being sent, placed, or not placed and why.
class _PendingOrders extends StatefulWidget {
  const _PendingOrders({required this.onPlaced});

  final VoidCallback onPlaced;

  @override
  State<_PendingOrders> createState() => _PendingOrdersState();
}

class _PendingOrdersState extends State<_PendingOrders> {
  PendingOrders? _pending;
  int _placed = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final pending = SessionScope.of(context).pending;
    if (pending != _pending) {
      _pending?.removeListener(_changed);
      _pending = pending..addListener(_changed);
    }
  }

  @override
  void dispose() {
    _pending?.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    final placed = _pending!.all.where((o) => o.status == PendingStatus.placed).length;
    if (placed > _placed) widget.onPlaced();
    _placed = placed;
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final orders = _pending?.all ?? const [];
    if (orders.isEmpty) return const SizedBox.shrink();
    return Card(
      key: const ValueKey('pending-orders'),
      margin: const EdgeInsets.fromLTRB(16, 16, 16, 0),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Saved while offline', style: Theme.of(context).textTheme.titleMedium),
            for (final o in orders)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(_describe(o), key: ValueKey('pending-${o.key}')),
              ),
            const SizedBox(height: 8),
            Row(
              children: [
                if (_pending!.anyWaiting)
                  FilledButton(
                    onPressed: () => _pending!.sendWaiting(),
                    child: const Text('Try now'),
                  ),
                const Spacer(),
                if (orders.any((o) =>
                    o.status == PendingStatus.placed || o.status == PendingStatus.failed))
                  TextButton(onPressed: _pending!.clearFinished, child: const Text('Dismiss')),
              ],
            ),
          ],
        ),
      ),
    );
  }

  static String _describe(PendingOrder o) {
    final what = [
      if (o.seatIds.isNotEmpty) '${o.seatIds.length} seat${o.seatIds.length == 1 ? '' : 's'}',
      if (o.products.isNotEmpty) '${o.products.values.fold(0, (a, b) => a + b)} item(s)',
    ].join(' and ');
    return switch (o.status) {
      PendingStatus.waiting => '$what: waiting to be sent',
      PendingStatus.sending => '$what: sending…',
      PendingStatus.placed => '$what: placed as order #${o.order!.id}',
      PendingStatus.failed => '$what: ${o.problem}',
    };
  }
}

class _CancelledChip extends StatelessWidget {
  const _CancelledChip();

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        decoration: BoxDecoration(
          color: Palette.badSoft,
          borderRadius: BorderRadius.circular(999),
        ),
        child: const Text(
          'Cancelled',
          style: TextStyle(color: Palette.bad, fontSize: 12, fontWeight: FontWeight.w600),
        ),
      );
}
