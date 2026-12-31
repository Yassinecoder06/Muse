import 'dart:async';
import 'dart:math';
import 'dart:ui' as ui;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import '../../data/alarms.dart';
import '../../data/api.dart';
import '../../data/board/element.dart';
import '../../data/board/engine.dart';
import '../../data/board/geometry.dart';
import '../../data/board/session.dart';
import '../../data/models.dart';
import '../../data/store.dart';
import '../bird.dart';
import '../theme.dart';
import 'cards.dart';
import 'paint.dart';
import 'tools.dart';

Future<void> openBoard(BuildContext context, Store store, String id, {bool fresh = false}) => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => BoardScreen(store, id, fresh: fresh)));

Future<String?> askBoardName(BuildContext context, String title) async {
  final field = TextEditingController(text: title)..selection = TextSelection(baseOffset: 0, extentOffset: title.length);
  return showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Name of the board'),
      content: TextField(controller: field, autofocus: true, maxLength: 300, textCapitalization: TextCapitalization.sentences, onSubmitted: (v) => Navigator.pop(context, v.trim()), decoration: const InputDecoration(counterText: '')),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')), TextButton(onPressed: () => Navigator.pop(context, field.text.trim()), child: const Text('Save'))],
    ),
  );
}

Future<void> trashBoard(BuildContext context, Store store, Board board) async {
  final messenger = ScaffoldMessenger.of(context);
  await store.trashBoard(board);
  messenger.showSnackBar(SnackBar(content: const Text('Board moved to trash'), persist: false, action: SnackBarAction(label: 'Undo', onPressed: () => store.restoreBoard(board))));
}

enum _Do { nothing, pan, pinch, move, resize, end, marquee, draw, pen, erase, grow }

/// The drawing table. What the web does with a mouse and keys, for fingers:
/// two fingers move and zoom, a tap with two undoes, holding still at the end of
/// a stroke makes it a clean shape, a long press selects more.
class BoardScreen extends StatefulWidget {
  const BoardScreen(this.store, this.id, {super.key, this.fresh = false});
  final Store store;
  final String id;
  final bool fresh;
  @override
  State<BoardScreen> createState() => BoardScreenState();
}

class BoardScreenState extends State<BoardScreen> with WidgetsBindingObserver, TickerProviderStateMixin {
  Store get store => widget.store;
  late final BoardSession session = BoardSession(read: () => store.elements(widget.id), write: (p) async {
    await store.draw(widget.id, p);
    _soon(const Duration(milliseconds: 300));
  });
  late final _pictures = Pictures(store);
  late final _glide = AnimationController.unbounded(vsync: this), _fly = AnimationController(vsync: this, duration: const Duration(milliseconds: 260));

  /// Where the board is seen from. Painting listens to it, widgets do not.
  final camera = ValueNotifier(const Camera(Offset.zero, 1));
  final _over = _Tick(); // frames, guides and the stroke being drawn
  Size _area = Size.zero;
  bool _placed = false, _leaving = false, _snap = true, _dots = false, _look = false, _shapes = false, _stylus = false, _awake = true;
  Tool tool = Tool.select;
  Set<String> selected = {};
  Map<String, dynamic> _style = {'stroke': 'ink', 'fill': null, 'width': 2.0, 'rough': 1.0, 'size': 20.0};
  String? _editing;
  Camera? _before; // where writing began, to go back to
  final _text = TextEditingController(), _focus = FocusNode();
  int? _revision;
  Rect? _news; // where somebody else just drew, out of view
  DateTime _changed = DateTime.now();
  Timer? _poll;

  Board? get _board => store.boards.value.where((b) => b.id == widget.id).firstOrNull;
  List<El> get _chosen => [for (final e in session.elements) if (selected.contains(e.id)) e];

  @override
  void initState() {
    super.initState();
    if (widget.fresh) tool = Tool.pen;
    WidgetsBinding.instance.addObserver(this);
    _revision = _board?.revision;
    session.addListener(_drawn);
    session.load();
    store.boards.addListener(_stored);
    store.addListener(_redraw); // the notes, tasks and events on cards
    _glide.addListener(_glided);
    _fly.addListener(() { if (_way case (final a, final b)?) camera.value = Camera.lerp(a, b, Curves.easeOutCubic.transform(_fly.value)); });
    store.db.get('board_snap').then((v) => _snap = v != 'off');
    store.db.get('board_dots').then((v) { if (mounted) setState(() => _dots = v == 'on'); });
    _soon(Duration.zero);
  }

  @override
  void dispose() {
    _poll?.cancel();
    _press?.cancel();
    _hold?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    store.boards.removeListener(_stored);
    store.removeListener(_redraw);
    session.removeListener(_drawn);
    unawaited(session.close().then((_) => store.syncBoard(widget.id)));
    _glide.dispose();
    _fly.dispose();
    for (final d in <ChangeNotifier>[camera, _over, _text, _focus, _pictures]) {
      d.dispose();
    }
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _awake = state == AppLifecycleState.resumed;
    if (state == AppLifecycleState.inactive || state == AppLifecycleState.hidden) unawaited(session.save());
    if (_awake) _soon(Duration.zero);
  }

  // ----------------------------------------------------------- with the others

  /// Asks often while something happens, seldom when the board rests, and not
  /// at all in the background.
  void _soon([Duration? wait]) {
    _poll?.cancel();
    if (!mounted) return;
    final idle = DateTime.now().difference(_changed);
    _poll = Timer(wait ?? (store.state == SyncState.offline ? const Duration(seconds: 8) : idle.inSeconds < 60 ? const Duration(milliseconds: 1500) : const Duration(seconds: 5)), () async {
      if (!_awake || !mounted) return;
      await store.syncBoard(widget.id);
      if (mounted) _soon();
    });
  }

  void _stored() {
    final now = _board?.revision;
    if (now == _revision && now != null) return;
    _revision = now;
    final had = {for (final e in session.elements) e.id};
    session.load().then((_) {
      if (!mounted) return;
      _changed = DateTime.now();
      final added = [for (final e in session.elements) if (!had.contains(e.id)) e];
      if (_placed && added.isNotEmpty) {
        final where = boundsOf(added)!;
        if (!camera.value.view(_area).overlaps(where.inflate(1))) setState(() => _news = where);
      }
    });
  }

  void _drawn() {
    if (!mounted) return;
    final all = {for (final e in session.elements) e.id};
    setState(() => selected = selected.intersection(all));
    if (!_placed && session.loaded) _place();
  }

  void _redraw() => setState(() {});

