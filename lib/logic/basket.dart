import 'package:material_ui/material_ui.dart';

import '../api/booking_api.dart';
import '../api/models.dart';
import 'errors.dart';

/// Products and a promo code for one order, priced by the API.
///
/// The API prices the basket (POST /quote) whenever a code is applied, so the
/// discount shown is the one the order will get. A reply that arrives after a
/// newer change is dropped, so a slow quote can't overwrite a newer one.
class Basket extends ChangeNotifier {
  Basket(this._api);

  final BookingApi _api;
  final Map<int, int> quantities = {};

  /// The applied code, upper case as the API stores it.
  String? promoCode;
  Quote? quote;
  String? promoProblem;
  bool pricing = false;
  int _version = 0;

  int quantityOf(Product product) => quantities[product.id] ?? 0;

  void setQuantity(Product product, int quantity) {
    final clamped = quantity.clamp(0, product.maxQuantity);
    if (clamped == 0) {
      quantities.remove(product.id);
    } else {
      quantities[product.id] = clamped;
    }
    notifyListeners();
  }

  int productsCents(List<Product> catalog) => quantities.entries.fold(0, (sum, e) {
        final product = catalog.where((p) => p.id == e.key).firstOrNull;
        return sum + (product?.priceCents ?? 0) * e.value;
      });

  int get units => quantities.values.fold(0, (a, b) => a + b);

  /// Apply a code: priced by the API before it counts. A code the API refuses
  /// is not kept, and its reason is shown.
  Future<void> applyPromo(String code, List<int> seatIds, String? apiKey) async {
    final wanted = code.trim().toUpperCase();
    if (wanted.isEmpty) return;
    promoProblem = null;
    await _price(seatIds, apiKey, wanted);
  }

  void removePromo() {
    promoCode = null;
    quote = null;
    promoProblem = null;
    // Any quote still on its way is now stale and will be dropped, so nothing
    // else will clear this: without it, Apply stayed on "Checking…".
    pricing = false;
    _version++;
    notifyListeners();
  }

  /// Re-price after the seats or products change, if a code is applied
  /// (only someone signed in can apply one).
  Future<void> reprice(List<int> seatIds, String? apiKey) async {
    final code = promoCode;
    if (code == null) return;
    if (seatIds.isEmpty && quantities.isEmpty) {
      // Nothing to price, and the API refuses an empty quote: keep the code
      // for whatever is picked next, with no discount until then.
      _version++;
      quote = null;
      pricing = false;
      notifyListeners();
      return;
    }
    await _price(seatIds, apiKey, code);
  }

  Future<void> _price(List<int> seatIds, String? apiKey, String code) async {
    final version = ++_version;
    pricing = true;
    notifyListeners();
    try {
      final priced =
          await _api.quote(seatIds, apiKey, products: Map.of(quantities), promoCode: code);
      if (version != _version) return;
      promoCode = code;
      quote = priced;
      promoProblem = null;
    } on ApiException catch (e) {
      if (version != _version) return;
      // 409 is a reason the code can't be used ("That promo code has expired").
      promoProblem = switch (e.statusCode) {
        409 || 404 => e.message,
        // Too many codes tried (pentest BP-10): how long to wait.
        429 => orderErrorMessage(e),
        _ => "We couldn't check that code. Please try again.",
      };
      if (promoCode == code) {
        promoCode = null;
        quote = null;
      } else if (promoCode == null) {
        quote = null;
      }
    } finally {
      if (version == _version) {
        pricing = false;
        notifyListeners();
      }
    }
  }
}
