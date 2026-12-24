import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../app_data.dart';
import '../models.dart';
import '../store.dart';
import 'appointments_screen.dart';
import 'common.dart';
import 'dose_tile.dart';
import 'med_form_screen.dart';
import 'meds_screen.dart';
import 'note_sheet.dart';

class TodayScreen extends StatefulWidget {
  const TodayScreen({super.key});
  @override
  State<TodayScreen> createState() => _TodayScreenState();
}

class _TodayScreenState extends State<TodayScreen> {
  /// Null follows today. A picked day is dropped at midnight, so the app never
  /// reopens in the morning on yesterday's list.
  DateTime? _picked;
  DateTime? _pickedOn;

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final data = store.data;
    final today = dayOf(store.now);
    final day = _pickedOn == today ? _picked ?? today : today;
    final doses = data.dosesOn(day);
    final bySlot = <DateTime, List<Dose>>{};
    for (final d in doses) {
      (bySlot[d.slot] ??= []).add(d);
    }
    final asNeeded = data.meds.values
        .where((m) => m.frequency == Frequency.asNeeded && !m.paused)
        .toList();
    final asNeededLogs = data.asNeededOn(day);
    final low = data.meds.values
        .where((m) => data.isLow(m, store.now))
        .toList();
    final future = day.isAfter(today);
    // Just after midnight a late dose is still being chased, and must not be
    // mistaken for today's.
    final lastNight = <DateTime, List<Dose>>{};
    if (day == today) {
      for (final d in data.dosesOn(addDays(today, -1))) {
        if (isRecent(d, store.now)) (lastNight[d.slot] ??= []).add(d);
      }
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
      children: [
        PageTitle(dayText(day, store.now)),
        _WeekStrip(
          today: today,
          selected: day,
          onSelect: (d) => setState(() {
            _picked = d;
            _pickedOn = today;
          }),
        ),
        const SizedBox(height: 20),
        if (store.dataUnreadable)
          const Padding(
            padding: EdgeInsets.only(bottom: 16),
            child: Text(
              'Your saved medications could not be read, so none of their '
              'reminders are on. Please add them again. A copy of the old data '
              'is kept on this phone.',
            ),
          ),
        if (data.appointmentsOn(day) case final list when list.isNotEmpty)
          Section(
            title: list.length == 1 ? 'Appointment' : 'Appointments',
            children: [for (final a in list) AppointmentRow(a)],
          ),
        if (data.meds.isEmpty && doses.isEmpty && asNeededLogs.isEmpty)
          const _Welcome()
        else ...[
          _Banners(store: store, low: low),
          for (final MapEntry(key: slot, value: list) in lastNight.entries)
            _SlotCard(
              title: 'Yesterday, ${timeText(context, slot)}',
              doses: list,
            ),
          if (doses.isNotEmpty && !future)
            _Progress(doses: doses, now: store.now),
          if (doses.isEmpty) ...[
            const SizedBox(height: 32),
            const Text(
              'No doses scheduled for this day.',
              textAlign: TextAlign.center,
            ),
            // Someone who just added a time that has passed needs to see that
            // it worked.
            if (day == today)
              if (_nextDose(data, today) case final next?)
                Text(
                  'Next: ${next.name}, ${dayText(next.slot, store.now)} at '
                  '${timeText(context, next.slot)}',
                  textAlign: TextAlign.center,
                ),
            const SizedBox(height: 32),
          ],
          for (final MapEntry(key: slot, value: list) in bySlot.entries)
            _SlotCard(
              title: timeText(context, slot),
              doses: list,
              readOnly: future,
            ),
          if (!future && (asNeededLogs.isNotEmpty || asNeeded.isNotEmpty))
            Section(
              title: 'As needed',
              children: [
                if (day == today)
                  for (final m in asNeeded) _AsNeededRow(m),
                for (final log in asNeededLogs)
                  ListTile(
                    title: Text(log.name),
                    subtitle: Text(
                      '${log.quantity} at ${timeText(context, log.at)}'
                      '${log.note.isEmpty ? '' : '\nNote: ${log.note}'}',
                    ),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        NoteButton(log),
                        IconButton(
                          tooltip: 'Remove this dose',
                          icon: const Icon(Icons.close),
                          onPressed: () async {
                            final yes = await confirm(
                              context,
                              title: 'Remove this dose?',
                              message:
                                  '${log.name} at ${timeText(context, log.at)}',
                              action: 'Remove',
                            );
                            if (yes) await store.removeAsNeeded(log);
                          },
                        ),
                      ],
                    ),
                  ),
                if (day != today && asNeededLogs.isEmpty)
                  const ListTile(title: Text('Nothing logged')),
              ],
            ),
        ],
      ],
    );
  }
}

