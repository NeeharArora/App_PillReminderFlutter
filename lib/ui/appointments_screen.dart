import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../models.dart';
import 'common.dart';

void _open(BuildContext context, Widget page, {bool dialog = false}) =>
    Navigator.push(
      context,
      MaterialPageRoute<void>(fullscreenDialog: dialog, builder: (_) => page),
    );

/// The way in from the Medications tab, with the next one on it.
class AppointmentsLink extends StatelessWidget {
  const AppointmentsLink({super.key});

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final next = store.data.appointmentsByTime
        .where((a) => a.at.isAfter(store.now))
        .firstOrNull;
    return Section(
      children: [
        ListTile(
          leading: const Icon(Icons.event_outlined),
          title: const Text('Doctor appointments'),
          subtitle: Text(
            next == null
                ? 'None coming up'
                : 'Next: ${next.title}, ${dayInText(next.at, store.now)} at '
                      '${timeText(context, next.at)}',
          ),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => _open(context, const AppointmentsScreen()),
        ),
      ],
    );
  }
}

class AppointmentsScreen extends StatelessWidget {
  const AppointmentsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final today = dayOf(store.now);
    final all = store.data.appointmentsByTime;
    final upcoming = all.where((a) => !a.at.isBefore(today)).toList();
    final past = all.where((a) => a.at.isBefore(today)).toList().reversed;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Appointments'),
        actions: [
          IconButton(
            tooltip: 'Add appointment',
            icon: const Icon(Icons.add),
            onPressed: () =>
                _open(context, const AppointmentForm(null), dialog: true),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 40),
        children: [
          if (upcoming.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 32),
              child: Text(
                'No appointments coming up.\nTap + to add one.',
                textAlign: TextAlign.center,
              ),
            )
          else
            Section(
              children: [
                for (final a in upcoming) AppointmentRow(a, showDay: true),
              ],
            ),
          if (past.isNotEmpty)
            Section(
              title: 'Past',
              children: [
                for (final a in past) AppointmentRow(a, showDay: true),
              ],
            ),
        ],
      ),
    );
  }
}

class AppointmentRow extends StatelessWidget {
  const AppointmentRow(this.a, {super.key, this.showDay = false});
  final Appointment a;
  final bool showDay;

  @override
  Widget build(BuildContext context) {
    final now = StoreScope.of(context).now;
    return ListTile(
      leading: const Icon(Icons.event_outlined),
      title: Text(a.title, style: const TextStyle(fontWeight: FontWeight.w600)),
      subtitle: Text(
        [
          '${showDay ? '${dayText(a.at, now)}, ' : ''}'
              '${timeText(context, a.at)}',
          if (a.place.isNotEmpty) a.place,
          if (a.notes.isNotEmpty) a.notes,
        ].join('\n'),
      ),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => _open(context, AppointmentForm(a), dialog: true),
    );
  }
}

class AppointmentForm extends StatefulWidget {
  const AppointmentForm(this.old, {super.key});
  final Appointment? old;
  @override
  State<AppointmentForm> createState() => _AppointmentFormState();
}

class _AppointmentFormState extends State<AppointmentForm> {
  late final _title = TextEditingController(text: widget.old?.title);
  late final _place = TextEditingController(text: widget.old?.place);
  late final _notes = TextEditingController(text: widget.old?.notes);
  DateTime? _at;
  late int? _remind = widget.old == null ? 24 * 60 : widget.old!.remindMinutes;
  bool _untitled = false;
  bool _saving = false;

