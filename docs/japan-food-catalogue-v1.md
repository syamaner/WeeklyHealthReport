# Japan food catalogue v1 (#590)

## 1. Scope

User scope: everyday Japanese foods for a trip to Japan, available offline. The first slice is a reviewed selection of 156 records from MEXT's 日本食品標準成分表（八訂）増補2023年 (Standard Tables of Food Composition in Japan 2020, Eighth Revised Edition, Updated and Enlarged 2023), not a claim of full Japanese food coverage. The main table has 2,538 food records; unreviewed records are not bundled.

The selection covers cooked rice and onigiri, noodles (udon, soba, somen, Chinese-style and cup noodles), bread, potatoes and konnyaku, tofu, natto and other soy foods, common vegetables, mushrooms and seaweed, seasonal fruit, fish (including farmed Atlantic salmon, the usual sashimi salmon), shellfish and fish cakes, meat, eggs and tamagoyaki, dairy, Japanese sweets, tea, coffee, beer, sake and umeshu, soy sauce and miso, and 26 prepared dishes from group 18 (調理済み流通食品類: gyoza, karaage, tonjiru, curry, korokke and similar).

It follows the [Taiwan food catalogue v1](taiwan-food-catalogue-v1.md) pattern exactly, and changes no domain or confirmation rule.

## 2. Architecture gate

- **Responsibilities.** A deterministic offline Python projector (`Tools/FoodSourceEvaluation/project_mext.py`) owns reading the pinned workbook, column identification by INFOODS component identifier, the value grammar, unit checks and source hashes. The reviewed mapping (`mext-reviewed-foods-v1.json`) owns the selection, English names, romanisations, Japanese aliases and the stated preparation. An infrastructure `MEXTGenericFoodSearch` adapter in `FoodGenericSearch` implements the existing application-owned `GenericFoodSearching` port. The composition root adds it to the existing composite as a second regional source.
- **Dependency direction.** Unchanged. The adapter depends on `FoodLedgerApplication` and `FoodLedgerDomain` as the Taiwan adapter does; nothing in domain or application imports it. No new target, so `check-boundaries.sh` needs no change.
- **Invariants (closed).** One source record per candidate; an explicit per 100 g edible portion basis; no density, piece weight, serving or cooking conversion; unknown is never zero; no cross-source nutrient backfill; every result needs the person's selection on the shared Confirm screen; the runtime makes no network request for this source.
- **Extension axes.** The reviewed selection (more records are a new review file and corpus hash), and the regional source list. The ranking is a copy of the Taiwan adapter's, kept separate so a change to one catalogue's retrieval cannot move the other's settled results.
- **Contract tests.** Section 6.

## 3. Source contract and value semantics

- **Source.** Main table (第2章 データ), sheet 表全体, workbook `20260327-mxt_kagsei-mext-000029402_02.xlsx`, SHA-256 `0d5a77077dd6cd91cbc2e6e317b8b218a38728c409eed452f1c10635a0d3099c`, marked 更新日 2026年3月27日. MEXT published an errata sheet (正誤表, SHA-256 `fb61037c7f66af0db1fb0729977913a629bc17097bc3ff7bf75217f9110acabb`) on the same date; the main table carries the same update date and is used as published. The projector reads the workbook with the standard library (zip and XML), never with a spreadsheet engine that could recalculate.
- **Columns.** Found by the component identifier row, never by position; each mapped column's unit is checked against the unit row.

