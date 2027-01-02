# Mobile behavior contract v1

## First run · Time in dots

The iOS introduction uses the six screens in the [Refined example](../product/behavior/onboarding.v1.json).
A minute becomes half an hour. “Where do 70 years go?” introduces the lifetime
grid. A daily estimate from 1 to 16 hours colors
the corresponding share of 840 calendar months in an illustrative 70 years.
Eight hours of sleep account for the dim third. A possible reduction uses
half the daily hours rounded up to a whole hour, with 30 minutes as the
alternative for one hour. Only phone dots turn green. At five hours, three
hours instead would free 70 months, nearly six years. Illustrations bring
the difference back to today. Skipping the estimate goes straight to the
illustrations without suggesting a personal result. No usage data is read
or stored. Reduce Motion shows the final values and manual illustrations.

On iOS, Meet Zap offers How it works and Activate Zap. The unpaired Zap
tilts relative to the phone's initial position. Warm and white particles
drift around Zap at different speeds. They follow the tilt more slowly
than the disc, with the background light moving in the opposite direction.
Reduce Motion keeps the artwork still. Tapping the disc or Activate Zap starts the
same flow, centering the disc for the scan and requesting native Screen
Time access immediately if needed. Approval
opens the physical pairing scan when the app is active. While the native
scan sheet is visible, the disc stays centered and the lights keep drifting
with a soft breathing halo. Backgrounding, Reduce Motion and VoiceOver stop
this motion. Only a successful
new scan triggers the connection glow. The particles spiral behind the
stationary Zap and disappear before the glow. One continuous vibration follows the light to full
intensity in 80 ms and fades with it over 940 ms. If the animation is
skipped or continuous haptics are unavailable, the app requests one
short impact instead. The app plays no connection sound, including in
the iPhone review build.
Restoring an existing pairing or returning after an interruption never
replays the effect. Reduce Motion skips the visual pulse. Denial offers
a retry or Settings. Existing access skips the permission prompt. Closing
the video does not start activation. Canceling a scan keeps the user on
Meet Zap. Pairing does not block anything. The connection animation shows
only “Your Zap is connected” above the artwork and leads straight to
sign-in. Zap stays in place through the pulse. The artwork and confirmation
fade together into the first frame of the welcome film. The expanding
light never resizes the ring. In iOS setup and onboarding review,
the centered wordmark stays in place as the film fades in.
“Welcome to Justnoise” appears above the sign-in options. A silent,
bundled loop shows what people can do with the time they get back.
Reduce Motion, VoiceOver, Low Power Mode and playback failures keep the
first frame still. Returning logins and email forms keep their existing
backgrounds. This presentation change is specific to iOS.
A paired installation that lost access
can recover with an explicit tap. After sign-in, Create your first mode
opens directly on the app selection for Focus. When authorized, suggested
apps appear in a vertical list with their iOS icons beside their names.
Icons stay in place while taps update the checkmarks and local count.
Browse all apps opens the system picker with those choices selected.
The picker also works without suggestions and preserves categories and sites.
Only Save mode with targets commits the selection. Cancel and relaunch
preserve saved targets. The first-session guide starts blocking with
another scan, shows a dotted timer and invites the user to test an app.
While the system scanner is open, the play screen or timer stays in place.
The first session stays in setup until the end scan. Canceling a scan or
reading an invalid tag leaves the timer running. Relaunching during the
same guided session restores the timer. A successful “Scan to end session”
unblocks the apps, saves the session and finishes onboarding directly on
Home, without a schedule or rating prompt. Home stays mounted behind
the first-session guide so its dismissal cannot reveal the active-session
screen. Closing the guide manually still exposes the live controls. Closing
before the first start keeps the saved mode associated with setup. Starting
that mode from Home and ending it with a scan also completes setup.
When a session clock is available, both the guide and Home disable the end
action for the first three seconds. A missing clock never blocks recovery.
Emergency stops and later
sessions keep their usual completion behavior.

Android keeps its fixed five-hour and 90-minute waking-year comparison,
mode suggestions and installed app selection before pairing. Its dedicated
Accessibility disclosure, affirmative consent and system settings follow
pairing. The Android first-session guide starts with a scan prompt, then
shows elapsed time and invites the user to check a selected app.

Both platforms use native OS permission and NFC dialogs. Account providers,
email confirmation and recovery follow the actual platform responses. A
canceled or rejected start scan keeps the current step. Existing emergency
access and completion receipts stay available. Completed installations keep
their existing state and modes.

