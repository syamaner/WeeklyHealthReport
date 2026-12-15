# Architecture overview

A descriptive map of the app's architecture at five zoom levels, from the system context down to code-level flows and the guardrails that keep the structure intact. It describes the code as it is; it does not define behaviour. The rules themselves live in [`../AGENTS.md`](../AGENTS.md), the egress list in [privacy and egress](privacy-and-egress.md) and each feature's contract in this folder. Where this page and a contract disagree, the contract wins and this page is out of date.

**Snapshot:** `main` at `9c4b1322` (13 December 2026), checked on 14 December 2026. Counts are physical lines of Swift source and test declarations, not runtime results; re-take them before quoting them elsewhere.

| Figure | Value |
|---|---|
| Build units | 4: the app target and three Swift packages |
| Public protocols in `FoodLedgerApplication` | 76, mostly ports |
| Test declarations | about 4,740, in 407 test-tree Swift files |
| CI jobs | 20, including boundary and evaluation gates |

## Zoom 0: system context

One person, one device. Apple Health is a read-only source, and the only outbound paths are the destinations listed in [privacy and egress](privacy-and-egress.md), each with its own trigger, payload description and contract.

```mermaid
flowchart LR
    person([Person<br/>reviews, confirms, logs])
    subgraph phone[On the iPhone]
        hk[Apple Health<br/>HealthKit]
        app[WeeklyHealthReport<br/>health report, food ledger, daily export]
        stores[(Local stores<br/>SQLite ledger, Keychain, files)]
    end
    subgraph egress[Closed egress list]
        drive[Google Drive and Google OAuth<br/>reviewed daily JSON files, drive.file scope]
        off[Open Food Facts<br/>barcode or search terms, when enabled]
        openrouter[OpenRouter<br/>person's own key, one switch, off by default]
        pages[Public source pages<br/>HTTPS fetch during an explicit web lookup]
        share[Share sheet, clipboard, Files<br/>only when the person acts]
    end
    person -- uses --> app
    hk -- "read only, toShare: []" --> app
    app -- persists --> stores
    app --> drive
    app --> off
    app --> openrouter
    app --> pages
    app --> share
```

- **HealthKit is read-only by construction:** `HealthKitClient` requests authorisation with an empty `toShare` set.
- **OpenRouter routes share one consent switch (O1).** Confirm suggestions also need their own setting. Label photo and Confirm suggestions carry money caps per request and per day; web lookup is bounded by retries and a deadline.
- **Endpoint terms are explicit, exceptions included:** most routes require zero data retention endpoints; the current label photo model runs under Google's safety retention terms, which the owner accepted and the egress table records.
- **The egress table covers more than the five destinations above:** key verification calls, OAuth refresh and revocation, the screenshot editor and the web search plugin. Developer tooling egress is listed separately from app egress, under its own approvals.
- **Build time only, never shipped:** GitHub Actions CI, the 21 directories under `Tools/` (offline evaluations, live provider clients, device probes and synthetic harnesses) and the coding agents working under `AGENTS.md`.

## Zoom 1: containers

Most logic lives in Swift packages that build and test without the app. The app target is where Apple frameworks, SwiftUI and concrete adapters meet.

```mermaid
flowchart TB
    subgraph appTarget[App target: 113 files, 31.9k lines]
        views[Views<br/>SwiftUI screens]
        pres[Presentation<br/>Foundation only]
        models[Models<br/>report rules, no HealthKit]
        hkf[HealthKit<br/>port and read-only client]
        roots[Composition roots<br/>adapters wired here only]
        gd[GoogleDrive<br/>export coordinators]
        bg[BackgroundExport<br/>observer queries, BG tasks, diagnostics]
    end
    flk[FoodLedgerKit<br/>20 targets, 390 files, 86k lines, 13 test targets]
    bek[BackgroundExportKit<br/>4 targets, 4.3k lines, queue and run policy]
    dek[DriveExportKit<br/>2 targets, 2.3k lines, upload protocol, OAuth]
    sqlite[(SQLite via GRDB<br/>ledger, checkpoints)]
    keychain[(Keychain<br/>Drive tokens, provider keys)]
    files[(Files<br/>export queue, food database, caches)]
    appTarget -- links --> flk
    appTarget -- links --> bek
    appTarget -- links --> dek
    flk --> sqlite
    appTarget --> sqlite
    bek --> files
    dek --> keychain
```

