import 'package:material_ui/material_ui.dart';

import '../logic/format.dart';
import '../theme.dart';

/// The bar at the foot of a basket, the same for an event's seats and for the
/// shop: what went wrong, the total, what's in it, and the button to buy.
/// [below] goes under the button (an event's hold controls).
///
/// The notice, total and breakdown are keyed `<keyPrefix>-notice` and so on,
/// which the tests and the Maestro flows find them by.
class CheckoutBar extends StatelessWidget {
  const CheckoutBar({
    super.key,
    required this.keyPrefix,
    required this.totalCents,
    required this.buyLabel,
    required this.onBuy,
    this.notice,
    this.breakdown,
    this.buyKey,
    this.below = const [],
  });

  final String keyPrefix;
  final int totalCents;
  final String buyLabel;

  /// Null disables the button.
  final VoidCallback? onBuy;
  final String? notice;
  final String? breakdown;
  final Key? buyKey;
  final List<Widget> below;

  @override
  Widget build(BuildContext context) => DecoratedBox(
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
                if (notice case final notice?)
                  Semantics(
                    liveRegion: true,
                    child: Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text(
                        notice,
                        key: ValueKey('$keyPrefix-notice'),
                        style: TextStyle(color: Theme.of(context).colorScheme.error),
                      ),
                    ),
                  ),
                Text(
                  'Total: ${formatCents(totalCents)}',
                  key: ValueKey('$keyPrefix-total'),
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                if (breakdown case final breakdown?)
                  Text(
                    breakdown,
                    key: ValueKey('$keyPrefix-breakdown'),
                    style: const TextStyle(color: Palette.muted, fontSize: 13),
                  ),
                const SizedBox(height: 8),
                FilledButton(key: buyKey, onPressed: onBuy, child: Text(buyLabel)),
                ...below,
              ],
            ),
          ),
        ),
      );
}
