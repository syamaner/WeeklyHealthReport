# Label photo AI pre-fill: Japan v1 (#593)

Status: **contract, egress amendment and architecture gate, 2 December 2026; implemented in J1 to J3 (section 12).** **Decided by the owner on 2 December 2026:** J1 (2.5), J2, J3 (switch), J5 to J8 as recommended, and the E2 and E13 amendments in section 8. The photo download and the J4 run each still need the owner's yes. It extends the [label photo AI pre-fill v1](label-photo-ai-prefill-v1.md) route (#316) to Japanese nutrition labels (栄養成分表示). The architecture gate returned FAIL, then PASS WITH CHANGES on re-check (2 December 2026); every required change is applied here (section 12). The owner's decisions and egress approval are recorded below; J1 code may start. Nothing here changes the Taiwan route's sent bytes, its stored records or any frozen file.

**Amendment, 7 December 2026 ([Confirm column choice v1](confirm-column-choice-v1.md), decision 2, in force with #502 P1).** The servings default this route takes from label photo v1 (4.2 item 3, pasted Confirm v1 C8) is replaced: the amount unit follows the stored column (grams on a per 100 g column, servings on a per-serving column), with servings still offered under `label-photo-serving-japan-v1`. Confirm shows a read-only "Read from" row; a per-serving column's weight is its header's own exact weight only, as in section 5. The stored-column part lands with P3; nothing sent, stored or verified changes at P1.

**Amendment, 8 December 2026 ([Confirm column choice v1](confirm-column-choice-v1.md) section 16, in force with #502 P3).** The person may switch the stored column to another printed amount column on Confirm. A switch writes `label-photo-ai-japan-v2`: the `label-photo-ai-japan-v1` members unchanged plus `column_choice`, verified by projecting onto a pasted `pasted-nutrition-label-v3` that carries the choice. A chosen per-serving column keeps rule A (its header's own exact weight, else per 1 count, never a serving line's), the serving line's mapping check stays against the fixed rule's column, and unread cells stay in the column the mapping put them in. A switch resets the photo checks: every resolution, correction, entry and entered salt conversion is cleared and the attention set is recomputed for the new column; nothing is read again or sent. An unswitched save writes `label-photo-ai-japan-v1` byte for byte as before, and `label-photo-serving-japan-v1` is unchanged. Japan v2 evidence raises the food contract to 15, as v1 does.

**Amendment, 14 December 2026 ([UK English v1](label-photo-ai-uk-v1.md) U1, in force with #632 U3).** The "Japanese label" switch (J3) is replaced by a "Label" choice on the label photo screen with three values (Taiwan, Japanese, UK English), remembered per device. An existing switch value of on reads as Japanese, so no one's setting changes; Taiwan stays the default. Where this contract says the switch is on, read: Japanese is chosen. The Japan instruction, schema, records and verifier are unchanged.

## 1. Problem

The owner travels to Japan in December 2026. Today every label route declines a Japanese label:

- The on-device gate (`LabelDeclineGate` v2, frozen) declines kana as an unsupported script and lists 当 (in 当たり and 食塩相当量) as Simplified-only.
- The AI photo route accepts only `en`, `zh-Hant` and `mixed` on the wire, and only the Taiwan format after the gate (prefill v1 invariant 9).
- Open Food Facts has few Japanese products, so a typical convenience-store item goes barcode miss, photo declined, then manual entry.

The [Japan food catalogue](japan-food-catalogue-v1.md) covers unlabelled and restaurant food. This contract covers packaged food.

## 2. Scope

**In v1:** the AI photo route reads a Japanese 栄養成分表示 table when the person says the label is Japanese, and every stored value becomes an item the person checks against the photo before Log is possible ("check every value", the owner's choice on 1 December 2026). The route ends on the shared Confirm screen with one Log action, as today.

**Not in v1:** the pasted text routes (on device or AI), printed ranges, 機能性表示食品 claims, and any change to Taiwan behaviour except the deliberate decline of Taiwan-format tables printing Japanese row words (section 9, invariant 2).

## 3. Owner decisions

Decided by the owner on 2 December 2026 as recommended (J2 on 1 December 2026). J4's amendment is approved; its download and run are separate yeses.

| ID | Question | Recommendation |
|---|---|---|
| J1 | Salt-to-sodium factor when only 食塩相当量 is printed (most Japanese labels) | **2.5 in v1**, through the frozen `salt_to_sodium_v1`, called not copied, so prefill invariant 6 holds and the existing verifier and checker accept the record unchanged. The Food Labelling Standards define 食塩相当量 as sodium × 2.54, so 2.5 overstates sodium by about 1.6%, well inside the ±20% a Japanese label may differ from analysis. The alternative, 2.54, needs a Japan nutrient derivation, its own conversion checker port and adapter, a reimplemented rounding proved equal to v1 at 2.5 by a parity test, a new daily-export transform value and an amendment to invariant 6; that is a later version (`salt_to_sodium_japan_v1`) if the owner wants it. |
| J2 | Check every value | **Yes** (owner, 1 December 2026). Every cell whose nutrient is a ledger key, every cell a recorded conversion reads from (食塩相当量 when sodium is converted from it; `energy_kj` when it feeds energy) and every printed serving line is an attention item with the reason `unevaluated_locale`, even when found and passing every check, until a Japanese evaluation set qualifies the route. Each is resolved on its own row; no bulk action resolves it (section 6). |
| J3 | Japan instruction and how it is chosen | **A separate Japan instruction, chosen by the person** with a "Japanese label" switch on the label photo screen (off by default, remembered per device). Taiwan reads keep the v1 instruction and schema bytes, so the qualified Taiwan route and its E13 bars are untouched. |
| J4 | Qualification before enabling (E13 for Japan) | **A development check, not a gate.** About 20 public Open Food Facts Japan label photos through the approved route with the Japan instruction, spend stop **$3**, results reported case by case; no pass bar, because J2 makes the person check every value. Downloading the photos and the run each need the owner's yes. |
| J5 | 糖質 | **Never stored.** A row whose printed label normalises to 糖質 is stored as neither sugars nor carbohydrate, whatever the model tags it. It is shown on Confirm as "Read, not stored". Carbohydrate is 炭水化物 (includes fibre); sugars is 糖類 only; 糖質 alone leaves sugars unknown. |
| J6 | A printed 0 | **Stored as printed**, as every other route does (a printed `=` 0 is an exact measured 0, `PastedLabelSource.swift:486-488`). The manifest records which cells printed 0, and Confirm shows: "On Japanese labels 0 may mean less than a small amount per 100 g or 100 ml (energy 5 kcal; protein, fat, carbohydrate, sugars and fibre 0.5 g; saturated fat 0.1 g; sodium 5 mg)." The thresholds are 別表第9 column 5 of the Food Labelling Standards, as tabulated in the guideline pages 45 to 47. Storing such a 0 as a bound is a later version. |
| J7 | Printed ranges such as 0.5～1.2 g | **Not read in v1.** The frozen grammar has no ranges, so the cell is unknown (`value_not_read`) and the person may enter a value, which is stored as entered. **Amended by [Japan label ranges v1](label-photo-ai-japan-ranges-v1.md):** a range in the R4 grammar is shown as printed and, once the person checks it, stored as a closed measured bound (`label-photo-ai-japan-v3`, food contract 17). |
| J8 | 推定値 and 「この表示値は、目安です。」 | **Reported by the model and kept.** The Japan wire schema has `estimate_statement` (`none`, `whole_table`, or the row IDs named). The manifest stores it and Confirm shows "The label says these values are estimates" (or names the rows). Values stay panel declarations (`user_verified_panel`, as every label route stores them) and export as `label_checked_by_you`, as the owner approved. Rationale: a printed value is the manufacturer's declaration whatever method produced it; UK and EU panels are often calculated rather than analysed and are stored the same way, and the app's estimated states are reserved for values the app or a dataset estimates. 推定値 says the declaration was set by an estimating method (calculation or sample analysis, guideline pages 35 and 40) and that the ±20% tolerance requirement does not apply to it; it does not say the values lie outside that tolerance. It is kept as the label's own statement, in the manifest and on Confirm. Storing these as the app's estimates would need a new provenance kind, a domain validation change (`Nutrition.swift:395-440` admits panel provenance only for measured values) and a daily export value: a later version if the owner wants it. The daily food export gains no new field or value. |

## 4. Semantics (Consumer Affairs Agency guideline, 6th edition, October 2026; Food Labelling Standards)

- **Mandatory rows, in mandated order:** 熱量 or エネルギー (kcal), たんぱく質 (g), 脂質 (g), 炭水化物 (g), 食塩相当量 (g). Name variants (蛋白質, タンパク質 and so on) are allowed. No rule provides for kJ; a kJ figure, if printed, is read as `energy_kj` and checked against kcal as today.
- **Optional rows:** 飽和脂肪酸 (g, under 脂質), トランス脂肪酸 (g), コレステロール (mg), 糖質 and 食物繊維 (always as a pair, under 炭水化物), 糖類 (under 糖質), ナトリウム (mg), minerals and vitamins.
- **Mapping:** エネルギー → `energy_kcal`; たんぱく質 → `protein`; 脂質 → `fat`; 飽和脂肪酸 → `saturates`; 炭水化物 → `carbohydrate`; 糖類 → `sugars`; 食物繊維 → `fibre`; 食塩相当量 → `salt`; ナトリウム → `sodium`. 糖質 per J5. The v1 parent rule is kept: a parent is kept only when it names a row present, so 糖類 under an unstored 糖質 gets no parent and a warning; nothing is remapped (sub-row checks pair by nutrient).
- **Rows not stored** (糖質, unrecognised vitamins and minerals) are not attention items and are shown as not stored.
- **Sodium:** printed only on food with no added sodium salt, as 「ナトリウム ○mg（食塩相当量 ○g）」. When sodium is printed it is stored as printed and salt is not converted.
- **Basis:** 100 g, 100 ml, 1食分 (the serving weight must be printed, as 1食(80g)当たり), 1包装, 1個, 1本, 1枚, 1袋. A per-unit basis without a weight is stored as per 1 count, as v1 does (`PastedLabelSource.swift:289`); whether Confirm can add a weight to a printed serving line without a mass is an open J1-phase question (v1 blocks `enter` on a printed line, `LabelPhotoConfirmation.swift:164-167`). Servings per pack is rarely printed, so its absence is never a gate failure.
- **Units and text:** full-width ｇ, ｍｇ, ｋｃａｌ and digits are normalised (NFKC) for parsing; `printed_text` keeps the original bytes and `decimal_text` is always ASCII digits and a full stop after NFKC, because the frozen validation, conversion and amount parsers read `decimal_text` (`LabelDeclineGate.swift:292`, `PastedLabelConversions.swift:182`, `PastedLabelSource.swift:348`). 未満 and 以下 after a number read as upper bounds.
- **Arithmetic:** `label-arithmetic-checks-v2` with jurisdiction `taiwan` (energy as 4p + 9f + 4(c − fibre) + 2·fibre, fibre not above carbohydrate), allowing max(15 kcal, 10%). Japanese energy is often computed with food-specific factors, so a failed check is a reason to look, not proof of an error. Japan's ±20% is the allowed gap between declared and analysed values, a different quantity, and is not used.

## 5. How the frozen code is avoided

| Frozen item | Why it blocks Japan | How v1 avoids it |
|---|---|---|
| `LabelLanguage` (no `ja`), `LabelFormatInference` (`.unknown` → ambiguous) | The candidate cannot say Japanese | The Japan path never calls the inference; the format comes from the person's switch (J3) and the wire's `language: "ja"`, recorded as a string in the candidate projection and the manifest |
| `LabelGateFormat` (Taiwan, UK), gate v2 script tables | Kana and 当 decline | `JapanLabelGate` with its own pinned script table and Japan's required rows; it calls the public `validationErrors` and `supplementMarkers` |
| `LabelArithmeticTable(_:format:)` | Needs a gate format | The public `init(jurisdiction: "taiwan", …)`; the manifest records `arithmetic_jurisdiction` |
| `LabelPhotoAttention.Reason` and the v1 manifest's attention codec | Closed reasons | `LabelPhotoAttentionJapan` with its own reason, item and findings types (v1 reasons plus `unevaluated_locale`), reusing `Cell`, `ServingLine`, `FailedCheck`, `Resolution` and `implicated(by:in:)` |
| `LabelPhotoServingPolicy` (decodes v1 manifests only) | A Japan serving conversion would fail reverification | `label-photo-serving-japan-v1`, registered in the unfrozen composite `LabelServingPolicy` |
| `PastedLabelConversionRule`, `expectedNutrients`, the conversion checker | A new rule is refused | J1: Japan uses `salt_to_sodium_v1` at 2.5 unchanged |
| `LabelPhotoManifest` (v1 only) | Japan fields and reasons | `LabelPhotoJapanManifest`, its own strict codec, version `label-photo-ai-japan-v1` |

## 6. Confirm

- A summary line: "Japanese label: check every value against the photo." Log stays disabled until every item has a resolution (`checked`, `corrected`, `entered`, `left_unknown`).
- No bulk action resolves an `unevaluated_locale` item. A failed arithmetic check still lists its implicated rows together, but each row is ticked on its own.
- The J6 zero note, the J8 estimate note and the J5 "Read, not stored" rows show when they apply.

## 7. Versions and stored records

| Item | Version |
|---|---|
| Manifest | `label-photo-ai-japan-v1` (own codec) |
| Wire schema | `label-photo-wire-schema-japan-v1` (adds `ja` and `estimate_statement`) |
| Mapping | `label-photo-wire-mapping-japan-v1` (calls the v1 helpers; NFKC parsing, suffix bounds, Japanese basis headers, J5) |
| Instruction | `label-photo-instruction-japan-v1` (used only when the Japanese label switch is on) |
| Gate | `label-capture-decline-gate-japan-v1` |
| Arithmetic | `label-arithmetic-checks-v2`, `arithmetic_jurisdiction` `taiwan` |
| Conversion | `pasted-label-conversions-v1` (`salt_to_sodium_v1`, factor 2.5) |
| Serving | `label-photo-serving-japan-v1` |
| Attention | `label-photo-attention-japan-v1` |
| Locator | `label-photo-vision-locate-v3` (shipped and admitted) with Vision languages `ja-JP` and `en-US`, recorded in `locations.languages` |
| Source | `schemaVersion = "label-photo-ai-japan-v1:japan_nutrition_labelling"`, `label_format` `japan`, `launch_scope` `["japan_nutrition_labelling"]` |

- **Store and archive** (the CE1 precedent, `CanonicalFoodArchive.swift:144-148, 162-166, 209-210`): `foodContractVersion` 15; a metadata-only migration `v15_label_photo_japan`; `minimumContractVersion` 15, checked first, whenever any evidence has `captureMethodVersion == label-photo-ai-japan-v1`; the decode guard rejects such evidence in an archive below contract 15; the store `schemaVersion` moves from 14 to 15 (`FoodLedgerGRDBStore.swift:23`) with the integrity identity `food-ledger-v15` (`:1420`), so a contract 14 binary declines the store as an unknown schema (`:1397`); `retiredFoodContractVersions` stays `{12}`. Archives without Japan evidence keep identical bytes; older binaries decline a contract 15 archive cleanly.
- **Correction to the prefill contract:** its section 8.3 and 17.7 name a migration `v8_label_photo` and a contract-8 rule for `label-photo-ai-v1`. Neither was built (migration 8 is `v8_label_estimate`, `FoodLedgerMigrations.swift:53`; `minimumContractVersion` has no photo rule). That text is superseded by the current code; this contract records it and the J1 PR adds a note there.
- **Verification:** `LabelSourceAdmission` routes `label-photo-ai` evidence by `captureMethodVersion` to the v1 or the Japan verifier. Each rejects the other's evidence, and a Japan manifest relabelled as Taiwan (or the reverse) fails. Taiwan records decode, verify and re-encode byte for byte.
- **Callers that assume the v1 manifest** and gain a Japan branch: `LabelSourceAdmission.swift:33-49`, `LabelPhotoSource.swift:260` and `hasPhotoEvidence` (`:352-354`), `FoodConfirmation.swift:1511`, `SavedFoodEntryDetail.swift:174-176`, `LabelPhotoConfirmation.swift:102-125`, `LabelPhotoReading.swift:10-11, 44-50`.
- **Daily food export:** no new field and no new transform value (J1 keeps `salt_to_sodium_v1`). Japan photo values export as `label_checked_by_you` with a `label-photo-ai:` source release, as Taiwan.

## 8. Egress

No new destination and no new kind of data. E1, E3 to E12 and E14 to E16 hold unchanged. Two approved terms are amended; **the owner approved both amendments on 2 December 2026**:

- **E2 payload:** still one prepared image, a fixed instruction and a fixed schema. When the Japanese label switch is on, the instruction and schema are the Japan versions (fixed text, pinned by SHA-256). Taiwan requests are byte-identical to today.
- **E13 qualification:** for Japan, the J4 development check replaces the pass bars, because J2 makes every value a person's check.
- [privacy-and-egress.md](privacy-and-egress.md): the label photo row adds "Japanese nutrition labels (label-photo-ai-japan-v1), on the person's choice". The owner makes this edit. Made on 3 December 2026 by the agent at the owner's instruction, in the owner's final wording, "(the Japanese nutrition label versions, label-photo-ai-japan-v1, only when the person turns on the Japanese label switch)", with a link to this contract, pinned by `testTheLabelPhotoPrivacyRecordsAreInForceVerbatim`.

## 9. Invariants

All prefill v1 invariants hold, with two amended for Japan only:

- **Invariant 6** ("one rule set"): for a Japan read, the gate is `label-capture-decline-gate-japan-v1`, not the frozen pasted gate v2, because gate v2 declines Japanese script by design. Validation, supplement markers, conversions (`salt_to_sodium_v1`), arithmetic checks and identity mapping remain the frozen functions, called not copied. Taiwan reads keep invariant 6 exactly as written.
- **Invariant 9** becomes **"Taiwan, and Japan when the person chooses it; everything else declines."**

Added:

1. No frozen file changes: `ReaderV3FreezeTests` and `LabelPhotoFreezeTests` pass, with only new pins added for new files.
2. A Japan read never produces a Taiwan record or the reverse. With the switch off, gate v2 declines when the copied text holds kana or 当, which a faithful copy of a Japanese label usually does (食塩相当量 is mandatory); because the model may normalise the text, the unfrozen Taiwan branch of `LabelPhotoReader.swift` also declines a Taiwan-format candidate whose printed text holds Japan-only row words (相当量 or 相當量, as in 食塩相当量 and its normalised 食鹽相當量; 脂質, where Taiwan prints 脂肪; or たんぱく), with copy suggesting the Japanese label switch. A `salt` row alone is not a sign. **Compatibility:** this narrows the accepted Taiwan set only for tables printing those Japanese row words, which Taiwan's 營養標示 format does not use; a Taiwan table that does is now declined, a deliberate change recorded here. With the switch on, a label without Japan's mandatory rows in Japanese script declines under the Japan gate.
3. Every stored Japan value needs a person's resolution before Log, one row at a time.
4. 糖質 is never stored.
5. No medical classification or interpretation in any Japan copy.

## 10. Architecture

### 10.1 Responsibilities and files

| Layer | New or changed | Responsibility |
|---|---|---|
| `FoodLabelPhotoReading` | `LabelPhotoWireJapan.swift`, `LabelPhotoWireMappingJapan.swift`, `JapanLabelGate.swift` (and its pinned script table); a Japan branch and the Japan-signs decline in the Taiwan branch of `LabelPhotoReader.swift` | Pure wire, mapping and gate |
| `FoodLedgerApplication` | `LabelPhotoJapanManifest.swift`, `LabelPhotoAttentionJapan.swift`, `LabelPhotoServingPolicyJapan.swift`; Japan branches in the callers listed in section 7; contract 15 in the archive, store `schemaVersion` 15 and its integrity identity | Records, verification, attention, serving, compatibility |
| `FoodLedgerGRDB` | `v15_label_photo_japan` | Metadata-only migration |
| `FoodLabelPhotoCapture` | `label-photo-instruction-japan-v1.txt`, `label-photo-wire-schema-japan-v1.json`, their pins in `OpenRouterLabelPhotoRequest.swift`; Vision languages per format; a scripted Japanese fixture | Adapters |
| `FoodLedgerPresentation` and UI | The Japanese label switch, Japan copy, a photo-only launch scope, Confirm notes | Copy and views |

Dependency direction and the boundary script are unchanged: no new target.

### 10.2 Extension axes

- Locale stays an axis: a third locale is a new contract, gate, attention and manifest version beside these, never an edit to the Japan files.
- Closed: the frozen parser and photo files, the payload shape, routing and the Taiwan pipelines.

### 10.3 Contract tests (written first)

1. Wire: the Japan schema decodes `ja` and `estimate_statement`; unknown keys refused; v1 answers still decode under v1 only.
2. Mapping: synthetic Japanese tables for 100 g, 100 ml, 1食(80g), 1個 without weight and 1袋; full-width values parse, `printed_text` keeps the original bytes and `decimal_text` is ASCII; 未満 bounds; a range is unknown; 糖質 tagged `sugars`, `carbohydrate` or unrecognised is never stored; 糖質 alone leaves sugars unknown; 糖類 under 糖質 gets no parent and a warning.
3. Gate: kana and 当 admitted; a Taiwan table with an extra salt row is still accepted under gate v2; a Taiwan-format candidate printing 食鹽相當量 or 脂質 declines; a missing mandatory row declines; Simplified-only and Korean still decline; Taiwan candidates unaffected except those printing Japanese row words (invariant 2); with the switch off, a faithfully copied Japanese label declines on script and a normalised copy (食鹽相當量, no kana) declines on Japan-only signs; with the switch on, a Taiwan or UK label declines under the Japan gate and never produces a Japan record.
4. Conversion: a salt-only Japan record converts under `salt_to_sodium_v1` and verifies on save and reopen; a sodium correction on a converted value verifies.
5. Serving: Japan serving conversions reverify under `label-photo-serving-japan-v1`; Taiwan serving goldens unchanged.
6. Estimate statement: `whole_table`, named rows and `none` round-trip through the manifest and show the matching Confirm note; stored values and their provenance are identical to the same table without a statement. Attention: the item set is exactly ledger-key cells, conversion source cells (including 食塩相当量 feeding sodium) and printed serving lines, and the Japan verifier recomputes it and requires a match; rows not stored create none; no bulk action resolves `unevaluated_locale`; Log disabled until all resolved.
7. Manifest and verifier: strict codec goldens; canonical bytes; Taiwan goldens unchanged; `LabelSourceAdmission` routes Japan evidence to the Japan verifier; the v1 verifier fails Japan evidence and the reverse; cross-relabel rejected both ways.
8. Archive and store: contract 14 export goldens keep identical bytes; a store at schema 15 is declined by a schema 14 reader; an archive with Japan evidence exports as 15; a contract 15 archive into a contract 14 reader declines; Japan evidence under 15 fails decode; the migration keeps every row's bytes.
9. Request: Taiwan request goldens unchanged; the Japan request golden carries only the Japan instruction, the Japan schema and one image.
10. Freeze: both freeze tests pass with only additive pins; every new version string is pinned.
11. Journey (simulator, scripted transport): switch on → Japanese fixture photo → Read → Confirm with every row needing its own tick → Log → reopen verifies.

## 11. Phasing (one PR each)

| Phase | Content | Egress |
|---|---|---|
| J0 | This contract, the owner's decisions and egress amendment approval, a passing gate re-check | None |
| J1 | Pure core and records: wire, mapping, gate, attention, serving, manifest, verifier, admission, contract 15 and migration, with tests 1 to 8 and 10 | None |
| J2 | Japan instruction and schema resources, request pins (test 9), format-specific response validation in the attempt handler (the frozen `LabelPhotoWire.decode` rejects `ja` and `estimate_statement`, `OpenRouterLabelPhotoAttempt.swift:106-111`), with a Japan HTTP response tested through the real attempt handler and Taiwan validation unchanged, then the J4 development check | Owner's yes for the download and the run |
| J3 | The switch, wiring, Vision languages, copy, Confirm notes, scripted fixture, journey QA (test 11); internal TestFlight on the owner's yes | Live, as approved |

## 12. Architecture gate findings applied (2 December 2026)

The first gate returned FAIL. Applied: sodium kept on the frozen 2.5 conversion with 2.54 as an owner alternative (J1); contract 15 replaces the false `v8_label_photo` premise (section 7); every frozen enum and v1-assuming caller is listed with its workaround (sections 5 and 7); a Japan serving method; 糖質 never stored and unstored rows not attention items (J5); ranges not read (J7); a separate person-chosen Japan instruction so Taiwan bytes are unchanged (J3), with E2 and E13 put to the owner as egress amendments (section 8); the estimate statement given a wire source and its export scope stated (J8); tolerance stated as max(15 kcal, 10%) without the causal claim; no bulk resolution; locator v3; the zero note matched to the guideline table; NFKC for parsing only. The re-check (PASS WITH CHANGES) added: invariant 2 made conditional with a Japan-signs decline in the Taiwan branch; the attention set defined to include conversion source cells; ASCII `decimal_text`; the store schema version and integrity identity; a switch-on test with non-Japanese labels; the zero thresholds cited. A Codex review (`gpt-6-astra`, NEEDS-WORK) then added: the Taiwan-branch decline narrowed to Japanese row words with the compatibility change stated; invariant 6 amended for Japan only; a second Codex pass qualified the Taiwan compatibility statements. A third pass showed that storing label-declared estimates in the app's estimated states is impossible under the domain provenance rules, so J8 is back to the owner-approved form with its rationale stated. A fourth pass (PASS WITH CHANGES) added format-specific response validation to J2 and corrected the 推定値 rationale. Open for the J1 phase: whether Confirm can add a weight to a printed per-item serving line without a mass.

### 12.1 J1 implementation decisions (2 December 2026)

Thirteen Codex (`gpt-6-astra`) review rounds on the J1 branch settled these rules; they bind J2 and J3 and narrow sections 4 and 6 where they differ:

- **Whole-string whitelists.** A printed value, bound, serving weight, servings-per-pack count or per-100 basis is read only when the whole text matches a plain exact form after NFKC; ranges (any dash or wave mark), 約, 程度, 前後, 以上 and similar leave it unread. `decimal_text` is ASCII.
- **Nothing printed is dropped.** A printed labelled row with an unreadable or missing value is an unread cell in the stored column, its own item when its nutrient is a ledger key or an admitted conversion source; the person may enter a value (salt entered in grams converts through `salt_to_sodium_v1` via a port), check it or leave it unknown. A value for an undeclared column declines the read (`value_for_undeclared_column`); a row with no amount column declines it (`row_without_column`); a row printing two values in one column declines it (`duplicate_values`).
- **Conversions.** Salt to sodium (and kJ to kcal) is admitted only when exactly one source row and no target row, read or unread, are printed in the stored column.
- **Left unknown wins** for a nutrient in its column, including anything derived from it; the builder refuses action combinations that cannot verify, and every correction binds exactly one resolved item (`correction_items`).
- **Serving basis (v1 simplification).** A per-serving stored column's weight is its header's own exact weight, else per 1 count; a serving line's weight is never borrowed, and the person cannot change a per-serving column's basis. So 1袋当たり with a 1袋(45g) line is per 1 count in v1. A serving size may be corrected or entered only beside a per-100 g or ml stored column, and the whole-pack option is offered only there, with an exact serving line and an exact pack count.
- **Reopen.** The verifier re-checks each of these rules from the stored manifest, candidate and retained wire text, with a tamper test per rule; the script and supplement-marker checks are not re-run, as in prefill 17.1.

### 12.2 J2 implementation note (2 December 2026)

J2 adds the Japan request and response path and the J4 tooling. Nothing is sent from the app yet: the Japanese label switch, and so the only caller that selects Japan, arrives in J3.

- **Resources** (`Packages/FoodLedgerKit/Sources/FoodLabelPhotoCapture/Resources`), pinned by SHA-256 in `OpenRouterLabelPhotoRequest` and in `LabelPhotoFreezeTests` (additive pins only):
  - `label-photo-instruction-japan-v1.txt` (`label-photo-instruction-japan-v1`): `b45e7c69b205e347562e2fa6cd503abe93b8a41a2adf9d17ef9551f7d2e7f9cb`
  - `label-photo-wire-schema-japan-v1.json` (`label-photo-wire-schema-japan-v1`, JSON schema name `label_image_extraction_japan_v1`): `c1370e85018df18a5face2b1d50c5389cc71bacfe8d4cfe960e33e562b50ef8a`
- **Request:** `OpenRouterLabelPhotoRequest(format:)` takes the format as an explicit input (Taiwan by default). Japan changes only the instruction text, the schema and its name; the model, routing and provider block, `max_tokens` (2,400), reasoning limit (500), `stream` and `usage` are the current route's. The Taiwan body golden is unchanged, and a Japan body golden pins the whole Japan body. The manifest's request record names the Japan versions and digests; the Japan pipeline already names `label-photo-instruction-japan-v1`, and J1 left no hash placeholder in production code (the verifiers do not re-check request digests, as v1 does not).
- **Response validation:** the attempt handler validates the answer under the request's format: the frozen `LabelPhotoWire.decode` for Taiwan, unchanged, and `LabelPhotoWireJapan.decode` for Japan. A wrong-format answer is a failed read (`unreadableAnswer`). The Japan decoder is the single source of truth; the schema is its structural projection, and a test checks that both agree on every required member and enumerated value, that every schema-valid sample decodes, and that only the decoder's two coherence rules (rows named exactly when the scope is `rows`; admitted header IDs) go beyond the schema.
- **Whitelist widening from the J4 labels** (mapping and verifier alike, through the shared `LabelPhotoJapanManifest` rules; the unreleased manifest and mapping files were re-pinned): the per suffixes 当り and 当 are accepted wherever 当たり and あたり are (100g当り, 1袋(45g)当り), and the serving units are a closed list read with the count 1 only: 包装, 食分, 人前, セット, パック, カップ, 切れ, 食, 袋, 個, 本, 枚, 杯, 缶, 箱, 粒, 包 (1セット(610g)当たり is per 610 g). The frozen serving grammar has no per-n count, so 2個(50g) is not exact; an unknown unit (1皿(200g)当たり) stays per 1 count. The instruction is unchanged (it lists no suffix spellings).
- **J4 tooling** (outside the app; the download and the run each still need the owner's yes):
  - Acquisition, at most 15,000,000 bytes for 20 development photos (nothing is written past the bound): `python3 Tools/NutritionLabelCaptureEvaluation/acquire_off_japan.py --out <new empty folder outside any checkout>`. It writes the photos, `off-japan-manifest-v1.json` (identities, hashes, source URLs, CC BY-SA 3.0 attribution) and `e13-japan-cases.json`.
  - Run, with a $3 total stop by default: `swift run --package-path Tools/LabelPhotoE13 label-photo-e13 --format japan --cases <folder>/e13-japan-cases.json --out <run folder outside the repository> --env-file <file with OPENROUTER_API_KEY> --stop-usd 3`. Records go to `e13-japan-records.jsonl`.
  - Report: `python3 Tools/NutritionLabelCaptureEvaluation/e13_japan_report.py --records <run folder>/e13-japan-records.jsonl --out <run folder>/j4-report.md`. `--out` must resolve (symbolic links followed) outside any git checkout, never to an input (compared ignoring case and by file identity, so a hard link is refused too), never a `.jsonl` file or a file holding records, and replaces only an existing `.md` report and only with `--force`; every check fails closed, so a git error counts as inside a checkout; a record whose charge is unknown makes the total "incomplete" rather than a number.
  - Runner safety (review of J2): one runner holds `--out` at a time (a lock for the whole run); each tap durably reserves the per-tap limit in `e13-spend-journal.log` before sending and settles it after, so a killed run still counts it; records are appended with `O_APPEND` and synced. `--out` must resolve outside the repository and any other git checkout (the same `.git` walk and two git probes as the Python tools), and the records file directly in `--out`. The spend stops count every `*.jsonl` records file of the same format in `--out`, so earlier partial re-runs are never forgotten; a folder that cannot be listed, a file that cannot be read as UTF-8 or a line that is not a record stops the run, and a charge that is not a whole plain decimal counts as the per-tap limit (unit tested in `Tools/LabelPhotoE13/Tests`).

### 12.3 J3 implementation note (3 December 2026)

J3 adds the Japanese label switch and the screens behind it. No live request was made while building it; the scripted route stands in for the model, and an internal TestFlight build still needs the owner's yes.

- **The switch.** "Japanese label" sits in its own section between Name and Brand and Read label with AI, off by default, a 44 pt toggle with a VoiceOver hint and a footer saying the photo is read with Japanese instructions and that every value must be checked. It is stored per device as `labelPhoto.japaneseLabel.v1` in the app's persistent domain (missing reads as off, off removes the value), and a Debug-only `-LabelPhotoJapanese on|off` seeds it for simulator journeys, as `-ConfirmEnrichment` does. It cannot change while a read is under way, and changing it drops a declined or failed outcome, which was for the other format.
- **One session, two attempts.** `LabelPhotoReadSession` takes an optional Japan attempt (`OpenRouterLabelPhotoRequest(format: .japan)` on the same current route, transport, key and gate). A Japan read uses the same allowance, catalogue check and in-flight guard; with no Japan attempt wired it fails before anything is checked, reserved or sent. `LabelPhotoReadFlow` reads Japan with the reader's Japan branch, the Vision locator with exactly `ja-JP` and `en-US` (`VisionLabelValueLocator(languages:)` fails closed when the running revision lacks either, instead of dropping it, because the Japan verifier requires that set) and `LabelPhotoJapanConfirmation` with the app's conversion checker and the frozen `salt_to_sodium_v1` behind the salt port. A reading that is not for the Japan format is a failed read, so a Japan read never produces a Taiwan record.
- **Unread servings-per-pack line.** The locator has nothing to look for on a printed but unread pack line, while the attention rule expects one location record per printed line, so the flow adds a `not_found` record for it (`LabelPhotoJapanSource.locationsWithUnreadLines`). It is then an item like any printed line.
- **Confirm.** The summary reads "Japanese label: check every value against the photo." Every item is its own row in the state "Check it against the photo" with Matches the photo, Correct (stored column only) and Leave unknown, and Log stays disabled until the last one is resolved. A failed check still lists its rows together, but "I've checked them" is not offered. Rows that are not items (糖質, rows the app does not store) read "Read, not stored" with no action; a printed but unread value reads "Not read" with what was printed, and its check action reads "Seen on the photo" (resolved as checked, still unknown), since there is no read value to match. Correct uses the unit and name of the conversion's target: 食塩相当量 that sodium is calculated from takes sodium in mg, a kJ row that kcal is calculated from takes kcal, and the Correct alert names it ("Sodium, calculated from salt equivalent"); once corrected, the row and the saved entry's line carry that name, never the source's. An unread 食塩相当量 takes salt in g. The J6 zero note and the J8 estimate note show when they apply, on Confirm and on the saved entry; named rows are named whether their values were read or not, and a rows statement never becomes the whole-table wording. At accessibility text sizes each value row stacks its title, value and state, and the actions stack at full width so no label is cut short (the Taiwan rows share this layout). Below accessibility sizes the actions sit on one line when they fit; otherwise the first (Matches the photo or Seen on the photo) has its own line and the others sit side by side under it (3 December 2026).
- **Copy.** The Taiwan branch's `japanese_label_signs` decline suggests turning on Japanese label. With the switch on, the Japan gate and mapping codes (`unsupported_script`, `not_a_food_nutrition_panel`, `japanese_required_row_missing`, `japanese_script_missing`, `duplicate_values`, `value_for_undeclared_column`, `row_without_column`) and the model's own decline reasons named by the Japan instruction (`not_japanese`, `no_nutrition_table`, `multiple_panels`, `unrecognised_basis`, `values_not_bound`) each have a sentence, and `unsupported_language` names Japanese labels as well as the Taiwan layout. The source line and the saved entry's Source row end "Japanese label" instead of "Traditional Chinese, Taiwan layout". The Nutrition label row subtitle and photo footer now name Japanese labels with the switch; the copy table in [nutrition-label-entry-v1.md](nutrition-label-entry-v1.md) predates this (and O1.4) and is superseded by the code. No copy classifies or interprets a value.
- **Scripted fixture.** `LabelPhotoSyntheticJapaneseLabel` is drawn in Hiragino Sans: one 1食(80g)当たり column with 熱量, たんぱく質, 脂質 printed 0, 炭水化物, a 糖質 row (tagged `unrecognised`, as the Japan instruction asks) and 食塩相当量 only, so sodium converts to 200 mg, and the label's 「この表示値は、目安です。」 as a whole-table estimate statement. The scripted transport answers by the request's schema name, so every scenario serves both formats; the Taiwan answer bytes are unchanged and pinned by a test. The fake route's sample photo follows the switch.
- **Decision: no new frozen pins.** No frozen file changed, so neither freeze test gained a pin.

## 13. Sources

- Consumer Affairs Agency, 食品表示法に基づく栄養成分表示のためのガイドライン, 6th edition (October 2026): https://www.caa.go.jp/policies/policy/food_labeling/nutrient_declearation/business/assets/food_labeling_cms206_261001_01.pdf
- 食品表示基準 (Cabinet Office Ordinance No. 10 of 2015): https://laws.e-gov.go.jp/law/427M60000002010
