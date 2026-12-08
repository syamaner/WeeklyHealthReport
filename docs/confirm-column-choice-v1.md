# Confirm column choice v1 (#502)

Status: **accepted (owner decisions 6 December 2026). P1 implemented 7 December 2026 (read only, no persisted change; amendment in section 14). P2 implemented 8 December 2026 (the switch on pasted text, `pasted-nutrition-label-v3`; amendment in section 15). P3 implemented 8 December 2026 (the switch on the photo routes, `label-photo-ai-v2` and `label-photo-ai-japan-v2`; amendment in section 16). P4 simulator walk done 8 December 2026 (section 17); the owner's device check on real labels is outstanding.** The owner took the recommendation on all five questions (section 12; recorded on [PR 613](https://github.com/syamaner/WeeklyHealthReport/pull/613#issuecomment-7459884571)).
Wireframe: [`designs/confirm-column-choice-v1/Confirm-read-from.html`](designs/confirm-column-choice-v1/Confirm-read-from.html) (three phone frames: default text size, after a switch, and an accessibility text size).

It amends:

- [Pasted label Confirm v1](pasted-label-confirm-v1.md), C8 (servings by default): the default unit now follows the column (decision 2). This amendment is accepted with this document, so a dated note is added to that contract now; the behaviour changes with P1.
- [Pasted nutrition label v1](pasted-nutrition-label-v1.md), section 6.3 ("Which column is stored": the fixed rule becomes the starting column, and the person may switch to another printed amount column), and [Label photo AI pre-fill v1](label-photo-ai-prefill-v1.md) and [Japan v1](label-photo-ai-japan-v1.md), which take the stored column by the pasted rule. These are accepted too. The photo contracts also take their servings default from C8 (label photo v1 section 4.2 item 3 and section 17.20), so the C8 part of their notes lands with P1; the stored-column part of every note lands when the switch ships, with P2 (pasted) and P3 (photo).

