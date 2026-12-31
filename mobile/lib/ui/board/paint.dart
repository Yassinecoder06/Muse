import 'dart:math';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import '../../data/board/element.dart';
import '../../data/board/engine.dart';
import '../../data/board/geometry.dart';
import '../../data/store.dart';

/// The colours of client/src/components/board/board.css.
class BoardInk {
  const BoardInk._(this.dark, this.page, this.dots, this.card, this.soft, this._stroke, this._fill, this._kind);
  final bool dark;
  final Color page, dots, card, soft;
  final List<int> _stroke, _fill;
  final Map<String, int> _kind;

  static const light = BoardInk._(false, Color(0xFFFBFCFB), Color(0xFFCDD6D2), Color(0xFFFFFFFF), Color(0xFF5D6C67), [0x1a2522, 0x6b7773, 0xc92f2f, 0xc55a11, 0xa47700, 0x24804c, 0x0c7a78, 0x2563b8, 0x7048b6, 0xb8336f], [0xc9d1ce, 0xe9edeb, 0xffdad6, 0xffe1c7, 0xfff0a8, 0xd1f1da, 0xc9efec, 0xd5e6fd, 0xe8defb, 0xfcdbe8],
      {'note': 0x0c5a45, 'task': 0x2f6fb5, 'event': 0xa4570c, 'board': 0x7048b6});
  static const night = BoardInk._(true, Color(0xFF131917), Color(0xFF33403B), Color(0xFF1C2321), Color(0xFFA2B7B0), [0xe8eeec, 0x9aa8a3, 0xff8f87, 0xffa968, 0xeccb55, 0x74d498, 0x5fd2cc, 0x86b6fb, 0xbfa1f5, 0xf994bd], [0x46524e, 0x2b3532, 0x562724, 0x553318, 0x4d4113, 0x1d4a2e, 0x154846, 0x1e3c66, 0x3d2d63, 0x552740],
      {'note': 0x58c79c, 'task': 0x7fb4ea, 'event': 0xe5a663, 'board': 0xb99bee});
  static BoardInk of(BuildContext context) => Theme.of(context).brightness == Brightness.dark ? night : light;

  static Color _pick(String name, List<int> from) => Color(0xFF000000 | (name.startsWith('#') ? int.tryParse(name.substring(1), radix: 16) ?? 0 : from[max(0, boardColors.indexOf(name))]));
  Color stroke(String name) => _pick(name, _stroke);
  Color fill(String name) => _pick(name, _fill);
  Color kind(String kind) => Color(0xFF000000 | (_kind[kind] ?? _kind['note']!));
}

// --------------------------------------------------------------------- Text

const lineHeight = 1.25, _pad = 12.0;
TextStyle hand(double size, [Color? color]) => TextStyle(fontFamily: 'Patrick Hand', fontSize: size, color: color, letterSpacing: 0, fontWeight: FontWeight.w400);

final _widths = <(String, double), double>{};
double textWidth(String text, double size) {
  if (_widths.length > 4000) _widths.clear();
  return _widths[(text, size)] ??= () {
    final p = TextPainter(text: TextSpan(text: text, style: hand(size)), textDirection: TextDirection.ltr)..layout();
    final width = p.width;
    p.dispose();
    return width;
  }();
}

/// Ellipses and diamonds only have their middle to write in.
double _room(String type) => switch (type) { 'ellipse' => .7, 'diamond' => .5, _ => 1 };
double roomFor(El e) => e.isShape ? max(e.bounds.width * _room(e.type) - _pad * 2, e.size) : double.infinity;

List<String> wrapped(String text, double size, double room) {
  if (room == double.infinity) return text.split('\n');
  final lines = <String>[];
  for (final paragraph in text.split('\n')) {
    var line = '';
    for (var word in paragraph.split(' ')) {
      if (line.isNotEmpty && textWidth('$line $word', size) > room) {
        lines.add(line);
        line = '';
      }
      // A word wider than the shape is cut, between whole characters.
      while (line.isEmpty && word.characters.length > 1 && textWidth(word, size) > room) {
        final all = word.characters;
        var end = all.length - 1;
        while (end > 1 && textWidth('${all.take(end)}', size) > room) {
          end--;
        }
        lines.add('${all.take(end)}');
        word = '${all.skip(end)}';
      }
      line = line.isEmpty ? word : '$line $word';
    }
    lines.add(line);
  }
  return lines;
}

/// The element with room for its text: a text takes its exact size, a shape only grows.
El fitText(El e) {
  if (!e.isBox || !e.hasText) return e;
  final lines = wrapped(e.text, e.size, roomFor(e)), high = lines.length * e.size * lineHeight, r = e.bounds;
  if (e.type == 'text') return e.at(r.topLeft & Size(max(8, lines.map((l) => textWidth(l, e.size)).reduce(max)).ceilToDouble(), high.ceilToDouble()));
  final needed = ((high + _pad) / _room(e.type)).ceilToDouble();
  return e.text.isNotEmpty && needed > r.height ? e.at(r.topLeft & Size(r.width, needed)) : e;
}

