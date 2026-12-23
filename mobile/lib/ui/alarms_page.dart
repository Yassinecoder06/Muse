import 'package:flutter/material.dart';
import '../data/alarms.dart';
import '../data/models.dart';
import '../data/store.dart';
import 'entry_tile.dart';
import 'theme.dart';

/// "in 3 h 20 min"
String until(DateTime at, DateTime now) {
  final m = (at.difference(now).inSeconds / 60).ceil();
  return switch (m) { < 60 => 'in $m min', < 1440 => 'in ${m ~/ 60} h${m % 60 == 0 ? '' : ' ${m % 60} min'}', _ => 'in ${m ~/ 1440} day${m < 2880 ? '' : 's'}' };
}

/// Everything that will ring or notify, whatever it belongs to.
class AlarmsPage extends StatelessWidget {
  const AlarmsPage(this.store, {super.key});
  final Store store;

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now(), seen = <String>{}, plan = [for (final e in planAlarms(store.entries, now)) if (seen.add(e.id)) e], scheme = Theme.of(context).colorScheme;
    if (plan.isEmpty) return ListView(physics: const AlwaysScrollableScrollPhysics(), children: const [EmptyState(Icons.alarm, 'Nothing will ring', 'Tap + and choose Alarm. Alarms you ask ChatGPT, Claude or Gemini for appear here too.')]);
    return ListView(physics: const AlwaysScrollableScrollPhysics(), padding: const EdgeInsets.fromLTRB(16, 0, 16, 96), children: [
      for (final (i, e) in plan.indexed) ...[
        if (i == 0 || dayOf(plan[i - 1].reminderAt!) != dayOf(e.reminderAt!)) SectionTitle(dayName(e.reminderAt!)),
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Card(
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () => openEntry(context, store, e),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
                child: Row(children: [
                  Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: 10, children: [
                      Text(clock.format(e.reminderAt!), style: TextStyle(fontSize: 32, height: 1.1, fontWeight: FontWeight.w400, color: e.ring ? EntryType.alarm.color(context) : scheme.onSurface)),
                      Text(until(e.reminderAt!, now), style: TextStyle(color: scheme.onSurfaceVariant)),
                    ]),
                    const SizedBox(height: 4),
                    Text(e.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                    const SizedBox(height: 4),
                    Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: 5, children: [
                      Icon(e.type.icon, size: 15, color: e.type.color(context)),
                      Text([e.type.word, if (e.type != EntryType.alarm && e.when != null && !e.allDay) 'at ${clock.format(e.when!)}', if (e.series?.repeat case final r?) '· ${r.label}'].join(' '), style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant)),
                      if (store.onPhone.contains(e.key)) ...[const Icon(Icons.check, size: 15, color: Color(0xFF2E9E6B)), Text('Set on this phone', style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant))]
                      else ...[Icon(Icons.warning_amber, size: 15, color: scheme.error), Text('Not set: check Settings', style: TextStyle(fontSize: 13, color: scheme.error))],
                    ]),
                  ])),
                  Semantics(
                    label: '${e.title}: ring like an alarm',
                    child: Column(children: [
                      Switch(value: e.ring, thumbIcon: WidgetStateProperty.resolveWith((s) => Icon(s.contains(WidgetState.selected) ? Icons.alarm : Icons.notifications_none)), activeTrackColor: EntryType.alarm.color(context), onChanged: (v) => store.saveEntry(e.kind, {'reminder_ring': v}, id: e.id)),
                      Text(e.ring ? 'Rings' : 'Notifies', style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
                    ]),
                  ),
                ]),
              ),
            ),
          ),
        ),
      ],
    ]);
  }
}
