import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:muse_mobile/data/board/element.dart';
import 'package:muse_mobile/data/models.dart';
import 'package:muse_mobile/data/store.dart';
import 'package:muse_mobile/ui/app.dart';
import 'package:muse_mobile/ui/board/board_screen.dart';
import 'package:muse_mobile/ui/board/tools.dart';
import 'fake_muse.dart';

void main() {
  setUp(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    AndroidFlutterLocalNotificationsPlugin.registerWith();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('dexterous.com/flutter/local_notifications'), (_) async => true);
    await (FontLoader('Patrick Hand')..addFont(rootBundle.load('assets/fonts/PatrickHand-Regular.ttf'))).load();
  });

  late FakeMuse muse;
  late Store store;
  BoardScreenState screen(WidgetTester t) => t.state(find.byType(BoardScreen));

  /// Lets the phone's database and the fake Muse answer.
  Future<void> settle(WidgetTester t, [int ms = 60]) async {
    for (var i = 0; i < 4; i++) {
      await t.runAsync(() => Future<void>.delayed(Duration(milliseconds: ms ~/ 4)));
      await t.pump(const Duration(milliseconds: 200));
    }
  }

  Future<void> start(WidgetTester t, {Size size = const Size(400, 860), double text = 1, List<El> on = const []}) async {
    t.view..physicalSize = size..devicePixelRatio = 1;
    t.platformDispatcher.textScaleFactorTestValue = text;
    addTearDown(() { t.view.reset(); t.platformDispatcher.clearAllTestValues(); });
    muse = FakeMuse();
    muse.data['tasks']!['t'] = {'id': 't', 'text': 'Buy milk', 'completed': false};
    muse.boards['b'] = {'id': 'b', 'title': 'Launch plan', 'revision': 1, 'deleted_at': null, 'updated_at': isoUtc(DateTime.now()), 'elements': [for (final e in on) e.json]};
    (store, _) = (await t.runAsync(() => signedInStore(muse)))!;
    await t.pumpWidget(MuseApp(store: store));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('tab-Notes')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('side-Boards')));
    await settle(t);
    expect(find.text('Launch plan'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('board-b')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    await settle(t);
  }

  Offset origin(WidgetTester t) => t.getTopLeft(find.byKey(const ValueKey('board-area')));
  Offset at(WidgetTester t, Offset world) => origin(t) + screen(t).camera.value.toScreen(world);
  Future<void> tool(WidgetTester t, String name) async {
    await t.tap(find.byKey(ValueKey('tool-$name')));
    await t.pump(const Duration(milliseconds: 200));
  }

  Future<TestGesture> stroke(WidgetTester t, List<Offset> points) async {
    final g = await t.startGesture(points.first);
    for (final p in points.skip(1)) {
      await g.moveTo(p);
    }
    await t.pump();
    return g;
  }

  Future<void> leave(WidgetTester t) async {
    await t.pumpWidget(const SizedBox());
    await settle(t);
  }

  final idea = El.box('rectangle', 'idea', 1, const Rect.fromLTWH(0, 0, 160, 90)).but({'text': 'Make a video'});

  testWidgets('draw, undo with two fingers, and it reaches Muse', (t) async {
    await start(t);
    await tool(t, 'pen');
    final c = t.getCenter(find.byKey(const ValueKey('board-area')));
    await (await stroke(t, [for (var i = 0; i < 40; i++) c + Offset(i * 3 - 60, i.isEven ? 20 : -20)])).up();
    await t.pump();
    final s = screen(t).session;
    expect([for (final e in s.elements) e.type], ['freehand']);
    await settle(t, 1200);
    await t.pump(const Duration(seconds: 1));
    await settle(t);
    expect((muse.boards['b']!['elements'] as List).length, 1);

    final a = await t.startGesture(c, pointer: 7), b = await t.startGesture(c + const Offset(60, 0), pointer: 8);
    await a.up();
    await b.up();
    await t.pump();
    expect((s.elements.length, s.canRedo), (0, true));
    // Two fingers that move only move the board.
    final before = screen(t).camera.value, g1 = await t.startGesture(c, pointer: 9), g2 = await t.startGesture(c + const Offset(60, 0), pointer: 10);
    await g2.moveBy(const Offset(60, 0));
    await g1.moveBy(const Offset(-10, 0));
    await g1.up();
    await g2.up();
    await t.pump();
    expect((screen(t).camera.value.zoom > before.zoom * 1.5, s.elements.length, s.canRedo), (true, 0, true));
    await leave(t);
  });

  testWidgets('held still, a round stroke becomes a circle and a line between boxes an arrow', (t) async {
    await start(t, on: [idea, idea.but({'id': 'two', 'z': 2, 'y': 300, 'text': ''})]);
    await tool(t, 'pen');
    final s = screen(t).session;
    var g = await stroke(t, [for (var i = 0; i <= 20; i++) at(t, Offset(80, 70 + i * 13))]);
    await t.pump(const Duration(milliseconds: 600));
    await g.up();
    await t.pump();
    final arrow = s.elements.last;
    expect((arrow.type, arrow.from, arrow.to), ('arrow', 'idea', 'two'));
    expect([arrow.points.first.dy, arrow.points.last.dy], [closeTo(96, 1), closeTo(294, 1)]);
    g = await stroke(t, [for (var i = 0; i < 60; i++) at(t, const Offset(80, 200) + Offset.fromDirection(i / 9.6, 50))]);
    await t.pump(const Duration(milliseconds: 600));
    await g.up();
    await t.pump();
    final circle = s.elements.last;
    expect([circle.type, circle.bounds.width, circle.bounds.height], ['ellipse', closeTo(100, 3), closeTo(circle.bounds.width, .1)]);
    await leave(t);
  });

  testWidgets('move, resize, write, grow a mind map, and make a task of it', (t) async {
    await start(t, on: [idea]);
    final s = screen(t).session;
    await (await stroke(t, [at(t, const Offset(80, 45)), at(t, const Offset(80, 65)), at(t, const Offset(80, 145))])).up();
    await t.pump();
    expect([s['idea']!.bounds.top, screen(t).selected], [closeTo(100, 1), {'idea'}]);
    s.undo();
    await t.pump();
    expect(s['idea']!.bounds.top, 0);

    // The bud on its right: a new box with an arrow, ready to write in.
    final frame = Rect.fromPoints(at(t, Offset.zero), at(t, const Offset(160, 90))).inflate(9);
    await t.tapAt(frame.centerRight + const Offset(26, 0));
    await t.pump();
    expect((s.elements.length, find.byType(TextField).evaluate().length), (3, 1));
    await t.enterText(find.byType(TextField), 'Record the voice');
    await t.pumpAndSettle();
    await t.tap(find.text('Done'));
    await t.pumpAndSettle();
    final grown = s.elements.firstWhere((e) => e.text == 'Record the voice'), link = s.elements.firstWhere((e) => e.isLine);
    expect([grown.bounds.left, link.from, link.to], [greaterThan(200), 'idea', grown.id]);
    s.undo();
    expect(s.elements.length, 1, reason: 'box, arrow and writing are one step');
    s.redo();
    await t.pumpAndSettle();

    screen(t).showAll();
    await t.pumpAndSettle();
    await t.tapAt(at(t, grown.bounds.center));
    await t.pump(const Duration(milliseconds: 500));
    await t.runAsync(() async {
      await t.tap(find.byTooltip('Make it a task'));
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await t.pumpAndSettle();
    final card = s[grown.id]!;
    expect((card.type, card.ref.$1, s[link.id]!.to), ('card', 'task', grown.id));
    expect(store.entries.map((e) => e.title), contains('Record the voice'));
    await settle(t, 1200);
    await t.pump(const Duration(seconds: 1));
    await settle(t);
    expect(muse.log.lastIndexOf('POST tasks'), lessThan(muse.log.lastIndexOf('PATCH boards/b/scene')), reason: 'the card must find its task');

    // Its box ticks the task, here and in the list.
    final r = card.bounds;
    await t.runAsync(() async {
      await t.tapAt(at(t, r.topLeft + const Offset(20, 20)));
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await t.pump();
    expect(store.entries.firstWhere((e) => e.title == 'Record the voice').done, true);
    await leave(t);
  });

  testWidgets('a pen draws while the palm only moves the board; the eraser takes whole things', (t) async {
    await start(t, on: [idea]);
    await tool(t, 'pen');
    final s = screen(t).session, c = at(t, const Offset(80, 200));
    final pen = await t.startGesture(c, kind: PointerDeviceKind.stylus);
    await pen.moveBy(const Offset(40, 30));
    await pen.up();
    expect(s.elements.length, 2);
    await (await stroke(t, [c, c + const Offset(0, 40)])).up();
    await t.pump();
    expect(s.elements.length, 2);
    await t.pumpAndSettle();
    final rubber = await t.startGesture(at(t, const Offset(-40, 45)), kind: PointerDeviceKind.invertedStylus);
    await rubber.moveTo(at(t, const Offset(40, 45)));
    await rubber.up();
    await t.pump();
    expect(s['idea'], null);
    await leave(t);
  });

  testWidgets('somebody else draws while the board is open', (t) async {
    await start(t, on: [idea]);
    muse.drawn('b', [idea.but({'id': 'far', 'x': 4000, 'text': 'From Claude'}).json]);
    await t.pump(const Duration(seconds: 2));
    await settle(t);
    expect(screen(t).session['far']?.text, 'From Claude');
    await t.tap(find.text('Something new was drawn'));
    await t.pumpAndSettle();
    expect(screen(t).camera.value.toWorld(const Offset(200, 300)).dx, greaterThan(3800));
    muse.boards['b']!['deleted_at'] = 'now';
    muse.boards['b']!['revision'] = 50;
    await t.pump(const Duration(seconds: 2));
    await settle(t);
    expect(find.text('This board is gone'), findsOneWidget);
    await leave(t);
  });

  testWidgets('a new board opened by mistake leaves nothing behind', (t) async {
    await start(t);
    await t.runAsync(() async {
      await t.tap(find.byTooltip('Back'));
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('add')));
    await t.pumpAndSettle();
    await t.runAsync(() async {
      await t.tap(find.byKey(const ValueKey('add-board')));
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    await settle(t);
    expect((store.boards.value.length, screen(t).tool), (2, Tool.pen));
    expect(find.text('Draw something'), findsOneWidget);
    await t.runAsync(() async {
      await t.tap(find.byTooltip('Back'));
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await settle(t);
    expect(store.boards.value.length, 1);
    await leave(t);
  });

  for (final (name, size, text) in [('a small phone with large text', const Size(320, 600), 1.6), ('a phone on its side', const Size(860, 400), 1.0)]) {
    testWidgets('everything fits on $name', (t) async {
      await start(t, size: size, text: text, on: [idea]);
      expect(t.takeException(), null);
      await t.tapAt(at(t, const Offset(80, 45)));
      await t.pump(const Duration(milliseconds: 500));
      await t.tap(find.byTooltip('Look'));
      await t.pump(const Duration(milliseconds: 300));
      expect(t.takeException(), null, reason: 'look');
      await tool(t, 'pen');
      expect(find.byType(LookPanel), findsNothing, reason: 'it would cover what is drawn');
      await tool(t, 'Shapes');
      expect(t.takeException(), null, reason: 'shapes');
      await t.tap(find.byKey(const ValueKey('board-add')));
      await t.pump();
      await t.pump(const Duration(milliseconds: 500));
      expect(t.takeException(), null, reason: 'add');
      await t.ensureVisible(find.text('From Muse'));
      await t.pump(const Duration(milliseconds: 100));
      await t.tap(find.text('From Muse'));
      await t.pump(const Duration(milliseconds: 500));
      await t.pump(const Duration(milliseconds: 500));
      expect(t.takeException(), null, reason: 'pick');
      await t.tap(find.text('Buy milk'));
      await t.pump(const Duration(milliseconds: 500));
      await t.pump(const Duration(milliseconds: 500));
      expect(screen(t).session.elements.last.ref, ('task', 't'));
      expect(t.takeException(), null);
      await leave(t);
    });
  }
}
