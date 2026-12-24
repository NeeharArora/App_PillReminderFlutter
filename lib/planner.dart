import 'dart:math';

import 'package:intl/intl.dart';

import 'app_data.dart';
import 'models.dart';

class PlannedReminder {
  const PlannedReminder({
    required this.id,
    required this.at,
    required this.title,
    required this.body,
    this.slot,
  });

  final int id;
  final DateTime at;
  final String title;
  final String body;

  /// The scheduled time it is about, or null when it isn't about a dose.
  final DateTime? slot;
}

class ReminderPlan {
  const ReminderPlan(this.reminders, this.openSlots, this.openIds);
  final List<PlannedReminder> reminders;

  /// Recent times with unanswered doses. Alerts on screen for any other time
  /// are out of date.
  final Set<DateTime> openSlots;

  /// Alerts for appointments still to come, which stay on screen as well.
  final Set<int> openIds;
}

/// iOS keeps at most 64 pending notifications per app and silently drops the
/// rest, so this decides which ones to register. One is held back for the
/// "open the app" notice.
const maxPending = 63;
const _maxNudges = 20;
const _maxAppointments = 10;
const _horizonDays = 365;
const keepAliveId = 1;

/// Far below the ids of doses, which count minutes since 1970.
int appointmentReminderId(Appointment a) => 100 + a.id;

/// Stable per scheduled time, so scheduling again replaces instead of adding.
int reminderId(DateTime slot, int step) =>
    DateTime.utc(
          slot.year,
          slot.month,
          slot.day,
          slot.hour,
          slot.minute,
        ).millisecondsSinceEpoch ~/
        60000 *
        4 +
    step;

ReminderPlan planReminders(AppData data, DateTime now) {
  final s = data.settings;
  final today = dayOf(now);
  final openSlots = <DateTime>{};
  final first = <PlannedReminder>[];
  final nudges = <PlannedReminder>[];
  var truncated = false;

  // Yesterday is included for a late-evening dose still being chased.
  for (var i = -1; i < _horizonDays && !truncated; i++) {
    final bySlot = <DateTime, List<Dose>>{};
    for (final dose in data.dosesOn(addDays(today, i))) {
      if (dose.isDue) (bySlot[dose.slot] ??= []).add(dose);
    }
    for (final MapEntry(key: slot, value: doses) in bySlot.entries) {
      if (i <= 0) openSlots.add(slot);
      final start = data.snoozes[slot] ?? slot;
      if (start.isAfter(now)) {
        if (first.length == maxPending) {
          truncated = true;
          break;
        }
        first.add(_reminder(data, doses, slot, start, 0));
      }
      if (start.isAfter(now.add(const Duration(hours: 24)))) continue;
      for (var n = 1; n <= min(s.nudges, 3); n++) {
        final at = start.add(Duration(minutes: n * s.nudgeMinutes));
        if (at.isAfter(now)) nudges.add(_reminder(data, doses, slot, at, n));
      }
    }
  }

  int byTime(PlannedReminder a, PlannedReminder b) => a.at.compareTo(b.at);
  first.sort(byTime);
  nudges.sort(byTime);
  final keptNudges = nudges.take(_maxNudges).toList();
  final upcoming = data.appointmentsByTime
      .where((a) => a.at.isAfter(now))
      .toList();
  final appointments = [
    for (final a in upcoming)
      if (a.remindAt?.isAfter(now) ?? false) _appointment(a, s.hideNames),
  ]..sort(byTime);
  final keptAppointments = appointments.take(_maxAppointments).toList();
  final room = maxPending - keptNudges.length - keptAppointments.length;
  final kept = first.take(room).toList();
  final continues =
      truncated ||
      first.length > room ||
      data.meds.values.any(
        (m) =>
            !m.paused &&
            m.frequency != Frequency.asNeeded &&
            (m.endDate == null ||
                m.endDate!.isAfter(addDays(today, _horizonDays))),
      );
  return ReminderPlan(
    [
      ...kept,
      ...keptNudges,
      ...keptAppointments,
      if (continues && kept.isNotEmpty)
        PlannedReminder(
          id: keepAliveId,
          at: kept.last.at.add(const Duration(minutes: 1)),
          title: 'Open Pill Reminder to keep your reminders on',
          body:
              'This was the last one set up on this phone. '
              'Opening the app sets up the next ones.',
        ),
    ]..sort(byTime),
    openSlots,
    {for (final a in upcoming) appointmentReminderId(a)},
  );
}

PlannedReminder _appointment(Appointment a, bool hideNames) => PlannedReminder(
  id: appointmentReminderId(a),
  at: a.remindAt!,
  title: hideNames ? 'You have an appointment' : 'Appointment: ${a.title}',
  body: [
    DateFormat('EEEE, MMM d').add_jm().format(a.at),
    if (!hideNames && a.place.isNotEmpty) a.place,
  ].join(' · '),
);

PlannedReminder _reminder(
  AppData data,
  List<Dose> doses,
  DateTime slot,
  DateTime at,
  int step,
) {
  final late = step > 0;
  final one = doses.length == 1;
  final String title;
  String body;
  if (data.settings.hideNames) {
    title = late ? 'Still to take' : 'Time for your medication';
    body = one ? '1 medication' : '${doses.length} medications';
  } else {
    title = one
        ? '${late ? 'Still to take' : 'Time to take'}: ${doses.single.name}'
        : late
        ? 'Still to take: ${doses.length} medications'
        : 'Time for ${doses.length} medications';
    body = one
        ? [
            doses.single.quantity,
            if (doses.single.med?.instructions.isNotEmpty ?? false)
              doses.single.med!.instructions,
          ].join(' · ')
        : doses.map((d) => '${d.name} (${d.quantity})').join(', ');
    final low = [
      for (final d in doses)
        if (d.med != null && data.isLow(d.med!, at))
          '${d.name}: ${d.med!.form.quantity(d.med!.stock!)} left',
    ];
    if (low.isNotEmpty) body += '\nRefill soon. ${low.join(', ')}.';
  }
  return PlannedReminder(
    id: reminderId(slot, step),
    at: at,
    title: title,
    body: body,
    slot: slot,
  );
}
