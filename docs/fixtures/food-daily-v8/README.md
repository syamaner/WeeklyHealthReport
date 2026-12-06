# Food daily export v8 fixtures (#572)

Synthetic files for `food_daily_schema_version: 8` with `summary_version` `food-intake-summary-v8` (from #344, [food intake summary v8](../../food-intake-summary-v8.md); `food-intake-summary-v7` before it): version 7's shape plus recipe entries ([recipes v1](../../recipes-v1-contract.md) section 7, [phase 4](../../recipes-v1-phase-4.md)). Every identifier, time, food and value is invented.

Schema 8 is written only for a document that holds at least one recipe entry (summary v8, by contrast, is written for every document). Summary v8 changed only the version string of these files (no flag here depended on an ingredient without a known amount). `food-daily-unknown-nutrient-summary-v7.json` and `food-daily-whole-batch-summary-v7.json` are frozen v7 copies of those days, byte for byte; they are read, never written, and pin the v7 parity rule.

`RecipesPhase4ExportContractTests` holds every file here to the builder's output byte for byte, in both stores, and runs the shape rule and the recipe parity check on each; `RECORD_FOOD_DAILY_V8_GOLDENS=1` rewrites only this folder.

| File | Day |
|---|---|
| `food-daily-whole-batch.json` | One recipe of two gram ingredients, whole batch. |
| `food-daily-servings.json` | One of three servings: share 1/3, `recipe_serving`. |
| `food-daily-changed-line.json` | One ingredient amount changed for this log (`changed_from_recipe` true). |
| `food-daily-unknown-nutrient.json` | One ingredient with unknown energy: the entry's energy is `bounded`, a known minimum. |
| `food-daily-approved-estimate.json` | An ingredient with approved estimates from the synthetic estimates v2 catalogue. |
| `food-daily-openrouter-day.json` | A recipe day that also holds an ordinary entry with an OpenRouter estimate: the second notes form. |
| `food-daily-water-only.json` | A recipe of plain water only (D14): its own values by the single-entry rule, contributing to `water` only. |
