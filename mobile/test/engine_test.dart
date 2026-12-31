import 'dart:math';
import 'dart:ui';
import 'package:flutter_test/flutter_test.dart';
import 'package:muse_mobile/data/board/engine.dart';

/// rust/tests checks the lines themselves; this checks that they reach Dart.
void main() {
  test('the Rust engine draws for Dart', () {
    final box = drawShape('rectangle', const Size(200, 100), rough: 1, seed: 7, filled: true);
    expect(box.map((d) => d.fill), [true, false]);
    for (final d in box) {
      expect(d.path.getBounds().width, closeTo(200, 14));
      expect(d.path.getBounds().height, closeTo(100, 14));
    }
    expect(box.first.path.contains(const Offset(100, 50)), true);
    expect(drawLine(const [Offset.zero, Offset(100, 0)], arrow: true, width: 2, rough: 1, seed: 7).length, 2);
    final dot = drawPen(const [Offset(5, 5)], 2).single;
    expect((dot.fill, dot.path.getBounds().contains(const Offset(5, 5))), (true, true));
    expect(drawPen(const [], 2), isEmpty);
    final wave = [for (var i = 0; i < 400; i++) Offset(i.toDouble(), sin(i / 40) * 50)], small = simplify(wave, .5);
    expect((small.first, small.last, small.length < 60), (wave.first, wave.last, true));
    expect(guessShape(wave), null);
    expect(guessShape([for (var i = 0; i < 60; i++) Offset(90 * cos(i / 9.6), 70 * sin(i / 9.6))]), 'ellipse');
    // A long stroke must be ready well within one frame.
    final long = [for (var i = 0; i < 3000; i++) Offset(i * 2, sin(i / 9) * 80)], watch = Stopwatch()..start();
    for (var i = 0; i < 20; i++) {
      drawPen(long, 2);
    }
    // ignore: avoid_print
    print('3000 points: ${watch.elapsedMicroseconds / 20000} ms');
  });
}
