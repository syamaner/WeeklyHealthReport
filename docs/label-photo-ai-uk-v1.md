# Label photo AI pre-fill: UK English v1 (#632)

Status: **contract, egress amendment and architecture gate, 13 December 2026.** **Decided by the owner on 13 December 2026:** U1 (the three-way Label choice), U2 (check every value until qualified), U3 (zeros, bounds and traces), U4 (as-prepared columns never stored), U5 (%RI never an amount), U6 (multi-language panels through their English rows), U7 (a development check, then one sealed run; each run still needs its own yes), U8 (truth drafted by a model not under test, then checked by the owner), U9 (the sealed bars) and U10 (egress) as recommended, including the E2 and E13 amendments, the reworded Japan clause and the tooling terms T1 to T4 (section 8). Each download and each run still needs its own yes. U1 code may start. The blind architecture gate returned PASS WITH CHANGES; every required change is applied (section 13). It extends the [label photo AI pre-fill v1](label-photo-ai-prefill-v1.md) route (#316) to UK English nutrition declarations, the same way the [Japan v1](label-photo-ai-japan-v1.md) contract (#593) extended it to Japanese labels. The owner's decisions in section 3 and the egress amendments in section 8 were asked one at a time. No production code, download, paid run or egress change happens in this phase; each later one needs the owner's explicit yes. Nothing here changes the Taiwan or Japan routes' sent bytes, their stored records or any frozen file.

## 1. Problem

Most packaged food the owner buys carries a UK panel, and every UK route is closed:

- The label photo route accepts only Taiwan and, on the person's switch, Japan. A UK photo reads as language `en` with a per 100 g column, `LabelFormatInference.infer` returns `.uk` (`PastedLabelConversions.swift:294-304`), and `LabelPhotoReading.hardDeclines` turns any inferred format other than the chosen one into `layout_not_supported` (`LabelPhotoReading.swift:66-72`). The reader runs the gate only for Taiwan (`LabelPhotoReader.swift:100-101`).
- The deterministic UK pasted reader v2 was not shipped: 19 of 24 fresh labels declined, and the owner parked deterministic parsing (7 November 2026, [P4 record](pasted-nutrition-label-uk-english-v2-p4.md) section 3).
- The AI pasted text route was closed under D38 (9 November 2026, [pasted label AI text v1](pasted-label-ai-text-v1.md)): it missed bar 2 and the latency bar on its held-out set.
- The prefill contract's locale axis already names the path: "adding UK photos needs the UK untouched set the evaluation deferred, and its own contract" (prefill 12.4). That set now exists (`off-uk-v1`, section 11), and this is its contract.

So a typical UK item today goes barcode miss (or an Open Food Facts value the person cannot see the label behind), photo declined, then manual entry.

## 2. Scope

**In v1:** the AI photo route reads a UK English nutrition declaration (the format of retained Regulation (EU) No 1169/2011, Articles 30 to 35 and Annex XV) when the person says the label is UK English. Every stored value is an item the person checks against the photo before Log is possible, until the UK route qualifies on the sealed set (U2, section 11). The route ends on the shared Confirm screen with one Log action, as today.

**Not in v1:** pasted UK text (on device or AI; both stay closed), US Nutrition Facts panels, front-of-pack traffic-light values as a source, vitamins and minerals (not ledger keys), per-component multipack panels, and any change to Taiwan or Japan behaviour beyond the decline copy in section 6.

## 3. Owner decisions

Asked one at a time, in this order. U1 to U10 decided by the owner on 13 December 2026 as recommended.

| ID | Question | Recommendation |
|---|---|---|
| U1 | How a UK read is chosen | **Decided (owner, 13 December 2026): as recommended.** **The person chooses it.** The Japanese label switch becomes a "Label" choice with three values (Taiwan, Japanese, UK English), remembered per device; an existing `labelPhoto.japaneseLabel.v1` value of on reads as Japanese, so no one's setting changes. The default for a device with no value stays Taiwan, so no existing behaviour changes; the owner picks UK English once and it is remembered. The alternative, inferring UK from a Taiwan-instruction answer, would send UK photos under bytes never qualified for UK and need a second paid request to re-read; it is not recommended. A Taiwan read whose answer infers `.uk` keeps its `layout_not_supported` decline but its copy suggests choosing UK English (section 6), as the Japan signs decline does. |
| U2 | Check every value until qualified | **Decided (owner, 13 December 2026): as recommended.** **Yes**, as Japan J2. Every cell whose nutrient is a ledger key, every conversion source cell (salt when sodium is converted from it; `energy_kj` when kcal is converted from it) and every printed serving line is an attention item with the reason `unevaluated_locale`, even when found and passing every check, resolved one row at a time with no bulk action. A later attention version may drop the reason only after the sealed run passes its bars (section 11.5) and the owner says so. |
| U3 | A printed `0`, `<0.5 g`, `Trace` and `-` | **Decided (owner, 13 December 2026): as recommended.** **`0` stored as printed**, as every route does (a printed `=` value, 0 included, becomes an exact measured value, `PastedLabelSource.swift:543-551`; the Japan J6 precedent), with a Confirm note when any stored cell printed 0: "On UK labels 0 g may mean less than 0.5 g per 100 g (0.1 g for saturates, 0.01 g for salt)." These are the rounding thresholds of the European Commission tolerances guidance (December 2012, Table 4). **`<x` is an upper bound**, as v1 reads bounds. **`Trace`, `Tr` and a dash are not declared:** shown as printed, never zero and never a stored value, so the nutrient stays unknown and the person may enter one (the text route's D30 precedent). The frozen candidate cannot hold a not-declared cell (`LabelComparator` is only `=`, `<`, `<=`, `LabelCaptureCandidate.swift:80-84`), so these cells live in the UK reading's own details, as Japan's unread cells do (section 5). Storing a printed 0 as a bound is a later version. |
| U4 | "As prepared" columns | **Decided (owner, 13 December 2026): as recommended.** **Read, never stored in v1.** The UK schema gives each amount header a `state` (`as_sold`, `as_prepared`, `unstated`). The stored column is per 100 g or ml as sold (or unstated), else per portion as sold with the header's own exact weight, with no copied rule: following the Japan precedent ([Confirm column choice v1](confirm-column-choice-v1.md) 16.4), the UK projection drops `as_prepared` headers and their cells, then calls the frozen `PastedLabelStoredColumn.headerID`, `PastedLabelSource.storedBasis` and `LabelColumnOptions.offeredHeaderIDs` on that filtered projection (the frozen `headerID` takes the first per 100 header whatever its state, `PastedLabelConversions.swift:230-233`, so it must never see a prepared header). This is recorded as a UK clause under column choice 16.4. Every as-sold column is offered, as for Japan. As-prepared columns are shown as "As prepared, not stored" and are not offered as a column switch target, because the daily export has no field for the state and a prepared value would export looking like an as-sold one. A panel whose amount columns are all `as_prepared` declines (`as_prepared_only`): the prepared values include other ingredients (milk, water) the person may or may not have eaten. Storing a prepared column is a later version with an export field. |
| U5 | The reference intake (%RI) column | **Decided (owner, 13 December 2026): as recommended.** **Never an amount, never stored, never an attention item.** It is read as `reference_intake` with unit `%`, as the v1 wire already allows (`LabelPhotoWire.swift:11`), and excluded from attention as both earlier routes do (`LabelPhotoAttentionJapan.swift:44`). The 8,400 kJ / 2,000 kcal "reference intake of an average adult" line is not a value. A header that names two bases (`per 100g/ml`) declines, as the text route's D33. |
| U6 | Multi-language panels | **Decided (owner, 13 December 2026): as recommended.** **Read when the rows are printed in English.** Imported food sold in the UK often prints English beside French, German or other languages. The model reads the English row labels and reports `en_multi`; the UK mapping projects it to the candidate's `.english` (`LabelLanguage` has no multi-English case and `.mixed` infers as ambiguous, `LabelCaptureCandidate.swift:66-71`, `PastedLabelConversions.swift:301-302`) and keeps the wire string in the projection, as the Japan reader does. A panel with no English row labels declines (`not_english`). Irish-language panels beside English follow the same rule. |
| U7 | How the route is qualified, and what the result changes | **Decided (owner, 13 December 2026): as recommended; each run and download still needs its own yes.** **Two steps.** First a development check on the 20 `off-uk-v1` development photos, case by case with no bar, as Japan J4 (spend stop $3), before the picker ships. Then, once the UK files are frozen and the sealed truth is verified, one run on the 40 sealed photos against pre-registered bars (section 11.5), spend stop $6. A pass lets the owner decide whether a later attention version drops `unevaluated_locale` and checks only not found, ambiguous, flagged and failed items, as Taiwan does; a miss leaves check every value in place, and the route still ships under U2. Each download and each run needs the owner's yes. |
| U8 | How sealed truth is drafted (pass 1) | **Decided (owner, 13 December 2026): as recommended; sending the sealed photos (T3) still needs its own yes.** **The decision A method**, the one used for the untouched Taiwan set: pass 1 by a vision model that is not under test and not Claude (Qwen 3.5 VL on its ZDR endpoint, as the evaluation's section 9.4 did, if it is still listed with image input and ZDR on the day), then the owner's pass 2 against every image. The alternative, starting pass 1 from the Open Food Facts nutriments already saved in `product-metadata/`, sends nothing anywhere but covers only per 100 g as-sold values entered by contributors, so per-portion, %RI, bound and serving cells would all be typed by the owner. |
| U9 | The sealed bars | **Decided (owner, 13 December 2026): as recommended.** **Zero identity mismatches; no-edit tables at least 80% of usable sealed tables; at most 2 silent-error tables, each reported; no silent error in energy, salt or sodium; median cost at most $0.04 (route v3 prices); p90 tap latency at most 20 s.** Taiwan's E13 bars, with cost moved to route v3's $4 / $20 per million prices (prefill 17.23) and silent errors bounded, because a pass removes the person's per-value check. |
| U10 | Egress | **Decided (owner, 13 December 2026): approved as recommended; each step still needs its own yes.** **Approve the E2 and E13 amendments in section 8**, the rewording of the Japan clause that U1 makes necessary, and the evaluation tooling terms T1 to T4 for the development check, refills, truth drafting and sealed run, recorded in `privacy-and-egress.md` as the earlier evaluation tooling is. |

## 4. Semantics (retained Regulation 1169/2011 as it applies in Great Britain; DHSC technical guidance)

- **Mandatory rows, in mandated order** (Article 30(1), Annex XV): energy (kJ and kcal, both mandatory, technical guidance p. 9), fat, of which saturates, carbohydrate, of which sugars, protein, salt. Labels print "of which saturates" and "of which sugars" as sub-rows; the v1 parent rule applies (a parent is kept only when it names a row present).
- **Optional rows** (Article 30(2)): mono-unsaturates, polyunsaturates, polyols, starch, fibre, vitamins and minerals. Fibre is optional in Great Britain. Polyols, starch and the unsaturates are not ledger keys and read as `unrecognised` (shown, not stored).
- **Mapping:** energy kJ → `energy_kj` (a conversion source only, never stored, `PastedLabelConversions.swift:224-227`); energy kcal → `energy_kcal`; fat → `fat`; saturates → `saturates`; carbohydrate → `carbohydrate`; sugars → `sugars`; fibre → `fibre`; protein → `protein`; salt → `salt`; sodium, if printed → `sodium`. UK carbohydrate excludes fibre and includes polyols (Annex I).
- **Salt:** salt = sodium × 2.5 (Annex I). Sodium is derived through the frozen `salt_to_sodium_v1` at 2.5, called not copied, which is the UK legal factor exactly; unlike Japan (J1) there is no approximation. The optional "salt content is exclusively due to naturally occurring sodium" statement is not read. A printed sodium row is stored as printed and salt is not converted. The frozen `PastedLabelConversions.conversions` cannot see a not-declared sodium row, so a UK conversion-admission rule mirrors `LabelPhotoJapanSource.conversionAdmitted` (`LabelPhotoJapanSource.swift:84-92`) in full, for every rule (`salt_to_sodium_v1` and `kj_to_kcal_v1`): a conversion is admitted only when its target is printed nowhere in the stored column (read, unread or not declared) and exactly one source row is.
- **Missing mandatory rows:** in gate v2 a missing required row is a G3 flag shown on Confirm, never a decline; only `unsupported_script` and `not_a_food_nutrition_panel` decline (`LabelDeclineGate.swift:31-32, 56-60`). The UK route keeps that: a panel without a kJ, kcal or salt row is read and flagged. When the row is printed but not declared (`Trace`, dash), Confirm shows that row as "Not declared" rather than missing; the G3 flag is still recorded unchanged in the manifest.
- **Energy:** both units are printed, so no kJ to kcal conversion is applied when kcal is read; `kj_to_kcal_v1` (4.184) applies only when kcal is missing, as today.
- **Basis** (Articles 32 and 33): per 100 g or per 100 ml is mandatory; per portion is optional and additional, with the portion quantified (`per 30g serving`, `1/2 pack (150g)`, `per biscuit (12.5g)`). A portion without a printed mass is per 1 count, as v1 and Japan (Japan contract section 4). The stored column rule is U4.
- **%RI** (Article 32, Annex XIII Part B): U5.
- **Zeros, bounds and traces:** U3. Rounding (Commission tolerances guidance, Table 4): energy to 1 kJ or kcal; fat, carbohydrate, sugars, protein and fibre to 0.1 g below 10 g, "0 g" or "<0.5 g" at or below 0.5 g; saturates "<0.1 g"; salt to 0.01 g below 1 g, "0 g" or "<0.01 g" at or below 0.0125 g. "Contains negligible amounts of …" (Article 34(5)) reads as not declared for the nutrients it names.
- **Arithmetic:** `label-arithmetic-checks-v2` with jurisdiction `uk`, which already exists: energy as 4p + 4c + 9f, and with a fibre row also 4p + 4c + 9f + 2·fibre, either form passing, allowing max(15 kcal, 10%) (`LabelArithmeticChecks.swift:145, 212-217`). Declared values are averages and are often calculated, so a failed check is a reason to look, not proof of an error.
- **Layouts:** tabular (columns per 100 g, per portion, %RI, sometimes as prepared) or linear run-on text when space is short (Article 34(2)). Both are in scope; a linear declaration maps to the same rows.
- **Northern Ireland:** EU Regulation 1169/2011 as amended in the EU applies under the Windsor Framework. The panel format is the same, so NI labels are in scope without a separate rule.

## 5. How the frozen code is reused or avoided

UK is closer to the frozen code than Japan was: gate v2, the arithmetic table and format inference already know a UK format. The photo-specific v1 files do not.

| Frozen item | UK situation | How v1 handles it |
|---|---|---|
| `LabelDeclineGate` v2 (`LabelGateFormat.uk`, required rows energy kJ, energy kcal, fat, saturates, carbohydrate, sugars, protein, salt, `LabelDeclineGate.swift:4-6, 95-98`) | Already a UK gate | **Called unchanged** with `format: .uk`. So prefill invariant 6 holds for UK as written, with no amendment (Japan needed one) |
| `LabelFormatInference` (returns `.uk` for English with a per 100 column, salt or kJ) | Already UK | Called; a UK read whose candidate does not infer `.uk` declines (`layout_not_supported`), mirroring Taiwan, so a UK read never produces a Taiwan record |
| `LabelArithmeticTable`, `LabelArithmeticChecksV2` | Jurisdiction `uk` exists | Called with `uk`; the manifest records `arithmetic_jurisdiction` |
| `PastedLabelConversions` (`salt_to_sodium_v1`, `kj_to_kcal_v1`) | Exact for UK | Called unchanged |
| `LabelPhotoWire` (`label-photo-wire-schema-v1`, pinned by `LabelPhotoFreezeTests`) | Has `en` and `reference_intake` but no header state and no not-declared cells | `LabelPhotoWireUK`, its own strict decoder and schema `label-photo-wire-schema-uk-v1` (U3, U4, U6) |
| `LabelPhotoWireMapping` (pinned; ready languages `en`, `zh-Hant`, `mixed`) | Would map UK but cannot carry state or not declared | `LabelPhotoWireMappingUK`, calling the v1 helpers where they fit, as the Japan mapping does |
| `LabelPhotoReading.labelFormat` and `launchScope` (`["taiwan_nutrition_labelling"]`, `LabelPhotoReading.swift:18-19`), required by the v1 verifier (`LabelPhotoSource.swift:367`) | Taiwan only | A UK source and manifest with `label_format` `uk_nutrition_declaration` and `launch_scope` `["uk_nutrition_declaration"]`, the gate's own format name |
| `LabelPhotoAttention.Reason` and the v1 manifest's attention codec (pinned) | Closed reasons | `LabelPhotoAttentionUK` (v1 reasons plus `unevaluated_locale`), reusing the shared item types as Japan does |
| `LabelPhotoServingPolicy` (pinned, v1 manifests only) | A UK serving conversion would fail reverification | `label-photo-serving-uk-v1`, registered in the unfrozen composite `LabelServingPolicy`. A per-portion stored column's weight is its header's own exact weight, else per 1 count (Japan's rule A, `LabelPhotoJapanSource.swift:94-98`); the frozen serving-size grammar is generic and is called, not extended |
| `LabelPhotoManifest` (pinned, v1 only) | UK fields and reasons | `LabelPhotoUKManifest`, its own strict codec, version `label-photo-ai-uk-v1` |
| `LabelValueMatcher` (`label-photo-vision-locate-v3`, pinned) | Latin units and `lessthan` already handled | Called unchanged; the Vision languages are exactly `en-US`, strict, recorded in `locations.languages` |
| `PastedLabelStoredColumn.headerID` (first per 100 header, `PastedLabelConversions.swift:230-233`) | Cannot see `state`; a prepared per 100 column printed first would be chosen | The UK projection drops as-prepared headers and cells, then the frozen `headerID`, `storedBasis` and `offeredHeaderIDs` run on it, in the mapping and the verifier alike (U4), so prefill invariant 6 (called, not copied) holds |
| `LabelCaptureCandidate` (`LabelComparator` `=`, `<`, `<=`; `LabelLanguage` without multi-English) | No not-declared cell; `en_multi` has no case | Not-declared cells and the wire language string live in a UK details member on `LabelPhotoReading` (not pinned, `LabelPhotoReading.swift:33-38`); `en_multi` projects to `.english` (U6) |
| `PastedLabelConversions.conversions` | Would convert salt beside a not-declared sodium row | The UK conversion-admission rule (section 4, Salt) filters its result, as Japan's does |

`LabelPhotoFormat` (`LabelPhotoReading.swift:7-10`) is not pinned and gains `case uk = "uk_nutrition_declaration"`. Every `switch` over it (request pins, `OpenRouterLabelPhotoAttempt.swift:60-64`, the read session and flow, the reader, Confirm backings at `LabelPhotoSourceModel.swift:85-88`) gains a UK branch; the compiler lists them.

## 6. Confirm and copy

- A summary line: "UK label: check every value against the photo." Log stays disabled until every item has a resolution (`checked`, `corrected`, `entered`, `left_unknown`); no bulk action resolves an `unevaluated_locale` item.
- The U3 zero note shows when a stored cell printed 0; `Trace` and dash cells read "Not declared" with what was printed; %RI and unrecognised rows read "Read, not stored"; an as-prepared column reads "As prepared, not stored" and is not offered in the column choice.
- The source line and the saved entry's Source row end "UK English label" instead of "Traditional Chinese, Taiwan layout" (`LabelPhotoText.swift:193, 254`), and the picker's footer says the photo is read with UK instructions and that every value must be checked.
- Decline copy: the Taiwan branch's `layout_not_supported` for a candidate inferring `.uk` suggests choosing UK English; the UK branch's gate and mapping codes (`as_prepared_only`, `not_english`, `multiple_panels`, the gate v2 UK codes) each have a sentence. Copy only: no Taiwan or Japan decision changes.
- No copy classifies or interprets a value; the traffic-light colours are never shown or read.

## 7. Versions and stored records

| Item | Version |
|---|---|
| Manifest | `label-photo-ai-uk-v1` (own strict codec) for an unswitched save; `label-photo-ai-uk-v2` (the v1 members unchanged plus `column_choice`) when the person switches between as-sold columns, following [Confirm column choice v1](confirm-column-choice-v1.md) decision A and the Taiwan and Japan v2 precedent, so an unswitched save never changes bytes |
| Wire schema | `label-photo-wire-schema-uk-v1` (JSON schema name `label_image_extraction_uk_v1`): `language` `en` or `en_multi`; header `state`; cell `declared` (`value`, `bound`, `not_declared`) |
| Mapping | `label-photo-wire-mapping-uk-v1` |
| Instruction | `label-photo-instruction-uk-v1` (used only when the person chooses UK English) |
| Gate | `label-capture-decline-gate-v2`, format `uk_nutrition_declaration` (frozen, unchanged) |
| Arithmetic | `label-arithmetic-checks-v2`, `arithmetic_jurisdiction` `uk` |
| Conversion | `pasted-label-conversions-v1` |
| Serving | `label-photo-serving-uk-v1` |
| Attention | `label-photo-attention-uk-v1` |
| Locator | `label-photo-vision-locate-v3`, Vision languages exactly `en-US` |
| Source | `schemaVersion = "label-photo-ai-uk-v1:uk_nutrition_declaration"`, and `label-photo-ai-uk-v2:uk_nutrition_declaration` with the `#header=` source ID suffix after a switch (column choice 16.2 precedent); `label_format` and `launch_scope` as section 5; the UK dispatcher's version list is append-only |

- **Store and archive** (the Japan precedent, its section 7): `foodContractVersion` 16 (today 15, `CanonicalFoodArchive.swift:47`; no open branch claimed 16 on 13 December 2026, to be re-checked when U1 starts); a metadata-only migration `v16_label_photo_uk`; `minimumContractVersion` 16 whenever any evidence has `captureMethodVersion` `label-photo-ai-uk-v1` or `-v2`; a `holdsUKLabelPhoto` decode guard beside the Japan one (`CanonicalFoodArchive.swift:131-135`) rejects such evidence below 16; the store `schemaVersion` moves from 15 to 16 (`FoodLedgerGRDBStore.swift:23`) with the integrity identity `food-ledger-v16` (`:1420`); `retiredFoodContractVersions` stays `{12}` (`CanonicalFoodArchive.swift:51`). Archives without UK evidence keep identical bytes; older binaries decline a contract 16 archive cleanly.
- **Verification:** `LabelSourceAdmission` routes `label-photo-ai` evidence by `captureMethodVersion` to the v1, Japan or UK verifier. Today it is "Japan, else v1" (`LabelSourceAdmission.swift:38-40`), so the UK test must come before the v1 fallthrough. Each verifier rejects the others' evidence, and a relabel between any two manifests, v2 versions included, fails. Taiwan and Japan records decode, verify and re-encode byte for byte. The UK verifier requires the Vision language set, as the Japan one does.
- **Daily food export:** no new field and no new transform value (`salt_to_sodium_v1` already exists). UK photo values export as `label_checked_by_you` with a `label-photo-ai:` source release, as Taiwan and Japan.

## 8. Egress

No new destination and no new kind of data. E1 and E3 to E12, E14 to E16 hold unchanged, including the shared day record: UK reads count toward the same 30 reads and $1.00 a day (E10 as amended by 17.23) and the same $0.10 per tap (E9). Two approved terms are amended; **the owner approved both amendments on 13 December 2026 (U10):**

- **E2 payload:** still one prepared image, a fixed instruction and a fixed schema. When the person chooses UK English, the instruction and schema are the UK versions (fixed text, pinned by SHA-256). Taiwan and Japan requests are byte-identical to today.
- **E13 qualification:** for UK, the development check (U7) precedes the picker, and the sealed run against the U9 bars decides only whether a later version may stop checking every value. Until then U2 makes every value a person's check.
- **[privacy-and-egress.md](privacy-and-egress.md):** U1 removes the Japanese label switch, so the row's Japan clause ("only when the person turns on the Japanese label switch", line 58) would go stale. Proposed wording for both: "(the Japanese nutrition label versions, label-photo-ai-japan-v1, only when the person chooses Japanese as the label, and the UK English versions, label-photo-ai-uk-v1, only when the person chooses UK English)". The owner approved this wording on 13 December 2026 (U10); it is pinned verbatim by `testTheLabelPhotoPrivacyRecordsAreInForceVerbatim` (`LabelPhotoPresentationTests.swift:678`, wording at `:689`, contract links at `:690`) as the Japan wording was, and lands with U3, the phase that replaces the switch with the choice, so the row never describes a choice the app does not have.

**Evaluation tooling (developer tooling on the owner's Mac, not app egress), terms approved by the owner on 13 December 2026 (U10); each step still needs its own yes before it runs.** On approval these are recorded in `privacy-and-egress.md` as a developer tooling paragraph, like the earlier evaluation tooling paragraphs there, in force (never under an "Approved, not yet in force" heading, which `LabelPhotoPresentationTests.swift:696` asserts is absent) before the T1 run in U2:

- **T1 development check:** the 20 development photos, already on disk, through the approved route with the UK instruction, spend stop $3.
- **T2 refills:** downloading refill photos from orders 61 to 100 of `off-uk-v1` from `images.openfoodfacts.org`, in order, only to replace exclusions recorded from truth (section 11.3), at most 15,000,000 bytes. A refill becomes sealed, so T2 runs as a script with the same freeze guard as T3 and reports counts only; no agent session downloads or opens a refill.
- **T3 truth drafting:** sending each sealed photo once to the U8 pass 1 model through OpenRouter (ZDR, no fallbacks, data collection denied), spend stop $3. Public Open Food Facts images, CC BY-SA 3.0. If Qwen 3.5 VL is not listed with image input and ZDR on the day, T3 stops and the owner chooses; no other model drafts truth without a fresh approval.
- **T4 sealed run:** the 40 sealed photos (plus refills) once through the approved route with the frozen UK configuration, spend stop $6.

## 9. Invariants

All prefill v1 invariants hold; invariant 6 holds as written for UK (section 5). Amended:

- **Invariant 9** becomes **"Taiwan, and Japan or UK English when the person chooses it; everything else declines."**

Added:

1. No frozen file changes: `ReaderV3FreezeTests` and `LabelPhotoFreezeTests` pass with only additive pins.
2. A UK read never produces a Taiwan or Japan record, and the reverse. A UK read whose candidate infers anything but `.uk` declines; a Taiwan read inferring `.uk` declines as today; a Japan read of an English panel declines (found in U1 as `row_without_column` from the Japan mapping, before the Japan gate and its expected `japanese_script_missing` are reached; test 3 shows it, see 12.1). No Taiwan or Japan request byte, decision or record changes.
3. Every stored UK value needs a person's resolution before Log, one row at a time, until a later version says otherwise after a passing sealed run.
4. %RI is never an amount and never stored; `Trace` and a dash are never zero.
5. An as-prepared column is never stored in v1, by default or by a column switch; a panel with only as-prepared columns declines.
6. No medical classification or interpretation in any UK copy; traffic-light colours are never read or shown.

## 10. Architecture

### 10.1 Responsibilities and files

| Layer | New or changed | Responsibility |
|---|---|---|
| `FoodLabelPhotoReading` | `LabelPhotoWireUK.swift`, `LabelPhotoWireMappingUK.swift`; a UK branch in `LabelPhotoReader.swift` calling gate v2 `.uk` | Pure wire, mapping and gate use |
| `FoodLedgerApplication` | `LabelPhotoFormat.uk`; a UK details member on `LabelPhotoReading` (not-declared cells, wire language, header states); `LabelPhotoUKManifest.swift` (v1 and v2), `LabelPhotoAttentionUK.swift`, `LabelPhotoServingPolicyUK.swift`, `LabelPhotoUKSource.swift` with its conversion admission; UK review and confirmation types; UK branches in admission (before the v1 fallthrough) and the callers Japan listed (its section 7); `holdsUKLabelPhoto`, contract 16, store schema 16 | Records, verification, attention, serving, compatibility |
| `FoodLedgerGRDB` | `v16_label_photo_uk` | Metadata-only migration |
| `FoodLabelPhotoCapture` | `label-photo-instruction-uk-v1.txt`, `label-photo-wire-schema-uk-v1.json`, their pins in `OpenRouterLabelPhotoRequest`; UK response validation in the attempt handler; the `en-US` locator set; a scripted UK fixture | Adapters |
| `FoodLedgerPresentation` and app | The Label choice replacing the Japanese switch (U1) with its preference migration; a UK case in the Confirm `Backing` enum (`LabelPhotoSourceModel.swift:85-88`) and the screen model's; UK copy and Confirm notes | Copy and views |

Dependency direction and the boundary script are unchanged: no new target.

### 10.2 Extension axes

- Locale stays an axis: UK is a third set of files beside Taiwan and Japan, never an edit to their files. A fourth locale is a new contract.
- The Label choice is a closed enum of formats the app has contracts for; it is not a free language list.
- With three locales the `switch` over `LabelPhotoFormat` spreads across about seven files. A fourth locale should first consider a per-locale strategy owned by the consumer; v1 keeps the switch, as Japan did.
- Closed: the frozen parser and photo files, the payload shape, routing and the Taiwan and Japan pipelines.

### 10.3 Contract tests (written first)

1. Wire: the UK schema decodes `en`, `en_multi`, header `state` and cell `declared`; unknown keys refused; v1 and Japan answers do not decode as UK, and the reverse.
2. Mapping: synthetic UK tables for per 100 g plus per portion plus %RI; per 100 ml; linear text; `<0.5 g` as a bound; `0 g` stored as 0 with the zero note; `Trace` and dash not declared; %RI never stored; as sold plus as prepared stores as sold, including a prepared per 100 column printed before the sold one, which saves, verifies and reverifies on reopen; as prepared is never a switch target; as prepared only declines; a two-basis header declines; a portion with no mass is per 1 count; sodium printed is not converted.
3. Gate: a UK table passes gate v2 `.uk`; a missing kJ, kcal or salt row is a G3 flag on Confirm, not a decline; a `Trace` mandatory row shows "Not declared", not missing; an `en_multi` panel infers `.uk` and passes the gate; a UK read of a Taiwan or Japanese label declines; a Taiwan read of a UK label declines with the new copy key and no other change; a Japan read of a UK label declines.
4. Conversion: a salt-only UK record converts under `salt_to_sodium_v1` and verifies on save and reopen; a `Trace` or dash sodium row beside salt gives no conversion; a not-declared kcal row gives no kJ to kcal conversion; two salt rows in the column give none; and the verifier refuses a manifest that claims one.
5. Serving: UK serving conversions reverify under `label-photo-serving-uk-v1`, covering `per 30g serving`, `1/2 pack (150g)`, `per biscuit (12.5g)` and a portion with no mass (per 1 count); Taiwan and Japan serving goldens unchanged.
6. Attention: the item set is exactly ledger-key cells, conversion source cells and printed serving lines; %RI, unrecognised and not-declared rows create none; the verifier recomputes it; no bulk action resolves `unevaluated_locale`; Log disabled until all resolved.
7. Manifest and verifier: the verifier refuses a v1 manifest whose stored header is as prepared and a v2 manifest whose `column_choice` or `offered` names one; `offered` equals `offeredHeaderIDs` of the as-sold projection; an `en_multi` projection reverifies on reopen; strict codec goldens; canonical bytes; Taiwan and Japan goldens unchanged; an unswitched save writes `label-photo-ai-uk-v1` and a switched one `-v2`; admission routes UK evidence (v1 and v2) to the UK verifier before the v1 fallthrough; cross-relabel rejected among Taiwan, Japan and UK, v1 and v2 alike.
8. Archive and store: `minimumContractVersion` checks UK (16) before Japan (15), and an archive holding both reports 16; contract 15 export goldens keep identical bytes; a store at schema 16 is declined by a schema 15 reader; UK evidence under 16 fails decode; the migration keeps every row's bytes.
9. Request: Taiwan and Japan body goldens unchanged; a UK body golden carries only the UK instruction, the UK schema and one image; UK answers validate under the UK decoder only.
10. Preference and egress records: a stored Japanese switch value of on reads as Japanese; no value reads as Taiwan; the choice cannot change during a read; the reworded label photo row in `privacy-and-egress.md`, with both locale clauses, is pinned verbatim (`LabelPhotoPresentationTests.swift:689`), and the row's contract-link column gains `label-photo-ai-uk-v1.md`, re-pinned (`:690`).
11. Freeze: both freeze tests pass with only additive pins; every new version string is pinned.
12. Journey (simulator, scripted transport): choose UK English → a synthetic UK fixture photo drawn by the app's tests (no Open Food Facts image is committed: those are CC BY-SA 3.0) → Read → Confirm with every row needing its own tick → Log → reopen verifies.
13. Tooling: the truth drafting (T3) and sealed run (T4) scripts refuse to read any sealed file unless `frozen-contract-uk-v1.json` exists and its SHA-256 matches the one recorded in this contract.

## 11. Qualification plan (U7 to U9)

### 11.1 The set

`~/WHR-label-eval-private/off-uk-v1/` (collected 10 November 2026, outside the repository): UK rows of the Open Food Facts CSV export (Last-Modified 7 November 2026, SHA-256 `8aff934f…`) whose selected nutrition image is `nutrition_en`, minus 221 barcodes used before, 109,087 eligible, ordered by the SHA-256 of the 13-digit barcode. Orders 1 to 20 are development, 21 to 60 sealed (files 0444, directory 0555), 61 to 100 an undownloaded refill pool. Manifest SHA-256 `2075e4e0…`; `seals.txt` verified (61 lines, 0 mismatches). No truth exists yet.

### 11.2 Who may see what

- **Development photos** (1 to 20) may be viewed, read by the route, tuned against and used in local fixtures by anyone. They are exposed from the development check on and never count as sealed evidence. Fixtures built from them stay local and uncommitted (CC BY-SA 3.0, test 12).
- **Sealed photos** (21 to 60 and any refill that replaces one) are never viewed, OCR'd, decoded beyond header checks, or sent to any model before the single sealed run, with one exception: the truth step (11.3), which shows them only to the U8 pass 1 model (never Gemini 4 Argon or any model under test, and never Claude) and to the owner. No agent that writes or tunes the UK instruction, schema, mapping or rules ever sees a sealed image, a draft, a truth record or the sealed products' `product-metadata/` JSON, which holds contributor-entered nutriments; agents see only counts and case IDs.
- **Order matters:** the UK files are frozen (11.4) before the sealed set is unsealed for truth, so nothing learned from truth can reach the configuration under test.
- **Enforced, not only promised.** The sealed files are readable (0444), and the set's manifest maps order numbers to barcodes, whose public Open Food Facts pages show contributor nutriments. So: (a) every agent session that writes or tunes the UK route works with read roots that exclude all of `off-uk-v1/` apart from `development/`, naming explicitly the order-to-barcode `manifest-v1.json` at its root, `seals.txt`, `product-metadata/`, `export/` and the sealed folder, and its brief says so; (b) the freeze record's case list names case IDs and image SHA-256 values, never barcodes; (c) the T3 and T4 scripts refuse to read a sealed file unless `frozen-contract-uk-v1.json` exists and its SHA-256 matches the one recorded here (test 13); (d) the owner's review page is generated by a script whose output no agent reads; (e) each step appends who ran it (owner, script, or which agent session) and when to the private collection log; (f) the T4 outputs (raw replies, per-case scorer records, the `e13-uk-*` records) hold values read from sealed images, so they stay in the private run folder and agents see only counts and bar results, as with T3; (g) the owner, not the tuning agent, records the expected SHA-256 of the freeze file in this contract.

### 11.3 Truth without exposure

1. **Freeze first** (11.4), then unseal for truth only, recorded in the collection log with the manifest SHA-256.
2. **Pass 1** by the U8 method, run by a script, not an agent session: each sealed photo once to the pass 1 model (T3), the draft written to a private folder outside the repository, never printed. The script reports only counts, failures and cost.
3. **Pass 2** by the owner in a private review page (the existing review page pattern), checking every cell against the image at full zoom, at least 24 hours after any edit, and recording exclusions (not a UK panel, unreadable, multiple panels, as prepared only) and required declines. The owner does not change the frozen configuration.
4. **Refills:** excluded orders are replaced from 61 onwards in order (T2), drafted and checked the same way. Exclusions are decided from truth only, never from any route output.
5. **Adequacy, pre-registered and checked from truth only:** at least 30 usable sealed tables, at least 10 with a per-portion column, at least 10 with a %RI column, at least 5 with a printed 0, bound, `Trace` or dash cell, and the required declines counted. A shortfall makes the run a diagnostic, never a pass.
6. **Pin:** the truth fixture's SHA-256 is recorded in this contract before the run. The committed form holds hashes, coverage tags and counts only; values stay private, as the Taiwan untouched truth's case IDs did.

### 11.4 Freeze record

Before unsealing, a `frozen-contract-uk-v1.json` (in the evaluation tools folder) records the SHA-256 of: the UK instruction and schema, the UK mapping, attention and serving sources, the route identity (model, endpoint, `max_tokens`, reasoning limit), the scorer, the bars (U9) and the case list. Any change after this point is a new freeze, and a new freeze after truth exists spends the sealed set.

### 11.5 Sealed run and bars

- One run of the frozen configuration on the sealed set (T4) through the approved route, with the E3 preparation, through `Tools/LabelPhotoE13` with a `--format uk`, spend stop $6.
- Bars (U9): zero identity mismatches; no-edit tables at least 80% of usable sealed tables; at most 2 silent-error tables, each reported case by case; no silent error in energy, salt or sodium; median cost at most $0.04; p90 tap latency at most 20 s.
- **Pass:** the owner decides whether `label-photo-attention-uk-v2` drops `unevaluated_locale` (a new contract amendment, attention and manifest version; v1 records stay as they are).
- **Miss:** U2 stays in force; the sealed set is spent and becomes development data; any retry needs a newly collected sealed set. The bars are never loosened after the run.

## 12. Phasing (one PR each)

| Phase | Content | Egress |
|---|---|---|
| U0 | This contract, the owner's decisions, the egress amendments and a passing gate | None |
| U1 | Pure core and records: wire, mapping, gate use, attention, serving, manifest, verifier, admission, contract 16 and migration; tests 1 to 8 and 11 | None |
| U2 | UK instruction and schema resources, request pins and response validation (test 9), `--format uk` in the E13 tool, then the development check (T1) | Owner's yes for the run |
| U3 | The Label choice and its preference migration (test 10), wiring, Vision languages, copy, Confirm notes, scripted fixture, journey QA (test 12); internal TestFlight on the owner's yes | Live, as approved |
| U4 | Freeze record and the script guards (test 13), truth (T2, T3, owner pass 2), sealed run (T4), result recorded here | Owner's yes for each step |

### 12.1 U1 implementation note (13 December 2026)

U1 follows the Japan J1 rules (Japan 12.1) and [Confirm column choice v1](confirm-column-choice-v1.md) section 16. These choices bind U2 and U3 and narrow sections 4 to 7 where they differ:

- **Mapping.** A value is read only through one whole-string whitelist shared with the verifier (`LabelPhotoUKManifest.exactValue`): an optional `<`, `<=`, `≤` or "less than", ASCII digits with at most one decimal point, and a unit (or the one unit the row label prints in brackets, or the energy unit an energy row prints). Its `declared` kind must agree with the parse (`value` is `=`, `bound` is `<` or `<=`); a disagreement, a comma decimal, an approximate or ranged amount, or a percentage in an amount column is an unread cell. `not_declared` is honoured only for `Trace`, `Traces`, `Tr`, `Tr.`, a dash or "negligible"; any other text is unread. A disagreeing or inexact per 100 header is left out with its values unread, and a per-portion or %RI header that prints a per 100 basis is left out the same way.
- **Nothing printed is dropped.** As Japan: a printed labelled row with no value in any amount column is an unread cell in the as-sold stored column; `value_for_undeclared_column`, `row_without_column` and `duplicate_values` decline the read, as do `two_basis_header`, `as_prepared_only` and `not_english`.
- **The as-sold projection (U4).** The reading's candidate keeps every header and cell, as-prepared ones included, and the read details record each header's state. Format inference, gate v2 `.uk`, the arithmetic, `PastedLabelStoredColumn.headerID`, the conversions, `offeredHeaderIDs`, `fixedRuleHeaderID`, the attention set and the projection behind `storedBasis` all run on the candidate without as-prepared headers and cells, in the reader, the builder and the verifier alike.
- **Conversions.** `LabelPhotoUKSource.conversionAdmitted` mirrors Japan's, counting read, unread and not-declared cells, so a `Trace` or dash sodium row stops the salt conversion and a not-declared kcal row stops `kj_to_kcal_v1`.
- **Attention.** Items are the as-sold amount cells whose nutrient is a ledger key, the admitted conversion sources of the stored column, the unread cells of either, and the printed serving lines, each with `unevaluated_locale`. There is no bulk action.
- **Serving basis.** Japan's rule A with the UK exact-weight rule: a per-portion column's weight is its header's one exact mass or volume (`per 30g serving`, `1/2 pack (150g)`, `per biscuit (12.5g)`), else per 1 count; the serving line counts beside a per-portion stored column only when it states that same weight.
- **Wire language.** The UK wire admits exactly `en` and `en_multi` (section 7), so a declined answer also reports one of them; the mapping projects both to the frozen `.english` and the reading keeps the wire string.
- **Taiwan copy.** A Taiwan read whose candidate infers `.uk` keeps `layout_not_supported` in `hardDeclines`; `LabelPhotoReading.declineCopyKeys` maps it to `layout_not_supported_choose_uk_english` for U3 to word. Nothing else in the Taiwan branch changes.
- **Unreachable until U2 and U3.** `LabelPhotoFormat.uk` exists, but no UK request can be built (its request pins name resources U2 adds, so building one throws `resourceMissing`), the attempt handler validates no answer as UK, and the read session and flow return a failed read for UK before anything is sent. A not-declared cell is shown, never stored and no item; letting the person enter a value for one is left to U3 with its Confirm copy.
- **A Japan read of a UK label.** Test 3 shows it declines, but with `row_without_column`, not the `japanese_script_missing` section 9 expected: the Japan mapping finds no Japanese basis in `Per 100g`, leaves the column out and declines before the Japan gate runs. Invariant 2 holds either way.
- **Header normalisation.** The UK basis rules join a number to its unit (`100 g`) and close up a slash before matching, but keep other spaces, so `Per 100g as prepared` still reads as per 100 g.
- **Blind review fold (13 December 2026).** Four findings from the blind U1 review were fixed before any PR:
  1. As prepared was self-declared. A header whose printed text names a preparation (`prepared`, `made up`, `reconstituted`, `as served`, `when prepared`, `made with`, and after the second review `diluted`, `cooked`, `as consumed`, `rehydrated`) is now as prepared whatever state the answer gave it (`LabelPhotoUKManifest.effectiveState`). The mapping keeps and reads it, so nothing printed is dropped, but never stores or offers it; the read does not decline. The verifier requires that state, and now checks each candidate header's printed text, basis and state against the header of that ID in the retained answer, and that any header the candidate leaves out is one the mapping leaves out. The answer is read there with `JSONSerialization`, because `LabelPhotoWireUK` sits in the reading target above the application layer. The contract fixture's answer now declares its real headers and rows.
  2. A row printed only in an as-prepared column counted as found. Both the mapping and the verifier now count only as-sold amount columns, so such a row is an unread cell in the stored column and an attention item.
  3. The verifier checked the printed-basis guard for per-portion headers only; it now also refuses a reference intake header that prints a per 100 basis, as the mapping does.
  4. The prepared-stored contract test now asserts the dedicated `as prepared stored` refusal rather than any error.
  5. Second blind review, at the PR head: the first header with an ID owns it whether or not it is left out, so a later header reusing that ID is a duplicate in the mapping as in the verifier, and a valid record is not stranded at Confirm.
- **Freeze.** The UK wire, mapping, manifest (v1 and v2), attention and serving files are pinned in `LabelPhotoFreezeTests`, additively. `LabelPhotoUKSource.swift` and `LabelPhotoUKConfirmation.swift` are not pinned, as the Japan source and confirmation are not.

### 12.2 U2 implementation note (13 December 2026)

U2 adds the UK request and response path and `--format uk` in the E13 runner. Nothing is sent from the app: the read session and flow still fail a UK read before anything is checked, reserved or sent, and the Label choice that would select UK arrives in U3.

- **Resources** (`Packages/FoodLedgerKit/Sources/FoodLabelPhotoCapture/Resources`), bundled in `Package.swift` and pinned by SHA-256 in `OpenRouterLabelPhotoRequest` and in `LabelPhotoFreezeTests` (additive pins only):
  - `label-photo-instruction-uk-v1.txt` (`label-photo-instruction-uk-v1`): `b2ec06184e3eace5499335bcf2f9a09304e7137c0082f16d7ec2b816147b6be7`
  - `label-photo-wire-schema-uk-v1.json` (`label-photo-wire-schema-uk-v1`, JSON schema name `label_image_extraction_uk_v1`): `3619084e0d9ab6196bd90eb0e59b65bb5c0be3518c5b9e2b585dd605990678b8`
- **Request (test 9):** the U1 placeholder pins (resource names with empty digests) are replaced by the real ones, so `OpenRouterLabelPhotoRequest(format: .uk)` builds. A UK body carries only the UK instruction, the UK schema under `label_image_extraction_uk_v1` and one image; the model, provider block, `max_tokens` (2,400), reasoning limit (500), `stream` and `usage` are the current route's, and the body differs from the Japan body only in the instruction and the schema block. Its golden on route v3 is `f0c45e9d1ed9b588bd68e7743c17632b6df1c752ee47067b948ef6b43f45e461`. The Taiwan and Japan goldens and pins did not move. The manifest's request record names the UK versions and digests.
- **Response validation:** the attempt handler validates a UK answer only with `LabelPhotoWireUK.decode`; a Taiwan or Japan answer to a UK request, and a UK answer to a Taiwan or Japan request, is a failed read (`unreadableAnswer`). The decoder is the single source of truth; the schema is its structural projection, and a test checks that both agree on every required member and enumerated value (language, basis, state, nutrient, declared), that every schema-valid sample decodes, and that only the decoder's admitted header ID rule goes beyond the schema.
- **Instruction choices,** within sections 4 and 12.1: a printed 0 is a `value`, never a bound; `<`, `<=`, `≤` and "less than" are `bound`; `Trace`, `Traces`, `Tr`, a dash and "negligible" are `not_declared`, copied as printed; a decimal comma, an approximate amount and a range are copied as printed (the mapping leaves them unread). "Contains negligible amounts of …" becomes one row per named nutrient, with `negligible` as a `not_declared` value in the per 100 g or ml column, which is how section 4 reads it as not declared. Front-of-pack boxes, their colours and claims are ignored (invariant 6). On an `en_multi` panel only the English row labels are copied. The model declines with `no_nutrition_table`, `not_english`, `multiple_panels`, `unrecognised_basis` or `values_not_bound`, and a declined answer still reports `en` or `en_multi` because the UK wire admits no other language (12.1). The mapping's own decline codes (`as_prepared_only`, `two_basis_header` and the rest) are not asked of the model.
- **E13 runner:** `--format uk` writes `e13-uk-records.jsonl`, tags its records and journal lines `uk` so no other format's spend stop counts them, stops at $3 unless a stop is named (T1; T4 names `--stop-usd 6`), and adds the U1 UK reader's outcome to each record (decline codes or a usable reading, stored, unread and not-declared cells, as-prepared headers, attention items, conversions, gate flags and failed checks). The per-format names, tags and default stops moved from `main.swift` into `E13Format` in the unit-tested support target; Taiwan and Japan keep their names, tags and stops. The lock, journal, `--out` confinement and fail-closed spend checks are unchanged and apply to UK as written. Run (T1, only after the owner's yes): `swift run --package-path Tools/LabelPhotoE13 label-photo-e13 --format uk --cases <e13-uk-cases.json> --out <run folder outside the repository> --env-file <file with OPENROUTER_API_KEY> --stop-usd 3`.
- **Not in U2:** the T1 run itself; the case list for it (`id`, `split`, `path`, `sha256` for each development photo, in the runner's existing format), which is written from the set's `development/` folder only, by the owner or a script that reads nothing else (11.2); and a UK report script (the Japan J4 one is Japan-specific). No acquisition script is needed, because the development photos are already on disk.
- **Egress records:** the T1 to T4 developer tooling paragraph is added to [privacy-and-egress.md](privacy-and-egress.md), in force, before the T1 run. The app egress row is not changed: its reworded Japan and UK clause lands with U3 (13.1).
- **Still unreachable:** `LabelPhotoReadSession.read(_:format: .uk)` and `LabelPhotoReadFlow` return a failed read for UK, unchanged; the scripted UK fixture, the Label choice, the `en-US` Vision languages, copy and wiring are U3. Only tests and the E13 tool build a UK request. CI needs no classification change: package resources are code by default, and this contract is already in `CODE_READ_DOCS`.
- **Blind review fold (13 December 2026).** The blind invariant and defect reviews of U2 found no rule broken; five points were fixed before the PR:
  1. A UK run could name a stop up to $10. `E13Format.maximumStopUSD` caps UK at $6, the larger of the T1 and T4 stops; Taiwan and Japan keep $10.
  2. Nothing kept a sealed photo out of a UK run before U4. Until the U4 freeze guard replaces it, every UK case path must lie in a `development` folder, or the runner refuses to start.
  3. The tooling paragraph said each development photo is sent once, which is stricter than T1 and than the runner's retries; the word is dropped.
  4. A shared energy label (`Energy (kJ/kcal)`) left both energy cells unread, because the U1 mapping needs one energy unit per label. The instruction now asks for `Energy (kJ)` and `Energy (kcal)` as the two rows' labels.
  5. A table that prints units in a column of their own left every other cell unread. The instruction now asks for each value with the unit printed beside it in that column.
  The instruction pin and the UK body golden moved with 4 and 5 (both are new in U2); no Taiwan or Japan byte moved. T4 should use its own `--out`, because the spend stop is counted per format within one `--out`, so T1's spend would count towards T4's $6 (it fails closed).

## 13. Architecture gate (13 December 2026)

The blind gate (the `architecture-gate` role, given this document and the source roots, not the author's reasoning) returned **PASS WITH CHANGES**: the layering, the absence of a new target, the frozen-file table and every citation it re-opened held. Applied:

1. Gate v2 treats a missing required row as a G3 flag, not a decline; section 4 and test 3 now say so.
2. The frozen candidate cannot hold a not-declared cell and the frozen conversions would convert salt beside a not-declared sodium row: not-declared cells live in UK reading details, a UK conversion-admission rule mirrors Japan's, Confirm shows "Not declared" over the G3 flag (U3, sections 4 and 5, tests 3 and 4).
3. The frozen stored-column rule ignores state: the UK projection drops as-prepared headers before the frozen rules run (U4, section 5, test 2; corrected by the re-check, see 13.1).
4. A column switch writes `label-photo-ai-uk-v2` rather than an optional member in v1 (section 7, test 7).
5. As-prepared values would export looking like as-sold ones: prepared columns are never stored or offered as a switch target in v1 (U4).
6. `en_multi` projects to `.english` with the wire string kept (U6, test 3).
7. The Japan clause in `privacy-and-egress.md` goes stale under U1, and T1 to T4 need recording there: both added (section 8, test 10).
8. The files table names the UK reading details, review and confirmation types, the `Backing` case, `holdsUKLabelPhoto` and the admission order (sections 7 and 10.1).
9. Sealed exposure was a policy only: read roots, a barcode-free case list, script refusal without the freeze file, an agent-unread review page and a step log (11.2, test 13).
10. Committed fixtures are synthetic (test 12).

### 13.1 Re-check (13 December 2026)

The blind re-check returned **PASS WITH CHANGES**: changes 1, 2, 4, 6, 7, 8 and 10 held against the code. Applied:

1. Change 3 as first written made UK code a second copy of the basis rule, against prefill invariant 6 and column choice 16.4 (`offered` must equal `offeredHeaderIDs`). Now the UK projection drops as-prepared headers and the frozen functions run on it, as Japan's projection does (U4, section 5, test 7).
2. The reworded egress row lands with U3, not U2; the T1 tooling paragraph is in force before the T1 run (section 8).
3. The pinned contract-link column gains this contract (test 10).
4. Conversion admission mirrors Japan's in full, for both rules (section 4, test 4).
5. T4 outputs stay private and the excluded read roots are named, the barcode manifest included; the owner records the freeze SHA-256 (11.2).
6. There is no UK serving grammar: a portion's weight is its header's own exact weight, else per 1 count, with the phrasings test 5 covers (section 5).
7. The v2 source schema version, `#header=` suffix and append-only dispatcher list (section 7).
8. Five drifted citations corrected.

Optional suggestions taken from both gates: contract 16 checked against open branches (none), and a note on a per-locale strategy before a fourth locale (10.2), every as-sold column offered (U4) and the owner recording the freeze SHA-256 (11.2). Not verified by either gate: that a Japan read of a UK panel ends in `japanese_script_missing`; test 3 must show it.

## 14. Sources

Fetched 13 December 2026.

- Retained Regulation (EU) No 1169/2011, legislation.gov.uk: Article 30, https://www.legislation.gov.uk/eur/2011/1169/article/30 ; Article 31, https://www.legislation.gov.uk/eur/2011/1169/article/31 ; Article 32, https://www.legislation.gov.uk/eur/2011/1169/article/32 ; Article 33, https://www.legislation.gov.uk/eur/2011/1169/article/33 ; Article 34, https://www.legislation.gov.uk/eur/2011/1169/article/34 ; Annex I, https://www.legislation.gov.uk/eur/2011/1169/annex/I ; Annex XIII, https://www.legislation.gov.uk/eur/2011/1169/annex/XIII ; Annex XIV, https://www.legislation.gov.uk/eur/2011/1169/annex/XIV ; Annex XV, https://www.legislation.gov.uk/eur/2011/1169/annex/XV
- DHSC, technical guidance on nutrition labelling (updated March 2017): https://assets.publishing.service.gov.uk/media/5a8010d8e5274a2e87db7a62/Nutrition_Technical_Guidance.pdf
- DHSC, front-of-pack nutrition labelling guidance (updated November 2016): https://assets.publishing.service.gov.uk/media/5a80cd03ed915d74e33fc7c5/FoP_Nutrition_labelling_UK_guidance.pdf
- European Commission, guidance on tolerances for nutrient values declared on a label (December 2012): https://food.ec.europa.eu/system/files/2016-10/labelling_nutrition-vitamins_minerals-guidance_tolerances_1212_en.pdf
- Northern Ireland scope: https://www.gov.uk/government/publications/nutrition-labelling/nutrition-labelling

Not verified from a fetched page: the common panel phrase "% of an adult's reference intake" (the statutory text is "Reference intake of an average adult (8 400 kJ/2 000 kcal)"), side-by-side as sold and as prepared columns (U4 handles them as observed on labels), and any regulatory meaning of "Trace".
