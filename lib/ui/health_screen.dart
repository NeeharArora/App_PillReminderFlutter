import 'dart:math';

import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../health.dart';
import '../models.dart';
import 'common.dart';
import 'med_form_screen.dart' show parseAmount;
import 'trend_chart.dart';

void _open(BuildContext context, Widget page, {bool dialog = false}) =>
    Navigator.push(
      context,
      MaterialPageRoute<void>(fullscreenDialog: dialog, builder: (_) => page),
    );

String _whenText(BuildContext context, DateTime at) =>
    '${dayText(at, StoreScope.of(context).now)} at ${timeText(context, at)}';

/// The way in from the History tab.
class HealthLink extends StatelessWidget {
  const HealthLink({super.key});

  @override
  Widget build(BuildContext context) => Section(
    children: [
      ListTile(
        leading: const Icon(Icons.monitor_heart_outlined),
        title: const Text('Health log'),
        subtitle: const Text('Blood pressure, weight, symptoms and more'),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => _open(context, const HealthScreen()),
      ),
    ],
  );
}

class HealthScreen extends StatelessWidget {
  const HealthScreen({super.key});

  static IconData _icon(HealthKind kind) => switch (kind) {
    HealthKind.bloodPressure => Icons.monitor_heart_outlined,
    HealthKind.bloodSugar => Icons.water_drop_outlined,
    HealthKind.weight => Icons.monitor_weight_outlined,
    HealthKind.temperature => Icons.thermostat,
    HealthKind.pulse => Icons.favorite_border,
    HealthKind.symptom => Icons.mood,
  };

