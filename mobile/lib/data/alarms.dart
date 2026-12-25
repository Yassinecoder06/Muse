import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:intl/intl.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;
import 'db.dart';
import 'models.dart';
import 'summary.dart';

const testAlarmId = 'test';
const snoozeMinutes = 10;

/// What a notification needs to know when it is tapped or its button pressed.
/// [key] is its alarm on this phone; [day] tells which time of a repeating item it is.
typedef AlarmInfo = ({EntryType? type, String kind, String id, String title, String line, bool ring, String key, DateTime? day});

AlarmInfo? alarmInfo(String? payload) {
  try {
    final p = jsonDecode(payload!) as Map<String, dynamic>;
    return (type: EntryType.values.asNameMap()[p['type']], kind: p['kind'] as String, id: p['id'] as String, title: p['title'] as String, line: p['line'] as String, ring: p['ring'] == true, key: p['key'] as String? ?? p['id'] as String, day: DateTime.tryParse(p['day'] as String? ?? ''));
  } catch (_) {
    return null;
  }
}

/// FNV-1a. Dart's own hashCode may change between versions, which would leave
/// old alarms behind.
int alarmId(String id) {
  var h = 0x811c9dc5;
  for (final c in id.codeUnits) {
    h = ((h ^ c) * 0x01000193) & 0xffffffff;
  }
  return h & 0x7fffffff;
}

/// The reminders to set: open, ahead, soonest first. Android allows 500 alarms
/// per app; the rest follow as these ring, because every sync plans again.
List<Entry> planAlarms(List<Entry> entries, DateTime now) =>
    ([for (final e in entries) ...e.reminders(now, now)]..sort((a, b) => a.reminderAt!.compareTo(b.reminderAt!))).take(200).toList();

const lateFor = Duration(minutes: 5);

/// Alarms that were due before the phone heard of them, such as "in one minute"
/// asked from ChatGPT. Late is better than silent. [planned] is what this phone
/// had already set, by id; null on the first sync.
List<Entry> lateAlarms(List<Entry> entries, Map<String, dynamic>? planned, DateTime now) =>
    [for (final e in recentReminders(entries, now)) if (planned != null && e.ring && planned[e.key] != isoUtc(e.reminderAt!)) e];

List<Entry> recentReminders(List<Entry> entries, DateTime now) =>
    [for (final e in entries) ...e.reminders(now.subtract(lateFor), now).takeWhile((e) => !e.reminderAt!.isAfter(now))];

String alarmLine(Entry e) {
  final when = e.when;
  final time = when == null ? '' : e.allDay ? DateFormat.MMMEd().format(when) : '${DateFormat.MMMEd().format(when)}, ${DateFormat.Hm().format(when)}';
  return [switch (e.type) { EntryType.event => 'Event', EntryType.alarm => 'Alarm', _ => 'Task' }, if (time.isNotEmpty) time, if (e.location.isNotEmpty) e.location].join(' · ');
}

String _payload(Entry e) => jsonEncode({
      'type': e.type.name, 'kind': e.kind, 'id': e.id, 'title': e.title, 'line': alarmLine(e), 'ring': e.ring, 'at': isoUtc(e.reminderAt!), //
      if (e.day != null) ...{'key': e.key, 'day': dateKey(e.day!)},
    });

/// The buttons for a reminder. "Stop" on an alarm finishes it; on an early
/// reminder for a task it only silences, because the task is still to do.
List<(String, String)> alarmButtons(EntryType? type, {required bool ring}) => switch (type) {
      EntryType.task => [('done', 'Done'), ('snooze', 'Snooze $snoozeMinutes min'), if (ring) ('stop', 'Stop')],
      EntryType.alarm => [('done', 'Stop'), ('snooze', 'Snooze $snoozeMinutes min')],
      _ => [if (ring) ('stop', 'Stop'), ('snooze', 'Snooze $snoozeMinutes min')],
    };

/// Android's alarms and notifications for Muse.
class Alarms {
  Alarms(this.db);
  final Db db;
  static final plugin = FlutterLocalNotificationsPlugin();
  static AndroidFlutterLocalNotificationsPlugin? get _android => plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();

  static Future<void> init({void Function(NotificationResponse)? onTap, void Function(NotificationResponse)? onBackground}) async {
    tzdata.initializeTimeZones();
    try {
      tz.setLocalLocation(tz.getLocation((await FlutterTimezone.getLocalTimezone()).identifier));
    } catch (_) {
      tz.setLocalLocation(tz.UTC); // alarms are exact instants, so they still ring on time
    }
    await plugin.initialize(
      settings: const InitializationSettings(android: AndroidInitializationSettings('ic_stat_muse')),
      onDidReceiveNotificationResponse: onTap,
      onDidReceiveBackgroundNotificationResponse: onBackground,
    );
  }

  Future<NotificationDetails> _details(bool ring, EntryType? type) async {
    final actions = [for (final (id, label) in alarmButtons(type, ring: ring)) AndroidNotificationAction(id, label, cancelNotification: true)];
    if (!ring) {
      return NotificationDetails(
          android: AndroidNotificationDetails('reminders', 'Reminders',
              channelDescription: 'Reminders that notify once', importance: Importance.high, priority: Priority.high, category: AndroidNotificationCategory.reminder, color: const Color(0xFF0C5A45), actions: actions));
    }
    // A channel's sound cannot change once created, so each sound gets its own.
    final sound = await db.get('sound') ?? 'content://settings/system/alarm_alert';
    return NotificationDetails(
        android: AndroidNotificationDetails(
      'alarms_${alarmId(sound)}', 'Alarms',
      channelDescription: 'Reminders that ring until you stop them',
      importance: Importance.max, priority: Priority.max, category: AndroidNotificationCategory.alarm,
      audioAttributesUsage: AudioAttributesUsage.alarm, sound: UriAndroidNotificationSound(sound),
      additionalFlags: Int32List.fromList([4]), // FLAG_INSISTENT: repeat the sound until handled
      vibrationPattern: Int64List.fromList([0, 600, 400, 600, 400]),
      fullScreenIntent: true, visibility: NotificationVisibility.public, ongoing: true, autoCancel: false,
      timeoutAfter: 15 * 60 * 1000, // like a clock, it gives up after a while
      color: const Color(0xFFD3124A), actions: actions,
    ));
  }

