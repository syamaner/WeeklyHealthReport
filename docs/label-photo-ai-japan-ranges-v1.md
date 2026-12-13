# Japanese label photos: printed ranges (v1)

Status: **contract, 12 December 2026. Decided by the owner on 12 December 2026: R1 to R5 as recommended.** The architecture gate returned FAIL on the first draft; its 14 required changes are applied here (section 12); re-check PASS WITH CHANGES (12 December 2026), its six changes applied (section 12). It amends [Japanese label photos v1](label-photo-ai-japan-v1.md) decision J7 ("printed ranges are not read in v1") and touches nothing on the Taiwan route.

## 1. Problem

Japanese labels may print a nutrient as a range, for example 食物繊維 0.5～1.2 g. Under J7 the cell stays unread (`value_not_read`), the row is an unread attention item and the person must type one number. That discards what the label says or makes them invent a midpoint, so the record holds the person's guess where the label printed a lower and an upper limit. In the J4 development run, 1 of the 20 photos printed fibre this way (the model returned `0~1.0g`), and mapping v1 left it unread.

## 2. Scope

**In:** cells on the Japan route whose nutrient is a ledger key or a conversion source (食塩相当量), in an amount column (not a reference intake % column), whose whole printed text is one range in the grammar of R4.

**Not in:** the Taiwan route, the pasted text routes and every frozen file; serving lines and servings per pack printed as ranges (R3); approximate words (約, 程度, 前後, 以上); 糖質 and unrecognised rows, which stay plain unread cells; kJ to kcal conversion of a range (none runs).

## 3. Owner decisions

| # | Question | Decision (as recommended) |
|---|---|---|
| R1 | How a range is stored | **A closed two-sided bound** (`NutrientValue.bounded`, both ends closed, origin `measured`, provenance `user_verified_panel`) holding the label's two figures. The domain admits this shape (`Nutrition.swift:311-313`, `:434`). A midpoint would be the app inventing a value the label does not print; keeping one end discards the other. |
| R2 | 食塩相当量 printed as a range when sodium is not printed | **Convert both ends** with the frozen `salt_to_sodium_v1` (2.5): the lower end with comparator `>=` (rounds down) and the upper end with `<=` (rounds up), the outward rounding the frozen rule already has (`PastedLabelConversions.swift:108-113`), so the sodium range never comes out narrower than the salt range. Alternative: leave sodium unknown for the person to enter, as today. |
| R3 | Ranges on serving lines (40～45g, 2～3食分) | **Stay unread**, as today. A serving weight scales every value, so it must be one number. |
| R4 | Range forms read | Two plain decimals (each in the existing single-value whitelist) separated by exactly one of ～ U+FF5E, 〜 U+301C, ~ U+007E, - U+002D, ‐ U+2010 or − U+2212, after NFKC (which maps ～ to ~ but leaves 〜 and ‐ as they are, so the grammar lists each literally); one unit after the upper end, or the same unit after both ends, or no unit when the row label prints its unit in brackets, in which case the unit is exactly the one mapping v1 infers from that label for a single bare value (no unit when mapping v1 infers none, for example conflicting bracketed units) (an energy range takes its unit from the energy label rule). Horizontal whitespace is allowed only at the start or end of the text, around the separator and before a unit, never between digits, inside a decimal or as a line break (so `0.5～1 2g` and `0 5～12g` stay unread rather than joining two numbers into one). The lower end is strictly less than the upper end. Everything else stays unread: mixed units, reversed or equal ends, 未満 or 以下 on either end, three numbers, an approximate word, ー U+30FC or – U+2013 as the separator. |
| R5 | A range is still a person's check | **Yes.** The range stays an unread attention item (J2). Confirm shows "Label prints a range: 0.5 to 1.2 g". **Matches the photo** stores the range (R1); **Correct** stores one number the person types (`entered`, provenance `manual_declaration`, "entered by you"), as for any unread item today; **Leave unknown** stores unknown (the existing row buttons). Under v1, checking an unread item stores unknown; under this contract, checking an item with a range record stores the bound. |

