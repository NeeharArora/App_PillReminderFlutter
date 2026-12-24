import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:pill_reminder/app_data.dart';
import 'package:pill_reminder/models.dart';

import 'helpers.dart';

void main() {
  AppData reload(AppData d) =>
      AppData.fromJson(jsonDecode(jsonEncode(d.toJson())));

  test('a note stays when the answer or time changes, and goes on undo', () {
    final d = dataWith([med(stock: 10)]);
    Dose dose() => d.dose(jan(1, 8));
    d
      ..answer(dose(), DoseStatus.taken, jan(1, 8))
      ..setNote(dose().log!, 'felt dizzy')
      ..answer(dose(), DoseStatus.taken, jan(1, 9))
      ..answer(dose(), DoseStatus.skipped, jan(1, 9));
    expect(dose().log!.note, 'felt dizzy');
    expect(reload(d).dose(jan(1, 8)).log!.note, 'felt dizzy');
    d
      ..undo(dose(), jan(1, 10))
      ..answer(dose(), DoseStatus.taken, jan(1, 10));
    expect(dose().log!.note, isEmpty);
    expect(d.meds['a']!.stock, 9);
  });

  test('a missed dose has no note until it is answered', () {
    final d = dataWith([med()])..closePastDays(jan(2, 9));
    d.setNote(d.dose(jan(1, 8)).log!, 'x');
    expect(d.dose(jan(1, 8)).log!.note, isEmpty);
  });

  test('an as-needed dose keeps its note and its supply', () {
    final d = dataWith([med(frequency: Frequency.asNeeded, stock: 5)])
      ..takeAsNeeded('a', jan(1, 9));
    d.setNote(d.logs.values.single, 'headache');
    final back = reload(d);
    expect(back.logs.values.single.note, 'headache');
    back.removeAsNeeded(back.logs.values.single);
    expect(back.meds['a']!.stock, 5);
  });

  test('only a dose with a note takes more room', () {
    final d = dataWith([
      med(times: [at(8), at(9)]),
    ]);
    for (final h in [8, 9]) {
      d.answer(d.dose(jan(1, h)), DoseStatus.taken, jan(1, h));
    }
    d.setNote(d.dose(jan(1, 9)).log!, 'x');
    final rows = ((d.toJson()['logs'] as List).single as Map)['doses'] as List;
    expect(rows.map((r) => (r as List).length), [2, 5]);
  });
}
