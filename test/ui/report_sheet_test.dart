import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pill_reminder/health.dart';
import 'package:share_plus_platform_interface/share_plus_platform_interface.dart';

import '../engine/pdf_text.dart';
import 'support.dart';

class _Share extends SharePlatform {
  /// Null fails.
  ShareResultStatus? status;
  ShareParams? params;

  @override
  Future<ShareResult> share(ShareParams params) async {
    this.params = params;
    if (status == null) throw Exception('no share sheet');
    return ShareResult('', status!);
  }
}

/// The PDF is made on another isolate, which only real time moves along.
Future<void> _finish(TestApp app) async {
  final making = find.text('Making the PDF…');
  for (var i = 0; i < 200 && making.evaluate().isNotEmpty; i++) {
    await app.tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await app.tester.pump(const Duration(milliseconds: 50));
  }
  await app.tester.pumpAndSettle();
}

Future<void> _share(TestApp app) async {
  await app.tester.ensureVisible(find.text('Share'));
  await app.tester.pumpAndSettle();
  await app.tester.tap(find.text('Share'));
  await app.tester.pump();
  expect(find.text('Making the PDF…'), findsOneWidget);
  await _finish(app);
}

Future<List<String>> _pages(TestApp app, _Share share) async => readPdf(
  (await app.tester.runAsync(share.params!.files!.single.readAsBytes))!,
);

void main() {
  // SharePlus keeps the first one it sees.
  final share = _Share();
  SharePlatform.instance = share;

  appTest('the report covers what was chosen, then the sheet closes', (
    app,
  ) async {
    share.status = ShareResultStatus.success;
    app.tester.platformDispatcher.localeTestValue = const Locale('en', 'GB');
    final data = seededData()..readings.clear();
    data.readings[1] = HealthReading(
      id: 1,
      kind: HealthKind.bloodPressure,
      at: testNow.subtract(const Duration(days: 2)),
      value: 128,
      lower: 82,
      unit: HealthUnit.mmHg,
      note: 'After a walk',
    );
    await app.open(data);
    await app.tab('History');
    await app.tap(find.byTooltip('Share with your doctor'));
    await app.tapText('90 days');
    await app.type(find.byType(TextField).first, 'Ann Smith');
    await app.type(find.byType(TextField).last, '2 April 1951');
    await _share(app);

    expect(share.params!.fileNameOverrides, [
      'medication-report-2026-03-18.pdf',
    ]);
    final text = (await _pages(app, share)).join(' ');
    expect(text, contains('Ann Smith Date of birth: 2 April 1951'));
    expect(text, contains('(90 days)'));
    expect(text, contains('128/82 mmHg. After a walk'));
    expect(text, isNot(contains('Weight')));
    expect(find.byType(BottomSheet), findsNothing);

    // Nothing typed is kept.
    await app.tap(find.byTooltip('Share with your doctor'));
    expect(find.text('Ann Smith'), findsNothing);
    expect('${(await app.saved()).toJson()}', isNot(contains('Ann Smith')));
  });

  appTest('the card can be shared, and closing the share sheet keeps it', (
    app,
  ) async {
    share.status = ShareResultStatus.dismissed;
    await app.open(seededData());
    await app.tab('History');
    await app.tap(find.byTooltip('Share with your doctor'));
    await app.tapText('Medication card');
    expect(find.text('90 days'), findsNothing);
    await _share(app);
    expect(share.params!.fileNameOverrides, ['medication-card-2026-03-18.pdf']);
    expect(await _pages(app, share), hasLength(1));
    expect(find.text('Share').hitTestable(), findsOneWidget);
  });

  appTest('a failure is shown on the sheet and can be tried again', (
    app,
  ) async {
    share.status = null;
    await app.open(seededData());
    await app.tab('History');
    await app.tap(find.byTooltip('Share with your doctor'));
    await _share(app);
    expect(find.textContaining('Could not make the PDF'), findsOneWidget);
    share.status = ShareResultStatus.success;
    await _share(app);
    expect(find.byType(BottomSheet), findsNothing);
  });
}
