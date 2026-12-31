import 'dart:math';
import 'dart:ui';
import 'element.dart';

// The same rules as client/src/services/board/geometry.ts, so a board behaves
// alike on both. Partly from drafftink-core (MIT OR Apache-2.0), see
// THIRD_PARTY_NOTICES.md.

/// Screen = world × zoom + offset.
class Camera {
  const Camera(this.offset, this.zoom);
  final Offset offset;
  final double zoom;
  static const minZoom = .1, maxZoom = 10.0;

  Offset toWorld(Offset p) => (p - offset) / zoom;
  Offset toScreen(Offset p) => p * zoom + offset;
  Rect rectToScreen(Rect r) => Rect.fromPoints(toScreen(r.topLeft), toScreen(r.bottomRight));
  Rect view(Size size) => Rect.fromPoints(toWorld(Offset.zero), toWorld(size.bottomRight(Offset.zero)));
  Camera moved(Offset by) => Camera(offset + by, zoom);

  /// Zooms while the given point of the screen stays where it is.
  Camera zoomAt(Offset at, double factor) {
    final z = (zoom * factor).clamp(minZoom, maxZoom);
    return Camera(at - toWorld(at) * z, z);
  }

  static Camera fit(Rect? area, Rect view, {double padding = 28, double minZoom = Camera.minZoom, double maxZoom = 1.25}) {
    if (area == null) return Camera(view.center, 1);
    final z = min(max(view.width - padding * 2, 1) / max(area.width, 1), max(view.height - padding * 2, 1) / max(area.height, 1)).clamp(minZoom, maxZoom).toDouble();
    return Camera(view.center - area.center * z, z);
  }

  static Camera lerp(Camera a, Camera b, double t) => Camera(Offset.lerp(a.offset, b.offset, t)!, a.zoom + (b.zoom - a.zoom) * t);
}

Rect? boundsOf(Iterable<El> elements) => elements.isEmpty ? null : elements.map((e) => e.bounds).reduce(join);

/// Like Rect.expandToInclude, which would drop nothing but is not kind to empty boxes.
Rect join(Rect a, Rect b) => Rect.fromLTRB(min(a.left, b.left), min(a.top, b.top), max(a.right, b.right), max(a.bottom, b.bottom));
bool insideOf(Rect inner, Rect outer) => inner.left >= outer.left && inner.top >= outer.top && inner.right <= outer.right && inner.bottom <= outer.bottom;

// ----------------------------------------------------------------- Snapping

const grid = 20.0;
Offset snapToGrid(Offset p) => Offset((p.dx / grid).round() * grid, (p.dy / grid).round() * grid);

/// The end of a line, turned to the nearest 15° when it is within [near] of it.
Offset snapAngle(Offset start, Offset end, {double near = 180}) {
  final d = end - start;
  if (d.distance < .001) return end;
  final step = (d.direction * 180 / pi / 15).round() * 15.0;
  return (d.direction * 180 / pi - step).abs() > near ? end : start + Offset.fromDirection(step * pi / 180, d.distance);
}

typedef Snap = ({Offset by, double? x, double? y});

/// Lines up the edges and middle of a moving box with those of others; each axis on its own.
Snap snapBox(Rect moving, Iterable<Rect> others, double reach) {
  (double, double)? axis(List<double> mine, Iterable<List<double>> lines) {
    (double, double)? best;
    for (final other in lines) {
      for (final at in other) {
        for (final m in mine) {
          if ((at - m).abs() < min(reach, best?.$1.abs() ?? double.infinity)) best = (at - m, at);
        }
      }
    }
    return best;
  }

  List<double> xs(Rect r) => [r.left, r.center.dx, r.right];
  List<double> ys(Rect r) => [r.top, r.center.dy, r.bottom];
  final x = axis(xs(moving), others.map(xs)), y = axis(ys(moving), others.map(ys));
  return (by: Offset(x?.$1 ?? 0, y?.$1 ?? 0), x: x?.$2, y: y?.$2);
}

// ---------------------------------------------------------------- Hit tests

double distanceToSegment(Offset p, Offset a, Offset b) {
  final v = b - a, length = v.distanceSquared, t = length == 0 ? 0.0 : (((p.dx - a.dx) * v.dx + (p.dy - a.dy) * v.dy) / length).clamp(0.0, 1.0);
  return (p - a - v * t).distance;
}

bool _insideShape(El e, Offset p, double tolerance) {
  final a = e.bounds.width / 2 + tolerance, b = e.bounds.height / 2 + tolerance;
  if (a <= 0 || b <= 0) return false;
  final dx = (p.dx - e.bounds.center.dx).abs() / a, dy = (p.dy - e.bounds.center.dy).abs() / b;
  return switch (e.type) { 'ellipse' => dx * dx + dy * dy <= 1, 'diamond' => dx + dy <= 1, _ => dx <= 1 && dy <= 1 };
}

