/// Data shapes returned by the booking API. Money is always whole cents.
library;

import '../logic/format.dart';

typedef Json = Map<String, dynamic>;

class EventSummary {
  const EventSummary({
    required this.id,
    required this.name,
    required this.venue,
    required this.startsAt,
    required this.availableSeats,
    this.timeZone,
  });

  factory EventSummary.fromJson(Json json) => EventSummary(
        id: json['id'] as int,
        name: json['name'] as String,
        venue: json['venue'] as String,
        startsAt: DateTime.parse(json['starts_at'] as String),
        availableSeats: json['available_seats'] as int,
        timeZone: json['time_zone'] as String?,
      );

  final int id;
  final String name;
  final String venue;
  final DateTime startsAt;
  final int availableSeats;

  /// The venue's IANA time zone, such as America/Denver; null from an older API.
  final String? timeZone;
}

class EventPage {
  const EventPage({required this.items, required this.total});

  factory EventPage.fromJson(Json json) => EventPage(
        items:
            (json['items'] as List<dynamic>).map((e) => EventSummary.fromJson(e as Json)).toList(),
        total: json['total'] as int,
      );

  final List<EventSummary> items;
  final int total;
}

class Seat {
  const Seat({
    required this.id,
    required this.label,
    required this.priceCents,
    required this.status,
    this.section = 'General',
    String? row,
    int? number,
  })  : row = row ?? '',
        _number = number;

  factory Seat.fromJson(Json json) => Seat(
        id: json['id'] as int,
        label: json['label'] as String,
        priceCents: json['price_cents'] as int,
        status: json['status'] as String,
        // Older API versions send only the label; the app copes without the rest.
        section: json['section'] as String? ?? 'General',
        row: json['row'] as String?,
        number: json['number'] as int?,
      );

  final int id;

  /// "R3-12" or "A-7": the row, a dash, then the seat number.
  final String label;
  final int priceCents;
  final String status;

  /// The price tier the seat is in, such as "Orchestra". "General" for a plain block.
  final String section;
  final String row;
  final int? _number;

  /// The seat's number in its row, from the API or else read from the label.
  String get number => _number?.toString() ?? label.split('-').last;

  /// The row, from the API or else read from the label.
  String get rowName => row.isNotEmpty ? row : label.split('-').first;

  /// The same seat with another status, such as a seat you hold shown as one you can buy.
  Seat withStatus(String newStatus) => Seat(
        id: id,
        label: label,
        priceCents: priceCents,
        status: newStatus,
        section: section,
        row: row,
        number: _number,
      );
}

class OrderItem {
  const OrderItem({required this.seatId, required this.label, required this.priceCents});

  factory OrderItem.fromJson(Json json) => OrderItem(
        seatId: json['seat_id'] as int,
        // Older API versions don't send the label; fall back to the id.
        label: json['label'] as String? ?? '#${json['seat_id']}',
        priceCents: json['price_cents'] as int,
      );

  final int seatId;

  /// The seat as the buyer saw it, such as "R3-12".
  final String label;
  final int priceCents;
}

/// A product line in an order: parking, a drink voucher, a T-shirt.
class OrderProduct {
  const OrderProduct({
    required this.productId,
    required this.name,
    required this.quantity,
    required this.priceCents,
  });

  factory OrderProduct.fromJson(Json json) => OrderProduct(
        productId: json['product_id'] as int,
        name: json['name'] as String,
        quantity: json['quantity'] as int,
        priceCents: json['price_cents'] as int,
      );

  final int productId;
  final String name;
  final int quantity;

  /// The unit price paid.
  final int priceCents;

  int get lineCents => priceCents * quantity;
}

class Order {
  const Order({
    required this.id,
    required this.totalCents,
    required this.createdAt,
    required this.items,
    this.reference = '',
    this.products = const [],
    this.discountCents = 0,
    this.promoCode,
    this.status = 'paid',
    this.cancelBy,
    this.cancelledAt,
    this.refundCents = 0,
    this.payment,
    this.shippingAddress,
  });

