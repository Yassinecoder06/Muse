import 'dart:ui';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:workmanager/workmanager.dart';
import 'alarms.dart';
import 'db.dart';
import 'models.dart';
import 'store.dart';

/// Tells the open app that the background changed something.
const refreshPort = 'muse_refresh';

Future<Store> openStore({void Function(NotificationResponse)? onTap}) async {
  final db = await Db.open();
  await Alarms.init(onTap: onTap, onBackground: onAlarmButton);
  String? zone;
  try {
    zone = (await FlutterTimezone.getLocalTimezone()).identifier;
  } catch (_) {/* Muse keeps the timezone it knows */}
  final store = Store(db, schedule: Alarms(db).schedule, timezone: zone);
  await store.load();
  return store;
}

void _tellApp() => IsolateNameServer.lookupPortByName(refreshPort)?.send(null);

/// Done and Snooze, on the notification or the ringing screen.
Future<void> handleAlarm(Store store, AlarmInfo alarm, String action) async {
  final alarms = Alarms(store.db);
  await alarms.stop(alarm.key);
  if (action == 'snooze') {
    if (alarm.kind == 'test') return alarms.snoozeTest();
    // Whole minutes ahead of now; reminder times have no use for seconds.
    return store.snooze(alarm.kind, alarm.id, DateTime.now().add(const Duration(minutes: snoozeMinutes)));
  }
  if (action == 'done' && alarm.kind == 'task') {
    final entry = store.entries.where((e) => e.id == alarm.id).firstOrNull;
    // Of something that repeats, only the time that rang.
    if (entry != null) await store.setDone(alarm.day == null ? entry : Entry(entry.kind, entry.json, series: entry, day: alarm.day), true);
  }
}

@pragma('vm:entry-point')
Future<void> onAlarmButton(NotificationResponse response) async {
  final alarm = alarmInfo(response.payload);
  if (alarm == null || response.actionId == null) return;
  WidgetsFlutterBinding.ensureInitialized();
  DartPluginRegistrant.ensureInitialized();
  final store = await openStore();
  await handleAlarm(store, alarm, response.actionId!);
  _tellApp();
  await store.sync();
  _tellApp();
}

@pragma('vm:entry-point')
void backgroundWork() => Workmanager().executeTask((_, _) async {
      final store = await openStore();
      await store.sync();
      _tellApp();
      return true;
    });

/// Every 15 minutes, the shortest Android allows; ListenService.kt
/// covers the rest.
Future<void> startPeriodicSync() async {
  await Workmanager().initialize(backgroundWork);
  await Workmanager().registerPeriodicTask('sync', 'sync', frequency: const Duration(minutes: 15), constraints: Constraints(networkType: NetworkType.connected), existingWorkPolicy: ExistingPeriodicWorkPolicy.keep);
}

/// Started by ListenService.kt when Muse says that a reminder changed.
@pragma('vm:entry-point')
Future<void> syncNow() async {
  WidgetsFlutterBinding.ensureInitialized();
  DartPluginRegistrant.ensureInitialized();
  try {
    final store = await openStore();
    await store.sync();
    _tellApp();
    await store.db.close(); // this process can run for weeks
  } finally {
    await const MethodChannel('muse/listen').invokeMethod<void>('done');
  }
}
