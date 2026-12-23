import 'dart:math';
import 'repeat.dart';

/// The four things people see. A task that rings at its own time is an alarm;
/// Muse stores it as a task, which is also how ChatGPT and Claude create one.
enum EntryType { task, event, alarm, note }

String _two(int n) => n.toString().padLeft(2, '0');
String dateKey(DateTime d) => '${d.year}-${_two(d.month)}-${_two(d.day)}';
String clockKey(DateTime d) => '${_two(d.hour)}:${_two(d.minute)}';
DateTime dayOf(DateTime d) => DateTime(d.year, d.month, d.day);

/// Sent to Muse with millisecond precision, like the web app.
String isoUtc(DateTime d) => DateTime.fromMillisecondsSinceEpoch(d.millisecondsSinceEpoch).toUtc().toIso8601String();

/// "15:00", "15:00:00" or "3:00 PM".
(int, int)? parseClock(String? raw) {
  final m = RegExp(r'^(\d{1,2}):(\d{2})(?::\d{2})?\s*([ap]m)?', caseSensitive: false).firstMatch(raw?.trim() ?? '');
  if (m == null) return null;
  var hour = int.parse(m[1]!);
  final minute = int.parse(m[2]!), half = m[3]?.toLowerCase();
  if (half == 'pm' && hour < 12) hour += 12;
  if (half == 'am' && hour == 12) hour = 0;
  return hour < 24 && minute < 60 ? (hour, minute) : null;
}

String newId() {
  final r = Random.secure(), b = List.generate(16, (_) => r.nextInt(256));
  b[6] = (b[6] & 0x0f) | 0x40;
  b[8] = (b[8] & 0x3f) | 0x80;
  final h = b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
  return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20)}';
}

/// A task or a calendar event, over the JSON Muse sends.
class Entry {
  Entry(this.kind, this.json, {this.series, this.day, this.snoozed = false});
  final String kind; // 'task' or 'event'

  /// One time of something that repeats: what it belongs to and its day.
  final Entry? series;
  final DateTime? day;
  final bool snoozed;
  final Map<String, dynamic> json;

  bool get isTask => kind == 'task';
  String get id => json['id'] as String;
  String get title => (json[isTask ? 'text' : 'title'] as String? ?? '').trim();
  bool get done => isTask && json['completed'] == true;
  String get location => json['location'] as String? ?? '';
  bool get ring => json['reminder_ring'] == true;
  int? get minutesBefore => (json['reminder_minutes_before'] as num?)?.toInt();
  DateTime? get reminderAt => _time('reminder_at');
  DateTime? get end => _time('end_time');

  DateTime? _time(String key) => DateTime.tryParse(json[key] as String? ?? '')?.toLocal();

  /// A task without a time, or an all-day event.
  bool get allDay => isTask ? parseClock(json['due_time'] as String?) == null && !_loose : json['all_day'] == true;

  /// "Ring me at 7:00" with no due date: the reminder is all there is.
  bool get _loose => json['due_date'] == null && reminderAt != null;

  /// The day it belongs to, and the time when it has one.
  DateTime? get when {
    if (!isTask) {
      final start = _time('start_time');
      return start != null && allDay ? dayOf(start) : start;
    }
    final day = DateTime.tryParse(json['due_date'] as String? ?? '');
    if (day == null) return reminderAt;
    final clock = parseClock(json['due_time'] as String?);
    return DateTime(day.year, day.month, day.day, clock?.$1 ?? 0, clock?.$2 ?? 0);
  }

  /// Also true once snoozed, when it rings later than planned.
  bool get _ringsOnTime => ring && !allDay && reminderAt != null && !reminderAt!.isBefore(when!);
  EntryType get type => !isTask ? EntryType.event : (_ringsOnTime ? EntryType.alarm : EntryType.task);

  // ---- repeating ----------------------------------------------------------

  Repeat? get repeat => Repeat.parse(json['repeat'] as String?);
  DateTime? get _snoozedUntil => _time('snoozed_until');
  DateTime? get _lastDone => DateTime.tryParse(json['last_done'] as String? ?? '');

  /// Tells the times of one item apart, for alarms and lists.
  String get key => day == null ? id : '$id@${snoozed ? 'snooze' : dateKey(day!)}${done ? '-done' : ''}';

  Entry _on(DateTime d, {bool done = false, DateTime? snoozedTo}) {
    final first = dayOf(when!), days = DateTime.utc(d.year, d.month, d.day).difference(DateTime.utc(first.year, first.month, first.day)).inDays;
    String? shift(DateTime? t) => t == null ? null : isoUtc(DateTime(t.year, t.month, t.day + days, t.hour, t.minute));
    final moved = {...json, ...isTask ? {'due_date': dateKey(d), 'completed': done} : {'start_time': shift(_time('start_time')), 'end_time': shift(end)}};
    final one = Entry(kind, moved), at = snoozedTo ?? reminderFor(one.when, untimedTask: isTask && one.allDay, minutes: minutesBefore);
    return Entry(kind, {...moved, 'reminder_at': at == null ? null : isoUtc(at)}, series: this, day: d, snoozed: snoozedTo != null);
  }

  /// The first day still to do (a task) or the first time ever (an event), when it repeats.
  DateTime? get _first => repeat == null || done || when == null ? null : dayOf(when!);

  Iterable<Entry> _from(DateTime d) sync* {
    final rule = repeat!, first = _first!;
    for (DateTime? at = rule.next(d.isBefore(first) ? first : d); at != null; at = rule.next(DateTime(at.year, at.month, at.day + 1))) {
      yield _on(at);
    }
  }

