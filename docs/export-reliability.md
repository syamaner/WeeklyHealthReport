# Export reliability: why automatic Drive export stops, and what fixes it

Sections 1 to 4 are the diagnosis, written on 25 December 2026 against `d1678d12` before any fix; their line references and present tense describe that commit. Sections 5 and 6 describe the fix, which includes filling missing days up to 60 days back (5.5). Automatic export itself is specified in [background-export-v1.md](background-export-v1.md).

## 1. Summary

The evidence does not point to lost settings. The likely sequence is that Google stopped accepting the saved sign-in, the app misread that as a temporary fault, and reconnecting did not release the days that had piled up. Each step hides the one before it:

1. **The Google grant expires every seven days** while the Google Cloud project's publishing status is Testing (section 3.1). This is the likely trigger. It has to be confirmed in the Google console, which the repository cannot show.
2. **The app treats a refused sign-in as "try again later"** (3.2). It never says "sign in again" for automatic export.
3. **After eight tries each day is parked, and reconnecting does not release it** (3.3). Only new days upload.
4. **Reconnecting can also be mistaken for choosing a new folder** (3.4), which stops automatic export until it is confirmed again in Settings.
5. **Days older than seven days are never sent** (3.5), so an outage longer than a week always leaves a permanent gap.

An upgrade is not needed for any of these. It looks like the cause because a weekly expiry and frequent TestFlight builds fall close together, and because installing a build is when the app gets opened.

## 2. Evidence

- **Drive file times** (metadata only). Uploads had stopped **before** the last upgrade in the period, so that upgrade did not cause the outage.
- When uploads resumed, only that day's files were sent, although the seven days before it were inside the window and due. Cause 3.3 predicts exactly this. Turning automatic export off and on again would look the same (3.6), and Drive metadata cannot tell the two apart.
- An earlier, shorter interruption left the same pattern: the interrupted day was never finalised, later days were.
- **AppAuth 2.1.0 source**, `OIDAuthState.m`, `performActionWithFreshTokens`: when Google refuses a refresh, the action receives the original error, whose domain is `OIDOAuthTokenErrorDomain`.
- **Reproduction:** a coordinator test with a day at its retry limit, followed by the reconnect call, left that day unsent (`ReconnectRecoveryTests`).

Not verified: the project's current publishing status, and the state of the queue on the phone.

## 3. Causes

### 3.1 The Google grant expires after seven days (likely trigger, outside the code)

