# TestFlight 0.3.0 (51)

Status: **0.3.0 (51) is the first build from `main` with automatic export offered by default** ([issue 587](https://github.com/syamaner/WeeklyHealthReport/issues/587), PR 588) and with the saved OpenRouter key checked on first use ([issue 586](https://github.com/syamaner/WeeklyHealthReport/issues/586), PR 589). The owner approved the merges and an internal TestFlight build on 1 December 2026. Build 50 was uploaded by another session from an earlier `main`, so this build takes 51; it follows [0.3.0 (49)](internal-testflight-0.3.0-build49.md). Exported with `testFlightInternalTestingOnly`, so App Store Connect never offers it to an external group or the App Store. Not yet checked on the device.

**`WHRAutomaticExportOffered` is `YES`** in the archived app's `Info.plist` and in the exported IPA, from the Release default in the repository. No offer override was passed on the command line.

## Before installing

- **Builds without the offer turn automatic export off** at the first readable moment (P3 D1). Build 50 was cut before PR 588, so if it was installed after build 49, check Settings › Automatic export after installing 51 and turn it on again if needed.
- Local Debug builds keep the offer off; they use a different bundle identifier, so they never replace this app.

## Upload receipt

| Item | 0.3.0 (51) |
| --- | --- |
| Uploaded | 2 December 2026 |
| Source | `main` at `bb19f497` (merge of PR 588, after PR 589 at `6c48a4e1`) |
| Bundle and version | `com.otherweather.ReportWeeklyHealth`, 0.3.0 (51) |
| Version overrides | `CURRENT_PROJECT_VERSION=51`, `WEEKLY_HEALTH_REPORT_BUNDLE_IDENTIFIER=com.otherweather.ReportWeeklyHealth`, `DEVELOPMENT_TEAM=MDNYU95CGT` |
| Executable UUID | `5BC3E80B-B5D7-32CA-84FF-156715A1C286` (arm64) |
| Uploaded IPA SHA-256 | `5e5ca1ff63316a51e69817d02bd9fcf5c0ea202f79a7fa6921964851a0dd80a8` |
| Delivery UUID | `6e9864d2-bf2f-4ba6-8f31-ba0e1a16c931` |
| `WHRAutomaticExportOffered` | `YES` in the archive and in the exported IPA (`plutil -extract WHRAutomaticExportOffered raw`) |
| Google Drive configuration | Present (no `MISSING` value in the IPA's `Info.plist`) |
| Processing | VALID (App Store Connect build id is the delivery UUID) |
| TestFlight | What to Test set (en-GB); in Internal Testing and not in External Testers |
| Signing of the uploaded IPA | Distribution: `beta-reports-active` true, `get-task-allow` false |

## CI at the merged heads

- PR 589 merged at `83178976` with all 21 checks passed.
- PR 588 merged at `77ea6e1a` on the owner's instruction with 20 of 21 checks passed. `FoodLedgerKit boundaries` never ran to completion: each attempt was cancelled because no hosted macOS runner was acquired (GitHub capacity notice); `Packages/FoodLedgerKit/Scripts/check-boundaries.sh` exited 0 locally at that head, and PR 588 changes no FoodLedgerKit file.

## What to Test

```
Automatic export is now offered in every TestFlight build (#587), not only in a special build. Builds without the offer (such as build 50) turn automatic export off, so check Settings › Automatic export after installing and turn it on again if needed.
The saved OpenRouter key is now checked automatically the first time you use it after the app starts (#586): web lookup, label photo and Confirm suggestions no longer need you to tap Revalidate in Settings. If the key is rejected, the app says so where you are and asks you to replace it.
To check: after restarting the app, run a web lookup or a label photo straight away; it should work without visiting Settings.
Also includes everything merged since build 49, including the Japan food catalogue.
```

## Still to do

- Device check by the owner: automatic export still on (or turned on again), and a web lookup straight after a restart works without visiting Settings.
- The P4 device run for issue 560 continues on this build.
