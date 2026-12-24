import 'dart:collection';
import 'dart:math';

import 'health.dart';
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

  /// Open, and the medication is still in use. Reminders stop, and a button on
  /// a shared alert no longer counts, once it is paused or deleted.
  bool get isDue => isOpen && med != null && !med!.paused;
}

/// Why another as-needed dose should wait.
class DoseLimit {
  const DoseLimit(this.until, {required this.tooMany});

  /// When the next dose fits the limits again.
  final DateTime until;

  /// The daily maximum is reached, rather than the last dose being too recent.
  final bool tooMany;
}

/// Everything the app stores, and the rules that change it. It knows nothing
/// about Flutter, storage or notifications. The app and the background
/// notification handler both use it.
class AppData {
  AppData({
    Map<String, Medication>? meds,
    Map<String, DoseLog>? logs,
    Map<DateTime, DateTime>? snoozes,
    Map<int, Appointment>? appointments,
    Map<int, HealthReading>? readings,
    this.settings = const Settings(),
  }) : meds = meds ?? {},
       snoozes = snoozes ?? {},
       appointments = appointments ?? {},
       readings = readings ?? {} {
    logs?.values.forEach(_put);
  }

  final Map<String, Medication> meds;
  final _logs = <String, DoseLog>{};
  final _logsByDay = <DateTime, Map<String, DoseLog>>{};

  /// Read only: changes go through the methods below, which keep the day index
  /// and the supply right.
  late final Map<String, DoseLog> logs = UnmodifiableMapView(_logs);

  /// Scheduled time → when to remind again.
  final Map<DateTime, DateTime> snoozes;
  final Map<int, Appointment> appointments;
  final Map<int, HealthReading> readings;
  Settings settings;

  // ---- Reading ----

  Iterable<DoseLog> _logsOn(DateTime day) =>
      _logsByDay[dayOf(day)]?.values ?? const [];

