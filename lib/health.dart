/// Readings the user writes down. The app shows them back and never says
/// whether a value is good or bad.
library;

import 'dart:math';

import 'models.dart';

/// Stored by name.
enum HealthUnit {
  mmHg('mmHg'),
  mgdl('mg/dL'),
  mmol('mmol/L'),
  kg('kg'),
  lb('lb'),
  celsius('°C'),
  fahrenheit('°F'),
  beats('beats/min');

  const HealthUnit(this.label);
  final String label;

  double convert(double n, HealthUnit to) => switch ((this, to)) {
    (mgdl, mmol) => n / 18.0182,
    (mmol, mgdl) => n * 18.0182,
    (kg, lb) => n / 0.45359237,
    (lb, kg) => n * 0.45359237,
    (celsius, fahrenheit) => n * 9 / 5 + 32,
    (fahrenheit, celsius) => (n - 32) * 5 / 9,
    _ => n,
  };
}

/// Stored by name.
enum HealthKind {
  bloodPressure('Blood pressure', [HealthUnit.mmHg]),
  bloodSugar('Blood sugar', [HealthUnit.mgdl, HealthUnit.mmol]),
  weight('Weight', [HealthUnit.kg, HealthUnit.lb]),
  temperature('Temperature', [HealthUnit.celsius, HealthUnit.fahrenheit]),
  pulse('Pulse', [HealthUnit.beats]),
  symptom('Symptoms and mood', []);

  const HealthKind(this.label, this.units);
  final String label;

  /// The units to choose from. Symptoms are rated and have none.
  final List<HealthUnit> units;

  /// Until the user has chosen one.
  HealthUnit? defaultUnit(String? country) => switch (this) {
    weight || temperature when country == 'US' => units.last,
    _ => units.firstOrNull,
  };
}

/// How bad a symptom is, from 1 to 5.
const ratingNames = ['Not bad', 'Mild', 'Medium', 'Bad', 'Very bad'];

class HealthReading {
  const HealthReading({
    required this.id,
    required this.kind,
    required this.at,
    required this.value,
    this.unit,
    this.lower,
    this.pulse,
    this.symptom = '',
    this.note = '',
  });

  final int id;
  final HealthKind kind;
  final DateTime at;

  /// The measured number, the upper one for blood pressure, or the rating of a
  /// symptom.
  final double value;

  /// The unit it was entered in, so a later change of unit leaves it alone.
  final HealthUnit? unit;

  /// Blood pressure only.
  final double? lower;
  final double? pulse;

  /// What was felt, for a symptom.
  final String symptom;
  final String note;

  String get text {
    final n = formatNumber(value);
    return switch (kind) {
      HealthKind.bloodPressure =>
        '$n/${formatNumber(lower!)} ${unit!.label}'
            '${pulse == null ? '' : ', pulse ${formatNumber(pulse!)}'}',
      HealthKind.symptom =>
        '$symptom, $n of 5 (${ratingNames[value.toInt() - 1].toLowerCase()})',
      _ => '$n ${unit!.label}',
    };
  }

  /// What looks like a slip of the finger or the wrong unit. The limits are
  /// wide on purpose: this is about typing, not about health.
  List<String> get possibleTypos {
    String? check(String name, double? n, double min, double max) =>
        n == null || n >= min && n <= max ? null : '$name: ${formatNumber(n)}';
    final (min, max) = switch (unit) {
      HealthUnit.mmHg => (60.0, 260.0),
      HealthUnit.mgdl => (20.0, 600.0),
      HealthUnit.mmol => (1.0, 34.0),
      HealthUnit.kg => (20.0, 250.0),
      HealthUnit.lb => (44.0, 550.0),
      HealthUnit.celsius => (33.0, 43.0),
      HealthUnit.fahrenheit => (91.0, 110.0),
      HealthUnit.beats => (25.0, 250.0),
      null => (1.0, 5.0),
    };
    return [
      ?check(
        kind == HealthKind.bloodPressure
            ? 'Upper number'
            : '${kind.label} in ${unit?.label}',
        value,
        min,
        max,
      ),
      ?check('Lower number', lower, 30, 180),
      ?check('Pulse', pulse, 25, 250),
      if (lower != null && lower! >= value)
        'The upper number is not higher than the lower one',
    ];
  }

  Map<String, Object?> toJson() => {
    'id': id,
    'kind': kind.name,
    'at': at.toIso8601String(),
    'value': value,
    if (unit != null) 'unit': unit!.name,
    if (lower != null) 'lower': lower,
    if (pulse != null) 'pulse': pulse,
    if (symptom.isNotEmpty) 'symptom': symptom,
    if (note.isNotEmpty) 'note': note,
  };

  factory HealthReading.fromJson(Map<String, dynamic> j) => HealthReading(
    id: j['id'] as int,
    kind: HealthKind.values.byName(j['kind'] as String),
    at: DateTime.parse(j['at'] as String),
    value: (j['value'] as num).toDouble(),
    unit: j['unit'] == null
        ? null
        : HealthUnit.values.byName(j['unit'] as String),
    lower: (j['lower'] as num?)?.toDouble(),
    pulse: (j['pulse'] as num?)?.toDouble(),
    symptom: j['symptom'] as String? ?? '',
    note: j['note'] as String? ?? '',
  );
}

/// Three to five round numbers that enclose [low] and [high].
List<double> axisTicks(double low, double high) {
  if (high - low < .001) {
    low -= 1;
    high += 1;
  }
  final raw = (high - low) / 3;
  final size = pow(10, (log(raw) / ln10).floor()).toDouble();
  final step = size * [1, 2, 5, 10].firstWhere((n) => n * size >= raw * .999);
  return [
    for (var i = (low / step).floor(); i <= (high / step).ceil(); i++) i * step,
  ];
}
