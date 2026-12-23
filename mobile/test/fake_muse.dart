import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:muse_mobile/data/alarms.dart';
import 'package:muse_mobile/data/api.dart';
import 'package:muse_mobile/data/db.dart';
import 'package:muse_mobile/data/models.dart';
import 'package:muse_mobile/data/store.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Answers like Muse: the same paths, codes and clash rule.
class FakeMuse {
  final data = {'tasks': <String, Map<String, dynamic>>{}, 'calendar/events': <String, Map<String, dynamic>>{}, 'notes': <String, Map<String, dynamic>>{}};
  final log = <String>[];
  Map<String, dynamic>? phone;
  bool online = true, signedIn = true;
  int? failWith;

  /// Runs before a request is answered, to change things mid-flight.
  Future<void> Function(http.Request)? before;

  Map<String, dynamic> remind(String kind, Map<String, dynamic> row) {
    final e = Entry(kind == 'tasks' ? 'task' : 'event', {...row}..remove('reminder_at')), at = Entry.reminderFor(e.when, untimedTask: e.isTask && e.allDay, minutes: e.minutesBefore);
    return at == null ? row : (row..['reminder_at'] = isoUtc(at));
  }

  http.Client get client => MockClient((r) async {
        if (!online) throw http.ClientException('offline');
        await before?.call(r);
        final path = r.url.path.replaceFirst('/api/', ''), body = r.body.isEmpty ? null : jsonDecode(r.body) as Map<String, dynamic>;
        log.add('${r.method} $path');
        http.Response json(Object? o, [int code = 200, Map<String, String>? headers]) => http.Response.bytes(utf8.encode(jsonEncode(o)), code, headers: {'content-type': 'application/json', ...?headers});
        if (path == 'auth/owner/login') return body!['passphrase'] == 'right' ? json({'ok': true}, 200, {'set-cookie': 'muse_session=s1; Path=/; HttpOnly'}) : json({'error': 'Wrong passphrase'}, 401);
        if (!signedIn || r.headers['Cookie'] != 'muse_session=s1') return json({'error': 'Sign in'}, 401);
        if (path == 'auth/session') return json({'ok': true});
        if (path == 'phone/sync') { phone = body; return json({'ok': true}); }
        if (path == 'phone') { phone = null; return http.Response('', 204); }
        if (failWith != null && r.method != 'GET') return json({'error': 'no'}, failWith!);
        final kind = data.keys.firstWhere(path.startsWith), rows = data[kind]!, id = path.length > kind.length ? path.substring(kind.length + 1) : null;
        switch (r.method) {
          case 'GET': return json(rows.values.toList());
          case 'POST': return json(rows.putIfAbsent(body!['id'] as String, () => remind(kind, {...body})), 201);
          case 'DELETE': rows.remove(id); return http.Response('', 204);
          default:
            final row = rows[id];
            if (row == null) return json({'error': 'not found'}, 404);
            if (body!.containsKey('base_content') && body['base_content'] != row['content'] && body['content'] != row['content']) return json({'error': 'changed', 'code': 'edit_conflict', 'note': row}, 409);
            if (row['repeat'] != null && body['done_for'] != null) {
              final day = body['done_for'] as String;
              row.addAll(body['completed'] == true ? Entry('task', row).finish(DateTime.parse(day)) : {'completed': false, 'due_date': day, 'last_done': null});
              return json(remind(kind, row));
            }
            row.addAll({...body}..remove('base_content'));
            if (!body.containsKey('reminder_at')) remind(kind, row);
            return json(row);
        }
      });
}

Future<(Store, Db)> signedInStore(FakeMuse muse, {Scheduler? schedule, String path = inMemoryDatabasePath}) async {
  sqfliteFfiInit();
  final db = await Db.open(databaseFactoryFfiNoIsolate, path);
  final store = Store(db, schedule: schedule ?? (e, _) async => planAlarms(e, DateTime.now()), connect: (server, session) => Api(server, session: session, client: muse.client));
  await store.load();
  await store.signIn('https://muse.test', 'right');
  return (store, db);
}
