# TestFlight 0.3.0 (48)

Status: **superseded by [0.3.0 (49)](internal-testflight-0.3.0-build49.md) the same day, and later by [0.3.0 (51)](internal-testflight-0.3.0-build51.md).** It was uploaded on 30 November 2026 on the owner's request, processed as VALID and added to the Internal Testing group the same day on the owner's yes, and given the What to Test text below (en-GB) on a further yes. It was exported with `testFlightInternalTestingOnly`, so App Store Connect never offers it to an external group or the App Store. The owner ran a manual export on it successfully.

**Automatic export is not offered in this build:** `WHRAutomaticExportOffered` is `NO` in the archived app's `Info.plist` (the P3 release step, [background-export-v1-p3.md](../background-export-v1-p3.md)). This build makes no automatic Drive request and shows no Automatic export row.

## Before installing

- **Updating from build 47 keeps the background export diagnostic run.** P3 leaves the diagnostic's capture and log unchanged while automatic export is off (D19, revision 4); its delivery marker moves to the shared key `background-export.delivery-enabled.v1` at first use. Check the diagnostic screen after updating.
- No store migration since [build 47](internal-testflight-0.3.0-build47.md).

## Upload receipt

| Item | 0.3.0 (48) |
| --- | --- |
| Uploaded | 30 November 2026 |
| Source | `main` at `22405bbe` (merge of PR585; all 20 checks on that commit passed) |
| Bundle and version | `com.otherweather.ReportWeeklyHealth`, 0.3.0 (48) |
| Version overrides | `CURRENT_PROJECT_VERSION=48`, `WEEKLY_HEALTH_REPORT_BUNDLE_IDENTIFIER=com.otherweather.ReportWeeklyHealth`, `DEVELOPMENT_TEAM=MDNYU95CGT` |
| Signing team | `MDNYU95CGT` |
| Executable UUID | `841E2027-F2BB-33A3-A506-AA166E4F9225` (arm64) |
| Uploaded IPA SHA-256 | `195f71d6748505082a362020773ad6379978ca946a0c93eefc8df6e9b15e623c` |
| Delivery UUID | `e962b0bb-7b0b-469a-a058-23fc799a4b39` |
| Processing | VALID (App Store Connect build id is the delivery UUID) |
| TestFlight | In Internal Testing and not in External Testers, confirmed through `GET /v1/betaGroups/{id}/relationships/builds`; What to Test set (en-GB) |
| `WHRAutomaticExportOffered` | `NO` in the archive and in the exported IPA (`plutil -extract WHRAutomaticExportOffered raw`) |
| Google Drive configuration | Present (the archive's Info.plist has no `MISSING` value; the Google client values are set) |
| Signing of the uploaded IPA | Distribution: `beta-reports-active` true, `get-task-allow` false |
| Background modes | `fetch` and `processing`, with the three `background-export` task identifiers (refresh, probe, upload); HealthKit background delivery entitlement present |

Method: as for [build 47](internal-testflight-0.3.0-build47.md), from a detached worktree of `main` with the local Drive and signing configuration copied in, exported locally and uploaded with `xcrun altool`. The first `altool` run stalled before transfer for ten minutes and was stopped; the second completed.

## Changes since build 47

- **Recipes follow-ups** ([PR583](https://github.com/syamaner/WeeklyHealthReport/pull/583), issue 582): the recipe amount field shows "Amount not valid" for 0, a negative number or text, and "No amount entered" only for an empty field; the estimate label hides without a valid amount; recipe ingredient values in the food export are scaled in the same order as the summary (goldens unchanged).
- **Background export P2** ([PR584](https://github.com/syamaner/WeeklyHealthReport/pull/584)): before Export sends, a submitted or uncertain upload with other bytes is checked against Drive by hash inside the person's Export action, so it no longer blocks; a locked Keychain is reported as such; Cancel is recorded even before the upload starts. The queue, lane and transfer machinery are built but make no automatic request.
- **Background export P3** ([PR585](https://github.com/syamaner/WeeklyHealthReport/pull/585)): automatic export, the shared background platform for the diagnostic and automatic export, egress part B and the privacy policy dated 30 November 2026. All of it sits behind the offer, which is off in this build.

## What to Test

```
Background export diagnostics (#560) carry on unchanged; updating from 47 keeps the run and its log.
Manual export (#560 P2): before Export sends, a file whose earlier upload was left uncertain is first checked against Drive, so it no longer blocks the next export. A locked iPhone is reported as such; export again after unlocking.
Automatic export is not offered in this build: there is no Automatic export row in Settings and nothing is sent in the background.
Recipes: the amount field says "Amount not valid" for 0, a negative number or text, and "No amount entered" only when empty.
```

## Still to do

- Device check: confirm the diagnostic run continued after the update, a manual health and food export, and a locked launch then unlock (P2 owner steps).
- P2 Debug-route timings need a Debug build on the device, after the diagnostic run.
- P4: a separate build with the offer on, only after the owner's approval naming its build number.
