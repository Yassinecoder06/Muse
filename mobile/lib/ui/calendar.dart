import 'dart:math';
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
  const CalendarPage(this.store, {super.key, required this.day, required this.onDay, required this.settings});
  final Store store;
  final DateTime day;
  final ValueChanged<DateTime> onDay;
  final Widget settings;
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
    final scheme = Theme.of(context).colorScheme, sky = Sky.of(context), today = day == dayOf(DateTime.now()), chosen = day == widget.day, inside = day.month == month.month;
    final here = [for (final e in widget.store.entries) ...e.onDay(day, DateTime.now())], open = here.where((e) => !e.done).toList();
    // A longer mark is a fuller day; ruby when something rings.
    final mark = open.isEmpty ? 0.0 : min(open.length, 3) * 8.0, rings = open.any((e) => e.ring && e.ringsAt(DateTime.now()) != null);
    return Expanded(
      child: Semantics(
        button: true, selected: chosen,
        label: '${DateFormat.MMMMEEEEd().format(day)}, ${here.isEmpty ? 'nothing' : '${here.length} item${here.length == 1 ? '' : 's'}'}${rings ? ', rings' : ''}',
        excludeSemantics: true,
        child: InkResponse(
          key: ValueKey('day-${dateKey(day)}'), radius: 28,
          onTap: () {
            widget.onDay(day);
            if (!inside) _go(day);
          },
          child: SizedBox(
            height: height,
            child: Center(
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 160), width: 46, height: 46,
                decoration: BoxDecoration(color: chosen ? sky.color : sky.color.withValues(alpha: 0), borderRadius: leaf(23, 8)),
                child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                  MediaQuery.withClampedTextScaling(maxScaleFactor: 1.2, child: Text('${day.day}', style: TextStyle(fontSize: 17, height: 1.2, fontWeight: today || chosen ? FontWeight.w700 : inside ? FontWeight.w500 : FontWeight.w400, color: chosen ? Colors.white : today ? scheme.primary : inside ? scheme.onSurface : scheme.onSurfaceVariant))),
                  const SizedBox(height: 4),
                  Container(width: mark, height: 4, decoration: BoxDecoration(borderRadius: BorderRadius.circular(2), color: chosen ? Colors.white : (rings ? scheme.error : scheme.primary).withValues(alpha: inside ? 1 : .5))),
                ]),
              ),
            ),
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
    final now = DateTime.now(), weeks = monthGrid(_shown).length ~/ 7, quiet = scheme.onSurfaceVariant;
    return ListView(physics: const AlwaysScrollableScrollPhysics(), padding: const EdgeInsets.only(bottom: 28), children: [
      PageHead(
        InkWell(onTap: _jump, child: Text.rich(TextSpan(text: DateFormat.MMMM().format(_shown), children: [TextSpan(text: '  ${_shown.year}', style: TextStyle(fontSize: 18, letterSpacing: 0, fontWeight: FontWeight.w400, color: quiet))]))),
        actions: [
          IconButton(tooltip: 'Previous month', visualDensity: VisualDensity.compact, color: quiet, icon: const Icon(Icons.chevron_left), onPressed: () => _go(DateTime(_shown.year, _shown.month - 1))),
          IconButton(tooltip: 'Next month', visualDensity: VisualDensity.compact, color: quiet, icon: const Icon(Icons.chevron_right), onPressed: () => _go(DateTime(_shown.year, _shown.month + 1))),
          widget.settings,
        ],
      ),
      Padding(padding: const EdgeInsets.symmetric(horizontal: 14), child: Row(children: [for (final d in monthGrid(DateTime(2024)).take(7)) Expanded(child: Center(child: MediaQuery.withClampedTextScaling(maxScaleFactor: 1.2, child: Text(DateFormat.E().format(d), style: TextStyle(fontSize: 15, color: quiet)))))])),
      const SizedBox(height: 4),
      AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        height: weeks * row,
        child: PageView.builder(
          controller: _pages,
          onPageChanged: (p) => setState(() => _shown = _month(p)),
          itemBuilder: (context, p) {
            final month = _month(p), days = monthGrid(month);
            return SingleChildScrollView(physics: const NeverScrollableScrollPhysics(), padding: const EdgeInsets.symmetric(horizontal: 14), child: Column(children: [for (var w = 0; w < days.length; w += 7) Row(children: [for (final d in days.sublist(w, w + 7)) _cell(context, d, month, row)])]));
          },
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(22, 0, 12, 0),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Expanded(child: SectionTitle(DateFormat(widget.day.year == now.year ? (widget.day.month == _shown.month ? 'EEEE d' : 'EEEE d MMMM') : 'EEEE d MMMM y').format(widget.day))),
            if (widget.day != dayOf(now) || _shown.month != now.month || _shown.year != now.year) TextButton(onPressed: _today, child: const Text('Go to today')),
          ]),
          if (list.isEmpty) Padding(padding: const EdgeInsets.symmetric(vertical: 10), child: Text('Nothing on this day. Tap + to add something.', style: TextStyle(fontSize: 17, color: quiet))),
          for (final e in list) EntryTile(widget.store, e, key: ValueKey(e.key), day: widget.day),
        ]),
      ),
    ]);
  }
}
