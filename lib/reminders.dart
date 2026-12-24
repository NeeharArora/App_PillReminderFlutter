import 'dart:ui';

import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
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

Future<void> _actions = Future.value();

/// Runs in its own isolate when a notification button is pressed, usually
/// with the app closed.
@pragma('vm:entry-point')
Future<void> onReminderAction(NotificationResponse r) {
  WidgetsFlutterBinding.ensureInitialized();
  DartPluginRegistrant.ensureInitialized();
  final kind = ActionKind.values.asNameMap()[r.actionId];
  final slot = DateTime.tryParse(r.payload ?? '');
  if (kind == null || slot == null) return Future.value();
  final action = ReminderAction(kind, slot, DateTime.now());
  // One at a time, or the slower one puts back the follow-ups of the other.
  return _actions = _actions
      .catchError((_) {})
      .then((_) => handleAction(action, Storage(), LocalReminders()));
}

/// Queues the answer for the app, then reschedules, so follow-ups stop and
/// later reminders are topped up without opening it.
Future<void> handleAction(
  ReminderAction action,
  Storage storage,
  Reminders reminders, {
  DateTime Function() clock = DateTime.now,
}) async {
  await storage.addAction(action);
  for (var i = 0; i < 3; i++) {
    // Queue first, then data: the app saves before it clears the queue, so the
    // action is always in one of the two.
    final actions = await storage.pendingActions();
    final data = await storage.load();
    // Nothing readable: leave the scheduled reminders alone.
    if (data.meds.isEmpty) return;
    actions.values.forEach(data.applyAction);
    await reminders.sync(planReminders(data, clock()));
    if (!await storage.changedElsewhere()) return;
  }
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
    Object? error;
    StackTrace? trace;
    // One failure must not cost the other reminders.
    Future<void> attempt(Future<void> Function() step) async {
      try {
        await step();
      } catch (e, st) {
        error ??= e;
        trace ??= st;
      }
    }

    // Unwanted ones go first, or iOS could be over its limit while adding.
    final wanted = {for (final r in plan.reminders) r.id};
    await attempt(() async {
      for (final p in await _plugin.pendingNotificationRequests()) {
        if (!wanted.contains(p.id)) await _plugin.cancel(id: p.id);
      }
    });
    // Clear alerts already on the lock screen for doses answered since.
    await attempt(() async {
      for (final a in await _plugin.getActiveNotifications()) {
        final slot = DateTime.tryParse(a.payload ?? '');
        final stale = slot == null
            ? !plan.openIds.contains(a.id)
            : !plan.openSlots.contains(slot);
        if (a.id != null && stale) await _plugin.cancel(id: a.id!);
      }
    });

    for (final r in plan.reminders) {
      if (!r.at.isAfter(DateTime.now())) continue;
      await attempt(
        () => _plugin.zonedSchedule(
          id: r.id,
          // Dart already turned the clock time into an instant with the phone's
          // own zone rules, so no zone lookup that could fail is needed. Whole
          // seconds, because iOS may not parse more than milliseconds.
          scheduledDate: tz.TZDateTime.fromMillisecondsSinceEpoch(
            tz.UTC,
            r.at.millisecondsSinceEpoch ~/ 1000 * 1000,
          ),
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
        ),
      );
    }
    if (error != null) Error.throwWithStackTrace(error!, trace!);
  }
}
