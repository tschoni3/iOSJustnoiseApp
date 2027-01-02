# iOS release verification

This checklist protects the currently published behavior while the app is prepared for Android. Automated checks are necessary but do not replace physical-device checks for NFC, Family Controls, schedules, or Live Activities.

For the previous App Store handoff, see [version 1.1.0, build 6](APP_STORE_1.1.0.md).

## iOS 1.1.3 (127)

Build the distribution archive with Echo enabled and internal onboarding replay disabled.

```sh
xcodebuild archive -project justnoise.xcodeproj -scheme justnoiseradio \
  -configuration Release -destination 'generic/platform=iOS' \
  -archivePath "$TMPDIR/JustNoise-1.1.3-127.xcarchive" \
  -disableAutomaticPackageResolution CURRENT_PROJECT_VERSION=127 \
  JUSTNOISE_ECHO=YES JN_FIRST_SESSION_REVIEW=NO
```

See the [welcome film credits](WELCOME_FILM.md) and [Echo checks](IOS_ECHO.md).
On an upgrade from 1.1.2, confirm old schedules stay inactive before the app
first opens. Check that the signed-in user can create a new mode and schedule.
If a session was already running, verify both scan and emergency recovery.

## One-command local check

Requirements: Xcode with an iOS simulator runtime and network access for the first Swift package resolution.

From the repository root, run:

```sh
bash scripts/verify-ios.sh
```

The command resolves the pinned `Package.resolved`, builds the `justnoiseradio` scheme in Release for the simulator, and runs its XCTest suite on the first compatible iPhone simulator. Override its defaults when needed:

```sh
IOS_SIMULATOR_ID=<simulator-uuid> \
DERIVED_DATA_PATH=<derived-data-directory> \
SPM_CACHE_PATH=<package-cache-directory> \
bash scripts/verify-ios.sh
```

The same script runs in GitHub Actions. CI caches only Swift package checkouts; Derived Data is deliberately rebuilt to expose integration problems.

## Before creating the release candidate

- [ ] Worktree is clean and the candidate commit is pushed.
- [ ] Pull-request CI passes on the exact candidate commit.
- [ ] `Package.resolved` changes, if any, were reviewed intentionally.
- [ ] Marketing version and build number are higher than the latest uploaded build.
- [ ] Release notes identify every intended user-visible change.
- [ ] No unreviewed UI, entitlement, privacy, URL-scheme, or capability change is present.
- [ ] `bash scripts/verify-ios.sh` passes locally.

## Archive and TestFlight

- [ ] Select the `justnoiseradio` scheme and a generic iOS device, then create a Release archive.
- [ ] Confirm the archive contains the app, widget, shield configuration, and focus-monitor extensions.
- [ ] Run Organizer validation and resolve every error before upload.
- [ ] Upload to App Store Connect and wait for processing to finish.
- [ ] Confirm version, build, export-compliance answers, privacy details, and release notes.
- [ ] Install the processed build from TestFlight; do not validate only an Xcode-installed build.
- [ ] Also upgrade one device from the current App Store version to exercise migration behavior.

## Physical iPhone smoke test

Record the device model and iOS version. Use a dedicated test account where deletion or purchases may be exercised.

### Launch, account, and navigation

- [ ] Clean install reaches the expected onboarding/sign-in route without a crash.
- [ ] On cold launch, verify the iOS storyboard shows the chrome glass wordmark on black from the first frame, with no white flash. Check that it stays centered and 25 points high without shifting or zooming. A single white reflection follows only the letter borders. The chrome glass finish stays still until the fade into the first screen. Check for flashes of another account's data and verify immediate access to recovery controls.
- [ ] Check that Reduce Motion shows the same static chrome wordmark with only a brief fade. VoiceOver and foreground resumes skip the launch animation, including a resume after backgrounding mid-animation.
- [ ] Neither Debug nor Release requests microphone or notification access at startup. Neither build offers recording, a journal or a weekly report.
- [ ] After sign-in, new users reach first-mode setup. Returning users see their own Home, Schedule and Timeline.
- [ ] Follow Terms of Use and Privacy Policy from both sign-in and Settings. Confirm the same documents open.
- [ ] On a test phone, create a mode and future schedule in A. Sign out, sign in as B and relaunch. Check that A's name, app choices, first-session guide, schedules and activity stay private and its scheduled block never starts. Return to A and confirm its setup and upcoming schedule resume.
- [ ] Attempt sign-out while scanning or blocked. Simulate auth expiry during a session and check the physical end scan, Emergency Unzap, Live Activity and history isolation before entering another account.
- [ ] Check an upgrade from 1.1.2 with a continuing login, plus signed-out and multi-account upgrades. Confirm unassigned setup never appears under a new login. Retain the original pairing and emergency credits.
- [ ] Check the privacy disclosures against the shipping binary and service configuration.
- [ ] Email and Google sign-in return to the correct signed-in screen.
- [ ] Relaunch, background/foreground, and force-quit preserve the expected session.
- [ ] All release navigation, settings, mode creation/editing, and sign-out work.
- [ ] Password recovery deep link opens the intended flow.
- [ ] Using a dedicated test account that contains modes, schedules, Signal/history data, and captures, delete the account and confirm the app reaches signed-out state.
- [ ] Force-quit and relaunch after deletion; no deleted account data, active restriction, pending schedule, Live Activity, notification, recording, or analytics identity may return.
- [ ] Sign in with a different account on the same device and confirm no data from the deleted account appears, while installation-owned onboarding, activation, and emergency state follow the documented retention policy.

