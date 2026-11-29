# Background daily export v1: specification and architecture gate (#560)

Status: **P0 specification, accepted for P1 within owner decisions BE1 to BE5** (29 November 2026). Documentation only: no production code, background mechanism, Info.plist key, entitlement, queue, device run or Drive write exists. The amendments in section 12 are accepted but **not in force** until the P3 pull request that wires the feature, and the bundled privacy policy changes in that PR, as [food daily export v1](food-daily-export-contract-v1.md) established for wording that describes shipped behaviour.

Owner decisions taken during P0 (29 November 2026, recorded here as decided, not provisional):

- **P0-Q1, file choice.** The health file and the food file are separate, explicit choices at setup, both off until chosen. Neither inherits the manual Export screen's Food log row.
- **P0-Q2, network.** Automatic uploads may use any network, mobile data included. There is no Wi-Fi-only setting in v1. iOS Low Data Mode is honoured: while it is on, uploads wait.
- **P0-Q3, bounds.** The retry, backoff and queue bounds in section 7 are accepted as proposed. P1 evidence may revise them before P2, through an amendment to this document.

## 1. Outcome and boundary

Once the person has turned it on, the app uploads the selected daily files to the Google Drive folder that manual export already uses, whenever iOS gives the app time to run and the phone is unlocked. It is best effort (BE1): there is no deadline, freshness or delivery promise, the feature is off by default, and manual export keeps working exactly as it does today.

In scope: today's files refreshed at most once per chosen interval (BE3), the previous day finalised once after 10:00 (BE2), the three separate stages read, build and upload (BE4), and the smarter upload rules (BE5).

Out of scope, and closed by this document:

- No new destination, server, OAuth scope or data category. The destination is the account and folder already bound for manual export, under `drive.file`.
- No loosening of file or credential protection. Queue files use complete file protection; the Drive Keychain items keep `kSecAttrAccessibleWhenUnlockedThisDeviceOnly`. A locked phone therefore blocks both reads and uploads, and the feature waits.
- No HealthKit writes, no medical interpretation, no change to any export schema or byte form.
- No backfill of dates older than the existing seven-day window. Those are left to manual export.
- No app extension. All work runs in the app process; a later extension would need its own coordination design.

## 2. Responsibilities and module homes

A new Swift package, `Packages/BackgroundExportKit`, holds the pure and testable parts. The platform adapters live in the app target, which already owns HealthKit, the Drive session and the composition root.

| Responsibility | Home | Depends on |
|---|---|---|
| Due work, day finalisation, content fingerprint rules, supersession, upload order, retry and backoff, queue limits, consent revision comparison | `BackgroundExportDomain` (new target): pure value types and functions | Foundation value types only (`Date`, `Data`, `TimeZone` identifiers as strings, `Calendar` passed in) |
| Run orchestration: take an opportunity, decide work, call the reader, commit to the queue, call the transfer, record outcomes; the single coordination lane shared with manual export | `BackgroundExportApplication` (new target): one actor, `BackgroundExportCoordinator`, and the consumer-owned ports in section 3 | `BackgroundExportDomain` |
| Durable queue: protected directory, atomic commits, payload files, orphan cleanup | `BackgroundExportFileQueue` (new target): file-system adapter conforming to `ExportQueueStoring` | `BackgroundExportApplication`, Foundation |
| HealthKit observer registration, `BGTaskScheduler` handlers, protected-data and foreground notifications | App target, `WeeklyHealthReport/BackgroundExport/` | HealthKit, BackgroundTasks, UIKit, `BackgroundExportApplication` |
| Health snapshot reading and building | App target adapter over the existing `DailyHealthExportService` and `DailyHealthExportSerializer` | existing app types |
| Food snapshot building | App target adapter over the existing `FoodDailyExportBuilder` and `FoodDailyExportSerializer` (FoodLedgerKit) | FoodLedgerKit |
| Drive transfer lifecycle | App target adapter, `DriveExportTransferAdapter`, over the two existing `DailyDriveExportCoordinator` instances (health and food) | DriveExportKit |
| Consent, interval, file choices and status | Presentation: a Settings contribution and an Export screen status block, calling coordinator operations | `BackgroundExportApplication` |

Dependency direction: domain ← application ← (file queue, app adapters, presentation). The composition root in the app target wires the concrete adapters. No framework or persistence type crosses a port: ports carry plain values and `Data`.

Boundary enforcement (P2 adds it with the targets):

