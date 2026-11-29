# Recipes v1 phase 4: food daily export version 8, Copy all and Developer tools (#572)

Status: **implemented, 29 November 2026 (PR to be opened); gate PASS WITH CHANGES, findings G1 to G11 folded.** Contract: [recipes-v1-contract.md](recipes-v1-contract.md) (revision 5 with this phase, decisions D1 to D14). This page is the phase 4 architecture gate and its rework prediction; the contract stays the single source of the rules. Earlier phases: [phase 1](recipes-v1-phase-1.md), [phase 2](recipes-v1-phase-2.md), [phase 3](recipes-v1-phase-3.md).

Code citations are to `main` at `65fba439`, before the change.

## Scope

In scope (contract sections 5, 6.3 and 7, and the phase 3 page's "Open for phase 4"):

- **Food daily export version 8 (section 7).** A day holding a recipe entry is exported as `food_daily_schema_version` 8 with `summary_version` `food-intake-summary-v7`, instead of being refused (`FoodDailyExport.swift:599-603`). Every other day is written byte for byte as today.
- **Developer tools (6.3).** The food daily export section (`DeveloperToolsSettingsView.swift:104-142`, fields from `DailyExportPhase.swift`) shows, for a prepared recipe day, the number of recipe entries and the result of the parity check; "View exact JSON" already shows every ID, share and scaled value the contract lists.
- **Copy all (6.3), by contract amendment.** Copy all copies the Health screen's sections, and the Food and water section holds period facts only (`ReportDocument+FoodLog.swift:15-52`): no individual entries, so there is no place for a recipe line. The owner decided on 29 November 2026 to amend the contract: Copy all counts a recipe once in its period facts (as it has since phase 3) and lists no entry or ingredient lines. Phase 4 adds the test that pins it.
- **Contract revision 5.** Section 5 states D14's effect on `food-intake-summary-v7` (blocker 1 from phase 3); section 6.3's Copy all row follows the owner decision above; section 7 names the recipe entry fields the example leaves open (design point 3).
- **Release builds (phase 3 blocker 2).** Every recipe route and the recipe entry route leave the `#if DEBUG` release switch (`AppRoute.swift:35-39, 80-84, 113-125`, `AppShellView.swift:276-295`, `FoodLogView.swift:90-93, 255-257`, `RecipesFlow.swift:1`, `FoodLedgerCompositionRoot.swift:1008-1013, 1548-1550, 2399`), so a recipe row in a Release build opens the recipe entry, not the single-food route's failed state.
- **Phase 3 Low carry-overs** (phase 3 page, "Open for phase 4"): Also update on the recovered path while blocked, Log tappable on a blocked screen after a failure that stored nothing, the blocked-screen presentation test gap, and Add ingredient not dimmed after Log.

Not in scope: anything that leaves the repository. No TestFlight upload or device install (release gate); the contract's "device check through Developer tools" is the owner's, after a build they choose to install. Recipe chips (D10), weighed portions (D4), nesting (D5).

## Design

1. **The snapshot carries recipes.** `FoodDailyExportRequest` gains `recipes: RecipeMutation` (default empty, so every existing caller and test is unchanged), passed to `FoodIntakeProjection(records:reportingDate:recipes:)` (`FoodIntakeProjection.swift:79`). The app's `DailyFoodLedgerSnapshotReading.dailyFoodExportSnapshot()` (`DailyFoodDriveExport.swift:94-96`, implemented at `FoodLedgerCompositionRoot.swift:855` as `store.archiveState().records`) returns the archive state's records and recipes together as a small application type `FoodDailyExportSnapshot` (records, recipes), read once. The `holdsMixtureEntry` guard and the function (no other caller) are removed; a mixture with no recipe binding still fails as `unsupportedMixture` inside the projection (`FoodIntakeProjection.swift:153-159`), so the existing blocked message stays for that case. **Removed recipes (G6):** a day whose only recipe entry was removed, which was blocked before, is now exported like any day whose entries were all removed (schema 2, v6, no entry); it still needs the recipe version in the snapshot, or it fails `missingReference` (`FoodIntakeProjection.swift:101, 160`).
2. **Schema choice by content, recipe first.** In the builder (`FoodDailyExport.swift:626-641`) a document with any entry holding a `recipe` object is schema 8 (`FoodDailyExportDocument.recipesSchemaVersion = 8`), checked before 7, 5 and 3. `summary_version` becomes `projection.summary.summaryVersion` (`FoodIntakeSummary.swift:102, 112`), which is v6 exactly when no recipe entry is present, so non-recipe days keep their bytes.
3. **Recipe entry fields.** A recipe entry is an ordinary `FoodDailyExportEntry` plus an optional `recipe` member, encoded and decoded with `encodeIfPresent` / `decodeIfPresent` in the hand-written coder (`FoodDailyExport.swift:143-172`, G9), so no existing file's bytes change and a `"recipe": null` fails the identity policy's re-encode. Built by a new `FoodDailyExportRecipeEntry` builder (new file) from the projection's recipe row (`FoodIntakeRecipeRow`, `FoodIntakeProjection.swift:41-47`):
   - `log_item_id`, `head_version_id`, `occurred_at` and `versions` as for any entry (the mixture's lineage);
   - `display_name` the recipe version's name; `item_class` `recipe_entry` (a new export-only token, schema 8 only; distinct from the existing origin `recipe`, `FoodDailyExport.swift:546`);
   - `quantity`: `{amount: 1, unit: "recipe_batch"}` for a whole batch, `{amount: <servings eaten>, unit: "recipe_serving"}` for servings, `weight_basis` `unknown`, and `amount_method` `{code: "direct", is_estimate: false, entered: null, source: null}`; neither unit converts;
   - `basis` `{kind: "recipe_share", name: null, portion: null}` (export-only token, schema 8 only) and `scale_factor` the share;
   - `nutrients`: the recipe row's totals, one value per catalogue key in catalogue order, origin `recipe_sum`, no provenance, `calculated` null. The summary's interval rule (`FoodIntakeSummary.swift:160-185`, G2) counts only measured and augmented values; bounded, unknown and unscalable values are incomplete, and a total's `includesEstimates` covers augmented values, calculated values and estimated quantities. So: complete and no estimate is `measured`; complete with an estimate is `estimated`; incomplete with a known part is `bounded` with `lower` the known amount (closed), no upper, and `estimated` the estimate flag (a known minimum); nothing known is `unknown` with reason `no_compatible_source`; an overflowed total is `unknown` with reason `missing_conversion`, as an overflowing single value already is (`FoodDailyExport.swift:895`);
   - `recipe`: `recipe_id`, `recipe_version_id`, `recipe_version_ordinal`, `portion` (`basis`, `servings_eaten`, `yield_servings`, `share`, explicit nulls for whole batch), and a non-empty `ingredients` list in binding order, each with `component_log_item_version_id`, `display_name`, `item_class`, `plain_water` (the projection's `isPlainWater` for the component, G3), `batch_quantity` (the component's quantity with its `amount_method`, from the same `amountMethod` the ordinary entry uses, `FoodDailyExport.swift:723-769`), `basis` and `scale_factor` (the component's own basis and batch scale, null when unscalable, G3), `eaten_quantity` (amount × share, same unit, no method), `changed_from_recipe` (`RecipeLogComponent.changedFromRecipe`) and `nutrients` (the component's values through the same `value()` path, with scale = batch scale × share, so provenance, estimate tokens and capture checks are identical to an ordinary entry's).
4. **Summary contributors.** `log_item_version_ids` lists the mixture head for a recipe and never a component. The contributor filter at `FoodDailyExport.swift:611` changes from `!row.isPlainWater` to `row.countsAsFoodItem` (identical for every non-recipe row, `FoodIntakeSummary.swift:44-45`), so a water-only recipe contributes to `water` only, as plain water does.
5. **Notes.** Schema 8 notes are the current notes plus `recipe_ingredients`: "Recipe ingredients are parts of their recipe entry. Their values are already in the entry and in summary; do not add them again." The OpenRouter sentence is present exactly when any value in the document, ingredients included, is an OpenRouter estimate, so schema 8 has the two notes forms section 7 names.
6. **Shape rule for schema 8** (`FoodDailyExportShape.swift`, G4):
   - `acceptedSummaryVersions` gains `8: [v7]`; no other schema admits v7, and schema 8 admits no other summary version.
   - `values(entry)` and `provenance(entry)` recurse into `recipe.ingredients[].nutrients` (and conflict candidates). For schemas 1 to 7 this changes nothing, because they reject a `recipe` member first; every existing fixture is re-run against the rule and the identity policy.
   - Schema 8 requires at least one recipe entry and the recipe sentence; admits approved, photo and OpenRouter estimates (source types as schema 7) without requiring any; requires the OpenRouter sentence exactly when an OpenRouter value is present; checks every entry's and every ingredient's `amount_method` against the closed table; and `case 8` joins the presence switch (`FoodDailyExportShape.swift:228-243`).
   - On a recipe entry: `item_class` `recipe_entry`, basis `recipe_share`, `recipe_batch` exactly for a whole batch with amount 1 and null servings, `recipe_serving` exactly for servings with amount equal to `servings_eaten`, share equal to `servings_eaten / yield_servings` (1 for a whole batch), `scale_factor` equal to share, each `eaten_quantity` equal to batch amount × share in the batch unit, a non-empty ingredient list, and **every** own value with origin `recipe_sum`, no provenance and no conflict. Off a recipe entry, none of those tokens and no `recipe_sum` anywhere (ingredients included).
   - Below 8: a `recipe` member, the `recipe_ingredients` note, `recipe_sum`, `recipe_entry`, `recipe_share`, `recipe_batch` and `recipe_serving` are rejected. The existing origin `recipe` stays admitted everywhere it is today.
   - The identity policy (`DailyFoodDriveExport.swift:31-37`) also checks ingredient nutrient key order, and runs the parity check on a schema 8 file, so a Drive file that fails parity is not reconciled as ours.
7. **Parity check, one function, from the file alone (G1, G2, G3).** A pure `FoodDailyExportRecipeParity.check(_ entry:)` (application, new file) recomputes each recipe entry value from its ingredients under the summary's rule, using only exported fields. For each key and ingredient: when the recipe counts as a food item (some ingredient has `plain_water` false), a plain water ingredient's measured or estimated non-water value is skipped (`FoodIntakeSummary.swift:165`); when no ingredient counts (D14), nothing is skipped, the single-entry rule of `FoodIntakeProjection.swift:191-192`. A null `scale_factor` or a bounded or unknown value is incomplete; the estimate flag is set by `amount_method.is_estimate` on any scalable ingredient (`FoodIntakeSummary.swift:171`), by any `estimated` value and by any `calculated` value; measured and estimated amounts are summed. The expected value then follows point 3's mapping, and parity compares state, amount or lower bound (relative tolerance 1e-9), `estimated` and reason. The builder runs it and fails closed on a mismatch; the parity test, the goldens, the identity policy and Developer tools call the same function.
8. **Errors (G10).** A parity mismatch or a schema 8 shape failure maps to a new `FoodDailyExportError.recipeTotalsMismatch`, blocked in the app as "A recipe on this day could not be totalled for the file, so no food file was prepared." rather than the amount message.
9. **Developer tools.** `FoodDailyExportDeveloperFields` (`DailyExportPhase.swift`) adds "Recipe entries" (count) and "Recipe parity" ("Matches" or "Does not match") for a prepared schema 8 document. Nothing new is sent.
10. **Release switch lifted (G7, G8).** The recipe `#if DEBUG` guards are removed: `AppRoute.swift:35-39, 80-84, 113-125`, `AppShellView.swift:276-295`, `FoodLogView.swift:90-93, 255-257`, `RecipesFlow.swift:1-262`, `FoodLedgerCompositionRoot.swift:1008-1015, 1548-1550, 2399` onwards. `RecipesReleaseSwitch` is removed with its call sites. Comments that still say "until phase 4" (`FoodLogView.swift:15, 253`, `FoodLedgerCompositionRoot.swift:1051`, and any `G21` mention) are updated. Tests that assert Debug-only recipes (`RecipesRouteTests.swift:98-106`, `AppNavigationTests.swift:42`, `FoodLogAppTests.swift:55`) change to assert recipes in every build. Unrelated Debug seams in the same files stay.
11. **Egress (G11).** No new destination, scope or data category: the food file already carries log entry names, quantities and nutrient values. `privacy-and-egress.md`'s Google Drive row gains one clause, for accuracy and not as a widening: in schema 8, written only for a day holding a recipe entry, each recipe entry carries the recipe's name and identifiers, its portion and each ingredient's name, quantity and values. (The row's missing schema 7 mention is a pre-existing gap, noted, not fixed here.)
12. **Phase 3 Low carry-overs.** In `RecipeLogSession` and `RecipeLogView`: the recovered path writes Also update only when the screen holds no block at the time of the recheck; Log is disabled while any line blocks, including after a failure that stored nothing; the presentation test covers a stored earlier attempt on a blocked screen; Add ingredient is disabled and dimmed after Log.

## Contract revision 5 (text to land with this phase)

- **Section 5, new bullet after the v7 bullet:** "A recipe whose components are all plain water is not a food item (D14): in v7 it adds nothing to the food item count and nothing to any nutrient total other than `water`, as a plain water entry does; its own entry values are its components' values by the single-entry rule; its water never adds to the plain water total (D11)."
- **Section 5, the v7 bullet (G5):** "the shape checks for schemas 2, 3, 5 and 7 stay as they are" becomes "the shape checks for schemas 2, 3, 5 and 7 admit exactly the files they admit today, and reject every recipe token".
- **Section 6.3, Copy all row:** "Health food section and Copy all: counted once in the period facts (days logged, energy and fibre). Copy all copies the Health screen and lists no entry or ingredient lines (owner decision, 29 November 2026)." Section 9.4's "labelled in the food log, Home and Copy all" becomes "labelled in the food log and Home, and counted in Copy all's estimate flags" (G5).
- **Section 7:** the entry fields of design point 3 (including ingredient `plain_water`, `basis` and `scale_factor`), the value mapping and its estimate meaning, "origin `recipe_sum` with no provenance" in place of "provenance `recipe_sum`", `nutrients` written as the usual array (the example's object form is shorthand), the notes sentence of point 5 and the parity rule of point 7.

## Contract tests (written first)

From contract section 9.4, export and the added list, with the gate's additions:

- Golden files (new, `docs/fixtures/food-daily-v8/`): whole batch; servings (1 of 3); a changed line; an unknown nutrient in one ingredient (entry `bounded`, known minimum); an approved estimate ingredient; a recipe day that also holds an OpenRouter estimate (second notes form); a water-only recipe (D14, single-entry rule).
- Parity: holds on every golden; a bounded ingredient value with a lower end makes the entry `bounded` with lower the exact sum only; a mixed recipe with a plain water ingredient leaves the water's zeros out of the entry while the ingredient shows them; an estimated quantity with an unknown value still marks the entry estimated; an unscalable ingredient is `unknown` `missing_conversion` and the entry incomplete; overflow gives an `unknown` entry value and an `unavailable` summary; a hand-altered value fails it, and the builder refuses such a document with `recipeTotalsMismatch`.
- A day without recipes is byte-identical to today's writer and reports v6; every existing fixture in `docs/fixtures` still passes the shape rule and the identity policy.
- Shape: schema 8 rejects an ingredient token it does not admit, a missing recipe sentence, a stray OpenRouter sentence, a unit or portion mismatch, `scale_factor` not equal to share, a wrong `eaten_quantity`, empty ingredients, a recipe-entry value without `recipe_sum` or with provenance, and summary v6; schemas 2, 3, 5 and 7 reject a `recipe` member and v7; schema 7 still accepts a non-recipe entry whose origin is `recipe`.
- Identity policy: accepts a schema 8 file and re-encodes it byte for byte; rejects wrong ingredient key order, a parity failure and `"recipe": null` on schema 7.
- Summary: `log_item_version_ids` names the mixture, never a component; the recipe counts once; a water-only recipe contributes to `water` only.
- A mixture without a binding still blocks the day as `unsupportedMixture`; a day whose only recipe was removed exports as schema 2 / v6, and fails `missingReference` without its recipe version.
- App: export preparation for a recipe day is prepared, not blocked; Developer tools fields for a recipe day, including "Does not match" on a hand-altered document; Copy all for a period holding a recipe counts it once and lists no ingredients; the updated release-switch tests; `rg` finds no recipe `#if DEBUG`, `G21` or "until phase 4" left; and a Release-configuration build compiles.

## Implementation notes

Where the implementation departs from, or settles, the design above:

- **Basis without nulls.** A recipe entry's basis is written `{"kind": "recipe_share"}`, without `name` and `portion` nulls, because the existing basis encoder leaves absent values out; the shape rule compares the decoded basis. The portion's `servings_eaten` and `yield_servings` and an ingredient's `scale_factor` are explicit nulls, as point 3 says.
- **Overflow in parity.** An entry value `unknown` with reason `missing_conversion` is expected only when the sum recomputed from the file is not finite. A single ingredient value that overflows when scaled is exported as `unknown` `missing_conversion`, which the file cannot tell from a stored unknown, so such a day produces no file (`recipeTotalsMismatch`). A hand edit of an entry value to that state fails parity.
- **Error mapping.** Only the schema 8 recipe shape errors (`unexpectedRecipe`, `missingRecipe`, `invalidRecipe`) and a parity mismatch map to `recipeTotalsMismatch`. An amount or estimate failure in a schema 8 file keeps its existing error, so its blocked message stays accurate.
- **`recipeTotalsMismatch` in practice.** From stored data it is reachable only through the single-value overflow above; otherwise only an altered document fails parity, which the Drive identity policy then refuses to reconcile.
- **Internal prepare seam.** `DailyFoodExportService.prepare(reportDate:timeZone:dataAsOf:exportedAt:)` is internal; the envelope path calls it, and tests call it with a fixed date, zone and instants.
- **Held update while blocked.** Point 12's recovered path returns `RecipeUpdate.heldWhileBlocked` when the stored attempt asked for Also update, the toggle is still on, and the screen or the service's own review shows a block: nothing is written, the screen says so, and the update is offered from the logged lines.

Fold round 1 (review findings, 29 November 2026):

- Parity skips a plain water ingredient's known non-water values in a food-item recipe even when its amount does not scale (read from the file as `unknown` `missing_conversion`), as the summary decides from the stored value; such a day now exports.
- The overflow rule above replaces an earlier, looser one that admitted an overflowed entry value whenever an ingredient value was unknown for want of a conversion.
- Parity also compares the unit (the key's canonical unit when an amount or bound is stated) and, for a bound, a closed lower end and no upper end.
- The shape rule pins a recipe entry's `weight_basis` (`unknown`) and `amount_method` (`direct`, not an estimate, `entered` and `source` null).
- A log-path test covers a stored attempt recovered while the service's review blocks (`heldWhileBlocked`).
- The recipe-mode Confirm line no longer shows the earlier amount or its "Changed for this log" mark while the amount field is empty or not a number; it says "No amount entered" and shows the line's block.
- The pasted-list line already in the recipe reads "In the recipe. Not added again from this list."

## Rework prediction

Settled core files (FoodLedgerDomain and FoodLedgerApplication) expected to change: `FoodDailyExport.swift` (request field, schema choice, contributor filter, guard removal, notes) and `FoodDailyExportShape.swift` (schema 8, recursion). Expected to change but not settled: `FoodIntakeProjection.swift` (only if `holdsMixtureEntry` is deleted; it has no other caller) and `RecipeLogSession.swift` (carry-overs). Expected new core files: `FoodDailyExportRecipe.swift` (DTOs, entry builder) and `FoodDailyExportRecipeParity.swift`. Listed to check, expected unchanged: `FoodIntakeSummary.swift`, `PlainWaterReference.swift`, `Recipes.swift` (application and domain), `CanonicalFoodArchive.swift`.

Expected shape: mostly additive inside the export builder, as contract 13.2 predicts, with the schema 8 rules in the shape file as the main edit to existing code.

## Gate record

Architecture gate, 29 November 2026, blind, on the first draft of this page at `65fba439`: **PASS WITH CHANGES**, folded above before any code.

| Finding | Severity | Resolution |
|---|---|---|
| G1 a water-only recipe fails its own parity check | High | Single-entry rule when no ingredient counts as a food item (point 7, revision 5 section 5) |
| G2 parity summed bounded lower ends; the summary does not | High | Measured and estimated amounts only; bounded is incomplete (points 3, 7) |
| G3 parity not recomputable from the file | Medium | Ingredient `plain_water`, `basis`, `scale_factor`; estimate flag from `is_estimate`, `estimated`, `calculated` (points 3, 7) |
| G4 schema 8 shape rule incomplete | Medium | Full rule list, distinct tokens from origin `recipe`, `case 8`, identity policy extended (point 6) |
| G5 three contract sentences missed | Medium | Revision 5 text |
| G6 removed-recipe days change behaviour silently | Medium | Stated and tested (point 1) |
| G7 citation drift | Low | Corrected (points 1, 10) |
| G8 release-switch tests | Low | Listed (point 10) |
| G9 entry coder and estimate meaning | Low | Points 3, revision 5 section 7 |
| G10 error mapping | Low | `recipeTotalsMismatch` (point 8) |
| G11 egress clause | Nit | Point 11 |

## Outcome

Core rework on `origin/main..5d29be53` (contract section 13.2):

| Measure | Value |
|---|---|
| Lines added in new files | 319 |
| Lines added in existing files | 240 |
| Lines removed from existing files | 64 (21 settled) |
| Settled files modified | 0 |
| Extension share | 57% |
| Rework ratio | 11% |

Predicted against actual: the four existing core files predicted to change (`FoodDailyExport.swift`, `FoodDailyExportShape.swift`, `FoodIntakeProjection.swift`, `RecipeLogSession.swift`) changed, the two predicted new files were added, the files listed to check needed no change, and no core file changed that was not predicted. The removed lines are mostly the builder's entry function split so ingredients share its value path, and the shape rule's presence switch. The ledger row is WHR-572-2026-11-29-P4.

## Open after phase 4

Low findings from the final defect review at `5d29be53`, none reachable from data the app writes today or all failing closed; carried as follow-ups:

- **Plain water skip in parity** (`FoodDailyExportRecipeParity.swift:52-53`): an unscalable plain water ingredient's `unknown` `missing_conversion` values are skipped. That matches the summary only because the plain water reference holds measured values and `unknown(not_declared)` alone (`PlainWaterReference.swift:56`); pin it with a test or a comment.
- **Multiplication order** (`FoodDailyExport.swift:768` against `FoodIntakeSummary.swift:180`): when amount × scale overflows but amount × (scale × share) does not, the domain marks the total overflowed while the file shows a finite value; parity refuses the day. Fails closed; add a test, or match the domain's order (check the goldens' bytes if so).
- **"No amount entered"** (`RecipeLogView.swift:500-512`) also shows for "0" or a negative amount; show it only for an empty field, and work the estimate label out from the current amount.
- **Block test depth** (`DailyFoodDriveExportTests.swift:400-406`): `recipeTotalsMismatch` is thrown by the reader, not by the builder; drive `prepare(reportDate:...)` with a snapshot the builder refuses.
- **`basis_origin` on ingredients** (`FoodDailyExportRecipe.swift:158-163`): an ingredient with a pasted-label basis choice does not carry `chosen_by_you`, which an ordinary entry does. Carry it in a later schema or record the omission in contract section 7.
- The Google Drive row of `privacy-and-egress.md` still does not name schema 7, a gap from before this phase.
- **Device check (owner):** export a recipe day and compare Developer tools ("Recipe entries", "Recipe parity", "View exact JSON") with the food log, once a build that includes this phase is installed. The simulator cannot prepare a food file without a Drive session.
- **Background export (#560) after the merge of P1:** a recipe day's food capture now reports `captured` where it reported `partial.food_unsupported_mixture` before this phase, so read the 7-day device run with that in mind. A capture test with a logged recipe and a test of the `partial.food_recipe_totals_mismatch` mapping are still to add, and `background-export-v1-p1.md` could note that new closed outcome values are additive within event version 1 (an older build drops a line it cannot decode).

## Follow-ups done, 29 November 2026

The list above as it stood at merge; this pull request (branch `fix/572-recipes-follow-ups`) settles it as follows.

- **Plain water skip:** the end-to-end test `testAnUnscalablePlainWaterLineInAMixedRecipeStillExports` stays, and its premise is now pinned by `testThePlainWaterReferenceStoresOnlyMeasuredOrNotDeclaredValues`, which fails if the reference ever stores another unknown reason or a bound; the parity comment names the test.
- **Multiplication order:** the builder now applies the share after the batch scale, `(amount × scale) × share`, as `FoodIntakeSummary.recipePart` does, so an amount that overflows when scaled is unknown in the file exactly when the summary sees the overflow. The goldens are unchanged byte for byte. `testABoundedValueThatOverflowsBeforeTheShareIsUnknownInTheFile` uses a bounded ingredient (so the day still exports) at half a batch whose scaled lower end overflows before the share: the file shows it as unknown, where the old order exported a finite bound. For an ordinary amount the two orders can differ in the last bit, so the bytes of a recipe day exported before this change may differ when it is exported again.
- **"No amount entered":** shown only for an empty field; "0", a negative number or text that is not a number shows "Amount not valid". The estimate label is hidden while the field holds no valid amount, as the mark already was, and returns with a valid amount (`testAnEstimateLabelIsHiddenWhileTheAmountIsNotValid`). This also hides it for a line whose source values are estimates whatever the amount; nothing can be logged and no value is shown meanwhile.
- **Block test depth:** not rewritten. The app tests have no recipe ledger fixture, and `prepare` reads the snapshot and builds the file inside one `do` block with one error mapping, so the reader-thrown test exercises the same path; the builder's own refusal is pinned in FoodLedgerKit by the overflow tests. The test now says so.
- **`basis_origin` on ingredients:** recorded as an omission in contract section 7 (no change to the file).
- **Egress row:** the Google Drive row now names schema 7.
- **Background export:** `testARecipeTotalsMismatchIsItsOwnFoodOutcome` pins the `partial.food_recipe_totals_mismatch` mapping, and `background-export-v1-p1.md` D16 notes that new closed outcome values are additive within event version 1. A capture test with a logged recipe still needs a recipe ledger fixture in the app tests and stays open.
- **Device check (owner):** still open, on TestFlight 0.3.0 (47) or later.
