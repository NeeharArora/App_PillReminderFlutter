# Pill Reminder

A medication reminder app in Flutter, for iPhone first. It reminds you when a
dose is due, follows up until you answer, and keeps a history and a count of
your supply. Alerts have Taken, Snooze and Skip buttons that work without
opening the app. Everything stays on the phone: no account and no server.

## Run it on an iPhone

You need a Mac with Xcode and Flutter 3.50.4.

1. Run `flutter pub get`.
2. Open `ios/Runner.xcworkspace` in Xcode.
3. Select the Runner target, then Signing & Capabilities, and choose your team.
4. Change the bundle identifier `com.example.pillReminder` to one of your own.
5. Optional: add the Time Sensitive Notifications capability, so reminders can
   get through Focus modes. It may need a paid Apple developer account.
   Without it they arrive as normal notifications.
6. Run `flutter run --release` with the phone connected.

## Preview in a browser

`flutter run -d chrome` works on Windows too. It shows all the screens, but
there are no notifications.

## Tests

`flutter analyze` and `flutter test`. Set `TZ=America/New_York` to include the
daylight saving test (on Windows it uses the system time zone).

On a Mac, `integration_test/run_on_simulator.sh` runs the app on an iPhone
simulator with the real iOS notifications and storage, and saves pictures of
the screens in `build/shots`. The CI workflow does this only when started by hand,
and keeps the pictures with the run for a week.

## How it works

- `lib/app_data.dart` holds the medications and the dose log, and all rules for
  changing them. It is plain Dart.
- `lib/planner.dart` turns that into at most 64 notifications.
- `lib/reminders.dart` registers them with iOS and handles the alert buttons.
  The buttons run in a separate isolate, which only adds the answer to a queue.
- `lib/store.dart` runs changes one at a time: take in the queue, change, save,
  reschedule.
- `lib/storage.dart` saves everything as one record on the phone.
- `lib/report.dart` makes the PDF report and medication card for a doctor.
- `lib/ui/` has the screens.

## Known limits

- iOS keeps at most 64 pending notifications per app. The app fills them soonest
  first and tops them up whenever it is opened or an alert button is used. The
  last one asks you to open the app. With many different dose times a day, the
  64 can run out within a few days.
- Pending notifications keep the time zone they were set up in. After travelling,
  open the app once to move them to local time.
- It does not check for drug interactions or wrong doses, and is not a medical
  device.
- Tested on an iPhone simulator only, not on an iPhone yet. Still to try on
  one: the permission prompt, the lock screen buttons with the app closed, and
  whether reminders arrive on time with the app closed or in a Focus mode.
