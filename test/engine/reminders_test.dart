import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pill_reminder/planner.dart';
import 'package:pill_reminder/reminders.dart';

void main() {
  // Far enough ahead that the real clock never matters.
  final first = DateTime(2100, 1, 1, 8);
  final second = DateTime(2100, 1, 2, 8);
  PlannedReminder reminder(int id, DateTime at) =>
      PlannedReminder(id: id, at: at, title: 't', body: 'b', slot: at);

  late List<MethodCall> calls;
  late Object? Function(MethodCall) answer;
  Iterable<Object?> argsOf(String method) =>
      calls.where((c) => c.method == method).map((c) => c.arguments);

  setUp(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    IOSFlutterLocalNotificationsPlugin.registerWith();
    calls = [];
    answer = (_) => null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('dexterous.com/flutter/local_notifications'),
          (call) async {
            calls.add(call);
            return answer(call);
          },
        );
  });
  tearDown(() => debugDefaultTargetPlatformOverride = null);

  test('registers the exact instant, and clears what is out of date', () async {
    answer = (call) => switch (call.method) {
      'pendingNotificationRequests' => [
        {'id': 10, 'payload': ''},
        {'id': 99, 'payload': ''},
      ],
      'getActiveNotifications' => [
        {'id': 50, 'payload': first.toIso8601String()},
        {'id': 51, 'payload': second.toIso8601String()},
        {'id': keepAliveId, 'payload': ''},
        // An appointment still to come stays on screen, a past one goes.
        {'id': 101, 'payload': ''},
        {'id': 102, 'payload': ''},
      ],
      _ => null,
    };
    final snoozed = first.add(const Duration(microseconds: 123456));
    await LocalReminders().sync(
      ReminderPlan([reminder(10, snoozed)], {first}, {101}),
    );
    expect(argsOf('cancel'), [99, 51, keepAliveId, 102]);
    final args = argsOf('zonedSchedule').single! as Map;
    expect(args['id'], 10);
    expect(
      DateTime.parse(args['scheduledDateTimeISO8601'] as String),
      first.toUtc(),
    );
  });

  test('one failure does not cost the other reminders', () async {
    answer = (call) => switch (call.method) {
      'pendingNotificationRequests' => throw PlatformException(code: 'x'),
      'zonedSchedule' when (call.arguments as Map)['id'] == 1 =>
        throw PlatformException(code: 'y'),
      'getActiveNotifications' => <Object>[],
      _ => null,
    };
    await expectLater(
      LocalReminders().sync(
        ReminderPlan([reminder(1, first), reminder(2, second)], {}, {}),
      ),
      throwsA(isA<PlatformException>()),
    );
    expect(argsOf('zonedSchedule').map((a) => (a! as Map)['id']), [1, 2]);
  });
}
