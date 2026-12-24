import 'package:flutter_test/flutter_test.dart';
import 'package:pill_reminder/app_data.dart';
import 'package:pill_reminder/models.dart';

import 'helpers.dart';

void main() {
  Medication prn({int? hours, int? most}) => Medication(
    id: 'a',
    name: 'Ibuprofen',
    frequency: Frequency.asNeeded,
    startDate: jan(1),
    scheduleFrom: jan(1),
    hoursBetween: hours,
    maxPerDay: most,
  );
  (DateTime, bool)? limitOf(AppData data, DateTime now) {
    final l = data.asNeededLimit(data.meds['a']!, now);
    return l == null ? null : (l.until, l.tooMany);
  }

  test('the wait runs from the last dose and ends on time', () {
    final data = dataWith([prn(hours: 6)]);
    expect(limitOf(data, jan(1, 22)), isNull);
    data.takeAsNeeded('a', jan(1, 22));
    expect(limitOf(data, jan(2, 3, 59)), (jan(2, 4), false));
    expect(limitOf(data, jan(2, 4)), isNull);
  });

  test('a wait of three days still sees the last dose', () {
    final data = dataWith([prn(hours: 72)])..takeAsNeeded('a', jan(1, 22));
    expect(limitOf(data, jan(4, 21)), (jan(4, 22), false));
  });

  test('the daily maximum counts 24 hours, not since midnight', () {
    final data = dataWith([prn(most: 2)])
      ..takeAsNeeded('a', jan(1, 15))
      ..takeAsNeeded('a', jan(1, 23));
    expect(limitOf(data, jan(2, 1)), (jan(2, 15), true));
    expect(limitOf(data, jan(2, 15)), isNull);
    // One over the limit pushes the next dose back further.
    data.takeAsNeeded('a', jan(2, 1));
    expect(limitOf(data, jan(2, 16)), (jan(2, 23), true));
  });

  test('with both limits, the later one decides', () {
    final data = dataWith([prn(hours: 6, most: 2)])
      ..takeAsNeeded('a', jan(1, 8))
      ..takeAsNeeded('a', jan(2, 7));
    expect(limitOf(data, jan(2, 7, 30)), (jan(2, 13), false));
    data.removeAsNeeded(data.asNeededOn(jan(2)).single);
    expect(limitOf(data, jan(2, 7, 30)), isNull);
  });

  test('doses from when it was on a schedule count, skipped ones do not', () {
    final data = dataWith([
      med(times: [at(8), at(12)]),
    ]);
    data
      ..answer(data.dose(jan(1, 8)), DoseStatus.taken, jan(1, 9))
      ..answer(data.dose(jan(1, 12)), DoseStatus.skipped, jan(1, 12))
      ..saveMedication(prn(hours: 6), jan(1, 13));
    expect(limitOf(data, jan(1, 13)), (jan(1, 15), false));
  });
}
