import 'dart:async';
import 'dart:math';
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart' hide TextDirection;
import '../data/models.dart';
import '../data/store.dart';
import '../data/summary.dart';
import 'alarms_page.dart';
import 'bird.dart';
import 'entry_tile.dart';
import 'theme.dart';

/// What the green says. [entry] is what the beak points at; [whole] fills the
/// screen, because there is nothing left to list.
typedef DaySky = ({BirdPose pose, Entry? entry, String title, String line, bool whole});

DaySky skyFor(TodayLists l, DateTime now) {
  bool timedToday(Entry e) => !e.allDay && !e.done && dayOf(e.when!) == dayOf(now);
  final ahead = l.today.where((e) => timedToday(e) && e.when!.isAfter(now)).firstOrNull;
  final next = ahead ?? l.today.where((e) => timedToday(e) && (e.end?.isAfter(now) ?? false)).firstOrNull;
  if (next != null) {
    final time = ahead != null ? until(next.when!, now) : dayOf(next.end!) == dayOf(now) ? 'until ${clock.format(next.end!)}' : 'until ${dayName(next.end!, now)}', line = [if (next.location.isNotEmpty) next.location, time].join(', ');
    return (pose: BirdPose.hover, entry: next, title: next.title, line: line[0].toUpperCase() + line.substring(1), whole: false);
  }
  final open = l.late.length + l.today.where((e) => e.isTask && !e.done).length;
  if (open > 0) return (pose: BirdPose.perch, entry: null, title: 'Free for now', line: open == 1 ? 'One thing left to do' : '$open things left to do', whole: false);
  final after = l.next.firstOrNull, finished = l.done.isNotEmpty || l.today.isNotEmpty;
  final line = switch (after) {
    null => 'Tap + to add something.',
    _ when dayName(after.when!, now) == 'Tomorrow' => after.allDay ? 'Tomorrow: ${after.title}.' : 'Tomorrow starts at ${clock.format(after.when!)} with ${after.title}.',
    _ => 'Next is ${after.title} on ${DateFormat.EEEE().format(after.when!)}.',
  };
  return (pose: finished ? BirdPose.sleep : BirdPose.perch, entry: null, title: finished ? 'Nothing left today' : 'Nothing planned today', line: line, whole: true);
}

class TodayPage extends StatefulWidget {
  const TodayPage(this.store, {super.key, required this.settings});
  final Store store;
  final Widget Function(Color color) settings;
  @override
  State<TodayPage> createState() => _TodayPageState();
}

class _TodayPageState extends State<TodayPage> {
  late final Timer _minute; // "in 2 h 10 min" stays true

  @override
  void initState() {
    super.initState();
    _minute = Timer.periodic(const Duration(seconds: 30), (_) => setState(() {}));
  }

  @override
  void dispose() {
    _minute.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.store, now = DateTime.now(), l = todayLists(store.entries, now), sky = skyFor(l, now);
    // An event on the green is not listed again. A task is, because that is where you tick it.
    final today = [for (final e in l.today) if (e.key != sky.entry?.key || e.isTask) e];
    final rows = <Widget>[
      for (final e in l.late) EntryTile(store, e, key: ValueKey(e.key), late: true),
      for (final e in [...today, ...l.done]) EntryTile(store, e, key: ValueKey(e.key)),
      for (final (i, e) in l.next.indexed) ...[
        if (i == 0 || dayOf(l.next[i - 1].when!) != dayOf(e.when!)) SectionTitle(groupName(e.when!, now)),
        EntryTile(store, e, key: ValueKey(e.key)),
      ],
      if (l.undated.isNotEmpty) ...[const SectionTitle('No date'), for (final e in l.undated) EntryTile(store, e, key: ValueKey(e.key))],
    ];
    return LayoutBuilder(
      builder: (context, box) => CustomScrollView(physics: const AlwaysScrollableScrollPhysics(), slivers: [
        SliverPersistentHeader(
          pinned: true,
          delegate: _SkyHeader(
            sky: sky, now: now, colors: Sky.of(context), settings: widget.settings(Sky.of(context).dim),
            inset: MediaQuery.paddingOf(context).top, scale: MediaQuery.textScalerOf(context).scale(10) / 10,
            // When more is below, its first rows show, so that you know.
            tall: sky.whole ? max(360, box.maxHeight - (rows.isEmpty ? 0 : 120)) : null,
            onTap: sky.entry == null ? null : () => openEntry(context, store, sky.entry!),
          ),
        ),
        SliverPadding(padding: const EdgeInsets.fromLTRB(22, 6, 12, 28), sliver: SliverList.list(children: rows)),
      ]),
    );
  }
}

