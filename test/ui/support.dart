import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pill_reminder/app_data.dart';
import 'package:pill_reminder/health.dart';
import 'package:pill_reminder/main.dart';
import 'package:pill_reminder/models.dart';
import 'package:pill_reminder/photos.dart';
import 'package:pill_reminder/planner.dart';
import 'package:pill_reminder/reminders.dart';
import 'package:pill_reminder/storage.dart';
import 'package:pill_reminder/store.dart';
import 'package:pill_reminder/ui/dose_tile.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

/// Wednesday morning, after the 8:00 doses and before the evening ones.
final testNow = DateTime(2026, 3, 18, 10, 20);

class FakeReminders implements Reminders {
  bool? allowed = true;
  bool grants = true;
  int settingsOpened = 0;
  int requests = 0;
  ReminderPlan? plan;

  @override
  Future<void> init({required VoidCallback onOpened}) async {}
  @override
  Future<bool> requestPermission() async {
    requests++;
    if (grants) allowed = true;
    return grants;
  }

  @override
  Future<bool?> isAllowed() async => allowed;
  @override
  Future<void> openSettings() async => settingsOpened++;
  @override
  Future<void> sync(ReminderPlan plan) async => this.plan = plan;
}

/// An iPhone in logical points, with its safe areas and keyboard.
class Phone {
  const Phone(this.name, this.size, this.top, this.bottom, this.keyboard);
  final String name;
  final Size size;
  final double top;
  final double bottom;
  final double keyboard;
}

const phones = [
  Phone('se', Size(375, 667), 20, 0, 260),
  Phone('17', Size(402, 874), 62, 34, 336),
  Phone('max', Size(440, 956), 62, 34, 346),
];

class TestApp {
  TestApp(this.tester);
  final WidgetTester tester;
  final reminders = FakeReminders();
  DateTime now = testNow;
  late Store store;
  final boundary = GlobalKey();

  /// The app's photo folder.
  late final Directory photoDir = () {
    final dir = Directory.systemTemp.createTempSync('photos');
    addTearDown(() => dir.deleteSync(recursive: true));
    return dir;
  }();

  /// Puts a photo there, for a medication made with this name.
  void addPhoto(String name, [List<int>? bytes]) =>
      File('${photoDir.path}/$name').writeAsBytesSync(bytes ?? testPhoto);
  Phone phone = phones[1];

  /// Starts the app on [data]. Call [close] (or use [appTest]) at the end.
  Future<void> open(
    AppData data, {
    Phone? phone,
    double textScale = 1,
    Brightness brightness = Brightness.light,
  }) async {
    this.phone = phone ?? this.phone;
    final view = tester.view
      ..devicePixelRatio = 2
      ..physicalSize = this.phone.size * 2;
    addTearDown(view.reset);
    keyboard(false);
    tester.platformDispatcher
      ..textScaleFactorTestValue = textScale
      ..platformBrightnessTestValue = brightness;
    addTearDown(tester.platformDispatcher.clearAllTestValues);

    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    await Storage().save(data);
    store = Store(
      Storage(),
      reminders,
      clock: () => now,
      photos: Photos(() async => photoDir),
    );
    await tester.pumpWidget(
      RepaintBoundary(
        key: boundary,
        child: PillApp(store: store, ready: store.start()),
      ),
    );
    await tester.pumpAndSettle();
  }

  /// Lets photos appear: reading a file waits for real time, not test time.
  Future<void> loadPhotos() async {
    for (var i = 0; i < 6; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 30)),
      );
      await tester.pumpAndSettle();
    }
  }

  /// Shows or hides the space the iOS keyboard takes.
  void keyboard(bool shown) {
    tester.view
      ..viewPadding = FakeViewPadding(
        top: phone.top * 2,
        bottom: phone.bottom * 2,
      )
      ..padding = FakeViewPadding(
        top: phone.top * 2,
        bottom: shown ? 0 : phone.bottom * 2,
      )
      ..viewInsets = FakeViewPadding(bottom: shown ? phone.keyboard * 2 : 0);
  }

  Future<void> tab(String label) => tap(
    find.descendant(of: find.byType(NavigationBar), matching: find.text(label)),
  );

  /// Scrolls to [f] if needed, then taps it.
  Future<void> tap(Finder f) async {
    if (f.evaluate().isEmpty) {
      await tester.dragUntilVisible(
        f,
        find.byType(ListView).hitTestable().last,
        const Offset(0, -150),
      );
    }
    await tester.ensureVisible(f);
    await tester.pumpAndSettle();
    await tester.tap(f);
    await tester.pumpAndSettle();
  }

  Future<void> type(Finder field, String text) async {
    await tester.enterText(field, text);
    await tester.pumpAndSettle();
  }

  Future<void> tapText(String text) => tap(find.text(text));

  Medication med(String name) =>
      store.data.meds.values.firstWhere((m) => m.name == name);

  /// What a relaunch would read back.
  Future<AppData> saved() => Storage().load();
}

