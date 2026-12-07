import 'package:material_ui/material_ui.dart';

import '../api/models.dart';
import '../logic/clock.dart';
import '../logic/errors.dart';
import '../logic/format.dart';
import '../session.dart';
import '../theme.dart';
import '../widgets/status.dart';

class OrderScreen extends StatefulWidget {
  const OrderScreen({super.key, required this.orderId, this.justBought = false});
  final int orderId;
  final bool justBought;

  @override
  State<OrderScreen> createState() => _OrderScreenState();
}

class _OrderScreenState extends State<OrderScreen> {
  Future<Order>? _future;
  bool _cancelling = false;
  String? _cancelError;

  /// Ask first, in a dialog that says what will happen, then cancel.
  Future<void> _cancel(Order order) async {
    final what =
        order.items.isNotEmpty ? 'Your seats go back on sale' : 'The items go back in stock';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Cancel this order?'),
        content: Text(
          "You'll be refunded ${formatCents(order.totalCents)}. $what, and this can't be undone.",
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Keep my order'),
          ),
          FilledButton(
            key: const ValueKey('confirm-cancel'),
            style: FilledButton.styleFrom(backgroundColor: Palette.bad),
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Yes, cancel and refund'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final session = SessionScope.of(context);
    setState(() {
      _cancelling = true;
      _cancelError = null;
    });
    try {
      final cancelled = await session.api.cancelOrder(order.id, session.apiKey);
      if (!mounted) return;
      // The cancelled banner replaces the button and announces itself.
      setState(() => _future = Future.value(cancelled));
    } on Object catch (error) {
      if (mounted) setState(() => _cancelError = cancelErrorMessage(error));
    } finally {
      if (mounted) setState(() => _cancelling = false);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final session = SessionScope.of(context);
    _future ??= session.api.getOrder(widget.orderId, session.apiKey);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text('Order #${widget.orderId}')),
        body: FutureBuilder<Order>(
          future: _future,
          builder: (context, snap) {
            if (snap.hasError) return ErrorView(error: snap.error!);
            if (!snap.hasData) return const LoadingView(label: 'Loading order…');
            final order = snap.data!;
            return ListView(
              padding: const EdgeInsets.all(16),
              children: [
                if (widget.justBought) ...[
                  Semantics(
                    liveRegion: true,
                    child: Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: Palette.okSoft,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Row(
                        children: [
                          Icon(Icons.check_circle, color: Palette.ok),
                          SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              'Thanks! Your order is confirmed.',
                              key: ValueKey('order-confirmation'),
                              style: TextStyle(color: Palette.ok, fontWeight: FontWeight.w600),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                ],
                _Ticket(order: order),
                const SizedBox(height: 16),
                _CancelSection(
                  order: order,
                  busy: _cancelling,
                  error: _cancelError,
                  onCancel: () => _cancel(order),
                ),
              ],
            );
          },
        ),
      );
}

/// The order as a ticket: a header stub, the seats, and the total.
class _Ticket extends StatelessWidget {
  const _Ticket({required this.order});
  final Order order;

  @override
  Widget build(BuildContext context) => Card(
        // Each seat line and the total stay separate for screen readers.
        semanticContainer: false,
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              color: Palette.accent,
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    order.summary,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    'Placed ${formatDateTime(order.createdAt)}',
                    style: const TextStyle(color: Colors.white),
                  ),
                ],
              ),
            ),
            if (order.reference.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 2),
                child: MergeSemantics(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    children: [
                      const Text('Reference', style: TextStyle(color: Palette.muted)),
                      const SizedBox(width: 8),
                      Text(
                        order.reference,
                        key: const ValueKey('order-reference'),
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.6,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            if (order.reference.isNotEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 16),
                child: Text(
                  'Quote this if you contact support.',
                  style: TextStyle(color: Palette.muted, fontSize: 13),
                ),
              ),
            for (final item in order.items)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                child: Row(
                  children: [
                    const Icon(Icons.event_seat_outlined, size: 20, color: Palette.muted),
                    const SizedBox(width: 10),
                    Expanded(child: Text('Seat ${item.label}')),
                    Text(formatCents(item.priceCents)),
                  ],
                ),
              ),
            for (final line in order.products)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                child: Row(
                  children: [
                    const Icon(Icons.shopping_bag_outlined, size: 20, color: Palette.muted),
                    const SizedBox(width: 10),
                    Expanded(child: Text('${line.name} × ${line.quantity}')),
                    Text(formatCents(line.lineCents)),
                  ],
                ),
              ),
            if (order.discountCents > 0)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                child: Row(
                  children: [
                    const Icon(Icons.sell_outlined, size: 20, color: Palette.ok),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Discount (${order.promoCode})',
                        style: const TextStyle(color: Palette.ok),
                      ),
                    ),
                    Text(
                      '−${formatCents(order.discountCents)}',
                      key: const ValueKey('order-discount'),
                      style: const TextStyle(color: Palette.ok),
                    ),
                  ],
                ),
              ),
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 14, 16, 0),
              child: Divider(),
            ),
            Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  Expanded(child: Text('Total', style: Theme.of(context).textTheme.titleMedium)),
                  Text(
                    formatCents(order.totalCents),
                    key: const ValueKey('order-detail-total'),
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ],
              ),
            ),
            if (order.payment case final payment?)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                child: Row(
                  children: [
                    const Icon(Icons.credit_card, size: 20, color: Palette.muted),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Paid with ${payment.label}',
                        key: const ValueKey('order-payment'),
                      ),
                    ),
                  ],
                ),
              ),
            if (order.shippingAddress case final to?)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(Icons.local_shipping_outlined, size: 20, color: Palette.muted),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        [
                          'Ships to ${to.name}',
                          to.line1,
                          if (to.line2 != null) to.line2!,
                          '${to.city}, ${to.state} ${to.postalCode}',
                        ].join('\n'),
                        key: const ValueKey('order-shipping'),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      );
}

