import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../data/models.dart';
import '../data/store.dart';
import 'entry_form.dart';
import 'theme.dart';

final clock = DateFormat.Hm();

/// "Today", "Tomorrow", "Fri 2 Jan".
String dayName(DateTime day, [DateTime? now]) {
  final today = dayOf(now ?? DateTime.now()), diff = DateTime.utc(day.year, day.month, day.day).difference(DateTime.utc(today.year, today.month, today.day)).inDays;
  return switch (diff) { 0 => 'Today', 1 => 'Tomorrow', -1 => 'Yesterday', _ => DateFormat(day.year == today.year ? 'EEE d MMM' : 'EEE d MMM y').format(day) };
}

String minutesLabel(int minutes) => switch (minutes) {
      0 => 'At the time',
      < 60 => '$minutes min before',
      < 1440 when minutes % 60 == 0 => '${minutes ~/ 60} h before',
      < 1440 => '${minutes ~/ 60} h ${minutes % 60} min before',
      1440 => '1 day before',
      _ when minutes % 1440 == 0 => '${minutes ~/ 1440} days before',
      _ => '${minutes ~/ 1440} d ${minutes % 1440 ~/ 60} h before',
    };

/// One task, event or alarm. Tap to open; the circle finishes a task.
class EntryTile extends StatelessWidget {
  const EntryTile(this.store, this.entry, {super.key, this.showDay = false});
  final Store store;
  final Entry entry;
  final bool showDay;

  @override
  Widget build(BuildContext context) {
    final e = entry, scheme = Theme.of(context).colorScheme, color = e.type.color(context), when = e.when, at = e.ringsAt(DateTime.now());
    final time = when == null ? null : e.allDay ? (e.isTask ? null : 'All day') : e.end != null && !e.isTask && dayOf(e.end!) == dayOf(when) && e.end != when ? '${clock.format(when)} – ${clock.format(e.end!)}' : clock.format(when);
    final facts = [e.type.word, if (showDay && when != null) dayName(when), ?time, if (e.location.isNotEmpty) e.location, ?(e.series ?? e).repeat?.label].join(' · ');
    final coming = !e.done && at != null && at.isAfter(DateTime.now());
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Card(
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => openEntry(context, store, e),
          child: Row(children: [
            Container(width: 5, height: 64, color: e.done ? scheme.outlineVariant : color),
            if (e.isTask && !e.done && e.day != null && e.day != e.series!.current(DateTime.now())!.day)
              // Finishing a later time would skip those before it.
              Padding(padding: const EdgeInsets.all(12), child: Icon(Icons.repeat, color: color, semanticLabel: 'Repeats'))
            else if (e.isTask)
              IconButton(
                tooltip: e.done ? 'Mark as not done' : 'Mark as done',
                icon: Icon(e.done ? Icons.check_circle : Icons.radio_button_unchecked, color: e.done ? scheme.outline : color),
                onPressed: () => finish(context, store, e),
              )
            else
              Padding(padding: const EdgeInsets.all(12), child: Icon(e.type.icon, color: color)),
            Expanded(
                child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(e.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, decoration: e.done ? TextDecoration.lineThrough : null, color: e.done ? scheme.outline : null)),
                const SizedBox(height: 2),
                Text(facts, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant)),
              ]),
            )),
            if (coming)
              Padding(
                padding: const EdgeInsets.only(right: 14, left: 8),
                child: Semantics(
                    label: '${e.ring ? 'Rings' : 'Notifies'} at ${clock.format(at)}',
                    excludeSemantics: true,
                    child: Column(children: [
                      Icon(e.ring ? Icons.alarm : Icons.notifications_none, size: 18, color: e.ring ? EntryType.alarm.color(context) : scheme.onSurfaceVariant),
                      Text(clock.format(at), style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant)),
                    ])),
              ),
          ]),
        ),
      ),
    );
  }
}

Future<void> finish(BuildContext context, Store store, Entry e) async {
  final messenger = ScaffoldMessenger.of(context), done = !e.done;
  await store.setDone(e, done);
  if (!done) return;
  messenger
    ..clearSnackBars()
    ..showSnackBar(SnackBar(content: Text('Done: ${e.title}', maxLines: 1, overflow: TextOverflow.ellipsis), persist: false, action: SnackBarAction(label: 'Undo', onPressed: () => store.setDone(e, false))));
}

Future<void> openEntry(BuildContext context, Store store, Entry e) => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => EntryForm(store, type: e.type, entry: e)));