## 4. Semantics

- **What a range means.** The guideline allows a nutrient value to be printed as 「下限値及び上限値」, and the value obtained by the analysis method of 別表第9 column 3 must lie within the printed lower and upper limits; the width must be set appropriately, not excessively wide (guideline, 6th edition, section 第4-1 (1) イ, page 33). Its example prints a range as `▲～■g` and allows ranges and single values to be mixed in one table (ウ, page 33). The guideline's table of value types (page 32) admits 推定値 only for a 一定の値 (a single value) obtained by reasonable estimation, so a range is a declaration under the analysis rule, never a label estimate. It is stored as a measured bound with panel provenance, as 未満 is today. A range in a table carrying a whole-table 推定値 statement (J8) is still read as a range; the statement is kept as the label printed it.
- **Arithmetic checks.** A range cell is never a `LabelCell`, so the checks see its row as absent, exactly as they see an unread cell today; nothing changes. What absent means depends on the check: for most checks a missing input makes the check not checkable, never passing (`LabelArithmeticChecksV2.swift:58-62, 75-76`), but the v1 `energy` check run under jurisdiction `taiwan` (`LabelPhotoReader.swift:109`) treats an absent fibre row as fibre not printed and runs the general formula 4p + 9f + 4c (`LabelArithmeticChecks.swift:193-210`), so a ranged fibre row leaves that check running. Confirm shows no extra note about skipped checks: the range row is an attention item the person resolves anyway, and a note derived from range records alone would be wrong for fibre. Nothing about checks is stored.
- **Printed 0 at the lower end** (0～1.0 g) is a valid range with lower 0 closed. The J6 zero note does not apply to a range.
- **Totals and surfaces, as the code behaves today (no change made).** No source produces a two-sided bound today: Open Food Facts gives one-sided bounds (`OpenFoodFactsProductMapping.swift:91-100`) and Ciqual upper-only ones (`CiqualGenericFoodSearch.swift:174-177`). A measured two-sided bound is therefore a new value shape in the ledger, and the existing rules treat it as follows:

| Surface | Behaviour |
|---|---|
| Health report, Copy all, Home totals | The bound adds nothing to the known amount and marks the total incomplete, so the total is a known minimum (`FoodIntakeSummary.swift:181-186, 195-199`; daily export contract v2) |
| Home "today so far" energy bound | Needs `lower == nil` (`FoodIntakeProjection.swift:58-68`), so a ranged energy value is not shown as a bound; the energy total is incomplete |
| Daily JSON export | `state: "bounded"`, both ends scaled, `estimated: false`, `label_checked_by_you` (`FoodDailyExport.swift:997-1005`) |
| Display text | "0.5 to 1.2 g" (`PastedLabelText.swift:433`); a calculated sodium range adds "· Calculated" |

  Counting the lower end of a range in totals is a later version if wanted; this contract does not change aggregation. **One display change:** the saved entry's nutrient list showed any stored bound as "Unknown" (`FoodLogText.swift`), which hid a checked range; it now shows every stored bound with the shared bound text, scaled to the amount logged ("0.5 to 1.2 g", "Less than 0.5 g", "· Calculated" for a converted value). This applies to bounds from every route; pasted label entries keep their existing per 100 g display. Bound ends are rounded outward wherever a bound is shown (lower end down, upper end up, an upper end above zero never shown as zero), on Confirm and in its Source details as well as the saved entry, and for bounds from every route; for example a pasted `<0.0005 g` now shows "Less than 0.001 g". This only ever widens the shown bound, never narrows it, and changes no stored value. Confirm's amount-eaten view shows a bounded value scaled to the amount the same way as the saved entry (rounded outward, in the display locale, calculated kcal and mg whole), instead of "Unavailable · source is bounded", so Confirm and the saved entry agree.

## 5. How the frozen code is avoided

