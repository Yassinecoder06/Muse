import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../data/models.dart';
import '../data/store.dart';
import 'bird.dart';
import 'board/boards_grid.dart';
import 'note_screen.dart';
import 'theme.dart';

Future<void> openNote(BuildContext context, Store store, String id, {bool fresh = false}) => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => NoteScreen(store, id, fresh: fresh)));

/// Every word must appear somewhere in the note; accents and case don't matter.
String _fold(String s) {
  const from = 'àâäáãçéèêëíìîïñóòôöõúùûü', to = 'aaaaaceeeeiiiinooooouuuu';
  return s.toLowerCase().split('').map((c) => from.contains(c) ? to[from.indexOf(c)] : c).join();
}

bool matches(String text, String query) {
  final folded = _fold(text);
  return _fold(query).split(RegExp(r'\s+')).every(folded.contains);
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
  const NotesPage(this.store, {super.key, required this.settings});
  final Store store;
  final Widget settings;
  @override
  State<NotesPage> createState() => _NotesPageState();
}

class _NotesPageState extends State<NotesPage> {
  final _search = TextEditingController();
  bool _favorites = false, _boards = false;
  String? _tag;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Widget _filter(String label, bool chosen, VoidCallback onTap) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(selected: chosen, child: TextButton(style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 10), minimumSize: const Size(0, 44), foregroundColor: chosen ? scheme.primary : scheme.onSurfaceVariant, textStyle: TextStyle(fontFamily: 'Muse', fontSize: 16, fontWeight: chosen ? FontWeight.w700 : FontWeight.w400)), onPressed: () => setState(onTap), child: Text(label)));
  }

  /// "Today", "This week", then by month.
  static String _group(DateTime at, DateTime now) {
    final days = DateTime.utc(now.year, now.month, now.day).difference(DateTime.utc(at.year, at.month, at.day)).inDays;
    return days <= 0 ? 'Today' : days < 7 ? 'This week' : at.year == now.year && at.month == now.month ? 'This month' : DateFormat(at.year == now.year ? 'MMMM' : 'MMMM y').format(at);
  }

  /// Notes and boards share a tab: both are what you put down.
  Widget _head() {
    final scheme = Theme.of(context).colorScheme;
    Widget side(String name, bool boards) => Semantics(
          button: true, selected: _boards == boards, label: name, excludeSemantics: true, onTap: () => setState(() => _boards = boards),
          child: GestureDetector(key: ValueKey('side-$name'), behavior: HitTestBehavior.opaque, onTap: () => setState(() { _boards = boards; _search.clear(); }), child: Padding(padding: const EdgeInsets.fromLTRB(0, 6, 18, 6), child: Text(name, style: _boards == boards ? null : TextStyle(color: scheme.outline.withValues(alpha: .6))))),
        );
    return PageHead(Row(mainAxisSize: MainAxisSize.min, children: [side('Notes', false), side('Boards', true)]), actions: [widget.settings]);
  }

  Widget _boardList() => CustomScrollView(physics: const AlwaysScrollableScrollPhysics(), slivers: [
        SliverToBoxAdapter(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            _head(),
            Padding(padding: const EdgeInsets.fromLTRB(22, 4, 22, 0), child: TextField(controller: _search, onChanged: (_) => setState(() {}), textInputAction: TextInputAction.search, decoration: InputDecoration(hintText: 'Search names and what is written', suffixIcon: _search.text.isEmpty ? null : IconButton(tooltip: 'Clear search', icon: const Icon(Icons.close), onPressed: () => setState(_search.clear))))),
          ]),
        ),
        BoardsGrid(widget.store, query: _search.text),
      ]);

  @override
  Widget build(BuildContext context) {
    if (_boards) return _boardList();
    final all = widget.store.notes, scheme = Theme.of(context).colorScheme, now = DateTime.now();
    final tags = {for (final n in all) ...n.tags}.toList()..sort();
    if (_tag != null && !tags.contains(_tag)) _tag = null;
    final found = findNotes(all, _search.text, favorites: _favorites, tag: _tag), filtered = _search.text.isNotEmpty || _favorites || _tag != null;
    return ListView.builder(
      physics: const AlwaysScrollableScrollPhysics(), padding: const EdgeInsets.only(bottom: 28), itemCount: found.isEmpty ? 2 : found.length + 1,
      itemBuilder: (context, i) {
        if (i == 0) {
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            _head(),
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 4, 22, 0),
              child: TextField(
                controller: _search, onChanged: (_) => setState(() {}), textInputAction: TextInputAction.search,
                decoration: InputDecoration(hintText: all.isEmpty ? 'Search notes' : 'Search ${all.length} note${all.length == 1 ? '' : 's'}', suffixIcon: _search.text.isEmpty ? null : IconButton(tooltip: 'Clear search', icon: const Icon(Icons.close), onPressed: () => setState(_search.clear))),
              ),
            ),
            if (_favorites || tags.isNotEmpty || all.any((n) => n.favorite))
              SingleChildScrollView(
                  scrollDirection: Axis.horizontal, padding: const EdgeInsets.fromLTRB(12, 4, 12, 0),
                  child: Row(children: [
                    _filter('All', !_favorites && _tag == null, () { _favorites = false; _tag = null; }),
                    _filter('Favourites', _favorites, () => _favorites = !_favorites),
                    for (final t in tags) _filter(t, _tag == t, () => _tag = _tag == t ? null : t),
                  ])),
          ]);
        }
        if (found.isEmpty) return Padding(padding: const EdgeInsets.only(top: 16), child: filtered ? const EmptyState(BirdPose.perch, 'No notes found', 'Try other words, or choose All.') : const EmptyState(BirdPose.perch, 'No notes yet', 'Tap + and choose Note to write one.'));
        final n = found[i - 1], group = _group(n.updated, now), first = i == 1 || _group(found[i - 2].updated, now) != group;
        final preview = n.plain.replaceAll(RegExp('[☐☑] ?'), '').replaceAll('\n', ' '), untitled = n.title.isEmpty, big = i == 1 && !filtered; // the newest one is large
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 22),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (first) SectionTitle(group),
            InkWell(
              onTap: () => openNote(context, widget.store, n.id),
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 12),
                decoration: BoxDecoration(border: Border(bottom: BorderSide(color: scheme.outlineVariant))),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Expanded(child: Text(untitled ? 'Untitled note' : n.title, maxLines: big ? 2 : 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: big ? 27 : 19, height: 1.2, letterSpacing: big ? -.5 : 0, fontWeight: FontWeight.w700, color: untitled ? scheme.onSurfaceVariant : null))),
                    if (n.favorite) Icon(Icons.star_rounded, size: 20, color: scheme.primary, semanticLabel: 'Favourite'),
                  ]),
                  if (preview.isNotEmpty) Padding(padding: EdgeInsets.only(top: big ? 5 : 2), child: Text(preview, maxLines: big ? 3 : 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 17, height: 1.3, color: big ? null : scheme.onSurfaceVariant))),
                ]),
              ),
            ),
          ]),
        );
      },
    );
  }
}
