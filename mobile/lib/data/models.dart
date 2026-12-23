import 'dart:math';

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
  Entry(this.kind, this.json);
  final String kind; // 'task' or 'event'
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