| Frozen item (pin) | Why it blocks ranges | How this contract avoids it |
|---|---|---|
| `LabelCell` (`LabelCaptureCandidate.swift:126`, pinned by `ReaderV3FreezeTests.swift:129`) | One comparator and one `decimal_text` | A range is never a `LabelCell` |
| `LabelPhotoWireMappingJapan.swift` (`LabelPhotoFreezeTests.swift:29`) | Mapping v1 | **Mapping v2 is a new file**: it calls mapping v1 unchanged and adds a range annotation for unread cells whose printed text matches R4 |
| `LabelPhotoJapanManifest.swift`, strict `ReadDetails` (`:32`; `LabelPhotoJapanManifest.swift:382-407`) | Rejects extra keys | Each range cell **stays in `unread_cells` exactly as mapping v1 writes it**; the range is a new top-level v3 member, `range_cells`, keyed by item |
| `LabelPhotoAttentionJapan.swift` (`:33`) | Closed attention rules | **Attention stays v1.** A range item is the unread item v1 already makes; only what `checked` stores differs (R5), and that is decided in the source after derivation |
| `PastedLabelSource.swift` (`ReaderV3FreezeTests.swift:142`) | Makes bounds only with no lower end (`:543-551`); a nutrient with no cell is unknown (`:476`); one conversion per nutrient (`:423`) | The bound is **added after** `LabelPhotoSource.relabel(pasted)` in `LabelPhotoJapanSource.expectedCandidate` (`LabelPhotoJapanSource.swift:629-633`, not frozen) |
| `PastedLabelConversions` and checker | One operand per record; `conversions` and `entered_conversions` each refuse a second record (`LabelPhotoJapanSource.swift:72, 447-455`) | R2 records go in a new v3 member, `range_conversions`; each end is a frozen `convert` result checked by the frozen `storedTextMatches` |
| `LabelArithmeticChecksV2` | Single values | Nothing to avoid: a missing row is not checkable (section 4) |

The salt port gains a separate method for ranges, `sodiumRange(lowerText:upperText:…)`, which calls the frozen `convert` with `>=` and `<=`; the existing method for salt the person types keeps its `=, <, <=` list (`LabelPhotoJapanSaltConversion.swift:14`; used at `LabelPhotoJapanConfirmation.swift:341-343`), so a typed `>=` is still refused. The adapter lives in `FoodLabelPhotoReading` and is wired at `LabelPhotoComponents.swift:10`.

## 6. Confirm

- A range row shows "Label prints a range: 0.5 to 1.2 g" with the existing buttons: Matches the photo, Correct and Leave unknown. VoiceOver reads "between 0.5 and 1.2 grams".
- A salt range with no printed sodium shows the sodium range as calculated ("· Calculated").
- After Correct, going back to the label's range is an explicit action that shows the range with both ends ("Use the label's range: 0.5 to 1.2 g"), never a button beside the entered value that silently restores it.
- A checked range that still stores unknown says so on the row ("Stays unknown: printed on two rows or in another unit"), for the same reasons a single value would: the nutrient is printed on two rows, or the range's unit is not the nutrient's canonical unit.
- A range in a column that is not stored (after a column switch) shows as the other column's cells do today: not stored.
- No colour-only signal; Dynamic Type and 44 pt targets as every row.

## 7. Versions and stored records

| Item | Version |
|---|---|
| Mapping | `label-photo-wire-mapping-japan-v2`, a new file: mapping v1's output plus the range annotation. A read with no range records `mapping_version` v1 |
| Manifest | `label-photo-ai-japan-v3`: every `label-photo-ai-japan-v2` member with the same name, type and rule (`column_choice` optional), plus `range_cells` (`[{item, printed_text, lower_text, upper_text, unit, canonical_unit}]`, ASCII decimal texts) and `range_conversions` (`[{item, lower, upper}]`, each a frozen conversion record). Written **if and only if** at least one range cell is read; then it also carries any column choice, so a range read never writes v2. A read with no range writes v1 or v2 exactly as today |
| Pipelines | `admittedPipelines` (`LabelPhotoJapanSource.swift:27-34`) gains the mapping v2 entries; mapping v2 is admitted only with manifest v3, and v3 only with mapping v2 and a non-empty `range_cells` |
| Source schema | `label-photo-ai-japan-v3:japan_nutrition_labelling` |
| Wire schema, instruction, gate, conversion rule, serving, attention | Unchanged |
| Food contract | **17** (section 7.1; UK took 16) |