### Google sign-in on iOS

The iOS sign-in screen and onboarding review use the same AppAuth request
for Google identity and email only (`openid email`). The app asks for
online access and disables combining previous grants. If Google reports
other permissions, the app stops before sending credentials to Supabase.
The installed app and the local review use separate authorization sessions.
The Android hosted sign-in flow is a separate adapter.

On a real iPhone, verify sign-in with a new Google account and then an
account with previous grants. Check what Google requests at sign-in
separately from existing access listed in Google Account settings. Verify
cancel, retry, sign-out and sign-in as a different user. Changing a request
does not revoke a previous grant.

## Shuffle with Echo on iOS

During an active Zap, signed-in users with Screen Time access can rub the Zap
to open the [card deck](IOS_ECHO.md) in both Debug and Release. It flips like
the idle carousel without switching modes. Faster rubbing strengthens the
glow and vibration. Slower movement softens both. The glow fades on a pause.
Lifting while moving lets the disc coast in the same direction until upright.
Faster swipes spin longer and taper smoothly to a stop.
Only sustained rubbing inside the disc contributes to the unlock. The **Discover Echo**
accessibility action opens the same deck. Taps and long presses keep their usual
actions. Echo never appears automatically. Reopening Echo resumes an unfinished
round. A completed round stays retired for that Zap across app restarts.
The deck has 20 events and allows one redraw per Zap.
Four creative cards offer an optional AI ending after consent. Offline play,
sketches and reactions work locally. Previously saved Gems remain readable.
The [iOS contract](../product/behavior/echo-ios/contract.v1.json) describes the
deck. Android and the existing server API are unchanged.

## iOS launch · Build 125

The iOS launch storyboard shows the chrome glass JustNoise wordmark on
black from the first frame. It stays centered and 25 points high throughout
the handoff and reveal. Once the first screen is ready, a single white
reflection moves along the letter borders while the chrome glass finish
stays still. The wordmark then fades into the first screen. Reduce Motion
keeps the same static chrome wordmark and uses only a brief fade.
VoiceOver and foreground resumes skip the animation. The reveal must never
expose a previous account or delay access to recovery controls.

## Focus app cleanup · December 25

Both configurations open the same Zap screen. The timer, manual start, NFC stop,
Emergency Unzap, app restrictions, schedules and session history remain available.
On iOS, Home, Schedule and Timeline share a bottom tab bar while idle. Settings
opens from the gear at the top right of each tab. Swiping the disc still changes
modes. While idle, Zap follows the phone's tilt by up to three degrees
around a fixed center. Tracking pauses during swipes, scans, overlays,
backgrounding and active sessions. Reduce Motion and VoiceOver keep it still.
Reads and retries apply only to the original action and session. A schedule
taking over during a Start scan must never be stopped by that read.
On the session summary the actions stay visible while longer content scrolls.
Idle swipes use light vibration during movement and a selection
tick when the mode changes. Manual and scheduled starts return to the session, hide the tabs and
replace Settings with the life preserver. Home fades into the timer at full size,
keeping Zap in place on standard iPhone layouts. Reduce Motion switches immediately.
Only confirming Emergency Unzap spends
a token. After the session, the idle screen returns to Home. A day shows the date and protected time. The density rules below
remain unchanged. No reflection count, journal, weekly review, personality type,
recording, AI comment or percentage boost is part of the focus flow.

On iOS, choosing a configured mode returns to Home immediately. Its row shows
the name and color, with a checkmark on the selected mode. The outline pencil
opens the editor without switching modes. The editor shows the selected apps,
categories and sites with separate counts. Empty modes show “Choose apps to block”.
Choosing an empty mode or trying to start one opens the system app picker.
Cancelling leaves the selection unchanged.
After a failed session scan, retry is available for the same action and
session only. Cancelling a scan stays silent. The schedule editor previews
the draft in local time and flags disabled schedules. Opening a mode editor
from a draft preserves the unsaved schedule fields.

On iOS, the one-time picker starts at the first five-minute slot that leaves
time to register with Device Activity. If the time expires while the editor is
open, the user reviews a new date and time before saving. An expired one-off
needs a new date to run again. A repeat keeps its chosen local time. If the
next occurrence is too close to register, show the next eligible date and
time before saving or re-enabling. The user can change the time instead.
An already registered start stays in place. A weekly plan can start on the
same weekday next week. Changing the set of weekdays updates the monitor even if the
next start stays the same. If saved schedules cannot be read, the app keeps
the original data, blocks edits and mode deletion, and offers a retry.

