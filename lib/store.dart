import 'dart:async';

import 'package:flutter/foundation.dart';

import 'app_data.dart';
import 'backup.dart';
import 'health.dart';
import 'models.dart';
import 'photos.dart';
import 'planner.dart';
import 'reminders.dart';
import 'storage.dart';

/// Connects the data to the screens, the disk and the notifications.
class Store extends ChangeNotifier {
  Store(
    this._storage,
    this._reminders, {
    DateTime Function()? clock,
    Photos? photos,
  }) : _clock = clock ?? DateTime.now,
       photos = photos ?? Photos();

  final Storage _storage;
  final Reminders _reminders;
  final DateTime Function() _clock;
  final Photos photos;

  AppData data = AppData();
  bool? remindersAllowed;

  /// Set when the last attempt to schedule reminders failed.
  bool reminderError = false;
  Future<void> _queue = Future.value();

  DateTime get now => _clock();

  /// Set when the saved data could not be read. The app then starts empty and
  /// a copy of the unreadable data is kept.
  bool dataUnreadable = false;
  String _zone = '';

  Future<void> start() async {
    try {
      await _reminders.init(onOpened: refresh);
    } catch (e, st) {
      _reportReminderError(e, st);
    }
    await photos.open();
    await refresh();
    // Without medications the data may just not be readable yet, and the
    // photos must survive that.
    if (data.meds.isNotEmpty) photos.keepOnly(_photoNames());
  }

  Set<String> _photoNames() => {for (final m in data.meds.values) m.photo};

  Future<void> _load() async {
    data = await _storage.load();
    // Only once loaded: a failed read is tried again before the next change,
    // so nothing is ever saved over data that was never read.
    _zone = _currentZone();
    dataUnreadable = dataUnreadable || _storage.unreadable;
  }

  String _currentZone() => '${now.timeZoneName} ${now.timeZoneOffset}';

  /// Runs changes one at a time. Each one first takes in the notification
  /// buttons pressed since the last.
  Future<void> _run(void Function(AppData d)? change) {
    final result = _queue.then((_) async {
      // Times in memory are fixed instants, on disk they are clock times. After
      // a flight the ones in memory would show this morning's answered dose at
      // another hour, and ask for it again.
      if (_zone != _currentZone() || await _storage.changedElsewhere()) {
        await _load();
      }
      await _apply(change);
      await _sync();
      // A button pressed during the sync may have had its follow-ups put back.
      for (var i = 0; i < 3; i++) {
        if ((await _storage.pendingActions()).isEmpty) break;
        await _apply(null);
        await _sync();
      }
    });
    _queue = result.catchError((_) {});
    return result;
  }

  Future<void> _apply(void Function(AppData d)? change) async {
    final actions = await _storage.pendingActions();
    actions.values.forEach(data.applyAction);
    data.closePastDays(now);
    final photosBefore = _photoNames();
    change?.call(data);
    final photosAfter = _photoNames();
    try {
      await _storage.save(data);
    } catch (_) {
      // Show what is really stored, so trying again doesn't count twice.
      await _load();
      photos.delete(
        photosAfter.difference(photosBefore).difference(_photoNames()),
      );
      notifyListeners();
      rethrow;
    }
    // Only now: a save that failed must leave the old photo in place.
    photos.delete(photosBefore.difference(photosAfter));
    await _storage.removeActions(actions.keys);
    notifyListeners();
  }

  Future<void> _sync() async {
    try {
      await _reminders.sync(planReminders(data, now));
      remindersAllowed = await _reminders.isAllowed();
      reminderError = false;
    } catch (e, st) {
      _reportReminderError(e, st);
    }
    notifyListeners();
  }

  void _reportReminderError(Object e, StackTrace st) {
    reminderError = true;
    FlutterError.reportError(FlutterErrorDetails(exception: e, stack: st));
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

  /// With [keepStock] the stored count wins over the one in [m], so a dose
  /// taken meanwhile stays deducted. A [newPhoto] replaces the one in [m].
  Future<void> saveMedication(
    Medication m, {
    required bool scheduleChanged,
    bool keepStock = false,
    Uint8List? newPhoto,
  }) async {
    await _run(
      (d) => d.saveMedication(
        m.copyWith(
          stock: keepStock ? d.meds[m.id]?.stock : null,
          photo: newPhoto == null ? null : photos.add(newPhoto),
        ),
        now,
        scheduleChanged: scheduleChanged,
      ),
    );
    if (m.frequency != Frequency.asNeeded && remindersAllowed == false) {
      await enableReminders();
    }
  }

  Future<void> saveAppointment(Appointment a) async {
    await _run((d) => d.saveAppointment(a));
    if (a.remindMinutes != null && remindersAllowed == false) {
      await enableReminders();
    }
  }

  Future<void> deleteAppointment(int id) =>
      _run((d) => d.deleteAppointment(id));

  Backup backup() => Backup(
    data,
    now,
    photos: {
      for (final name in _photoNames())
        if (photos.file(name) case final f?) name: f.readAsBytesSync(),
    },
  );

  Future<void> saveReading(HealthReading r) => _run((d) => d.saveReading(r));
  Future<void> deleteReading(int id) => _run((d) => d.deleteReading(id));

  /// Replaces everything on this phone.
  Future<void> restore(Backup backup) async {
    await _run((_) {
      final restored = backup.data;
      for (final m in restored.meds.values.toList()) {
        final photo = photos.available ? backup.photos[m.photo] : null;
        restored.meds[m.id] = m.copyWith(
          photo: photo == null ? '' : photos.add(photo),
        );
      }
      data = restored..resumeFrom(backup.savedAt, now);
    });
    dataUnreadable = false;
    notifyListeners();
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
      if (current?.status != status || at != null) {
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
  Future<void> setNote(DoseLog log, String note) =>
      _run((d) => d.setNote(log, note));
  Future<void> removeAsNeeded(DoseLog log) =>
      _run((d) => d.removeAsNeeded(log));
}