Dose? _nextDose(AppData data, DateTime today) {
  for (var i = 1; i <= 90; i++) {
    final doses = data.dosesOn(addDays(today, i));
    if (doses.isNotEmpty) return doses.first;
  }
  return null;
}

class _AsNeededRow extends StatelessWidget {
  const _AsNeededRow(this.m);
  final Medication m;

  DoseLog? _last(Store store) {
    DoseLog? last;
    for (final l in store.data.logs.values) {
      if (l.medId == m.id &&
          l.status == DoseStatus.taken &&
          (last == null || l.at.isAfter(last.at))) {
        last = l;
      }
    }
    return last;
  }

  String _when(BuildContext context, DateTime t, DateTime now) =>
      '${dayOf(t) == dayOf(now) ? '' : '${dayInText(t, now)}, '}'
      '${timeText(context, t)}';

  /// Only a warning: a dose that was already taken still has to be logged.
  Future<bool> _logAnyway(BuildContext context, DoseLimit limit, DateTime now) {
    final hours = m.hoursBetween, most = m.maxPerDay;
    return confirm(
      context,
      title: limit.tooMany ? 'Over your daily limit' : 'Too soon',
      message:
          '${limit.tooMany ? 'You set a limit of $most ${most == 1 ? 'dose' : 'doses'} of ${m.title} in 24 hours.' : 'You set at least $hours ${hours == 1 ? 'hour' : 'hours'} between doses of ${m.title}.'}'
          ' Wait until ${_when(context, limit.until, now)}.',
      action: 'Log anyway',
    );
  }

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final t = Theme.of(context);
    final last = _last(store);
    final stacked = largeText(context);
    final limit = store.data.asNeededLimit(m, store.now);
    final style = t.textTheme.bodyMedium?.copyWith(
      color: t.colorScheme.onSurfaceVariant,
    );
    final button = OutlinedButton(
      onPressed: () async {
        // A double tap must not log two doses.
        final before = _last(store)?.at;
        if (before != null &&
            store.now.difference(before) < const Duration(seconds: 2)) {
          return;
        }
        // Asked again here: the one drawn may be a few seconds old.
        final limit = store.data.asNeededLimit(m, store.now);
        if (limit != null && !await _logAnyway(context, limit, store.now)) {
          return;
        }
        await store.takeAsNeeded(m.id);
      },
      child: Text('Log a dose', semanticsLabel: 'Log a dose of ${m.title}'),
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
      child: Row(
        children: [
          MedIcon(color: m.color, form: m.form, photo: m.photo),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  m.title,
                  style: t.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  [
                    m.form.quantity(m.amount),
                    if (m.instructions.isNotEmpty) m.instructions,
                  ].join(' · '),
                  style: style,
                ),
                if (last != null)
                  Text(
                    'Last: ${dayInText(last.at, store.now)}, '
                    '${timeText(context, last.at)}',
                    style: style,
                  ),
                if (limit != null)
                  Text(
                    'Wait until ${_when(context, limit.until, store.now)}',
                    style: style?.copyWith(
                      color: statusColor(context, DoseStatus.missed),
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                if (stacked) button,
              ],
            ),
          ),
          if (!stacked) ...[const SizedBox(width: 12), button],
        ],
      ),
    );
  }
}

