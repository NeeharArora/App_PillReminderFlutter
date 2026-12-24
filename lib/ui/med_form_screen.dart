import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../models.dart';
import '../store.dart';
import 'common.dart';
import 'photo_widgets.dart';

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
  final _nameKey = GlobalKey();
  late final Medication? _old = widget.med;
  late final _name = TextEditingController(text: _old?.name);
  late final _strength = TextEditingController(text: _old?.strength);
  late final _amount = TextEditingController(
    text: formatNumber(_old?.amount ?? 1),
  );
  late final _instructions = TextEditingController(text: _old?.instructions);
  late final _stockAtOpen = _old?.stock == null
      ? ''
      : formatNumber(_old!.stock!);
  late final _stock = TextEditingController(text: _stockAtOpen);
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
  late int _hours = _old?.hoursBetween ?? 0;
  late int _most = _old?.maxPerDay ?? 0;
  late List<int> _times = [...?_old?.times];
  DateTime? _start;
  late DateTime? _end = _old?.endDate;
  late bool _tracks = _old?.tracksStock ?? false;
  bool _saving = false;

  /// Written to a file only by Save, so closing the form changes nothing.
  Uint8List? _newPhoto;
  bool _photoRemoved = false;

  /// Set once, so trying again after a failed save can't add it twice.
  String? _id;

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
    if (_saving) return;
    final invalid = _form.currentState!.validateGranularly();
    if (invalid.isNotEmpty) {
      // The field with the error is often scrolled out of view.
      final first = _name.text.trim().isEmpty
          ? _nameKey.currentContext!
          : invalid.first.context;
      await Scrollable.ensureVisible(
        first,
        alignment: .1,
        duration: const Duration(milliseconds: 250),
      );
      return;
    }
    setState(() => _saving = true);
    final store = StoreScope.of(context);
    try {
      // Takes in doses answered from a notification while the form was open.
      await store.tick();
      final (med, changed) = _result(store);
      await store.saveMedication(
        med,
        scheduleChanged: changed,
        keepStock: _stockUntouched,
        newPhoto: _newPhoto,
      );
      if (mounted) Navigator.pop(context);
    } catch (_) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not save. Please try again.')),
      );
    }
  }

  /// The store then keeps its own count, with doses taken since this opened.
  bool get _stockUntouched =>
      _tracks && _stockAtOpen.isNotEmpty && _stock.text == _stockAtOpen;

  (Medication, bool scheduleChanged) _result(Store store) {
    final now = store.now;
    final old = _old;
    final live = store.data.meds[old?.id];
    final med = Medication(
      id: old?.id ?? (_id ??= '${now.microsecondsSinceEpoch}'),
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
      paused: live?.paused ?? old?.paused ?? false,
      scheduleFrom: now,
      stock: !_tracks ? null : parseAmount(_stock.text),
      refillAt: parseAmount(_refillAt.text) ?? 7,
      hoursBetween: _hours == 0 ? null : _hours,
      maxPerDay: _most == 0 ? null : _most,
      photo: _photoRemoved ? '' : live?.photo ?? '',
    );
    final changed =
        old == null ||
        old.frequency != med.frequency ||
        // Only what this frequency uses: a change marks today's open doses as
        // missed, so it must be a real one.
        switch (med.frequency) {
          Frequency.asNeeded => false,
          Frequency.daily => false,
          Frequency.weekdays => !setEquals(old.weekdays, med.weekdays),
          Frequency.interval => old.intervalDays != med.intervalDays,
          Frequency.cycle =>
            old.cycleOn != med.cycleOn || old.cycleOff != med.cycleOff,
        } ||
        med.frequency != Frequency.asNeeded &&
            (!listEquals(old.times, med.times) ||
                old.startDate != med.startDate ||
                old.endDate != med.endDate);
    return (med, changed);
  }

  Widget _photo(Store store) {
    final saved = _photoRemoved ? '' : _old?.photo ?? '';
    final has = _newPhoto != null || store.photos.file(saved) != null;
    return Section(
      children: [
        ListTile(
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 16,
            vertical: 4,
          ),
          leading: has
              ? MedIcon(
                  color: _color,
                  form: _type,
                  size: 56,
                  photo: saved,
                  image: _newPhoto == null ? null : MemoryImage(_newPhoto!),
                )
              : const Icon(Icons.add_a_photo_outlined),
          title: Text(has ? 'Change or remove photo' : 'Add a photo'),
          subtitle: const Text('Helps you check you have the right one'),
          onTap: () async {
            final choice = await choosePhoto(context, hasPhoto: has);
            if (choice == null || !mounted) return;
            setState(() {
              _newPhoto = choice.bytes;
              _photoRemoved = choice.bytes == null;
            });
          },
        ),
      ],
    );
  }

  Future<void> _pickTime([int? replacing]) async {
    final base = replacing ?? 12 * 60;
    final t = await pickWheel(
      context,
      title: 'Reminder time',
      initial: DateTime(2024, 1, 1, base ~/ 60, base % 60),
    );
    if (t == null || !mounted) return;
    setState(() {
      _times = {
        ..._times.where((x) => x != replacing),
        t.hour * 60 + t.minute,
      }.toList()..sort();
    });
  }

  Future<DateTime?> _pickDate(DateTime initial, DateTime first) {
    final today = dayOf(StoreScope.of(context).now);
    final last = initial.isAfter(today) ? initial : today;
    return showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: first.isAfter(initial) ? initial : first,
      lastDate: DateTime(last.year + 5, 12, 31),
    );
  }

  Future<void> _pickStart() async {
    // The past is allowed: a cycle may be halfway through its current pack.
    final d = await _pickDate(
      _start!,
      addDays(dayOf(StoreScope.of(context).now), -365),
    );
    if (d == null || !mounted) return;
    setState(() {
      _start = d;
      if (_end != null && _end!.isBefore(d)) _end = d;
    });
  }

  Future<void> _pickEnd() async {
    final today = dayOf(StoreScope.of(context).now);
    final d = await _pickDate(
      _end ?? (_start!.isAfter(today) ? _start! : today),
      _start!,
    );
    if (d != null && mounted) setState(() => _end = d);
  }

  Widget _field(
    TextEditingController c,
    String label, {
    String? hint,
    String? suffix,
    bool number = false,
    bool positive = false,
    bool autocorrect = true,
    Key? key,
    FormFieldValidator<String>? validator,
  }) => TextFormField(
    key: key,
    controller: c,
    autocorrect: autocorrect,
    // The iOS number keyboard has no key that closes it.
    onTapOutside: (_) => FocusManager.instance.primaryFocus?.unfocus(),
    textCapitalization: number
        ? TextCapitalization.none
        : TextCapitalization.sentences,
    keyboardType: number
        ? const TextInputType.numberWithOptions(decimal: true)
        : null,
    decoration: InputDecoration(
      label: Text(
        label,
        textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.5),
      ),
      hintText: hint,
      suffixText: suffix,
    ),
    validator:
        validator ??
        (number
            ? (v) {
                final n = parseAmount(v ?? '');
                return n == null || positive && n == 0
                    ? 'Enter a number${positive ? ' above 0' : ''}'
                    : null;
              }
            : null),
  );

  Widget _stepper(
    String label,
    int value,
    int min,
    int max,
    ValueChanged<int> set, [
    String unit = 'day',
  ]) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 4, 4, 4),
    child: Row(
      children: [
        Expanded(child: Text(label)),
        IconButton(
          tooltip: 'Fewer ${unit}s',
          icon: const Icon(Icons.remove),
          onPressed: value > min ? () => setState(() => set(value - 1)) : null,
        ),
        Text(
          value == 0 ? 'No limit' : '$value ${value == 1 ? unit : '${unit}s'}',
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
        IconButton(
          tooltip: 'More ${unit}s',
          icon: const Icon(Icons.add),
          onPressed: value < max ? () => setState(() => set(value + 1)) : null,
        ),
      ],
    ),
  );

  Widget _weekday(int d) {
    final c = Theme.of(context).colorScheme;
    final on = _weekdays.contains(d);
    // At least one day stays selected.
    void toggle() => setState(() {
      if (!on) {
        _weekdays.add(d);
      } else if (_weekdays.length > 1) {
        _weekdays.remove(d);
      }
    });
    final date = DateTime(2024, 1, d);
    return Semantics(
      button: true,
      selected: on,
      label: DateFormat.EEEE().format(date),
      excludeSemantics: true,
      onTap: toggle,
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: toggle,
        child: Container(
          height: 44,
          margin: const EdgeInsets.symmetric(horizontal: 2),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: on ? c.primary : c.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Text(
            DateFormat.E().format(date),
            textScaler: MediaQuery.textScalerOf(context)
                .clamp(maxScaleFactor: 1.15),
            style: TextStyle(
              color: on ? c.onPrimary : c.onSurface,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ),
    );
  }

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
                key: _nameKey,
                autocorrect: false,
                validator: (v) =>
                    (v ?? '').trim().isEmpty ? 'Enter a name' : null,
              ),
              gap,
              _field(
                _strength,
                'Strength (optional)',
                hint: '500 mg',
                autocorrect: false,
              ),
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
              LayoutBuilder(
                builder: (context, box) => Wrap(
                  children: [
                    for (var i = 0; i < medColors.length; i++)
                      SizedBox(
                        // One row, or two of four where that gets too tight.
                        width: box.maxWidth / (box.maxWidth < 8 * 44 ? 4 : 8),
                        child: IconButton(
                          tooltip: medColorNames[i],
                          isSelected: _color == i,
                          onPressed: () => setState(() => _color = i),
                          icon: Icon(
                            _color == i ? Icons.check_circle : Icons.circle,
                            color: medColor(context, i),
                            size: 30,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              if (StoreScope.of(context).photos.available)
                _photo(StoreScope.of(context)),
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
                            useCupertinoCheckmarkStyle: true,
                            controlAffinity: ListTileControlAffinity.trailing,
                            title: Text(label),
                          ),
                      ],
                    ),
                  ),
                  if (_frequency == Frequency.weekdays)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(8, 10, 8, 10),
                      child: Row(
                        children: [
                          for (var d = 1; d <= 7; d++)
                            Expanded(child: _weekday(d)),
                        ],
                      ),
                    ),
                  if (_frequency == Frequency.interval)
                    _stepper(
                      'Repeat every',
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
              if (!scheduled)
                Section(
                  title: 'Limits (optional)',
                  footer:
                      'Use the ones on the label or from your doctor or '
                      'pharmacist. You get a warning before logging a dose '
                      'that goes over them.',
                  children: [
                    _stepper(
                      'Wait between doses',
                      _hours,
                      0,
                      72,
                      (v) => _hours = v,
                      'hour',
                    ),
                    _stepper(
                      'Most in 24 hours',
                      _most,
                      0,
                      24,
                      (v) => _most = v,
                      'dose',
                    ),
                  ],
                ),
              if (scheduled) ...[
                Section(
                  title: 'Times',
                  children: [
                    for (final t in _times)
                      ListTile(
                        leading: const Icon(Icons.schedule),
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
                    ValueRow(
                      'First day',
                      DateFormat.yMMMd().format(_start!),
                      onTap: _pickStart,
                    ),
                    ValueRow(
                      'Last day',
                      _end == null
                          ? 'No end date'
                          : DateFormat.yMMMd().format(_end!),
                      onTap: _pickEnd,
                      action: _end == null
                          ? null
                          : IconButton(
                              tooltip: 'Remove last day',
                              icon: const Icon(Icons.close),
                              onPressed: () => setState(() => _end = null),
                            ),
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
                  'Amount left now',
                  suffix: _type.units,
                  number: true,
                ),
                gap,
                _field(
                  _refillAt,
                  'Refill alert at',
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
