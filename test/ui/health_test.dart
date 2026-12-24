import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pill_reminder/app_data.dart';
import 'package:pill_reminder/health.dart';

import 'support.dart';

void main() {
  Future<void> openKind(TestApp app, HealthKind kind) async {
    await app.tab('History');
    await app.tapText('Health log');
    await app.tapText(kind.label);
  }

  final fields = find.byType(TextField);

  appTest('blood pressure is saved, corrected and deleted', (app) async {
    await app.open(AppData());
    await openKind(app, HealthKind.bloodPressure);
    await app.tapText('Add reading');
    await app.type(fields.at(0), '128');
    await app.tapText('Save');
    expect(find.text('Enter a number'), findsOneWidget);
    await app.type(fields.at(1), '82');
    await app.type(fields.at(2), '70');
    app.now = app.now.add(const Duration(minutes: 3));
    await app.tapText('Save');
    expect(find.text('128/82 mmHg, pulse 70'), findsOneWidget);
    // The time it was saved, not the time the form was opened.
    expect(find.text('Today at 10:23 AM'), findsOneWidget);

    await app.tapText('128/82 mmHg, pulse 70');
    await app.type(fields.at(2), '');
    await app.tapText('Day');
    await app.tapText('16');
    await app.tapText('OK');
    await app.tapText('Save');
    expect(find.text('Monday, Mar 16 at 10:23 AM'), findsOneWidget);
    final saved = (await app.saved()).readings.values.single;
    expect(saved.text, '128/82 mmHg');
    expect(saved.at, DateTime(2026, 3, 16, 10, 23));

    await app.tapText('128/82 mmHg');
    await app.tapText('Delete entry');
    await app.tapText('Cancel');
    expect(app.store.data.readings, hasLength(1));
    await app.tapText('Delete entry');
    await app.tapText('Delete');
    expect((await app.saved()).readings, isEmpty);
    expect(find.text('Nothing yet'), findsOneWidget);
  });

  appTest('a likely typing mistake is asked about once', (app) async {
    await app.open(AppData());
    await openKind(app, HealthKind.bloodPressure);
    await app.tapText('Add reading');
    await app.type(fields.at(0), '1280');
    await app.type(fields.at(1), '82');
    await app.tapText('Save');
    expect(find.textContaining('Upper number: 1280'), findsOneWidget);
    await app.tapText('Cancel');
    expect(app.store.data.readings, isEmpty);
    await app.tapText('Save');
    await app.tapText('Save anyway');
    expect(app.store.data.readings, hasLength(1));
  });

  appTest('the chosen unit is remembered, and old entries keep theirs', (
    app,
  ) async {
    await app.open(AppData());
    await openKind(app, HealthKind.weight);
    await app.tapText('Add reading');
    // The phone is set to the United States.
    expect(find.text('Weight, lb'), findsOneWidget);
    await app.type(fields.first, '160');
    await app.tapText('Save');

    await app.tapText('Add reading');
    await app.tapText('lb');
    await app.tap(find.text('kg').last);
    await app.type(fields.first, '72,5');
    await app.tapText('Save');
    expect(find.text('160 lb'), findsOneWidget);
    expect(find.text('72.5 kg'), findsOneWidget);
    expect(find.text('2 entries, kg'), findsOneWidget);
    expect(find.text('Range: 72.5 to 72.6'), findsOneWidget);

    await app.tapText('Add reading');
    expect(find.text('Weight, kg'), findsOneWidget);
  });

  appTest('a symptom needs words and a rating', (app) async {
    await app.open(AppData());
    await openKind(app, HealthKind.symptom);
    await app.tapText('Add symptom or mood');
    await app.tapText('Save');
    expect(find.text('Enter a few words'), findsOneWidget);
    expect(find.text('Choose one'), findsOneWidget);
    await app.type(fields.first, 'Dizzy');
    await app.tapText('4  Bad');
    await app.type(fields.last, 'After getting up');
    await app.tapText('Save');
    expect(find.text('Dizzy, 4 of 5 (bad)'), findsOneWidget);
    expect(find.text('Today at 10:20 AM\nAfter getting up'), findsOneWidget);
  });

  appTest('a time later than now becomes now', (app) async {
    await app.open(
      AppData()..saveReading(
        HealthReading(
          id: 1,
          kind: HealthKind.pulse,
          at: DateTime(2026, 3, 17, 21),
          value: 70,
          unit: HealthUnit.beats,
        ),
      ),
    );
    await openKind(app, HealthKind.pulse);
    await app.tapText('70 beats/min');
    await app.tapText('Day');
    await app.tapText('18');
    await app.tapText('OK');
    await app.tapText('Save');
    expect(app.store.data.readings[1]!.at, testNow);
  });

  appTest('the trend is described in words', (app) async {
    final semantics = app.tester.ensureSemantics();
    await app.open(seededData());
    await openKind(app, HealthKind.bloodPressure);
    expect(
      find.bySemanticsLabel(
        RegExp('Chart of 12 entries from Feb 13 to Mar 18'),
      ),
      findsOneWidget,
    );
    expect(
      find.text('Upper number: 126 to 145\nLower number: 81 to 92'),
      findsOneWidget,
    );
    semantics.dispose();
  });
}
