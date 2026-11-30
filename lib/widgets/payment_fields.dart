import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../api/models.dart';
import '../theme.dart';

/// US states, DC and the territories, as the API takes them.
const usStates = [
  'AL', 'AK', 'AZ', 'AR', 'CA', 'CO', 'CT', 'DE', 'DC', 'FL', 'GA', 'HI', 'ID', 'IL', 'IN', //
  'IA', 'KS', 'KY', 'LA', 'ME', 'MD', 'MA', 'MI', 'MN', 'MS', 'MO', 'MT', 'NE', 'NV', 'NH', //
  'NJ', 'NM', 'NY', 'NC', 'ND', 'OH', 'OK', 'OR', 'PA', 'RI', 'SC', 'SD', 'TN', 'TX', 'UT', //
  'VT', 'VA', 'WA', 'WV', 'WI', 'WY', 'PR', 'GU', 'VI', 'AS', 'MP', //
];

/// What's typed into the card and address fields: only ever in memory, for
/// one screen, and gone with it.
class CardCheckoutForm extends ChangeNotifier {
  CardCheckoutForm() {
    for (final c in _controllers) {
      c.addListener(notifyListeners);
    }
  }

  final number = TextEditingController();
  final expiry = TextEditingController();
  final cvc = TextEditingController();
  final name = TextEditingController();
  final line1 = TextEditingController();
  final line2 = TextEditingController();
  final city = TextEditingController();
  final zip = TextEditingController();
  String? _state;

  List<TextEditingController> get _controllers =>
      [number, expiry, cvc, name, line1, line2, city, zip];

  String? get state => _state;
  set state(String? value) {
    _state = value;
    notifyListeners();
  }

  /// The card to send, or null while it isn't filled in. Only the shape is
  /// checked here; the API checks the rest (the checksum, that it's a test
  /// card, the expiry) and says what's wrong.
  CardDetails? get card {
    final digits = number.text.replaceAll(RegExp(r'[\s-]'), '');
    final exp = RegExp(r'^\s*(\d{1,2})\s*/\s*(\d{2}|\d{4})\s*$').firstMatch(expiry.text);
    final code = cvc.text.trim();
    if (!RegExp(r'^\d{12,19}$').hasMatch(digits) ||
        exp == null ||
        !RegExp(r'^\d{3,4}$').hasMatch(code)) {
      return null;
    }
    final month = int.parse(exp.group(1)!);
    final yearText = exp.group(2)!;
    final year = yearText.length == 2 ? 2000 + int.parse(yearText) : int.parse(yearText);
    if (month < 1 || month > 12) return null;
    return CardDetails(number: digits, expMonth: month, expYear: year, cvc: code);
  }

  /// The address to send, or null while a required part is missing.
  ShippingAddress? get address {
    final postal = zip.text.trim();
    if (name.text.trim().isEmpty ||
        line1.text.trim().isEmpty ||
        city.text.trim().isEmpty ||
        _state == null ||
        !RegExp(r'^\d{5}(-\d{4})?$').hasMatch(postal)) {
      return null;
    }
    final second = line2.text.trim();
    return ShippingAddress(
      name: name.text.trim(),
      line1: line1.text.trim(),
      line2: second.isEmpty ? null : second,
      city: city.text.trim(),
      state: _state!,
      postalCode: postal,
    );
  }

  /// Everything needed to buy: a card, and an address when there's merch.
  bool ready({required bool ships}) => card != null && (!ships || address != null);

  @override
  void dispose() {
    for (final c in _controllers) {
      c.dispose();
    }
    super.dispose();
  }
}

/// Card fields, and address fields when [ships]. The demo's card processor
/// takes test cards only, so the fields say so, and which one to use.
class PaymentFields extends StatelessWidget {
  const PaymentFields({super.key, required this.form, required this.ships});

  final CardCheckoutForm form;
  final bool ships;

  @override
  Widget build(BuildContext context) {
    final title = Theme.of(context).textTheme.titleMedium;
    const gap = SizedBox(height: 10);
    final digits = FilteringTextInputFormatter.allow(RegExp(r'[0-9 -]'));
    return AutofillGroup(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Pay by card', style: title),
          const Text(
            'Test cards only: use 4242 4242 4242 4242, any future date and any 3 digits. '
            'Never enter a real card.',
            key: ValueKey('test-cards'),
            style: TextStyle(color: Palette.muted),
          ),
          gap,
          TextField(
            key: const ValueKey('card-number'),
            controller: form.number,
            decoration: const InputDecoration(
              labelText: 'Card number',
              hintText: '4242 4242 4242 4242',
            ),
            keyboardType: TextInputType.number,
            inputFormatters: [digits, LengthLimitingTextInputFormatter(23)],
            autofillHints: const [AutofillHints.creditCardNumber],
            autocorrect: false,
            enableSuggestions: false,
          ),
          gap,
          Row(
            children: [
              Expanded(
                child: TextField(
                  key: const ValueKey('card-expiry'),
                  controller: form.expiry,
                  decoration: const InputDecoration(labelText: 'Expiry (MM/YY)', hintText: '12/30'),
                  keyboardType: TextInputType.datetime,
                  inputFormatters: [LengthLimitingTextInputFormatter(7)],
                  autofillHints: const [AutofillHints.creditCardExpirationDate],
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: TextField(
                  key: const ValueKey('card-cvc'),
                  controller: form.cvc,
                  decoration: const InputDecoration(labelText: 'Security code', hintText: '123'),
                  keyboardType: TextInputType.number,
                  inputFormatters: [
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(4),
                  ],
                  autofillHints: const [AutofillHints.creditCardSecurityCode],
                  obscureText: true,
                ),
              ),
            ],
          ),
          if (ships) ...[
            const SizedBox(height: 18),
            Text('Ship merch to', style: title),
            gap,
            TextField(
              key: const ValueKey('ship-name'),
              controller: form.name,
              decoration: const InputDecoration(labelText: 'Full name'),
              autofillHints: const [AutofillHints.name],
              textCapitalization: TextCapitalization.words,
            ),
            gap,
            TextField(
              key: const ValueKey('ship-line1'),
              controller: form.line1,
              decoration: const InputDecoration(labelText: 'Street address'),
              autofillHints: const [AutofillHints.streetAddressLine1],
            ),
            gap,
            TextField(
              key: const ValueKey('ship-line2'),
              controller: form.line2,
              decoration: const InputDecoration(labelText: 'Apartment, suite (optional)'),
              autofillHints: const [AutofillHints.streetAddressLine2],
            ),
            gap,
            TextField(
              key: const ValueKey('ship-city'),
              controller: form.city,
              decoration: const InputDecoration(labelText: 'City'),
              autofillHints: const [AutofillHints.addressCity],
              textCapitalization: TextCapitalization.words,
            ),
            gap,
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: DropdownButtonFormField<String>(
                    key: const ValueKey('ship-state'),
                    initialValue: form.state,
                    decoration: const InputDecoration(labelText: 'State'),
                    items: [
                      for (final s in usStates) DropdownMenuItem(value: s, child: Text(s)),
                    ],
                    onChanged: (value) => form.state = value,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextField(
                    key: const ValueKey('ship-zip'),
                    controller: form.zip,
                    decoration: const InputDecoration(labelText: 'ZIP code'),
                    keyboardType: TextInputType.number,
                    inputFormatters: [LengthLimitingTextInputFormatter(10)],
                    autofillHints: const [AutofillHints.postalCode],
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
