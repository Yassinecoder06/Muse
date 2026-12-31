import 'dart:math';
import 'package:flutter/material.dart';
import '../../data/board/element.dart';
import '../theme.dart';
import 'paint.dart';

enum Tool {
  select('Move'), pen('Pen'), eraser('Eraser'), rectangle('Box'), ellipse('Circle'), diamond('Diamond'), arrow('Arrow'), line('Line'), text('Text'), sticky('Sticky note');
  const Tool(this.word);
  final String word;
  bool get isShape => index >= rectangle.index && index <= line.index;
  bool get isLine => this == arrow || this == line;
  /// The type of the element it makes.
  String get type => this == sticky ? 'rectangle' : name;
}

const shapeTools = [Tool.rectangle, Tool.ellipse, Tool.diamond, Tool.arrow, Tool.line];

class ToolIcon extends StatelessWidget {
  const ToolIcon(this.tool, {super.key, this.color, this.size = 26});
  final Tool tool;
  final Color? color;
  final double size;
  @override
  Widget build(BuildContext context) {
    Widget icon(IconData i) => Icon(i, size: size, color: color);
    return switch (tool) {
      Tool.select => icon(Icons.pan_tool_alt_outlined),
      Tool.pen => icon(Icons.draw_outlined),
      Tool.text => icon(Icons.title_rounded),
      Tool.sticky => icon(Icons.sticky_note_2_outlined),
      Tool.arrow => icon(Icons.north_east_rounded),
      _ => CustomPaint(size: Size.square(size), painter: _IconPainter(tool, color ?? IconTheme.of(context).color ?? Colors.black)),
    };
  }
}

/// The icons that Material does not have.
class _IconPainter extends CustomPainter {
  const _IconPainter(this.tool, this.color);
  final Tool tool;
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()..color = color..style = PaintingStyle.stroke..strokeWidth = size.width / 12..strokeJoin = StrokeJoin.round..strokeCap = StrokeCap.round;
    final r = (Offset.zero & size).deflate(size.width * .15), c = r.center;
    switch (tool) {
      case Tool.rectangle: canvas.drawRRect(RRect.fromRectAndRadius(r.deflate(r.width * .04), Radius.circular(r.width * .15)), p);
      case Tool.ellipse: canvas.drawOval(r, p);
      case Tool.diamond: canvas.drawPath(Path()..addPolygon([r.topCenter, r.centerRight, r.bottomCenter, r.centerLeft], true), p);
      case Tool.line: canvas.drawLine(r.bottomLeft, r.topRight, p);
      default:
        canvas
          ..save()
          ..translate(c.dx, c.dy)
          ..rotate(-pi / 4);
        final body = Rect.fromCenter(center: Offset.zero, width: r.width * 1.05, height: r.height * .56);
        canvas
          ..drawRRect(RRect.fromRectAndRadius(body, Radius.circular(r.width * .1)), p)
          ..drawLine(Offset(-body.width * .1, body.top), Offset(-body.width * .1, body.bottom), p)
          ..restore();
    }
  }

  @override
  bool shouldRepaint(_IconPainter old) => old.color != color || old.tool != tool;
}

/// A floating strip above the tools; it scrolls when the phone is narrow.
class Strip extends StatelessWidget {
  const Strip(this.children, {super.key});
  final List<Widget> children;
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.surface, elevation: 3, shadowColor: Colors.black38, clipBehavior: Clip.antiAlias, shape: leafShape(26, tight: 9, side: BorderSide(color: scheme.outlineVariant)),
      child: SingleChildScrollView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 6), child: Row(mainAxisSize: MainAxisSize.min, children: children)),
    );
  }
}

/// Line, fill, width, hand and text size of what is selected, or of what comes next.
class LookPanel extends StatelessWidget {
  const LookPanel({super.key, required this.stroke, required this.fill, required this.width, required this.rough, required this.size, required this.fills, required this.writes, required this.onPick});
  final String stroke;
  final String? fill;
  final double width, rough, size;
  final bool fills, writes;
  final void Function(Map<String, dynamic> change) onPick;

