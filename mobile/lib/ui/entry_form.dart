import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../data/models.dart';
import '../data/repeat.dart';
import '../data/store.dart';
import 'entry_tile.dart';
import 'theme.dart';

/// Create or change a task, an event or an alarm.
class EntryForm extends StatefulWidget {
  const EntryForm(this.store, {super.key, required this.type, this.entry, this.day});
  final Store store;
  final EntryType type;
  final Entry? entry;
  final DateTime? day; // the day chosen in the calendar
  @override
  State<EntryForm> createState() => _EntryFormState();
}

class _EntryFormState extends State<EntryForm> {
  /// Of something that repeats, the one time that was opened.
  late final Entry? _entry = widget.entry == null || widget.entry!.day != null ? widget.entry : widget.entry!.current(DateTime.now()) ?? widget.entry;
  late final _title = TextEditingController(text: _entry?.title), _place = TextEditingController(text: _entry?.location);
  DateTime? _day, _picked; // the day chosen; _day is the first one the repeat falls on
  Repeat? _repeat;
  TimeOfDay? _time, _end;
  bool _allDay = false, _ring = false, _saving = false;
  int? _minutes;
  int _span = 0; // days between start and end of a longer event
  String? _error;

  /// An exact reminder made elsewhere (or a snooze). Kept unless changed here.
  bool _exact = false;

  bool get _isAlarm => widget.type == EntryType.alarm;
  bool get _isEvent => widget.type == EntryType.event;

  @override
  void initState() {
    super.initState();
    final e = _entry, now = DateTime.now();
    if (e != null) {
      final when = e.when;
      _day = when == null ? null : dayOf(when);
      _time = when == null || e.allDay ? null : TimeOfDay.fromDateTime(when);
      _end = e.end == null || e.allDay ? null : TimeOfDay.fromDateTime(e.end!);
      _span = e.end == null || when == null ? 0 : _daysApart(dayOf(when), dayOf(e.end!));
      _allDay = e.allDay;
      _minutes = e.minutesBefore;
      _ring = e.ring;
      _exact = e.minutesBefore == null && e.reminderAt != null;
      _repeat = e.series?.repeat;
    } else {
      final next = now.add(const Duration(hours: 1));
      _day = widget.day ?? (_isEvent && next.day != now.day ? dayOf(next) : dayOf(now));
      if (_isEvent) {
        _time = TimeOfDay(hour: next.hour, minute: 0);
        _minutes = 30;
      }
      if (_isAlarm) {
        _time = TimeOfDay(hour: next.hour, minute: 0);
        if (widget.day == null) _day = _nextDayFor(_time!);
        _minutes = 0;
        _ring = true;
      }
    }
    _picked = _day;
  }

  @override
  void dispose() {
    _title.dispose();
    _place.dispose();
    super.dispose();
  }

  static int _daysApart(DateTime a, DateTime b) => DateTime.utc(b.year, b.month, b.day).difference(DateTime.utc(a.year, a.month, a.day)).inDays;

  /// Today when the time is still ahead, otherwise tomorrow, like a clock app.
  DateTime _nextDayFor(TimeOfDay t) {
    final now = DateTime.now(), today = DateTime(now.year, now.month, now.day, t.hour, t.minute);
    return today.isAfter(now) ? dayOf(now) : DateTime(now.year, now.month, now.day + 1);
  }

  DateTime? _at(TimeOfDay? t, [int plusDays = 0]) => _day == null ? null : DateTime(_day!.year, _day!.month, _day!.day + plusDays, t?.hour ?? 0, t?.minute ?? 0);