  @override
  Widget build(BuildContext context) {
    final data = StoreScope.of(context).data;
    return Scaffold(
      appBar: AppBar(title: const Text('Health log')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 40),
        children: [
          Section(
            footer:
                'The app keeps your readings and does not judge them. '
                'Ask your doctor what they mean for you.',
            children: [
              for (final kind in HealthKind.values)
                ListTile(
                  leading: Icon(_icon(kind)),
                  title: Text(
                    kind.label,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  subtitle: Text(switch (data.readingsOf(kind).firstOrNull) {
                    null => 'Nothing yet',
                    final r => '${r.text}\n${_whenText(context, r.at)}',
                  }),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => _open(context, HealthKindScreen(kind)),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// The trend and all readings of one kind.
class HealthKindScreen extends StatelessWidget {
  const HealthKindScreen(this.kind, {super.key});
  final HealthKind kind;

  @override
  Widget build(BuildContext context) {
    final readings = StoreScope.of(context).data.readingsOf(kind);
    final months = <DateTime, List<HealthReading>>{};
    for (final r in readings) {
      (months[DateTime(r.at.year, r.at.month)] ??= []).add(r);
    }
    final blocks = months.entries.toList();
    final charted = readings.length > 1;
    return Scaffold(
      appBar: AppBar(title: Text(kind.label)),
      bottomNavigationBar: SafeArea(
        minimum: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        child: FilledButton(
          onPressed: () => _open(context, HealthForm(kind, null), dialog: true),
          child: Text(
            kind == HealthKind.symptom ? 'Add symptom or mood' : 'Add reading',
          ),
        ),
      ),
      body: readings.isEmpty
          ? const Center(child: Text('Nothing yet'))
          // Built a month at a time: there may be years of them.
          : ListView.builder(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
              itemCount: blocks.length + (charted ? 1 : 0),
              itemBuilder: (context, i) {
                if (charted && i == 0) return _Trend(kind, readings);
                final MapEntry(key: month, value: list) =
                    blocks[i - (charted ? 1 : 0)];
                return Section(
                  title: DateFormat.yMMMM().format(month),
                  children: [
                    for (final r in list)
                      ListTile(
                        title: Text(
                          r.text,
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        subtitle: Text(
                          [
                            _whenText(context, r.at),
                            if (r.note.isNotEmpty) r.note,
                          ].join('\n'),
                        ),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () =>
                            _open(context, HealthForm(kind, r), dialog: true),
                      ),
                  ],
                );
              },
            ),
    );
  }
}

class _Trend extends StatelessWidget {
  const _Trend(this.kind, this.readings);
  final HealthKind kind;

  /// Newest first.
  final List<HealthReading> readings;

  /// As many points as can be told apart on a small phone.
  static const _most = 30;

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final shown = readings.take(_most).toList().reversed.toList();
    final first = shown.first.at, last = shown.last.at;
    final symptom = kind == HealthKind.symptom;
    final pressure = kind == HealthKind.bloodPressure;
    // Readings in another unit are converted, for the chart only.
    final unit = store.data.settings.healthUnits[kind] ?? readings.first.unit;
    final series = [
      [for (final r in shown) r.unit?.convert(r.value, unit!) ?? r.value],
      if (pressure) [for (final r in shown) r.lower!],
    ];
    String end(DateTime t) => dayOf(first) == dayOf(last)
        ? timeText(context, t)
        : first.year == store.now.year
        ? DateFormat.MMMd().format(t)
        : DateFormat.yMMMd().format(t);
    String range(List<double> values) {
      String round(double n) => formatNumber((n * 10).roundToDouble() / 10);
      final low = round(values.reduce(min)), high = round(values.reduce(max));
      return low == high ? 'always $low' : '$low to $high';
    }

    final count = readings.length > _most
        ? 'Last $_most entries'
        : '${shown.length} entries';
    final ranges = pressure
        ? 'Upper number: ${range(series[0])}\n'
              'Lower number: ${range(series[1])}'
        : symptom
        ? 'From 1, not bad, to 5, very bad'
        : 'Range: ${range(series[0])}';
    final t = Theme.of(context);
    final small = t.textTheme.bodyMedium;
    return Padding(
      padding: const EdgeInsets.only(bottom: 24),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                [count, ?unit?.label].join(', '),
                style: t.textTheme.titleSmall,
              ),
              if (pressure)
                Wrap(
                  spacing: 16,
                  children: [
                    for (final (icon, label) in const [
                      (Icons.circle, 'Upper'),
                      (Icons.circle_outlined, 'Lower'),
                    ])
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(icon, size: 12, color: t.colorScheme.primary),
                          const SizedBox(width: 6),
                          Text(label, style: small),
                        ],
                      ),
                  ],
                ),
              const SizedBox(height: 12),
              TrendChart(
                times: [for (final r in shown) r.at],
                series: series,
                ends: (end(first), end(last)),
                ticks: symptom ? const [1, 2, 3, 4, 5] : null,
                // One day's headache doesn't lead to the next day's mood.
                joined: !symptom,
                summary:
                    'Chart of ${shown.length} entries '
                    'from ${end(first)} to ${end(last)}',
              ),
              const SizedBox(height: 12),
              Text(ranges, style: small),
            ],
          ),
        ),
      ),
    );
  }
}

class HealthForm extends StatefulWidget {
  const HealthForm(this.kind, this.old, {super.key});
  final HealthKind kind;
  final HealthReading? old;
  @override
  State<HealthForm> createState() => _HealthFormState();
}

class _HealthFormState extends State<HealthForm> {
  static String _number(double? n) => n == null ? '' : formatNumber(n);

  late final _value = TextEditingController(text: _number(widget.old?.value));
  late final _lower = TextEditingController(text: _number(widget.old?.lower));
  late final _pulse = TextEditingController(text: _number(widget.old?.pulse));
  late final _symptom = TextEditingController(text: widget.old?.symptom);
  late final _note = TextEditingController(text: widget.old?.note);
  late int? _rating = widget.old?.value.toInt();

  /// Null means now, also when the form stays open for a while.
  late DateTime? _at = widget.old?.at;
  HealthUnit? _unit;
  final _scroll = ScrollController();
  bool _checked = false;
  bool _saving = false;

