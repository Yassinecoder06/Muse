import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../data/models.dart';
import '../data/store.dart';
import 'entry_tile.dart';
import 'note_screen.dart';
import 'theme.dart';

Future<void> openNote(BuildContext context, Store store, String id, {bool fresh = false}) => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => NoteScreen(store, id, fresh: fresh)));

/// Every word must appear somewhere in the note; accents and case don't matter.
String _fold(String s) {
  const from = 'àâäáãçéèêëíìîïñóòôöõúùûü', to = 'aaaaaceeeeiiiinooooouuuu';
  return s.toLowerCase().split('').map((c) => from.contains(c) ? to[from.indexOf(c)] : c).join();
}

List<Note> findNotes(List<Note> notes, String query, {bool favorites = false, String? tag}) {
  final words = _fold(query).split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
  return [
    for (final n in notes)
      if ((!favorites || n.favorite) && (tag == null || n.tags.contains(tag)))
        if (words.isEmpty || () { final text = _fold('${n.title} ${n.plain} ${n.tags.join(' ')}'); return words.every(text.contains); }()) n
  ];
}

class NotesPage extends StatefulWidget {
  const NotesPage(this.store, {super.key});
  final Store store;
  @override
  State<NotesPage> createState() => _NotesPageState();
}

class _NotesPageState extends State<NotesPage> {
  final _search = TextEditingController();
  bool _favorites = false;
  String? _tag;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final all = widget.store.notes, scheme = Theme.of(context).colorScheme;
    final tags = {for (final n in all) ...n.tags}.toList()..sort();
    if (_tag != null && !tags.contains(_tag)) _tag = null;
    final found = findNotes(all, _search.text, favorites: _favorites, tag: _tag), filtered = _search.text.isNotEmpty || _favorites || _tag != null;
    return ListView.builder(
      physics: const AlwaysScrollableScrollPhysics(), padding: const EdgeInsets.fromLTRB(16, 4, 16, 96), itemCount: found.isEmpty ? 2 : found.length + 1,
      itemBuilder: (context, i) {
        if (i == 0) {
          return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            TextField(
              controller: _search, onChanged: (_) => setState(() {}), textInputAction: TextInputAction.search,
              decoration: InputDecoration(hintText: 'Search notes', prefixIcon: const Icon(Icons.search), contentPadding: EdgeInsets.zero, suffixIcon: _search.text.isEmpty ? null : IconButton(tooltip: 'Clear search', icon: const Icon(Icons.close), onPressed: () => setState(_search.clear))),
            ),
            const SizedBox(height: 8),
            SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(spacing: 8, children: [
                  ChoiceChip(label: const Text('All'), selected: !_favorites && _tag == null, onSelected: (_) => setState(() { _favorites = false; _tag = null; })),
                  FilterChip(avatar: const Icon(Icons.star, size: 18), showCheckmark: false, label: const Text('Favourites'), selected: _favorites, onSelected: (v) => setState(() => _favorites = v)),
                  for (final t in tags) ChoiceChip(label: Text(t), selected: _tag == t, onSelected: (v) => setState(() => _tag = v ? t : null)),
                ])),
            const SizedBox(height: 12),
          ]);
        }
        if (found.isEmpty) return filtered ? const EmptyState(Icons.search_off, 'No notes found', 'Try other words, or choose All.') : const EmptyState(Icons.sticky_note_2_outlined, 'No notes yet', 'Tap + and choose Note to write one.');
        final n = found[i - 1], text = n.plain, untitled = n.title.isEmpty;
        final preview = text.replaceAll('\n', ' ');
        return Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Card(
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () => openNote(context, widget.store, n.id),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Expanded(child: Text(untitled ? 'Untitled note' : n.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: untitled ? scheme.onSurfaceVariant : null))),
                    if (n.favorite) const Icon(Icons.star, size: 18, color: Color(0xFFE0A100), semanticLabel: 'Favourite'),
                  ]),
                  if (preview.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: Text(preview, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(color: scheme.onSurfaceVariant, height: 1.35))),
                  const SizedBox(height: 6),
                  Text([dayOf(n.updated) == dayOf(DateTime.now()) ? DateFormat.Hm().format(n.updated) : dayName(n.updated), ...n.tags].join(' · '), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: EntryType.note.color(context))),
                ]),
              ),
            ),
          ),
        );
      },
    );
  }
}
