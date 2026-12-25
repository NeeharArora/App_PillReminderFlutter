/// Runs the real app on an iPhone simulator with the real plugins: iOS holds
/// the notifications and the preferences, and nothing is faked but the
/// permission prompt. See run_on_simulator.sh.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pill_reminder/app_data.dart';
import 'package:pill_reminder/backup.dart';
import 'package:pill_reminder/main.dart' as app;
import 'package:pill_reminder/models.dart';
import 'package:pill_reminder/planner.dart';
import 'package:pill_reminder/reminders.dart';
import 'package:pill_reminder/storage.dart';
import 'package:pill_reminder/store.dart';
import 'package:pill_reminder/ui/today_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../test/ui/support.dart' show seededData, testNow;

const _shots = String.fromEnvironment('SHOTS');

final _plugin = FlutterLocalNotificationsPlugin();

/// The app's own reminders, except that they ask for provisional permission.
/// iOS grants that without its prompt, which a test can't tap.
class QuietReminders extends LocalReminders {
  IOSFlutterLocalNotificationsPlugin get _ios => _plugin
      .resolvePlatformSpecificImplementation<
        IOSFlutterLocalNotificationsPlugin
      >()!;

  @override
  Future<bool> requestPermission() async =>
      await _ios.requestPermissions(
        alert: true,
        badge: true,
        sound: true,
        provisional: true,
      ) ??
      false;

  @override
  Future<bool?> isAllowed() async {
    final p = await _ios.checkPermissions();
    return p != null && (p.isEnabled || p.isProvisionalEnabled);
  }
}

Future<Set<int>> pending() async => {
  for (final p in await _plugin.pendingNotificationRequests()) p.id,
};

Future<Set<int?>> delivered() async => {
  for (final a in await _plugin.getActiveNotifications()) a.id,
};

Set<int> planned(AppData data, DateTime now) => {
  for (final r in planReminders(data, now).reminders) r.id,
};

Medication med(DateTime now, List<int> times, {double? stock, DateTime? end}) =>
    Medication(
      id: 'a',
      name: 'Aspirin',
      times: times..sort(),
      startDate: dayOf(now),
      scheduleFrom: now,
      endDate: end,
      stock: stock,
    );

int clock(DateTime t) => t.hour * 60 + t.minute;

Future<void> waitFor(WidgetTester tester, bool Function() done) async {
  final end = DateTime.now().add(const Duration(seconds: 30));
  while (!done()) {
    if (DateTime.now().isAfter(end)) fail('Timed out waiting for the app');
    await tester.pump(const Duration(milliseconds: 100));
  }
  await tester.pumpAndSettle();
}

/// Asks run_on_simulator.sh for a picture of the whole screen, system bars
/// included, and waits until it is there. A busy Mac can take over half a
/// minute, and a missing picture says nothing about the app, so it goes on.
Future<void> shot(WidgetTester tester, String name) async {
  if (_shots.isEmpty) return;
  await tester.pump(const Duration(milliseconds: 700));
  final request = File('$_shots/$name.request')..createSync();
  final end = DateTime.now().add(const Duration(minutes: 2));
  while (request.existsSync()) {
    if (DateTime.now().isAfter(end)) {
      debugPrint('No picture of $name');
      request.deleteSync();
      break;
    }
    await tester.pump(const Duration(milliseconds: 100));
  }
  await tester.pumpAndSettle();
}

/// Puts what is on the screen into words, for judging it from the log alone.
void describe(WidgetTester tester, String screen) {
  final styles = <String, String>{};
  for (final e in find.byType(RichText).hitTestable().evaluate()) {
    final text = e.widget as RichText;
    final style = text.text.style;
    if (style == null || style.fontFamily == 'MaterialIcons') continue;
    final size = text.textScaler.scale(style.fontSize!);
    styles['${size.toStringAsFixed(1)} w${style.fontWeight?.value} '
        '${style.fontFamily}'] ??= text.text
        .toPlainText();
  }
  final media = MediaQueryData.fromView(tester.view);
  debugPrint(
    'FACTS $screen: screen ${media.size}, safe area ${media.viewPadding}, '
    'text scale ${media.textScaler.scale(1)}',
  );
  for (final k in styles.keys.toList()..sort()) {
    debugPrint('FACTS $screen: $k, such as "${styles[k]}"');
  }
}

