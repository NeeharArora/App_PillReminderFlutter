import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pill_reminder/app_data.dart';
import 'package:pill_reminder/models.dart';
import 'package:pill_reminder/planner.dart';
import 'package:pill_reminder/reminders.dart';
import 'package:pill_reminder/storage.dart';
import 'package:pill_reminder/store.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

import 'helpers.dart';

class FakeReminders implements Reminders {
  final plans = <ReminderPlan>[];
  bool allowed = true;
  bool grants = true;
  Object? initError;
  Object? syncError;

  /// Runs in the middle of the next sync.
  Future<void> Function()? duringSync;
  int _running = 0;

  bool plansFor(DateTime slot) =>
      plans.last.reminders.any((r) => r.slot == slot);

  @override
  Future<void> init({required VoidCallback onOpened}) async {
    if (initError case final e?) throw e;
  }

  @override
  Future<bool> requestPermission() async => allowed = grants;
  @override
  Future<bool?> isAllowed() async => allowed;
  @override
  Future<void> openSettings() async {}

  @override
  Future<void> sync(ReminderPlan plan) async {
    expect(++_running, 1, reason: 'syncs must not overlap');
    try {
      final hook = duringSync;
      duringSync = null;
      await hook?.call();
      await Future<void>.delayed(Duration.zero);
      if (syncError case final e?) throw e;
      plans.add(plan);
    } finally {
      _running--;
    }
  }
}

base class _Disk extends InMemorySharedPreferencesAsync {
  _Disk() : super.empty();
  bool full = false;

  @override
  Future<bool> setString(
    String key,
    String value,
    SharedPreferencesOptions options,
  ) => full ? throw Exception('full') : super.setString(key, value, options);
}

