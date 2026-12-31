import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'api.dart';
import 'board/element.dart';
import 'board/session.dart';
import 'db.dart';
import 'models.dart';

/// Sets the phone's alarms for these entries; returns the ones that will ring.
typedef Scheduler = Future<List<Entry>> Function(List<Entry> entries, DateTime? lastSync);

enum SyncState { idle, syncing, offline, signedOut }

/// What the screens show. Every change is saved on the phone first and sent to
/// Muse afterwards, so the app works the same with no connection.
class Store extends ChangeNotifier {
  Store(this.db, {this.schedule, this.timezone, Api Function(String server, String? session)? connect})
      : _connect = connect ?? ((server, session) => Api(server, session: session, timezone: timezone));

  final Db db;
  final Scheduler? schedule;
  final String? timezone;
  final Api Function(String server, String? session) _connect;

  Api? api;
  List<Entry> entries = [];
  List<Note> notes = [];
  Set<String> onPhone = {}; // reminders with an alarm set on this phone
  SyncState state = SyncState.idle;
  int waiting = 0;
  DateTime? lastSync;
  /// Apart from the rest, so that drawing does not rebuild every screen.
  final boards = ValueNotifier<List<Board>>(const []);
  final messages = ValueNotifier<String?>(null);
  final theme = ValueNotifier<String?>(null); // 'light', 'dark', or null: like the phone

  bool get signedIn => api?.session != null;

  Future<void> load() async {
    final server = await db.get('server'), session = await db.get('session');
    api = server == null || session == null ? null : _connect(server, session);
    lastSync = DateTime.tryParse(await db.get('last_sync') ?? '');
    await refresh();
  }

  /// Re-reads the phone's data and sets its alarms to match.
  Future<void> refresh() async {
    entries = [
      for (final kind in const ['task', 'event'])
        for (final json in await db.items(kind)) Entry(kind, json)
    ];
    notes = [for (final json in await db.items('note')) Note(json)]..sort((a, b) => b.updated.compareTo(a.updated));
    await _readBoards();
    theme.value = await db.get('theme');
    waiting = (await db.outbox()).length;
    // The background may have reached Muse since this screen could not.
    final synced = DateTime.tryParse(await db.get('last_sync') ?? '');
    if (synced != null && (lastSync == null || synced.isAfter(lastSync!))) {
      lastSync = synced;
      if (state == SyncState.offline) state = SyncState.idle;
    }
    if (schedule != null) onPhone = {for (final e in await schedule!(entries, lastSync)) e.key};
    notifyListeners();
  }

  Future<void> setTheme(String? value) async {
    theme.value = value;
    await db.set('theme', value);
  }

  // ---- signing in -------------------------------------------------------

  Future<void> signIn(String server, String passphrase) async {
    final next = _connect(server, null);
    await next.send('POST', '/auth/owner/login', {'passphrase': passphrase});
    if (next.session == null) throw ApiError(502, 'That address did not answer like Muse.');
    api = next;
    await db.set('server', server);
    await db.set('session', next.session);
    await db.set('renewed', DateTime.now().toIso8601String());
    state = SyncState.idle;
    await sync();
  }

  Future<void> signOut() async {
    await db.lock(); // a background sync must not put anything back
    try {
      await api?.send('DELETE', '/phone'); // Muse stops counting on this phone at once
    } catch (_) {/* offline: Muse stops counting on this phone after a day */}
    api = null;
    await db.clear();
    await _forgetPictures();
    lastSync = null;
    state = SyncState.idle;
    await refresh();
  }

  // ---- changes ----------------------------------------------------------

  static String _path(String kind) => switch (kind) { 'task' => '/tasks', 'event' => '/calendar/events', 'board' => '/boards', _ => '/notes' };

  Future<void> _change(String kind, String id, Map<String, dynamic>? json, String method, String path, [Map<String, dynamic>? body]) async {
    await db.change(kind, id, json, method: method, path: path, body: body);
    await refresh();
    unawaited(sync());
  }

