import 'dart:ui';
import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:unifiedpush/unifiedpush.dart';
import 'package:workmanager/workmanager.dart';
import 'alarms.dart';
import 'db.dart';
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
  await alarms.stop(alarm.id);
  if (action == 'snooze') {
    if (alarm.kind == 'test') return alarms.snoozeTest();
    // Whole minutes ahead of now; reminder times have no use for seconds.
    return store.snooze(alarm.kind, alarm.id, DateTime.now().add(const Duration(minutes: snoozeMinutes)));
  }
  if (action == 'done' && alarm.kind == 'task') {
    final entry = store.entries.where((e) => e.id == alarm.id).firstOrNull;
    if (entry != null) await store.setDone(entry, true);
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

/// Every 15 minutes, the shortest Android allows; UnifiedPush covers the rest.
Future<void> startPeriodicSync() async {
  await Workmanager().initialize(backgroundWork);
  await Workmanager().registerPeriodicTask('sync', 'sync', frequency: const Duration(minutes: 15), constraints: Constraints(networkType: NetworkType.connected), existingWorkPolicy: ExistingPeriodicWorkPolicy.keep);
}

bool _listening = false;

Future<bool> hasNtfy() async {
  try {
    return (await UnifiedPush.getDistributors()).isNotEmpty;
  } catch (_) {
    return false;
  }
}

/// Muse wakes the phone through the ntfy app (a UnifiedPush distributor). Safe
/// to call again: Xiaomi drops the request while ntfy is not running.
Future<bool> listenForPings(Store store, {required bool background}) async {
  Future<void> save(String? url) async {
    if (await store.db.get('push') == url) return;
    await store.db.set('push', url);
    await store.sync();
  }

  if (!_listening) {
    _listening = true;
    await UnifiedPush.initialize(
      onNewEndpoint: (endpoint, _) => save(endpoint.url),
      onUnregistered: (_) => save(null),
      onRegistrationFailed: (_, _) {},
      onMessage: (_, _) async {
        if (background) await store.load(); // this engine may be hours old
        await store.sync();
        _tellApp();
      },
    );
  }
  if (background || !store.signedIn) return false;
  if (!await UnifiedPush.tryUseCurrentOrDefaultDistributor()) {
    final all = await UnifiedPush.getDistributors();
    if (all.isEmpty) return false; // no ntfy: the 15-minute check still works
    await UnifiedPush.saveDistributor(all.contains('io.heckel.ntfy') ? 'io.heckel.ntfy' : all.first);
  }
  await UnifiedPush.register();
  return true;
}
