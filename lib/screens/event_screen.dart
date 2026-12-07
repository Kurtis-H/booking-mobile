import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../api/booking_api.dart';
import '../api/models.dart';
import '../logic/basket.dart';
import '../logic/checkout_key.dart';
import '../logic/clock.dart';
import '../logic/errors.dart';
import '../logic/format.dart';
import '../logic/pending_orders.dart';
import '../logic/selection.dart';
import '../session.dart';
import '../theme.dart';
import '../widgets/checkout_bar.dart';
import '../widgets/event_hero.dart';
import '../widgets/hold_banner.dart';
import '../widgets/payment_fields.dart';
import '../widgets/product_list.dart';
import '../widgets/promo_field.dart';
import '../widgets/seat_map.dart';
import '../widgets/status.dart';
import 'order_screen.dart';
import 'sign_in_screen.dart';

// Tests set the clock through this screen, as before the clock had its own file.
export '../logic/clock.dart' show clockNow;

const seatsPerPage = 100;

class EventScreen extends StatefulWidget {
  const EventScreen({super.key, required this.eventId});
  final int eventId;

  @override
  State<EventScreen> createState() => _EventScreenState();
}

class _EventScreenState extends State<EventScreen> {
  /// Every try of the same basket is one purchase to the API: a retry can't buy twice.
  final _checkoutKey = CheckoutKey();

  EventSummary? _event;
  final List<Seat> _seats = [];

  /// Seats already sold: drawn greyed out in place, so rows keep their shape.
  final List<Seat> _sold = [];

  /// Seats someone holds, possibly you.
  final List<Seat> _held = [];

  /// Your hold on this event, if any, and a ticker for its countdown.
  Hold? _hold;
  Timer? _ticker;
  DateTime _now = currentTime();
  bool _holding = false;

  /// Polite news about the hold ("2 seats held for you for 10 minutes.").
  String? _holdNews;
  bool _moreSeats = false;
  Object? _loadError;
  bool _loading = true;
  bool _loadingMore = false;
  bool _buying = false;
  List<int> _selected = [];
  String? _notice;

  /// The event's add-ons, and what's in the basket besides seats.
  List<Product> _products = const [];
  Basket? _basketOrNull;
  Basket get _basket => _basketOrNull ??= Basket(_api)..addListener(_basketChanged);

  /// The card, when card checkout is on. Seats and add-ons aren't shipped.
  final _card = CardCheckoutForm();

  BookingApi get _api => SessionScope.of(context).api;

  void _basketChanged() {
    if (mounted) setState(() {});
  }

  /// After seats or add-ons change: re-price if a promo code is applied.
  void _repriceBasket() {
    final session = SessionScope.of(context);
    if (session.isSignedIn) unawaited(_basket.reprice(_selected, session.apiKey));
  }