| Ledger key | MEXT identifier | Meaning |
|---|---|---|
| energy | `ENERC_KCAL` | エネルギー (kcal), as MEXT publishes it |
| protein | `PROT-` | たんぱく質 |
| fat | `FAT-` | 脂質 |
| carbohydrate | `CHOCDF-` | 炭水化物, by difference, including fibre (the Taiwan catalogue's convention and the one Japanese labels print) |
| fibre | `FIB-` | 食物繊維総量 |
| cholesterol, sodium, potassium, calcium, magnesium, phosphorus, iron, zinc, copper, manganese | `CHOLE`, `NA`, `K`, `CA`, `MG`, `P`, `FE`, `ZN`, `CU`, `MN` | as printed, mg |
| thiamin, riboflavin, vitamin B6, vitamin C | `THIA`, `RIBF`, `VITB6A`, `VITC` | as printed, mg |

Sugars and saturated fat live in MEXT's separate carbohydrate and fatty acid tables and stay unknown in v1.

- **Value grammar.** A bare number is MEXT's analysed value. A number in brackets is MEXT's own estimate (推定値), and `(0)` is an estimated zero: both are projected and labelled as MEXT estimates in each value's provenance (`literal=(11.3);mext_estimate=true`) and in the candidate's notes. `Tr` and `(Tr)` (trace), `-` (not determined), `*` and blanks stay unknown, never zero. Any other text stops the projection. A stored binary double (`2.2999999999999998`) is projected as its shortest decimal (`2.3`); the cell text is kept beside it. Only stored binary doubles are shortened: a value MEXT prints with a trailing zero in a number cell (manganese `0.30`) reads `0.3`, while text cells (`0.10`) and bracketed estimates (`(0.20)`) keep MEXT's printed digits. The amount is the same either way.
- **Why estimates are admitted.** 37 of the 156 selected foods (23 of the 26 prepared dishes, the Japanese sweets, cup noodles, croissant and tamagoyaki) have every protein, fat and carbohydrate value they print as a bracketed estimate, and 41 have at least one. Excluding them would drop the foods a traveller is most likely to log. Every catalogue value is already stored and totalled as an estimate (`augmented`), and every row is presented as a Japan composition estimate, so this follows the owner's direction of 16 and 19 November 2026 (fill with reasonable, labelled estimates). 734 of the 2,874 projected values are MEXT estimates. The owner can reverse this by asking for a strict v2.
- **Required values.** Energy must be a value, and protein, fat and carbohydrate must each have been assessed (a value or `Tr`).
- **Energy cross-check.** MEXT energy must agree with 4 kcal per gram of protein, 9 of fat, 4 of carbohydrate less fibre and 2 of fibre within 20 % (and 15 kcal), unless the review entry states why (`energyCheckExempt`; used only for beer, sake and umeshu, whose alcohol carries energy). The check found one contradiction in the source: 春巻き (18056) prints 221 kcal with 19.3 g fat, about 312 kcal by its own macros, and the 2026-03-27 errata sheet does not correct it. It is left out of v1.
- **Reviewed overrides.** A printed value that the source's own note qualifies is set back to unknown by a reasoned review entry (`unknownOverrides`): milk iron (13003) is printed as 0.02 but noted as trace, printed for convenience, so it stays unknown. No other selected record's note qualifies a projected value.
- **Preparation.** The reviewer states raw, cooked or unknown. The projector refuses raw without 生 in the source name, and anything but cooked when the name contains a cooking-method token; raw is also refused when any word contains a cooking stem (揚げ, 焼, ゆで, 蒸し), so 油揚げ or かば焼 can never be raw (ゆで, 焼き, 蒸し, 水煮, 油いため, ソテー, 天ぷら, フライ, 電子レンジ調理, 揚げ). Fried tofu sold ready to eat (油揚げ 生) is unknown, not raw.
- **Aliases.** English, romanised and Japanese names affect retrieval only (591 reviewed aliases). Ambiguous or misleading words are left out: `sake` reaches the drink, not salmon; `salmon sashimi` reaches farmed Atlantic salmon, not chum salmon, which is rarely eaten raw; `white miso` (sweet 白みそ, about half the sodium) does not reach light rice miso; UK and US meanings (`fish cake`, `dumplings`, `chicken fillet`, `yam`, `snapper`, `leek`, `cod roe`, `calamari`, `whitebait`) are not aliases; `miso soup` reaches tonjiru, never the undiluted instant miso paste (about ten times the sodium); generic words (`senbei`, `rice cracker`, `steamed bun`, `gratin`, `chutoro`) are not exact names for one particular variant; `momo` (peach or thigh) and `kaki` (persimmon or oyster) are not aliases; the oyakodon and gyudon toppings are not offered under the bowl's name. Every MEXT source name is also an alias, so a kana word with two meanings (もも, peach or thigh) reaches both records, neither as an exact name; the person chooses. Single-character kanji (柿, 鮭, 卵) cannot match under the shared tokeniser and are replaced by two-character forms (甘柿, 日本梨, 白桃) or kana.

## 4. Search order (`regional-source-order-v2`)

Japan rows join Taiwan rows in the regional tier. Regional rows interleave with UK and US rows when the Settings food market is Taiwan or Japan, when the query names Taiwan, Taiwanese, Japan or Japanese, or when it contains Chinese characters or Japanese kana; otherwise they follow UK and US rows within each tier. Every v1 promotion is unchanged, and kana alone still does not promote Taiwan under the v1 function. There is one regional flag, so the two markets promote each other's rows: the Taiwan market or a query in Chinese characters (豆腐, 納豆) also interleaves Japan rows, and the Japan market or a kana query also interleaves Taiwan rows. Rows are taken a rank at a time from each source in list order (TFDA before MEXT), so adding MEXT also moves TFDA rows within the regional tier: for `banana`, TFDA's second row now follows MEXT's first. Both are labelled by source, so this is accepted for v1; per-source promotion would be a v3. The composite's algorithm is unchanged, so `composite-generic-ranking-v12` stays; saved search evidence tells the two configurations apart by the MEXT source release it carries. The food market picker gains **Japan**; web lookup sends it with the food terms in the same field as Taiwan today (the field is unchanged; its set of possible values grows by one). The web lookup URL conflict check (`food-source-market-conflict-v1`) knows only UK, Ireland and Taiwan markers, so in v1 it does not flag a Japan-market lookup that picks another country's page; the model's applicability check and the person's source review still apply.

## 5. Not in v1

- **Confirm enrichment.** Japan reference rows are not offered for OpenRouter enrichment: the approved egress covers the UK, US, Taiwan and French composition tables, and widening it needs the owner's explicit approval. `ConfirmEnrichmentPolicy` returns no route for them, pinned by a test.
- **Your food database and estimate lookups.** The persisted catalogue source set (`cofid`, `usda`, `tfda`) is closed; Japan records cannot be referenced from it until a versioned catalogue amendment adds them.
- **Label estimate pool and list imports.** These search the same composite, so they can see Japan rows. The label estimate pool only admits chocolate records and the selection has none, so nothing changes today; a future Japan chocolate record would need the pool's source list (`label-estimate-pool-v2`) amended first. Food list and recipe ingredient imports treat a Japan row like any other search result, needing the person's choice.
- **Search quality replay.** The FoodSearchQuality replay builds its own composite without MEXT (its row labelled production in `RankedRetrievalDevelopmentTests` is now the pre-Japan production composite), so its frozen reports still describe the UK, US, Taiwan and Ciqual composite. Measuring the Taiwan-market scenarios through a composite with MEXT, and a Japan replay set, are follow-ups.
- Sugars, saturated fat, the amino acid and fatty acid tables, and any record outside the reviewed selection.

## 6. Validation

- `python3 -m unittest discover -s Tools/FoodSourceEvaluation/tests -p 'test_mext_projection.py'`: synthetic tests for the binary double, bracketed estimates and `(0)`, trace and undetermined values staying unknown, unexpected markers, required macros, identity drift, duplicates, moved identifier, unit and notes columns, the preparation rule (with compound cooking words), reviewed overrides, the energy cross-check (with the 18056 case) and a synthetic workbook through the reader (shared strings, rich runs, furigana, inline strings, binary doubles). Already in the existing CI discovery step.
- `swift test --package-path Packages/FoodLedgerKit --filter MEXTGenericFoodSearchTests`: travel staples in English, romanisation and Japanese with source provenance on every value; every one of the 591 reviewed aliases reaching its own record; exact versus estimate labels, with the estimated nutrients named; trace values unknown; raw salmon excluding grilled salmon; the ambiguity rules above (including `miso soup`, the generic words and `もも`); milk iron unknown by override; misses for unrelated foods and brands; a tampered corpus refused by hash.
- `RegionalSourceOrderTests`: policy v2, Japan rows deferred or promoted, a composite without MEXT unchanged, the Japan family, and no enrichment route.
- These are exposed development cases, not held-out accuracy observations. Device acceptance is separate.

## 7. Reproduce

Keep the workbook outside Git. From the repository root, with the downloaded workbook:

```sh
python3 -I Tools/FoodSourceEvaluation/project_mext.py /path/to/20260327-mxt_kagsei-mext-000029402_02.xlsx Tools/FoodSourceEvaluation/mext-reviewed-foods-v1.json /tmp/mext-generic-v1.json
shasum -a 256 /tmp/mext-generic-v1.json Packages/FoodLedgerKit/Sources/FoodGenericSearch/Resources/mext-generic-v1.json
```

Both hashes must equal `MEXTGenericFoodSearch.corpusSHA256`.

## 8. Licence and provenance

MEXT states that its food composition data is free to use, and asks that secondary use in papers, books and applications cites 「日本食品標準成分表（八訂）増補2023年から引用」 (https://www.mext.go.jp/a_menu/syokuhinseibun/index.htm, read 1 December 2026). No permission application is described. Every Japan candidate's source release carries that citation at the start of its attribution, with the edition, the data update date and the source page. This projection changes layout and adds reviewed English retrieval names; it is not endorsed by MEXT.

The developer download of the workbook carries no user data and is not app egress; the app reads only the bundled, hash-checked projection. The owner approved the download on 1 December 2026.

## 9. Device check

Before relying on it, search `onigiri`, `おにぎり`, `udon`, `natto`, `gyoza`, `karaage`, `tonjiru` and `green tea`; check the MEXT label, the source food name, the estimate note on a prepared dish, explicit edible grams on Confirm, and save and reopen. With the market set to Japan, `onigiri` should lead with the Japan row.
