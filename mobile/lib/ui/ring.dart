import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';
import '../data/alarms.dart';
import '../data/background.dart';
import '../data/models.dart';
import '../data/store.dart';
import 'bird.dart';
import 'entry_tile.dart';
import 'theme.dart';

/// Fills the screen while an alarm rings, also over the lock screen.
class RingScreen extends StatefulWidget {
  const RingScreen(this.store, this.alarm, {super.key});
  final Store store;
  final AlarmInfo alarm;
  @override
  State<RingScreen> createState() => _RingScreenState();
}

class _RingScreenState extends State<RingScreen> {
  late final Timer _tick = Timer.periodic(const Duration(seconds: 1), (_) => setState(() {}));
  bool _handled = false;

  @override
  void initState() {
    super.initState();
    _tick.isActive;
  }

  @override
  void dispose() {
    _tick.cancel();
    super.dispose();
  }

  Future<void> _do(String action) async {
    if (_handled) return;
    _handled = true;
    await handleAlarm(widget.store, widget.alarm, action);
    // Leave this screen before the lock screen stops being covered by it.
    if (mounted) Navigator.pop(context);
    await Phone.call<void>('alarmDone');
  }

  @override
  Widget build(BuildContext context) {
    final a = widget.alarm, buttons = alarmButtons(a.type ?? (a.kind == 'test' ? EntryType.alarm : null), ring: true);
    const white = Colors.white;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (done, _) {
        if (!done) _do('stop'); // Back silences it and finishes nothing
      },
      child: AnnotatedRegion(
        value: bars(Brightness.dark),
        child: Scaffold(
          backgroundColor: museRuby,
          body: SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Expanded(child: LayoutBuilder(builder: (context, box) {
                  // The bird takes what the words leave.
                  final room = box.maxHeight - 100 - 130 * MediaQuery.textScalerOf(context).scale(10) / 10, w = min(330.0, min(box.maxWidth, room * birdBox.width / birdBox.height));
                  return SingleChildScrollView(
                    reverse: true,
                    child: ConstrainedBox(
                      constraints: BoxConstraints(minHeight: box.maxHeight),
                      child: Column(mainAxisAlignment: MainAxisAlignment.spaceBetween, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                        if (w >= 60) Center(child: Bird(BirdPose.ring, width: w, restless: true)) else const SizedBox(),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(clock.format(DateTime.now()), textScaler: TextScaler.noScaling, style: const TextStyle(fontSize: 92, height: 1, letterSpacing: -4.5, fontWeight: FontWeight.w700, color: white)),
                            Text(a.title, maxLines: 3, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 27, height: 1.15, letterSpacing: -.3, fontWeight: FontWeight.w700, color: white)),
                            const SizedBox(height: 6),
                            Text(a.line, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 17, color: Color(0xFFFFE1E9))),
                          ]),
                        ),
                      ]),
                    ),
                  );
                })),
                const SizedBox(height: 10),
                for (final (i, (id, label)) in buttons.indexed)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: i == 0
                        ? FilledButton(style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(66), shape: leafShape(33, tight: 10), backgroundColor: white, foregroundColor: const Color(0xFFA50A38)), onPressed: () => _do(id), child: Text(label, style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w700)))
                        : OutlinedButton(style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(60), shape: leafShape(30, tight: 10), foregroundColor: white, side: const BorderSide(color: white, width: 2)), onPressed: () => _do(id), child: Text(label, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700))),
                  ),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}