- `Packages/FoodLedgerKit/Scripts/check-boundaries.sh` gains a section for `Packages/BackgroundExportKit` using the existing `check_imports` pattern: `BackgroundExportDomain` may import only Foundation; `BackgroundExportApplication` only Foundation and `BackgroundExportDomain`; `BackgroundExportFileQueue` only Foundation and the two above. None may import SwiftUI, UIKit, HealthKit, BackgroundTasks, GRDB, Security, DriveExportKit, FoodLedgerKit or any provider SDK. The script also checks `Package.swift` declares exactly these targets and dependencies, as it does for FoodLedgerKit.
- CI gains `swift test --package-path Packages/BackgroundExportKit`, and the AGENTS.md validation gate list gains the same line, in the P2 PR.
- `DriveExportKit` stays unaware of background work. The only DriveExportKit change P2 may need is a read-only accessor for an identity's pending operation, so the transfer adapter can report `uncertain` precisely; any such change passes the existing DriveExportKit tests unchanged.

The existing `DailyDriveExportCoordinator` actors remain the authority for canonical-file identity, ordering tokens, exact-byte readback and uncertain-response reconciliation. Background export adds a queue in front of them, not a second transport.

## 3. Ports (consumer-owned, in `BackgroundExportApplication`)

Signatures are normative in shape; names may be refined in P2 if the contract tests stay the same.

### 3.1 Opportunity source

```swift
enum ExportTrigger: String, Sendable, Codable {
    case healthKitChange, scheduledRefresh, scheduledProcessing, foreground, protectedDataAvailable, localDataChange
}

struct ExportOpportunity: Sendable {
    let trigger: ExportTrigger
    let receivedAt: Date
    let deadline: Date?          // nil when iOS gives no explicit budget (foreground)
}

protocol ExportOpportunitySink: Sendable {
    func handle(_ opportunity: ExportOpportunity) async -> ExportRunSummary
}

protocol ExportRunScheduling: Sendable {
    func requestRefresh(notBefore: Date) throws
    func requestUpload(notBefore: Date) throws   // requires network
    func cancelAll()
}
```

The app adapters (observer queries, task handlers, notifications) are opportunity sources: each one turns its event into one `ExportOpportunity` and calls the coordinator. A trigger never reads, builds or uploads by itself; it only gives the coordinator a chance to decide (BE3). An observer callback calls its HealthKit completion handler once the read and build stages have returned or the budget is spent; it never waits for an upload.

### 3.2 Snapshot reader

```swift
enum ExportFileKind: String, Sendable, Codable { case health, food }
enum ExportWindowKind: String, Sendable, Codable { case provisionalToday, completeDay }

struct CaptureRequest: Sendable {
    let reportDate: String          // YYYY-MM-DD in the reporting time zone
    let timeZoneID: String
    let cutoff: Date                // frozen; next local midnight for a complete day
    let window: ExportWindowKind
    let kinds: Set<ExportFileKind>
    let consentRevision: Int
}

struct CapturedFile: Sendable {
    let kind: ExportFileKind
    let bytes: Data                  // validated canonical bytes
    let transportSHA256: String      // SHA-256 of bytes
    let orderingToken: String        // from the kind's DrivePayloadIdentityPolicy
    let contentFingerprint: String   // section 4.3
    let fingerprintVersion: String
}

enum CaptureOutcome: Sendable {
    case captured([CapturedFile])            // one per requested kind, all or nothing per kind
    case partial([CapturedFile], blocked: [ExportFileKind: CaptureBlock])
    case inaccessible                        // protected data or HealthKit database unavailable
    case failed(CaptureFailureCategory)      // query failure, cancellation, expiration
}

protocol DailySnapshotReading: Sendable {
    func capture(_ request: CaptureRequest) async -> CaptureOutcome
}
```

