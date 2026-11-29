# TestFlight 0.3.0 (46)

Status: **superseded by [0.3.0 (47)](internal-testflight-0.3.0-build47.md) the same day.** It was uploaded on 29 November 2026 on the owner's request, processed as VALID, given the What to Test text below (en-GB) and added to the Internal Testing group on the owner's yes. It was exported with `testFlightInternalTestingOnly`, so App Store Connect never offers it to an external group or the App Store. The owner installed it and started the 7-day background export diagnostic run; they reported no errors so far on the day build 47 was uploaded.

**This build adds the background export diagnostic** ([issue 560](https://github.com/syamaner/WeeklyHealthReport/issues/560) P1, [PR578](https://github.com/syamaner/WeeklyHealthReport/pull/578)) and carries recipes v1 phases 1 to 3 ([issue 572](https://github.com/syamaner/WeeklyHealthReport/issues/572)), whose screens are compiled into Debug builds only, so this Release build offers no recipe screen.

## Before installing

- **The food log moves to store version 14** (`food-ledger-v14`, migration `v14_recipes`, recipes v1 phase 1) the first time this build opens it; earlier builds cannot open it afterwards. Payload bytes of existing entries are unchanged. A food archive is written as contract 14 only when it holds recipe records, so a store without recipes exports the same bytes as before.

## Upload receipt

| Item | 0.3.0 (46) |
| --- | --- |
| Uploaded | 29 November 2026 |
| Source | `main` at `7612a4a9` (merge of PR578) |
| Bundle and version | `com.otherweather.ReportWeeklyHealth`, 0.3.0 (46) |
| Version overrides | `CURRENT_PROJECT_VERSION=46`, `WEEKLY_HEALTH_REPORT_BUNDLE_IDENTIFIER=com.otherweather.ReportWeeklyHealth`, `DEVELOPMENT_TEAM=MDNYU95CGT` |
| Signing team | `MDNYU95CGT` |
| Executable UUID | `DC4878F8-0DCB-371C-AE34-3D8941D54E2D` (arm64) |
| Uploaded IPA SHA-256 | `0fea0b4f5473d3a30a326467bfbb0ae59664be3ec3135bc486ee0e08c7a7a933` |
| Delivery UUID | `fc43d2e0-e4f6-4d76-bfe9-dc62e49c927d` |
| Processing | VALID (App Store Connect build id is the delivery UUID) |
| TestFlight | What to Test set (en-GB); in Internal Testing and not in External Testers, confirmed through `GET /v1/betaGroups/{id}/relationships/builds` |
| Google Drive configuration | Present (the archive's Info.plist has no `MISSING` value) |
| Background modes | `fetch` and `processing`, with the two `background-export` task identifiers; HealthKit background delivery entitlement present |

Method: as for [build 43](internal-testflight-0.3.0-build43.md), from a detached worktree of `main` with the local Drive and signing configuration copied in, exported locally and uploaded with `xcrun altool`.

## Changes since build 45

Build 45 was cut from `main` at `e001a2f3` (PR570).

- **Background export diagnostic** (#560 P1, PR578): an opt-in diagnostic in Settings › Developer tools that records, as closed values only, when iOS lets the app run in the background and whether the daily health and food files could be read and built on the iPhone. The files are discarded; nothing is sent. The app object graph is now built only when protected data is readable, so a locked cold launch in the background opens nothing.
- **Recipes v1 phases 1 to 3** (#572, PRs 574, 576 and 577), Debug builds only: recipe records and the store migration above (phase 1); the Recipes list, editor, ingredient-mode Confirm and pasted list (phase 2); logging a recipe, the logged recipe entry and food log, Home and Health rows (phase 3). In this Release build none of it is visible except the store migration.
- **Documentation only:** the recipes v1 contract (PR573), background export P0 (PR575), and the Confirm enrichment selection and fetch host notes (PRs 565 and 571).

## What to Test

```
Background export diagnostics (#560 P1): in Settings › Developer tools, turn on Background export diagnostics to record when iOS lets the app run in the background. It reads and builds the daily files on this iPhone, then discards them; nothing is sent. Before the 7-day run, save a nutrition source on the Export screen.
```

## Still to do

- The 7-day background export diagnostic run continues on [build 47](internal-testflight-0.3.0-build47.md).
- Before any external build: the items in [issue 539](https://github.com/syamaner/WeeklyHealthReport/issues/539) and the [build 36 record](internal-testflight-0.3.0-build36.md#still-to-do), and a separate archive exported without `testFlightInternalTestingOnly`.
