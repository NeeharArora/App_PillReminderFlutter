import 'package:pill_reminder/app_data.dart';
import 'package:pill_reminder/models.dart';

/// Thursday 1 January 2026 plus [day] - 1 days, at the given clock time.
DateTime jan(int day, [int h = 0, int m = 0]) => DateTime(2026, 1, day, h, m);

int at(int h, [int m = 0]) => h * 60 + m;

Medication med({
  String id = 'a',
  String name = 'Aspirin',
  Frequency frequency = Frequency.daily,
  List<int>? times,
  double amount = 1,
  double? stock,
  double refillAt = 7,
  DateTime? start,
  DateTime? end,
  DateTime? from,
  Set<int> weekdays = const {1, 2, 3, 4, 5, 6, 7},
  int intervalDays = 2,
  int cycleOn = 21,
  int cycleOff = 7,
  String instructions = '',
}) => Medication(
  id: id,
  name: name,
  frequency: frequency,
  times: times ?? [at(8)],
  amount: amount,
  stock: stock,
  refillAt: refillAt,
  startDate: start ?? jan(1),
  endDate: end,
  scheduleFrom: from ?? jan(1),
  weekdays: weekdays,
  intervalDays: intervalDays,
  cycleOn: cycleOn,
  cycleOff: cycleOff,
  instructions: instructions,
);

AppData dataWith(List<Medication> meds, {Settings? settings}) => AppData(
  meds: {for (final m in meds) m.id: m},
  settings: settings ?? const Settings(),
);

extension Lookup on AppData {
  Dose dose(DateTime slot, [String id = 'a']) =>
      dosesOn(slot).singleWhere((d) => d.medId == id && d.slot == slot);

  /// Clock times on [day] still waiting for an answer.
  List<int> openTimes(DateTime day) => [
    for (final d in dosesOn(day))
      if (d.isOpen) d.slot.hour * 60 + d.slot.minute,
  ];
}
