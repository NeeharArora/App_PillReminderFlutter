import 'dart:math';

import 'models.dart';

/// One scheduled dose as shown on a day: the live schedule merged with the log.
class Dose {
  const Dose({
    required this.medId,
    required this.name,
    required this.quantity,
    required this.color,
    required this.slot,
    this.log,
    this.med,
  });

  final String medId;
  final String name;
  final String quantity;
  final int color;
  final DateTime slot;
  final DoseLog? log;

  /// Null once the medication has been deleted.
  final Medication? med;

  DoseStatus? get status => log?.status;

  /// Still waiting for an answer. A missed dose can be answered late.
  bool get isOpen => status == null || status == DoseStatus.missed;
}

/// Everything the app stores, and the rules that change it. It knows nothing
/// about Flutter, storage or notifications. The app and the background
/// notification handler both use it.
class AppData {
  AppData({
    Map<String, Medication>? meds,
    Map<String, DoseLog>? logs,
    Map<DateTime, DateTime>? snoozes,
    this.settings = const Settings(),
  }) : meds = meds ?? {},
       logs = logs ?? {},
       snoozes = snoozes ?? {};

  final Map<String, Medication> meds;
  final Map<String, DoseLog> logs;

  /// Scheduled time → when to remind again.
  final Map<DateTime, DateTime> snoozes;
  Settings settings;

  // ---- Reading ----

  static bool runsOn(Medication m, DateTime day) {
    final n = daysBetween(m.startDate, day);
    if (n < 0) return false;
    if (m.endDate != null && daysBetween(day, m.endDate!) < 0) return false;
    return switch (m.frequency) {
      Frequency.daily => true,
      Frequency.weekdays => m.weekdays.contains(day.weekday),
      Frequency.interval => n % m.intervalDays == 0,
      Frequency.cycle => n % (m.cycleOn + m.cycleOff) < m.cycleOn,
      Frequency.asNeeded => false,
    };
  }

  static List<DateTime> _allSlots(Medication m, DateTime day) => runsOn(m, day)
      ? [
          for (final t in m.times)
            DateTime(day.year, day.month, day.day, t ~/ 60, t % 60),
        ]
      : const [];

  static List<DateTime> slotsOn(Medication m, DateTime day) => m.paused
      ? const []
      : _allSlots(m, day).where((s) => !s.isBefore(m.scheduleFrom)).toList();

