import 'package:material_ui/material_ui.dart';

import '../api/booking_api.dart';
import '../api/models.dart';
import '../logic/basket.dart';
import '../logic/errors.dart';
import '../logic/format.dart';
import '../session.dart';
import '../theme.dart';
import '../widgets/product_list.dart';
import '../widgets/promo_field.dart';
import '../widgets/status.dart';
import 'order_screen.dart';
import 'sign_in_screen.dart';

/// Merch, sold without a ticket: steppers, a promo code, and Buy.
class ShopScreen extends StatefulWidget {
  const ShopScreen({super.key});

  @override
  State<ShopScreen> createState() => _ShopScreenState();
}

class _ShopScreenState extends State<ShopScreen> {
  Future<List<Product>>? _future;
  List<Product> _products = const [];
  Basket? _basketOrNull;
  bool _buying = false;
  String? _notice;

  Basket get _basket => _basketOrNull ??= Basket(SessionScope.of(context).api)
    ..addListener(() {
      if (mounted) setState(() {});
    });

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _future ??= _load();
  }

  Future<List<Product>> _load() async {
    final products = await SessionScope.of(context).api.merch();
    _products = products;
    return products;
  }

  @override
  void dispose() {
    _basketOrNull?.dispose();
    super.dispose();
  }

  int get _total {
    final subtotal = _basket.productsCents(_products);
    final quote = SessionScope.of(context).flags.promoCodes ? _basket.quote : null;
    if (quote == null || _basket.pricing) return subtotal;
    return subtotal - quote.discountCents;
  }

  Future<void> _buy() async {
    final session = SessionScope.of(context);
    if (!session.isSignedIn) {
      final ok = await Navigator.of(context)
          .push<bool>(MaterialPageRoute(builder: (_) => const SignInScreen()));
      if (ok != true || !mounted) return;
    }
    setState(() {
      _buying = true;
      _notice = null;
    });
    try {
      final order = await session.api.createOrder(
        const [],
        session.apiKey!,
        products: Map.of(_basket.quantities),
        promoCode: session.flags.promoCodes ? _basket.promoCode : null,
      );
      if (!mounted) return;
      await Navigator.of(context).pushReplacement(
        MaterialPageRoute<void>(builder: (_) => OrderScreen(orderId: order.id, justBought: true)),
      );
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _notice = orderErrorMessage(e);
        // Stock may have changed: show what's left now.
        if (e.statusCode == 409) _future = _load();
      });
      if (e.statusCode == 401) session.signOut();
      if (e.statusCode == 403) await session.refreshFlags();
    } finally {
      if (mounted) setState(() => _buying = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = SessionScope.of(context);
    final units = _basket.units;
    if (!session.flags.shop) {
      return Scaffold(
        appBar: AppBar(title: const Text('Shop')),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Card(
              key: const ValueKey('shop-closed'),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('The shop is closed right now',
                        style: Theme.of(context).textTheme.titleMedium),
                    const SizedBox(height: 4),
                    const Text('Tickets are still on sale.'),
                    const SizedBox(height: 12),
                    OutlinedButton(
                      onPressed: () => Navigator.of(context).pop(),
                      child: const Text('See events'),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      );
    }
    return Scaffold(
      appBar: AppBar(title: const Text('Shop')),
      body: FutureBuilder<List<Product>>(
        future: _future,
        builder: (context, snap) {
          if (snap.hasError) return ErrorView(error: snap.error!);
          if (!snap.hasData) return const LoadingView(label: 'Loading the shop…');
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Text('Merch', style: Theme.of(context).textTheme.headlineSmall),
              const SizedBox(height: 4),
              const Text(
                'No ticket needed. Add-ons like parking are on each event.',
                style: TextStyle(color: Palette.muted),
              ),
              const SizedBox(height: 12),
              Card(
                semanticContainer: false,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      ProductList(
                        products: snap.data!,
                        basket: _basket,
                        onChanged: () => _basket.reprice(const [], session.apiKey),
                      ),
                      if (session.isSignedIn && session.flags.promoCodes)
                        PromoField(
                          basket: _basket,
                          onApply: (code) => _basket.applyPromo(code, const [], session.apiKey!),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          );
        },
      ),
      bottomNavigationBar: DecoratedBox(
        decoration: const BoxDecoration(
          color: Palette.card,
          border: Border(top: BorderSide(color: Palette.line)),
        ),
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_notice != null)
                  Semantics(
                    liveRegion: true,
                    child: Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text(
                        _notice!,
                        key: const ValueKey('shop-notice'),
                        style: TextStyle(color: Theme.of(context).colorScheme.error),
                      ),
                    ),
                  ),
                Text(
                  'Total: ${formatCents(_total)}',
                  key: const ValueKey('shop-total'),
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 8),
                FilledButton(
                  key: const ValueKey('shop-buy'),
                  onPressed: units == 0 || _buying ? null : _buy,
                  child: Text(
                    _buying
                        ? 'Placing order…'
                        : units == 0
                            ? 'Choose something to buy'
                            : session.isSignedIn
                                ? 'Buy ${pluralize(units, 'item')}'
                                : 'Sign in to buy ${pluralize(units, 'item')}',
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
