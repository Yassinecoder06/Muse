import 'package:intl/intl.dart';
import 'models.dart';

typedef Summary = ({DateTime at, String title, List<String> lines});

const summaryDefault = '08:00';

int byTime(Entry a, Entry b) {
  final x = a.when ?? DateTime(9999), y = b.when ?? DateTime(9999);
  final day = dayOf(x).compareTo(dayOf(y));
  if (day != 0) return day;
  if (a.allDay != b.allDay) return a.allDay ? -1 : 1;
  final time = x.compareTo(y);
  return time != 0 ? time : a.title.compareTo(b.title);
}

typedef TodayLists = ({List<Entry> late, List<Entry> today, List<Entry> next, List<Entry> undated, List<Entry> done});

TodayLists todayLists(List<Entry> entries, DateTime now) {
  final day = dayOf(now), soon = DateTime(day.year, day.month, day.day + 8);
  final TodayLists lists = (late: [], today: [], next: [], undated: [], done: []);
  for (final e in [for (final e in entries) ...[?e.current(now), ?e.finishedOn(day)]]..sort(byTime)) {
    final when = e.when;
    if (when == null) {
      if (!e.done) lists.undated.add(e);
    } else if (e.covers(day)) {
      (e.done ? lists.done : lists.today).add(e);
    } else if (when.isBefore(day)) {
      if (e.isTask && !e.done) lists.late.add(e);
    } else if (when.isBefore(soon) && !e.done) {
      lists.next.add(e);
    }
  }
  return lists;
}

/// What the notification on the morning of [at] says; null when there is
/// nothing to say. Written ahead, from what the phone holds now.
Summary? summaryFor(List<Entry> entries, DateTime at, DateTime? lastSync) {
  final l = todayLists(entries, at), timed = [for (final e in l.today) if (!e.allDay) e], untimed = [for (final e in l.today) if (e.allDay) e];
  final all = [
    for (final e in timed) '${DateFormat.Hm().format(e.when!)}  ${_name(e)}',
    for (final e in untimed) '${e.isTask ? 'Today' : 'All day'}  ${_name(e)}',
    for (final e in l.late) 'Late  ${_name(e)}',
  ];
  // Seen only when no sync has rewritten this since, so it is true by then.
  final silent = lastSync != null && at.difference(lastSync) > const Duration(hours: 24);
  if (all.isEmpty && !silent) return null;
  final today = l.today.length, late = l.late.length;
  final counts = [
    today == 0 ? 'nothing today' : '$today thing${today == 1 ? '' : 's'} today',
    if (late > 0) '$late late',
  ].join(', ');
  return (
    at: at,
    title: '${DateFormat.EEEE().format(at)}: $counts',
    lines: [...all.take(6), if (all.length > 6) '+${all.length - 6} more', if (silent) 'Muse has not been reached since ${DateFormat('EEE d MMM').format(lastSync)}'],
  );
}

String _name(Entry e) => [e.title, if (e.location.isNotEmpty) e.location].join(' · ');

/// The next 7 mornings. [time] is "08:00", or "off".
List<Summary> planSummaries(List<Entry> entries, DateTime now, String? time, DateTime? lastSync) {
  final clock = parseClock(time ?? summaryDefault);
  if (clock == null) return const [];
  final mornings = [for (var i = 0; i < 8; i++) DateTime(now.year, now.month, now.day + i, clock.$1, clock.$2)];
  return [for (final at in mornings.where((at) => at.isAfter(now)).take(7)) ?summaryFor(entries, at, lastSync)];
}
