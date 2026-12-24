import 'dart:convert';

import 'app_data.dart';

/// Everything the app holds, in a file the user keeps.
class Backup {
  Backup(this.data, this.savedAt);
  final AppData data;
  final DateTime savedAt;

  static const _app = 'pill_reminder';

  String encode() => jsonEncode({
    'app': _app,
    'savedAt': savedAt.toIso8601String(),
    'data': data.toJson(),
  });

  /// Throws a [FormatException] for anything that isn't a complete backup.
  factory Backup.decode(String text) {
    try {
      final j = jsonDecode(text) as Map<String, dynamic>;
      if (j['app'] != _app) throw const FormatException('another app');
      return Backup(
        AppData.fromJson(j['data'] as Map<String, dynamic>),
        DateTime.parse(j['savedAt'] as String),
      );
    } catch (e) {
      throw FormatException('Not a Pill Reminder backup: $e');
    }
  }
}
