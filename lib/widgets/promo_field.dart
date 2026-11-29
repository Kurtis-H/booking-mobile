import 'package:material_ui/material_ui.dart';

import '../logic/basket.dart';
import '../logic/format.dart';
import '../theme.dart';

/// A promo code, tucked behind "Add a promo code" since most buyers don't
/// have one. Once applied, it's one line: the code, the discount, Remove.
class PromoField extends StatefulWidget {
  const PromoField({super.key, required this.basket, required this.onApply});

  final Basket basket;
  final ValueChanged<String> onApply;

  @override
  State<PromoField> createState() => _PromoFieldState();
}

class _PromoFieldState extends State<PromoField> {
  final _controller = TextEditingController();
  bool _open = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    if (_controller.text.trim().isNotEmpty) widget.onApply(_controller.text);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: widget.basket,
        builder: (context, _) {
          final basket = widget.basket;
          final code = basket.promoCode;
          if (code != null) {
            return Row(
              key: const ValueKey('promo-applied'),
              children: [
                const Icon(Icons.sell_outlined, size: 20, color: Palette.ok),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    basket.quote == null
                        ? code
                        : '$code · −${formatCents(basket.quote!.discountCents)}',
                    key: const ValueKey('promo-discount'),
                    style: const TextStyle(color: Palette.ok, fontWeight: FontWeight.w600),
                  ),
                ),
                TextButton(
                  onPressed: () {
                    _controller.clear();
                    basket.removePromo();
                  },
                  child: const Text('Remove'),
                ),
              ],
            );
          }
          if (!_open) {
            return Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                key: const ValueKey('promo-open'),
                onPressed: () => setState(() => _open = true),
                child: const Text('Add a promo code'),
              ),
            );
          }
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      key: const ValueKey('promo-input'),
                      controller: _controller,
                      autofocus: true,
                      textCapitalization: TextCapitalization.characters,
                      textInputAction: TextInputAction.done,
                      onSubmitted: (_) => _submit(),
                      decoration: InputDecoration(
                        labelText: 'Promo code',
                        isDense: true,
                        errorText: basket.promoProblem,
                        errorMaxLines: 2,
                        border: const OutlineInputBorder(),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton.tonal(
                    key: const ValueKey('promo-apply'),
                    // The theme makes filled buttons full width; in a row it can't be.
                    style: FilledButton.styleFrom(minimumSize: const Size(88, 48)),
                    onPressed: basket.pricing ? null : _submit,
                    child: Text(basket.pricing ? 'Checking…' : 'Apply'),
                  ),
                ],
              ),
            ],
          );
        },
      );
}
