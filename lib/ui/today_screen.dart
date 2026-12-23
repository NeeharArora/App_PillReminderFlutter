import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../app_data.dart';
import '../models.dart';
import '../store.dart';
import 'common.dart';
import 'dose_tile.dart';
import 'med_form_screen.dart';
import 'meds_screen.dart';

class TodayScreen extends StatefulWidget {
  const TodayScreen({super.key});
  @override
  State<TodayScreen> createState() => _TodayScreenState();
}

class _TodayScreenState extends State<TodayScreen> {
  /// Null follows today, including past midnight.
  DateTime? _picked;

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final data = store.data;
    final today = dayOf(store.now);
    final day = _picked ?? today;
    final doses = data.dosesOn(day);
    final bySlot = <DateTime, List<Dose>>{};
    for (final d in doses) {
      (bySlot[d.slot] ??= []).add(d);
    }
    final asNeeded = data.meds.values
        .where((m) => m.frequency == Frequency.asNeeded && !m.paused)
        .toList();
    final asNeededLogs = data.asNeededOn(day);
    final low = data.meds.values.where((m) => m.needsRefill).toList();
    final future = day.isAfter(today);

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
      children: [
        PageTitle(dayText(day, store.now)),
        _WeekStrip(
          today: today,
          selected: day,
          onSelect: (d) => setState(() => _picked = d == today ? null : d),
        ),
        const SizedBox(height: 20),
        if (data.meds.isEmpty && doses.isEmpty)
          const _Welcome()
        else ...[
          _Banners(store: store, low: low),
          if (doses.isNotEmpty) _Progress(doses: doses, now: store.now),
          if (doses.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 32),
              child: Text(
                'No doses scheduled for this day.',
                textAlign: TextAlign.center,
              ),
            ),
          for (final MapEntry(key: slot, value: list) in bySlot.entries)
            _SlotCard(slot: slot, doses: list, readOnly: future),
          if (!future && (asNeededLogs.isNotEmpty || asNeeded.isNotEmpty))
            Section(
              title: 'As needed',
              children: [
                if (day == today)
                  for (final m in asNeeded)
                    ListTile(
                      leading: MedIcon(color: m.color, form: m.form),
                      title: Text(m.title),
                      subtitle: Text(
                        _lastTaken(context, store, m) ??
                            m.form.quantity(m.amount),
                      ),
                      trailing: OutlinedButton(
                        onPressed: () => store.takeAsNeeded(m.id),
                        child: const Text('Log dose'),
                      ),
                    ),
                for (final log in asNeededLogs)
                  ListTile(
                    title: Text(log.name),
                    subtitle: Text(
                      '${log.quantity} at ${timeText(context, log.at)}',
                    ),
                    trailing: IconButton(
                      tooltip: 'Remove this dose',
                      icon: const Icon(Icons.close),
                      onPressed: () => store.removeAsNeeded(log),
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

  String? _lastTaken(BuildContext context, Store store, Medication m) {
    DoseLog? last;
    for (final l in store.data.logs.values) {
      if (l.medId == m.id && (last == null || l.at.isAfter(last.at))) last = l;
    }
    if (last == null) return null;
    return 'Last taken ${dayText(last.at, store.now).toLowerCase()} at '
        '${timeText(context, last.at)}';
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
                    label: DateFormat('EEEE, MMMM d').format(day),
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
    final next = doses
        .where((d) => d.status == null && d.slot.isAfter(now))
        .firstOrNull;
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 0, 4, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '$taken of ${doses.length} taken',
            style: t.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
          if (next != null && dayOf(next.slot) == dayOf(now))
            Text(
              'Next: ${next.name} at ${timeText(context, next.slot)}',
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
    required this.slot,
    required this.doses,
    required this.readOnly,
  });
  final DateTime slot;
  final List<Dose> doses;
  final bool readOnly;

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final open = doses.where((d) => d.isOpen).toList();
    return Section(
      title: timeText(context, slot),
      children: [
        for (final d in doses)
          readOnly
              ? ListTile(
                  leading: MedIcon(color: d.color, form: d.med?.form),
                  title: Text(d.name),
                  subtitle: Text(d.quantity),
                )
              : DoseTile(d),
        if (!readOnly && open.length > 1)
          TextButton(
            style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
            onPressed: () => store.answerAll(open, DoseStatus.taken),
            child: Text('Take all ${open.length}'),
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
          onTap: () async {
            await store.enableReminders();
            if (store.remindersAllowed == false) {
              await store.openReminderSettings();
            }
          },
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
