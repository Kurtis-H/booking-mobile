import 'package:booking_mobile/app.dart';
import 'package:booking_mobile/logic/venue_time.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/harness.dart';

/// Event times in the venue's zone, named (Round 3 portfolio review, A2). The
/// expected text is the venue's, so these fail on a phone set to any other zone
/// if the app falls back to the phone's clock.
void main() {
  group('formatEventTime', () {
    final cases = <(DateTime, String, String)>[
      // Utah: MST in winter, MDT in summer.
      (DateTime.utc(2027, 1, 15, 2), 'America/Denver', 'Thu, Jan 14, 2027, 7:00 PM MST'),
      (DateTime.utc(2027, 7, 15, 1), 'America/Denver', 'Wed, Jul 14, 2027, 7:00 PM MDT'),
      // The same instant at other venues.
      (DateTime.utc(2027, 7, 15, 1), 'America/New_York', 'Wed, Jul 14, 2027, 9:00 PM EDT'),
      (DateTime.utc(2027, 7, 15, 1), 'America/Los_Angeles', 'Wed, Jul 14, 2027, 6:00 PM PDT'),
      (DateTime.utc(2027, 7, 15, 1), 'America/Chicago', 'Wed, Jul 14, 2027, 8:00 PM CDT'),
      (DateTime.utc(2027, 7, 15, 5), 'America/Anchorage', 'Wed, Jul 14, 2027, 9:00 PM AKDT'),
      // Arizona and Hawaii keep standard time all year.
      (DateTime.utc(2027, 7, 15, 1), 'America/Phoenix', 'Wed, Jul 14, 2027, 6:00 PM MST'),
      (DateTime.utc(2027, 7, 15, 5), 'Pacific/Honolulu', 'Wed, Jul 14, 2027, 7:00 PM HST'),
      // Spring forward on 14 March 2027: 1:59 AM MST, then 3:00 AM MDT.
      (DateTime.utc(2027, 3, 14, 8, 59), 'America/Denver', 'Sun, Mar 14, 2027, 1:59 AM MST'),
      (DateTime.utc(2027, 3, 14, 9), 'America/Denver', 'Sun, Mar 14, 2027, 3:00 AM MDT'),
      // Fall back on 7 November 2027: 1:30 AM happens twice.
      (DateTime.utc(2027, 11, 7, 7, 30), 'America/Denver', 'Sun, Nov 7, 2027, 1:30 AM MDT'),
      (DateTime.utc(2027, 11, 7, 8, 30), 'America/Denver', 'Sun, Nov 7, 2027, 1:30 AM MST'),
      // 2028: the second Sunday of March is the 12th, the first of November the 5th.
      (DateTime.utc(2028, 3, 12, 9), 'America/Denver', 'Sun, Mar 12, 2028, 3:00 AM MDT'),
      (DateTime.utc(2028, 11, 5, 8, 30), 'America/Denver', 'Sun, Nov 5, 2028, 1:30 AM MST'),
    ];
    for (final (instant, zone, expected) in cases) {
      test('$instant at a venue in $zone is $expected', () {
        expect(formatEventTime(instant, zone), expected);
      });
    }

    test('a zone the app does not know falls back to the phone, still named', () {
      final local = DateTime.utc(2027, 1, 15, 2).toLocal();
      expect(formatEventTime(DateTime.utc(2027, 1, 15, 2), 'Mars/Olympus_Mons'),
          endsWith(' ${local.timeZoneName}'));
      expect(formatEventTime(DateTime.utc(2027, 1, 15, 2), null), endsWith(local.timeZoneName));
    });
  });

  test("the date badge's day is the venue's day", () {
    // 9 PM in Utah on the 14th is already the 15th in UTC.
    expect(venueDate(DateTime.utc(2027, 1, 15, 4), 'America/Denver').day, 14);
  });

  testWidgets('the events list and event page show the venue time', (tester) async {
    // Event 1 starts at 19:00 UTC on 2 January 2027: noon in Utah.
    await pumpApp(tester);
    expect(find.text('Sat, Jan 2, 2027, 12:00 PM MST'), findsOneWidget);
    await pumpApp(tester, home: eventHome(1));
    expect(find.textContaining('· Sat, Jan 2, 2027, 12:00 PM MST'), findsOneWidget);
  });
}