/// The smallest PNG there is.
final testPhoto = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6'
  'kgAAAABJRU5ErkJggg==',
);

/// A widget test on iOS with the platform override cleaned up.
void appTest(String name, Future<void> Function(TestApp app) body) {
  testWidgets(name, (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    try {
      await body(TestApp(tester));
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });
}

bool _fontsLoaded = false;

/// Widget tests draw every glyph as a box unless real fonts are loaded.
/// Roboto stands in for San Francisco, which only ships with Apple devices.
Future<void> loadFonts() async {
  if (_fontsLoaded) return;
  _fontsLoaded = true;
  final flutter = Platform.environment['FLUTTER_ROOT']!;
  final dir = '$flutter/bin/cache/artifacts/material_fonts';
  ByteData read(String path) =>
      ByteData.sublistView(Uint8List.fromList(File(path).readAsBytesSync()));
  for (final family in const [
    'Roboto',
    'CupertinoSystemText',
    'CupertinoSystemDisplay',
  ]) {
    final loader = FontLoader(family);
    for (final weight in const ['Regular', 'Medium', 'Bold', 'Black']) {
      loader.addFont(Future.value(read('$dir/Roboto-$weight.ttf')));
    }
    await loader.load();
  }
  await (FontLoader(
    'MaterialIcons',
  )..addFont(Future.value(read('$dir/MaterialIcons-Regular.otf')))).load();
}

Medication testMed(
  String name, {
  String strength = '',
  MedForm form = MedForm.tablet,
  int color = 0,
  String instructions = '',
  Frequency frequency = Frequency.daily,
  Set<int> weekdays = const {1, 2, 3, 4, 5, 6, 7},
  List<int> times = const [8 * 60],
  double amount = 1,
  DateTime? start,
  DateTime? end,
  bool paused = false,
  double? stock,
  double refillAt = 7,
  int? hoursBetween,
  int? maxPerDay,
  String photo = '',
}) => Medication(
  id: name.toLowerCase(),
  name: name,
  strength: strength,
  form: form,
  color: color,
  instructions: instructions,
  frequency: frequency,
  weekdays: weekdays,
  times: times,
  amount: amount,
  startDate: start ?? addDays(dayOf(testNow), -60),
  scheduleFrom: dayOf(testNow),
  endDate: end,
  paused: paused,
  stock: stock,
  refillAt: refillAt,
  hoursBetween: hoursBetween,
  maxPerDay: maxPerDay,
  photo: photo,
);

DoseLog testLog(
  Medication m,
  DateTime slot,
  DoseStatus status, {
  DateTime? at,
}) => DoseLog(
  medId: m.id,
  name: m.title,
  quantity: m.form.quantity(m.amount),
  color: m.color,
  status: status,
  slot: slot,
  at: at ?? slot,
);

/// A believable patient: eight medicines and a month of history.
AppData seededData() {
  final today = dayOf(testNow);
  final meds = [
    testMed(
      'Metformin',
      strength: '500 mg',
      instructions: 'With food',
      times: const [8 * 60, 20 * 60],
      stock: 46,
      refillAt: 14,
      photo: 'metformin.jpg',
    ),
    testMed(
      'Amlodipine',
      strength: '5 mg',
      color: 1,
      times: const [8 * 60],
      stock: 4,
    ),
    testMed(
      'Atorvastatin',
      strength: '20 mg',
      color: 4,
      times: const [21 * 60],
      stock: 52,
    ),
    testMed(
      'Vitamin D3',
      strength: '1000 IU',
      form: MedForm.capsule,
      color: 2,
      frequency: Frequency.weekdays,
      weekdays: const {1, 3, 5},
      times: const [9 * 60],
    ),
    testMed(
      'Latanoprost',
      strength: '0.005%',
      form: MedForm.drops,
      color: 5,
      instructions: 'One drop in each eye',
      times: const [21 * 60],
      amount: 2,
    ),
    testMed(
      'Hydrochlorothiazide',
      strength: '12.5 mg',
      form: MedForm.capsule,
      color: 3,
      instructions: 'Drink plenty of water',
      times: const [10 * 60],
    ),
    testMed(
      'Ibuprofen',
      strength: '200 mg',
      color: 6,
      frequency: Frequency.asNeeded,
      amount: 2,
      stock: 38,
      hoursBetween: 6,
    ),
    testMed(
      'Prednisone',
      strength: '10 mg',
      color: 7,
      paused: true,
      times: const [7 * 60 + 30],
    ),
  ];
  final logs = <String, DoseLog>{};
  var n = 0;
  for (var i = 30; i >= 1; i--) {
    final day = addDays(today, -i);
    for (final m in meds.where((m) => !m.paused)) {
      if (!AppData.runsOn(m, day)) continue;
      for (final t in m.times) {
        n++;
        final slot = DateTime(day.year, day.month, day.day, t ~/ 60, t % 60);
        final status = n % 23 == 0
            ? DoseStatus.missed
            : n % 41 == 0
            ? DoseStatus.skipped
            : DoseStatus.taken;
        final log = testLog(
          m,
          slot,
          status,
          at: status == DoseStatus.taken
              ? slot.add(Duration(minutes: n % 17))
              : null,
        );
        logs[log.key] = log;
      }
    }
  }
  final data = AppData(meds: {for (final m in meds) m.id: m}, logs: logs);
  final ibuprofen = data.meds['ibuprofen']!;
  data.takeAsNeeded(
    ibuprofen.id,
    testNow.subtract(const Duration(days: 2, hours: 3)),
  );

  void take(String id, int hour, int minute) {
    final slot = DateTime(today.year, today.month, today.day, hour);
    final dose = data
        .dosesOn(today)
        .firstWhere((d) => d.medId == id && d.slot == slot);
    data.answer(
      dose,
      DoseStatus.taken,
      DateTime(today.year, today.month, today.day, hour, minute),
    );
  }

  data
    ..saveAppointment(
      Appointment(
        id: 1,
        title: 'Dr. Okafor, blood pressure check',
        at: today.add(const Duration(hours: 15, minutes: 30)),
        place: 'Riverside Clinic, room 4',
        notes: 'Ask about the dizziness in the mornings',
      ),
    )
    ..saveAppointment(
      Appointment(
        id: 2,
        title: 'Eye test',
        at: addDays(today, -20).add(const Duration(hours: 9)),
      ),
    );

  for (final (i, (upper, lower)) in const [
    (142, 91), (138, 88), (145, 92), (136, 90), (139, 86), (131, 85), //
    (134, 88), (128, 82), (133, 84), (126, 81), (129, 83), (128, 82),
  ].indexed) {
    data.saveReading(
      HealthReading(
        id: data.nextReadingId,
        kind: HealthKind.bloodPressure,
        at: addDays(today, 3 * i - 33).add(Duration(hours: 9, minutes: i)),
        value: upper.toDouble(),
        lower: lower.toDouble(),
        pulse: i.isEven ? null : 70,
        unit: HealthUnit.mmHg,
        note: i == 10 ? 'Before breakfast, sitting down' : '',
      ),
    );
  }
  for (final (i, (what, rating)) in const [
    ('Dizzy when getting up', 4),
    ('Headache', 2),
    ('Slept well, good mood', 1),
  ].indexed) {
    data.saveReading(
      HealthReading(
        id: data.nextReadingId,
        kind: HealthKind.symptom,
        at: addDays(today, 2 * i - 5).add(const Duration(hours: 20)),
        value: rating.toDouble(),
        symptom: what,
      ),
    );
  }

  take('metformin', 8, 4);
  take('amlodipine', 8, 4);
  data.setNote(
    data.dosesOn(today).firstWhere((d) => d.medId == 'amlodipine').log!,
    'Felt dizzy after getting up, better by lunch',
  );
  data.snooze(DateTime(today.year, today.month, today.day, 10), testNow);
  return data;
}

Dose doseFor(AppData data, String medId, DateTime slot) =>
    data.dosesOn(slot).firstWhere((d) => d.medId == medId && d.slot == slot);

Finder doseTile(String medId, int hour) => find.byWidgetPredicate(
  (w) => w is DoseTile && w.dose.medId == medId && w.dose.slot.hour == hour,
);
