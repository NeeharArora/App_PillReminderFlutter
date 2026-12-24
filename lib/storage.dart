import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'app_data.dart';

/// Stores everything on the phone. Only the app writes the main record. The
/// background notification handler adds its action under a key of its own, so
/// the two can never overwrite each other.
class Storage {
  final _prefs = SharedPreferencesAsync();
  static const _dataKey = 'data_v1';
  static const _unreadablePrefix = 'data_unreadable_';
  static const _actionPrefix = 'action_';

  /// The record as last read or written here.
  String? _raw;

  /// True when the last [load] found a record it could not read.
  bool unreadable = false;

  Future<AppData> load() async {
    final raw = _raw = await _prefs.getString(_dataKey);
    unreadable = false;
    if (raw == null) return AppData();
    try {
      return AppData.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      unreadable = true;
      await _keep(raw);
      return AppData();
    }
  }

  /// Copies an unreadable record: the next save would otherwise destroy it.
  Future<void> _keep(String raw) async {
    var n = 0;
    for (; ; n++) {
      final copy = await _prefs.getString('$_unreadablePrefix$n');
      if (copy == raw) return;
      if (copy == null) break;
    }
    await _prefs.setString('$_unreadablePrefix$n', raw);
  }

  /// True when the record is no longer the one last read or written here. That
  /// includes a first read before the phone was unlocked, when iOS reports
  /// existing preferences as missing.
  Future<bool> changedElsewhere() async =>
      await _prefs.getString(_dataKey) != _raw;

  Future<void> save(AppData data) async {
    final raw = jsonEncode(data.toJson());
    if (raw == (_raw ?? jsonEncode(AppData().toJson()))) return;
    await _prefs.setString(_dataKey, raw);
    _raw = raw;
  }

  Future<void> addAction(ReminderAction a) => _prefs.setString(
    '$_actionPrefix${a.at.microsecondsSinceEpoch}',
    jsonEncode(a.toJson()),
  );

  /// Waiting actions, oldest first. One that can't be read is dropped, so it
  /// can't block every later change.
  Future<Map<String, ReminderAction>> pendingActions() async {
    final keys =
        (await _prefs.getKeys())
            .where((k) => k.startsWith(_actionPrefix))
            .toList()
          ..sort();
    final result = <String, ReminderAction>{};
    for (final k in keys) {
      final raw = await _prefs.getString(k);
      if (raw == null) continue;
      try {
        result[k] = ReminderAction.fromJson(
          jsonDecode(raw) as Map<String, dynamic>,
        );
      } catch (_) {
        await _prefs.remove(k);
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
