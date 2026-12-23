import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:muse_mobile/data/alarms.dart';
import 'package:muse_mobile/data/api.dart';
import 'package:muse_mobile/data/db.dart';
import 'package:muse_mobile/data/models.dart';
import 'package:muse_mobile/data/store.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'fake_muse.dart';

void main() {
  late FakeMuse muse;
  setUp(() => muse = FakeMuse());
  final soon = DateTime.now().add(const Duration(days: 1));
  Map<String, dynamic> alarm(String text) => {'text': text, 'due_date': dateKey(soon), 'due_time': '07:30', 'reminder_minutes_before': 0, 'reminder_ring': true};

  test('an alarm is set at once, reaches Muse, and is confirmed to it', () async {
    final (store, _) = await signedInStore(muse);
    final id = await store.saveEntry('task', alarm('Wake up'));
    final e = store.entries.single;
    expect(e.type, EntryType.alarm);
    expect(e.reminderAt, DateTime(soon.year, soon.month, soon.day, 7, 30));
    await store.sync();
    expect(muse.data['tasks']![id]!['text'], 'Wake up');
    expect((muse.phone!['alarms'] as List).single, {'id': id, 'at': isoUtc(e.reminderAt!)});
  });

  test('changes made offline are kept in order and sent later', () async {
    final (store, _) = await signedInStore(muse);
    muse.online = false;
    final id = await store.saveEntry('task', {'text': 'A'});
    await store.saveEntry('task', {'completed': true}, id: id);
    final gone = await store.saveEntry('event', {'title': 'B', 'start_time': isoUtc(soon)});
    await store.delete(store.entries.firstWhere((e) => e.id == gone));
    await store.sync();
    expect(store.state, SyncState.offline);
    expect(store.waiting, 4);
    expect(store.entries.single.done, true);
    muse.online = true;
    await store.sync();
    expect(store.waiting, 0);
    expect(muse.data['tasks']![id]!['completed'], true);
    expect(muse.data['calendar/events'], isEmpty);
  });

  test('a server error or lost session keeps the change; a refusal drops only it', () async {
    final (store, _) = await signedInStore(muse);
    muse.failWith = 503;
    await store.saveEntry('task', {'text': 'keep'});
    await store.sync();
    expect((store.state, store.waiting), (SyncState.offline, 1));
    muse
      ..failWith = null
      ..signedIn = false;
    await store.sync();
    expect((store.state, store.waiting), (SyncState.signedOut, 1));
    muse
      ..signedIn = true
      ..failWith = 400;
    await store.sync();
    expect(store.waiting, 0);
    expect(store.messages.value, contains('refused'));
  });

  test('typing sends one change; a clash keeps both versions', () async {
    final (store, _) = await signedInStore(muse);
    final id = await store.createNote(title: 'Plan', content: 'one');
    await store.sync();
    muse.online = false;
    await store.saveNote(id, {'content': 'one two'}, base: 'one');
    await store.sync(); // the attempt fails; later typing joins the waiting change
    await store.saveNote(id, {'content': 'one two three'}, base: 'one two');
    await store.sync();
    await store.saveNote(id, {'title': 'Plan B'});
    await store.sync();
    expect(store.waiting, 1);
    muse.online = true;
    await store.sync();
    expect(muse.data['notes']![id], containsPair('content', 'one two three'));
    expect(muse.data['notes']![id], containsPair('title', 'Plan B'));

    muse.data['notes']![id]!['content'] = 'from the web';
    await store.saveNote(id, {'content': 'from the phone'}, base: 'one two three');
    await store.sync();
    expect({for (final n in muse.data['notes']!.values) n['content']}, {'from the web', 'from the phone'});
    expect(store.notes.length, 2);
    expect(store.messages.value, contains('Both versions'));
  });

  test('a web change synced while the note was open is still a clash', () async {
    final (store, _) = await signedInStore(muse);
    final id = await store.createNote(content: 'a');
    await store.sync();
    muse.data['notes']![id]!['content'] = 'web';
    await store.sync(); // the phone now has "web", the open editor still shows "a"
    await store.saveNote(id, {'content': 'a+'}, base: 'a');
    await store.sync();
    expect({for (final n in muse.data['notes']!.values) n['content']}, {'web', 'a+'});
  });

  test('an edit made while an older one is being sent is not lost', () async {
    final (store, _) = await signedInStore(muse);
    final id = await store.createNote(content: 'a');
    await store.sync();
    var once = true;
    muse.before = (r) async {
      if (r.method == 'PUT' && once) {
        once = false;
        await store.saveNote(id, {'content': 'abc'}, base: 'ab');
      }
    };
    await store.saveNote(id, {'content': 'ab'}, base: 'a');
    await store.sync();
    await store.sync();
    expect(muse.data['notes']![id]!['content'], 'abc');
    expect(store.notes.single.content, 'abc');
  });

  test('the app and the background share the phone without losing or doubling anything', () async {
    final path = '${Directory.systemTemp.createTempSync('muse').path}/t.db';
    final (app, _) = await signedInStore(muse, path: path);
    final background = Store(await Db.open(databaseFactoryFfiNoIsolate, path), connect: (server, session) => Api(server, session: session, client: muse.client));
    await background.load();
    final id = await app.createNote(content: 'a');
    await app.sync();
    muse.online = false;
    await app.saveNote(id, {'content': 'ab'}, base: 'a');
    await app.sync();
    muse
      ..online = true
      ..log.clear();
    var once = true;
    muse.before = (r) async {
      if (r.method == 'PUT' && once) {
        once = false; // typing in the app while the background is sending
        await app.saveNote(id, {'content': 'abc'}, base: 'ab');
      }
    };
    await Future.wait([background.sync(), app.sync(), background.sync()]);
    await app.sync();
    expect(muse.data['notes']!.values.single['content'], 'abc');
    expect(muse.log.where((l) => l.startsWith('PUT')).length, 2);
    expect(app.notes.single.content, 'abc');

    final syncing = background.sync();
    await app.signOut();
    await syncing;
    await background.load();
    expect((background.signedIn, background.notes.length), (false, 0));
  });

  test('a task made while the lists are loading stays', () async {
    final (store, _) = await signedInStore(muse);
    var once = true;
    muse.before = (r) async {
      if (r.method == 'GET' && once) {
        once = false;
        await store.saveEntry('task', {'text': 'late'});
      }
    };
    await store.sync();
    expect(store.entries.single.title, 'late');
    await store.sync();
    expect(muse.data['tasks']!.values.single['text'], 'late');
  });

  test('wrong passphrase, and signing out leaves nothing behind', () async {
    final (store, db) = await signedInStore(muse);
    await expectLater(store.signIn('https://muse.test', 'wrong'), throwsA(isA<ApiError>()));
    expect(store.signedIn, true);
    await store.saveEntry('task', alarm('x'));
    await store.sync();
    await store.signOut();
    expect((store.signedIn, store.entries.length, muse.phone, await db.get('session')), (false, 0, null, null));
  });

  test('snooze rings later and still counts as an alarm', () async {
    final (store, _) = await signedInStore(muse);
    final id = await store.saveEntry('task', alarm('x'));
    final at = DateTime(soon.year, soon.month, soon.day, 7, 41);
    await store.snooze('task', id, at);
    final e = store.entries.single;
    expect((e.reminderAt, e.type, e.when!.minute), (at, EntryType.alarm, 30));
  });

  test('types, reminder times and the plan', () {
    Entry task(Map<String, dynamic> j) => Entry('task', {'id': 'i', 'text': 't', ...j});
    final now = DateTime(2026, 12, 23, 12);
    expect(task({'due_date': '2026-12-24', 'due_time': '3:00 PM'}).when, DateTime(2026, 12, 24, 15));
    expect(task({'due_date': '2026-12-24'}).allDay, true);
    // Early and ringing: still a task, so stopping it must not finish it.
    final early = task({'due_date': '2026-12-24', 'due_time': '08:00', 'reminder_at': isoUtc(DateTime(2026, 12, 24, 7)), 'reminder_minutes_before': 60, 'reminder_ring': true});
    expect(early.type, EntryType.task);
    expect(alarmButtons(early.type, ring: true).map((b) => b.$1), ['done', 'snooze', 'stop']);
    expect(task({'reminder_at': isoUtc(DateTime(2026, 12, 24, 7)), 'reminder_ring': true}).type, EntryType.alarm);
    expect(Entry.reminderFor(DateTime(2026, 12, 24), untimedTask: true, minutes: 60), DateTime(2026, 12, 24, 8));
    final past = task({'reminder_at': isoUtc(DateTime(2026, 12, 23, 11))}), done = task({'completed': true, 'reminder_at': isoUtc(DateTime(2026, 12, 25))});
    expect(planAlarms([past, done, early], now), [early]);
    // Due 40 seconds ago and never set here: ring now. Once set, or on the first sync, or if quiet or old: no.
    Entry due(DateTime at, {bool ring = true}) => task({'reminder_at': isoUtc(at), 'reminder_ring': ring});
    final justDue = due(DateTime(2026, 12, 23, 11, 59, 20));
    expect(lateAlarms([justDue], {}, now), [justDue]);
    expect(lateAlarms([justDue], {'i': isoUtc(justDue.reminderAt!)}, now), isEmpty);
    expect(lateAlarms([justDue], null, now), isEmpty);
    expect(lateAlarms([due(DateTime(2026, 12, 23, 11, 59, 20), ring: false), due(DateTime(2026, 12, 23, 11, 50)), early], {}, now), isEmpty);
    expect(alarmId('00000000-0000-0000-0000-000000000001'), alarmId('00000000-0000-0000-0000-000000000001'));
    expect(alarmId('a'), isNot(alarmId('b')));
    expect(newId(), matches(RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$')));
    expect(Api.cleanServer('muse.example.com/'), 'https://muse.example.com');
    expect(Api.cleanServer('http://10.0.2.2:4000/notes'), 'http://10.0.2.2:4000');
    expect(Api.cleanServer('javascript://x'), null);
  });
}
