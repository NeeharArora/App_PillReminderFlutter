import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../models.dart';
import 'appointments_screen.dart';
import 'common.dart';
import 'med_form_screen.dart';
import 'photo_widgets.dart';

class MedsScreen extends StatelessWidget {
  const MedsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final meds = StoreScope.of(context).data.meds.values.toList()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    final active = meds.where((m) => !m.paused).toList();
    final paused = meds.where((m) => m.paused).toList();
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
      children: [
        PageTitle(
          'Medications',
          trailing: IconButton.filled(
            tooltip: 'Add medication',
            icon: const Icon(Icons.add),
            onPressed: () => openMedForm(context),
          ),
        ),
        if (meds.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 32),
            child: Text(
              'Medications you add show up here.',
              textAlign: TextAlign.center,
            ),
          ),
        if (active.isNotEmpty)
          Section(children: [for (final m in active) _MedRow(m)]),
        if (paused.isNotEmpty)
          Section(
            title: 'Paused',
            children: [for (final m in paused) _MedRow(m)],
          ),
        const AppointmentsLink(),
      ],
    );
  }
}

class _MedRow extends StatelessWidget {
  const _MedRow(this.m);
  final Medication m;

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final ended = m.endDate?.isBefore(dayOf(store.now)) ?? false;
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      leading: MedIcon(color: m.color, form: m.form, photo: m.photo),
      title: Text(m.title, style: const TextStyle(fontWeight: FontWeight.w600)),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            ended
                ? 'Ended ${DateFormat.yMMMd().format(m.endDate!)}'
                : scheduleText(context, m),
          ),
          if (m.tracksStock)
            Text(
              '${m.form.quantity(m.stock!)} left',
              style: store.data.isLow(m, store.now)
                  ? TextStyle(
                      color: statusColor(context, DoseStatus.missed),
                      fontWeight: FontWeight.w600,
                    )
                  : null,
            ),
        ],
      ),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => Navigator.push(
        context,
        MaterialPageRoute<void>(builder: (_) => MedDetailScreen(m.id)),
      ),
    );
  }
}

class MedDetailScreen extends StatefulWidget {
  const MedDetailScreen(this.id, {super.key});
  final String id;
  @override
  State<MedDetailScreen> createState() => _MedDetailScreenState();
}

class _MedDetailScreenState extends State<MedDetailScreen> {
  /// Kept so the page doesn't go blank while it slides away after a delete.
  Medication? _last;

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final id = widget.id;
    final m = store.data.meds[id] ?? _last;
    if (m == null) return const Scaffold();
    _last = m;
    final t = Theme.of(context).textTheme;
    final a = store.data.adherence(store.now, 30, medId: id);
    final days = store.data.daysOfSupply(m, store.now);
    return Scaffold(
      appBar: AppBar(
        actions: [
          TextButton(
            onPressed: () => openMedForm(context, m),
            child: const Text('Edit'),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 40),
        children: [
          MedPhoto(
            m,
            fallback: Center(
              child: MedIcon(color: m.color, form: m.form, size: 72),
            ),
          ),
          const SizedBox(height: 12),
          Text(
            m.title,
            textAlign: TextAlign.center,
            style: t.headlineSmall?.copyWith(fontWeight: FontWeight.w700),
          ),
          if (m.paused)
            const Text(
              'Paused. No reminders until you resume it.',
              textAlign: TextAlign.center,
            ),
          const SizedBox(height: 24),
          Section(
            title: 'Schedule',
            children: [
              ListTile(
                title: Text(scheduleText(context, m)),
                subtitle: Text(
                  [
                    '${m.form.quantity(m.amount)} each time',
                    if (m.instructions.isNotEmpty) m.instructions,
                  ].join(' · '),
                ),
              ),
              if (m.endDate != null)
                ValueRow('Last day', DateFormat.yMMMd().format(m.endDate!)),
              if (a.total > 0)
                ValueRow('Last 30 days', '${a.taken} of ${a.total} taken'),
              if (m.frequency == Frequency.asNeeded) ...[
                if (m.hoursBetween case final h?)
                  ValueRow(
                    'Wait between doses',
                    '$h ${h == 1 ? 'hour' : 'hours'}',
                  ),
                if (m.maxPerDay case final n?)
                  ValueRow(
                    'Most in 24 hours',
                    '$n ${n == 1 ? 'dose' : 'doses'}',
                  ),
              ],
            ],
          ),
          if (m.tracksStock)
            Section(
              title: 'Supply',
              children: [
                ListTile(
                  title: Text('${m.form.quantity(m.stock!)} left'),
                  subtitle: Text(
                    [
                      if (days != null)
                        m.stock! < m.amount
                            ? 'Not enough for the next dose'
                            : days == 0
                            ? 'Runs out today'
                            : 'Lasts about $days ${days == 1 ? 'day' : 'days'}',
                      'Refill alert at ${formatNumber(m.refillAt)}',
                    ].join('\n'),
                  ),
                  trailing: FilledButton.tonal(
                    onPressed: () => showRefill(context, m),
                    child: const Text('Refill'),
                  ),
                ),
              ],
            ),
          Section(
            children: [
              ListTile(
                leading: Icon(m.paused ? Icons.play_arrow : Icons.pause),
                title: Text(m.paused ? 'Resume' : 'Pause'),
                onTap: () => store.setPaused(id, !m.paused),
              ),
              ListTile(
                leading: const Icon(Icons.delete_outline),
                textColor: statusColor(context, DoseStatus.missed),
                iconColor: statusColor(context, DoseStatus.missed),
                title: const Text('Delete medication'),
                onTap: () async {
                  final yes = await confirm(
                    context,
                    title: 'Delete ${m.name}?',
                    message:
                        'Its reminders stop. Doses you already logged stay in '
                        'your history.',
                    action: 'Delete',
                  );
                  if (!yes || !context.mounted) return;
                  Navigator.pop(context);
                  await store.deleteMedication(id);
                },
              ),
            ],
          ),
        ],
      ),
    );
  }
}

Future<void> showRefill(BuildContext context, Medication m) =>
    showSheet(context, (_) => _RefillSheet(m));

class _RefillSheet extends StatefulWidget {
  const _RefillSheet(this.m);
  final Medication m;
  @override
  State<_RefillSheet> createState() => _RefillSheetState();
}

class _RefillSheetState extends State<_RefillSheet> {
  final _text = TextEditingController(text: '30');

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final value = parseAmount(_text.text);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            'Add to ${widget.m.title}',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _text,
            autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              labelText: 'Amount to add',
              suffixText: widget.m.form.units,
            ),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            children: [
              for (final n in const [28, 30, 60, 90])
                ActionChip(
                  label: Text('$n'),
                  onPressed: () => setState(() => _text.text = '$n'),
                ),
            ],
          ),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: value == null || value <= 0
                ? null
                : () {
                    StoreScope.of(context).refill(widget.m.id, value);
                    Navigator.pop(context);
                  },
            child: const Text('Add to supply'),
          ),
        ],
      ),
    );
  }
}
