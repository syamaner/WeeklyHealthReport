# Daily Health JSON export: design and delivery slices

Status: revised contract, 6 September 2026. Synthetic Files probes ran; no Files
route was accepted. User approved moving to secure Google Drive consent/API
integration. The merged synthetic harness includes accepted slice A. Slice B is now
accepted within its synthetic-only boundary through local checks and bounded build-5/
build-6 device and Drive evidence. Slice C's product policies are ratified and its
daily query/model/JSON path is accepted locally through invented fixtures, the complete
62-test simulator suite and static analysis. The additive nutrition contract introduced
schema version 2, a selected visible HealthKit source and fixed seven-completed-day
windows. Schema version 3 adds ordered, date-bound user notes while retaining every
schema-v2 health and nutrition field.
Slice D now has a locally integrated, automatically restored foreground preparation
flow and fail-closed manual transport path, but no production OAuth client,
personal-data export, real-device HealthKit validation or new Google mutation exists.
See `daily-export-feasibility-results.md`
for evidence and `google-drive-export-plan.md` for implementation gates.

## Agreed outcome

Claude Cowork consumes a daily JSON report for the following morning's 06:00 exercise plan and produces weekly reporting separately. The user exports throughout the day and finally before bed. Each successful export replaces the same reporting day's earlier version. There must be one canonical daily file, not a history of export copies.

Include useful daily breakdowns and the app's existing deterministic HealthKit-derived summaries and trends. Weight has one value and recording time for the day, not a list or daily average in the daily detail. Existing weight trend calculations retain their daily-first aggregation internally.

Use manual, user-initiated Google Drive API export after consent. A newly connected or restored account with definitively no prior binding must explicitly choose an existing folder by Drive ID or create and bind one dedicated “WeeklyHealthReport Exports” folder. Folder names are never searched or treated as identity. Revalidate and reuse a stored account-specific destination, but never replace a missing, inaccessible or trashed binding automatically. Keep `drive.file` access and an application-enforced destination restriction; do not request whole-Drive scopes. This supersedes the original Files-only/no-OAuth transport restriction. Evening automation remains deferred; workout intervals are now covered by the schema-6 contract below. Google configuration, real-device acceptance, canonical transport and personal-data export remain separate gated work.

Foreground preparation is serial and idempotent: restore and revalidate the secure
Google session, validate the account destination or require an explicit choose/create
decision, silently
resolve the exact saved nutrition-source bundle identifier, then refresh one new
in-memory preview. Silent resolution and preview queries never request HealthKit
authorisation. First-time nutrition authorisation/source discovery remains an explicit
action. Explicit folder creation reserves and securely persists one Drive ID before
submission, so an uncertain response is reconciled or retried only under that same ID.
Repeated appearances cannot overlap preparation, refresh or export, and no
preparation step uploads bytes, opens Google consent or Picker UI, performs canonical
recovery, or queues later work.

## Daily identity and time

- Proposed name: `health-daily-YYYY-MM-DD.json` in one user-selected destination folder. Filename is a convention, not proof of uniqueness on Drive.
- Identity is the reporting date in the configured reporting time zone; export timestamps never change that identity.
- Capture one time zone, selected local date and refresh cutoff at refresh start.
  Manual selection permits today and the previous seven local calendar dates only.
  Today runs from local midnight to the frozen refresh time. A prior date runs
  from its local midnight to the next local midnight, inclusive start/exclusive
  end, including 23/25-hour DST days. Sleep stays anchored to the selected wake
  date; context and latest-measurement lookbacks end at that historical cutoff.
  `report_date` is selected, `data_as_of` is that cutoff and `exported_at` is the
  actual encoding time. Historical reads reflect currently visible HealthKit
  records, not visibility at the original midnight. The existing `today` key
  means the selected report day; this does not change schema version 3.
  An identity with another time zone or outside the moving seven-day range is
  rejected, never relabelled. Automatic export may also build an older day, up to
  60 complete days back, under background-export-v1.md. Changing selection clears the preview and requires
  a fresh review; upload stays bound to the frozen canonical date and exact bytes.
