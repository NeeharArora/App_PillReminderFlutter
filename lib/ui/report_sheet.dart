import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../health.dart';
import '../report.dart';
import 'common.dart';

/// Chooses what to print for a doctor, then shares it as a PDF.
class ReportSheet extends StatefulWidget {
  const ReportSheet({super.key});
  @override
  State<ReportSheet> createState() => _ReportSheetState();
}

class _ReportSheetState extends State<ReportSheet> {
  final _name = TextEditingController();
  final _born = TextEditingController();
  bool _card = false;
  int _days = 30;
  bool _busy = false;
  bool _failed = false;

  @override
  void dispose() {
    _name.dispose();
    _born.dispose();
    super.dispose();
  }

  Future<void> _share(BuildContext button) async {
    final store = StoreScope.of(context);
    final now = store.now;
    final origin = shareOrigin(button);
    final use24Hour = MediaQuery.alwaysUse24HourFormatOf(context);
    // The phone's own country: the app itself is only in US English.
    final country = View.of(context).platformDispatcher.locale.countryCode;
    final kind = _card ? 'card' : 'report';
    final name = 'medication-$kind-${DateFormat('yyyy-MM-dd').format(now)}.pdf';
    setState(() {
      _busy = true;
      _failed = false;
    });
    try {
      final report = Report(
        data: store.data,
        now: now,
        regular: await rootBundle.load('assets/fonts/FiraSans-Regular.ttf'),
        bold: await rootBundle.load('assets/fonts/FiraSans-Bold.ttf'),
        days: _card ? null : _days,
        patient: _name.text,
        born: _born.text,
        use24Hour: use24Hour,
        letterPaper: usesLetterPaper(country),
        sections: [
          for (final kind in HealthKind.values)
            if (store.data.readingsOf(kind) case final readings
                when readings.isNotEmpty)
              (
                title: kind.label,
                rows: [
                  for (final r in readings)
                    (r.at, r.note.isEmpty ? r.text : '${r.text}. ${r.note}'),
                ],
              ),
        ],
      );
      // In the background: months of doses take long enough to freeze a phone.
      final bytes = await compute(buildReport, report);
      // Closed while it was being made.
      if (!mounted) return;
      final result = await SharePlus.instance.share(
        ShareParams(
          files: [
            XFile.fromData(bytes, mimeType: 'application/pdf', name: name),
          ],
          fileNameOverrides: [name],
          sharePositionOrigin: origin,
        ),
      );
      if (mounted && result.status == ShareResultStatus.success) {
        Navigator.pop(context);
        return;
      }
    } catch (_) {
      _failed = true;
    }
    if (mounted) setState(() => _busy = false);
  }

  Widget _field(
    TextEditingController c,
    String label,
    TextCapitalization capitals,
  ) => TextField(
    controller: c,
    autocorrect: false,
    textCapitalization: capitals,
    onTapOutside: (_) => FocusManager.instance.primaryFocus?.unfocus(),
    decoration: InputDecoration(
      label: Text(
        label,
        textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.5),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            'Print or share',
            textAlign: TextAlign.center,
            style: t.textTheme.titleMedium,
          ),
          const SizedBox(height: 16),
          Section(
            children: [
              RadioGroup<bool>(
                groupValue: _card,
                onChanged: (v) => setState(() => _card = v!),
                child: Column(
                  children: [
                    for (final (card, title, about) in const [
                      (
                        false,
                        'Report for your doctor',
                        'Your medications, doses taken and missed, and health readings',
                      ),
                      (
                        true,
                        'Medication card',
                        'Only your medications, on one page for a wallet or '
                            'an emergency',
                      ),
                    ])
                      RadioListTile<bool>.adaptive(
                        value: card,
                        useCupertinoCheckmarkStyle: true,
                        controlAffinity: ListTileControlAffinity.trailing,
                        title: Text(title),
                        subtitle: Text(about),
                      ),
                  ],
                ),
              ),
              if (!_card)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('How far back'),
                      Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        children: [
                          for (final n in const [7, 30, 90])
                            ChoiceChip(
                              label: Text('$n days'),
                              selected: _days == n,
                              onSelected: (_) => setState(() => _days = n),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
            ],
          ),
          _field(_name, 'Name (optional)', TextCapitalization.words),
          const SizedBox(height: 12),
          _field(
            _born,
            'Date of birth (optional)',
            TextCapitalization.sentences,
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 8, 4, 16),
            child: Text(
              'Printed at the top. The app does not keep them.',
              style: t.textTheme.bodySmall?.copyWith(
                color: t.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          if (_failed)
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 0, 4, 16),
              child: Semantics(
                liveRegion: true,
                child: Text(
                  'Could not make the PDF. Please try again.',
                  style: TextStyle(color: t.colorScheme.error),
                ),
              ),
            ),
          Builder(
            builder: (button) => FilledButton(
              onPressed: _busy ? null : () => _share(button),
              child: Text(_busy ? 'Making the PDF…' : 'Share'),
            ),
          ),
        ],
      ),
    );
  }
}