bool hits(El e, Offset p, double tolerance) {
  if (e.isBox) {
    if (!_insideShape(e, p, tolerance)) return false;
    // An empty outline lets you touch what lies behind it.
    return !(e.isShape && e.fill == null && e.text.isEmpty) || !_insideShape(e, p, -tolerance - e.width);
  }
  final reach = tolerance + e.width / 2, points = e.points;
  if (!e.bounds.inflate(reach).contains(p)) return false;
  if (points.length == 1) return (p - points[0]).distance <= reach;
  for (var i = 1; i < points.length; i++) {
    if (distanceToSegment(p, points[i - 1], points[i]) <= reach) return true;
  }
  return false;
}

/// The front element under the point.
El? elementAt(List<El> elements, Offset p, double tolerance) => elements.reversed.where((e) => hits(e, p, tolerance)).firstOrNull;

/// The box an arrow drawn to this point should hold on to.
El? boxAt(List<El> elements, Offset p, double tolerance, {String? not}) => elements.reversed.where((e) => e.isBox && e.id != not && _insideShape(e, p, tolerance)).firstOrNull;

// ------------------------------------------------------------------ Changing

El moveBy(El e, Offset by) => e.isBox ? e.at(e.bounds.shift(by)) : e.through([for (final p in e.points) p + by]);

/// The corners and sides of a selection, as -1, 0 or 1 on each axis.
const handles = [Offset(-1, -1), Offset(1, -1), Offset(1, 1), Offset(-1, 1), Offset(0, -1), Offset(1, 0), Offset(0, 1), Offset(-1, 0)];
Offset handlePoint(Rect r, Offset handle) => r.center + Offset(handle.dx * r.width / 2, handle.dy * r.height / 2);

/// The box after pulling a handle to a point. It may flip over; [keep] holds its proportions.
Rect pullHandle(Rect box, Offset handle, Offset p, {required bool keep}) {
  var x0 = box.left, y0 = box.top, x1 = box.right, y1 = box.bottom;
  if (handle.dx < 0) x0 = p.dx;
  if (handle.dx > 0) x1 = p.dx;
  if (handle.dy < 0) y0 = p.dy;
  if (handle.dy > 0) y1 = p.dy;
  if (keep && handle.dx != 0 && handle.dy != 0 && box.width > 0 && box.height > 0) {
    final scale = max((x1 - x0).abs() / box.width, (y1 - y0).abs() / box.height);
    final w = box.width * scale * (x1 < x0 ? -1 : 1), h = box.height * scale * (y1 < y0 ? -1 : 1);
    handle.dx < 0 ? x0 = x1 - w : x1 = x0 + w;
    handle.dy < 0 ? y0 = y1 - h : y1 = y0 + h;
  }
  final r = Rect.fromPoints(Offset(x0, y0), Offset(x1, y1));
  return Rect.fromLTWH(r.left, r.top, max(r.width, 1), max(r.height, 1));
}

/// An element that was in [from], stretched with it to [to].
El stretch(El e, Rect from, Rect to) {
  final sx = from.width > 0 ? to.width / from.width : 1.0, sy = from.height > 0 ? to.height / from.height : 1.0;
  Offset at(Offset p) => Offset(to.left + (p.dx - from.left) * sx, to.top + (p.dy - from.top) * sy);
  if (!e.isBox) return e.through([for (final p in e.points) at(p)]);
  final next = e.at(at(e.bounds.topLeft) & Size(e.bounds.width * sx, e.bounds.height * sy));
  return e.type == 'text' ? next.but({'size': (e.size * sy).clamp(6, 200).toDouble()}) : next;
}

/// Where the line from the middle of a box towards [target] leaves the box.
Offset edgePoint(El e, Offset target, {double gap = 6}) {
  final c = e.bounds.center, d = target - c, distance = d.distance;
  if (distance == 0) return c;
  final a = max(e.bounds.width / 2, .5), b = max(e.bounds.height / 2, .5);
  final t = switch (e.type) {
    'ellipse' => 1 / Offset(d.dx / a, d.dy / b).distance,
    'diamond' => 1 / (d.dx.abs() / a + d.dy.abs() / b),
    _ => min(d.dx == 0 ? double.infinity : a / d.dx.abs(), d.dy == 0 ? double.infinity : b / d.dy.abs()),
  };
  return c + d * min(1, t + gap / distance);
}

/// The lines and arrows that must move because an element they hold on to changed or went away.
List<El> followers(Iterable<El> elements, Set<String> changed) {
  final lines = [
    for (final e in elements)
      if (e.isLine && (e.from != null || e.to != null) && (changed.contains(e.id) || changed.contains(e.from) || changed.contains(e.to))) e
  ];
  if (lines.isEmpty) return const [];
  final boxes = {for (final e in elements) if (e.isBox) e.id: e};
  return [
    for (final e in lines)
      () {
        final from = boxes[e.from], to = boxes[e.to], points = [...e.points], last = points.length - 1;
        if (from != null) points[0] = edgePoint(from, last > 1 ? points[1] : to?.bounds.center ?? points[last]);
        if (to != null) points[last] = edgePoint(to, last > 1 ? points[last - 1] : from?.bounds.center ?? points[0]);
        return e.through(points).but({'from': from == null ? null : e.from, 'to': to == null ? null : e.to});
      }()
  ];
}