  static bool runsOn(Medication m, DateTime day) {
    final n = daysBetween(m.startDate, day);
    if (n < 0) return false;
    if (m.endDate != null && daysBetween(day, m.endDate!) < 0) return false;
    return switch (m.frequency) {
      Frequency.daily => true,
      Frequency.weekdays => m.weekdays.contains(day.weekday),
      Frequency.interval => n % max(1, m.intervalDays) == 0,
      Frequency.cycle => n % max(1, m.cycleOn + m.cycleOff) < m.cycleOn,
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
    for (final log in _logsOn(d)) {
      if (log.asNeeded) continue;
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
      _logsOn(day).where((l) => l.asNeeded).toList()
        ..sort((a, b) => a.at.compareTo(b.at));

  List<Appointment> get appointmentsByTime =>
      appointments.values.toList()..sort((a, b) => a.at.compareTo(b.at));

  List<Appointment> appointmentsOn(DateTime day) =>
      appointmentsByTime.where((a) => dayOf(a.at) == dayOf(day)).toList();

  /// Newest first.
  List<HealthReading> readingsOf(HealthKind kind) =>
      readings.values.where((r) => r.kind == kind).toList()..sort((a, b) {
        final c = b.at.compareTo(a.at);
        return c != 0 ? c : b.id.compareTo(a.id);
      });

  /// The limit another dose of [m] would break now, or null if it fits.
  DoseLimit? asNeededLimit(Medication m, DateTime now) {
    final hours = m.hoursBetween, most = m.maxPerDay;
    if (hours == null && most == null) return null;
    // By the time taken. A scheduled dose may be filed under a nearby day.
    final taken = [
      for (var i = -1; i <= 4; i++)
        for (final l in _logsOn(addDays(now, -i)))
          if (l.medId == m.id && l.status == DoseStatus.taken) l.at,
    ]..sort();
    if (taken.isEmpty) return null;
    DoseLimit? limit;
    if (hours != null) {
      final until = taken.last.add(Duration(hours: hours));
      if (until.isAfter(now)) limit = DoseLimit(until, tooMany: false);
    }
    if (most != null && taken.length >= most) {
      final until = taken[taken.length - most].add(const Duration(hours: 24));
      if (until.isAfter(now) && !(limit?.until.isAfter(until) ?? false)) {
        limit = DoseLimit(until, tooMany: true);
      }
    }
    return limit;
  }

  /// Editing or pausing writes today's overdue doses to the log, but they only
  /// count as missed once the day is over.
  static bool isFinal(DoseLog l, DateTime now) =>
      l.status != DoseStatus.missed || l.day.isBefore(dayOf(now));

  /// Taken and total scheduled doses over [days] days ending at [now].
  /// Doses still open today are left out: they are not missed yet.
  ({int taken, int total}) adherence(DateTime now, int days, {String? medId}) {
    var taken = 0, total = 0;
    for (var i = 0; i < days; i++) {
      for (final l in _logsOn(addDays(now, -i))) {
        if (l.asNeeded || !isFinal(l, now)) continue;
        if (medId != null && l.medId != medId) continue;
        total++;
        if (l.status == DoseStatus.taken) taken++;
      }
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

  /// Time for a refill. A course that ends before the supply does needs none.
  bool isLow(Medication m, DateTime now) =>
      m.tracksStock &&
      m.stock! <= m.refillAt &&
      !m.paused &&
      (m.endDate == null || daysOfSupply(m, now) != null);

  // ---- Changing ----

  void _put(DoseLog log) {
    _logs[log.key] = log;
    (_logsByDay[log.day] ??= {})[log.key] = log;
  }

  DoseLog? _remove(String key) {
    final log = _logs.remove(key);
    if (log != null) _logsByDay[log.day]?.remove(key);
    return log;
  }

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
        if (!_logs.containsKey(DoseLog.slotKey(m.id, slot))) {
          _put(_entry(m, DoseStatus.missed, slot, slot));
        }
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
  /// 08:00 dose to 21:00 after taking it must not ask for a second one. If the
  /// 08:00 dose is still unanswered, 21:00 takes its place.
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
    if (scheduleChanged) {
      _close(old, now);
      final open = _openOn(m.id, now);
      meds[m.id] = m;
      _restart(m, now, open);
    } else {
      meds[m.id] = m.copyWith(scheduleFrom: old.scheduleFrom);
    }
    // What is still open today follows the new name and amount.
    for (final log in _missedToday(m.id, now)) {
      _put(_entry(m, DoseStatus.missed, log.slot, log.slot!));
    }
  }

  int _openOn(String medId, DateTime day) =>
      dosesOn(day).where((d) => d.medId == medId && d.isOpen).length;

  Iterable<DoseLog> _today(String medId, DateTime now) =>
      _logsOn(now).where((l) => l.medId == medId && !l.asNeeded);

  List<DoseLog> _missedToday(String medId, DateTime now) =>
      _today(medId, now).where((l) => l.status == DoseStatus.missed).toList()
        ..sort((a, b) => a.slot!.compareTo(b.slot!));

  /// Starts [m]'s schedule now, so that today asks for no more doses than it
  /// should, and for none fewer than the [open] ones it was still waiting for.
  void _restart(Medication m, DateTime now, int open) {
    final logged = _today(m.id, now).length;
    final missed = _missedToday(m.id, now);
    final answered = logged - missed.length;
    final today = _allSlots(m, now);
    final unlogged = today
        .where((s) => !_logs.containsKey(DoseLog.slotKey(m.id, s)))
        .toList();
    // Doses answered at a time that is gone now use up the first new times.
    final moved = _today(m.id, now)
        .where((l) => l.status != DoseStatus.missed && !today.contains(l.slot))
        .length;
    final covered = unlogged.take(moved);
    final rest = unlogged.skip(moved).toList();
    var first = rest.indexWhere((s) => !s.isBefore(now));
    if (first < 0) first = rest.length;
    final upcoming = rest.length - first;
    // An open 20:00 dose moved to 09:00 when it is already 10:00 is overdue,
    // not gone.
    final expected = min(open, today.length - answered);
    while (first > 0 && rest.length - first + missed.length < expected) {
      first--;
    }

    var from = now;
    if (covered.isNotEmpty) {
      final after = covered.last.add(const Duration(minutes: 1));
      if (after.isAfter(from)) from = after;
    }
    if (first < rest.length && rest[first].isBefore(from)) from = rest[first];
    meds[m.id] = m.copyWith(scheduleFrom: from);

    // Doses still to come take the place of the ones that are overdue.
    final extra = min(upcoming, max(0, logged + upcoming - today.length));
    missed.take(extra).forEach((l) => _remove(l.key));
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

  /// Stops 0.1 + 0.2 style remainders from building up in the supply.
  static double _round(double n) => (n * 10000).roundToDouble() / 10000;

  double _deduct(Medication? m) {
    if (m?.stock == null) return 0;
    final used = min(m!.stock!, m.amount);
    meds[m.id] = m.copyWith(stock: _round(m.stock! - used));
    return used;
  }

  void _putBack(DoseLog log) {
    final m = meds[log.medId];
    if (m?.stock == null || log.deducted == 0) return;
    meds[m!.id] = m.copyWith(stock: _round(m.stock! + log.deducted));
  }

  /// Records an answer for a scheduled dose, replacing any earlier answer.
  void answer(Dose dose, DoseStatus status, DateTime at) {
    final old = dose.log;
    // Correcting the time uses nothing more, whatever the amount is by now.
    final sameUse =
        old?.status == DoseStatus.taken && status == DoseStatus.taken;
    if (old != null && !sameUse) _putBack(old);
    _put(
      DoseLog(
        medId: dose.medId,
        name: dose.name,
        quantity: dose.quantity,
        color: dose.color,
        slot: dose.slot,
        status: status,
        at: at,
        deducted: sameUse
            ? old!.deducted
            : status == DoseStatus.taken
            ? _deduct(meds[dose.medId])
            : 0,
        note: old?.note ?? '',
      ),
    );
  }

  /// Only an answered dose has a note, scheduled or not.
  void setNote(DoseLog log, String note) {
    final current = _logs[log.key];
    if (current == null || current.status == DoseStatus.missed) return;
    _put(current.withNote(note));
  }

  void undo(Dose dose, DateTime now) {
    final log = dose.log;
    if (log == null) return;
    _putBack(log);
    _remove(log.key);
    final m = meds[dose.medId];
    // Before scheduleFrom only the log knows about the dose, so keep it there.
    if (m == null || m.paused || dose.slot.isBefore(m.scheduleFrom)) {
      _put(
        DoseLog(
          medId: log.medId,
          name: log.name,
          quantity: log.quantity,
          color: log.color,
          slot: log.slot,
          status: DoseStatus.missed,
          at: log.slot!,
        ),
      );
      // It was moved to later today after being answered: ask for it then.
      if (m != null && !m.paused && log.day == dayOf(now)) {
        _restart(m, now, _openOn(m.id, now));
      }
    }
  }

  void takeAsNeeded(String medId, DateTime at) {
    final m = meds[medId];
    if (m == null) return;
    _put(_entry(m, DoseStatus.taken, null, at, _deduct(m)));
  }

  void removeAsNeeded(DoseLog log) {
    final removed = _remove(log.key);
    if (removed != null) _putBack(removed);
  }

  int get nextAppointmentId => appointments.keys.fold(0, max) + 1;

  void saveAppointment(Appointment a) => appointments[a.id] = a;

  void deleteAppointment(int id) => appointments.remove(id);

  int get nextReadingId => readings.keys.fold(0, max) + 1;

  /// The unit of a new reading is kept for the next one.
  void saveReading(HealthReading r) {
    final isNew = !readings.containsKey(r.id);
    readings[r.id] = r;
    if (isNew && r.unit != null) {
      settings = settings.copyWith(
        healthUnits: {...settings.healthUnits, r.kind: r.unit!},
      );
    }
  }

  void deleteReading(int id) => readings.remove(id);

  /// Makes data from a backup safe to use now. What happened after an older
  /// backup is unknown, so those doses are neither missed nor asked for.
  void resumeFrom(DateTime savedAt, DateTime now) {
    snoozes.clear();
    if (dayOf(savedAt) == dayOf(now)) return;
    for (final m in meds.values.toList()) {
      if (m.scheduleFrom.isBefore(now)) {
        meds[m.id] = m.copyWith(scheduleFrom: floorMinute(now));
      }
    }
  }

  void refill(String medId, double quantity) {
    final m = meds[medId];
    if (m == null) return;
    meds[medId] = m.copyWith(stock: _round((m.stock ?? 0) + quantity));
  }

  /// Only for a dose that is already due: snoozing a later one would move its
  /// reminder forward.
  void snooze(DateTime slot, DateTime now) {
    final until = now.add(Duration(minutes: settings.snoozeMinutes));
    final current = snoozes[slot];
    if (slot.isAfter(now) || (current?.isAfter(until) ?? false)) return;
    snoozes[slot] = until;
  }

  /// Applies a notification button to every due dose at that time. Applying
  /// the same action twice changes nothing, and answered doses stay as they
  /// are: the answer in the app may be newer.
  void applyAction(ReminderAction a) {
    if (a.kind == ActionKind.snooze) {
      snooze(a.slot, a.at);
      return;
    }
    final status = a.kind == ActionKind.taken
        ? DoseStatus.taken
        : DoseStatus.skipped;
    for (final dose in dosesOn(a.slot)) {
      if (dose.slot == a.slot && dose.isDue) answer(dose, status, a.at);
    }
  }

  Map<String, Object?> toJson() => {
    'version': 1,
    'meds': [for (final m in meds.values) m.toJson()],
    'logs': _logsToJson(),
    'snoozes': {
      for (final e in snoozes.entries)
        e.key.toIso8601String(): e.value.toIso8601String(),
    },
    'settings': settings.toJson(),
    'appointments': [for (final a in appointments.values) a.toJson()],
    'readings': [for (final r in readings.values) r.toJson()],
  };

  /// Years of doses have to stay small, because iOS preferences are not made
  /// for more than about 4 MB. So the text is stored once per group and each
  /// dose is one short row: scheduled time, status, answer time, units used, note.
  /// The last ones are left out when there is nothing to store.
  List<Object?> _logsToJson() {
    final groups = <(String, String, String, int), List<Object?>>{};
    for (final l in _logs.values) {
      (groups[(l.medId, l.name, l.quantity, l.color)] ??= []).add([
        l.slot == null ? null : _toWall(l.slot!) ~/ _minute,
        l.status.index,
        if (l.at != l.slot || l.deducted != 0 || l.note.isNotEmpty)
          _toWall(l.at),
        if (l.deducted != 0 || l.note.isNotEmpty) l.deducted,
        if (l.note.isNotEmpty) l.note,
      ]);
    }
    return [
      for (final MapEntry(key: (id, name, quantity, color), value: rows)
          in groups.entries)
        {
          'medId': id,
          'name': name,
          'quantity': quantity,
          'color': color,
          'doses': rows,
        },
    ];
  }

  static const _minute = 60000000;

  /// The clock face as a number, whatever the time zone.
  static int _toWall(DateTime t) => DateTime.utc(
    t.year,
    t.month,
    t.day,
    t.hour,
    t.minute,
    t.second,
    t.millisecond,
    t.microsecond,
  ).microsecondsSinceEpoch;

  static DateTime _fromWall(int n) {
    final t = DateTime.fromMicrosecondsSinceEpoch(n, isUtc: true);
    return DateTime(
      t.year,
      t.month,
      t.day,
      t.hour,
      t.minute,
      t.second,
      t.millisecond,
      t.microsecond,
    );
  }

  factory AppData.fromJson(Map<String, dynamic> j) {
    final data = AppData(
      settings: Settings.fromJson(j['settings'] as Map<String, dynamic>),
    );
    for (final m in j['meds'] as List) {
      final med = Medication.fromJson(m as Map<String, dynamic>);
      data.meds[med.id] = med;
    }
    // Missing in data saved by the first version.
    for (final a in j['appointments'] as List? ?? const []) {
      data.saveAppointment(Appointment.fromJson(a as Map<String, dynamic>));
    }
    for (final r in j['readings'] as List? ?? const []) {
      final reading = HealthReading.fromJson(r as Map<String, dynamic>);
      data.readings[reading.id] = reading;
    }
    for (final group in (j['logs'] as List).cast<Map<String, dynamic>>()) {
      for (final row in (group['doses'] as List).cast<List<dynamic>>()) {
        final slot = row[0] == null
            ? null
            : _fromWall((row[0] as int) * _minute);
        data._put(
          DoseLog(
            medId: group['medId'] as String,
            name: group['name'] as String,
            quantity: group['quantity'] as String,
            color: group['color'] as int,
            slot: slot,
            status: DoseStatus.values[row[1] as int],
            at: row.length > 2 ? _fromWall(row[2] as int) : slot!,
            deducted: row.length > 3 ? (row[3] as num).toDouble() : 0,
            note: row.length > 4 ? row[4] as String : '',
          ),
        );
      }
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