  /// Creates (no [id]) or changes a task or event. [fields] are Muse's own
  /// column names; the reminder is worked out here so it rings offline too.
  Future<String> saveEntry(String kind, Map<String, dynamic> fields, {String? id}) async {
    final before = id == null ? null : await db.item(kind, id);
    final json = {...?before, ...fields, 'id': id ?? newId()};
    if (fields.containsKey('reminder_minutes_before') || (json['repeat'] != null && json['reminder_minutes_before'] != null)) {
      final entry = Entry(kind, json..remove('reminder_at'));
      final at = Entry.reminderFor(entry.when, untimedTask: entry.isTask && entry.allDay, minutes: entry.minutesBefore);
      json['reminder_at'] = at == null ? null : isoUtc(at);
    }
    if (fields.containsKey('reminder_at')) json['reminder_minutes_before'] = null; // an exact time follows nothing, as on the server
    final key = json['id'] as String;
    if (before == null) {
      await _change(kind, key, json, 'POST', _path(kind), {...fields, 'id': key});
    } else {
      await _change(kind, key, json, kind == 'task' ? 'PATCH' : 'PUT', '${_path(kind)}/$key', fields);
    }
    return key;
  }

  /// For something that repeats this is about one day: finishing it moves to the next.
  Future<void> setDone(Entry entry, bool done) async {
    final json = await db.item('task', entry.id);
    if (json == null) return; // deleted elsewhere
    final all = Entry('task', json), day = entry.day;
    if (day == null || all.repeat == null) return saveEntry('task', {'completed': done}, id: entry.id).then((_) {});
    final change = done ? all.finish(day) : json['last_done'] == dateKey(day) ? {'completed': false, 'due_date': dateKey(day), 'last_done': null} : const <String, dynamic>{};
    if (change.isEmpty) return; // already behind
    await _change('task', entry.id, {...json, ...change}, 'PATCH', '/tasks/${entry.id}', {'completed': done, 'done_for': dateKey(day)});
  }

  /// Rings again at [at], from the alarm's Snooze button.
  Future<void> snooze(String kind, String id, DateTime at) async {
    final json = await db.item(kind, id);
    if (json != null) await saveEntry(kind, {json['repeat'] == null ? 'reminder_at' : 'snoozed_until': isoUtc(at)}, id: id);
  }

  Future<void> delete(Entry entry) => _change(entry.kind, entry.id, null, 'DELETE', '${_path(entry.kind)}/${entry.id}');

  Future<String> createNote({String title = '', String content = ''}) async {
    final id = newId(), now = isoUtc(DateTime.now());
    final body = {'id': id, 'title': title, 'content': content};
    await _change('note', id, {...body, 'kind': 'note', 'tags': <String>[], 'favorite': false, 'created_at': now, 'updated_at': now}, 'POST', '/notes', body);
    return id;
  }

  /// [base] is the content the editor started from. If Muse has another by the
  /// time this arrives, someone else changed the note and both are kept.
  Future<void> saveNote(String id, Map<String, dynamic> fields, {String? base}) async {
    final before = await db.item('note', id);
    if (before == null) return; // deleted elsewhere while it was open
    final json = {...before, ...fields, 'updated_at': isoUtc(DateTime.now())};
    final own = (await db.outbox()).where((op) => op.kind == 'note' && op.id == id).lastOrNull;
    // base_content stays: it is the text Muse still has.
    if (own?.body != null && await db.amend(own!, {...own.body!, ...fields, if (own.method == 'PUT' && fields.containsKey('content')) 'base_content': own.body!['base_content'] ?? base ?? before['content']}, json)) {
      await refresh();
      unawaited(sync());
      return;
    }
    await _change('note', id, json, 'PUT', '/notes/$id', {...fields, if (fields.containsKey('content')) 'base_content': base ?? before['content'] ?? ''});
  }

  Future<void> trashNote(Note note) => _change('note', note.id, null, 'DELETE', '/notes/${note.id}');
  Future<void> restoreNote(Note note) => _change('note', note.id, note.json, 'POST', '/notes/${note.id}/restore');

  // ---- boards -----------------------------------------------------------

  Future<void> _readBoards() async => boards.value = [for (final json in await db.items('board')) Board(json)]..sort((a, b) => b.updated.compareTo(a.updated));

