import 'dart:async';
import 'package:flutter/material.dart';
import '../data/alarms.dart';
import '../data/background.dart';
import '../data/models.dart';
import '../data/store.dart';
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
    final a = widget.alarm, type = a.type ?? EntryType.alarm, buttons = alarmButtons(a.type ?? (a.kind == 'test' ? EntryType.alarm : null), ring: true);
    const white = Colors.white;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (done, _) {
        if (!done) _do('stop'); // Back silences it and finishes nothing
      },
      child: Scaffold(
        backgroundColor: const Color(0xFF1B1430),
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(28, 32, 28, 24),
            child: Column(children: [
              Text(clock.format(DateTime.now()), textScaler: TextScaler.noScaling, style: const TextStyle(fontSize: 84, height: 1, fontWeight: FontWeight.w300, color: white)),
              Expanded(
                child: Center(
                  child: SingleChildScrollView(
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      Icon(type.icon, size: 56, color: const Color(0xFFFF9D66)),
                      const SizedBox(height: 20),
                      Text(a.title, textAlign: TextAlign.center, style: const TextStyle(fontSize: 30, height: 1.2, fontWeight: FontWeight.w700, color: white)),
                      const SizedBox(height: 10),
                      Text(a.line, textAlign: TextAlign.center, style: const TextStyle(fontSize: 17, color: Color(0xFFCFC6E8))),
                    ]),
                  ),
                ),
              ),
              for (final (i, (id, label)) in buttons.indexed)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: i == 0
                      ? FilledButton(style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(68), backgroundColor: const Color(0xFFFF9D66), foregroundColor: Colors.black), onPressed: () => _do(id), child: Text(label, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700)))
                      : OutlinedButton(style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(60), foregroundColor: white, side: const BorderSide(color: Color(0xFF7A6BA8))), onPressed: () => _do(id), child: Text(label, style: const TextStyle(fontSize: 18))),
                ),
            ]),
          ),
        ),
      ),
    );
  }
}