  /// Fields newer than the app's first release are optional, so an older API
  /// still works: no reference, no products, never cancelled.
  factory Order.fromJson(Json json) => Order(
        id: json['id'] as int,
        reference: json['reference'] as String? ?? '',
        totalCents: json['total_cents'] as int,
        createdAt: DateTime.parse(json['created_at'] as String),
        items: (json['items'] as List<dynamic>).map((e) => OrderItem.fromJson(e as Json)).toList(),
        products: (json['products'] as List<dynamic>? ?? const [])
            .map((e) => OrderProduct.fromJson(e as Json))
            .toList(),
        discountCents: json['discount_cents'] as int? ?? 0,
        promoCode: json['promo_code'] as String?,
        status: json['status'] as String? ?? 'paid',
        cancelBy: _date(json['cancel_by']),
        cancelledAt: _date(json['cancelled_at']),
        refundCents: json['refund_cents'] as int? ?? 0,
        payment: json['payment'] is Map ? PaymentSummary.fromJson(json['payment'] as Json) : null,
        shippingAddress: json['shipping_address'] is Map
            ? ShippingAddress.fromJson(json['shipping_address'] as Json)
            : null,
      );

  static DateTime? _date(Object? value) => value is String ? DateTime.parse(value) : null;

  final int id;

  /// What the buyer quotes to support, such as "BK-7Q4M-2X9C".
  final String reference;
  final int totalCents;
  final DateTime createdAt;

  /// The seats.
  final List<OrderItem> items;
  final List<OrderProduct> products;
  final int discountCents;
  final String? promoCode;

  /// "paid" or "cancelled".
  final String status;

  /// Cancel before this for a full refund; null when there's no deadline (merch only).
  final DateTime? cancelBy;
  final DateTime? cancelledAt;
  final int refundCents;

  /// The card paid with; null for orders placed without card checkout.
  final PaymentSummary? payment;

  /// Where the merch goes; null when nothing is shipped.
  final ShippingAddress? shippingAddress;

  bool get isCancelled => status == 'cancelled';

  /// Whether the buyer can still cancel it themselves at [now].
  bool canCancelAt(DateTime now) => !isCancelled && (cancelBy == null || now.isBefore(cancelBy!));

  /// "2 seats", "2 seats, 1 item", "3 items".
  String get summary {
    final units = products.fold<int>(0, (sum, p) => sum + p.quantity);
    return [
      if (items.isNotEmpty) pluralize(items.length, 'seat'),
      if (units > 0) pluralize(units, 'item'),
    ].join(', ');
  }
}

/// Something sold besides seats: an add-on for one event, or merch.
class Product {
  const Product({
    required this.id,
    required this.eventId,
    required this.name,
    required this.description,
    required this.category,
    required this.priceCents,
    required this.stockLeft,
    required this.maxPerOrder,
  });

  factory Product.fromJson(Json json) => Product(
        id: json['id'] as int,
        eventId: json['event_id'] as int?,
        name: json['name'] as String,
        description: json['description'] as String? ?? '',
        category: json['category'] as String,
        priceCents: json['price_cents'] as int,
        stockLeft: json['stock_left'] as int?,
        maxPerOrder: json['max_per_order'] as int,
      );

  final int id;

  /// The event this is an add-on for; null for merch.
  final int? eventId;
  final String name;
  final String description;

  /// "parking", "food", "merch" and so on.
  final String category;
  final int priceCents;

  /// How many are left; null means there's no limit.
  final int? stockLeft;
  final int maxPerOrder;

  bool get soldOut => stockLeft == 0;

  /// The most one order can have: the per-order limit, or what's left if less.
  int get maxQuantity =>
      stockLeft == null ? maxPerOrder : (stockLeft! < maxPerOrder ? stockLeft! : maxPerOrder);
}

/// What a basket costs, promo code applied, before it's bought.
class Quote {
  const Quote({required this.subtotalCents, required this.discountCents, required this.totalCents});

  factory Quote.fromJson(Json json) => Quote(
        subtotalCents: json['subtotal_cents'] as int,
        discountCents: json['discount_cents'] as int,
        totalCents: json['total_cents'] as int,
      );

