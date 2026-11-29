# Recipes v1 phase 1: domain, application and storage (#572)

Status: **implemented, 28 November 2026; PR open, not merged.** Contract: [recipes-v1-contract.md](recipes-v1-contract.md) (revision 3, decisions D1 to D13). This page is the phase 1 architecture gate and its rework prediction; the contract stays the single source of the rules.

## Scope

In scope (contract sections 4, 5 and 8, and the domain, application and store tests in 9.4):

- Recipe definition records: `RecipeEntry`, `RecipeVersion`, `RecipeLine`, `RecipeYield`, with strict decoding, and `RecipeService` (save, revise, remove).
- Logged recipes as `.mixture` log item versions: optional resolution IDs (required for `.product`, absent for `.mixture`, copied by `.removed`), the share as a `.count`, a validating `init(from:)`, and the six component rules.
- `RecipeLogBinding` side record.
- Ledger operations `confirm_recipe_v1` and `correct_recipe_v1` with per-component registry rules and their own retry rule; mixture removal and restore through `remove_log_item_v1`.
- The component-exclusion predicate, applied in the projection, plain water total, recent foods and relog, favourites from a saved entry, re-resolution, remove and restore.
- `FoodIntakeProjection` support for recipe mixtures: component sum at the share, accounted subtotal for unknown contributions, estimate status from any component.
- `food-intake-summary-v7`, selected by content: written only for a day holding a recipe entry; every other day stays v6.
- The recipe log reader port and the composition switch for every `foodConfirmation` caller and estimate-status path.
- Migration `v14_recipes` (schema identity `food-ledger-v14`), the `log_item_version` rebuild, and matching in-memory store behaviour.
- Archive contract 14, written only when recipe records or mixtures exist, with the decode rejection below 14 and the canonical `recipes` member.

Not in scope: any screen or view model (phases 2 and 3), the food daily export version 8 (phase 4). Until phase 4, the food daily export **keeps blocking a day that holds a recipe entry**, exactly as it blocks a mixture today, so no export bytes change. Nothing in the app can create a recipe until phase 2.

**Release gate.** Once phase 2 lets the owner create recipes, Home and the Health screen will show a recipe day's totals while Copy all and the food daily export still refuse that day. Showing a metric in one place but not another breaks the rule that every metric is shown consistently, so no build that can create recipes goes to TestFlight or a device until phases 3 and 4 have landed, unless the owner decides otherwise.

## Dependency direction

Domain → nothing. Application → Domain. GRDB and in-memory stores → application ports → Domain. No SwiftUI, UIKit, HealthKit or GRDB in domain or application code. The boundary script covers new files; no new package target is expected.

## Rework prediction (before code)

Settled core files (domain and application, outside tests) this phase is expected to modify, from contract section 13.2:

| File | Why |
|---|---|
| `FoodLedgerDomain/IdentityAndRecords.swift` | Optional resolution IDs, validating decode, mixture and removal rules |
| `FoodLedgerApplication/FoodIntakeProjection.swift` | Recipe mixtures, component exclusion |
| `FoodLedgerApplication/PlainWaterReference.swift` | Component exclusion in the plain water total |
| `FoodLedgerApplication/FoodRecentItems.swift` | Components never appear as recent foods |
| `FoodLedgerApplication/FoodReresolutionService.swift` | Components are not re-resolved on their own |
| `FoodLedgerApplication/FoodLogManagementService.swift` | Mixture removal and restore |
| `FoodLedgerApplication/FoodLedgerService.swift` | Recipe retry rule |
| `FoodLedgerApplication/LedgerCommands.swift` | New operations, registry rules, carriers, `affectedIDs` |
| `FoodLedgerApplication/CanonicalFoodArchive.swift` | Contract 14 |
| `FoodLedgerApplication/FoodDailyExport.swift` | Keep blocking recipe days until phase 4 (expected to need no change, listed to check) |
| `FoodLedgerApplication/FoodDailyExportShape.swift` | Expected to need no change in phase 1, listed to check |

New files are expected for the recipe domain types, the recipe service, the recipe log reader port and the component predicate. Store files (`FoodLedgerGRDB`, `FoodLedgerTestSupport`) are outside the core measure but are expected to change for the migration and parity.

The PR compares this list with the files actually modified. A core file modified but not listed here is the signal the measurement plan looks for.

## Tests first

The contract tests in contract section 9.4 for domain, application, component exclusion, store and archive land before or with the production code, and run against both stores. Export golden tests are phase 4; phase 1 adds one test that a recipe day still blocks the food daily export and that a day without recipes is byte-identical.

## Outcome: predicted against actual

Measured with the `Tools/CoreRework/core_rework.py` definitions on `42fbc262..c4da6e05` (core sources only, tests excluded):

| Measure | Phase 1 |
|---|---|
| Lines added in new files | 855 |
| Lines added in existing files | 723 |
| Lines removed from existing files | 98 |
| ... of which settled | 80 |
| Settled files modified | 4 |
| Extension share | 54% |
| Rework ratio | 6% |

- **Predicted and modified (10):** `IdentityAndRecords.swift`, `FoodIntakeProjection.swift`, `PlainWaterReference.swift`, `FoodRecentItems.swift`, `FoodReresolutionService.swift`, `FoodLogManagementService.swift`, `FoodLedgerService.swift`, `LedgerCommands.swift`, `CanonicalFoodArchive.swift`, `FoodDailyExport.swift`.
- **Predicted, not modified (1):** `FoodDailyExportShape.swift`.
- **Modified, not predicted (4):**
  - `ValidatedDecoding.swift`: the validating `LogItemVersion` decoder lives with the other strict decoders.
  - `DomainPrimitives.swift`: two new validation error cases.
  - `FoodIntakeSummary.swift`: the summary version moved from one constant to a content-based choice.
  - `FoodLogReadingService.swift`: the composition switch for estimate status, which the contract named (section 4.4) but the prediction list missed.

  All four follow from contract rules rather than from code that resisted extension, but they are the honest misses of the prediction.

The settled-line count (80) is far above the 0 to 7 baseline. That is the expected cost of opening the deliberately closed mixture point: the removal transition, the resolution columns, the projection guard and the retry rule were all written to refuse mixtures, and each refusal had to become a rule.