The iOS Lock Screen Live Activity shows the Zap, mode name, elapsed timer and
scan instruction. New activities use the mode color at session start. Older
activities without color data use a neutral background. Finishing a session
freezes its matching activity at the completed duration and requests immediate
removal. A quick restart ignores activities being closed.

On iOS, Home and Timeline count overlapping protected seconds once. Each daily
slice must last at least a minute to appear in the completed daily total.
Timeline keeps the individual session rows. All-time totals in the year view
include shorter intervals and count each original Zap. Open the year view
from the month name.

On iOS, sessions under 20 minutes return directly to Zap. Sessions of at
least 20 minutes show the mode, protected duration and Done. Regular finishes keep the
mode illustration, optional schedule offer and existing review policy.
After Emergency Unzap, Sleep, Rest, Bedtime and Nap keep the same moon
animation as a regular finish. Reduce Motion keeps the moon still. Other
emergency finishes omit the illustration. All emergency summaries use
“Session ended” and offer only Done, with no schedule or rating prompt.
No weekly or streak prompt follows.
Older session records retain their original data on append. In addition to ID,
start date, duration and optional mode name, iOS can store a local mode ID and
whether a session qualifies as a manual start for repeat suggestions. Missing
metadata excludes the record from matching and leaves it visible in Timeline.
Legacy recordings remain covered by account deletion.

No app reminders or scheduled nudges. On iOS, launch cancels the three legacy
reminder identifiers without requesting notification permission. Schedules use
Device Activity independently of those reminders. Both platforms retain the live
timer. iOS uses ActivityKit. Android uses only an eligible silent Live Update
with no regular notification fallback. Android exact alarm access remains
separate from Live Update permission.

## Earlier platform decisions

Contract version: 1.0.0

This document describes observable Justnoise behavior that should remain consistent across iOS and Android. It separates portable product rules from platform adapters. It characterizes the published iOS direction without turning framework quirks or unverified schedule behavior into permanent requirements.

The rules below are the target contract. They are not a claim that the current iOS implementation already conforms. The rule-level audit later in this document keeps known gaps visible until native code and device evidence close them.

## Shared language

- **Zap**: the physical NFC item and the primary product interaction.
- **Mode**: a named selection of targets the user wants restricted.
- **Target**: an application, application category, or website/domain where the platform supports that target type.
- **Focus session**: a period during which the selected mode is active.
- **Blocked surface**: the interruption shown when a user tries to access a restricted target. The current iOS shield is system-owned and configured by Justnoise; the Android Gate 0 overlay candidate would be rendered and owned by Justnoise.
- **Capability**: a permission or system facility required to perform an action.

## Portable domain rules

### Modes and target selection

1. A mode has a stable identifier, a user-editable name, and a target selection.
2. A target selection is valid when at least one supported application, category, or website/domain is selected.
3. Create, edit, scheduling, and session-start validation must use that same non-empty rule. A website-only selection is not empty.
4. Removing a mode must not leave a schedule silently pointing to usable but missing mode data. The UI must prevent, repair, or clearly report the invalid schedule.
5. Platform selection tokens stay inside the platform adapter. Portable state stores stable product identifiers or an adapter-owned opaque selection reference.

The `targetSelectionValidity` cases in `product/behavior/portable-fixtures.v1.json` are executable examples of rule 2. Both native domain-test suites must consume or faithfully map every case, including `website-only`.

### Focus-session lifecycle

The portable states are `idle`, `starting`, `active`, `stopping`, and `failed`.

1. Starting requires an existing mode, a non-empty selection, and an available/authorized restriction capability.
2. A successful start records the mode identifier and start instant, applies all supported selected targets, and exposes `active` state.
3. A failed start must not claim that the phone is Zapped. Preserve a recoverable prior state and show a useful error.
4. While active, elapsed time is derived from the recorded start instant rather than accumulated timer ticks.
5. A successful stop clears every restriction applied for the session, ends any active-session system surface, and records a non-negative duration.
6. Relaunching must reconcile persisted product state with the platform adapter before presenting a definitive active/idle claim.
7. The current iOS product has a three-second accidental-stop guard. Treat three seconds as v1 portable behavior unless a product-contract change intentionally removes it.
8. Emergency Unzap is a recovery path: it is available only during an active session, consumes one available token, and must clear restrictions through the same stop path. Token replenishment is not defined by v1.