- Historical canonical ordering is explicitly versioned as `historical-v2`.
  Schema-3, schema-6 and schema-7 full historical-day snapshots use the opaque metadata/registry token
  `historical-v2|data_as_of|exported_at`. Compare cutoff first, then encoding time
  only for equal cutoffs. Timestamp-only legacy identities retain their original
  ordering; when compared with v2 their secondary time is the cutoff. A later
  reviewed historical snapshot may therefore replace its own canonical file,
  including corrected notes or newly visible data. Older cutoffs remain stale
  regardless of encoding time; equal tokens with different bytes remain stale.
  Exact-byte readback, persisted file ID, account/destination/installation identity
  and explicit recovery checks remain required. No registry or JSON schema changes
  are needed: the existing ordering field is opaque transport-policy state, not a
  replacement for the JSON's unchanged `data_as_of`. Older app versions cannot
  interpret the v2 token and fail closed rather than overwrite it. Do not downgrade
  for historical replacement/recovery.
- A bedtime export for 6 September supplies the 7 September morning plan. It is not delayed until another completed-day reporting cycle.
- Record actual data cutoff and export time. Do not claim all devices have finished syncing or label the report medically complete.
- Freeze the snapshot before upload or destination selection. Crossing midnight while consent or a picker is open must not rename yesterday's snapshot as today.
- A later automation retry must retain its original reporting date. This manual
  selection policy does not authorise automation or background backfill.

## JSON envelope

The initial workout enrichment uses schema **6** under [the interval contract](workout-interval-enrichment-contract.md). This preserves v3 notes/nutrition and adds optional `today.workouts.data[].enrichment` with `enrichment_version: 1`; v4 remains the separate canonical-food projection and v5 remains reserved for the proposed food-write plan. Runtime previews now emit v7 under [the accepted-distance amendment](accepted-workout-distance-amendment.md), with enrichment version 2 and separately evidenced accepted treadmill distance; v6/enrichment1 keeps its existing meaning. Existing v3/v4 fixtures keep their meanings. Drive admits v6 and v7 with the reviewed exact-byte and historical-v2 ordering rules, and rejects both canonical-food fields at every admitted version. Food leaves only through the separate food daily export file under [food-daily-export-contract-v1.md](food-daily-export-contract-v1.md); this envelope's rule and bytes are unchanged.

The enrichment carries end time, independently available workout/activity heart-rate summaries and active energy, native zone availability/boundaries/source, recognised PacePrompt ownership/identity/completeness, and ordered activities retaining planned segment/executed sub-interval identity. Timestamps retain reporting-time-zone offsets; nested observation timestamps include milliseconds. Whole-workout distance requires accepted producer provenance and visible statistics. V2 interval distance retains actual endpoint observations and complete/partial coverage; v1 interval distance is unavailable. Basic workouts and available statistics survive invalid/unsupported metadata. No raw HR sample query, energy allocation, invented zone threshold or distance interpolation is permitted. The only added distance sample query is the bounded, exact associated legacy aggregate recovery in the versioned amendment; it remains separate from native statistics.

Top-level fields: `schema_version`, `report_date`, `time_zone`, `data_as_of`, `exported_at`, `day_window`, `today`, `app_context`. The runtime HealthKit-and-notes envelope now uses schema version 7; legacy schema-3 projections remain byte-stable. Schema version 4 is an additive projection produced only when a canonical food document and its matching daily food summary are explicitly supplied. Schema versions 1 and 2 remain valid only for verifying and safely replacing an existing canonical same-date Drive file.

Schema v3 always includes `today.notes: [String]`. No saved notes is `[]`, never
`null` or an availability wrapper. Strings retain intentional embedded line breaks
and deterministic creation order. Local note IDs, timestamps and revisions are not
exported; unfinished drafts never serialize.

Schema v4 preserves every schema-v3 field and meaning, then adds
`today.food_log` and `today.food_nutrition_summary`. The food document carries its
own food-contract and daily-schema versions, canonical immutable ledger records,
explicit conflicts, source releases and summaries. A summary contains all 39
nutrient states and the exact log-item version IDs used to derive it. The selected
daily summary must also occur byte-for-byte in the food document. Raw attachments,
OCR geometry, credentials, Keychain data, search indexes and transient diagnostics
never enter this projection. Schema v4 does not itself authorise Drive transport.

