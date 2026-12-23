import 'dart:ui';

import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import 'app_data.dart';
import 'planner.dart';
import 'storage.dart';

abstract class Reminders {
  Future<void> init({required VoidCallback onOpened});
  Future<bool> requestPermission();

  /// Null when this device can't show reminders at all (the browser preview).
  Future<bool?> isAllowed();
  Future<void> openSettings();

  /// Makes the phone's pending notifications match [plan].
  Future<void> sync(ReminderPlan plan);
}

/// Used in the browser preview, which can't schedule notifications.
class NoReminders implements Reminders {
  @override
  Future<void> init({required VoidCallback onOpened}) async {}
  @override
  Future<bool> requestPermission() async => false;
  @override
  Future<bool?> isAllowed() async => null;
  @override
  Future<void> openSettings() async {}
  @override
  Future<void> sync(ReminderPlan plan) async {}
}

const _category = 'dose';

/// Runs in its own isolate when a notification button is pressed, usually
/// with the app closed. It queues the answer for the app, then reschedules,
/// so follow-ups stop and later reminders are topped up without opening it.
@pragma('vm:entry-point')
Future<void> onReminderAction(NotificationResponse r) async {
  WidgetsFlutterBinding.ensureInitialized();
  DartPluginRegistrant.ensureInitialized();
  final kind = ActionKind.values.asNameMap()[r.actionId];
  final slot = DateTime.tryParse(r.payload ?? '');
  if (kind == null || slot == null) return;

  final storage = Storage();
  final now = DateTime.now();
  await storage.addAction(ReminderAction(kind, slot, now));
  final data = await storage.load();
  for (final a in (await storage.pendingActions()).values) {
    data.applyAction(a);
  }
  await LocalReminders().sync(planReminders(data, now));
}

class LocalReminders implements Reminders {
  final _plugin = FlutterLocalNotificationsPlugin();

  IOSFlutterLocalNotificationsPlugin? get _ios => _plugin
      .resolvePlatformSpecificImplementation<
        IOSFlutterLocalNotificationsPlugin
      >();

  @override
  Future<void> init({required VoidCallback onOpened}) => _plugin.initialize(
    settings: InitializationSettings(
      iOS: DarwinInitializationSettings(
        // Asked for later, once there is something to remind about.
        requestAlertPermission: false,
        requestBadgePermission: false,
        requestSoundPermission: false,
        notificationCategories: [
          DarwinNotificationCategory(
            _category,
            actions: [
              DarwinNotificationAction.plain(ActionKind.taken.name, 'Taken'),
              DarwinNotificationAction.plain(ActionKind.snooze.name, 'Snooze'),
              DarwinNotificationAction.plain(ActionKind.skip.name, 'Skip'),
            ],
          ),
        ],
      ),
    ),
    onDidReceiveNotificationResponse: (_) => onOpened(),
    onDidReceiveBackgroundNotificationResponse: onReminderAction,
  );

  @override
  Future<bool> requestPermission() async =>
      await _ios?.requestPermissions(alert: true, badge: true, sound: true) ??
      false;

  @override
  Future<bool?> isAllowed() async =>
      (await _ios?.checkPermissions())?.isEnabled ?? false;

  @override
  Future<void> openSettings() async => _plugin.openAppNotificationSettings();

  @override
  Future<void> sync(ReminderPlan plan) async {
    tzdata.initializeTimeZones();
    final zone = tz.getLocation(
      (await FlutterTimezone.getLocalTimezone()).identifier,
    );

    final wanted = {for (final r in plan.reminders) r.id};
    for (final p in await _plugin.pendingNotificationRequests()) {
      if (!wanted.contains(p.id)) await _plugin.cancel(id: p.id);
    }
    // Clear alerts already on the lock screen for doses answered since.
    for (final a in await _plugin.getActiveNotifications()) {
      final slot = DateTime.tryParse(a.payload ?? '');
      final stale = slot == null || !plan.openSlots.contains(slot);
      if (a.id != null && stale) await _plugin.cancel(id: a.id!);
    }

    for (final r in plan.reminders) {
      final t = r.at;
      final at = tz.TZDateTime(
        zone,
        t.year,
        t.month,
        t.day,
        t.hour,
        t.minute,
        t.second,
      );
      if (!at.isAfter(tz.TZDateTime.now(zone))) continue;
      await _plugin.zonedSchedule(
        id: r.id,
        scheduledDate: at,
        title: r.title,
        body: r.body,
        payload: r.slot?.toIso8601String(),
        androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
        notificationDetails: NotificationDetails(
          iOS: DarwinNotificationDetails(
            categoryIdentifier: r.slot == null ? null : _category,
            threadIdentifier: r.slot?.toIso8601String(),
            interruptionLevel: InterruptionLevel.timeSensitive,
          ),
        ),
      );
    }
  }
}