The boundary cases for rule 7 are frozen in `product/behavior/portable-fixtures.v1.json`; exactly 3,000 elapsed milliseconds is allowed to stop.

### Zap activation and scanning

1. Activation accepts only a recognized Zap payload. Unknown, malformed, canceled, or duplicate reads do not activate or toggle a session.
2. With no active session, an accepted session-toggle scan starts the selected mode after capability validation.
3. With an active session, an accepted session-toggle scan stops it after the accidental-stop guard.
4. A scan session handles at most one accepted read and exposes cancel, unavailable, busy, invalid, and unauthorized outcomes without changing restriction state.
5. Authorized hardware identifiers and payload-validation details are security configuration, not portable copy or source-controlled product examples. Raw Zap payloads must not be sent to analytics. Before platform parity is claimed, each native adapter must document how authorized identifiers are provisioned, migrated, rotated, and kept out of telemetry.

The identifier-free `zapReadHandling` fixtures freeze authorization and duplicate-read outcomes without publishing a real Zap payload. The `sessionLifecycle` fixtures then apply those outcomes to idle/active state, selection validity, capability availability, and the three-second stop guard.

### Shield copy and presentation

1. The title is the keyed value `shield.title`.
2. The message uses `shield.item.message` and replaces `{appName}` with the best display name supplied by the platform.
3. Missing or blank display names use the application or website fallback copy as appropriate. The literal text `{appName}` must never be shown to the user.
4. The primary action label uses `shield.primaryAction`.
5. The shared visual intent is a deep-charcoal blocked surface, high-contrast white title, softer secondary message, and a white primary button with dark label. The system-owned iOS shield may constrain layout, font, icon, or action behavior. An Android accessibility-overlay candidate is app-rendered, so Justnoise owns its layout and accessibility even though Android authorizes the overlay window.
6. The shield must remain legible with long names and accessibility text settings. Pixel identity between platforms is not required.

The exact application and fallback substitutions are frozen in the `shieldMessageRendering` fixtures. Trim a candidate display name before deciding whether to use a fallback; the literal placeholder must not survive rendering.

### Schedules: portable identity and safety only

Current iOS storage has a stable identifier, name, mode identifier, Foundation `Date`, integer weekdays using `Calendar.current` values (`1` for Sunday through `7` for Saturday), enabled state, and an optional last-fired `Date`. Scheduling code later extracts local components from those absolute dates. That mixed representation is an implementation fact, not a cross-platform date/time contract.

A future portable schedule contract must use these named weekday identifiers instead of platform calendar integers: `monday`, `tuesday`, `wednesday`, `thursday`, `friday`, `saturday`, and `sunday`. The same reserved set appears in `product/behavior/portable-fixtures.v1.json`. The identifiers do not decide locale-specific display order or which day starts a displayed week.

The following rules are safe to share now:

1. A schedule cannot apply restrictions without a resolvable mode and non-empty target selection.
2. Disabled schedules do not start sessions.
3. One-time and repeating schedules remain distinguishable in persisted data and UI.
4. Any eventual time-zone, daylight-saving, reboot, force-stop, and permission-revocation outcomes must be explicit and tested on each platform before schedule parity is claimed.

The following are **not frozen as v1 product behavior** because current iOS behavior is not yet sufficiently characterized:

- Whether multiple enabled schedules are armed simultaneously or only the next candidate.
- The intended scheduled-session duration and who owns the stop action.
- Collision rules between manual and scheduled sessions.
- Missed-fire/catch-up behavior after reboot, force-quit, time-zone changes, or revoked permission.
- Exact lead-time adjustment and the current implementation’s narrow monitoring window.
- Whether a one-time value is an absolute instant or a local wall date/time plus a named time zone.
- Whether a repeating value retains its creation time zone or follows the device’s current time zone.
- How nonexistent and repeated local times at daylight-saving transitions behave.
- Which calendar is used for date input and persistence, and whether week display order follows locale.

Do not reproduce those implementation details on Android as guesses. Resolve each item with tests and a product decision first. This contract intentionally makes no daylight-saving or time-zone choice yet.

#### iOS schedule entry points