  final int subtotalCents;
  final int discountCents;
  final int totalCents;
}

/// Seats you hold for an event, and when the hold ends.
class Hold {
  const Hold({required this.eventId, required this.seatIds, required this.expiresAt});

  factory Hold.fromJson(Json json) => Hold(
        eventId: json['event_id'] as int,
        seatIds: (json['seat_ids'] as List<dynamic>).cast<int>(),
        expiresAt: DateTime.parse(json['expires_at'] as String),
      );

  final int eventId;
  final List<int> seatIds;
  final DateTime expiresAt;
}

/// Which features are on for the caller (GET /flags). A feature being rolled
/// out answers per buyer, so it's asked again on sign-in and sign-out.
class Flags {
  const Flags({required this.shop, required this.promoCodes, this.cardCheckout = false});

  factory Flags.fromJson(Json json) => Flags(
        shop: json['shop'] as bool? ?? true,
        promoCodes: json['promo_codes'] as bool? ?? true,
        // Off unless the API says so: an older API has no card checkout.
        cardCheckout: json['card_checkout'] as bool? ?? false,
      );

  /// What the API answers when nothing has been turned down, and what the
  /// app assumes until it hears otherwise: the API enforces flags itself.
  /// Card checkout starts off, as it does in the API.
  static const allOn = Flags(shop: true, promoCodes: true);

  final bool shop;
  final bool promoCodes;

  /// Paying by card, with a shipping address for merch.
  final bool cardCheckout;
}

/// A card to pay with. Test cards only; only its brand and last four digits
/// are ever kept by the API. Held in memory for one order, never stored.
class CardDetails {
  const CardDetails({
    required this.number,
    required this.expMonth,
    required this.expYear,
    required this.cvc,
  });

  final String number;
  final int expMonth;
  final int expYear;
  final String cvc;

  Json toJson() => {'number': number, 'exp_month': expMonth, 'exp_year': expYear, 'cvc': cvc};

  /// Keeps the number and code out of logs and error reports.
  @override
  String toString() =>
      'CardDetails(****${number.length >= 4 ? number.substring(number.length - 4) : ''})';
}

/// Where merch is shipped: US addresses only.
class ShippingAddress {
  const ShippingAddress({
    required this.name,
    required this.line1,
    this.line2,
    required this.city,
    required this.state,
    required this.postalCode,
    this.country = 'US',
  });

  factory ShippingAddress.fromJson(Json json) => ShippingAddress(
        name: json['name'] as String,
        line1: json['line1'] as String,
        line2: json['line2'] as String?,
        city: json['city'] as String,
        state: json['state'] as String,
        postalCode: json['postal_code'] as String,
        country: json['country'] as String? ?? 'US',
      );

  final String name;
  final String line1;
  final String? line2;
  final String city;
  final String state;
  final String postalCode;
  final String country;

  Json toJson() => {
        'name': name,
        'line1': line1,
        if (line2 != null) 'line2': line2,
        'city': city,
        'state': state,
        'postal_code': postalCode,
        'country': country,
      };
}

/// How an order was paid: all the API keeps of a card.
class PaymentSummary {
  const PaymentSummary({required this.brand, required this.last4});

  factory PaymentSummary.fromJson(Json json) =>
      PaymentSummary(brand: json['brand'] as String, last4: json['last4'] as String);

  final String brand;
  final String last4;

  /// "Visa ending 4242".
  String get label => '${_brands[brand] ?? brand} ending $last4';

  static const _brands = {
    'visa': 'Visa',
    'mastercard': 'Mastercard',
    'amex': 'American Express',
    'discover': 'Discover',
  };
}

/// A new session, from signing in or creating an account.
class SignedIn {
  const SignedIn({required this.token, required this.expiresAt});

  factory SignedIn.fromJson(Json json) => SignedIn(
        token: json['token'] as String,
        expiresAt: DateTime.parse(json['expires_at'] as String),
      );

  final String token;
  final DateTime expiresAt;
}