class _WeekStrip extends StatelessWidget {
  const _WeekStrip({
    required this.today,
    required this.selected,
    required this.onSelect,
  });
  final DateTime today;
  final DateTime selected;
  final ValueChanged<DateTime> onSelect;

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.3,
      child: Row(
        children: [
          for (var i = -4; i <= 2; i++)
            Expanded(
              child: Builder(
                builder: (context) {
                  final day = addDays(today, i);
                  final on = day == selected;
                  return Semantics(
                    button: true,
                    selected: on,
                    label:
                        '${day == today ? 'Today, ' : ''}'
                        '${DateFormat('EEEE, MMMM d').format(day)}',
                    excludeSemantics: true,
                    onTap: () => onSelect(day),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: () => onSelect(day),
                      child: Container(
                        margin: const EdgeInsets.symmetric(horizontal: 2),
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        decoration: BoxDecoration(
                          color: on ? c.primary : null,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Column(
                          children: [
                            Text(
                              DateFormat.E().format(day),
                              style: TextStyle(
                                fontSize: 12,
                                color: on ? c.onPrimary : c.onSurfaceVariant,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '${day.day}',
                              style: TextStyle(
                                fontSize: 18,
                                fontWeight: day == today
                                    ? FontWeight.w800
                                    : FontWeight.w500,
                                color: on
                                    ? c.onPrimary
                                    : day == today
                                    ? c.primary
                                    : c.onSurface,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
        ],
      ),
    );
  }
}

class _Progress extends StatelessWidget {
  const _Progress({required this.doses, required this.now});
  final List<Dose> doses;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final taken = doses.where((d) => d.status == DoseStatus.taken).length;
    final upcoming = doses.where(
      (d) => d.status == null && d.slot.isAfter(now),
    );
    final next = upcoming.where((d) => d.slot == upcoming.first.slot).toList();
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 0, 4, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            taken == doses.length
                ? 'All $taken taken'
                : '$taken of ${doses.length} taken',
            style: t.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
          if (next.isNotEmpty)
            Text(
              'Next: ${next.length == 1 ? next.first.name : '${next.length} medications'}'
              ' at ${timeText(context, next.first.slot)}',
              style: t.textTheme.bodyMedium?.copyWith(
                color: t.colorScheme.onSurfaceVariant,
              ),
            ),
          const SizedBox(height: 10),
          LinearProgressIndicator(
            value: taken / doses.length,
            minHeight: 8,
            borderRadius: BorderRadius.circular(4),
            color: statusColor(context, DoseStatus.taken),
            backgroundColor: t.colorScheme.outlineVariant.withValues(alpha: .5),
          ),
        ],
      ),
    );
  }
}

class _SlotCard extends StatelessWidget {
  const _SlotCard({
    required this.title,
    required this.doses,
    this.readOnly = false,
  });
  final String title;
  final List<Dose> doses;
  final bool readOnly;

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final open = doses.where((d) => d.isOpen).toList();
    return Section(
      title: title,
      children: [
        for (final d in doses)
          readOnly
              ? ListTile(
                  leading: MedIcon(
                    color: d.color,
                    form: d.med?.form,
                    photo: d.med?.photo,
                  ),
                  title: Text(d.name),
                  subtitle: Text(d.quantity),
                )
              : DoseTile(d),
        if (!readOnly && open.length > 1)
          TextButton(
            style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
            onPressed: () => store.answerAll(
              open,
              DoseStatus.taken,
              oneTapTime(open.first, store.now),
            ),
            child: Text('Mark all ${open.length} as taken'),
          ),
      ],
    );
  }
}

class _Banners extends StatelessWidget {
  const _Banners({required this.store, required this.low});
  final Store store;
  final List<Medication> low;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      if (store.reminderError)
        _Banner(
          icon: Icons.error_outline,
          text: 'Your reminders could not be set up.',
          action: 'Try again',
          onTap: store.refresh,
        )
      else if (store.remindersAllowed == false)
        _Banner(
          icon: Icons.notifications_off_outlined,
          text: 'Notifications are off, so you won\'t be reminded.',
          action: 'Turn on',
          onTap: () => turnOnReminders(store),
        ),
      for (final m in low)
        _Banner(
          icon: Icons.inventory_2_outlined,
          text: '${m.title}: ${m.form.quantity(m.stock!)} left',
          action: 'Refill',
          onTap: () => showRefill(context, m),
        ),
    ],
  );
}

class _Banner extends StatelessWidget {
  const _Banner({
    required this.icon,
    required this.text,
    required this.action,
    required this.onTap,
  });
  final IconData icon;
  final String text;
  final String action;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final fg = dark ? const Color(0xFFFFD48A) : const Color(0xFF6B4300);
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.fromLTRB(16, 4, 4, 4),
      decoration: BoxDecoration(
        color: dark ? const Color(0xFF3A2C10) : const Color(0xFFFFEBC8),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          Icon(icon, color: fg, size: 22),
          const SizedBox(width: 12),
          Expanded(
            child: Text(text, style: TextStyle(color: fg, fontSize: 15)),
          ),
          TextButton(
            style: TextButton.styleFrom(
              foregroundColor: fg,
              minimumSize: const Size(48, 48),
            ),
            onPressed: onTap,
            child: Text(
              action,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
  }
}

class _Welcome extends StatelessWidget {
  const _Welcome();

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          children: [
            const MedIcon(color: 0, size: 72),
            const SizedBox(height: 20),
            Text(
              'Add your first medication',
              textAlign: TextAlign.center,
              style: t.titleLarge?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            const Text(
              'Set the times once. You\'ll get a reminder for each dose, and '
              'you can mark it taken from the lock screen.',
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 20),
            FilledButton(
              onPressed: () => openMedForm(context),
              child: const Text('Add medication'),
            ),
          ],
        ),
      ),
    );
  }
}