| Container | What it holds |
|---|---|
| App target | SwiftUI screens, the Health report (`Models/`, `HealthReportFormatter`, `HealthKitClient`), Google Drive coordinators, background export platform code and the composition roots |
| FoodLedgerKit | Food domain, application ports, SwiftUI food journeys, search, label readers, AI pre-fill and the ledger store; 20 non-test targets (18 libraries and 2 command-line tools) plus 13 test targets |
| BackgroundExportKit | The automatic export queue and run policy, with a port contract suite |
| DriveExportKit | Drive payload identity, secure persistence, transport ports and OAuth |

Third-party code is confined: each library is used by one production target.

| Library | Only production user |
|---|---|
| GRDB.swift | `FoodLedgerGRDB` |
| SwiftSoup | `FoodGenericSearch` |
| AppAuth | `DriveExportOAuth` |

## Zoom 2: components

Inside FoodLedgerKit the domain depends on nothing, the application layer's only package dependency is the domain and it declares the ports, and adapters implement those ports outside it. Production wiring happens in the app's composition root.

```mermaid
flowchart TB
    root[FoodLedgerCompositionRoot, app<br/>imports 12 food modules, production wiring]
    presentation[FoodLedgerPresentation<br/>SwiftUI journeys, shared Confirm, 18.9k lines]
    application[FoodLedgerApplication<br/>use cases, policies, consent and spend gates<br/>76 public protocols, 35.2k lines]
    domain[FoodLedgerDomain<br/>pure rules and types, no dependencies, 8.1k lines]
    subgraph storeAdapters[Store and search adapters]
        grdb[FoodLedgerGRDB, GRDB]
        generic[FoodGenericSearch, SwiftSoup]
        barcode[FoodBarcodeCapture]
        personal[FoodLedgerPersonalDatabase]
        inventory[FoodInventoryImport]
        archive[FoodLedgerArchive, via GRDB]
    end
    subgraph labelAdapters[Label, AI and enrichment adapters]
        textCapture[FoodLabelTextCapture]
        photoCapture[FoodLabelPhotoCapture]
        photoReading[FoodLabelPhotoReading]
        textAI[FoodLabelTextAIReading]
        photoUI[FoodLabelPhotoUI]
        enrich[FoodConfirmEnrichment]
    end
    parsers[NutritionLabelParsing, UKNutritionLabelParsing<br/>frozen pure parsers, only listed readers may import them]
    root -- wires --> presentation
    presentation --> application
    application --> domain
    storeAdapters -- implement ports --> application
    labelAdapters -- implement ports --> application
    labelAdapters --> parsers
```

Arrows point from a module to what it depends on. The SwiftPM target graph makes the wrong direction fail to compile, and the boundary script also rejects imports the graph would allow. `FoodLedgerTestSupport` holds port fakes shared by tests and evaluation tools. `FoodLedgerArchive` and `FoodLabelTextAIReading` are built, tested and boundary-checked but not wired into the app today: the composition root does not import them.

### BackgroundExportKit

- `FileQueue` depends on `Application` and `Domain`; `Application` depends on `Domain`, with ports such as `ExportQueueStoring`, `ExportTransferring`, `DailySnapshotReading`, `ExportClock` and `ExportRandomness`.
- `BackgroundExportPortContracts` is an XCTest-free library of contract suites that the package fakes, the file queue and the app's adapters all run.
- `BackgroundExportCoordinator` is an actor; queue changes stay synchronous inside it so a suspension cannot lose an update.

### DriveExportKit and the app shell

- DriveExportKit holds payload identity, secure persistence and transport ports, with `Retry-After` handling; `DriveExportOAuth` is the only AppAuth user.
- App folders have their own rules: `Presentation/` imports Foundation only; `Models/` never imports HealthKit, SwiftUI or UIKit (it does use `FoodLedgerApplication` types).
- HealthKit sits behind `HealthDataProviding`; daily queries take the calendar that built the report period, so query and aggregation days cannot drift.

## Zoom 3: code-level flows

Steps marked **gate** are consent, spend, integrity or the person's own decision; steps marked **write** are durable writes.

### A. Label photo to a logged food

1. **Choose and crop a photo.** `LabelImagePreparing` downsizes and strips metadata first, so the screen shows the exact bytes that would be sent.
2. **Gate: Read label with AI.** Presentation checks eligibility and, on first use in the session, validates the key (K1).
3. **Gate: the read session admits the attempt:** spend check, stored-key syntax, and a keyless endpoint catalogue check when the day's result is not cached (`LabelPhotoRouteChecking`).
4. **Gate: O1 consent and spend reservation** in `LabelPhotoSpendLedger`, before the photo request is sent (key and catalogue checks may come first).
5. `LabelPhotoAttempting` sends, with per-send consent and bounded retries; spend is then settled.
6. `LabelPhotoInterpreting` applies decline and usability gates, then `LabelValueLocating` tries to tie each value to the photo, and the Confirm builder pre-fills.
7. **Gate: the person checks values beside the photo** on the shared Confirm screen, and taps Log.
8. **Write:** the evidence attachment is hash-checked, then `LedgerCommandCommitting` commits a versioned record through the GRDB store. Orphaned attachments are cleaned up, best effort, after a failure.