  void _place() {
    if (_placed || !session.loaded || _area.isEmpty) return;
    _placed = true;
    camera.value = Camera.fit(boundsOf(session.elements), Offset.zero & _area);
  }

  // -------------------------------------------------------------------- camera

  void _flyTo(Camera to) {
    _glide.stop();
    _fly.stop();
    if (MediaQuery.disableAnimationsOf(context)) {
      camera.value = to;
      return;
    }
    _way = (camera.value, to);
    _fly.forward(from: 0);
  }

  (Camera, Camera)? _way;

  void showAll() => _flyTo(Camera.fit(boundsOf(session.elements), Offset.zero & _area));

  Offset _glideWay = Offset.zero;
  double _glideAt = 0;
  void _glided() {
    camera.value = camera.value.moved(_glideWay * (_glide.value - _glideAt));
    _glideAt = _glide.value;
  }

  void _throw(Offset velocity) {
    if (velocity.distance < 250 || MediaQuery.disableAnimationsOf(context)) return;
    _glideWay = velocity / velocity.distance;
    _glideAt = 0;
    _glide.animateWith(FrictionSimulation(.02, 0, velocity.distance));
  }

  // ------------------------------------------------------------------- changes

  String _id() => newId().substring(0, 13);
  Map<String, dynamic> _new([String? type]) => {..._style, 'seed': 1 + Random().nextInt(1 << 30), if (type == 'text' || type == 'image' || type == 'card') 'fill': null};
  double get _reach => 14 / camera.value.zoom;

  void _select(Set<String> ids) => setState(() => selected = ids);
  void _use(Tool next) => setState(() {
        tool = next;
        _shapes = _look = false;
        if (next != Tool.select) selected = {};
      });

  Set<String> _withGroups(Iterable<String> ids) {
    final set = {...ids}, groups = {for (final e in session.elements) if (set.contains(e.id)) ?e.group};
    return {for (final e in session.elements) if (set.contains(e.id) || groups.contains(e.group)) e.id};
  }

  void _update(El Function(El e) change) => session.change([for (final e in _chosen) change(e)]);

  void _remove() {
    session.change(const [], selected);
    _select({});
  }

  void _copy() {
    final originals = _chosen, ids = {for (final e in originals) e.id: _id()}, groups = {for (final e in originals) ?e.group: _id()};
    var z = session.top;
    session.change([
      for (final e in originals) moveBy(e, const Offset(24, 24)).but({'id': ids[e.id], 'z': z++, 'group': groups[e.group], if (e.isLine) ...{'from': ids[e.from], 'to': ids[e.to]}})
    ]);
    _select({...ids.values});
  }

  void _order({required bool front}) {
    final chosen = _chosen, from = front ? session.top : session.elements.first.z - chosen.length;
    session.change([for (final (i, e) in chosen.indexed) e.but({'z': from + i})]);
  }

  void _restyle(Map<String, dynamic> change) {
    setState(() => _style = {..._style, ...change});
    if (_chosen.isEmpty) return;
    _update((e) {
      final mine = {for (final MapEntry(:key, :value) in change.entries) if (key != 'size' && (key != 'fill' || e.isShape) || key == 'size' && e.hasText) key: value};
      return change.containsKey('size') ? fitText(e.but(mine)) : e.but(mine);
    });
  }

  /// A place near the middle of the view where a new thing covers nothing.
  Rect _free(Size size, [Offset? at]) {
    var r = Rect.fromCenter(center: at ?? camera.value.toWorld(_area.center(Offset.zero)), width: size.width, height: size.height);
    for (var i = 0; i < 40 && session.elements.any((e) => e.isBox && e.bounds.overlaps(r)); i++) {
      r = r.shift(const Offset(0, 30));
    }
    return r;
  }

  void _put(El e) {
    session.change([e]);
    setState(() { tool = Tool.select; selected = {e.id}; });
    if (!insideOf(camera.value.rectToScreen(e.bounds), Offset.zero & _area)) _flyTo(Camera(_area.center(Offset.zero) - e.bounds.center * camera.value.zoom, camera.value.zoom));
  }

  El _card(Ref ref, String id, double z, Rect r) => El.box('card', id, z, r, look: _new('card')).but({'ref': {'kind': ref.$1, 'id': ref.$2}});

  Future<void> _addCard() async {
    final ref = await pickItem(context, store, without: widget.id);
    if (ref != null && mounted) _put(_card(ref, _id(), session.top, _free(const Size(240, 96))));
  }

  /// From an idea to something to do: the shape becomes a card of a new task,
  /// and its arrows stay.
  Future<void> _makeTask(El e) async {
    final messenger = ScaffoldMessenger.of(context), id = await store.saveEntry('task', {'text': e.text.trim().replaceAll(RegExp(r'\s+'), ' ')});
    if (!mounted || session[e.id] == null) return;
    session.change([_card(('task', id), e.id, e.z, Rect.fromCenter(center: e.bounds.center, width: max(240, e.bounds.width), height: max(96, min(e.bounds.height, 160)))).but({'group': e.group})]);
    messenger.showSnackBar(const SnackBar(content: Text('Added to your tasks'), duration: Duration(seconds: 2)));
  }

