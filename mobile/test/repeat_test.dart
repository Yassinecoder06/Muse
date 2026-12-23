import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:muse_mobile/data/alarms.dart';
import 'package:muse_mobile/data/models.dart';
import 'package:muse_mobile/data/repeat.dart';
import 'package:muse_mobile/data/store.dart';
import 'package:muse_mobile/data/summary.dart';
import 'fake_muse.dart';

void main() {
  final now = DateTime(2026, 12, 24, 12); // Thursday
  Entry task(Map<String, dynamic> j) => Entry('task', {'id': 'i', 'text': 'Pills', 'due_date': '2026-12-20', 'due_time': '07:00', 'reminder_minutes_before': 0, 'reminder_ring': true, 'repeat': 'FREQ=DAILY', ...j});
  Entry event(Map<String, dynamic> j) => Entry('event', {'id': 'e', 'title': 'Team', 'start_time': isoUtc(DateTime(2026, 12, 21, 10)), 'end_time': isoUtc(DateTime(2026, 12, 21, 11)), 'reminder_minutes_before': 30, 'repeat': 'FREQ=WEEKLY;BYDAY=MO', ...j});

  test('the examples shared with the server', () {
    final cases = jsonDecode(File('../server/src/utils/repeat.cases.json').readAsStringSync()) as Map<String, dynamic>;
    String? key(DateTime? d) => d == null ? null : dateKey(d);
    for (final c in cases['next'] as List) {
      expect(key(Repeat.parse(c[0] as String)!.next(DateTime.parse(c[1] as String))), c[2], reason: '$c');
    }
    for (final c in cases['current'] as List) {
      expect(key(Repeat.parse(c[0] as String)!.current(DateTime.parse(c[1] as String), DateTime.parse(c[2] as String))), c[3], reason: '$c');
    }
    for (final c in cases['anchor'] as List) {
      expect('${Repeat.parse(c[0] as String)!.anchor(DateTime.parse(c[1] as String), moved: c[2] as bool)}', c[3], reason: '$c');
    }
    for (final rule in cases['refused'] as List) {
      expect(Repeat.parse(rule as String), null, reason: rule);
    }
  });

  test('labels', () {
    expect(['FREQ=DAILY', 'FREQ=WEEKLY;BYDAY=MO,TU,WE,TH,FR', 'FREQ=WEEKLY;BYDAY=MO,WE;UNTIL=20270301', 'FREQ=MONTHLY;BYMONTHDAY=31', 'FREQ=YEARLY;BYMONTH=12;BYMONTHDAY=24'].map((r) => Repeat.parse(r)!.label),
        ['Every day', 'Weekdays', 'Every Mon, Wed until 1 Mar 2027', 'Monthly on day 31', 'Every year on 24 Dec']);
  });

  test('a missed one shows once, and two weeks of alarms are set', () {
    final e = task({}), l = todayLists([e], now);
    expect((l.today.length, l.late.length, l.next.length), (1, 0, 0));
    expect(l.today.single.type, EntryType.alarm);
    final plan = planAlarms([e], now);
    expect((plan.length, plan.first.reminderAt, plan.last.reminderAt), (14, DateTime(2026, 12, 25, 7), DateTime(2027, 1, 7, 7)));
    expect({for (final x in plan) alarmId(x.key)}.length, 14);
    // Due 40 seconds ago, unknown to this phone: rings now.
    expect(lateAlarms([e], {}, DateTime(2026, 12, 24, 7, 0, 40)).single.key, 'i@2026-12-24');
    expect(lateAlarms([e], {'i@2026-12-24': isoUtc(DateTime(2026, 12, 24, 7))}, DateTime(2026, 12, 24, 7, 0, 40)), isEmpty);
    expect(planAlarms([task({'repeat': 'FREQ=DAILY;UNTIL=20261225'})], now).length, 1);
  });

  test('a snooze rings once more, for the time it came from', () {
    final plan = planAlarms([task({'snoozed_until': isoUtc(DateTime(2026, 12, 24, 12, 10))})], now);
    expect((plan.first.reminderAt, plan.first.day, plan.first.key, plan.length), (DateTime(2026, 12, 24, 12, 10), DateTime(2026, 12, 24), 'i@snooze', 15));
    final meeting = planAlarms([event({'snoozed_until': isoUtc(DateTime(2026, 12, 21, 9, 40))})], DateTime(2026, 12, 21, 9, 31));
    expect((meeting.first.key, meeting.first.day, meeting[1].reminderAt), ('e@snooze', DateTime(2026, 12, 21), DateTime(2026, 12, 28, 9, 30)));
  });

  test('the list shows the snoozed time, for that day only', () {
    final pills = task({'snoozed_until': isoUtc(DateTime(2026, 12, 24, 12, 10))});
    expect(pills.current(now)!.ringsAt(now), DateTime(2026, 12, 24, 12, 10));
    expect(pills.onDay(DateTime(2026, 12, 25), now).single.ringsAt(now), DateTime(2026, 12, 25, 7));
  });

  test('a sync in the background ends "can’t be reached"', () async {
    final muse = FakeMuse();
    final (store, _) = await signedInStore(muse);
    muse.online = false;
    await store.sync();
    expect(store.state, SyncState.offline);
    await store.refresh();
    expect(store.state, SyncState.offline);
    await store.db.set('last_sync', DateTime.now().toIso8601String());
    await store.refresh();
    expect(store.state, SyncState.idle);
  });

  test('the calendar shows what is to come, and events of the past', () {
    expect([for (var d = 19; d < 27; d++) task({}).onDay(DateTime(2026, 12, d), now).length], [0, 0, 0, 0, 0, 1, 1, 1]);
    expect([for (var d = 14; d < 36; d += 7) event({}).onDay(DateTime(2026, 12, d), now).length], [0, 1, 1, 1]);
    expect(event({}).current(now)!.when, DateTime(2026, 12, 28, 10));
    final night = event({'start_time': isoUtc(DateTime(2026, 12, 21, 23)), 'end_time': isoUtc(DateTime(2026, 12, 22, 1)), 'repeat': 'FREQ=DAILY'});
    expect(night.onDay(DateTime(2026, 12, 24), now).map((e) => e.when!.day), [23, 24]);
    expect(night.current(now)!.when!.day, 23);
    expect(event({'repeat': 'FREQ=WEEKLY;BYDAY=MO;UNTIL=20261222'}).current(now), null);
  });

  test('done, offline, moves on once; undo brings it back', () async {
    final muse = FakeMuse(), today = dayOf(DateTime.now());
    final (store, _) = await signedInStore(muse);
    final tomorrow = DateTime(today.year, today.month, today.day + 1);
    muse.online = false;
    final id = await store.saveEntry('task', {'text': 'Pills', 'due_date': dateKey(today), 'due_time': '07:00', 'reminder_minutes_before': 0, 'reminder_ring': true, 'repeat': 'FREQ=DAILY'});
    final one = store.entries.single.current(DateTime.now())!;
    await store.setDone(one, true);
    await store.setDone(one, true); // the notification and the app, both pressed
    expect(store.waiting, 2);
    final after = todayLists(store.entries, DateTime.now());
    expect((after.today.length, after.done.single.day, after.next.single.day), (0, today, tomorrow));
    expect(planAlarms(store.entries, DateTime.now()).any((e) => e.day == today), false);
    await store.setDone(after.done.single, false);
    expect(todayLists(store.entries, DateTime.now()).today.single.day, today);
    await store.snooze('task', id, DateTime.now().add(const Duration(minutes: 10)));
    expect(planAlarms(store.entries, DateTime.now()).first.key, '$id@snooze');
    muse.online = true;
    await store.sync();
    expect(muse.log.where((l) => l == 'PATCH tasks/$id').length, 3);
  });

  test('the morning summary', () {
    final list = [
      Entry('task', {'id': 'a', 'text': 'Gym', 'due_date': '2026-12-25', 'due_time': '07:30'}),
      Entry('event', {'id': 'b', 'title': 'Team meeting', 'location': 'Room 4', 'start_time': isoUtc(DateTime(2026, 12, 25, 10))}),
      Entry('task', {'id': 'c', 'text': 'Buy milk', 'due_date': '2026-12-25'}),
      Entry('task', {'id': 'd', 'text': 'Send the report', 'due_date': '2026-12-23'}),
      Entry('task', {'id': 'x', 'text': 'Finished', 'due_date': '2026-12-25', 'completed': true}),
    ];
    final plan = planSummaries(list, now, null, now);
    expect((plan.first.at, plan.first.title, plan.length), (DateTime(2026, 12, 25, 8), 'Friday: 3 things today, 1 late', 7));
    expect(plan.first.lines, ['07:30  Gym', '10:00  Team meeting · Room 4', 'Today  Buy milk', 'Late  Send the report']);
    // A day later no sync has rewritten it, so Muse was out of reach.
    expect(plan[1].lines.last, 'Muse has not been reached since Thu 24 Dec');
    final quiet = planSummaries([], now, '09:15', now);
    expect((quiet.length, quiet.first.at, quiet.first.lines.length), (6, DateTime(2026, 12, 26, 9, 15), 1));
    expect(planSummaries(list, now, 'off', now), isEmpty);
    expect(planSummaries([], now, null, null), isEmpty);
    expect(summaryFor([for (var i = 0; i < 9; i++) Entry('task', {'id': '$i', 'text': 'T$i', 'due_date': '2026-12-24'})], now, now)!.lines.last, '+3 more');
    expect(summaryFor([task({})], DateTime(2026, 12, 30, 8), null)!.title, 'Wednesday: 1 thing today');
  });
}
