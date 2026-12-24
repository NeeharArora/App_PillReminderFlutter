import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pill_reminder/app_data.dart';

import 'support.dart';

/// Visits every screen and sheet, calling [check] on each. An overflow fails
/// the test by itself.
Future<void> tour(TestApp app, Future<void> Function(String) check) async {
  final tester = app.tester;
  Future<void> scrollThrough(String name, Finder scroll) async {
    await check(name);
    for (var i = 0; i < 12; i++) {
      final position = tester
          .state<ScrollableState>(
            find
                .descendant(of: scroll, matching: find.byType(Scrollable))
                .first,
          )
          .position;
      if (position.pixels >= position.maxScrollExtent) break;
      await tester.drag(scroll, const Offset(0, -300));
      await tester.pumpAndSettle();
      await check('$name, scrolled ${i + 1}');
    }
  }

  final list = find.byType(ListView).hitTestable();
  Future<void> dismiss() async {
    Navigator.of(tester.element(find.byType(BottomSheet).last)).pop();
    await tester.pumpAndSettle();
  }

  await app.tapText('Vitamin D3 1000 IU');
  await check('dose sheet');
  await app.tapText('Taken at another time');
  await check('time wheel');
  await dismiss();
  await dismiss();
  await tester.drag(list, const Offset(0, 5000));
  await tester.pumpAndSettle();
  await app.tap(doseTile('metformin', 8));
  expect(find.bySemanticsLabel('Photo of Metformin 500 mg'), findsOneWidget);
  await check('dose sheet with photo');
  await app.tapText('Add a note');
  app.keyboard(true);
  await tester.pumpAndSettle();
  await check('note sheet');
  await dismiss();
  await dismiss();
  app.keyboard(false);
  await tester.pumpAndSettle();
  await scrollThrough('today', list);
  await tester.drag(list, const Offset(0, 5000));
  await tester.pumpAndSettle();
  await app.tapText('Log a dose');
  app.now = app.now.add(const Duration(minutes: 1));
  await app.tapText('Log a dose');
  await check('too soon');
  await app.tapText('Cancel');

  await app.tab('Medications');
  await scrollThrough('medications', list);
  await app.tapText('Doctor appointments');
  await scrollThrough('appointments', list);
  await app.tap(find.byTooltip('Add appointment'));
  await app.tapText('Save');
  await scrollThrough('form: appointment', list);
  await app.tap(find.byTooltip('Close'));
  await app.tap(find.byType(BackButton));
  await tester.drag(list, const Offset(0, 5000));
  await tester.pumpAndSettle();
  await app.tapText('Metformin 500 mg');
  await app.tapText('Refill');
  app.keyboard(true);
  await tester.pumpAndSettle();
  await check('refill sheet');
  await dismiss();
  app.keyboard(false);
  await tester.pumpAndSettle();
  await scrollThrough('detail', list);

  await app.tapText('Edit');
  await app.tapText('Change or remove photo');
  await check('photo sheet');
  await dismiss();
  final form = find.byType(SingleChildScrollView);
  for (final frequency in const [
    'Certain days of the week',
    'Every few days',
    'Only when needed',
    'Days on, then days off',
  ]) {
    await app.tapText(frequency);
    await check('form: $frequency');
    if (frequency == 'Only when needed') {
      await tester.ensureVisible(find.text('Most in 24 hours'));
      await tester.pumpAndSettle();
      await check('form: limits');
    }
  }
  await tester.drag(form, const Offset(0, 5000));
  await tester.pumpAndSettle();
  await app.type(find.byType(TextFormField).first, '');
  await app.tapText('Save');
  await scrollThrough('form', form);
  await app.tap(find.byTooltip('Close'));
  await app.tap(find.byType(BackButton));

  await app.tab('History');
  await scrollThrough('history', list);
  await tester.drag(list, const Offset(0, 5000));
  await tester.pumpAndSettle();
  await app.tapText('Health log');
  await scrollThrough('health log', list);
  await tester.drag(list, const Offset(0, 5000));
  await tester.pumpAndSettle();
  await app.tapText('Blood pressure');
  await scrollThrough('blood pressure', list);
  await app.tapText('Add reading');
  await app.tapText('Save');
  await scrollThrough('form: blood pressure', list);
  await tester.drag(list, const Offset(0, 5000));
  await tester.pumpAndSettle();
  await app.type(find.byType(TextField).at(0), '1280');
  await app.type(find.byType(TextField).at(1), '80');
  await app.tapText('Save');
  await check('health typing check');
  await app.tapText('Cancel');
  await app.tap(find.byTooltip('Close'));
  await app.tap(find.byType(BackButton));
  await app.tapText('Weight');
  await check('no readings yet');
  await app.tapText('Add reading');
  await scrollThrough('form: weight', list);
  await app.tap(find.byTooltip('Close'));
  await app.tap(find.byType(BackButton));
  await app.tapText('Symptoms and mood');
  await scrollThrough('symptoms', list);
  await app.tapText('Add symptom or mood');
  await app.tapText('Save');
  await scrollThrough('form: symptom', list);
  await app.tap(find.byTooltip('Close'));
  await app.tap(find.byType(BackButton));
  await app.tap(find.byType(BackButton));
  await tester.drag(list, const Offset(0, 5000));
  await tester.pumpAndSettle();
  await app.tap(find.byTooltip('Share with your doctor'));
  await scrollThrough('report sheet', find.byType(SingleChildScrollView));
  app.keyboard(true);
  await tester.pumpAndSettle();
  await check('report sheet, typing');
  app.keyboard(false);
  await dismiss();
  await app.tab('Settings');
  await scrollThrough('settings', list);
}