### User-authored note lifecycle

- Notes are keyed by the captured local reporting date and time-zone identity. A
  draft crossing into another identity remains recoverable under its original date
  until the person explicitly copies it into the selected date or discards it.
  Saved notes are keyed by the exact date and time-zone identity; selection never
  copies or migrates them. Unverified revisions are retained across midnight,
  relaunch and age beyond the selectable range. Cleanup eligibility uses the
  actual current local date, not the chosen historical date.
- The app retains at most 20 saved notes per reporting day, 2,000 Unicode characters
  per note and 20,000 characters across the day. It trims leading and trailing
  whitespace only when saving and never silently truncates input.
- Notes and the one unfinished draft use an atomically replaced Codable document in
  Application Support with complete iOS file protection. Note text is not stored in
  UserDefaults, Keychain, logs, analytics, notifications or Google identity metadata.
- While protected data is unavailable, the app treats notes as temporarily inaccessible,
  never as an empty or corrupt document. It blocks note edits and export of a prepared
  preview. An unsaved in-memory draft is retained until the protected file can be
  reloaded and safely saved; activation, unlock and an explicit Retry can resume it.
  A changed on-disk document blocks automatic replacement and requires investigation.
- The editor's dedicated microphone uses `SFSpeechRecognizer` with a live
  `SFSpeechAudioBufferRecognitionRequest` only after a user tap. It requires
  `supportsOnDeviceRecognition`, sets `requiresOnDeviceRecognition` on every request
  and fails closed rather than using server recognition. Partial text remains outside
  the draft. Complete final text is appended once; a reset partial or empty or
  incomplete final instead assembles the ordered recognised fragments once, appends
  the complete candidate atomically to the editable draft and visibly asks the user to
  check it there. If one character or daily-limit check rejects the complete candidate,
  the draft remains unchanged and the untruncated candidate stays separately editable.
  That limit-recovery state remains in memory across backgrounding and prevents
  accidental editor dismissal until explicit acceptance or discard. Capture stops on
  backgrounding or editor dismissal. Audio is never persisted, logged, exported or
  uploaded, and this guarantee does not extend to system-keyboard Dictation.
- Refresh captures the saved-note strings and monotonically changing revision before
  asynchronous HealthKit work. A changed revision blocks a late result; a mutation
  after publication invalidates the preview and disables export.
- A remotely verified export records the exact note revision and payload hash. The
  unchanged saved notes become cleanup-eligible only from a later local reporting
  date. Cleanup is lazy, never background work, and never removes an unfinished draft.
- Failed, cancelled-before-submission, uncertain or stale exports cannot authorize
  cleanup. A post-export note change is a new unsent revision and must be retained.
- For a past day, the phone may no longer hold every note once it has cleaned up, under
  whichever time zone it was saved in, so the file being replaced is always read. Its notes
  that are not held here come first, then those held here. Notes the person deleted or
  edited away stay out: the notes document keeps a digest of each, never its text, until a
  file without it is verified by hand or the day is more than 62 days old. If the result
  exceeds the note limits, the file is not replaced. A changed file is replaced
  without its notes only by hand, once the person has moved it to the bin in Drive. Today's
  file is read only when the notes document shows that notes for the date were cleaned up or
  deleted here, or are held under another time zone, as after travelling west. For this, an
  emptied day record stays for two more days. Two rare cases are not seen: a note added for
  that same date and zone after its clean-up, and a reinstall during the day.

`today` contains daily metric summaries and agreed detail. `app_context` contains existing app-derived summaries/trends with their own windows, coverage, calculation policy identifier and availability. Do not add a blanket previous-seven-days raw-data bundle or ask Cowork to reconstruct established app calculations.

Use JSON numbers rather than formatted display strings, explicit units and ISO 8601 timestamps with offsets. Date-only identifiers use ISO calendar dates. Record actual window boundaries, including DST changes. Arrays have deterministic chronological ordering. Never emit NaN or infinity.