[google-drive-cloud-setup.md](google-drive-cloud-setup.md) (lines 51 and 109 to 114) keeps the project in Testing and records that a `drive.file` grant, refresh token included, then expires seven days after consent. [Google's documentation](https://developers.google.com/identity/protocols/oauth2) says the same, and exempts only name, email and profile scopes. No code change can extend that. Only the project owner can change the publishing status, in Google Auth Platform, Audience. Google lists `drive.file` as a [non-sensitive scope](https://developers.google.com/workspace/drive/api/guides/api-specific-auth). Its pages do not say whether a grant made during Testing keeps its seven-day limit after the change, so reconnect once afterwards.

### 3.2 A refused refresh is classified as temporary

`AppAuthDriveSession.classify` (`Packages/DriveExportKit/Sources/DriveExportOAuth/AppAuthDriveSession.swift:140`) recognises only two AppAuth errors. `invalid_grant` (token domain, code -10) falls through to `.indeterminate` (line 152). `DriveExportTransferAdapter.swift:334` maps that to `retryable`, so the `signInNeeded` block on line 335 is never reached and the status never asks for a sign-in. Two tests pinned this behaviour.

### 3.3 Reconnecting does not release days that used up their retries

After eight counted failures a day's track becomes `retryLimit` (`ExportRetryPolicy.afterAttempt`). `AutomaticExportSettingsModel.signedIn()` (`AutomaticExportSettingsModel.swift:314`) clears `signInNeeded` only. Because of 3.2 the outage never sets that block, so signing in clears nothing. Each parked day waits for its own Retry, and its queued file also stops the day from being read again.

### 3.4 Reconnecting the same account looks like a new destination

`DailyDriveSessionController.noticingRebinding` (line 518) compares the account and folder before and after connecting. The account is held in memory only (line 383) and is set after a successful Google request, so after an expired grant and a relaunch it is nil. Reconnecting the same account to the same folder therefore counts as a change, and every automatic kind is blocked until automatic export is confirmed again.

### 3.5 The window is seven days

`ExportDuePolicy.previousDays` is 7 (`ExportDuePolicy.swift:167`), and the [daily export contract](daily-export-contract.md) fixes it: automatic export "never backfills beyond the seven-day window". A longer window is a contract change.

### 3.6 Turning off and on forgets the start date

Disconnect turns automatic export off first (`DailyDriveSessionController.swift:1077`). Turning it on again sets `enabled_on` to today unless the stored record was still enabled (`AutomaticExportSettingsModel.swift:248`), so earlier days stop being eligible. This is what the contract says ("only days from the one on which the person turned it on"), but it makes Disconnect then Connect, a natural way to repair a sign-in, lose the gap.

### 3.7 A build that does not offer automatic export turns it off

This is the one real upgrade reset. When `WHRAutomaticExportOffered` is not `YES`, the first launch clears the switch and writes the consent record as off (`AutomaticExportPlatformSupport.swift:214`). Going back to an offering build does not restore it. Release builds from `main` have offered it since #587; Debug builds never do, so a Debug build installed over TestFlight with the same bundle identifier has this effect.

### 3.8 Nobody is told

The app has no notifications. A stopped export shows only on the Export and Settings screens.

## 4. Checked and not a cause

| Suspect | Finding |
|---|---|
| Sign-in not restored on a background launch | Restored at session construction, and again before each automatic token request (`AutomaticExportComposition.accessToken`, #621). |
| Settings lost by a renamed key or migration | The consent record is in the versioned queue document, the folder and bindings in versioned Keychain items. UserDefaults holds only a mirror of the switch and interval. No key was found renamed. |
| Keychain access group or class | Items use the app's default group and `WhenUnlockedThisDeviceOnly` (`DailyDriveKeychainStore.swift:39`). A locked phone makes a run wait; it does not lose the grant. Apple Health data is also unreadable while locked. |
| Background task identifiers | The three identifiers in `Info.plist` match `BackgroundExportPlatform.swift:19` to `21`. Handlers are registered at every launch, and missing requests are submitted again. After an update that needs the app to be launched once. |
| New scope or client identifier forcing consent | The scope has stayed `drive.file`. The client identifier comes from an untracked local file, so the repository cannot show whether a build used another one. |
| Bundle identifier change | The Keychain service is the bundle identifier, so a build under another identifier is a separate app with its own sign-in. |

## 5. Design of the fix

### 5.1 Root causes

| Cause | Change |
|---|---|
| 3.2 | `invalid_grant` is `expired`, so the kind blocks on `signInNeeded` after one refusal. Other token and network errors stay retryable. |
| 3.3 | `personSignedIn()` clears `signInNeeded` and resets attempts, as Retry does for one day. A run follows once any change of destination has been noticed, oldest day first. A refusal of the old session that arrives after the sign-in is ignored. The published bound on checking an unconfirmed upload (8) is not reset; **Check pending uploads** still resolves those. |
| 3.4 | A rebinding to the account and folder already confirmed is ignored. Another account or folder, or a binding that cannot be read, still asks for confirmation. |
| 3.8 | Alerts, status and **Fix now**, below. |

3.1 is outside the code. 3.5 and 3.6 needed a contract and consent change, which the owner approved on 25 December 2026 (5.5). 3.7 waits for a decision (section 6).

### 5.2 Alerts

- **Domain** (`ExportAlertPolicy`, pure): from the queue state, the time and the last alert record, returns whether export is healthy, the one problem to report, and the alerts to hold. No port, no framework, no new persisted queue field.
- **Application:** the coordinator exposes the assessment as values. It makes no request.
- **Infrastructure** (`BackgroundExport/ExportAlerts.swift`): the only file naming `UserNotifications`, behind a small consumer-owned protocol. The alert record is one versioned JSON value in UserDefaults holding the cause, its first alert and each file's last upload time (the queue forgets a day once it leaves the window). No health data, account or folder. An unknown version starts afresh.
- **Causes, most specific first:** local queue, sign-in, folder, Drive file, Drive refusal, app fault, nutrition source, an upload that could not be confirmed, days that ran out of retries, and no upload of a chosen file for more than 30 hours.
- **Throttle:** one alert when the cause changes, then one every 24 hours while it lasts. Recovery removes pending and delivered alerts.
- **Dead-man alert:** while export is healthy, the 30-hour alert is already scheduled with iOS and moved forward by each success. It therefore arrives even if iOS never runs the app again. A locked queue changes nothing already scheduled. Turning automatic export off removes every alert, even while locked, because it is decided by the switch. A queue that cannot be read also clears the switch (D9), but that is remembered separately: its alert stays, and if the queue reads again, for example after an update, the person is asked to confirm automatic export again. It never turns itself back on.
- **Permission** is requested only from Automatic export settings or the Export screen, never at launch.
- Alerts are scheduled on the phone and the app sends them nowhere (iOS may mirror notifications to a paired device). They add no destination, request or data category.

### 5.3 Status and Fix now

The Export screen shows the problem in words, the last successful upload of each file, the days still to send, and **Fix now**. Each file has one row: its last upload, then its automatic status when that adds something, then what wrote the Drive file. "Not sent automatically yet", or a "Sent automatically" that is the last upload itself, is left out beside the last upload, and a status time from another day carries its date. Fix now signs in again when that is the problem, and otherwise resets attempts, keeps any delay still running (it may be Google's `Retry-After`) and shows when it ends, and clears Drive, file and app blocks for every day, then runs. It never confirms a destination. A changed folder, a missing nutrition source and an unconfirmed upload each have their own action on the Automatic export screen; Fix now is offered only when it has something to do. Confirming automatic export again also clears a missing nutrition source.

### 5.4 After an update

The first launch of a new app version starts a run after three seconds, unless a task or change that iOS launched the app for has already finished one. It has the 20-second background budget, because iOS may have started the app itself. That run uses the existing path: restore the session, refresh the token, check the account, and send what is due. It adds no request type. The version counts as checked only when a run was not locked, cut short or merged into another.

### 5.5 Missing days up to 60 days back

The rules are in [background-export-v1.md](background-export-v1.md) 4.1. How they are met:

- **Which days are owed** (`ExportOlderDayPolicy`, pure). The queue forgets a finished day after about a week, so for older days the Drive registry on the phone says what is complete. It is read once per file, with no request. If it cannot be read, no older day is sent.
- **Order.** The previous seven days and today are read and uploaded first. Older days then go four at a time, oldest first, while the run has time. A run that ends with days owed asks iOS for another. A day that could not be read, or whose file could not be queued, is tried again after 24 hours, behind the others, so it never holds them back.
- **One day's problem stays on that day.** A folder or file problem on an older day is recorded as spent retries, which Fix now and Retry release.
- **A refill keeps the notes.** Exporting by hand lets the phone clear that day's notes. A later file for a past day therefore reads the one in Drive first and keeps its notes, for automatic export and on the Export screen alike. Today's file is read too when notes for the date were cleared or are held under another time zone. If that file cannot be read, or is not the one this iPhone sent, it is left as it is.
- **Existing users** keep the seven days until they confirm the new text. The start date survives turning off and on for the same account and folder.
- **No stored format changes.** Start dates are also kept in UserDefaults, so a file left out for a while is offered its date again.

## 6. Limits and open decisions

- **iOS decides when the app runs.** Nothing runs after a force quit until the app is opened, and Apple Health cannot be read while the phone is locked.
- **HealthKit does not tell an app that read access was denied.** A denied type looks the same as no data, so there is no alert for lost access.
- **Privacy policy:** nothing in it becomes untrue, but it does not mention optional notifications or the stored alert record. Wording is proposed in the pull request for the owner's review.
- **Published bound:** [privacy-and-egress.md](privacy-and-egress.md) states 8 attempts per file between verified uploads or a person's own action. Retry already started a new count for one day; a sign-in and Fix now do so for every day. The automatic bound is unchanged.
- **The registry is the phone's own record, not the folder.** A file deleted in Drive by hand is not noticed or sent again, and a phone without the registry sends the days again as new files.
- **Owner decisions, not implemented:** pausing instead of turning off under a build that does not offer automatic export (3.7); listing the Drive folder to find gaps; weaker Keychain protection. Each changes the export contract, the egress document, the privacy policy or the consent text.
