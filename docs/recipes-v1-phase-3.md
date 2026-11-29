# Recipes v1 phase 3: log a recipe through Confirm; food log, Home and Health rows (#572)

Status: **implemented, 29 November 2026; PR #577.** Gate PASS WITH CHANGES the same day, findings G1 to G13 folded (see the gate record below); the implementation notes below list where the code departs from or adds to the design, with reasons. Contract: [recipes-v1-contract.md](recipes-v1-contract.md) (revision 4, decisions D1 to D14). This page is the phase 3 architecture gate and its rework prediction; the contract stays the single source of the rules. Phases 1 and 2 are [recipes-v1-phase-1.md](recipes-v1-phase-1.md) and [recipes-v1-phase-2.md](recipes-v1-phase-2.md).

Code citations are to `main` at `2e7223e3`, before the change.

## Scope

In scope (contract sections 6.2, 6.3 for the food log, Home and Health, and 11):

- **Confirm in recipe mode (6.2).** From the Recipes list (a Log action on a recipe) or from Add food's Recipes entry: recipe name, the When row, portion (Whole batch, or Servings with a stepper when the recipe has a yield), one row per ingredient with its amount and estimate label, an editable amount field (D3) on a line entered in plain grams or millilitres with no conversion, a disclosure that opens any line in ingredient-mode Confirm to change its amount, unit or source for this log (the only way for a count, volume or serving line, whose new amount needs a new conversion record), Remove for this log, Add ingredient (ingredient mode), "Changed for this log" marks, the non-blocking "More than this recipe makes" note above share 1 (D9), the **Also update the recipe** toggle (off by default) and one action, **Log**. Nothing logs on a tap from the list.
- **Blocking rules per line (D13).** A line whose ingredient state blocks Log shows its rule on that line, and Log stays disabled until the line is fixed or removed for this log.
- **Opening a logged recipe.** Tapping a recipe row in the food log opens its entry: name, portion, When, energy, estimate label and its ingredient lines with amounts, "Changed for this log" marks and per-line estimate labels. Edit reopens it in recipe mode seeded from the logged entry and saves a correction (`correct_recipe_v1`); remove and restore keep using `remove_log_item_v1`.
- **Rows (6.3).** The food log row shows the recipe name, its portion ("Whole batch" or "1 of 4 servings"), energy and the estimate label. Home's today-so-far card and the Health food section already count a recipe entry once through the projection (`FoodHomeCards.swift:67-77`, `FoodLedgerCompositionRoot.swift:876-905`); phase 3 adds the tests that pin it and applies D14.
- **D14.** A recipe made only of plain water is not a food item. One predicate, "counts as a food item" (false for plain water and for a recipe whose components are all plain water), replaces the plain water test on all three counting paths: the summary's `foodItemCount` (`FoodIntakeSummary.swift:93`), the Health period facts (`FoodLedgerCompositionRoot.swift:880-881`, through `FoodLogEntryReader.isPlainWater`, `Recipes.swift:472-477`) and Home's incomplete-entries filter (`FoodHomeCards.swift:75`). A recipe is **never** marked `isPlainWater`: that flag also drives the plain water total, the totals rule for plain water, the export's water handling and quick add. Its water still counts towards the recipe's `water` nutrient and never towards the plain water total (D11); components already get the plain water totals rule (`FoodIntakeSummary.swift:148`). How v7 states this is written into contract section 5 with phase 4, before v7 is exported.
- **Phase 2 follow-ups** (see "Open for phase 3" on the phase 2 page): retry re-filtering, the plain amount rule decision, the editor copy and "try again" on deterministic refusals.

Not in scope: food daily export version 8, Copy all's recipe line with indented ingredients, and Developer tools (phase 4). Until phase 4 the food daily export keeps blocking a recipe day, as it does today (`FoodDailyExport.swift:599-603`). Recipe chips on Home (D10), weighed portions (D4) and nesting (D5) stay out.

## Design

