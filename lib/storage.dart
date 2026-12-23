import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'app_data.dart';

/// Stores everything on the phone. Only the app writes the main record. The
/// background notification handler adds its action under a key of its own, so
/// the two can never overwrite each other.
class Storage {
  final _prefs = SharedPreferencesAsync();
  static const _dataKey = 'data_v1';
  static const _unreadableKey = 'data_unreadable';
  static const _actionPrefix = 'action_';

  Future<AppData> load() async {
    final raw = await _prefs.getString(_dataKey);
    if (raw == null) return AppData();
    try {
      return AppData.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      // Keep the original: the next save would otherwise destroy it.
      await _prefs.setString(_unreadableKey, raw);
      return AppData();
    }
  }

  Future<void> save(AppData data) =>
      _prefs.setString(_dataKey, jsonEncode(data.toJson()));

  Future<void> addAction(ReminderAction a) => _prefs.setString(
    '$_actionPrefix${a.at.microsecondsSinceEpoch}',
    jsonEncode(a.toJson()),
  );

  /// Waiting actions, oldest first.
  Future<Map<String, ReminderAction>> pendingActions() async {
    final keys =
        (await _prefs.getKeys())
            .where((k) => k.startsWith(_actionPrefix))
            .toList()
          ..sort();
    final result = <String, ReminderAction>{};
    for (final k in keys) {
      final raw = await _prefs.getString(k);
      if (raw != null) {
        result[k] = ReminderAction.fromJson(
          jsonDecode(raw) as Map<String, dynamic>,
        );
      }
    }
    return result;
  }

  Future<void> removeActions(Iterable<String> keys) async {
    for (final k in keys) {
      await _prefs.remove(k);
    }
  }
}