List<String> _cut(String text, double size, double room, int rows) {
  final lines = wrapped(text, size, room);
  if (lines.length <= rows) return lines;
  var last = lines[rows - 1];
  while (last.isNotEmpty && textWidth('$last…', size) > room) {
    last = '${last.characters.skipLast(1)}';
  }
  return [...lines.take(rows - 1), '$last…'];
}

void _write(Canvas canvas, List<String> lines, Offset at, double size, Color color, {bool centered = false, Color? halo, bool struck = false}) {
  for (final (i, line) in lines.indexed) {
    if (line.trim().isEmpty) continue;
    for (final behind in [if (halo != null) true, false]) {
      final style = hand(size, behind ? null : color).copyWith(decoration: struck ? TextDecoration.lineThrough : null, decorationColor: color, foreground: behind ? (Paint()..style = PaintingStyle.stroke..strokeWidth = 6..strokeJoin = StrokeJoin.round..color = halo!) : null);
      final p = TextPainter(text: TextSpan(text: line, style: style), textDirection: TextDirection.ltr)..layout();
      p.paint(canvas, Offset(at.dx - (centered ? p.width / 2 : 0), at.dy + (i + .76) * size * lineHeight - p.computeDistanceToActualBaseline(TextBaseline.alphabetic)));
      p.dispose();
    }
  }
}

// ------------------------------------------------------------------- Pictures

/// What a card shows: the note, task, event or board as it is now.
typedef CardInfo = ({String title, String label, IconData icon, bool done});

/// The pictures on boards, decoded once.
class Pictures extends ChangeNotifier {
  Pictures(this.store);
  final Store store;
  final _images = <String, ui.Image?>{};
  bool _closed = false;

  ui.Image? operator [](String src) {
    if (!_images.containsKey(src)) {
      _images[src] = null;
      _load(src);
    }
    return _images[src];
  }

  Future<ui.Image?> _load(String src) async {
    try {
      final bytes = await store.picture(src);
      if (bytes == null) {
        // No connection. Ask again when something is drawn after a while.
        Future.delayed(const Duration(seconds: 10), () => _images[src] == null ? _images.remove(src) : null);
        return null;
      }
      final codec = await ui.instantiateImageCodec(bytes), image = (await codec.getNextFrame()).image;
      codec.dispose();
      if (_closed) {
        image.dispose();
        return null;
      }
      _images[src] = image;
      notifyListeners();
      return image;
    } catch (_) {
      return null; // not a picture this phone can show
    }
  }

  /// Before a board is shared, everything on it must be there.
  Future<void> loadAll(Iterable<String> all) async {
    for (final src in all.toSet()) {
      if (_images[src] == null) await _load(src);
    }
  }

  @override
  void dispose() {
    _closed = true;
    for (final image in _images.values) {
      image?.dispose();
    }
    super.dispose();
  }
}

// -------------------------------------------------------------------- Drawing

final _lines = Expando<Drawn>();
final _shapes = <(String, Size, double, int, bool), Drawn>{};

/// The strokes of an element. Moving a shape does not draw it anew.
Drawn _strokes(El e) {
  if (e.isShape) {
    if (_shapes.length > 3000) _shapes.clear();
    return _shapes[(e.type, e.bounds.size, e.rough, e.seed, e.fill != null)] ??= drawShape(e.type, e.bounds.size, rough: e.rough, seed: e.seed, filled: e.fill != null);
  }
  return _lines[e] ??= e.isLine ? drawLine(e.points, arrow: e.type == 'arrow', width: e.width, rough: e.rough, seed: e.seed) : e.type == 'freehand' ? drawPen(e.points, e.width) : const [];
}

typedef Look = ({BoardInk ink, CardInfo? Function(El e) info, ui.Image? Function(String src) picture});

void paintElement(Canvas canvas, El e, Look look, {double zoom = 1, bool writing = false}) {
  final ink = look.ink, r = e.bounds, color = ink.stroke(e.stroke);
  canvas.save();
  if (e.isBox) canvas.translate(r.left, r.top);
  for (final (:path, :fill) in _strokes(e)) {
    canvas.drawPath(path, fill ? (Paint()..color = e.type == 'freehand' ? color : ink.fill(e.fill!)) : (Paint()..style = PaintingStyle.stroke..strokeWidth = e.width..strokeCap = StrokeCap.round..strokeJoin = StrokeJoin.round..color = color));
  }
  if (e.type == 'image') _paintPicture(canvas, r.size, look.picture(e.src), ink);
  if (e.type == 'card') _paintCard(canvas, r.size, e.ref.$1, look.info(e), ink, zoom);
  if (e.hasText && e.text.isNotEmpty && !writing && e.size * zoom > 2.5) {
    if (e.isLine) {
      final lines = e.text.split('\n'), last = e.points.length - 1, at = last ~/ 2, mid = last.isOdd ? (e.points[at] + e.points[at + 1]) / 2 : e.points[at];
      _write(canvas, lines, mid - Offset(0, lines.length * e.size * lineHeight / 2), e.size, color, centered: true, halo: ink.page);
    } else {
      final lines = wrapped(e.text, e.size, roomFor(e));
      e.type == 'text' ? _write(canvas, lines, Offset.zero, e.size, color) : _write(canvas, lines, Offset(r.width / 2, (r.height - lines.length * e.size * lineHeight) / 2), e.size, color, centered: true);
    }
  }
  canvas.restore();
}

