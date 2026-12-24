# Pill Reminder

A medication reminder app in Flutter, for iPhone first. It reminds you when a
dose is due, repeats up to three times if you don't answer, and keeps a history and a count of
your supply. Alerts have Taken, Snooze and Skip buttons that work without
opening the app. It also warns when an as-needed dose is too soon or too many,
reminds you of doctor appointments, and can save everything to a backup file and
restore it. Everything stays on the phone: no account and no server.

## Run it on an iPhone

With a Mac, a free Apple account is enough, but the install lasts 7 days. Without
one, GitHub can build the app for TestFlight and the App Store, which takes a
paid Apple Developer account. [docs/release.md](docs/release.md) has the steps
for both.

## Preview in a browser

`flutter run -d chrome` works on Windows too. It shows all the screens, but
there are no notifications.

## Tests

`flutter analyze` and `flutter test`. Set `TZ=America/New_York` to include the
daylight saving test (on Windows it uses the system time zone).

On a Mac, `integration_test/run_on_simulator.sh` runs the app on an iPhone
simulator with the real iOS notifications and storage, and saves pictures of
the screens in `build/shots`.

CI analyzes and tests every push. On `main`, and when started by hand, it also
builds the archive the App Store gets, without a signature, and runs the
simulator test. The pictures stay with the run for a week.

## How it works

- `lib/app_data.dart` holds the medications and the dose log, and all rules for
  changing them. It is plain Dart.
- `lib/planner.dart` turns that into at most 64 notifications.
- `lib/reminders.dart` registers them with iOS and handles the alert buttons.
  The buttons run in a separate isolate, which only adds the answer to a queue.
- `lib/store.dart` runs changes one at a time: take in the queue, change, save,
  reschedule.
- `lib/storage.dart` saves everything as one record on the phone, except the
  photos: `lib/photos.dart` keeps those as files.
- `lib/backup.dart` is the format of the backup file.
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