It does **not** amend [reader v3](pasted-nutrition-label-reader-v3.md), the photo reading wire or prompts, the serving policies (`pasted-label-serving-v1` to `-v3` and the photo route's own), the conversions, the decline gates or the basis sheet for unheaded tables. Where reader v3 counts rows in "the column that would be stored (v1 section 6.3)", that now means the starting column, the fixed rule's, so its scoring and declines are unchanged.

## 1. Problem

The owner walked label reading on Confirm and found the confusing part was not the values but **which column they came from**: per piece, per serving or per 100 g. A label usually prints two amount columns. Today the app picks one by a fixed rule (per 100 g or per 100 mL when printed, otherwise per serving), mentions it only in the source line near the bottom of Confirm, and lists the other column as "Evidence only" further down. The person then types an amount without knowing whether the values are for 100 g or for one serving, and may convert by hand.

The owner's decision of 5 December 2026 sets the first step (paraphrased; the record is on #502):

1. Confirm says which column was read, for example "Read from: per 100 g".
2. The other columns found on the label are listed beside it, each a one-tap switch.
3. The amount field follows the chosen column: grams for per 100 g, servings or pieces (with their declared weight) otherwise, so nobody converts by hand.
4. Highlighting the column on the photo is out of scope.

## 2. What the readers extract today (baseline at `22f39e1d`)

Every label route already keeps every column it read. Nothing is lost before Confirm; the gap is presentation and one verification rule.

| Fact | Where | Notes |
|---|---|---|
| Every amount column and its basis | `LabelCaptureCandidate.headers` (`NutritionLabelParsing/LabelCaptureCandidate.swift:19`), each a `LabelHeader` (line 112) with `basis` (`per_100g`, `per_100ml`, `per_serving`, `reference_intake`, line 73) and the printed header text | Same shape from the offline Taiwan and UK readers, the AI text reader (`PastedLabelAITextWire`) and the photo wire (`LabelPhotoWire.Header`) |
| Every value in every column | `LabelCaptureCandidate.cells`, each `LabelCell` with `headerID`, `basis` and, for a per-serving cell, the printed serving quantity `servingConversion` | The reference-intake (%) column is read but never an amount column |
| Declared serving size and pack count | `servingSize` and `servingsPerPack` on the candidate (lines 17 to 18) | Serving size has printed text, decimal and unit |
| A per-serving header's own weight | `LabelHeader.servingConversion`; the Japan route reads a header's own exact weight only (`LabelPhotoJapanSource.storedServingWeight`, `LabelPhotoJapanSource.swift:81`) | Japan v1 never borrows a serving line's weight, so 1袋当たり beside a 1袋(45g) line is per 1 count |
| Which column is stored | `PastedLabelStoredColumn.headerID(for:)` (`NutritionLabelParsing/PastedLabelConversions.swift:230`): first per 100 g or mL header, else first per-serving header | Called by every reader: `NutritionLabelTextReader.swift:49`, `UKEnglishLabelTextReader.swift:49`, `PastedLabelAITextReader.swift:96`, `LabelPhotoReader.swift:48` and `:99` |
| The stored column in the record | `stored_header_id` in the pasted manifest (v1, v2), the photo manifest (`label-photo-ai-v1`) and the Japan manifest (`label-photo-ai-japan-v1`) | The source record ID ends `#header=<id>` (`PastedLabelSource.swift:201`) |
| **Verification pins the fixed rule** | `PastedLabelSource.storedBasis(_:)` (`PastedLabelSource.swift:273`) recomputes the fixed rule and throws `invalidManifest("stored column")` unless `stored_header_id` equals it; the photo route delegates to it (`LabelPhotoSource.swift:342`) | So a record whose stored column is not the fixed rule's fails at save (`invalidPastedLabelSource`) and at reopen (`integrityFailure`). **This is the one rule a switch must change.** |
| Other columns on Confirm | `PastedLabelSourceModel.otherColumns` (`PastedLabelSourceModel.swift:316`): "Other column: per serving (每份)", each value "Evidence only" | Never merged into the stored column |
| The basis line | `PastedLabelText.basisLine` (`PastedLabelText.swift:207`), "per 100 g" or "per 100 g · Chosen by you" for the unheaded-table choice | Shown in the source line, not beside the amount |
| Corrections | Bound to the stored column's header (`PastedLabelConfirmation.swift:94`; photo: Correct offered only on stored-column cells, `LabelPhotoSourceModel.swift:262`) | A switch cannot carry them across |

So the readers need **no change**. What changes: which header may be stored, how that choice is recorded and verified, and how Confirm presents it.

## 3. Scope and non-goals

In scope:

- A "Read from" row at the top of Amount eaten on every label route's Confirm (pasted text, offline or AI read; label photo, Taiwan or Japan).
- A one-tap switch to any other printed **amount** column on the same label.
- The amount unit following the chosen column.
- Recording a switch so that save and reopen verify it.

Non-goals:

- The photo highlight of the chosen column (owner: out of this step). The existing "Show on photo" per value is unchanged.
- Mixing columns: values always come from one column; a nutrient printed only in another column stays unknown.
- Inferring a weight that is not printed (no serving weight from a pack weight, no Japan serving line borrowed for a per-serving header).
- Switching to the reference-intake (%) column, ever.
- Changing the basis sheet for tables with no column heading (reader v3 section 3.3); its Change link stays as it is.
- Switching on a saved entry that is reopened for editing (section 5.7).
- Any change to HealthKit (read-only, untouched) or egress (none).

## 4. The journey

1. The person reads a label (paste, photo, screenshot) and reaches Confirm as today.
2. **Amount eaten** now opens with a "Read from" row: "Read from: Per 100 g". Under it, the columns the label prints, as a segmented control at default text sizes ("Per 100 g" | "Per serving, 30 g"), or a list of rows with a tick at accessibility sizes.
3. The amount field's unit follows the selected column: `g` (or `mL`) for a per-100 column; servings for a per-serving column, with "1 serving = 30 g" under the field when the weight is declared.
4. The person taps another column. Values, the Nutrition section and the Log button's energy update at once from that column's printed values. If they had corrected a value or added an estimate, the app asks first (section 5.5).
5. The person enters the amount and taps Log. One Log action, as everywhere.

## 5. States

### 5.1 One amount column

"Read from: Per serving, 30 g" with no switch. Footer: "This is the only column on the label." Amount as today for that column.

### 5.2 Several amount columns

The starting column is the fixed rule's (per 100 g or mL when printed), so the values read by default do not change (decision 2). The other amount columns are listed beside it in printed order. Each option shows its basis label and, for a per-serving column, its declared weight: "Per serving, 30 g". When the printed header text adds something the basis label does not (for example 1個当たり), it is shown as the option's subtitle in the list form and in the VoiceOver hint, never parsed into a new meaning.

**Per-column weight rule (outside Japan).** Today the per-serving basis takes the label-wide serving size and never a header's bracketed weight (`PastedLabelSource.storedBasis`, `PastedLabelSource.swift:273`). This document keeps that and attributes the weight conservatively:

- when the label has **exactly one** per-serving column, that column takes the label's serving size, exactly as today;
- when it has **two or more** per-serving columns (for example per piece and per pack), the serving size cannot be attributed to one of them, so **each is "weight not stated"** (5.3), shown with its printed header text to tell them apart. A rule that reads each header's bracketed weight would be a new, separately approved rule and a change to pasted v1 section 6.3; it is not adopted here (decision 5).

The Japan route keeps its own rule (the header's own exact weight only). The plausibility of a column is never ranked or hinted: the switch must not imply that one answer is likely.

### 5.3 A column without a declared weight

A per-serving column is "weight not stated" when no serving size was read, when the label has two or more per-serving columns (5.2), or, on the Japan route, when its header prints no exact weight of its own. It is offered as "Per serving, weight not stated". Choosing it:

- stores it with basis per 1 count, as the existing case 3 of pasted v1 section 6.3 does (for the two-column case this is a new use of that basis, recorded by the column choice, 8.4);
- opens the amount on servings only; grams are not offered;
- **when no serving size was read**, shows "The label does not state the serving weight, so this column is logged in servings. Add the serving size to log in grams." with the existing serving-size entry ("Entered by you"), which then settles the basis as today;
- **when a serving size was read but cannot be attributed** (two per-serving columns), shows "The label does not say which column its serving size belongs to, so this column is logged in servings." and offers no serving-size entry, because the existing rule allows an entry only when no serving size was read (`PastedLabelSource.servingSizeCorrection`).

A per 100 g column never needs a declared weight. Servings stay available on it only where the existing serving policies already allow them (an exact serving size in the same unit family).

### 5.4 Nutrients printed in one column only

Values never cross columns. When the newly chosen column lacks a nutrient the previous one printed, that nutrient is unknown, never zero, and the Nutrition section says so once: "Fibre is printed only in the per 100 g column, so it is unknown here." Calculated values (kcal from kJ, sodium from salt) are recomputed from the new column's own cells under `pasted-label-conversions-v1`, as for any stored column.

### 5.5 Switching after the person edited values or the amount

- **Corrections, entered values or an added estimate** (a value corrected or entered, a serving size entered, a checked photo value, an estimate merged under [label plus generic estimate v1](label-estimate-merge-v1.md) or any other estimate layer on Confirm that is scaled to the stored basis): these belong to the current column. Switching asks first, in the same pattern as the basis sheet's Change and Read again: title "Use the per serving column?", message "Your corrections to the per 100 g values will be removed.", actions "Use per serving" and "Cancel". Cancel keeps everything. Switching back later does not restore them.
- **Photo checks** ("Matches the photo", "Leave unknown", "I've checked them") on the photo routes are bound to cells of the stored column, so they reset with the column; the dialog names them: "Your checks of the per 100 g values will be cleared."
- **Name, brand, the Fortified? answer and other inline decisions** are about the food, not the column, and are kept (today's `PastedLabelSourceModel` rebuild through `updateNameAndBrand`, `answerFortification` and `rebuild(_:)` keeps them).
- **The amount.** Empty amount: the unit follows the new column. An amount already typed is **kept as typed when the new column accepts its unit** (30 g stays 30 g on a per-serving column with a gram weight, which already accepts grams), so nothing is converted silently and nothing typed is lost. When the new column does not accept the unit (grams on a column without a declared weight; servings on a per-100 column without an exact serving), the amount is cleared and the footer says "Amount cleared: this column is logged in servings." There is never an automatic unit conversion of a typed number.
- **When** and **Save as favourite** are unaffected.

### 5.6 Pasted text and photo routes

The same row, options, copy and rules on both routes. Differences come only from what each route already reads:

| Route | Columns offered | Declared weight of a per-serving column |
|---|---|---|
| Pasted text, offline reader (Taiwan, UK) | Every amount header in the candidate | The label's serving size when it has exactly one per-serving column; otherwise weight not stated (5.2) |
| Pasted text, AI reader | Same | Same |
| Label photo, Taiwan | Same | Same as pasted |
| Label photo, Japan | Same | The header's own exact weight only (Japan v1 simplification); otherwise "weight not stated" |
| Unheaded table (basis chosen by you) | The chosen arrangement's columns; the row reads "Read from: Per 100 g · Chosen by you" and keeps the basis sheet's Change link | As the arrangement says |

### 5.7 Re-log and reopen

- **Re-log** (Recent foods, a favourite, a recipe line): a new entry rebuilt from the stored manifest keeps the column it was saved with and shows "Read from" with the other columns listed, read only, in v1 (decision 3). Pasted v1 section 6.4 says a re-log writes no new evidence; a switch would need new evidence, so v1 keeps that rule closed. The unit picker still offers servings wherever the serving policies allow.
- **Reopening a saved entry** shows "Read from" read only. A different column means different nutrients, so it is a new entry, not an edit.

### 5.8 Blocked and failed states

Unchanged. A declined reading never reaches Confirm. A column that would fail the reading's own usability threshold if it were the stored one (for example fewer than the required mandatory rows read in that column) is not offered: the option shows "Too few values read in this column" and is disabled, with that text in VoiceOver. Today `too_little_read` is checked on the stored column, and on every option of the unheaded-table basis sheet (reader v3 gate finding 15, section 2). That threshold is the Taiwan parser's (5 of the 8 Taiwan mandatory rows); applying it to each printed column is a **new application rule** that P2 must specify and pin with tests. Routes with no such threshold (UK, AI text, Japan) keep every column enabled rather than inventing one.

## 6. Copy

British spelling, plain language, no emoji. Millilitres are written "mL" (#491).

| Place | Copy |
|---|---|
| Row title and value | "Read from" · "Per 100 g" (or "Per 100 mL", "Per serving, 30 g", "Per serving, weight not stated") |
| Unheaded choice | "Per 100 g · Chosen by you" with "Change" (existing) |
| Footer, several columns | "Values come from this column of the label. Tap another column to use its values instead." |
| Footer, one column | "This is the only column on the label." |
| Under the amount, per serving | "1 serving = 30 g" |
| No declared weight | "The label does not state the serving weight, so this column is logged in servings. Add the serving size to log in grams." |
| Nutrient missing in column | "Fibre is printed only in the per 100 g column, so it is unknown here." |
| Ask first | "Use the per serving column?" / "Your corrections to the per 100 g values will be removed." / "Use per serving" / "Cancel" |
| Amount cleared | "Amount cleared: this column is logged in servings." |
| Option not usable | "Too few values read in this column" |
| Re-log and reopen | "Read from: Per 100 g" with footer "Saved with this column. Log it again from the label to use another column." |
| Nutrition header | "Nutrition for 45 g" or "Nutrition for 1.5 servings (45 g)" (existing pattern) |
| Other columns section (existing) | Unchanged wording, but the section lists only columns not selected |

## 7. Accessibility

- **VoiceOver.** The row reads "Read from, per 100 g". Each option is a button: label "Per serving, 30 grams", trait Selected on the current one, hint "Uses this column's values and logs in servings". A disabled option reads its reason. After a switch, VoiceOver announces "Now reading from per serving. Amount in servings."
- **Dynamic Type.** At default to extra-extra-large sizes the options are a segmented control when every label fits; otherwise, and at every accessibility size, they become a list of full-width rows with a tick, each title wrapping onto as many lines as it needs. Nothing is truncated.
- **Targets.** Every option and the Change link are at least 44 pt tall.
- **Not colour alone.** The selected option has a tick (list) or the filled segment with a bold label (segmented), plus the Selected trait; the "Read from" text always names the column in words.
- **Order.** Read from, the options, the amount and When come before the nutrient values, matching the Confirm order of pasted-label-confirm-v1 (food, decision, amount, When, nutrition, source).

## 8. Architecture gate

### 8.1 Responsibilities

| Layer | Change |
|---|---|
| Domain and parsing (`NutritionLabelParsing`, `FoodLedgerDomain`) | **None.** Candidates already hold every column. `PastedLabelStoredColumn.headerID(for:)` stays the fixed rule and names the starting column. |
| Application (`FoodLedgerApplication`) | A pure `LabelColumnOptions` that, from a candidate (and, on the photo routes, the route's weight rule), lists the offered amount columns in printed order with basis, declared weight or "not stated", usability, and the nutrients each prints. A `LabelColumnChoice` value (header ID, offered header IDs, time from the injected `LedgerClock`). The confirmation builders take an optional choice; without one, they write today's manifest bytes. The verifiers accept a recorded choice (8.4). |
| Presentation (`FoodLedgerPresentation`, app) | The Read from row and options, rendered from `LabelColumnOptions` without logic; the view model's switch action, the ask-first dialog, the amount rule of 5.5 and the VoiceOver announcement. One formatter for the column label, reused by the Read from row, the saved entry's source line, the misread report and Developer tools. |
| Infrastructure | None. No new port, store, provider or network call. |

### 8.2 Dependency direction

Presentation calls application; application reads domain types. No new dependency on SwiftUI, HealthKit, GRDB, the network or a clock in domain or application code (the choice's time comes from the existing `LedgerClock`). Parsing is not imported by the application beyond what it imports today. `check-boundaries.sh` needs no new target.

### 8.3 Invariants kept

1. **Food records are versioned and append-only.** A switch changes only the unsaved Confirm. Log writes a new log item and versions exactly as today; nothing saved is rewritten.
2. **Nothing is saved without the person's Log action.** The starting column is a pre-selection for the person to confirm or change, as a suggested panel is; a switch saves nothing.
3. **Unknown is never zero.** A nutrient absent from the chosen column is unknown, never filled from another column and never zero (5.4). Bounds stay bounds.
4. **One resolution, one basis, one column.** No value is copied, averaged or reconciled across columns. The scaling check between columns keeps warning as today.
5. **Values bind to source evidence.** Each stored value cites a cell of the chosen column, a conversion of one such cell, or the person's correction, as the pasted v2 rules define, so the record stays reproducible from Developer tools.
6. **Stored records decode and re-encode unchanged.** Every existing manifest version keeps its bytes and its verification. A record without a switch is written in today's format (8.4).
7. **The serving method follows the stored column and is never chosen separately** (pasted v1 section 6.3): v1 for a per-serving column, v2 or v3 for a per-100 column, the photo routes' own policies likewise.
8. **No medical meaning.** "Read from" is provenance, not advice.

### 8.4 What changes in stored records and exports

Preference was for no persisted change. That is not possible for a truthful switch, because the verifiers require the stored column to equal the fixed rule (section 2). **Decided by the owner, 6 December 2026: option A (decision 1).** The three options considered:

- **A. Decided: record a switch in a new manifest version, written only when the person switched.** `pasted-nutrition-label-v3`, `label-photo-ai-v2` and `label-photo-ai-japan-v2`, each adding one `column_choice` member: the chosen header ID, the offered header IDs and the time. For pasted labels the base shape differs by table: a headed table (today v1, printed headers) and an unheaded table with a basis choice (today v2, empty headers plus `basis_choices`) both need a switch. v3 is therefore the v1 shape plus `column_choice`, with `basis_choices` optional: present, it is verified exactly as v2's `checkBasisChoices` does and the switch is limited to the chosen arrangement's columns; absent, headers must be printed as in v1. The dispatcher (`PastedLabelEvidenceManifest`) gains a third case read by the `version` probe as today. The photo routes verify the stored column by projecting their manifest to a pasted manifest and calling `PastedLabelSource.storedBasis` (`LabelPhotoSource.swift:342`, and the Japan route likewise); the projection must carry `column_choice` into a pasted v3 projection, or the check fails "stored column". P2 and P3 pin both with contract test 4. Verification: when `column_choice` is present, `stored_header_id` must equal its header, which must be an offered amount header (never reference intake) appearing exactly once; when absent (all existing versions), the fixed rule applies unchanged. An unswitched save keeps writing today's version byte for byte, so existing goldens and every stored record are untouched. The manifest is text in the existing evidence payload, so there is **no database migration, no new table or column, and no export schema change**.
- **B. Relax the existing versions' verification** to accept any amount column. No new version string, but it changes what closed versions admit, loses the explicit record that the person chose, and a record written this way would fail integrity in any older build. Not chosen.
- **C. No persisted change: switch the unit only.** Values would still come from the fixed column and the "per serving" option would only change the amount unit. Confirm could then not truthfully say "Read from: per serving". Not chosen.

**Exports (decision 4).** The Daily JSON export already carries each entry's `basis` (for example `{"kind": "per_100_g"}` or a per-serving portion), so a switched column is visible there with no change. `basis` is the shape of the current export contract ([food daily export v2](food-daily-export-contract-v2.md), the example near line 136). `basis_origin` keeps its meaning (`chosen_by_you` only for the unheaded-table basis choice, [food daily export v1](food-daily-export-contract-v1.md) lines 92 and 170): `PastedLabelEvidenceManifest.basisOrigin` must read "chosen" only when `basis_choices` is present, never from the manifest version, so a v3 headed switch never emits `chosen_by_you` and a v3 unheaded record still does. An export golden for a switched entry pins this. Decided: no export change (decision 4). Health report, Copy all and the intake summaries read the logged nutrients and are unaffected.

### 8.5 Extension axes

- **Routes:** a future label route (for example a label read from a product page) offers the switch by producing a `LabelCaptureCandidate` and its weight rule; Confirm needs no change.
- **Column kinds:** a new basis would be one case in the column label formatter and in `LabelColumnOptions`; correctness, provenance and verification rules stay closed.
- Not an axis: the rule that values never cross columns, the starting-column rule and the serving methods.

### 8.6 Contract tests

1. `LabelColumnOptions` on synthetic candidates: one column; per 100 g plus per serving; per 100 mL plus per serving; two per-serving columns with different weights; a per-serving column without weight; the reference-intake column never offered; printed order kept; a column failing `too_little_read` disabled.
2. Weight rules: Japan uses the header's own weight and never a serving line's; elsewhere one per-serving column takes the serving size, two per-serving columns plus a serving line are both weight not stated (per 1 count, servings only, no serving-size entry), and a weightless column beside a printed serving size is never given that size.
3. Builder: no choice yields today's manifest bytes for every route (golden equality); a choice yields the new version with `column_choice`, stored values only from that column, conversions from its cells only, basis and serving method from that column.
4. Verification: a v3 record (headed, and unheaded with `basis_choices`) and a photo v2 record on each photo route, through its pasted projection, with a valid choice pass save and reopen; a choice naming reference intake, an unknown header, a header not offered, or a `stored_header_id` that differs from the choice fails (`invalidPastedLabelSource` at save, `integrityFailure` at reopen); every existing version still verifies as before (frozen fixtures).
5. Round trip: each new manifest version decodes and re-encodes byte for byte; the dispatcher's version list is append-only.
6. Unknown never zero: a nutrient printed only in the previous column is unknown after a switch.
7. View model: switch with no edits applies at once; with corrections or an estimate asks first and Cancel keeps all; name, brand and the Fortified? answer survive; the amount rule of 5.5 (empty, kept, cleared) with the footer text.
8. Re-log and reopen: Read from shown read only with the saved column; no switch offered.
9. Cross-surface: one switched entry renders the same column label on Confirm, the saved entry, the misread report and Developer tools.
10. Opening unit (replaces pasted label Confirm tests 9 and 20 at P1): on pasted text, photo Taiwan and photo Japan, a per 100 g label with an exact serving opens on g with the amount empty, a per 100 mL label opens on mL, a per-serving stored column opens on servings, and a reopened entry or a query amount keeps its unit.
11. UI test on the simulator: paste a synthetic two-column label, switch, check the amount unit and the Nutrition header, Log, reopen.

## 9. Wireframe

[`designs/confirm-column-choice-v1/Confirm-read-from.html`](designs/confirm-column-choice-v1/Confirm-read-from.html) is a standalone page in the visual language of the UX revamp's `Confirm.dc.html` (native grouped style, 390 pt frame), opened directly in a browser. It shows:

1. **Default size:** Read from per 100 g, the segmented switch, amount 45 g, Nutrition for 45 g, the other column listed in Source.
2. **After switching to per serving:** amount 1.5 servings with "1 serving = 30 g", values from the per-serving column, a fibre note.
3. **Accessibility size (AX3):** the options as full-width rows with a tick, titles wrapping, every target 44 pt or more.

All names and values are invented placeholders. Like every wireframe in `docs/designs/`, it is design input and authorises no capability.

## 10. Phased implementation outline

| Phase | Content | Persisted change |
|---|---|---|
| P0 | This document, owner decisions, architecture gate | None |
| P1 | `LabelColumnOptions` and the column label formatter; Read from row on every label route, read only (the starting column and the list of other columns), with the amount unit following the column (decision 2); contract tests 1, 2, 8 and 10 (section 14) | None |
| P2 | The switch on pasted text: `LabelColumnChoice`, builder and verifier for `pasted-nutrition-label-v3`, the ask-first dialog and the amount rule; contract tests 3 to 7 | New manifest version, written only on a switch (Q1 option A) |
| P3 | The switch on the photo routes: `label-photo-ai-v2` and `label-photo-ai-japan-v2`; photo check resets | Same |
| P4 | Journey QA on the simulator against the wireframe, device check by the owner on real labels | None |

P1 is useful on its own: it answers the confusing part (which column) before any persisted change.

## 11. Risks

- **Wrong column chosen by the person.** It is their assertion, recorded and shown with the entry; a nutrient left out of a column is unknown, never invented. The scaling check still warns when the columns disagree.
- **Rounding between columns.** Per-serving values are often rounded independently of per-100 values, so the same amount can give slightly different totals by column. This is the label's own arithmetic; the app shows whichever column was read and never reconciles them.
- **Corrections lost on a switch.** Mitigated by asking first.

## 12. Owner decisions (6 December 2026)

The owner took the recommendation on each question (recorded on [PR 613](https://github.com/syamaner/WeeklyHealthReport/pull/613#issuecomment-7459884571)). References to decisions 1 to 5 elsewhere in this document point here.

1. **How to record a switch (8.4). Decided: option A.** A new manifest version per route, holding the chosen column and written only when the person switches, so existing records and today's saves keep their bytes; no database or export schema change.
2. **Starting column and default unit. Decided: the fixed rule's column** (per 100 g or mL when printed), with the amount in grams (mL). This replaces C8's servings default in the pasted label Confirm contract (amendment note added there); servings stay in the unit picker where the serving policies allow them.
3. **Switching on re-log. Decided: read only in v1.** Re-log shows the column without the switch, which keeps pasted v1 section 6.4's no-new-evidence rule.
4. **Exports. Decided: no change.** `basis` already records the column, and `basis_origin` comes from `basis_choices`, never from the manifest version.
5. **Two per-serving columns (for example per piece and per pack). Decided: both are "weight not stated"** and logged in servings. A rule reading each header's bracketed weight is not adopted.

## 13. Self-check

Each `file:line` citation in section 2 was reopened at `22f39e1d` on 6 December 2026. A blind invariant review ran at `a648caba` (PASS WITH CHANGES, one High, four Medium, four Low, one Info). Folded: the per-column weight rule (5.2, 5.3, 5.6, test 2, Q5); the pasted v3 shape for headed and unheaded tables and the dispatcher (8.4); `basis_origin` derived from `basis_choices`, not the version, with the export v2 citation (8.4); the photo projection carrying the choice (8.4, test 4); the reader v3 citation and per-route threshold (5.8); the reader v3 starting-column note (header); the rebuild method names (5.5); the serving method wording (8.3); P1 depending on Q2 (section 10; dependency removed once decision 2 was taken). Not traced: that Health report, Copy all and the intake summaries are unaffected (they read logged nutrients in the existing shape). At `2075edc6` the owner's decisions were folded (status, section 12, 8.4, the C8 amendment note in the pasted label Confirm contract); a second blind invariant review there returned PASS WITH CHANGES (three Medium, four Low, one Info), all folded: the photo contracts' C8 note lands with P1, the C8 note names the superseded items and keeps the empty amount, an opening-unit contract test (test 10), wording updated for an accepted document, and Q pointers renamed to decisions.

## 14. Amendment at P1 (7 December 2026)

P1 is delivered under #502 with no persisted change: no manifest version, no switch, and stored records, exports, goldens and `PastedLabelSource.storedBasis` are untouched. The C8 amendment in [pasted label Confirm v1](pasted-label-confirm-v1.md) is in force from this phase, with dated notes in [pasted nutrition label v1](pasted-nutrition-label-v1.md) (status note, test 53), [label photo v1](label-photo-ai-prefill-v1.md) (4.2 item 3, 17.20) and [Japan v1](label-photo-ai-japan-v1.md). These points refine the document for a read-only phase; none changes a decision in section 12.

1. **Copy without a switch.** P1 cannot truthfully ask for a tap, so the several-columns footer is "Values come from this column of the label." and the re-log and reopen footer is "Saved with this column."; the other columns are listed under "Also on the label" as plain rows (title, and "Printed: …" when the header adds something), not as a segmented control or tappable list. Section 6's full footers, the switch control of section 7 and the post-switch VoiceOver announcement arrive with P2 (pasted) and P3 (photo).
2. **The starting column's weight is the weight its values are scaled by.** `LabelColumnOptions` reads the selected column's weight from its stored basis, so a serving size the person corrected or entered is shown, and a label with two or more per-serving columns and no per 100 column keeps today's starting basis (the label's serving size, pasted v1 section 6.3). Section 5.2's "weight not stated" rule for two or more per-serving columns applies to the other columns listed and, from P2, to a column the person switches to; it never changes what is stored without a switch.
3. **Input type.** `LabelColumnOptions` takes the stored candidate (`PastedLabelManifest.Candidate`, an application type) rather than the parsing `LabelCaptureCandidate`, so the application imports nothing new from parsing (8.2). The Japan weight rule calls `LabelPhotoJapanSource.storedServingWeight` for each per-serving header.
4. **Tests moved.** Test 1's disabled `too_little_read` option moves to P2 with the per-column threshold rule that section 5.8 already gives to P2; P1 offers no option, so it has no usability field. Test 9 (cross-surface for a switched entry) moves to P2 and P3, since no switched entry exists before them; at P1 the new formatter names the column in the Read from row only, and the source line, misread report and Developer tools keep `PastedLabelText.basisLine` unchanged. Test 11 (switch on the simulator) is P2's.
5. **Re-log detection.** The row says "Saved with this column." whenever Confirm is not showing a new reading (a re-log, a favourite or a reopened entry): the view passes whether its label source is a new reading, and a reopened state always counts as saved.
6. **Approximate serving sizes and printed headers.** A per-serving column given the label's serving size (5.2) reads "Per serving, about 30 g" unless the pasted serving reading (v2, pasted label Confirm 6.3, or v3, reader v3 5.6) finds the printed size exact and neither finds an approximation or a range; a line neither reading can locate is never shown as exact. The selected column names the weight its values are scaled by: "about" when that is the uncorrected printed serving size read this way, and exact when the manifest records the person's serving-size correction or entry, even to the same number. The selected column also shows its printed header ("Printed: …") when it adds something, as the other columns do, so two weightless per-serving columns stay distinguishable. Scaling and stored records are unchanged.

## 15. Amendment at P2 (8 December 2026)

P2 delivers the switch on the pasted text route (offline Taiwan and UK readers; the AI text route is closed under D38 and never reaches Confirm). The photo routes keep P1's read-only row until P3, and their pasted projection (`LabelPhotoSource`, `LabelPhotoJapanSource`) still builds a v1 projection, so their verification is unchanged. This section is the phase's architecture gate; it specifies the two rules section 5.8 and section 5.5 left to P2, and refines copy. None changes a decision in section 12.

### 15.1 Responsibilities

| Layer | P2 change |
|---|---|
| Domain, parsing | None. `PastedLabelStoredColumn.headerID(for:)` stays the fixed rule and names the starting column. |
| Application | `LabelColumnChoice` (header ID, offered header IDs, whole milliseconds from the injected clock). `PastedLabelManifestV3` and the third dispatcher case. `LabelColumnOptions` gains each option's usability (15.3) and the offered list. `PastedLabelSource` verifies a recorded choice (15.4). `PastedLabelReview` carries the choice and the chosen column's conversions; `PastedLabelConfirmation.switchColumn(to:in:)` builds it. A pure amount rule, `LabelColumnSwitchAmount` (15.6). A consumer-owned port, `PastedLabelColumnConverting`, computes `pasted-label-conversions-v1` for a chosen column (the arithmetic stays in parsing, decision 10 of pasted v1). |
| Infrastructure | `NutritionLabelConversionChecker` (FoodLabelTextCapture) also adopts `PastedLabelColumnConverting`, in its own file `NutritionLabelColumnConverter.swift` so the pinned reader adapter is unchanged, calling `PastedLabelConversions.conversions(for:storedHeaderID:)` on that column's cells. No store, provider or network. |
| Presentation | The switch control in the Read from row (segmented buttons when every title fits, a ticked list otherwise and at every accessibility size), the ask-first dialog, the amount footer, the post-switch announcement, the "printed only in" note, and the column label on the saved entry, the misread report and Developer tools for a switched entry. |

Dependency direction is unchanged: presentation calls application, application reads domain, the adapter implements an application port. `check-boundaries.sh` needs no new target.

### 15.2 Manifest v3 and when it is written

`pasted-nutrition-label-v3` is v1's members, `basis_choices` optional (never empty when present) and `column_choice: {"header_id", "offered", "at"}`. It is written **only when the stored column differs from the fixed rule's column**. Choosing the starting column again removes the choice, so the save is exactly today's v1 (headed) or v2 (unheaded) bytes. A Change on the basis sheet after a switch starts again from the fixed rule, as any new arrangement does. The dispatcher's version list is append-only: v1, v2, v3. The admitted pipelines for v3 are parser v3 with checks v1 (no `basis_choices`) and parser v3 with checks v2 (with `basis_choices`); the arithmetic version must match which one applies.

### 15.3 The per-column usability rule (section 5.8)

Offered columns are the candidate's amount headers in printed order, less any column that fails this rule; the starting column always passes it, because the parser declines the reading otherwise.

- It applies when the candidate's language is `zh-Hant`, the same condition under which parser v3 applies `too_little_read` (reader v3 section 3.7).
- A column fails when fewer than **5** of the **8** Taiwan mandatory rows (`energy_kcal`, `protein`, `fat`, `saturates`, `trans_fat`, `carbohydrate`, `sugars`, `sodium`) have a printed cell in that column; a kJ cell counts as energy, and a calculated value is never a cell. These are parser v3's own constants, copied into the application (which never imports parsing) and pinned to the parser's values by a drift test.
- Any other language (the UK reader's `en`) keeps every amount column enabled.

A failing column is shown disabled with "Too few values read in this column" and is not in `offered`; verification recomputes `offered` with the same rule, so a record naming a failing column fails.

### 15.4 Verification of a recorded choice

When `column_choice` is present: `stored_header_id` equals its header; the header appears exactly once among the headers, is an amount header (never reference intake), is in `offered`, and differs from the fixed rule's column; `offered` equals the offered list of 15.3; `at` is no later than the evidence's capture. `basis_choices` present is verified exactly as v2's; absent, every amount header must be printed, as v1's. Corrections, entries and conversions already bind to `stored_header_id`, so they are from the chosen column only. All existing versions keep their verification (the fixed rule).

**Basis of a chosen per-serving column (5.2, 5.3).** With exactly one per-serving amount column, as today (a corrected or entered serving size, else the label's serving size, else per 1 count). With two or more, the label's serving size cannot be attributed: the basis is per 1 count, and a serving-size *correction* of the printed size is refused; an *entry*, allowed only when no serving size was read, still settles the basis as today. Unswitched records keep today's rule (P1 amendment, item 2). Confirm does not offer the correction of a printed serving size in that state (`LabelColumnOptions.servingSizeNotAttributable`), so the person never meets the refusal.

**Flags after a switch.** `flags_shown` keeps the reading's gate flags less those the new column's calculated values satisfy. A cell flag of another column stays: Confirm shows it after the switch as on any reading ("Not read: …, <column>. The other column is evidence only.", `PastedLabelSourceModel.otherFlags`), so `flags_shown` matches what was shown and is not filtered further.

### 15.5 The ask-first trigger (section 5.5)

Switching asks first when the source holds any correction record (a value corrected or entered, a serving size or servings per pack entered or corrected: every one is bound to the stored column), when a label estimate is chosen, or when Confirm enrichment holds nutrient suggestions. Otherwise it switches at once. Cancel keeps everything. Name, brand, the Fortified? answer, When and Save as favourite are kept.

### 15.6 The amount rule (section 5.5)

`LabelColumnSwitchAmount` decides from the amount before the switch and the new column. An empty amount takes the new column's opening unit (decision 2). A typed amount is kept when the new column accepts its unit: grams on a per 100 g column or on a per-serving column with a gram weight, millilitres likewise, servings wherever the label serving policies offer them for that column. Otherwise the amount is cleared, the unit follows the new column, and the footer names that unit: "Amount cleared: this column is logged in servings." (section 6), or "… in grams." / "… in millilitres." for the reverse case, which section 6 did not word. Typed text that is not a number ("1/") counts as a typed amount: it is kept with its own message, or cleared with the footer, never erased silently.

### 15.7 Copy and accessibility refinements

- The several-columns and saved footers take section 6's full wording on the pasted route; the photo routes keep P1's until P3.
- The ask-first message keeps section 6's wording for corrections; when only an estimate would be removed it reads "Your estimates to the per 100 g values will be removed.", and with both "Your corrections and estimates to the per 100 g values will be removed."
- The note under the amount for a weightless column is section 5.3's, by reason (not read, or not attributable), in place of the older servings-only caption.
- After a switch VoiceOver announces "Now reading from per serving. Amount in servings." (the basis in words, then the amount unit after the rule).
- The "printed only in" note names every nutrient the previous column printed and the new one does not, once, in one sentence. A nutrient the person enters afterwards leaves the note; removing the entry brings it back.
- Cross-surface (test 9): a switched entry shows "Read from: <column>" through the one column formatter on Confirm, on the saved entry, in the misread report, and in the Developer tools line written at the switch. Developer tools holds one current column line: a later switch replaces it, and a return to the starting column (no choice) removes it. Unswitched entries keep today's saved entry and report text unchanged.

### 15.8 Contract tests

P2 runs tests 1 (the disabled option), 3 to 7, 9 for pasted text, and 11. Test 11 runs as an app-hosted test on the simulator through the composition root and the real reader (the project has no XCUITest target): paste a synthetic two-column label, switch, check the amount unit and the Nutrition header, Log and reopen.

### 15.9 The reader v3 and UK freezes

Manifest v3 is a new version beside the frozen manifest v2, so the reader v3 freeze (reader v3 section 12.1) allows re-pinning the pinned application files it touches (`LabelReading.swift`, `PastedLabelSource.swift`, `PastedLabelConfirmation.swift`, `PastedLabelBasisChoice.swift`, `PastedLabelManifestV2.swift`) with pins 1 and 2 unchanged; the re-pin is recorded there. The UK freeze (`UKReaderFreezeTests`, UK v1 P3 section 1) pins the same files and every file of `FoodLabelTextCapture`, so it re-hashes them and gains the new adapter file `NutritionLabelColumnConverter.swift`, recorded as its third re-pin. No parser, alias, checks, serving, identity or policy version changes, no reading changes, and the pinned reader adapter is untouched, so no fresh set is needed.

## 16. Amendment at P3 (8 December 2026)

P3 delivers the switch on both label photo routes: the Taiwan route (`label-photo-ai-v1`; a switch writes `label-photo-ai-v2`) and the Japan route (`label-photo-ai-japan-v1`; a switch writes `label-photo-ai-japan-v2`). It reuses P2's pieces (`LabelColumnChoice`, `LabelColumnOptions` with the usability rule of 15.3, `LabelColumnSwitchAmount`, the `PastedLabelColumnConverting` port and its adapter, the ask-first dialog, the amount footer and the announcement) and forks none of them. This section is the phase's architecture gate: it says what "photo check resets" means and how the photo verifiers accept a recorded choice. None of it changes a decision in section 12.

### 16.1 Responsibilities

| Layer | P3 change |
|---|---|
| Domain, parsing, photo reading and capture | None. No wire schema, instruction, mapping, gate, arithmetic, attention, serving, route or locator version changes, nothing is sent again, and no file pinned by `LabelPhotoFreezeTests`, the reader v3 freeze or the UK freeze changes. |
| Application | `LabelPhotoManifestV2` and `LabelPhotoJapanManifestV2`: each the frozen v1 codec's members (its nested types called, not copied) plus `column_choice`. Two dispatchers, `LabelPhotoEvidenceManifest` and `LabelPhotoJapanEvidenceManifest`, read a stored manifest by its `version` (v1 through the frozen codec, v2 through the new one). `switchColumn(to:in:)` on `LabelPhotoConfirmation` and `LabelPhotoJapanConfirmation`, each with an optional `PastedLabelColumnConverting` (without one no switch is offered). The two verifiers accept v1 and v2 evidence (16.4). A servings reader for a Taiwan v2 manifest (16.5). The saved entry detail, `LabelColumnOptions.confirmation`, label admission and the archive's Japan content rule read v2. |
| Infrastructure | No new port, store, provider or network call. The composition root passes the existing `NutritionLabelConversionChecker` to the photo builders as their column converter, as P2 did for pasted text. |
| Presentation | The Read from switch on the photo Confirm, through the same row. `FoodConfirmationViewModel`'s switch takes any source conforming to a small presentation protocol (`LabelColumnSwitchingSource`), so the pasted and photo source models share one dialog, amount rule and announcement. The photo source model's switch and its "printed only in" note, the saved entry's "Read from" line for a switched photo entry, and a Developer tools "Label photo" line. |

Dependency direction is unchanged: presentation calls application, application reads domain, the adapter implements an application port. `check-boundaries.sh` needs no new target.

### 16.2 The v2 manifests and when they are written

`label-photo-ai-v2` is every member of `label-photo-ai-v1` with the same name, type and rule, plus `column_choice: {"header_id", "offered", "at"}`; `label-photo-ai-japan-v2` is every member of `label-photo-ai-japan-v1` plus the same member. Strict keys and canonical bytes as in v1; `basis_choices` stays empty on the Taiwan route. A v2 manifest is written **only when the stored column differs from the fixed rule's column**: choosing the starting column again removes the choice, so that save is today's v1 bytes. The release's schema version names the evidence version (`label-photo-ai-v2:taiwan_nutrition_labelling`, `label-photo-ai-japan-v2:japan_nutrition_labelling`); the pipeline strings and their admitted lists are unchanged; the source record ID ends `#header=<chosen header>`. Each dispatcher's version list is append-only (v1, v2). The new versions are text in the existing evidence payload: no migration, no table or column and no export schema change (decision 4). An archive holding Japan v2 evidence needs food contract 15, as one holding Japan v1 evidence does.

### 16.3 What "photo check resets" means

A switch rebuilds the review from the same reading. Nothing is read again or sent: the image, the request record, the reply and its wire text, the locator's records and the reading are kept byte for byte. The switch then:

1. **Clears every resolution and every correction or entry**, whichever column its item is in: Matches the photo, I've checked them, Leave unknown, corrected and entered values, a serving size or servings per pack the person entered or corrected, and on the Japan route every entered salt conversion and correction binding. On the Taiwan route the attention set covers every column, and a value checked or left unknown under one column would otherwise silently decide the stored values of another; on the Japan route the set itself depends on the stored column. So all of them reset, and switching back restores none.
2. **Recomputes the attention set** with the route's frozen rule for the new stored column (Taiwan: the same items, all unresolved again; Japan: the new column's items). Log is disabled, with the pinned bar, until every item is resolved again, exactly as after a new read.
3. **Takes the new column's conversions** (`pasted-label-conversions-v1` through the P2 port; on the Japan route filtered by the same `conversionAdmitted` rule the mapping applies). `flags_shown` and `checks_failed` stay the reading's: the attention rules read them, and on the photo routes they were never filtered by column.
4. **Keeps** the name, brand, the Fortified? answer, When, Save as favourite and the photo pane.

The ask-first dialog (5.5, 15.5) appears when the review holds any resolution or correction, when a label estimate is chosen, or when Confirm enrichment holds nutrient suggestions. Its message keeps P2's sentence for corrections and estimates, and adds section 5.5's "Your checks of the per 100 g values will be cleared." when a value was checked or left unknown; with both, the two sentences are shown together. Cancel keeps everything.

On the Japan route a value may be entered for an unread cell only in the stored column (Japan section 6). Unread cells stay in the column the mapping put them in, so after a switch they can be checked or left unknown but not entered; the person can switch back to enter one.

### 16.4 Verification of a recorded choice on the photo routes

- The manifest evidence's capture-method version is the manifest's own (v1 or v2), and each route's verifier refuses the other route's versions, as today.
- **With `column_choice`**, 15.4's rules apply, computed on the photo manifest's own candidate, before Leave unknown takes cells out of the projection, so a later Leave unknown cannot change what was offered: `stored_header_id` equals the choice's header, which appears once, is an amount header (never reference intake), is in `offered` and is not the fixed rule's column; `offered` equals `LabelColumnOptions.offeredHeaderIDs` (the 15.3 rule: a Taiwan photo reading is `zh-Hant`, so `too_little_read` applies per column; a Japan reading is not, so every amount column is offered); and the reply's completion time is no later than `at`, which is no later than the capture, as for the attention records.
- **The projection carries the choice.** The verifier projects a v2 manifest onto a pasted `pasted-nutrition-label-v3` with `column_choice` and no `basis_choices`, and calls `PastedLabelSource.storedBasis` on it (contract test 4). On the Taiwan route every header is projected, so 15.4's basis rule applies unchanged: a chosen per-serving column among two or more is per 1 count, and a correction of the printed serving size is refused, so Confirm does not offer that correction. On the Japan route the weight is rule A (Japan section 5): a per-serving column's own exact header weight, else per 1 count, never the label's serving size, so the attribution problem of 5.2 does not arise there. The Japan projection therefore keeps only the chosen column among the per-serving columns (the other per-serving headers and their cells leave the in-memory projection; they never hold a stored value), and the shared rule gives the chosen column its own header weight.
- **The Japan mapping check** "the serving line has an amount beside a per-serving stored column only when it states that column header's exact weight" mirrors the mapping, which decided by the fixed rule's column. With a choice it is checked against the fixed rule's column; on a v1 record the two are the same column, so v1 verification is unchanged.
- **Without `column_choice`** (every v1 record) the fixed rule applies exactly as before, and v1 records verify as before (frozen fixtures and goldens).

### 16.5 Servings

The serving methods are unchanged and still follow the stored column (8.3 item 7); no new method version is recorded. `label-photo-serving-v1` reads a v2 manifest through a new, unpinned reader that projects it as the verifier does and calls the frozen policy's own functions (`serving(_:basis:)`, `wholePack(_:)`), never a copy; the composite `LabelServingPolicy` asks it after the frozen v1 reader, and a stored `label-photo-serving-v1` conversion verifies through either. The frozen `label-photo-serving-japan-v1` reads its manifest through `LabelPhotoJapanSource.manifest(_:candidate:)`, which is not pinned and now also returns a v2 manifest's v1 members; for a per-serving stored column that policy returns the stored basis's own serving, and the whole pack stays offered only beside a per 100 column (Japan rule B).

### 16.6 Copy and accessibility

Section 6's full footers ("Tap another column to use its values instead.", "Saved with this column. Log it again from the label to use another column.") now apply on every label route, including a re-log or a reopened photo entry. The announcement, the amount footer, the disabled option's reason and the "printed only in" note are P2's, through the same formatter; on the photo routes the note sits above the values in "Nutrition from the photo". Correct follows the stored column, so after a switch it moves to the new column's values.

### 16.7 Cross-surface (test 9 on the photo routes)

A switched photo entry shows "Read from: <column>" through the one column formatter on Confirm, on the saved entry and in a Developer tools "Label photo" line written at the switch (one current line: a later switch replaces it and a return to the starting column removes it). After a switch the line is rewritten whenever the source rebuilds, so a later serving-size correction shows there as it does on Confirm; the pasted text route's "Pasted label" line follows the same rule. The photo routes have no misread report, so that surface does not apply. Unswitched photo entries keep today's saved entry text.

### 16.8 Contract tests

P3 runs, for both photo routes where they apply: test 1's disabled option (Taiwan photo); 3 (no choice yields today's v1 bytes, compared with a manifest built by hand; a choice yields v2 with stored values, conversions, basis and serving method from that column only); 4 (save and reopen through the v3 projection, and the refusals: reference intake, an unknown header, a header not offered, a `stored_header_id` that differs from the choice, the fixed rule's column recorded as a choice); 5 (v2 round trip byte for byte; append-only version lists); 6 (a nutrient printed only in the previous column is unknown); 7 (view model: with nothing resolved the switch applies at once, with checks or corrections it asks first and Cancel keeps all, name, brand and Fortified? survive, every resolution and correction clears, the amount rule); and 9 above. Test 11 for a photo runs as an app-hosted test on the simulator through the composition root's photo builders.

### 16.9 The starting column on the photo routes

15.3's "the starting column always passes" holds for pasted text only, because the pasted reader declines a reading whose starting column fails the usability rule. The photo readers do not apply `too_little_read` to the starting column, so a Taiwan photo can start on a sparse column (fewer than 5 of the 8 mandatory rows). The starting column is therefore always offered on the photo routes, however little it holds: the builders allow a return to it, and that return writes today's v1 record, so verification is unaffected. `offered` and the verifier's recomputation keep the 15.3 rule unchanged; it governs only the columns a choice may record.

### 16.10 An older build

A switched photo entry restored onto a build from before P3 decodes, but its v2 manifest fails verification when the entry is reopened, as P2's pasted `pasted-nutrition-label-v3` does; there is no schema bump, per decisions 1 and 4.

### 16.11 Freezes

No pinned file changes: the v2 codecs, the dispatchers and the Taiwan servings reader are new files beside the frozen v1 codecs and policies, and `PastedLabelSource.swift` and `PastedLabelConfirmation.swift` are called, not edited. No fresh reading set is needed, because no reading, wire, prompt or rule version changes.

## 17. P4 journey walk (8 December 2026)

The `journey-qa` role walked Confirm in the iPhone 17 Pro simulator at main `ca6e2406`, with synthetic labels only: pasted text (a headed two-column label and an unheaded table through the basis sheet), the Taiwan label photo through the scripted transport (`-LabelPhotoRoute answer`, no network, placeholder key) and the Japan photo route. Simulator runs prove software behaviour only; they are not a device check.

Passed on every route reached: "Read from" names the column and the other columns are offered; a switch with nothing to lose applies at once, and one with corrections or photo checks asks first with the section 6 copy, Cancel keeping everything; values, amount and unit follow the column; Log saves and reopening shows the chosen column with "Also on the label" and the saved footer; an unswitched save is unchanged; the photo route's Developer tools line names the switch; at the largest accessibility size the choice becomes a full-width list that wraps without truncation, as in wireframe frame 3; selection never relies on colour alone; targets are at least 44 pt; copy is British English with no emoji.

One defect was fixed in this phase: the caption "1 serving = 30 g" (section 4 step 3, the section 6 copy table and wireframe frame 2) was missing. It now shows under the amount whenever the amount is in a label's servings and the serving's weight or volume is declared, with a spoken form ("1 serving is 30 grams") and the 14.6 "about" kept for an approximate printed serving size ("1 serving = about 30 g"), and hides while the amount is in grams or mL or a measured weight is being entered. It is presentation only: no stored value, manifest or rule changes. The fix was not walked again in the simulator; view-model and presentation tests cover it, and the device check will show it on screen.

Not reached, and why:

- A two-column Japan Confirm: the scripted Japan reply and its sample image carry one header, so the Japan route was seen with its one-column footer only. The device check covers it.
- The Developer tools line after a pasted-text switch: the pasted reader's lines clear when the paste screen closes, and Settings cannot open over Confirm. The line is covered by the P2 presentation tests.
- Live VoiceOver: no accessibility-tree tool for the simulator was available; the labels were checked in source.

Low findings left as they are, with the reason:

- The nutrition header reads "Nutrition for amount eaten / For 45 g eaten" where frame 2 shows "Nutrition for 1.5 servings (45 g)", and the guidance, Whole pack and measured weight rows sit between "Read from" and the amount field; a "Printed:" subtitle shows at the default size. These are existing Confirm layout, shared by routes outside this contract; the wireframe is design input (section 9), and moving them is a separate Confirm layout change.
- On an unheaded label the basis sheet's Change link sits in the "From pasted label" section rather than in the "Read from" row. Section 3 says the link "stays as it is", and the existing link is where it always was; the state table's "keeps the basis sheet's Change link" is read as keeping that link, so this stands.
- The saved entry's source line differs by route ("Read from: Per serving, 30 g" on a switched pasted entry, "From a label photo · per serving (30 g)" on a photo). Both name the column; aligning the wording is a copy follow-up, not a rule.
- The crop screen truncates its title and buttons at the largest accessibility size. It comes before Confirm and this contract does not change it; it is recorded for a separate fix.