1. **One recipe log session in the application layer.** A new `RecipeLogSession` (application, no SwiftUI) holds the recipe version being logged, the portion, the When, and one line per recipe line, each line either the line's pinned records unchanged or a fresh `RecipeIngredientCapture` from ingredient-mode Confirm. It is the only code that builds `RecipeComponentDraft`s (`Recipes.swift:149-178`, today built only in tests):
   - `productVersionID` and `resolutionVersionID` from the pinned binding or the capture;
   - `edibleQuantity` as the line amount converted by its conversion where one exists, the same rule the editor uses (`RecipeIngredients.swift:358-373`);
   - `quantityConversionVersionID` from the line or the capture; `weightDeclaration` and `plateWeightVersionID` always nil, because ingredient mode refuses both;
   - `records` empty for a pinned line (its records are stored) and the capture's records for a changed line, merged by `RecipeRecordMerge` with byte-equal duplicates dropped and stored records left out;
   - `changedFromRecipe` true exactly when the line's pinned binding, amount or conversion differs from the recipe line it came from (`writesSame`, `RecipeIngredients.swift:78`), and true for an added line (no `lineID`).
   Views never compute the share, the "changed" mark, totals or estimate status.
   A reopened line whose capture `writesSame` as its pinned line (same content, new record IDs) is put back to its pinned binding with empty `records`, so its mark stays false and nothing is written (G8). An inline amount change on a plain grams or millilitres line keeps the pinned records and changes only the amount, and is checked as point 2 says.
