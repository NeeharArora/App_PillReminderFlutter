import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:pill_reminder/app_data.dart';
import 'package:pill_reminder/backup.dart';
import 'package:pill_reminder/models.dart';
import 'package:pill_reminder/reminders.dart';
import 'package:pill_reminder/storage.dart';
import 'package:pill_reminder/store.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

import 'helpers.dart';

void main() {
  /// Saved on 2 January at 09:00, with that morning's dose taken.
  String saved() {
    final data = dataWith([
      med(stock: 10, times: [at(8), at(20)]),
      Medication(
        id: 'b',
        name: 'Ibuprofen',
        frequency: Frequency.asNeeded,
        hoursBetween: 6,
        maxPerDay: 4,
        startDate: jan(1),
        scheduleFrom: jan(1),
      ),
    ])..saveAppointment(Appointment(id: 3, title: 'Dr. Lee', at: jan(9, 14)));
    data
      ..answer(data.dose(jan(2, 8)), DoseStatus.taken, jan(2, 8))
      ..closePastDays(jan(2, 9));
    return Backup(data, jan(2, 9)).encode();
  }

  setUp(
    () => SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty(),
  );

  Future<Store> restoredAt(DateTime now) async {
    final store = Store(Storage(), NoReminders(), clock: () => now);
    await store.start();
    await store.saveMedication(med(id: 'old'), scheduleChanged: true);
    await store.restore(Backup.decode(saved()));
    return store;
  }

  test('replaces everything, for good', () async {
    await restoredAt(jan(2, 10));
    final data = await Storage().load();
    expect(data.meds.keys, ['a', 'b']);
    expect(data.appointments[3]!.at, jan(9, 14));
    expect((data.meds['b']!.hoursBetween, data.meds['b']!.maxPerDay), (6, 4));
    expect(data.meds['a']!.stock, 9);
    expect(data.dose(jan(2, 8)).status, DoseStatus.taken);
    expect(data.openTimes(jan(2)), [at(20)]);
  });

  test('from days ago makes no doses missed or overdue', () async {
    final store = await restoredAt(jan(6, 10));
    await store.refresh();
    expect(store.data.dosesOn(jan(4)), isEmpty);
    expect(store.data.openTimes(jan(6)), [at(20)]);
    expect(store.data.openTimes(jan(7)), [at(8), at(20)]);
  });

  test('rejects other files', () {
    final cut = jsonDecode(saved()) as Map<String, dynamic>;
    (cut['data'] as Map).remove('logs');
    for (final text in ['', '[]', '{}', '{"app":"x"}', jsonEncode(cut)]) {
      expect(() => Backup.decode(text), throwsFormatException, reason: text);
    }
  });

  test('data saved by the first version still loads', () {
    final json = jsonDecode(
      jsonEncode(dataWith([med()]).toJson()),
    ) as Map<String, dynamic>;
    json.remove('appointments');
    ((json['meds'] as List).single as Map)
      ..remove('hoursBetween')
      ..remove('maxPerDay');
    final data = AppData.fromJson(json);
    expect(data.meds, hasLength(1));
    expect(data.appointments, isEmpty);
  });
}
