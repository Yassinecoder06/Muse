import 'dart:ui';
import 'package:flutter_test/flutter_test.dart';
import 'package:muse_mobile/data/board/element.dart';
import 'package:muse_mobile/data/board/geometry.dart';
import 'package:muse_mobile/data/board/session.dart';
import 'package:muse_mobile/data/store.dart';
import 'fake_muse.dart';

El box(String id, double x, double y, {double w = 100, double h = 50, double z = 1, Map<String, dynamic> more = const {}}) => El.box('rectangle', id, z, Rect.fromLTWH(x, y, w, h)).but(more);
El arrow(String id, String? from, String? to, [List<Offset> points = const [Offset.zero, Offset(1, 1)]]) => El.line('arrow', id, 9, points).but({'from': from, 'to': to});
String ids(Iterable<El> l) => ([for (final e in l) e.id]..sort()).join(',');

void main() {
  // The cases of client/src/services/board/board.test.ts: both must agree.
  test('camera and snapping', () {
    const camera = Camera(Offset(30, -20), 2);
    expect(camera.toWorld(camera.toScreen(const Offset(12, 34))), const Offset(12, 34));
    final zoomed = camera.zoomAt(const Offset(200, 100), 1.5);
    expect((zoomed.toWorld(const Offset(200, 100)) - camera.toWorld(const Offset(200, 100))).distance, lessThan(.001));
    expect(camera.zoomAt(Offset.zero, 1e9).zoom, 10);
    expect(snapToGrid(const Offset(29, 31)), const Offset(20, 40));
    expect(snapAngle(Offset.zero, const Offset(100, 4)).dy, closeTo(0, .001));
    expect(snapAngle(Offset.zero, const Offset(100, 12), near: 3), const Offset(100, 12));
    expect(snapBox(const Rect.fromLTWH(103, 300, 100, 50), [const Rect.fromLTWH(100, 0, 100, 50)], 8), (by: const Offset(-3, 0), x: 100.0, y: null));
  });
  test('resizing flips over, keeps proportions, and stretches together', () {
    const r = Rect.fromLTWH(0, 0, 100, 100), corner = Offset(1, 1);
    expect(pullHandle(r, corner, const Offset(-50, 100), keep: false), const Rect.fromLTWH(-50, 0, 50, 100));
    expect(pullHandle(const Rect.fromLTWH(0, 0, 100, 50), const Offset(-1, -1), const Offset(-100, 0), keep: true), const Rect.fromLTWH(-100, -50, 200, 100));
    expect(stretch(box('a', 50, 50), const Rect.fromLTWH(0, 0, 200, 100), const Rect.fromLTWH(0, 0, 400, 200)).bounds, const Rect.fromLTWH(100, 100, 200, 100));
  });
  test('touching: empty outlines let through, filled ones do not', () {
    final back = box('back', 20, 10, w: 20, h: 20, more: {'fill': 'red'}), front = box('front', 0, 0, z: 2);
    expect(elementAt([back, front], const Offset(30, 20), 4)?.id, 'back');
    expect(elementAt([back, front.but({'fill': 'blue'})], const Offset(30, 20), 4)?.id, 'front');
    expect(elementAt([front.but({'type': 'ellipse', 'fill': 'blue'})], const Offset(2, 2), 1), null);
    expect(boxAt([front], const Offset(50, 25), 0)?.id, 'front');
    expect(edgePoint(box('a', 0, 0), const Offset(500, 25), gap: 0), const Offset(100, 25));
  });

  test('one gesture is one step to undo, and arrows come along', () async {
    final written = <Patch>[];
    final s = BoardSession(read: () async => [box('a', 0, 0), box('b', 300, 0), arrow('ab', 'a', 'b')], write: (p) async => written.add(p), wait: Duration.zero);
    await s.load();
    s.begin();
    for (var x = 10.0; x <= 100; x += 10) {
      s.change([box('b', 300 + x, 0)]);
    }
    s.end();
    expect(s['ab']!.points.last.dx, 394);
    await s.save();
    expect((written.length, ids(written.single.put)), (1, 'ab,b'));
    s.undo();
    expect((s['b']!.bounds.left, s.canUndo, s.canRedo), (300, false, true));
    s.change([], ['b']);
    expect(s['ab']!.to, null);
    s.undo();
    expect(s['ab']!.to, 'b');
    s..begin()..change([box('new', 5, 5)])..cancel();
    expect((s['new'], s.canUndo), (null, false));
    await s.close();
  });

  late FakeMuse muse;
  late Store store;
  Future<BoardSession> open(String id) async {
    final s = BoardSession(read: () => store.elements(id), write: (p) => store.draw(id, p), wait: const Duration(hours: 1));
    await s.load();
    return s;
  }

  setUp(() async {
    muse = FakeMuse();
    muse.boards['b'] = {'id': 'b', 'title': 'Plan', 'revision': 3, 'deleted_at': null, 'updated_at': '2026-12-30T10:00:00.000Z', 'elements': [box('a', 0, 0, more: {'text': 'Launch'}).json]};
    (store, _) = await signedInStore(muse);
  });

  test('boards come with the first sync, and only changed ones again', () async {
    expect((store.boards.value.single.title, store.boards.value.single.text, ids((await store.elements('b'))!)), ('Plan', 'Launch', 'a'));
    muse.log.clear();
    await store.sync();
    expect(muse.log.where((l) => l.contains('boards')), ['GET boards']);
    muse.drawn('b', [box('agent', 0, 200).json]);
    await store.sync();
    expect(ids((await store.elements('b'))!), 'a,agent');
  });

  test('drawn offline on both sides: nothing is lost, and little is sent', () async {
    final s = await open('b');
    muse.online = false;
    s.change([box('mine', 0, 400)]);
    await s.save();
    s.change([box('mine', 50, 400), box('brief', 0, 0)]);
    await s.save();
    s.change([], ['brief', 'a']);
    await s.save();
    await store.syncBoard('b');
    expect((store.state, store.waiting), (SyncState.offline, 1));
    muse.drawn('b', [box('agent', 0, 200).json]);
    muse.online = true;
    await store.syncBoard('b');
    await s.load();
    expect((ids(s.elements), store.waiting, store.state), ('agent,mine', 0, SyncState.idle));
    expect([for (final e in muse.boards['b']!['elements'] as List) e['id']], ['agent', 'mine']);
    expect(s['mine']!.bounds.left, 50);
    muse.log.clear();
    await store.syncBoard('b');
    expect(muse.log, ['GET boards/b']);
  });

  test('drawing while the answer is on its way stays', () async {
    final s = await open('b');
    s.change([box('one', 0, 100)]);
    await s.save();
    muse.before = (r) async {
      if (r.method != 'PATCH') return;
      muse.before = null;
      s.change([box('two', 0, 200)]);
      await s.save();
    };
    await store.syncBoard('b');
    await s.load();
    expect((ids(s.elements), store.waiting), ('a,one,two', 0));
    expect((muse.boards['b']!['elements'] as List).length, 3);
  });

  test('new, renamed, trashed and restored', () async {
    muse.online = false;
    final id = await store.createBoard(title: 'Idea'), s = await open(id);
    s.change([box('x', 0, 0)]);
    await s.close();
    await store.renameBoard(id, 'Better idea');
    muse.online = true;
    await store.sync();
    expect((muse.boards[id]!['title'], (muse.boards[id]!['elements'] as List).length), ('Better idea', 1));
    final board = store.boards.value.firstWhere((b) => b.id == id);
    await store.trashBoard(board);
    await store.sync();
    expect((muse.boards[id]!['deleted_at'], store.boards.value.length, await store.elements(id)), ('now', 1, null));
    await store.restoreBoard(board);
    await store.sync();
    expect(ids((await store.elements(id))!), 'x');
  });

  test('a board deleted elsewhere goes, and a refused change does not block', () async {
    muse.failWith = 400;
    final s = await open('b');
    s.change([box('bad', 0, 0)]);
    await s.save();
    await store.syncBoard('b');
    await s.load();
    expect((ids(s.elements), store.waiting), ('a', 0));
    expect(store.messages.value, contains('refused'));
    muse.boards['b']!['deleted_at'] = 'now';
    muse.boards['b']!['revision'] = 9;
    await store.syncBoard('b');
    await s.load();
    expect((s.gone, store.boards.value.length), (true, 0));
    await store.signOut();
    expect(await store.db.elements('b'), isEmpty);
  });

  test('a small preview shows all of a very large board', () {
    const area = Rect.fromLTWH(-3000, 0, 9000, 30000), view = Rect.fromLTWH(0, 0, 160, 130);
    final shown = Camera.fit(area, view, padding: 12, minZoom: .001).rectToScreen(area);
    expect(insideOf(shown, view), true);
    expect(Camera.fit(area, view).zoom, Camera.minZoom, reason: 'fingers can still zoom from here');
  });
}
