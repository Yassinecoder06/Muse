import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:muse_mobile/data/models.dart';
import 'package:muse_mobile/data/store.dart';
import 'package:muse_mobile/data/summary.dart';
import 'package:muse_mobile/ui/alarms_page.dart';
import 'package:muse_mobile/ui/app.dart';
import 'package:muse_mobile/ui/calendar.dart';
import 'package:muse_mobile/ui/entry_tile.dart';
import 'package:muse_mobile/ui/note_screen.dart';
import 'package:muse_mobile/ui/notes.dart';
import 'package:muse_mobile/ui/ring.dart';
import 'package:muse_mobile/ui/theme.dart';
import 'package:muse_mobile/ui/today.dart';
import 'package:muse_mobile/ui/bird.dart';
import 'fake_muse.dart';

void main() {
  setUp(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    AndroidFlutterLocalNotificationsPlugin.registerWith();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('dexterous.com/flutter/local_notifications'), (_) async => true);
  });
  final now = DateTime.now(), today = dayOf(now);
  DateTime day(int n) => DateTime(today.year, today.month, today.day + n);
  Entry event(String title, DateTime start, [DateTime? end, bool allDay = false]) => Entry('event', {'id': newId(), 'title': title, 'start_time': isoUtc(start), 'end_time': end == null ? null : isoUtc(end), 'all_day': allDay});

  test('month grid starts on Monday and covers the month', () {
    final dec = monthGrid(DateTime(2026, 12));
    expect((dec.first, dec.last, dec.length), (DateTime(2026, 11, 30), DateTime(2027, 1, 3), 35));
    expect(monthGrid(DateTime(2027, 2)).length, 28);
    expect(monthGrid(DateTime(2026, 8)).length, 42);
    for (var m = 1; m <= 12; m++) {
      expect(monthGrid(DateTime(2026, m)).first.weekday, DateTime.monday);
    }
  });

  test('events cover every day they last, and end at midnight', () {
    final trip = event('trip', day(0).add(const Duration(hours: 20)), day(2));
    expect([for (var i = -1; i < 4; i++) trip.covers(day(i))], [false, true, true, false, false]);
    final holiday = event('off', day(0), day(1), true);
    expect([for (var i = -1; i < 3; i++) holiday.covers(day(i))], [false, true, true, false]);
  });

  test('today sorts late, today, next and undated', () {
    Entry task(String t, String? date, [bool done = false]) => Entry('task', {'id': newId(), 'text': t, 'due_date': date, 'completed': done});
    final l = todayLists([task('late', dateKey(day(-2))), task('old done', dateKey(day(-2)), true), task('now', dateKey(day(0))), task('week', dateKey(day(7))), task('far', dateKey(day(8))), task('some day', null), event('past', day(-1))], now);
    expect([l.late, l.today, l.next, l.undated].map((x) => x.map((e) => e.title).join()), ['late', 'now', 'week', 'some day']);
  });

  test('the green says what the day holds, and the bird shows it', () {
    final noon = DateTime(2026, 12, 24, 12);
    Entry task(String t, String? date, {bool done = false, String? time}) => Entry('task', {'id': t, 'text': t, 'due_date': date, 'due_time': time, 'completed': done});
    Entry at(String t, int d, int h, {int? to, String? where}) => Entry('event', {'id': t, 'title': t, 'start_time': isoUtc(DateTime(2026, 12, d, h)), 'end_time': to == null ? null : isoUtc(DateTime(2026, 12, d, to)), 'location': where});
    DaySky sky(List<Entry> l) => skyFor(todayLists(l, noon), noon);
    final milk = task('milk', '2026-12-24'), tomorrow = at('course', 25, 9);
    final next = sky([at('past', 24, 9), at('later', 24, 18), at('meeting', 24, 14, where: 'Room 4'), milk]);
    expect((next.pose, next.title, next.line, next.whole), (BirdPose.hover, 'meeting', 'Room 4, in 2 h', false));
    expect(sky([at('lunch', 24, 11, to: 13), milk]).line, 'Until 13:00');
    expect((sky([milk, task('old', '2026-12-20')]).pose, sky([milk]).line), (BirdPose.perch, 'One thing left to do'));
    final end = sky([at('past', 24, 9), tomorrow]);
    expect((end.pose, end.title, end.line, end.whole), (BirdPose.sleep, 'Nothing left today', 'Tomorrow starts at 09:00 with course.', true));
    expect(sky([task('milk', '2026-12-24', done: true)]).pose, BirdPose.sleep);
    expect((sky([]).pose, sky([]).title), (BirdPose.perch, 'Nothing planned today'));
    expect(sky([at('trip', 27, 9)]).line, 'Next is trip on Sunday.');
  });

  testWidgets('a tapped bird moves, and rests again', (t) async {
    for (final pose in BirdPose.values) {
      await t.pumpWidget(MaterialApp(key: ValueKey(pose), home: Center(child: Bird(pose, width: 200))));
      await t.pumpAndSettle();
      await t.tap(find.byType(Bird));
      await t.pump(const Duration(milliseconds: 300));
      expect(t.binding.hasScheduledFrame, true, reason: '$pose');
      await t.pumpAndSettle();
      await t.pumpWidget(MaterialApp(key: ValueKey('still $pose'), home: MediaQuery(data: const MediaQueryData(disableAnimations: true), child: Center(child: Bird(pose, width: 200)))));
      await t.tap(find.byType(Bird));
      await t.pump();
      expect(t.binding.hasScheduledFrame, false, reason: 'motion is off');
    }
  });

  test('notes: search, previews and Markdown', () {
    final notes = [Note({'id': '1', 'title': 'Été', 'content': '<p>Plage &amp; soleil</p><p>☐ crème</p>', 'favorite': true}), Note({'id': '2', 'title': 'Work', 'content': 'x', 'tags': ['job']})];
    expect(notes[0].plain, 'Plage & soleil\n☐ crème');
    expect(findNotes(notes, 'ete CREME').single.id, '1');
    expect(findNotes(notes, '', tag: 'job').single.id, '2');
    expect(findNotes(notes, '', favorites: true).single.id, '1');
    final md = prepareContent('# Trip\n\n## Pack\n- **socks**\n- hat');
    expect(md.title, 'Trip');
    expect(md.html, '<h2>Pack</h2><ul><li><strong>socks</strong></li><li>hat</li></ul>');
    expect(prepareContent('<p>kept <b>as is</b></p>').html, '<p>kept <b>as is</b></p>');
  });

  test('labels', () {
    expect([0, 10, 60, 90, 1440, 2880].map(minutesLabel), ['At the time', '10 min before', '1 h before', '1 h 30 min before', '1 day before', '2 days before']);
    expect(until(DateTime(2026, 1, 1, 10, 20), DateTime(2026, 1, 1, 7)), 'in 3 h 20 min');
    expect(dayName(DateTime(2026, 3, 30), DateTime(2026, 3, 29)), 'Tomorrow'); // clocks change that night
  });

  Future<(Store, FakeMuse)> open(WidgetTester t, {Size size = const Size(400, 860), double text = 1}) async {
    t.view..physicalSize = size..devicePixelRatio = 1;
    t.platformDispatcher.textScaleFactorTestValue = text;
    addTearDown(() { t.view.reset(); t.platformDispatcher.clearAllTestValues(); });
    final muse = FakeMuse();
    muse.data['calendar/events']!['e'] = {'id': 'e', 'title': 'Team meeting with quite a long name to wrap', 'start_time': isoUtc(DateTime(now.year, now.month, now.day, 23, 50)), 'location': 'Room 4', 'reminder_ring': true, 'reminder_minutes_before': 5, 'reminder_at': isoUtc(day(1))};
    muse.data['tasks']!['t'] = {'id': 't', 'text': 'Buy milk', 'completed': false, 'due_date': dateKey(today)};
    muse.data['notes']!['n'] = {'id': 'n', 'title': 'Ideas', 'content': 'hello', 'tags': ['home'], 'updated_at': isoUtc(now)};
    final (store, _) = (await t.runAsync(() => signedInStore(muse)))!;
    await t.pumpWidget(MuseApp(store: store));
    await t.pumpAndSettle();
    return (store, muse);
  }

  for (final (name, size, text) in [('a small phone with large text', const Size(320, 600), 1.6), ('a normal phone', const Size(400, 860), 1.0)]) {
    testWidgets('every screen fits on $name', (t) async {
      final (store, _) = await open(t, size: size, text: text);
      expect(find.text('Buy milk'), findsOneWidget);
      for (final tab in ['Calendar', 'Notes', 'Alarms']) {
        await t.tap(find.byKey(ValueKey('tab-$tab')));
        await t.pumpAndSettle();
        expect(t.takeException(), null, reason: tab);
      }
      for (final type in ['alarm', 'task', 'event']) {
        await t.tap(find.byKey(const ValueKey('add')));
        await t.pumpAndSettle();
        await t.ensureVisible(find.byKey(ValueKey('add-$type')));
        await t.tap(find.byKey(ValueKey('add-$type')));
        await t.pumpAndSettle();
        expect(t.takeException(), null, reason: type);
        await t.pageBack();
        await t.pumpAndSettle();
      }
      await t.runAsync(() async {
        await t.tap(find.byTooltip('Settings'));
        await Future<void>.delayed(const Duration(milliseconds: 100));
      });
      await t.pumpAndSettle();
      await t.scrollUntilVisible(find.text('Sign out'), 200, scrollable: find.byType(Scrollable).last);
      expect(t.takeException(), null, reason: 'settings');
      await t.pageBack();
      await t.pumpAndSettle();
      await t.runAsync(store.signOut);
      await t.pumpAndSettle();
      expect(find.text('Sign in'), findsOneWidget);
      expect(t.takeException(), null, reason: 'sign in');
      await t.pumpWidget(MaterialApp(home: RingScreen(store, (type: EntryType.task, kind: 'task', id: 't', title: 'Take the medicine with some food', line: 'Task · Wed, 23 Dec, 08:00', ring: true, key: 't', day: null))));
      await t.pump();
      expect((find.text('Done').evaluate().length, find.text('Stop').evaluate().length), (1, 1));
      expect(t.takeException(), null, reason: 'ringing');
    });
  }

  testWidgets('light and dark: chosen in Settings, faded, kept, and reset by signing out', (t) async {
    final (store, _) = await open(t);
    ThemeData now() => Theme.of(t.element(find.byType(Scaffold).last));
    await t.runAsync(() async {
      await t.tap(find.byTooltip('Settings'));
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await t.pumpAndSettle();
    await t.scrollUntilVisible(find.text('Dark'), 200, scrollable: find.byType(Scrollable).last);
    expect(now().brightness, Brightness.light);
    await t.runAsync(() async {
      await t.tap(find.text('Dark'));
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await t.pump();
    await t.pump(themeFade ~/ 2);
    final half = now();
    expect([museLight.colorScheme.surface, museDark.colorScheme.surface], isNot(contains(half.colorScheme.surface)));
    expect([Sky.light.color, Sky.dark.color], isNot(contains(half.extension<Sky>()!.color)));
    await t.pumpAndSettle();
    expect(now().colorScheme.surface, museDark.colorScheme.surface);
    expect(await t.runAsync(() => store.db.get('theme')), 'dark');
    t.platformDispatcher.platformBrightnessTestValue = Brightness.light;
    await t.pumpAndSettle();
    expect(now().brightness, Brightness.dark);
    await t.runAsync(store.signOut);
    await t.pumpAndSettle();
    expect((store.theme.value, now().brightness), (null, Brightness.light));
  });

  testWidgets('add an alarm for a calendar day', (t) async {
    final (store, _) = await open(t);
    await t.tap(find.byKey(const ValueKey('tab-Calendar')));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Next month'));
    await t.pumpAndSettle();
    final target = DateTime(now.year, now.month + 1, 15);
    await t.tap(find.byKey(ValueKey('day-${dateKey(target)}')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('add')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('add-alarm')));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), 'Flight');
    await t.runAsync(() async {
      await t.tap(find.text('Set alarm'));
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await t.pumpAndSettle();
    final e = store.entries.firstWhere((e) => e.title == 'Flight');
    expect((e.type, dayOf(e.reminderAt!)), (EntryType.alarm, target));
    expect(find.text('Flight'), findsWidgets);
  });

  testWidgets('a repeating alarm: make it, finish a day, change it, delete it', (t) async {
    final (store, muse) = await open(t);
    Future<void> tap(Finder f) async {
      await t.ensureVisible(f);
      await t.pumpAndSettle();
      await t.runAsync(() async {
        await t.tap(f);
        await Future<void>.delayed(const Duration(milliseconds: 300));
      });
      await t.pumpAndSettle();
    }

    await tap(find.byKey(const ValueKey('add')));
    await tap(find.byKey(const ValueKey('add-alarm')));
    await t.enterText(find.byType(TextField), 'Pills');
    await tap(find.text('Tomorrow'));
    await tap(find.text('Repeat'));
    await tap(find.text('Every week on…'));
    final first = day(1), other = day(3);
    await tap(find.widgetWithText(FilterChip, DateFormat.E().format(other)));
    await tap(find.text('Set alarm'));
    final made = store.entries.firstWhere((e) => e.title == 'Pills');
    expect(made.repeat!.days, [first.weekday, other.weekday]..sort());
    expect(dayOf(made.when!), first);
    await store.setDone(made.current(now)!, true);
    await t.pumpAndSettle();
    expect(dayOf(store.entries.firstWhere((e) => e.title == 'Pills').when!), other);

    await tap(find.byKey(const ValueKey('tab-Alarms')));
    expect(find.textContaining('Pills, every'), findsOneWidget); // not one row for each time
    await tap(find.textContaining('Pills, every'));
    await t.enterText(find.byType(TextField), 'Vitamins');
    await tap(find.text('Set alarm'));
    final renamed = store.entries.firstWhere((e) => e.title == 'Vitamins');
    expect((dayOf(renamed.when!), '${renamed.repeat}'), (other, '${made.repeat}'));

    await tap(find.textContaining('Vitamins, every'));
    await tap(find.byTooltip('Delete'));
    expect(find.textContaining('every time it repeats'), findsOneWidget);
    await tap(find.widgetWithText(FilledButton, 'Delete'));
    expect(store.entries.any((e) => e.title == 'Vitamins'), false);
    expect(t.takeException(), null);
    expect(muse.data['tasks']!.length, 1);
  });
}
