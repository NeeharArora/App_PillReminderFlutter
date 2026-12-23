/// Plain data types. All schedule times are *wall clock* local times: a dose
/// set for 08:00 stays at 08:00 when the phone changes time zone.
library;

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

enum DoseStatus { taken, skipped, missed }

String formatNumber(double n) => n == n.roundToDouble()
    ? n.toStringAsFixed(0)
    : n.toStringAsFixed(2).replaceFirst(RegExp(r'0+$'), '');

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

  bool get tracksStock => stock != null;
  bool get needsRefill => stock != null && stock! <= refillAt;
  String get title => strength.isEmpty ? name : '$name $strength';

  Medication copyWith({bool? paused, DateTime? scheduleFrom, double? stock}) =>
      Medication(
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

  bool get asNeeded => slot == null;
  DateTime get day => dayOf(slot ?? at);
  String get key => slot == null
      ? '$medId|prn|${at.toIso8601String()}'
      : slotKey(medId, slot!);

  static String slotKey(String medId, DateTime slot) =>
      '$medId|${slot.toIso8601String()}';

  Map<String, Object?> toJson() => {
    'medId': medId,
    'name': name,
    'quantity': quantity,
    'color': color,
    'status': status.name,
    'at': at.toIso8601String(),
    'slot': slot?.toIso8601String(),
    'deducted': deducted,
  };

  factory DoseLog.fromJson(Map<String, dynamic> j) => DoseLog(
    medId: j['medId'] as String,
    name: j['name'] as String,
    quantity: j['quantity'] as String,
    color: j['color'] as int,
    status: DoseStatus.values.byName(j['status'] as String),
    at: DateTime.parse(j['at'] as String),
    slot: _date(j['slot']),
    deducted: (j['deducted'] as num).toDouble(),
  );
}

class Settings {
  const Settings({
    this.nudges = 2,
    this.nudgeMinutes = 15,
    this.snoozeMinutes = 10,
    this.hideNames = false,
  });

  /// Follow-up alerts after the first one, 0 to 3.
  final int nudges;
  final int nudgeMinutes;
  final int snoozeMinutes;

  /// Keep medication names off the lock screen.
  final bool hideNames;

  Settings copyWith({
    int? nudges,
    int? nudgeMinutes,
    int? snoozeMinutes,
    bool? hideNames,
  }) => Settings(
    nudges: nudges ?? this.nudges,
    nudgeMinutes: nudgeMinutes ?? this.nudgeMinutes,
    snoozeMinutes: snoozeMinutes ?? this.snoozeMinutes,
    hideNames: hideNames ?? this.hideNames,
  );

  Map<String, Object?> toJson() => {
    'nudges': nudges,
    'nudgeMinutes': nudgeMinutes,
    'snoozeMinutes': snoozeMinutes,
    'hideNames': hideNames,
  };

  factory Settings.fromJson(Map<String, dynamic> j) => Settings(
    nudges: j['nudges'] as int,
    nudgeMinutes: j['nudgeMinutes'] as int,
    snoozeMinutes: j['snoozeMinutes'] as int,
    hideNames: j['hideNames'] as bool,
  );
}
