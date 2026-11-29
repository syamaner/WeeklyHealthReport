# TestFlight 0.3.0 (47)

Status: **0.3.0 (47) is the build testers should install.** It was uploaded on 29 November 2026 on the owner's request, processed as VALID, given the What to Test text below (en-GB) and added to the Internal Testing group the same day on the owner's yes. It was exported with `testFlightInternalTestingOnly`, so App Store Connect never offers it to an external group or the App Store. Not yet checked on the device.

**This build completes recipes v1** ([issue 572](https://github.com/syamaner/WeeklyHealthReport/issues/572), phase 4 in [PR580](https://github.com/syamaner/WeeklyHealthReport/pull/580)): recipes are offered in every build, and a day holding a recipe entry is written as food daily export version 8. No store migration since [build 46](internal-testflight-0.3.0-build46.md).

## Before installing

- **Updating from build 46 keeps the background export diagnostic run.** Its log is cleared only when it is deleted in Developer tools or when its stored state cannot be read or has another format version; this build does not change that format. Check the diagnostic screen after updating.
- **Food files for recipe days are new.** A day holding a recipe entry is written as `food_daily_schema_version` 8 with `summary_version` `food-intake-summary-v7`; a reader that knows only earlier schemas rejects such a file. Every other day is written exactly as before.

## Upload receipt

| Item | 0.3.0 (47) |
| --- | --- |
| Uploaded | 29 November 2026 |
| Source | `main` at `856c8c99` (merge of PR580; all 21 checks passed on its head `0389ac3c`) |
| Bundle and version | `com.otherweather.ReportWeeklyHealth`, 0.3.0 (47) |
| Version overrides | `CURRENT_PROJECT_VERSION=47`, `WEEKLY_HEALTH_REPORT_BUNDLE_IDENTIFIER=com.otherweather.ReportWeeklyHealth`, `DEVELOPMENT_TEAM=MDNYU95CGT` |
| Signing team | `MDNYU95CGT` |
| Executable UUID | `743EEC44-E03B-333B-B662-6E973B927BB9` (arm64) |
| Uploaded IPA SHA-256 | `0ee0b8e57e41ac51b6e8acfd52e94bde1dca176589fc86d20b6bc593f5aba241` |
| Delivery UUID | `3b9f769e-6d79-4cee-b863-e9e71133b899` |
| Processing | VALID (App Store Connect build id is the delivery UUID) |
| TestFlight | What to Test set (en-GB); in Internal Testing and not in External Testers, confirmed through `GET /v1/betaGroups/{id}/relationships/builds` |
| Google Drive configuration | Present (the archive's Info.plist has no `MISSING` value; the Google client values are set) |
| Signing of the uploaded IPA | Distribution: `beta-reports-active` true, `get-task-allow` false |
| Background modes | `fetch` and `processing`, with the two `background-export` task identifiers; HealthKit background delivery entitlement present |

Method: as for [build 46](internal-testflight-0.3.0-build46.md), from a detached worktree of `main` with the local Drive and signing configuration copied in, exported locally and uploaded with `xcrun altool`.

Validation: PR580 passed every AGENTS.md gate locally (after the merge of PR578 into the branch: app tests 921 passed, 0 failed; analyze succeeded; BackgroundExportKit 18 tests, 0 failures), `Tools/check-app-boundaries.sh`, and iOS CI on its head. Journey QA in the simulator passed for recipe logging, the logged entry, the routes and Copy all; the food export preview and the Developer tools recipe fields need a Google Drive session the simulator does not have, so they rest on tests until the device check.

## Changes since build 46

- **Recipes in every build** (#572 phase 4): the Recipes list (from Add food and Favourites), the recipe editor, logging a recipe through Confirm with a portion and per-line changes, and the logged recipe entry are no longer limited to Debug builds.
- **Food daily export version 8** (phase 4): a day holding a recipe entry exports instead of being refused. The recipe entry carries its portion, share and each ingredient's quantity, eaten amount and values; day totals count the recipe once. One parity check confirms that the ingredients add up to the recipe entry; the app prepares no file when they do not, and the Drive identity policy applies the same check.
- **Developer tools** (phase 4): for a prepared recipe day, the food daily export section shows "Recipe entries" and "Recipe parity".
- **Copy all**: counts a recipe once in its period facts and lists no entry or ingredient lines, as the Health screen does (contract revision 5).
- **Recipe logging fixes** (phase 3 carry-overs): Log stays disabled while an ingredient line has a problem, a recipe update is held while the screen shows a problem, Add ingredient is dimmed after Log, and a cleared amount no longer shows the old amount.
- **Background export diagnostic**: a recipe day's food capture is recorded as captured; a recipe day whose totals fail the parity check is recorded as `partial.food_recipe_totals_mismatch`.

## What to Test

```
Recipes (#572), now in every build: save a recipe from Add food or Favourites, log it with a portion and changed lines, and open it from the food log. Copy all counts a recipe once.
Food daily export version 8: a day with a recipe now exports instead of being refused. To check it, open Settings › Developer tools › Food daily export for a recipe day: "Recipe entries" and "Recipe parity" should show, parity should read "Matches", and View exact JSON should list the ingredients. Days without recipes export exactly as before.
Background export diagnostics (#560 P1) carry on unchanged; a recipe day is now recorded as captured.
```

## Still to do

- Device check: walk the What to Test list, export a recipe day and compare Developer tools with the food log, and confirm the background export diagnostic run continued after the update.
- Recipes v1 Low follow-ups: [recipes-v1-phase-4.md](../recipes-v1-phase-4.md), "Open after phase 4".
- Before any external build: the items in [issue 539](https://github.com/syamaner/WeeklyHealthReport/issues/539) and the [build 36 record](internal-testflight-0.3.0-build36.md#still-to-do), and a separate archive exported without `testFlightInternalTestingOnly`.
