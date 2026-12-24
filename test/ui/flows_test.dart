import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pill_reminder/app_data.dart';
import 'package:pill_reminder/models.dart';
import 'package:pill_reminder/storage.dart';
import 'package:pill_reminder/ui/dose_tile.dart';

import 'support.dart';

AppData dataWith(List<Medication> meds) =>
    AppData(meds: {for (final m in meds) m.id: m});

Finder field(String label) => find.widgetWithText(TextFormField, label);
Finder takeButton(String name) => find.byTooltip('Mark $name as taken');

DateTime at(int hour, [int minute = 0, int day = 18]) =>
    DateTime(2026, 3, day, hour, minute);

void main() {
  group('Today', () {
    appTest('tapping the circle takes the dose, tapping again undoes it', (
      app,
    ) async {
      await app.open(dataWith([testMed('Aspirin', stock: 10)]));
      expect(find.text('Overdue'), findsOneWidget);

      await app.tap(takeButton('Aspirin'));
      expect(find.text('Taken at 10:20 AM'), findsOneWidget);
      expect(find.text('All 1 taken'), findsOneWidget);
      expect(app.med('Aspirin').stock, 9);
      expect((await app.saved()).logs, hasLength(1));

      app.now = at(10, 21);
      await app.tap(find.byTooltip('Undo Aspirin'));
      expect(find.text('0 of 1 taken'), findsOneWidget);
      expect(app.med('Aspirin').stock, 10);
      expect((await app.saved()).logs, isEmpty);
    });

    appTest('a shaky double tap leaves the dose taken', (app) async {
      await app.open(dataWith([testMed('Aspirin')]));
      final circle = app.tester.getCenter(takeButton('Aspirin'));
      await app.tester.tapAt(circle);
      await app.tester.pump(const Duration(milliseconds: 150));
      app.now = app.now.add(const Duration(milliseconds: 150));
      await app.tester.tapAt(circle);
      await app.tester.pumpAndSettle();
      expect(find.text('Taken at 10:20 AM'), findsOneWidget);
    });

    appTest('taken at another time records that time', (app) async {
      await app.open(dataWith([testMed('Aspirin')]));
      await app.tapText('Aspirin');
      await app.tapText('Taken at another time');
      // One step down the minute column: 8:00 to 8:01.
      await app.tester.drag(
        find.byType(CupertinoPicker).at(2),
        const Offset(0, -40),
      );
      await app.tester.pumpAndSettle();
      await app.tapText('Set time');
      expect(find.text('Taken at 8:01 AM'), findsOneWidget);
      expect(app.store.data.logs.values.single.at, at(8, 1));
    });

    appTest('the time wheel opens for a dose that is not due yet', (app) async {
      await app.open(
        dataWith([
          testMed('Aspirin', times: const [20 * 60]),
        ]),
      );
      await app.tapText('Aspirin');
      await app.tapText('Taken at another time');
      await app.tapText('Set time');
      expect(find.text('Taken at 10:20 AM'), findsOneWidget);
    });

    appTest('take all answers only the open doses at that time', (app) async {
      final data = dataWith([
        testMed('Aspirin'),
        testMed('Biotin'),
        testMed('Calcium'),
        testMed('Digoxin', times: const [20 * 60]),
      ]);
      data.answer(doseFor(data, 'biotin', at(8)), DoseStatus.skipped, at(8, 5));
      await app.open(data);
      await app.tapText('Mark all 2 as taken');
      expect(find.text('2 of 4 taken'), findsOneWidget);
      expect(find.text('Skipped'), findsOneWidget);
      expect(find.text('Next: Digoxin at 8:00 PM'), findsOneWidget);
    });

    appTest('skip, then change it to taken from the sheet', (app) async {
      await app.open(dataWith([testMed('Aspirin', stock: 5)]));
      await app.tapText('Aspirin');
      await app.tapText('Skip this dose');
      expect(find.text('Skipped'), findsOneWidget);
      expect(app.med('Aspirin').stock, 5);

      await app.tapText('Aspirin');
      expect(find.text('Skip this dose'), findsNothing);
      await app.tapText('Taken now');
      expect(find.text('Taken at 10:20 AM'), findsOneWidget);
      expect(app.med('Aspirin').stock, 4);
    });

    appTest('snooze shows when the reminder comes back', (app) async {
      await app.open(dataWith([testMed('Aspirin')]));
      await app.tapText('Aspirin');
      await app.tapText('Remind me in 10 minutes');
      expect(find.text('Snoozed until 10:30 AM'), findsOneWidget);
      expect(app.reminders.plan!.reminders.first.at, at(10, 30));

      app.now = at(10, 31);
      await app.tester.pump(const Duration(seconds: 10));
      await app.tester.pump();
      expect(find.text('Overdue'), findsOneWidget);
    });

    appTest('an open sheet follows an answer given on the lock screen', (
      app,
    ) async {
      await app.open(dataWith([testMed('Aspirin')]));
      await app.tapText('Aspirin');
      expect(find.text('Undo'), findsNothing);

      await Storage().addAction(
        ReminderAction(ActionKind.taken, at(8), at(10, 20)),
      );
      await app.store.refresh();
      await app.tester.pumpAndSettle();
      expect(find.text('Taken now'), findsNothing);
      expect(find.text('Change time taken'), findsOneWidget);
      app.now = at(10, 25);
      await app.tapText('Undo');
      expect(find.text('Overdue'), findsOneWidget);
    });

    appTest('log an as-needed dose once per tap, then remove it', (app) async {
      await app.open(
        dataWith([
          testMed('Ibuprofen', frequency: Frequency.asNeeded, stock: 10),
        ]),
      );
      final log = app.tester.getCenter(find.text('Log a dose'));
      await app.tester.tapAt(log);
      await app.tester.pump(const Duration(milliseconds: 150));
      app.now = app.now.add(const Duration(milliseconds: 150));
      await app.tester.tapAt(log);
      await app.tester.pumpAndSettle();
      expect(find.text('1 tablet at 10:20 AM'), findsOneWidget);
      expect(find.text('Last: today, 10:20 AM'), findsOneWidget);
      expect(app.med('Ibuprofen').stock, 9);

      app.now = at(10, 21);
      await app.tapText('Log a dose');
      expect(app.store.data.logs, hasLength(2));

      await app.tap(find.byTooltip('Remove this dose').last);
      await app.tapText('Remove');
      expect(app.store.data.logs, hasLength(1));
      expect(app.med('Ibuprofen').stock, 9);
    });

    appTest('refill from the low-supply banner', (app) async {
      await app.open(dataWith([testMed('Aspirin', stock: 3)]));
      expect(find.text('Aspirin: 3 tablets left'), findsOneWidget);
      await app.tapText('Refill');

      await app.type(find.byType(TextField), '0');
      await app.tapText('Add to supply');
      expect(app.med('Aspirin').stock, 3, reason: 'zero is not a refill');

      await app.tapText('60');
      await app.tapText('Add to supply');
      expect(app.med('Aspirin').stock, 63);
      expect(find.text('Refill'), findsNothing);
    });

    appTest('just after midnight the late dose is on Today', (app) async {
      await app.open(
        dataWith([
          testMed('Aspirin', times: const [8 * 60, 23 * 60 + 30]),
        ]),
      );
      app.now = at(0, 5, 19);
      await app.store.refresh();
      await app.tester.pumpAndSettle();
      expect(find.text('Yesterday, 11:30 PM'), findsOneWidget);
      expect(find.text('Overdue'), findsOneWidget);
      await app.tap(takeButton('Aspirin').first);
      expect(find.text('Taken Mar 19 at 12:05 AM'), findsOneWidget);
      expect(find.text('0 of 2 taken'), findsOneWidget);

      app.now = at(7, 0, 19);
      await app.store.refresh();
      await app.tester.pumpAndSettle();
      expect(find.text('Yesterday, 11:30 PM'), findsNothing);

      // By morning a tick means it was taken last night, not just now.
      final late = doseFor(app.store.data, 'aspirin', at(23, 30));
      expect(oneTapTime(late, app.now), at(23, 30));
    });

    appTest('a picked day is dropped when a new day starts', (app) async {
      await app.open(dataWith([testMed('Aspirin')]));
      await app.tapText('17');
      expect(find.text('Yesterday'), findsOneWidget);
      app.now = at(7, 0, 19);
      await app.store.refresh();
      await app.tester.pumpAndSettle();
      expect(find.text('Today'), findsNWidgets(2)); // title and tab
      expect(app.store.data.logs.values.single.status, DoseStatus.missed);
    });

    appTest('notifications off: turn on asks, then falls back to Settings', (
      app,
    ) async {
      app.reminders
        ..allowed = false
        ..grants = false;
      await app.open(dataWith([testMed('Aspirin')]));
      await app.tapText('Turn on');
      expect(app.reminders.requests, 1);
      expect(app.reminders.settingsOpened, 1);

      app.reminders.grants = true;
      await app.tapText('Turn on');
      expect(find.text('Turn on'), findsNothing);
    });
  });

  group('Medication form', () {
    appTest('add a medication and see its dose on Today', (app) async {
      app.reminders.allowed = false;
      await app.open(AppData());
      await app.tapText('Add medication');
      await app.type(field('Name'), ' Lisinopril ');
      await app.type(field('Strength (optional)'), '10 mg');
      await app.tapText('8:00 AM');
      await app.tester.drag(
        find.byType(CupertinoPicker).first,
        const Offset(0, -32 * 4 - 8),
      );
      await app.tester.pumpAndSettle();
      await app.tapText('Set time');
      expect(find.text('12:00 PM'), findsOneWidget);
      await app.tap(field('Amount per dose'));
      await app.type(field('Amount per dose'), '0,5');
      await app.tapText('Save');

      expect(find.text('Lisinopril 10 mg'), findsOneWidget);
      expect(find.text('0.5 tablets'), findsOneWidget);
      expect(find.text('12:00 PM'), findsOneWidget);
      expect(app.reminders.requests, 1, reason: 'asks once there is a dose');
      expect(app.reminders.plan!.reminders.first.at, at(12));
      expect((await app.saved()).meds, hasLength(1));
    });

    appTest('a first dose that is tomorrow is announced', (app) async {
      await app.open(AppData());
      await app.tapText('Add medication');
      await app.type(field('Name'), 'Aspirin');
      await app.tapText('Save');
      expect(find.text('Next: Aspirin, Tomorrow at 8:00 AM'), findsOneWidget);
    });

    appTest('double tapping Save adds one medication', (app) async {
      await app.open(AppData());
      await app.tapText('Add medication');
      await app.type(field('Name'), 'Aspirin');
      await app.tester.tap(find.text('Save'));
      await app.tester.tap(find.text('Save'), warnIfMissed: false);
      await app.tester.pumpAndSettle();
      expect(app.store.data.meds, hasLength(1));
      expect(find.text('Add medication'), findsNothing);
      expect(find.byType(NavigationBar), findsOneWidget);
    });

    appTest('Save scrolls back to the field that needs fixing', (app) async {
      await app.open(AppData());
      await app.tapText('Add medication');
      await app.tap(find.byType(Switch));
      await app.tapText('Save');
      expect(find.text('Enter a name').hitTestable(), findsOneWidget);

      await app.type(field('Name'), 'Aspirin');
      await app.type(field('Amount per dose'), '0');
      await app.tapText('Save');
      expect(find.text('Enter a number above 0').hitTestable(), findsOneWidget);
      await app.type(field('Amount per dose'), '1');
      await app.tapText('Save');
      expect(find.text('Enter a number').hitTestable(), findsOneWidget);
      await app.type(field('Amount left now'), '20');
      await app.tapText('Save');
      expect(app.med('Aspirin').stock, 20);
    });

    appTest('the keyboard covers neither the field nor Save', (app) async {
      await app.open(AppData(), phone: phones.first);
      await app.tapText('Add medication');
      await app.tap(field('Instructions (optional)'));
      app.keyboard(true);
      await app.tester.pumpAndSettle();
      final top = phones.first.size.height - phones.first.keyboard;
      expect(app.tester.getBottomLeft(find.text('Save')).dy, lessThan(top));
      expect(find.byType(EditableText).hitTestable(), findsWidgets);
      expect(
        app.tester.getBottomLeft(field('Instructions (optional)')).dy,
        lessThanOrEqualTo(
          app.tester.getTopLeft(find.widgetWithText(FilledButton, 'Save')).dy,
        ),
      );
    });

    appTest('weekdays, cycle and as-needed save what was chosen', (app) async {
      await app.open(dataWith([testMed('Aspirin')]));
      Future<void> edit() async {
        await app.tapText('Aspirin');
        await app.tapText('Edit');
      }

      await app.tab('Medications');
      await edit();
      await app.tapText('Certain days of the week');
      for (final d in const ['Tue', 'Thu', 'Sat', 'Sun', 'Mon', 'Wed', 'Fri']) {
        await app.tapText(d); // the last one has to stay
      }
      await app.tapText('Save');
      expect(app.med('Aspirin').weekdays, {5});
      expect(find.text('Fri · 8:00 AM'), findsOneWidget);

      await app.tapText('Edit');
      await app.tapText('Days on, then days off');
      await app.tap(find.byTooltip('Fewer days').first);
      await app.tapText('Save');
      expect(find.text('20 days on, 7 off · 8:00 AM'), findsOneWidget);

      await app.tapText('Edit');
      await app.tapText('Only when needed');
      expect(find.text('Add a time'), findsNothing);
      await app.tapText('Save');
      expect(app.med('Aspirin').frequency, Frequency.asNeeded);
    });

    appTest('editing keeps history, exact amounts and doses taken meanwhile', (
      app,
    ) async {
      await app.open(dataWith([testMed('Digoxin', amount: .125, stock: 10)]));
      await app.tab('Medications');
      await app.tapText('Digoxin');
      await app.tapText('Edit');
      await app.type(field('Name'), 'Lanoxin');
      // Taken from the lock screen while the form is open.
      await Storage().addAction(
        ReminderAction(ActionKind.taken, at(8), at(10, 20)),
      );
      await app.tapText('Save');
      expect(app.med('Lanoxin').amount, .125);
      expect(app.med('Lanoxin').stock, 9.875);
      expect(app.store.data.logs.values.single.status, DoseStatus.taken);
    });

    appTest('trying out another frequency leaves open doses open', (app) async {
      await app.open(dataWith([testMed('Aspirin')]));
      await app.tab('Medications');
      await app.tapText('Aspirin');
      await app.tapText('Edit');
      await app.tapText('Certain days of the week');
      await app.tapText('Tue');
      await app.tapText('Every day');
      await app.tapText('Save');
      expect(app.store.data.logs, isEmpty, reason: 'nothing marked missed');
    });

    appTest('dates open for a medication started long ago', (app) async {
      await app.open(
        dataWith([testMed('Aspirin', start: DateTime(2018, 5, 4))]),
      );
      await app.tab('Medications');
      await app.tapText('Aspirin');
      await app.tapText('Edit');
      await app.tapText('First day');
      expect(find.text('May 2018'), findsOneWidget);
      await app.tapText('Cancel');
      await app.tapText('Last day');
      expect(find.text('March 2026'), findsOneWidget);
      await app.tapText('25');
      await app.tapText('OK');
      await app.tapText('Save');
      expect(app.med('Aspirin').endDate, DateTime(2026, 3, 25));
      expect(app.med('Aspirin').startDate, DateTime(2018, 5, 4));
    });
  });

  group('Medications', () {
    appTest('one tablet left is enough for the next dose', (app) async {
      await app.open(
        dataWith([
          testMed('Aspirin', times: const [12 * 60, 20 * 60], stock: 1),
        ]),
      );
      await app.tab('Medications');
      await app.tapText('Aspirin');
      expect(find.textContaining('Runs out today'), findsOneWidget);
      await app.store.takeAsNeeded('aspirin');
      await app.tester.pumpAndSettle();
      expect(
        find.textContaining('Not enough for the next dose'),
        findsOneWidget,
      );
    });

    appTest('a finished course says so', (app) async {
      await app.open(dataWith([testMed('Aspirin', end: at(0, 0, 17))]));
      await app.tab('Medications');
      expect(find.text('Ended Mar 17, 2026'), findsOneWidget);
    });

    appTest('pause takes doses off Today and resume brings them back', (
      app,
    ) async {
      await app.open(
        dataWith([
          testMed('Aspirin', times: const [20 * 60]),
        ]),
      );
      await app.tab('Medications');
      await app.tapText('Aspirin');
      await app.tapText('Pause');
      expect(app.reminders.plan!.reminders, isEmpty);
      await app.tap(find.byType(BackButton));
      expect(find.text('Paused'), findsOneWidget);
      await app.tab('Today');
      expect(find.text('No doses scheduled for this day.'), findsOneWidget);

      await app.tab('Medications');
      await app.tapText('Aspirin');
      await app.tapText('Resume');
      await app.tap(find.byType(BackButton));
      await app.tab('Today');
      expect(find.text('Next: Aspirin at 8:00 PM'), findsOneWidget);
    });

    appTest('delete asks first and keeps the history', (app) async {
      final data = dataWith([testMed('Aspirin')]);
      data.answer(doseFor(data, 'aspirin', at(8)), DoseStatus.taken, at(8, 5));
      await app.open(data);
      await app.tab('Medications');
      await app.tapText('Aspirin');
      await app.tapText('Delete medication');
      await app.tapText('Cancel');
      expect(app.store.data.meds, hasLength(1));

      await app.tapText('Delete medication');
      await app.tapText('Delete');
      expect(find.text('Medications you add show up here.'), findsOneWidget);
      await app.tab('History');
      await app.tap(find.text('Aspirin'));
      expect(find.text('Undo'), findsOneWidget);
    });
  });

  group('History', () {
    appTest('ticking off a missed dose records its own time', (app) async {
      final med = testMed('Aspirin', stock: 10);
      final missed = testLog(med, at(8, 0, 10), DoseStatus.missed);
      final data = AppData(meds: {med.id: med}, logs: {missed.key: missed});
      await app.open(data);
      await app.tab('History');
      expect(find.text('0 of 1 taken'), findsNWidgets(1)); // 30 days, not 7
      await app.tapText('10');
      expect(find.text('Tuesday, Mar 10'), findsOneWidget);
      expect(find.text('Missed'), findsOneWidget);
      await app.tap(takeButton('Aspirin'));
      expect(app.store.data.logs.values.single.at, at(8, 0, 10));
      expect(find.text('Taken at 8:00 AM'), findsOneWidget);
      // Scrolled off the top by now.
      expect(find.text('1 of 1 taken', skipOffstage: false), findsOneWidget);
      expect(app.med('Aspirin').stock, 9);

      await app.tapText('Aspirin');
      await app.tapText('Undo');
      expect(find.text('Missed'), findsOneWidget);
    });

    appTest('today is not all taken while a dose is open', (app) async {
      final semantics = app.tester.ensureSemantics();
      final data = dataWith([
        testMed('Aspirin', times: const [8 * 60, 20 * 60]),
      ]);
      data.answer(doseFor(data, 'aspirin', at(8)), DoseStatus.taken, at(8, 5));
      await app.open(data);
      await app.tab('History');
      expect(find.bySemanticsLabel('Today, March 18'), findsOneWidget);
      await app.store.answer(
        doseFor(app.store.data, 'aspirin', at(20)),
        DoseStatus.taken,
      );
      await app.tester.pumpAndSettle();
      expect(
        find.bySemanticsLabel('Today, March 18, all taken'),
        findsOneWidget,
      );
      semantics.dispose();
    });

    appTest('months go back, across a year, and forward to this one', (
      app,
    ) async {
      await app.open(dataWith([testMed('Aspirin')]));
      await app.tab('History');
      final next = find.widgetWithIcon(IconButton, Icons.chevron_right);
      expect(app.tester.widget<IconButton>(next).onPressed, isNull);
      for (var i = 0; i < 3; i++) {
        await app.tap(find.byTooltip('Previous month'));
      }
      expect(find.text('December 2025'), findsOneWidget);
      await app.tapText('31');
      expect(find.text('Wed, Dec 31, 2025'), findsOneWidget);
      for (var i = 0; i < 3; i++) {
        await app.tap(next);
      }
      expect(find.text('March 2026'), findsOneWidget);
      expect(app.tester.widget<IconButton>(next).onPressed, isNull);
    });
  });

  appTest('settings are saved and change the reminders', (app) async {
    await app.open(
      dataWith([
        testMed('Aspirin', times: const [12 * 60]),
      ]),
    );
    int nudges() => app.reminders.plan!.reminders
        .where((r) => r.slot == at(12) && r.at != at(12))
        .length;
    expect(nudges(), 2);
    await app.tab('Settings');
    await app.tap(find.text('2 times'));
    await app.tap(find.text('Never').last);
    expect(nudges(), 0);
    expect(find.text('Time between repeats'), findsNothing);
    await app.tap(find.byType(Switch));
    expect(app.reminders.plan!.reminders.first.title, isNot(contains('Asp')));
    final saved = (await app.saved()).settings;
    expect((saved.nudges, saved.hideNames), (0, true));
  });
}