  Future<void> _addPicture(ImageSource source) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      // Small enough for Muse (5 MB) and for the phone's memory.
      final file = await ImagePicker().pickImage(source: source, maxWidth: 1600, maxHeight: 1600, imageQuality: 85);
      if (file == null) return;
      final bytes = await file.readAsBytes(), src = await store.addPicture(bytes), codec = await ui.instantiateImageCodec(bytes), image = (await codec.getNextFrame()).image;
      final size = Size(image.width.toDouble(), image.height.toDouble()) * min(1, 480 / max(image.width, image.height));
      image.dispose();
      codec.dispose();
      if (mounted) _put(El.box('image', _id(), session.top, _free(size), look: _new('image')).but({'src': src}));
    } on ApiError catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.status == 0 ? 'Pictures need a connection to Muse. Everything else works without one.' : e.message)));
    } catch (_) {
      messenger.showSnackBar(const SnackBar(content: Text('The picture could not be added.')));
    } finally {
      unawaited(Phone.call<bool>('forgetPictures', {'shared': false}));
    }
  }

  Future<void> _add() async {
    final what = await showModalBottomSheet<String>(
      context: context, showDragHandle: true, isScrollControlled: true,
      builder: (context) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(22, 0, 22, 12),
          child: Lines([
            for (final (key, icon, title, hint) in const [
              ('card', Icons.dashboard_customize_outlined, 'From Muse', 'A note, task, event or board. It stays up to date.'),
              ('camera', Icons.photo_camera_outlined, 'Take a photo', 'A whiteboard, a page, anything'),
              ('gallery', Icons.image_outlined, 'Picture', 'From this phone'),
            ])
              ListTile(leading: Icon(icon, color: Theme.of(context).colorScheme.primary), title: Text(title), subtitle: Text(hint), onTap: () => Navigator.pop(context, key)),
          ]),
        ),
      ),
    );
    if (!mounted || what == null) return;
    await (what == 'card' ? _addCard() : _addPicture(what == 'camera' ? ImageSource.camera : ImageSource.gallery));
  }

  Future<void> _share() async {
    final messenger = ScaffoldMessenger.of(context), elements = session.elements;
    if (elements.isEmpty) {
      messenger.showSnackBar(const SnackBar(content: Text('There is nothing to share yet.')));
      return;
    }
    final look = _looks(context), title = _board?.title ?? '';
    await _pictures.loadAll([for (final e in elements) if (e.type == 'image') e.src]);
    final image = await boardImage(elements, look), png = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    final name = title.replaceAll(RegExp(r'[^\p{L}\p{N} _-]+', unicode: true), '').trim();
    if (png != null) await Phone.call<bool>('sharePicture', {'name': '${name.isEmpty ? 'board' : name}.png', 'png': png.buffer.asUint8List()});
  }

  // ------------------------------------------------------------------- writing

  void _write(El e) {
    if (!e.hasText) return;
    session.begin();
    _before = camera.value;
    _text.value = TextEditingValue(text: e.text, selection: TextSelection(baseOffset: 0, extentOffset: e.text.length));
    setState(() { _editing = e.id; selected = {e.id}; tool = Tool.select; _look = false; });
    _focus.requestFocus();
    WidgetsBinding.instance.addPostFrameCallback((_) => _showWriting());
  }

  void _writeAt(Offset p) {
    final size = (_style['size'] as num).toDouble(), e = El.box('text', _id(), session.top, Rect.fromLTWH(p.dx, p.dy - size * lineHeight / 2, 8, size * lineHeight), look: _new('text'));
    session..begin()..change([e]);
    _write(e);
  }

  void _typed(String text) {
    final e = session[_editing];
    if (e != null) session.change([fitText(e.but({'text': text}))]);
  }

  void _wrote() {
    final id = _editing, e = session[id];
    if (id == null) return;
    if (e != null && e.type == 'text' && e.text.trim().isEmpty) session.change(const [], [id]);
    session.end();
    _focus.unfocus();
    setState(() => _editing = null);
    if (_before != null) _flyTo(_before!);
    _before = null;
  }

  /// Above the keyboard, and large enough to read.
  void _showWriting() {
    final e = session[_editing];
    if (e == null || !mounted || _area.isEmpty) return;
    final r = e.bounds, zoom = max(camera.value.zoom, 17 / e.size).clamp(Camera.minZoom, max(17 / e.size, (_area.width - 48) / max(r.width, 1))).toDouble();
    final to = Camera((_area.center(Offset.zero) - r.center * zoom), zoom), on = to.rectToScreen(r);
    // The first line stays in view when the text is higher than the space.
    _flyTo(on.top < 16 ? to.moved(Offset(0, 16 - on.top)) : to);
  }

  // ------------------------------------------------------------------- fingers

  final _fingers = <int, Offset>{};
  _Do _do = _Do.nothing;
  int _most = 0; // fingers in this touch
  double _travel = 0;
  Duration _since = Duration.zero;
  Offset _from = Offset.zero, _at = Offset.zero, _still = Offset.zero; // screen
  Offset _start = Offset.zero; // world
  List<El> _items = const [];
  List<Rect> _others = const [];
  Rect _box = Rect.zero;
  Offset _handle = Offset.zero;
  El? _draft, _source;
  List<Offset> _stroke = [];
  int _index = 0;
  bool _moved = false, _tidy = false;
  Rect? _marquee;
  Snap? _guides;
  String? _holds;
  Timer? _press, _hold;
  VelocityTracker? _speed;
  (Duration, Offset, String?) _lastTap = (Duration.zero, Offset.infinite, null);

  /// The frame around what is selected, on the screen, never too small to grab.
  Rect? get _frame {
    final box = boundsOf(_chosen);
    if (box == null) return null;
    final r = camera.value.rectToScreen(box).inflate(9);
    return Rect.fromCenter(center: r.center, width: max(r.width, 44), height: max(r.height, 44));
  }

  /// The box that can grow arrows, and where it does.
  El? get _grower => switch (_chosen) { [final e] when tool == Tool.select && _editing == null && (e.isShape || e.type == 'card') => e, _ => null };
  static const _sides = [Offset(1, 0), Offset(0, 1), Offset(-1, 0), Offset(0, -1)];
  Offset _bud(Rect frame, Offset side) => handlePoint(frame, side) + side * 26;

  void _down(PointerDownEvent event) {
    final at = event.localPosition;
    _glide.stop();
    _fly.stop();
    if (_editing != null) return _wrote();
    // Drawing needs the space; with a selection the look stays, to try colours.
    if (_news != null || _shapes || _look && tool != Tool.select) setState(() { _news = null; _shapes = false; _look = _look && tool == Tool.select; });
    if (_fingers.isEmpty) { _most = 0; _travel = 0; _since = event.timeStamp; }
    _fingers[event.pointer] = at;
    _most = max(_most, _fingers.length);
    if (_fingers.length > 1) {
      _stop();
      _do = _Do.pinch;
      return;
    }
    final p = camera.value.toWorld(at);
    _from = _at = _still = at;
    _start = p;
    _moved = _tidy = false;
    _speed = VelocityTracker.withKind(event.kind)..addPosition(event.timeStamp, at);
    if (event.kind == PointerDeviceKind.stylus) _stylus = true;
    if (event.kind == PointerDeviceKind.invertedStylus) return _rub(p);
    // With a pen in use, a finger or the palm only moves the board.
    if (_stylus && event.kind == PointerDeviceKind.touch && tool != Tool.select && tool != Tool.text) { _do = _Do.pan; return; }
    switch (tool) {
      case Tool.select: _touch(at, p);
      case Tool.pen:
        _do = _Do.pen;
        _stroke = [p];
        _draft = El.line('freehand', _id(), session.top, _stroke, look: _new());
        _hold?.cancel();
        _hold = Timer(const Duration(milliseconds: 550), _clean);
      case Tool.eraser: _rub(p);
      case Tool.text: _do = _Do.nothing;
      default: _do = _Do.draw;
    }
    _over.tick();
  }

  void _rub(Offset p) {
    _do = _Do.erase;
    session.begin();
    _erase(p, p);
  }

  void _touch(Offset at, Offset p) {
    final frame = _frame, chosen = _chosen, line = chosen.length == 1 && chosen[0].isLine ? chosen[0] : null;
    if (line != null) {
      _index = line.points.indexWhere((q) => (camera.value.toScreen(q) - at).distance < 24);
      if (_index >= 0) { session.begin(); _items = [line]; _do = _Do.end; return; }
    } else if (frame != null) {
      if (_grower case final e?) {
        for (final side in _sides) {
          if ((_bud(frame, side) - at).distance < 20) { _source = e; _handle = side; _do = _Do.grow; return; }
        }
      }
      for (final h in handles.take(4)) {
        if ((handlePoint(frame, h) - at).distance < 22) { session.begin(); _handle = h; _box = boundsOf(chosen)!; _items = chosen; _do = _Do.resize; return; }
      }
    }
    // Inside the frame of a larger selection everything moves together.
    final hit = elementAt(session.elements, p, _reach) ?? (chosen.length > 1 && frame!.contains(at) ? chosen.first : null);
    _press?.cancel();
    _press = Timer(const Duration(milliseconds: 420), () => _pressed(hit, p));
    if (hit == null) { _do = _Do.pan; return; }
    _do = _Do.move;
    _grab(selected.contains(hit.id) ? selected : _withGroups([hit.id]));
  }

  void _grab(Set<String> ids) {
    _items = [for (final e in session.elements) if (ids.contains(e.id)) e];
    _others = [for (final e in session.elements) if (e.isBox && !ids.contains(e.id)) e.bounds];
  }

  /// A long press: on something it is added to the selection (or taken out), on
  /// free space it starts a frame to select with.
  void _pressed(El? hit, Offset p) {
    if (_do != _Do.move && _do != _Do.pan || _moved || !mounted) return;
    HapticFeedback.mediumImpact();
    _moved = true; // letting go is no tap any more
    if (hit == null) {
      _do = _Do.marquee;
      _marquee = Rect.fromPoints(p, p);
      return _over.tick();
    }
    final group = _withGroups([hit.id]);
    _select(selected.contains(hit.id) && selected.length > group.length ? selected.difference(group) : {...selected, ...group});
    _grab(selected);
    session.begin();
  }

  void _move(PointerMoveEvent event) {
    final before = _fingers[event.pointer], at = event.localPosition;
    if (before == null) return;
    if (_do == _Do.pinch) {
      final old = [..._fingers.values];
      _fingers[event.pointer] = at;
      _travel += (at - before).distance;
      final now = [..._fingers.values];
      if (now.length < 2 || _travel < 10) return;
      final a = (old[0] + old[1]) / 2, b = (now[0] + now[1]) / 2;
      camera.value = camera.value.moved(b - a).zoomAt(b, (now[0] - now[1]).distance / max((old[0] - old[1]).distance, 1));
      return;
    }
    _fingers[event.pointer] = _at = at;
    _speed?.addPosition(event.timeStamp, at);
    final c = camera.value, p = c.toWorld(at), started = _moved || (at - _from).distance > 9, on = _snap && _dots ? snapToGrid(p) : p;
    if (started) _press?.cancel();
    switch (_do) {
      case _Do.nothing || _Do.pinch: break;
      case _Do.pan:
        if (started) camera.value = c.moved(at - before);
        _moved = started;
      case _Do.pen: _draw(at, p);
      case _Do.erase: _erase(c.toWorld(before), p);
      case _Do.draw: if (started) { _moved = true; _shape(on); }
      case _Do.marquee:
        final r = _marquee = Rect.fromPoints(_start, p);
        _select(_withGroups([for (final e in session.elements) if (insideOf(e.bounds, r)) e.id]));
      case _Do.grow:
        if (started) { _moved = true; _draft = _arrow('arrow', _source!.bounds.center, p, from: _source); }
      case _Do.resize:
        final only = _items.length == 1 ? _items[0] : null, corner = handlePoint(_box, _handle), to = pullHandle(_box, _handle, corner + (at - _from) / c.zoom, keep: only == null || !only.isShape && only.type != 'card');
        session.change([for (final e in _items) if (stretch(e, _box, to) case final next) next.type == 'text' ? fitText(next) : next]);
      case _Do.end:
        final line = _items[0], first = _index == 0, end = _index == line.points.length - 1, box = first || end ? boxAt(session.elements, p, _reach, not: first ? line.to : line.from) : null;
        _hover(box?.id);
        session.change([line.through([for (final (i, q) in line.points.indexed) i == _index ? on : q]).but({if (first) 'from': box?.id, if (end) 'to': box?.id})]);
      case _Do.move: if (started) _drag((at - _from) / c.zoom);
    }
    _over.tick();
  }

  void _drag(Offset by) {
    if (!session.busy) session.begin();
    if (!_moved || !selected.contains(_items.first.id)) _select({for (final e in _items) e.id});
    _moved = true;
    final box = boundsOf(_items)!, ids = {for (final e in _items) e.id};
    if (_snap) {
      final found = snapBox(box.shift(by), _others, 7 / camera.value.zoom), g = snapToGrid(box.topLeft + by) - box.topLeft;
      if (found.x != null && found.x != _guides?.x || found.y != null && found.y != _guides?.y) HapticFeedback.selectionClick();
      by = Offset(found.x != null ? by.dx + found.by.dx : _dots ? g.dx : by.dx, found.y != null ? by.dy + found.by.dy : _dots ? g.dy : by.dy);
      _guides = found;
    }
    // A held arrow moved on its own lets go; together with its boxes it stays.
    session.change([for (final e in _items) if (moveBy(e, by) case final next) next.isLine ? next.but({'from': ids.contains(next.from) ? next.from : null, 'to': ids.contains(next.to) ? next.to : null}) : next]);
  }

  void _hover(String? id) {
    if (id != null && id != _holds) HapticFeedback.selectionClick();
    _holds = id;
  }

  /// A line or arrow that holds on to the boxes at its ends.
  El _arrow(String type, Offset a, Offset b, {El? from}) {
    var start = from ?? boxAt(session.elements, a, _reach / 2);
    if (from == null && start != null && hits(start.but({'fill': 'ink'}), b, 0)) start = null;
    final over = boxAt(session.elements, b, _reach / 2, not: start?.id);
    _hover(over?.id);
    final e = El.line(type, _draft?.id ?? _id(), session.top, [a, over != null || !_snap ? b : snapAngle(a, b, near: 4)], look: {..._new(), 'seed': _draft?.seed ?? _new()['seed']}).but({'from': start?.id, 'to': over?.id});
    return followers([...session.elements, e], {e.id}).firstOrNull ?? e;
  }

  void _shape(Offset p) {
    if (tool.isLine) {
      _draft = _arrow(tool.type, _start, p);
    } else {
      final look = tool == Tool.sticky ? {..._new(), 'fill': _style['fill'] ?? 'yellow'} : _new();
      _draft = _draft?.at(Rect.fromPoints(_start, p)) ?? El.box(tool.type, _id(), session.top, Rect.fromPoints(_start, p), look: look);
    }
  }

  void _draw(Offset at, Offset p) {
    if (_tidy) {
      if (_draft!.isLine) _draft = _arrow(_draft!.type, _start, p);
      return;
    }
    if ((p - _stroke.last).distance * camera.value.zoom < .8) return;
    _stroke.add(p);
    if (_stroke.length > 4500) _stroke = simplify(_stroke, .3 / camera.value.zoom);
    _draft = El({..._draft!.json, 'points': El.pairs(_stroke)});
    if ((at - _still).distance > 6) {
      _still = at;
      _hold?.cancel();
      _hold = Timer(const Duration(milliseconds: 550), _clean);
    }
  }

  /// The finger rests at the end of a stroke: make it the shape it looks like.
  void _clean() {
    if (_do != _Do.pen || boundsOfPoints(_stroke).longestSide * camera.value.zoom < 34) return;
    final type = guessShape(_stroke);
    if (type == null) return;
    final old = _draft!;
    if (type == 'line') {
      _draft = _arrow('line', _stroke.first, _stroke.last);
      if (_draft!.from != null || _draft!.to != null) _draft = _draft!.but({'type': 'arrow'}); // between boxes it means a connection
    } else {
      var r = boundsOfPoints(_stroke);
      if ((r.width / r.height - 1).abs() < .13) r = Rect.fromCenter(center: r.center, width: r.longestSide, height: r.longestSide);
      _draft = El.box(type, old.id, old.z, r, look: _new());
    }
    _tidy = true;
    HapticFeedback.mediumImpact();
    _over.tick();
  }

  void _erase(Offset a, Offset b) {
    final reach = 12 / camera.value.zoom, steps = max(1, ((b - a).distance / reach).ceil());
    final gone = {for (final e in session.elements) if (Iterable<int>.generate(steps + 1).any((i) => hits(e, Offset.lerp(a, b, i / steps)!, reach))) e.id};
    if (gone.isEmpty) return;
    HapticFeedback.selectionClick();
    session.change(const [], _withGroups(gone));
  }

  /// Forgets what this touch was doing.
  void _stop() {
    _press?.cancel();
    _hold?.cancel();
    if (session.busy) session.cancel();
    _clear();
  }

  void _clear() {
    _do = _Do.nothing;
    _draft = _source = _marquee = _guides = _holds = null;
    _over.tick();
  }

  void _lost(PointerCancelEvent event) {
    _fingers.remove(event.pointer);
    _stop();
  }

  void _up(PointerUpEvent event) {
    if (_fingers.remove(event.pointer) == null) return;
    _press?.cancel();
    _hold?.cancel();
    if (_do == _Do.pinch) {
      if (_fingers.isNotEmpty) return;
      _do = _Do.nothing;
      if (_travel < 10 && event.timeStamp - _since < const Duration(milliseconds: 350)) {
        HapticFeedback.lightImpact();
        _most == 2 ? session.undo() : session.redo();
      }
      return;
    }
    final what = _do, p = _start, draft = _draft;
    switch (what) {
      case _Do.pan:
        if (_moved) _throw(_speed?.getVelocity().pixelsPerSecond ?? Offset.zero);
      case _Do.pen:
        if (_tidy) {
          session.change([draft!]);
        } else {
          final points = simplify(_stroke, .4 / camera.value.zoom);
          session.change([El({...draft!.json, 'points': El.pairs(points.length > 5000 ? points.sublist(0, 5000) : points)})]);
        }
      case _Do.draw: _finish(draft, p);
      case _Do.grow: _grow(_source!, _handle, draft);
      case _Do.move || _Do.erase || _Do.resize || _Do.end:
        if (session.busy) session.end();
      default: break;
    }
    final tapped = !_moved && (event.localPosition - _from).distance < 10 && (what == _Do.move || what == _Do.pan || what == _Do.nothing);
    _clear();
    if (tapped) _tap(event.timeStamp, p);
    if (selected.isEmpty && _look && tool == Tool.select) setState(() => _look = false);
  }

  void _tap(Duration time, Offset p) {
    final hit = elementAt(session.elements, p, _reach);
    if (tool == Tool.text) return hit != null && hit.hasText ? _write(hit) : _writeAt(p);
    if (tool != Tool.select) return;
    final again = time - _lastTap.$1 < const Duration(milliseconds: 350) && (_from - _lastTap.$2).distance < 30 && _lastTap.$3 == hit?.id;
    _lastTap = again ? (Duration.zero, Offset.infinite, null) : (time, _from, hit?.id);
    if (again) {
      // Twice inside an empty outline writes in it, on free space it starts a text.
      final under = hit ?? boxAt(session.elements, p, 0);
      if (under == null) return _writeAt(p);
      if (under.type == 'card') { openCard(context, store, under.ref); return; }
      return _write(under);
    }
    if (hit?.type == 'card' && hit!.ref.$1 == 'task' && Rect.fromLTWH(hit.bounds.left - 6, hit.bounds.top - 6, 46, 46).contains(p)) {
      HapticFeedback.lightImpact();
      tickCard(store, hit.ref);
      return;
    }
    _select(hit == null ? {} : _withGroups([hit.id]));
  }

  void _finish(El? draft, Offset p) {
    final small = draft == null || (draft.isLine ? (draft.points.last - draft.points.first).distance : draft.bounds.longestSide) * camera.value.zoom < 14;
    if (tool.isLine && small) return;
    final sticky = tool == Tool.sticky;
    var e = draft;
    if (small) {
      // A tap makes one of the usual size around the finger.
      final size = sticky ? const Size.square(160) : tool == Tool.ellipse ? const Size.square(120) : const Size(160, 90);
      e = El.box(tool.type, _id(), session.top, Rect.fromCenter(center: p, width: size.width, height: size.height), look: sticky ? {..._new(), 'fill': _style['fill'] ?? 'yellow'} : _new());
    }
    session..begin()..change([e!]);
    setState(() { tool = Tool.select; selected = {e!.id}; });
    sticky ? _write(e) : session.end(); // writing belongs to the same step
  }

  /// From a bud: an arrow to the box it was pulled to, or to a new one of the
  /// same kind. A tap puts the new one beside it: a mind map in a few taps.
  void _grow(El source, Offset side, El? arrow) {
    if (arrow != null && arrow.to != null) { session.change([arrow]); _select({arrow.id}); return; }
    final from = source.type == 'card' ? El.box('rectangle', '', 0, Rect.fromCenter(center: source.bounds.center, width: 160, height: 90), look: {..._new(), 'fill': null}) : source, size = from.bounds.size;
    var r = Rect.fromCenter(center: arrow != null ? camera.value.toWorld(_at) : source.bounds.center + Offset(side.dx * ((source.bounds.width + size.width) / 2 + 80), side.dy * ((source.bounds.height + size.height) / 2 + 80)), width: size.width, height: size.height);
    final step = side.dx != 0 ? Offset(0, size.height + 24) : Offset(size.width + 24, 0);
    for (var i = 1; arrow == null && i < 30 && session.elements.any((e) => e.isBox && e.bounds.overlaps(r)); i++) {
      r = r.shift(step * (i.isOdd ? i : -i).toDouble()); // one side, then the other
    }
    final box = El.box(from.type, _id(), session.top, r).but({for (final k in ['stroke', 'fill', 'width', 'rough', 'size']) k: from.json[k], 'seed': _new()['seed']});
    session
      ..begin()
      ..change([box, El.line('arrow', _id(), session.top + 1, [source.bounds.center, r.center], look: {..._new(), 'stroke': from.stroke, 'width': from.width, 'rough': from.rough}).but({'from': source.id, 'to': box.id})]);
    _write(box);
  }

  // -------------------------------------------------------------------- screen

  Future<void> _leave() async {
    if (_leaving) return;
    if (_editing != null) return _wrote();
    _leaving = true;
    session.end();
    await session.save();
    final board = _board;
    // Opened by mistake: leave no empty board behind.
    if (widget.fresh && board != null && board.title.isEmpty && session.elements.isEmpty) await store.trashBoard(board);
    if (mounted) Navigator.pop(context);
  }

  Future<void> _rename() async {
    final name = await askBoardName(context, _board?.title ?? '');
    if (name != null && name != _board?.title) await store.renameBoard(widget.id, name);
  }

  Future<void> _menu(String what) async {
    switch (what) {
      case 'name': await _rename();
      case 'share': await _share();
      case 'all': showAll();
      case 'snap':
        setState(() => _snap = !_snap);
        await store.db.set('board_snap', _snap ? 'on' : 'off');
      case 'dots':
        setState(() => _dots = !_dots);
        await store.db.set('board_dots', _dots ? 'on' : 'off');
      case 'trash':
        final board = _board;
        if (board == null) return;
        await session.save();
        _leaving = true;
        if (!mounted) return;
        await trashBoard(context, store, board);
        if (mounted) Navigator.pop(context);
    }
  }

  Look _looks(BuildContext context) => (ink: BoardInk.of(context), info: (e) => cardInfo(store, e.ref), picture: (src) => _pictures[src]);

  Widget _action(IconData icon, String name, VoidCallback? onTap, {bool on = false, String? word}) {
    final scheme = Theme.of(context).colorScheme, color = on || word != null ? scheme.primary : scheme.onSurface;
    return Tooltip(
      message: name,
      child: InkWell(
        onTap: onTap, customBorder: leafShape(20, tight: 7),
        child: Padding(padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 13), child: Row(children: [Icon(icon, size: 22, color: onTap == null ? scheme.outline : color, semanticLabel: word == null ? name : null), if (word != null) Padding(padding: const EdgeInsets.only(left: 7), child: Text(word, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: color)))])),
      ),
    );
  }

  Widget _selection() {
    final chosen = _chosen, only = chosen.length == 1 ? chosen[0] : null, grouped = chosen.length > 1 && chosen.every((e) => e.group != null && e.group == chosen[0].group);
    return Strip([
      if (only?.type == 'card') _action(Icons.open_in_new_rounded, 'Open', () => openCard(context, store, only!.ref), word: 'Open'),
      if (only != null && only.hasText) _action(Icons.title_rounded, 'Write', () => _write(only)),
      if (only?.type != 'card' && only?.type != 'image') _action(Icons.palette_outlined, 'Look', () => setState(() => _look = !_look), on: _look),
      if (only != null && only.isBox && only.text.trim().isNotEmpty) _action(Icons.add_task_rounded, 'Make it a task', () => _makeTask(only)),
      _action(Icons.copy_rounded, 'Duplicate', _copy),
      if (chosen.length > 1) _action(grouped ? Icons.layers_clear_outlined : Icons.join_full_rounded, grouped ? 'Ungroup' : 'Group', () { final id = grouped ? null : _id(); _update((e) => e.but({'group': id})); }),
      _action(Icons.flip_to_front_rounded, 'Bring to front', () => _order(front: true)),
      _action(Icons.flip_to_back_rounded, 'Send to back', () => _order(front: false)),
      _action(Icons.delete_outline_rounded, 'Erase', _remove),
    ]);
  }

  Widget _toolButton(Tool t, {VoidCallback? onTap, bool? on, String? name}) {
    final scheme = Theme.of(context).colorScheme, here = on ?? tool == t;
    return Expanded(
      child: Semantics(
        button: true, selected: here, label: name ?? t.word, excludeSemantics: true, onTap: onTap ?? () => _use(t),
        child: Tooltip(
          message: name ?? t.word,
          child: InkResponse(
            key: ValueKey('tool-${name ?? t.name}'), onTap: onTap ?? () => _use(t), radius: 30,
            child: SizedBox(height: 60, child: Center(child: AnimatedContainer(
              duration: const Duration(milliseconds: 140), width: 44, height: 44, alignment: Alignment.center, decoration: BoxDecoration(color: here ? scheme.primary : scheme.primary.withValues(alpha: 0), borderRadius: leaf(22, 7)),
              child: ToolIcon(t, color: here ? scheme.onPrimary : scheme.onSurface),
            ))),
          ),
        ),
      ),
    );
  }

  Widget _tools() {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      decoration: BoxDecoration(color: scheme.surface, border: Border(top: BorderSide(color: scheme.outlineVariant))),
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: SafeArea(
        top: false,
        child: Center(heightFactor: 1, child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 560), child: Row(children: [
          _toolButton(Tool.select), _toolButton(Tool.pen), _toolButton(Tool.eraser),
          _toolButton(tool.isShape ? tool : Tool.rectangle, name: 'Shapes', on: tool.isShape || _shapes, onTap: () => setState(() { _shapes = !_shapes; _look = false; })),
          _toolButton(Tool.text), _toolButton(Tool.sticky),
          Expanded(child: Center(child: Tooltip(message: 'Add', child: Material(color: scheme.primaryContainer, shape: leafShape(22, tight: 7), clipBehavior: Clip.antiAlias, child: InkWell(key: const ValueKey('board-add'), onTap: _add, child: SizedBox.square(dimension: 44, child: Icon(Icons.add_rounded, size: 28, color: scheme.primary, semanticLabel: 'Add'))))))),
        ]))),
      ),
    );
  }

  Widget _editor() {
    final e = session[_editing];
    if (e == null) return const SizedBox();
    final c = camera.value, free = e.type == 'text', r = c.rectToScreen(e.bounds), color = BoardInk.of(context).stroke(e.stroke);
    final inset = e.type == 'ellipse' ? r.width * .15 : e.type == 'diamond' ? r.width * .25 : 12 * c.zoom;
    final field = TextField(
      controller: _text, focusNode: _focus, maxLines: null, onChanged: _typed, textAlign: free ? TextAlign.start : TextAlign.center, textCapitalization: TextCapitalization.sentences, keyboardType: TextInputType.multiline, cursorColor: color, scrollPhysics: const NeverScrollableScrollPhysics(), inputFormatters: [LengthLimitingTextInputFormatter(10000)],
      style: hand(e.size * c.zoom, color).copyWith(height: lineHeight), decoration: const InputDecoration(filled: false, isCollapsed: true, border: InputBorder.none, enabledBorder: InputBorder.none, focusedBorder: InputBorder.none, contentPadding: EdgeInsets.zero),
    );
    final box = free ? Rect.fromLTWH(r.left, r.top, max(r.width + e.size * 2 * c.zoom, 90), r.height + 4) : e.isLine ? Rect.fromCenter(center: r.center, width: 200, height: max(1, e.text.split('\n').length) * e.size * lineHeight * c.zoom + 4) : Rect.fromLTWH(r.left + inset, r.top, max(r.width - inset * 2, 40), r.height);
    return Positioned.fromRect(rect: box, child: MediaQuery.withNoTextScaling(child: free ? field : Center(child: field)));
  }

  Widget _empty() {
    final scheme = Theme.of(context).colorScheme;
    return IgnorePointer(
      child: Center(
        child: SingleChildScrollView(
          physics: const NeverScrollableScrollPhysics(), padding: const EdgeInsets.symmetric(horizontal: 36),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Bird.onPage(context, BirdPose.hover, width: 150),
            const SizedBox(height: 14),
            Text('Draw something', style: hand(32, scheme.onSurface)),
            const SizedBox(height: 6),
            Text('Hold still at the end of a circle or a box, and it becomes a clean one.\nTwo fingers move and zoom. Tap with two to undo.', textAlign: TextAlign.center, style: TextStyle(fontSize: 16, height: 1.4, color: scheme.onSurfaceVariant)),
          ]),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context), scheme = theme.colorScheme, ink = BoardInk.of(context), board = _board, look = _looks(context), chosen = _chosen, editing = _editing != null;
    final styled = chosen.isNotEmpty ? chosen.first : null;
    double number(String key, double? own) => own ?? (_style[key] as num).toDouble();
    if (session.loaded && (session.gone || board == null) && !_leaving) {
      return Scaffold(appBar: AppBar(), body: const EmptyState(BirdPose.perch, 'This board is gone', 'It was deleted somewhere else. You can restore it from the trash on the web.'));
    }
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (done, _) {
        if (done) return;
        if (!editing && selected.isNotEmpty) return _select({});
        _leave();
      },
      child: Scaffold(
        backgroundColor: ink.page,
        appBar: AppBar(
          leading: IconButton(tooltip: 'Back', icon: const Icon(Icons.arrow_back_rounded), onPressed: () { if (editing) _wrote(); _leave(); }), titleSpacing: 0, shape: Border(bottom: BorderSide(color: scheme.outlineVariant)),
          title: InkWell(
            onTap: _rename,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(board == null || board.title.isEmpty ? 'Untitled board' : board.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 20, letterSpacing: -.4, color: board?.title.isEmpty ?? true ? scheme.onSurfaceVariant : null)),
                if (store.state == SyncState.offline || store.state == SyncState.signedOut) Text('Kept on this phone, sent later', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, letterSpacing: 0, fontWeight: FontWeight.w400, color: scheme.onSurfaceVariant)),
              ]),
            ),
          ),
          actions: editing
              ? [TextButton(onPressed: _wrote, child: const Text('Done')), const SizedBox(width: 8)]
              : [
                  IconButton(tooltip: 'Undo', icon: const Icon(Icons.undo_rounded), onPressed: session.canUndo ? session.undo : null),
                  IconButton(tooltip: 'Redo', icon: const Icon(Icons.redo_rounded), onPressed: session.canRedo ? session.redo : null),
                  PopupMenuButton<String>(
                    tooltip: 'More', onSelected: _menu, shape: leafShape(22, tight: 7), color: scheme.surfaceContainerHigh,
                    itemBuilder: (_) => [
                      const PopupMenuItem(value: 'all', child: Text('Show everything')),
                      const PopupMenuItem(value: 'share', child: Text('Share as picture')),
                      const PopupMenuItem(value: 'name', child: Text('Rename')),
                      CheckedPopupMenuItem(value: 'snap', checked: _snap, child: const Text('Line things up')),
                      CheckedPopupMenuItem(value: 'dots', checked: _dots, child: const Text('Dots')),
                      const PopupMenuItem(value: 'trash', child: Text('Move to trash')),
                    ],
                  ),
                ],
        ),
        body: Column(children: [
          Expanded(
            child: LayoutBuilder(builder: (context, box) {
              if (box.biggest != _area) {
                final old = _area;
                _area = box.biggest;
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (!mounted) return;
                  if (!_placed) return _place();
                  // The keyboard came, or the phone was turned.
                  editing ? _showWriting() : old.width != _area.width && _before == null ? camera.value = camera.value.moved(_area.center(Offset.zero) - old.center(Offset.zero)) : null;
                });
              }
              return Stack(fit: StackFit.expand, clipBehavior: Clip.hardEdge, children: [
                Semantics(
                  label: 'Drawing area. ${boardText(session.elements)}',
                  child: Listener(
                    key: const ValueKey('board-area'), behavior: HitTestBehavior.opaque, onPointerDown: _down, onPointerMove: _move, onPointerUp: _up, onPointerCancel: _lost,
                    child: Stack(fit: StackFit.expand, children: [
                      RepaintBoundary(child: CustomPaint(painter: BoardPainter(elements: () => session.elements, camera: (_) => camera.value, look: look, dots: () => _dots, writing: () => _editing, repaint: Listenable.merge([camera, session, _pictures])))),
                      RepaintBoundary(child: CustomPaint(painter: _OverPainter(this, look, scheme.primary, Listenable.merge([camera, _over, session])))),
                    ]),
                  ),
                ),
                if (session.loaded && session.elements.isEmpty && !editing) ListenableBuilder(listenable: _over, builder: (_, _) => _draft == null ? _empty() : const SizedBox()),
                if (editing) ListenableBuilder(listenable: camera, builder: (_, _) => Stack(children: [_editor()])),
                if (_news != null)
                  Align(alignment: Alignment.topCenter, child: Padding(padding: const EdgeInsets.all(12), child: FilledButton.icon(icon: const Icon(Icons.auto_awesome_rounded, size: 20), label: const Text('Something new was drawn'), onPressed: () { _flyTo(Camera.fit(_news!.inflate(60), Offset.zero & _area)); setState(() => _news = null); }))),
                if (!editing)
                  Align(
                    alignment: Alignment.bottomCenter,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(10, 0, 10, 10),
                      child: SingleChildScrollView(reverse: true, child: Column(mainAxisSize: MainAxisSize.min, children: [
                        if (_look && (chosen.isNotEmpty || tool != Tool.select && tool != Tool.eraser))
                          Padding(padding: const EdgeInsets.only(bottom: 8), child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 480), child: LookPanel(
                            stroke: styled?.stroke ?? _style['stroke'] as String, fill: styled != null ? styled.fill : _style['fill'] as String?, width: number('width', styled?.width), rough: number('rough', styled?.rough), size: number('size', chosen.where((e) => e.hasText).firstOrNull?.size),
                            fills: chosen.isEmpty ? tool.isShape && !tool.isLine || tool == Tool.sticky : chosen.any((e) => e.isShape), writes: chosen.isEmpty ? tool != Tool.pen : chosen.any((e) => e.hasText), onPick: _restyle))),
                        if (_shapes) Strip([for (final t in shapeTools) Tooltip(message: t.word, child: InkWell(key: ValueKey('shape-${t.name}'), onTap: () => _use(t), customBorder: leafShape(20, tight: 7), child: Padding(padding: const EdgeInsets.all(12), child: ToolIcon(t, color: tool == t ? scheme.primary : scheme.onSurface))))])
                        else if (chosen.isNotEmpty) _selection()
                        else if (tool != Tool.select && tool != Tool.eraser) Align(alignment: Alignment.centerLeft, child: Strip([_action(Icons.palette_outlined, 'Look', () => setState(() => _look = !_look), on: _look), Padding(padding: const EdgeInsets.only(right: 12), child: Container(width: 22, height: 22, decoration: BoxDecoration(color: ink.stroke(_style['stroke'] as String), borderRadius: leaf(11, 4))))])),
                      ])),
                    ),
                  ),
              ]);
            }),
          ),
          if (!editing) _tools(),
        ]),
      ),
    );
  }
}

