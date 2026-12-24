import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:pill_reminder/app_data.dart';
import 'package:pill_reminder/health.dart';

import 'helpers.dart';

void main() {
  HealthReading reading(
    HealthKind kind,
    double value,
    HealthUnit? unit, {
    int id = 1,
    double? lower,
    double? pulse,
    String symptom = '',
    DateTime? at,
  }) => HealthReading(
    id: id,
    kind: kind,
    at: at ?? jan(5, 9),
    value: value,
    unit: unit,
    lower: lower,
    pulse: pulse,
    symptom: symptom,
  );
  HealthReading pressure(double upper, double lower, [double? pulse]) =>
      reading(
        HealthKind.bloodPressure,
        upper,
        HealthUnit.mmHg,
        lower: lower,
        pulse: pulse,
      );

  test('each kind reads as a value with its unit', () {
    expect(pressure(128, 82, 70).text, '128/82 mmHg, pulse 70');
    expect(pressure(128, 82).text, '128/82 mmHg');
    expect(reading(HealthKind.weight, 72.5, HealthUnit.kg).text, '72.5 kg');
    expect(
      reading(HealthKind.symptom, 2, null, symptom: 'Dizzy').text,
      'Dizzy, 2 of 5 (mild)',
    );
  });

  test('a new unit is kept for next time and leaves old readings alone', () {
    var data = AppData()
      ..saveReading(reading(HealthKind.bloodSugar, 104, HealthUnit.mgdl))
      ..saveReading(
        reading(HealthKind.bloodSugar, 5.8, HealthUnit.mmol, id: 2),
      );
    data = AppData.fromJson(
      jsonDecode(jsonEncode(data.toJson())) as Map<String, dynamic>,
    );
    expect(data.readings[1]!.text, '104 mg/dL');
    expect(data.readings[2]!.text, '5.8 mmol/L');
    expect(data.settings.healthUnits, {HealthKind.bloodSugar: HealthUnit.mmol});
    // Correcting an old one does not change what new ones start with.
    data.saveReading(reading(HealthKind.bloodSugar, 105, HealthUnit.mgdl));
    expect(data.settings.healthUnits, {HealthKind.bloodSugar: HealthUnit.mmol});
  });

  test('everything about a reading survives saving', () {
    final data = AppData()
      ..saveReading(pressure(128, 82, 70))
      ..saveReading(
        HealthReading(
          id: 2,
          kind: HealthKind.symptom,
          at: jan(6),
          value: 4,
          symptom: 'Headache',
          note: 'After lunch',
        ),
      );
    final json = jsonEncode(data.toJson());
    final loaded = AppData.fromJson(jsonDecode(json) as Map<String, dynamic>);
    expect(jsonEncode(loaded.toJson()), json);
    expect(loaded.readings[1]!.text, '128/82 mmHg, pulse 70');
    expect(loaded.readings[2]!.note, 'After lunch');
  });

  test('data from before the health log still loads', () {
    final json =
        jsonDecode(jsonEncode(AppData().toJson())) as Map<String, dynamic>
          ..remove('readings');
    (json['settings'] as Map).remove('healthUnits');
    final data = AppData.fromJson(json);
    expect(data.readings, isEmpty);
    expect(data.settings.healthUnits, isEmpty);
  });

  test('newest first, whatever order they were added in', () {
    final data = AppData();
    for (final (id, day) in const [(1, 5), (2, 9), (3, 2)]) {
      data.saveReading(
        reading(HealthKind.pulse, 70, HealthUnit.beats, id: id, at: jan(day)),
      );
    }
    data.saveReading(reading(HealthKind.weight, 70, HealthUnit.kg, id: 4));
    expect(data.readingsOf(HealthKind.pulse).map((r) => r.id), [2, 1, 3]);
  });

  test('typing mistakes are noticed, high and low readings are not', () {
    expect(pressure(1280, 82).possibleTypos, ['Upper number: 1280']);
    expect(pressure(82, 128).possibleTypos, hasLength(1));
    expect(pressure(128, 82, 7).possibleTypos, ['Pulse: 7']);
    expect(pressure(210, 120, 130).possibleTypos, isEmpty);
    expect(pressure(80, 45).possibleTypos, isEmpty);
    // The number fits the other unit.
    for (final (kind, value, unit) in const [
      (HealthKind.bloodSugar, 5.5, HealthUnit.mgdl),
      (HealthKind.bloodSugar, 104.0, HealthUnit.mmol),
      (HealthKind.temperature, 37.0, HealthUnit.fahrenheit),
      (HealthKind.temperature, 98.6, HealthUnit.celsius),
    ]) {
      expect(reading(kind, value, unit).possibleTypos, hasLength(1));
    }
  });

  test('units convert both ways', () {
    for (final (n, from, to, expected) in const [
      (90.0, HealthUnit.mgdl, HealthUnit.mmol, 5.0),
      (70.0, HealthUnit.kg, HealthUnit.lb, 154.3),
      (37.0, HealthUnit.celsius, HealthUnit.fahrenheit, 98.6),
    ]) {
      expect(from.convert(n, to), closeTo(expected, .05));
      expect(to.convert(from.convert(n, to), from), closeTo(n, 1e-9));
    }
  });

  test('the chart axis has a few round numbers around the values', () {
    expect(axisTicks(118, 142), [110, 120, 130, 140, 150]);
    expect(axisTicks(70, 70), [69, 70, 71]);
    for (final (low, high) in const [
      (36.4, 38.9),
      (72.1, 72.3),
      (4.0, 22.0),
      (82.0, 145.0),
    ]) {
      final ticks = axisTicks(low, high);
      expect(ticks.first, lessThanOrEqualTo(low));
      expect(ticks.last, greaterThanOrEqualTo(high));
      expect(ticks.length, inInclusiveRange(3, 6));
    }
  });
}
