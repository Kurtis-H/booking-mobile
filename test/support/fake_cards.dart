// The booking API's card checkout rules (app/payments.py), for FakeBackend.
// test/fake_backend_contract_test.dart keeps the two in step.

const testCards = <String, (String brand, String outcome)>{
  '4242424242424242': ('visa', 'approved'),
  '5555555555554444': ('mastercard', 'approved'),
  '378282246310005': ('amex', 'approved'),
  '6011111111111117': ('discover', 'approved'),
  '4000000000000002': ('visa', 'declined'),
  '4000000000009995': ('visa', 'insufficient_funds'),
  '4000000000000127': ('visa', 'incorrect_cvc'),
  '4000000000000069': ('visa', 'expired_card'),
  '4000000000000119': ('visa', 'processor_error'),
};

const declines = <String, (int status, String detail)>{
  'declined': (402, 'Your card was declined. Try another card.'),
  'insufficient_funds': (402, 'Your card has insufficient funds. Try another card.'),
  'incorrect_cvc': (402, 'The security code is incorrect. Check it and try again.'),
  'expired_card': (402, 'Your card has expired. Try another card.'),
  'processor_error': (
    502,
    'The payment service had a problem and you were not charged. Please try again.'
  ),
};

const testCardsOnly =
    'This demo only takes test cards, such as 4242 4242 4242 4242. Never enter a real card.';

const fakeUsStates = {
  'AL', 'AK', 'AZ', 'AR', 'CA', 'CO', 'CT', 'DE', 'DC', 'FL', 'GA', 'HI', 'ID', 'IL', 'IN', //
  'IA', 'KS', 'KY', 'LA', 'ME', 'MD', 'MA', 'MI', 'MN', 'MS', 'MO', 'MT', 'NE', 'NV', 'NH', //
  'NJ', 'NM', 'NY', 'NC', 'ND', 'OH', 'OK', 'OR', 'PA', 'RI', 'SC', 'SD', 'TN', 'TX', 'UT', //
  'VT', 'VA', 'WA', 'WV', 'WI', 'WY', 'PR', 'GU', 'VI', 'AS', 'MP', //
};

String digitsOf(String number) => number.replaceAll(RegExp(r'[ -]'), '');

bool _luhnOk(String digits) {
  var total = 0;
  final reversed = digits.split('').reversed.toList();
  for (var i = 0; i < reversed.length; i++) {
    var d = int.parse(reversed[i]);
    if (i.isOdd) {
      d *= 2;
      if (d > 9) d -= 9;
    }
    total += d;
  }
  return total % 10 == 0;
}

/// Why the card can't be used, in the API's words; null if it can.
String? cardProblem(Map<String, dynamic> card, {DateTime? now}) {
  final digits = digitsOf(card['number'] as String);
  if (!RegExp(r'^[0-9]{12,19}$').hasMatch(digits)) return 'Enter the card number: 12 to 19 digits.';
  if (!_luhnOk(digits)) return "That card number isn't valid. Check it and try again.";
  final known = testCards[digits];
  if (known == null) return testCardsOnly;
  final today = (now ?? DateTime.now()).toUtc();
  final year = card['exp_year'] as int;
  final month = card['exp_month'] as int;
  if (year < today.year || (year == today.year && month < today.month)) {
    return 'That card has expired. Check the expiry date.';
  }
  if (year > today.year + 20) return 'Check the expiry year.';
  final wanted = known.$1 == 'amex' ? 4 : 3;
  if (!RegExp('^[0-9]{$wanted}\$').hasMatch(card['cvc'] as String)) {
    return 'Enter the $wanted-digit security code.';
  }
  return null;
}
