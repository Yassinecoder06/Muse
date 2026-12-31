import 'package:flutter/material.dart';
import '../../data/models.dart';
import '../../data/store.dart';
import '../entry_tile.dart';
import '../note_screen.dart';
import '../notes.dart';
import '../theme.dart';
import 'board_screen.dart';
import 'paint.dart';

typedef Ref = (String kind, String id);

Entry? _entry(Store store, String id) {
  final e = store.entries.where((e) => e.id == id).firstOrNull;
  return e?.current(DateTime.now()) ?? e;
}

String _when(Entry e) => e.when == null ? '' : ' · ${dayName(e.when!)}${e.allDay ? '' : ', ${clock.format(e.when!)}'}';

/// A card shows its item from the phone's own copy, so it is right offline too.
CardInfo cardInfo(Store store, Ref ref) {
  final (kind, id) = ref;
  switch (kind) {
    case 'note':
      final n = store.notes.where((n) => n.id == id).firstOrNull;
      if (n != null) return (title: n.title.isEmpty ? 'Untitled note' : n.title, label: 'Note', icon: Icons.description_outlined, done: false);
    case 'board':
      final b = store.boards.value.where((b) => b.id == id).firstOrNull;
      if (b != null) return (title: b.title.isEmpty ? 'Untitled board' : b.title, label: 'Board', icon: Icons.draw_outlined, done: false);
    default:
      final e = _entry(store, id);
      if (e != null) return (title: e.title, label: '${e.type.word}${_when(e)}', icon: e.done ? Icons.check_box_outlined : e.type == EntryType.alarm ? Icons.alarm : e.isTask ? Icons.check_box_outline_blank : Icons.event_outlined, done: e.done);
  }
  return (title: '…', label: '${kind[0].toUpperCase()}${kind.substring(1)} no longer there', icon: Icons.link_off, done: false);
}

Future<void> openCard(BuildContext context, Store store, Ref ref) async {
  final (kind, id) = ref;
  switch (kind) {
    case 'note':
      if (store.notes.any((n) => n.id == id)) await Navigator.push(context, MaterialPageRoute<void>(builder: (_) => NoteScreen(store, id)));
    case 'board':
      if (store.boards.value.any((b) => b.id == id)) await openBoard(context, store, id);
    default:
      final e = _entry(store, id);
      if (e != null) await openEntry(context, store, e);
  }
}

Future<void> tickCard(Store store, Ref ref) async {
  final e = ref.$1 == 'task' ? _entry(store, ref.$2) : null;
  if (e != null) await store.setDone(e, !e.done);
}

/// Finds a note, task, event or board to put on the board, or makes a new task.
Future<Ref?> pickItem(BuildContext context, Store store, {String? without}) => showModalBottomSheet<Ref>(context: context, isScrollControlled: true, showDragHandle: true, builder: (_) => _Picker(store, without));

class _Picker extends StatefulWidget {
  const _Picker(this.store, this.without);
  final Store store;
  final String? without;
  @override
  State<_Picker> createState() => _PickerState();
}

class _PickerState extends State<_Picker> {
  final _search = TextEditingController();
  bool _making = false;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.store, query = _search.text.trim(), ink = BoardInk.of(context), now = DateTime.now();
    final entries = [for (final e in store.entries) if (e.current(now) case final c? when !c.done) c]..sort((a, b) => (a.when ?? DateTime(9999)).compareTo(b.when ?? DateTime(9999)));
    // What is coming first, then the newest notes and boards.
    final refs = <Ref>[
      for (final e in entries) if (e.isTask || e.when == null || !e.when!.isBefore(dayOf(now)) || query.isNotEmpty) if (matches(e.title, query)) (e.kind, e.id),
      for (final n in findNotes(store.notes, query)) ('note', n.id),
      for (final b in store.boards.value) if (b.id != widget.without && matches('${b.title} ${b.text}', query)) ('board', b.id),
    ];
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(22, 0, 22, MediaQuery.viewInsetsOf(context).bottom),
        child: SizedBox(
          height: MediaQuery.sizeOf(context).height * .6,
          child: Column(children: [
            TextField(controller: _search, onChanged: (_) => setState(() {}), textInputAction: TextInputAction.search, decoration: const InputDecoration(hintText: 'Find something, or write a new task')),
            Expanded(
              child: ListView(padding: const EdgeInsets.symmetric(vertical: 8), children: [
                if (query.isNotEmpty)
                  ListTile(
                    leading: Icon(Icons.add_rounded, color: Theme.of(context).colorScheme.primary), title: Text('New task: $query', maxLines: 1, overflow: TextOverflow.ellipsis),
                    onTap: _making ? null : () async {
                      _making = true;
                      final id = await store.saveEntry('task', {'text': query});
                      if (context.mounted) Navigator.pop(context, ('task', id));
                    },
                  ),
                for (final ref in refs.take(60))
                  if (cardInfo(store, ref) case final info)
                    ListTile(leading: Icon(info.icon, color: ink.kind(ref.$1)), title: Text(info.title, maxLines: 1, overflow: TextOverflow.ellipsis), subtitle: Text(info.label), onTap: () => Navigator.pop(context, ref)),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}