Future<void> clearPhone() async {
  await _plugin.cancelAll();
  final prefs = SharedPreferencesAsync();
  for (final k in await prefs.getKeys()) {
    if (k.startsWith('data_') || k.startsWith('action_')) {
      await prefs.remove(k);
    }
  }
}

Future<Store> open(
  WidgetTester tester, {
  DateTime? now,
  DateTime Function()? clock,
}) async {
  final store = Store(
    Storage(),
    QuietReminders(),
    clock: clock ?? (now == null ? DateTime.now : () => now),
  );
  await tester.pumpWidget(app.PillApp(store: store, ready: store.start()));
  await waitFor(tester, () => find.byType(app.Home).evaluate().isNotEmpty);
  return store;
}

/// Stops the app's timer.
Future<void> close(WidgetTester tester) => tester.pumpWidget(const SizedBox());

/// Also writes what is printed, results included, where run_on_simulator.sh
/// reads it.
void main() => runZoned(
  _tests,
  zoneSpecification: ZoneSpecification(
    print: (self, parent, zone, line) {
      if (_shots.isNotEmpty) {
        File('$_shots/log.txt')
            .writeAsStringSync('$line\n', mode: FileMode.append, flush: true);
      }
      parent.print(zone, line);
    },
  ),
);

void _tests() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  // iOS can turn this on at any moment after it starts. In the middle of a test
  // that counts as a semantics handle the test forgot to dispose.
  binding.platformDispatcher.semanticsEnabledTestValue = true;

  setUp(clearPhone);

  testWidgets('starts through main() and shows the empty screen', (t) async {
    app.main();
    await waitFor(
      t,
      () => find.text('Add your first medication').evaluate().isNotEmpty,
    );
    await shot(t, '1_empty');
    await close(t);
  });

  testWidgets('a medication added on screen gets its reminders', (t) async {
    final store = await open(t);
    await t.tap(find.text('Add medication'));
    await t.pumpAndSettle();
    await shot(t, '2_add');
    final name = find.widgetWithText(TextFormField, 'Name');
    await t.tap(name);
    await t.pumpAndSettle();
    await t.enterText(name, 'Aspirin');
    await shot(t, '3_add_keyboard');
    await t.tap(find.text('Save'));
    // Permission is asked for and the reminders set up after the save.
    await waitFor(
      t,
      () => name.evaluate().isEmpty && store.remindersAllowed == true,
    );
    await store.refresh();

    expect(store.reminderError, isFalse);
    expect(store.data.meds.values.single.name, 'Aspirin');
    expect(await pending(), planned(store.data, DateTime.now()));
    expect(await pending(), contains(keepAliveId));
    await close(t);
  });

  testWidgets('iOS holds exactly the planned reminders, at most 64', (t) async {
    final now = DateTime.now();
    final slot = floorMinute(now);
    final store = await open(t, now: now);
    await store.saveMedication(
      med(now, [
        for (var h = 0; h < 24; h += 4) clock(slot.add(Duration(hours: h))),
      ], stock: 10),
      scheduleChanged: true,
    );
    expect(store.remindersAllowed, isTrue);
    expect(store.reminderError, isFalse);

    var held = await pending();
    expect(held, hasLength(64));
    expect(held, planned(store.data, now));
    // Due now, so the first alert is past and both follow-ups are waiting.
    final followUps = {reminderId(slot, 1), reminderId(slot, 2)};
    expect(held, containsAll(followUps));
    expect(held, isNot(contains(reminderId(slot, 0))));

    // Taken: its follow-ups go, the next dose's alert stays.
    final dose = store.data.dosesOn(slot).firstWhere((d) => d.slot == slot);
    await store.answer(dose, DoseStatus.taken);
    held = await pending();
    expect(held.intersection(followUps), isEmpty);
    expect(held, contains(reminderId(slot.add(const Duration(hours: 4)), 0)));
    expect(held, planned(store.data, now));
    expect(held.length, lessThanOrEqualTo(64));

    // A new app on the same phone finds the same data.
    final again = Store(Storage(), QuietReminders(), clock: () => now);
    await again.start();
    expect(again.dataUnreadable, isFalse);
    expect(again.data.toJson(), store.data.toJson());
    expect(again.data.logs.values.single.status, DoseStatus.taken);
    expect(again.data.meds['a']!.stock, 9);
    expect(await pending(), held);
    await close(t);
  });

  testWidgets('an alert button queues the answer and reschedules', (t) async {
    final now = DateTime.now();
    final slot = floorMinute(now);
    final store = Store(Storage(), QuietReminders(), clock: () => now);
    await store.start();
    await store.saveMedication(med(now, [clock(slot)]), scheduleChanged: true);
    final followUps = {reminderId(slot, 1), reminderId(slot, 2)};
    expect(await pending(), containsAll(followUps));

    // What the plugin calls. It runs handleAction with the app's own storage
    // and reminders.
    await onReminderAction(
      NotificationResponse(
        notificationResponseType:
            NotificationResponseType.selectedNotificationAction,
        id: reminderId(slot, 0),
        actionId: ActionKind.taken.name,
        payload: slot.toIso8601String(),
      ),
    );
    expect(await pending(), isNotEmpty);
    expect((await pending()).intersection(followUps), isEmpty);
    final queued = await Storage().pendingActions();
    expect(queued.values.single.kind, ActionKind.taken);
    expect(queued.values.single.slot, slot);

    // The app takes the answer in and empties the queue.
    await store.refresh();
    expect(store.data.logs.values.single.status, DoseStatus.taken);
    expect(await Storage().pendingActions(), isEmpty);
    expect((await pending()).intersection(followUps), isEmpty);
  });

  testWidgets('iOS delivers a reminder when due, and it clears when taken', (
    t,
  ) async {
    final store = await open(t);
    // On a whole minute, far enough ahead to be set up in time. One day only,
    // so a slow machine has little to set up.
    final slot = floorMinute(
      DateTime.now().add(const Duration(minutes: 1, seconds: 45)),
    );
    await store.saveMedication(
      med(DateTime.now(), [clock(slot)], end: dayOf(slot)),
      scheduleChanged: true,
    );
    // Its reminder is due at the same moment.
    final visit = Appointment(
      id: 1,
      title: 'Dr. Lee',
      at: slot.add(const Duration(hours: 1)),
      remindMinutes: 60,
    );
    await store.saveAppointment(visit);
    final id = reminderId(slot, 0);
    final visitId = appointmentReminderId(visit);
    expect(await pending(), containsAll({id, visitId}));
    expect((await delivered()).intersection({id, visitId}), isEmpty);

    final late = slot.add(const Duration(seconds: 45));
    while (!(await delivered()).containsAll({id, visitId})) {
      if (DateTime.now().isAfter(late)) fail('Not delivered');
      await t.pump(const Duration(milliseconds: 500));
    }
    expect(DateTime.now().isBefore(slot), isFalse);
    debugPrint('Delivered ${DateTime.now().difference(slot)} after it was due');
    await shot(t, '4_due');

    await store.answer(
      store.data.dosesOn(slot).firstWhere((d) => d.slot == slot),
      DoseStatus.taken,
    );
    // The appointment is still to come, so its alert stays on screen.
    var shown = await delivered();
    expect(shown, isNot(contains(id)));
    expect(shown, contains(visitId));
    await store.deleteAppointment(visit.id);
    shown = await delivered();
    expect(shown, isNot(contains(visitId)));
    await close(t);
  });

  testWidgets('an appointment keeps its reminder until it is deleted', (
    t,
  ) async {
    final now = DateTime.now();
    final slot = floorMinute(now);
    final store = Store(Storage(), QuietReminders(), clock: () => now);
    await store.start();
    await store.saveMedication(med(now, [clock(slot)]), scheduleChanged: true);
    final visit = Appointment(
      id: store.data.nextAppointmentId,
      title: 'Dr. Lee',
      at: slot.add(const Duration(days: 3)),
      place: 'Room 4',
    );
    await store.saveAppointment(visit);
    final id = appointmentReminderId(visit);
    final held = (await _plugin.pendingNotificationRequests())
        .where((p) => p.id == id)
        .single;
    expect(held.title, 'Appointment: Dr. Lee');
    expect(held.body, contains('Room 4'));

    // Answered in the app, then with the button of the alert.
    final dose = store.data.dosesOn(slot).firstWhere((d) => d.slot == slot);
    await store.answer(dose, DoseStatus.skipped);
    expect(await pending(), contains(id));
    await store.undo(dose);
    await onReminderAction(
      NotificationResponse(
        notificationResponseType:
            NotificationResponseType.selectedNotificationAction,
        id: reminderId(slot, 0),
        actionId: ActionKind.taken.name,
        payload: slot.toIso8601String(),
      ),
    );
    expect(await pending(), contains(id));
    await store.refresh();
    expect(store.data.logs.values.single.status, DoseStatus.taken);
    expect(await pending(), contains(id));

    await store.deleteAppointment(visit.id);
    expect(await pending(), isNot(contains(id)));
    expect(await pending(), planned(store.data, now));
    expect((await Storage().load()).appointments, isEmpty);
  });

  testWidgets('an as-needed dose too soon warns first', (t) async {
    var now = testNow;
    await Storage().save(
      AppData(
        meds: {
          'a': Medication(
            id: 'a',
            name: 'Ibuprofen',
            frequency: Frequency.asNeeded,
            startDate: dayOf(now),
            scheduleFrom: now,
            hoursBetween: 6,
          ),
        },
      ),
    );
    final store = await open(t, clock: () => now);
    Future<int> saved() async => (await Storage().load()).logs.length;

    await t.tap(find.text('Log a dose'));
    await waitFor(t, () => store.data.logs.length == 1);
    expect(find.textContaining('Wait until'), findsOneWidget);

    now = now.add(const Duration(minutes: 5));
    await t.tap(find.text('Log a dose'));
    await t.pumpAndSettle();
    expect(find.text('Too soon'), findsOneWidget);
    await shot(t, '4_too_soon');
    describe(t, 'too soon');
    await t.tap(find.text('Cancel'));
    await t.pumpAndSettle();
    expect(await saved(), 1);

    await t.tap(find.text('Log a dose'));
    await t.pumpAndSettle();
    await t.tap(find.text('Log anyway'));
    await waitFor(t, () => store.data.logs.length == 2);
    await store.refresh();
    expect(await saved(), 2);
    await close(t);
  });

  testWidgets('a backup brings back the data and the reminders', (t) async {
    final now = DateTime.now();
    final slot = floorMinute(now);
    final store = Store(Storage(), QuietReminders(), clock: () => now);
    await store.start();
    await store.saveMedication(
      med(now, [clock(slot)], stock: 10, end: addDays(dayOf(now), 5)),
      scheduleChanged: true,
    );
    await store.saveAppointment(
      Appointment(
        id: 1,
        title: 'Dr. Lee',
        at: slot.add(const Duration(days: 3)),
      ),
    );
    await store.answer(
      store.data.dosesOn(slot).firstWhere((d) => d.slot == slot),
      DoseStatus.taken,
    );
    final before = store.data.toJson();
    final held = await pending();
    expect(held, isNotEmpty);
    // The share sheet belongs to iOS, so the file is written here.
    final file = File('${Directory.systemTemp.path}/backup.json');
    await file.writeAsString(Backup(store.data, now).encode());

    // The app is deleted and installed again.
    await clearPhone();
    final fresh = Store(Storage(), QuietReminders(), clock: () => now);
    await fresh.start();
    expect(fresh.data.meds, isEmpty);
    expect(await pending(), isEmpty);

    await fresh.restore(Backup.decode(await file.readAsString()));
    await file.delete();
    expect(fresh.reminderError, isFalse);
    expect(fresh.data.toJson(), before);
    expect(await pending(), held);

    final again = Store(Storage(), QuietReminders(), clock: () => now);
    await again.start();
    expect(again.data.toJson(), before);
    expect(again.data.meds['a']!.stock, 9);
  });

  testWidgets('screens with a month of data', (t) async {
    await Storage().save(seededData());
    await open(t, now: testNow);
    Finder tab(String label) => find.descendant(
      of: find.byType(NavigationBar),
      matching: find.text(label),
    );
    // Clear of the Dynamic Island and the home indicator.
    final media = MediaQueryData.fromView(t.view);
    final safe = media.viewPadding;
    expect(safe.top, greaterThan(40));
    expect(safe.bottom, greaterThan(20));
    expect(
      t.getRect(find.byType(TodayScreen)).top,
      greaterThanOrEqualTo(safe.top),
    );
    expect(
      t.getRect(tab('Today')).bottom,
      lessThanOrEqualTo(media.size.height - safe.bottom),
    );
    await shot(t, '5_today');
    describe(t, 'today');
    for (final (i, label) in ['Medications', 'History', 'Settings'].indexed) {
      await t.tap(tab(label));
      await t.pumpAndSettle();
      await shot(t, '${6 + i}_${label.toLowerCase()}');
      describe(t, label.toLowerCase());
    }
    t.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    addTearDown(t.platformDispatcher.clearPlatformBrightnessTestValue);
    await t.tap(tab('Today'));
    await t.pumpAndSettle();
    await shot(t, '9_today_dark');
    await close(t);
  });
}
