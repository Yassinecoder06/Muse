import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';

/// Reads the few SVG path commands the drawing uses: M, C, L, Q and Z.
Path _svg(String d) {
  final path = Path(), parts = RegExp(r'[a-zA-Z]|-?\d*\.?\d+').allMatches(d).map((m) => m[0]!).toList();
  var i = 0, command = '';
  double n() => double.parse(parts[i++]);
  while (i < parts.length) {
    if (RegExp(r'[a-zA-Z]').hasMatch(parts[i])) command = parts[i++];
    switch (command) {
      case 'M': path.moveTo(n(), n());
      case 'C': path.cubicTo(n(), n(), n(), n(), n(), n());
      case 'l': path.relativeLineTo(n(), n());
      case 'q': path.relativeQuadraticBezierTo(n(), n(), n(), n());
      default: path.close();
    }
  }
  return path;
}

typedef _Feather = (double angle, double length, double width, Color color);
const _light = Color(0xFFA5EBC1), _leaf = Color(0xFF5FD08F), _mid = Color(0xFF3FB37A), _deep = Color(0xFF2A8F63);
const birdInk = Color(0xFF06231A), _white = Color(0xFFF1FBF5), _ruby = Color(0xFFD3124A), _scale = Color(0xFFF0527C);

const List<_Feather> _tail = [(62, 96, 13, _deep), (50, 100, 13, _mid), (38, 96, 13, _deep), (74, 84, 12, _mid)];
const List<_Feather> _far = [(-128, 128, 15, _deep), (-117, 146, 16, _mid), (-106, 152, 16, _deep), (-95, 142, 16, _mid)];
const List<_Feather> _farUp = [(-150, 150, 15, _deep), (-138, 160, 16, _mid), (-126, 158, 16, _deep), (-114, 146, 16, _mid)];
const List<_Feather> _near = [(8, 104, 16, _mid), (-6, 132, 18, _leaf), (-20, 154, 19, _light), (-34, 166, 19, _mid), (-48, 168, 19, _leaf), (-62, 154, 18, _light)];
const List<_Feather> _nearUp = [(-12, 120, 17, _mid), (-22, 146, 18, _leaf), (-32, 164, 19, _light), (-42, 172, 19, _mid), (-52, 168, 19, _leaf), (-62, 150, 18, _light)];
const List<_Feather> _short = [(-8, 74, 17, _deep), (-28, 84, 17, _mid), (-48, 78, 16, _deep)];
const List<_Feather> _shortUp = [(-20, 74, 17, _deep), (-38, 84, 17, _mid), (-54, 78, 16, _deep)];
const List<_Feather> _folded = [(62, 132, 20, _deep), (56, 122, 19, _mid), (50, 104, 18, _light)];

final _body = _svg('M96 100C96 78 114 66 134 70C158 75 166 96 176 120C190 152 208 176 226 206C214 222 190 226 166 218C126 206 98 170 100 128C96 120 94 110 96 100Z');
final _belly = _svg('M100 126C98 170 126 206 166 218C186 224 206 222 218 214C190 206 166 186 152 158C142 140 122 130 100 126Z');
final _throat = _svg('M96 106C94 130 108 150 130 152C146 153 156 142 154 130C140 128 118 118 96 106Z');
final _scales = [for (final d in ['M108 121q5 9 13 3l-2 -5Z', 'M123 128q5 9 14 3l-3 -4Z', 'M113 134q6 8 14 2l-4 -5Z', 'M130 139q5 7 13 1l-4 -4Z']) _svg(d)];
final _beak = _svg('M100 96C72 90 40 88 4 92C40 95 72 100 97 106Z');
final _branch = _svg('M40 232C120 222 210 236 300 218'), _twig = _svg('M62 230C48 214 44 200 50 186C64 194 72 210 70 230Z');
final _legs = _svg('M150 216l0 14M166 219l0 11');
final _asleep = _svg('M110 95q7 7 14 0'), _smile = _svg('M109 97q8 -11 16 0');

/// The bird is drawn in a box of 340 by 350, facing left.
const birdBox = Size(340, 350);

/// Where the tip of its beak is in that box.
const birdBeak = Offset(4, 136);

/// What it does shows how your day is: hovering when something is next, wings
/// wide while an alarm rings, on its branch when you are free, asleep when the
/// day is done.
enum BirdPose { hover, ring, perch, sleep }

enum _Eye { open, shut, asleep, smile }

class _BirdPainter extends CustomPainter {
  const _BirdPainter({required this.pose, required this.ink, required this.belly, this.beat = 0, this.effort = 0, this.move = Offset.zero, this.turn = 0, this.side = 1, this.air = 0, this.eye = _Eye.open});
  final BirdPose pose;
  final Color ink, belly;
  final double beat; // 0…1, how far down the wings are
  final double effort; // 0…1, how much they move
  final Offset move;
  final double turn, side; // side -1 faces right
  final double air; // 0 on the branch, 1 flying
  final _Eye eye;

