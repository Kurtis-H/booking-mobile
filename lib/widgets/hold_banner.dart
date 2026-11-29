import 'package:material_ui/material_ui.dart';

import '../logic/format.dart';
import '../theme.dart';

/// "Held for you · 9:41", with a way to let the seats go. The ticking time
/// isn't a live region, so TalkBack doesn't read it out every second.
class HoldBanner extends StatelessWidget {
  const HoldBanner({super.key, required this.left, required this.onRelease});
  final Duration left;
  final VoidCallback onRelease;

  @override
  Widget build(BuildContext context) => Container(
        key: const ValueKey('hold-banner'),
        margin: const EdgeInsets.only(top: 8),
        padding: const EdgeInsets.fromLTRB(12, 2, 4, 2),
        decoration: BoxDecoration(
          color: Palette.accentSoft,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(
          children: [
            const Icon(Icons.schedule, size: 18, color: Palette.accent),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                'Held for you · ${formatCountdown(left)}',
                key: const ValueKey('hold-time-left'),
                style: const TextStyle(color: Palette.accent, fontWeight: FontWeight.w600),
              ),
            ),
            TextButton(onPressed: onRelease, child: const Text('Release')),
          ],
        ),
      );
}