  /// Set once, so trying again after a failed save can't add it twice.
  late final int _id =
      widget.old?.id ?? StoreScope.of(context).data.nextReadingId;

  bool get _isSymptom => widget.kind == HealthKind.symptom;
  bool get _isPressure => widget.kind == HealthKind.bloodPressure;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _unit ??=
        widget.old?.unit ??
        StoreScope.of(context).data.settings.healthUnits[widget.kind] ??
        widget.kind.defaultUnit(
          View.of(context).platformDispatcher.locale.countryCode,
        );
  }

  @override
  void dispose() {
    for (final c in [_value, _lower, _pulse, _symptom, _note]) {
      c.dispose();
    }
    _scroll.dispose();
    super.dispose();
  }

  static double? _parse(TextEditingController c) {
    final n = parseAmount(c.text);
    return n == 0 ? null : n;
  }

  String? _numberError(TextEditingController c, {bool optional = false}) =>
      !_checked || _parse(c) != null || optional && c.text.trim().isEmpty
      ? null
      : 'Enter a number';

  /// Null until everything needed is filled in.
  HealthReading? get _result {
    final value = _isSymptom ? _rating?.toDouble() : _parse(_value);
    final lower = _isPressure ? _parse(_lower) : null;
    final pulse = _isPressure ? _parse(_pulse) : null;
    if (value == null ||
        _isPressure && lower == null ||
        _pulse.text.trim().isNotEmpty && pulse == null ||
        _isSymptom && _symptom.text.trim().isEmpty) {
      return null;
    }
    return HealthReading(
      id: _id,
      kind: widget.kind,
      at: _at ?? StoreScope.of(context).now,
      value: value,
      unit: _unit,
      lower: lower,
      pulse: pulse,
      symptom: _symptom.text.trim(),
      note: _note.text.trim(),
    );
  }

  Future<void> _save() async {
    if (_saving) return;
    final store = StoreScope.of(context);
    final reading = _result;
    if (reading == null) {
      setState(() => _checked = true);
      // The fields with something missing are at the top.
      _scroll.jumpTo(0);
      return;
    }
    final typos = reading.possibleTypos;
    if (typos.isNotEmpty) {
      final yes = await confirm(
        context,
        title: 'Did you mean this?',
        message:
            '${typos.join('\n')}\n\n'
            'This only checks for typing mistakes.',
        action: 'Save anyway',
      );
      if (!yes || !mounted) return;
    }
    setState(() => _saving = true);
    try {
      await store.saveReading(reading);
      if (mounted) Navigator.pop(context);
    } catch (_) {
      if (!mounted) return;
      setState(() => _saving = false);
      showMessage(context, 'Could not save. Please try again.');
    }
  }

  Future<void> _delete() async {
    final yes = await confirm(
      context,
      title: 'Delete this entry?',
      message: widget.old!.text,
      action: 'Delete',
    );
    if (!yes || !mounted) return;
    final store = StoreScope.of(context);
    Navigator.pop(context);
    await store.deleteReading(_id);
  }

  void _setAt(DateTime at) {
    final now = StoreScope.of(context).now;
    // Moving yesterday evening's time to today must not land in the future.
    setState(() => _at = at.isAfter(now) ? now : at);
  }

  Future<void> _pickDay() async {
    final today = dayOf(StoreScope.of(context).now);
    final at = _at ?? StoreScope.of(context).now;
    final d = await showDatePicker(
      context: context,
      initialDate: at,
      firstDate: DateTime(min(at.year, today.year - 10)),
      // After flying west an entry can be ahead of the clock.
      lastDate: at.isAfter(today) ? at : today,
    );
    if (d == null || !mounted) return;
    _setAt(DateTime(d.year, d.month, d.day, at.hour, at.minute));
  }

