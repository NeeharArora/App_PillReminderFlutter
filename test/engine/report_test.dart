import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:pill_reminder/app_data.dart';
import 'package:pill_reminder/models.dart';
import 'package:pill_reminder/report.dart';

import '../ui/support.dart';
import 'pdf_text.dart';

ByteData _font(String weight) => ByteData.sublistView(
  File('assets/fonts/FiraSans-$weight.ttf').readAsBytesSync(),
);

/// The words on each page.
Future<List<String>> pages(
  AppData data, {
  int? days,
  String patient = '',
  String born = '',
  bool use24Hour = false,
  bool letterPaper = false,
  List<ReportSection> sections = const [],
}) async => readPdf(
  await buildReport(
    Report(
      data: data,
      now: testNow,
      regular: _font('Regular'),
      bold: _font('Bold'),
      days: days,
      patient: patient,
      born: born,
      use24Hour: use24Hour,
      letterPaper: letterPaper,
      sections: sections,
    ),
  ),
);

AppData _with(List<Medication> meds, [List<DoseLog> logs = const []]) =>
    AppData(
      meds: {for (final m in meds) m.id: m},
      logs: {for (final l in logs) l.key: l},
    );

DateTime _at(int daysAgo, [int hour = 8]) =>
    addDays(dayOf(testNow), -daysAgo).add(Duration(hours: hour));

