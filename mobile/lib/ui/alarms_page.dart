import 'package:flutter/material.dart';
import '../data/alarms.dart';
import '../data/models.dart';
import '../data/store.dart';
import 'bird.dart';
import 'entry_tile.dart';
import 'theme.dart';

/// "in 3 h 20 min"
String until(DateTime at, DateTime now) {
  final m = (at.difference(now).inSeconds / 60).ceil();
  return switch (m) { < 60 => 'in $m min', < 1440 => 'in ${m ~/ 60} h${m % 60 == 0 ? '' : ' ${m % 60} min'}', _ => 'in ${m ~/ 1440} day${m < 2880 ? '' : 's'}' };
}

/// Everything that will ring or notify, whatever it belongs to.
class AlarmsPage extends StatelessWidget {
  const AlarmsPage(this.store, {super.key, required this.settings});
  final Store store;
  final Widget settings;

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now(), seen = <String>{}, plan = [for (final e in planAlarms(store.entries, now)) if (seen.add(e.id)) e], scheme = Theme.of(context).colorScheme;
    final head = PageHead(const Text('Alarms'), actions: [settings]);
    if (plan.isEmpty) return ListView(physics: const AlwaysScrollableScrollPhysics(), children: [head, const EmptyState(BirdPose.sleep, 'Nothing will ring', 'Tap + and choose Alarm. Alarms you ask ChatGPT, Claude or Gemini for appear here too.')]);
    return ListView(physics: const AlwaysScrollableScrollPhysics(), padding: const EdgeInsets.only(bottom: 28), children: [
      head,
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 22),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          for (final (i, e) in plan.indexed) ...[
            if (i == 0 || dayOf(plan[i - 1].reminderAt!) != dayOf(e.reminderAt!)) SectionTitle(groupName(e.reminderAt!, now)),
            InkWell(
              onTap: () => openEntry(context, store, e),
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 10),
                decoration: BoxDecoration(border: Border(bottom: BorderSide(color: scheme.outlineVariant))),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: 12, children: [
                    // Ruby rings until you stop it; the others show a notification.
                    Text(clock.format(e.reminderAt!), style: TextStyle(fontSize: 36, height: 1.15, letterSpacing: -1.4, fontWeight: FontWeight.w700, color: e.ring ? scheme.error : scheme.onSurface)),
                    Text('${e.ring ? 'Rings' : 'Notifies'}${i == 0 ? ' ${until(e.reminderAt!, now)}' : ''}', style: TextStyle(fontSize: 16, color: scheme.onSurfaceVariant)),
                  ]),
                  Text([
                    '${e.title}${e.when != null && !e.allDay && e.when != e.reminderAt ? ' at ${clock.format(e.when!)}' : ''}',
                    if (e.series?.repeat case final r?) repeatWords(r),
                  ].join(', '), maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 17, height: 1.3)),
                  if (!store.onPhone.contains(e.key)) Text('Not set on this phone yet. Check Settings.', style: TextStyle(fontSize: 15, height: 1.4, fontWeight: FontWeight.w600, color: scheme.error)),
                ]),
              ),
            ),
          ],
        ]),
      ),
    ]);
  }
}
