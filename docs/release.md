# Getting the app onto an iPhone

There are three ways:

| | Needs | Lasts |
|---|---|---|
| [A Mac and a free Apple account](#a-mac-and-a-free-apple-account) | A Mac | 7 days per install |
| [TestFlight](#testflight-without-a-mac) | Apple Developer Program, 99 USD a year | 90 days per build |
| [App Store](#app-store) | The same, and Apple's review | As long as you pay |

Only the first can be done without paying, and Apple's tools for it run only on
a Mac.

**The release workflow has never been run.** It needs a paid account, so expect
to fix something the first time.

## A Mac and a free Apple account

1. On the Mac, install Xcode from the App Store and
   [Flutter](https://docs.flutter.dev/platform-integration/ios/setup) 3.50.4.
   Download this repository and run `flutter pub get` in it.
2. Open `ios/Runner.xcworkspace`. In Xcode's settings, under Accounts, sign in
   with your Apple account.
3. Select the Runner target, then Signing & Capabilities. Choose your team
   (Personal Team) and change the bundle identifier to one of your own.
4. Connect the iPhone and turn on
   [Developer Mode](https://developer.apple.com/documentation/xcode/enabling-developer-mode-on-a-device):
   Settings > Privacy & Security > Developer Mode. The switch appears only once
   the phone has been paired with a Mac.
5. Run `flutter run --release`.
6. If the phone doesn't trust the app, allow your account under Settings >
   General > VPN & Device Management.

The app stops opening after
[7 days](https://developer.apple.com/help/account/basics/about-your-developer-account/).
Repeat step 5 to renew it. Don't delete the app in between, because that deletes
your data. Save a backup in Settings first.

## TestFlight without a Mac

Everything here works in a browser on Windows. GitHub's Macs do the building.

### 1. Join the Apple Developer Program

[Enroll](https://developer.apple.com/programs/enroll/) with an Apple account that
has two-factor authentication. As an individual, your legal name is shown as the
seller. In some countries you can enroll only
[in the Apple Developer app](https://developer.apple.com/help/account/membership/program-enrollment/).

### 2. Choose the bundle id

It is the app's permanent name at Apple, such as `com.yourname.pillreminder`. It
can't change after the first upload.

1. [Register it](https://developer.apple.com/account/resources/identifiers/list)
   as an explicit App ID. It needs no capabilities.
2. In `ios/Runner.xcodeproj/project.pbxproj`, replace every
   `com.example.pillReminder` with it, and commit. GitHub's web editor can do
   this.

### 3. Create the app at Apple

In [App Store Connect](https://appstoreconnect.apple.com/),
[add a new app](https://developer.apple.com/help/app-store-connect/create-an-app-record/add-a-new-app/):
iOS, a name that is not taken, your bundle id, and any SKU.

### 4. Create an API key

In App Store Connect, [create a team key](https://developer.apple.com/documentation/appstoreconnectapi/creating-api-keys-for-app-store-connect-api)
under Users and Access > Integrations. Give it the **Admin** role: developers
[report](https://developer.apple.com/forums/thread/698117) that signing fails
with a lesser one. Note the key ID and issuer ID, and download the `.p8` file.
Apple lets you download it only once.

This key controls your whole Apple developer account. Keep it out of the
repository, and revoke it on the same page if it leaks.

### 5. Give the key to GitHub

In the repository, open Settings > Environments and create `app-store`.

1. Under Deployment branches and tags, allow only `main`.
2. Add yourself as a
   [required reviewer](https://docs.github.com/en/actions/reference/workflows-and-actions/deployments-and-environments),
   so that no release runs without your approval.
3. Add these environment secrets:

| Secret | Value |
|---|---|
| `APPLE_TEAM_ID` | Team ID, from [Membership details](https://developer.apple.com/account) |
| `ASC_KEY_ID` | Key ID |
| `ASC_ISSUER_ID` | Issuer ID |
| `ASC_PRIVATE_KEY` | The whole text of the `.p8` file, including the BEGIN and END lines |

### 6. Build and upload

Open Actions > Release to TestFlight and
[run it](https://docs.github.com/en/actions/how-tos/manage-workflow-runs/manually-run-a-workflow)
on `main`. It stops with a message if a secret is missing or the bundle id is
still the example one.

Each run gets a new build number. The version comes from `version:` in
`pubspec.yaml`: raise it for each App Store release.

### 7. Install it

When App Store Connect has processed the build, open TestFlight there and
[add yourself as an internal tester](https://developer.apple.com/help/app-store-connect/test-a-beta-version/add-internal-testers/).
Install Apple's TestFlight app on the iPhone and accept the invitation. Internal
testers must be users of your App Store Connect account. Other people can test
[as external testers](https://developer.apple.com/help/app-store-connect/test-a-beta-version/invite-external-testers/),
after a short review by Apple.

A build works for
[90 days](https://developer.apple.com/help/app-store-connect/test-a-beta-version/testflight-overview/).

## App Store

First use the TestFlight version for a few days on a real iPhone. The simulator
can't show whether reminders arrive on time with the app closed, in a Focus mode
or after a restart, and people will rely on that.

1. Put the [privacy policy](privacy-policy.md) and a support page with your
   contact details on the web. Apple requires both addresses.
2. Fill in the App Store page. [app-store.md](app-store.md) has the text and the
   answers to Apple's questions.
3. Add at least one [screenshot](https://developer.apple.com/help/app-store-connect/reference/app-information/screenshot-specifications/)
   from an iPhone, in a size listed there. Use made-up medications.
4. Choose the build, then Submit for Review.

## Time Sensitive Notifications

The app marks its reminders as time sensitive. iOS lets them through a Focus mode
only if the app also has the Time Sensitive Notifications capability. Without
it, they arrive as normal notifications.

The capability is off, because
[only paid accounts have it](https://developer.apple.com/help/account/reference/supported-capabilities-ios/)
and turning it on would break the free install above. To turn it on with a paid
account:

1. Turn on Time Sensitive Notifications for your App ID at Apple.
2. Add `ios/Runner/Runner.entitlements` with the key
   `com.apple.developer.usernotifications.time-sensitive` set to true, and set
   `CODE_SIGN_ENTITLEMENTS = Runner/Runner.entitlements` in the three Runner
   build configurations. Xcode does both when you add the capability.
3. The release workflow archives without signing, which leaves entitlements out.
   It would have to sign the archive too, so this needs work and a test.

## What is already set

- Built with the iOS 26 SDK, which Apple
  [requires](https://developer.apple.com/news/upcoming-requirements/?id=04282026a).
  Runs on iOS 15 and later.
- iPhone only. It can be installed on an iPad, where it runs in iPhone size.
  Support for iPad can be added later, after testing it there.
- The privacy manifests of the app and its plugins, and the answer to Apple's
  encryption question. CI checks these in every build on `main`.
