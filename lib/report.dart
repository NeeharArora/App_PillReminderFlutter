import 'dart:math';
import 'dart:typed_data';

import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart';

import 'app_data.dart';
import 'models.dart';

/// More about the period, such as blood pressure readings.
typedef ReportSection = ({String title, List<(DateTime at, String text)> rows});

/// What to print. Everything in it can be sent to another isolate.
class Report {
  const Report({
    required this.data,
    required this.now,
    required this.regular,
    required this.bold,
    this.days,
    this.patient = '',
    this.born = '',
    this.use24Hour = false,
    this.letterPaper = false,
    this.sections = const [],
  });

  final AppData data;
  final DateTime now;

  /// Font files. The fonts built into PDF have no Greek, Cyrillic or "≥".
  final ByteData regular;
  final ByteData bold;

  /// Days of history, ending today. Null prints the medication card.
  final int? days;
  final String patient;
  final String born;
  final bool use24Hour;
  final bool letterPaper;

  /// Rows outside the period are left out.
  final List<ReportSection> sections;
}

/// Countries that print on US Letter instead of A4, from the Unicode CLDR.
bool usesLetterPaper(String? country) => const {
  'BZ', 'CA', 'CL', 'CO', 'CR', 'GT', 'MX', //
  'NI', 'PA', 'PH', 'PR', 'SV', 'US', 'VE',
}.contains(country);

Future<Uint8List> buildReport(Report r) async {
  if (r.days != null) return _Printer(r, 10).report(r.days!).save();
  // The largest text that keeps the card on one page. Below 6 points nobody
  // can read it, so a very long list gets a second page instead.
  for (var size = 11.0; ; size--) {
    final card = _Printer(r, size).card();
    if (size <= 6 || card.document.pdfPageList.pages.length == 1) {
      return card.save();
    }
  }
}

String _list(List<String> words) => words.length < 2
    ? words.join()
    : '${words.take(words.length - 1).join(', ')} and ${words.last}';

/// "Monday and Friday at 9:00 AM".
String scheduleInWords(Medication m, DateTime now, DateFormat time) {
  if (m.frequency == Frequency.asNeeded) {
    final hours = m.hoursBetween, most = m.maxPerDay;
    return [
      'As needed',
      if (hours != null)
        'at least $hours ${hours == 1 ? 'hour' : 'hours'} apart',
      if (most != null)
        'at most $most ${most == 1 ? 'dose' : 'doses'} in 24 hours',
    ].join(', ');
  }
  final days = switch (m.frequency) {
    Frequency.weekdays when m.weekdays.length < 7 => _list([
      for (final d in m.weekdays.toList()..sort())
        DateFormat.EEEE().format(DateTime(2024, 1, d)),
    ]),
    Frequency.interval when m.intervalDays > 1 =>
      'Every ${m.intervalDays} days',
    Frequency.cycle => '${m.cycleOn} days on, ${m.cycleOff} days off,',
    _ => 'Every day',
  };
  final date = DateFormat.yMMMd();
  return [
    days,
    'at ${_list([for (final t in m.times) time.format(DateTime(2024, 1, 1, t ~/ 60, t % 60))])}',
    if (m.startDate.isAfter(now)) 'from ${date.format(m.startDate)}',
    if (m.endDate != null) 'until ${date.format(m.endDate!)}',
  ].join(' ');
}

class _Printer {
  _Printer(this.r, this.size)
    : regular = TtfFont(r.regular),
      bold = TtfFont(r.bold),
      time = r.use24Hour ? DateFormat.Hm() : DateFormat.jm(),
      letters = TtfParser(r.regular).charToGlyphIndexMap;

  final Report r;
  final double size;
  final Font regular;
  final Font bold;
  final DateFormat time;
  final Map<int, int> letters;
  final date = DateFormat.yMMMd();
  bool unprintable = false;

  late final small = size * .9;
  late final today = dayOf(r.now);

  /// Longer text could make a table row taller than a page, which never fits.
  static const most = 200;