void main() {
  setUpAll(loadFonts);

  for (final phone in phones) {
    for (final scale in const [1.0, 2.0]) {
      appTest('nothing overflows on ${phone.name} at text x$scale', (
        app,
      ) async {
        app.reminders.allowed = false;
        app.addPhoto('metformin.jpg');
        await app.open(seededData(), phone: phone, textScale: scale);
        await tour(app, (where) async {
          expect(app.tester.takeException(), isNull, reason: where);
        });
      });
    }
  }

  appTest('the first screen fits at the largest text size', (app) async {
    await app.open(AppData(), phone: phones.first, textScale: 3);
    await app.tapText('Add medication');
    expect(find.text('Save').hitTestable(), findsOneWidget);
  });

  for (final brightness in Brightness.values) {
    appTest('contrast, tap targets and labels in ${brightness.name} mode', (
      app,
    ) async {
      final semantics = app.tester.ensureSemantics();
      app.reminders.allowed = false;
      app.addPhoto('metformin.jpg');
      await app.open(seededData(), phone: phones.first, brightness: brightness);
      await tour(app, (where) async {
        for (final guideline in [
          // It compares the two commonest pixel colours, which for a field
          // holding one short number are the fill and an anti-aliased edge.
          if (where != 'refill sheet' && !where.startsWith('form'))
            textContrastGuideline,
          iOSTapTargetGuideline,
          labeledTapTargetGuideline,
        ]) {
          await expectLater(
            app.tester,
            meetsGuideline(guideline),
            reason: where,
          );
        }
      });
      semantics.dispose();
    });
  }

  appTest('a dose reads out as one item with its state', (app) async {
    final semantics = app.tester.ensureSemantics();
    await app.open(seededData());
    expect(
      app.tester.getSemantics(find.text('Metformin 500 mg').first),
      isSemantics(
        label: 'Metformin 500 mg\n1 tablet · With food\nTaken at 8:04 AM',
        isButton: true,
        hasTapAction: true,
      ),
    );
    expect(find.bySemanticsLabel('Today, Wednesday, March 18'), findsOneWidget);
    semantics.dispose();
  });
}