/// Folds from a tall green sky into a slim bar as you scroll.
class _SkyHeader extends SliverPersistentHeaderDelegate {
  const _SkyHeader({required this.sky, required this.now, required this.colors, required this.settings, required this.inset, required double scale, required this.tall, required this.onTap}) : scale = scale > 1.3 ? 1.3 : scale;
  final DaySky sky;
  final DateTime now;
  final Sky colors;
  final Widget settings;
  final double inset, scale;
  final double? tall;
  final VoidCallback? onTap;

  @override
  double get maxExtent => max(minExtent + 1, tall ?? inset + 262 * (.6 + .4 * scale));
  @override
  double get minExtent => inset + 22 + 46 * scale;
  @override
  bool shouldRebuild(_SkyHeader old) => old.sky != sky || old.now.minute != now.minute || old.colors != colors || old.inset != inset || old.scale != scale || old.tall != tall;

  @override
  Widget build(BuildContext context, double shrink, bool overlaps) {
    final t = Curves.easeInOut.transform((shrink / (maxExtent - minExtent)).clamp(0.0, 1.0)), rest = (1 - 2.2 * t).clamp(0.0, 1.0);
    double at(double open, double slim) => lerpDouble(open, slim, t)!;
    final time = sky.entry == null ? null : clock.format(sky.entry!.when!), timeStyle = TextStyle(fontFamily: 'Muse', fontSize: 52 * scale, height: 1, letterSpacing: -2, fontWeight: FontWeight.w700, color: Colors.white);
    return MediaQuery.withNoTextScaling(
      child: Material(
        color: colors.color,
        child: InkWell(
          onTap: onTap,
          child: LayoutBuilder(builder: (context, box) {
            final w = box.maxWidth, high = maxExtent - inset;
            // Where the bird is when open: its beak at the time, or in the middle of a free day.
            final double size, left, top;
            if (sky.whole) {
              size = min(min(320, w * .8), (high - 150 * scale) * .9);
              left = (w - size) / 2 + 12;
              top = inset + max(16, (high - 130 * scale - size) * .45);
            } else {
              size = (w * .68).clamp(200, 290).toDouble();
              final said = time == null ? null : (TextPainter(text: TextSpan(text: time, style: timeStyle), textDirection: TextDirection.ltr)..layout());
              left = said == null ? w - size * .84 : 22 + said.width + 8 - birdBeak.dx * size / birdBox.width;
              top = time == null ? inset + 8 : inset + 78 + 27 * scale - birdBeak.dy * size / birdBox.width;
              said?.dispose();
            }
            return Stack(clipBehavior: Clip.hardEdge, children: [
              Positioned(
                left: at(left, w - 112), top: at(top, inset - 8),
                child: Bird(sky.pose, width: at(size, 104), roam: sky.whole ? 70 : 190),
              ),
              Positioned(top: inset + 16, left: 22, child: Opacity(opacity: rest, child: Text(DateFormat('EEEE d MMMM').format(now), style: TextStyle(fontSize: 16 * scale, color: colors.dim)))),
              if (time != null) Positioned(left: 22, top: at(inset + 78, inset + 10), child: Transform.scale(alignment: Alignment.topLeft, scale: at(1, .5), child: Text(time, style: timeStyle))),
              Positioned(
                left: 22, bottom: at(20, 12), width: at(sky.whole ? w - 44 : w * .56, w - 150),
                child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(sky.title, maxLines: t > .4 ? 1 : 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: at(sky.entry == null ? 34 : 25, sky.entry == null ? 22 : 16) * scale, height: 1.08, letterSpacing: at(sky.entry == null ? -1 : -.3, 0), fontWeight: FontWeight.w700, color: Colors.white)),
                  ClipRect(child: Align(alignment: Alignment.topLeft, heightFactor: rest, child: Opacity(opacity: rest, child: Padding(padding: const EdgeInsets.only(top: 5), child: Text(sky.line, maxLines: 3, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: (sky.whole ? 18 : 16) * scale, height: 1.3, color: colors.dim)))))),
                ]),
              ),
              Positioned(top: inset + 4, right: 8, child: IgnorePointer(ignoring: rest == 0, child: Opacity(opacity: rest, child: settings))),
            ]);
          }),
        ),
      ),
    );
  }
}
