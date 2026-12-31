import 'dart:ffi';
import 'dart:typed_data';
import 'dart:ui' as ui show Size;
import 'dart:ui' hide Size;

// The drawing engine, written in Rust (rust/src). hook/build.dart compiles it.

final class _Numbers extends Struct {
  external Pointer<Double> data;
  @Size()
  external int length;
}

@Native<Pointer<_Numbers> Function(Int32, Double, Double, Double, Int32, Bool)>(symbol: 'muse_shape', isLeaf: true)
external Pointer<_Numbers> _shape(int kind, double w, double h, double rough, int seed, bool filled);
@Native<Pointer<_Numbers> Function(Pointer<Double>, Size, Bool, Double, Double, Int32)>(symbol: 'muse_line', isLeaf: true)
external Pointer<_Numbers> _line(Pointer<Double> points, int count, bool arrow, double width, double rough, int seed);
@Native<Pointer<_Numbers> Function(Pointer<Double>, Size, Double)>(symbol: 'muse_pen', isLeaf: true)
external Pointer<_Numbers> _pen(Pointer<Double> points, int count, double width);
@Native<Pointer<_Numbers> Function(Pointer<Double>, Size, Double)>(symbol: 'muse_simplify', isLeaf: true)
external Pointer<_Numbers> _simplify(Pointer<Double> points, int count, double tolerance);
@Native<Int32 Function(Pointer<Double>, Size)>(symbol: 'muse_guess', isLeaf: true)
external int _guess(Pointer<Double> points, int count);
@Native<Void Function(Pointer<_Numbers>)>(symbol: 'muse_free', isLeaf: true)
external void _free(Pointer<_Numbers> list);

/// Paths to fill or to draw as an outline, back to front.
typedef Drawn = List<({Path path, bool fill})>;

Float64List _flat(List<Offset> points) {
  final out = Float64List(points.length * 2);
  for (var i = 0; i < points.length; i++) {
    out[2 * i] = points[i].dx;
    out[2 * i + 1] = points[i].dy;
  }
  return out;
}

Drawn _paths(Pointer<_Numbers> list) {
  final n = list.ref.data.asTypedList(list.ref.length), out = <({Path path, bool fill})>[];
  var path = Path();
  for (var i = 0; i < n.length;) {
    switch (n[i].toInt()) {
      case 0: path.moveTo(n[i + 1], n[i + 2]); i += 3;
      case 1: path.lineTo(n[i + 1], n[i + 2]); i += 3;
      case 2: path.cubicTo(n[i + 1], n[i + 2], n[i + 3], n[i + 4], n[i + 5], n[i + 6]); i += 7;
      case 3: path.quadraticBezierTo(n[i + 1], n[i + 2], n[i + 3], n[i + 4]); i += 5;
      case 4: path.close(); i++;
      case final start: out.add((path: path = Path(), fill: start == 9)); i++;
    }
  }
  _free(list);
  return out;
}

/// A rectangle, ellipse or diamond with its corner at 0, 0.
Drawn drawShape(String type, ui.Size size, {required double rough, required int seed, required bool filled}) => _paths(_shape(switch (type) { 'ellipse' => 1, 'diamond' => 2, _ => 0 }, size.width, size.height, rough, seed, filled));

Drawn drawLine(List<Offset> points, {required bool arrow, required double width, required double rough, required int seed}) => _paths(_line(_flat(points).address, points.length, arrow, width, rough, seed));

Drawn drawPen(List<Offset> points, double width) => _paths(_pen(_flat(points).address, points.length, width));

/// Drops the points of a stroke that nobody would miss.
List<Offset> simplify(List<Offset> points, double tolerance) {
  final list = _simplify(_flat(points).address, points.length, tolerance), n = list.ref.data.asTypedList(list.ref.length);
  final out = [for (var i = 0; i < n.length; i += 2) Offset(n[i], n[i + 1])];
  _free(list);
  return out;
}

/// What a hand-drawn stroke was meant to be, or null when it is just a drawing.
String? guessShape(List<Offset> points) => const [null, 'line', 'rectangle', 'ellipse', 'diamond'][_guess(_flat(points).address, points.length)];
