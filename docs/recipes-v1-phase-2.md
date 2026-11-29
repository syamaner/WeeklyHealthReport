# Recipes v1 phase 2: Recipes list, editor, ingredient-mode Confirm and pasted list (#572)

Status: **implemented, 29 November 2026; PR open, not merged.** Gate PASS WITH CHANGES folded; contract revision 4 accepted by the owner the same day. Contract: [recipes-v1-contract.md](recipes-v1-contract.md) (revision 4, decisions D1 to D14). This page is the phase 2 architecture gate and its rework prediction; the contract stays the single source of the rules. Phase 1 is [recipes-v1-phase-1.md](recipes-v1-phase-1.md).

## Scope

In scope (contract sections 6.1 and 11):

- **Recipes list (D7).** Its own list of active recipes, reached from Add food and from Favourites, never mixed into the favourites list. Loading, empty and failed states are explicit. New recipe opens the editor.
- **Recipe editor.** Name, optional yield ("Makes 4 servings", or none), ingredient lines, Save recipe, and for a saved recipe Save changes and Remove recipe (with a confirmation dialog). Save writes version 1; Save changes writes one new version; Remove writes a removed version (`RecipeService`, phase 1). A recipe with no lines, an empty name or a non-positive yield cannot be saved, and the rule is shown where it blocks saving.
- **Ingredient-mode Confirm.** The existing routes (search, barcode, saved foods: recent and favourites) end on the shared Confirm screen in ingredient mode: the same rules and blocking rows, one action, **Add to recipe**, and nothing logged. Tapping an existing line reopens it in ingredient mode, seeded from the line's pinned records and amount, with **Update ingredient**; swipe or the line's menu removes it from the draft.
- **Pasted list (D8).** Paste or type one ingredient per line; `FoodListParser` splits them; each line is searched and reviewed the way a food list import is, then confirmed in ingredient mode. Unresolved lines show why and are never added. Nothing is added or saved automatically.
- **No Home chips (D10).**

Not in scope: logging a recipe (Confirm recipe mode), food log, Home and Health rows (phase 3); food daily export version 8, Copy all and Developer tools (phase 4). Nothing in phase 2 writes a log item, so no total, export or Copy all output changes.

## The gap phase 2 closes: where an ingredient's records are written

Code citations in this section and in the gate review record are to `main` at `9ca20c56`, before the change.

D6 says a recipe line pins its ingredient's own source records "written by an ingredient-mode Confirm", with no log item. Phase 1's stores require every record a line pins (product version, resolution version whose resolution belongs to that product, evidence and assertions) to exist when `save_recipe_v1` or `revise_recipe_v1` commits (`InMemoryFoodLedgerStore.swift:719-730`, `FoodLedgerGRDBStore.swift:808-823`), and `RecipeMutation` carries recipe records only. No existing operation can carry these records without a log item: `composite_v1/v2` refuses typed confirmation assertions and estimate layers (`LedgerCommands.swift:315-335`).