The health adapter runs the existing daily export queries for the frozen request and validates the bytes through `DailyHealthExportIdentityPolicy.validate`. The food adapter builds through `FoodDailyExportBuilder` and validates through `DailyFoodExportIdentityPolicy.validate`. Each kind succeeds or fails on its own, as the two manual files do (food contract D3). `CaptureBlock` carries closed categories only (for example `projectionConflict` for the food builder's blocked state); never a value or a message.

### 3.3 Durable queue

```swift
enum QueueLoadFailure: Error, Sendable { case unavailable, corrupt, unsupportedVersion(Int) }
enum QueueCommitFailure: Error, Sendable { case unavailable, full(QueueLimit), ioFailure }

protocol ExportQueueStoring: Sendable {
    func load() throws -> ExportQueueState  // throws QueueLoadFailure
    func payload(for itemID: String) throws -> Data  // throws QueueLoadFailure
    func commit(_ transaction: ExportQueueTransaction) throws  // throws QueueCommitFailure
}
```

`ExportQueueTransaction` lists added payloads, removed payloads and the replacement state document. A commit is atomic: after a crash, `load` returns either the state before the commit or the state after it, never a mixture. `unavailable` (locked, or the directory cannot be protected) is never treated as an empty queue. `corrupt` and `unsupportedVersion` stop all automatic work and show a blocked status; the queue is not reset or reinterpreted (section 5.4).

### 3.4 Transfer lifecycle

```swift
enum TransferOutcome: Sendable {
    case verified(orderingToken: String, created: Bool)
    case unchangedVerified(orderingToken: String)
    case superseded                   // remote already holds a newer snapshot (staleSnapshot)
    case uncertain                    // submission may have committed; reconcile later
    case retryable(after: Duration?)  // definitely not committed; transient (transport, 429, 5xx)
    case waiting(TransferWait)        // offline, Low Data Mode, credentials locked
    case blocked(TransferBlock)       // needs the person: sign-in, destination, identity, permission, quota
}

protocol ExportTransferring: Sendable {
    func submit(kind: ExportFileKind, reportDate: String, payload: Data,
                accountID: String, folderID: String) async -> TransferOutcome
    func reconcile(kind: ExportFileKind, reportDate: String, payload: Data,
                   accountID: String, folderID: String) async -> TransferOutcome
    func requestCancellation(kind: ExportFileKind) async
}
```

`DriveExportTransferAdapter` maps the existing `DailyDriveExportResult` and `DailyDriveExportFailure` cases onto these outcomes (section 6.1). It never builds bytes and never reads HealthKit (BE4).

### 3.5 Other injected dependencies

`ExportClock` (`now()`), the reporting `Calendar` and time zone provider, an identifier generator for item IDs, and a SHA-256 function are injected into the coordinator, so every domain policy is deterministic under test.

## 4. Pure policies (`BackgroundExportDomain`)

### 4.1 When work is due

Inputs: `now`, the reporting time zone, the consent record, the chosen interval, the queue state (read attempts, finalisation records, items).

- **Today (BE3).** Today is due when automatic export is on, at least one kind is chosen, and either no read of today has been recorded or `now` is at least one interval after the start of the last counted read of today. The interval is 1 hour (default), 4 hours or 24 hours ("daily"). Triggers only give the coordinator an opportunity; the throttle decides. A read counts against the throttle when it reached HealthKit and finished with `captured`, `partial` or `failed`; an `inaccessible` read does not count, because no data was read.
- **Previous day (BE2).** Date D is due for finalisation of kind K when automatic export is on, K is chosen, D lies within the seven complete days before today (`DailyExportWindow.availableDays` without today), D has no finalisation record for K, and `now` is at or after 10:00 local time on D + 1 in the reporting time zone. On a day where 10:00 does not exist, the first instant after it counts. A failed finalisation read is retried at later opportunities, at most once per chosen interval, until D leaves the window.
- Any opportunity counts, including a foreground return. Foreground runs are recovery: the P1 diagnostics label them by trigger so they are never counted as unattended evidence.
- When D leaves the window unfinalised, its status reads "left to manual export"; no automatic read of D happens again.

Work order within a run: finalisations first, oldest date first, then today. Within one date, health before food (food contract D3).

### 4.2 Day finalisation

- A finalisation capture uses `ExportWindowKind.completeDay`: the same frozen window manual export uses for a previous day (local midnight to the next local midnight, `data_as_of` at that midnight), so the health file carries the existing `historical-v2|data_as_of|exported_at` ordering token and the food file `food-v1|data_as_of|exported_at`.
- The finalisation record for (D, K) is written only after the transfer reports `verified` or `unchangedVerified` for a complete-day capture of D, or after the fingerprint rule (4.3) finds that a complete-day file with the same content is already verified for (D, K), for example from a manual export of D.
- A finalised (D, K) is never redone automatically. The person can still export D manually; a manual export never clears the record.
- A provisional today file captured before midnight is still uploaded after midnight if it is the newest unsent file for its date: its bytes remain a valid snapshot. Its `data_as_of` is before midnight, so the later complete-day file always orders after it.
- Reporting time zone change: work for dates captured under another time zone is not finalised automatically; queued items keep their original captured identity and still upload, and status reads "left to manual export (time zone changed)". Nothing is relabelled (daily export contract, Daily identity and time).

### 4.3 Content fingerprint versus transport hash

- **Transport hash:** SHA-256 of the exact bytes. It is what Drive metadata (`whrPayloadSHA256`) and readback verification use. Unchanged.
- **Content fingerprint (`content-fp-v1`):** SHA-256 over a domain-separated input: the fingerprint version, the kind, the window kind, `report_date`, `time_zone`, the schema version, and the canonical bytes of the same document re-encoded with its **generation fields** set to a fixed sentinel. Each schema version of each kind owns a closed list of generation fields, written once in the builder adapter and pinned by a test:
  - health schemas 3, 6, 7, 8 and 9: `exported_at`, `data_as_of`, and every window end that equals the cutoff (`day_window.end`, the VO2 max windows ending at refresh, the last glucose hourly bin's end);
  - food schemas 1, 2, 3, 5 and 7: `exported_at` and `data_as_of`.
- A field missing from the list is content. A new schema version with no list yet has a fingerprint equal to its transport hash, so it is never skipped. Errors are therefore in the safe direction: a missed generation field causes an extra upload, never a skipped change.
- **Skip rule (BE5):** a captured file is not uploaded when its fingerprint equals the fingerprint of the last verified upload for the same (date, kind, window kind). The item is removed and the status records "checked, unchanged" with the capture time. The remote file keeps its earlier `data_as_of`; a local check never changes what the remote file advertises (#560 plan, invariant 6).
- The coordination lane (section 6) records the fingerprint of every verified upload of either path, manual or automatic, so a manual export with different content is never masked by an older automatic one.
- Because the window kind is in the fingerprint, a complete-day capture never matches a provisional upload, and finalisation always uploads a complete-day file at least once.

### 4.4 Supersession

For one (date, kind) the queue holds at most one item in `captured` or `blocked`, and at most one in `submitting` or `uncertain`.

- A new capture replaces an older item in `captured` or `blocked` for the same (date, kind) (BE5: the newest pending file wins). The older payload is removed in the same commit.
- An item in `submitting` or `uncertain` is never replaced or discarded. The new capture waits behind it; the uncertain item is reconciled first.
- A complete-day capture replaces a provisional unsent item for the same date and kind.
- An item whose transfer reports `superseded` (Drive holds a newer snapshot, for example from manual export) is removed without retrying.

### 4.5 Upload order

1. Reconciliation of `uncertain` items, oldest first.
2. Complete-day files, oldest date first (BE5: yesterday's final files before today's).
3. Provisional files for dates other than today, oldest first.
4. Today's provisional files.

Within one date, health before food. Items waiting on backoff are skipped until due; items in `blocked` are skipped. Health and food are acknowledged independently; one failing never marks the other as failed.

### 4.6 Retry and backoff (P0-Q3)

- At most **8** counted failed attempts per item. A counted attempt is a `retryable` outcome or an `uncertain` outcome that reconciliation later shows did not commit.
- Backoff before attempt n (n from 2): 1 minute × 2^(n−2), capped at 6 hours, with ±20% jitter from the injected randomness. A `Retry-After` value replaces the computed delay when longer, capped at 24 hours.
- `waiting` outcomes (no network, Low Data Mode, credentials locked) are not attempts. The item waits for the next opportunity.
- A 401 gets the existing single forced token refresh inside `DailyDriveExportCoordinator`; a second rejection is `blocked(.signInNeeded)`.
- After the eighth counted failure the item becomes `blocked(.retryLimit)`. A newer capture replaces it (4.4); for a complete-day file, the person's Retry or a manual export resolves it.
- At most 2 upload attempts per item within one run, and no new stage starts with less than 5 seconds of the run's deadline left.

## 5. Queue format and state machine

### 5.1 Location and protection

- Directory `background-export-v1/` inside the app-owned health-data directory, prepared through `LocalHealthStorageDirectory` (excluded from backups, verified), with `FileProtectionType.complete` on the directory and every file.
- One state document `queue-state.json` and one payload file per item, `payload-<itemID>.json`. The payload holds the exact validated bytes; nothing else.
- Writes: the payload file is written atomically first, then the state document is replaced atomically; a payload not named by the state document is removed on the next successful load. A state document naming a missing payload marks that item `blocked(.payloadMissing)` and never invents bytes.
- Payload bytes, note text and health or food values never appear in the state document, logs, `os_log`, UserDefaults, notifications or diagnostics.

### 5.2 State document, `background-export-queue` version 1

The queue's version is its own line, independent of every export schema.

```json
{
  "queue_format": "background-export-queue",
  "queue_version": 1,
  "consent": {
    "consent_version": 1,
    "revision": 3,
    "enabled": true,
    "kinds": ["food", "health"],
    "interval": "PT1H",
    "account_id": "<Drive account permission ID>",
    "folder_id": "<bound folder ID>",
    "health_inclusions": { "notes": true, "glucose_readings": false, "nutrition_source": "<bundle identifier>" },
    "disclosure_version": "background-export-consent-v1",
    "changed_at": "2026-11-29T09:00:00.000+00:00"
  },
  "reads": [ { "report_date": "2026-11-29", "window": "provisionalToday", "started_at": "...", "outcome": "captured" } ],
  "finalised": [ { "report_date": "2026-11-28", "kind": "health", "fingerprint": "...", "ordering_token": "...", "verified_at": "..." } ],
  "last_verified": [ { "report_date": "2026-11-28", "kind": "health", "window": "completeDay", "fingerprint": "...", "transport_sha256": "...", "ordering_token": "...", "verified_at": "...", "path": "automatic" } ],
  "items": [
    {
      "item_id": "...", "report_date": "2026-11-29", "time_zone": "Europe/London", "kind": "health",
      "window": "provisionalToday", "cutoff": "...", "consent_revision": 3,
      "account_id": "...", "folder_id": "...",
      "transport_sha256": "...", "content_fingerprint": "...", "fingerprint_version": "content-fp-v1",
      "ordering_token": "...", "byte_count": 43438,
      "state": "captured", "attempts": 0, "next_attempt_at": null, "block": null,
      "captured_at": "...", "updated_at": "..."
    }
  ]
}
```

Dates use the millisecond ISO 8601 form with offset. Keys are sorted on write; decoding and re-encoding reproduces the document byte for byte. `reads`, `finalised` and `last_verified` keep only dates in the current window plus the day before it, so the document stays small.

### 5.3 States and transitions

| State | Meaning | Leaves by |
|---|---|---|
| `pendingIntent` | Work is due for (date, window, kinds) and protected storage was writable, but no complete capture exists yet | capture commit → `captured`; date leaves window → removed with status |
| `captured` | Validated bytes and metadata committed; not yet sent | fingerprint skip → removed; supersession → removed; submit begins → `submitting`; consent revision change → removed |
| `submitting` | Submission intent persisted before any network work | `verified`; `uncertain`; definitely-not-sent failure → `captured` with backoff; `blocked` |
| `uncertain` | The submission may have committed; bytes kept for reconciliation | reconcile shows committed → `verified`; shows not committed → `captured` (same bytes, counted attempt) or removed if consent changed; still unknown → stays `uncertain` |
| `verified` | Remote metadata and bytes verified | same commit records `last_verified` (and `finalised` for a complete day), removes the payload and the item |
| `blocked` | Cannot continue without the person or a newer capture | explicit Retry or a fixed cause → `captured`; newer capture → replaced (not if it was uncertain before blocking) |

Rules:

- When protected storage is unavailable, no state is written. Due work is not lost, because due-ness is recomputed from the clock and the persisted read and finalisation records at the next unlocked opportunity. This is the conservative reconciliation path for intent that could not be persisted (#560 plan, step 1).
- An item found in `submitting` at load (crash or termination during upload) is treated as `uncertain`.
- A lock or error during a read never produces a `captured` item, and never an empty-day file (BE4). A successful read with no visible data is a legitimate capture with the existing `no_data_or_access` and empty-day meanings.
- Expiration cancels the current stage: a read or build in progress commits nothing; an upload is cancelled through `requestCancellation`, and the item becomes `captured` (cancelled before submission) or `uncertain` (after submission) as the Drive coordinator reports.

### 5.4 Corrupt or unsupported queue

A state document that fails to decode, fails the byte-for-byte check, or carries an unknown `queue_version` stops all automatic captures and uploads. Status reads "Automatic export stopped: its local queue needs attention". Developer tools offers "Reset automatic export queue", which (after confirmation) removes the directory and returns the feature to off with a new consent revision. The file is never silently replaced, migrated by guess or treated as empty. Manual export is unaffected.

### 5.5 Representative sizes (measured 29 November 2026, synthetic data only)

Measured from the repository's synthetic goldens and fixtures, and from synthetic arrays built with the exported entry shapes:

| Payload | Bytes |
|---|---|
| Health file, schema 3 goldens (`nilNotesAndNutrition`, `populated`, `populatedNutrition`) | 10,819 to 43,776 |
| Glucose readings block, 288 / 1,440 / 2,000 readings (5-minute, 1-minute, the existing bound) | about 18,000 / 91,000 / 126,000 |
| Workout heart-rate readings, 3,600 / 7,200 entries (one or two hours at 1 Hz) | about 1.07 MB / 2.13 MB |
| Workout heart-rate readings at the existing 100,000-entry bound | about 29.6 MB |
| Food file, food-daily v1 to v3 fixtures (0 to 9 entries) | 7,098 to 48,161 (about 4.5 KB per entry) |

A typical day is 20 to 200 KB per file. A workout day with heart-rate readings is 1 to 3 MB. The existing per-workout bound sets the theoretical ceiling.

## 6. Shared coordination with manual export

- One `BackgroundExportCoordinator` actor is created at the composition root and owns an **export lane**: every Drive write for daily files, manual or automatic, health or food, runs through it, one at a time. Manual Export calls the lane; it no longer calls the two `DailyDriveExportCoordinator` actors directly. The lane waits for the running operation instead of failing with `busy`, and a manual export always goes before queued automatic work.
- Manual export is otherwise unchanged: same preview, same review, same bytes, same results. After a verified manual upload the lane records `last_verified` for that (date, kind, window) so the fingerprint rule sees it, and removes any older unsent automatic item for that (date, kind).
- A manual export of today while an automatic today item is `uncertain` is held by the existing rule that an unresolved submission blocks newer content; the lane reconciles the uncertain item first.
- Ordering stays with the existing policies: an older snapshot can never overwrite a newer one, whichever path produced it.

### 6.1 Mapping existing Drive outcomes

| `DailyDriveExportCoordinator` result or failure | `TransferOutcome` |
|---|---|
| `verified`, `cancelledAfterSubmissionVerified` | `verified` |
| `unchangedVerified` | `unchangedVerified` |
| `staleSnapshot` | `superseded` |
| `unresolvedRequest`, `transportFailure` after submission | `uncertain` |
| `transportFailure` before submission, `rateLimited` | `retryable` |
| `credentials(.indeterminate)` while protected data is unavailable, or no network | `waiting` |
| `credentials(expired, denied, revoked, missing)`, `credentialsRejected` | `blocked(.signInNeeded)` |
| `destinationChangeRequiresMigration`, `accountMismatch`, `identityRecoveryAmbiguous` | `blocked(.destination)` |
| `remoteMissing`, `remoteMoved`, `remoteTrashed`, `remoteMetadataMismatch`, `remoteContentMismatch` | `blocked(.remoteFile)` |
| `permissionDenied`, `quotaExceeded` | `blocked(.drive)` |
| `invalidPayload`, `persistenceFailure`, `staleCompletion` | `blocked(.internal)` |
| `busy` | not reachable through the lane; treated as `retryable` if it occurs |

The remote-file recovery paths (Picker recovery, replacement override) stay manual and explicit.

## 7. Numeric bounds (P0-Q3, accepted)

| Bound | Value |
|---|---|
| Interval choices | 1 hour (default), 4 hours, daily (24 hours) |
| Finalisation time | 10:00 local, reporting time zone, on the following day |
| Window | today plus the seven previous complete days (8 dates) |
| Upload attempts per item | 8 counted failures, then `blocked(.retryLimit)` |
| Backoff | 1 minute doubling to a 6-hour cap, ±20% jitter; `Retry-After` honoured up to 24 hours |
| Attempts per item per run | 2 |
| Items per (date, kind) | 2 (one `captured` or `blocked`, one `submitting` or `uncertain`) |
| Items in total | 32 (8 dates × 2 kinds × 2) |
| Bytes per item | 32 MiB; a larger capture is not queued and shows "too large for automatic export; use Export" |
| Bytes in total | 96 MiB; a capture that would exceed it is not queued, nothing already queued is evicted, and status shows it |
| Age | a non-uncertain item expires when its date leaves the window; an `uncertain` item never expires and blocks its identity until reconciled, with status "needs attention" |
| Stage start margin | no new stage with under 5 seconds of budget left |

## 8. Consent, revision, disabling and changes

### 8.1 Consent

- Off by default. Turning it on is an explicit action in Settings › Export, available only while a Google account and folder are already bound for manual export.
- The consent screen names the destination account and folder, the files chosen (Health file, Food file, each off until chosen; P0-Q1), what each file contains (the health file includes that day's notes, selected-source nutrition and, if Glucose readings is on, the individual readings), the interval, that uploads may use mobile data (P0-Q2), that iOS decides when the app runs so nothing is guaranteed, and that the phone must be unlocked.
- The consent record (section 5.2) is stored in the protected queue state. A non-sensitive mirror (`enabled` and the interval only) is kept in UserDefaults so that launch-time registration of observers and tasks can be skipped while the feature is off, even before the protected state is readable. The protected record is the authority; the mirror never authorises a read or an upload.

### 8.2 Revision

The revision increases whenever the person changes the chosen kinds, the account, the folder, a health inclusion (notes, glucose readings, the nutrition source) or when the disclosure text version changes. Each item carries the revision it was captured under.

- `captured` or `blocked` items with an older revision are removed in the same commit as the change.
- `submitting` or `uncertain` items keep their revision and destination. They are only reconciled, never resubmitted; if reconciliation shows the earlier submission did not commit, the item is removed.
- Changing the interval alone does not change the revision; it only changes when today is next due.

### 8.3 Turning it off

Turning automatic export off writes `enabled: false` with a new revision, cancels scheduled tasks, disables HealthKit background delivery for the export's types, requests cancellation of any running stage, and removes every `captured` and `blocked` item. While off, the app makes no automatic HealthKit read, build or Drive request. `uncertain` items keep their payload until the next manual export of that identity reconciles them through the existing coordinator, or until automatic export is turned on again; status names them. Bytes already sent cannot be recalled; files in Drive stay until the person deletes them.

### 8.4 Account or folder change, disconnect

- A change of account or folder is a revision change (8.2). Old items are never retargeted to the new destination.
- Disconnecting Google, or a revoked or expired session, blocks uploads (`blocked(.signInNeeded)`) and leaves captures to continue only if the person keeps automatic export on; status says uploads are waiting for sign-in. P3 decides whether disconnect also turns automatic export off; the default proposal is yes, with uncertain items kept as in 8.3.
- Forgetting a trashed or missing folder abandons the identities exactly as manual export does today, and removes queued items for that destination except `uncertain` ones, which become `blocked(.destination)`.

### 8.5 Cancellation semantics

Cancellation is best effort. Before submission it is complete: nothing is sent. After submission the outcome is whatever reconciliation finds; the item is never reported as cancelled when the bytes may have arrived, and the status reports the reconciled result.

## 9. Platform mechanisms (P1 adds them, for evidence only)

- `HKObserverQuery` for each exported sample type that supports it, with `enableBackgroundDelivery(for:frequency: .hourly)`, registered at launch before delivery, requiring the `com.apple.developer.healthkit.background-delivery` entitlement. P1 lists which exported types are observable and which rely on scheduled refreshes only.
- `BGAppRefreshTask` (refresh) and `BGProcessingTask` with `requiresNetworkConnectivity` (upload, P2 onward), identifiers in `BGTaskSchedulerPermittedIdentifiers`, and `UIBackgroundModes` `fetch` and `processing`.
- `protectedDataDidBecomeAvailableNotification` and `willEnterForegroundNotification` become opportunity sources while the app is running. The existing handler in `WeeklyHealthReportApp.swift` (notes storage retry and saved-key recheck) is unchanged; the export opportunity is added beside it, not into it.
- Local food and note saves are `localDataChange` opportunities; they only make today eligible at its next due time.

## 10. P1 diagnostic protocol

P1 measures how often unlocked background runs happen, as evidence for best effort. There is no freshness bar and no pass or fail (BE1). It reports a distribution.

### 10.1 Build

- An opt-in local diagnostic, behind Developer tools › Background export diagnostics, off by default, in the internal build only.
- It registers the section 9 mechanisms and, at each opportunity, runs the due policy and, when today or a finalisation is due and data is readable, the real read and build for the chosen kinds. Built bytes are validated, their size bucket and fingerprint-changed flag recorded, and then discarded. **Nothing is queued and nothing is uploaded in P1.** No Drive request is made.

### 10.2 What each event records

| Field | Values |
|---|---|
| `event_id` | random per event |
| `trigger` | the `ExportTrigger` value; plus `launch`: cold background launch, warm, or foreground |
| `received_at` | wall-clock time with offset |
| `protected_data_available` | true or false at start |
| `due` | today, finalisation (with the date's offset from today), or nothing |
| `read_outcome` | not attempted, captured, partial, inaccessible, failed (category only) |
| `durations_ms` | read, build, whole handler |
| `budget` | deadline given or none; expiration fired true or false |
| `recovered` | true when this run completed work that an earlier event found due but could not do |
| `size_bucket` | under 64 KB, under 1 MB, under 8 MB, larger (per kind) |
| `fingerprint_changed` | true or false against the previous P1 capture of the same date and kind |
| `environment` | OS version, build number, Low Power Mode, Background App Refresh status |

No health values, note text, bytes, fingerprints, tokens, account or folder identifiers, or source names are recorded. The log is a JSON Lines file in the protected, backup-excluded directory, capped at 5,000 events or 2 MB (oldest removed first), and deleted when the diagnostic is turned off.

### 10.3 Owner review

- Run for seven consecutive days with ordinary phone use, the debugger detached, and no deliberate launches of the app. Note the build, OS and settings at the start.
- The diagnostics screen shows the summary on the device: opportunities by trigger and launch kind; the share of opportunities with protected data available; readable unattended runs per day and per hour of day; gaps between readable unattended runs (median, 90th percentile, maximum); time from 10:00 to the first readable unattended run on each day; read and build durations; expirations; recoveries.
- The owner reviews the screen and shares a screenshot or a summary in their own words if they choose; the diagnostic has no copy, share or upload action.
- Foreground events are listed separately and never counted as unattended runs.
- The P1 record in the repository holds the sanitised summary only. It states the conditions tested and does not claim an iOS scheduling guarantee.

P1 needs from the owner: a device to run the internal build for seven days, the go-ahead for the HealthKit background-delivery entitlement and the background modes in that build, and a start date. P1 makes no upload and needs no Drive approval.

## 11. Contract tests to write first (P2)

Pure (`BackgroundExportDomainTests`, synthetic values only):

1. Today due: first read, before and after each interval, inaccessible reads not counted, failed reads counted, interval change mid-day.
2. Finalisation due: before and after 10:00, a day without 10:00 (DST), D + 1 opportunities missed until a later day, the window edge (D leaving the window), already finalised, per kind independence.
3. Time zone change between capture and finalisation; midnight crossing during a run keeps the frozen date.
4. Fingerprint: generation-only differences match; any value change, schema change, window-kind change or time zone change differs; a schema without a generation list equals the transport hash; the per-schema generation lists are pinned.
5. Supersession: newer captured replaces captured and blocked; never replaces submitting or uncertain; complete replaces provisional.
6. Upload order: uncertain first, complete days oldest first, then provisional past days, then today; health before food.
7. Retry: attempt counting, backoff values with fixed jitter, `Retry-After` longer and shorter, caps, waiting outcomes not counted, retry limit.
8. Limits: per-item, total bytes, per (date, kind) and total count; no eviction of queued items.
9. Consent revision: which changes bump it; old-revision captured items removed, uncertain kept and reconcile-only.

Application (`BackgroundExportApplicationTests`, fakes for every port):

10. A trigger alone causes no read when not due; a due trigger with locked storage writes nothing and the work is found again at the next unlocked opportunity with no new trigger.
11. Lock or failure mid-read never commits an item; legitimate no-data capture commits with its existing meaning.
12. Health and food succeed and fail independently, at capture and at upload.
13. Crash at each commit boundary (payload written, state not; both written) recovers to the old or the new state.
14. `submitting` found at load becomes `uncertain`; reconcile outcomes drive each transition.
15. Expiration at each stage.
16. Duplicate triggers and concurrent opportunities produce one run at a time.
17. Manual export through the lane: goes first, records `last_verified`, removes older unsent items, cannot race an automatic write for the same file, and is reconciled behind an uncertain item.
18. Disable with captured, submitting and uncertain items; account and folder change; disconnect.
19. Corrupt, unknown-version and missing-payload queue states block and never reset.

File queue adapter (`BackgroundExportFileQueueTests`, in a temporary directory):

20. Atomic commit and orphan cleanup, byte-for-byte state round trip, protection and backup-exclusion attributes requested, `unavailable` distinct from empty.

Transfer adapter (app tests, the existing mock transport):

21. Every row of the section 6.1 mapping, including lost response and reconciliation through the existing coordinator.

Alternate queue or transfer adapters must pass tests 13, 14, 20 and 21 unchanged.

## 12. Contract amendments (accepted, in force from P3)

### 12.1 Daily export contract

Recorded as a section of [daily-export-contract.md](daily-export-contract.md): automatic captures are full daily snapshots built by the same queries and serializer; a complete-day capture uses the existing previous-day window and `historical-v2` token; a lock or error is never an empty day; identity and ordering are unchanged and shared with manual export through one lane; the "does not authorise automation" sentence is superseded for this feature only, from P3.

### 12.2 Food daily export contract

Recorded as an amendment note at the top of [food-daily-export-contract-v1.md](food-daily-export-contract-v1.md), where file identity lives: the same rules for the food file, with its own `food-v1` token, its own registry and an independent acknowledgement; a blocked food projection is never queued as an empty day.

### 12.3 Privacy and egress

Recorded in [privacy-and-egress.md](privacy-and-egress.md) as an accepted, not-in-force section. In the P3 PR the Google Drive row's "When" becomes "When the user chooses Export, or automatically under the standing consent of [background-export-v1.md](background-export-v1.md) while it is on", and the sentence "No analytics, tracking, crash SDK, backend, account system or background delivery." becomes "... or background delivery, except automatic daily export to the bound Google Drive folder while it is on." The destination, the payloads and the scope are unchanged. The rule that egress is user-initiated gains this as a named exception, like Confirm suggestions.

### 12.4 Privacy policy (approved wording, applied in the P3 PR)

`privacy-policy.txt` is bundled and served from `main`, so it changes when the feature ships. Effective date: the P3 merge date. In "Sharing and Google Drive", the sentence "No automatic export, background sync or offline upload queue runs." is replaced by:

> If you turn on Automatic export in Settings, the app also sends the files you chose (the health file, the food file or both) to the same Google Drive folder by itself, when iOS lets it run and your iPhone is unlocked. It is off by default. It sends the same kind of files as Export, with the same contents, and uses mobile data if Wi-Fi is not available, unless Low Data Mode is on. Files waiting to be sent are kept on your iPhone with iOS file protection and excluded from backups, and removed once Drive confirms them. iOS decides when the app may run, so there is no fixed time. Turning it off stops further automatic reads and uploads; files already sent stay in Drive until you delete them.

No new destination, scope or data category is introduced, so the Apple Health and other sections are unchanged.

## 13. Architecture gate summary

- **Responsibilities:** section 2. **Dependency direction:** domain ← application ← adapters; composition root wiring only.
- **Invariants (closed):** read-only HealthKit; existing schemas and bytes; unknown never zero and lock never empty; one canonical file per date and kind with existing ordering; exact-byte verification before any success; no new destination or scope; no loosening of protection; uncertain payloads never discarded; consent revision binds every item.
- **Extension axes (open):** opportunity sources, snapshot readers per file kind, the queue store, the transfer lifecycle. A new file kind adds a reader, a generation-field list and a transfer mapping; it does not change the domain policies.
- **Contract tests:** section 11.
- **Gate status:** reviewed blind before merge of this document; findings and their resolution are recorded in section 14.

## 14. Review record

To be completed by the architecture-gate and invariant reviews of this PR.
