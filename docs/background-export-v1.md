# Background daily export v1: specification and architecture gate (#560)

Status: **P0 specification, revision 20** (30 November 2026), within owner decisions BE1 to BE5. P1's diagnostic and P2's queue, lane and transfer code exist (P2: [background-export-v1-p2.md](background-export-v1-p2.md)); no automatic upload exists until P3. Revisions 2 to 18 fold the blind architecture gates of revisions 1 to 4 (FAIL three times, then PASS WITH CHANGES) and the invariant reviews of revisions 3 to 17 (section 14). The amendments in section 12 are accepted but **not in force**: the on-device HealthKit background delivery amendment came into force with the P1 pull request (internal builds only); the Drive plan's slice B note is in force from the merge of the P2 pull request; the automatic Drive upload amendment (12.3 part B) is in force from the P3 pull request that wires it ([background-export-v1-p3.md](background-export-v1-p3.md)); no build from `main` offers the setting until the owner's P4 approval names a build (superseded by #587, below). The bundled privacy policy changes in that P3 PR, as [food daily export v1](food-daily-export-contract-v1.md) established for wording that describes shipped behaviour. **Amendment, 1 December 2026 (#587):** every Release build from `main` now offers automatic export (Debug builds do not); see [background-export-v1-p3.md](background-export-v1-p3.md) D1.

Owner decisions taken during P0 (29 November 2026, decided, not provisional):

- **P0-Q1, file choice.** The health file and the food file are separate, explicit choices at setup, both off until chosen. Neither inherits the manual Export screen's Food log row.
- **P0-Q2, network.** Automatic uploads may use any network, mobile data included. There is no Wi-Fi-only setting in v1. iOS Low Data Mode is honoured: while it is on, automatic uploads wait.
- **P0-Q3, bounds.** The retry, backoff and queue bounds in section 7 are accepted as proposed. P1 evidence may revise them before P2, through an amendment to this document.
- **P0-Q4, manual export and unresolved submissions.** From P2, an export (manual or automatic) that meets an unresolved submission on that day's file first checks it against Drive by hash and continues if it is settled; it is still blocked, with today's message, only when Drive cannot tell. The reconcile reads (metadata and content of that day's file) happen inside the person's Export action, against the same destination, and send no payload, so the Drive row's "Only when the user chooses Export" stays true and the egress rule on changing when a request happens needs no edit for P2. This applies to earlier unresolved manual exports too, a deliberate small change to manual export beyond BE1's "unchanged" (section 2 addition 1, and the slice B note in the Drive plan). Two failure-path corrections also reach manual export (additions 3 and 7: a locked Keychain is reported as such, and a refused refresh after a 401 releases its pending record); they add no request.

## 1. Outcome and boundary

Once the person has turned it on, the app uploads the chosen daily files to the Google Drive folder that manual export already uses, whenever iOS gives the app time to run and the phone is unlocked. It is best effort (BE1): there is no deadline, freshness or delivery promise, the feature is off by default, and manual export keeps working as it does today.

In scope: today's files refreshed at most once per chosen interval (BE3), each previous day finalised once after 10:00 (BE2), the three separate stages read, build and upload (BE4), and the smarter upload rules (BE5).

Out of scope, and closed by this document:

- No new destination, server, OAuth scope or data category. The destination is the account and folder already bound for manual export, under `drive.file`.
- No loosening of file or credential protection. Queue files use complete file protection; the Drive Keychain items keep `kSecAttrAccessibleWhenUnlockedThisDeviceOnly`. A locked phone therefore blocks both reads and uploads, and the feature waits.
- No HealthKit writes, no medical interpretation, no change to any export schema or byte form.
- Bounded backfill: automatic export fills missing days from the start date the person confirmed, at most 60 complete days back. Dates before the start date or older than that are never sent automatically.
- No app extension. All work runs in the app process; a later extension would need its own coordination design.

## 2. Responsibilities and module homes

A new Swift package, `Packages/BackgroundExportKit`, holds the pure and testable parts. Platform adapters live in the app target, which already owns HealthKit, the Drive session and the composition root.

| Responsibility | Home | Depends on |
|---|---|---|
| Due work, eligibility, day finalisation, the content fingerprint's input format and version (the per-schema generation path lists live in the reader adapters), supersession, upload order, retry and backoff, queue limits, consent revision comparison | `BackgroundExportDomain` (new target): pure value types and functions | Foundation value types only; calendar, clock and randomness passed in |
| Run orchestration: take an opportunity, decide work, call the reader, commit to the queue, hand uploads to the lane, record outcomes | `BackgroundExportApplication` (new target): the `BackgroundExportCoordinator` actor and the consumer-owned ports in section 3 | `BackgroundExportDomain` |
| Durable queue: atomic commits, payload files and their hashes, orphan cleanup, file protection on every write | `BackgroundExportFileQueue` (new target): file-system adapter conforming to `ExportQueueStoring`, given its directory URL, an `ExportHashing` and a file-protection applier (as `FilePersonalFoodDatabaseStore` does) by the composition root | `BackgroundExportApplication`, Foundation |
| The single serialisation point for every daily Drive registry writer, manual and automatic | App target, `DailyExportLane` actor (section 6), created once at the composition root | the two Drive coordinators |
| HealthKit observer registration, `BGTaskScheduler` handlers, protected-data, foreground and network-path observation | App target, `WeeklyHealthReport/BackgroundExport/` | HealthKit, BackgroundTasks, UIKit, Network, `BackgroundExportApplication` |
| Health snapshot reading and building | App target adapter over the existing `DailyHealthExportService` and `DailyHealthExportSerializer` | existing app types |
| Food snapshot building | App target adapter over the existing `FoodDailyExportBuilder` and `FoodDailyExportSerializer` | FoodLedgerKit |
| Drive transfer lifecycle | App target adapter, `DriveExportTransferAdapter`, calling the lane | the lane, DriveExportKit |
| Consent, interval, file choices and status | Presentation: a Settings contribution and an Export screen status block | `BackgroundExportApplication` |

Dependency direction: domain ← application ← (file queue, app adapters, presentation). Only the composition root wires concrete adapters. No framework or persistence type crosses a port: ports carry plain values and `Data`.

**Composition root ownership.** Today both `DailyDriveExportCoordinator` instances are built privately inside `DailyDriveSessionController.init` (`WeeklyHealthReport/GoogleDrive/DailyDriveSessionController.swift`, around line 445). Each instance has its own `busy` guard, and `persist` rewrites the whole registry it read at the start of an operation, so two instances over one Keychain registry would lose each other's updates; the OAuth refresh state also lives in that controller's `AppAuthDriveSession`. P2 therefore moves construction to the composition root: exactly **one** health coordinator, **one** food coordinator and **one** `AppAuthDriveSession`, injected into both `DailyDriveSessionController` and `DriveExportTransferAdapter`, and reached only through `DailyExportLane`. A test pins that the root builds one instance of each.

**Locked cold launch (P1 onwards).** Background launches can start the process while the phone is locked, which the app has not had to handle: `WeeklyHealthReportApp` builds `try? FoodLedgerCompositionRoot()` once per process, and that opens the protected GRDB store, so it stays nil after a locked launch; `DailyDriveSessionController` restores its local state once at init; `AppAuthDriveSession.restoreWithoutNetwork` leaves `authState` nil; and `DailyDestinationCoordinator.restoreWithoutNetwork` sets `destinationPartitionsAvailable = false` with nothing setting it back. Rule: every root or controller that reads protected data at construction (food ledger, Drive session controller and destination coordinator, notes) is either built lazily on first use while protected data is available, or re-attempts construction and restore on `protectedDataDidBecomeAvailable` and on returning to the foreground. Background handlers never construct them while locked; on a locked launch they record nothing durable and return. P1 takes the holder approach: `WeeklyHealthReportApp` keeps `foodLedger`, `settings` and the Drive session controller as `let` values handed to state objects at init, so P1 adds one observable `ProtectedRoots` holder, built at launch, that constructs those roots when protected data is first available and publishes them; the views and state objects read them from it. The P1 PR carries this rule and its tests (section 11, test 23), because P1 is the first phase that can launch the app in the background.

**DriveExportKit additions (P2, each with tests in a new `DriveExportKitTests` target with a mock transport; the existing tests keep passing. `DailyDriveExportRegistry` stays at format 1 with unchanged encoding: nothing below adds a persisted field, and a test pins that an existing registry decodes and re-encodes byte for byte. Addition 3 adds an enum case, so the exhaustive switches in `DailyDriveUserFacingLabels.swift` and `Tools/SyntheticDriveExport` (`DriveSessionController.swift`, through `HarnessCompatibility.swift`) gain a row in the same PR):**

1. `reconcilePending(reportDate:accountID:folderID:tokenProvider:)`: for an identity with a `submitted` or `uncertain` pending operation, reads the remote file's metadata and content and compares the content's SHA-256 and the ordering token with the pending record's `payloadSHA256` and `dataAsOf`, so it needs no local bytes (manual export may not have the automatic payload). It returns `committed`; `notCommitted` only when the remote content's hash equals the identity's `lastVerified` hash, or the pending kind is create and the file does not exist; and `unknown` for everything else: a 404 on an update identity, `remoteTrashed`, `remoteMoved`, `remoteMetadataMismatch`, third content, or a transport failure. It never submits. It applies to any submitted or uncertain pending operation, whichever path left it: the registry records no origin and stays at format 1. That changes, for this purpose only, the manual rule in [google-drive-export-plan.md](google-drive-export-plan.md) slice B ("an unresolved submission blocks newer content and creates no offline queue"): from P2 a person's next export first reconciles the unresolved submission by hash, as part of that user action, and only `unknown` still blocks. On `committed` it finalises the identity exactly as `export` does today.
2. `releasePending(reportDate:accountID:folderID:)`, only after `notCommitted`: resets the pending operation to `.reserved` with its `kind` kept (as `export` already does after a cancelled or mismatched create), so a later `export` of other bytes proceeds and a never-created file is still created under its reserved ID. It never leaves an identity with neither `lastVerified` nor `pending`.
3. A distinct locked outcome, `DailyDriveExportFailure.protectedDataUnavailable`, for `errSecInteractionNotAllowed` from every store call: `loadOrCreateRegistry`, `persist` (including inside `finalize`), `installationMarker`, the `abandon*` and `recover` paths, and `DailyDestinationCoordinator`'s loads and saves. Today these fold into `persistenceFailure` or `identityRecoveryAmbiguous`. `AppAuthDriveSession.didChange` saves a refreshed token with `try?`; P2 reports that failure to the session's owner, and because transfers only start while protected data is available (6.1 pre-checks), a lost save means only that the next transfer restores from the Keychain and refreshes again.
4. `Retry-After`, recorded by the coordinator: `DailyDriveAPI` is a stateless value shared by both coordinators and the session controller, its transport protocol carries no operation token, and `httpFailure(statusCode:data:)` does not see headers today. P2 therefore passes the response to the failure builder and, for 429 and 403 rate-limit responses only, attaches the parsed delay to the thrown error through a new `RetryAfterCarrying` protocol that the thrown value conforms to, keeping `DailyDriveAPI.Failure.httpStatus(Int, String?)` and `DailyDriveExportFailure.rateLimited` as they are for pattern matching. The coordinator reads the delay in `map` and records it against its own operation token, exposed as `retryAfter(operationToken:)`. Any new `DailyDriveTransporting` requirement gets a default implementation, so the app tests' mock, `Tools/SyntheticDriveExport/HarnessCompatibility.swift` and `SyntheticFixtureIdentityPolicy.swift` compile unchanged; the P2 gate lists any `httpStatus` match that must learn the new carrier. A rate limit on the upload itself stays on today's uncertain path (`isDefinitiveRejection` treats it as not definitive); its delay is kept for the backoff after reconciliation.
5. A read-only accessor for an identity's `lastVerified` and `pending` (values only, no secrets).
6. Operation ownership: `export` and `reconcilePending` take an `operationToken` (in memory only, never persisted beyond the existing `operationID`), and `requestCancellation(operationToken:)` cancels only the operation started with that token, so cancelling an automatic run can never cancel a manual export on the shared coordinator.
7. A definitive 401: when `submitWith401Refresh` gets a 401 and the forced refresh then fails, nothing was committed, so the pending operation is reset as for other definitive rejections (today it stays `.submitted` and the credentials failure is rethrown), and the failure surfaces as the credentials failure.

**Boundary enforcement (P1, with the first target):** `Packages/FoodLedgerKit/Scripts/check-boundaries.sh` hard-codes `package_root` to FoodLedgerKit and `check_imports` reads `$package_root/Sources/$target`. P1 gives `check_imports` a package-root parameter and adds a `Packages/BackgroundExportKit` section with fixture self-tests, as FoodLedgerKit has: `BackgroundExportDomain` may import only Foundation; `BackgroundExportApplication` only Foundation and `BackgroundExportDomain`; `BackgroundExportFileQueue` only Foundation and those two. None may import SwiftUI, UIKit, HealthKit, BackgroundTasks, Network, GRDB, Security, CryptoKit, DriveExportKit, FoodLedgerKit or a provider SDK (hashing is injected). The script also checks the package's declared targets and dependencies. CI gains `swift test --package-path Packages/BackgroundExportKit`, and the AGENTS.md gate list gains that line, in the P1 PR that adds the package.

**Directory preparation.** `LocalHealthStorageDirectory` is in the app target and sets backup exclusion only. The composition root prepares `background-export-v1/` through it and passes the URL to the file queue adapter, which requests `.completeFileProtection` on every write and `FileProtectionType.complete` on the directory and its `retained/` subfolder (5.4) through the injected applier; macOS `swift test` asserts the request, not the enforcement.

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

The app adapters (observer queries, task handlers, notifications) are opportunity sources: each turns its event into one `ExportOpportunity` and calls the coordinator. A trigger never reads, builds or uploads by itself (BE3). An observer callback calls its HealthKit completion handler once the read and build stages have returned or the budget is spent; it never waits for an upload. A `healthKitChange` opportunity has no deadline from iOS, so the coordinator applies a self-imposed budget of 20 seconds to it; P1 measures whether that fits.

### 3.2 Snapshot reader

```swift
enum ExportFileKind: String, Sendable, Codable { case health, food }
enum ExportWindowKind: String, Sendable, Codable { case provisionalToday, completeDay }

struct HealthInclusions: Sendable, Codable, Equatable {
    let glucoseReadings: Bool
    let nutritionSourceBundleID: String?
}

struct CaptureRequest: Sendable {
    let reportDate: String          // YYYY-MM-DD in the reporting time zone
    let timeZoneID: String
    let cutoff: Date                // frozen; next local midnight for a complete day
    let window: ExportWindowKind
    let kinds: Set<ExportFileKind>
    let healthInclusions: HealthInclusions   // from the consent record, never the live Export screen
    let consentRevision: Int
}

struct CapturedFile: Sendable {
    let kind: ExportFileKind
    let bytes: Data                  // validated canonical bytes
    let transportSHA256: String
    let orderingToken: String        // from the kind's DrivePayloadIdentityPolicy
    let contentFingerprint: String   // section 4.3
    let fingerprintVersion: String
}

enum CaptureOutcome: Sendable {
    case captured([CapturedFile])
    case partial([CapturedFile], blocked: [ExportFileKind: CaptureBlock])
    case inaccessible                        // protected data or the HealthKit database unavailable
    case failed(CaptureFailureCategory)      // query failure, cancellation, expiration
}

protocol DailySnapshotReading: Sendable {
    func capture(_ request: CaptureRequest) async -> CaptureOutcome
}
```

The health adapter calls the existing `DailyHealthExportService.refresh` with `selectedDay = reportDate`, the request's inclusions, `includeWorkoutEnrichment: true` as manual export does, and the real clock: that service takes its cutoff and `exported_at` from its own `now()` and the complete-day window from `DailyExportWindow.capture`. The adapter then checks that the snapshot's date, zone and window kind match the request; a mismatch (a midnight crossing between decision and read) returns `failed(.windowChanged)`. It does not count against the throttle, so the run decides again; this is the one bounded exception to one read per interval, possible only across midnight and at most once per run. `DailyHealthExportError.notesUnavailable` and HealthKit's database-inaccessible error map to `inaccessible`. Bytes are validated through `DailyHealthExportIdentityPolicy.validate`; notes are always part of schema 3 and later, so there is no notes inclusion. `CaptureRequest.cutoff` is the expected cutoff used for that check and for eligibility, not an input the service takes.

Lock during a read: some existing stages fold their own query errors into a labelled state inside a successful snapshot (for example `WorkoutHealthKitProjection` turns a heart-rate readings query error into `failed`), so a lock part-way through would otherwise produce a valid file. The adapter therefore watches `ExportProtectedDataStatus` for the whole read: if protected data became unavailable at any point between the read's start and its return, the result is `inaccessible` after a HealthKit query, which counts against the throttle and commits nothing (test 11a). A labelled `failed` state inside a read that stayed unlocked throughout is written as manual export writes it, but a complete-day capture carrying one is not finalised at once (4.2): up to 3 further complete-day captures give a later opportunity the chance to finalise a complete file.

Health error mapping: `HealthDataError.unavailable`, the HealthKit database-inaccessible error and `notesUnavailable` → `inaccessible`; `notesChanged` → `failed(.notesChanged)`, which counts against the throttle like any other failed read (the HealthKit queries had already run); `invalidWindow` → `failed(.windowChanged)`; `nutritionSourceRequired` and `nutritionSourceUnavailable` → `partial` with `CaptureBlock.nutritionSourceMissing`, a person-needed block for the health kind (4.7), because the consented source is no longer visible; its status copy says "no visible data or no access", never that the source was removed or access denied.

Time zone change: a queued item keeps its captured zone; if the existing admission check (`validate`) rejects it at upload, the outcome is `blocked(.internal)`, a person-needed block (4.7), never a relabelled file.

Food instants: `DailyFoodExportService.prepare(matching:)` takes its date, zone, `data_as_of` and `exported_at` from the health envelope, and the food contract says both previews share one refresh. When both kinds are captured in one run and health succeeds, food takes the health snapshot's instants exactly as manual export does. When only the food file is chosen, or health fails, the food adapter freezes its own window from the injected clock and calendar: today from local midnight to the capture instant, or a complete day from local midnight to the next, with `data_as_of` and `exported_at` in the food contract's millisecond format. This settles, for automatic captures only, the food contract's "Health and food previews share one refresh, so both carry the same `data_as_of`" (Export screen section). The food adapter builds through `FoodDailyExportBuilder` and validates through `DailyFoodExportIdentityPolicy.validate`. Each kind succeeds or fails on its own (food contract D3). `CaptureBlock` and `CaptureFailureCategory` are closed categories; never a value or a message.

### 3.3 Durable queue

```swift
enum QueueLoadFailure: Error, Sendable { case unavailable, corrupt, unsupportedVersion(Int) }
enum PayloadReadFailure: Error, Sendable { case unavailable, missing, hashMismatch }
enum QueueCommitFailure: Error, Sendable { case unavailable, full(QueueLimit), ioFailure }

protocol ExportQueueStoring: Sendable {
    func load() throws -> ExportQueueState  // throws QueueLoadFailure
    func payload(for itemID: String, expectedSHA256: String) throws -> Data  // throws PayloadReadFailure
    func commit(_ transaction: ExportQueueTransaction) throws  // throws QueueCommitFailure
}
```

`ExportQueueTransaction` lists added payloads, removed payloads and the replacement state document. Commit order (section 5.1) makes it atomic: after a crash, `load` returns the state before or after the commit, never a mixture. `unavailable` (locked, or the directory cannot be protected) is never an empty queue. `payload` checks the bytes against the expected SHA-256 before returning them.

### 3.4 Transfer lifecycle

```swift
enum TransferOutcome: Sendable {
    case verified(orderingToken: String, created: Bool)
    case unchangedVerified(orderingToken: String)
    case superseded                   // remote already holds a newer snapshot
    case uncertain                    // may have committed; reconcile later
    case notSubmitted                 // cancelled before submission; nothing sent
    case retryable(after: Duration?)  // definitely not committed; transient
    case waiting(TransferWait)        // protected data unavailable, no network, Low Data Mode
    case blocked(TransferBlock)       // needs the person
}

enum ReconcileOutcome: Sendable { case committed(orderingToken: String), notCommittedReleased, superseded, notAttempted, unknown, waiting(TransferWait), blocked(TransferBlock) }
// revision 20 (P2 implementation refinements): `superseded` when this item's pending record is gone and Drive's verified file of other bytes orders at or after it; `notAttempted` when the call was cancelled before it could tell, which is not counted as a resolution call. `reconcileOnly` also takes the item's expected hash and ordering token.

struct RemoteVerifiedRecord: Sendable, Equatable { let orderingToken: String; let payloadSHA256: String }

protocol ExportTransferring: Sendable {
    func submit(kind: ExportFileKind, reportDate: String, payload: Data,
                bindingRef: String) async -> TransferOutcome
    func reconcileOnly(kind: ExportFileKind, reportDate: String,
                       bindingRef: String) async -> ReconcileOutcome
    func lastVerified(kind: ExportFileKind, reportDate: String,
                      bindingRef: String) async -> RemoteVerifiedRecord?
    func requestCancellationOfAutomaticWork() async   // the adapter owns its operation tokens
}
```

`submit` may resubmit the same bytes for an uncertain item of the current consent revision, which is what the existing coordinator's same-byte reconciliation does. One `submit` is one coordinator `export` call, which may internally resend the same bytes up to three times (four sends) with up to three forced token refreshes (one at the account check, and one per send pass): a 401 refresh and resend, one resend after an uncertain response, and that resend's own 401 refresh. `reconcileOnly` maps to the new `reconcilePending` and, on `notCommitted`, `releasePending`; it never submits. The adapter generates and keeps the operation token of each automatic call (from `ExportRandomness`) and cancels only those (addition 6). The adapter checks protected-data availability and the network path (3.6) before any coordinator call and returns `waiting` when either says no. It never builds bytes and never reads HealthKit (BE4).

### 3.5 Manual export observation

```swift
struct ManualExportRecord: Sendable {
    let kind: ExportFileKind
    let reportDate: String
    let timeZoneID: String
    let window: ExportWindowKind
    let transportSHA256: String
    let orderingToken: String
}

protocol ManualExportObserving: Sendable {
    func manualExportVerified(_ record: ManualExportRecord) async
}
```

The lane calls this after a verified manual upload. `BackgroundExportCoordinator` is the only writer of the queue, and every queue mutation is load, modify and commit inside one actor section with no `await` between them, always against the latest committed state; a run that suspends (in a capture or in the lane) reloads before its next commit, so a manual notice that re-enters the actor meanwhile is never lost (test 39). On a notice: it records `last_verified` for that identity with **no fingerprint**, so the skip rule can never match it and the next due automatic capture uploads, and removes older unsent automatic items for that (date, kind). A failure to record (queue locked, corrupt or off) is ignored by manual export.

### 3.6 Other injected dependencies

- `ExportClock` (`now()`), the reporting `Calendar` and time zone provider.
- `ExportRandomness` (jitter, item and event identifiers).
- `ExportHashing` (SHA-256 over `Data`).
- `ExportProtectedDataStatus` (`isAvailable: Bool`; named to avoid the existing `ProtectedDataAvailability` types in the app target and FoodLedgerGRDB, which its app adapter wraps), fed by `UIApplication.isProtectedDataAvailable` and its notifications.
- `NetworkPathStatus` (`satisfied`, `constrained`, `expensive` as plain booleans), fed by `NWPathMonitor` in the app target. Low Data Mode is `constrained`; the shared `DailyDriveAPI` session stays unchanged so manual export keeps working under Low Data Mode, and the pre-check is the mechanism that makes automatic uploads wait.

## 4. Pure policies (`BackgroundExportDomain`)

### 4.1 When work is due

Inputs: `now`, the reporting time zone, the consent record, the queue state (read records, finalisation records, items).

- **Eligibility.** A date D is eligible for kind K only when automatic export is on, K is chosen, D lies within today and the 60 previous complete days, or the seven previous complete days while the consent record's disclosure version is `background-export-consent-v1`, D is on or after the start date the person confirmed for K (`kinds[].enabled_on` in the consent record), and D's reporting time zone equals the current one. Dates before the start date are never captured automatically. Turning the feature or a kind off keeps its start date, and the next confirmation offers it again. A kind turned on for the first time, or for a different account or folder, starts at today. In every case the person may choose another start date, from 60 days before today up to today.

  The start date is a calendar date; a change of time zone does not move it.

  A date more than seven days before today (an older day) has its own rules:

  - It is due only when neither the queue nor the Drive registry records a complete-day file for (D, K), whatever time zone it was reported in. A health record is complete when its token is `historical-v2`; a food record is complete when its `data_as_of` is the next local midnight after D in any time zone the system knows.
  - It is not due when the registry holds D under another account or folder, when the registry's cutoff for D is later than the complete-day cutoff now, or when the registry cannot be read.
  - A part-day file is completed, whichever way it was sent. A past day's health file, older or recent, keeps the notes of the file it replaces that the phone no longer holds ([daily-export-contract.md](daily-export-contract.md), note lifecycle). Today's does the same when the notes document shows that some may be missing. The file is read before Apple Health. A read is cancelled after ten seconds, and one without an answer pauses further reads for 30 seconds. When Drive cannot be reached, nothing is captured for that day, its food file included, and the try does not count; when Drive fails on that file, or it is not the file this iPhone last wrote, cannot be opened by the app, or would exceed the note limits, the health file is not replaced and the try counts as `failed(.notesChanged)`. In those counted cases the food file of the same day still goes.
  - It waits while the day's notes are saved under another time zone, because a file read now would leave them out.
  - A day that was read and is still owed, for example because its file is too large, is read again at most once every 24 hours, behind the others.
  - It is captured once. A capture with a labelled `failed` state is finalised as it is.
  - It is read and uploaded only after the seven previous days and today, oldest first.
  - At most four older days wait to be sent at once; one that is blocked frees its place. An older capture is refused if the queue would then hold more than 48 MiB, or more than 16 items for older days.
  - `destination` and `remoteFile` problems on an older day block only that (D, K), never its kind.

  A start date can reach back into the seven previous days as well. There, a day from before the confirmation that the queue knows nothing about is not due when the registry holds a complete file for it, in any time zone, and a day held under another account or folder is never due.

- **Today (BE3).** Today is due when it is eligible and `now` is at least one interval after the start of the last counted provisional read, whatever its date. The throttle therefore holds across midnight: under a 1-hour interval a read at 23:30 means the next read is at 00:30 at the earliest. The interval is 1 hour (default), 4 hours or 24 hours ("daily"); under "daily" the single provisional read happens at the first opportunity 24 hours after the previous one, and the completed day is still finalised after 10:00 the following day. A read counts when it reached its data store (HealthKit for the health file, the food ledger for the food file) and finished `captured`, `partial` or `failed`, or `inaccessible` after its first store query (for example the phone locked mid-read, or notes became unavailable after the HealthKit queries); only an `inaccessible` read that stopped before any store query does not count. A food-only run therefore counts like a health run. The capture adapter reports which of the two it was.
- **Previous day (BE2).** Eligible date D before today is due for finalisation of K when it has no finalisation record for (D, zone, K) and `now` is at or after 10:00 local time on D + 1 in the reporting time zone (on a day without 10:00, the first instant after it). A failed finalisation read is retried at later opportunities, at most once per chosen interval, until D leaves the window. While a complete-day item for (D, K) is queued in either slot, waiting on backoff or blocked, no further finalisation read of (D, K) happens; the exceptions are `blocked(.payloadMissing)` and `blocked(.payloadCorrupt)`, where a fresh capture is the only way forward. A person-needed block (4.7) suppresses reads for its kind.
- Any opportunity counts, including a foreground return, an unlock notification and a local data change. BE2 and BE3 name background opportunities and three triggers; these extra opportunities are recovery only, since a trigger only gives the coordinator a chance to apply the same due rules, so they cannot add reads beyond the throttle. The P1 diagnostics label them by trigger so they are never counted as unattended evidence.
- When D leaves the window unfinalised, its status reads "too old to send"; no automatic read of D happens again.
- **Missed-day notice (amendment, 17 December 2026).** That status is hidden behind a newer "sent" line and comes only when manual export no longer offers D either. The Export screen therefore lists previous days that may be incomplete in Drive while they can still be exported by hand, with the last date to do so. A (D, K) is listed when it has no finalisation record and no verified complete-day file, automatic or manual, in the current reporting zone, and either:
  - automatic export will not finish it (it is off, K is not chosen, or D is before `enabled_on`) but the queue records that part of D was sent, from 10:00 on D + 1. While it is off, or for a kind not chosen, only a part-day file automatic export sent counts; or
  - automatic export still owns it and has had a whole further day to send it, counted from 10:00 on D + 1 or, if later, from the queue's earliest recorded activity for K in this zone. A first run or a change of zone therefore does not list dates it has only just become responsible for.

  The rule is `ExportMissedDayPolicy`, over the records the queue already keeps. It makes no day due, reads no health or food data, sends nothing and changes no stored format. It can miss a date: a queue reset or a change of zone removes the evidence, records do not name a Drive folder (so a day completed in an earlier folder is not listed after a change of folder), and a date for which nothing was sent is not listed once automatic export is off.

Work order within a run: finalisations of the seven previous days first, oldest date first, then today, then older days, oldest date first. Within one date, health before food (food contract D3).

### 4.2 Day finalisation

- A finalisation capture uses `ExportWindowKind.completeDay`: the frozen window manual export uses for a previous day (local midnight to the next local midnight, `data_as_of` at that midnight), so the health file carries the existing `historical-v2|data_as_of|exported_at` token and the food file `food-v1|data_as_of|exported_at`.
- The finalisation record for (D, zone, K) is written only after the lane reports `verified`, `unchangedVerified` or a reconciled `committed` for a complete-day capture of D, or when the skip rule (4.3) finds that a complete-day file with the same content is already verified for (D, K) and the Drive registry confirms it.
- In v1 an automatic verification never marks notes verified, so note cleanup stays bound to manual export (daily export contract, note lifecycle); a test pins it.
- A complete-day capture that carries a labelled `failed` state (3.2) is uploaded but not finalised. Finalisation is tried again at later opportunities, at most once per interval and at most 3 more times; the fourth complete-day capture is finalised as it is, labelled state included, as manual export would write it. The skip-rule finalisation above does not apply to a capture carrying a labelled `failed` state.
- A finalised (D, K) is never redone automatically. The person can still export D manually; a manual export never clears the record.
- A provisional file captured before midnight still uploads after midnight if it is the newest unsent file for its date. Its `data_as_of` is before midnight, so the complete-day file always orders after it (the provisional health token is `data_as_of` alone).
- Reporting time zone change: records carry their zone, so a date recorded under another zone is neither finalised nor treated as finalised under the new one. For an older day, a complete file recorded under another zone does count, so that travel does not resend weeks of finished days. Queued items keep their captured identity and still upload, and status reads "left to manual export (time zone changed)" for dates no longer eligible. Nothing is relabelled.

### 4.3 Content fingerprint versus transport hash

- **Transport hash:** SHA-256 of the exact bytes, used by Drive metadata (`whrPayloadSHA256`) and readback verification. Unchanged.
- **Content fingerprint (`content-fp-v1`):** SHA-256 over a domain-separated input: the fingerprint version, the kind, the window kind, `report_date`, `time_zone`, the schema version, and the canonical bytes of the same document re-encoded with its **generation fields** set to a fixed sentinel. Generation fields are listed per kind and schema version as explicit JSON paths, written once in the builder adapter and pinned by a test. Health: `exported_at`, `data_as_of`, `day_window.end` and each context window path that ends at the refresh cutoff (for example the VO2 max windows and the last glucose hourly bin's `end`), listed by path in P2 after reading each schema's builder. Food: `exported_at` and `data_as_of`.
- A path not in the list is content. A schema version with no list yet has a fingerprint equal to its transport hash, so it is never skipped. Because fields are masked by path, not by value, an omission causes an extra upload and never a skipped change.
- **Skip rule (BE5):** a captured file is not uploaded when its fingerprint equals the queue's `last_verified` fingerprint for the same (date, zone, kind, window kind) **and** that record's transport hash equals the Drive registry's `lastVerified.payloadSHA256` for the identity (`lastVerified` port). If the registry holds a different hash (for example a manual export whose record the queue could not write), the file is uploaded. The item is then removed and status records "checked, unchanged" with the capture time. The remote file keeps its earlier `data_as_of`; a local check never changes what the remote file advertises.
- The coordinator records `last_verified` after its own verified uploads, and after manual ones through `ManualExportObserving` without a fingerprint (3.5). Manual export never depends on that record.
- An automatic upload replaces the day's file in Drive, including one the person exported by hand with other choices (for example with Glucose readings on while automatic export has them off). This is disclosed on the consent screen and in the privacy policy wording (12.4), and the Export screen's Drive status names the path that wrote the current file.
- Because the window kind is in the fingerprint, a complete-day capture never matches a provisional upload, and finalisation uploads a complete-day file at least once.

### 4.4 Supersession

For one (date, kind) the queue holds at most two items, in two slots:

- the **replaceable** slot: `captured`, or `blocked` without any earlier submission;
- the **held** slot: `submitting`, `uncertain`, or `blocked` after a submission (whose bytes may be on Drive).

A held item is never replaced or discarded until resolved.

- A new capture replaces the item in the replaceable slot for the same (date, kind) (BE5: the newest pending file wins), in the same commit.
- An item in the held slot is never replaced or discarded. The new capture waits in the replaceable slot; the held item is resolved first.
- A complete-day capture replaces a provisional unsent item for the same date and kind.
- An item whose transfer reports `superseded` is removed without retrying. If it was a complete-day item and the registry's `lastVerified` for that identity is a complete-day token (health: a `historical-v2` token; food: a `food-v1` token whose `data_as_of` is the next local midnight after its report date) (for example a later manual export of that day), the finalisation record for (D, zone, K) is written, so no later automatic capture overwrites the person's newer complete-day file (test 42).

### 4.5 Upload order

1. Resolution of `uncertain` items, oldest first.
2. Complete-day files, oldest date first (BE5: yesterday's final files before today's).
3. Provisional files for dates other than today, oldest first.
4. Today's provisional files.
5. Files for older days, oldest first.

Within one date, health before food. Items waiting on backoff and items in `blocked` are skipped. Health and food are acknowledged independently; one failing never marks the other as failed.

### 4.6 Retry and backoff (P0-Q3)

- Attempt counts and backoff belong to the **transfer track** of (date, zone, kind), not to an item (4.7). At most **8** counted failed attempts per track. An attempt is one `submit` (one coordinator `export` call, which may itself resend the same bytes up to three times, with up to three forced token refreshes). A counted attempt is a `retryable` outcome, or an `uncertain` outcome that reconciliation later shows did not commit.
- Backoff before attempt n (n from 2): 1 minute × 2^(n−2), capped at 6 hours, with ±20% jitter from the injected randomness. A `Retry-After` delay (DriveExportKit addition 4) replaces the computed delay when longer, capped at 24 hours.
- `waiting` outcomes are not attempts, except `waiting(.locked)` reported from inside a coordinator call that had already made a network request, which counts like `notSubmitted` after a request. A `notSubmitted` outcome is not an attempt when the call was cancelled before any network request; once the call had made a pre-submission request (token validation, the account check or file-ID generation), it counts, so repeated cancellations stay bounded. The item waits for the next opportunity.
- A 401 gets the existing single forced token refresh per send pass inside the coordinator; a second rejection is `blocked(.signInNeeded)`.
- After the eighth counted failure the track becomes `blocked(.retryLimit)`: no further automatic upload for that (date, zone, kind) until the person's Retry or a verified manual export of it. The person's Retry resets the track's attempt count; that is a person's action, so the bound still holds between actions. A newer capture still replaces the waiting bytes (4.4) but inherits the blocked track, so captures can never reset the bound.
- Resolution of `uncertain` items has its own backoff on the same schedule, at most one resolution call per item per run. Every resolution call counts toward a bound of 8 per item, whether it is a `submit` of the same bytes (current revision) or a `reconcileOnly`; a `submit` that returns `uncertain` again counts like `unknown`. After 8 unresolved calls the item becomes `blocked(.needsAttention)` in the held slot and is resolved only through "Check pending uploads".
- At most 2 upload attempts per item within one run, and no new stage starts with less than 5 seconds of the run's deadline left.

**Amendment, export reliability (25 December 2026).** A sign-in by the person, and **Fix now** on the Export screen, reset the attempts of every track and clear retry limits; a delay still running stays, so `Retry-After` is honoured. Each is followed by a run, as is the first launch of a new app version (with the 20-second background budget). Resolution counts and items at `needsAttention` are unchanged. Fix now also clears `remoteFile`, `drive`, `internal` and `nutritionSourceMissing`, never `destination` or `signInNeeded`. Both are the person's actions, so the bound still holds between actions. A refused refresh (`invalid_grant`) is `blocked(.signInNeeded)`, never `retryable`. In 8.2, connecting the account and folder the person already confirmed is not a change of binding. See [export-reliability.md](export-reliability.md).

### 4.7 Transfer tracks and person-needed blocks

- A track exists for each (date, zone, kind) with queued work. It holds `attempts`, `next_attempt_at`, `resolution_attempts` and `block`. A superseding capture inherits the track; the track resets only after a verified upload of that (date, zone, kind), or when its date leaves the window and no held item names it. A track named by a held item is kept, with its counts and backoff, for as long as that item exists, whatever its date.
- Person-needed blocks are `signInNeeded`, `destination`, `remoteFile`, `drive`, `internal` and `nutritionSourceMissing`. `retryLimit` and `needsAttention` also wait for the person, but only for their own (date, zone, kind) and held item; `pendingOther` (revision 20, a P2 implementation refinement) holds only the replaceable capture of its own (date, zone, kind), lets that track's held item keep resolving, and clears when the held item resolves or a manual export is verified; they do not stop captures of other dates or kinds. While one is set for a kind, captures and uploads for that kind stop (other kinds continue), and status names what the person must do. It clears when the person acts (connects or signs in, chooses a destination, Retry) or when the app observes the cause clear: for `signInNeeded`, only a successful token refresh during a person's manual export or connect, never the local `restoreWithoutNetwork` after unlock; for `destination`, a new destination binding. An automatic run therefore never retries a refused sign-in by itself.
- Under these rules the worst case per (date, zone, kind) is 8 counted submissions between verified uploads and 8 resolution calls per held item, each with backoff, whatever the interval.

## 5. Queue format and state machine

### 5.1 Location, protection and commit order

- Directory `background-export-v1/` inside the app-owned health-data directory, prepared by the composition root (excluded from backups, verified), with complete file protection on the directory and every file.
- One state document `queue-state.json` and one payload file per item, `payload-<itemID>.json`, holding the exact validated bytes and nothing else.
- **Commit order:** (1) write each new payload file atomically; (2) replace the state document atomically; (3) delete removed payload files. A payload not named by the state document is deleted on the next successful load, which covers a crash between (2) and (3) or before (2).
- Every payload read checks the SHA-256 against the item's `transport_sha256`. A missing payload or a mismatch marks that item `blocked(.payloadMissing)` or `blocked(.payloadCorrupt)` and never invents or sends bytes.
- Payload bytes, note text and health or food values never appear in the state document, logs, `os_log`, UserDefaults, notifications or diagnostics.

### 5.2 State document, `background-export-queue` version 1

The queue's version is its own line, independent of every export schema. Every timestamp in the document is UTC with a `Z` suffix and milliseconds, so a change of the device's time zone never changes its bytes; dates that are reporting-day identities stay `YYYY-MM-DD` strings with a separate `time_zone`.

```json
{
  "queue_format": "background-export-queue",
  "queue_version": 1,
  "consent": {
    "consent_version": 1,
    "revision": 3,
    "enabled": true,
    "kinds": [
      { "kind": "food", "enabled_on": "2026-11-29", "time_zone": "Europe/London" },
      { "kind": "health", "enabled_on": "2026-11-29", "time_zone": "Europe/London" }
    ],
    "interval": "PT1H",
    "binding_ref": "<opaque reference, section 5.2>",
    "health_inclusions": { "glucose_readings": false, "nutrition_source_bundle_id": "<bundle identifier>" },
    "disclosure_version": "background-export-consent-v1",
    "changed_at": "2026-11-29T09:00:00.000Z"
  },
  "reads": [ { "report_date": "2026-11-29", "time_zone": "Europe/London", "window": "provisionalToday", "started_at": "...", "outcome": "captured" } ],
  "intents": [ { "report_date": "2026-11-28", "time_zone": "Europe/London", "window": "completeDay", "kinds": ["health"], "started_at": "..." } ],
  "finalised": [ { "report_date": "2026-11-28", "time_zone": "Europe/London", "kind": "health", "fingerprint": "...", "ordering_token": "...", "verified_at": "..." } ],
  "last_verified": [ { "report_date": "2026-11-28", "time_zone": "Europe/London", "kind": "health", "window": "completeDay", "fingerprint": "...", "transport_sha256": "...", "ordering_token": "...", "verified_at": "...", "path": "automatic" } ],
  "items": [
    {
      "item_id": "...", "report_date": "2026-11-29", "time_zone": "Europe/London", "kind": "health",
      "window": "provisionalToday", "cutoff": "...", "consent_revision": 3,
      "binding_ref": "...",
      "transport_sha256": "...", "content_fingerprint": "...", "fingerprint_version": "content-fp-v1",
      "ordering_token": "...", "byte_count": 43438,
      "state": "captured", "slot": "replaceable",
      "captured_at": "...", "updated_at": "..."
    }
  ]
}
```

The document holds no Google account or folder identifier: the policy says account and destination details live only in this-device-only Keychain items, and this file is protected but only excluded from backups. `binding_ref` is an opaque random identifier that the transfer adapter keeps in a new Keychain item (this-device-only, when unlocked) mapping it to the account and folder; resolving it needs the Keychain, so a queue file alone never reveals the destination. A consent change of account or folder creates a new `binding_ref`.

The document also holds `tracks` (4.7), each `{ "report_date", "time_zone", "kind", "attempts", "resolution_attempts", "next_attempt_at"?, "block"? }`. An item's optional `submitted_once: true` records that it has been submitted at least once, which places a `blocked` item in the held slot. An item's optional `block` names the item's own block and is present exactly when its `state` is `blocked` (for example `payloadMissing`, `payloadCorrupt`, `pendingOther` or `needsAttention`); its optional `carries_failed_state: true` records a capture carrying a labelled `failed` state (3.2, 4.2). `finalisation_retries`, each `{ "report_date", "time_zone", "kind", "failed_state_captures" }`, counts the complete-day captures of a (date, zone, kind) that carried a labelled `failed` state and were verified or skipped without finalising, so the fourth is finalised (4.2); it is ordered and kept like `finalised`. Arrays have a canonical order: `kinds` by kind; `reads`, `intents`, `finalised` and `last_verified` by report date, then zone, then kind, then window; `tracks` by report date, then zone, then kind; `items` by report date, zone, kind, then slot. The example above is illustrative and not in key order; the P2 golden is the reference. Keys are sorted on write and absent optional values are omitted, never written as `null` (here `next_attempt_at`, `block` and `submitted_once` are absent, as is `fingerprint` on a `last_verified` entry recorded from a manual notice); decoding and re-encoding reproduces the document byte for byte, under any default time zone. `reads`, `intents`, `finalised` and `last_verified` keep only dates in the current window plus the day before it; `tracks` do too, except a track named by a held item, which is kept while that item exists (4.7). P2 checks in a version 1 golden document; every later queue version must read it unchanged, and test 31 pins its byte-for-byte round trip.

### 5.3 States and transitions

| State | Meaning | Leaves by |
|---|---|---|
| `pendingIntent` (in `intents`) | A due read started for (date, zone, window, kinds) and has not finished; written just before the HealthKit queries when storage is writable | capture commit → items in `captured`; `inaccessible`, failure or expiration → intent removed with the read recorded; date leaves the window → removed |
| `captured` | Validated bytes and metadata committed; not yet sent | skip rule → removed; supersession → removed; handed to the lane → `submitting`; consent revision change → removed |
| `submitting` | Submission intent persisted before any network work; held slot (an item that was `uncertain` and is being resubmitted returns to `uncertain`, not `captured`, on `notSubmitted` or `retryable`, since those follow only a reconciliation that showed no commit or leave the pending record in place) | `verified`; `uncertain`; `notSubmitted` or `retryable` → `captured` in the replaceable slot (backoff when counted) unless a newer capture is there, in which case it is dropped; `blocked` stays held |
| `uncertain` | May have committed; bytes kept | current revision: `submit` with the same bytes reconciles or resubmits; older revision or automatic export off: `reconcileOnly` → `committed` → `verified`, `notCommittedReleased` → removed, `unknown` → stays |
| `verified` | Remote metadata and bytes verified | the same commit records `last_verified` (and `finalised` for a complete day), removes the item and then its payload |
| `blocked` | Cannot continue without the person or a newer capture | in the replaceable slot: explicit Retry or a fixed cause → `captured`, and a newer capture replaces it; in the held slot (`submitted_once`): explicit Retry or a fixed cause → `uncertain`, still held, and only resolution removes it |

The `intents` record is read by status ("waiting for the phone to be unlocked" or "read interrupted"), by the P1 and later diagnostics (`recovered`), and by the coordinator to avoid starting a second read of the same work in one run. It is not a source of due-ness: due work is recomputed from the clock and the persisted records at every opportunity, so intent that could not be persisted while locked is never lost (#560 plan, step 1). `intents` holds at most one entry per (date, window), so at most 16.

Rules:

- When protected storage is unavailable, no state is written and no transfer is attempted.
- An item found in `submitting` at load is treated as `uncertain`.
- A lock or error during a read never produces a `captured` item and never an empty-day file (BE4). A successful read with no visible data is a legitimate capture with the existing `no_data_or_access` and empty-day meanings.
- Expiration cancels the current stage: a read or build in progress commits nothing; an upload is cancelled through `requestCancellation` and becomes `notSubmitted` or `uncertain` as the coordinator reports.

### 5.4 Corrupt or unsupported queue, and restore

- A state document that fails to decode, fails the byte-for-byte check, or carries an unknown `queue_version` stops all automatic captures and uploads. Status reads "Automatic export stopped: its local queue needs attention". The file is never silently replaced, migrated by guess or treated as empty. Manual export is unaffected, because the lane does not depend on the queue.
- Turning automatic export off still works in this state: the UserDefaults mirror is cleared and tasks and observers are unregistered.
- Developer tools offers "Reset automatic export queue". After confirmation it keeps every payload file in a `retained/` subfolder that still decodes and passes its stored hash, or, where the state document cannot supply the hash, passes its kind's identity-policy validation or matches a Drive registry pending operation's `payloadSHA256`; no payload is deleted only because its stored hash cannot be read. Retained files keep the same complete protection inside the backup-excluded directory. It then runs `reconcileOnly` for each Drive identity with a pending operation when the person next asks (a user-initiated, read-only check), records those that committed, releases those that did not, and removes both; `unknown` ones stay in `retained/`. The feature returns to off with a new consent revision. Uncertain payloads are therefore never discarded unresolved (BE5).
- `retained/` payloads are kept until the person removes them in Developer tools, which lists each by date and kind with its unresolved state; the app never removes them by itself.
- A missing queue directory while the mirror says enabled (for example after restoring a backup to a new phone, since the directory is excluded from backups) is treated as off, and the mirror is cleared.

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

## 6. Shared coordination with manual export (`DailyExportLane`)

- `DailyExportLane` is an actor created once at the composition root, separate from `BackgroundExportCoordinator`. Every writer of the two daily Drive registries goes through it, one operation at a time: manual export, automatic upload and reconciliation, `recover`, `abandonDestination`, `abandonFileIdentity` and the missing or trashed file replacement override. It waits for the running operation instead of returning `busy`, and manual operations go before queued automatic work. A manual request cancels automatic work that has not yet been submitted (by its token, which is complete cancellation under 8.5); if the automatic operation has already submitted, the manual request waits only for that running call (never for queued automatic work), with status "Waiting for an automatic upload to finish". That call is bounded by the coordinator: up to four sends, up to three token refreshes with their account checks, and its reconciliation reads, each request limited by the shared session's 60-second resource timeout.
- Manual export is otherwise unchanged: same preview, review, bytes and results, apart from P0-Q4, the lane waiting where the coordinator returns `busy` today (for manual export, `recover`, abandon and the override, from P2), and DriveExportKit additions 3 and 7, which change only how a locked Keychain and a 401 followed by a failed refresh are reported and recorded, with no added request. It does not depend on the background queue: it runs even when the queue is locked, corrupt or off.
- After a verified manual upload, the lane tells the background coordinator, which (when the queue is writable) records `last_verified` and removes older unsent automatic items for that (date, kind).
- If a manual export meets a Drive pending operation left by an automatic upload with different bytes (today `unresolvedRequest`), the lane first runs `reconcilePending` for it as part of that user action, by hash and without needing the automatic bytes: `committed` finalises the identity, `notCommitted` releases it to `.reserved`, and the manual export then proceeds; `unknown` keeps today's blocked message. Manual export is therefore not blocked by an automatic item unless reconciliation of that submission returns `unknown`. The background coordinator learns the result at its next load from the registry (`lastVerified`, `pending` accessor) and resolves its held item to match.
- Cancellation: the lane forwards a background expiration only to the automatic operation it started (addition 6); a manual export in progress is never cancelled by a background run.
- `onAuthorizationError` on the shared `AppAuthDriveSession` is owned by the composition root, which fans it out to the session controller (presentation) and the transfer adapter. Labels that today say "No background retry was queued" (`DailyDriveUserFacingLabels.swift`, `DailyExportStatusCatalogue.swift` and `DailyDriveSessionController.swift`; the synthetic harness in `Tools/SyntheticDriveExport` keeps its own wording) get per-route wording in P3.
- Ordering stays with the existing policies: an older snapshot can never overwrite a newer one, whichever path produced it.

### 6.1 Mapping existing Drive outcomes

**Pre-submission failures first.** Credentials failures, `accountMismatch` and `destinationChangeRequiresMigration` are thrown by `export` before its pending check, so nothing was sent by that call. They are classified by the table even when a same-hash pending operation exists: they set the person-needed block on the track, the item stays in the held slot, and they do not count as resolution attempts (test 40).

**Classification by the registry.** After any other thrown failure, the adapter reads the identity's `pending` through addition 5. If its phase is `submitted` or `uncertain` and its hash is this payload's hash, the outcome is `uncertain`, whatever the error (this covers `persistenceFailure` or `staleCompletion` from `finalize` after the remote commit, `remoteMissing` or `remoteContentMismatch` after a submit, `transportFailure` from reconciling an earlier operation, and a lock mid-upload). If the registry cannot be read (locked), the item stays `submitting`, which the next load treats as `uncertain`. If `unresolvedRequest` arises from a pending operation whose hash is not this payload's (another operation, of either path, is unresolved), nothing was sent: the outcome is `blocked(.pendingOther)` in the replaceable slot, not an attempt, a person-needed block until "Check pending uploads" or the next manual export resolves it. Only otherwise does the table below apply.

The adapter's pre-checks come first: protected data unavailable → `waiting(.locked)`; network unsatisfied → `waiting(.offline)`; constrained path → `waiting(.lowDataMode)`. No coordinator call is made in those cases. After a `protectedDataDidBecomeAvailable` notification, the shared `AppAuthDriveSession` is restored again (`restoreWithoutNetwork`) before the next transfer when, and only when, its `authState` is nil, because a cold launch while locked leaves it nil; an unconditional restore would drop in-memory refreshed state whose save failed.

| `DailyDriveExportCoordinator` result or failure | `TransferOutcome` |
|---|---|
| `verified`, `cancelledAfterSubmissionVerified` | `verified` |
| `unchangedVerified` | `unchangedVerified` |
| `cancelledBeforeSubmission` | `notSubmitted` |
| `staleSnapshot` | `superseded` |
| `unresolvedRequest` with this payload's hash pending | `uncertain` |
| `transportFailure` with no matching submitted pending operation | `retryable(after: nil)` |
| `rateLimited` from the account check or file-ID generation | `retryable(after:)`, with the delay from `retryAfter(operationToken:)` |
| `protectedDataUnavailable` (new), or `credentials(.missing)` while the session restore is pending after unlock | `waiting(.locked)` |
| `credentials(expired, denied, revoked)`, `credentials(.missing)` after a successful restore, `credentialsRejected` | `blocked(.signInNeeded)` |
| `credentials(.indeterminate)` | `retryable(after: nil)` |
| `destinationChangeRequiresMigration`, `accountMismatch`, `identityRecoveryAmbiguous` | `blocked(.destination)` |
| `remoteMissing`, `remoteMoved`, `remoteTrashed`, `remoteMetadataMismatch`, `remoteContentMismatch` | `blocked(.remoteFile)` |
| `permissionDenied`, `quotaExceeded` | `blocked(.drive)` |
| `invalidPayload`, `persistenceFailure`, `staleCompletion` | `blocked(.internal)` |
| `busy` | not reachable through the lane; `retryable` if it occurs |

The remote-file recovery paths (Picker recovery, replacement override) stay manual and explicit.

**Amendment for #621 (9 December 2026).** Two paths reached a person-needed block when nothing had changed, contrary to the table above, and are now held to it:

- **The session not yet in memory.** The automatic token provider restores a saved session that is not in memory before asking for a token, the same guarded restore as the one on unlock (it never runs while state is held). A locked Keychain during that restore is `protectedDataUnavailable`, so the run waits (`waiting(.locked)`). Only a store with no session, or one that cannot be read back, gives `credentials(.missing)` and `blocked(.signInNeeded)`. The coordinator passes a token provider's `protectedDataUnavailable` through instead of reporting `credentialsRejected`. The restore reads only the Keychain and adds no request.
- **The binding read.** Before any coordinator call, `submit` and `reconcileOnly` read the account and folder for the item's `binding_ref`. Only a reference the store does not hold is `blocked(.destination)`. A Keychain locked between the pre-check and the read is `waiting(.locked)`, and an unreadable or unsupported binding document is `blocked(.internal)`, because a destination block asks the person to confirm the folder again and must mean a real change.

Neither change alters when `signInNeeded` or `destination` clears (4.7, revision 12): still only on the person's action or the successes listed there.

**Amendment for #628 (11 December 2026).** A corrupt binding document had no way out: every run read it as `blocked(.internal)`, Retry read it again, and confirming automatic export failed too, because adding the confirmed binding first loaded the document. The read rule above is unchanged: an unreadable or unsupported document is still `blocked(.internal)`, never a destination block. What changes is the person's confirmation (Turn on, or confirming again after a rebinding), in this order. First, every queue item whose `binding_ref` the document does not hold (every item, when the document is corrupt) leaves the queue: a held item is retained for "Check pending uploads", which matches it by payload against the known bindings as it does a reset's retained payloads (5.4), so an upload already in the confirmed folder is still found, and its track loses any `pendingOther` it held; a replaceable item is removed. Because Drive's pending operation for that day is keyed by account, folder and date, a newer capture of the same day and kind can still meet it and be held back as `pendingOther`; when "Check pending uploads" settles a retained payload, it clears `pendingOther` on every track of that day and kind, as a resolved held item does (this applies to a reset's retained payloads too). An automatic reconcile therefore never meets an unknown reference, which would otherwise block the whole kind as a destination change and undo the confirmation. If the queue cannot be written, Turn on stops here and nothing else changes. Second, if the document is corrupt (it fails the strict version 1 decode and round trip), it is replaced by one holding only the confirmed account and folder; nothing else replaces it, and a document of another `binding_version` is never replaced, so bindings written by a newer build survive a downgrade; in that case Turn on writes no consent, queue change or binding and says "Automatic export was set up by a newer version of the app. Update the app and try again" (a locked Keychain still says to unlock and try again). Third, the consent is written, and the confirmation clears `internal` as well as `destination`, like Retry: a cause that has not gone blocks again on the next attempt, and held items under an older revision are only reconciled, never resubmitted. If the queue cannot record those clears, Turn on says to unlock and try again rather than reporting a clean success. Each step repeats harmlessly, so a confirmation that fails part-way is finished by the next one. The account and folder identifiers stay in the this-device-only Keychain item; "Check pending uploads" is the person's action and its Drive requests are unchanged; no egress changes.

## 7. Numeric bounds (P0-Q3, accepted)

| Bound | Value |
|---|---|
| Interval choices | 1 hour (default), 4 hours, daily (24 hours) |
| Finalisation time | 10:00 local, reporting time zone, on the following day |
| Window | today plus the 60 previous complete days, from the start date the person confirmed; at most 4 older days (more than 7 days back) queued at once |
| Upload attempts per transfer track (date, zone, kind) | 8 counted failures, then `blocked(.retryLimit)`; resolution calls per held item, 8 |
| Backoff | 1 minute doubling to a 6-hour cap, ±20% jitter; `Retry-After` honoured up to 24 hours |
| Attempts per item per run | 2 |
| Items per (date, kind) | 2: the replaceable slot (`captured`, or `blocked` before a submission) and the held slot (`submitting`, `uncertain`, or `blocked` after a submission) |
| Items in total | 48 (12 dates × 2 kinds × 2 slots), an enforced cap: held items past the window count towards it, and a capture that would exceed it is refused, never evicting; intents at most 16 |
| Bytes per item | 32 MiB; a larger capture is not queued and shows "too large for automatic export; use Export". The shared `DailyDriveAPI` session has a 60-second resource timeout, which a large upload over mobile data may exceed; P2 measures 1, 8 and 32 MiB synthetic uploads against the synthetic destination (section 10.4) and may lower this bound by amendment. The manual session stays as it is |
| Bytes in total | 96 MiB; a capture that would exceed it is not queued, nothing already queued is evicted, and status shows it |
| Age | a replaceable-slot item expires when its date leaves the window; a held-slot item (`submitting`, `uncertain`, or `blocked` after a submission) never expires and blocks its identity until resolved, with status "needs attention" |
| Stage start margin | no new stage with under 5 seconds of budget left |

## 8. Consent, revision, disabling and changes

### 8.1 Consent

- Off by default. Turning it on is an explicit action in Settings › Export, available only while a Google account and folder are already bound for manual export.
- The consent screen names the destination account and folder; the files chosen (Health file and Food file, each off until chosen; P0-Q1); what each contains (the health file always includes that day's notes, selected-source nutrition and workout detail with its individual heart-rate readings, and individual glucose readings only if that choice is on; the inclusions are copied from the Export screen at the moment of consent and shown); the interval; that uploads may use mobile data unless Low Data Mode is on (P0-Q2); the start date, which the person can change, that missing days from it are filled in up to 60 days back, including days while automatic export was off, that older days use the choices shown, including individual glucose readings when that choice is on, and that older days are cut in the time zone the phone is in when they are sent; that an automatic upload replaces the day's file in Drive, including one exported by hand with other choices; that iOS decides when the app runs so nothing is guaranteed; and that the phone must be unlocked.
- The consent record (section 5.2) is stored in the protected queue state. A non-sensitive mirror (`enabled` and the interval; beside it, each file's start date and the local binding reference they belong to, which authorise nothing) is kept in UserDefaults so that launch-time registration of observers and tasks can be skipped while the feature is off, even before the protected state is readable. The protected record is the authority; a mirror that says enabled while the protected record says off, or cannot be read, never authorises a read or a Drive request.

### 8.2 Revision

The revision increases whenever the person changes the chosen kinds, the account, the folder, a start date or a health inclusion in automatic export settings, or the disclosure version changes. Each item carries the revision it was captured under.

- Inclusions change only in automatic export settings, with the disclosure shown again. Changing Glucose readings or the nutrition source on the manual Export screen does not change automatic captures; automatic export settings then show "Export screen choices differ; review" until the person confirms or keeps the earlier choice.
- Replaceable-slot items (`captured`, or `blocked` before any submission) with an older revision are removed in the same commit as the change.
- Held-slot items (`submitting`, `uncertain`, or `blocked` after a submission) keep their revision and destination and are resolved only through `reconcileOnly`, which never resubmits. Content captured under withdrawn inclusions is therefore never sent again.
- A change of the manual Export binding (account or folder) that the session controller observes sets `blocked(.destination)` on every automatic kind, which also stops automatic resolution of held items bound to the old binding: they are resolved only by a person's action ("Check pending uploads"), and their failures, including `accountMismatch`, block only those items, never the newly confirmed kinds, until the person re-confirms automatic export, which creates a new revision with the disclosure shown again; no automatic file is created in the old folder after the change (test 41).
- Changing the interval alone does not change the revision.

### 8.3 Turning it off

Turning automatic export off writes `enabled: false` with a new revision, clears the mirror, cancels scheduled tasks, disables HealthKit background delivery for the export's types, requests cancellation of any running stage, and removes every replaceable-slot item. Held-slot items, including those `blocked` after a submission, are kept like `uncertain` ones. While off, the app makes no automatic HealthKit read, build or Drive request. `uncertain` items keep their payload. They are resolved by `reconcileOnly` only, and only as part of a user action: the person's next manual export of that identity (section 6), or "Check pending uploads" in automatic export settings, which is offered when any remain. Bytes already sent cannot be recalled; files in Drive stay until the person deletes them.

### 8.4 Account or folder change, disconnect

- A change of account or folder is a revision change. Old items are never retargeted to the new destination.
- Disconnecting Google turns automatic export off (8.3); uncertain items are kept as there. A revoked or expired session leaves it on with uploads `blocked(.signInNeeded)` and the status saying so.
- Forgetting a trashed or missing folder goes through the lane. Because `abandonDestination` deletes the identities with their pending operations, the lane first runs `reconcileOnly` for every held item of that destination as part of the same user action: a committed one is recorded and a not-committed one released and removed. A trashed, moved or missing remote file is `unknown` (its bytes may be in the bin), and so is anything unreachable. On confirmation, the identities are abandoned as today, held items whose result is still `unknown` move to `retained/` as "destination forgotten; not resolved" (section 5.4; their payloads are never retargeted and never discarded by the app), and the remaining queued items for that destination are removed.

### 8.5 Cancellation semantics

Cancellation is best effort. Before submission it is complete: nothing is sent. After submission the outcome is whatever reconciliation finds; an item is never reported as cancelled when the bytes may have arrived.

## 9. Platform mechanisms

- `HKObserverQuery` for each exported sample type that supports it, with `enableBackgroundDelivery(for:frequency: .hourly)`, registered at launch before delivery while the feature (or the P1 diagnostic) is on, requiring the `com.apple.developer.healthkit.background-delivery` entitlement. P1 lists which exported types are observable and which rely on scheduled refreshes only. This is on-device, read-only HealthKit access; it sends nothing (section 12.3, part A).
- `BGAppRefreshTask` (refresh) and `BGProcessingTask` with `requiresNetworkConnectivity` (upload, from P3; P2 synthetic uploads start only from an explicit Debug action, never a background task), identifiers in `BGTaskSchedulerPermittedIdentifiers`, and `UIBackgroundModes` `fetch` and `processing`.
- `protectedDataDidBecomeAvailableNotification` and `willEnterForegroundNotification` become opportunity sources while the app is running. The existing handler in `WeeklyHealthReportApp.swift` (notes storage retry and saved-key recheck) is unchanged; the export opportunity and the OAuth session restore are added beside it, not into it.
- Local food and note saves are `localDataChange` opportunities; they only give today a chance at its next due time.

## 10. P1 diagnostic protocol

P1 measures how often unlocked background runs happen, as evidence for best effort. There is no freshness bar and no pass or fail (BE1). It reports a distribution.

### 10.0 What P1 lands

Developer tools' queue reset and "Check pending uploads" arrive in P3 with part B, since they make read-only Drive requests outside Export; in P2 the equivalent checks run only on the Debug synthetic route. P1 lands the package with its boundary enforcement and CI line, and the first slice of `BackgroundExportDomain`: eligibility, the today throttle and finalisation due-ness (sections 4.1 and 4.2), with tests 1 to 3, plus the locked cold launch rule (section 2) with test 23, and the diagnostic below with test 25. Everything else in sections 3 to 8 lands in P2 and P3.

### 10.1 Build

- An opt-in local diagnostic, behind Developer tools › Background export diagnostics, off by default, in internal builds only.
- It registers the section 9 refresh mechanisms and, as a no-op probe, the processing task with `requiresNetworkConnectivity` (recorded as an opportunity, making no network request), so P1 also measures the run kind that carries uploads. Once part B is in force (P3), automatic uploads run in processing tasks and in any other run with at least 10 seconds of budget left after its read and build stages. In P2 the upload path runs only from an explicit action on the Debug synthetic route against the owner-authorised synthetic destination (10.4), never from a background task; no build makes an automatic Drive request to the bound account or folder before the P3 PR. At each opportunity it runs the due policy with the diagnostic's own start date as `enabled_on` and, when today or a finalisation is due and data is readable, the real read and build for the chosen kinds. Built bytes are validated, their size bucket recorded, and then discarded. (The fingerprint lands in P2, so P1 records no fingerprint comparison.) **Nothing is queued and nothing is uploaded in P1.** No Drive request is made.

### 10.2 What each event records

| Field | Values |
|---|---|
| `event_id` | random per event |
| `trigger` | the `ExportTrigger` value; plus `launch`: cold background launch, warm, or foreground |
| `received_at` | UTC time, plus the local hour of day |
| `protected_data_available` | true or false at start |
| `due` | today, finalisation (with the date's offset from today), or nothing |
| `read_outcome` | not attempted, captured, partial, inaccessible, failed (category only) |
| `durations_ms` | read, build, whole handler |
| `budget` | deadline given or none; expiration fired true or false |
| `recovered` | true when this run completed work that an earlier event's intent left unfinished |
| `size_bucket` | under 64 KB, under 1 MB, under 8 MB, larger (per kind) |
| `buffered_while_locked` | true when the event was held in memory until unlock |
| `environment` | OS version, build number, Low Power Mode, Background App Refresh status |

No health values, note text, bytes, fingerprints, tokens, account or folder identifiers, or source names are recorded. The log is a JSON Lines file in the protected, backup-excluded directory, capped at 5,000 events or 2 MB (oldest removed first), and deleted when the diagnostic is turned off. The file cannot be written while locked, so events (and the intent that `recovered` relies on) are held in memory and flushed at the next unlocked moment, with a counter of events dropped because the in-memory buffer (500 events) filled. A process that iOS ends before any unlock loses its events; the P1 record states that this can undercount locked opportunities, so the share with protected data available is an upper bound. A lower protection class would need owner approval and is not proposed.

### 10.3 Owner review

- Run for seven consecutive days with ordinary phone use, the debugger detached, and no deliberate launches of the app. Note the build, OS and settings at the start.
- The diagnostics screen shows the summary on the device: opportunities by trigger and launch kind; the share with protected data available; readable unattended runs per day and per hour of day; gaps between readable unattended runs (median, 90th percentile, maximum); time from 10:00 to the first readable unattended run on each day; read and build durations; expirations; recoveries.
- The owner reviews the screen and shares a screenshot or a summary in their own words if they choose; the diagnostic has no copy, share or upload action.
- Foreground events are listed separately and never counted as unattended runs.
- The P1 record in the repository holds the sanitised summary only. It states the conditions tested and claims no iOS scheduling guarantee.

### 10.4 P2 synthetic transfer step

Before any personal transfer, P2 exercises the queue, the lane and the transfer adapter with synthetic bytes only. The P2 PR adds a one-line entry to privacy-and-egress.md "In force, internal testing only" for the Debug synthetic route (synthetic bytes, owner-authorised synthetic destination, explicit action only). Every synthetic upload starts from an explicit action of the person on that route; none runs from a background task. `Tools/SyntheticDriveExport` links only DriveExportKit and AppAuth, so it covers the DriveExportKit additions; the lane and adapter, which live in the app target, run from a Debug-only Developer tools route with a synthetic payload policy. Both run against a synthetic test destination the owner explicitly authorises for that run (the egress rule that a new transport is proven with synthetic data first). It records upload timing for 1, 8 and 32 MiB payloads, lost-response reconciliation, `reconcilePending` and `releasePending`, cancellation by token and the lock pre-check. Personal automatic upload starts only in P4 under separate approval: the P3 build wires the Settings switch but offers it only in internal builds and only after the owner's P4 approval for that build; until then it is not shown. Part B's egress and policy changes come into force with the P3 PR because the code that can send is in that build.

P1 needs from the owner: a device to run the internal build for seven days, the go-ahead for the HealthKit background-delivery entitlement and background modes in that build (the section 12.3 part A amendment comes into force with that PR), and a start date. P1 makes no upload and needs no Drive approval.

## 11. Contract tests to write first (P2)

Shared port contract suites, generic over the conformer, which every alternate implementation must pass unchanged:

- **`ExportQueueStoring`:** atomic commit at each boundary of section 5.1 (new payloads written, state not; state replaced, removed payloads not yet deleted); orphan cleanup; `unavailable` distinct from empty; byte-for-byte round trip under a changed default time zone; payload hash mismatch and missing payload reported.
- **`ExportTransferring`:** no `retryable` after a possible submission; `reconcileOnly` never submits; `waiting` and `notSubmitted` are not attempts; `lastVerified` reflects the registry.
- **`DailySnapshotReading`:** a lock is never `captured` and never an empty day; kinds succeed and fail independently; the request's inclusions are used, not live settings. Run against both the health and the food adapter with synthetic stores.

Pure (`BackgroundExportDomainTests`, synthetic values):

1. Today due, for health-only, food-only and both: first read, each interval, the throttle across midnight, the daily interval, inaccessible reads not counted, failed reads counted, interval change.
2. Finalisation due: before and after 10:00, a day without 10:00, missed opportunities, the window edge, already finalised, kinds independent.
3. Eligibility from `enabled_on`, including a kind added later; time zone change in both directions; midnight crossing during a run keeps the frozen date.
4. Fingerprint: generation-only differences match; any content, schema, window-kind or zone difference differs; a schema without a list equals the transport hash; the per-schema path lists are pinned.
5. Skip rule needs both the fingerprint match and the registry hash match.
6. Supersession and upload order.
7. Retry: counting, backoff values with fixed jitter, `Retry-After` longer and shorter, caps, retry limit.
8. Limits: per item, total bytes, per (date, kind), total count, intents; no eviction.
9. Consent revision: which changes bump it; old-revision replaceable-slot items removed; held-slot items, including blocked after submission, kept and reconcile-only.

Application (`BackgroundExportApplicationTests`, fakes for every port):

10. A trigger alone causes no read when not due; a due trigger with locked storage writes nothing, and the work is found again at the next unlocked opportunity with no new trigger.
11. Lock or failure mid-read never commits an item; a legitimate no-data capture commits with its existing meaning.
11b. A complete-day capture with a labelled `failed` state is not finalised by the skip rule, is retried at most 3 more times once per interval, and the fourth is finalised as it is.
11a. A lock during the heart-rate readings stage (or any stage that folds its errors into a labelled state) gives `inaccessible` after a query, counted, with no item; a complete-day capture with a labelled `failed` state is uploaded and not finalised. A locked food ledger read (`blocked(.unreadable)`) that fails on opening the ledger is `inaccessible` before its first store query, not counted, with no item; a successful food-only read counts against the throttle (test 1).
12. Health and food independent at capture and at upload.
13. `submitting` found at load becomes `uncertain`; each reconcile outcome drives its transition.
14. Expiration at each stage.
15. Duplicate triggers and concurrent opportunities produce one run at a time.
16. A mirror saying enabled with a protected record saying off, or unreadable, makes no read and no Drive request.
17. Disable with captured, submitting, uncertain and blocked-after-submission items (the last kept); account and folder change; disconnect; "Check pending uploads".
18. Corrupt, unknown-version, missing-payload and hash-mismatch states block and never reset; the off switch works while corrupt; reset retains decodable uncertain payloads; a missing directory with the mirror on is off.

App target:

19. The composition root builds one coordinator per kind and one OAuth session, shared by manual and automatic paths; `recover`, `abandon*` and the override go through the lane and never return `busy`.
20. Every row of the section 6.1 mapping with the existing mock transport, including the pre-checks, `errSecInteractionNotAllowed`, a cold launch with nil `authState`, no network and Low Data Mode giving `waiting`, `cancelledBeforeSubmission` giving `notSubmitted`, and `Retry-After` from 429 and 403 rate-limit responses reaching the backoff.
21. Manual export through the lane: goes first, records `last_verified`, removes older unsent items, cannot race an automatic write, resolves an automatic pending operation with different bytes through `reconcilePending` and is not left on `unresolvedRequest` after automatic export is turned off; it still works with the queue locked or corrupt.
22. Changing the manual Glucose readings choice does not change automatic bytes.

23. Locked cold launch, then unlock: manual health and food export, the food home, the destination label and the OAuth session all work without relaunching; the background handler on a locked launch commits and sends nothing.
24. Every failure that can follow a submission (`persistenceFailure` and `staleCompletion` from `finalize`, `remoteMissing` or `remoteContentMismatch` after a submit, a lock mid-upload, a reconcile `transportFailure`) maps to `uncertain`, never `retryable` or `blocked`; the payload survives a newer capture in the held slot.
25. P1 diagnostic: the log holds no values or identifiers, the 5,000-event and 2 MB caps hold, it is deleted when the diagnostic is turned off, and the diagnostic makes no network request.
26. Expiration during a manual export through the lane does not cancel it.
27. A manual verification notice records `last_verified` through the coordinator only, without a fingerprint; the lane never writes the queue.
28. Forgetting a folder with held items: resolved items removed; on confirmation, `unknown` items move to `retained/` and the identities are abandoned.
29. A midnight crossing between decision and read returns `failed(.windowChanged)` and does not count; notes locked returns `inaccessible`.
30. Slot invariant: a held blocked item plus a newer capture fit with no eviction.
31. Queue version 1 golden decodes and re-encodes byte for byte; canonical array order holds.
32. A held `blocked` item, after the person's Retry and after its cause clears by itself, returns to `uncertain` and survives a newer capture, a manual verification notice and turning the feature off.
32a. Tracks: `signInNeeded` survives a locked cold launch and unlock and clears only on a person's action or a successful refresh during manual export or connect; a held item past its date's window keeps its track, counts and backoff; a superseding capture inherits attempts and backoff; the bound holds across captures; a queued complete-day item suppresses finalisation reads (except payload missing or corrupt); a person-needed block stops captures and uploads for its kind only; `uncertain` resolution follows its backoff and per-run cap.
33. A foreign pending `unresolvedRequest` gives `blocked(.pendingOther)`, not held and not an attempt.
34. Food-only capture, and food when health fails, each freeze their own window; with both succeeding, food takes the health instants.
35. Health error mapping: `nutritionSourceRequired`, `nutritionSourceUnavailable`, `notesChanged`, `invalidWindow`, `notesUnavailable`.
36. An automatic verification never marks notes verified.
37. The state document and the mirror hold no values, note text or bytes, only identity metadata, ordering tokens, hashes, byte counts and the consent record (inclusions, interval, `enabled_on`, disclosure version); the protection applier is requested on the directory, `retained/` and every write.
38. P1: locked events are buffered, flushed on unlock and counted when dropped.
39. Queue reentrancy: a `manualExportVerified` notice that arrives while a run is suspended in the lane is still recorded after the run's next commit.
40. Pre-submission failures with a same-hash pending operation (`credentials(.expired)`, `accountMismatch`, `destinationChangeRequiresMigration`) set the person-needed block, keep the item held and are not counted as resolutions.
41. A manual destination rebinding blocks the automatic kinds until re-consent and creates no file in the old folder for a new date.
42. A `superseded` complete-day item against a complete-day registry token records the finalisation.
43. `Retry-After` with one shared `DailyDriveAPI` used by both coordinators: each operation token gets only its own delay; every existing `DailyDriveTransporting` conformer compiles unchanged.
44. Slice B under P2: a manual export meeting its own earlier unresolved manual submission reconciles by hash, and only `unknown` still blocks.
45. Low Data Mode makes automatic transfers wait and leaves manual export through the same shared session unaffected.
46. The P1 processing-task probe makes no network request.
47. A manual request cancels unsubmitted automatic work and waits for submitted work with its status; the OAuth session is restored after unlock only when `authState` is nil.

DriveExportKit (new `DriveExportKitTests` target, `swift test --package-path Packages/DriveExportKit`): `reconcilePending` by hash with no local bytes, for committed, not committed and every unknown case (trashed, moved, metadata mismatch, third content, update 404, transport failure), never submits; a 401 followed by a failed refresh resets the pending operation; the registry decodes and re-encodes unchanged; `releasePending` on an update and on a create without `lastVerified`, after which `export` creates the file under its reserved ID; the locked outcome at every store call; `rateLimited` from the account call with its delay read through `retryAfter(operationToken:)`, and a 429 or 403 rate limit on create or update staying uncertain with its delay kept by `retryAfter(operationToken:)`; cancellation by operation token. Boundary script: fixture self-tests for the new package section, in P1.

## 12. Contract amendments (accepted; part A in force from the P1 PR, the slice B note from the P2 PR, and part B and the remaining notes from the P3 PR)

### 12.1 Daily export contract

Recorded as a section of [daily-export-contract.md](daily-export-contract.md), in force from P3, and as an amendment note at slice B of [google-drive-export-plan.md](google-drive-export-plan.md), in force from the P2 PR (the manual rule that an unresolved submission blocks newer content becomes: the next export first reconciles it by hash, and only `unknown` still blocks): automatic captures are full daily snapshots built by the same queries and serialiser; a complete-day capture uses the existing previous-day window and `historical-v2` token; a lock or error is never an empty day; identity and ordering are unchanged and shared with manual export through one lane. It names the passages it settles for this feature: the manual-only and "Evening automation remains deferred" sentences of Agreed outcome, the automation sentence under Daily identity and time, the evening automation and background upload entries under Deferred work, "No background offline queue." under slice 1, and "it performs no automatic export or queued write" under slice 3; each stays true of manual export. The P3 PR also adds short amendment notes for automatic export to the passages in other contracts that say export is manual only: [glucose-readings-export-contract-v1.md](glucose-readings-export-contract-v1.md) egress term E1 ("only when the user chooses Export, only the exact reviewed bytes"), E3's "nothing here authorises background or automatic export" and its out-of-scope "background or automatic export"; [food-daily-export-contract-v2.md](food-daily-export-contract-v2.md) section 8 ("only when the user chooses Export with Food log on") and Q8 ("the export stays manual and user-initiated"); [food-daily-export-contract-v1.md](food-daily-export-contract-v1.md) Out of scope ("background or automatic export"); the Drive plan's "keep no automatic offline queue" (slice B) and "No treadmill intervals, background scheduling or medical interpretation" (Agreed scope); app-reference.md's "exactly match the reviewed snapshot" and its bullet that the app "sends the exact reviewed health JSON directly from the app to Google Drive"; the repository [README](../README.md)'s "There is no backend, analytics or background sync" and "goes to Drive only after you review it and tap Export"; [google-drive-product-setup.md](google-drive-product-setup.md)'s "no automatic retry/offline queue exists"; and app-reference.md's "Daily export is a separate, manual workflow", "Nothing is uploaded until you review that snapshot and tap **Export**" that saved notes "remain on-device until you review and explicitly export those exact bytes", and its overview's "private date-bound notes you type and explicitly export". Each stays true of manual export. The list is what a sweep of the repository found at P0; the P3 PR repeats the sweep (statements that export happens only when the person chooses Export or after review, or that no automatic export, background sync or queue exists) and amends anything added since. The P3 PR also updates [app-reference.md](app-reference.md)'s two statements that there is no automatic export, background sync or offline queue (the export workflow and the privacy summary).

### 12.2 Food daily export contract

Recorded as an amendment note at the top of [food-daily-export-contract-v1.md](food-daily-export-contract-v1.md), where file identity lives, in force from P3: the same rules for the food file, with its own `food-v1` token, its own registry and an independent acknowledgement; a blocked food projection is never queued as an empty day. It also names the Export screen passage it settles for automatic captures ("Health and food previews share one refresh, so both carry the same `data_as_of`"): with health captured in the same run the food file takes its instants, otherwise it freezes its own window.

### 12.3 Privacy and egress

Recorded in [privacy-and-egress.md](privacy-and-egress.md) under "Accepted, not yet in force", in two parts:

- **Part A, HealthKit background delivery (in force from the P1 PR; for the diagnostic, internal builds only).** The P1 PR also amends [app-reference.md](app-reference.md)'s statement that the app "never asks for write access, background delivery or clinical health records", which part A makes untrue for background delivery. The sentence "No analytics, tracking, crash SDK, backend, account system or background delivery." gains: "HealthKit background delivery is used only to wake the app for the opt-in background export diagnostic and, from P3, automatic export; it reads on the device, sends nothing by itself, and is off unless one of them is on." No data leaves the device under part A.
- **Part B, automatic Drive upload (in force from the P3 PR).** The Google Drive row's "What is sent" adds that for automatic export the food file and the glucose readings follow the choices confirmed at consent rather than the Export screen's rows; the Google OAuth row's "When" adds token refresh during automatic uploads. The Google Drive row's "When" also names the read-only checks the person starts outside Export ("Check pending uploads", the reset check and the check before forgetting a folder), which send no health data. The "Stays on the device" bullets for HealthKit data and the food log ("a Daily JSON export the user reviews and sends", "the separate food daily export file the user reviews and sends") and the Google Drive row's "The exact reviewed Daily JSON bytes" each add "or, while automatic export is on, the same validated bytes sent under its standing consent". The Google Drive row's "When" becomes "When the user chooses Export, or automatically under the standing consent of [background-export-v1.md](background-export-v1.md) while it is on". The first rule for every egress path names automatic daily export as an exception, like Confirm suggestions, with its bounded retries (8 attempts per file between verified uploads, each of which may resend the same bytes up to three times inside one call, plus at most 8 resolution checks or resends of an uncertain upload (each resend itself up to four sends within one call), backoff to 6 hours, `Retry-After` honoured up to 24 hours). It also lifts part A's internal-builds limit for background delivery used by automatic export in any build carrying part B; the diagnostic stays internal-only. The destination, the payloads and the scope are unchanged.

### 12.4 Privacy policy (approved wording, applied in the P3 PR)

`privacy-policy.txt` is bundled and served from `main`, so it changes when the feature ships. Effective date: the P3 merge date. In "Sharing and Google Drive", the sentence "No automatic export, background sync or offline upload queue runs." is replaced by:

> If you turn on Automatic export in Settings, the app also sends the files you chose (the health file, the food file or both) to the same Google Drive folder by itself, for the days from the start date you confirm, up to 60 days back, when iOS lets it run and your iPhone is unlocked. Missing days in that range are filled in, including days when it was off, with the choices you confirmed; if individual glucose readings are included, the files for those older days include them too. It is off by default. It sends the same kind of files as Export, with the same contents and the choices you confirmed when turning it on, and replaces that day's file in Drive, including one you exported by hand, and uses mobile data if Wi-Fi is not available, unless Low Data Mode is on. Files waiting to be sent are kept on your iPhone with iOS file protection in the app's health-data directory, which the app asks iOS to exclude from backups (as described below, this is not an absolute guarantee), and removed once Drive confirms them. A file whose delivery cannot be confirmed is kept, under the same protection, until it can be checked or you remove it in Developer tools; files never sent are dropped when their day is more than 60 days ago, when you change your choices, or when you turn Automatic export off. iOS decides when the app may run, so there is no fixed time. Turning it off stops further automatic reads and uploads; files already sent stay in Drive until you delete them.

The P1 diagnostic, which sends nothing, needs no policy wording; an internal build carrying it is described in its release notes. In "Apple Health", after the paragraph on read access: "If you turn on Automatic export, these reads can also happen in the background when iOS wakes the app; a read sends nothing by itself." In the same Sharing and Google Drive paragraph, "Nothing is sent automatically; it leaves the device only if you save or share it." becomes "Nothing you copy, share, capture as a Full Page or report as a misread is sent automatically; it leaves the device only if you save or share it.", and "Daily JSON Export lets you review a prepared snapshot and explicitly send those exact bytes to your chosen Google Drive destination." becomes "Daily JSON Export lets you review a prepared snapshot and explicitly send those exact bytes to your chosen Google Drive destination; with Automatic export on, the app also sends the same kind of file there by itself, as described below." In the Apple Health section's paragraph on daily export contents, "Readings that reach Apple Health later are included only if you export that day again." becomes "Readings that reach Apple Health later are included only if that day is exported again, by you or, with Automatic export on, by its next automatic upload." No new destination, scope or data category is introduced, so no section beyond these sentences changes.

## 13. Architecture gate summary

- **Responsibilities:** section 2. **Dependency direction:** domain ← application ← adapters; composition root wiring only, with one Drive coordinator per kind, one OAuth session and one lane.
- **Invariants (closed):** read-only HealthKit; existing schemas and bytes; unknown never zero and lock never empty; one canonical file per date and kind with existing ordering; exact-byte verification before any success; no new destination or scope; no loosening of protection; uncertain payloads never discarded and never resubmitted under an older revision; consent revision and inclusions bind every capture; no automatic backfill before consent.
- **Extension axes (open):** opportunity sources, snapshot readers per file kind, the queue store, the transfer lifecycle. A new file kind adds a case to the closed `ExportFileKind` enum, a reader, a generation-path list and a transfer mapping; the policies themselves are unchanged.
- **Contract tests:** section 11.

## 14. Review record

**Architecture gate, revision 1 (f77a57b8), blind: FAIL**, four blocking findings and sixteen others, all accepted and folded in revision 2:

| # | Finding | Fold |
|---|---|---|
| 1 | No reconcile-only Drive operation; `export` resubmits and a pending operation blocks other bytes | DriveExportKit additions 1 and 2; `reconcileOnly`; sections 5.3, 6, 8.2, 8.3 |
| 2 | Locked Keychain, cold launch and offline mapped to failures | Pre-checks, ports in 3.6, addition 3, session restore after unlock, section 6.1 |
| 3 | Coordinators and OAuth session private to the session controller | Composition root ownership, `DailyExportLane` for every registry writer, test 19 |
| 4 | P1 background delivery conflicts with an in-force sentence; amendment conflated it with Drive egress | Section 12.3 split into parts A (P1) and B (P3) |
| 5 | Throttle reset at midnight | Section 4.1, test 1 |
| 6 | Enabling backfilled seven days | `enabled_on` eligibility, consent text, test 3 |
| 7 | Captures did not carry consented inclusions; notes flag did not exist | `HealthInclusions`, sections 8.1 and 8.2, test 22 |
| 8 | Skip could hide an unrecorded manual upload | Skip needs the registry hash, test 5 |
| 9 | Lane inside the background coordinator | Separate `DailyExportLane` |
| 10 | Records lacked a time zone | `time_zone` on every record |
| 11 | Byte check fragile across time zone changes | UTC timestamps, round-trip test |
| 12 | Commit order and payload integrity | Section 5.1, hash-checked reads, queue suite |
| 13 | Reset discarded uncertain payloads | Section 5.4 |
| 14 | Missing `cancelledBeforeSubmission`, `Retry-After` source, Low Data Mode mechanism | Section 6.1, addition 4, 3.6 |
| 15 | Boundary script not drop-in; directory helper in the app target | Section 2 |
| 16 | Randomness and status ports not listed | Section 3.6 |
| 17 | Daily contract passages not named | Section 12.1 and the contract amendment |
| 18 | Alternate implementation tests not shared | Port contract suites in section 11 |
| 19 | Generation fields masked by value | Masked by path |
| 20 | `pendingIntent` had no consumer | Consumers named in 5.3 |

**Architecture gate, revision 2 (780ea8d8), blind: FAIL**, four blocking findings and thirteen others, all accepted and folded in revision 3. It found that folds 2, 3 and 14 above were incomplete.

| # | Finding | Fold |
|---|---|---|
| 1 | A locked background cold launch leaves the food ledger nil and the Drive session and destination unrestored | Locked cold launch rule in section 2, in P1; test 23 |
| 2 | 6.1 could not tell before from after submission; post-submission failures mapped to retryable or blocked | Classification by the registry pending phase in 6.1; test 24 |
| 3 | `reconcilePending` needed bytes manual export lacks; `releasePending` on a create corrupted the identity; forgetting a folder orphaned uncertain items | Reconcile by hash, release to `.reserved`, reconcile before forget; tests 28 and DriveExportKit tests |
| 4 | Cancelling a background run could cancel a manual export | Operation tokens, addition 6; test 26 |
| 5 | `Retry-After` missed the upload path; reshaping `httpStatus` broke callers | New `rateLimited(retryAfter:)` case; upload rate limits stay uncertain |
| 6 | "8 attempts" understated resends | Attempt defined as one `export` call with up to two internal resends |
| 7 | Egress rows 51 and 52 left stale | Part B amends both |
| 8 | Locked Keychain sites incomplete; refresh save under lock | Addition 3 lists every site and the refresh case |
| 9 | Queue slot invariant contradicted itself | Replaceable and held slots |
| 10 | The lane wrote the queue | `ManualExportObserving`, coordinator is the only writer; test 27 |
| 11 | Automatic upload can replace a manual file with other inclusions | Disclosed in consent, status and policy wording |
| 12 | The capture adapter could not take a frozen cutoff | Section 3.2 adapter rules; test 29 |
| 13 | Named test target did not exist | New `DriveExportKitTests` target |
| 14 | Phase order; P2 synthetic destination step; P1 tests | Sections 10.0 and 10.4; test 25 |
| 15 | 32 MiB against the 60-second resource timeout | Section 7 note, measured in P2 |
| 16 | Route labels and `onAuthorizationError` ownership | Section 6 |
| 17 | Nulls, protection applier, hashing injection, `retained/` | Sections 2 and 5.2 |

**Invariant review, revision 3 (8c396e89), blind: PASS WITH CHANGES**, no blocking findings; all eight folded: the reviewed-bytes statements in egress (12.3 part B), the adjacent policy sentences and the backup hedge (12.4), held blocked items kept on revision change and disable (8.2, 8.3), the two daily contract passages (12.1), the README phase, extra opportunities as recovery (4.1), the window-changed exception (3.2), the `enabled_on` name and the 24-hour `Retry-After` cap.

**Architecture gate, revision 3 (8c396e89 plus the invariant folds), blind: FAIL**, one blocking finding and eighteen others, all folded in revision 4:

| # | Finding | Fold |
|---|---|---|
| 1 | A new capture reset the retry bound and backoff; person-needed blocks and uncertain resolution were unbounded | Transfer tracks and person-needed blocks (4.7), finalisation suppression (4.1), resolution backoff (4.6); test 32 |
| 2 | Food capture instants when health is not chosen or fails | Section 3.2 food instants; test 34 |
| 3 | A foreign pending operation mapped to `uncertain` | `blocked(.pendingOther)` (6.1); test 33 |
| 4 | The lane could not tell which path left a pending operation | Reconcile any pending; slice B rule amended by name (addition 1) |
| 5 | `rateLimited(retryAfter:)` does not compile beside `rateLimited`; new cases break switches | `Retry-After` out of band; switch edits listed |
| 6 | A 401 with a failed refresh became `uncertain` | Addition 7 |
| 7 | Unmapped `reconcilePending` remote cases; forget called trashed "not committed" | Addition 1 outcomes; forget moves unresolved items to `retained/` (8.4) |
| 8 | Note cleanup on automatic verification | Never marks notes verified (4.2); test 36 |
| 9 | Health errors unmapped | Section 3.2 mapping; test 35 |
| 10 | Boundary and CI in P2; fingerprint in P1; locked log writes | Moved to P1; field dropped; in-memory buffer with drop counter (10.2) |
| 11 | Synthetic harness cannot reach app-target adapters | Debug route for lane and adapter (10.4) |
| 12 | `app-reference.md` passages | Named in 12.1 |
| 13 | Registry format and queue golden, array order | Section 2 and 5.2; test 31 |
| 14 | Cancellation token owner; `reconcileOnly` bytes | Adapter owns tokens; bytes removed |
| 15 | Observer wake has no deadline | 20-second self-imposed budget (3.1) |
| 16 | Port name clash | `ExportProtectedDataStatus` |
| 17 | More label sites | Named in section 6 |
| 18 | How P1 re-attempts construction | `ProtectedRoots` holder |
| 19 | Fingerprint home; closed enum | Sections 2 and 13 |

**Invariant review, revision 4 (5cc68b64), blind: PASS WITH CHANGES**, no blocking findings; all thirteen folded in revision 5: held-slot items never expire (section 7); every resolution call counts toward its bound, also in the egress text (4.6, 12.3); `internal` is a person-needed block (4.7); test 28 matches 8.4; "not blocked unless `unknown`" (section 6 and the food amendment); the policy sentence keeps covering copied and shared content (12.4); account and folder identifiers leave the queue file for a Keychain-held `binding_ref` (5.2, 3.4); the app-reference background delivery sentence is named for P1 (12.3); the food amendment names the shared-refresh passage; reset keeps `unknown` payloads (5.4); the midnight re-read in the daily amendment; "serialiser" in prose; `tracks` and `submitted_once` defined (5.2). Time zone change at upload: a rejected admission is `blocked(.internal)` (3.2).

**Architecture gate, revision 4 (5cc68b64), blind: PASS WITH CHANGES**, no blocking findings; all eleven folded in revision 5:

| # | Finding | Fold |
|---|---|---|
| 1 | Queue lost updates across actor reentrancy | No-await load, modify, commit invariant (3.5); test 39 |
| 2 | The slice B manual rule change ships in P2 without a contract | Amendment note in google-drive-export-plan.md from P2 (12.1); test 44 |
| 3 | Test 28 against 8.4 | Test 28 rewritten |
| 4 | Pre-submission person-needed failures hidden behind registry classification | Classified first (6.1); test 40 |
| 5 | `Retry-After` per token not possible in a stateless shared transport | Recorded by the coordinator through `RetryAfterCarrying` (addition 4); test 43 |
| 6 | Food shared-refresh passage not named | Food amendment and 12.2 |
| 7 | P1 did not measure the upload run kind | Processing-task probe; upload run kinds stated (10.1); test 46 |
| 8 | Manual destination rebinding | Blocks automatic kinds until re-consent (8.2); test 41 |
| 9 | `superseded` complete-day item re-captured over a newer manual file | Records the finalisation (4.4); test 42 |
| 10 | Boundary enforcement phase wording | P1 throughout |
| 11 | Unbounded lane wait; unconditional session restore | Cancel unsubmitted work, bounded wait, restore only when nil (6, 6.1); test 47 |

**Invariant review, revision 5 (ee31b584), blind: PASS WITH CHANGES**, no blocking findings; all eight folded in revision 6: retention of unconfirmed files in the policy wording and egress text (12.4); P3 keeps the switch hidden until P4 approval (10.4); the slice B manual change put to the owner and approved as P0-Q4; part A's internal-only limit applies to the diagnostic and is lifted for automatic export by part B (12.3); the P2 amendment in the status line and index; the bounds table rows; the remaining waiting blocks and Retry's reset (4.6, 4.7); bracket order in the daily amendment.

**Invariant review, revision 6 (34998db1), blind: PASS WITH CHANGES**, no blocking findings; all folded in revision 7: `notesChanged` counts against the throttle (3.2); the resend bound per call stated as up to three resends with two token refreshes, matching the coordinator loop (3.4, 4.6, 12.3 and the egress text); the manual-only passages in the glucose, food v1 and v2 contracts, the Drive plan and app-reference named for P3 (12.1); the daily amendment's reconciliation sentence notes the P2 change; `notSubmitted` after a network request counts (4.6); "more than seven days ago" in the policy wording.

**Invariant review, revision 7 (b6b21270), blind: PASS WITH CHANGES**, no blocking findings; all folded in revision 8: up to three forced token refreshes per call (3.4, 4.6); each resolution resend may be up to four sends (12.3 and the egress text); an `inaccessible` read after its first HealthKit query counts against the throttle (4.1); the stale `rateLimited(retryAfter:)` test name; the egress pointer direction; the status line; test 37's wording. Its two questions are answered in the text: the complete-day token test for food is stated (4.4), and the policy's Apple Health section gains one sentence on background reads (12.4).

**Invariant review, revision 8 (406ed151), blind: PASS WITH CHANGES**, no blocking findings; all folded in revision 9: a track named by a held item is kept beyond the window, so resolution stays bounded (4.7, 5.2, test 32); the lane waits only for the running automatic call, whose bound is stated in coordinator terms (section 6); the daily amendment's skip rule names the registry condition; the item record drops `attempts`, which lives on the track; test 37 names the consent record. Its question on overlapping ledger windows is answered: `phase_usage.py` reads one session transcript, so rows from different sessions cannot double count.

**Invariant review, revision 9 (f9d07a5b), blind: PASS WITH CHANGES**, no blocking findings; all folded in revision 10: no build makes an automatic Drive request to the bound destination before P3, and P2 uploads run only on the synthetic route (9, 10.1); the README, Drive product setup and app-reference passages named for P3 (12.1); reset keeps payloads whose stored hash cannot be read when they validate or match a registry pending hash (5.4); `fingerprint` listed as optional on `last_verified` (5.2); `blocked(.destination)` pauses resolution of old-binding held items (8.2).

**Invariant review, revision 10 (f88953dd), blind: PASS WITH CHANGES**, no blocking findings; all folded in revision 11: app-reference.md's manual workflow, "Nothing is uploaded until you review" and saved-notes statements named for P3, with a sweep rule for P3 (12.1); the policy's later-readings sentence gets approved wording (12.4); the status line; the nutrition source block's copy uses "no visible data or no access" (3.2).

**Invariant review, revision 11 (f2787e6a), blind: PASS WITH CHANGES**, no blocking findings; all folded in revision 12: `signInNeeded` clears only on a person's action or a successful refresh during manual export or connect, never on the local restore (4.7, test 32); P2 synthetic uploads start only from an explicit Debug action, never a background task (9, 10.1); the 32-item cap is enforced and counts held items past the window (section 7); one forced refresh per send pass (4.6); glucose E3 named for P3 (12.1); the status line's punctuation.

**Invariant review, revision 12 (43eabfdc), blind: PASS WITH CHANGES**, no blocking findings; all folded in revision 13: manual export's failure-path changes from additions 3 and 7 are stated beside P0-Q4 (section 6 and the P0-Q4 bullet); the Drive plan note says automatic from P3; the queue example is marked illustrative and `tracks` order drops the window.

**Invariant review, revision 13 (d71b2cd4), blind: PASS WITH CHANGES**, no blocking findings; all folded in revision 14: a lock at any point in a read gives `inaccessible`, so stages that fold query errors into labelled states cannot produce a file (3.2, test 11a), and a complete-day capture with a labelled `failed` state is not finalised (4.2); the per-track bound reads "between verified uploads" (4.7); `waiting(.locked)` after a request counts (4.6); the app-reference overview's notes sentence named for P3 (12.1); a locked food ledger read is `inaccessible`, not counted (test 11a).

**Invariant review, revision 14 (63d0a912), blind: PASS WITH CHANGES**, no blocking findings; all folded in revision 15: a held `blocked` item returns to `uncertain` on Retry or a cleared cause, never to `captured` (5.3, test 32); the read-only checks the person starts are named for the Drive row at P3 (12.3); P0-Q4's reconcile reads stay within the Export action, so no egress edit is needed in P2; "the Export screen's Food log row".

**Invariant review, revision 15 (cc838e54), blind: PASS WITH CHANGES**, no blocking findings; all folded in revision 16: the egress text names the person-started read-only checks for the Drive row at P3; a resubmitted held item returns to `uncertain` on `notSubmitted` or `retryable` (5.3); owner decisions in order; the P2 PR adds an internal-testing egress entry for the Debug synthetic route (10.4).

**Invariant review, revision 16 (602a8c5e), blind: PASS WITH CHANGES**, no blocking findings; all folded in revision 17: a read counts when it reached its data store, so food-only runs are throttled like health runs (4.1, tests 1 and 11a); "8 attempts per file between verified uploads" (12.3 and the egress text); unsent files are also dropped when the choices change (12.4 and the egress text); the Drive plan's Agreed scope sentence named for P3 (12.1); the synthetic harness keeps its label wording (section 6); reset and "Check pending uploads" arrive in P3, synthetic-only in P2 (10.0). The later review rounds are measured in a follow-up ledger row.

**Invariant review, revision 17 (6d7e186b), blind: PASS WITH CHANGES**, no blocking findings; all folded in revision 18: a complete-day capture with a labelled failure is retried at most 3 more times, then finalised as it is, and the skip rule does not finalise it (4.2, 3.2, test 11b, with the bound in the daily amendment and the egress text); the lane's wait instead of `busy` is listed among the manual changes (section 6); the policy sentences are given in full (12.4); the consent screen names workout detail with heart-rate readings (8.1); old-binding held items are resolved only by a person and block only themselves (8.2); the ledger's P0-Q4 placement corrected.

**Revision 19 (30 November 2026): a P2 implementation refinement of the unshipped queue format, not a review fold.** Section 5.2 gains `items[].block`, `items[].carries_failed_state` and `finalisation_retries[]`, which P2 needed to implement 4.2 and the item-level blocks; the format has never shipped, so `queue_version` stays 1 and the P2 golden pins them.

**Revision 20 (30 November 2026): status only.** The status line applies P2 gate D23: P2 code exists and the slice B note is in force from the P2 pull request's merge; part B still waits for P3. No decision changes.
