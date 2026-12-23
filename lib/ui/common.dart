import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../models.dart';
import '../store.dart';

/// Gives every screen the store and rebuilds it on change.
class StoreScope extends InheritedNotifier<Store> {
  const StoreScope({super.key, required Store store, required super.child})
    : super(notifier: store);

  static Store of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<StoreScope>()!.notifier!;
}

const medColors = [
  Color(0xFF3557D6),
  Color(0xFFE0574F),
  Color(0xFFE39A1F),
  Color(0xFF2E9D6A),
  Color(0xFF8A56C9),
  Color(0xFF1C94A8),
  Color(0xFFD0568F),
  Color(0xFF6B7280),
];
const medColorNames = [
  'Blue',
  'Red',
  'Amber',
  'Green',
  'Purple',
  'Teal',
  'Pink',
  'Grey',
];

ThemeData buildTheme(Brightness brightness) {
  final dark = brightness == Brightness.dark;
  final scheme =
      ColorScheme.fromSeed(
        seedColor: const Color(0xFF3557D6),
        brightness: brightness,
      ).copyWith(
        primary: dark ? const Color(0xFFA9B9FF) : const Color(0xFF3050CC),
        surface: dark ? const Color(0xFF101218) : const Color(0xFFF3F4F9),
        surfaceContainerLow: dark ? const Color(0xFF1B1E27) : Colors.white,
        surfaceContainer: dark ? const Color(0xFF1B1E27) : Colors.white,
      );
  return ThemeData(
    colorScheme: scheme,
    scaffoldBackgroundColor: scheme.surface,
    appBarTheme: AppBarTheme(
      backgroundColor: scheme.surface,
      scrolledUnderElevation: 0,
      centerTitle: true,
    ),
    cardTheme: CardThemeData(
      elevation: 0,
      margin: EdgeInsets.zero,
      color: scheme.surfaceContainerLow,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: scheme.surfaceContainerLow,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide.none,
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(48, 48),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    ),
    dividerTheme: DividerThemeData(
      color: scheme.outlineVariant.withValues(alpha: .5),
      space: 1,
      thickness: 1,
    ),
  );
}

Color statusColor(BuildContext context, DoseStatus status) {
  final dark = Theme.of(context).brightness == Brightness.dark;
  return switch (status) {
    DoseStatus.taken =>
      dark ? const Color(0xFF6BD3A0) : const Color(0xFF1F7D52),
    DoseStatus.missed =>
      dark ? const Color(0xFFFF9C94) : const Color(0xFFB83A32),
    DoseStatus.skipped => Theme.of(context).colorScheme.onSurfaceVariant,
  };
}

String timeText(BuildContext context, DateTime t) =>
    TimeOfDay.fromDateTime(t).format(context);
String minutesText(BuildContext context, int minutes) =>
    TimeOfDay(hour: minutes ~/ 60, minute: minutes % 60).format(context);

String dayText(DateTime day, DateTime now) =>
    switch (daysBetween(dayOf(now), day)) {
      0 => 'Today',
      -1 => 'Yesterday',
      1 => 'Tomorrow',
      _ => DateFormat('EEEE, MMM d').format(day),
    };

String scheduleText(BuildContext context, Medication m) {
  if (m.frequency == Frequency.asNeeded) return 'As needed';
  final days = switch (m.frequency) {
    Frequency.weekdays =>
      (m.weekdays.toList()..sort())
          .map((d) => DateFormat.E().format(DateTime(2024, 1, d)))
          .join(', '),
    Frequency.interval => 'Every ${m.intervalDays} days',
    Frequency.cycle => '${m.cycleOn} days on, ${m.cycleOff} off',
    _ => 'Every day',
  };
  return '$days · ${m.times.map((t) => minutesText(context, t)).join(', ')}';
}

class MedIcon extends StatelessWidget {
  const MedIcon({super.key, required this.color, this.form, this.size = 40});
  final int color;
  final MedForm? form;
  final double size;

  @override
  Widget build(BuildContext context) {
    final c = medColors[color % medColors.length];
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: c.withValues(alpha: .16),
        borderRadius: BorderRadius.circular(size * .3),
      ),
      child: Icon(
        switch (form) {
          MedForm.liquid => Icons.local_drink_outlined,
          MedForm.injection => Icons.vaccines_outlined,
          MedForm.drops => Icons.water_drop_outlined,
          MedForm.inhaler => Icons.air,
          MedForm.cream => Icons.clean_hands_outlined,
          MedForm.other => Icons.medical_services_outlined,
          _ => Icons.medication_outlined,
        },
        color: c,
        size: size * .58,
      ),
    );
  }
}

/// A titled block of rows on one card.
class Section extends StatelessWidget {
  const Section({super.key, this.title, required this.children, this.footer});
  final String? title;
  final String? footer;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (title != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
              child: Semantics(
                header: true,
                child: Text(
                  title!,
                  style: t.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          Card(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (i, child) in children.indexed) ...[
                  if (i > 0) const Divider(indent: 16),
                  child,
                ],
              ],
            ),
          ),
          if (footer != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
              child: Text(
                footer!,
                style: t.textTheme.bodySmall?.copyWith(
                  color: t.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Large left-aligned title, as on iOS tab screens.
class PageTitle extends StatelessWidget {
  const PageTitle(this.text, {super.key, this.trailing});
  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 12, 0, 16),
    child: Row(
      children: [
        Expanded(
          child: Semantics(
            header: true,
            child: Text(
              text,
              style: Theme.of(context).textTheme.headlineMedium
                  ?.copyWith(fontWeight: FontWeight.w700),
            ),
          ),
        ),
        ?trailing,
      ],
    ),
  );
}

Future<T?> showSheet<T>(BuildContext context, WidgetBuilder builder) =>
    showModalBottomSheet<T>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      builder: (context) => SafeArea(
        child: Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.viewInsetsOf(context).bottom,
          ),
          child: SingleChildScrollView(child: builder(context)),
        ),
      ),
    );

/// The iOS wheel. Returns null when dismissed.
Future<DateTime?> pickWheel(
  BuildContext context, {
  required DateTime initial,
  required String title,
  bool withDate = false,
  DateTime? max,
}) {
  var value = initial;
  return showSheet<DateTime>(
    context,
    (context) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(title, style: Theme.of(context).textTheme.titleMedium),
          SizedBox(
            height: 200,
            child: CupertinoTheme(
              data: CupertinoThemeData(
                brightness: Theme.of(context).brightness,
              ),
              child: CupertinoDatePicker(
                mode: withDate
                    ? CupertinoDatePickerMode.dateAndTime
                    : CupertinoDatePickerMode.time,
                initialDateTime: initial,
                maximumDate: max,
                use24hFormat: MediaQuery.alwaysUse24HourFormatOf(context),
                onDateTimeChanged: (v) => value = v,
              ),
            ),
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: () => Navigator.pop(context, value),
              child: const Text('Set time'),
            ),
          ),
        ],
      ),
    ),
  );
}

Future<bool> confirm(
  BuildContext context, {
  required String title,
  required String message,
  required String action,
}) async =>
    await showCupertinoDialog<bool>(
      context: context,
      builder: (context) => CupertinoAlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          CupertinoDialogAction(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          CupertinoDialogAction(
            isDestructiveAction: true,
            onPressed: () => Navigator.pop(context, true),
            child: Text(action),
          ),
        ],
      ),
    ) ??
    false;
