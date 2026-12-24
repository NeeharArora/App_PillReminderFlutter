import 'package:flutter_test/flutter_test.dart';
import 'package:pill_reminder/app_data.dart';
import 'package:pill_reminder/models.dart';
import 'package:pill_reminder/reminders.dart';
import 'package:pill_reminder/storage.dart';
import 'package:pill_reminder/store.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

class _FlakyStorage extends Storage {
  bool failing = true;

  @override
  Future<AppData> load() =>
      failing ? Future.error(StateError('disk')) : super.load();
}

void main() {
  final now = DateTime(2026, 3, 18, 7);
  Medication med(String id, {double? stock}) => Medication(
    id: id,
    name: id,
    startDate: DateTime(2026, 3, 18),
    scheduleFrom: now,
    stock: stock,
  );

  setUp(
    () => SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty(),
  );

  test('small amounts are shown exactly', () {
    expect(formatNumber(0.125), '0.125');
    expect(formatNumber(100), '100');
  });

  test('a failed first read never leads to saving over the data', () async {
    final first = Store(Storage(), NoReminders(), clock: () => now);
    await first.start();
    await first.saveMedication(med('a'), scheduleChanged: true);

    final storage = _FlakyStorage();
    final store = Store(storage, NoReminders(), clock: () => now);
    await expectLater(store.start(), throwsStateError);
    await expectLater(
      store.saveMedication(med('b'), scheduleChanged: true),
      throwsStateError,
    );
    storage.failing = false;
    await store.saveMedication(med('b'), scheduleChanged: true);
    expect((await Storage().load()).meds.keys, ['a', 'b']);
  });

  test('keepStock keeps a dose taken from a waiting notification', () async {
    final store = Store(Storage(), NoReminders(), clock: () => now);
    await store.start();
    final m = med('a', stock: 10);
    await store.saveMedication(m, scheduleChanged: true);
    await Storage().addAction(
      ReminderAction(ActionKind.taken, DateTime(2026, 3, 18, 8), now),
    );
    await store.saveMedication(m, scheduleChanged: false, keepStock: true);
    expect(store.data.meds['a']!.stock, 9);
  });
}
