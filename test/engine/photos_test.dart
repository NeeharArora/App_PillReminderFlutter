import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pill_reminder/backup.dart';
import 'package:pill_reminder/models.dart';
import 'package:pill_reminder/photos.dart';
import 'package:pill_reminder/reminders.dart';
import 'package:pill_reminder/storage.dart';
import 'package:pill_reminder/store.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:shared_preferences_platform_interface/types.dart';

import 'helpers.dart';

base class _Disk extends InMemorySharedPreferencesAsync {
  _Disk() : super.empty();
  bool full = false;

  @override
  Future<bool> setString(
    String key,
    String value,
    SharedPreferencesOptions options,
  ) {
    if (full) throw Exception('disk full');
    return super.setString(key, value, options);
  }
}

void main() {
  late _Disk disk;
  late Directory root;
  late Store store;
  final one = Uint8List.fromList([1]), two = Uint8List.fromList([2]);

  Directory folder() => Directory('${root.path}/photos');
  List<List<int>> files() => [
    for (final f in folder().listSync()) (f as File).readAsBytesSync(),
  ];
  List<int>? photoOf(String id) =>
      store.photos.file(store.data.meds[id]!.photo)?.readAsBytesSync();

  Future<void> launch() async {
    store = Store(
      Storage(),
      NoReminders(),
      clock: () => jan(1, 7),
      photos: Photos(() async => folder()),
    );
    await store.start();
  }

  Future<void> save(Medication m, [Uint8List? photo]) =>
      store.saveMedication(m, scheduleChanged: false, newPhoto: photo);

  Directory temp() {
    final dir = Directory.systemTemp.createTempSync('app');
    addTearDown(() => dir.deleteSync(recursive: true));
    return dir;
  }

  setUp(() async {
    SharedPreferencesAsyncPlatform.instance = disk = _Disk();
    root = temp();
    await launch();
    await save(med(stock: 10), one);
  });

  test('a photo survives answers, a pause and a move of the app', () async {
    await store.answer(store.data.dose(jan(1, 8)), DoseStatus.taken);
    await store.setPaused('a', true);
    await store.refill('a', 5);
    expect(store.data.meds['a']!.photo, isNot(contains('/')));
    final moved = temp();
    folder().renameSync('${moved.path}/photos');
    root = moved;
    await launch();
    expect(photoOf('a'), one);
  });

  test('replacing, removing and deleting leave no files behind', () async {
    await save(store.data.meds['a']!, two);
    expect(files(), [two]);
    await save(store.data.meds['a']!.copyWith(photo: ''));
    expect(files(), isEmpty);
    await save(store.data.meds['a']!, one);
    await store.deleteMedication('a');
    expect(files(), isEmpty);
  });

  test('a failed save keeps the old photo and drops the new one', () async {
    disk.full = true;
    await expectLater(save(store.data.meds['a']!, two), throwsException);
    expect(files(), [one]);
    await expectLater(store.deleteMedication('a'), throwsException);
    expect(photoOf('a'), one);
  });

  test(
    'a launch clears leftovers, but not while the data is missing',
    () async {
      File('${folder().path}/5.jpg').writeAsBytesSync(two);
      final data = disk;
      // iOS reports no preferences before the first unlock.
      SharedPreferencesAsyncPlatform.instance = _Disk();
      await launch();
      expect(files(), hasLength(2));
      SharedPreferencesAsyncPlatform.instance = data;
      await launch();
      expect(files(), [one]);
    },
  );

  test('a backup carries the photos to another phone', () async {
    await save(med(id: 'b'));
    final text = store.backup().encode();
    SharedPreferencesAsyncPlatform.instance = _Disk();
    root = temp();
    await launch();
    await save(med(id: 'old'), two);
    await store.restore(Backup.decode(text));
    expect(photoOf('a'), one);
    expect(files(), [one]);
    expect(store.data.meds['b']!.photo, isEmpty);
  });

  test('a backup without its photos restores the rest', () async {
    final old = Backup(dataWith([med(id: 'x')]), jan(1)).encode();
    await store.restore(Backup.decode(old.replaceAll('"photos"', '"other"')));
    expect(store.data.meds.keys, ['x']);
    expect(files(), isEmpty);
  });

  test('a name in a backup cannot reach outside the photo folder', () async {
    final outside = File('${root.path}/x.jpg')..writeAsBytesSync(one);
    final evil = Backup(
      dataWith([med().copyWith(photo: '../x.jpg')]),
      jan(1),
      photos: {'../x.jpg': two, '../y.jpg': two},
    ).encode();
    await store.restore(Backup.decode(evil));
    expect(photoOf('a'), two);
    expect(outside.readAsBytesSync(), one);
    expect(root.listSync(), hasLength(2));
    expect(store.photos.file('../x.jpg'), isNull);
    store.photos.delete(['../x.jpg']);
    expect(outside.existsSync(), isTrue);
  });
}
