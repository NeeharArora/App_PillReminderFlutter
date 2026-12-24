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

/// The medication colour, shifted so it stays visible on light and dark.
Color medColor(BuildContext context, int color) {
  final dark = Theme.of(context).brightness == Brightness.dark;
  return Color.lerp(
    medColors[color % medColors.length],
    dark ? Colors.white : Colors.black,
    dark ? .35 : .22,
  )!;
}

/// Text large enough that side-by-side layouts have to stack.
bool largeText(BuildContext context) =>
    MediaQuery.textScalerOf(context).scale(10) > 14;

/// Asks for permission, and falls back to the Settings app when iOS no longer
/// shows its prompt.
Future<void> turnOnReminders(Store store) async {
  await store.enableReminders();
  if (store.remindersAllowed == false) await store.openReminderSettings();
}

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
  final theme = ThemeData(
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
      // Underline, not outline: it keeps the floating label inside the fill.
      border: UnderlineInputBorder(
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
  return theme.copyWith(
    listTileTheme: ListTileThemeData(
      leadingAndTrailingTextStyle: theme.textTheme.bodyLarge?.copyWith(
        color: scheme.onSurfaceVariant,
      ),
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
      _ when day.year != now.year => DateFormat.yMMMEd().format(day),
      _ => DateFormat('EEEE, MMM d').format(day),
    };

/// "today", "tomorrow", "Friday, Mar 20", for use inside a sentence.
String dayInText(DateTime day, DateTime now) {
  final s = dayText(day, now);
  return daysBetween(dayOf(now), day).abs() <= 1 ? s.toLowerCase() : s;
}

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
  const MedIcon({
    super.key,
    required this.color,
    this.form,
    this.size = 40,
    this.photo,
    this.image,
  });
  final int color;
  final MedForm? form;
  final double size;

  /// The medication's photo, shown in place of the icon if it is there.
  final String? photo;

  /// A photo that is not saved yet.
  final ImageProvider? image;

  @override
  Widget build(BuildContext context) {
    final c = medColor(context, color);
    final file = StoreScope.of(context).photos.file(photo ?? '');
    final image = this.image ?? (file == null ? null : FileImage(file));
    final icon = Center(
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
    final radius = BorderRadius.circular(size * .3);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: c.withValues(alpha: .16),
        borderRadius: radius,
      ),
      foregroundDecoration: image == null
          ? null
          : BoxDecoration(
              border: Border.all(color: c, width: 2),
              borderRadius: radius,
            ),
      child: image == null
          ? icon
          : ClipRRect(
              borderRadius: radius,
              child: Image(
                // Decoded small: a list shows many of them. Twice the size
                // leaves enough for the short side of a wide photo.
                image: ResizeImage(
                  image,
                  width: (size * 2 * MediaQuery.devicePixelRatioOf(context))
                      .round(),
                ),
                fit: BoxFit.cover,
                excludeFromSemantics: true,
                errorBuilder: (_, _, _) => icon,
              ),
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

/// A label and its value. The value moves below the label at large text sizes.
class ValueRow extends StatelessWidget {
  const ValueRow(this.label, this.value, {super.key, this.onTap, this.action});
  final String label;
  final String value;
  final VoidCallback? onTap;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final stacked = largeText(context);
    return ListTile(
      title: Text(label),
      subtitle: stacked ? Text(value) : null,
      trailing: stacked
          ? action
          : action == null
          ? Text(value)
          : Row(
              mainAxisSize: MainAxisSize.min,
              children: [Text(value), action!],
            ),
      onTap: onTap,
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
              // Already large. Any bigger breaks "Medications" in two.
              textScaler: MediaQuery.textScalerOf(context)
                  .clamp(maxScaleFactor: 1.4),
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
  // The picker asserts when it starts outside its own range.
  final start = max != null && initial.isAfter(max) ? max : initial;
  var value = start;
  return showSheet<DateTime>(
    context,
    (context) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            title,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.titleMedium,
          ),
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
                initialDateTime: start,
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

/// iPad attaches the share popover to the button that opened it.
Rect shareOrigin(BuildContext context) {
  final box = context.findRenderObject()! as RenderBox;
  return box.localToGlobal(Offset.zero) & box.size;
}

void showMessage(BuildContext context, String text) =>
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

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
            // The system red is too faint to read easily.
            textStyle: TextStyle(
              color: statusColor(context, DoseStatus.missed),
            ),
            onPressed: () => Navigator.pop(context, true),
            child: Text(action),
          ),
        ],
      ),
    ) ??
    false;