void _paintPicture(Canvas canvas, Size size, ui.Image? image, BoardInk ink) {
  final to = Offset.zero & size;
  if (image != null) {
    canvas.drawImageRect(image, Offset.zero & Size(image.width.toDouble(), image.height.toDouble()), to, Paint()..filterQuality = FilterQuality.medium);
  } else {
    canvas.drawRRect(RRect.fromRectAndRadius(to, const Radius.circular(10)), Paint()..color = ink.fill('gray'));
  }
}

void _paintCard(Canvas canvas, Size size, String kind, CardInfo? info, BoardInk ink, double zoom) {
  final box = RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(10)), color = ink.kind(kind);
  canvas
    ..drawRRect(box, Paint()..color = ink.card)
    ..drawRRect(box, Paint()..style = PaintingStyle.stroke..strokeWidth = 1.5..color = color);
  if (info == null || zoom < .12) return;
  final icon = TextPainter(text: TextSpan(text: String.fromCharCode(info.icon.codePoint), style: TextStyle(fontFamily: info.icon.fontFamily, fontSize: 20, color: color)), textDirection: TextDirection.ltr)..layout();
  icon.paint(canvas, const Offset(11, 11));
  icon.dispose();
  const text = 19.0;
  _write(canvas, _cut(info.title, text, max(size.width - 54, 20), max(1, (size.height - 44) ~/ (text * lineHeight))), const Offset(40, 8), text, ink.stroke('ink').withValues(alpha: info.done ? .55 : 1), struck: info.done);
  _write(canvas, _cut(info.label, 14, max(size.width - 26, 20), 1), Offset(13, size.height - 27), 14, ink.soft);
}

/// How far the drawing of an element reaches beyond its bounds.
Rect reachOf(El e) => e.bounds.inflate(e.isLine ? 24 + e.width * 3 + (e.text.isEmpty ? 0 : textWidth(e.text, e.size) / 2) : 8 + e.width * 2);

/// The board itself. Draws only what is in view.
class BoardPainter extends CustomPainter {
  BoardPainter({required this.elements, required this.camera, required this.look, this.dots, this.writing, super.repaint});
  final List<El> Function() elements;
  final Camera Function(Size size) camera;
  final Look look;
  final bool Function()? dots;
  final String? Function()? writing;

  @override
  void paint(Canvas canvas, Size size) {
    final c = camera(size), view = c.view(size), without = writing?.call();
    canvas.clipRect(Offset.zero & size);
    if (dots?.call() ?? false) _paintDots(canvas, size, c);
    canvas
      ..translate(c.offset.dx, c.offset.dy)
      ..scale(c.zoom);
    for (final e in elements()) {
      if (e.bounds.longestSide * c.zoom < .7 && e.type != 'freehand' || !reachOf(e).overlaps(view)) continue;
      paintElement(canvas, e, look, zoom: c.zoom, writing: e.id == without);
    }
  }

  void _paintDots(Canvas canvas, Size size, Camera c) {
    final step = grid * c.zoom * (c.zoom < .5 ? 5 : 1);
    if (step < 6) return;
    final points = <Offset>[for (var x = c.offset.dx % step; x < size.width; x += step) for (var y = c.offset.dy % step; y < size.height; y += step) Offset(x, y)];
    canvas.drawPoints(ui.PointMode.points, points, Paint()..color = look.ink.dots..strokeWidth = 2.2..strokeCap = StrokeCap.round);
  }

  @override
  bool shouldRepaint(BoardPainter old) => true;
}

/// The whole board as a PNG, to share.
Future<ui.Image> boardImage(List<El> elements, Look look) async {
  final area = elements.map(reachOf).reduce(join).inflate(20), scale = min(2.0, 4096 / area.longestSide), recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder)..scale(scale)..translate(-area.left, -area.top)..drawRect(area, Paint()..color = look.ink.page);
  for (final e in elements) {
    paintElement(canvas, e, look);
  }
  final picture = recorder.endRecording();
  try {
    return await picture.toImage((area.width * scale).ceil(), (area.height * scale).ceil());
  } finally {
    picture.dispose();
  }
}
