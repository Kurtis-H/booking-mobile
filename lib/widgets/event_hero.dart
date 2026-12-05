import 'package:material_ui/material_ui.dart';

import '../api/models.dart';
import '../logic/format.dart';
import '../logic/venue_time.dart';
import '../theme.dart';
import 'date_badge.dart';

/// The event in its own color: date, name, venue and what's left.
class EventHero extends StatelessWidget {
  const EventHero({super.key, required this.event, required this.seats});
  final EventSummary event;
  final List<Seat> seats;

  @override
  Widget build(BuildContext context) {
    const onHue = TextStyle(color: Colors.white);
    final cheapest =
        seats.isEmpty ? null : seats.map((s) => s.priceCents).reduce((a, b) => a < b ? a : b);
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Palette.hueFor(event.id),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          DateBadge(when: event.startsAt, timeZone: event.timeZone),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  event.name,
                  style: Theme.of(context).textTheme.headlineSmall?.copyWith(color: Colors.white),
                ),
                const SizedBox(height: 4),
                Text('${event.venue} · ${formatEventTime(event.startsAt, event.timeZone)}',
                    style: onHue),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 14,
                  children: [
                    Text(
                      '${pluralize(event.availableSeats, 'seat')} available',
                      style: onHue.copyWith(fontWeight: FontWeight.w600),
                    ),
                    if (cheapest != null)
                      Text(
                        'From ${formatCents(cheapest)}',
                        style: onHue.copyWith(fontWeight: FontWeight.w600),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
