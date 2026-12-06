# Recipes v1: contract and architecture gate

Status: **revision 5, 29 November 2026: the owner accepted the Copy all amendment; the other revision 5 text records settled decisions or comes from the phase 4 gate and was not separately accepted** ([#572](https://github.com/syamaner/WeeklyHealthReport/issues/572)). Revision 5 amends sections 5, 6.3, 7 and 9.4. The Copy all change in sections 6.3 and 9.4 is the owner's decision of 29 November 2026. The new section 5 bullet records the owner's decision D14 of 29 November 2026 as it applies to `food-intake-summary-v7`. The rewording of the existing section 5 v7 bullet's shape-check sentence comes from phase 4 gate finding G5. The section 7 field definitions, value mapping, notes sentence and parity rule come from the phase 4 architecture gate ([recipes-v1-phase-4.md](recipes-v1-phase-4.md)). Revision 4 was accepted on 29 November 2026. Revision 3 was accepted on 28 November 2026 and phases 0 and 1 are merged (PRs #573 and #574). Revision 4 amends sections 4.3 and 8 only, to say where an ingredient-mode Confirm writes its records (phase 2 gate, [recipes-v1-phase-2.md](recipes-v1-phase-2.md)), and adds D14. Owner decisions D1 to D14 are settled. Clarification of 29 November 2026 (phase 4 follow-ups, not a new revision): section 7 now states the order in which an ingredient's values are scaled (amount times batch scale, then times share, as the summary already computed) and records that ingredients carry no `basis_origin`; the builder was changed to that order, which can move the last bit of an exported ingredient value but changes no golden file. Gate reviews 1 and 2 are recorded in section 12, with the phase 2 and phase 4 gates summarised there.

## 1. Outcome

The owner wants to save recipes, for example a smoothie or a cooked dish, as a named list of ingredients with quantities, and then log one as often as they like. Each time they log it they can change any ingredient's quantity for that occasion. The food log, Health, Copy all, Developer tools and the food daily export show one recipe entry, and the export lists every ingredient with its quantity.

## 2. Settled owner decisions

| ID | Decision (28 November 2026) |
|---|---|
| D1 | A logged recipe is **one log entry** holding a frozen copy of its ingredient lines, not one separate log entry per ingredient. |
| D2 | The food daily export lists **each ingredient and its quantity** inside the recipe entry. Day totals count the recipe once. |
| D3 | At log time every ingredient quantity can be changed for that log. The saved recipe changes only through an explicit "Also update the recipe", which writes a new recipe version. |
| D4 | v1 portions are **whole batch** and **servings or fractions** of a declared yield. A weighed portion of a cooked total is a later version. |
| D5 | **No nested recipes** in v1. An ingredient is a single food source, never another recipe. |
| D6 (Q1) | A recipe line **pins its ingredient's own source records** (product version, resolution version, evidence and confirmation decisions written by an ingredient-mode Confirm), with no log item, so later catalogue or source edits never change the recipe. |
| D7 (Q2) | Recipes have **their own Recipes list**, reached from Add food and from Favourites, not mixed into the favourites list. |
| D8 (Q3) | v1 creates recipes **by hand** (search, barcode, saved foods) and **from a pasted list**. Creating from a logged day and AI pre-fill are later, AI pre-fill under its own egress approval. |
| D9 (Q4) | Portions **interpolate and extrapolate linearly**: any share greater than 0 is allowed, including more servings than the yield (for example 5 of a 4-serving batch gives share 1.25). A share above 1 is not blocked; Confirm shows a plain, non-blocking note that it is more than the recipe makes. |
| D10 (Q5) | Recipes are **not on Home's quick-add chips in v1**; chips come later. |
| D11 (Q6) | **Plain water may be an ingredient.** It counts towards the recipe's `water` nutrient but never towards the separate plain water total, because components will be excluded from `PlainWaterDayTotal` (section 4.2). |
| D12 (Q7) | Recipe days are written as **food daily export version 8**, only for a day holding a recipe entry; every other day is written exactly as today. |
| D13 (Q8) | A recipe **cannot be logged while any line has an unresolved blocking rule.** The rule shows on that line and Log stays disabled; fixing the line or removing it for this log is the way through, as on Confirm today. |
| D14 | (29 November 2026) A recipe made only of plain water is **not** a food item, as plain water logged on its own is not. Applied where logged recipes are counted (phase 3). |

## 3. What already exists

| Concept | Where | Relevance |
|---|---|---|
| Mixture composition | `LogComposition.mixture([LogItemVersionID])` in `FoodLedgerDomain/IdentityAndRecords.swift`; `log_item_component` table in `FoodLedgerGRDB/FoodLedgerMigrations.swift` | The ledger can already store a log item whose version references component log item versions. Nothing writes one today, and both stores check only that the referenced components exist. |
| Mixture semantics | [food-identity-nutrition-contract.md](food-identity-nutrition-contract.md) section 2 and its "Mixture with an unknown component" example: a mixture has no fabricated nutrient row; its nutrients are the interval-preserving sum of its components' scaled resolutions; an unknown component keeps that nutrient's contribution unknown, and the mixture and day expose the accounted subtotal with an unknown contribution flagged | Recipes v1 is the component contract this rule waits for. |
| Projection guard | `FoodIntakeProjection` throws `unsupportedMixture` for any non-product composition; the food log shows `.mixedMeal`; the food daily export blocks the day | v1 replaces the guard for recipe mixtures only. |
| Gaps found by the gate | `LogItemVersion` requires both resolution IDs and `log_item_version` stores them `NOT NULL`; `validateRemovalTransition` accepts removal only of a `.product`; confirmation retry expects exactly one log item version per operation; `QuantityUnit` is closed to g, mL and count | Sections 4.2, 4.3, 4.5 and 8 change each of these explicitly. |
| Favourites | [food-quick-add-contract-v1.md](food-quick-add-contract-v1.md): append-only `FavouriteEntry` / `FavouriteVersion`, binding to a saved log item version, restore through `favouriteInput` | The pattern recipe definitions follow (versioned, append-only, pinned source binding). |
| Shared Confirm | [food-confirmation-contract-v5.md](food-confirmation-contract-v5.md): one Log action, rules shown where they block saving | Every recipe log ends on Confirm. |
| List parser | `FoodListParser` ([food-list-import.md](food-list-import.md)) | Build a recipe from pasted lines. |
| Count conversion | [count-portion-estimate-v1.md](count-portion-estimate-v1.md), [count-conversion-method-v1.md](count-conversion-method-v1.md) | "1 banana" keeps its measured or estimated grams and its estimate label. |
| Food daily export | [food-daily-export-contract-v1.md](food-daily-export-contract-v1.md), [v2](food-daily-export-contract-v2.md); writer emits 2, 3, 5 or 7 by content; 4 and 6 reserved | Recipe entries need a new content-selected version. |
| Archive | `CanonicalFoodArchive.foodContractVersion = 13`; each new record kind raises the contract only when present | Recipe records need contract 14, written only when they exist. |

## 4. Concepts

### 4.1 Recipe definition (saved, versioned)

```
RecipeEntry        { recipeID, createdAt }
RecipeVersion      { recipeVersionID, recipeID, ordinal, supersedesRecipeVersionID?,
                     name, lines: [RecipeLine], yield: RecipeYield,
                     state (active | removed), createdAt }
RecipeLine         { lineID, position, ingredient: RecipeIngredientBinding,
                     amount: { value, unit }, countConversion? }
RecipeYield        = .none | .servings(PositiveQuantity)      // D4: no cooked weight in v1
```

- Append-only like favourites. Editing the recipe writes a new `RecipeVersion`; a log never changes when its recipe does.
- `lineID` is stable across versions, so "changed from the recipe" can be stated per line.
- An ingredient is one food source (D5), pinned to its own source records (D6).
- A recipe with zero lines cannot be saved. Line amounts are positive.

### 4.2 Logged recipe (one entry, D1)

A logged recipe is a log item whose version is `.mixture(componentIDs)`:

- Each component is a log item version with `.product` composition, holding the **batch amount** of that ingredient for this occasion (after any change at log time) and its own resolution, conversion and confirmation decisions, exactly as an ordinary saved food does today.
- **Mixture version fields.** Its two resolution IDs become optional in the domain (G1, option b):
  - required for `.product` and forbidden for `.mixture`;
  - a `.removed` version carries exactly its original's IDs, as `validateRemovalTransition` and `FoodLogManagementService` already require, so a mixture removal carries none.
  - Its `edibleQuantity` is the share as a `.count` (G2).
  - A weight declaration, quantity conversion or plate on a mixture is rejected.
  - Product payloads keep their exact bytes because absent optionals are not encoded.
  - The in-memory store's "both resolution versions exist" check applies only where the IDs are present.
- **Rules hold on decode.** `LogItemVersion` gains a validating `init(from:)` (same keys, same encoding) that applies these rules, so store reads, `validatePayloads` and archive import cannot admit a malformed product or mixture payload that the throwing initialiser would refuse.
- **Recipe log binding.** The recipe version, portion basis, servings eaten, yield servings and, per component, the recipe `lineID` and whether its amount differs from that line live in an immutable side record, `RecipeLogBinding`, keyed by the mixture version ID, with its own table, immutability triggers, in-memory support and archive member. `LogItemVersion` gains no recipe fields.
- **Closed component rules,** enforced identically by both stores and by one pure domain check:
  1. a component **log item** is created in the same mutation as the first mixture version that references it; a later **component version** (a changed amount in a correction) is written in the same mutation as the mixture version that references it;
  2. a component belongs to exactly one mixture log item and is never shared;
  3. a component is never `.mixture` (D5) or `.removed`;
  4. an existing ordinary entry can never become a component later, because that would silently change historical totals;
  5. component versions carry the same `occurredAt` and `reportingDate` as the mixture version that references them;
  6. within a mutation, components come before the mixture version, because both stores check component links in array order (an immediate foreign key in GRDB, a state lookup in memory).
- **Component items are never day entries.** One pure predicate, keyed by log item ID over every mixture version including superseded and removed ones, marks component items. It is applied in `FoodIntakeProjection`, `PlainWaterDayTotal`, recent foods and relog, favourites created from a saved entry, re-resolution, remove and restore, the food log list, Home's today-so-far and Copy all. A component is reachable only through its mixture.
- Correcting a logged recipe writes a new mixture version (and new component versions where amounts change). Removing it writes a mixture removal; restoring writes the mixture back. `validateRemovalTransition` and `FoodLogManagementService` are extended for `.mixture`, with tests; components stay excluded in every state.

### 4.3 Ledger operations

| Operation | Carries | Retry |
|---|---|---|
| `confirm_recipe_v1` | Components, then the mixture version, then its `RecipeLogBinding` | An identical retry returns the existing mixture log item, found as the mixture version in the stored mutation, never by the one-version rule ordinary confirmation retries use |
| `correct_recipe_v1` | New component versions where amounts change, the new mixture version and its binding | Same rule as `confirm_recipe_v1`, keyed on the new mixture version |
| `remove_log_item_v1` (existing) | A mixture removal or restore | Unchanged |
| `record_recipe_ingredients_v1` (revision 4) | The source records of the ingredients an ingredient-mode Confirm captured (evidence, assertions, products, product versions, resolutions, resolution versions, conversions, candidate decisions, source releases), merged at Save recipe with byte-equal duplicates dropped and stored records left out; never a log item, log item version, recipe log binding, library entry, plate, conflict or source installation | Mutation built once per Save attempt with a fixed operation ID and idempotency key; a stored operation is recovered, not rebuilt |
| Recipe definition save, revise and remove | `RecipeEntry` and `RecipeVersion` records, like favourite saves. Save recipe commits `record_recipe_ingredients_v1` first (when there is anything to write), then `save_recipe_v1` or `revise_recipe_v1` | Their own types, outside log confirmation. Revise and remove take an expected version and an idempotency key |

- **Registry rules apply per component.** `LedgerOperationRegistry.requireSupported` today allows weight declarations only for declared-quantity types, typed confirmation assertions only for `confirm_food_v3` and `v4`, and an estimate layer only for `confirm_food_v4` with exactly one cocoa assertion. A recipe mutation applies those same rules to each component and its own records, so a recipe with two weighed or estimate-layered ingredients is admitted under `confirm_recipe_v1` and `correct_recipe_v1` only, and every component still meets the rule that its single-food operation would.
- **Ingredient records (revision 4).** `record_recipe_ingredients_v1` groups its records by resolution version, then that resolution's product version, then the product version's assertions, and requires each group to pass the rules of one single-food confirmation type; nothing restricted may sit outside a group. A recipe line's `amount` is the entered quantity and equals its conversion's source quantity when it has one; count, volume, named serving and pasted-label serving conversions are admitted and a source-recipe serving is refused (D5). A failure between the two commits of Save recipe leaves unreferenced, append-only source records that no projection reads.
- **Carriers.** `RecipeLogBinding` travels as a new optional member of `LedgerMutation`, encoded only when present, so existing mutation bytes are unchanged. Recipe definitions travel as a typed `LedgerPayload` case outside `LedgerMutation`, as favourites do. `affectedIDs` includes both.

### 4.4 Reading a logged recipe

`aggregate` and `foodConfirmation(logItemID:)` read one product composition and throw for anything else. Several estimate-status paths call it with `try?` (in `FoodLogReadingService` and the composition root), so a recipe row would silently lose its estimate label. v1 adds a **recipe log reader port** returning the mixture, its components with their confirmations and the binding, and routes every `foodConfirmation` caller and every estimate-status path through one switch on composition. A recipe is labelled an estimate exactly when any component confirmation is, and the food log, Home and Copy all tests assert it.

### 4.5 Portion and share (D4)

| Basis | Entered | Share |
|---|---|---|
| `whole_batch` | nothing | 1 |
| `servings` | servings eaten, for example 1 or 0.5 | servings eaten / yield servings |

- `servings` needs a yield; a recipe with `.none` offers whole batch only.
- Servings eaten and yield servings are the stored values; the share is computed from them, and the domain checks that the stored share equals that quotient, so 1 of 3 servings is reproduced exactly rather than from a rounded decimal.
- Share must be greater than 0. Above 1 is allowed (D9): every component scales linearly by the share, bounds the same way, and Confirm shows a non-blocking note "More than this recipe makes". The export states the share, so a reader sees it is above 1. Arithmetic overflow fails closed as unknown, as it does today.
- No gram, mL or plate amount is accepted for the recipe as a whole in v1, and no cooked weight is inferred. This keeps the existing `recipeServingsRequired` idea: a servings basis never converts.

## 5. Nutrition rules (closed)

- Each component's nutrients are scaled from its batch amount exactly as `FoodIntakeLogRow.totals` scales an ordinary entry today, then multiplied by the share.
- The recipe value per nutrient is the interval-preserving sum of its components, exactly as the identity contract defines it: a component value that is unknown, unscalable or conflicting keeps that component's contribution unknown, and the recipe exposes the accounted subtotal flagged as having an unknown contribution (the same incomplete, known-minimum state day totals already use). It is never shown as a complete value and never as zero. This follows the existing rule; no amendment to the identity contract is needed.
- A recipe entry **includes estimates** when any component does (count portion guides, approved, label photo or OpenRouter estimates, generic composition estimates). The label is shown on the recipe line and on the affected component.
- **Amendment, 5 December 2026 ([food intake summary v8](food-intake-summary-v8.md), #344).** `food-intake-summary-v8` replaces v6 and v7 for every day the app writes: a component, and a recipe's part, marks a total as including estimates only when it adds a known amount. The bullet below keeps its meaning for the files written before it. The line above still holds for the entry label: a recipe row is labelled when any component's amount is estimated, as before, while per-key `recipe_sum` flags and the day totals follow v8.
- Day totals add the recipe entry once and never add its components separately. A day without a recipe is computed exactly as today and keeps `food-intake-summary-v6`. `food-intake-summary-v7` is v6 plus recipe entries, each contributing its component sum once at its share, with components never contributing on their own. The summary version becomes selected by content rather than one constant, and `acceptedSummaryVersions` gains `8: [v7]`. v7 is written **only** for a day holding a recipe entry, and only in the recipe export version (section 7), so no existing day's bytes change and the shape checks for schemas 2, 3, 5 and 7 admit exactly the files they admit today, and reject every recipe token. Every published summary version stays readable.
- A recipe whose components are all plain water is not a food item (D14): in v7 it adds nothing to the food item count and nothing to any nutrient total other than `water`, as a plain water entry does; its own entry values are its components' values by the single-entry rule; its water never adds to the plain water total (D11).
- Plain water as an ingredient (D11) adds to the recipe's `water` nutrient only; the plain water total ignores components.
- No medical classification, targets or interpretation of a recipe.

## 6. Journeys

### 6.1 Create or edit a recipe

In copy, "recipe" means the owner's saved recipe; the existing web recipe source keeps its "source recipe serving" wording so the two are never confused.

Recipes list (D7) → New recipe → name, optional yield ("Makes 4 servings") → add ingredients by:

1. **Search, barcode or saved foods.** The existing routes, ending on Confirm in **ingredient mode**: the same rules and blocking rows, with one action, "Add to recipe", instead of Log. Nothing is logged.
2. **Pasted list.** One ingredient per line through `FoodListParser`; each line is reviewed the way a food list import is, then confirmed in ingredient mode. Nothing is saved automatically.

Save recipe writes version 1. Edit writes a new version. Remove writes a removed version; earlier logs keep their frozen copy.

### 6.2 Log a recipe

Recipes list or Add food → pick a recipe → **Confirm in recipe mode**:

- Recipe name, the When row, portion (Whole batch, or Servings with a stepper when a yield exists).
- One row per ingredient with its amount, an editable amount field (D3), its estimate label where one applies, and a disclosure to the ingredient's own details and rules. A line with a blocking rule shows it on that line, and Log stays disabled until it is resolved.
- Remove an ingredient for this log, or Add ingredient (through ingredient mode).
- Changed lines are marked "Changed for this log".
- A toggle, **Also update the recipe**, saves the changed lines as a new recipe version. Off by default.
- One action: **Log**. Nothing logs on a tap from the list.

### 6.3 Where a logged recipe appears

| Surface | Shows |
|---|---|
| Food log and Home | One row: recipe name, portion ("1 of 4 servings" or "Whole batch"), energy and the estimate label. Tapping opens the entry with its ingredient lines. |
| Health food section and Copy all | Counted once in the period facts (days logged, energy and fibre). Copy all copies the Health screen and lists no entry or ingredient lines (owner decision, 29 November 2026). |
| Developer tools | Mixture and component version IDs, recipe version, share, each component's scaled values and the parity check (section 7). |

## 7. Food daily export (D2)

A new content-selected `food_daily_schema_version` **8** (D12) is written **only** for a day holding at least one recipe entry. Every other day is written byte for byte as today. It admits everything the current highest version admits, plus an optional `recipe` object on an entry:

```json
{
  "display_name": "Morning green smoothie",
  "item_class": "recipe_entry",
  "quantity": { "amount": 1, "unit": "recipe_batch", "weight_basis": "unknown",
                "amount_method": { "code": "direct", "is_estimate": false, "entered": null, "source": null } },
  "basis": { "kind": "recipe_share" },
  "scale_factor": 1,
  "nutrients": [ { "key": "energy_consumed", "state": "measured", "amount": 310, "unit": "kcal", "origin": "recipe_sum" } ],
  "recipe": {
    "recipe_id": "...",
    "recipe_version_id": "...",
    "recipe_version_ordinal": 3,
    "portion": { "basis": "whole_batch", "servings_eaten": null, "yield_servings": null, "share": 1 },
    "ingredients": [
      {
        "component_log_item_version_id": "...",
        "display_name": "Banana",
        "item_class": "food",
        "plain_water": false,
        "batch_quantity": { "amount": 240, "unit": "g", "weight_basis": "unknown", "amount_method": { "...": "..." } },
        "basis": { "kind": "per_100_g" },
        "scale_factor": 2.4,
        "eaten_quantity": { "amount": 240, "unit": "g" },
        "changed_from_recipe": true,
        "nutrients": [ { "...": "..." } ]
      }
    ]
  }
}
```

The entry also carries `log_item_id`, `head_version_id`, `occurred_at` and `versions` (the mixture's lineage) as any entry does. `nutrients` is the usual array in catalogue order, on the entry and on each ingredient.

- **Version precedence.** Schema 8 is checked first in the writer's content-based choice: a day with any recipe entry is written as 8, which admits everything 7 admits (and so 5 and 3) without requiring an OpenRouter value. Every other day keeps today's choice of 2, 3, 5 or 7. `notes` follow content as they do now, plus one constant sentence saying recipe ingredients are parts of their entry and are not added to the day again. Schema 8 therefore has two notes forms (with and without the OpenRouter sentence), and the shape check admits exactly those two.
- **Quantity.** For a whole batch, `quantity` is `{"amount": 1, "unit": "recipe_batch"}`. For servings it is `{"amount": <servings eaten>, "unit": "recipe_serving"}`, with the yield in `recipe.portion`. Neither unit converts to grams.
- **Closed token checks recurse.** The estimate-holding checks (approved, label photo, OpenRouter) and the shape check's provenance and value walk read `recipe.ingredients[].nutrients` as well as entry nutrients, so an ingredient cannot carry a token its schema does not admit.
- **Entry fields.** `display_name` is the recipe version's name; `item_class` is `recipe_entry` and `basis` is `{"kind": "recipe_share"}` (export-only tokens, schema 8 only, distinct from the existing origin `recipe`); `scale_factor` is the share; `quantity.weight_basis` is `unknown` and `amount_method` is `direct`, not an estimate, with `entered` and `source` null. `recipe.portion` states `basis`, `servings_eaten`, `yield_servings` (explicit nulls for a whole batch) and `share`.
- **Ingredient fields.** In binding order, each ingredient states its component log version, `display_name`, `item_class`, `plain_water`, `batch_quantity` with its `amount_method` (the same rule an ordinary entry uses), its own `basis` and batch `scale_factor` (null when the amount does not scale), `eaten_quantity`, `changed_from_recipe` and `nutrients`. An ingredient carries no `basis_origin`: unlike an ordinary entry, an ingredient whose source is a pasted label with a basis the person chose does not state `chosen_by_you` in schema 8. A later schema may add it (note of 29 November 2026, recording schema 8 as built; no change to the file).
- `nutrients` on the entry is the recipe total for the share eaten, one value per catalogue key with origin `recipe_sum` and no provenance; the provenance chains stay on each ingredient. Each ingredient's `nutrients` is its contribution at the share eaten (the stored amount times the batch scale, then times the share, in the summary's order), with the same value-state objects, provenance and estimate fields as an ordinary entry.
- **Value mapping.** Under the summary's interval rule only measured and estimated amounts are counted, and the estimate flag covers estimated values, calculated values and estimated quantities (under `food-intake-summary-v8`, #344, only those of ingredients that add a known amount to the value). A complete total with no estimate is `measured`; complete with an estimate, `estimated`; incomplete with a known part, `bounded` with `lower` the known amount (closed), no upper, and `estimated` the estimate flag (a known minimum); nothing known, `unknown` with reason `no_compatible_source`; an overflowed total, `unknown` with reason `missing_conversion`.
- **Notes.** Schema 8 notes are the current notes plus `recipe_ingredients`: "Recipe ingredients are parts of their recipe entry. Their values are already in the entry and in summary; do not add them again."
- **Parity.** One pure check recomputes every recipe entry value from its exported ingredients alone: when some ingredient has `plain_water` false, a plain water ingredient's measured or estimated value of a key other than `water` is skipped; when none does (D14), nothing is skipped. A null `scale_factor` or a bounded or unknown value is incomplete; the estimate flag is set by `amount_method.is_estimate` on any scalable ingredient, by any `estimated` value and by any `calculated` value (in a `food-intake-summary-v8` file, #344, `amount_method.is_estimate` counts only on an ingredient whose value for the key is measured or estimated; a v7 file keeps the rule as written, and a recipe file under any other summary version fails); measured and estimated amounts are summed. The expected value follows the value mapping, and the check compares state, amount or lower bound (relative tolerance 1e-9), `estimated` and reason. A plain water ingredient whose amount does not scale shows a stored known value as `unknown` `missing_conversion`, and that value is skipped too, as the summary skips it. An entry value is `unknown` `missing_conversion` only when the recomputed sum is not finite. An ingredient value that overflows when scaled shows as `unknown` `missing_conversion`, which parity cannot tell apart from one that does not scale: for an exact value the summary marks the total overflowed, parity fails and such a day produces no file; a bounded value is incomplete either way and the day exports. The check also compares the unit (the key's canonical unit when an amount or bound is stated) and, for a bound, a closed lower end and no upper end. The builder fails closed on a mismatch (`recipeTotalsMismatch`), and the Drive identity policy and Developer tools run the same check.
- `eaten_quantity` = `batch_quantity` × share, in the same unit; it is stated, not left for a reader to work out.
- `summary` counts the recipe entry once. `log_item_version_ids` lists the mixture head, not its components.
- A builder parity test checks that, per nutrient, the ingredient contributions combine to the entry value under the interval rule.
- The health Daily JSON envelope is unchanged and still rejects food at every admitted version.

## 8. Storage and compatibility

- Migration `v14_recipes` (schema identity `food-ledger-v14`, `user_version` 14):
  - new tables for `RecipeEntry`, `RecipeVersion` and `RecipeLogBinding`, with immutability triggers like favourites;
  - a rebuild of `log_item_version` with nullable resolution columns:
    - **Procedure:** create the new table, copy every row and its payload BLOB verbatim, drop the old table, then rename the new one. The old table is never renamed, because SQLite rewrites foreign keys that reference a renamed table.
    - **Foreign keys** referencing it stay valid: `log_item_component` (both columns), `favourite_version.log_item_version_id` and its own `supersedes_id`.
    - **Triggers** re-created: the lineage trigger and the immutable update and delete triggers.
    - **CHECK:** the table can see only `product_version_id`, not the composition, so it states exactly that a non-null `product_version_id` requires both resolution IDs, and that the two IDs are null together or present together. The domain rules in section 4.2 do the rest.
    - **Open policy:** the hard-coded `food-ledger-v13` check in the GRDB store's open policy moves to v14.
    - **Test:** a populated v13 store with favourites, removals and corrections migrates with unchanged payload bytes, intact triggers and a clean `foreign_key_check`;
  - matching in-memory store behaviour and the component rules in section 4.2.
- Recipe mixtures, recipe records and any `record_recipe_ingredients_v1` operation (revision 4: the contract choice reads operation types as well as records, so orphaned ingredient records still export as 14) raise the archive to **food contract 14**, written only when such records exist, so a store without recipes exports exactly the bytes it does today. Contract 12 stays retired.
  - `minimumContractVersion` checks the contract 14 rule first.
  - Decoding rejects an archive labelled below 14 that holds a mixture, a recipe record or a recipe log binding, like the existing rejections for contracts 11 and 13. Mixtures have been decodable since contract 1, so this narrows old decoding; it is safe because no version of the app has ever written a mixture. The existing tests that decode a mixture below contract 14 (`SharedStoreContractTests`, `FoodDailyExportContractTests`) are updated to match.
  - A new optional `recipes` member is left out when empty, and an empty member is non-canonical and rejected, as for favourites.
- Historical records, archives and exports decode and re-encode unchanged.
- No new egress. HealthKit stays read-only. No change to the reviewed web gate, providers or the food confirmation rules for each ingredient.

## 9. Architecture gate

### 9.1 Responsibilities and dependency direction

| Layer | Owns |
|---|---|
| Domain | `RecipeEntry`, `RecipeVersion`, `RecipeLine`, `RecipeYield`, portion and share types, with strict decoding; the share rule; the component-exclusion rule as a pure function over log item versions and component links |
| Application | `RecipeService` (save, revise, remove); recipe-mode and ingredient-mode inputs to `FoodConfirmationState`; a recipe save that writes component versions and the mixture version in one ledger mutation; `FoodIntakeProjection` support for recipe mixtures; `food-intake-summary-v7`; the export builder's `recipe` object; archive contract 14 |
| Infrastructure | Migration, recipe tables, store parity in GRDB and in memory |
| Presentation | Recipes list, recipe editor, Confirm recipe and ingredient modes, food log and Health rows; copy only, no rules |
| Composition root | Routes and wiring |

Presentation → Application → Domain; GRDB → application ports → Domain. Views never compute shares, totals or estimate status. No new package target unless the gate review asks for one; the boundary script covers new files.

### 9.2 Invariants

One save path for Confirm in every mode; nothing logs on a tap; recipe edits never touch logs; components are never counted twice; unknown stays unknown through the sum and the share; estimates stay labelled at line and recipe level; historical bytes unchanged.

### 9.3 Extension axes

Portion basis (weighed portion later), ingredient creation routes (from a logged day, AI pre-fill later), Home quick-add chips. Nesting (D5) is closed in v1; adding it later needs its own contract.

### 9.4 Contract tests (written first)

- **Domain:**
  - the share rule: whole batch, servings, no yield, zero rejected, share above 1 accepted and scaled linearly, and an exact share from servings and yield;
  - strict decoding;
  - mixture initialiser rules: no resolution IDs, no weight declaration, conversion or plate;
  - the four component rules;
  - mixture removal and restore transitions.
- **Application:**
  - a recipe log writes one mixture, its components and its binding atomically;
  - an identical retry returns the same mixture log item;
  - each line passes the same Confirm requirements as a single-food Log, and ingredient mode never saves a log item;
  - totals equal the parity sum;
  - an unknown component gives an accounted subtotal flagged unknown;
  - an estimate component labels the recipe;
  - Also update the recipe writes exactly one new version;
  - correction, removal and restore of a logged recipe;
  - the competing-versions check after a correction that moves the When.
- **Component exclusion:** projection, plain water total, recent foods and relog, favourites from a saved entry, re-resolution, remove, Home today-so-far, Copy all.
- **Store:**
  - every recipe and mixture test runs against GRDB and the in-memory store;
  - a mixture with no resolution round-trips byte for byte;
  - a product version payload is byte-identical after `v14_recipes`;
  - a shared, nested or removed component, or an existing entry used as a component, is rejected.
- **Export:**
  - golden files for whole batch, servings, a changed line, an unknown nutrient and an estimate line;
  - a day without recipes is byte-identical to today's writer and still reports `food-intake-summary-v6`;
  - a schema 8 shape check rejects an ingredient token the schema does not admit.
- **Archive:**
  - contract 14 only when recipes exist;
  - a contract 13 store round-trips unchanged;
  - a contract below 14 holding a mixture is rejected;
  - an empty `recipes` member is rejected.
- **Added after gate review 2:**
  - mixture removal and restore with no resolution IDs, in both stores;
  - a malformed product or mixture payload is rejected on read;
  - the registry admits two weighed or estimate-layered ingredients only under the recipe operations;
  - a recipe with an estimated component is labelled in the food log and Home, and counted in Copy all's estimate flags;
  - a recipe correction retry;
  - components-first mutation order, identical in both stores;
  - schema 8 with both notes forms, and a golden file for a recipe day that also holds an OpenRouter estimate;
  - a contract 14 archive dry-run re-projection that matches, with bindings included.
- **UI:** a simulator route test for create recipe, log with one changed line, and reopen.

### 9.5 Gate items, resolved in revision 2

- **G1. Resolution columns on a mixture version.** `log_item_version` stores both resolution IDs `NOT NULL`, and `LogItemVersion` requires them, but a mixture has no resolution of its own. A reserved resolution record (option c) would also need a fabricated product version, because a resolution requires one, which breaks the "no fabricated source nutrient row" rule. A mixture-only table (option a) would split one log item's history across two tables. **Decision: option b**, a `v14_recipes` rebuild with nullable columns tied to the composition, and optional domain fields required for products (section 4.2). Existing readers that use resolutions already check for `.product` first; the gate tests confirm each one.
- **G2. Edible quantity on a mixture version.** `QuantityUnit` is closed to g, mL and count. **Decision:** the share as a `.count` on mixtures only, with servings eaten and yield stored in `RecipeLogBinding` and the share checked against them. `recipe_batch` is an export-only unit token; no enum case is added.

## 10. Owner questions (all decided 28 November 2026)

| ID | Question | Recommendation |
|---|---|---|
| Q1 | How does a recipe line pin its ingredient source? | **Decided 28 November 2026 as recommended (D6).** |
| Q2 | Where do recipes live in the app? | **Decided 28 November 2026 as recommended (D7).** |
| Q3 | Which ways to create a recipe are in v1? | **Decided 28 November 2026 as recommended (D8).** |
| Q4 | Is a share above 1 allowed (more servings than the batch made)? | **Decided 28 November 2026 (D9): allowed, linear scaling, non-blocking note.** Not the recommendation, which was to block it. |
| Q5 | Can a recipe go on Home's quick-add chips in v1? | **Decided 28 November 2026 as recommended (D10): later.** |
| Q6 | Plain water as an ingredient (for example in a smoothie)? | **Decided 28 November 2026 as recommended (D11).** |
| Q7 | Export version number | **Decided 28 November 2026 as recommended (D12): 8.** |
| Q8 | Can a recipe be logged when one ingredient has an unresolved blocking rule? | **Decided 28 November 2026 as recommended (D13).** |

## 11. Phases

| Phase | Scope | Proof |
|---|---|---|
| 0 | This contract, owner answers, architecture gate | Gate PASS, `git diff --check` |
| 1 | Domain, application and storage: recipe records, recipe mixtures in the projection, component exclusion, summary v7, archive contract 14, migration. No UI | Package tests in both stores, boundary check |
| 2 | Recipes list and editor; ingredient-mode Confirm; pasted list | View-model and simulator route tests |
| 3 | Log through Confirm recipe mode: changes per line, portion, Also update the recipe; food log, Home and Health rows | Full gates, journey QA |
| 4 | Food daily export version 8, Copy all, Developer tools | Golden files, parity test, device check through Developer tools |
| Later | Weighed cooked portion, recipe chips, create from a logged day, AI pre-fill, nesting | Separate contracts |

Each phase PR adds its ledger row to `DEVELOPMENT_NOTES.md`. Phase 0 is measured from its captured start, 2026-11-28T17:35:48Z (section 13.1).

## 12. Gate review record

First review, 28 November 2026, on the revision 1 draft at `5a8b6f84`: **FAIL**, folded into revision 2 as follows.

| Finding | Severity | Resolution |
|---|---|---|
| F1 reserved resolution needs a fabricated product | High | G1 option b (sections 4.2, 8, 9.5) |
| F2 no `recipe_batch` quantity unit | High | G2: share as `.count`, servings and yield stored (4.2, 4.5, 9.5) |
| F3 recipe fields have nowhere to live on a log version | High | `RecipeLogBinding` side record (4.2, 8) |
| F4 mixture removal rejected by the domain and the service | High | Transitions and `FoodLogManagementService` extended (4.2) |
| F5 recipe retry fails the one-version rule | High | New operation type with its own retry rule (4.3) |
| F6 a global summary bump changes every export | High | v7 only on recipe days in schema 8 (5, 7) |
| F7 "known minimum" read as contradicting the identity contract | High | Reworded to the contract's own accounted-subtotal rule; no amendment (5) |
| F8 component exclusion incomplete | Medium | One predicate applied everywhere, four closed rules (4.2, 9.4) |
| F9 "validated by both stores" overstated | Medium | Corrected (3) |
| F10 export precedence, notes, recursion, entry provenance | Medium | Section 7 |
| F11 archive decode rule and canonical member | Medium | Section 8 |
| F12 Confirm rule bypass through ingredient mode | Low | Tests in 9.4 |
| F13 migration and schema identity names | Low | Section 8 |

Second review, 28 November 2026, on revision 2: **PASS WITH CHANGES**, folded into revision 3.

| Finding | Severity | Resolution |
|---|---|---|
| R1 removal must copy the original's resolution IDs | High | `.removed` carries its original's IDs, none for a mixture (4.2) |
| R2 registry rules reject multi-ingredient mutations | High | Rules applied per component; carriers and `affectedIDs` named (4.3) |
| R3 estimate labels silently lost through `try?` reads | High | Recipe log reader port and one composition switch (4.4) |
| R4 v14 rebuild underspecified | Medium | Procedure, foreign keys, triggers, exact CHECK, open policy, migration test (8) |
| R5 domain rules bypassed on decode | Medium | Validating `init(from:)` (4.2) |
| R6 component rule 1 conflicts with correction | Medium | Rules 1, 5 and 6 (4.2) |
| R7 correction operation not named | Medium | `correct_recipe_v1`; removal reuses `remove_log_item_v1` (4.3) |
| R8 summary v7 undefined | Low | Defined and selected by content (5) |
| R9 schema 8 notes, servings quantity, goldens | Low | Section 7, tests in 9.4 |
| R10 decode narrowing below contract 14 | Low | Stated safe, tests named (8) |
| R11 section order and "recipe" wording | Nit | Sections renumbered; copy rule (4, 6.1) |

Phase 2 gate, 29 November 2026, on the first draft of the phase 2 page: **PASS WITH CHANGES**, 21 findings, folded into the phase page and into revision 4 here (section 4.3: the ingredient records operation, its grouping, merge and retry rules, and orphan semantics; section 8: the operation-aware archive contract). The full table is in [recipes-v1-phase-2.md](recipes-v1-phase-2.md).

Phase 4 gate, 29 November 2026, on the first draft of the phase 4 page: **PASS WITH CHANGES**, findings G1 to G11, folded into the phase page and into revision 5 here (sections 5, 6.3, 7 and 9.4). The full table is in [recipes-v1-phase-4.md](recipes-v1-phase-4.md).

## 13. Measurement plan

Recipes v1 is measured on two axes in every phase PR: API-equivalent cost and how much existing core code the phase had to rework. Neither is evidence of quality or productivity; both are descriptive.

### 13.1 Cost (agent-phase-accounting)

- **Boundary per phase, captured when it starts.** Phase 0 began at the first message of Claude Code session `483a7925` at **2026-11-28T17:35:48Z**, so the brainstorm, source reading, all three revisions and both gate reviews are inside it. Each later phase records its start time in UTC at its first message, in the phase PR.
- **Subagents included** (`--include-subagents`), since the gate reviews and the validator run as subagents. Hosted or external reviews (Codex, Qodo, `/code-review` in the cloud) are listed as unmeasured unless their own usage is captured.
- **Accounting excluded.** Turns spent on accounting or on designing these metrics are excluded windows, recorded with their UTC start and end, so the row prices the feature work only. Phase 0's first such window runs from 2026-11-28T17:57:35Z to 18:02:14Z. It also contains the revision 3 fold of gate review 2, which could not be split out by message, so the phase 0 row reports both figures: with and without that window.
- **Rates checked on the day** from the official pricing page at the time of each phase PR, not carried over from an earlier row; if they cannot be checked, the row says so.
- **One row per phase** in `DEVELOPMENT_NOTES.md`, plus a running recipes subtotal recalculated from the recorded rows.

### 13.2 Core rework

For each phase PR, measured on the merge against its first parent, over `FoodLedgerDomain` and `FoodLedgerApplication` sources (tests excluded):

| Measure | Meaning |
|---|---|
| Lines added in new files | Extension: new types and services |
| Lines added in existing files | Wiring and changes to existing code |
| Lines removed from existing files | Rewritten or deleted code |
| ... of which settled | Removed lines whose author time (which survives rebases) is more than 30 days before the merge: rework of settled code, not of code written days earlier |
| Settled files modified | Core files untouched for more than 30 days that the phase had to change |
| Extension share | Lines added in new files / all lines added |
| Rework ratio | Lines removed from existing files / all lines added |

**Prediction first.** Before phase 1 starts, the gate lists which settled core files the design expects to modify (from this contract: `IdentityAndRecords.swift` for optional resolution fields and removal transitions, `FoodIntakeProjection.swift`, `PlainWaterReference.swift`, `FoodRecentItems.swift`, `FoodReresolutionService.swift`, `FoodLogManagementService.swift`, `FoodLedgerService.swift`, `LedgerCommands.swift`, `CanonicalFoodArchive.swift`, `FoodDailyExport.swift`, `FoodDailyExportShape.swift`). The PR row compares predicted with actual. A file modified but not predicted is the useful signal: it shows where the architecture did not let the change stay additive.

**Expected shape.** Phase 1 is expected to have a low extension share, because mixtures were deliberately closed (`unsupportedMixture`) until this contract; that is planned opening of a closed point, not accidental rework. Phases 2 and 3 should be mostly additive (new screens, Confirm modes through existing extension points), and phase 4 mostly additive inside the export builder.

**Tool and baseline.** `Tools/CoreRework/core_rework.py [N]` reproduces the table for the last N first-parent merges on `origin/main` (run with `python3 -I` from anywhere in the repository). The baseline below is `core_rework.py 40` with `origin/main` at `5a8b6f84`, over the 16 merges before this contract that touched core sources (PRs 519 to 569): feature PRs that added new types landed 41% to 87% of their core lines in new files with rework ratios of 2% to 13%, while PRs that added no new core files had 0% extension share and rework ratios of 7% to 100%. Removed settled lines were 0 to 7 per PR. The whole-file "settled files modified" count was 0 in 15 of 16 PRs because the core hub files (for example `IdentityAndRecords.swift`) change almost weekly, so the line-level settled count is the more useful of the two.

**Limits.** Line counts are a proxy. Small fix PRs naturally show a high rework ratio, a moved file reads as removal plus addition, and formatting changes inflate both columns. The figures describe how a change landed, not whether it was good.
