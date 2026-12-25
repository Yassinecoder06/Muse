import 'dart:convert';
import 'dart:io' show pid;
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

/// A change waiting to reach Muse.
class Op {
  Op(this.seq, this.method, this.path, this.body, this.kind, this.id);
  final int seq;
  final String method, path, kind, id;
  final Map<String, dynamic>? body;
}

/// Everything on the phone. SQLite, because an alarm button or the periodic
/// sync can write from the background while the app is open.
class Db {
  Db(this._db);
  final Database _db;

  /// Android runs every connection on one thread, so waiting inside SQLite for
  /// another isolate would keep that isolate from ever finishing. Wait here.
  static Future<T> _write<T>(Future<T> Function() action) async {
    for (var tries = 0;; tries++) {
      try {
        return await action();
      } on DatabaseException catch (e) {
        if (tries == 500 || !e.toString().contains('database is locked')) rethrow;
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
    }
  }

  Future<void> close() => _db.close();

  Future<T> _tx<T>(Future<T> Function(Transaction tx) action) => _write(() => _db.transaction(action));

  static Future<Db> open([DatabaseFactory? factory, String? path]) async {
    final f = factory ?? databaseFactory;
    final file = path ?? p.join(await f.getDatabasesPath(), 'muse.db');
    // On the first start the background may be creating the same file.
    return Db(await _write(() => f.openDatabase(file,
        options: OpenDatabaseOptions(
            version: 1,
            // The background runs in its own isolate. Sharing one connection
            // with it would let one side's transaction block the other forever.
            singleInstance: false,
            onConfigure: (db) async {
              await db.rawQuery('PRAGMA busy_timeout = 0'); // see _write
              await db.rawQuery('PRAGMA journal_mode = WAL');
            },
            onCreate: (db, _) async {
              await db.execute('CREATE TABLE items (kind TEXT, id TEXT, json TEXT NOT NULL, PRIMARY KEY (kind, id))');
              await db.execute('CREATE TABLE outbox (seq INTEGER PRIMARY KEY AUTOINCREMENT, method TEXT, path TEXT, body TEXT, kind TEXT, id TEXT)');
              await db.execute('CREATE TABLE settings (key TEXT PRIMARY KEY, value TEXT)');
            }))));
  }

  Future<List<Map<String, dynamic>>> items(String kind) async =>
      [for (final row in await _db.query('items', where: 'kind = ?', whereArgs: [kind])) jsonDecode(row['json'] as String) as Map<String, dynamic>];

  Future<Map<String, dynamic>?> item(String kind, String id) async {
    final rows = await _db.query('items', where: 'kind = ? AND id = ?', whereArgs: [kind, id]);
    return rows.isEmpty ? null : jsonDecode(rows.first['json'] as String) as Map<String, dynamic>;
  }

  Future<String?> get(String key) async {
    final rows = await _db.query('settings', where: 'key = ?', whereArgs: [key]);
    return rows.isEmpty ? null : rows.first['value'] as String?;
  }

  Future<void> set(String key, String? value) => _write(() => value == null ? _db.delete('settings', where: 'key = ?', whereArgs: [key]) : _put(_db, key, value));

  /// Saves an item ([json] null removes it) and what to tell Muse, together.
  Future<void> change(String kind, String id, Map<String, dynamic>? json, {required String method, required String path, Map<String, dynamic>? body}) =>
      _tx((tx) async {
        if (json == null) {
          await tx.delete('items', where: 'kind = ? AND id = ?', whereArgs: [kind, id]);
        } else {
          await tx.insert('items', {'kind': kind, 'id': id, 'json': jsonEncode(json)}, conflictAlgorithm: ConflictAlgorithm.replace);
        }
        await tx.insert('outbox', {'method': method, 'path': path, 'body': body == null ? null : jsonEncode(body), 'kind': kind, 'id': id});
      });

  /// Adds to an edit that has not left the phone, so typing makes one change.
  /// False when it is being sent right now: then it needs a change of its own.
  Future<bool> amend(Op op, Map<String, dynamic> body, Map<String, dynamic> json) => _tx((tx) async {
        final waiting = await tx.query('outbox', where: 'seq = ?', whereArgs: [op.seq]), sending = await tx.query('settings', where: "key = 'sending'");
        if (waiting.isEmpty || sending.firstOrNull?['value'] == '${op.seq}') return false;
        await tx.update('outbox', {'body': jsonEncode(body)}, where: 'seq = ?', whereArgs: [op.seq]);
        await tx.insert('items', {'kind': op.kind, 'id': op.id, 'json': jsonEncode(json)}, conflictAlgorithm: ConflictAlgorithm.replace);
        return true;
      });

  Future<List<Op>> outbox() async => [
        for (final r in await _db.query('outbox', orderBy: 'seq')) _op(r)
      ];

  static Op _op(Map<String, Object?> r) => Op(r['seq'] as int, r['method'] as String, r['path'] as String, r['body'] == null ? null : jsonDecode(r['body'] as String) as Map<String, dynamic>, r['kind'] as String, r['id'] as String);

  /// The oldest change, marked as being sent so nobody adds to it.
  Future<Op?> next() => _tx((tx) async {
        final rows = await tx.query('outbox', orderBy: 'seq', limit: 1);
        if (rows.isEmpty) return null;
        await _put(tx, 'sending', '${rows.first['seq']}');
        await _put(tx, 'lock', _lease());
        return _op(rows.first);
      });

  static Future<int> _put(DatabaseExecutor tx, String key, String value) => tx.insert('settings', {'key': key, 'value': value}, conflictAlgorithm: ConflictAlgorithm.replace);

  static const _leaseTime = Duration(seconds: 90); // longer than one request can take
  static String _lease() => '$pid ${DateTime.now().add(_leaseTime).millisecondsSinceEpoch}';

  /// One sync at a time, also across isolates. A lock left by a killed process,
  /// or older than its lease, does not count.
  Future<bool> tryLock() => _tx((tx) async {
        final held = ((await tx.query('settings', where: "key = 'lock'")).firstOrNull?['value'] as String?)?.split(' ');
        final left = held == null || held[0] != '$pid' ? 0 : int.parse(held[1]) - DateTime.now().millisecondsSinceEpoch;
        if (left > 0 && left <= _leaseTime.inMilliseconds) return false;
        await _put(tx, 'lock', _lease());
        return true;
      });

  Future<void> lock() async {
    while (!await tryLock()) {
      await Future<void>.delayed(const Duration(milliseconds: 200));
    }
  }

  Future<void> unlock() => _write(() => _db.delete('settings', where: "key IN ('lock', 'sending')"));

  Future<void> sent(Op op) => _write(() => _db.delete('outbox', where: 'seq = ?', whereArgs: [op.seq]));

  /// Replaces what Muse sent, except items with changes still waiting here.
  Future<void> replaceAll(Map<String, List<Map<String, dynamic>>> lists) => _tx((tx) async {
        for (final MapEntry(key: kind, value: rows) in lists.entries) {
          final waiting = {for (final r in await tx.query('outbox', columns: ['id'], where: 'kind = ?', whereArgs: [kind])) r['id'] as String};
          final batch = tx.batch();
          if (waiting.isEmpty) {
            batch.delete('items', where: 'kind = ?', whereArgs: [kind]);
          } else {
            batch.delete('items', where: 'kind = ? AND id NOT IN (${List.filled(waiting.length, '?').join(',')})', whereArgs: [kind, ...waiting]);
          }
          for (final row in rows) {
            if (!waiting.contains(row['id'])) batch.insert('items', {'kind': kind, 'id': row['id'], 'json': jsonEncode(row)});
          }
          await batch.commit(noResult: true);
        }
      });

  /// Signing out leaves nothing of the owner on the phone.
  Future<void> clear() => _tx((tx) async {
        await tx.delete('items');
        await tx.delete('outbox');
        await tx.delete('settings');
      });
}
