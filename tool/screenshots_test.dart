/// Renders every screen to PNG files for a visual check. Not part of the test
/// suite; run it by name:
///
///   SHOTS=/tmp/shots flutter test tool/screenshots_test.dart
///
/// PHONES=se,17,max SCALES=1,2 MODES=light,dark and --plain-name narrow it.
library;

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pill_reminder/app_data.dart';
import 'package:pill_reminder/models.dart';

import '../test/ui/support.dart';

final _env = Platform.environment;
final _out = _env['SHOTS'] ?? '/tmp/shots';

/// A white pill on a dark table, wider than high.
Future<List<int>> _pillPhoto() async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder)
    ..drawColor(const Color(0xFF5B4636), BlendMode.src)
    ..drawOval(
      const Rect.fromLTWH(250, 200, 500, 350),
      Paint()..color = const Color(0xFFF4F1EA),
    );
  canvas.drawLine(
    const Offset(500, 215),
    const Offset(500, 535),
    Paint()
      ..strokeWidth = 8
      ..color = const Color(0xFFB9B3A6),
  );
  final image = await recorder.endRecording().toImage(1000, 750);
  final png = await image.toByteData(format: ui.ImageByteFormat.png);
  return png!.buffer.asUint8List();
}

typedef Snap = Future<void> Function(String name);

final scenes =
    <String, (AppData Function(), Future<void> Function(TestApp, Snap))>{
      'today_empty': (AppData.new, (app, snap) => snap('')),
      'today': (
        seededData,
        (app, snap) async {
          await snap('');
          await app.tester.drag(
            find.byType(ListView).first,
            const Offset(0, -500),
          );
          await app.tester.pumpAndSettle();
          await snap('_mid');
          await app.tester.drag(
            find.byType(ListView).first,
            const Offset(0, -3000),
          );
          await app.tester.pumpAndSettle();
          await snap('_end');
        },
      ),
      'today_done': (
        () {
          final data = seededData();
          for (final d in data.dosesOn(testNow)) {
            data.answer(d, DoseStatus.taken, testNow);
          }
          return data;
        },
        (app, snap) => snap(''),
      ),
      'today_banners': (
        seededData,
        (app, snap) async {
          app.reminders.allowed = false;
          await app.store.refresh();
          await app.tester.pumpAndSettle();
          await snap('');
        },
      ),
      'future_day': (
        seededData,
        (app, snap) async {
          await app.tap(find.text('19'));
          await snap('');
        },
      ),
      'dose_sheet': (
        seededData,
        (app, snap) async {
          await app.tapText('Vitamin D3 1000 IU');
          await snap('');
          await app.tapText('Taken at another time');
          await snap('_wheel');
        },
      ),
      'photo': (
        seededData,
        (app, snap) async {
          await app.tap(doseTile('metformin', 8));
          await snap('_dose');
          await app.tapText('Add a note');
          app.keyboard(true);
          await app.tester.pumpAndSettle();
          await snap('_note');
          Navigator.of(app.tester.element(find.text('Save note')))
              .popUntil((r) => r.isFirst);
          app.keyboard(false);
          await app.tester.pumpAndSettle();
          await app.tab('Medications');
          await snap('_meds');
          await app.tapText('Metformin 500 mg');
          await snap('_detail');
          await app.tapText('Edit');
          await app.tester.ensureVisible(find.text('Change or remove photo'));
          await app.tester.pumpAndSettle();
          await snap('_form');
          await app.tapText('Change or remove photo');
          await snap('_choose');
        },
      ),
      'meds': (
        seededData,
        (app, snap) async {
          await app.tab('Medications');
          await snap('');
          await app.tapText('Metformin 500 mg');
          await snap('_detail');
          await app.tapText('Refill');
          app.keyboard(true);
          await app.tester.pumpAndSettle();
          await snap('_refill');
        },
      ),
      'detail_delete': (
        seededData,
        (app, snap) async {
          await app.tab('Medications');
          await app.tapText('Prednisone 10 mg');
          await snap('');
          await app.tapText('Delete medication');
          await snap('_confirm');
        },
      ),
      'form': (
        AppData.new,
        (app, snap) async {
          await app.tapText('Add medication');
          await snap('');
          final scroll = find.byType(SingleChildScrollView);
          Future<void> to(double y, String name) async {
            await app.tester.drag(scroll, Offset(0, y));
            await app.tester.pumpAndSettle();
            await snap(name);
          }

          await to(-450, '_mid');
          await app.tap(find.byType(Switch));
          await to(-3000, '_end');
          await app.tapText('Save');
          await snap('_error');
          for (final (label, name) in const [
            ('Certain days of the week', '_weekdays'),
            ('Every few days', '_interval'),
            ('Days on, then days off', '_cycle'),
            ('Only when needed', '_asneeded'),
          ]) {
            await app.tapText(label);
            await app.tester.drag(scroll, const Offset(0, -200));
            await app.tester.pumpAndSettle();
            await snap(name);
          }
        },
      ),
      'form_keyboard': (
        AppData.new,
        (app, snap) async {
          await app.tapText('Add medication');

          await app.tap(find.widgetWithText(TextFormField, 'Amount per dose'));
          app.keyboard(true);
          await app.tester.pumpAndSettle();
          await snap('');
        },
      ),
      'form_date': (
        AppData.new,
        (app, snap) async {
          await app.tapText('Add medication');
          await app.tapText('First day');
          await snap('');
        },
      ),
      'history': (
        seededData,
        (app, snap) async {
          await app.tab('History');
          await snap('');
          final list = find.byType(ListView).last;
          await app.tester.drag(list, const Offset(0, -3000));
          await app.tester.pumpAndSettle();
          await snap('_end');
        },
      ),
      'health': (
        seededData,
        (app, snap) async {
          await app.tab('History');
          await app.tapText('Health log');
          await snap('');
          await app.tapText('Blood pressure');
          await snap('_pressure');
          await app.tapText('Add reading');
          await snap('_form');
          await app.type(find.byType(TextField).at(0), '1280');
          await app.type(find.byType(TextField).at(1), '80');
          await app.tapText('Save');
          await snap('_typo');
          await app.tapText('Cancel');
          await app.tap(find.byTooltip('Close'));
          await app.tap(find.byType(BackButton));
          await app.tapText('Symptoms and mood');
          await snap('_symptoms');
          await app.tapText('Add symptom or mood');
          await app.tapText('Save');
          await snap('_symptom_form');
        },
      ),
      'report': (
        seededData,
        (app, snap) async {
          await app.tab('History');
          await app.tap(find.byTooltip('Share with your doctor'));
          await snap('');
          await app.tester.ensureVisible(find.text('Share'));
          await app.tester.pumpAndSettle();
          await snap('_end');
        },
      ),
      'settings': (
        seededData,
        (app, snap) async {
          await app.tab('Settings');
          await snap('');
        },
      ),
    };

