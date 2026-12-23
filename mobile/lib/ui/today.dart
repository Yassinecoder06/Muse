import 'package:flutter/material.dart';
import '../data/models.dart';
import '../data/store.dart';
import 'entry_tile.dart';
import 'theme.dart';

int byTime(Entry a, Entry b) {
  final x = a.when ?? DateTime(9999), y = b.when ?? DateTime(9999);
  final day = dayOf(x).compareTo(dayOf(y));
  if (day != 0) return day;
  if (a.allDay != b.allDay) return a.allDay ? -1 : 1;
  final time = x.compareTo(y);
  return time != 0 ? time : a.title.compareTo(b.title);
}

/// The last moment an event covers, so a two-day event shows on both days.
bool onDay(Entry e, DateTime day) {
  final when = e.when;
  if (when == null) return false;
  final next = DateTime(day.year, day.month, day.day + 1), end = e.isTask ? null : e.end;
  if (end == null || !end.isAfter(when)) return dayOf(when) == day;
  return when.isBefore(next) && (e.allDay ? !end.isBefore(day) : end.isAfter(day));
}

typedef TodayLists = ({List<Entry> late, List<Entry> today, List<Entry> next, List<Entry> undated, List<Entry> done});

TodayLists todayLists(List<Entry> entries, DateTime now) {
  final day = dayOf(now), soon = DateTime(day.year, day.month, day.day + 8);
  final TodayLists lists = (late: [], today: [], next: [], undated: [], done: []);
  for (final e in [...entries]..sort(byTime)) {
    final when = e.when;
    if (when == null) {
      if (!e.done) lists.undated.add(e);
    } else if (onDay(e, day)) {
      (e.done ? lists.done : lists.today).add(e);
    } else if (when.isBefore(day)) {
      if (e.isTask && !e.done) lists.late.add(e);
    } else if (when.isBefore(soon) && !e.done) {
      lists.next.add(e);
    }
  }
  return lists;
}

class TodayPage extends StatelessWidget {
  const TodayPage(this.store, {super.key});
  final Store store;

  @override
  Widget build(BuildContext context) {
    final l = todayLists(store.entries, DateTime.now());
    final late = Theme.of(context).colorScheme.error;
    return ListView(physics: const AlwaysScrollableScrollPhysics(), padding: const EdgeInsets.fromLTRB(16, 0, 16, 96), children: [
      if (l.late.isNotEmpty) ...[SectionTitle('Late (${l.late.length})', color: late), for (final e in l.late) EntryTile(store, e, key: ValueKey(e.id), showDay: true)],
      const SectionTitle('Today'),
      if (l.today.isEmpty)
        Padding(padding: const EdgeInsets.fromLTRB(4, 4, 4, 8), child: Text(l.done.isEmpty ? 'Nothing planned. Tap + to add something.' : 'Everything is done for today.', style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant))),
      for (final e in l.today) EntryTile(store, e, key: ValueKey(e.id)),
      if (l.next.isNotEmpty) ...[const SectionTitle('Next 7 days'), for (final e in l.next) EntryTile(store, e, key: ValueKey(e.id), showDay: true)],
      if (l.undated.isNotEmpty) ...[const SectionTitle('No date'), for (final e in l.undated) EntryTile(store, e, key: ValueKey(e.id))],
      if (l.done.isNotEmpty) ...[const SectionTitle('Done today'), for (final e in l.done) EntryTile(store, e, key: ValueKey(e.id))],
    ]);
  }
}