### NFC, restrictions, and schedules

- [ ] Family Controls authorization and app/category selection complete successfully.
- [ ] A known NDEF tag starts a session and shields the selected apps.
- [ ] Check apps, websites and category restrictions on a small iPhone and with larger text. Check the white swirl, centered “THIS IS JUSTNOISE” heading, quoted name or plain fallback, Unzap instructions and single white **Be right back** button. Confirm there is no timer or counter.
- [ ] Confirm Be right back leaves restrictions active. Scanning the Zap from Unzap Phone ends the session and clears restrictions.
- [ ] Create, edit, enable, disable, and delete a schedule.
- [ ] On iOS, edit a different mode from the Home selection. Open Schedule, save a new entry, then cancel mode edits. Check the link, its disabled state and deletion against other modes in the Schedule tab.
- [ ] Complete three qualifying manual sessions on distinct dates. Check the suggested time, empty weekday picker, explicit save, cancellation, dismissal cooldown and account isolation.
- [ ] Verify the saved repeat blocks only the intended apps on the chosen day. Check the shield reads **THIS IS JUSTNOISE** and the paired Zap restores access.
- [ ] Save and re-enable a repeat less than 90 seconds before its first start. Check the first date shown, cancel and change the time, then confirm. Verify the skipped occurrence stays idle and the next selected day uses the original clock time. Reopening an already armed repeat in the last minute must preserve its start.
- [ ] With the app force-quit, a schedule starts at the expected time. Restrictions remain after the 20-minute monitor window until Unzap.
- [ ] Relaunching during an active NFC or scheduled session restores the correct state.

### Session completion and upgrade

- [ ] End a 19:59 Zap and a 20:00 Zap. Both enter History. Only the second presents mode, protected duration and Done. No score, recording action or journal prompt appears.
- [ ] Open a day in Timeline and check date, protected time and dot density. Verify old session totals after updating and saving another Zap.
- [ ] On a test device with a pending reminder, update and launch once. Editing a schedule must never re-create a reminder. Verify that a Sunday launch shows no weekly prompt.
- [ ] Upgrade with an old offline audio queue. Reconnecting must never resume uploads. Confirmed account deletion must still clear historical files and keys.
- [ ] Start a Zap, tap the life preserver, and cancel. Check that the timer, blocking and token count stay unchanged. On a dedicated test install, verify a confirmed emergency stop spends exactly one token and dismisses the Live Activity.
- [ ] On a dedicated test install, use Emergency Unzap after at least 20 minutes of Sleep. Compare the moon with a regular Sleep finish. Check for a still moon with Reduce Motion and no illustration after an emergency Focus stop. Both emergency summaries show “Session ended”, mode, duration and Done only. Verify no schedule or rating prompt appears.

### Extensions and system integration

- [ ] Live Activity starts, updates, and ends with a focus session.
- [ ] Manual and scheduled starts work with notifications denied. Check elapsed time on the Lock Screen and Dynamic Island after returning from the background.
- [ ] Denying and later enabling relevant permissions does not leave the app stuck.

### Visual and performance regression pass

- [ ] Compare the Release onboarding/sign-in, home, modes, history, and settings with the approved reference screenshots.
- [ ] Check the completion sheet on a small iPhone with a long mode name and larger text.
- [ ] Check light/dark appearance where supported, Dynamic Type, long labels, loading, empty, and error states.
- [ ] Cold launch and Timeline navigation remain responsive in Debug and Release.
- [ ] No new crash, hang, repeated permission prompt, or unexpected network error appears in device logs.

## Release evidence

Attach this evidence to the release PR or release record:

- Candidate commit, marketing version, and build number
- Successful GitHub Actions run
- Organizer validation and TestFlight processing result
- Device/iOS test matrix and tester name
- Known issues accepted for this release
- Final go/no-go decision

A release is ready only when automated verification passes and the physical-device checklist has no unexplained failure.