  Future<String> createBoard({String title = ''}) async {
    final id = newId(), now = isoUtc(DateTime.now()), body = {'id': id, 'title': title};
    await _change('board', id, {...body, 'revision': 0, 'created_at': now, 'updated_at': now}, 'POST', '/boards', body);
    return id;
  }

  Future<void> renameBoard(String id, String title) async {
    final json = await db.item('board', id);
    if (json != null) await _change('board', id, {...json, 'title': title}, 'PUT', '/boards/$id', {'title': title});
  }

  Future<void> trashBoard(Board board) => _change('board', board.id, null, 'DELETE', '/boards/${board.id}');
  Future<void> restoreBoard(Board board) => _change('board', board.id, {...board.json, 'revision': -1}, 'POST', '/boards/${board.id}/restore');

  /// What is on a board, or null when it was deleted.
  Future<List<El>?> elements(String id) async => await db.item('board', id) == null ? null : db.elements(id);

  /// Kept on the phone at once; [syncBoard] sends it.
  Future<void> draw(String id, Patch patch) async {
    await db.draw(id, patch.put, patch.remove, isoUtc(DateTime.now()));
    await _readBoards();
  }

  /// Sends what was drawn and fetches what others drew on this one board: cheap
  /// enough to do every other second while it is open.
  Future<void> syncBoard(String id) => _alone(() async {
        final api = this.api;
        if (api?.session == null) return;
        final before = state;
        await db.lock();
        try {
          await _stillSignedIn();
          await _flush(api!);
          await _fetchBoard(api, id);
          state = SyncState.idle;
        } on ApiError catch (e) {
          state = e.status == 401 ? SyncState.signedOut : SyncState.offline;
        } finally {
          await db.unlock();
          await _readBoards();
          final left = (await db.outbox()).length;
          if (state != before || left != waiting) {
            waiting = left;
            notifyListeners();
          }
        }
      });

  Future<void> _fetchBoard(Api api, String id) async {
    final json = await db.item('board', id);
    if (json == null) return;
    try {
      final board = await api.send('GET', '/boards/$id?since=${Board(json).revision}') as Map<String, dynamic>?;
      if (board == null || this.api != api) return; // nothing new
      board['deleted_at'] == null ? await db.receiveBoard(board) : await db.keepBoards({for (final b in boards.value) if (b.id != id) b.id});
    } on ApiError catch (e) {
      if (e.status != 404) rethrow;
      await db.keepBoards({for (final b in boards.value) if (b.id != id) b.id});
    }
  }

  /// The list first; then only the boards that changed since.
  Future<void> _fetchBoards(Api api) async {
    final List<Map<String, dynamic>> listed;
    try {
      listed = await api.list('/boards?fields=meta');
    } on ApiError catch (e) {
      if (e.status == 404) return; // a Muse from before boards
      rethrow;
    }
    if (this.api != api) return;
    await db.keepBoards({for (final b in listed) b['id'] as String});
    final known = {for (final json in await db.items('board')) json['id']: Board(json).revision};
    for (final b in listed) {
      if (known[b['id']] == b['revision']) continue;
      // A Muse older than this app sends the whole boards right away.
      final board = b.containsKey('elements') ? b : await api.send('GET', '/boards/${b['id']}') as Map<String, dynamic>;
      if (this.api != api) return;
      await db.receiveBoard(board);
    }
  }

  Directory get _pictures => Directory('${Directory.systemTemp.path}/muse-pictures');
  File _picture(String src) => File('${_pictures.path}/${src.split('/').last}');

  Future<void> _forgetPictures() async {
    if (await _pictures.exists()) await _pictures.delete(recursive: true);
  }

  /// A picture on a board, kept on the phone once seen.
  Future<Uint8List?> picture(String src) async {
    final file = _picture(src);
    if (await file.exists()) return file.readAsBytes();
    final from = api, got = await from?.image(src);
    if (got == null || api != from) return null;
    await _pictures.create(recursive: true);
    await file.writeAsBytes(got.$2);
    return got.$2;
  }

  /// Needs a connection: Muse gives the picture its address.
  Future<String> addPicture(Uint8List bytes) async {
    final src = ((await api!.send('POST', '/uploads', bytes)) as Map)['url'] as String;
    await _pictures.create(recursive: true);
    await _picture(src).writeAsBytes(bytes);
    return src;
  }

