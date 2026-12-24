import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:pill_reminder/app_data.dart';
import 'package:pill_reminder/models.dart';

import 'helpers.dart';

void main() {
  group('schedule', () {
    List<int> days(Medication m) => [
      for (var d = 1; d <= 14; d++)
        if (AppData.slotsOn(m, jan(d)).isNotEmpty) d,
    ];

    test('each frequency falls on the right days', () {
      expect(days(med()), [for (var d = 1; d <= 14; d++) d]);
      // 1 January 2026 is a Thursday.
      expect(days(med(frequency: Frequency.weekdays, weekdays: {1, 4})), [
        1,
        5,
        8,
        12,
      ]);
      expect(days(med(frequency: Frequency.interval, intervalDays: 3)), [
        1,
        4,
        7,
        10,
        13,
      ]);
      expect(days(med(frequency: Frequency.cycle, cycleOn: 3, cycleOff: 2)), [
        1,
        2,
        3,
        6,
        7,
        8,
        11,
        12,
        13,
      ]);
      expect(days(med(frequency: Frequency.asNeeded)), isEmpty);
    });

    test('start and end dates are both inclusive', () {
      expect(days(med(start: jan(3), end: jan(5))), [3, 4, 5]);
    });

    test('daylight saving neither moves nor drops a dose', () {
      if (DateTime(2026, 3, 8).timeZoneOffset ==
          DateTime(2026, 3, 9).timeZoneOffset) {
        markTestSkipped('Run with TZ=America/New_York');
        return;
      }
      final m = med(
        frequency: Frequency.interval,
        start: DateTime(2026, 3, 6),
        from: DateTime(2026, 3, 6),
        times: [at(2, 30), at(8)],
      );
      expect(AppData.slotsOn(m, DateTime(2026, 3, 7)), isEmpty);
      final changeDay = AppData.slotsOn(m, DateTime(2026, 3, 8));
      expect(changeDay, hasLength(2));
      expect(changeDay.last, DateTime(2026, 3, 8, 8));
      expect(AppData.slotsOn(m, DateTime(2026, 3, 9)), isEmpty);
      expect(AppData.slotsOn(m, DateTime(2026, 11, 1)), hasLength(2));

      final data = dataWith([m])..closePastDays(DateTime(2026, 3, 11));
      expect(data.logs, hasLength(6));
    });
  });

  group('history', () {
    test('unanswered past doses become missed, today stays open', () {
      final data = dataWith([med()])..closePastDays(jan(4, 12));
      expect(data.logs.values.map((l) => l.slot), [
        jan(1, 8),
        jan(2, 8),
        jan(3, 8),
      ]);
      expect(data.dose(jan(4, 8)).status, isNull);
      expect(data.adherence(jan(4, 12), 30), (taken: 0, total: 3));
    });

    test('paused days are not missed', () {
      final data = dataWith([med()]);
      data.setPaused('a', true, jan(2, 7));
      data.closePastDays(jan(5, 9));
      data.setPaused('a', false, jan(5, 9));
      data.closePastDays(jan(7, 9));
      expect(data.logs.values.map((l) => l.slot), [jan(1, 8), jan(6, 8)]);
    });

    test('deleting keeps history and schedules nothing more', () {
      final data = dataWith([med()]);
      data.answer(data.dose(jan(1, 8)), DoseStatus.taken, jan(1, 8));
      data.deleteMedication('a', jan(2, 7));
      expect(data.dose(jan(1, 8)).name, 'Aspirin');
      expect(data.dosesOn(jan(2)), isEmpty);
    });
  });

  group('editing the schedule', () {
    test('after taking the dose, a later time today is not asked for', () {
      final data = dataWith([med(stock: 10)]);
      data.answer(data.dose(jan(1, 8)), DoseStatus.taken, jan(1, 8));
      final edited = med(times: [at(21)], stock: 9);
      data.saveMedication(edited, jan(1, 9));
      expect(data.openTimes(jan(1)), isEmpty);
      expect(data.dose(jan(1, 8)).status, DoseStatus.taken);
      expect(data.openTimes(jan(2)), [at(21)]);
      // Saving twice must not bring it back.
      data.saveMedication(edited, jan(1, 10));
      expect(data.openTimes(jan(1)), isEmpty);
    });

    test('an unanswered dose moved to later is due once, not twice', () {
      final data = dataWith([med()]);
      data.saveMedication(med(times: [at(21)]), jan(1, 8, 5));
      expect(data.openTimes(jan(1)), [at(21)]);
    });

    test('an unanswered dose without a replacement stays due', () {
      final data = dataWith([med()]);
      data.saveMedication(med(times: [at(7)], amount: 2), jan(1, 8, 5));
      expect(data.openTimes(jan(1)), [at(8)]);
      expect(data.dose(jan(1, 8)).quantity, '2 tablets');
    });

    test('adding a time keeps this morning and adds the evening', () {
      final data = dataWith([med()]);
      data.saveMedication(med(times: [at(8), at(20)]), jan(1, 8, 5));
      expect(data.openTimes(jan(1)), [at(8), at(20)]);
      data.answer(data.dose(jan(1, 8)), DoseStatus.taken, jan(1, 8, 6));
      data.saveMedication(med(times: [at(9), at(20)]), jan(1, 8, 7));
      expect(data.openTimes(jan(1)), [at(20)]);
    });

    test('a dose taken ahead of time does not hide a missed one', () {
      final times = [at(8), at(20)];
      final data = dataWith([med(times: times)]);
      data.answer(data.dose(jan(1, 20)), DoseStatus.taken, jan(1, 10));
      data.saveMedication(med(times: times, end: jan(9)), jan(1, 11));
      expect(data.openTimes(jan(1)), [at(8)]);
    });

    test('a dose taken ahead of time does not hide one still to come', () {
      final times = [at(8), at(20)];
      final data = dataWith([med(times: times)]);
      data.answer(data.dose(jan(1, 20)), DoseStatus.taken, jan(1, 7));
      data.saveMedication(med(times: times, end: jan(9)), jan(1, 7, 5));
      expect(data.openTimes(jan(1)), [at(8)]);
    });

    test('an evening dose moved to a time already past is overdue', () {
      final data = dataWith([
        med(times: [at(20)]),
      ]);
      data.saveMedication(med(times: [at(9)]), jan(1, 10));
      expect(data.openTimes(jan(1)), [at(9)]);

      final twice = dataWith([
        med(times: [at(8), at(20)]),
      ]);
      twice.answer(twice.dose(jan(1, 8)), DoseStatus.taken, jan(1, 8));
      twice.saveMedication(med(times: [at(8), at(9)]), jan(1, 10));
      expect(twice.openTimes(jan(1)), [at(9)]);
    });

    test('undo after moving the dose to later asks for it then', () {
      final data = dataWith([med()]);
      data.answer(data.dose(jan(1, 8)), DoseStatus.taken, jan(1, 8));
      data.saveMedication(med(times: [at(21)]), jan(1, 9));
      data.undo(data.dose(jan(1, 8)), jan(1, 9, 5));
      expect(data.openTimes(jan(1)), [at(21)]);
    });

    test('undo late in the day keeps every open dose', () {
      final data = dataWith([med()]);
      data.answer(data.dose(jan(1, 8)), DoseStatus.taken, jan(1, 8));
      data.saveMedication(med(times: [at(8), at(20)]), jan(1, 9));
      data.undo(data.dose(jan(1, 8)), jan(1, 22));
      expect(data.openTimes(jan(1)), [at(8), at(20)]);
    });

    test('an overdue dose is not counted as missed before the day ends', () {
      final data = dataWith([med()]);
      data.saveMedication(med(times: [at(8), at(20)]), jan(1, 9));
      expect(data.adherence(jan(1, 9), 7).total, 0);
      data.closePastDays(jan(2));
      expect(data.adherence(jan(2), 7).total, 2);
    });

    test('does not touch earlier days', () {
      final data = dataWith([med()]);
      data.answer(data.dose(jan(1, 8)), DoseStatus.taken, jan(1, 8));
      data.saveMedication(med(times: [at(6), at(22)]), jan(3, 12));
      expect(data.dosesOn(jan(1)).map((d) => d.status), [DoseStatus.taken]);
      expect(data.dosesOn(jan(2)).map((d) => d.slot), [jan(2, 8)]);
    });

    test('a rename leaves the schedule alone', () {
      final data = dataWith([med()]);
      data.saveMedication(
        med(name: 'Ibuprofen'),
        jan(1, 9),
        scheduleChanged: false,
      );
      expect(data.dose(jan(1, 8)).name, 'Ibuprofen');
      expect(data.dose(jan(1, 8)).status, isNull);
    });

    test('a new medication is not asked for at times already past', () {
      final data = AppData()
        ..saveMedication(
          med(times: [at(8), at(9), at(20)]),
          jan(1, 9).add(const Duration(seconds: 40)),
        );
      expect(data.openTimes(jan(1)), [at(9), at(20)]);
    });
  });

  group('supply', () {
    test('answer, change of answer and undo restore the exact amount', () {
      final data = dataWith([med(stock: 10, amount: 1.5)]);
      double stock() => data.meds['a']!.stock!;
      final slot = jan(1, 8);
      data.answer(data.dose(slot), DoseStatus.taken, slot);
      expect(stock(), 8.5);
      data.answer(data.dose(slot), DoseStatus.taken, jan(1, 9));
      expect(stock(), 8.5);
      data.answer(data.dose(slot), DoseStatus.skipped, jan(1, 9));
      expect(stock(), 10);
      data.answer(data.dose(slot), DoseStatus.taken, jan(1, 9));
      data.undo(data.dose(slot), jan(1, 9));
      expect(stock(), 10);
      expect(data.dose(slot).status, isNull);
    });

    test('correcting the time taken uses nothing more', () {
      final data = dataWith([med(stock: 10)]);
      data.answer(data.dose(jan(1, 8)), DoseStatus.taken, jan(1, 8));
      data.saveMedication(
        med(stock: 9, amount: 2),
        jan(1, 9),
        scheduleChanged: false,
      );
      data.answer(data.dose(jan(1, 8)), DoseStatus.taken, jan(1, 8, 30));
      expect(data.meds['a']!.stock, 9);
    });

    test('no refill is needed when the course ends first', () {
      final data = dataWith([med(stock: 3, end: jan(3))]);
      bool low() => data.isLow(data.meds['a']!, jan(1, 7));
      expect(low(), isFalse);
      data.refill('a', -1);
      expect(low(), isTrue);
    });

    test('undo with too little left puts back only what was used', () {
      final data = dataWith([med(stock: 0.5, amount: 2)]);
      data.answer(data.dose(jan(1, 8)), DoseStatus.taken, jan(1, 8));
      expect(data.meds['a']!.stock, 0);
      data.undo(data.dose(jan(1, 8)), jan(1, 9));
      expect(data.meds['a']!.stock, 0.5);
    });

    test('fractions do not leave a remainder', () {
      final data = dataWith([med(stock: 0.3, amount: 0.1)]);
      for (var d = 1; d <= 3; d++) {
        data.answer(data.dose(jan(d, 8)), DoseStatus.taken, jan(d, 8));
      }
      expect(data.meds['a']!.stock, 0);
      expect([1.0, 100.0, 0.5, 2.25, 0.00001].map(formatNumber), [
        '1',
        '100',
        '0.5',
        '2.25',
        '0',
      ]);
    });

    test('a missed dose can be answered late, and undone back to missed', () {
      final data = dataWith([med(stock: 5)])..closePastDays(jan(2, 9));
      final slot = jan(1, 8);
      data.answer(data.dose(slot), DoseStatus.taken, jan(2, 9));
      expect(data.meds['a']!.stock, 4);
      data.undo(data.dose(slot), jan(2, 9));
      expect(data.dose(slot).status, DoseStatus.missed);
      expect(data.meds['a']!.stock, 5);
    });

    test('as-needed doses use the supply and can be removed once', () {
      final data = dataWith([med(frequency: Frequency.asNeeded, stock: 3)]);
      data.takeAsNeeded('a', jan(1, 9));
      data.takeAsNeeded('a', jan(1, 13));
      expect(data.meds['a']!.stock, 1);
      expect(data.adherence(jan(1, 14), 7).total, 0);
      final log = data.asNeededOn(jan(1)).first;
      data
        ..removeAsNeeded(log)
        ..removeAsNeeded(log);
      expect(data.meds['a']!.stock, 2);
      expect(data.asNeededOn(jan(1)).single.at, jan(1, 13));
    });

    test('days of supply skips answered doses and off days', () {
      final m = med(frequency: Frequency.interval, stock: 3, times: [at(8)]);
      final data = dataWith([m]);
      // Doses on 1, 3 and 5 January; the one on the 7th has nothing left.
      expect(data.daysOfSupply(m, jan(1, 7)), 6);
      data.answer(data.dose(jan(1, 8)), DoseStatus.taken, jan(1, 8));
      expect(data.daysOfSupply(data.meds['a']!, jan(1, 9)), 6);
    });
  });

  group('notification buttons', () {
    ReminderAction action(ActionKind kind, DateTime at) =>
        ReminderAction(kind, jan(1, 8), at);

    test('Taken answers every due dose at that time, once', () {
      final data = dataWith([
        med(stock: 10),
        med(id: 'b', stock: 10),
        med(id: 'c', times: [at(9)], stock: 10),
      ]);
      for (var i = 0; i < 2; i++) {
        data.applyAction(action(ActionKind.taken, jan(1, 8, 1)));
      }
      expect(data.meds.values.map((m) => m.stock), [9, 9, 10]);
    });

    test('a late-arriving button does not override an answer', () {
      final data = dataWith([med(stock: 10)]);
      data.answer(data.dose(jan(1, 8)), DoseStatus.skipped, jan(1, 8, 5));
      data.applyAction(action(ActionKind.taken, jan(1, 8, 1)));
      expect(data.dose(jan(1, 8)).status, DoseStatus.skipped);
      expect(data.meds['a']!.stock, 10);
    });

    test('Taken does not count for a paused or deleted medication', () {
      final data = dataWith([med(), med(id: 'b'), med(id: 'c')]);
      data.setPaused('a', true, jan(1, 8, 5));
      data.deleteMedication('b', jan(1, 8, 5));
      data.applyAction(action(ActionKind.taken, jan(1, 8, 15)));
      expect(data.dosesOn(jan(1)).map((d) => (d.medId, d.status)).toSet(), {
        ('a', DoseStatus.missed),
        ('b', DoseStatus.missed),
        ('c', DoseStatus.taken),
      });
    });

    test('Taken after midnight still answers the late dose', () {
      final data = dataWith([
        med(times: [at(23, 50)]),
      ])..closePastDays(jan(2));
      data.applyAction(
        ReminderAction(ActionKind.taken, jan(1, 23, 50), jan(2, 0, 5)),
      );
      expect(data.dose(jan(1, 23, 50)).status, DoseStatus.taken);
    });

    test('an older snooze does not shorten a newer one', () {
      final data = dataWith([med()])..snooze(jan(1, 8), jan(1, 8, 20));
      data.applyAction(action(ActionKind.snooze, jan(1, 8, 1)));
      expect(data.snoozes[jan(1, 8)], jan(1, 8, 30));
    });

    test('a dose that is not due yet cannot be snoozed forward', () {
      final data = dataWith([med()])..snooze(jan(1, 8), jan(1, 7));
      expect(data.snoozes, isEmpty);
    });
  });

  group('saved form', () {
    test('survives a round trip', () {
      final data = dataWith([
        med(stock: 10, end: jan(20), instructions: 'With food'),
        med(id: 'b', frequency: Frequency.asNeeded),
      ], settings: const Settings(nudges: 3, hideNames: true));
      data.answer(data.dose(jan(1, 8)), DoseStatus.taken, jan(1, 8));
      data.answer(data.dose(jan(2, 8)), DoseStatus.skipped, jan(2, 8, 3));
      data.takeAsNeeded('b', DateTime(2026, 1, 2, 9, 30, 12, 345, 678));
      data.closePastDays(jan(4, 9));
      data.snooze(jan(4, 8), jan(4, 9));

      final json = jsonDecode(jsonEncode(data.toJson()));
      final copy = AppData.fromJson(json as Map<String, dynamic>);
      expect(copy.toJson(), data.toJson());
      expect(copy.logs.keys, unorderedEquals(data.logs.keys));
      for (final MapEntry(:key, :value) in data.logs.entries) {
        final l = copy.logs[key]!;
        expect(
          (l.status, l.at, l.slot, l.deducted, l.name, l.quantity),
          (
            value.status,
            value.at,
            value.slot,
            value.deducted,
            value.name,
            value.quantity,
          ),
        );
      }
    });

    test('logged times are clock times, whatever the time zone', () {
      final data = dataWith([med()]);
      data.answer(data.dose(jan(1, 8)), DoseStatus.skipped, jan(1, 8));
      final logs = data.toJson()['logs'] as List;
      final row = ((logs.single as Map)['doses'] as List).single as List;
      expect(
        row.first,
        DateTime.utc(2026, 1, 1, 8).millisecondsSinceEpoch / 6e4,
      );
    });
  });
}