  /// Text people typed can hold anything, and a letter the font lacks must
  /// show as missing instead of quietly changing a name.
  String clean(String s) {
    final text = s
        .replaceAll(RegExp(r'\s+'), ' ')
        .replaceAll('\u2011', '-')
        .replaceAll(RegExp(r'[\p{Cc}\p{Cf}\uFE00-\uFE0F]', unicode: true), '')
        .trim();
    return String.fromCharCodes(
      text.runes.map((c) {
        if (letters.containsKey(c)) return c;
        unprintable = true;
        return 0x25AF;
      }),
    );
  }

  /// Instructions matter too much to cut short, so they go on in more rows.
  static List<String> pieces(String s) {
    final out = <String>[];
    while (s.length > most) {
      final space = s.lastIndexOf(' ', most);
      final end = space > 0 ? space : most;
      out.add(s.substring(0, end));
      s = s.substring(end).trimLeft();
    }
    return out..add(s);
  }

  Widget text(String s, {bool strong = false, double? size}) {
    final t = clean(s);
    return Text(
      t.length > most ? '${t.substring(0, most)}…' : t,
      style: TextStyle(
        fontSize: size ?? this.size,
        fontWeight: strong ? FontWeight.bold : null,
      ),
    );
  }

  /// A heading always has the start of what it names on the same page.
  List<Widget> heading(String s) => [
    NewPage(freeSpace: size * 12),
    Padding(
      padding: EdgeInsets.only(top: size * 1.6, bottom: size * .4),
      child: text(s, strong: true, size: size * 1.3),
    ),
  ];

