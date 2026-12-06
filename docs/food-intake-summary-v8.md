# Food intake summary v8: estimates only from known amounts (#344)

Status: **accepted by the owner on 5 December 2026, implemented in the #344 pull request.** The owner decided to go ahead with the fix proposed in [#344](https://github.com/syamaner/WeeklyHealthReport/issues/344): a new summary version in which only a contribution that adds a known amount to a total can mark that total as including estimates. The owner asked for it to follow #272 and #373 as its own pull request, with this contract amendment, a `summary_version` bump, validators that still accept the earlier versions and a frozen golden of the previous version so stored files still decode.

## 1. Problem

Under `food-intake-summary-v6` (and v7, which is v6 plus recipe entries) `FoodIntakeSummary.init(contributions:)` sets the estimate flag from a contribution's estimated quantity (a typical weight, the whole-milk volume rule or an amount estimated by eye) before it checks whether that contribution's value for the key is known. So an entry with an estimated amount marks every nutrient total it touches, including totals to which it adds nothing known. A total can then read `state: "none_known"` with `includes_estimates: true`, which says an unknown value includes an estimate. Example: `water` in [`fixtures/food-daily-v1/food-daily-typical-weight-day.json`](fixtures/food-daily-v1/food-daily-typical-weight-day.json). The same happens inside a recipe: a component with an estimated amount marks the recipe's value for a key even when that component's value for the key is unknown.

## 2. The version number

