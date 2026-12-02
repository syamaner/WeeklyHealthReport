# TestFlight 0.3.0 (49)

Status: **0.3.0 (49) is the first build with automatic export offered** ([issue 560](https://github.com/syamaner/WeeklyHealthReport/issues/560), P4). The owner gave the P4 approval for this build number on 30 November 2026, after reading the consent text, and asked for it before the seven-day diagnostic run and the P2 Debug-route steps had finished. It was uploaded the same day on the owner's yes, and added to the Internal Testing group with the What to Test text below (en-GB) on the same yes. It was exported with `testFlightInternalTestingOnly`, so App Store Connect never offers it to an external group or the App Store (P3 D2). The owner turned automatic export on the same evening; the Drive revisions on 1 December 2026 showed the previous day's files finalised after 10:00 and today's health file sent about hourly. Superseded by [0.3.0 (51)](internal-testflight-0.3.0-build51.md), the first build from `main` with the offer on by default.

**`WHRAutomaticExportOffered` is `YES`** in the archived app's `Info.plist` and in the exported IPA, set by `WHR_AUTOMATIC_EXPORT_OFFER=YES` on the `xcodebuild` command line only (P3 D1). The repository is unchanged: every other build from `main` stays `NO`.

## Before installing

- Same source as [build 48](internal-testflight-0.3.0-build48.md); the executable is byte-identical (same UUID). Only the offer value in `Info.plist` differs.
- **Turning automatic export on pauses the diagnostic's own reads:** while it is on, the diagnostic records each due item as `not_attempted.automatic_export` (P3 D19). With automatic export off, build 49 behaves as build 48.
- **Going back to an offer-off build** (48 or later from `main`) turns an enabled automatic export off at the first readable moment and keeps any held items under the off rules (P3 D1).

## Upload receipt

| Item | 0.3.0 (49) |
| --- | --- |
| Uploaded | 30 November 2026 |
| Source | `main` at `22405bbe` (merge of PR585; all 20 checks on that commit passed) |
| Bundle and version | `com.otherweather.ReportWeeklyHealth`, 0.3.0 (49) |
| Version overrides | `CURRENT_PROJECT_VERSION=49`, `WEEKLY_HEALTH_REPORT_BUNDLE_IDENTIFIER=com.otherweather.ReportWeeklyHealth`, `DEVELOPMENT_TEAM=MDNYU95CGT`, `WHR_AUTOMATIC_EXPORT_OFFER=YES` |
| Signing team | `MDNYU95CGT` |
| Executable UUID | `841E2027-F2BB-33A3-A506-AA166E4F9225` (arm64, as build 48) |
| Uploaded IPA SHA-256 | `87221f8d568cd4e16958596aebe85fa461c16829a5bd7e6a740d632905960169` |
| Delivery UUID | `d96b303c-3c0f-4d87-8907-ff8cb7f54082` |
| Processing | VALID (App Store Connect build id is the delivery UUID) |
| TestFlight | What to Test set (en-GB); in Internal Testing and not in External Testers, confirmed through `GET /v1/betaGroups/{id}/relationships/builds` |
| `WHRAutomaticExportOffered` | `YES` in the archive and in the exported IPA (`plutil -extract WHRAutomaticExportOffered raw`), as the P4 approval for build 49 allows |
| Google Drive configuration | Present (the archive's Info.plist has no `MISSING` value; the Google client values are set) |
| Signing of the uploaded IPA | Distribution: `beta-reports-active` true, `get-task-allow` false |

Method: as for build 48, with the offer set on the command line.

## What to Test

```
Automatic export is offered in this build (#560 P4). In Settings › Automatic export, read the consent screen, choose the health file, the food file or both and how often today's files may be sent (1 hour, 4 hours or once a day), then turn it on. Files go to your Export folder in Google Drive when iOS lets the app run and the iPhone is unlocked; there is no fixed time. Yesterday is sent again as a complete day after 10:00.
To check: after a day, compare a file it sent with a manual export of the same day in Developer tools. Turning it off stops further reads and uploads; files already sent stay in Drive.
While automatic export is on, the background export diagnostic makes no reads of its own and records "not attempted".
Otherwise the same as build 48.
```

## Still to do

- The P4 device run (spec 10.4): turn automatic export on, use the phone normally, and compare the Drive files with manual exports through Developer tools; HealthKit values are compared on the device by the owner.
- The P2 owner steps still open: the Debug synthetic route (D14 reachability), the 1, 8 and 32 MiB timings and the 32 MiB decision.
- Issue 560 closes after the P4 device run.