  /// Itself, or its one time that matters now: the latest that has come, or the next.
  Entry? current(DateTime now) {
    final first = _first, today = dayOf(now);
    if (first == null) return this;
    if (isTask) return _on(repeat!.current(first, today));
    final span = end == null ? 0 : max(0, dayOf(end!).difference(first).inDays); // still going since yesterday
    return _from(DateTime(today.year, today.month, today.day - span)).where((e) => e.covers(today) || !e.when!.isBefore(today)).firstOrNull;
  }

  /// What was finished on [d], to show and to undo.
  Entry? finishedOn(DateTime d) => isTask && _first != null && _lastDone == d ? _on(d, done: true) : null;

  /// Its times that touch [d].
  List<Entry> onDay(DateTime d, DateTime now) {
    final first = _first;
    if (first == null) return [if (covers(d)) this];
    final from = isTask ? repeat!.current(first, dayOf(now)) : first, span = isTask || end == null ? 0 : max(0, dayOf(end!).difference(first).inDays);
    return [
      ?finishedOn(d),
      for (var i = span; i >= 0; i--)
        if (DateTime(d.year, d.month, d.day - i) case final start when !start.isBefore(from) && repeat!.fallsOn(start))
          if (_on(start) case final e when e.covers(d)) e,
    ];
  }

  /// Whether it touches [d]; a two-day event is on both days.
  bool covers(DateTime d) {
    final at = when;
    if (at == null) return false;
    final next = DateTime(d.year, d.month, d.day + 1), last = isTask ? null : end;
    if (last == null || !last.isAfter(at)) return dayOf(at) == d;
    return at.isBefore(next) && (allDay ? !last.isBefore(d) : last.isAfter(d));
  }

  /// Its reminders after [since], soonest first. A repeating one gives the
  /// coming 14, so they ring without a connection.
  List<Entry> reminders(DateTime since, DateTime now) {
    if (done) return const [];
    if (_first == null) return [if (reminderAt?.isAfter(since) ?? false) this];
    final snooze = _snoozedUntil, from = isTask ? repeat!.current(_first!, dayOf(now)) : dayOf(now);
    final coming = minutesBefore == null ? <Entry>[] : _from(from).where((e) => e.reminderAt!.isAfter(since)).take(14).toList();
    if (snooze == null || !snooze.isAfter(since)) return coming;
    // It belongs to the last time whose reminder had come by then.
    final of = _from(isTask ? from : dayOf(snooze)).takeWhile((e) => minutesBefore == null || !e.reminderAt!.isAfter(snooze)).take(40).lastOrNull;
    return [...coming, _on(of?.day ?? from, snoozedTo: snooze)]..sort((a, b) => a.reminderAt!.compareTo(b.reminderAt!));
  }

  /// When it rings next. Snoozing a repeating one moves this time only.
  DateTime? ringsAt(DateTime now) => series?.reminders(now, now).where((e) => e.snoozed && e.day == day).firstOrNull?.reminderAt ?? reminderAt;

  /// The fields after finishing [d], as the server works them out: the next day,
  /// or the end. A day already behind changes nothing.
  Map<String, dynamic> finish(DateTime d) {
    final first = _first;
    if (first == null || d.isBefore(first)) return const {};
    final next = repeat!.next(DateTime(d.year, d.month, d.day + 1));
    return {'last_done': dateKey(d), 'snoozed_until': null, 'due_date': dateKey(next ?? d), if (next == null) 'completed': true};
  }

  /// When "[minutes] before" is, by the same rule as the server: a task
  /// without a time counts from 9:00.
  static DateTime? reminderFor(DateTime? when, {required bool untimedTask, required int? minutes}) {
    if (when == null || minutes == null) return null;
    final base = untimedTask ? DateTime(when.year, when.month, when.day, 9) : when;
    return base.subtract(Duration(minutes: minutes));
  }
}

class Note {
  Note(this.json);
  final Map<String, dynamic> json;
  String get id => json['id'] as String;
  String get title => (json['title'] as String? ?? '').trim();
  String get content => json['content'] as String? ?? '';
  bool get favorite => json['favorite'] == true;
  List<String> get tags => (json['tags'] as List? ?? const []).cast<String>();
  DateTime get updated => DateTime.tryParse(json['updated_at'] as String? ?? '')?.toLocal() ?? DateTime(2000);

  /// Research reports and template notes have a layout the phone could break.
  bool get readOnly => (json['kind'] as String? ?? 'note') != 'note';
  late final String plain = plainText(content);
}

const _entities = {'&nbsp;': ' ', '&amp;': '&', '&lt;': '<', '&gt;': '>', '&quot;': '"', '&#39;': "'"};

/// Readable text of a note, for previews and search.
String plainText(String html) => html
    .replaceAll(RegExp(r'<(br|/p|/div|/li|/h[1-6]|/tr)[^>]*>', caseSensitive: false), '\n')
    .replaceAll(RegExp(r'<[^>]*>'), '')
    .replaceAllMapped(RegExp(r'&(nbsp|amp|lt|gt|quot|#39);'), (m) => _entities[m[0]]!)
    .replaceAll(RegExp(r'^\s*#{1,6}\s+|\*\*|`', multiLine: true), '')
    .replaceAll(RegExp(r'[ \t]+'), ' ')
    .replaceAll(RegExp(r'\s*\n\s*'), '\n')
    .trim();
