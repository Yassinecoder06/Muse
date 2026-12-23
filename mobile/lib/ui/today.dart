import 'package:flutter/material.dart';
import '../data/store.dart';
import '../data/summary.dart';
import 'entry_tile.dart';
import 'theme.dart';

class TodayPage extends StatelessWidget {
  const TodayPage(this.store, {super.key});
  final Store store;

  @override
  Widget build(BuildContext context) {
    final l = todayLists(store.entries, DateTime.now());
    final late = Theme.of(context).colorScheme.error;
    return ListView(physics: const AlwaysScrollableScrollPhysics(), padding: const EdgeInsets.fromLTRB(16, 0, 16, 96), children: [
      if (l.late.isNotEmpty) ...[SectionTitle('Late (${l.late.length})', color: late), for (final e in l.late) EntryTile(store, e, key: ValueKey(e.key), showDay: true)],
      const SectionTitle('Today'),
      if (l.today.isEmpty)
        Padding(padding: const EdgeInsets.fromLTRB(4, 4, 4, 8), child: Text(l.done.isEmpty ? 'Nothing planned. Tap + to add something.' : 'Everything is done for today.', style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant))),
      for (final e in l.today) EntryTile(store, e, key: ValueKey(e.key)),
      if (l.next.isNotEmpty) ...[const SectionTitle('Next 7 days'), for (final e in l.next) EntryTile(store, e, key: ValueKey(e.key), showDay: true)],
      if (l.undated.isNotEmpty) ...[const SectionTitle('No date'), for (final e in l.undated) EntryTile(store, e, key: ValueKey(e.key))],
      if (l.done.isNotEmpty) ...[const SectionTitle('Done today'), for (final e in l.done) EntryTile(store, e, key: ValueKey(e.key))],
    ]);
  }
}