  Widget table(
    List<String> heads,
    List<double> widths,
    List<List<Widget>> rows,
  ) {
    TableRow row(List<Widget> cells, double line, {bool repeat = false}) =>
        TableRow(
          repeat: repeat,
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(width: line)),
          ),
          children: [
            for (final c in cells)
              Padding(
                padding: EdgeInsets.fromLTRB(
                  0,
                  size * .35,
                  size * .8,
                  size * .35,
                ),
                child: c,
              ),
          ],
        );
    return Table(
      columnWidths: {
        for (final (i, w) in widths.indexed) i: FlexColumnWidth(w),
      },
      children: [
        row(
          [for (final h in heads) text(h, strong: true, size: small)],
          1.2,
          repeat: true,
        ),
        for (final cells in rows) row(cells, .4),
      ],
    );
  }

  Widget medName(String name, [String below = '']) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      text(name, strong: true),
      if (below.isNotEmpty) text(below, size: small),
    ],
  );

  // ---- Parts ----

  List<Widget> title(String s, List<String> lines) => [
    text(s, strong: true, size: size * 2),
    SizedBox(height: size * .4),
    if (r.patient.trim().isNotEmpty) text('Name: ${r.patient}', strong: true),
    if (r.born.trim().isNotEmpty) text('Date of birth: ${r.born}'),
    for (final l in lines) text(l),
  ];

  List<Widget> medications() {
    final meds =
        r.data.meds.values
            .where((m) => !(m.endDate?.isBefore(today) ?? false))
            .toList()
          ..sort(
            (a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()),
          );
    Widget list(bool paused) => table(
      const ['Medication', 'Form', 'Amount', 'When', 'Instructions'],
      const [32, 13, 15, 34, 28],
      [
        for (final m in meds.where((m) => m.paused == paused))
          for (final (i, part) in pieces(clean(m.instructions)).indexed)
            [
              medName(m.name, i == 0 ? m.strength : 'continued'),
              for (final s in [
                m.form.label,
                m.form.quantity(m.amount),
                scheduleInWords(m, r.now, time),
              ])
                text(i == 0 ? s : ''),
              text(part),
            ],
      ],
    );
    return [
      ...heading('Current medications'),
      if (meds.every((m) => m.paused)) text('None.') else list(false),
      if (meds.any((m) => m.paused)) ...[
        ...heading('Paused, not being taken now'),
        list(true),
      ],
    ];
  }

  List<Widget> doses(DateTime from, int days) {
    final logs =
        r.data.logs.values
            .where(
              (l) =>
                  !l.day.isBefore(from) &&
                  !l.day.isAfter(today) &&
                  AppData.isFinal(l, r.now),
            )
            .toList()
          ..sort((a, b) => (a.slot ?? a.at).compareTo(b.slot ?? b.at));
    final scheduled = logs.where((l) => !l.asNeeded);
    // The newest name wins when it changed during the period.
    final names = {
      for (final l in scheduled) l.medId: r.data.meds[l.medId]?.title ?? l.name,
    };
    final ids = names.keys.toList()
      ..sort(
        (a, b) => names[a]!.toLowerCase().compareTo(names[b]!.toLowerCase()),
      );
    List<Widget> counts(Widget name, String? id) {
      final a = r.data.adherence(r.now, days, medId: id);
      int count(DoseStatus s) => scheduled
          .where((l) => l.status == s && (id == null || l.medId == id))
          .length;
      return [
        name,
        text('${a.taken} of ${a.total}'),
        text('${100 * a.taken ~/ a.total}%', strong: true),
        text('${count(DoseStatus.missed)}'),
        text('${count(DoseStatus.skipped)}'),
      ];
    }

    return [
      ...heading('Scheduled doses'),
      if (ids.isEmpty)
        text('None recorded in this period.')
      else ...[
        table(
          const ['Medication', 'Taken', 'Percent', 'Missed', 'Skipped'],
          const [50, 20, 14, 14, 14],
          [
            for (final id in ids)
              counts(
                medName(
                  names[id]!,
                  r.data.meds.containsKey(id) ? '' : 'No longer on the list',
                ),
                id,
              ),
            if (ids.length > 1) counts(medName('All medications'), null),
          ],
        ),
        SizedBox(height: size * .4),
        text(
          'Percentages are rounded down. Doses not answered yet today are not '
          'counted.',
          size: small,
        ),
      ],
      ...doseDates('Missed and skipped doses', 'What', [
        for (final l in scheduled)
          if (l.status != DoseStatus.taken)
            (
              l.name,
              l.status == DoseStatus.missed ? 'Missed' : 'Skipped',
              l.slot!,
            ),
      ]),
      ...doseDates('As-needed doses taken', 'Amount', [
        for (final l in logs)
          if (l.asNeeded) (l.name, l.quantity, l.at),
      ]),
    ];
  }

  /// Dates in as little space as possible: several to a line, and days in a
  /// row with the same times as one entry.
  List<Widget> doseDates(
    String title,
    String second,
    List<(String name, String what, DateTime at)> doses,
  ) {
    final groups = <(String, String), Map<DateTime, List<String>>>{};
    for (final (name, what, at) in doses) {
      ((groups[(name, what)] ??= {})[dayOf(at)] ??= []).add(time.format(at));
    }
    final keys = groups.keys.toList()
      ..sort((a, b) => '$a'.toLowerCase().compareTo('$b'.toLowerCase()));
    return [
      ...heading(title),
      if (doses.isEmpty)
        text('None recorded in this period.')
      else
        table(['Medication', second, 'Dates and times'], const [28, 13, 71], [
          for (final key in keys)
            for (final (i, lines) in _chunks(
              _dateLines(groups[key]!),
              8,
            ).indexed)
              [
                medName(key.$1, i == 0 ? '' : 'continued'),
                text(key.$2),
                Column(
                  children: [
                    for (final line in lines)
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          for (final s in line) Expanded(child: text(s)),
                        ],
                      ),
                  ],
                ),
              ],
        ]),
    ];
  }

  /// "Mar 2: 8:00 AM" or "Mar 2 to Mar 5: 8:00 AM", up to three to a line.
  List<List<String>> _dateLines(Map<DateTime, List<String>> days) {
    final runs = <({DateTime first, DateTime last, String times})>[];
    for (final MapEntry(key: day, value: list) in days.entries) {
      final times = list.join(', ');
      var first = day;
      if (runs.lastOrNull case final run?
          when run.times == times && addDays(run.last, 1) == day) {
        first = run.first;
        runs.removeLast();
      }
      runs.add((first: first, last: day, times: times));
    }
    final format = DateFormat.MMMd();
    final entries = [
      for (final r in runs)
        '${format.format(r.first)}'
            '${r.first == r.last ? '' : ' to ${format.format(r.last)}'}'
            ': ${r.times}',
    ];
    final longest = entries.fold(0, (n, s) => max(n, s.length));
    final across = longest > 34
        ? 1
        : longest > 18
        ? 2
        : 3;
    return [
      for (final line in _chunks(entries, across))
        // Empty places keep the columns straight on the last line.
        [...line, for (var i = line.length; i < across; i++) ''],
    ];
  }

  static List<List<T>> _chunks<T>(List<T> all, int size) => [
    for (var i = 0; i < all.length; i += size)
      all.sublist(i, min(i + size, all.length)),
  ];

  List<Widget> dated(
    String title,
    List<String> heads,
    List<(DateTime, List<String>)> rows,
  ) => [
    ...heading(title),
    if (rows.isEmpty)
      text('None.')
    else
      table(
        heads,
        [32, for (final _ in heads.skip(1)) 80 / (heads.length - 1)],
        [
          for (final (at, texts) in rows)
            [
              text('${date.format(at)}, ${time.format(at)}'),
              for (final t in texts) text(t),
            ],
        ],
      ),
  ];

  // ---- Documents ----

  Document report(int days) {
    final from = addDays(today, 1 - days);
    return _document('Medication report', [
      ...title('Medication report', [
        'Period: ${date.format(from)} to ${date.format(today)} ($days days)',
        'Printed: ${date.format(r.now)}',
      ]),
      ...medications(),
      ...doses(from, days),
      for (final s in r.sections)
        ...dated(
          s.title,
          const ['When', 'Recorded'],
          [
            for (final (at, text) in s.rows)
              if (!at.isBefore(from) && !dayOf(at).isAfter(today)) (at, [text]),
          ],
        ),
      ...dated(
        'Upcoming appointments',
        const ['When', 'What', 'Where'],
        [
          for (final a in r.data.appointmentsByTime)
            if (a.at.isAfter(r.now)) (a.at, [a.title, a.place]),
        ],
      ),
    ]);
  }

  Document card() => _document('Medication card', [
    ...title('Medication card', ['Printed: ${date.format(r.now)}']),
    ...medications(),
  ]);

  Document _document(String name, List<Widget> body) {
    // On every page, because printed pages get separated.
    final who = clean(
      [
        r.patient,
        r.born,
      ].map((s) => s.trim()).where((s) => s.isNotEmpty).join(', '),
    );
    return Document(title: name)..addPage(
      MultiPage(
        // Only guards against a page that never fills.
        maxPages: 1000,
        pageFormat: (r.letterPaper ? PdfPageFormat.letter : PdfPageFormat.a4)
            .copyWith(
              marginLeft: 42,
              marginRight: 42,
              marginTop: 42,
              marginBottom: 36,
            ),
        theme: ThemeData.withFont(base: regular, bold: bold),
        crossAxisAlignment: CrossAxisAlignment.start,
        header: (c) => c.pageNumber == 1
            ? SizedBox()
            : Padding(
                padding: EdgeInsets.only(bottom: size),
                child: text(who.isEmpty ? name : '$name: $who', size: small),
              ),
        footer: (c) => Padding(
          padding: EdgeInsets.only(top: size),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: text(
                  'Recorded by the patient in a phone app. Not checked by a '
                  'doctor or pharmacist.',
                  size: small,
                ),
              ),
              SizedBox(width: size),
              text('Page ${c.pageNumber} of ${c.pagesCount}', size: small),
            ],
          ),
        ),
        build: (_) => [
          ...body,
          if (unprintable) ...[
            SizedBox(height: size),
            text('▯ stands for a letter or symbol that could not be printed.'),
          ],
        ],
      ),
    );
  }
}