void main() {
  late DateTime now;
  late FakeReminders reminders;
  final slot = jan(1, 8);

  Store newStore() => Store(Storage(), reminders, clock: () => now);
  ReminderAction taken(DateTime at) =>
      ReminderAction(ActionKind.taken, slot, at);

  /// A started store with one daily 08:00 medication, just after it was due.
  Future<Store> dueStore() async {
    now = jan(1, 7);
    final store = newStore();
    await store.start();
    await store.saveMedication(
      med(stock: 10, times: [at(8), at(20)]),
      scheduleChanged: true,
    );
    now = jan(1, 8, 5);
    return store;
  }

  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    now = jan(1, 7);
    reminders = FakeReminders();
  });

  test('changes are there after a restart', () async {
    final store = await dueStore();
    await store.answer(store.data.dose(slot), DoseStatus.taken);
    final again = newStore();
    await again.start();
    expect(again.data.dose(slot).status, DoseStatus.taken);
    expect(again.data.meds['a']!.stock, 9);
  });

  test('overlapping calls run one after another', () async {
    final store = await dueStore();
    final dose = store.data.dose(slot);
    await Future.wait([
      store.answer(dose, DoseStatus.taken),
      store.answer(dose, DoseStatus.taken),
      store.refill('a', 5),
      store.refresh(),
    ]);
    expect(store.data.meds['a']!.stock, 14);
    expect(reminders.plansFor(slot), isFalse);
  });

  group('notification buttons', () {
    test('are taken in before the next change, and only once', () async {
      final store = await dueStore();
      final stale = store.data.dose(slot);
      await Storage().addAction(taken(now));
      await store.answer(stale, DoseStatus.taken);
      expect(store.data.meds['a']!.stock, 9);
      await store.undo(store.data.dose(slot));
      await store.refresh();
      expect(store.data.dose(slot).status, isNull);
      expect(store.data.meds['a']!.stock, 10);
    });

    test('show up on the next tick', () async {
      final store = await dueStore();
      await Storage().addAction(taken(now));
      await store.tick();
      expect(store.data.dose(slot).status, DoseStatus.taken);
    });

    test('pressed during a sync leave no follow-ups behind', () async {
      final store = await dueStore();
      reminders.duringSync = () => Storage().addAction(taken(now));
      await store.refresh();
      expect(store.data.dose(slot).status, DoseStatus.taken);
      expect(reminders.plansFor(slot), isFalse);
    });

    test('that cannot be read do not block the app', () async {
      final store = await dueStore();
      await SharedPreferencesAsync().setString('action_1', '{broken');
      await store.answer(store.data.dose(slot), DoseStatus.taken);
      expect(store.data.dose(slot).status, DoseStatus.taken);
    });
  });

  group('background handler', () {
    Future<void> handle() =>
        handleAction(taken(now), Storage(), reminders, clock: () => now);

    test('stops follow-ups and leaves the answer for the app', () async {
      final store = await dueStore();
      await handle();
      expect(reminders.plansFor(slot), isFalse);
      expect(reminders.plansFor(jan(1, 20)), isTrue);
      expect(store.data.dose(slot).status, isNull);
      await store.refresh();
      expect(store.data.dose(slot).status, DoseStatus.taken);
      expect(store.data.meds['a']!.stock, 9);
    });

    test('plans again when the app saved in the meantime', () async {
      final store = await dueStore();
      final app = FakeReminders();
      final other = Store(Storage(), app, clock: () => now);
      await other.start();
      reminders.duringSync = () =>
          other.answer(other.data.dose(jan(1, 20)), DoseStatus.taken);
      await handle();
      expect(reminders.plansFor(slot), isFalse);
      expect(reminders.plansFor(jan(1, 20)), isFalse);
      await store.refresh();
      expect(store.data.openTimes(jan(1)), isEmpty);
    });

    test('leaves reminders alone when the data cannot be read', () async {
      await dueStore();
      await SharedPreferencesAsync().setString('data_v1', '{broken');
      final before = reminders.plans.length;
      await handle();
      expect(reminders.plans, hasLength(before));
    });
  });

  group('stored data', () {
    test('that is unreadable is kept, and the app says so', () async {
      final prefs = SharedPreferencesAsync();
      for (final broken in ['{first', '{second']) {
        await prefs.setString('data_v1', broken);
        final store = newStore();
        await store.start();
        expect(store.dataUnreadable, isTrue);
        await store.saveMedication(med(), scheduleChanged: true);
      }
      final all = await prefs.getAll();
      expect(all.values, containsAll(['{first', '{second']));
    });

    test('that appears later replaces an empty first read', () async {
      // iOS reports preferences as missing until the first unlock.
      await dueStore();
      final saved = (await SharedPreferencesAsync().getString('data_v1'))!;
      await SharedPreferencesAsync().remove('data_v1');
      final early = newStore();
      await early.start();
      expect(await SharedPreferencesAsync().getString('data_v1'), isNull);
      await SharedPreferencesAsync().setString('data_v1', saved);
      await early.refill('a', 1);
      expect(early.data.meds['a']!.stock, 11);
    });

    test('is what the app shows after a failed save', () async {
      final disk = _Disk();
      SharedPreferencesAsyncPlatform.instance = disk;
      final store = await dueStore();
      disk.full = true;
      await expectLater(store.refill('a', 5), throwsException);
      expect(store.data.meds['a']!.stock, 10);
      disk.full = false;
      await store.refill('a', 5);
      expect(store.data.meds['a']!.stock, 15);
    });
  });

  group('reminders that fail', () {
    Future<List<FlutterErrorDetails>> errorsIn(
      Future<void> Function() body,
    ) async {
      final errors = <FlutterErrorDetails>[];
      final old = FlutterError.onError;
      FlutterError.onError = errors.add;
      try {
        await body();
      } finally {
        FlutterError.onError = old;
      }
      return errors;
    }

    test('keep the answer, set the warning, and recover', () async {
      final store = await dueStore();
      reminders.syncError = StateError('no');
      final errors = await errorsIn(
        () => store.answer(store.data.dose(slot), DoseStatus.taken),
      );
      expect(errors, hasLength(1));
      expect(store.reminderError, isTrue);
      expect(store.data.dose(slot).status, DoseStatus.taken);
      reminders.syncError = null;
      await store.refresh();
      expect(store.reminderError, isFalse);
    });

    test('to initialise do not keep the app from starting', () async {
      reminders.initError = StateError('no');
      final store = newStore();
      expect(await errorsIn(store.start), hasLength(1));
      expect(reminders.plans, hasLength(1));
    });
  });

  test('asks for permission with the first scheduled medication', () async {
    reminders.allowed = false;
    final store = newStore();
    await store.start();
    await store.saveMedication(
      med(frequency: Frequency.asNeeded),
      scheduleChanged: true,
    );
    expect(store.remindersAllowed, isFalse);
    await store.saveMedication(med(id: 'b'), scheduleChanged: true);
    expect(store.remindersAllowed, isTrue);
  });

  test('midnight passing closes the day on the next tick', () async {
    final store = await dueStore();
    now = jan(1, 23, 59);
    await store.tick();
    expect(store.data.logs, isEmpty);
    now = jan(2);
    await store.tick();
    expect(store.data.dosesOn(jan(1)).map((d) => d.status), [
      DoseStatus.missed,
      DoseStatus.missed,
    ]);
    expect(store.data.openTimes(jan(2)), [at(8), at(20)]);
  });
}