The resolution is **contract revision 4** ([recipes-v1-contract.md](recipes-v1-contract.md) sections 4.3 and 8, and section 12's gate record), which needs the owner's acceptance before production code. In summary:

1. **Prepare and commit.** `FoodConfirmationService` splits its private save into prepare (build the mutation, the operation type and the stored confirmation, exactly as today) and commit. Log keeps calling both. Golden mutation bytes and types are committed **before** the split, with a deterministic ID generator and clock, for every existing save path: plain, declared weight, typed assertion, estimate layer, a reopened correction, a leave-out-only save, a Confirm enrichment choices save, `saveLabelPhoto`, `saveQuickAdd` and the idempotent retry path (G17).
2. **Ingredient capture.** `prepareIngredient(_ state:, estimate:)` runs the same prepare and requirements (the Open Food Facts estimate layer arrives as `estimate`, mirroring `estimateSaveAction`, G5) and returns a `RecipeIngredientCapture`, whose initialiser is internal to the application module, so presentation cannot build one and `RecipeEditingService` accepts nothing else (G13). It commits nothing. It holds:
   - the source records without log item, log item version, library entry or version, plate or plate weight version;
   - the binding: the product version's `evidenceIDs` plus the estimate layer's evidence IDs, and the product version's `assertionIDs` (G9);
   - the amount as entered and, where one applies, the conversion version, with `amount == conversion.sourceQuantity` (G10). Admitted conversion kinds: count, volume, named serving and pasted-label serving; a source-recipe serving is refused, because a recipe of a recipe's serving is nesting by another name (D5). A pure check in the application layer is applied by both stores on save and revise.
   It refuses a state that blocks Log (same requirement shown), a reopened log, a plate and an edible-weight declaration. Ingredient mode **hides** those controls rather than refusing them after entry, and hides the When row; plain grams, millilitres and counts stay (G16). A count estimated by eye is stored as a weight declaration, so ingredient mode refuses it with its reason; a measured conversion or a typical weight guide is allowed.
3. **`record_recipe_ingredients_v1`.** One `LedgerMutation` with no log item, log item version, recipe log binding, library entry or version, plate or plate weight version, conflict or source installation (G14). Its registry rule groups records by resolution version, then that resolution's `productVersionID`, then the product version's assertions, and requires each group to pass one single-food confirmation type's rules; nothing restricted may sit outside a group. Added to `builtInV14` only.
4. **Merge at Save, not at capture (G2).** Captures are merged at Save recipe: duplicates by ID are dropped only when their canonical bytes are equal (differing bytes fail), then records already stored are filtered out, and an empty mutation is not committed. `RecipeLogService.merge` gets the same rule for phase 3.
5. **Two commits, one session, retry-safe (G3).** `RecipeEditingService.save` builds both mutations once per Save attempt and keeps them in the editor session with fixed operation IDs and idempotency keys. Before rebuilding, it checks `ledger.hasOperation` for each operation ID and recovers what is stored. `RecipeService.revise` and `remove` gain `idempotencyKey` and `expectedVersion` with a `staleVersion` error (G12). The session is in memory only: an app kill loses the unsaved draft.
6. **Orphans and the archive (G1).** A failure between the two commits, followed by Cancel, leaves unreferenced, append-only source records that no projection reads. The archive contract becomes operation-aware: any `record_recipe_ingredients_v1` operation raises an export to contract 14, and the verification rule at `CanonicalFoodArchive.swift:623-631` lists the new type.
7. **Nothing is written before Save recipe.** Cancel writes nothing.

**Reopening a line (G7, G8, G18).** Editing a line's amount goes through ingredient-mode Confirm, never a bare number field, because Confirm's rules can depend on amount and unit. A line saved earlier is reopened from its pinned records through `FoodConfirmationReading`, extended with a pinned-records read (extend before abstracting) and one contract suite run against both stores. A line added in this session is reopened from its in-memory capture. Reopening keeps the identity corrections (through the carried fill), the amount and conversion (seeded into the quantity draft, with the source candidate's own expectations kept as a re-log keeps them, so Update with no edits raises no quantity difference), and the leave-outs. Like a re-log, it does not carry typed confirmation decisions or an Open Food Facts estimate layer: Confirm asks for the decisions again and offers the layer again, so nothing is admitted without the person's action. Only captures the final lines reference are committed; a replaced capture is discarded.

**Routes (G6, G11, G15).**
- Offered: search (including the plain water reference row, which is how plain water is added, D11), barcode, recent foods and favourites, and a pasted list.
- Hidden in ingredient mode: web lookup in search (an OpenRouter route), the one-step quick add sheet, label photo and pasted label fallbacks from barcode, manual label entry, pasted label text, Log, Save favourite and the When row.
- Confirm enrichment (OpenRouter) is **not wired** in ingredient mode in v1, so ingredient mode adds no egress trigger and `docs/privacy-and-egress.md` is unchanged.
- The pasted list uses its own ingredient target with no resume checkpoint and a row state for a captured line, so a pending food list import checkpoint is never touched.

**Store-side line rule.** Both stores apply the amount, conversion and admitted-kind rule (`RecipeLineQuantityRule`) to every recipe version they insert, removed versions and archive import included. No stored line can fail it: nothing could create a recipe before phase 2, and no build that creates recipes has shipped.

**Release switch (G21).** The Recipes routes are compiled in Debug builds only until phase 4 lands, so no Release or TestFlight build cut from `main` offers recipe creation early.

## Dependency direction and responsibilities

| Layer | Owns in phase 2 |
|---|---|
| Domain | Nothing new expected: `RecipeVersion`, `LedgerText` and `PositiveQuantity` already enforce the draft rules; presentation maps their errors to copy (G20). |
| Application | The prepare/commit split and `prepareIngredient`; `RecipeIngredientCapture`; `record_recipe_ingredients_v1` and its registry rule; `RecipeEditingService` (merges captures, orders and recovers the two commits); `ingredientInput` from pinned records or a capture; the list import's ingredient target (lines are confirmed into captures, never logged); `revise` and `remove` with expected version and idempotency key. |
| Infrastructure | The pinned-records read in GRDB and in memory; the amount and conversion check on recipe saves; store admission of the new operation (both stores, same tests). |
| Presentation (`FoodLedgerPresentation`) | `RecipesListViewModel`, `RecipeEditorViewModel`, the views, ingredient mode on `FoodConfirmationViewModel` (action title, action, which sections show), copy. Views render view-model output only; no share, total, rule or estimate status is computed in a view. |
| Composition root | Routes from Add food and Favourites, the ingredient-mode Confirm host, the pasted-list host and wiring. |

Presentation → Application → Domain; GRDB and the in-memory store → application ports → Domain. No SwiftUI, UIKit, HealthKit or GRDB in domain or application code. No new package target; the boundary script covers new files.

## Invariants

- One save path: ingredient mode runs the same prepare and requirements as Log, so no rule can be bypassed by adding a food to a recipe first (gate finding F12).
- Ingredient mode never writes a log item, a log item version, a library entry or a recipe log binding, in either store.
- Nothing is written before Save recipe; recipe edits never touch any log.
- Every existing Confirm save writes byte-identical mutations with the same operation type.
- No new egress: search, barcode and enrichment keep their existing destinations and consents; ingredient mode adds no route to a provider.
- HealthKit stays read-only. No medical classification or targets.

## Tests first

Written before or with the production code, synthetic fixtures only.

- **Characterisation, before the split:** golden mutation bytes and types for every existing save path listed in point 1.
- **Application:**
  - `prepareIngredient` refuses every state Log refuses, with the same requirement, and refuses a reopened log, a plate and a weight declaration;
  - a capture holds no log item, log item version, library entry or binding; its binding equals the product version's evidence and assertion IDs plus the layer's evidence;
  - a barcode capture with an Open Food Facts estimate layer passes the `confirm_food_v4` group rule;
  - amount agrees with its conversion; a source-recipe serving conversion is refused; both stores apply the check;
  - a capture cannot be built outside `prepareIngredient` (access test);
  - reopen then Update with no edits keeps identity, corrections and leave-outs; an unsaved line reopens from its capture;
  - a plain water ingredient pins the reference resolution `PlainWaterReference.isPlainWater` recognises;
  - the pasted list's ingredient target never logs and leaves a pending food list checkpoint unchanged;
  - Confirm enrichment is not wired in ingredient mode.
- **Ledger and store (both stores):**
  - `record_recipe_ingredients_v1` admitted with two ingredients carrying a typed assertion and an estimate layer; refused with a log item, a binding, a library entry, a plate or a loose restricted record; product version assertions grouped through the resolution;
  - two captures sharing an unstored source release or evidence write it once; differing bytes under one ID fail; stored records are left out;
  - `RecipeEditingService.save`: version 1 after both commits; retry after a durable first commit and after a durable second commit, with no new IDs and no divergent duplicate; Save changes writes exactly one new version; Remove writes a removed version; a stale expected version is refused;
  - GRDB reopens and runs `validatePayloads` with the new operation stored; one pinned-records read suite for both stores.
- **Archive:** orphaned ingredient records with no recipe export as contract 14, verify and re-project in a dry run; an archive labelled below 14 holding the new operation is rejected.
- **View model:**
  - Recipes list: loading, empty, failed and loaded states; removed recipes leave the list;
  - editor: create by hand; create from a pasted list; revise; remove; Save blocked with its reason (no lines, no name, bad yield);
  - ingredient-mode Confirm: the action is "Add to recipe", a blocking rule disables it and is shown on the line; Log, favourite, When, plate and weighing basis are absent; hidden routes are hidden.
- **App-hosted route tests in the simulator** (`WeeklyHealthReportTests`, as `AppNavigationTests` and `PastedLabelRouteTests` do): create a recipe by hand; create one from a pasted list; revise; remove; a blocking rule shown on an ingredient line; the Recipes route restores and is absent from Release builds.
- **Journey QA** in the simulator against the phase checklist on #572.

## Rework prediction (before code)

Existing core files (domain and application, outside tests) this phase is expected to modify. By last-change date only `FoodListImport.swift` is settled (over 30 days); the others changed in November, so their removed lines mostly will not count as settled (G19).

| File | Why |
|---|---|
| `FoodLedgerApplication/FoodConfirmation.swift` | The prepare/commit split (expected to lose settled lines from the private save body), `prepareIngredient`, `ingredientInput` |
| `FoodLedgerApplication/LedgerCommands.swift` | `record_recipe_ingredients_v1` and its registry rule |
| `FoodLedgerApplication/CanonicalFoodArchive.swift` | Operation-aware contract choice and the verification rule |
| `FoodLedgerApplication/Recipes.swift` (phase 1) | `merge`, idempotency keys and expected versions on revise and remove |
| `FoodLedgerApplication/FoodLedgerService.swift` | Listed to check: recovery of a stored recipe operation |
| `FoodLedgerApplication/FoodLogPolicy.swift` | Listed to check: the When requirement in ingredient mode |
| `FoodLedgerApplication/FoodConfirmationPolicy.swift` | Listed to check: ingredient-mode requirements |
| `FoodLedgerApplication/FoodListImport.swift` | Listed to check: the ingredient target may need no change here (G11) |

New core files are expected for `RecipeEditingService` and `RecipeIngredientCapture`. Store files (`FoodLedgerGRDB`, `FoodLedgerTestSupport`), presentation and the composition root are outside the core measure.

## Release gate

Unchanged from phase 1: once phase 2 lets the owner create recipes, a later phase 3 build would show a recipe day's totals on Home and Health while Copy all and the export still refuse that day. Phase 2 itself writes no log, but no build that can create recipes goes to TestFlight or a device until phases 3 and 4 have landed, unless the owner decides otherwise; the Debug-only switch (G21) keeps Release builds from `main` without the routes.

## Owner decision D14 (29 November 2026)

A recipe made only of plain water does **not** count as a food item, consistent with plain water logged on its own. Decided as recommended. Phase 2 writes no log entry, so the rule is applied in phase 3, where logged recipes reach the food item count.

## Gate review record

Blind architecture-gate review, 29 November 2026, on the first draft of this page: **PASS WITH CHANGES**, 21 findings (G1 to G21), every one folded above.

| Finding | Severity | Resolution |
|---|---|---|
| G1 orphaned ingredient operations mislabel the archive | High | Operation-aware contract choice (point 6) |
| G2 duplicate records across captures | High | Merge at Save with byte-equal deduplication (point 4) |
| G3 retries diverge after a durable commit | High | Mutations built once per Save, recovery, idempotency keys (point 5) |
| G4 amendment only in the phase page | High | Contract revision 4, owner acceptance before code |
| G5 Open Food Facts estimate layer not carried | Medium | `prepareIngredient(_:estimate:)` (point 2) |
| G6 Confirm enrichment as a new egress trigger | Medium | Not wired in ingredient mode (Routes) |
| G7 reopening drops earlier answers | Medium | What reopening keeps, stated and tested |
| G8 unsaved lines cannot be reopened from the store | Medium | Reopen from the capture |
| G9 binding evidence set wrong | Medium | Product version evidence and assertions plus the layer's evidence |
| G10 amount and conversion agreement | Medium | Entered amount equals the conversion's source quantity; kinds listed |
| G11 list import checkpoint overwritten | Medium | Own ingredient target, no checkpoint |
| G12 stale revise and remove | Medium | Expected version and `staleVersion` |
| G13 captures built outside Confirm | Medium | Internal initialiser |
| G14 registry grouping and forbidden members | Low | Point 3 |
| G15 hidden routes and plain water | Low | Routes |
| G16 hidden controls, When | Low | Point 2 |
| G17 characterisation baseline | Low | Goldens before the split (point 1) |
| G18 new port without a contract suite | Low | Extend `FoodConfirmationReading`, one suite |
| G19 "settled" label | Nit | Rework table relabelled |
| G20 speculative domain type | Nit | Dropped |
| G21 early release from `main` | Low | Debug-only switch |

## Open for phase 3

- If another route stores one of a pending Save's shared source records between two attempts, an unchanged retry re-sends the cached ingredient operation and keeps failing as an immutable record until the draft changes. Nothing is duplicated or lost; phase 3 adds a second writer (recipe logging), so it re-filters stored records before a retry.
- The store's plain amount rule admits grams or millilitres on any basis, as the contract words it; Confirm is stricter. Phase 3 decides whether the store should match Confirm.
- The editor's "Recipes are logged in a later version" copy changes when recipe logging lands.
- CI builds and tests Debug only, so the `#if DEBUG` switch is checked in Release by hand (a local Release build at `f9368fad` succeeded and its binary holds none of the recipe flow screens). A Release build step in CI would catch a stray reference; it is a separate change.

## Outcome: predicted against actual

Measured with the `Tools/CoreRework/core_rework.py` definitions on `9ca20c56..f9368fad` (merge base to head, core sources only, tests excluded):

| Measure | Phase 2 |
|---|---|
| Lines added in new files | 729 |
| Lines added in existing files | 234 |
| Lines removed from existing files | 47 |
| ... of which settled | 13 |
| Settled files modified | 0 |
| Extension share | 76% |
| Rework ratio | 5% |

- **Predicted and modified (5):** `FoodConfirmation.swift` (the prepare and commit split; 12 of its 16 removed lines are settled, as predicted), `LedgerCommands.swift`, `CanonicalFoodArchive.swift`, `Recipes.swift` and `FoodLedgerService.swift`.
- **Listed to check, not modified (3):** `FoodLogPolicy.swift`, `FoodConfirmationPolicy.swift` and `FoodListImport.swift`. Ingredient mode reuses the existing requirements unchanged, hiding the When row in presentation, and the pasted list's ingredient target lives in presentation (gate finding G11).
- **Modified, not predicted:** none.
- **New files (2):** `RecipeEditing.swift` and `RecipeIngredients.swift`.

The shape is the one the contract expected for phase 2: mostly additive, with the only settled rework in the one place the gate named (the private save body).