  // ---- sync -------------------------------------------------------------

  Future<void>? _running;
  bool _again = false;

  Future<void> _last = Future.value();
  /// One request round after the other within the app; the lock is for the background.
  Future<void> _alone(Future<void> Function() work) => _last = _last.catchError((_) {}).then((_) => work());

  /// Sends what is waiting, then fetches everything. Calls during a sync are
  /// joined into one more round.
  Future<void> sync() {
    if (_running != null) {
      _again = true;
      return _running!;
    }
    return _running = () async {
      try {
        do {
          _again = false;
          await _alone(_syncOnce);
        } while (_again && state == SyncState.idle);
      } finally {
        _running = null;
      }
    }();
  }

  Future<void> _syncOnce() async {
    final api = this.api;
    if (api == null || api.session == null) return;
    state = SyncState.syncing;
    notifyListeners();
    await db.lock();
    try {
      await _stillSignedIn();
      await _flush(api);
      final results = await Future.wait([api.list('/tasks'), api.list('/calendar/events'), api.list('/notes')]);
      if (this.api != api) return; // signed out meanwhile
      await db.replaceAll({'task': results[0], 'event': results[1], 'note': results[2]});
      await _fetchBoards(api);
      lastSync = DateTime.now();
      await db.set('last_sync', lastSync!.toIso8601String());
      await refresh();
      if (schedule != null) await api.send('POST', '/phone/sync', {'name': await db.get('name') ?? 'Android phone'});
      // Sessions last 30 days; renewing daily keeps the phone signed in.
      final renewed = DateTime.tryParse(await db.get('renewed') ?? '');
      if (renewed == null || DateTime.now().difference(renewed).inHours >= 24) {
        await api.send('POST', '/auth/session');
        await db.set('session', api.session);
        await db.set('renewed', DateTime.now().toIso8601String());
      }
      state = SyncState.idle;
    } on ApiError catch (e) {
      state = e.status == 401 ? SyncState.signedOut : SyncState.offline;
    } finally {
      await db.unlock();
      waiting = (await db.outbox()).length;
      notifyListeners();
    }
  }

  /// The app may have signed out while the background waited for the lock.
  Future<void> _stillSignedIn() async {
    if (await db.get('session') == null) throw ApiError(401, 'Signed out.');
  }

  Future<void> _flush(Api api) async {
    for (;;) {
      final op = await db.next();
      if (op == null) return;
      try {
        final answer = await api.send(op.method, op.path, op.body);
        // One step ahead: only this changed the board, and the phone has it.
        if (op.kind == 'board' && op.method != 'DELETE' && answer is Map && answer['revision'] is int) {
          final known = await db.item('board', op.id), revision = answer['revision'] as int;
          if (known != null && revision == Board(known).revision + 1) await db.boardRevision(op.id, revision);
        }
      } on ApiError catch (e) {
        // Muse is unreachable, busy or signed out: keep the change for later.
        if (e.status == 0 || e.status == 401 || e.status == 408 || e.status == 429 || e.status >= 500) rethrow;
        if (e.status == 409 && e.body?['code'] == 'edit_conflict') {
          await _keepBoth(op);
        } else if (e.status != 404) {
          // Refused for good. Dropping it beats blocking every later change.
          messages.value = 'Muse refused a change: ${e.message}';
          if (op.kind == 'board') await db.boardRevision(op.id, -1); // fetch it as Muse has it
        }
      }
      await db.sent(op);
    }
  }

  /// The note was also changed elsewhere: the phone's version becomes a new note.
  Future<void> _keepBoth(Op op) async {
    final mine = await db.item('note', op.id);
    final id = newId(), now = isoUtc(DateTime.now());
    final title = '${op.body?['title'] ?? mine?['title'] ?? ''} (from phone)'.trim();
    final body = {'id': id, 'title': title, 'content': op.body?['content'] ?? ''};
    await db.change('note', id, {...body, 'kind': 'note', 'tags': <String>[], 'favorite': false, 'created_at': now, 'updated_at': now}, method: 'POST', path: '/notes', body: body);
    messages.value = 'A note was changed in two places. Both versions were kept.';
  }
}
