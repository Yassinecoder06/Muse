import 'package:intl/intl.dart';

/// How an item repeats: a small part of the calendar standard, such as
/// "FREQ=WEEKLY;BYDAY=MO,TU;UNTIL=20270301". server/src/utils/repeat.ts holds
/// the same rules, and repeat.cases.json there tests both. Days are midnights.
class Repeat {
  const Repeat(this.freq, {this.days = const [], this.month, this.day, this.until});
  final String freq;
  final List<int> days; // Monday = 1, like DateTime
  final int? month, day;
  final DateTime? until;

  static const _names = ['MO', 'TU', 'WE', 'TH', 'FR', 'SA', 'SU'];
  static const weekdays = Repeat('WEEKLY', days: [1, 2, 3, 4, 5]);

  /// Null for "once", and for a rule only a newer Muse knows.
  static Repeat? parse(String? text) {
    final fields = {for (final part in (text ?? '').split(';')) part.split('=').first: part.split('=').last};
    final freq = fields.remove('FREQ'), by = fields.remove('BYDAY')?.split(','), month = fields.remove('BYMONTH'), day = fields.remove('BYMONTHDAY'), until = fields.remove('UNTIL');
    if (fields.isNotEmpty || !const ['DAILY', 'WEEKLY', 'MONTHLY', 'YEARLY'].contains(freq)) return null;
    if (by != null && (freq != 'WEEKLY' || !by.every(_names.contains))) return null;
    final end = until == null ? null : RegExp(r'^(\d{4})(\d{2})(\d{2})$').firstMatch(until);
    final last = end == null ? null : DateTime(int.parse(end[1]!), int.parse(end[2]!), int.parse(end[3]!));
    if (until != null && (last == null || last.month != int.parse(end![2]!))) return null;
    return Repeat(freq!, days: by == null ? const [] : ({for (final d in by) _names.indexOf(d) + 1}.toList()..sort()), month: month == null ? null : int.tryParse(month), day: day == null ? null : int.tryParse(day), until: last);
  }

  @override
  String toString() => [
        'FREQ=$freq',
        if (days.isNotEmpty) 'BYDAY=${days.map((d) => _names[d - 1]).join(',')}',
        if (month != null) 'BYMONTH=$month',
        if (day != null) 'BYMONTHDAY=$day',
        if (until != null) 'UNTIL=${DateFormat('yyyyMMdd').format(until!)}',
      ].join(';');

  /// Takes from the first day what the rule needs. [moved]: the day was changed,
  /// so what came from the old one goes. Several chosen weekdays stay.
  Repeat anchor(DateTime first, {bool moved = false}) => switch (freq) {
        'WEEKLY' when days.isEmpty || (moved && days.length == 1) => Repeat(freq, days: [first.weekday], until: until),
        'MONTHLY' when day == null || moved => Repeat(freq, day: first.day, until: until),
        'YEARLY' when day == null || month == null || moved => Repeat(freq, day: first.day, month: first.month, until: until),
        _ => this,
      };

  Repeat ending(DateTime? last) => Repeat(freq, days: days, month: month, day: day, until: last);

  bool fallsOn(DateTime d) {
    if (until != null && d.isAfter(until!)) return false;
    if (freq == 'DAILY') return true;
    if (freq == 'WEEKLY') return days.contains(d.weekday);
    final last = DateTime(d.year, d.month + 1, 0).day; // the 31st is the last day of shorter months
    return (freq == 'MONTHLY' || month == d.month) && d.day == (day! < last ? day : last);
  }

  /// The first day on or after [from]; null when it has ended.
  DateTime? next(DateTime from) {
    for (var i = 0; i <= 366; i++) {
      final d = DateTime(from.year, from.month, from.day + i);
      if (fallsOn(d)) return d;
    }
    return null;
  }

  /// The day to show: the latest that has come, so missed ones never pile up,
  /// or the first to come.
  DateTime current(DateTime first, DateTime today) {
    for (var d = today; d.isAfter(first); d = DateTime(d.year, d.month, d.day - 1)) {
      if (fallsOn(d)) return d;
    }
    return first;
  }

  /// "Every day", "Weekdays", "Every Mon, Wed until 1 Mar".
  String get label {
    final what = switch (freq) {
      'DAILY' => 'Every day',
      'WEEKLY' when days.join() == weekdays.days.join() => 'Weekdays',
      'WEEKLY' when days.isEmpty => 'Every week',
      'WEEKLY' => 'Every ${days.map((d) => DateFormat.E().format(DateTime(2024, 1, d))).join(', ')}', // 1 January 2024 was a Monday
      'MONTHLY' => day == null ? 'Every month' : 'Monthly on day $day',
      _ => day == null || month == null ? 'Every year' : 'Every year on ${DateFormat('d MMM').format(DateTime(2024, month!, day!))}',
    };
    return until == null ? what : '$what until ${DateFormat('d MMM y').format(until!)}';
  }
}