  static void _plumes(Canvas canvas, double x, double y, List<_Feather> feathers) {
    for (final (angle, l, w, color) in feathers) {
      canvas..save()..translate(x, y)..rotate(angle * pi / 180);
      canvas.drawPath(Path()..cubicTo(l * .25, -w, l * .78, -w * .95, l, 0)..cubicTo(l * .8, w * .42, l * .3, w * .62, 0, 0)..close(), Paint()..color = color);
      canvas.restore();
    }
  }

  void _wing(Canvas canvas, double x, double y, double down, VoidCallback feathers) {
    canvas..save()..translate(x, y)..rotate((-16 + 36 * down) * effort * pi / 180)..scale(1, 1 - .28 * down * effort)..translate(-x, -y);
    feathers();
    canvas.restore();
  }

  void _faded(Canvas canvas, double alpha, VoidCallback draw) {
    if (alpha <= 0) return;
    if (alpha >= 1) return draw();
    canvas.saveLayer(null, Paint()..color = Colors.black.withValues(alpha: alpha));
    draw();
    canvas.restore();
  }

  @override
  void paint(Canvas canvas, Size size) {
    final k = size.width / birdBox.width, sits = pose == BirdPose.perch || pose == BirdPose.sleep, open = sits ? air : 1.0, up = pose == BirdPose.ring;
    final line = Paint()..color = ink..style = PaintingStyle.stroke..strokeCap = StrokeCap.round;
    canvas..save()..scale(k)..translate(0, 44);
    if (sits) {
      canvas.drawPath(_branch, line..strokeWidth = 9);
      canvas.drawPath(_twig, Paint()..color = _deep);
    }
    canvas..translate(move.dx, move.dy)..translate(160, 150)..rotate(turn)..scale(side, 1)..translate(-160, -150);
    _faded(canvas, open, () => _wing(canvas, 146, 122, 1 - beat, () => _plumes(canvas, 146, 122, up ? _farUp : _far)));
    _plumes(canvas, 208, 200, _tail);
    canvas.drawPath(_body, Paint()..color = _leaf);
    canvas.drawPath(_belly, Paint()..color = belly);
    canvas.drawPath(_throat, Paint()..color = up ? birdInk : _ruby);
    for (final s in _scales) {
      canvas.drawPath(s, Paint()..color = up ? _deep : _scale);
    }
    canvas.drawPath(_beak, Paint()..color = ink);
    _faded(canvas, open, () => _wing(canvas, 170, 138, beat, () {
          _plumes(canvas, 170, 138, up ? _nearUp : _near);
          _plumes(canvas, 166, 134, up ? _shortUp : _short);
        }));
    _faded(canvas, 1 - open, () {
      _plumes(canvas, 150, 122, _folded);
      canvas.drawPath(_legs, line..strokeWidth = 5);
    });
    final lid = Paint()..color = birdInk..style = PaintingStyle.stroke..strokeCap = StrokeCap.round..strokeWidth = 3.5;
    switch (eye) {
      case _Eye.asleep: canvas.drawPath(_asleep, lid);
      case _Eye.smile: canvas.drawPath(_smile, lid);
      case _Eye.shut: canvas.drawLine(const Offset(112, 94), const Offset(124, 94), lid);
      case _Eye.open:
        canvas.drawCircle(const Offset(118, 93), 6, Paint()..color = birdInk);
        canvas.drawCircle(const Offset(116, 91), 1.8, Paint()..color = _white);
        canvas.drawCircle(const Offset(130, 96), 2.4, Paint()..color = _white);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_BirdPainter old) =>
      old.pose != pose || old.beat != beat || old.effort != effort || old.move != move || old.turn != turn || old.side != side || old.air != air || old.eye != eye || old.ink != ink || old.belly != belly;
}

enum _Act { none, blink, flutter, loop, trip, wake }

/// Alive, but quiet: it moves for a moment, then holds still for a while. Tap it.
class Bird extends StatefulWidget {
  const Bird(this.pose, {super.key, required this.width, this.ink = birdInk, this.belly = _white, this.restless = false, this.roam = 260});
  final BirdPose pose;
  final double width;
  final Color ink, belly;

  /// Never stops beating its wings, while an alarm rings.
  final bool restless;

  /// How far from its branch it flies, in units of its own box.
  final double roam;

  /// For the empty screens, where it sits on the page and not on the green.
  factory Bird.onPage(BuildContext context, BirdPose pose, {required double width}) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Bird(pose, width: width, roam: 90, ink: dark ? const Color(0xFF9CC9B5) : birdInk, belly: dark ? _white : const Color(0xFFBFE6D0));
  }

