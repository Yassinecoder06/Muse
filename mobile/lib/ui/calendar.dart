import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../data/models.dart';
import '../data/store.dart';
import '../data/summary.dart';
import 'entry_tile.dart';
import 'theme.dart';

/// The six weeks shown for [month], starting on Monday like the web calendar.
List<DateTime> monthGrid(DateTime month) {
  final first = DateTime(month.year, month.month);
  final weeks = ((first.weekday - 1 + DateTime(month.year, month.month + 1, 0).day) / 7).ceil();
  return [for (var i = 0; i < weeks * 7; i++) DateTime(first.year, first.month, 2 - first.weekday + i)];
}

class CalendarPage extends StatefulWidget {
  const CalendarPage(this.store, {super.key, required this.day, required this.onDay});
  final Store store;
  final DateTime day;
  final ValueChanged<DateTime> onDay;
  @override
  State<CalendarPage> createState() => _CalendarPageState();
}

class _CalendarPageState extends State<CalendarPage> {
  static const _origin = 1200; // January 2000, with a century to swipe back
  static int _page(DateTime m) => _origin + (m.year - 2000) * 12 + m.month - 1;
  static DateTime _month(int page) => DateTime(2000, page - _origin + 1);
  late final _pages = PageController(initialPage: _page(widget.day));
  late DateTime _shown = DateTime(widget.day.year, widget.day.month);

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  void _go(DateTime month) => _pages.animateToPage(_page(month), duration: const Duration(milliseconds: 250), curve: Curves.easeOut);

  void _today() {
    final now = dayOf(DateTime.now());
    widget.onDay(now);
    _go(now);
  }

  Future<void> _jump() async {
    final d = await showDatePicker(context: context, initialDate: widget.day, firstDate: DateTime(2000), lastDate: DateTime(2100), initialDatePickerMode: DatePickerMode.year);
    if (d == null) return;
    widget.onDay(d);
    _pages.jumpToPage(_page(d));
  }

  Widget _cell(BuildContext context, DateTime day, DateTime month, double height) {
    final scheme = Theme.of(context).colorScheme, today = day == dayOf(DateTime.now()), chosen = day == widget.day, inside = day.month == month.month;
    final here = [for (final e in widget.store.entries) ...e.onDay(day, DateTime.now())];
    final types = [for (final t in const [EntryType.event, EntryType.task, EntryType.alarm]) if (here.any((e) => e.type == t && !e.done)) t];
    return Expanded(
      child: Semantics(
        button: true, selected: chosen,
        label: '${DateFormat.MMMMEEEEd().format(day)}, ${here.isEmpty ? 'nothing' : '${here.length} item${here.length == 1 ? '' : 's'}'}',
        excludeSemantics: true,
        child: InkWell(
          key: ValueKey('day-${dateKey(day)}'),
          borderRadius: BorderRadius.circular(12),
          onTap: () {
            widget.onDay(day);
            if (!inside) _go(day);
          },
          child: SizedBox(
            height: height,
            child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              Container(
                width: 34, height: 34, alignment: Alignment.center,
                decoration: BoxDecoration(shape: BoxShape.circle, color: chosen ? scheme.primary : null, border: today && !chosen ? Border.all(color: scheme.primary, width: 2) : null),
                child: Text('${day.day}', style: TextStyle(fontSize: 15, fontWeight: today || chosen ? FontWeight.w700 : FontWeight.w500, color: chosen ? scheme.onPrimary : inside ? scheme.onSurface : scheme.outline)),
              ),
              const SizedBox(height: 3),
              SizedBox(height: 6, child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [for (final t in types) Container(width: 6, height: 6, margin: const EdgeInsets.symmetric(horizontal: 1.5), decoration: BoxDecoration(shape: BoxShape.circle, color: t.color(context).withValues(alpha: inside ? 1 : .45)))])),
            ]),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final list = [for (final e in widget.store.entries) ...e.onDay(widget.day, DateTime.now())]..sort(byTime);
    const row = 50.0;
    final weeks = monthGrid(_shown).length ~/ 7;
    return ListView(physics: const AlwaysScrollableScrollPhysics(), padding: const EdgeInsets.fromLTRB(16, 0, 16, 96), children: [
      Row(children: [
        IconButton(tooltip: 'Previous month', icon: const Icon(Icons.chevron_left), onPressed: () => _go(DateTime(_shown.year, _shown.month - 1))),
        Expanded(child: TextButton(onPressed: _jump, child: Text(DateFormat.yMMMM().format(_shown), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)))),
        IconButton(tooltip: 'Next month', icon: const Icon(Icons.chevron_right), onPressed: () => _go(DateTime(_shown.year, _shown.month + 1))),
        TextButton(onPressed: _today, child: const Text('Today')),
      ]),
      Row(children: [for (final d in monthGrid(DateTime(2024)).take(7)) Expanded(child: Center(child: Text(DateFormat.E().format(d), style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant))))]),
      const SizedBox(height: 4),
      AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        height: weeks * row,
        child: PageView.builder(
          controller: _pages,
          onPageChanged: (p) => setState(() => _shown = _month(p)),
          itemBuilder: (context, p) {
            final month = _month(p), days = monthGrid(month);
            return SingleChildScrollView(physics: const NeverScrollableScrollPhysics(), child: Column(children: [for (var w = 0; w < days.length; w += 7) Row(children: [for (final d in days.sublist(w, w + 7)) _cell(context, d, month, row)])]));
          },
        ),
      ),
      Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          for (final t in const [EntryType.event, EntryType.task, EntryType.alarm]) ...[Container(width: 8, height: 8, decoration: BoxDecoration(shape: BoxShape.circle, color: t.color(context))), const SizedBox(width: 5), Text('${t.word}s', style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)), const SizedBox(width: 16)],
        ]),
      ),
      SectionTitle(dayName(widget.day)),
      if (list.isEmpty) Padding(padding: const EdgeInsets.all(4), child: Text('Nothing on this day. Tap + to add something.', style: TextStyle(color: scheme.onSurfaceVariant))),
      for (final e in list) EntryTile(widget.store, e, key: ValueKey(e.key)),
    ]);
  }
}
