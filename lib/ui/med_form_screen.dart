import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../models.dart';
import 'common.dart';

Future<void> openMedForm(BuildContext context, [Medication? med]) =>
    Navigator.push(
      context,
      MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (_) => MedFormScreen(med),
      ),
    );

/// Accepts "0.5" and "0,5".
double? parseAmount(String s) {
  final v = double.tryParse(s.trim().replaceAll(',', '.'));
  return v == null || !v.isFinite || v < 0 ? null : v;
}

class MedFormScreen extends StatefulWidget {
  const MedFormScreen(this.med, {super.key});
  final Medication? med;
  @override
  State<MedFormScreen> createState() => _MedFormScreenState();
}

class _MedFormScreenState extends State<MedFormScreen> {
  final _form = GlobalKey<FormState>();
  late final Medication? _old = widget.med;
  late final _name = TextEditingController(text: _old?.name);
  late final _strength = TextEditingController(text: _old?.strength);
  late final _amount = TextEditingController(
    text: formatNumber(_old?.amount ?? 1),
  );
  late final _instructions = TextEditingController(text: _old?.instructions);
  late final _stock = TextEditingController(
    text: _old?.stock == null ? '' : formatNumber(_old!.stock!),
  );
  late final _refillAt = TextEditingController(
    text: formatNumber(_old?.refillAt ?? 7),
  );

