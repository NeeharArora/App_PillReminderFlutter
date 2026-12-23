import 'dart:async';

import 'package:flutter/foundation.dart';

import 'app_data.dart';
import 'models.dart';
import 'planner.dart';
import 'reminders.dart';
import 'storage.dart';

/// Connects the data to the screens, the disk and the notifications.
class Store extends ChangeNotifier {
  Store(this._storage, this._reminders, {DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  final Storage _storage;
  final Reminders _reminders;
  final DateTime Function() _clock;

  AppData data = AppData();
  bool? remindersAllowed;

  /// Set when the last attempt to schedule reminders failed.
  bool reminderError = false;
  Future<void> _queue = Future.value();

  DateTime get now => _clock();

  Future<void> start() async {
    data = await _storage.load();
    await _reminders.init(onOpened: refresh);
    await refresh();
  }

  /// Runs changes one at a time. Each one first takes in the notification
  /// buttons pressed since the last.
  Future<void> _run(void Function(AppData d)? change) {
    final result = _queue.then((_) async {
      final actions = await _storage.pendingActions();
      for (final a in actions.values) {
        data.applyAction(a);
      }
      data.closePastDays(now);
      change?.call(data);
      await _storage.save(data);
      await _storage.removeActions(actions.keys);
      notifyListeners();
      try {
        await _reminders.sync(planReminders(data, now));
        reminderError = false;
      } catch (e, st) {
        reminderError = true;
        FlutterError.reportError(FlutterErrorDetails(exception: e, stack: st));
      }
      remindersAllowed = await _reminders.isAllowed();
      notifyListeners();
    });
    _queue = result.catchError((_) {});
    return result;
  }

  /// On launch, on return to the app, and at midnight.
  Future<void> refresh() => _run(null);

  /// Cheap check while the app is open: reschedules only when needed.
  Future<void> tick() async {
    final newDay = data.meds.values.any(
      (m) => m.scheduleFrom.isBefore(dayOf(now)),
    );
    if (newDay || (await _storage.pendingActions()).isNotEmpty) {
      await refresh();
    } else {
      notifyListeners();
    }
  }

  Future<void> saveMedication(
    Medication m, {
    required bool scheduleChanged,
  }) async {
    await _run(
      (d) => d.saveMedication(m, now, scheduleChanged: scheduleChanged),
    );
    if (m.frequency != Frequency.asNeeded && remindersAllowed == false) {
      await enableReminders();
    }
  }

  Future<void> enableReminders() async {
    if (await _reminders.requestPermission()) await refresh();
  }

  Future<void> openReminderSettings() => _reminders.openSettings();

  Future<void> setPaused(String id, bool paused) =>
      _run((d) => d.setPaused(id, paused, now));
  Future<void> deleteMedication(String id) =>
      _run((d) => d.deleteMedication(id, now));
  Future<void> refill(String id, double quantity) =>
      _run((d) => d.refill(id, quantity));
  Future<void> updateSettings(Settings s) => _run((d) => d.settings = s);

  Future<void> answer(Dose dose, DoseStatus status, [DateTime? at]) =>
      answerAll([dose], status, at);

  Future<void> answerAll(
    List<Dose> doses,
    DoseStatus status, [
    DateTime? at,
  ]) => _run((d) {
    for (final dose in doses) {
      // Look it up again: a notification button may have answered it already.
      final current = _current(d, dose);
      if (current != null && current.status != status || at != null) {
        d.answer(current ?? dose, status, at ?? now);
      }
    }
  });

  Future<void> undo(Dose dose) => _run((d) {
    final current = _current(d, dose);
    if (current != null) d.undo(current, now);
  });

  Dose? _current(AppData d, Dose dose) => d
      .dosesOn(dose.slot)
      .where((x) => x.medId == dose.medId && x.slot == dose.slot)
      .firstOrNull;

  Future<void> snooze(DateTime slot) => _run((d) => d.snooze(slot, now));
  Future<void> takeAsNeeded(String id) => _run((d) => d.takeAsNeeded(id, now));
  Future<void> removeAsNeeded(DoseLog log) =>
      _run((d) => d.removeAsNeeded(log));
}
