import 'format.dart';

/// Event times in the venue's time zone (Round 3 portfolio review, A2).
///
/// The API sends each event's start as an instant and its venue's IANA zone,
/// one of the 7 US zones it accepts. Shown in the phone's own zone, a 7 PM show
/// in Utah read as 9 PM to a buyer in New York, with no zone named.
///
/// The US rules are written out here instead of pulling in a time zone
/// database: since 2007, daylight time runs from 2 AM local on the second
/// Sunday of March to 2 AM local on the first Sunday of November, and Arizona
/// and Hawaii don't keep it. Tests check both changes against known instants.

class _Zone {
  const _Zone(this.standardHours, this.standard, [this.daylight]);

  /// Hours from UTC in standard time: -7 for Mountain.
  final int standardHours;
  final String standard;

  /// The daylight abbreviation, or null for a zone without daylight time.
  final String? daylight;
}

const _zones = {
  'America/New_York': _Zone(-5, 'EST', 'EDT'),
  'America/Chicago': _Zone(-6, 'CST', 'CDT'),
  'America/Denver': _Zone(-7, 'MST', 'MDT'),
  'America/Phoenix': _Zone(-7, 'MST'),
  'America/Los_Angeles': _Zone(-8, 'PST', 'PDT'),
  'America/Anchorage': _Zone(-9, 'AKST', 'AKDT'),
  'Pacific/Honolulu': _Zone(-10, 'HST'),
};

/// The [n]th Sunday of [month] in [year], as a UTC date at midnight.
DateTime _nthSunday(int year, int month, int n) {
  final first = DateTime.utc(year, month);
  final toSunday = (DateTime.sunday - first.weekday) % 7;
  return first.add(Duration(days: toSunday + 7 * (n - 1)));
}

/// Whether US daylight time is on at [instant] in a zone [standardHours] from UTC.
bool _daylight(DateTime instant, int standardHours) {
  final year = instant.year;
  // 2 AM standard time on the second Sunday of March...
  final starts = _nthSunday(year, 3, 2).add(Duration(hours: 2 - standardHours));
  // ...to 2 AM daylight time (one hour less behind UTC) on the first Sunday of November.
  final ends = _nthSunday(year, 11, 1).add(Duration(hours: 2 - (standardHours + 1)));
  return !instant.isBefore(starts) && instant.isBefore(ends);
}

/// The wall clock at the venue for [instant] (a UTC DateTime whose fields are the
/// venue's date and time), and the zone's abbreviation then. Null for a zone this
/// app doesn't know.
({DateTime wall, String abbreviation})? venueTime(DateTime instant, String? timeZone) {
  final zone = _zones[timeZone];
  if (zone == null) return null;
  final utc = instant.toUtc();
  final daylight = zone.daylight != null && _daylight(utc, zone.standardHours);
  final hours = zone.standardHours + (daylight ? 1 : 0);
  return (
    wall: utc.add(Duration(hours: hours)),
    abbreviation: daylight ? zone.daylight! : zone.standard,
  );
}

/// "Thu, Jan 14, 2027, 7:00 PM MST": when an event starts at its venue, with the
/// zone named. An event without a zone this app knows is shown in the phone's
/// own zone, still named, so the reader knows which time it is.
String formatEventTime(DateTime instant, String? timeZone) {
  final venue = venueTime(instant, timeZone);
  if (venue == null) {
    final local = instant.toLocal();
    return '${formatDateTime(local)} ${local.timeZoneName}';
  }
  return '${formatDateTime(venue.wall, utc: true)} ${venue.abbreviation}';
}

/// The venue's calendar date for [instant], for the date badge: a 9 PM show in
/// Utah is on the 14th even when it's already the 15th in New York or UTC.
DateTime venueDate(DateTime instant, String? timeZone) =>
    venueTime(instant, timeZone)?.wall ?? instant.toLocal();