void main() {
  List<String> pick(String key, String all) => (_env[key] ?? all).split(',');
  setUpAll(loadFonts);

  for (final p in phones.where(
    (p) => pick('PHONES', 'se,17,max').contains(p.name),
  )) {
    for (final scale in pick('SCALES', '1,2')) {
      for (final mode in pick('MODES', 'light,dark')) {
        for (final MapEntry(key: scene, value: (data, run)) in scenes.entries) {
          appTest('${scene}_${p.name}_x${scale}_$mode', (app) async {
            debugDisableShadows = false;
            addTearDown(() => debugDisableShadows = true);
            app.addPhoto(
              'metformin.jpg',
              await app.tester.runAsync(_pillPhoto),
            );
            await app.open(
              data(),
              phone: p,
              textScale: double.parse(scale),
              brightness: Brightness.values.byName(mode),
            );
            await run(app, (name) async {
              final object =
                  app.boundary.currentContext!.findRenderObject()!
                      as RenderRepaintBoundary;
              await app.loadPhotos();
              await app.tester.runAsync(() async {
                final image = await object.toImage(pixelRatio: 2);
                final png = await image.toByteData(
                  format: ui.ImageByteFormat.png,
                );
                File('$_out/$scene$name-${p.name}-x$scale-$mode.png')
                  ..parent.createSync(recursive: true)
                  ..writeAsBytesSync(png!.buffer.asUint8List());
              });
            });
            debugDisableShadows = true;
          });
        }
      }
    }
  }
}