Metric state is explicit through an `availability` field: `available`, `no_data_or_access`, `unsupported`, or `insufficient_data` for derived calculations. `available` requires a `data` object; other states omit `data`. Null is not zero. Loading and query failures are export-blocking states in the first version. Unsupported medication APIs and legitimate empty reads must not block an otherwise valid export. Avoid exporting raw error messages or identifiers unrelated to interpreting the data.

## Metric contract

| Metric | Today | Existing app context to retain |
| --- | --- | --- |
| Weight | One value in kg and recording time; missing if no measurement today | Current and previous seven-completed-day averages, signed kg trend, sampled-day counts and exact windows |
| Body fat | Timestamped measurements in percentage points and daily summary | Latest may include today; seven-day and current/previous 28-day averages use completed local-calendar days and retain sampled-day coverage |
| Waist | Timestamped measurements in cm | Latest-known measurement and existing four-week comparison, including comparison measurement/date or insufficient history |
| Blood pressure | All intact systolic/diastolic pairs in mmHg, timestamp, morning/evening/outside-slot assignment; batch means and counts | Existing period morning/evening daily-first averages, coverage and latest batches with their dates; no invented BP trend |
| Glucose | Daily average/minimum/maximum in mmol/L; proposed hourly statistics with explicit start/end and missing-hour states | Existing completed-period daily-first mean, observed range and coverage |
| Resting HR / HRV | Today's HealthKit daily averages in bpm/ms | Existing equivalent-period averages, trends, coverage and windows |
| Blood oxygen | Timestamped readings in percent and today's median | Existing latest measurement, median-of-daily-medians, daily-median range and coverage |
| VO₂ max | Timestamped estimates in mL/kg/min | Latest estimate and four-week/three-month/six-month daily-first averages and counts, ending at refresh as implemented |
| Sleep | Merged asleep intervals and duration for today's wake-date bucket | Existing completed-period average and sampled-night coverage |
| Activity | HealthKit-resolved steps, active kcal and exercise minutes | Step average over visible daily totals with sampled/reporting-day coverage; existing completed-period energy and exercise summaries |
| Workouts | Individual type, start time and duration; stable record identity for matching | Existing period count and duration summary |
| Watch coverage | Presence of qualifying Watch heart-rate data today, not wear duration | Existing sampled-day coverage |
| Medications | Visible taken events with medication, logged quantity/unit and timestamp | Existing period event summaries, explicitly tied to their reporting window |
| Nutrition | One source-filtered cumulative total per catalogue nutrient from local midnight through the captured cutoff | Exactly seven completed-day states, sampled-day current and previous averages, exact windows and a signed trend only when both windows have 7/7 visible days |

Latest-known context must never be labelled as a measurement taken today. Record retained context measurements' actual dates.

Ratified multiple-weight fallback: if HealthKit unexpectedly exposes multiple weights today, select the latest end timestamp deterministically; when timestamps tie, select the lexicographically smallest HealthKit object UUID. The UUID is an internal, value-neutral tie-break and is not exported. Do not silently average multiple weights into today's single weight.

Glucose hourly bins require query work: current code obtains daily statistics. Derive hourly values using HealthKit statistics, not manual summation/merging of overlapping sensor sources. Keep daily statistics independently queried: averaging hourly means would change the existing daily semantics. Clip the last bin to the refresh cutoff and identify repeated/skipped local hours by timestamp offsets.

Preserve BP pairs, including readings outside the morning/evening slots. Do not join independent systolic and diastolic samples. Preserve existing slot boundaries and equal-day weighting in context summaries.

Nutrition uses one ordered catalogue of all 39 current HealthKit dietary quantity identifiers. The catalogue owns each stable JSON key, display label, category and export unit and is reused for read-only authorisation, source discovery, daily statistics queries and serialization. The person selects a visible HealthKit source by bundle identifier; its name is display-only. Source discovery publishes one complete in-memory snapshot only after all catalogue queries succeed; concurrent reads see either the previous or next complete snapshot, and failure or cancellation preserves the previous snapshot. Every nutrition query combines the selected source predicate with the exact date predicate and uses `cumulativeSum`. There is no provider-specific identifier and no unfiltered fallback. A missing statistic is `no_data_or_access`; it is not zero or proof of denied access.

