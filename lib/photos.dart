import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

/// Photos of the medications, one small file each. The data only holds the
/// file name: iOS moves the app's folder on every update.
class Photos {
  Photos([this._folder = _defaultFolder]);
  final Future<Directory> Function() _folder;
  Directory? _dir;

  static Future<Directory> _defaultFolder() async =>
      Directory('${(await getApplicationSupportDirectory()).path}/photos');

  /// False in the browser preview, which has no files.
  bool get available => _dir != null;

  Future<void> open() async {
    if (kIsWeb || available) return;
    try {
      _dir = (await _folder())..createSync(recursive: true);
    } catch (_) {
      // The app works without photos, and tries again on the next launch.
    }
  }

  static final _safe = RegExp(r'^\w+\.jpg$');

  /// Null when there is no such photo.
  File? file(String name) {
    if (!available || !_safe.hasMatch(name)) return null;
    final f = File('${_dir!.path}/$name');
    return f.existsSync() ? f : null;
  }

  /// Saves a photo and returns its name. Never reuses the name of another, so
  /// an old photo stays until it is deleted.
  String add(Uint8List bytes) {
    final random = Random();
    File f;
    String name;
    do {
      name = '${random.nextInt(0x7fffffff)}.jpg';
      f = File('${_dir!.path}/$name');
    } while (f.existsSync());
    f.writeAsBytesSync(bytes, flush: true);
    return name;
  }

  void delete(Iterable<String> names) {
    for (final name in names) {
      try {
        file(name)?.deleteSync();
      } catch (_) {
        // Tried again by [keepOnly] on the next launch.
      }
    }
  }

  /// Removes what a crash or a failed save left behind.
  void keepOnly(Set<String> names) {
    if (!available) return;
    delete([
      for (final f in _dir!.listSync())
        if (!names.contains(f.uri.pathSegments.last)) f.uri.pathSegments.last,
    ]);
  }
}