  Future<void> _pickTime() async {
    final t = await showTimePicker(context: context, initialTime: _time ?? const TimeOfDay(hour: 9, minute: 0), builder: (context, child) => MediaQuery(data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true), child: child!));
    if (t == null) return;
    setState(() {
      // Moving the start keeps the length of the event.
      if (_isEvent && _end != null && _time != null) {
        final length = _at(_end, _span)!.difference(_at(_time)!), end = _at(t)!.add(length);
        _end = TimeOfDay.fromDateTime(end);
        _span = _daysApart(_day!, dayOf(end));
      }
      _time = t;
      if (_isAlarm && _day == dayOf(DateTime.now())) {
        _picked = _nextDayFor(t);
        _day = _repeat?.next(_picked!) ?? _picked;
      }
      _exact = false;
      _minutes ??= _isAlarm ? 0 : null;
      _error = null;
    });
  }

  Future<void> _pickEnd() async {
    final t = await showTimePicker(context: context, initialTime: _end ?? TimeOfDay(hour: (_time!.hour + 1) % 24, minute: _time!.minute), builder: (context, child) => MediaQuery(data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true), child: child!));
    if (t == null) return;
    setState(() {
      _end = t;
      if (_span < 2) _span = t.hour * 60 + t.minute <= _time!.hour * 60 + _time!.minute ? 1 : 0; // past midnight
    });
  }

  Future<void> _pickDay() async {
    final d = await showDatePicker(context: context, initialDate: _day ?? DateTime.now(), firstDate: DateTime(2000), lastDate: DateTime(2100));
    if (d != null) _setDay(d);
  }

  void _setRepeat(Repeat? r) => setState(() {
        _error = null;
        if (r == null) return _repeat = null;
        _picked ??= dayOf(DateTime.now());
        _repeat = r.anchor(_picked!);
        _day = _repeat!.next(_picked!) ?? _picked;
        if (!_exact) return;
        // An exact time cannot repeat, so it becomes "this long before".
        final base = Entry.reminderFor(_at(_time), untimedTask: !_isEvent && _time == null, minutes: 0)!;
        _minutes = base.difference(_entry!.reminderAt!).inMinutes.clamp(0, 43200);
        _exact = false;
      });

  Future<void> _pickRepeat() async {
    final from = _picked ?? dayOf(DateTime.now());
    final options = [(null, 'Never'), (const Repeat('DAILY'), 'Every day'), (Repeat.weekdays, 'Weekdays'), (Repeat('WEEKLY', days: [from.weekday]), 'Every week on…'), (Repeat('MONTHLY', day: from.day), 'Every month on day ${from.day}'), (Repeat('YEARLY', day: from.day, month: from.month), 'Every year on ${DateFormat('d MMM').format(from)}')];
    final choice = await showDialog<int>(context: context, builder: (context) => SimpleDialog(title: const Text('Repeat'), children: [
      for (final (i, (_, label)) in options.indexed) SimpleDialogOption(padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14), onPressed: () => Navigator.pop(context, i), child: Text(label, style: const TextStyle(fontSize: 16))),
    ]));
    if (choice != null) _setRepeat(options[choice].$1?.ending(_repeat?.until));
  }

  Future<void> _pickUntil() async {
    final d = await showDatePicker(context: context, initialDate: _repeat!.until ?? DateTime(_day!.year, _day!.month + 1, _day!.day), firstDate: DateTime(2000), lastDate: DateTime(2100));
    if (d != null) setState(() { _repeat = _repeat!.ending(d); _error = null; });
  }

  void _setDay(DateTime? d) => setState(() {
        _picked = d;
        if (d == null) _repeat = null;
        if (_repeat case final r?) _repeat = r.anchor(d!, moved: !r.fallsOn(d));
        _day = d == null ? null : _repeat?.next(d) ?? d;
        _exact = false;
        if (d == null) _minutes = null;
        if (_isAlarm) _minutes ??= 0;
        _error = null;
      });

  Future<void> _save() async {
    final title = _title.text.trim();
    if (title.isEmpty && !_isAlarm) return setState(() => _error = 'Give it a name first.');
    final reminder = Entry.reminderFor(_at(_time), untimedTask: !_isEvent && _time == null, minutes: _minutes);
    final changed = _entry == null || reminder != _entry.reminderAt, passed = reminder != null && !reminder.isAfter(DateTime.now());
    if (_repeat != null && _repeat!.next(_day!) == null) return setState(() => _error = 'It ends before the first time. Pick a later end.');
    if (_repeat != null && _isAlarm && changed && passed) _day = _repeat!.next(DateTime(_day!.year, _day!.month, _day!.day + 1)) ?? _day;
    if (_repeat == null && !_exact && changed && passed && _entry?.done != true) {
      return setState(() => _error = _isAlarm ? 'That time has already passed. Pick a later one.' : 'The reminder would be in the past. Pick a later time or another reminder.');
    }
    setState(() => _saving = true);
    // The same day and rule: only the rest changes, for every time and from the first one.
    final series = _entry?.series, rule = _repeat?.toString(), sameRule = rule == series?.repeat?.toString();
    if (series != null && sameRule && _day == _entry!.day) _day = dayOf(series.when!);
    final remind = {if (!sameRule) 'repeat': rule, if (!_exact) 'reminder_minutes_before': _minutes, 'reminder_ring': _ring && (_exact || _minutes != null)};
    if (_isEvent) {
      final end = _allDay ? (_span > 0 ? _at(null, _span) : null) : (_end == null ? null : _at(_end, _span));
      await widget.store.saveEntry('event', {'title': title, 'start_time': isoUtc(_at(_allDay ? null : _time)!), 'end_time': end == null ? null : isoUtc(end), 'all_day': _allDay, 'location': _place.text.trim(), ...remind}, id: widget.entry?.id);
    } else {
      // An exact reminder with no due date must not gain one by being opened.
      final loose = _exact && _entry!.json['due_date'] == null;
      await widget.store.saveEntry('task', {
        'text': title.isEmpty ? 'Alarm' : title,
        if (!loose) 'due_date': _day == null ? null : dateKey(_day!),
        if (!loose) 'due_time': _day == null || _time == null ? null : clockKey(_at(_time)!),
        ...remind,
      }, id: widget.entry?.id);
    }
    if (mounted) Navigator.pop(context);
  }

  Future<void> _delete() async {
    final word = widget.type.word.toLowerCase();
    final sure = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(title: Text('Delete this $word?'), content: Text('“${_entry!.title}” will be deleted from Muse everywhere${_entry.series == null ? '' : ', with every time it repeats'}.'), actions: [
              TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Keep')),
              FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Delete')),
            ]));
    if (sure != true) return;
    await widget.store.delete(widget.entry!);
    if (mounted) Navigator.pop(context);
  }

  Widget _row(IconData icon, String label, String value, VoidCallback? onTap, {VoidCallback? clear}) => ListTile(
      leading: Icon(icon), onTap: onTap,
      title: Wrap(alignment: WrapAlignment.spaceBetween, spacing: 12, children: [Text(label), Text(value, style: const TextStyle(fontWeight: FontWeight.w600))]),
      trailing: clear == null ? null : IconButton(tooltip: 'Remove ${label.toLowerCase()}', icon: const Icon(Icons.close, size: 20), onPressed: clear));

  @override
  Widget build(BuildContext context) {
    final type = widget.type, color = type.color(context), scheme = Theme.of(context).colorScheme, now = DateTime.now(), today = dayOf(now), tomorrow = DateTime(now.year, now.month, now.day + 1);
    final choices = {0, 10, 30, 60, 120, 1440, ?_minutes}.toList()..sort();
    return Scaffold(
      appBar: AppBar(
        title: Row(children: [Icon(type.icon, color: color), const SizedBox(width: 10), Flexible(child: Text(widget.entry == null ? 'New ${type.word.toLowerCase()}' : type.word, style: const TextStyle(fontSize: 20)))]),
        actions: [if (widget.entry != null) IconButton(tooltip: 'Delete', icon: const Icon(Icons.delete_outline), onPressed: _delete), const SizedBox(width: 4)],
      ),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 24), children: [
        if (_isAlarm)
          Semantics(
            button: true,
            label: 'Alarm time ${_time!.hour}:${_time!.minute.toString().padLeft(2, '0')}, tap to change',
            excludeSemantics: true,
            child: InkWell(borderRadius: BorderRadius.circular(16), onTap: _pickTime, child: Padding(padding: const EdgeInsets.symmetric(vertical: 12), child: Text(clockKey(_at(_time)!), textAlign: TextAlign.center, style: TextStyle(fontSize: 76, height: 1.1, fontWeight: FontWeight.w300, color: color)))),
          ),
        TextField(
          controller: _title,
          autofocus: widget.entry == null && !_isAlarm,
          textCapitalization: TextCapitalization.sentences,
          maxLength: 2000, maxLines: null, keyboardType: TextInputType.text, textInputAction: TextInputAction.done,
          buildCounter: (_, {required currentLength, required isFocused, maxLength}) => null,
          onChanged: (_) => _error == null ? null : setState(() => _error = null),
          decoration: InputDecoration(labelText: _isAlarm ? 'What is it for? (optional)' : _isEvent ? 'What is happening?' : 'What do you need to do?'),
        ),
        const SizedBox(height: 14),
        Wrap(spacing: 8, children: [
          for (final (label, d) in [('Today', today), ('Tomorrow', tomorrow), if (type == EntryType.task) ('No date', null)]) ChoiceChip(label: Text(label), selected: _day == d, onSelected: (_) => _setDay(d)),
        ]),
        const SizedBox(height: 10),
        Card(
          clipBehavior: Clip.antiAlias,
          child: Column(children: [
            _row(Icons.calendar_today, 'Day', _day == null ? 'None' : dayName(_day!), _pickDay),
            if (_isEvent) SwitchListTile(secondary: const Icon(Icons.wb_sunny_outlined), title: const Text('All day'), value: _allDay, onChanged: (v) => setState(() {
              _allDay = v;
              if (!v) _time ??= const TimeOfDay(hour: 9, minute: 0);
            })),
            if (!_isAlarm && !_allDay || type == EntryType.task)
              _row(Icons.schedule, _isEvent ? 'Starts' : 'Time', _time == null ? 'None' : clockKey(DateTime(0, 1, 1, _time!.hour, _time!.minute)), _day == null ? null : _pickTime, clear: _isEvent || _time == null ? null : () => setState(() { _time = null; _exact = false; })),
            if (_isEvent && !_allDay)
              _row(Icons.flag_outlined, 'Ends', _end == null ? 'Not set' : '${clockKey(DateTime(0, 1, 1, _end!.hour, _end!.minute))}${_span > 0 ? ' (+$_span d)' : ''}', _pickEnd, clear: _end == null ? null : () => setState(() { _end = null; _span = 0; })),
            _row(Icons.repeat, 'Repeat', _repeat?.ending(null).label ?? 'Never', _pickRepeat),
            if (_repeat != null) _row(Icons.event_busy_outlined, 'Ends', _repeat!.until == null ? 'Never' : dayName(_repeat!.until!), _pickUntil, clear: _repeat!.until == null ? null : () => setState(() => _repeat = _repeat!.ending(null))),
          ]),
        ),
        if (_repeat?.freq == 'WEEKLY') ...[
          const SizedBox(height: 10),
          Wrap(spacing: 6, children: [
            for (var d = 1; d <= 7; d++)
              FilterChip(
                label: Text(DateFormat.E().format(DateTime(2024, 1, d))), // 1 January 2024 was a Monday
                showCheckmark: false, selected: _repeat!.days.contains(d),
                onSelected: (on) {
                  final days = on ? ([..._repeat!.days, d]..sort()) : [for (final x in _repeat!.days) if (x != d) x];
                  if (days.isNotEmpty) _setRepeat(Repeat('WEEKLY', days: days, until: _repeat!.until));
                },
              ),
          ]),
        ],
        if (_isEvent) ...[
          const SizedBox(height: 14),
          TextField(controller: _place, textCapitalization: TextCapitalization.sentences, decoration: const InputDecoration(labelText: 'Where? (optional)', prefixIcon: Icon(Icons.place_outlined))),
        ],
        if (!_isAlarm && _day != null) ...[
          const SectionTitle('Remind me'),
          Wrap(spacing: 8, children: [
            if (_exact) ChoiceChip(label: Text('${dayName(_entry!.reminderAt!)} ${clock.format(_entry.reminderAt!)}'), selected: true, onSelected: (_) {}),
            ChoiceChip(label: const Text('No reminder'), selected: !_exact && _minutes == null, onSelected: (_) => setState(() { _minutes = null; _exact = false; _error = null; })),
            for (final m in choices)
              ChoiceChip(label: Text(!_isEvent && _time == null && m == 0 ? 'At 9:00 that day' : minutesLabel(m)), selected: !_exact && _minutes == m, onSelected: (_) => setState(() { _minutes = m; _exact = false; _error = null; })),
          ]),
          if (_minutes != null || _exact) ...[
            const SizedBox(height: 10),
            Card(
                clipBehavior: Clip.antiAlias,
                child: SwitchListTile(
                  secondary: Icon(_ring ? Icons.alarm : Icons.notifications_none, color: _ring ? EntryType.alarm.color(context) : null),
                  title: Text(_ring ? 'Rings like an alarm' : 'Shows a notification'),
                  subtitle: Text(_ring ? 'Until you stop it, even on silent' : 'Turn on to make it ring until you stop it'),
                  value: _ring, onChanged: (v) => setState(() => _ring = v),
                )),
          ],
        ],
        if (_error != null) Padding(padding: const EdgeInsets.only(top: 14), child: Semantics(liveRegion: true, child: Text(_error!, style: TextStyle(color: scheme.error, fontWeight: FontWeight.w600)))),
      ]),
      bottomNavigationBar: SafeArea(
        minimum: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        child: Padding(
          padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
          child: FilledButton(style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(54), backgroundColor: color, foregroundColor: scheme.brightness == Brightness.dark ? Colors.black : Colors.white), onPressed: _saving ? null : _save, child: Text(_isAlarm ? 'Set alarm' : 'Save', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600))),
        ),
      ),
    );
  }
}
