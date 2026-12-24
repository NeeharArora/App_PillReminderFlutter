import 'dart:convert';
import 'dart:typed_data';

import 'app_data.dart';

/// Everything the app holds, in a file the user keeps.
class Backup {
  Backup(this.data, this.savedAt, {this.photos = const {}});
  final AppData data;
  final DateTime savedAt;

  /// By the name used in [data]. Names in a file can be anything, so restoring
  /// gives every photo a new one.
  final Map<String, Uint8List> photos;

  static const _app = 'pill_reminder';

  String encode() => jsonEncode({
    'app': _app,
    'savedAt': savedAt.toIso8601String(),
    'data': data.toJson(),
    'photos': photos.map((name, bytes) => MapEntry(name, base64Encode(bytes))),
  });

  /// Throws a [FormatException] for anything that isn't a complete backup.
  factory Backup.decode(String text) {
    try {
      final j = jsonDecode(text) as Map<String, dynamic>;
      if (j['app'] != _app) throw const FormatException('another app');
      return Backup(
        AppData.fromJson(j['data'] as Map<String, dynamic>),
        DateTime.parse(j['savedAt'] as String),
        photos: {
          for (final MapEntry(:key, :value)
              in (j['photos'] as Map<String, dynamic>? ?? const {}).entries)
            key: base64Decode(value as String),
        },
      );
    } catch (e) {
      throw FormatException('Not a Pill Reminder backup: $e');
    }
  }
}