- **Request bytes:** unchanged for Taiwan and Japan; E2 and every pinned request golden hold. No egress change.
- **Stored value.** For a checked range item in the stored column, the source sets the nutrient to the bound after derivation, with provenance `user_verified_panel` and a fixed reference `manifest-sha256=<hash>;header=<id>;row=<id>;literal=<printed text>`. For sodium from a salt range, the source value unit is `g_salt` with the `salt_to_sodium_v1` transform (required by `Nutrition.swift:320-323`). The frozen rules are copied: a nutrient printed on two rows, or a range whose unit is not canonical, stays unknown.

### 7.1 Store and archive: contract 17

UK English label photo v1 ([label-photo-ai-uk-v1.md](label-photo-ai-uk-v1.md), #632) merged first and took contract 16, so this change is layered on it as contract **17** (owner decision, 13 December 2026). Cited lines are `origin/main` at `6328136b` (contract 16), the binary that must decline.

A contract 16 binary would not decline a v3 record cleanly: `LabelPhotoJapanEvidenceManifest.decode` returns nil for an unknown version (`LabelPhotoJapanManifestV2.swift:142-151`), `holdsJapanLabelPhoto` does not see it as Japan (`CanonicalFoodArchive.swift:171-173`), `holdsUKLabelPhoto` does not see it either (`:165-167`), and it is routed past the UK and Japan verifiers to the Taiwan verifier (`LabelSourceAdmission.swift:39-44`), which rejects it (`LabelPhotoSource.swift:337`). So, unlike the column-choice precedent (which kept 15 for a rarer, person-chosen case), `foodContractVersion` becomes **17**, the minimum-contract rule detects v3 evidence, and the decode guard refuses v3 evidence in an archive below 17, so a contract 16 (or 15) binary refuses the archive with `unsupportedFoodContract` (`CanonicalFoodArchive.swift:95-100`). In detail: a metadata-only migration `v17_label_photo_japan_ranges`, registered after UK's `v16_label_photo_uk` (`FoodLedgerMigrations.swift:125-131`, the same pattern); store `schemaVersion` 17 (`FoodLedgerGRDBStore.swift:23`) with integrity identity `food-ledger-v17` (`:1420`), so a contract 16 binary declines the store (`:1397`); `retiredFoodContractVersions` stays `{12}`. The new minimum-contract rule is checked first, before UK's 16 rule and Japan's 15 rule (`CanonicalFoodArchive.swift:233-235`), because once v3 joins `LabelPhotoJapanEvidenceManifest.versions` (`LabelPhotoJapanManifestV2.swift:132`) `holdsJapanLabelPhoto` also returns true for v3 and would give 15, and an archive holding both UK and v3 evidence must report 17; the `< 17` decode guard sits beside the `< 16` and `< 15` ones (`CanonicalFoodArchive.swift:134-139`). UK records keep contract 16 and Japan v1 and v2 records keep 15, so archives without v3 evidence keep identical bytes. As with 15 and 16, after the upgrade any older binary declines the whole store, whether or not a range was ever read.

### 7.2 Verification

For v1 and v2 the verifier never re-runs the mapping (`LabelPhotoJapanSource.swift:10`); that is unchanged. **For v3 it replays mapping v2** (amended 13 December 2026, owner decision; see 7.3). For v3 it checks:

1. every `range_cells` entry matches exactly one `unread_cells` entry (same item and printed value), its nutrient is in scope (section 2), and its printed text passes the R4 grammar giving the recorded lower and upper texts and units;
2. every in-scope unread cell whose printed text passes the grammar has a range record (no silent omission). A salt range beside a printed sodium row gets a range record but is not an attention item (`LabelPhotoAttentionJapan.swift:64-71`) and stores nothing, as a single salt value beside printed sodium does today; Confirm shows it exactly as it shows a single salt value beside printed sodium today ("Read, not stored");
3. each `range_conversions` entry names a salt range cell in the stored column, sodium is not printed, `conversionAdmitted` holds, the lower record used `>=` and the upper `<=`, and both pass `storedTextMatches`;
4. a `range_conversions` entry exists **if and only if** its salt range item is resolved `checked`; beside an `entered` resolution (whose entered conversion `checkEnteredConversions` writes, `:447-455`) or `left_unknown` (`checkLeftUnknown`, `:272-274`, extended) it is refused;
5. **replay:** the verifier replays the reader's Japan path on the retained wire text (`response.wire_text`, whose hash the manifest binds) with `image.sha256` as the input hash, through the injected replay port (7.3). The replay must succeed and give mapping v2 with at least one range, and the stored manifest must equal it exactly in: `candidate` (every member, including `language` and `input_sha256`), `read_details` (all three members), `estimate_statement`, `range_cells`, `mapping_version` (`label-photo-wire-mapping-japan-v2`), `flags_shown` and `checks_failed`. Locations are the locator's output, not the mapping's, and stay under the existing attention and location rules; `conversions` and `stored_header_id` stay under the existing column-choice rules, because the person's column choice changes them. Anything the person did afterwards (resolutions, the column choice, entered values) is then checked against the replayed read by the existing rules. This replaces the earlier rule-by-rule correspondence checks for v3, and enforces items 1 and 2 (which stay as statements of what a valid v3 record holds);
6. v1 or v2 bytes relabelled as v3, v3 relabelled as v1 or v2, and v3 with empty `range_cells` all fail; the Taiwan verifier refuses v3 evidence.

### 7.3 Replay port (amendment, 13 December 2026)

Seven review rounds each found another way a tampered v3 record could pass the rule-by-rule checks (blank labels, invisible characters, a deleted column, duplicate values), because each check re-implemented part of what mapping v1 decides. The owner chose replay instead. The architecture gate on this amendment passed with seven changes, all applied here.

- **What is replayed:** the reader's Japan path, `LabelPhotoReader().reading(wireText:imageSHA256:format: .japan)`, not mapping v2 on its own: the stored candidate is the reader's projection of the mapping's candidate (with its language override), and copying that projection would recreate the problem. The result is the existing application type `LabelPhotoReading` (candidate, Japan details, estimate statement, Japan ranges, versions, flags and failed checks), so no reading-layer type crosses the port.
- **Port:** the existing `LabelPhotoInterpreting` (`LabelPhotoReading.swift`), or a narrow consumer-owned protocol whose only production conformer delegates to that reader path. It is exposed through `LabelPhotoComponents` and wired only at the composition root into `FoodConfirmationService` and `LabelPhotoJapanConfirmation`, the two production objects that verify a Japan record. `LabelSourceAdmission.verify` takes it as a parameter with no default. The replay sits in the Japan verifier's v3 branch, shared by `verify` and Confirm's builder through `expectedCandidate`, so save, reopen, relog, the estimate flag and crash recovery all replay.
- **Fails closed:** without the port, v3 evidence is refused (v1, v2 and Taiwan never call it). Archive import and restore do not run label admission, so restore is unaffected; reopening a v3 entry needs the port, which both production objects have.
- **Determinism:** mapping v1 and v2 are pinned, and `LabelPhotoReader.swift` (or the Japan projection, moved into its own file) gains a new freeze pin with the replay adapter. Replay goldens in CI check that every synthetic range fixture replays to its recorded members; the private J4 responses are checked locally instead (below). **Residual risk:** the replay also runs on Foundation's Unicode normalisation, regular expressions and JSON decoder. If a future iOS changed their behaviour for text in a stored response, that v3 entry would fail verification on reopen (shown as a damaged entry, never silently changed) until a fix shipped. Unicode normalisation is stable by policy, and the synthetic goldens in CI, with the local J4 check before each release, would catch such a change. This is accepted as the cost of exact verification, subject to the owner's acceptance at delivery.
- **Removed:** the application-layer copy of mapping v1's blank-label parse (`LabelPhotoJapanMappingV1Value.swift`), its parity tests, and the v3 correspondence checks it supported.
- **Contract tests.** With the real adapter (in `FoodLabelPhotoReadingTests`, because contract tests may not import the reading layer):
  1. an honest v3 record replays equal to its stored members, field by field;
  2. each earlier tamper (a dropped cell, a dropped blank-label or zero-width-labelled row, a dropped column, one of two duplicate values dropped, a relabelled cell, an edited range) is refused;
  3. a tampered `estimate_statement`, `candidate.language`, `mapping_version`, `read_details.unread_servings_per_pack`, `serving_size_from_header`, `flags_shown` or `checks_failed` is refused;
  4. wire text that does not decode, and a replay with no range inside a v3 manifest, are refused;
  5. replay goldens over every synthetic range fixture;
  6. a saved v3 entry reopens, relogs, reports its estimate flag and survives crash recovery with the port, and each fails closed without it;
  7. archive export, import and reopen of a v3 entry;
  8. a read the gate declines (unsupported script, supplement marker, skipped gate) is refused even when its range replays equal: the replay must also be usable, as Confirm requires.

  The stored J4 responses are private and stay outside the repository, so they are checked by an opt-in local test (skipped in CI, enabled by an environment variable naming the local records file) that asserts the record count and the expected outcome counts (decodable, no range, ranged and round-tripping through the v3 replay check), replay determinism, and that mapping v2's v1 members equal mapping v1 on each (invariant 3). Its counts are reported in the PR; the synthetic range fixtures are not described as corpus coverage.

  Elsewhere: a spy port proves v1, v2 and Taiwan records never call it; a fake port used in `FoodLedgerContractTests` returns a scripted result independent of the stored manifest, never an echo; the app's composed service and Japan builder verify a v3 record (`WeeklyHealthReportTests`), or journey-qa covers save then reopen; new freeze pins, with every existing pin unchanged.

## 8. Invariants

All Japan v1 invariants hold. Added:

1. A Taiwan read never reads a range; the Taiwan mapping, request and record bytes are unchanged.
2. A range is stored only as a closed two-sided bound with the label's figures (sodium outward-rounded), or as the person's entered value, or unknown; never a midpoint, never one end alone, never zero.
3. A read with no range writes today's bytes; mapping v2's members equal v1's on every existing Japan fixture and stored J4 response apart from the range annotation.
4. No frozen file changes; `ReaderV3FreezeTests` and `LabelPhotoFreezeTests` pass with only new pins.

## 9. Architecture

- **Domain:** no change.
- **Reading (`FoodLabelPhotoReading`):** a new mapping v2 file producing the annotation; it calls mapping v1. The pure R4 grammar lives in the application layer beside the v3 codec, as mapping v1 already calls the application's `exactValue`; the verifier enforces it for v3 by replaying the reader (7.3).
- **Application:** a new manifest v3 codec (calls the v1 and v2 nested types, not copies); the bound and the range conversions added after `relabel` in `LabelPhotoJapanSource.expectedCandidate`; verifier checks of section 7.2; pipelines; archive contract 17.
- **Reading adapter:** `LabelPhotoJapanSaltConversion` implements the new range method (`FoodLabelPhotoReading`).
- **Infrastructure:** store schema per 7.1.
- **Presentation:** the range row copy and VoiceOver label, the calculated sodium range, in `LabelPhotoText` and Confirm.
- **Boundaries:** no new package target, so `check-boundaries.sh` needs no new rule.

## 10. Contract tests (written first)

1. Grammar: each R4 separator and unit form reads, full-width digits; each refused form stays unread; 〜 and ‐ read literally; ー and – stay unread.
2. Mapping v2 vs v1: identical members on every existing Japan fixture and stored J4 response; a range read differs only by `range_cells`, `range_conversions` and the v3 version members.
3. Storage: a checked range stores `bounded` [lower, upper] closed, measured, `user_verified_panel` with the fixed reference; an entered value stores `manual_declaration`; left unknown stores unknown; a nutrient printed twice stores unknown even when checked.
4. Salt: a salt range with no sodium gives a sodium range whose ends round outward, using a salt value where rounding moves an end; both records pass `storedTextMatches`; printed sodium means no conversion.
5. Arithmetic: a ranged protein makes the energy check not checkable for that column; a ranged fibre row (jurisdiction `taiwan`) leaves the energy check running with the general formula; other columns still check; no skipped-check note appears.
6. Manifest and pipelines: v3 written if and only if a range is read; no-range reads byte-identical to today's v1 and v2 goldens; strict keys; the pinned pipeline list.
7. Verifier negatives: a range record with no matching unread cell; text failing the grammar; a range on a non-ledger nutrient; an omitted range record; tampered range conversions; a range conversion beside an `entered` or a `left_unknown` salt range item; every relabelling of 7.2 item 5.
8. Archive and store: v3 evidence gives minimum contract 17, not 16 or 15; a contract 16 or 15 archive holding v3 fails decode; store schema 17 and identity `food-ledger-v17` after migration, with `v17_label_photo_japan_ranges` after `v16_label_photo_uk`; UK records keep contract 16; archives without v3 keep identical bytes.
9. Surfaces, with a measured two-sided label bound: day total is a known minimum; Home energy bound absent and energy incomplete; export golden (`state: "bounded"`, `estimated: false`, `label_checked_by_you`, calculated sodium); Copy all line.
10. Taiwan request, mapping and record goldens and both freeze tests unchanged.
11. Confirm: presentation tests for the range row, its VoiceOver label, each resolution and the calculated sodium range; the project has no UI test target, so the on-screen journey is evidenced by a `journey-qa` simulator walk recorded in the PR.
12. Salt port: the typed-salt path still refuses `>=`; the range method rounds the lower end down and the upper end up.

## 11. Phasing

One PR after the owner's decisions and a PASS on re-check: contract tests, mapping v2, manifest v3, source, verifier, contract 17, Confirm copy, journey QA in the simulator with a synthetic ranged label. No paid run is needed; the stored J4 responses are replayed offline in test 2.

## 12. Architecture gate findings applied (12 December 2026)

The first gate returned FAIL. Applied: the frozen mapping, manifest codec and attention files listed, mapping v2 as a new file and attention kept at v1 (1); range cells kept in `unread_cells` with a top-level `range_cells` annotation (2); range conversions in their own member with outward rounding through a separate port method (3); `entered` with `manual_declaration` for a typed value, and `checked` defined to store the bound (4); the bound added after `relabel` with its provenance reference and the salt transform (5); contract 16 (6; now 17, section 7.1); the surfaces restated from the code, since no two-sided bound exists today (7); no-range reads record mapping v1 (8); pipeline pairing (9); the check note first made display-only, then dropped at re-check (10); verification defined as a grammar re-check, not a re-run (11; superseded for v3 by replay, 7.3); scope and literal separators (12); the missing Confirm states (13). The labelling rule is now quoted (14), from the guideline PDF read on 12 December 2026. The re-check (PASS WITH CHANGES) added: `range_conversions` present if and only if the salt range is checked; the skipped-check note dropped, because a ranged fibre row leaves the v1 energy check running; the new contract's migration, store identity and rule ordering spelled out (then 16, now 17); a separate salt port method so the typed-salt path is unchanged; a salt range beside printed sodium recorded but not stored; the `LabelCell` pin corrected.

## 13. Sources

- [Japanese label photos v1](label-photo-ai-japan-v1.md), J2, J6, J7, J8 and sections 4 to 9.
- [Confirm column choice v1](confirm-column-choice-v1.md), section 8.4.
- Consumer Affairs Agency, 食品表示法に基づく栄養成分表示のためのガイドライン, 6th edition, October 2026 ([PDF](https://www.caa.go.jp/policies/policy/food_labeling/nutrient_declearation/business/assets/food_labeling_cms206_261001_01.pdf)), pages 32 and 33 (第4-1 表示値の種類, イ and ウ).
