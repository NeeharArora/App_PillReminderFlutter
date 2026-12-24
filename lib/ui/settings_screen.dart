import 'package:material_ui/material_ui.dart';

import 'backup_section.dart';
import 'common.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final s = store.data.settings;

    Widget choice(
      String title,
      int value,
      List<int> options,
      String Function(int) label,
      ValueChanged<int> set,
    ) => ListTile(
      title: Text(title),
      trailing: DropdownButton<int>(
        value: value,
        underline: const SizedBox(),
        items: [
          for (final o in options)
            DropdownMenuItem(value: o, child: Text(label(o))),
        ],
        onChanged: (v) => set(v!),
      ),
    );

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
      children: [
        const PageTitle('Settings'),
        Section(
          title: 'Reminders',
          footer: 'Repeats stop as soon as you mark the dose.',
          children: [
            ListTile(
              title: const Text('Notifications'),
              subtitle: Text(switch (store.remindersAllowed) {
                true => 'On',
                false => 'Off. Tap to turn on.',
                null => 'Not available in this preview',
              }),
              onTap: store.remindersAllowed == null
                  ? null
                  : store.remindersAllowed!
                  ? store.openReminderSettings
                  : () => turnOnReminders(store),
            ),
            choice(
              'Repeat reminders',
              s.nudges,
              const [0, 1, 2, 3],
              (n) => n == 0
                  ? 'Never'
                  : n == 1
                  ? 'Once'
                  : '$n times',
              (v) => store.updateSettings(s.copyWith(nudges: v)),
            ),
            if (s.nudges > 0)
              choice(
                'Time between repeats',
                s.nudgeMinutes,
                const [5, 10, 15, 30],
                (n) => '$n min',
                (v) => store.updateSettings(s.copyWith(nudgeMinutes: v)),
              ),
            choice(
              'Snooze for',
              s.snoozeMinutes,
              const [5, 10, 15, 30, 60],
              (n) => '$n min',
              (v) => store.updateSettings(s.copyWith(snoozeMinutes: v)),
            ),
          ],
        ),
        Section(
          title: 'Privacy',
          footer:
              'Your medications and history are stored on this phone only. '
              'There is no account and nothing is uploaded by this app.',
          children: [
            SwitchListTile.adaptive(
              title: const Text('Hide names in notifications'),
              value: s.hideNames,
              onChanged: (v) => store.updateSettings(s.copyWith(hideNames: v)),
            ),
          ],
        ),
        const BackupSection(),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Text(
            'Pill Reminder helps you keep track. It does not give medical '
            'advice or check for drug interactions. Follow your doctor\'s or '
            'pharmacist\'s instructions.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ),
      ],
    );
  }
}