The nutrition context policy is `nutrition_last_7_completed_days_v1`. It reuses the export's fixed Last 7 Completed Days period and its immediately preceding equivalent period, independent of the weekly screen selection. Each nutrient query spans those 14 completed local-calendar days plus today through the cutoff, normally as one daily statistics collection. Available daily totals alone enter sampled-day averages, whose payload records both sampled and reporting days. Trend is the signed current average minus previous average only when both periods expose all seven daily totals; otherwise it is `insufficient_data`. No foods, meals, targets, percentage changes, tolerances, scores or interpretation are exported.

Sleep remains the existing noon-to-noon bucket ending on the waking date, clipped to available data at refresh. A Sunday bedtime export cannot contain Sunday-night sleep ending Monday; Cowork must use another source or later refresh if that is required.

## Context window decision

Weight, body fat, waist and VO₂ max already have metric-specific windows. RHR, HRV and other period summaries depend on the screen's selected period. Ratified export policy: fix period-dependent context to Last 7 Completed Days, independent of the UI selection, and use existing pure calculations. This makes repeated daily exports comparable. The export never quietly inherits whichever screen selection happens to be active.

Body-fat seven-day and current/previous 28-day summaries use start-inclusive,
end-exclusive completed-day windows ending at local midnight today; the independent
latest body-fat measurement may include today. VO₂ max retains its distinct windows
ending at the captured refresh time.

## Replacement and failure contract

- Requery and build a full daily snapshot on every export; replace rather than append. This permits later HealthKit corrections/deletions to appear.
- One export operation at a time; an older attempt cannot overwrite a newer snapshot.
- Repeating a save of the same snapshot must leave one canonical daily artifact.
- A newer schema-v2 snapshot for the same reporting date replaces a verified schema-v1 canonical file under the same persisted Drive file ID. Version evolution does not relax stale-cutoff rejection, exact-byte readback or one-file-per-day identity.
- A schema-v3 snapshot likewise replaces a verified schema-v1 or schema-v2 canonical file under the same persisted Drive file ID. When the phone no longer holds a day's notes, a new snapshot takes them unchanged from the verified file it replaces, before review or sending. If that file cannot be read or verified, it is not replaced.
- A failed refresh, cancellation or failed write must preserve the prior good file. Never delete the prior file first to simulate replacement.
- Validate the complete JSON before handing it to storage. Keep temporary data only as long as needed and clean it up after completion/cancellation where possible.
- Treat HTTP upload response separately from verified remote content. Verify the expected account/folder/file ID and JSON bytes through the Drive API before reporting verified upload. Independent Drive web verification remains an acceptance check; this does not prove Cowork fetched the file.
- Same-name duplicates, ambiguous destinations, corrupt replacement, or stale content winning after reconnection fail the storage acceptance test.

## Delivery slices

### 1. Secure synthetic Google Drive feasibility

Files evidence: copy-export produced same-name duplicates; Drive was greyed out
for directory selection; existing-file updates produced limited operator-confirmed
success but ended in an unresolved local bedtime / remote evening mismatch. Do not
reuse local provider readback as cloud evidence. Offline testing was curtailed at
the user's request; user connectivity is a workflow precondition, not evidence of
sync or protection against a mid-request network loss.

Implement only the synthetic API slices in `google-drive-export-plan.md`: iOS
consent and narrow scope, create/select destination, safe initial creation, updates
by persisted file ID, and remote readback. Do not wire HealthKit until those gates
pass. Initial-create retry, lost response, cancellation, credential rejection,
account/destination isolation, restart, recovery and stale-attempt behavior are
covered by the separated local/device/Google evidence. No background offline queue.

### 2. Daily model, query and JSON

The two policies above and the consumer field shape are confirmed. Add a distinct daily query window rather than mislabelling today as a completed day. Reuse pure app calculations for context, preserve explicit states in the export snapshot and add glucose hourly queries. Keep calculations in models, HealthKit access in the client and serialization outside the SwiftUI view.

Acceptance: synthetic fixtures cover morning/evening/bedtime replacement snapshots, one daily weight, BP pairing/slots, glucose missing hours, DST, midnight capture, today-versus-context dates, source-resolved cumulative values, insufficient history, unsupported APIs and failed refreshes. JSON preserves the same deterministic values as existing model calculations.