  @override
  void initState() {
    super.initState();
    _card.addListener(_basketChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) => _reload());
  }

  Future<void> _reload() async {
    // Read before any await: the screen may be gone by the time they finish.
    final session = SessionScope.of(context);
    final signedIn = session.isSignedIn;
    final key = session.apiKey;
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      final event = await _api.getEvent(widget.eventId);
      final seats = await _api.listSeats(widget.eventId, limit: seatsPerPage, offset: 0);
      final sold = await _all('sold');
      final held = await _all('held');
      final hold = signedIn ? await _api.getHold(widget.eventId, key) : null;
      // Add-ons are extra: if they can't load, the seats still can be bought.
      final products = await _api.eventProducts(widget.eventId).catchError((_) => <Product>[]);
      if (!mounted) return;
      _products = products;
      _setHold(hold);
      setState(() {
        _held
          ..clear()
          ..addAll(held);
        if (hold != null) _selected = List.of(hold.seatIds);
        _event = event;
        _seats
          ..clear()
          ..addAll(seats);
        _sold
          ..clear()
          ..addAll(sold);
        _moreSeats = seats.length == seatsPerPage;
      });
    } catch (e) {
      if (mounted) setState(() => _loadError = e);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// Every seat with this status, a page at a time. An event has at most 1,000 seats.
  Future<List<Seat>> _all(String status) async {
    final all = <Seat>[];
    while (true) {
      final page = await _api.listSeats(
        widget.eventId,
        limit: seatsPerPage,
        offset: all.length,
        status: status,
      );
      all.addAll(page);
      if (page.length < seatsPerPage) return all;
    }
  }

  Set<int> get _mine => {...?_hold?.seatIds};

  /// Seats you can pick: the available ones, plus the ones you hold.
  List<Seat> get _pickable => [
        ..._seats,
        for (final seat in _held)
          if (_mine.contains(seat.id)) seat.withStatus('available'),
      ];

  List<Seat> get _heldByOthers => [
        for (final seat in _held)
          if (!_mine.contains(seat.id)) seat,
      ];

  bool get _holdMatchesSelection {
    final hold = _hold;
    return hold != null &&
        hold.seatIds.length == _selected.length &&
        hold.seatIds.every(_selected.contains);
  }

  /// Keep the hold, and tick the countdown once a second while there is one.
  void _setHold(Hold? hold) {
    _hold = hold;
    _ticker?.cancel();
    _ticker = null;
    if (hold == null) return;
    _now = currentTime();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) => _tick());
  }

  void _tick() {
    final hold = _hold;
    if (!mounted || hold == null) return;
    setState(() => _now = currentTime());
    if (!_now.isBefore(hold.expiresAt)) {
      setState(() {
        _setHold(null);
        _selected = [];
        _holdNews = null;
        _notice =
            "Your hold ran out, so those seats are back on sale. Pick them again if they're still free.";
      });
      // The seats left the basket: price what's left, without their discount.
      _repriceBasket();
      unawaited(_reload());
    }
  }

  Future<void> _placeHold() async {
    final session = SessionScope.of(context);
    if (!session.isSignedIn) return;
    final key = session.apiKey;
    setState(() {
      _holding = true;
      _notice = null;
    });
    try {
      final hold = await _api.holdSeats(widget.eventId, _selected, key);
      if (!mounted) return;
      setState(() {
        _holdNews = '${pluralize(hold.seatIds.length, 'seat')} held for you for 10 minutes.';
      });
      await _reload();
    } catch (e) {
      if (!mounted) return;
      setState(() => _notice = holdErrorMessage(e));
      if (e is ApiException && e.statusCode == 409) await _reload();
    } finally {
      if (mounted) setState(() => _holding = false);
    }
  }

  Future<void> _release() async {
    final session = SessionScope.of(context);
    if (!session.isSignedIn) return;
    final key = session.apiKey;
    try {
      await _api.releaseHold(widget.eventId, key);
      if (!mounted) return;
      setState(() {
        _setHold(null);
        _selected = [];
        _holdNews = 'Your seats are released.';
      });
      _repriceBasket();
      await _reload();
    } catch (e) {
      if (mounted) setState(() => _notice = holdErrorMessage(e));
    }
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _basketOrNull?.dispose();
    _card.dispose();
    super.dispose();
  }

  Future<void> _loadMore() async {
    setState(() => _loadingMore = true);
    try {
      final more = await _api.listSeats(widget.eventId, limit: seatsPerPage, offset: _seats.length);
      if (!mounted) return;
      setState(() {
        _seats.addAll(more);
        _moreSeats = more.length == seatsPerPage;
      });
    } catch (e) {
      if (mounted) setState(() => _notice = loadErrorMessage(e));
    } finally {
      if (mounted) setState(() => _loadingMore = false);
    }
  }

  void _toggle(int seatId) {
    final result = toggleSeat(_selected, seatId);
    setState(() {
      _selected = result.selected;
      _notice = result.error;
    });
    _repriceBasket();
  }

  Future<void> _buy() async {
    final session = SessionScope.of(context);
    if (!session.isSignedIn) {
      final ok = await Navigator.of(context)
          .push<bool>(MaterialPageRoute(builder: (_) => const SignInScreen()));
      if (ok != true || !mounted) return;
      // Signed in now: with card checkout on, the card fields have just
      // appeared. Let the buyer fill them in before buying.
      if (session.flags.cardCheckout && !_card.ready(ships: false)) return;
    }
    setState(() {
      _buying = true;
      _notice = null;
    });
    // Only what's on goes in the order: a feature switched off while the
    // buyer was choosing takes what they'd picked out with it.
    final products = session.flags.shop ? Map.of(_basket.quantities) : const <int, int>{};
    final promoCode = session.flags.promoCodes ? _basket.promoCode : null;
    final card = session.flags.cardCheckout ? _card.card : null;
    String? key;
    try {
      key = _checkoutKey.keyFor({
        'seats': _selected,
        'products': products.map((id, n) => MapEntry('$id', n)),
        'promo': promoCode,
      });
      final order = await _api.createOrder(
        _selected,
        session.apiKey,
        products: products,
        promoCode: promoCode,
        card: card,
        idempotencyKey: key,
      );
      session.pending.markPlaced(key, order);
      if (!mounted) return;
      await Navigator.of(context).pushReplacement(
        MaterialPageRoute<void>(builder: (_) => OrderScreen(orderId: order.id, justBought: true)),
      );
    } on ApiException catch (e) {
      if (!mounted) return;
      if (e.isOffline && key != null) {
        // Offline: save it to place when the API can be reached, with the
        // same key, so it can't be placed twice. Never with a card.
        if (card != null) {
          setState(() => _notice = PendingOrders.cardNotSaved);
        } else {
          session.pending.save(
            key: key,
            seatIds: List.of(_selected),
            products: products,
            promoCode: promoCode,
          );
          setState(() => _notice = PendingOrders.saved);
        }
        return;
      }
      setState(() => _notice = orderErrorMessage(e));
      if ((e.statusCode == 409 || e.statusCode == 404) && !isCheckoutKeyConflict(e)) {
        setState(() => _selected = []);
        _repriceBasket();
        await _reload();
      } else if (e.statusCode == 403) {
        await session.refreshFlags();
      } else if (e.statusCode == 401) {
        session.signOut();
      }
    } finally {
      if (mounted) setState(() => _buying = false);
    }
  }

  /// Seats and add-ons, less the discount the API quoted for this basket.
  int get _total {
    final flags = SessionScope.of(context).flags;
    final subtotal =
        totalCents(_pickable, _selected) + (flags.shop ? _basket.productsCents(_products) : 0);
    final quote = flags.promoCodes ? _basket.quote : null;
    // The quote is for the current basket unless a newer one is on its way.
    if (quote == null || _basket.pricing) return subtotal;
    return subtotal - quote.discountCents;
  }

  @override
  Widget build(BuildContext context) {
    final session = SessionScope.of(context);
    // With the shop off, add-ons aren't shown or sold (the API refuses them too).
    final addOns = session.flags.shop ? _products : const <Product>[];
    final units = session.flags.shop ? _basket.units : 0;
    final quote = session.flags.promoCodes ? _basket.quote : null;
    final event = _event;
    final paying = session.isSignedIn && session.flags.cardCheckout && _selected.isNotEmpty;
    final waitingForCard = paying && !_card.ready(ships: false);
    return Scaffold(
      // The hero names the event, so the bar names the task.
      appBar: AppBar(title: const Text('Choose seats')),
      body: () {
        if (_loading && event == null) return const LoadingView(label: 'Loading event…');
        if (_loadError != null && event == null) {
          return ErrorView(error: _loadError!, onRetry: _reload);
        }
        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
          children: [
            EventHero(event: event!, seats: _pickable),
            const SizedBox(height: 16),
            Card(
              // Keep the heading, the hint and each seat as their own
              // accessibility nodes; a Card merges its text into one by default.
              semanticContainer: false,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text('Choose your seats', style: Theme.of(context).textTheme.titleMedium),
                    const Text(
                      'Up to $maxSeatsPerOrder seats per order.',
                      style: TextStyle(color: Palette.muted),
                    ),
                    const SizedBox(height: 12),
                    SeatMap(
                      seats: _pickable,
                      sold: _sold,
                      heldByOthers: _heldByOthers,
                      selected: _selected,
                      onToggle: _toggle,
                    ),
                  ],
                ),
              ),
            ),
            if (_moreSeats)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: OutlinedButton(
                  onPressed: _loadingMore ? null : _loadMore,
                  child: Text(_loadingMore ? 'Loading…' : 'Show more seats'),
                ),
              ),
            if (addOns.isNotEmpty || (session.isSignedIn && session.flags.promoCodes)) ...[
              const SizedBox(height: 16),
              Card(
                key: const ValueKey('extras'),
                semanticContainer: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (addOns.isNotEmpty) ...[
                        Text('Add to your seats', style: Theme.of(context).textTheme.titleMedium),
                        const Text(
                          'Parking and drinks need a seat at this event.',
                          style: TextStyle(color: Palette.muted),
                        ),
                        ProductList(
                          products: addOns,
                          basket: _basket,
                          onChanged: _repriceBasket,
                        ),
                      ],
                      if (session.isSignedIn && session.flags.promoCodes)
                        PromoField(
                          basket: _basket,
                          onApply: (code) => _basket.applyPromo(code, _selected, session.apiKey),
                        ),
                    ],
                  ),
                ),
              ),
            ],
            if (paying) ...[
              const SizedBox(height: 16),
              Card(
                key: const ValueKey('payment'),
                semanticContainer: false,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: PaymentFields(form: _card, ships: false),
                ),
              ),
            ],
          ],
        );
      }(),
      bottomNavigationBar: event == null
          ? null
          : CheckoutBar(
              keyPrefix: 'order',
              notice: _notice,
              totalCents: _total,
              breakdown: units > 0 || quote != null
                  ? [
                      if (_selected.isNotEmpty) pluralize(_selected.length, 'seat'),
                      if (units > 0) pluralize(units, 'add-on'),
                      if (quote case final quote? when quote.discountCents > 0)
                        '${_basket.promoCode} −${formatCents(quote.discountCents)}',
                    ].join(' · ')
                  : null,
              onBuy: _selected.isEmpty || _buying || waitingForCard ? null : _buy,
              buyLabel: _buying
                  ? 'Placing order…'
                  : _selected.isEmpty
                      ? 'Select seats to buy'
                      : session.isSignedIn
                          ? 'Buy ${pluralize(_selected.length, 'seat')}'
                          : 'Sign in to buy ${pluralize(_selected.length, 'seat')}',
              below: [
                if (waitingForCard)
                  const Padding(
                    padding: EdgeInsets.only(top: 6),
                    child: Text(
                      'Fill in your card details to buy.',
                      key: ValueKey('card-needed'),
                      style: TextStyle(color: Palette.muted, fontSize: 13),
                    ),
                  ),
                if (session.isSignedIn && _selected.isNotEmpty && !_holdMatchesSelection)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: OutlinedButton(
                      key: const ValueKey('hold-button'),
                      onPressed: _holding ? null : _placeHold,
                      child: Text(
                        _holding
                            ? 'Holding…'
                            : _hold == null
                                ? 'Hold for 10 minutes'
                                : 'Update hold',
                      ),
                    ),
                  ),
                if (_hold case final hold?)
                  HoldBanner(
                    left: hold.expiresAt.difference(_now),
                    onRelease: _release,
                  ),
                if (_holdNews case final news?)
                  Semantics(
                    liveRegion: true,
                    child: Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(
                        news,
                        key: const ValueKey('hold-news'),
                        style: const TextStyle(color: Palette.muted, fontSize: 13),
                      ),
                    ),
                  ),
              ],
            ),
    );
  }
}