  late MedForm _type = _old?.form ?? MedForm.tablet;
  late int _color = _old?.color ?? 0;
  late Frequency _frequency = _old?.frequency ?? Frequency.daily;
  late final Set<int> _weekdays = {...?_old?.weekdays};
  late int _interval = _old?.intervalDays ?? 2;
  late int _on = _old?.cycleOn ?? 21;
  late int _off = _old?.cycleOff ?? 7;
  late List<int> _times = [...?_old?.times];
  DateTime? _start;
  late DateTime? _end = _old?.endDate;
  late bool _tracks = _old?.tracksStock ?? false;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    if (_times.isEmpty) _times = [8 * 60];
    if (_weekdays.isEmpty) _weekdays.addAll([1, 2, 3, 4, 5, 6, 7]);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _start ??= _old?.startDate ?? dayOf(StoreScope.of(context).now);
  }

  @override
  void dispose() {
    for (final c in [
      _name,
      _strength,
      _amount,
      _instructions,
      _stock,
      _refillAt,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving || !_form.currentState!.validate()) return;
    setState(() => _saving = true);
    final store = StoreScope.of(context);
    final now = store.now;
    final old = _old;
    final med = Medication(
      id: old?.id ?? '${now.microsecondsSinceEpoch}',
      name: _name.text.trim(),
      strength: _strength.text.trim(),
      form: _type,
      color: _color,
      instructions: _instructions.text.trim(),
      frequency: _frequency,
      weekdays: _weekdays,
      intervalDays: _interval,
      cycleOn: _on,
      cycleOff: _off,
      times: _times,
      amount: parseAmount(_amount.text)!,
      startDate: _start!,
      endDate: _frequency == Frequency.asNeeded ? null : _end,
      paused: old != null && (store.data.meds[old.id]?.paused ?? old.paused),
      scheduleFrom: now,
      stock: _tracks ? parseAmount(_stock.text) : null,
      refillAt: parseAmount(_refillAt.text) ?? 7,
    );
    final changed =
        old == null ||
        old.frequency != med.frequency ||
        !setEquals(old.weekdays, med.weekdays) ||
        old.intervalDays != med.intervalDays ||
        old.cycleOn != med.cycleOn ||
        old.cycleOff != med.cycleOff ||
        !listEquals(old.times, med.times) ||
        old.startDate != med.startDate ||
        old.endDate != med.endDate;
    try {
      await store.saveMedication(med, scheduleChanged: changed);
      if (mounted) Navigator.pop(context);
    } catch (_) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not save. Please try again.')),
      );
    }
  }

  Future<void> _pickTime([int? replacing]) async {
    final base = replacing ?? 12 * 60;
    final t = await pickWheel(
      context,
      title: 'Reminder time',
      initial: DateTime(2024, 1, 1, base ~/ 60, base % 60),
    );
    if (t == null) return;
    setState(() {
      _times = {
        ..._times.where((x) => x != replacing),
        t.hour * 60 + t.minute,
      }.toList()..sort();
    });
  }

  Future<DateTime?> _pickDate(DateTime initial, DateTime first) =>
      showDatePicker(
        context: context,
        initialDate: initial,
        firstDate: first.isAfter(initial) ? initial : first,
        lastDate: DateTime(initial.year + 5),
      );

  Widget _field(
    TextEditingController c,
    String label, {
    String? hint,
    String? suffix,
    bool number = false,
    bool positive = false,
    FormFieldValidator<String>? validator,
  }) => TextFormField(
    controller: c,
    textCapitalization: number
        ? TextCapitalization.none
        : TextCapitalization.sentences,
    keyboardType: number
        ? const TextInputType.numberWithOptions(decimal: true)
        : null,
    decoration: InputDecoration(
      labelText: label,
      hintText: hint,
      suffixText: suffix,
    ),
    validator:
        validator ??
        (number
            ? (v) {
                final n = parseAmount(v ?? '');
                return n == null || positive && n == 0
                    ? 'Enter a number'
                    : null;
              }
            : null),
  );

  Widget _stepper(
    String label,
    int value,
    int min,
    int max,
    ValueChanged<int> set,
  ) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 4, 4, 4),
    child: Row(
      children: [
        Expanded(child: Text(label)),
        IconButton(
          tooltip: 'Fewer days',
          icon: const Icon(Icons.remove),
          onPressed: value > min ? () => setState(() => set(value - 1)) : null,
        ),
        Text('$value', style: const TextStyle(fontWeight: FontWeight.w700)),
        IconButton(
          tooltip: 'More days',
          icon: const Icon(Icons.add),
          onPressed: value < max ? () => setState(() => set(value + 1)) : null,
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final scheduled = _frequency != Frequency.asNeeded;
    const gap = SizedBox(height: 12);
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          tooltip: 'Close',
          icon: const Icon(Icons.close),
          onPressed: () => Navigator.pop(context),
        ),
        title: Text(_old == null ? 'Add medication' : 'Edit medication'),
      ),
      bottomNavigationBar: SafeArea(
        minimum: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        child: FilledButton(
          onPressed: _saving ? null : _save,
          child: const Text('Save'),
        ),
      ),
      body: Form(
        key: _form,
        // Not a ListView: validation needs every field to exist.
        child: SingleChildScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _field(
                _name,
                'Name',
                validator: (v) =>
                    (v ?? '').trim().isEmpty ? 'Enter a name' : null,
              ),
              gap,
              _field(_strength, 'Strength (optional)', hint: '500 mg'),
              gap,
              Wrap(
                spacing: 8,
                children: [
                  for (final f in MedForm.values)
                    ChoiceChip(
                      label: Text(f.label),
                      selected: _type == f,
                      onSelected: (_) => setState(() => _type = f),
                    ),
                ],
              ),
              gap,
              Wrap(
                children: [
                  for (final (i, c) in medColors.indexed)
                    IconButton(
                      tooltip: medColorNames[i],
                      isSelected: _color == i,
                      onPressed: () => setState(() => _color = i),
                      icon: Icon(Icons.circle, color: c, size: 30),
                      selectedIcon: Icon(
                        Icons.check_circle,
                        color: c,
                        size: 30,
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 20),
              Section(
                title: 'How often',
                children: [
                  RadioGroup<Frequency>(
                    groupValue: _frequency,
                    onChanged: (v) => setState(() => _frequency = v!),
                    child: Column(
                      children: [
                        for (final (f, label) in const [
                          (Frequency.daily, 'Every day'),
                          (Frequency.weekdays, 'Certain days of the week'),
                          (Frequency.interval, 'Every few days'),
                          (Frequency.cycle, 'Days on, then days off'),
                          (Frequency.asNeeded, 'Only when needed'),
                        ])
                          RadioListTile<Frequency>.adaptive(
                            value: f,
                            title: Text(label),
                          ),
                      ],
                    ),
                  ),
                  if (_frequency == Frequency.weekdays)
                    Padding(
                      padding: const EdgeInsets.all(12),
                      child: Wrap(
                        spacing: 6,
                        children: [
                          for (var d = 1; d <= 7; d++)
                            FilterChip(
                              showCheckmark: false,
                              label: Text(
                                DateFormat.E().format(DateTime(2024, 1, d)),
                              ),
                              selected: _weekdays.contains(d),
                              // At least one day stays selected.
                              onSelected: (on) => setState(() {
                                if (on) {
                                  _weekdays.add(d);
                                } else if (_weekdays.length > 1) {
                                  _weekdays.remove(d);
                                }
                              }),
                            ),
                        ],
                      ),
                    ),
                  if (_frequency == Frequency.interval)
                    _stepper(
                      'Days between doses',
                      _interval,
                      2,
                      90,
                      (v) => _interval = v,
                    ),
                  if (_frequency == Frequency.cycle) ...[
                    _stepper('Days on', _on, 1, 90, (v) => _on = v),
                    _stepper('Days off', _off, 1, 90, (v) => _off = v),
                  ],
                ],
              ),
              if (scheduled) ...[
                Section(
                  title: 'Times',
                  children: [
                    for (final t in _times)
                      ListTile(
                        title: Text(minutesText(context, t)),
                        onTap: () => _pickTime(t),
                        trailing: _times.length > 1
                            ? IconButton(
                                tooltip: 'Remove ${minutesText(context, t)}',
                                icon: const Icon(Icons.close),
                                onPressed: () => setState(
                                  () =>
                                      _times = [..._times.where((x) => x != t)],
                                ),
                              )
                            : null,
                      ),
                    ListTile(
                      leading: const Icon(Icons.add),
                      title: const Text('Add a time'),
                      onTap: _pickTime,
                    ),
                  ],
                ),
                Section(
                  title: 'Dates',
                  children: [
                    ListTile(
                      title: const Text('First day'),
                      trailing: Text(DateFormat.yMMMd().format(_start!)),
                      onTap: () async {
                        final d = await _pickDate(
                          _start!,
                          dayOf(StoreScope.of(context).now),
                        );
                        if (d == null) return;
                        setState(() {
                          _start = d;
                          if (_end != null && _end!.isBefore(d)) _end = d;
                        });
                      },
                    ),
                    ListTile(
                      title: const Text('Last day'),
                      trailing: _end == null
                          ? const Text('No end date')
                          : Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(DateFormat.yMMMd().format(_end!)),
                                IconButton(
                                  tooltip: 'Remove last day',
                                  icon: const Icon(Icons.close),
                                  onPressed: () => setState(() => _end = null),
                                ),
                              ],
                            ),
                      onTap: () async {
                        final d = await _pickDate(_end ?? _start!, _start!);
                        if (d != null) setState(() => _end = d);
                      },
                    ),
                  ],
                ),
              ],
              _field(
                _amount,
                'Amount per dose',
                suffix: _type.units,
                number: true,
                positive: true,
              ),
              gap,
              _field(
                _instructions,
                'Instructions (optional)',
                hint: 'With food',
              ),
              const SizedBox(height: 24),
              Section(
                title: 'Supply',
                children: [
                  SwitchListTile.adaptive(
                    title: const Text('Track how much is left'),
                    value: _tracks,
                    onChanged: (v) => setState(() => _tracks = v),
                  ),
                ],
              ),
              if (_tracks) ...[
                _field(
                  _stock,
                  'Amount you have now',
                  suffix: _type.units,
                  number: true,
                ),
                gap,
                _field(
                  _refillAt,
                  'Alert me when this many are left',
                  suffix: _type.units,
                  number: true,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
