import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../data/board/element.dart';
import '../../data/board/geometry.dart';
import '../../data/store.dart';
import '../bird.dart';
import '../notes.dart';
import '../theme.dart';
import 'board_screen.dart';
import 'cards.dart';
import 'paint.dart';

/// All boards as small pictures, the newest first.
class BoardsGrid extends StatefulWidget {
  const BoardsGrid(this.store, {super.key, required this.query});
  final Store store;
  final String query;
  @override
  State<BoardsGrid> createState() => _BoardsGridState();
}

class _BoardsGridState extends State<BoardsGrid> {
  late final _pictures = Pictures(widget.store);
  final _elements = <String, (DateTime, int, Future<List<El>?>)>{};

  @override
  void dispose() {
    _pictures.dispose();
    super.dispose();
  }

  /// Read once, and again when the board changed.
  Future<List<El>?> _of(Board b) {
    final known = _elements[b.id];
    if (known != null && known.$1 == b.updated && known.$2 == b.revision) return known.$3;
    final read = widget.store.elements(b.id);
    _elements[b.id] = (b.updated, b.revision, read);
    return read;
  }

  Future<void> _menu(Board b) async {
    final what = await showModalBottomSheet<String>(
      context: context, showDragHandle: true,
      builder: (context) => SafeArea(child: Padding(padding: const EdgeInsets.fromLTRB(22, 0, 22, 12), child: Lines([
        ListTile(leading: const Icon(Icons.edit_outlined), title: const Text('Rename'), onTap: () => Navigator.pop(context, 'name')),
        ListTile(leading: const Icon(Icons.delete_outline_rounded), title: const Text('Move to trash'), onTap: () => Navigator.pop(context, 'trash')),
      ]))),
    );
    if (!mounted || what == null) return;
    if (what == 'trash') return trashBoard(context, widget.store, b);
    final name = await askBoardName(context, b.title);
    if (name != null) await widget.store.renameBoard(b.id, name);
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
        valueListenable: widget.store.boards,
        builder: (context, all, _) {
          final found = [for (final b in all) if (widget.query.trim().isEmpty || matches('${b.title} ${b.text}', widget.query)) b], scheme = Theme.of(context).colorScheme, ink = BoardInk.of(context);
          if (found.isEmpty) return SliverPadding(padding: const EdgeInsets.only(top: 16), sliver: SliverToBoxAdapter(child: all.isEmpty ? const EmptyState(BirdPose.perch, 'No boards yet', 'Tap + and choose Board to sketch a plan or map an idea.') : const EmptyState(BirdPose.perch, 'No boards found', 'Try other words.')));
          final look = (ink: ink, info: (El e) => cardInfo(widget.store, e.ref), picture: (String src) => _pictures[src]);
          return SliverPadding(
            padding: const EdgeInsets.fromLTRB(22, 18, 22, 28),
            sliver: SliverGrid.builder(
              gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(maxCrossAxisExtent: 260, mainAxisSpacing: 18, crossAxisSpacing: 14, mainAxisExtent: 130 + 52 * MediaQuery.textScalerOf(context).scale(10) / 10), itemCount: found.length,
              itemBuilder: (context, i) {
                final b = found[i];
                return InkWell(
                  key: ValueKey('board-${b.id}'), borderRadius: leaf(20, 7), onTap: () => openBoard(context, widget.store, b.id), onLongPress: () => _menu(b),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Expanded(
                      child: Container(
                        clipBehavior: Clip.antiAlias, foregroundDecoration: BoxDecoration(borderRadius: leaf(20, 7), border: Border.all(color: scheme.outlineVariant)), decoration: BoxDecoration(color: ink.page, borderRadius: leaf(20, 7)),
                        child: FutureBuilder(
                          future: _of(b),
                          builder: (_, read) {
                            final elements = [...?read.data?.take(250)];
                            if (elements.isEmpty) return Icon(Icons.draw_outlined, size: 30, color: scheme.onSurfaceVariant);
                            final area = boundsOf(elements);
                            return RepaintBoundary(child: CustomPaint(painter: BoardPainter(elements: () => elements, camera: (size) => Camera.fit(area, Offset.zero & size, padding: 12, minZoom: .001, maxZoom: 1), look: look, repaint: _pictures)));
                          },
                        ),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(b.title.isEmpty ? 'Untitled board' : b.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 17, height: 1.25, fontWeight: FontWeight.w700, color: b.title.isEmpty ? scheme.onSurfaceVariant : null)),
                    Text(DateFormat(b.updated.year == DateTime.now().year ? 'd MMMM' : 'd MMM y').format(b.updated), maxLines: 1, style: TextStyle(fontSize: 15, color: scheme.onSurfaceVariant)),
                  ]),
                );
              },
            ),
          );
        },
      );
}
