import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'data/background.dart';
import 'ui/app.dart';

Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  if (args.contains('--unifiedpush-bg')) {
    // Woken by Muse with no screen: sync, set the alarms, done.
    await listenForPings(await openStore(), background: true);
    return;
  }
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  runApp(const MuseApp());
}