void main() {
  test('counts match the History screen, rounded down', () async {
    final data = seededData();
    for (final days in const [7, 30, 90]) {
      final text = (await pages(data, days: days)).join(' ');
      for (final id in [null, 'metformin', 'atorvastatin']) {
        final a = data.adherence(testNow, days, medId: id);
        final name = data.meds[id]?.title ?? 'All medications';
        expect(
          text,
          contains(
            '$name ${a.taken} of ${a.total} ${100 * a.taken ~/ a.total}%',
          ),
        );
      }
    }
  });

  test('only the period counts, and today only once it is over', () async {
    final m = testMed('Aspirin');
    final text = (await pages(
      _with(
        [m],
        [
          testLog(m, _at(0), DoseStatus.missed),
          testLog(m, _at(6), DoseStatus.missed),
          testLog(m, _at(7), DoseStatus.missed),
          testLog(m, _at(-1), DoseStatus.taken),
        ],
      ),
      days: 7,
    )).join(' ');
    expect(text, contains('Mar 12, 2026 to Mar 18, 2026'));
    expect(text, contains('Aspirin 0 of 1 0% 1 0'));
    expect(text, contains('Mar 12: 8:00 AM'));
    expect(text, isNot(contains('Mar 11:')));
    expect(text, isNot(contains('Mar 18:')));
  });

  test('a deleted medication stays in the history only', () async {
    final m = testMed('Aspirin', strength: '75 mg');
    final data = _with(
      [m, testMed('Zinc')],
      [testLog(m, _at(2), DoseStatus.skipped)],
    )..deleteMedication('aspirin', testNow);
    final text = (await pages(data, days: 7)).join(' ');
    expect(text.split('Scheduled doses').first, isNot(contains('Aspirin')));
    expect(text, contains('Aspirin 75 mg No longer on the list'));
    expect(text, contains('Aspirin 75 mg Skipped Mar 16: 8:00 AM'));
    expect((await pages(data)).single, isNot(contains('Aspirin')));
  });

  test('days in a row with the same missed times are one entry', () async {
    final m = testMed('Aspirin', times: const [480, 1200]);
    final text = (await pages(
      _with(
        [m],
        [
          for (final day in const [20, 19, 18, 16]) ...[
            testLog(m, _at(day), DoseStatus.missed),
            testLog(m, _at(day, 20), DoseStatus.missed),
          ],
          testLog(m, _at(15), DoseStatus.missed),
        ],
      ),
      days: 30,
    )).join(' ');
    expect(text, contains('Feb 26 to Feb 28: 8:00 AM, 8:00 PM'));
    expect(text, contains('Mar 2: 8:00 AM, 8:00 PM'));
    expect(text, contains('Mar 3: 8:00 AM'));
  });

  test('as-needed doses, readings and future visits are listed', () async {
    final text = (await pages(
      seededData(),
      days: 7,
      sections: [
        (
          title: 'Blood pressure',
          rows: [(_at(1), '120/80'), (_at(30), '199/99')],
        ),
      ],
    )).join(' ');
    expect(text, contains('Ibuprofen 200 mg 2 tablets Mar 16: 7:20 AM'));
    expect(text, contains('Mar 17, 2026, 8:00 AM 120/80'));
    expect(text, isNot(contains('199/99')));
    expect(text, contains('Dr. Okafor'));
    expect(text, isNot(contains('Eye test')));
  });

  test('the schedule in words', () {
    String words(Medication m) => scheduleInWords(m, testNow, DateFormat.Hm());
    expect(
      words(testMed('A', times: const [480, 840, 1200])),
      'Every day at 08:00, 14:00 and 20:00',
    );
    expect(
      words(
        testMed(
          'A',
          frequency: Frequency.weekdays,
          weekdays: const {5, 1},
          end: DateTime(2026, 4, 2),
        ),
      ),
      'Monday and Friday at 08:00 until Apr 2, 2026',
    );
    expect(
      words(testMed('A', frequency: Frequency.cycle, start: _at(-3, 0))),
      '21 days on, 7 days off, at 08:00 from Mar 21, 2026',
    );
    expect(
      words(
        testMed(
          'A',
          frequency: Frequency.asNeeded,
          hoursBetween: 1,
          maxPerDay: 4,
        ),
      ),
      'As needed, at least 1 hour apart, at most 4 doses in 24 hours',
    );
  });

  test('paused is set apart and a finished course is left out', () async {
    final text = (await pages(
      _with([
        testMed('Aspirin'),
        testMed('Zinc', paused: true),
        testMed('Amoxicillin', end: _at(1, 0)),
      ]),
    )).single;
    expect(text, matches('Aspirin.*Paused, not being taken now.*Zinc'));
    expect(text, isNot(contains('Amoxicillin')));
  });

  test('names from other languages print, and the rest is marked', () async {
    final names = [
      'Παρακεταμόλη', 'Амлодипин', 'Señal ≥5 µg', 'Thuốc giảm đau', //
    ];
    final fine = (await pages(
      _with([for (final n in names) testMed(n)]),
      patient: 'Zoë Müller-O’Brien',
    )).single;
    for (final n in [...names, 'Zoë Müller-O’Brien', '8:00 AM']) {
      expect(fine, contains(n));
    }
    expect(fine, isNot(contains('▯')));

    // Japanese, an emoji, half an emoji, and characters nobody can see.
    final odd = (await pages(
      _with([testMed('アスピ 💊 \ud83d a\u0000b\u202e\nc')]),
    )).single;
    expect(odd, contains('▯▯▯ ▯ ▯ ab c'));
    expect(odd, contains('could not be printed'));
  });

  test('long tables repeat their heading, pages are numbered', () async {
    final m = testMed('Aspirin', frequency: Frequency.asNeeded);
    final data = _with([m]);
    for (var i = 0; i < 430; i++) {
      data.takeAsNeeded(m.id, testNow.subtract(Duration(hours: 5 * i)));
    }
    final all = await pages(data, days: 90, patient: 'Ann', born: '1950');
    expect(all.length, greaterThan(1));
    for (final (i, page) in all.indexed) {
      expect(page, contains('Page ${i + 1} of ${all.length}'));
      expect(page, contains('Recorded by the patient'));
      if (i > 0) expect(page, contains('Medication report: Ann, 1950'));
    }
    expect(all[1], contains('Medication Amount Dates and times'));
  });

  test('the card is one page for a long list', () async {
    final all = await pages(
      _with([
        for (var i = 0; i < 25; i++)
          testMed(
            'Medicine $i',
            strength: '20 mg',
            instructions: 'With food and a full glass of water',
          ),
      ]),
    );
    expect(all.single, allOf(contains('Medicine 0'), contains('Medicine 24')));
  });

  test('absurdly long text still ends', () async {
    final data =
        _with([
          testMed(
            'W' * 3000,
            strength: 'W' * 900,
            instructions: '${'one two ' * 200}THE END',
          ),
        ])..saveAppointment(
          Appointment(id: 1, title: 'W' * 5000, place: 'W' * 5000, at: _at(-1)),
        );
    for (final days in const [null, 7]) {
      final all = await pages(data, days: days, patient: 'W' * 900);
      expect(all.length, lessThan(12));
      // Instructions are never cut short.
      expect(all.join(' '), contains('THE END'));
    }
  });

  test('paper size follows the country', () async {
    expect(usesLetterPaper('US'), isTrue);
    expect(usesLetterPaper('GB'), isFalse);
    expect(usesLetterPaper(null), isFalse);
  });
}