### 3. Manual export UI and proven storage route

**View exact file → Copy JSON** copies the exact preview text to the local iPhone clipboard only on request. The clipboard entry expires after ten minutes; copying does not upload or alter the file.

Refresh daily data, preview the report date/cutoff and content, then save/replace using the proven mechanism. Preserve weekly UI behaviour. Update privacy documentation and repository scope to describe user-directed JSON file export and any narrowly required temporary storage or secure Google credentials and minimal destination/file identity metadata.

Acceptance: focused tests during development, complete simulator suite once stable, static analysis, diff review, then real-device Apple Health comparisons and Drive replacement checks. Synthetic/simulator success is not personal HealthKit or remote-sync validation.

Local integration provides one serial foreground preparation flow and contextual
Connect, source selection, folder change, account management and Recovery actions.
Opening the export screen may revalidate an existing secure Google session and its
stored destination and may refresh an in-memory HealthKit snapshot without presenting
consent; it performs no automatic export or queued write. The existing weekly-report
refresh remains unchanged. The checked-in OAuth values are non-working placeholders and a distinct
product iOS client remains an external acceptance gate.

### Deferred work

- Raw treadmill/heart-rate time-series export, custom zone calculation and food transport remain deferred; interval enrichment is now specified separately above.
- Evening automation around 23:00: scheduling feasibility, unattended provider access, retries, retained reporting date and stale-write protection. No guarantee of exact execution time yet.
- No new weekly report generator, medical interpretation, backend, telemetry or background Google uploads in the manual-export scope.

## Sources and current evidence

- Apple export API: https://developer.apple.com/documentation/uikit/uidocumentpickerviewcontroller
- Apple directory access: https://developer.apple.com/documentation/uikit/providing-access-to-directories
- Google file resource: https://developers.google.com/workspace/drive/api/reference/rest/v3/files — filenames are not necessarily unique within a folder.
- Apple statistics: https://developer.apple.com/documentation/healthkit/hkstatisticsquery
- HealthKit object identity: https://developer.apple.com/documentation/healthkit/hkobject/uuid
- Existing README, HealthDataProviding, HealthKitClient and pure metric models inspected during planning. Synthetic device evidence is recorded separately; no personal HealthKit export has run.
- Google API/OAuth sources and retry/permission constraints: see `google-drive-export-plan.md`.

## Paste-ready next-task prompt

Validate the locally integrated slice-D product flow with a distinct production iOS
OAuth client. Preserve ignored configuration, synthetic evidence and frozen
accounting rows. Obtain fresh authority for every physical-device HealthKit or Google
action. Compare a reviewed product snapshot with Apple Health and independently
confirm same-ID Drive replacement. Do not broaden `drive.file`, add hosting, a
backend, API keys or client secrets, start automation, or close issue #6 until those
separate device and Google gates pass.

### Accepted treadmill aggregate (schema 7)

Schema 7 reserves `accepted_distance` (closed schema 1) independently of the existing native `distance_metres` field. Metadata-v3 evidence preserves the exact canonical producer decimal, including an observed zero. Strict legacy recovery preserves one persisted associated quantity, with different evidence; it does not recreate its pre-Double precision. Native writer decisions are optional `native_distance_sample` objects for Health interchange 3 only. Unknown, absent, invalid and unsupported evidence stays explicit. No native statistic is rescaled or replaced.

Legacy recovery is the narrow exception to the earlier no-sample-fan-out scope: bounded batches of at most 32 exact workout-association plus summary-sync predicates, matching one trusted-source sample per valid legacy header. There is no raw HR query or time-series export. Query errors/cancellation block the coherent export; access uncertainty is noDataOrAccess. Schema 3/4/6 byte meaning and strict Drive historical ordering remain unchanged; schema 7 still excludes food transport.

## Schema 8 amendment: individual heart-rate readings

The versioned [heart-rate readings contract](workout-heart-rate-readings-contract.md) adds enrichment version 3 and individual associated quantity-series readings. Earlier versions retain their original exclusions and byte representation. Schema 8 native timestamps use reference-epoch seconds to preserve sub-millisecond interval boundaries; report timestamps remain text.