  /// Set once, so trying again after a failed save can't add it twice.
  late final int _id =
      widget.old?.id ?? StoreScope.of(context).data.nextAppointmentId;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final week = addDays(dayOf(StoreScope.of(context).now), 7);
    _at ??= widget.old?.at ?? week.add(const Duration(hours: 10));
  }

  @override
  void dispose() {
    _title.dispose();
    _place.dispose();
    _notes.dispose();
    super.dispose();
  }

  Appointment get _result => Appointment(
    id: _id,
    title: _title.text.trim(),
    at: _at!,
    place: _place.text.trim(),
    notes: _notes.text.trim(),
    remindMinutes: _remind,
  );

  Future<void> _save() async {
    if (_saving) return;
    if (_title.text.trim().isEmpty) {
      setState(() => _untitled = true);
      return;
    }
    setState(() => _saving = true);
    try {
      await StoreScope.of(context).saveAppointment(_result);
      if (mounted) Navigator.pop(context);
    } catch (_) {
      if (!mounted) return;
      setState(() => _saving = false);
      showMessage(context, 'Could not save. Please try again.');
    }
  }

  Future<void> _pickDay() async {
    final today = dayOf(StoreScope.of(context).now);
    final d = await showDatePicker(
      context: context,
      initialDate: _at!,
      firstDate: _at!.isBefore(today) ? dayOf(_at!) : today,
      lastDate: DateTime(today.year + 5, 12, 31),
    );
    if (d == null || !mounted) return;
    setState(
      () => _at = DateTime(d.year, d.month, d.day, _at!.hour, _at!.minute),
    );
  }

  Future<void> _pickTime() async {
    final t = await pickWheel(
      context,
      title: 'Appointment time',
      initial: _at!,
    );
    if (t == null || !mounted) return;
    final d = _at!;
    setState(() => _at = DateTime(d.year, d.month, d.day, t.hour, t.minute));
  }

  Widget _field(TextEditingController c, String label, {String? error}) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: TextField(
          controller: c,
          textCapitalization: TextCapitalization.sentences,
          minLines: 1,
          maxLines: c == _notes ? 4 : 1,
          onTapOutside: (_) => FocusManager.instance.primaryFocus?.unfocus(),
          onChanged: (_) {
            if (_untitled) setState(() => _untitled = false);
          },
          decoration: InputDecoration(
            label: Text(
              label,
              textScaler: MediaQuery.textScalerOf(context)
                  .clamp(maxScaleFactor: 1.5),
            ),
            errorText: error,
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final now = store.now;
    final remindAt = _result.remindAt;
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          tooltip: 'Close',
          icon: const Icon(Icons.close),
          onPressed: () => Navigator.pop(context),
        ),
        title: Text(widget.old == null ? 'Add appointment' : 'Appointment'),
      ),
      bottomNavigationBar: Padding(
        // Keeps Save above the keyboard.
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: SafeArea(
          minimum: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: FilledButton(
            onPressed: _saving ? null : _save,
            child: const Text('Save'),
          ),
        ),
      ),
      body: ListView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          _field(
            _title,
            'Who or what for',
            error: _untitled ? 'Enter who or what it is for' : null,
          ),
          _field(_place, 'Place (optional)'),
          _field(_notes, 'Notes or questions to ask (optional)'),
          const SizedBox(height: 12),
          Section(
            footer: remindAt == null || !_at!.isAfter(now)
                ? null
                : remindAt.isAfter(now)
                ? 'Reminder ${dayInText(remindAt, now)} at '
                      '${timeText(context, remindAt)}.'
                : 'That reminder time has passed, so you won\'t get one.',
            children: [
              ValueRow(
                'Day',
                DateFormat.yMMMEd().format(_at!),
                onTap: _pickDay,
              ),
              ValueRow('Time', timeText(context, _at!), onTap: _pickTime),
              ListTile(
                title: const Text('Remind me'),
                trailing: DropdownButton<int?>(
                  value: _remind,
                  underline: const SizedBox(),
                  items: const [
                    DropdownMenuItem(value: null, child: Text('Never')),
                    DropdownMenuItem(value: 60, child: Text('1 hour before')),
                    DropdownMenuItem(value: 120, child: Text('2 hours before')),
                    DropdownMenuItem(value: 1440, child: Text('1 day before')),
                    DropdownMenuItem(value: 2880, child: Text('2 days before')),
                  ],
                  onChanged: (v) => setState(() => _remind = v),
                ),
              ),
            ],
          ),
          if (widget.old case final old?)
            Section(
              children: [
                ListTile(
                  leading: const Icon(Icons.delete_outline),
                  textColor: statusColor(context, DoseStatus.missed),
                  iconColor: statusColor(context, DoseStatus.missed),
                  title: const Text('Delete appointment'),
                  onTap: () async {
                    final yes = await confirm(
                      context,
                      title: 'Delete ${old.title}?',
                      message: 'Its reminder is removed too.',
                      action: 'Delete',
                    );
                    if (!yes || !context.mounted) return;
                    Navigator.pop(context);
                    await store.deleteAppointment(old.id);
                  },
                ),
              ],
            ),
        ],
      ),
    );
  }
}
