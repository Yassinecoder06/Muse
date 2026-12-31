import 'dart:async';
import 'package:flutter/foundation.dart';
import 'element.dart';
import 'geometry.dart';

typedef Patch = ({List<El> put, List<String> remove});
typedef _Change = Map<String, (El? before, El? after)>;

/// The open board: what the phone has stored, plus what was drawn and is not
/// stored yet. Only changed elements are written and sent, so nobody undoes the
/// work of somebody else on the same board. The rules of BoardStore on the web.
class BoardSession extends ChangeNotifier {
  BoardSession({required this.read, required this.write, this.wait = const Duration(milliseconds: 400)});
  final Future<List<El>?> Function() read; // null: the board is gone
  final Future<void> Function(Patch patch) write;
  final Duration wait;

  Map<String, El> _base = {};
  final _dirty = <String, El?>{};
  final _undo = <_Change>[], _redo = <_Change>[];
  _Change? _gesture;
  Timer? _timer;
  Future<void> _work = Future.value();
  bool loaded = false, gone = false, _closed = false;

  /// Back to front. The same list until something changes.
  List<El> elements = const [];
  El? operator [](String? id) => _dirty.containsKey(id) ? _dirty[id] : _base[id];
  bool get canUndo => _undo.isNotEmpty;
  bool get canRedo => _redo.isNotEmpty;
  bool get busy => _gesture != null;
  double get top => (elements.lastOrNull?.z ?? 0) + 1;

  /// One after the other, so reading never misses what is being written.
  Future<void> _queue(Future<void> Function() job) => _work = _work.catchError((_) {}).then((_) => job());

  Future<void> load() => _queue(() async {
        final stored = await read();
        if (_closed) return;
        gone = stored == null;
        _base = {for (final e in stored ?? const <El>[]) e.id: _known(e)};
        loaded = true;
        _emit();
      });

  /// Elements that did not change stay the same objects, so they are not drawn again.
  El _known(El e) {
    final known = _base[e.id];
    return known != null && _same(known.json, e.json) ? known : e;
  }

  static bool _same(Object? a, Object? b) => switch ((a, b)) {
        (final Map x, final Map y) => x.length == y.length && x.keys.every((k) => y.containsKey(k) && _same(x[k], y[k])),
        (final List x, final List y) => x.length == y.length && Iterable<int>.generate(x.length).every((i) => _same(x[i], y[i])),
        _ => a == b,
      };

  void _emit() {
    final all = {..._base};
    _dirty.forEach((id, e) => e == null ? all.remove(id) : all[id] = e);
    elements = all.values.toList()..sort((a, b) => a.z != b.z ? a.z.compareTo(b.z) : a.id.compareTo(b.id));
    if (!_closed) notifyListeners();
  }

  /// Everything until [end] becomes one step to undo.
  void begin() => _gesture ??= {};
  void end() {
    final change = _gesture;
    _gesture = null;
    if (change != null) _remember(change);
    _soon();
    if (!_closed) notifyListeners();
  }

  /// Puts back what the running gesture did.
  void cancel() {
    final change = _gesture;
    _gesture = null;
    if (change != null && change.isNotEmpty) _put(change.map((id, sides) => MapEntry(id, sides.$1)));
  }

  void _remember(_Change change) {
    change.removeWhere((_, sides) => identical(sides.$1, sides.$2));
    if (change.isEmpty) return;
    _undo.add(change);
    if (_undo.length > 200) _undo.removeAt(0);
    _redo.clear();
  }

  void change(Iterable<El> put, [Iterable<String> remove = const []]) {
    final touched = <String, El?>{for (final e in put) e.id: e, for (final id in remove) id: null};
    if (touched.isEmpty) return;
    final now = [for (final e in elements) if (!touched.containsKey(e.id)) e, ...put];
    for (final line in followers(now, touched.keys.toSet())) {
      touched[line.id] = line;
    }
    final step = _gesture ?? {};
    touched.forEach((id, after) => step[id] = (step.containsKey(id) ? step[id]!.$1 : this[id], after));
    if (_gesture == null) _remember(step);
    _put(touched);
  }

  void _put(Map<String, El?> entries) {
    _dirty.addAll(entries);
    _emit();
    _soon();
  }

  void undo() => _step(_undo, _redo, true);
  void redo() => _step(_redo, _undo, false);
  void _step(List<_Change> from, List<_Change> to, bool before) {
    if (_gesture != null || from.isEmpty) return;
    final change = from.removeLast();
    to.add(change);
    _put(change.map((id, sides) => MapEntry(id, before ? sides.$1 : sides.$2)));
  }

  void _soon() {
    if (_gesture != null || _dirty.isEmpty || _closed) return; // a gesture is stored once it ends
    _timer ??= Timer(wait, () { _timer = null; unawaited(save()); });
  }

  Future<void> save() => _queue(() async {
        if (_gesture != null || _dirty.isEmpty || !loaded || gone) return;
        final sent = {..._dirty};
        await write((put: [for (final e in sent.values) ?e], remove: [for (final MapEntry(:key, :value) in sent.entries) if (value == null) key]));
        sent.forEach((id, e) {
          e == null ? _base.remove(id) : _base[id] = e;
          if (identical(_dirty[id], e)) _dirty.remove(id);
        });
        _soon();
      });

  /// Stores what is left. The session cannot be used afterwards.
  Future<void> close() async {
    if (_gesture != null) end();
    _timer?.cancel();
    _timer = null;
    await save();
    _closed = true;
  }
}