class _Tick extends ChangeNotifier {
  void tick() => notifyListeners();
}

/// What is not part of the board: the frame, buds, guides and the stroke under the finger.
class _OverPainter extends CustomPainter {
  _OverPainter(this.s, this.look, this.color, Listenable repaint) : super(repaint: repaint);
  final BoardScreenState s;
  final Look look;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final c = s.camera.value, line = Paint()..style = PaintingStyle.stroke..strokeWidth = 1.6..color = color, page = Paint()..color = look.ink.page, solid = Paint()..color = color;
    canvas.clipRect(Offset.zero & size);
    void knob(Offset at, double r) => canvas..drawCircle(at, r, page)..drawCircle(at, r, line);
    if (s._draft case final e?) {
      canvas
        ..save()
        ..translate(c.offset.dx, c.offset.dy)
        ..scale(c.zoom);
      paintElement(canvas, e, look, zoom: c.zoom);
      canvas.restore();
    }
    if (s.session[s._holds] case final e?) {
      final r = RRect.fromRectAndRadius(c.rectToScreen(e.bounds).inflate(7), const Radius.circular(10));
      canvas..drawRRect(r, Paint()..color = color.withValues(alpha: .1))..drawRRect(r, line);
    }
    if (s._guides case final g?) {
      final guide = Paint()..color = look.ink.stroke('pink')..strokeWidth = 1.2;
      if (g.x != null) canvas.drawLine(Offset(g.x! * c.zoom + c.offset.dx, 0), Offset(g.x! * c.zoom + c.offset.dx, size.height), guide);
      if (g.y != null) canvas.drawLine(Offset(0, g.y! * c.zoom + c.offset.dy), Offset(size.width, g.y! * c.zoom + c.offset.dy), guide);
    }
    if (s._marquee case final m?) canvas..drawRect(c.rectToScreen(m), Paint()..color = color.withValues(alpha: .1))..drawRect(c.rectToScreen(m), line);
    final chosen = s._chosen, frame = s._frame;
    if (frame == null || s._editing != null || s.tool != Tool.select) return;
    if (chosen.length == 1 && chosen[0].isLine) {
      for (final p in chosen[0].points) {
        knob(c.toScreen(p), 8);
      }
      return;
    }
    canvas.drawRRect(RRect.fromRectAndRadius(frame, const Radius.circular(6)), line);
    for (final h in handles.take(4)) {
      knob(handlePoint(frame, h), 7);
    }
    if (s._grower == null || s._do != _Do.nothing) return;
    for (final side in BoardScreenState._sides) {
      final at = s._bud(frame, side), plus = Paint()..color = look.ink.page..strokeWidth = 2..strokeCap = StrokeCap.round;
      canvas..drawCircle(at, 10, solid)..drawLine(at - const Offset(4, 0), at + const Offset(4, 0), plus)..drawLine(at - const Offset(0, 4), at + const Offset(0, 4), plus);
    }
  }

  @override
  bool shouldRepaint(_OverPainter old) => true;
}