  List<Dose> dosesOn(DateTime day) {
    final d = dayOf(day);
    final result = <String, Dose>{};
    for (final m in meds.values) {
      for (final slot in slotsOn(m, d)) {
        result[DoseLog.slotKey(m.id, slot)] = Dose(
          medId: m.id,
          name: m.title,
          quantity: m.form.quantity(m.amount),
          color: m.color,
          slot: slot,
          med: m,
        );
      }
    }
    for (final log in logs.values) {
      if (log.asNeeded || log.day != d) continue;
      result[log.key] = Dose(
        medId: log.medId,
        name: log.name,
        quantity: log.quantity,
        color: log.color,
        slot: log.slot!,
        log: log,
        med: meds[log.medId],
      );
    }
    return result.values.toList()..sort((a, b) {
      final c = a.slot.compareTo(b.slot);
      return c != 0 ? c : a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
  }

  List<DoseLog> asNeededOn(DateTime day) =>
      logs.values.where((l) => l.asNeeded && l.day == dayOf(day)).toList()
        ..sort((a, b) => a.at.compareTo(b.at));

  /// Taken and total scheduled doses over [days] days ending at [now].
  /// Doses still open today are left out: they are not missed yet.
  ({int taken, int total}) adherence(DateTime now, int days, {String? medId}) {
    final from = addDays(dayOf(now), 1 - days);
    var taken = 0, total = 0;
    for (final l in logs.values) {
      if (l.asNeeded || l.day.isBefore(from) || l.day.isAfter(dayOf(now))) {
        continue;
      }
      if (medId != null && l.medId != medId) continue;
      total++;
      if (l.status == DoseStatus.taken) taken++;
    }
    return (taken: taken, total: total);
  }

  /// Whole days the supply lasts, or null when that can't be worked out.
  int? daysOfSupply(Medication m, DateTime now) {
    if (m.stock == null ||
        m.paused ||
        m.amount <= 0 ||
        m.frequency == Frequency.asNeeded) {
      return null;
    }
    var left = m.stock!;
    for (var i = 0; i < 366; i++) {
      final day = addDays(dayOf(now), i);
      for (final slot in slotsOn(m, day)) {
        final log = logs[DoseLog.slotKey(m.id, slot)];
        if (log != null && log.status != DoseStatus.missed) continue;
        left -= m.amount;
        if (left < 0) return i;
      }
    }
    return null;
  }

  // ---- Changing ----

  /// Writes unanswered doses before [until] to the log as missed, then moves
  /// the live schedule's start to [until].
  void _close(Medication m, DateTime until) {
    if (!until.isAfter(m.scheduleFrom)) return;
    for (
      var day = dayOf(m.scheduleFrom);
      !day.isAfter(until);
      day = addDays(day, 1)
    ) {
      for (final slot in slotsOn(m, day)) {
        if (!slot.isBefore(until)) continue;
        logs.putIfAbsent(
          DoseLog.slotKey(m.id, slot),
          () => _entry(m, DoseStatus.missed, slot, slot),
        );
      }
    }
    meds[m.id] = m.copyWith(scheduleFrom: until);
  }

  void closePastDays(DateTime now) {
    for (final m in meds.values.toList()) {
      _close(m, dayOf(now));
    }
    snoozes.removeWhere((slot, _) => slot.isBefore(addDays(dayOf(now), -1)));
  }

  /// Adds or replaces a medication. With [scheduleChanged] the new schedule
  /// starts now, less the doses already answered today: moving a once-a-day
  /// 08:00 dose to 21:00 after taking it must not ask for a second one.
  void saveMedication(
    Medication m,
    DateTime now, {
    bool scheduleChanged = true,
  }) {
    final old = meds[m.id];
    if (old == null) {
      meds[m.id] = m.copyWith(scheduleFrom: floorMinute(now));
      return;
    }
    if (!scheduleChanged) {
      meds[m.id] = m.copyWith(scheduleFrom: old.scheduleFrom);
      return;
    }
    _close(old, now);
    var from = now;
    final answered = logs.values
        .where(
          (l) =>
              l.medId == m.id &&
              !l.asNeeded &&
              l.day == dayOf(now) &&
              l.status != DoseStatus.missed,
        )
        .length;
    final today = _allSlots(m, dayOf(now));
    if (answered > 0 && today.isNotEmpty) {
      final last = today[min(answered, today.length) - 1];
      final after = last.add(const Duration(minutes: 1));
      if (after.isAfter(from)) from = after;
    }
    meds[m.id] = m.copyWith(scheduleFrom: from);
  }

  void setPaused(String medId, bool paused, DateTime now) {
    final m = meds[medId];
    if (m == null || m.paused == paused) return;
    // _close is a no-op on a paused medication's slots, so resuming doesn't
    // mark the paused days as missed.
    _close(m, now);
    meds[medId] = meds[medId]!.copyWith(paused: paused);
  }

  void deleteMedication(String medId, DateTime now) {
    final m = meds[medId];
    if (m == null) return;
    _close(m, now);
    meds.remove(medId);
  }

  DoseLog _entry(
    Medication m,
    DoseStatus status,
    DateTime? slot,
    DateTime at, [
    double deducted = 0,
  ]) => DoseLog(
    medId: m.id,
    name: m.title,
    quantity: m.form.quantity(m.amount),
    color: m.color,
    status: status,
    slot: slot,
    at: at,
    deducted: deducted,
  );

  double _deduct(Medication? m) {
    if (m?.stock == null) return 0;
    final used = min(m!.stock!, m.amount);
    meds[m.id] = m.copyWith(stock: m.stock! - used);
    return used;
  }

  void _putBack(DoseLog log) {
    final m = meds[log.medId];
    if (m?.stock == null || log.deducted == 0) return;
    meds[m!.id] = m.copyWith(stock: m.stock! + log.deducted);
  }

  /// Records an answer for a scheduled dose, replacing any earlier answer.
  void answer(Dose dose, DoseStatus status, DateTime at) {
    if (dose.log != null) _putBack(dose.log!);
    final log = DoseLog(
      medId: dose.medId,
      name: dose.name,
      quantity: dose.quantity,
      color: dose.color,
      slot: dose.slot,
      status: status,
      at: at,
      deducted: status == DoseStatus.taken ? _deduct(meds[dose.medId]) : 0,
    );
    logs[log.key] = log;
  }

  void undo(Dose dose, DateTime now) {
    final log = dose.log;
    if (log == null) return;
    _putBack(log);
    logs.remove(log.key);
    final m = meds[dose.medId];
    // Before scheduleFrom only the log knows about the dose, so keep it there.
    if (m == null || m.paused || dose.slot.isBefore(m.scheduleFrom)) {
      logs[log.key] = DoseLog(
        medId: log.medId,
        name: log.name,
        quantity: log.quantity,
        color: log.color,
        slot: log.slot,
        status: DoseStatus.missed,
        at: log.slot!,
      );
    }
  }

  void takeAsNeeded(String medId, DateTime at) {
    final m = meds[medId];
    if (m == null) return;
    final log = _entry(m, DoseStatus.taken, null, at, _deduct(m));
    logs[log.key] = log;
  }

  void removeAsNeeded(DoseLog log) {
    if (logs.remove(log.key) != null) _putBack(log);
  }

  void refill(String medId, double quantity) {
    final m = meds[medId];
    if (m == null) return;
    meds[medId] = m.copyWith(stock: (m.stock ?? 0) + quantity);
  }

  void snooze(DateTime slot, DateTime now) =>
      snoozes[slot] = now.add(Duration(minutes: settings.snoozeMinutes));

  /// Applies a notification button to every open dose at that time. Applying
  /// the same action twice changes nothing.
  void applyAction(ReminderAction a) {
    if (a.kind == ActionKind.snooze) {
      snooze(a.slot, a.at);
      return;
    }
    final status = a.kind == ActionKind.taken
        ? DoseStatus.taken
        : DoseStatus.skipped;
    for (final dose in dosesOn(a.slot)) {
      if (dose.slot == a.slot && dose.isOpen) answer(dose, status, a.at);
    }
  }

  Map<String, Object?> toJson() => {
    'version': 1,
    'meds': [for (final m in meds.values) m.toJson()],
    'logs': [for (final l in logs.values) l.toJson()],
    'snoozes': {
      for (final e in snoozes.entries)
        e.key.toIso8601String(): e.value.toIso8601String(),
    },
    'settings': settings.toJson(),
  };

  factory AppData.fromJson(Map<String, dynamic> j) {
    final data = AppData(
      settings: Settings.fromJson(j['settings'] as Map<String, dynamic>),
    );
    for (final m in j['meds'] as List) {
      final med = Medication.fromJson(m as Map<String, dynamic>);
      data.meds[med.id] = med;
    }
    for (final l in j['logs'] as List) {
      final log = DoseLog.fromJson(l as Map<String, dynamic>);
      data.logs[log.key] = log;
    }
    (j['snoozes'] as Map<String, dynamic>).forEach(
      (k, v) => data.snoozes[DateTime.parse(k)] = DateTime.parse(v as String),
    );
    return data;
  }
}

enum ActionKind { taken, skip, snooze }

/// A button pressed on a notification.
class ReminderAction {
  const ReminderAction(this.kind, this.slot, this.at);
  final ActionKind kind;
  final DateTime slot;
  final DateTime at;

  Map<String, Object?> toJson() => {
    'kind': kind.name,
    'slot': slot.toIso8601String(),
    'at': at.toIso8601String(),
  };

  factory ReminderAction.fromJson(Map<String, dynamic> j) => ReminderAction(
    ActionKind.values.byName(j['kind'] as String),
    DateTime.parse(j['slot'] as String),
    DateTime.parse(j['at'] as String),
  );
}