2. **Same rules as a single-food Log (D13).** Each line's ingredient state is rebuilt with `ingredientState` (`RecipeIngredients.swift:309-330`, which applies amount, conversion, carried fill and leave-outs; `ingredientInput` alone gives the populated input only), with the session's When set on it, and checked with the same prepare and requirements as Log, so a missing When never blocks a line spuriously and a hidden leave-out is never skipped (G5). A line that fails shows that requirement on the line; the session refuses to log while any line fails. A line removed for this log is not checked. A session with no lines left cannot log.
3. **Portion.** `RecipePortion` (phase 1) is built from the basis and the servings eaten; a recipe with no yield offers Whole batch only. Servings eaten must be greater than 0; above the yield is allowed with the D9 note. The share is computed in the domain, never in a view.
4. **When.** The When row and its policy are the ones Log uses for a single food (`FoodLogPolicy`), so `occurredAt` and `reportingDate` follow the same rules, and every component carries the mixture's time (component rule 5).
5. **Log, retry-safe (G2).** The session follows `RecipeEditingService.save`'s pending and recover rule (`RecipeEditing.swift:212-257`): it builds the `confirm_recipe_v1` draft once per Log attempt and keeps it as pending, with a fixed operation ID and idempotency key, both from injected `LedgerIDGenerating` (the default When from the injected `LedgerClock`, G13). An unchanged retry after a reported failure returns the stored mixture (`confirmedRecipeLogItemID`). If the draft changes after a reported failure, the session first asks whether the pending operation was stored: if it was, the session is logged and says so (no second log, no lost change hidden); only if it was not is the pending operation discarded and a new operation ID and key used. Before a retry is rebuilt, records stored in between are re-filtered (phase 2 follow-up 1): a stored record is dropped only when its canonical bytes are equal, and a differing record under the same ID fails, as `RecipeRecordMerge` does (G9). Save changes (`correct_recipe_v1`) follows the same rule.
6. **Also update the recipe (D3).** When on, after the log commits, the session writes one `revise_recipe_v1` through `RecipeEditingService` with the logged line set (changed amounts and sources, lines removed for this log left out, added lines appended) and the recipe's expected version. It runs after the log so every captured record is already stored; this needs no `record_recipe_ingredients_v1` only because the editing service's re-filter (follow-up 1) reads the store, not just the records it committed itself (`RecipeEditing.swift:228`), so the re-filter is a prerequisite of this point (G9). The toggle's copy says the recipe is updated to the lines as logged, so lines removed for this log also leave the recipe (G10). It is hidden for a recipe that has been removed, and for a session whose recipe version is not the current head (the person logs from the version they opened, and an update from it would overwrite newer edits). The log binds the recipe version it was logged from, so its "Changed for this log" marks stay true. If the revision fails after the log committed, the log stands, the screen says the recipe was not updated and offers to try the update again (same operation ID and key); it never logs twice. A stale recipe version is shown as its own message, with no retry. If the app is killed between the two commits the update is lost and the log stands; the session is in memory only, as the editor's is.
7. **Correcting a logged recipe.** Edit seeds the session from `StoredRecipeLog` (each component's stored confirmation and the binding), with the portion and When from the mixture and binding. Log in this mode is labelled **Save changes** and writes `correct_recipe_v1` with the expected mixture version (`RecipeLogService.correct`, `Recipes.swift:237-270`). The new binding keeps the logged recipe version (`StoredRecipeLog.recipeVersion`), never the head, because `RecipeLogBinding.validate` checks line IDs against it (`FoodLedgerDomain/Recipes.swift:231-233`); `changedFromRecipe` is recomputed against that version's lines (G4). A component whose amount, source and time are unchanged is reused; moving the When makes a new version of every component, because components carry the mixture's time (`isUnchanged`, `Recipes.swift:305-311`, component rule 5) (G7). A removed component is dropped from the new mixture and stays excluded. **Also update the recipe is not offered when correcting**, as contract 6.2 offers it only when logging (G3).
8. **Reading a logged recipe.** `FoodLogReadingService.savedEntry` today throws `unsupportedMixture` for a recipe (`FoodLogReadingService.swift:72-76`). It gains a recipe entry read through `FoodLogEntryReader` returning a presentation-ready detail (name, portion, components with their amounts, marks and estimate status), so tapping a recipe row no longer shows "Could not open saved food".
9. **Food log row text.** `FoodLogDayContent.Entry` (declared at `FoodLogDayContent.swift:15`, built from rows at 86-111) gains an optional recipe portion (basis, servings eaten, yield) so `FoodLogText` says "Whole batch" or "1 of 4 servings" instead of the share as pieces ("0.33 pieces", `FoodQuantityMethod.swift:97`).
10. **Composition root.** `RecipeLogService` is wired in `FoodLedgerCompositionRoot` with the store's `RecipeLogReading`. Every recipe route stays inside the `#if DEBUG` release switch (`AppRoute.swift:113-125`, `RecipesFlow.swift`) until phase 4.

11. **Phase 3 states named (G11).** In Debug builds during phase 3, Copy all's food section, which holds per-day facts and period totals only (`ReportDocument+FoodLog.swift`), counts a recipe day through the same period facts as Health: the recipe is one entry, counted once in the day's entry and food counts, energy and fibre. Copy all has no per-entry lines in phase 3; the recipe line with its indented ingredients arrives in phase 4. The food daily export, on demand and in the background (#560), keeps refusing a recipe day with its existing message and still exports other days.

**Departures from the contract text, explained (G6).** Contract 9.1 says "recipe-mode … inputs to `FoodConfirmationState`". Phase 3 keeps one `FoodConfirmationState` per line (built by `ingredientState`) and adds `RecipeLogSession` to hold the lines, portion and When, because one state holds one food; the recipe-level rules still run through each line's state. Contract 6.2's editable amount field is offered inline only on a plain grams or millilitres line; on other lines it is the line's Confirm, because a new count or serving amount needs a new conversion record. Neither changes a rule, a record or a contract version, so no revision is needed.

## Phase 2 follow-ups

| Follow-up | Decision |
|---|---|
| Retry re-filtering | `RecipeEditingService` re-filters its cached ingredient operation against the store before an unchanged retry, and the recipe log session does the same (design point 5). Tested with a record written by another route between two attempts, in both stores. |
| Plain amount rule | **Keep the store rule as the contract words it** (grams or millilitres on any basis). Confirm is the stricter gate and every line reaches the store through Confirm; tightening the store would be a contract change for no stored line. Recorded here, no code change. |
| Editor copy | `RecipesText.nothingLogged` (`RecipesView.swift:48`, used at 162, 446 and 451) is replaced: the list and editor say a recipe is logged from its Log action and that editing it never changes past logs. |
| "Try again" | Deterministic refusals (a stale version, a removed recipe, a refused line rule) get their own message with no "try again"; only failures that may have been transient keep it. |
| Release build in CI | Stays a separate change. Phase 3 rechecks the Release build by hand and cites the commit built. |

## Dependency direction and responsibilities

| Layer | Owns in phase 3 |
|---|---|
| Domain | `FoodIntakeSummary` counts food items through the D14 predicate (a contribution flag set by the projection). `RecipePortion`, `RecipeLogBinding` and the share rule exist. |
| Application | `RecipeLogSession` (lines, portion, When, changed marks, component drafts, line requirements, Log and Save changes, retry and re-filter, Also update the recipe); the recipe entry read in `FoodLogReadingService`; the recipe portion on `FoodLogDayContent.Entry`; D14 in the food item count; the re-filter in `RecipeEditingService`. |
| Infrastructure | Nothing new expected beyond store parity tests. |
| Presentation | `RecipeLogViewModel` and its view (Confirm in recipe mode), the recipe entry view, food log row text, copy. Views render view-model output only. |
| Composition root | `RecipeLogService` wiring, the Log routes from the Recipes list and Add food, the recipe entry route from the food log, ingredient-mode Confirm hosted per line. |

Presentation → Application → Domain; stores → application ports → Domain. No SwiftUI, UIKit, HealthKit or GRDB in domain or application code. No new package target; the boundary script covers new files.

## Invariants

- One save path: every ingredient line passes the same prepare and requirements as a single-food Log; nothing logs on a tap.
- A log never changes when its recipe does; Also update the recipe writes exactly one new recipe version, only on the person's toggle, and never touches the log it follows.
- Components are never counted twice and are reachable only through their mixture (phase 1 exclusion, unchanged).
- Unknown stays unknown through the sum and the share; estimates stay labelled on the recipe and on the line.
- No new egress: ingredient mode keeps phase 2's hidden routes (no web lookup, no Confirm enrichment), so recipe mode adds no provider route and `docs/privacy-and-egress.md` is unchanged.
- HealthKit stays read-only. No medical classification, targets or interpretation.
- Historical records and every non-recipe save keep their bytes; a day without a recipe projects exactly as today.

## Tests first

Synthetic fixtures only.

- **Application (both stores):**
  - a session from a recipe with no changes logs one mixture, its components and its binding, with every `changedFromRecipe` false and no source records written;
  - a changed amount, a changed source, a removed line and an added line each set the right marks and write only the new records;
  - a line that blocks Log refuses the session with that line's requirement; removing it lets the session log;
  - whole batch and servings shares, a share above 1 accepted with the note flag, servings without a yield refused;
  - an identical retry returns the same mixture; a record stored by another route between two attempts is left out on retry (and the same for `RecipeEditingService`);
  - Also update the recipe writes exactly one new version with the logged lines and is off by default; a failed update after a committed log keeps the log and retries the update alone; a stale recipe version is refused without a retry;
  - correcting a logged recipe: unchanged components reused, a changed one versioned, a removed one excluded, a stale mixture version refused, and the competing-versions check after a correction that moves the When;
  - the recipe entry read returns name, portion, components and estimate status, and an estimated component labels the recipe;
  - D14 on all three counting paths (summary `foodItemCount`, Health period facts, Home incomplete entries): a day holding only a water-only recipe looks the same as a day holding only plain water on Home, Health and the food log, with energy never a known 0; its water counts in the day's water nutrient, not in the plain water total;
  - after a reported failure, Log and Save changes with a changed draft: stored means no second log, not stored means a fresh operation; a correction retry;
  - removing and restoring a recipe from its food log entry, with components still excluded;
  - a correction keeps the logged recipe version, with marks measured against it after the recipe was revised; Also update is absent when correcting and hidden when the session's version is not the head;
  - a reopened line that comes back identical writes no records and has no mark;
  - line requirements use `ingredientState`, the session's When and leave-outs (a line with an estimate left out, a count-conversion line);
  - the re-filter keeps a byte-different record under one ID as a failure;
  - an unknown component shows as incomplete on Home and Health; an estimated component labels the recipe on the food log row and on Home;
  - non-recipe food log row text and `FoodLogDayContent` output are unchanged (golden check).
- **View model:** recipe-mode Confirm (portion, per-line rule shown and Log disabled, marks, the D9 note, Also update the recipe off by default, one Log action); the recipe entry view; the food log row text for whole batch and servings; deterministic refusals without "try again".
- **App-hosted route tests in the simulator:** create a recipe, log it from the Recipes list with one changed line and reopen it from the food log, in one flow (contract 9.4); log from Add food; a blocking rule on an ingredient line keeps Log disabled; correct a logged recipe; Home and the Health food section count a recipe day once.
- **Journey QA** in the simulator against the phase 3 checklist on #572.

## Implementation notes (29 November 2026)

The design points, follow-ups and invariants hold as written. Where the code had to choose, or departs from the page's wording, it does so as follows; none changes a rule, a record, an operation or a contract version.

- **Names.** `RecipeLogSession` is the value the page describes; its operations live on `RecipeLoggingService` (`FoodLedgerApplication/RecipeLogSession.swift`), which takes `inout` sessions as `RecipeEditingService` does. The recipe entry is a new `SavedRecipeEntryDetail` type (new file) read by `FoodLogReadingService.savedRecipeEntry(_:)`; `savedEntry(_:)` keeps refusing a recipe as unsupported, so `SavedFoodEntryDetail.swift` is unchanged.
- **Line checks (point 2).** Each line keeps its accepted `FoodConfirmationState`, built once with `ingredientState` (amount, conversion, carried fill and leave-outs) and updated by an inline amount or the line's Confirm. The review computes `FoodLogPolicy.requirements` on it with the session's When and moves the two time requirements to the When row, so a line never shows a time rule. At Log a pinned line also runs `prepareIngredient` at the session's When (a correction keeping its logged time asks no time rule, as a reopened entry does not); a captured line already passed that prepare when ingredient mode captured it. A prepare refusal the requirements do not name blocks that line as "could not be checked" (`RecipeLogBlock.lineRefused`).
- **Added lines.** The shared Add ingredient routes (search, barcode, recents, favourites) hand over the capture only, so an added line's state is rebuilt from the capture's records, as reopening it would be. A line's own Confirm hands over its confirmed state with the capture.
- **Portion default.** Logging starts on Whole batch, with one serving ready when Servings is chosen for a recipe with a yield.
- **When.** Nil is Now, read from the injected clock at Log, as a single-food Log does; from Add food opened on a past Food Log day it starts on that day (owner decision D). A correction starts on the logged time and offers no "Use now".
- **Retry (point 5).** After a reported failure with a changed draft and the earlier attempt stored, the outcome is flagged `fromEarlierAttempt` and the screen says the entry was logged as first chosen and the later changes were not saved. A second Log after success writes nothing.
- **Also update the recipe (point 6).** With the toggle on and no line changed, added or removed, nothing is written and the screen says the recipe already matched (`.unchanged`). A failed update keeps the editor session and its operation ID for "Try the update again"; a stale or removed recipe gets its own message with no retry.
- **Recipe entry.** It shows the name, portion, When, energy and the row's flags, and each line with its batch amount, its energy at the share, its mark and its estimate label; it has no History section yet. Remove uses `remove_log_item_v1` through the Food Log's removal; Restore stays in the Food Log's Removed section, as for a single food.
- **D14 on the Health path.** `FoodLogPeriodReader` keeps its closure shape and now asks `FoodLogReadingService.countsAsFoodItem(_:)`; the closure's parameter keeps its old name, documented as "not a food item".
- **Routes.** The Recipes list rows gain a Log button (the row itself still opens the editor). Inside Add food a recipe Log ends through `FoodEntryFinish` as a single-food Log does; from Favourites it returns to the list. A recipe row in the Food Log opens the recipe entry in Debug builds only; a Release build keeps today's saved-entry route.
- **Deterministic refusals.** The editor maps a removed recipe and a refused line rule to their own messages; ingredient mode does the same for an unadmitted quantity, a reopened log and a diverging record. Only failures whose outcome is unknown say "try again".

- **Head review folds (29 November 2026).** Two blind reviews at `8397d84b` were folded:
  - a line changed inline, then reopened and confirmed unchanged, keeps its pinned records with the confirmed amount (content is compared apart from the amount);
  - the outcome carries the stored entry's reporting day, so Done opens that day;
  - once logged, the screen ignores every edit and disables its editing controls;
  - on the recovered path Also update runs for the stored attempt's lines;
  - a diverging source record has its own message with no retry, in the editor and in recipe mode;
  - Remove for this log has a visible control on each line;
  - a line's energy upper bound reaches the recipe entry.

- **Second fold round (29 November 2026),** from a product rules re-review, a defect re-review and journey QA at `e7ab0c4d`:
  - a recipe value known for only some lines is a known minimum on its row and entry: energy reads "N kcal+" ("at least" for VoiceOver) and strip nutrients read "partly known"; a single food is never partly known, so its rows are unchanged (contract section 5);
  - a water-only recipe's own row and entry show what a plain water row shows (its exact zeros, by the single-entry rule); day totals and the plain water total are unchanged, and the recipe is never marked plain water;
  - a pending attempt is asked about before the current draft's rules, so a stored attempt is recovered even when the draft has since been blocked, and Log stays tappable while an attempt's outcome is unknown;
  - the recovered path updates the recipe as the stored attempt's own toggle said;
  - Also update refusals that can never save (an unknown recipe, a blocked or unreadable line, a diverging record) are final, with no retry;
  - a line's estimate label follows the rule its logged component is labelled with, also in the editor;
  - servings eaten is a decimal field (any value above 0, checked by the domain) instead of a half-serving stepper;
  - a correction's When can return to its logged time ("Use logged time"); other times before the window are still refused by the When rule;
  - touch targets, a disclosure chevron, the inline amount layout at accessibility sizes, the dimmed state after Log, edit mode's own footer, the editor's servings label and the Remove control's colour.

- **Third fold round (29 November 2026),** from blind reviews at the PR head: while the screen is blocked, Log only asks whether an earlier attempt was stored and never commits; Also update switched on after a stored attempt is reported (`notRequestedByLoggedAttempt`) and offered from the logged lines; a deterministic refusal clears its attempt and keeps Log disabled until something changes; a logged line the recipe cannot take fails the update as refused instead of being dropped; the servings field resyncs on a basis switch; and the recipe entry header reads a known minimum as "at least" for VoiceOver.

- **Fourth fold round (29 November 2026),** from the defect review at `0135bcab` (the product rules review passed): on the recovered path the recipe is updated only when the stored attempt asked for it and the toggle is still on; on with the toggle off now writes nothing, says so (`notRequestedAnyMore`) and offers the update from the logged lines. Both such messages say the entry was logged first, a correction has its own "saved as first chosen" wording, an invalid servings field shows no portion text instead of "Whole batch", Done always ends in the Food Log once logged (falling back to the session's chosen day if the stored day cannot be read back), and the servings field's VoiceOver label reads "Servings eaten, of 4 servings". Design point 11 now says what Copy all shows in phase 3.

## Open for phase 4

- **D14 in contract section 5 (blocker).** The food item count effect of D14 (a recipe of plain water only is not a food item) must be written into contract section 5 for `food-intake-summary-v7` before phase 4 exports v7.
- **Recipe rows in a Release build.** The recipe entry route is Debug only. In a Release build a recipe row (reachable only through an archive import, since no Release build can log one) opens the single-food route and shows its existing failed state ("Could not open saved food"), as before this change. Phase 4 must route it before lifting the Debug guard.
- **Low review notes at `e577bf2b`** (both blind reviews passed there with no High or Medium finding):
  - On the recovered path, a recipe update from the stored attempt (toggle on then and now) is written even while the current screen shows a block, for example after every line was removed. The person's toggle authorises it and the lines were checked when that attempt was committed; the stricter reading would offer "Update the recipe from this log" instead of writing while a block shows.
  - After a failure that stored nothing, Log stays tappable on a blocked screen; each tap only asks whether the attempt was stored and shows the block again, and never commits. A "checked and not stored" flag would keep Log disabled until the draft is valid.
  - The blocked-screen presentation test covers an attempt that stored nothing; the stored-attempt case is covered at the service level only.

## Rework prediction (before code)

Existing core files (domain and application, outside tests) this phase is expected to modify. By last-change date none is settled (over 30 days): `FoodLogDayContent.swift`, last changed 12 November 2026, is the oldest. The others changed in late November.

| File | Why |
|---|---|
| `FoodLedgerApplication/Recipes.swift` | The `FoodLogEntryReader` food item predicate (D14); the session reuses `RecipeLogService` |
| `FoodLedgerDomain/FoodIntakeSummary.swift` | D14 in `foodItemCount` |
| `FoodLedgerApplication/SavedFoodEntryDetail.swift` | The recipe entry detail, or `savedEntry`'s return type |
| `FoodLedgerApplication/PlainWaterReference.swift` | Listed to check: the D14 predicate over component resolutions |
| `FoodLedgerApplication/FoodLogPolicy.swift`, `FoodConfirmationPolicy.swift` | Listed to check: reuse of the When and line requirements |
| `FoodLedgerApplication/FoodLogManagementService.swift` | Listed to check: remove and restore from the entry |
| `FoodLedgerApplication/FoodLedgerService.swift` | Listed to check: recovering a pending log |
| `FoodLedgerApplication/RecipeIngredients.swift` | Pinned-line to component draft, the changed mark |
| `FoodLedgerApplication/RecipeEditing.swift` | Retry re-filter; Also update the recipe through the existing save |
| `FoodLedgerApplication/FoodLogReadingService.swift` | The recipe entry read in `savedEntry` |
| `FoodLedgerApplication/FoodLogDayContent.swift` | The recipe portion on `Entry` |
| `FoodLedgerApplication/FoodIntakeProjection.swift` | Sets the D14 flag on a recipe contribution |
| `FoodLedgerApplication/FoodConfirmation.swift` | Listed to check: a line state rebuilt from a stored component confirmation |

New core files are expected for `RecipeLogSession`. Presentation, the composition root and stores are outside the core measure.

## Outcome: predicted against actual

Measured with the `Tools/CoreRework/core_rework.py` definitions on `origin/main..e577bf2b` (core sources only, tests excluded), before the merge:

| Measure | Phase 3 |
|---|---|
| Lines added in new files | 736 |
| Lines added in existing files | 140 |
| Lines removed from existing files | 12 |
| ... of which settled | 2 |
| Settled files modified | 0 |
| Extension share | 84% |
| Rework ratio | 1% |

- **New files (2):** `RecipeLogSession.swift` (predicted) and `SavedRecipeEntryDetail.swift` (the recipe entry detail as its own type instead of a change to `SavedFoodEntryDetail.swift`).
- **Predicted and modified (7):** `Recipes.swift`, `FoodIntakeSummary.swift`, `RecipeIngredients.swift`, `RecipeEditing.swift`, `FoodLogReadingService.swift`, `FoodLogDayContent.swift`, `FoodIntakeProjection.swift`.
- **Predicted, not modified (1):** `SavedFoodEntryDetail.swift`; the detail became a new file.
- **Listed to check, not modified (6):** `PlainWaterReference.swift`, `FoodLogPolicy.swift`, `FoodConfirmationPolicy.swift`, `FoodLogManagementService.swift`, `FoodLedgerService.swift`, `FoodConfirmation.swift`.
- **Modified, not predicted:** none.

Phase 3 mostly added: the logging service from phase 1 was reused as it was.

## Release gate

Unchanged: no build that can create or log recipes goes to TestFlight or a device until phase 4 has landed, unless the owner decides otherwise; the Debug-only switch keeps Release builds from `main` without the routes. During phase 3, Home and the Health food section (and Copy all's period totals) count a recipe day while the food daily export still refuses it; that inconsistency exists only in Debug builds and phase 4 closes it.

## Gate review record

Blind `architecture-gate` review of this page at `2e7223e3`, 29 November 2026: **PASS WITH CHANGES**, 13 findings, all folded.

| ID | Severity | Finding | Folded as |
|---|---|---|---|
| G1 | High | D14 has three counting paths; marking a recipe as plain water would also change totals and export rules | Scope D14 bullet: one food item predicate on all three paths; never `isPlainWater` |
| G2 | High | A Log retried after the draft changed could drop the change or log twice | Design point 5: pending and recover rule, also for Save changes |
| G3 | Medium | Also update when correcting could overwrite newer recipe edits | Point 7: not offered when correcting; point 6: hidden unless the session's version is the head |
| G4 | Medium | The corrected binding's recipe version was not stated | Point 7: keeps the logged version; marks recomputed against it |
| G5 | Medium | Line rules rebuilt from `ingredientInput` miss amount, conversion and leave-outs | Point 2: `ingredientState` with the session's When |
| G6 | Medium | Contract 6.2's editable amount field and 9.1's wording | Inline field for plain g and mL lines; departures explained, no revision |
| G7 | Medium | Moving the When versions every component | Point 7 states it; tested |
| G8 | Medium | A reopened identical line would carry new record IDs | Point 1: put back to its pinned records |
| G9 | Low | Re-filter exactness; Also update depends on it | Points 5 and 6 |
| G10 | Low | Removed lines on update, app kill, removed recipe | Point 6 |
| G11 | Low | Copy all and background export states during phase 3 | Point 11 |
| G12 | Low | `Entry` citation | Point 9 |
| G13 | Low | Injected IDs and clock | Point 5 |
