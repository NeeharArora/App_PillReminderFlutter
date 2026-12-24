import 'dart:convert';
import 'dart:typed_data';

import 'package:file_selector_platform_interface/file_selector_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pill_reminder/app_data.dart';
import 'package:pill_reminder/models.dart';
import 'package:pill_reminder/planner.dart';
import 'package:share_plus_platform_interface/share_plus_platform_interface.dart'
    hide XFile;

import 'support.dart';

class _Files extends FileSelectorPlatform {
  _Files(this.text);
  final String? text;

  @override
  Future<XFile?> openFile({
    List<XTypeGroup>? acceptedTypeGroups,
    String? initialDirectory,
    String? confirmButtonText,
  }) async => text == null
      ? null
      : XFile.fromData(Uint8List.fromList(utf8.encode(text!)));
}

class _Share extends SharePlatform {
  ShareParams? params;
  @override
  Future<ShareResult> share(ShareParams params) async {
    this.params = params;
    return const ShareResult('', ShareResultStatus.success);
  }
}

AppData dataWith(List<Medication> meds) =>
    AppData(meds: {for (final m in meds) m.id: m});

void main() {
  appTest('a dose too soon warns first, and can still be logged', (app) async {
    await app.open(
      dataWith([
        testMed('Ibuprofen', frequency: Frequency.asNeeded, hoursBetween: 6),
      ]),
    );
    await app.tapText('Log a dose');
    expect(find.text('Wait until 4:20 PM'), findsOneWidget);

    app.now = app.now.add(const Duration(minutes: 5));
    await app.tapText('Log a dose');
    expect(find.text('Too soon'), findsOneWidget);
    await app.tapText('Cancel');
    expect(app.store.data.logs, hasLength(1));

    await app.tapText('Log a dose');
    await app.tapText('Log anyway');
    expect(app.store.data.logs, hasLength(2));
    expect(find.text('Wait until 4:25 PM'), findsOneWidget);
  });

  appTest('limits are set in the form and can be removed', (app) async {
    await app.open(
      dataWith([testMed('Ibuprofen', frequency: Frequency.asNeeded)]),
    );
    await app.tab('Medications');
    await app.tapText('Ibuprofen');
    await app.tapText('Edit');
    await app.tap(find.byTooltip('More hours'));
    await app.tap(find.byTooltip('More hours'));
    await app.tap(find.byTooltip('More doses'));
    await app.tapText('Save');
    expect(app.med('Ibuprofen').hoursBetween, 2);
    expect(app.med('Ibuprofen').maxPerDay, 1);
    expect(find.text('2 hours'), findsOneWidget);

    await app.tapText('Edit');
    await app.tap(find.byTooltip('Fewer doses'));
    await app.tapText('Save');
    expect(app.med('Ibuprofen').maxPerDay, isNull);
  });

  appTest('add an appointment, see it on its day, then delete it', (app) async {
    app.reminders.allowed = false;
    await app.open(AppData());
    await app.tab('Medications');
    await app.tapText('Doctor appointments');
    await app.tap(find.byTooltip('Add appointment'));
    await app.tapText('Save');
    expect(find.text('Enter who or what it is for'), findsOneWidget);
    await app.type(find.byType(TextField).first, 'Dr. Lee');
    // A week ahead by default. Two days ahead is on the week strip.
    await app.tapText('Day');
    await app.tapText('20');
    await app.tapText('OK');
    expect(find.text('Reminder tomorrow at 10:00 AM.'), findsOneWidget);
    await app.tapText('Save');

    expect(app.reminders.requests, 1);
    expect(app.reminders.plan!.reminders.single.at, DateTime(2026, 3, 19, 10));
    expect((await app.saved()).appointments, hasLength(1));
    await app.tap(find.byType(BackButton));
    expect(
      find.text('Next: Dr. Lee, Friday, Mar 20 at 10:00 AM'),
      findsOneWidget,
    );
    await app.tab('Today');
    expect(find.text('Dr. Lee'), findsNothing);
    await app.tap(find.bySemanticsLabel('Friday, March 20'));
    await app.tapText('Dr. Lee');
    await app.tapText('Delete appointment');
    await app.tapText('Delete');
    expect(app.store.data.appointments, isEmpty);
    expect(app.reminders.plan!.reminders, isEmpty);
  });

  appTest('a reminder time already past is pointed out', (app) async {
    await app.open(
      AppData()..saveAppointment(
        Appointment(
          id: 1,
          title: 'Dr. Lee',
          at: testNow.add(const Duration(hours: 3)),
        ),
      ),
    );
    await app.tapText('Dr. Lee');
    expect(find.textContaining('has passed'), findsOneWidget);
    await app.tapText('1 day before');
    await app.tap(find.text('1 hour before').last);
    expect(find.text('Reminder today at 12:20 PM.'), findsOneWidget);
    await app.tapText('Save');
    expect(
      app.reminders.plan!.reminders.single.id,
      appointmentReminderId(app.store.data.appointments[1]!),
    );
  });

  appTest('a saved backup brings everything back', (app) async {
    final share = _Share();
    SharePlatform.instance = share;
    app.addPhoto('metformin.jpg');
    await app.open(seededData());
    await app.tab('Settings');
    await app.tapText('Save a backup');
    final params = share.params!;
    expect(params.fileNameOverrides, ['pill-reminder-2026-03-18.json']);
    final text = await params.files!.single.readAsString();

    // A restored photo gets a new file name.
    List<Object?> meds() => [
      for (final m in app.store.data.meds.values)
        m.copyWith(photo: '').toJson(),
    ];
    final before = meds();
    await app.store.deleteMedication('metformin');
    FileSelectorPlatform.instance = _Files(text);
    await app.tapText('Restore from a backup');
    expect(find.textContaining('from today at 10:20 AM'), findsOneWidget);
    await app.tapText('Cancel');
    expect(app.store.data.meds, isNot(contains('metformin')));

    await app.tapText('Restore from a backup');
    await app.tapText('Replace');
    expect(find.text('Backup restored.'), findsOneWidget);
    expect(meds(), before);
    expect(
      app.store.photos.file(app.med('Metformin').photo)!.readAsBytesSync(),
      testPhoto,
    );
    expect((await app.saved()).logs, hasLength(app.store.data.logs.length));
  });

  appTest('restoring the wrong file, or none, changes nothing', (app) async {
    await app.open(dataWith([testMed('Aspirin')]));
    await app.tab('Settings');
    FileSelectorPlatform.instance = _Files(null);
    await app.tapText('Restore from a backup');
    FileSelectorPlatform.instance = _Files('{"app":"other"}');
    await app.tapText('Restore from a backup');
    expect(
      find.text('That file is not a Pill Reminder backup.'),
      findsOneWidget,
    );
    expect(app.store.data.meds, hasLength(1));
  });
}
