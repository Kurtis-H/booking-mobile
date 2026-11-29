import 'package:material_ui/material_ui.dart';

import '../api/models.dart';
import '../logic/basket.dart';
import '../logic/format.dart';
import '../theme.dart';

/// Products with a stepper each: what's left, and a limit per order.
class ProductList extends StatelessWidget {
  const ProductList({super.key, required this.products, required this.basket, this.onChanged});

  final List<Product> products;
  final Basket basket;

  /// Called after a quantity changes, such as to re-price a promo code.
  final VoidCallback? onChanged;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: basket,
        builder: (context, _) => Column(
          children: [
            for (final product in products)
              _ProductRow(
                product: product,
                quantity: basket.quantityOf(product),
                onChange: (n) {
                  basket.setQuantity(product, n);
                  onChanged?.call();
                },
              ),
          ],
        ),
      );
}

class _ProductRow extends StatelessWidget {
  const _ProductRow({required this.product, required this.quantity, required this.onChange});

  final Product product;
  final int quantity;
  final ValueChanged<int> onChange;

  IconData get _icon => switch (product.category) {
        'parking' => Icons.local_parking,
        'food' => Icons.local_bar_outlined,
        _ => Icons.shopping_bag_outlined,
      };

  @override
  Widget build(BuildContext context) {
    final left = product.stockLeft;
    final atMax = quantity >= product.maxQuantity;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: Palette.accentSoft,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(_icon, color: Palette.accent, size: 22),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(product.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                Text(
                  [
                    formatCents(product.priceCents),
                    if (product.soldOut)
                      'Sold out'
                    else if (left != null && left <= 10)
                      'Only $left left',
                  ].join(' · '),
                  key: ValueKey('product-info-${product.id}'),
                  style: TextStyle(
                    color: product.soldOut ? Palette.bad : Palette.muted,
                    fontSize: 13,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            key: ValueKey('less-${product.id}'),
            tooltip: 'One less ${product.name}',
            onPressed: quantity == 0 ? null : () => onChange(quantity - 1),
            icon: const Icon(Icons.remove_circle_outline),
          ),
          Semantics(
            liveRegion: true,
            label: '${product.name}: $quantity',
            excludeSemantics: true,
            child: SizedBox(
              width: 24,
              child: Text(
                '$quantity',
                key: ValueKey('quantity-${product.id}'),
                textAlign: TextAlign.center,
                style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
              ),
            ),
          ),
          IconButton(
            key: ValueKey('more-${product.id}'),
            tooltip: 'One more ${product.name}',
            onPressed: product.soldOut || atMax ? null : () => onChange(quantity + 1),
            icon: const Icon(Icons.add_circle_outline),
          ),
        ],
      ),
    );
  }
}
