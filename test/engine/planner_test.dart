import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:pill_reminder/models.dart';
import 'package:pill_reminder/planner.dart';

import 'helpers.dart';

void main() {
  const quiet = Settings(nudges: 0);

  List<DateTime> timesOf(ReminderPlan p) => [
    for (final r in p.reminders)
      if (r.id != keepAliveId) r.at,
  ];

  test('stays within the iOS limit, soonest first, with unique ids', () {
    final data = dataWith([
      for (var i = 0; i < 15; i++)
        med(id: '$i', times: [at(8, i), at(14, i), at(20, i)]),
    ], settings: const Settings(nudges: 3));
    final now = jan(1, 7);
    final plan = planReminders(data, now);
    final all = plan.reminders;
    expect(all, hasLength(64));
    expect(all.map((r) => r.id).toSet(), hasLength(64));
    expect(all.every((r) => r.at.isAfter(now)), isTrue);
    for (var i = 1; i < all.length; i++) {
      expect(all[i].at.isBefore(all[i - 1].at), isFalse);
    }

    // No gap: every dose up to the last planned one has its first alert.
    final first = [
      for (final r in all)
        if (r.at == r.slot) r.at,
    ];
    final due = [
      for (var d = 0; d < 3; d++)
        for (final dose in data.dosesOn(jan(1 + d))) dose.slot,
    ];
    expect(first, due.take(first.length));
    expect(all.last.id, keepAliveId);
    expect(all.last.at.isAfter(first.last), isTrue);
  });

  test('a finished course needs no "open the app" notice', () {
    final data = dataWith([med(end: jan(3))], settings: quiet);
    final plan = planReminders(data, jan(1, 7));
    expect(plan.reminders.map((r) => r.at), [jan(1, 8), jan(2, 8), jan(3, 8)]);
  });

  test('follow-ups cover the next 24 hours and stop once answered', () {
    final data = dataWith([med(end: jan(2))]);
    expect(timesOf(planReminders(data, jan(1, 8, 5))), [
      jan(1, 8, 15),
      jan(1, 8, 30),
      jan(2, 8),
      jan(2, 8, 15),
      jan(2, 8, 30),
    ]);
    data.answer(data.dose(jan(1, 8)), DoseStatus.taken, jan(1, 8, 5));
    final plan = planReminders(data, jan(1, 8, 5));
    expect(timesOf(plan).first, jan(2, 8));
    expect(plan.openSlots, isNot(contains(jan(1, 8))));
  });

  test('no follow-ups for a medication paused or deleted while due', () {
    final data = dataWith([med(), med(id: 'b')])
      ..setPaused('a', true, jan(1, 8, 5))
      ..deleteMedication('b', jan(1, 8, 5));
    final plan = planReminders(data, jan(1, 8, 5));
    expect(plan.reminders, isEmpty);
    expect(plan.openSlots, isEmpty);
  });

  test('a snooze moves the alert and its follow-ups', () {
    final data = dataWith([med(end: jan(1))])..snooze(jan(1, 8), jan(1, 8, 3));
    expect(timesOf(planReminders(data, jan(1, 8, 4))), [
      jan(1, 8, 13),
      jan(1, 8, 28),
      jan(1, 8, 43),
    ]);
  });

  test('a late dose is still followed up after midnight', () {
    final data = dataWith([
      med(times: [at(23, 50)], end: jan(1)),
    ])..closePastDays(jan(2, 0, 1));
    final plan = planReminders(data, jan(2, 0, 1));
    expect(timesOf(plan), [jan(2, 0, 5), jan(2, 0, 20)]);
    expect(plan.openSlots, {jan(1, 23, 50)});
  });

  test('one alert covers medications due together', () {
    final data = dataWith([
      med(end: jan(1), stock: 3),
      med(id: 'b', name: 'Zinc', end: jan(1)),
    ], settings: quiet);
    final r = planReminders(data, jan(1, 7)).reminders.single;
    expect(r.title, 'Time for 2 medications');
    expect(r.body, contains('Aspirin (1 tablet), Zinc (1 tablet)'));
    expect(r.body, contains('Refill soon. Aspirin: 3 tablets left.'));
  });

  test('hidden names appear nowhere', () {
    final data = dataWith([
      med(stock: 1, instructions: 'For the aspirin plan'),
      med(id: 'b', name: 'Zinc', stock: 1, times: [at(9)]),
    ], settings: const Settings(hideNames: true));
    for (final r in planReminders(data, jan(1, 7)).reminders) {
      final text = '${r.title} ${r.body}'.toLowerCase();
      expect(text, isNot(matches('aspirin|zinc|tablet|refill')));
    }
  });

  test('three years of 15 medications stay fast and small', () {
    final data = dataWith([
      for (var i = 0; i < 15; i++)
        med(
          id: '$i',
          name: 'Medication $i',
          times: [at(8), at(20)],
          start: DateTime(2023),
          from: DateTime(2023),
          // Finished, so the planner looks through its whole year ahead.
          end: DateTime(2025, 12, 31),
        ),
    ]);
    for (var d = DateTime(2023); d.isBefore(jan(1)); d = addDays(d, 1)) {
      for (final dose in data.dosesOn(d)) {
        data.answer(
          dose,
          DoseStatus.taken,
          dose.slot.add(const Duration(minutes: 3)),
        );
      }
    }
    data.closePastDays(jan(1, 7));
    expect(data.logs.length, greaterThan(32000));

    final watch = Stopwatch()..start();
    planReminders(data, jan(1, 7));
    final planned = watch.elapsedMilliseconds;
    watch.reset();
    final json = jsonEncode(data.toJson());
    printOnFailure('plan $planned ms, encode ${watch.elapsedMilliseconds} ms');
    // Scanning the whole log for each day took seconds.
    expect(planned, lessThan(250));
    expect(json.length, lessThan(2000000));
  });
}
