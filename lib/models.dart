/// Plain data types. All schedule times are *wall clock* local times: a dose
/// set for 08:00 stays at 08:00 when the phone changes time zone.
library;

import 'health.dart';

enum Frequency { daily, weekdays, interval, cycle, asNeeded }

enum MedForm {
  tablet('Tablet', 'tablet', 'tablets'),
  capsule('Capsule', 'capsule', 'capsules'),
  liquid('Liquid', 'ml', 'ml'),
  injection('Injection', 'injection', 'injections'),
  drops('Drops', 'drop', 'drops'),
  inhaler('Inhaler', 'puff', 'puffs'),
  cream('Cream', 'application', 'applications'),
  other('Other', 'dose', 'doses');

  const MedForm(this.label, this.unit, this.units);
  final String label;
  final String unit;
  final String units;

  String quantity(double n) => '${formatNumber(n)} ${n == 1 ? unit : units}';
}

/// Stored by position: only add at the end.
enum DoseStatus { taken, skipped, missed }

String formatNumber(double n) =>
    n.toStringAsFixed(4).replaceFirst(RegExp(r'\.?0+$'), '');

DateTime dayOf(DateTime t) => DateTime(t.year, t.month, t.day);

DateTime addDays(DateTime day, int n) =>
    DateTime(day.year, day.month, day.day + n);

/// Whole calendar days from [a] to [b], unaffected by daylight saving.
int daysBetween(DateTime a, DateTime b) => DateTime.utc(
  b.year,
  b.month,
  b.day,
).difference(DateTime.utc(a.year, a.month, a.day)).inDays;

DateTime floorMinute(DateTime t) =>
    DateTime(t.year, t.month, t.day, t.hour, t.minute);

T _enum<T extends Enum>(List<T> values, Object? name, T fallback) =>
    values.firstWhere((v) => v.name == name, orElse: () => fallback);

DateTime? _date(Object? v) => v == null ? null : DateTime.parse(v as String);

class Medication {
  const Medication({
    required this.id,
    required this.name,
    required this.startDate,
    required this.scheduleFrom,
    this.strength = '',
    this.form = MedForm.tablet,
    this.color = 0,
    this.instructions = '',
    this.frequency = Frequency.daily,
    this.weekdays = const {1, 2, 3, 4, 5, 6, 7},
    this.intervalDays = 2,
    this.cycleOn = 21,
    this.cycleOff = 7,
    this.times = const [8 * 60],
    this.amount = 1,
    this.endDate,
    this.paused = false,
    this.stock,
    this.refillAt = 7,
    this.hoursBetween,
    this.maxPerDay,
    this.photo = '',
  });

  final String id;
  final String name;
  final String strength;
  final MedForm form;
  final int color;
  final String instructions;
  final Frequency frequency;

  /// 1 = Monday … 7 = Sunday, as in [DateTime.weekday].
  final Set<int> weekdays;
  final int intervalDays;
  final int cycleOn;
  final int cycleOff;

  /// Minutes after midnight, ascending.
  final List<int> times;
  final double amount;
  final DateTime startDate;

  /// Last day of the course, inclusive.
  final DateTime? endDate;
  final bool paused;

  /// Doses before this moment come only from the log. The live schedule
  /// applies from here on, so editing a schedule never rewrites history.
  final DateTime scheduleFrom;

  /// Units left, or null when the supply is not tracked.
  final double? stock;
  final double refillAt;

  /// Limits for an as-needed medication, set by the user. Null means none.
  final int? hoursBetween;

  /// Doses in any 24 hours, so that midnight doesn't start a fresh count.
  final int? maxPerDay;

  /// The name of a file in the photo folder, or empty.
  final String photo;

  bool get tracksStock => stock != null;
  String get title => strength.isEmpty ? name : '$name $strength';

  Medication copyWith({
    bool? paused,
    DateTime? scheduleFrom,
    double? stock,
    String? photo,
  }) => Medication(
    id: id,
    name: name,
    strength: strength,
    form: form,
    color: color,
    instructions: instructions,
    frequency: frequency,
    weekdays: weekdays,
    intervalDays: intervalDays,
    cycleOn: cycleOn,
    cycleOff: cycleOff,
    times: times,
    amount: amount,
    startDate: startDate,
    endDate: endDate,
    paused: paused ?? this.paused,
    scheduleFrom: scheduleFrom ?? this.scheduleFrom,
    stock: stock ?? this.stock,
    refillAt: refillAt,
    hoursBetween: hoursBetween,
    maxPerDay: maxPerDay,
    photo: photo ?? this.photo,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'strength': strength,
    'form': form.name,
    'color': color,
    'instructions': instructions,
    'frequency': frequency.name,
    'weekdays': weekdays.toList()..sort(),
    'intervalDays': intervalDays,
    'cycleOn': cycleOn,
    'cycleOff': cycleOff,
    'times': times,
    'amount': amount,
    'startDate': startDate.toIso8601String(),
    'endDate': endDate?.toIso8601String(),
    'paused': paused,
    'scheduleFrom': scheduleFrom.toIso8601String(),
    'stock': stock,
    'refillAt': refillAt,
    'hoursBetween': hoursBetween,
    'maxPerDay': maxPerDay,
    'photo': photo,
  };

