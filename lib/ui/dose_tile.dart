import 'package:material_ui/material_ui.dart';

import '../app_data.dart';
import '../models.dart';
import 'common.dart';

/// One scheduled dose: tap the circle to take it, the row for more.
class DoseTile extends StatelessWidget {
  const DoseTile(this.dose, {super.key});
  final Dose dose;

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final t = Theme.of(context);
    final status = dose.status;
    final taken = status == DoseStatus.taken;
    final late =
        status == null &&
        dose.slot.isBefore(store.now.subtract(const Duration(minutes: 5)));
    final snoozed = dose.isOpen ? store.data.snoozes[dose.slot] : null;
    final (String? note, Color? color) = switch (status) {
      DoseStatus.taken => (
        'Taken at ${timeText(context, dose.log!.at)}',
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

    return InkWell(
      onTap: () => showSheet(context, (_) => _DoseSheet(dose)),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
        child: Row(
          children: [
            MedIcon(color: dose.color, form: dose.med?.form),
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
              onPressed: () => taken
                  ? store.undo(dose)
                  : store.answer(dose, DoseStatus.taken),
            ),
          ],
        ),
      ),
    );
  }
}

class _DoseSheet extends StatelessWidget {
  const _DoseSheet(this.dose);
  final Dose dose;

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final now = store.now;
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
          ),
          const SizedBox(height: 16),
          Section(
            children: [
              if (dose.status != DoseStatus.taken)
                ListTile(
                  leading: const Icon(Icons.check_circle_outline),
                  title: const Text('Taken now'),
                  onTap: () => act(() => store.answer(dose, DoseStatus.taken)),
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
                    initial: initial.isAfter(now) ? now : initial,
                    max: now,
                    withDate: true,
                  );
                  if (at == null || !context.mounted) return;
                  act(() => store.answer(dose, DoseStatus.taken, at));
                },
              ),
              if (dose.isOpen &&
                  !dose.slot.isAfter(now) &&
                  dayOf(dose.slot) == dayOf(now))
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