  @override
  Widget build(BuildContext context) {
    final ink = BoardInk.of(context), scheme = Theme.of(context).colorScheme;
    Widget swatch(String label, String? name, bool on, Color? color, VoidCallback onTap) => Semantics(
          button: true, selected: on, label: '$label: ${name ?? 'none'}', excludeSemantics: true, onTap: onTap,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque, onTap: onTap,
            child: SizedBox.square(dimension: 44, child: Center(child: Container(
              width: 30, height: 30, alignment: Alignment.center,
              decoration: BoxDecoration(color: color, borderRadius: leaf(on ? 15 : 13, 5), border: Border.all(color: on ? scheme.primary : ink.stroke('ink').withValues(alpha: .22), width: on ? 3 : 1)),
              child: color == null ? Icon(Icons.close_rounded, size: 18, color: scheme.onSurfaceVariant) : null,
            ))),
          ),
        );
    Widget row(String label, List<Widget> children) => Row(children: [
          SizedBox(width: 48 * MediaQuery.textScalerOf(context).scale(10) / 10, child: Text(label, style: TextStyle(fontSize: 15, color: scheme.onSurfaceVariant))),
          Expanded(child: SingleChildScrollView(scrollDirection: Axis.horizontal, child: Row(children: children))),
        ]);
    Widget choice(String label, double value, double now, String key, Widget child) => Semantics(
          button: true, selected: value == now, label: label, excludeSemantics: true, onTap: () => onPick({key: value}),
          child: InkWell(
            onTap: () => onPick({key: value}), customBorder: leafShape(18, tight: 6),
            child: Container(width: 56, height: 44, alignment: Alignment.center, decoration: BoxDecoration(color: value == now ? scheme.primaryContainer : null, borderRadius: leaf(18, 6)), child: child),
          ),
        );
    Widget wave(double rough, double width) => CustomPaint(size: const Size(28, 16), painter: _Wave(rough, width, scheme.onSurface));
    return Material(
      color: scheme.surface, elevation: 3, shadowColor: Colors.black38, shape: leafShape(26, tight: 9, side: BorderSide(color: scheme.outlineVariant)),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 6, 10, 8),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          row('Line', [for (final c in boardColors) swatch('Line', c, stroke == c, ink.stroke(c), () => onPick({'stroke': c}))]),
          if (fills) row('Fill', [swatch('Fill', null, fill == null, null, () => onPick({'fill': null})), for (final c in boardColors) swatch('Fill', c, fill == c, ink.fill(c), () => onPick({'fill': c}))]),
          row('Width', [for (final (label, v) in const [('Thin', 1.0), ('Normal', 2.0), ('Bold', 4.0), ('Thick', 8.0)]) choice(label, v, width, 'width', wave(0, v))]),
          row('Hand', [for (final (label, v) in const [('Clean', 0.0), ('Hand-drawn', 1.0), ('Sketchy', 2.0)]) choice(label, v, rough, 'rough', wave(v, 2))]),
          if (writes) row('Text', [for (final (label, v) in const [('Small', 16.0), ('Normal', 20.0), ('Large', 28.0), ('Huge', 44.0)]) choice(label, v, size, 'size', Text('A', textScaler: TextScaler.noScaling, style: hand(10 + v / 2.2, scheme.onSurface)))]),
        ]),
      ),
    );
  }
}

class _Wave extends CustomPainter {
  const _Wave(this.rough, this.width, this.color);
  final double rough, width;
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()..moveTo(0, size.height / 2);
    for (var i = 1; i <= 4; i++) {
      final x = size.width * i / 4;
      path.quadraticBezierTo(x - size.width / 8, size.height / 2 + (i.isOdd ? -5 : 5) * rough, x, size.height / 2);
    }
    canvas.drawPath(path, Paint()..color = color..style = PaintingStyle.stroke..strokeWidth = min(width, 7)..strokeCap = StrokeCap.round);
  }

  @override
  bool shouldRepaint(_Wave old) => old.color != color;
}