## Schema 9 amendment: individual glucose readings

The versioned [glucose readings contract](glucose-readings-export-contract-v1.md) (#469, owner decisions D1 to D8 and egress terms E1 to E4, 11 November 2026) adds an opt-in `today.glucose_readings` block. Schema 9 is schema 8 plus that block: workout detail, when present, is enrichment version 3 with schema 8's numeric native dates, and a day without workout detail differs from its schema 7 bytes only by `schema_version` and the block. With the Glucose readings choice off the app emits exactly the bytes it emitted before. Schemas 3, 6, 7 and 8 keep their meaning and bytes, and a `glucose_readings` key in any of them fails admission.

Drive admits schema 9 with the reviewed exact-byte and `historical-v2` ordering rules, requires the block and checks it for self-consistency, and still rejects both canonical-food fields. The daily and hourly glucose statistics in the metric contract above are unchanged and are still queried through HealthKit statistics; the readings are a separate sample read, grouped by source and never merged by hand.

## Background export amendment (accepted 29 November 2026, in force from the #560 P3 pull request)

[Background daily export v1](background-export-v1.md) (#560, owner decisions BE1 to BE5 and P0-Q1 to P0-Q4) lets the person turn on automatic upload of this file to the already-bound Drive folder. It changes when a snapshot is captured and sent, not what a snapshot is. From the P3 pull request that wires it:

- **Automatic captures are ordinary snapshots.** Each one is a full daily snapshot built by the same queries, source selection, serialiser and admission rules as a manual preview, with its own frozen date, time zone and cutoff. Today's automatic capture runs from local midnight to its frozen cutoff and is read at most once per chosen interval (1 hour, 4 hours or daily), apart from one re-read when a run crosses midnight; a read interrupted after it reached HealthKit counts.
- **Finalised day.** The previous day is captured again once, at the first opportunity after 10:00 local time on the following day, as a complete-day snapshot (only for dates on or after the start date the person confirmed for this file): the existing previous-day window (local midnight to the next local midnight) with `data_as_of` at that midnight and the `historical-v2|data_as_of|exported_at` ordering token. After a verified upload of that snapshot the date is finalised and is not captured again automatically (if the capture carries a labelled failed stage, it is retried up to 3 more times, once per interval, and the fourth is finalised as it is); manual export of it stays available. Dates up to 60 complete days back that were not finalised stay pending and are filled in, oldest first; earlier dates are not sent automatically. Manual export still offers today and the previous seven dates. An older date is captured once, even with a labelled failed stage. A finalised file says only that the day's window had closed when it was read; it does not claim that every device had synced, as before.
- **No empty day on lock.** A locked phone, an inaccessible HealthKit database, a cancelled or expired read, or a query failure (including a lock at any point during the read, even when a stage would label its own failure inside the snapshot) never produces a file, never replaces a Drive file and never counts as an empty day. A successful read with no visible data keeps its existing `no_data_or_access` meaning.
- **Identity and ordering with background writers.** File name, Drive metadata keys, the identity registry, the installation marker, `historical-v2` ordering, exact-byte readback and uncertain-response reconciliation are unchanged (reconciliation as amended at slice B of the Drive plan from P2, owner decision P0-Q4). Manual and automatic writes go through one shared export lane, one at a time, so neither can race the other on the same canonical file. An older snapshot still never overwrites a newer one, whichever path made it. An automatic upload is skipped when its content matches the last verified upload for that date and window kind and the Drive registry still holds that upload; the remote `data_as_of` then stays as it was.
- **Passages settled for this feature from P3.** In Agreed outcome, "Use manual, user-initiated Google Drive API export after consent" and "Evening automation remains deferred"; under Daily identity and time, "This manual selection policy does not authorise automation or background backfill"; under slice 1, "No background offline queue."; under slice 3, "it performs no automatic export or queued write"; and under Deferred work, the evening automation entry and "No ... background Google uploads in the manual-export scope". Each stays true of manual export. Automatic export is authorised only by the background export contract, sends only days from the start date the person confirmed, and never backfills more than 60 complete days.
