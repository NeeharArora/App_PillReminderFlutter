import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../app_data.dart';
import '../models.dart';
import 'common.dart';
import 'note_sheet.dart';
import 'photo_widgets.dart';

/// On today's list: due today, or late last night.
bool isRecent(Dose dose, DateTime now) =>
    dayOf(dose.slot) == dayOf(now) ||
    !dose.slot.isAfter(now) &&
        now.difference(dose.slot) < const Duration(hours: 4);

/// The time a one-tap "taken" records, or null for now. Ticking off a dose
/// from an earlier day means it was taken then, not now.
DateTime? oneTapTime(Dose dose, DateTime now) =>
    isRecent(dose, now) ? null : dose.slot;

/// One scheduled dose: tap the circle to take it, the row for more.
class DoseTile extends StatelessWidget {
  const DoseTile(this.dose, {super.key});
  final Dose dose;

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final t = Theme.of(context);
    // Not missed while it can still be taken: the reminders are still coming.
    final status =
        dose.status == DoseStatus.missed &&
            dose.isDue &&
            isRecent(dose, store.now)
        ? null
        : dose.status;
    final taken = status == DoseStatus.taken;
    final late =
        status == null &&
        dose.slot.isBefore(store.now.subtract(const Duration(minutes: 5)));
    final snoozed = dose.isOpen ? store.data.snoozes[dose.slot] : null;
    final (String? note, Color? color) = switch (status) {
      DoseStatus.taken => (
        dayOf(dose.log!.at) == dayOf(dose.slot)
            ? 'Taken at ${timeText(context, dose.log!.at)}'
            : 'Taken ${DateFormat.MMMd().format(dose.log!.at)} at '
                  '${timeText(context, dose.log!.at)}',
        statusColor(context, DoseStatus.taken),
      ),
      DoseStatus.skipped => (
        'Skipped',
        statusColor(context, DoseStatus.skipped),
      ),
      DoseStatus.missed => ('Missed', statusColor(context, DoseStatus.missed)),
      null when snoozed != null && snoozed.isAfter(store.now) => (
        'Snoozed until ${timeText(context, snoozed)}',
        t.colorScheme.primary,
      ),
      null when late => ('Overdue', statusColor(context, DoseStatus.missed)),
      null => (null, null),
    };
    final detail = [
      dose.quantity,
      if (dose.med?.instructions.isNotEmpty ?? false) dose.med!.instructions,
    ].join(' · ');

    return Semantics(
      button: true,
      child: InkWell(
        onTap: () => showSheet(context, (_) => _DoseSheet(dose)),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
          child: Row(
            children: [
              MedIcon(
                color: dose.color,
                form: dose.med?.form,
                photo: dose.med?.photo,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      dose.name,
                      style: t.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      detail,
                      style: t.textTheme.bodyMedium?.copyWith(
                        color: t.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    if (note != null)
                      Text(
                        note,
                        style: t.textTheme.bodyMedium?.copyWith(
                          color: color,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    if (dose.log?.note.isNotEmpty ?? false)
                      Text(
                        'Note: ${dose.log!.note}',
                        style: t.textTheme.bodyMedium,
                      ),
                  ],
                ),
              ),
              IconButton(
                iconSize: 32,
                tooltip: taken
                    ? 'Undo ${dose.name}'
                    : 'Mark ${dose.name} as taken',
                color: taken ? color : t.colorScheme.outline,
                icon: Icon(
                  taken
                      ? Icons.check_circle
                      : status == DoseStatus.skipped
                      ? Icons.remove_circle_outline
                      : Icons.circle_outlined,
                ),
                onPressed: () {
                  final now = store.now;
                  if (!taken) {
                    store.answer(dose, DoseStatus.taken, oneTapTime(dose, now));
                  } else if (now.difference(dose.log!.at).abs() >
                      const Duration(seconds: 1)) {
                    // A shaky double tap must not take the dose back.
                    store.undo(dose);
                  }
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DoseSheet extends StatelessWidget {
  const _DoseSheet(this.opened);
  final Dose opened;

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final now = store.now;
    // It may have been answered from a notification since the sheet opened.
    final dose =
        store.data
            .dosesOn(opened.slot)
            .where((d) => d.medId == opened.medId && d.slot == opened.slot)
            .firstOrNull ??
        opened;
    final earlier = oneTapTime(dose, now);
    void act(Future<void> Function() f) {
      Navigator.pop(context);
      f();
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 0),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            dose.name,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.titleLarge
                ?.copyWith(fontWeight: FontWeight.w700),
          ),
          Text(
            '${dose.quantity} · ${dayText(dose.slot, now)} at '
            '${timeText(context, dose.slot)}',
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 16),
          MedPhoto(dose.med),
          Section(
            children: [
              if (dose.status != DoseStatus.taken)
                ListTile(
                  leading: const Icon(Icons.check_circle_outline),
                  title: Text(earlier == null ? 'Taken now' : 'Taken on time'),
                  onTap: () =>
                      act(() => store.answer(dose, DoseStatus.taken, earlier)),
                ),
              ListTile(
                leading: const Icon(Icons.schedule),
                title: Text(
                  dose.status == DoseStatus.taken
                      ? 'Change time taken'
                      : 'Taken at another time',
                ),
                onTap: () async {
                  final initial = dose.status == DoseStatus.taken
                      ? dose.log!.at
                      : dose.slot;
                  final at = await pickWheel(
                    context,
                    title: 'When did you take it?',
                    initial: initial,
                    max: now,
                    withDate: true,
                  );
                  if (at == null || !context.mounted) return;
                  act(() => store.answer(dose, DoseStatus.taken, at));
                },
              ),
              if (dose.isOpen && !dose.slot.isAfter(now) && isRecent(dose, now))
                ListTile(
                  leading: const Icon(Icons.snooze),
                  title: Text(
                    'Remind me in ${store.data.settings.snoozeMinutes} minutes',
                  ),
                  subtitle: Text(
                    'Everything due at ${timeText(context, dose.slot)}',
                  ),
                  onTap: () => act(() => store.snooze(dose.slot)),
                ),
              if (dose.status != DoseStatus.skipped)
                ListTile(
                  leading: const Icon(Icons.remove_circle_outline),
                  title: const Text('Skip this dose'),
                  onTap: () =>
                      act(() => store.answer(dose, DoseStatus.skipped)),
                ),
              if (!dose.isOpen)
                ListTile(
                  leading: const Icon(Icons.edit_note),
                  title: Text(
                    dose.log!.note.isEmpty ? 'Add a note' : 'Change note',
                  ),
                  subtitle: dose.log!.note.isEmpty
                      ? null
                      : Text(dose.log!.note),
                  onTap: () async {
                    final note = await askNote(context, dose.log!);
                    if (note == null || !context.mounted) return;
                    act(() => store.setNote(dose.log!, note));
                  },
                ),
              if (!dose.isOpen)
                ListTile(
                  leading: const Icon(Icons.undo),
                  title: const Text('Undo'),
                  onTap: () => act(() => store.undo(dose)),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