/// Cancelling: the deadline and the button, the closed deadline, or the
/// cancelled outcome. The deadline check here only decides what to offer; the
/// API has the final say.
class _CancelSection extends StatelessWidget {
  const _CancelSection({
    required this.order,
    required this.busy,
    required this.error,
    required this.onCancel,
  });

  final Order order;
  final bool busy;
  final String? error;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    if (order.isCancelled) {
      return Semantics(
        liveRegion: true,
        child: Container(
          key: const ValueKey('order-cancelled'),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: Palette.badSoft,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            children: [
              const Icon(Icons.undo, color: Palette.bad),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  [
                    'Cancelled',
                    if (order.cancelledAt != null) ' on ${formatDateTime(order.cancelledAt!)}',
                    '. ${formatCents(order.refundCents)} refunded to your card.',
                  ].join(),
                  style: const TextStyle(color: Palette.bad, fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
        ),
      );
    }
    if (!order.canCancelAt(currentTime())) {
      return Text(
        'Cancellations closed ${formatDateTimeWithZone(order.cancelBy!)}, 24 hours before the event. '
        "If something's wrong, contact support and quote your reference.",
        key: const ValueKey('cancel-closed'),
        style: const TextStyle(color: Palette.muted),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          order.cancelBy != null
              ? 'Free cancellation until ${formatDateTimeWithZone(order.cancelBy!)}.'
              : 'You can cancel this order for a full refund.',
          style: const TextStyle(color: Palette.muted),
        ),
        const SizedBox(height: 10),
        OutlinedButton.icon(
          key: const ValueKey('cancel-order'),
          style: OutlinedButton.styleFrom(
            foregroundColor: Palette.bad,
            side: const BorderSide(color: Color(0xFFF1C4BF)),
            minimumSize: const Size.fromHeight(48),
          ),
          onPressed: busy ? null : onCancel,
          icon: const Icon(Icons.close),
          label: Text(busy ? 'Cancelling…' : 'Cancel order'),
        ),
        if (error != null) ...[
          const SizedBox(height: 10),
          Semantics(
            liveRegion: true,
            child: Text(
              error!,
              key: const ValueKey('cancel-error'),
              style: const TextStyle(color: Palette.bad),
            ),
          ),
        ],
      ],
    );
  }
}