  factory Medication.fromJson(Map<String, dynamic> j) => Medication(
    id: j['id'] as String,
    name: j['name'] as String,
    strength: j['strength'] as String,
    form: _enum(MedForm.values, j['form'], MedForm.other),
    color: j['color'] as int,
    instructions: j['instructions'] as String,
    frequency: Frequency.values.byName(j['frequency'] as String),
    weekdays: {...(j['weekdays'] as List).cast<int>()},
    intervalDays: j['intervalDays'] as int,
    cycleOn: j['cycleOn'] as int,
    cycleOff: j['cycleOff'] as int,
    times: (j['times'] as List).cast<int>(),
    amount: (j['amount'] as num).toDouble(),
    startDate: DateTime.parse(j['startDate'] as String),
    endDate: _date(j['endDate']),
    paused: j['paused'] as bool,
    scheduleFrom: DateTime.parse(j['scheduleFrom'] as String),
    stock: (j['stock'] as num?)?.toDouble(),
    refillAt: (j['refillAt'] as num).toDouble(),
    hoursBetween: j['hoursBetween'] as int?,
    maxPerDay: j['maxPerDay'] as int?,
    photo: j['photo'] as String? ?? '',
  );
}

/// What happened to one dose. Name and quantity are copied in, so history
/// stays readable after the medication is edited or deleted.
class DoseLog {
  const DoseLog({
    required this.medId,
    required this.name,
    required this.quantity,
    required this.status,
    required this.at,
    this.slot,
    this.color = 0,
    this.deducted = 0,
    this.note = '',
  });

  final String medId;
  final String name;
  final String quantity;
  final int color;
  final DoseStatus status;

  /// When it was taken or recorded.
  final DateTime at;

  /// The scheduled time, or null for an as-needed dose.
  final DateTime? slot;

  /// Units removed from the supply, so undo can put back exactly that many.
  final double deducted;

  /// What the user wrote about it, such as "felt dizzy".
  final String note;

  DoseLog withNote(String note) => DoseLog(
    medId: medId,
    name: name,
    quantity: quantity,
    color: color,
    status: status,
    at: at,
    slot: slot,
    deducted: deducted,
    note: note,
  );

  bool get asNeeded => slot == null;
  DateTime get day => dayOf(slot ?? at);
  String get key => slot == null
      ? '$medId|prn|${at.toIso8601String()}'
      : slotKey(medId, slot!);

  static String slotKey(String medId, DateTime slot) =>
      '$medId|${slot.toIso8601String()}';
}

class Appointment {
  const Appointment({
    required this.id,
    required this.title,
    required this.at,
    this.place = '',
    this.notes = '',
    this.remindMinutes = 24 * 60,
  });

  final int id;
  final String title;
  final DateTime at;
  final String place;
  final String notes;

  /// How long before [at] to remind, or null for no reminder.
  final int? remindMinutes;

  /// By the clock: "1 day before" 14:30 is 14:30 even when the clocks change.
  DateTime? get remindAt => remindMinutes == null
      ? null
      : DateTime(
          at.year,
          at.month,
          at.day,
          at.hour,
          at.minute - remindMinutes!,
        );

  Map<String, Object?> toJson() => {
    'id': id,
    'title': title,
    'at': at.toIso8601String(),
    'place': place,
    'notes': notes,
    'remindMinutes': remindMinutes,
  };

  factory Appointment.fromJson(Map<String, dynamic> j) => Appointment(
    id: j['id'] as int,
    title: j['title'] as String,
    at: DateTime.parse(j['at'] as String),
    place: j['place'] as String,
    notes: j['notes'] as String,
    remindMinutes: j['remindMinutes'] as int?,
  );
}

class Settings {
  const Settings({
    this.nudges = 2,
    this.nudgeMinutes = 15,
    this.snoozeMinutes = 10,
    this.hideNames = false,
    this.healthUnits = const {},
  });

  /// Follow-up alerts after the first one, 0 to 3.
  final int nudges;
  final int nudgeMinutes;
  final int snoozeMinutes;

  /// Keep medication names off the lock screen.
  final bool hideNames;

  /// The unit last used for each kind of reading.
  final Map<HealthKind, HealthUnit> healthUnits;

  Settings copyWith({
    int? nudges,
    int? nudgeMinutes,
    int? snoozeMinutes,
    bool? hideNames,
    Map<HealthKind, HealthUnit>? healthUnits,
  }) => Settings(
    nudges: nudges ?? this.nudges,
    nudgeMinutes: nudgeMinutes ?? this.nudgeMinutes,
    snoozeMinutes: snoozeMinutes ?? this.snoozeMinutes,
    hideNames: hideNames ?? this.hideNames,
    healthUnits: healthUnits ?? this.healthUnits,
  );

  Map<String, Object?> toJson() => {
    'nudges': nudges,
    'nudgeMinutes': nudgeMinutes,
    'snoozeMinutes': snoozeMinutes,
    'hideNames': hideNames,
    'healthUnits': {
      for (final e in healthUnits.entries) e.key.name: e.value.name,
    },
  };

  factory Settings.fromJson(Map<String, dynamic> j) => Settings(
    nudges: j['nudges'] as int,
    nudgeMinutes: j['nudgeMinutes'] as int,
    snoozeMinutes: j['snoozeMinutes'] as int,
    hideNames: j['hideNames'] as bool,
    healthUnits: {
      for (final MapEntry(:key, :value)
          in (j['healthUnits'] as Map<String, dynamic>? ?? const {}).entries)
        HealthKind.values.byName(key): HealthUnit.values.byName(
          value as String,
        ),
    },
  );
}