  Future<void> _pickTime() async {
    final now = StoreScope.of(context).now;
    final at = _at ?? now;
    final t = await pickWheel(
      context,
      title: 'Time',
      initial: at,
      max: dayOf(at) == dayOf(now) ? now : null,
    );
    if (t == null || !mounted) return;
    _setAt(DateTime(at.year, at.month, at.day, t.hour, t.minute));
  }

  Widget _field(
    TextEditingController c,
    String label, {
    String? error,
    bool number = false,
    bool whole = false,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: TextField(
      controller: c,
      textCapitalization: TextCapitalization.sentences,
      keyboardType: number
          ? TextInputType.numberWithOptions(decimal: !whole)
          : null,
      inputFormatters: [
        if (number) ...[
          FilteringTextInputFormatter.allow(
            RegExp(whole ? '[0-9]' : '[0-9.,]'),
          ),
          LengthLimitingTextInputFormatter(6),
        ],
      ],
      minLines: 1,
      maxLines: c == _note ? 4 : 1,
      onTapOutside: (_) => FocusManager.instance.primaryFocus?.unfocus(),
      onChanged: (_) {
        if (_checked) setState(() {});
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

  List<Widget> _symptomFields() {
    final t = Theme.of(context);
    return [
      _field(
        _symptom,
        'What do you feel?',
        error: _checked && _symptom.text.trim().isEmpty
            ? 'Enter a few words'
            : null,
      ),
      const SizedBox(height: 4),
      Text('How bad is it?', style: t.textTheme.titleSmall),
      if (_checked && _rating == null)
        Text(
          'Choose one',
          style: TextStyle(color: statusColor(context, DoseStatus.missed)),
        ),
      const SizedBox(height: 4),
      Wrap(
        spacing: 8,
        children: [
          for (final (i, name) in ratingNames.indexed)
            ChoiceChip(
              label: Text('${i + 1}  $name'),
              selected: _rating == i + 1,
              onSelected: (_) => setState(() => _rating = i + 1),
            ),
        ],
      ),
      const SizedBox(height: 12),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final kind = widget.kind;
    final now = StoreScope.of(context).now;
    final at = _at ?? now;
    final danger = statusColor(context, DoseStatus.missed);
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          tooltip: 'Close',
          icon: const Icon(Icons.close),
          onPressed: () => Navigator.pop(context),
        ),
        title: Text(kind.label),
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
        controller: _scroll,
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          if (_isSymptom)
            ..._symptomFields()
          else
            _field(
              _value,
              _isPressure ? 'Upper number' : '${kind.label}, ${_unit!.label}',
              number: true,
              whole: _isPressure || kind == HealthKind.pulse,
              error: _numberError(_value),
            ),
          if (_isPressure) ...[
            _field(
              _lower,
              'Lower number',
              number: true,
              whole: true,
              error: _numberError(_lower),
            ),
            _field(
              _pulse,
              'Pulse (optional)',
              number: true,
              whole: true,
              error: _numberError(_pulse, optional: true),
            ),
          ],
          _field(_note, 'Note (optional)'),
          const SizedBox(height: 12),
          Section(
            children: [
              if (kind.units.length > 1)
                ListTile(
                  title: const Text('Unit'),
                  trailing: DropdownButton<HealthUnit>(
                    value: _unit,
                    underline: const SizedBox(),
                    items: [
                      for (final u in kind.units)
                        DropdownMenuItem(value: u, child: Text(u.label)),
                    ],
                    onChanged: (u) => setState(() => _unit = u),
                  ),
                ),
              ValueRow('Day', dayText(at, now), onTap: _pickDay),
              ValueRow('Time', timeText(context, at), onTap: _pickTime),
            ],
          ),
          if (widget.old != null)
            Section(
              children: [
                ListTile(
                  leading: const Icon(Icons.delete_outline),
                  textColor: danger,
                  iconColor: danger,
                  title: const Text('Delete entry'),
                  onTap: _delete,
                ),
              ],
            ),
        ],
      ),
    );
  }
}