Edit Mode links to schedules by saved mode ID. Include disabled links, apply
changes by schedule ID and leave unsaved mode edits in place. Creating a mode
remains separate. An unreadable schedule store requires recovery before editing.

On completion, iOS can suggest a repeat time for the same account and mode after
three qualifying manual starts on distinct local dates in the seven dates ending
on the latest start. Count starts within 30 minutes either side of that start
across midnight. Count durations from 20 minutes to under 24 hours. Exclude
emergency, setup, review, scheduled and unidentified sessions. Suppress offers
for an upcoming enabled schedule, missing targets or unreadable storage. Offer
only one scheduling action. After dismissing a repeat offer, pause offers for
that mode for seven days. The local matcher suggests a five-minute clock time.
The user must select weekdays and save. No history or mode details are sent for
matching. These iOS entry points leave Android and both scheduling engines unchanged.

### Persistence, account boundaries, and deletion

1. Signed-in identity and local signed-in UI state must reconcile to one authoritative session outcome.
2. Product data from one account must not appear for a different account on the same device.
3. Account deletion must either remove or deliberately retain every local and remote data category according to the published policy. Partial cleanup cannot be treated as complete deletion.
4. Audio capture ownership must be singular: a successful save leaves one owned recording; cancellation and failure remove unowned temporary files.

iOS 127 keeps device-wide setup from 1.1.2 on disk outside the active stores. Users upgrading directly from 1.1.2 recreate modes and schedules. Login, analytics, scheduled uploads and account history cannot establish who created those settings. Only an interrupted migration with an existing account claim can resume for the same authenticated account. Existing account-specific setups remain available to their owners. The monitor requires an active workspace owner before starting a new block. A running session without a known owner keeps its recovery controls until it ends. Verify both idle and running sessions on an upgraded phone.

These are portable safety rules. The concrete cleanup and storage implementations remain native adapters.

## Platform adapters

| Product capability | iOS-only implementation today | Android contract status |
| --- | --- | --- |
| Select apps/categories/domains | Family Controls | Gate 0 selection mechanism unresolved |
| Apply restrictions and blocked surface | Managed Settings plus a system-owned shield | Consumer-device mechanism unresolved; Gate 0 candidate is app-rendered |
| Background schedule callback | Device Activity extension | OEM-safe scheduling mechanism unresolved |
| Read Zap | Core NFC NDEF session | NFC adapter plausible; device verification required |
| Active session on lock screen | ActivityKit Live Activity/widget | Native ongoing notification likely; presentation may differ |
| Shared extension state | App Group `UserDefaults` | No direct equivalent required; use native persistence/IPC |

Adapters may expose `unsupported`, `permissionRequired`, `permissionDenied`, `temporarilyUnavailable`, and `available`. UI must use those outcomes rather than pretending a capability succeeded.

## Current iOS conformance audit

Baseline: this repository state, including the mobile-contract foundation, portable Zap rules, and fail-closed account-deletion cleanup, audited 2026-07-22. “In code” is not physical-device evidence. Update this table in the same pull request that closes a gap.

