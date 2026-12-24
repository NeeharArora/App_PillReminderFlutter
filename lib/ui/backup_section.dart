import 'dart:convert';

import 'package:file_selector/file_selector.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart' hide XFile;

import '../backup.dart';
import 'common.dart';

class BackupSection extends StatelessWidget {
  const BackupSection({super.key});

  Future<void> _save(BuildContext context) async {
    final store = StoreScope.of(context);
    final now = store.now;
    final name = 'pill-reminder-${DateFormat('yyyy-MM-dd').format(now)}.json';
    try {
      await SharePlus.instance.share(
        ShareParams(
          files: [
            XFile.fromData(
              utf8.encode(store.backup().encode()),
              mimeType: 'application/json',
              name: name,
            ),
          ],
          fileNameOverrides: [name],
          sharePositionOrigin: shareOrigin(context),
        ),
      );
    } catch (_) {
      if (context.mounted) showMessage(context, 'Could not save the backup.');
    }
  }

  Future<void> _restore(BuildContext context) async {
    final store = StoreScope.of(context);
    try {
      final file = await openFile(
        acceptedTypeGroups: const [
          XTypeGroup(
            label: 'Backup',
            extensions: ['json'],
            uniformTypeIdentifiers: ['public.json'],
          ),
        ],
      );
      if (file == null) return;
      final backup = Backup.decode(await file.readAsString());
      if (!context.mounted) return;
      final meds = backup.data.meds.length;
      final yes = await confirm(
        context,
        title: 'Replace everything on this phone?',
        message:
            'The backup is from ${dayInText(backup.savedAt, store.now)} at '
            '${timeText(context, backup.savedAt)} and has $meds '
            '${meds == 1 ? 'medication' : 'medications'}. Anything you '
            'logged or changed after that will be lost.',
        action: 'Replace',
      );
      if (!yes) return;
      await store.restore(backup);
      if (context.mounted) showMessage(context, 'Backup restored.');
    } on FormatException {
      if (context.mounted) {
        showMessage(context, 'That file is not a Pill Reminder backup.');
      }
    } catch (_) {
      if (context.mounted) {
        showMessage(context, 'Could not restore the backup.');
      }
    }
  }

  @override
  Widget build(BuildContext context) => Section(
    title: 'Backup',
    footer:
        'The file holds your medications, their photos and your history, and is '
        'not locked with a password. Keep it somewhere private.',
    children: [
      Builder(
        builder: (context) => ListTile(
          leading: const Icon(Icons.ios_share),
          title: const Text('Save a backup'),
          onTap: () => _save(context),
        ),
      ),
      ListTile(
        leading: const Icon(Icons.restore),
        title: const Text('Restore from a backup'),
        onTap: () => _restore(context),
      ),
    ],
  );
}
