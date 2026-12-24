import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../app_data.dart';
import '../models.dart';
import 'common.dart';
import 'dose_tile.dart';
import 'note_sheet.dart';
import 'health_screen.dart';

class HistoryScreen extends StatefulWidget {
  const HistoryScreen({super.key});
  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  DateTime? _month;
  DateTime? _day;

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final now = store.now;
    final today = dayOf(now);
    final month = _month ?? DateTime(now.year, now.month);
    final day = _day ?? today;
    final doses = store.data.dosesOn(day);
    final extra = store.data.asNeededOn(day);
    final isThisMonth = month.year == now.year && month.month == now.month;
    void move(int by) => setState(() {
      final next = DateTime(month.year, month.month + by);
      // Null keeps following the current month when a new one starts.
      _month = next == DateTime(now.year, now.month) ? null : next;
    });

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
      children: [
        PageTitle(
          'History',
          trailing: Builder(
            builder: (context) => IconButton(
              tooltip: 'Share a 30-day summary',
              icon: const Icon(Icons.ios_share),
              onPressed: () {
                SharePlus.instance.share(
                  ShareParams(
                    text: buildReport(store.data, now),
                    subject: 'Medication summary',
                    sharePositionOrigin: shareOrigin(context),
                  ),
                );
              },
            ),
          ),
        ),
        Row(
          children: [
            for (final days in const [7, 30]) ...[
              if (days == 30) const SizedBox(width: 12),
              Expanded(child: _Stat(days, store.data.adherence(now, days))),
            ],
          ],
        ),
        const SizedBox(height: 24),
        Card(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(8, 4, 8, 12),
            child: Column(
              children: [
                Row(
                  children: [
                    IconButton(
                      tooltip: 'Previous month',
                      icon: const Icon(Icons.chevron_left),
                      onPressed: () => move(-1),
                    ),
                    Expanded(
                      child: Text(
                        DateFormat.yMMMM().format(month),
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                    ),
                    IconButton(
                      tooltip: 'Next month',
                      icon: const Icon(Icons.chevron_right),
                      onPressed: isThisMonth ? null : () => move(1),
                    ),
                  ],
                ),
                _Month(
                  month: month,
                  today: today,
                  selected: day,
                  data: store.data,
                  onSelect: (d) => setState(() => _day = d == today ? null : d),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 16,
                  children: [
                    for (final (icon, label, status) in const [
                      (Icons.check, 'All taken', DoseStatus.taken),
                      (Icons.close, 'Some missed', DoseStatus.missed),
                      (Icons.remove, 'Some skipped', DoseStatus.skipped),
                    ])
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            icon,
                            size: 14,
                            color: statusColor(context, status),
                          ),
                          const SizedBox(width: 4),
                          Text(
                            label,
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 24),
        Section(
          title: dayText(day, now),
          children: [
            if (doses.isEmpty && extra.isEmpty)
              const ListTile(title: Text('No doses on this day')),
            for (final d in doses)
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
                    child: Text(
                      timeText(context, d.slot),
                      style: Theme.of(context).textTheme.labelLarge,
                    ),
                  ),
                  DoseTile(d),
                ],
              ),
            for (final l in extra)
              ListTile(
                title: Text(l.name),
                subtitle: Text(
                  '${l.quantity} at ${timeText(context, l.at)}, as needed'
                  '${l.note.isEmpty ? '' : '\nNote: ${l.note}'}',
                ),
                trailing: NoteButton(l),
              ),
          ],
        ),
        const HealthLink(),
      ],
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat(this.days, this.a);
  final int days;
  final ({int taken, int total}) a;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Last $days days', style: t.textTheme.bodyMedium),
            Text(
              textScaler: MediaQuery.textScalerOf(context)
                  .clamp(maxScaleFactor: 1.4),
              a.total == 0 ? '–' : '${100 * a.taken ~/ a.total}%',
              style: t.textTheme.headlineMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            Text(
              a.total == 0 ? 'No doses yet' : '${a.taken} of ${a.total} taken',
              style: t.textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }
}

class _Month extends StatelessWidget {
  const _Month({
    required this.month,
    required this.today,
    required this.selected,
    required this.data,
    required this.onSelect,
  });
  final DateTime month;
  final DateTime today;
  final DateTime selected;
  final AppData data;
  final ValueChanged<DateTime> onSelect;

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    final firstWeekday = MaterialLocalizations.of(context).firstDayOfWeekIndex;
    final lead = (month.weekday % 7 - firstWeekday + 7) % 7;
    final count = DateTime(month.year, month.month + 1, 0).day;

    // One pass over the log, not one per day.
    final worst = <DateTime, DoseStatus>{};
    for (final l in data.logs.values) {
      if (l.asNeeded || !AppData.isFinal(l, today)) continue;
      final d = l.day;
      if (d.year != month.year || d.month != month.month) continue;
      final old = worst[d];
      if (old == null || l.status.index > old.index) worst[d] = l.status;
    }

    // Today is not "all taken" while doses are still open.
    if (worst[today] == DoseStatus.taken &&
        data.dosesOn(today).any((d) => d.isOpen)) {
      worst.remove(today);
    }

    Widget cell(DateTime day) {
      final status = worst[day];
      final future = day.isAfter(today);
      final on = day == selected;
      return Semantics(
        button: !future,
        selected: on,
        label:
            '${day == today ? 'Today, ' : ''}${DateFormat.MMMMd().format(day)}'
            '${status == null ? '' : ', ${switch (status) {
                    DoseStatus.taken => 'all taken',
                    DoseStatus.skipped => 'some skipped',
                    DoseStatus.missed => 'some missed',
                  }}'}',
        excludeSemantics: true,
        onTap: future ? null : () => onSelect(day),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: future ? null : () => onSelect(day),
          child: Container(
            height: 48,
            decoration: on
                ? BoxDecoration(
                    border: Border.all(color: c.primary, width: 2),
                    borderRadius: BorderRadius.circular(10),
                  )
                : null,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  '${day.day}',
                  style: TextStyle(
                    color: future ? c.outline : c.onSurface,
                    fontWeight: day == today ? FontWeight.w800 : null,
                  ),
                ),
                SizedBox(
                  height: 14,
                  child: status == null
                      ? null
                      : Icon(
                          switch (status) {
                            DoseStatus.taken => Icons.check,
                            DoseStatus.skipped => Icons.remove,
                            DoseStatus.missed => Icons.close,
                          },
                          size: 14,
                          color: statusColor(context, status),
                        ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final cells = [
      for (var i = 0; i < lead; i++) const SizedBox(height: 48),
      for (var d = 1; d <= count; d++)
        cell(DateTime(month.year, month.month, d)),
    ];
    while (cells.length % 7 != 0) {
      cells.add(const SizedBox(height: 48));
    }
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.2,
      child: Column(
        children: [
          Row(
            children: [
              for (var i = 0; i < 7; i++)
                Expanded(
                  child: Text(
                    DateFormat.E().format(
                      DateTime(2024, 1, 7 + firstWeekday + i),
                    ),
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
            ],
          ),
          for (var i = 0; i < cells.length; i += 7)
            Row(
              children: [
                for (final w in cells.sublist(i, i + 7)) Expanded(child: w),
              ],
            ),
        ],
      ),
    );
  }
}

/// Plain text, so it can go in an email, a message or a note.
String buildReport(AppData data, DateTime now) {
  final date = DateFormat.yMMMd();
  final time = DateFormat('MMM d, HH:mm');
  final from = addDays(dayOf(now), -29);
  final logs =
      data.logs.values
          .where((l) => !l.day.isBefore(from) && AppData.isFinal(l, now))
          .toList()
        ..sort((a, b) => (a.slot ?? a.at).compareTo(b.slot ?? b.at));
  final byMed = <String, List<DoseLog>>{};
  for (final l in logs) {
    (byMed[l.medId] ??= []).add(l);
  }
  final out = StringBuffer(
    'Medication summary, ${date.format(from)} to ${date.format(now)}\n',
  );
  for (final list in byMed.values) {
    final scheduled = list.where((l) => !l.asNeeded).toList();
    int count(DoseStatus s) => scheduled.where((l) => l.status == s).length;
    out.write('\n${list.last.name}\n');
    if (scheduled.isNotEmpty) {
      out.writeln(
        'Taken ${count(DoseStatus.taken)} of ${scheduled.length}, '
        'skipped ${count(DoseStatus.skipped)}, '
        'missed ${count(DoseStatus.missed)}',
      );
      for (final l in scheduled.where((l) => l.status != DoseStatus.taken)) {
        out.writeln('  ${l.status.name}: ${time.format(l.slot!)}');
      }
    }
    for (final l in list.where((l) => l.asNeeded)) {
      out.writeln('  as needed: ${time.format(l.at)}, ${l.quantity}');
    }
  }
  if (byMed.isEmpty) out.write('\nNo doses recorded.\n');
  return out.toString();
}