  @override
  State<Bird> createState() => _BirdState();
}

class _BirdState extends State<Bird> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this)..addStatusListener(_ended);
  final _random = Random();
  _Act _act = _Act.none;
  Timer? _timer;
  bool _still = false, _met = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _still = MediaQuery.maybeDisableAnimationsOf(context) == true;
    if (_still) {
      _timer?.cancel();
      _c.stop();
      _act = _Act.none;
    } else if (!_met) {
      _met = true;
      _arrive();
    }
  }

  @override
  void didUpdateWidget(Bird old) {
    super.didUpdateWidget(old);
    if (old.pose != widget.pose && !_still) _arrive();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _c.dispose();
    super.dispose();
  }

  void _arrive() => widget.pose == BirdPose.hover || widget.pose == BirdPose.ring ? _do(_Act.flutter) : _wait();

  void _do(_Act act) {
    if (_still) return;
    _timer?.cancel();
    _act = act;
    _c.duration = switch (act) { _Act.blink => const Duration(milliseconds: 170), _Act.loop => const Duration(milliseconds: 950), _Act.trip => const Duration(milliseconds: 4600), _Act.wake => const Duration(milliseconds: 2200), _ => const Duration(milliseconds: 2800) };
    _c.forward(from: 0);
  }

  void _ended(AnimationStatus status) {
    if (status != AnimationStatus.completed || !mounted) return;
    if (widget.restless) return _do(_Act.flutter);
    setState(() => _act = _Act.none);
    _wait();
  }

  void _wait() {
    _timer?.cancel();
    if (widget.pose == BirdPose.sleep) return;
    _timer = Timer(Duration(milliseconds: 5000 + _random.nextInt(6000)), () {
      final dice = _random.nextInt(3);
      _do(dice > 0 ? _Act.blink : widget.pose == BirdPose.perch ? _Act.trip : _Act.flutter);
    });
  }

  void _tapped() {
    if (_act != _Act.none && _act != _Act.blink && _act != _Act.flutter) return;
    _do(switch (widget.pose) { BirdPose.sleep => _Act.wake, BirdPose.perch => _Act.trip, _ => _Act.loop });
  }

  CustomPainter _painter() {
    final t = _c.value, seconds = t * (_c.duration?.inMilliseconds ?? 0) / 1000, asleep = widget.pose == BirdPose.sleep;
    final beat = (1 - cos(seconds * 2 * pi / .24)) / 2; // eight or so half beats a second reads as a hum
    double ramp(double part) => min(1, min(t, 1 - t) / part); // in at the start, out at the end
    _BirdPainter draw({double effort = 0, Offset move = Offset.zero, double turn = 0, double side = 1, double air = 0, _Eye? eye}) =>
        _BirdPainter(pose: widget.pose, ink: widget.ink, belly: widget.belly, beat: beat, effort: effort, move: move, turn: turn, side: side, air: air, eye: eye ?? (asleep ? _Eye.asleep : _Eye.open));
    switch (_act) {
      case _Act.none: return draw();
      case _Act.blink: return draw(eye: _Eye.shut);
      case _Act.wake: return draw(eye: _Eye.open);
      case _Act.flutter:
        final effort = widget.restless ? 1.0 : Curves.easeInOut.transform(ramp(.18));
        return draw(effort: effort, move: Offset(0, -7 * sin(t * 4 * pi) * effort));
      case _Act.loop: // one turn through the air, ending where it began
        final e = Curves.easeInOut.transform(t);
        return draw(effort: 1, move: Offset(-26 * sin(e * 2 * pi), -26 + 26 * cos(e * 2 * pi)), turn: e * 2 * pi, eye: _Eye.smile);
      case _Act.trip: // off the branch to the left, around, and back onto it
        final e = Curves.easeInOut.transform(t), air = Curves.easeOut.transform(ramp(.1));
        final side = e < .47 ? 1.0 : e < .53 ? 1 - (e - .47) / .03 : e < .94 ? -1.0 : -1 + (e - .94) / .03;
        return draw(effort: air, air: air, side: side.clamp(-1, 1), turn: .12 * side.clamp(-1, 1) * air, move: Offset(-widget.roam * (1 - cos(e * 2 * pi)) / 2, -52 * sin(e * pi) - 34 * sin(e * 2 * pi)));
    }
  }

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
        child: GestureDetector(
          onTap: _tapped,
          child: RepaintBoundary(child: AnimatedBuilder(animation: _c, builder: (_, _) => CustomPaint(size: Size(widget.width, widget.width * birdBox.height / birdBox.width), painter: _painter()))),
        ),
      );
}