| Rule | iOS status | Evidence and remaining work |
| --- | --- | --- |
| SEL-01: applications, categories, and websites all satisfy the same non-empty rule | **Conforms in code; device evidence required** | Create, edit, picker, schedule-save, schedule-candidate, and session-start validation use one rule that includes `webDomainTokens`. Native tests decode every shared `targetSelectionValidity` fixture, including `website-only`; actual website restriction still requires a Family Controls device check. |
| MODE-01: deleting a mode cannot silently orphan a schedule | **Does not conform** | Edit-mode deletion removes the mode directly. Existing schedules may retain that mode identifier and display “Unknown Mode”; no prevent/repair decision is implemented. |
| NFC-00: authorized identifiers are privately configured and raw payloads never enter analytics | **Partial; provisioning unresolved** | Accepted raw payloads are no longer sent to analytics, and tests use synthetic identifiers. The compatibility allow-list still source-controls three shipped payload strings; provisioning, migration, rotation, and secret-storage policy remain required before parity. |
| NFC-01: activation accepts only a recognized Zap payload | **Conforms in code; device evidence required** | Activation now requires a well-known NDEF Text record, UTF-8 payload, and the shared compatibility allow-list. Native tests cover authorized, unauthorized, malformed, wrong-record-type, UTF-16, and canceled outcomes; real authorized/unauthorized Zap evidence remains required. |
| NFC-02: session-toggle scans accept only a recognized Zap payload and handle at most one accepted read | **Conforms in code; device evidence required** | Session toggle uses the same strict parser and allow-list as activation, chooses at most one mutation-eligible result, and ignores duplicate accepted callbacks. Native tests decode every identifier-free `zapReadHandling` fixture; repeated physical scans remain on the device checklist. |
| SESSION-01: accidental stop is blocked before three seconds | **Conforms in code; device evidence required** | Manual scan entry and the toggle path use one `AccidentalStopGuard`. Native tests decode the shared threshold and verify that 2,999 ms is rejected while 3,000 ms is accepted; a real-device Zap check remains required. |
| SHIELD-01: display-name substitution, fallback copy, and white action | **Conforms in code; device evidence required** | The shield configuration substitutes the platform display name or fallback, uses the approved two-line template, and configures a white primary action. Long names and real shield rendering remain on the device checklist. |
| ACCOUNT-01: sign-out/account deletion prevent cross-account local-data leakage | **Partial; deletion conforms in code; sign-out and device evidence remain** | Account deletion is remote-first and fail-closed: it durably marks cleanup before local mutation, quiesces restrictions, Live Activities, Signal work, and analytics, clears the inventoried account-owned defaults and capture files, retains only installation-owned activation/onboarding/emergency state, and retries interrupted cleanup before product hydration. Native tests cover failure, retry, late async results, analytics queues, extension races, path containment, and preservation. Ordinary sign-out still leaves globally stored product data, and per-user namespacing is the next required change. |
| AUDIO-01: one owned file after save; no unowned file after cancellation/failure | **Conforms in code; device evidence required** | Capture audio ownership is crash-safe in code after PR #8 (merge `a81c8aa3a6f3903d348e5a5a877f4f64e43f8ddd`): drafts are moved into `CaptureClips`, cancellation removes owned drafts, and durable pending markers recover interrupted commits. The merged verifier passed 22 simulator tests; record/cancel/save/relaunch still requires physical-device and TestFlight evidence. |
| SCHEDULE-01: a schedule requires a resolvable mode with non-empty targets | **Partial** | New schedule Save rejects a missing or empty mode, and bridge candidate selection excludes schedules whose modes are missing or empty. Mode deletion can still leave a persisted orphan and does not synchronously prove that a previously copied arm payload was cleared, so this row is not closed. |
| SCHEDULE-02: disabled schedules do not start | **Partial; device evidence required** | The coordinator filters enabled schedules and rebalances after mutations, but background/extension behavior has not passed the physical matrix. |
| SCHEDULE-03: one-time versus repeating stays distinguishable | **Conforms in persisted shape only** | An empty integer weekday array represents one-time and a non-empty array represents repeating. The temporal meaning is still unresolved and the integer encoding is iOS-only. |
| SCHEDULE-04: date, weekday, duration, collision, missed-fire, and recovery semantics | **Unresolved** | iOS currently arms only the earliest enabled candidate and uses a narrow interval. Those behaviors are not accepted portable product decisions and must not be copied to Android yet. |

Closing a row requires a native behavior test where feasible and the listed physical-device evidence where the rule crosses NFC, Screen Time, background execution, storage, or system UI.

## Physical-device-only verification

The following cannot be signed off by simulator/unit tests alone:

- Real Zap activation, valid/invalid tag reads, repeated scans, and interruption handling.
- Restriction application and release for apps, categories, and websites.
- Shield display name substitution, fallback names, white primary button, and long-name layout.
- Schedule execution while the app is backgrounded, force-quit, after reboot, and across a local-time change.
- Live Activity/ongoing notification lifecycle and lock-screen presentation.
- Permission denial, later enablement, revocation during a session, and recovery without lockout.
- Account deletion followed by a different account on the same device.
- Recording cancellation, successful save, relaunch playback, and storage growth after repeated captures.

Use `docs/RELEASE_VERIFICATION.md` for the iOS release checklist and `docs/ANDROID_GATE_0.md` before committing to the Android restriction implementation.

## Parity definition

Parity means the same user intent, state transition, safety outcome, keyed copy, and semantic visual hierarchy. It does not mean identical framework APIs, navigation chrome, permission screens, typography metrics, or system-owned surfaces.

A platform is not “implemented” when it only renders the screen. It must also pass its capability, persistence, recovery, and physical-device checks, or visibly report that the capability is unavailable.