The issue named the fix `food-intake-summary-v7`, but recipes v1 (#572, merged 29 November 2026, after the issue was written) already published `food-intake-summary-v7` for days holding a recipe entry, and schema 8 files on Drive carry it. A published version keeps its meaning, so the fix takes the next free number, **`food-intake-summary-v8`**. This is the only change from the issue's wording; the rule is the one the owner approved. Summary v8 and food daily schema 8 are separate version lines that happen to share a number: a schema 2 file can carry summary v8.

## 3. Rule

`food-intake-summary-v8` is v7 (v6 plus recipe entries) with one rule changed:

- **R1.** A contribution sets `includesEstimates` on a total only when it adds a known amount to that total: its value for the key is known (`measured` or `augmented`), it scales against its basis, and the sum stays finite. Its estimated quantity, a calculated value (v3) or an augmented value then mark the total, as before.
- **R2.** A contribution whose value for the key is bounded, unknown, absent or unscalable counts as incomplete, exactly as before, and never sets the flag, whatever its quantity.
- **R3.** Inside a recipe entry the same rule applies per component: a component marks the recipe's part for a key only when it adds a known amount to that part, and the recipe's part marks the day total only when it adds a known amount (at least one component did).
- **R4.** An overflowed total (`overflowed`, `knownAmount` nil) adds no known amount, so it never includes estimates.
- **Consequence.** In v8 `includesEstimates` implies `knownAmount != nil`. `none_known` and `unavailable` never include estimates. A `complete` total is unchanged from v6/v7, because every contribution to it added a known amount; only totals with incomplete contributions can change (a `none_known` total loses the flag; a known minimum, `known_minimum` in the file, keeps it only when an estimate is in its known part).

Nothing else changes: which contributions count, plain water (v5), overflow (v4), calculated values (v3), recipe entries (v7), `itemCount`, `foodItemCount`, known amounts and incomplete counts are all as in v7.

**Version selection.** v7 was selected by content (v6 for a day without a recipe entry, v7 with one) so that days without recipes kept their bytes. That reason no longer applies: v8 changes days without recipes too. So the writer goes back to the original versioning rule of [food daily export contract v1](food-daily-export-contract-v1.md) (24 October 2026): it emits only the current version, **v8 for every summary**, with or without a recipe entry. `FoodIntakeSummary.version` becomes `food-intake-summary-v8`; v6 and v7 remain named constants for the validators and frozen goldens.

## 4. Architecture gate

### 4.1 Where the summary version is defined, emitted, validated or pinned

| Place | Today | Change |
|---|---|---|
| `FoodLedgerDomain/FoodIntakeSummary.swift` | `version` v6, `recipeVersion` v7, content-selected `summaryVersion`; the v6 estimate rule in `init(contributions:)` and `recipePart` | R1 to R4; `version` = v8 for every summary; `recipeVersion` removed (so the compiler finds every site) and `v6` and `v7` added as published constants that are never computed |
| Tests that pin a version | `FoodIntakeSummary.version` or `recipeVersion` used as a stand-in for v6 or v7 in the recipe, export, reader, writer, Drive and route tests | Each repointed to the explicit constant whose meaning it asserts (`version` for what the build writes, `v6` or `v7` for a published version) |
| Home (`FoodHomeCards`, `FoodLogText.total`) | Shows "Includes estimates" only on a known amount | No code change; a known minimum shows the label only when its known part holds an estimate |
| Food Log strip and rows (`FoodLogDayContent`) | Strip reads the day totals; a row's estimate label ORs its own totals with its quantity method | Strip follows v8. A recipe row's label also ORs its components' quantity methods, so entry labels stay exactly as they are (a product row already ORs its own quantity method) |
| Health food section (`FoodLogPeriodSummary`, `FoodLogPeriodReader`) | Estimates counted only from complete days | No change in output: complete totals are identical under v6, v7 and v8 (section 3, Consequence) |
| Copy all and the Developer tools day line (`ReportDocument+FoodLog`) | Prints each day's energy, fibre and plain water facts with `estimates yes/no` | Follows v8 automatically; a day whose energy is unknown now says `estimates no` |
| Confirm (`FoodNutritionReviewPresentation`, `FoodConfirmationView`) | "Estimated nutrition" when any single-entry total includes estimates | Follows v8: an entry whose values are all unknown no longer says "Estimated nutrition" (it has no known nutrition to estimate). Any entry with one known value under an estimated amount still does. The estimated amount itself stays labelled independently: `FoodConfirmationModel.quantityIsEstimate` drives "about" on the Log button and the amount's estimate marking |
| Re-log list (`FoodRecentItems`), recipe ingredient and saved recipe labels (`RecipeIngredients`, `FoodLogReadingService`) | OR their totals with the quantity estimate | Unchanged output (the quantity estimate is ORed directly) |
| Food daily export writer (`FoodDailyExportBuilder`) | `summary_version` from `projection.summary.summaryVersion`; `summary[].includes_estimates`; recipe entry values (`recipe_sum`) take their `estimated` flag and `estimated` state from the recipe's own total | Writes v8 and the v8 flags. A recipe value is derived from the same summary, so it follows R3 |
| `DailyFoodExportIdentityPolicy.summaryVersion` | `= FoodIntakeSummary.version` | Unchanged line; now v8 |
| `FoodDailyExportShape.acceptedSummaryVersions` | `1: [v4, v5, v6]`, `2, 3, 5, 7: [v6]`, `8: [v7]` | `1` unchanged (the app no longer writes schema 1); `2, 3, 5, 7: [v6, v8]`; `8: [v7, v8]`. A v8 file must also satisfy the Consequence: a `summary` row with `includes_estimates: true` must have a known amount (`known_minimum` or `complete`), else the new error `estimatesWithoutKnownAmount(key:)`. The writer maps that error explicitly to its existing `unsupportedAmount` block; it is unreachable from the writer because the summary cannot produce such a row (pinned by a property test), so no new block line or diagnostic is added |
| `FoodDailyExportRecipeParity` (builder, Drive policy, goldens, Developer tools) | Recomputes recipe values from ingredients under the v7 estimate rule | A closed `FoodDailyExportRecipeEstimateRule { v7, v8 }` is chosen once from the document's `summary_version`; `check(_ entry:rule:)` and `expected(_:key:rule:)` take it explicitly, with no default. `check(_ document:)` fails closed for a recipe document under any other version. Under v8 the `amount_method.is_estimate` OR moves after the known-amount guard. Without this a stored v7 file would fail Drive reconcile |
| Health Daily JSON envelope (`docs/daily-export-contract.md`) | Carries no food and no `summary_version`; rejects food at every admitted version | Unchanged. Its test-only schema 4 projection's `summaryVersionID` is a ledger identifier, not this version |
| Canonical food archive, ledger records, stores | Store no summary or summary version | Unchanged. Nothing persisted changes |
| Goldens | `food-daily-v1/` frozen (v4, v5, v6); `food-daily-v2/`, `food-daily-v3/`, `food-daily-v8/` and `confirm-enrichment-v1/daily-export-schema7-mixed-day.json` are the builder's output byte for byte | Section 4.4 |
| Doc comments | Name v6, or the content-based choice of v6 or v7, in `FoodIntakeSummary`, `FoodDailyExportShape`, `FoodDailyExportRecipeParity`, `FoodDailyExport`, `DailyFoodDriveExport`, `FoodLogPeriodSummary`, `FoodLedgerCompositionRoot`, `FoodHomeCards`, `FoodIntakeProjection`, `FoodLogDayContent` and `FoodLogHealthSectionTests` | Comment-only edits |
| `.github/scripts/ci_changes.py` `CODE_READ_DOCS` | Lists the food daily export contracts | Adds this document, which code now cites |
| Developer-only spikes (`Tools/NutritionEvaluationSpike`) | Print summary flags | Output follows v8; no contract |

### 4.2 Export schema version

Under the versioning rule of [food daily export contract v1](food-daily-export-contract-v1.md) (24 October 2026, #304), `summary_version` changes whenever day-total semantics change and `food_daily_schema_version` changes only when the file shape changes (keys, value forms, byte form). v8 changes no key, value form or byte form: the summary rows and recipe values keep their fields, and only a boolean's value and the version string differ. So **no schema number changes**. Each schema keeps its own shape rule and the writer's schema selection (2, 3, 5, 7 or 8 by content) is unchanged; each schema the app still writes admits v8 next to the version it was written with before. This follows the #307 precedent (v5 to v6 under schema 1).

A build from before this change rejects a v8 file during reconcile or recovery (`summaryVersionNotAccepted`), so it fails closed rather than overwriting it, as for every earlier summary bump.

### 4.3 Responsibilities, dependency direction and invariants

- The rule stays in pure domain code (`FoodIntakeSummary`). The parity rule stays in pure application code over export DTOs, selected by a version string; no new port, type or dependency. The boundary check is unchanged.
- Invariants kept: unknown is never zero; empty is not zero; bounds stay bounds; known amounts, incomplete counts and contributor lists are unchanged; plain water rule unchanged; HealthKit untouched (read-only, no new query); no egress change; no record, archive or export field added; stored files decode and re-encode unchanged.
- Extension axis: the next summary rule change is again a new version string plus one entry per schema in the accepted map and, if recipe values depend on it, one branch in the parity rule.

### 4.4 Goldens and fixtures

Following the #307 precedent (`-summary-v5.json` files frozen next to the re-recorded current files):

- `food-daily-v1/` stays frozen and untouched, including the v6 schema 1 file the issue cites.
- Every builder golden whose bytes change under v8 is first copied, unchanged, to a frozen sibling named `<name>-summary-v6.json` (schemas 2, 3 and 7) or `<name>-summary-v7.json` (schema 8), then re-recorded with the recorder each folder already has. Frozen files are read, never written: tests hold each to decode, re-encode byte for byte, the shape rule, the Drive identity policy and (schema 8) the recipe parity check under the v7 rule.
- Frozen copies, named explicitly in `FoodIntakeSummaryV8ExportContractTests.frozen`: all six schema 2 goldens (`empty-day`, `every-code-day`, `mixed-day`, `plain-water-only`, `typical-weight-day`, `whole-milk-day`, each `-summary-v6.json`; four of them change flags, and the four hand-built ones back the check against the v1 goldens), `food-daily-v3/food-daily-estimates-day-summary-v6.json`, `food-daily-v8/food-daily-unknown-nutrient-summary-v7.json` and `food-daily-v8/food-daily-whole-batch-summary-v7.json` (pin the v7 parity rule) and `confirm-enrichment-v1/daily-export-schema7-mixed-day-summary-v6.json`. The other five schema 8 goldens change only the version string and are re-recorded without a copy. Schema 5 has no golden; its admission of v6 and v8 is pinned through the map. The folder counts in the app's Drive tests (v2: 12, v8: 9) and the "every fixture" enumeration (which adds the frozen schema 7 copy) are updated, and the folder READMEs say which files are frozen.
- New synthetic pure tests pin R1 to R4 and the mixed cases (section 5).

### 4.5 Contract tests

1. `none_known` never includes estimates: an estimated-amount entry whose value for a key is unknown, bounded, absent or unscalable leaves that total unflagged.
2. Partial totals: an estimated-amount entry with an unknown value plus an exact entry with a known value gives a `partial`, unflagged total; an estimated-amount entry with a known value plus an exact entry with an unknown value gives a `partial`, flagged total.
3. Complete totals: identical to the v6 rule for a mix of estimated and exact entries, calculated and augmented values.
4. Recipes: a component with an estimated amount and an unknown value does not flag the recipe's part; one with a known value does; a recipe's part with nothing known never flags the day total.
5. Overflow never includes estimates.
6. `summaryVersion` is v8 with and without a recipe entry.
7. Shape rule: schemas 2, 3, 5 and 7 admit v6 and v8, schema 8 admits v7 and v8, schema 1 still rejects v8; a v8 file with `includes_estimates: true` on a `none_known` or `unavailable` row is rejected, on a `known_minimum` or `complete` row admitted; a v6 or v7 file with that row (the issue's example) is still admitted; a copy of the earlier admission map rejects a v8 file (a documentary pin that downgrade fails closed: an older build's real validator is not in this repository to run).
8. Recipe parity: a frozen v7 file passes under the v7 rule; a v8 file passes under R3; the v8 file with a v7-style flag fails.
9. Every frozen golden decodes, re-encodes byte for byte and passes the shape rule and the Drive policy; every re-recorded golden equals the builder's output.

10. The v8 consequence as a property over every combination of up to three synthetic entries, with and without a recipe: `includesEstimates` implies `knownAmount != nil`.
11. A recipe row's Food Log label keeps its meaning: the row ORs its components' quantity methods, so a component's estimated amount labels the row even if none of its values is known. This is defensive: recipes refuse an amount estimated by eye, and a typical weight is offered only for catalogue foods with known values, so no save route reaches it today and it is not separately tested; the existing recipe label tests still pass.

### 4.6 Amended documents

Each amendment is dated 5 December 2026, points here and says that v6 and v7 keep their published meaning:

- [food daily export contract v1](food-daily-export-contract-v1.md): the `summary_version` row and the versioning rule's list of published versions.
- [food daily export contract v2](food-daily-export-contract-v2.md): a dated amendment at the top (it supersedes, for new files, the recipe amendment's "schema 8 admits only v7, every other document is written with v6") and the section 5 table.
- [recipes v1](recipes-v1-contract.md): section 5 (v7 selected by content) and section 7 (value mapping and parity estimate flag). Its line that a recipe entry includes estimates when any component does still holds for the entry label through the row's OR; per-key `recipe_sum` flags follow R3.
- [health food and water v1](health-food-and-water-v1.md): no row changes, with the reason.
- [app reference](app-reference.md): "Includes estimates" is never shown on "Unknown".
- The docs index and the `food-daily-v2` and `food-daily-v8` fixture READMEs.

### 4.7 Architecture gate review

Run on the draft of this document before any code (read-only `architecture-gate` role): **PASS WITH CHANGES**, nothing blocking. It agreed with the v8 name, writing v8 for every summary, keeping every schema number and the accepted map. Its findings are folded in above: the state token is `known_minimum`, not `partial` (1); the amended documents are listed (2, section 4.6); the parity rule's API is explicit and fails closed (3); `recipeVersion` is removed and the test pins are repointed (4); the frozen files, counts and READMEs are named (5); the new shape error's writer mapping is stated (6); the doc comments and `CODE_READ_DOCS` are listed (7, 8); the Confirm amount label is checked (9). Its additional tests are 4.5 tests 2, 5, 7, 8 and 10; its recipe row label test is covered by the reasoning in test 11.

### 4.8 Reviews at the committed head

At 017383eb: the blind `invariant-reviewer` returned PASS with two findings, both folded (frozen copies for the schema 3 golden and a second v7 recipe day; the schema 8 README now says "schema 8" where it meant the file version). It also noted that the recipe row's OR labels a component's estimated amount even when the component's amount does not scale, which v7 did not flag: this labels more, never less, and no save route reaches it. A Codex (`gpt-6-astra`) defect review found no production defect and one test gap, folded: the frozen v7 file passes both rules, so a test now builds a valid v7 file whose recipe value differs under v8 and checks it passes only as v7.

## 5. Out of scope

Entry-level estimate fields (`amount_method.is_estimate`), entry labels in the Food Log, the Health period rule (`health_food_log_period_v1`), the health Daily JSON envelope and any new field.