  static NotificationDetails _summaryDetails(Summary s) => NotificationDetails(
      android: AndroidNotificationDetails('summary', 'Morning summary',
          channelDescription: 'What the day holds, once each morning', category: AndroidNotificationCategory.reminder, color: const Color(0xFF0C5A45), styleInformation: BigTextStyleInformation(s.lines.join('\n'))));

  Future<void> _set(int id, String title, String body, DateTime at, bool ring, String payload, {EntryType? type, NotificationDetails? details}) async {
    final exact = await _android?.canScheduleExactNotifications() ?? false;
    await plugin.zonedSchedule(
      id: id, title: title, body: body, payload: payload,
      scheduledDate: tz.TZDateTime.from(at, tz.local),
      notificationDetails: details ?? await _details(ring, type),
      androidScheduleMode: !exact ? AndroidScheduleMode.inexactAllowWhileIdle : ring ? AndroidScheduleMode.alarmClock : AndroidScheduleMode.exactAllowWhileIdle,
    );
  }

  /// Makes the phone's alarms match [entries]. Returns those that are set.
  Future<List<Entry>> schedule(List<Entry> entries, DateTime? lastSync) async {
    final now = DateTime.now(), wanted = planAlarms(entries, now), recent = recentReminders(entries, now);
    if (!(await _android?.areNotificationsEnabled() ?? false)) return []; // nothing would show
    final sound = await db.get('sound') ?? '';
    final exact = await _android?.canScheduleExactNotifications() ?? false;
    // Setting an alarm again is slow, so only touch what changed.
    final mark = '$sound|$exact';
    final same = await db.get('alarm_mark') == mark;
    final pending = {for (final p in await plugin.pendingNotificationRequests()) p.id: p.payload};
    // Recent ones too: they may be about to ring.
    final mornings = {for (final s in planSummaries(entries, now, await db.get('summary'), lastSync)) alarmId('summary@${dateKey(s.at)}'): s};
    final keep = {for (final e in [...wanted, ...recent]) alarmId(e.key), alarmId(testAlarmId), ...mornings.keys};
    for (final id in pending.keys) {
      if (!keep.contains(id)) await plugin.cancel(id: id);
    }
    final set = <Entry>[];
    for (final e in wanted) {
      final payload = _payload(e);
      try {
        if (!same || pending[alarmId(e.key)] != payload) await _set(alarmId(e.key), e.title, alarmLine(e), e.reminderAt!, e.ring, payload, type: e.type);
        set.add(e);
      } catch (_) {
        // Not shown as set; the next sync tries again.
      }
    }
    for (final MapEntry(key: id, value: s) in mornings.entries) {
      final payload = jsonEncode({'kind': 'summary', 'id': 'summary', 'title': s.title, 'line': s.lines.join('\n'), 'at': isoUtc(s.at)});
      try {
        if (!same || pending[id] != payload) await _set(id, s.title, s.lines.first, s.at, false, payload, details: _summaryDetails(s));
      } catch (_) {/* the next sync tries again */}
    }
    final before = await db.get('planned'), planned = before == null ? null : jsonDecode(before) as Map<String, dynamic>;
    for (final e in lateAlarms(entries, planned, now)) {
      try {
        await _set(alarmId(e.key), e.title, alarmLine(e), DateTime.now().add(const Duration(seconds: 2)), true, _payload(e), type: e.type);
      } catch (_) {/* too late to try again */}
    }
    await db.set('planned', jsonEncode({for (final e in [...set, ...recent]) e.key: isoUtc(e.reminderAt!)}));
    await db.set('alarm_mark', mark);
    return exact ? set : []; // "about then" does not count as set
  }

  Future<void> test({int seconds = 5}) => _set(alarmId(testAlarmId), 'Test alarm', 'If you can hear this, your alarms work.', DateTime.now().add(Duration(seconds: seconds)), true,
      jsonEncode({'kind': 'test', 'id': testAlarmId, 'title': 'Test alarm', 'line': 'If you can hear this, your alarms work.', 'ring': true}));

  Future<void> stop(String key) => plugin.cancel(id: alarmId(key));

  Future<void> snoozeTest() => test(seconds: snoozeMinutes * 60);

  static Future<bool> askNotifications() async => await _android?.requestNotificationsPermission() ?? false;
  static Future<void> askExact() async => _android?.requestExactAlarmsPermission();
  static Future<bool> notificationsOn() async => await _android?.areNotificationsEnabled() ?? false;
  static Future<bool> exactOn() async => await _android?.canScheduleExactNotifications() ?? false;
}

/// Android switches the app can only read or open through its own bridge.
class Phone {
  static const _channel = MethodChannel('muse/phone');
  static Future<T?> call<T>(String method, [Object? args]) async {
    try {
      return await _channel.invokeMethod<T>(method, args);
    } catch (_) {
      return null; // no screen attached (background)
    }
  }
}