### B. Background daily export to Drive

1. **A trigger arrives:** HealthKit observer query, a background task, foreground, or a local change.
2. `AutomaticExportOpportunities` hands it to `BackgroundExportCoordinator` (an `ExportOpportunitySink`).
3. **Gate: consent mirror, protected data, queue state and persisted consent** are checked before any work.
4. **Due-work selection;** when a day is due, `DailySnapshotReading` captures validated health and, if chosen, food bytes.
5. **Write:** transactional queue update through `ExportQueueStoring`.
6. **Gate: eligible items are selected and consent re-checked;** uncertain earlier uploads are reconciled or the payload integrity re-verified.
7. `ExportTransferring` uploads through `DriveExportTransferAdapter`, honouring `Retry-After`.
8. **Verify, block or retry,** and `ExportRunScheduling` asks for the next opportunity.

## Zoom 4: guardrails

The structure survives day-to-day change because each rule has a mechanism that fails a build, a test or a review when it is broken.

| Rule | Mechanism | Where |
|---|---|---|
| Dependency direction | SwiftPM target graph, plus `check-boundaries.sh` over the import forms Swift uses, so only named adapters reach parsers and AI readers | [`Packages/FoodLedgerKit/Scripts/check-boundaries.sh`](../Packages/FoodLedgerKit/Scripts/check-boundaries.sh), CI |
| App folder purity | Foundation-only `Presentation/`, no HealthKit, SwiftUI or UIKit in `Models/`, no Drive types in `BackgroundExport/`, with fixture self-tests | [`Tools/check-app-boundaries.sh`](../Tools/check-app-boundaries.sh), CI |
| One production composition | The background export coordinator, file queue and Drive adapter are constructed in exactly one file; Debug routes are compiled out of Release | Boundary script rule |
| Port contracts | Alternate implementations run the same contract suites, from fakes to file stores to app adapters | `BackgroundExportPortContracts` |
| Ledger integrity | Each operation checks duplicate identity, actor sequence and the previous operation's hash before it is stored | `FoodLedgerGRDBStore` |
| Closed product rules | Read-only HealthKit, closed egress, unknown is never zero, three distinct day rules, append-only versioned food records, no medical interpretation | [`AGENTS.md`](../AGENTS.md), changed only by contract |
| Versioned contracts | About 145 current specification documents with an archive; persisted formats must decode and re-encode unchanged | [`docs/`](README.md), contract tests |
| Evaluation gates | Search replay, matching, label capture, AI text and enrichment evaluation contracts run in CI | [`.github/workflows/ios-ci.yml`](../.github/workflows/ios-ci.yml), 20 jobs with a change classifier |
| Independent review | Architecture gate before substantial work, blind invariant review before a merge ask (documentation-only changes may skip it), a validator for the gates and journey QA in the simulator | Four agent roles in [`.agents/agents/`](../.agents/agents/) |

### Known limits

| Limit | Detail | Status |
|---|---|---|
| A heavy composition root | `FoodLedgerCompositionRoot.swift` is 2,620 lines and holds SwiftUI glue and scripted Debug wiring as well as adapter wiring | Candidate to split |
| Hashing inside Application | The application layer imports CryptoKit and computes SHA-256 directly rather than only through the `Digesting` port | Small purity gap |
| Regex-based import checks | The boundary scripts cover the import forms in use and named types; they are strong guards, not a full Swift parser | Backed by the target graph |
| No XCUITest target | UI behaviour is tested in-process inside the unit test bundle, and journeys are walked in the simulator by the journey QA role | Device checks stay manual |

## Verification

A first draft of this map was given, without the author's reasoning, to Codex on `gpt-6.3-astra` in read-only mode, with instructions to check every claim against the repository. It confirmed the layering, the dependency directions, the storage technologies, the named ports and the read-only HealthKit request, and corrected 21 claims, among them the order of both flows, the FoodLedgerKit target count, the scope of `Tools/` and `FoodLedgerTestSupport`, and which OpenRouter routes have money caps or zero data retention. Counts were then re-taken at `9c4b1322`, and a second round in the same reviewer session confirmed the figures and led to twelve further precision fixes, all applied here.

To refresh this page, re-count at the new head (Swift files and lines per container, public protocols in `FoodLedgerApplication`, test declarations, CI jobs, `docs/` files and `Tools/` directories), re-read the composition root's imports and the two boundary scripts, and update the snapshot line.
