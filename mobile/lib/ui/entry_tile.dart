import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../data/models.dart';
import '../data/repeat.dart';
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

/// "Today", "Tomorrow", "Monday 28", "Monday 4 January".
String groupName(DateTime day, [DateTime? now]) {
  final today = now ?? DateTime.now(), name = dayName(day, today);
  if (const ['Today', 'Tomorrow', 'Yesterday'].contains(name)) return name;
  return DateFormat(day.year != today.year ? 'EEEE d MMMM y' : day.month != today.month ? 'EEEE d MMMM' : 'EEEE d').format(day);
}

/// "every day", "Monday to Friday": a repeat, inside a sentence.
String repeatWords(Repeat r) => r.label.replaceFirst('Every', 'every').replaceFirst('Weekdays', 'Monday to Friday').replaceFirst('Monthly', 'monthly');

/// "Since yesterday", "Since Tuesday", "Since 2 December".
String _since(DateTime day) {
  final now = DateTime.now(), days = DateTime.utc(now.year, now.month, now.day).difference(DateTime.utc(day.year, day.month, day.day)).inDays;
  return 'Since ${days == 1 ? 'yesterday' : days < 7 ? DateFormat.EEEE().format(day) : DateFormat(day.year == now.year ? 'd MMMM' : 'd MMMM y').format(day)}';
}

/// One task, event or alarm: when, what, and the leaf that finishes a task.
/// Tap to open. Ruby means that it is late, or rings at this time.
class EntryTile extends StatelessWidget {
  const EntryTile(this.store, this.entry, {super.key, this.late = false, this.day});
  final Store store;
  final Entry entry;
  final bool late;
  final DateTime? day; // the day it is listed under, for something that lasts longer

  @override
  Widget build(BuildContext context) {
    final e = entry, now = DateTime.now(), scheme = Theme.of(context).colorScheme, when = e.when, at = e.ringsAt(now), end = e.isTask ? null : e.end;
    final coming = !e.done && at != null && at.isAfter(now), onTime = coming && !e.allDay && at == when;
    final started = when != null && !e.isTask && dayOf(when).isBefore(day ?? dayOf(now)), many = when != null && end != null && dayOf(end).isAfter(dayOf(when));
    final lead = late ? 'Late' : when == null ? '' : e.allDay || started ? (e.isTask ? (dayOf(when) == dayOf(now) ? 'Today' : 'To do') : 'All day') : clock.format(when);
    final facts = [
      if (late) _since(when!),
      if (e.location.isNotEmpty) e.location,
      if (end != null && end != when && (many || !e.allDay)) 'until ${many ? dayName(end) : clock.format(end)}',
      if (coming) onTime ? (e.ring ? 'rings until you stop it' : 'notifies you') : '${e.ring ? 'rings' : 'notifies'} at ${dayOf(at) == dayOf(when ?? at) ? '' : '${dayName(at)} '}${clock.format(at)}',
      if ((e.series ?? e).repeat case final r?) repeatWords(r),
    ].join(', ');
    final ruby = !e.done && (late || onTime && e.ring);
    return InkWell(
      onTap: () => openEntry(context, store, e),
      child: Container(
        constraints: const BoxConstraints(minHeight: 54),
        decoration: BoxDecoration(border: Border(bottom: BorderSide(color: scheme.outlineVariant))),
        child: Row(children: [
          SizedBox(
            width: lead.isEmpty ? 0 : 62 * MediaQuery.textScalerOf(context).scale(10) / 10,
            child: Text(lead, style: TextStyle(fontSize: 16, fontWeight: ruby ? FontWeight.w700 : FontWeight.w400, color: ruby ? scheme.error : scheme.onSurfaceVariant)),
          ),
          Expanded(
              child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(e.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 17, height: 1.25, fontWeight: e.done ? FontWeight.w400 : FontWeight.w600, decoration: e.done ? TextDecoration.lineThrough : null, color: e.done ? scheme.onSurfaceVariant : null)),
              if (facts.isNotEmpty && !e.done) Text(facts[0].toUpperCase() + facts.substring(1), maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15, height: 1.3, color: scheme.onSurfaceVariant)),
            ]),
          )),
          if (e.isTask && !e.done && e.day != null && e.day != e.series!.current(now)!.day)
            // Finishing a later time would skip those before it.
            Padding(padding: const EdgeInsets.all(12), child: Icon(Icons.repeat, size: 22, color: scheme.onSurfaceVariant, semanticLabel: 'Repeats'))
          else if (e.isTask)
            LeafCheck(e.done, onPressed: () => finish(context, store, e)),
        ]),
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
