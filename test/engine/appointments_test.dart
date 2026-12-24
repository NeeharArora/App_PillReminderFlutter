import 'package:flutter_test/flutter_test.dart';
import 'package:pill_reminder/app_data.dart';
import 'package:pill_reminder/models.dart';
import 'package:pill_reminder/planner.dart';

import 'helpers.dart';

void main() {
  Appointment visit(DateTime at, {int id = 1, int? remind = 1440}) =>
      Appointment(
        id: id,
        title: 'Dr. Lee',
        at: at,
        place: 'Clinic',
        remindMinutes: remind,
      );

  test('one alert at the chosen time, by the clock', () {
    final data = AppData()..saveAppointment(visit(jan(5, 14, 30)));
    final plan = planReminders(data, jan(1));
    final r = plan.reminders.single;
    expect(r.at, jan(4, 14, 30));
    expect(r.title, 'Appointment: Dr. Lee');
    expect(r.body, 'Monday, Jan 5 2:30\u202fPM · Clinic');
    expect(r.slot, isNull);
    // US clocks change on 8 March 2026.
    expect(visit(DateTime(2026, 3, 8, 14)).remindAt, DateTime(2026, 3, 7, 14));
  });

  test('its alert stays on screen until the appointment', () {
    final data = AppData()..saveAppointment(visit(jan(5, 14)));
    final id = appointmentReminderId(visit(jan(5, 14)));
    final after = planReminders(data, jan(4, 15));
    expect(after.reminders, isEmpty);
    expect(after.openIds, {id});
    expect(planReminders(data, jan(5, 14)).openIds, isEmpty);
    data.deleteAppointment(1);
    expect(planReminders(data, jan(4, 15)).openIds, isEmpty);
  });

  test('fits in the iOS limit next to many doses', () {
    final data = dataWith([
      for (var i = 0; i < 15; i++) med(id: '$i', times: [at(8, i), at(20, i)]),
    ]);
    for (var i = 1; i <= 14; i++) {
      data.saveAppointment(visit(jan(1 + i, 12), id: i));
    }
    final all = planReminders(data, jan(1, 7)).reminders;
    expect(all, hasLength(64));
    expect(all.map((r) => r.id).toSet(), hasLength(64));
    expect(all.where((r) => r.title.startsWith('Appointment')), hasLength(10));
  });

  test('hidden names hide who it is with and where', () {
    final data = AppData(settings: const Settings(hideNames: true))
      ..saveAppointment(visit(jan(5, 14)));
    final r = planReminders(data, jan(1)).reminders.single;
    expect('${r.title} ${r.body}', isNot(matches('Lee|Clinic')));
  });
}
