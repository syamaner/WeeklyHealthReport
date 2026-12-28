# Development Notes

## Codex build experiment

This repository was developed with Codex as an experiment in agent-assisted iOS engineering. The figures below are recorded model-usage counters, not a measure of source-code size or unique conversation text. Codex repeatedly processes the growing task context, so cached input dominates the totals.

The original measurement covered the initial request through completion of local signing on 26 August 2026. It was captured as one aggregate and cannot now be divided honestly among its individual commits:

| Date | Feature or change | Commit | Individual usage |
| --- | --- | --- | ---: |
| 25 Aug | Steps MVP and real-device validation | `b56131e` | Included in initial aggregate |
| 25 Aug | Latest weight | `adc0946` | Included in initial aggregate |
| 25 Aug | Body composition | `3694a6d` | Included in initial aggregate |
| 25 Aug | RHR, HRV, sleep, active energy, exercise and workouts | `6e64669` | Included in initial aggregate |
| 25 Aug | Weight, RHR and HRV trends | `7d20c18` | Included in initial aggregate |
| 26 Aug | Body-fat fraction correction | `1f01cdb` | Included in initial aggregate |
| 26 Aug | Public-release cleanup and Diagnostics screen | `3910ada` | Included in initial aggregate |
| 26 Aug | Watch coverage and richer clipboard report | `0b9ab8d` | Included in initial aggregate |
| 26 Aug | Weight recording timestamp | `809c4b1` | Included in initial aggregate |
| 26 Aug | GitHub Actions iOS tests | `217a8a6` | Included in initial aggregate |
| 26 Aug | Synthetic simulator screenshot and clipboard example | `b804d39`–`14620c5` | Included in initial aggregate |
| 26 Aug | Private, ignored local signing configuration | `58da2e1` | Included in initial aggregate |
| **Initial aggregate** | **Main task plus linked internal review work** | `b56131e`–`58da2e1` | **30,667,943 tokens / $18.79** |

The initial aggregate comprised 30,622,876 input tokens, of which 29,055,616 were cached, and 45,067 output tokens. The main task accounted for 23,666,651 tokens and linked internal review work for 7,001,292 tokens.

Later work was measured as deltas over each implementation phase. These rows include linked internal review usage where it was recorded. Input is shown as total input with its cached portion in parentheses; uncached input is the difference.

| Date | Feature or change | Commit(s) | Input tokens (cached) | Output tokens | Total tokens | API-equivalent |
| --- | --- | --- | ---: | ---: | ---: | ---: |
| 27 Aug | Development experiment note | `b2ed44b` | 2,016,064 (1,842,176) | 8,820 | 2,024,884 | $1.61 |
| 27 Aug | App icon design and integration | `7d15c9a` | 5,062,517 (4,871,296) | 9,280 | 5,071,797 | $2.90 |
| 27 Aug | Waist circumference and daily-first glucose summary | `bcedd3f` | 7,465,113 (7,303,552) | 19,600 | 7,484,713 | $3.96 |
| 27 Aug | Four-week waist trend | `2e53913` | 3,239,229 (3,100,928) | 10,466 | 3,249,695 | $2.00 |
| 30 Aug | Dynamic medication dose reporting | `da6d8e9` | 8,413,207 (8,010,496) | 27,835 | 8,441,042 | $5.37 |
| 30 Aug | Medication access fixes and iOS 26 CI | `d186ff7`–`8711d38` | 17,828,153 (17,526,528) | 27,144 | 17,855,297 | $8.76 |
| 31 Aug | VO₂ max and blood-oxygen summaries | `492b6bd` | 11,465,142 (11,167,488) | 29,772 | 11,494,914 | $6.25 |
| 1 Sep | Workout start dates and times | `c966efc` | 1,730,566 (1,425,664) | 4,624 | 1,735,190 | $1.88 |
| 1 Sep | Fixed `dd/MM/yyyy - HH:mm` workout format | `dee9264` | 1,570,784 (1,535,616) | 3,568 | 1,574,352 | $0.83 |
| 1 Sep | `FST` workout abbreviation | `a8b2aee` | 1,517,907 (1,488,128) | 1,818 | 1,519,725 | $0.75 |
| 1 Sep | Blood-pressure design and paired morning/evening reporting | `c68bba7` | 9,671,749 (9,414,912) | 47,980 | 9,719,729 | $5.75 |
| **Later work subtotal** |  | `b2ed44b`–`c68bba7` | **69,980,431 (67,686,784)** | **190,907** | **70,171,338** | **$40.06** |
| **Tracked total** | **Initial aggregate plus measured later phases** | `b56131e`–`c68bba7` | **100,603,307 (96,742,400)** | **235,974** | **100,839,281** | **$58.85** |

The API-equivalent column applies the same historical GPT-5.6 Sol promotional rates used for the original 27 August 2026 comparison: $4.00 per million uncached input tokens, $0.40 per million cached input tokens, and $20.00 per million output tokens. Internal review work used a non-public review model, so pricing it at the same rate is a comparison assumption rather than an actual price.

This work ran under a ChatGPT Pro subscription and was not billed through the API. The table generally excludes gaps devoted only to discussion or investigation; the blood-pressure row includes its directly preceding design discussion because that phase was measured as one session. It excludes the token-audit conversations themselves except for the committed development-note phase, and excludes this revision of the table. The figures should therefore be read as a bounded experiment, not a complete transcript census or a reproducible benchmark. Model pricing, caching, context size, review activity and implementation choices can all materially change the result. Check [current OpenAI model pricing](https://developers.openai.com/api/docs/models/gpt-5.6-sol) before making a later comparison.

## Astra: daily-export planning, 6 September 2026

Model: **`gpt-6-astra`**, confirmed in every recorded turn context before the accounting boundary. This is a whole-session planning capture, not an implementation phase or a comparison of model productivity.

Work covered: checked local/GitHub app status and CI; researched Apple Files, Drive replacement constraints and HealthKit export semantics; agreed same-day JSON reports for Claude Cowork's following-morning plan, one canonical file per reporting date, daily metric breakdowns, one daily weight and reuse of existing deterministic app summaries/trends. Produced `docs/daily-export-contract.md` with delivery slices, proposed policies, synthetic device acceptance criteria and a next-task prompt. Corrected the blanket completed-day description after checking body-fat and VO₂ max model windows. Deferred workout intervals and automation.

No application implementation, device installation, personal HealthKit validation, Drive replacement experiment, commit or push was performed. The contract was uncommitted at capture.

| Date | Feature or change | Commit(s) | Input tokens (cached) | Output tokens | Total tokens | API-equivalent |
| --- | --- | --- | ---: | ---: | ---: | ---: |
| 6 Sep | Daily JSON export research, design discussion, contract and handoff — GPT-6 Astra | Uncommitted planning document | 716,129 (699,520) | 4,699 | 720,828 | $1.10 |

Pricing corrected after checking [official GPT-6 Astra pricing](https://developers.openai.com/api/docs/models/gpt-6-astra) on 6 September 2026. This row assumes Standard API rates: $10.00/M uncached input, $1.00/M cached input and $50.00/M output. Calculation: 16,609 uncached input × $10/M = $0.166090; 699,520 cached input × $1/M = $0.699520; 4,699 output × $50/M = $0.234950; total **$1.100560**, rounded **$1.10**. Recorded cache-write tokens are zero. Maximum recorded request input before the boundary is 78,381 tokens, below Astra's 272K long-context pricing threshold; the cumulative session input is not a single request. Standard rates are a comparison assumption, not a claim about the Codex service tier or an actual subscription charge; Fast, Batch/Flex and separate tool fees are not included.

The initially recorded $0.44 was arithmetically correct at the historical Sol rates ($4.00/M, $0.40/M, $20.00/M), yielding exactly $0.440224, but was not Astra pricing. It is retained here only as a historical fixed-rate comparison. Earlier tables keep their original rates and totals. Adding the Astra-priced row gives **101,560,109 tracked tokens** and **$59.95** by summing the recorded rounded comparison amounts across those model/rate assumptions, not a model-performance benchmark.

### Astra vs Sol: same-token pricing comparison

Both columns price the **same measured Astra usage**. Sol was not run for this task; its column uses the ledger's historical Sol rates and does not predict the tokens, quality or time Sol would require.

This is only a comparison of rates applied to a fixed token count, not a benchmark of Astra against Sol. Sol could require fewer or more tokens to achieve the same outcome, so its actual task cost could differ from the figure shown. These numbers do not establish relative task cost, efficiency, quality or speed.

| Component | Measured tokens | Astra Standard | Sol historical comparison |
| --- | ---: | ---: | ---: |
| Uncached input | 16,609 | $10/M → $0.166090 | $4/M → $0.066436 |
| Cached input | 699,520 | $1/M → $0.699520 | $0.40/M → $0.279808 |
| Output | 4,699 | $50/M → $0.234950 | $20/M → $0.093980 |
| **Total** | **720,828** | **$1.100560 ≈ $1.10** | **$0.440224 ≈ $0.44** |

For this identical token mix, Astra's comparison cost is **2.5×** Sol's, a difference of **$0.660336 ≈ $0.66**. These are API-equivalent comparisons, not actual subscription charges. The Sol column is not additional usage and is not added to tracked totals.

Reproducible boundary: session `01a07695-9c61-71d0-bf22-2652c1bc9520`, local rollout `rollout-2026-09-06T12-58-31-01a07695-9c61-71d0-bf22-2652c1bc9520.jsonl` under `.codex/sessions/2026/09/06/`. Use the complete cumulative token-count event at line 212, **2026-09-06 12:32:55.166 UTC**, immediately after the new-session handoff answer and before the accounting request. No start baseline was captured: these are whole-session counters through that event. Run the existing `phase_usage.py` helper against a temporary prefix ending before the accounting request, with rates 10, 1 and 50 for the Astra Standard comparison (or 4, 0.40 and 20 to reproduce the historical comparison). The private rollout itself is not included in the repository.

Included: all top-level planning discussion, research, source inspection, contract creation and handoff through that boundary. No subagents or hosted reviews were used. Token counters cover the recorded Codex session; separate tool/service usage is not measured or estimated. Excluded: the accounting request and this entire accounting turn, ledger edits, final accounting response, future tasks and future implementation. Do not replace this frozen row with later live counters.

## Synthetic Files feasibility preparation, 6 September 2026

Model: **`gpt-6-astra`**, verified from the new session's recorded turn context, not inferred from the previous task. This bounded phase covers repository/contract inspection, device and Drive version discovery, a separate synthetic-only iOS harness, pure policy checks, unsigned simulator/device builds, static analysis and a device protocol/results record. The user confirmed Drive access in Files. Device installation and external test writes were awaiting explicit approval at this boundary; no provider replacement result is claimed.

| Date | Feature or change | Commit(s) | Input tokens (cached) | Output tokens | Total tokens | API-equivalent |
| --- | --- | --- | ---: | ---: | ---: | ---: |
| 6 Sep | Synthetic Files harness and feasibility preflight — GPT-6 Astra | Uncommitted local harness and notes | 924,407 (889,472) | 9,988 | 934,395 | $1.74 |

Uses the ledger's documented Astra Standard comparison assumptions: $10/M uncached input, $1/M cached input and $50/M output. Calculation: 34,935 × $10/M + 889,472 × $1/M + 9,988 × $50/M = **$1.738222**, rounded **$1.74**. This is model-specific API-equivalent pricing, not an actual ChatGPT subscription charge or a claim about the Codex service tier. Separate tool charges are not measured. Maximum recorded request input through the boundary was 65,096, below the ledger's stated Astra long-context threshold; cumulative input is not one request. Cache-write counters were zero. No Sol task was run. Any fixed-token Astra/Sol rate comparison is not a benchmark: either model could require fewer or more tokens for the same outcome.

Reproducible phase: session `01a076bb-d761-7033-aae0-d114220746ab`, rollout `rollout-2026-09-06T13-40-17-01a076bb-d761-7033-aae0-d114220746ab.jsonl` under `.codex/sessions/2026/09/06/`. Baseline captured before substantive inspection: line 27, **2026-09-06 12:40:33.108 UTC**, counters **96,948 input / 82,432 cached input / 251 output**. Frozen end: line 163, **2026-09-06 12:48:03.851 UTC**, counters **1,021,355 input / 971,904 cached input / 10,239 output**. Run `phase_usage.py` against a temporary prefix ending at that event with `--baseline 96948 82432 251 --uncached-input-rate 10 --cached-input-rate 1 --output-rate 50`. The private rollout is not included in the repository.

Includes this top-level session's inspection, preparation, validation and device-test coordination discussion between those counters. No subagents, reused tasks or hosted reviews were used. Excludes baseline-discovery overhead before the captured start, this accounting edit/check and final response, subsequent device execution and all other sessions/service usage. The previous planning row and its counters remain frozen. Adding this row to the previously recorded aggregate gives **102,494,504 tracked tokens** and **$61.69** by summing recorded rounded comparison amounts; those mixed rate assumptions are not productivity or quality evidence.

## Authorised synthetic harness installation attempt, 6 September 2026

The user approved the proposed installation and dedicated-folder synthetic writes. The separate app was signed successfully after Xcode obtained its development profile. iOS rejected installation because the free-profile app limit was reached. No existing app was removed, no harness launch occurred and no Drive write ran. The feasibility results record now captures that blocker.

| Date | Feature or change | Commit(s) | Input tokens (cached) | Output tokens | Total tokens | API-equivalent |
| --- | --- | --- | ---: | ---: | ---: | ---: |
| 6 Sep | Signed synthetic harness; installation blocked — GPT-6 Astra | Uncommitted evidence and accounting notes | 566,204 (560,384) | 1,586 | 567,790 | $0.70 |

Model confirmed again from session turn metadata: `gpt-6-astra`. At the existing Astra Standard assumptions ($10/M uncached input, $1/M cached input, $50/M output), 5,820 × $10/M + 560,384 × $1/M + 1,586 × $50/M = **$0.697884**, rounded **$0.70** API-equivalent, not an actual subscription charge. This is not a model benchmark; either Astra or Sol could require fewer or more tokens for the same outcome.

Same session and rollout as the preparation row. Baseline: line 182, **2026-09-06 12:49:23.952 UTC**, **1,220,841 input / 1,168,384 cached input / 12,065 output**. Frozen end: line 237, **2026-09-06 13:00:50.243 UTC**, **1,787,045 input / 1,728,768 cached input / 13,651 output**. Reproduce from the rollout prefix through line 237 using `--baseline 1220841 1168384 12065 --uncached-input-rate 10 --cached-input-rate 1 --output-rate 50`. Includes top-level signing, installation attempt and coordination through that end event. Excludes this ledger edit, final handoff, subsequent work and separate service usage. No subagents or hosted reviews. Prior frozen rows remain unchanged. Tracked total becomes **103,062,294 tokens / $62.39**, summing recorded rounded comparison amounts.

## Synthetic harness installed, 6 September 2026

After separate explicit approval, PacePromptEvaluation was uninstalled. The signed synthetic harness was then successfully installed and launched on SiPhone. This phase ends at the first-save operator prompt; no Files/Drive result has yet been reported.

| Date | Feature or change | Commit(s) | Input tokens (cached) | Output tokens | Total tokens | API-equivalent |
| --- | --- | --- | ---: | ---: | ---: | ---: |
| 6 Sep | Authorised app removal, harness installation and launch — GPT-6 Astra | Uncommitted evidence/accounting notes | 381,102 (378,880) | 753 | 381,855 | $0.44 |

Model reverified from session metadata: `gpt-6-astra`. Existing Astra Standard assumptions give 2,222 × $10/M + 378,880 × $1/M + 753 × $50/M = **$0.438750**, rounded **$0.44** API-equivalent, not subscription charges. No fixed-token rate comparison establishes a model benchmark; either model could need fewer or more tokens.

Same rollout/session as above. Baseline line 257, **2026-09-06 13:01:59.589 UTC**: **2,009,631 input / 1,947,520 cached input / 15,282 output**. Frozen end line 294, **2026-09-06 13:03:41.223 UTC**: **2,390,733 input / 2,326,400 cached input / 16,035 output**. Reproduce from that prefix with `--baseline 2009631 1947520 15282 --uncached-input-rate 10 --cached-input-rate 1 --output-rate 50`. Includes top-level device operations and initial operator coordination; excludes subsequent evidence/ledger edits, final response, later testing and separate service usage. No subagents or hosted review. Earlier rows remain frozen. Tracked total: **103,444,149 tokens / $62.83**, summing recorded rounded comparison amounts.

## Copy-export failure evidence, 6 September 2026

Recorded the operator-confirmed cancellation result and Drive web screenshot showing two same-name files after the actual evening save. Corrected the sequence: the earlier unchanged morning JSON followed cancellation, not a failed replacement attempt. Rejected this copy-export route at the uniqueness gate and proposed a bounded directory-access replacement experiment. No further provider writes or implementation ran.

| Date | Feature or change | Commit(s) | Input tokens (cached) | Output tokens | Total tokens | API-equivalent |
| --- | --- | --- | ---: | ---: | ---: | ---: |
| 6 Sep | Record duplicate-file failure and next storage experiment — GPT-6 Astra | Uncommitted evidence/accounting notes | 165,764 (161,920) | 1,620 | 167,384 | $0.28 |

Model verified from recorded turn metadata: `gpt-6-astra`. Existing Astra Standard rate assumptions ($10/M uncached input, $1/M cached input, $50/M output) yield **$0.281360**, rounded **$0.28** API-equivalent, not subscription charges. A fixed-token Astra/Sol comparison is not a benchmark; either model could use fewer or more tokens for the same result.

Same rollout/session as above. Baseline line 360, **2026-09-06 13:44:37.750 UTC**, **3,024,431 input / 2,954,752 cached input / 18,047 output**. Frozen end line 380, **2026-09-06 13:48:05.853 UTC**, **3,190,195 input / 3,116,672 cached input / 19,667 output**. Reproduce using that prefix and `--baseline 3024431 2954752 18047 --uncached-input-rate 10 --cached-input-rate 1 --output-rate 50`. Includes evidence inspection and results-document update within this boundary. Earlier operator-guidance turns between the prior frozen row and this baseline are excluded, not estimated. Also excludes this ledger edit/check, final response and future work. No subagents or hosted reviews; separate service usage is unmeasured. Earlier frozen rows remain unchanged. Tracked total: **103,611,533 tokens / $63.11**, summing recorded rounded comparison amounts.

## Directory-route harness, 6 September 2026

Replaced the rejected copy-export UI with folder selection and coordinated synthetic-file updates in a fresh test folder. Added local filesystem integration checks and updated the protocol/evidence. Local checks, simulator build, analysis and signing passed. Build 2 installed successfully; automatic launch was blocked by the locked iPhone. Directory-provider selection and writes remain untested at the boundary.

| Date | Feature or change | Commit(s) | Input tokens (cached) | Output tokens | Total tokens | API-equivalent |
| --- | --- | --- | ---: | ---: | ---: | ---: |
| 6 Sep | Directory-route synthetic harness, checks and installation — GPT-6 Astra | Uncommitted harness and notes | 1,184,922 (1,166,592) | 6,346 | 1,191,268 | $1.67 |

Model verified from session metadata: `gpt-6-astra`. Existing Astra Standard comparison rates ($10/M uncached input, $1/M cached input, $50/M output) give 18,330 × $10/M + 1,166,592 × $1/M + 6,346 × $50/M = **$1.667192**, rounded **$1.67**. API-equivalent only, not subscription charges. Fixed-token Astra/Sol comparisons are not benchmarks: either model could need fewer or more tokens for the same outcome.

Same session/rollout as above. Baseline line 417, **2026-09-06 13:52:21.403 UTC**, **3,623,786 input / 3,545,856 cached input / 21,112 output**. Frozen end line 511, **2026-09-06 13:57:12.263 UTC**, **4,808,708 input / 4,712,448 cached input / 27,458 output**. Reproduce using that prefix and `--baseline 3623786 3545856 21112 --uncached-input-rate 10 --cached-input-rate 1 --output-rate 50`. Includes top-level source/API inspection, implementation, checks, signing/installation, protocol updates and operator coordination within the boundary. Excludes gaps since the prior frozen row, this accounting edit/check and final response, future device results and separate service usage. No subagents or hosted review. Earlier rows remain frozen. Tracked total: **104,802,801 tokens / $64.78**, summing recorded rounded comparison amounts.

## Existing-file harness, 6 September 2026

Operator corrected the directory result: Drive was greyed out. Following approval, build 3 adds existing JSON open-in-place selection and coordinated replacement, preserving previous evidence. Added local replacement/no-op/stale/failure/unknown-content checks. Checks, clean simulator build/analysis and signing passed; installed and launched. The initial simulator SDK-cache build stalled and was stopped after the clean build passed. Provider selection/update remains pending; initial daily creation is unresolved.

| Date | Feature or change | Commit(s) | Input tokens (cached) | Output tokens | Total tokens | API-equivalent |
| --- | --- | --- | ---: | ---: | ---: | ---: |
| 6 Sep | Existing-file synthetic probe, checks and installation — GPT-6 Astra | Uncommitted harness and notes | 1,339,139 (1,327,872) | 4,411 | 1,343,550 | $1.66 |

Model confirmed from turn metadata: `gpt-6-astra`. At existing Astra Standard assumptions ($10/M uncached input, $1/M cached input, $50/M output), 11,267 × $10/M + 1,327,872 × $1/M + 4,411 × $50/M = **$1.661092**, rounded **$1.66** API-equivalent, not subscription charges. Any fixed-token comparison with Sol is not a benchmark: either model could need fewer or more tokens.

Same session/rollout as above. Baseline line 551, **2026-09-06 14:12:16.352 UTC**: **5,333,468 input / 5,233,792 cached input / 29,104 output**. Frozen end line 646, **2026-09-06 14:17:35.876 UTC**: **6,672,607 input / 6,561,664 cached input / 33,515 output**. Reproduce from that prefix using `--baseline 5333468 5233792 29104 --uncached-input-rate 10 --cached-input-rate 1 --output-rate 50`. Includes top-level implementation, validation, device operations and coordination through the boundary. Excludes intervening discussion before baseline, this ledger edit/check, final response, future observations and separate service usage. No subagents or hosted review. Earlier rows remain frozen. Tracked total: **106,146,351 tokens / $66.44**, summing recorded rounded comparison amounts.

## Secure Drive implementation planning, 6 September 2026

Inspected current GitHub issues (no daily-export issue found), researched current OAuth/Picker/retry authority, revised the daily contract and narrow repository-rule exception, consolidated operator test evidence, and prepared the secure Drive implementation plan and issue body. No Google implementation or Cloud configuration ran. Issue publication awaits the user's decision to create a new issue or identify an existing one; no unrelated issue was edited.

| Date | Feature or change | Commit(s) | Input tokens (cached) | Output tokens | Total tokens | API-equivalent |
| --- | --- | --- | ---: | ---: | ---: | ---: |
| 6 Sep | Secure Drive plan, evidence and issue preparation — GPT-6 Astra | Uncommitted planning changes | 1,147,247 (1,125,760) | 6,907 | 1,154,154 | $1.69 |

Model verified from session metadata: `gpt-6-astra`. Existing Astra Standard rates ($10/M uncached input, $1/M cached input, $50/M output) yield 21,487 × $10/M + 1,125,760 × $1/M + 6,907 × $50/M = **$1.685980**, rounded **$1.69** API-equivalent, not subscription charges. No fixed-token Astra/Sol comparison is a benchmark; either model could require fewer or more tokens.

Same rollout/session as above. Baseline line 846, **2026-09-06 14:36:13.298 UTC**, **9,304,256 input / 9,172,096 cached input / 37,031 output**. Frozen end line 917, **2026-09-06 14:43:42.832 UTC**, **10,451,503 input / 10,297,856 cached input / 43,938 output**. Reproduce from that prefix using `--baseline 9304256 9172096 37031 --uncached-input-rate 10 --cached-input-rate 1 --output-rate 50`. Includes top-level investigation, planning and draft preparation through the boundary. Excludes earlier operator/research discussion since the previous row, this ledger edit/check and final response, later issue publication or implementation, and separate service usage. No subagents or hosted reviews. Earlier rows remain frozen. Tracked total: **107,300,505 tokens / $68.13**, summing recorded rounded comparison amounts.

## Secure Drive slice-A local implementation, 6 September 2026

Implemented the uncommitted synthetic-only consent and destination harness. The
phase resolved the Picker compatibility gate, pinned AppAuth-iOS 2.1.0, added
system authentication with exact `drive.file` admission, this-device-only Keychain
state, account-partitioned destination bindings, create/select folder flows,
folder/account/write checks, local sign-out versus remote revocation, and a
least-privilege denial probe. It also added pure/mocked checks and updated the
contract, plan, harness guide and evidence. No Google grant, folder mutation,
device installation, HealthKit query, daily JSON transport, commit or push ran.

| Date | Feature or change | Commit(s) | Input tokens (cached) | Output tokens | Total tokens | API-equivalent |
| --- | --- | --- | ---: | ---: | ---: | ---: |
| 6 Sep | Secure Drive slice-A local harness — GPT-5.6 Sol | Uncommitted harness and notes | 8,195,255 (7,905,408) | 35,626 | 8,230,881 | $5.03 |

Model verified from this session's turn metadata: `gpt-5.6-sol`. Applying the
ledger's historical Sol comparison assumptions ($4/M uncached input, $0.40/M
cached input and $20/M output), 289,847 × $4/M + 7,905,408 × $0.40/M +
35,626 × $20/M = **$5.0340712**, rounded **$5.03** API-equivalent. This is not
an actual ChatGPT subscription charge or a model benchmark; separate tool/service
charges are not measured.

Session `01a07734-1a44-7520-8bfd-fb63cbe26249`, rollout
`rollout-2026-09-06T15-51-38-01a07734-1a44-7520-8bfd-fb63cbe26249.jsonl`.
Baseline line 33, **2026-09-06 14:52:20.089 UTC**: **114,285 input / 86,656
cached input / 704 output**. Frozen end line 430, **2026-09-06 15:13:10.504
UTC**: **8,309,540 input / 7,992,064 cached input / 36,330 output**. Reproduce
with `--baseline 114285 86656 704 --uncached-input-rate 4
--cached-input-rate 0.40 --output-rate 20`.

Includes the top-level repository/issue/source inspection, current official-source
research, implementation, package/API verification, local validation and status
discussion between those counters. No subagents, reused tasks or hosted reviews
were used. Excludes baseline-discovery work before the captured start, this ledger
edit/check, the final response, all future Cloud/device/operator work and separate
service usage. Every earlier row remains frozen. Tracked total becomes
**115,531,386 tokens / $73.16**, summing recorded rounded comparison amounts.

## Secure Drive slice-A external configuration and SiPhone acceptance, 6 September 2026

Configured the user-owned Google Cloud project with only the Drive and Picker APIs,
an External/Testing audience, the exact `drive.file` scope and the synthetic iOS
client. Private client/account/signing values remain out of the repository; no
client secret was requested or stored. Signed and installed build 4 on the
authorised SiPhone, then coordinated consent, cancellation, secure restoration,
local sign-out, create-folder validation and revocation checks. The mandatory
existing-folder Picker path failed because the special iOS flow allowed navigation
into an empty folder but offered no way to select the folder itself. Work stopped
at that gate without broader permissions, hosting, HealthKit, daily JSON, slice B,
commit or push. Provider, device and local evidence were recorded separately.

| Date | Feature or change | Commit(s) | Input tokens (cached) | Output tokens | Total tokens | API-equivalent |
| --- | --- | --- | ---: | ---: | ---: | ---: |
| 6 Sep | Slice-A Cloud/device acceptance and Picker stop gate — GPT-6 Astra | Uncommitted configuration/evidence notes | 16,863,876 (16,552,192) | 25,294 | 16,889,170 | $20.93 |

Model confirmed from session metadata: `gpt-6-astra`. At the ledger's Astra
Standard comparison assumptions ($10/M uncached input, $1/M cached input and
$50/M output), 311,684 × $10/M + 16,552,192 × $1/M + 25,294 × $50/M =
**$20.933732**, rounded **$20.93** API-equivalent, not an actual ChatGPT
subscription charge. This is not a model benchmark; separate Google/tool charges
are not measured or estimated.

Session `01a0774b-ad41-7220-b4b9-30ac08ce7c2c`, rollout
`rollout-2026-09-06T16-17-23-01a0774b-ad41-7220-b4b9-30ac08ce7c2c.jsonl`.
Baseline line 49, **2026-09-06 15:17:54.286 UTC**: **169,405 input / 150,144
cached input / 1,030 output**. Frozen end line 1163, **2026-09-06 16:06:51.386
UTC**: **17,033,281 input / 16,702,336 cached input / 26,324 output**.
Reproduce from that prefix with `--baseline 169405 150144 1030
--uncached-input-rate 10 --cached-input-rate 1 --output-rate 50`.

Includes the top-level Cloud/browser configuration, local inspection and checks,
device build/install/launch work, operator coordination, synthetic Drive mutations
and evidence updates between those counters. No subagents, reused tasks or hosted
reviews were used. Excludes baseline-discovery work before the captured start,
this accounting edit/check, the final handoff, future hosted-Picker design and
separate service usage. Every earlier row remains frozen. Tracked total becomes
**132,420,556 tokens / $94.09**, summing recorded rounded comparison amounts.

## Slice-A Picker recovery and final acceptance follow-up, 6 September 2026

The operator discovered that changing the iOS Picker filter to **Folder** made the
dedicated existing folder selectable. Build 4 accepted and validated it, so no
hosted Picker or broader permission was required. The unrelated disposable file
was denied and externally revoked credentials failed closed with no export written.
The Picker's scroll/tap behaviour was unreliable and revoked access produced only a
generic failure message. Google rejected the only proposed second address as
ineligible for test-user designation; the operator chose to skip two-account
switching. Slice A therefore remains incomplete under the all-checks rule.

| Date | Feature or change | Commit(s) | Input tokens (cached) | Output tokens | Total tokens | API-equivalent |
| --- | --- | --- | ---: | ---: | ---: | ---: |
| 6 Sep | Picker recovery, denial/revocation evidence and two-account skip — GPT-6 Astra | Uncommitted evidence/accounting notes | 2,896,498 (2,874,880) | 8,811 | 2,905,309 | $3.53 |

Model confirmed from session metadata: `gpt-6-astra`. At the documented Astra
Standard assumptions ($10/M uncached input, $1/M cached input and $50/M output),
21,618 × $10/M + 2,874,880 × $1/M + 8,811 × $50/M = **$3.531610**,
rounded **$3.53** API-equivalent, not an actual subscription charge or a model
benchmark. Separate Google/tool charges are not measured or estimated.

Same session and rollout as the preceding row. Baseline is that row's frozen end,
line 1163, **2026-09-06 16:06:51.386 UTC**: **17,033,281 input / 16,702,336
cached input / 26,324 output**. Frozen end line 1369, **2026-09-06 16:26:35.855
UTC**: **19,929,779 input / 19,577,216 cached input / 35,135 output**.
Reproduce from that prefix with `--baseline 17033281 16702336 26324
--uncached-input-rate 10 --cached-input-rate 1 --output-rate 50`.

Includes the preceding accounting edit/final handoff that was outside the previous
boundary, subsequent operator/device results, test-user eligibility discussion,
evidence correction and final checks through this boundary. No subagents, reused
tasks or hosted reviews were used. Excludes this accounting edit/check, the final
response, future work and separate service usage. Every earlier row remains frozen.
Tracked total becomes **135,325,865 tokens / $97.62**, summing recorded rounded
comparison amounts.

## Slice-A two-account completion, 6 September 2026

An eligible second Google test account was subsequently available. Build 4 created
and validated its separate synthetic destination. Across local sign-out and
reconnection, the original account restored only its original destination and the
second account restored only its second destination. This completed the last
required two-account isolation check, so slice A is accepted with the previously
recorded Picker usability and generic revoked-access-message limitations. No slice
B work, HealthKit query, daily JSON, commit or push ran.

| Date | Feature or change | Commit(s) | Input tokens (cached) | Output tokens | Total tokens | API-equivalent |
| --- | --- | --- | ---: | ---: | ---: | ---: |
| 6 Sep | Two-account isolation and slice-A acceptance — GPT-6 Astra | Uncommitted evidence/accounting notes | 1,571,727 (1,564,288) | 3,741 | 1,575,468 | $1.83 |

Model confirmed from session metadata: `gpt-6-astra`. At the documented Astra
Standard assumptions ($10/M uncached input, $1/M cached input and $50/M output),
7,439 × $10/M + 1,564,288 × $1/M + 3,741 × $50/M = **$1.825728**,
rounded **$1.83** API-equivalent, not an actual subscription charge or a model
benchmark. Separate Google/tool charges are not measured or estimated.

Same session and rollout as the preceding rows. Baseline is the preceding row's
frozen end, line 1369, **2026-09-06 16:26:35.855 UTC**: **19,929,779 input /
19,577,216 cached input / 35,135 output**. Frozen end line 1468,
**2026-09-06 16:33:39.365 UTC**: **21,501,506 input / 21,141,504 cached input /
38,876 output**. Reproduce from that prefix with `--baseline 19929779 19577216
35135 --uncached-input-rate 10 --cached-input-rate 1 --output-rate 50`.

Includes the preceding accounting edit/final handoff outside its prior boundary,
the final two-account operator checks, evidence correction and final validation
through this boundary. No subagents, reused tasks or hosted reviews were used.
Excludes this accounting edit/check, the final response, future work and separate
service usage. Every earlier row remains frozen. Tracked total becomes
**136,901,333 tokens / $99.45**, summing recorded rounded comparison amounts.


## Slice-B canonical Drive transport, 6 September 2026

The user ratified the one-active-installation and fail-closed ambiguity constraint.
Build 5 implements the synthetic canonical Drive transport with persisted pre-generated
IDs, same-ID uncertain retry, stored-ID updates, remote metadata/content verification,
serial operation state, token refresh, cancellation/reconciliation, relaunch/recovery,
credential/destination isolation, stale-completion rejection and no offline queue.
Only the fixed invented morning/evening/bedtime fixtures are admitted.

Focused deterministic and mocked-HTTP checks pass. Static analysis passes, and the
production simulator suite ran once with all 54 tests passing. Under separately
granted action-by-action authority, build 5 also passed the bounded online canonical
path on SiPhone: one morning create, same-ID evening/bedtime updates, app readback,
independent one-file/identity/content checks, relaunch and unchanged reverify. Real
fault-injection, cancellation, credential, ambiguity and offline cases remain
explicitly unaccepted rather than promoted from local evidence. No HealthKit query,
personal data, production JSON, slice C, broader scope, hosting/backend/key/secret,
folder enumeration, commit, push, PR or issue mutation ran.

| Date | Feature or change | Commit(s) | Input tokens (cached) | Output tokens | Total tokens | API-equivalent |
| --- | --- | --- | ---: | ---: | ---: | ---: |
| 6 Sep | Synthetic canonical Drive transport and bounded device/Google validation — GPT-5.6 Sol | Uncommitted implementation/evidence/accounting notes | 16,830,524 (16,527,104) | 107,114 | 16,937,638 | $9.97 |

Model confirmed from every recorded turn context through the frozen boundary:
`gpt-5.6-sol`. At the ledger's historical Sol comparison assumptions ($4/M
uncached input, $0.40/M cached input and $20/M output), 303,420 × $4/M +
16,527,104 × $0.40/M + 107,114 × $20/M = **$9.9668016**, rounded **$9.97**
API-equivalent, not an actual subscription charge or a model benchmark. Separate
Google/tool charges are not measured or estimated.

Session `01a077b5-dff5-7592-a47b-4eff2c9fba9c`, rollout
`rollout-2026-09-06T18-13-23-01a077b5-dff5-7592-a47b-4eff2c9fba9c.jsonl`.
Baseline line 121, **2026-09-06 17:15:08.176 UTC**: **734,232 input / 665,600
cached input / 3,550 output**. Frozen end line 1345, **2026-09-06 18:27:41.970
UTC**: **17,564,756 input / 17,192,704 cached input / 110,664 output**.
Reproduce from that prefix with `--baseline 734232 665600 3550
--uncached-input-rate 4 --cached-input-rate 0.40 --output-rate 20`.

Includes top-level ratification, repository preflight, official Drive documentation
research, implementation, focused tests, the one full simulator suite, static
analysis, signed device build/install/launch, action-by-action authority coordination,
bounded Google create/update/readback evidence and final diff review through the
frozen boundary. No subagents, reused tasks or hosted reviews were used. Excludes
this accounting edit/check, the final response, future adverse provider/device work
and separate service usage. Every earlier row remains frozen. Tracked total becomes
**153,838,971 tokens / $109.42**, summing recorded rounded comparison amounts.


## Slice-B adverse transport acceptance, 6 September 2026

Build 6 adds bounded synthetic fault injection without changing Drive request bytes,
IDs, account, destination or scope. The accepted device/API sequence covered a
same-reserved-ID uncertain create, pre-submission cancellation, an unresolved update
with no automatic queue, persisted-state relaunch, a same-ID lost-response update,
post-submission cancellation, forced token refresh, device-local credential failures,
fail-closed identity loss, explicit Picker recovery and recovered-identity relaunch.
Independent Drive checks found one file per exercised date with the expected invented
content at each accepted boundary. No HealthKit query, personal data, production JSON,
broader permission, folder enumeration, hosting, backend, API key or client secret was
introduced.

| Date | Feature or change | Commit(s) | Input tokens (cached) | Output tokens | Total tokens | API-equivalent |
| --- | --- | --- | ---: | ---: | ---: | ---: |
| 6 Sep | `codex-phase-accounting` — synthetic adverse Drive transport acceptance — GPT-5.6 Sol | Uncommitted implementation/evidence/accounting notes | 42,385,161 (41,891,072) | 143,891 | 42,529,052 | $21.61 |

Model confirmed from the recorded turn contexts through the frozen boundary:
`gpt-5.6-sol`. At the ledger's historical Sol comparison assumptions ($4/M
uncached input, $0.40/M cached input and $20/M output), 494,089 × $4/M +
41,891,072 × $0.40/M + 143,891 × $20/M = **$21.6106048**, rounded **$21.61**
API-equivalent, not an actual subscription charge or a model benchmark. Separate
Google/tool charges are not measured or estimated.

Same session and rollout as the preceding slice-B row. Baseline is that row's frozen
end, line 1345, **2026-09-06 18:27:41.970 UTC**: **17,564,756 input /
17,192,704 cached input / 110,664 output**. Frozen end line 4127,
**2026-09-06 20:24:49.060 UTC**: **59,949,917 input / 59,083,776 cached input /
254,555 output**. Reproduce from that prefix with `--baseline 17564756 17192704
110664 --uncached-input-rate 4 --cached-input-rate 0.40 --output-rate 20`.

Includes top-level implementation and review after the preceding frozen boundary,
focused checks, the one full 54-test simulator suite, final static analysis, signed
build/install iterations, action-by-action device and Google validation, operator
coordination and evidence updates through this boundary. No subagents, reused tasks or
hosted reviews were used. Excludes this accounting edit/check, the final handoff,
subsequent commit/push/PR/merge activity and separate service usage. Every earlier row
remains frozen. Tracked total becomes **196,368,023 tokens / $131.03**, summing
recorded rounded comparison amounts.

## Slice-C daily query, model and canonical JSON, 6 September 2026

The three product policies were ratified before implementation: latest end timestamp
then lexicographically smallest HealthKit object UUID for tied daily weights, fixed
Last 7 Completed Days period-dependent context, and the explicit envelope/availability
shape. The new unconnected service freezes the calendar, time zone, report date and
cutoff before read-only queries; the pure builder reuses existing summary semantics
and emits deterministic schema-version-1 JSON. Only invented fixtures were exercised.

Focused deterministic checks and 13 focused simulator tests passed. The complete
simulator suite then ran once with all 62 tests passing, followed by successful Xcode
static analysis. This is local/simulator evidence only: no physical device, personal
HealthKit data, production JSON file, Drive mutation, UI integration, slice D,
broader permission, hosting, backend, API key, client secret or issue #6 mutation was
used or started.

| Date | Feature or change | Commit(s) | Input tokens (cached) | Output tokens | Total tokens | API-equivalent |
| --- | --- | --- | ---: | ---: | ---: | ---: |
| 6 Sep | `codex-phase-accounting` — slice-C daily query/model/canonical JSON — GPT-5.6 Sol | Uncommitted implementation/tests/evidence/accounting notes | 28,511,575 (28,169,216) | 79,904 | 28,591,479 | $14.24 |

Model confirmed from the recorded turn contexts through the frozen boundary:
`gpt-5.6-sol`. At the ledger's historical Sol comparison assumptions ($4/M
uncached input, $0.40/M cached input and $20/M output), 342,359 × $4/M +
28,169,216 × $0.40/M + 79,904 × $20/M = **$14.2352024**, rounded **$14.24**
API-equivalent, not an actual subscription charge or a model benchmark. Separate
Apple/Google/tool charges are not measured or estimated.

Same session and rollout as the preceding slice-B rows. Baseline is the adverse-row
frozen end, line 4127, **2026-09-06 20:24:49.060 UTC**: **59,949,917 input /
59,083,776 cached input / 254,555 output**. Frozen end line 5407,
**2026-09-06 21:20:45.521 UTC**: **88,461,492 input / 87,252,992 cached input /
334,459 output**. Reproduce from that prefix with `--baseline 59949917 59083776
254555 --uncached-input-rate 4 --cached-input-rate 0.40 --output-rate 20`.

Includes top-level policy ratification, official Apple documentation review,
implementation, focused checks, the one complete 62-test simulator suite, static
analysis and pre-ledger review through the frozen boundary. No subagents, reused
tasks or hosted reviews were used. Excludes this accounting edit/check, subsequent
delivery actions, the final handoff and separate service usage. Every earlier row
remains frozen. Tracked total becomes **224,959,502 tokens / $145.27**, summing
recorded rounded comparison amounts.


## Slice-D manual product integration, 6 September 2026

The product app now has a deliberately manual, fail-closed daily Drive export flow
with distinct product OAuth placeholders, one selected destination, persisted
canonical file identity, same-ID update and readback verification. Invented transport
tests cover uncertain submission, token refresh, cancellation, relaunch, explicit
recovery, credential failures, account/destination isolation and stale completion.
The complete 69-test simulator suite and Xcode static analysis passed. This is local
and simulator evidence only: no physical iPhone, personal HealthKit data, production
OAuth client or new Google request/mutation was used for this slice.

| Date | Feature or change | Commit(s) | Input tokens (cached) | Output tokens | Total tokens | API-equivalent |
| --- | --- | --- | ---: | ---: | ---: | ---: |
| 6 Sep | `codex-phase-accounting` — slice-D manual product integration — GPT-5.6 Sol | Uncommitted implementation/tests/review/accounting notes | 24,516,805 (24,073,600) | 86,392 | 24,603,197 | $13.13 |

Model confirmed from the recorded turn contexts through the frozen boundary:
`gpt-5.6-sol`. At the ledger's historical Sol comparison assumptions ($4/M
uncached input, $0.40/M cached input and $20/M output), 443,205 × $4/M +
24,073,600 × $0.40/M + 86,392 × $20/M = **$13.130100**, rounded **$13.13**
API-equivalent, not an actual subscription charge or a model benchmark. Separate
Apple/Google/tool charges are not measured or estimated.

Same session and rollout as the preceding slice-B and slice-C rows. Baseline is the
slice-C frozen end, line 5407, **2026-09-06 21:20:45.521 UTC**: **88,461,492
input / 87,252,992 cached input / 334,459 output**. Frozen end line 6648,
**2026-09-06 22:13:22.442 UTC**: **112,978,297 input / 111,326,592 cached
input / 420,851 output**. Reproduce from that prefix with `--baseline 88461492
87252992 334459 --uncached-input-rate 4 --cached-input-rate 0.40
--output-rate 20`.

Includes top-level implementation and review, focused tests, the one complete
69-test simulator suite, static analysis and simulator UI smoke through this
boundary. No subagents, reused tasks or hosted reviews were used. Excludes this
accounting edit/check, subsequent commit/push/PR/merge and issue-update activity,
the final handoff and separate service usage. Every earlier row remains frozen.
Tracked total becomes **249,562,699 tokens / $158.40**, summing recorded rounded
comparison amounts.


## Post-merge delivery and product acceptance, 7 September 2026

PR #12 was committed, reviewed, passed exact-head CI and merged as `5d99b43`.
Subsequent physical-iPhone acceptance configured the distinct product OAuth client
privately with exact `drive.file`, compared representative read-only Apple Health
fields, completed two explicitly authorised same-date exports, observed app-side
remote metadata/byte verification and independently confirmed same-ID replacement
and canonical content in Drive. Explicit relaunch recovery restored the account,
destination and last-verified identity without an automatic Health or Google request.
Issue #6 was updated with privacy-safe local/device/Google evidence and closed. No
personal values, account addresses, OAuth identifiers, Drive identifiers or
credentials are recorded here.

| Date | Feature or change | Commit(s) | Input tokens (cached) | Output tokens | Total tokens | API-equivalent |
| --- | --- | --- | ---: | ---: | ---: | ---: |
| 7 Sep | `codex-phase-accounting` — post-merge delivery and product acceptance — GPT-5.6 Sol | PR #12 merge, physical acceptance and issue #6 closure | 31,560,959 (31,023,488) | 62,061 | 31,623,020 | $15.80 |

Model was confirmed as `gpt-5.6-sol` from every recorded turn context in both
measured counter epochs. At the ledger's historical Sol comparison assumptions
($4/M uncached input, $0.40/M cached input and $20/M output), 537,471 × $4/M +
31,023,488 × $0.40/M + 62,061 × $20/M = **$15.8004992**, rounded **$15.80**
API-equivalent, not an actual subscription charge or a model benchmark. Separate
Apple, Google and tool charges are not measured or estimated.

Session `01a077b5-dff5-7592-a47b-4eff2c9fba9c`, rollout
`rollout-2026-09-06T18-13-23-01a077b5-dff5-7592-a47b-4eff2c9fba9c.jsonl`.
The rollout contains one explicit cumulative-counter reset, so the row combines two
independently reproducible spans instead of subtracting across that reset:

- Pre-reset baseline line 6648, **2026-09-06 22:13:22.442 UTC**:
  **112,978,297 input / 111,326,592 cached input / 420,851 output**. Frozen end
  line 6954, **2026-09-07 05:16:29.734 UTC**: **116,510,600 input /
  114,696,192 cached input / 434,684 output**. The measured delta is **3,532,303
  input / 3,369,600 cached input / 13,833 output**.
- The post-reset epoch begins at line 6971 and is measured as a whole counter epoch.
  Frozen end line 8915, **2026-09-07 19:40:07.946 UTC**: **28,028,656 input /
  27,653,888 cached input / 48,228 output**.

Reproduce the first span from a rollout prefix through line 6954 with baseline
`112978297 111326592 420851`; reproduce the second from lines 6971–8915 with no
baseline. Apply `--uncached-input-rate 4 --cached-input-rate 0.40
--output-rate 20` to each, then sum their token fields and exact costs.

Includes this top-level session's post-slice-D commit/push/PR/CI/merge work,
physical-product preparation and acceptance, action-by-action authority discussion,
OAuth and Drive validation, relaunch recovery, issue evidence/closure and wrap-up
status through the frozen boundary. No subagents, reused tasks or hosted reviews were
invoked in these measured spans. Excludes this accounting investigation/edit/check,
the final response, every other session and separate service usage. Every earlier row
remains frozen. Tracked total becomes **281,185,719 tokens / $174.20**, summing
recorded rounded comparison amounts.


## Issue #1 deterministic view-model orchestration tests, 7 September 2026

Added a synthetic `HealthDataProviding` fake with a fixed clock and a controlled
suspension gate. The six new tests cover a successful full refresh, Health
unavailability, authorisation failure, an isolated glucose-query failure,
overlapping refreshes with stale-completion rejection, no completed reporting days,
and agreement between `reportSnapshot` and all 16 report-bearing published values.
No production source or reporting semantics changed.

The six focused tests passed. The complete simulator suite then ran exactly once
with all 75 tests passing, followed by successful Xcode static analysis. This is
local/simulator evidence only: no physical device, HealthKit store, personal health
data, Google Drive, OAuth flow or provider operation was exercised.

| Date | Feature or change | Commit(s) | Input tokens (cached) | Output tokens | Total tokens | API-equivalent |
| --- | --- | --- | ---: | ---: | ---: | ---: |
| 7 Sep | `codex-phase-accounting` — issue #1 deterministic view-model orchestration tests — GPT-5.6 Sol | Uncommitted tests and accounting note | 4,001,964 (3,850,624) | 20,683 | 4,022,647 | $2.56 |

Model confirmed from the session metadata and current turn context:
`gpt-5.6-sol`. At the ledger's historical Sol comparison assumptions ($4/M
uncached input, $0.40/M cached input and $20/M output), 151,340 × $4/M +
3,850,624 × $0.40/M + 20,683 × $20/M = **$2.5592696**, rounded **$2.56**
API-equivalent, not an actual ChatGPT subscription charge or a model benchmark.
Separate tool/service charges are not measured or estimated.

Session `01a07d79-670e-7490-bcfc-7c056dbd2489`, rollout
`rollout-2026-09-07T21-05-03-01a07d79-670e-7490-bcfc-7c056dbd2489.jsonl`.
Baseline line 84, **2026-09-07 20:06:35.274 UTC**: **367,243 input / 330,624
cached input / 2,137 output**. Frozen end line 338, **2026-09-07 20:20:39.435
UTC**: **4,369,207 input / 4,181,248 cached input / 22,820 output**. Reproduce
from that rollout prefix with `--baseline 367243 330624 2137
--uncached-input-rate 4 --cached-input-rate 0.40 --output-rate 20`.

Includes top-level live-authority and source/test inspection after the baseline,
implementation, focused tests, the one complete simulator suite, static analysis
and pre-ledger diff review through the frozen boundary. No subagents, reused tasks
or hosted reviews were used. Excludes initial memory/authority inspection before
the captured baseline, this accounting edit/check, the final handoff, every other
session and separate service usage. Every earlier row remains frozen. Tracked total
becomes **285,208,366 tokens / $176.76**, summing recorded rounded comparison
amounts.


## Issue #2 aggregate report-state refactor, 7 September 2026

Replaced the separate published metric-state storage and three repeated common
transition blocks with one published, typed aggregate. Its exhaustive initializer
applies idle, loading, Health-unavailable and authorisation-failure states to every
metric, while metric-specific query results and failures remain independently
assignable. `reportSnapshot` now derives directly from that aggregate. Existing
view-facing state properties remain unchanged.

Added deterministic coverage for the in-flight loading transition and for
`ObservableObject` publication after a nested metric mutation. The eight focused
view-model tests passed. Xcode static analysis succeeded, then the complete
simulator suite ran exactly once with all 77 tests passing. This is local/simulator
evidence only: no physical device, HealthKit store, personal health data, Google
Drive, OAuth flow or provider operation was exercised.

| Date | Feature or change | Commit(s) | Input tokens (cached) | Output tokens | Total tokens | API-equivalent |
| --- | --- | --- | ---: | ---: | ---: | ---: |
| 7 Sep | `codex-phase-accounting` — issue #2 aggregate report-state refactor — GPT-5.6 Sol | Uncommitted implementation, tests and accounting note | 3,091,405 (2,971,008) | 17,118 | 3,108,523 | $2.01 |

Model confirmed from the recorded turn context: `gpt-5.6-sol`. At the ledger's
historical Sol comparison assumptions ($4/M uncached input, $0.40/M cached input
and $20/M output), 120,397 × $4/M + 2,971,008 × $0.40/M + 17,118 × $20/M =
**$2.0123512**, rounded **$2.01** API-equivalent, not an actual ChatGPT
subscription charge or a model benchmark. Separate tool/service charges are not
measured or estimated.

Session `01a07d79-670e-7490-bcfc-7c056dbd2489`, rollout
`rollout-2026-09-07T21-05-03-01a07d79-670e-7490-bcfc-7c056dbd2489.jsonl`.
Baseline line 621, **2026-09-07 20:46:57.203 UTC**: **9,438,968 input /
9,004,416 cached input / 35,365 output**. Frozen end line 874,
**2026-09-07 21:03:21.000 UTC**: **12,530,373 input / 11,975,424 cached
input / 52,483 output**. Reproduce from that rollout prefix with `--baseline
9438968 9004416 35365 --uncached-input-rate 4 --cached-input-rate 0.40
--output-rate 20`.

Includes issue #1 closure, live issue/worktree inspection, isolated-worktree
creation, top-level issue #2 implementation and review, focused tests, static
analysis and the one complete 77-test simulator suite through the frozen boundary.
No subagents, reused tasks or hosted reviews were used. Excludes the accounting
metadata retrieval/edit/check, subsequent commit/push/PR/CI/issue-update activity,
the final handoff, every other session and separate service usage. Every earlier
row remains frozen. Tracked total becomes **288,316,889 tokens / $178.77**,
summing recorded rounded comparison amounts.


## Issue #16 dependency preflight, 7 September 2026

Issue #16 implementation did not start because its required issue #3 reporting-window
policy dependency is not merged into current `origin/main`. Live issue state, current
history and source inspection confirmed that issue #3 remains open and the 30-day
blood-pressure lookback plus 14:00/17:00 slot boundaries are still independently
encoded in the HealthKit query and pure aggregation layers. No worktree, implementation,
test run, static analysis, HealthKit query, personal data, signing/OAuth access, Drive
request or remote mutation was created or performed.

| Date | Feature or change | Commit(s) | Input tokens (cached) | Output tokens | Total tokens | API-equivalent |
| --- | --- | --- | ---: | ---: | ---: | ---: |
| 7 Sep | `codex-phase-accounting` — issue #16 dependency preflight — GPT-5.6 Sol | No implementation; uncommitted accounting note only | 2,914,568 (2,785,024) | 7,661 | 2,922,229 | $1.79 |

Model confirmed from the session metadata and every recorded turn context:
`gpt-5.6-sol`. At the ledger's historical Sol comparison assumptions ($4/M
uncached input, $0.40/M cached input and $20/M output), 129,544 × $4/M +
2,785,024 × $0.40/M + 7,661 × $20/M = **$1.7854056**, rounded **$1.79**
API-equivalent, not an actual ChatGPT subscription charge or a model benchmark.
Separate tool/service charges are not measured or estimated.

Session `01a07de9-019c-7cc0-837e-f01b76d40cc5`, rollout
`rollout-2026-09-07T23-06-57-01a07de9-019c-7cc0-837e-f01b76d40cc5.jsonl`.
This row uses the whole-session counter through line 259, **2026-09-07
22:12:35.717 UTC**: **2,914,568 input / 2,785,024 cached input / 7,661 output**.
Reproduce from that rollout prefix with no baseline and
`--uncached-input-rate 4 --cached-input-rate 0.40 --output-rate 20`.

Includes this top-level task's memory/authority inspection, live issue and remote-head
checks, required source/test reading and dependency decision through the frozen
boundary. No subagents, reused tasks or hosted reviews were used. Excludes this
accounting edit/check, the final handoff, every other session and separate service
usage. Every earlier row remains frozen. Tracked total becomes **291,239,118 tokens /
$180.56**, summing recorded rounded comparison amounts.


## Issue #3 reporting-policy consolidation, 7 September 2026

Centralised the existing blood-pressure slot boundaries and 30-day latest-value
lookback, blood-oxygen 30-day latest-value lookback, and VO2-max four-week,
three-month and six-month window starts. HealthKit query breadth, in-memory
aggregation and daily-export window metadata now reuse the same named policy
values without changing report output or user-facing wording.

Added exact boundary coverage for 13:59, 14:00, 16:59 and 17:00, inclusive
lookback starts, and agreement between query and aggregation windows. Focused
tests passed, Xcode static analysis succeeded, and the complete simulator suite
ran exactly once with all 82 tests passing. This is local/simulator evidence only:
no physical device, HealthKit store, personal health data, Google Drive, OAuth
flow or provider operation was exercised.

| Date | Feature or change | Commit(s) | Input tokens (cached) | Output tokens | Total tokens | API-equivalent |
| --- | --- | --- | ---: | ---: | ---: | ---: |
| 7 Sep | `codex-phase-accounting` — issue #3 reporting-policy consolidation — GPT-5.6 Sol | Uncommitted implementation, tests and accounting note | 4,771,914 (4,652,928) | 12,432 | 4,784,346 | $2.59 |

Model confirmed from the session metadata and current turn context:
`gpt-5.6-sol`. At the ledger's historical Sol comparison assumptions ($4/M
uncached input, $0.40/M cached input and $20/M output), 118,986 × $4/M +
4,652,928 × $0.40/M + 12,432 × $20/M = **$2.5857552**, rounded **$2.59**
API-equivalent, not an actual ChatGPT subscription charge or a model benchmark.
Separate tool/service charges are not measured or estimated.

Session `01a07de9-019c-7cc0-837e-f01b76d40cc5`, rollout
`rollout-2026-09-07T23-06-57-01a07de9-019c-7cc0-837e-f01b76d40cc5.jsonl`.
Baseline line 348, **2026-09-07 22:19:53.705 UTC**: **4,230,859 input /
4,092,416 cached input / 12,963 output**. Frozen end line 571,
**2026-09-07 22:30:24.758 UTC**: **9,002,773 input / 8,745,344 cached input /
25,395 output**. Reproduce from that rollout prefix with `--baseline 4230859
4092416 12963 --uncached-input-rate 4 --cached-input-rate 0.40 --output-rate 20`.

Includes live issue and dependency inspection, isolated-worktree implementation,
focused tests, the one complete 82-test simulator suite, static analysis, and
pre-ledger diff/status review through the frozen boundary. No subagents, reused
tasks or hosted reviews were used. Excludes this accounting edit/check,
subsequent commit/push/PR/CI/merge activity, issue #16 work, the final handoff,
every other session and separate service usage. Every earlier row remains frozen.
Tracked total becomes **296,023,464 tokens / $183.15**, summing recorded rounded
comparison amounts.


## Issue #16 source-filtered nutrition export, 8 September 2026

Added a single ordered catalogue for all 39 current HealthKit dietary quantity
types and reused it for read-only nutrition authorisation, visible-source
discovery, source-filtered cumulative statistics, deterministic schema-v2 JSON
and catalogue completeness tests. Daily JSON Export now requires an explicitly
selected visible source persisted by bundle identifier, reports today's partial
totals plus current and previous seven-completed-day coverage-aware summaries,
and never falls back to unfiltered nutrition.

Focused tests passed with all 23 tests passing. The complete simulator suite ran
exactly once after stabilisation with all 90 tests passing, Xcode static analysis
succeeded, and `git diff --check` plus the pre-ledger diff/status review passed.
This is local/simulator evidence only: no physical device, HealthKit store,
personal health data, provider operation, Google Drive, OAuth flow or signing
configuration was exercised.

| Date | Feature or change | Commit(s) | Input tokens (cached) | Output tokens | Total tokens | API-equivalent |
| --- | --- | --- | ---: | ---: | ---: | ---: |
| 8 Sep | `codex-phase-accounting` — issue #16 source-filtered nutrition export — GPT-5.6 Sol | Uncommitted implementation, tests and accounting note | 11,395,292 (11,151,232) | 48,731 | 11,444,023 | $6.41 |

Model confirmed from the session metadata and current turn context:
`gpt-5.6-sol`. At the ledger's historical Sol comparison assumptions ($4/M
uncached input, $0.40/M cached input and $20/M output), 244,060 × $4/M +
11,151,232 × $0.40/M + 48,731 × $20/M = **$6.4113528**, rounded **$6.41**
API-equivalent, not an actual ChatGPT subscription charge or a model benchmark.
Separate tool/service charges are not measured or estimated.

Session `01a07de9-019c-7cc0-837e-f01b76d40cc5`, rollout
`rollout-2026-09-07T23-06-57-01a07de9-019c-7cc0-837e-f01b76d40cc5.jsonl`.
Baseline line 768, **2026-09-07 22:39:21.669 UTC**: **10,622,444 input /
10,347,776 cached input / 30,739 output**. Frozen end line 1402,
**2026-09-07 23:17:39.917 UTC**: **22,017,736 input / 21,499,008 cached
input / 79,470 output**. Reproduce from that rollout prefix with `--baseline
10622444 10347776 30739 --uncached-input-rate 4 --cached-input-rate 0.40
--output-rate 20`.

Includes live issue/dependency/contract inspection, isolated-worktree
implementation and review, focused tests, the one complete 90-test simulator
suite, static analysis, and pre-ledger diff/status review through the frozen
boundary. No subagents, reused tasks or hosted reviews were used. Excludes this
accounting edit/check, subsequent commit/push/PR/CI/merge activity, the final
handoff, every other session and separate service usage. Every earlier row
remains frozen. Tracked total becomes **307,467,487 tokens / $189.56**, summing
recorded rounded comparison amounts.


## Issue #4 report and diagnostics section extraction, 8 September 2026

Extracted the main report and Developer Diagnostics metric families into dedicated
SwiftUI section types with explicit state, value and binding inputs. The root report
retains navigation, view-model ownership, reporting-period refresh, medication
authorisation, copying and other top-level actions, while the existing debug-only
Diagnostics route and responsive blood-pressure layout remain unchanged. No HealthKit
query, aggregation, formatter, export or navigation semantics changed.

The 16 focused formatter and view-model tests passed. The complete simulator suite
then ran exactly once with all 90 tests passing, followed by successful Xcode static
analysis. `git diff --check`, project-file validation and the pre-accounting diff and
status review also passed. This is local/simulator evidence only: no physical device,
HealthKit store, personal health data, provider operation, Google Drive, OAuth flow or
signing configuration was exercised.

| Date | Feature or change | Commit(s) | Input tokens (cached) | Output tokens | Total tokens | API-equivalent |
| --- | --- | --- | ---: | ---: | ---: | ---: |
| 8 Sep | `codex-phase-accounting` — issue #4 report and diagnostics section extraction — GPT-5.6 Sol | Uncommitted implementation, ledger reconciliation and accounting note | 4,886,184 (4,711,552) | 31,184 | 4,917,368 | $3.21 |

Model confirmed from the session metadata and recorded turn context:
`gpt-5.6-sol`. At the ledger's historical Sol comparison assumptions ($4/M
uncached input, $0.40/M cached input and $20/M output), 174,632 × $4/M +
4,711,552 × $0.40/M + 31,184 × $20/M = **$3.2068288**, rounded **$3.21**
API-equivalent, not an actual ChatGPT subscription charge or a model benchmark.
Separate tool/service charges are not measured or estimated.

Session `01a07f6b-e058-7f51-883a-57455379c989`, rollout
`rollout-2026-09-08T06-09-31-01a07f6b-e058-7f51-883a-57455379c989.jsonl`.
This row uses the whole-session counter through line 349, **2026-09-08
05:29:01.496 UTC**: **4,886,184 input / 4,711,552 cached input / 31,184 output**.
Reproduce from that rollout prefix with no baseline and
`--uncached-input-rate 4 --cached-input-rate 0.40 --output-rate 20`.

Includes this dedicated task's memory and authority inspection, live issue and
remote-head checks, source/test reading, implementation, focused tests, the one
complete 90-test simulator suite, static analysis, authorised ledger reconciliation
and pre-accounting diff/status review through the frozen boundary. No subagents,
reused tasks or hosted reviews were used. Excludes this accounting edit/check,
subsequent commit/push/PR/CI/merge activity, the final handoff, every other session
and separate service usage. Every earlier row remains frozen. Tracked total becomes
**312,384,855 tokens / $192.77**, summing recorded rounded comparison amounts.


## Issue #38 dictated-text terminal safety, 12 September 2026

Changed uncertain speech endings so retained partial fragments remain as one ordered,
editable review candidate instead of being discarded or silently added to the typed
draft. Explicit Stop now asks the Speech task to finish and has a deterministic
three-second fallback: it cancels the unfinished capture, moves to review when text is
available or to an explicit error when it is not, and invalidates later callbacks.
Complete final results still append once, while note and daily limits continue to leave
the draft unchanged until the candidate is edited and accepted or discarded.

The focused speech suite passed with all 36 tests. After the last test addition, the
complete iOS 26.5 simulator suite passed with all 180 tests, and the pure-model coverage
gate passed at 95.68%. Xcode static analysis, project and plist validation, `git diff
--check`, and the final scope/status review also passed. This is local and simulator
evidence only: no physical device, personal transcript, saved audio, HealthKit data,
Google Drive, OAuth flow, provider operation, commit, push or CI run was exercised.

| Date | Feature or change | Commit(s) | Input tokens (cached) | Output tokens | Total tokens | API-equivalent |
| --- | --- | --- | ---: | ---: | ---: | ---: |
| 12 Sep | `codex-phase-accounting` — issue #38 dictated-text terminal safety — GPT-5.6 Sol | Uncommitted implementation, tests, validation and accounting note | 6,112,855 (5,987,328) | 21,967 | 6,134,822 | $3.34 |

Model confirmed from the session metadata and recorded turn context:
`gpt-5.6-sol`. At the ledger's historical Sol comparison assumptions ($4/M uncached
input, $0.40/M cached input and $20/M output), 125,527 × $4/M + 5,987,328 ×
$0.40/M + 21,967 × $20/M = **$3.3363792**, rounded **$3.34** API-equivalent,
not an actual ChatGPT subscription charge or a model benchmark. Separate tool/service
charges are not measured or estimated.

Session `01a08b17-5fb8-7d93-826d-f1c127453495`, rollout
`rollout-2026-09-10T12-32-40-01a08b17-5fb8-7d93-826d-f1c127453495.jsonl`.
Baseline line 3454, **2026-09-12 10:54:14.364 UTC**: **14,337,122 input /
13,835,648 cached input / 74,779 output**. Frozen end line 3846, **2026-09-12
11:06:12.334 UTC**: **20,449,977 input / 19,822,976 cached input / 96,746
output**. Reproduce from that rollout prefix with `--baseline 14337122 13835648
74779 --uncached-input-rate 4 --cached-input-rate 0.40 --output-rate 20`.

Includes the top-level issue #38 implementation after the captured baseline, Apple
Speech documentation check, focused test iterations, simulator-suite and coverage
runs, Xcode analysis, project validation, final diff review and local review-index
status update through the frozen boundary. No subagents, reused tasks or hosted reviews
were used. Excludes the earlier issue triage and source inspection before the exact
baseline rather than assigning them an undefined or inferred value. Also excludes this
accounting edit/check, the final handoff, physical-device work, commit/push/PR/CI work,
every other session and separate service usage. Earlier ledger rows remain frozen.
Tracked total becomes **318,519,677 tokens / $196.11**, summing recorded rounded
comparison amounts; unmeasured intervening work is not retroactively estimated.

### Authorised device build and installation

After separate authorisation, verified the paired iPhone destination, built the same
uncommitted issue #38 tree with the repository's local signing configuration in an
isolated temporary DerivedData directory, installed it, and verified version 0.1.1
(build 1) by bundle identifier. The app was not launched or operated. No microphone,
speech callback, note, HealthKit or personal-data access occurred, so physical speech
behaviour remains awaiting the user's invented-phrase test result.

| Date | Feature or change | Commit(s) | Input tokens (cached) | Output tokens | Total tokens | API-equivalent |
| --- | --- | --- | ---: | ---: | ---: | ---: |
| 12 Sep | `codex-phase-accounting` — issue #38 authorised device build and installation — GPT-5.6 Sol | Uncommitted signed build, installation and verification | 2,022,095 (2,006,272) | 2,628 | 2,024,723 | $0.92 |

At the same Sol comparison rates, 15,823 uncached input × $4/M + 2,006,272
cached input × $0.40/M + 2,628 output × $20/M = **$0.9183608**, rounded
**$0.92** API-equivalent. It is not an actual ChatGPT subscription charge or a model
benchmark, and separate tool/service charges are not measured or estimated.

Same session and rollout as the implementation row. Baseline line 3916,
**2026-09-12 11:08:24.435 UTC**: **22,331,938 input / 21,684,352 cached
input / 102,523 output**. Frozen end line 3999, **2026-09-12 11:11:32.162
UTC**: **24,354,033 input / 23,690,624 cached input / 105,151 output**.
Reproduce from that rollout prefix with `--baseline 22331938 21684352 102523
--uncached-input-rate 4 --cached-input-rate 0.40 --output-rate 20`.

Includes the explicit device authorisation, live destination and signing checks, signed
build, installation, installed-app verification and local review-index update through
the frozen boundary. No subagents, reused tasks or hosted reviews were used. Excludes
this accounting edit/check, the physical test result, final handoff, commit/push/PR/CI
work, every other session and separate service usage. The two exact issue #38 phases
contain **8,159,545 tokens** in total. Their combined exact comparison is
**$4.2547400**, which rounds to **$4.25** when calculated once; the ledger's convention
of summing individually rounded rows adds **$4.26**. Earlier rows remain frozen.
Tracked total becomes **320,544,400 tokens / $197.03**, summing recorded rounded
comparison amounts.

### Physical acceptance

The user subsequently completed the invented-phrase test on the installed iPhone and
reported that it passed. The agent did not operate the phone or capture the test phrase;
no audio, transcript, note or personal health information was retained as evidence.

### Physical acceptance and pre-commit delivery evidence

| Date | Feature or change | Commit(s) | Input tokens (cached) | Output tokens | Total tokens | API-equivalent |
| --- | --- | --- | ---: | ---: | ---: | ---: |
| 12 Sep | `codex-phase-accounting` — issue #38 physical acceptance and pre-commit delivery — GPT-5.6 Sol | Physical result record, issue evidence and final pre-commit checks | 430,782 (399,360) | 1,979 | 432,761 | $0.33 |

At the same Sol comparison rates, 31,422 uncached input × $4/M + 399,360
cached input × $0.40/M + 1,979 output × $20/M = **$0.325012**, rounded
**$0.33** API-equivalent. It is not an actual ChatGPT subscription charge or a model
benchmark, and separate tool/service charges are not measured or estimated.

Same session and rollout as the preceding issue #38 rows. Baseline line 4046,
**2026-09-12 11:12:57.754 UTC**: **25,630,239 input / 24,960,768 cached
input / 109,138 output**. Frozen end line 4107, **2026-09-12 11:19:50.364
UTC**: **26,061,021 input / 25,360,128 cached input / 111,117 output**.
Reproduce from that rollout prefix with `--baseline 25630239 24960768 109138
--uncached-input-rate 4 --cached-input-rate 0.40 --output-rate 20`.

Includes the user's physical acceptance result, evidence-only issue comment, local
review-index update and final pre-commit diff/status checks through the frozen boundary.
No subagents, reused tasks or hosted reviews were used. Excludes this accounting
edit/check, commit, push, pull request, independent review, CI, merge, branch cleanup,
final handoff, every other session and separate service usage. The three exact issue
#38 phases contain **8,592,306 tokens** in total. Their combined exact comparison is
**$4.579752**, rounded **$4.58** when calculated once; summing the three individually
rounded ledger rows adds **$4.59**. Earlier rows remain frozen. Tracked total becomes
**320,977,161 tokens / $197.36**, summing recorded rounded comparison amounts.


## Issues #39 and #40 reporting semantics, 12 September 2026

Corrected body-fat completed-day windows, weight and Watch interval membership, and
Daily JSON interval metadata so report calculations use start-inclusive,
end-exclusive local-calendar ranges while the independent latest body-fat reading can
still include today. Corrected Average Daily Steps to average visible HealthKit daily
totals only, preserved a returned zero as visible data, and added sampled/reporting-day
coverage consistently to the report, copied text, native Full Page document,
Developer Diagnostics and Daily JSON. JSON schema version 3 remains unchanged.

Focused synthetic suites passed for both issues. After the final executable change,
the complete iOS 26.5 simulator suite passed with all 189 tests, and the pure-model
coverage gate passed at 95.70%. Xcode static analysis, project and plist validation,
`git diff --check`, the final scope/status review and executable-input fingerprint
`8ba057590c1610f204f0bd6215c805e4743eb157aa1397f84249e7ee6cb19e67`
also passed. This is local and simulator evidence only: no physical device, personal
HealthKit data, Google Drive, OAuth flow, provider operation, commit, push or CI run
was exercised.

| Date | Feature or change | Commit(s) | Input tokens (cached) | Output tokens | Total tokens | API-equivalent |
| --- | --- | --- | ---: | ---: | ---: | ---: |
| 12 Sep | `codex-phase-accounting` — issue #39 complete days and half-open ranges — GPT-5.6 Sol | Uncommitted implementation and focused synthetic tests | 2,540,339 (2,444,288) | 11,514 | 2,551,853 | $1.59 |
| 12 Sep | `codex-phase-accounting` — issue #40 missing-day step semantics — GPT-5.6 Sol | Uncommitted Apple documentation research, implementation and focused synthetic tests | 2,700,169 (2,648,448) | 7,947 | 2,708,116 | $1.43 |
| 12 Sep | `codex-phase-accounting` — issues #39/#40 shared validation — GPT-5.6 Sol | Uncommitted full validation and local review-index update | 3,320,759 (3,246,336) | 7,020 | 3,327,779 | $1.74 |

Model confirmed from the session metadata and recorded turn context:
`gpt-5.6-sol`. At the ledger's historical Sol comparison assumptions ($4/M uncached
input, $0.40/M cached input and $20/M output), the issue #39 row is 96,051 × $4/M +
2,444,288 × $0.40/M + 11,514 × $20/M = **$1.5921992**, rounded **$1.59**;
the issue #40 row is 51,721 × $4/M + 2,648,448 × $0.40/M + 7,947 × $20/M =
**$1.4252032**, rounded **$1.43**; and the shared row is 74,423 × $4/M +
3,246,336 × $0.40/M + 7,020 × $20/M = **$1.7366264**, rounded **$1.74**.
These are API-equivalent comparisons, not actual ChatGPT subscription charges or a
model benchmark. Separate tool/service charges are not measured or estimated.

Session `01a0956f-d724-7290-b97f-eeab1fdc0c96`, rollout
`rollout-2026-09-12T12-45-29-01a0956f-d724-7290-b97f-eeab1fdc0c96.jsonl`.
The issue #39 baseline is line 54, **2026-09-12 11:46:09.383 UTC**:
**192,924 input / 160,384 cached input / 1,426 output**. Its frozen end is line
248, **2026-09-12 11:51:05.298 UTC**: **2,733,263 input / 2,604,672 cached
input / 12,940 output**. Reproduce with `--baseline 192924 160384 1426`.

The issue #40 baseline is line 255, **2026-09-12 11:51:15.011 UTC**:
**2,876,727 input / 2,745,728 cached input / 13,321 output**. Its frozen end is
line 378, **2026-09-12 11:54:51.981 UTC**: **5,576,896 input / 5,394,176
cached input / 21,268 output**. Reproduce with `--baseline 2876727 2745728
13321`.

The shared-validation baseline is line 385, **2026-09-12 11:54:58.628 UTC**:
**5,769,698 input / 5,586,432 cached input / 21,546 output**. Its frozen end is
line 582, **2026-09-12 12:01:19.964 UTC**: **9,090,457 input / 8,832,768
cached input / 28,566 output**. Reproduce with `--baseline 5769698 5586432
21546`. Append `--uncached-input-rate 4 --cached-input-rate 0.40
--output-rate 20` to each command.

The three exact, non-overlapping phases include issue-specific inspection,
implementation and focused tests, followed by the one complete simulator suite,
coverage gate, Xcode analysis, project validation, final diff review and external
review-index update through their stated boundaries. The shared phase includes one
environment-only analysis attempt against a simulator UUID that disappeared after the
test run and the successful analysis rerun against the current equivalent simulator.
No subagents, reused tasks or hosted reviews were used. Excludes the gaps between
captured phases, these accounting calculations and ledger edits, subsequent device
work, physical acceptance, issue comments, commit/push/PR/review/CI/merge work, every
other session and separate service usage. The phases contain **8,587,748 tokens** in
total. Their combined exact comparison is **$4.7540288**, rounded **$4.75** when
calculated once; summing individually rounded ledger rows adds **$4.76**. Earlier rows
remain frozen. Tracked total becomes **329,564,909 tokens / $202.12**, summing
recorded rounded comparison amounts.

### Authorised device build and installation

After separate current authorisation, verified the paired iPhone destination and the
unchanged executable-input fingerprint, built the uncommitted #39/#40 source state
with local signing in isolated temporary DerivedData, installed it, and verified
WeeklyHealthReport version 0.1.1 (build 1) by bundle identifier. CoreDevice accepted
the developer app. The app was not launched or operated. No HealthKit value,
measurement, screenshot, export or personal data was captured, so physical behaviour
remains awaiting the user's private test result.

| Date | Feature or change | Commit(s) | Input tokens (cached) | Output tokens | Total tokens | API-equivalent |
| --- | --- | --- | ---: | ---: | ---: | ---: |
| 12 Sep | `codex-phase-accounting` — issues #39/#40 authorised device build and installation — GPT-5.6 Sol | Uncommitted signed build, installation and verification | 887,024 (865,792) | 3,383 | 890,407 | $0.50 |

At the same Sol comparison rates, 21,232 uncached input × $4/M + 865,792 cached
input × $0.40/M + 3,383 output × $20/M = **$0.4989048**, rounded **$0.50**
API-equivalent. It is not an actual ChatGPT subscription charge or a model benchmark,
and separate tool/service charges are not measured or estimated.

Same session and rollout as the three preceding #39/#40 rows. Baseline line 696,
**2026-09-12 12:08:31.835 UTC**: **9,993,202 input / 9,709,952 cached input /
36,513 output**. Frozen end line 784, **2026-09-12 12:11:32.223 UTC**:
**10,880,226 input / 10,575,744 cached input / 39,896 output**. Reproduce from
that rollout prefix with `--baseline 9993202 9709952 36513
--uncached-input-rate 4 --cached-input-rate 0.40 --output-rate 20`.

Includes the explicit current device authorisation, live destination check, unchanged
fingerprint and repository-status check, locally signed build, installed-app identity
and version verification, and external review-index update through the frozen
boundary. No subagents, reused tasks or hosted reviews were used. Excludes this
accounting edit/check, physical acceptance, issue comments, commit/push/PR/review/CI/
merge work, every other session and separate service usage. The four exact #39/#40
phases contain **9,478,155 tokens** in total. Their combined exact comparison is
**$5.2529336**, rounded **$5.25** when calculated once; summing individually rounded
ledger rows adds **$5.26**. Earlier rows remain frozen. Tracked total becomes
**330,455,316 tokens / $202.62**, summing recorded rounded comparison amounts.

### Qualified physical acceptance and pre-commit evidence

The user tested the installed app privately, reported that no visible-zero step day was
available, and explicitly approved moving on and closing the two issues. Available
device behaviour is therefore accepted, while the visible-zero distinction remains
supported by synthetic tests rather than physical observation. The agent did not
operate the phone or capture any measurement, screenshot or export.

Separate privacy-safe implementation, validation, installation and acceptance evidence
was posted to issues #39 and #40. The remote base remained
`62dc636b66bb49de3315893b44888224d537d857`, the executable-input fingerprint
remained unchanged, and final pre-commit scope, status and diff checks passed.

| Date | Feature or change | Commit(s) | Input tokens (cached) | Output tokens | Total tokens | API-equivalent |
| --- | --- | --- | ---: | ---: | ---: | ---: |
| 12 Sep | `codex-phase-accounting` — issues #39/#40 qualified physical acceptance and pre-commit evidence — GPT-5.6 Sol | Physical result record, issue evidence and final pre-commit checks | 766,609 (759,296) | 3,579 | 770,188 | $0.40 |

At the same Sol comparison rates, 7,313 uncached input × $4/M + 759,296 cached
input × $0.40/M + 3,579 output × $20/M = **$0.4045504**, rounded **$0.40**
API-equivalent. It is not an actual ChatGPT subscription charge or a model benchmark,
and separate tool/service charges are not measured or estimated.

Same session and rollout as the preceding #39/#40 rows. Baseline line 868,
**2026-09-12 12:13:54.803 UTC**: **11,984,047 input / 11,666,432 cached
input / 46,338 output**. Frozen end line 934, **2026-09-12 12:27:57.199
UTC**: **12,750,656 input / 12,425,728 cached input / 49,917 output**.
Reproduce from that rollout prefix with `--baseline 11984047 11666432 46338
--uncached-input-rate 4 --cached-input-rate 0.40 --output-rate 20`.

Includes the user's qualified physical acceptance and closure authority, refreshed
remote and live issue state, separate evidence comments on #39 and #40, external
review-index update and final pre-commit checks through the frozen boundary. No
subagents, reused tasks or hosted reviews were used. Excludes this accounting
edit/check, commit, push, pull request, independent review, CI, merge, branch cleanup,
final handoff, every other session and separate service usage. The five exact #39/#40
phases contain **10,248,343 tokens** in total. Their combined exact comparison is
**$5.6574840**, rounded **$5.66**; summing individually rounded ledger rows also adds
**$5.66**. Earlier rows remain frozen. Tracked total becomes **331,225,504 tokens /
$203.02**, summing recorded rounded comparison amounts.

## Issues #41 and #42 HealthKit concurrency correctness, 12 September 2026

Medication dose grouping now compares HealthKit's stable opaque medication concept
identifier directly and maps it to a process-local grouping key independently of
query or display order. The identifier and local key are not persisted or exported.
Full-report and medication-only refreshes share a medication generation boundary, so
only the newest relevant completion can publish medication state. Nutrition source
discovery now builds a complete local snapshot and replaces the previous snapshot
atomically only after every query succeeds; concurrent readers see either the
previous or next complete map, while failure or cancellation preserves the previous
map. Permissions, nutrition calculations, ordering and Daily JSON schema v3 are
unchanged.

Focused synthetic suites passed for stable identity, duplicate display names and both
medication refresh overlap directions, and for concurrent nutrition-cache reads plus
failed and cancelled discovery. After the final executable change, the complete iOS
26.5 simulator suite passed with all 196 tests and the pure-model coverage gate passed
at 95.70%. Xcode static analysis, project and plist validation, the coverage script's
three tests, `git diff --check`, final scope/status review and executable-input
fingerprint `399d1c5e8ea95c33cc140570f9369a11e302ddf5979614336c66f58d8ee321c7`
also passed. A `SWIFT_STRICT_CONCURRENCY=complete` build passed without warnings in
the new cache isolation; it continued to report the repository's existing HealthKit
key-path, provider-boundary, speech callback and AppAuth warnings outside #42's narrow
scope. Per the user's acceptance boundary, this is synthetic simulator evidence only:
no physical device, personal HealthKit data, Google Drive, OAuth flow or provider
operation was exercised.

| Date | Feature or change | Commit(s) | Input tokens (cached) | Output tokens | Total tokens | API-equivalent |
| --- | --- | --- | ---: | ---: | ---: | ---: |
| 12 Sep | `codex-phase-accounting` — issue #41 stable medication identity and latest-refresh publication — GPT-5.6 Sol | Uncommitted Apple documentation research, implementation and focused synthetic tests | 4,242,920 (4,114,176) | 18,566 | 4,261,486 | $2.53 |
| 12 Sep | `codex-phase-accounting` — issue #42 atomic nutrition-source snapshot — GPT-5.6 Sol | Uncommitted implementation and focused synthetic tests | 1,176,005 (1,156,352) | 4,510 | 1,180,515 | $0.63 |
| 12 Sep | `codex-phase-accounting` — issues #41/#42 shared validation — GPT-5.6 Sol | Uncommitted full validation and local review-index update | 2,559,304 (2,525,440) | 4,441 | 2,563,745 | $1.23 |

Model confirmed from the session metadata and every recorded turn context:
`gpt-5.6-sol`. At the ledger's historical Sol comparison assumptions ($4/M uncached
input, $0.40/M cached input and $20/M output), the issue #41 row is 128,744 × $4/M +
4,114,176 × $0.40/M + 18,566 × $20/M = **$2.5319664**, rounded **$2.53**;
the issue #42 row is 19,653 × $4/M + 1,156,352 × $0.40/M + 4,510 × $20/M =
**$0.6313528**, rounded **$0.63**; and the shared row is 33,864 × $4/M +
2,525,440 × $0.40/M + 4,441 × $20/M = **$1.2344520**, rounded **$1.23**.
These are API-equivalent comparisons, not actual ChatGPT subscription charges or a
model benchmark. Separate tool/service charges are not measured or estimated.

Session `01a0956f-d724-7290-b97f-eeab1fdc0c96`, rollout
`rollout-2026-09-12T12-45-29-01a0956f-d724-7290-b97f-eeab1fdc0c96.jsonl`.
The issue #41 baseline is line 1337, **2026-09-12 12:43:05.816 UTC**:
**19,199,136 input / 18,824,576 cached input / 65,447 output**. Its frozen end
is line 1614, **2026-09-12 12:53:49.590 UTC**: **23,442,056 input /
22,938,752 cached input / 84,013 output**. Reproduce with
`--baseline 19199136 18824576 65447`.

The issue #42 baseline is line 1614, **2026-09-12 12:53:49.590 UTC**:
**23,442,056 input / 22,938,752 cached input / 84,013 output**. Its frozen end
is line 1696, **2026-09-12 12:56:31.393 UTC**: **24,618,061 input /
24,095,104 cached input / 88,523 output**. Reproduce with
`--baseline 23442056 22938752 84013`.

The shared-validation baseline is line 1696, **2026-09-12 12:56:31.393 UTC**:
**24,618,061 input / 24,095,104 cached input / 88,523 output**. Its frozen end
is line 1852, **2026-09-12 13:00:08.420 UTC**: **27,177,365 input /
26,620,544 cached input / 92,964 output**. Reproduce with
`--baseline 24618061 24095104 88523`. Append `--uncached-input-rate 4
--cached-input-rate 0.40 --output-rate 20` to each command.

The three exact, non-overlapping phases include issue-specific inspection,
implementation and focused tests, followed by the one complete simulator suite,
coverage gate, Xcode analysis, project/plist and coverage-script validation, final
diff review and external review-index update through their stated boundaries. No
subagents, reused tasks or hosted reviews were used. Excludes the gaps between
captured phases, the post-boundary strict-concurrency confirmation, these accounting
calculations and ledger edits, subsequent issue comments, commit/push/PR/CI/merge
work, every other session and separate service usage. The phases contain
**8,005,746 tokens** in total. Their combined exact
comparison is **$4.3977712**, rounded **$4.40** when calculated once; summing
individually rounded ledger rows adds **$4.39**. Earlier rows remain frozen. Tracked
total becomes **339,231,250 tokens / $207.41**, summing recorded rounded comparison
amounts.

## 26 September 2026 — retrospective export #104 bounded phase accounting

The user requested accurate accounting during PR #139's initial CI wait. This
row freezes the implementation/validation/initial-delivery boundary before that
accounting request; it does not claim an all-inclusive final delivery cost.

| Date | Feature or change | Commit(s) | Input tokens (cached) | Output tokens | Total tokens | API-equivalent |
| --- | --- | --- | ---: | ---: | ---: | ---: |
| 26 Sep | `codex-phase-accounting` — #104 retrospective export, historical replacement ratification and initial PR delivery — GPT-6 Sol | PR #139 implementation head `827fa76758c11ce5f737f0868a160e20e6883ba8` | 6,793,035 (6,617,088) | 29,795 | 6,822,830 | $3.95 |

Session `01a0c05f-5b5f-7571-813c-7866ea998df2`, rollout
`/Users/sertanyamaner/.codex/sessions/2026/09/20/rollout-2026-09-20T20-51-09-01a0c05f-5b5f-7571-813c-7866ea998df2.jsonl`.
The baseline is the complete token-count snapshot at line **23061**, timestamp
**2026-09-26 15:40:02.725 UTC**, immediately before the explicit release-complete
handoff into #104 at line 23065: **403,028,625 input / 395,910,144 cached input /
1,246,328 output**. The frozen end is line **23541**, timestamp
**2026-09-26 16:06:00.290 UTC**, before the accounting request/inspection:
**409,821,660 input / 402,527,232 cached input / 1,276,123 output**.
The governing turn context at line 21826 and subsequent contexts at 23110 and
23353 identify `gpt-6-sol`; this is not inferred from an earlier model preference.

Reproduce the frozen delta without reading later accounting counters:

```sh
sed -n '1,23541p' /Users/sertanyamaner/.codex/sessions/2026/09/20/rollout-2026-09-20T20-51-09-01a0c05f-5b5f-7571-813c-7866ea998df2.jsonl |
  python3 .agents/skills/codex-phase-accounting/scripts/phase_usage.py /dev/stdin \
    --baseline 403028625 395910144 1246328 \
    --uncached-input-rate 4 --cached-input-rate 0.40 --output-rate 20 --json
```

Use the ledger's **historical Sol comparison assumptions**, not a claim about
current GPT-6 pricing or actual subscription billing: 175,947 uncached input ×
$4/M + 6,617,088 cached input × $0.40/M + 29,795 output × $20/M =
**$3.9465232**, rounded **$3.95**. Cached input is a subset of input, not additional
tokens; reasoning output is already contained in output and is not added again.

Included: #104 inspection/design, the ordering-conflict investigation and user
ratification discussion, implementation, failed development diagnostics and
repairs, focused/full synthetic tests, coverage/static analysis/project validation,
UI rendering/review, documentation, final diff review, implementation commit/push,
PR creation and the initial CI-wait commands through the frozen end. No subagents,
reused tasks or hosted reviews were used. Excluded: the preceding internal-release
phase, this accounting investigation/calculation/ledger edit, subsequent ledger
commit/push, final CI/merge/cleanup/handoff, every other session and separate
tool/service charges. Missing/unmeasured usage is not estimated. These counters
do not measure productivity, quality or provider causation.

Earlier rows remain frozen. Adding this row to the prior recorded subtotal yields
**346,054,080 tracked tokens / $211.36**, summing recorded rounded comparison
amounts. This is a tracked-ledger subtotal, not complete account/session usage.


## 4 October 2026 — workout interval enrichment #80

| Date | Feature or change | Commit(s) | Input tokens (cached) | Output tokens | Total tokens | API-equivalent |
| --- | --- | --- | ---: | ---: | ---: | ---: |
| 4 Oct | Schema-6 workout/activity statistics, intervals, distance, zones and strict Drive admission — GPT-6 Astra | `WHR-20261004-80` commit trailer | 8,356,219 (8,186,112) | 42,456 | 8,398,675 | USD 12.01 |

Exact reader-agent phase from session `01a10423-e413-7cd2-9170-60633cbb7eda`, verified model
`gpt-6-astra` at every metered event. First recorded pre-edit snapshot is
line 60 at `2026-10-03T23:40:29.312Z`: input 38,141,
cached 22,528, cache-write 0,
output 58, total 38,199. End is line
632 at `2026-10-04T00:16:34.561Z`: input 8,394,360,
cached 8,208,640, cache-write 0,
output 42,514, total 8,436,874.

The exact delta covers 74 requests, largest input
153,625, with 0 requests above
272,000 input tokens. Cache-write delta is 0;
reasoning 9,117 is already included in output.
The ordinary helper rejected the inherited parent plus child session metadata.
Independent raw JSONL reconciliation verified the explicit fork IDs, all token
events after child creation, every request delta and model; the original
transcript was not altered. Private report: `/private/tmp/whr80-accounting-final.json`;
reproduction script: `/private/tmp/whr80-usage-report.py`.

This row includes reader implementation, synthetic tests, validation, review
coordination and documentation. It excludes the first recorded prompt, root
coordination (accounted only in PacePrompt), independent reviewer sessions,
this numeric insertion and subsequent delivery. Missing usage is not estimated.
Official [GPT-6 Astra pricing](https://developers.openai.com/api/docs/models/gpt-6-astra)
checked 4 October 2026: standard USD 10/M uncached input, 1/M cached input,
12.50/M cache writes and 50/M output; above 272,000 input, 2 times input/cache
and 1.5 times output. Exact comparison USD 12.009982.
This is a token-only API-equivalent comparison, not a ChatGPT subscription bill.

Full simulator validation passed 308 tests, 97.27% domain coverage and Xcode
analysis. Focused checks passed 112 tests; the native iOS-27 synthetic adapter
check also passed. Independent review found no remaining P1/P2 issues. All
79 frozen Swift/project hashes and all five shared fixture digests are unchanged.
See [the acceptance runbook](docs/archive/workout-reader-acceptance.md) for evidence and
the separately authorised signed-device, HealthKit and real Drive boundaries.

## Privacy prerequisites for internal release 19 — 4 October 2026

| Change | Measured scope | Input tokens (cached) | Cache-write input | Output tokens | Total tokens | API-equivalent |
| --- | --- | ---: | ---: | ---: | ---: | ---: |
| `WHR-PRIVACY-2026-10-04` | Bounded child implementation, policy, validation and review coordination | 3,731,874 (3,634,048) | 0 | 13,625 | 3,745,499 | $5.29 |

Exact inherited model: `gpt-6-astra`, session `01a10423-e413-7cd2-9170-60633cbb7eda`. Baseline `2026-10-04T08:19:45.477Z`: input 13,853,257, cached 13,546,752, output 51,441, total 13,904,698. Final `2026-10-04T08:30:14.590Z`: input 17,585,131, cached 17,180,800, output 65,066, total 17,650,197. Reasoning 1,353 is a subset of output.

Raw JSONL reconciliation reused the prior verified child/fork identity checks and validated each request delta against cumulative counters: 36 requests, largest input 140,803, 0 above 272,000. Official [Astra rates](https://developers.openai.com/api/docs/models/gpt-6-astra), checked 4 October 2026: USD10/M uncached input, 1/M cached, 12.50/M cache-write and 50/M output, with the documented long-context multipliers when applicable. Exact token-only API-equivalent USD 5.293558; this is not a subscription bill.

Includes the narrow backup-exclusion/policy-access implementation, whole-app privacy documentation, focused and complete simulator validation, analysis and review coordination after the captured pre-edit boundary. Excludes preceding release preparation, root coordination, independent reviewer usage, this numeric insertion, subsequent protected delivery and signing/upload work. Those exclusions are not estimated. Private reproducible evidence: `/private/tmp/whr-privacy-accounting-baseline.json`, `/private/tmp/whr-privacy-accounting-final.json`, `/private/tmp/whr-privacy-usage-report.py`.

Validation: 30 focused tests, 312 complete simulator tests, 97.26% domain coverage, Xcode analysis and unchanged 82 frozen input hashes. Independent review found no remaining P1/P2 code findings; policy wording corrections preceded the frozen gate. Public App Store questionnaire completion and supervised HealthKit/device acceptance remain separate, as recorded in the [internal-release privacy checkpoint](docs/releases/internal-release-privacy-checkpoint.md).


## Internal TestFlight build19 delivery — 4 October 2026

| Change | Measured scope | Input tokens (cached) | Cache-write input | Output tokens | Total tokens | API-equivalent |
| --- | --- | ---: | ---: | ---: | ---: | ---: |
| `WHR-INTERNAL-19-2026-10-04` | Two exact child-session release intervals, excluding the separately recorded privacy implementation | 33,627,406 (33,038,336) | 0 | 55,614 | 33,683,020 | $41.71 |

Exact inherited model: `gpt-6-astra`, session `01a10423-e413-7cd2-9170-60633cbb7eda`. The intervals below deliberately omit the already-recorded `WHR-PRIVACY-2026-10-04` phase; no tokens are counted twice. Reasoning 16,195 is a subset of output.

| Interval | Start UTC | End UTC | Input counters | Cached counters | Output counters | Total counters |
| --- | --- | --- | ---: | ---: | ---: | ---: |
| 1 | 2026-10-04T08:07:12.289Z | 2026-10-04T08:19:45.477Z | 8,549,099 → 13,853,257 | 8,362,112 → 13,546,752 | 42,716 → 51,441 | 8,591,815 → 13,904,698 |
| 2 | 2026-10-04T08:30:14.590Z | 2026-10-04T09:35:58.401Z | 17,585,131 → 45,908,379 | 17,180,800 → 45,034,496 | 65,066 → 111,955 | 17,650,197 → 46,020,334 |

Raw JSONL reconciliation verified the child/fork identities, inherited metadata, every event's model and request/cumulative deltas without altering the transcript. The two intervals contain 238 requests; largest input 217,327, none above272,000. Official [Astra rates](https://developers.openai.com/api/docs/models/gpt-6-astra), checked4October2026: USD10/M uncached input,1/M cached,12.50/M cache-write,50/M output; documented long-context multipliers apply when triggered. This is a token-only API-equivalent comparison, not a subscription bill.

Includes preceding release preparation, archive-path investigation, post-privacy protected delivery and CI failure investigation/retry, signing/export/upload, App Store Connect policy/test-note/audience checks, receipt preparation and this child's PacePrompt24 UI support. Excludes parent and independent reviewer usage, the separately ledgered privacy implementation, this final numeric insertion and subsequent receipt-PR review corrections, delivery, private retention and handoff. Missing usage is not estimated. Exact interval reports and reconciliation script are retained privately with the release evidence.

Result: build0.1.1(19) Testing for the existing internal group; one upload, no audience expansion. Actual uploaded and local-export IPA hashes, the earlier build17 artifact caveat, failed first PR CI attempt, successful exact-main checks and physical acceptance limits are recorded in the [delivery receipt](docs/releases/internal-testflight-build19.md).


## HealthKit numeric metadata compatibility — 4 October 2026

| Change | Measured scope | Input tokens (cached) | Cache-write input | Output tokens | Total tokens | API-equivalent |
| --- | --- | ---: | ---: | ---: | ---: | ---: |
| `WHR-NUMERIC-METADATA-2026-10-04` | Exact child implementation, synthetic validation, documentation and review-coordination phase | 3,628,896 (3,577,728) | 0 | 10,868 | 3,639,764 | $4.63 |

Exact model: `gpt-6-astra`, child session `01a10423-e413-7cd2-9170-60633cbb7eda`. Baseline `2026-10-04T14:55:17.923Z`: input 55,466,130, cached 54,534,528, output 128,903, total 55,595,033. Final `2026-10-04T15:04:40.701Z`: input 59,095,026, cached 58,112,256, output 139,771, total 59,234,797. Reasoning 3,893 is a subset of output.

Raw JSONL reconciliation verified the child/fork metadata, each event's model and exact request/cumulative deltas: 22 requests, maximum input 177,414, 0 above272,000. Official [Astra rates](https://developers.openai.com/api/docs/models/gpt-6-astra), checked4October2026: USD10/M uncached input,1/M cached,12.50/M cache-write,50/M output; documented long-context multipliers apply when triggered. Exact token-only API-equivalent USD4.632808; this is not a subscription bill.

Includes the adapter repair, synthetic native archive/fixture/boundary tests, acceptance documentation, focused and full validation, parent-review coordination and initial build-number preflight after the baseline. Excludes the preceding live-export investigation, parent and independent agent usage, this numeric insertion, subsequent protected delivery and signing/upload. Excluded usage is not estimated. Private evidence: `/private/tmp/whr-numeric-metadata-accounting-baseline.json`, `/private/tmp/whr-numeric-accounting-final.json` and `/private/tmp/whr-numeric-usage-report.py`.

Validation:27 focused tests,316 complete simulator tests,97.26% domain coverage, static analysis passed and288 frozen tracked source/project/policy/acceptance hashes unchanged. Parent independently reviewed the three implementation/test/documentation inputs before the full gate; no blocking findings. Native secure-archive tests reproduce the representation-sensitive reader defect, but do not prove the raw type of the live Health record. Same-workout re-export remains required under the [acceptance procedure](docs/archive/workout-reader-acceptance.md#numeric-metadata-compatibility).

## Native distance investigation and accepted-distance repair — 4 October 2026

| Change | Measured scope | Input tokens (cached) | Cache-write input | Output tokens | Total tokens | API-equivalent |
| --- | --- | ---: | ---: | ---: | ---: | ---: |
| `WHR-ACCEPTED-DISTANCE-2026-10-04` (preceding phase) | Protected numeric-repair delivery, superseded build20 preparation and joined native investigation before the new repair baseline | 41,161,692 (40,761,728) | 0 | 102,298 | 41,263,990 | $49.88 |
| `WHR-ACCEPTED-DISTANCE-2026-10-04` (implementation) | Versioned repair, synthetic native acceptance, durable harness, documentation and gates | 29,429,980 (29,069,568) | 0 | 94,020 | 29,524,000 | $37.37 |

The preceding phase is exact child-session usage from `2026-10-04T15:04:40.701Z` (input 59,095,026, cached 58,112,256, output 139,771, total 59,234,797) to `2026-10-04T19:04:01.816Z` (input 100,256,718, cached 98,873,984, output 242,069, total 100,498,787). Reasoning 35,421 is a subset of output. Raw request/cumulative reconciliation: 299 requests, maximum input 209,387, no request above 272,000; exact token-only API-equivalent USD 49.876268. This phase includes retained build20 signing/export verification but **zero uploads**, the synthetic native query/serialization harness, measured numeric-storage compatibility and diagnosis of pause-spanning native distance loss. The superseded signed candidate remains private and unuploaded.

The implementation phase begins exactly at that endpoint, so the two rows do not overlap. It includes the versioned domain/adapter/export repair, scoped query behaviour, synthetic fixtures and contract tests, privacy/acceptance documentation, focused/full/analysis gates, actual synthetic native legacy recovery and v3 round trips, durable test-only harness and independent-review coordination. Parent, producer and independent reviewer sessions are excluded rather than estimated; final numeric insertion and subsequent protected delivery/release are outside the implementation endpoint.

Both phases use exact `gpt-6-astra` child session `01a10423-e413-7cd2-9170-60633cbb7eda`. The structured helper's historical fork-metadata limitation is handled by raw JSONL reconciliation of the child/fork identity, timestamps, per-event model and exact cumulative/request deltas; the original transcript is unchanged. Official [Astra rates](https://developers.openai.com/api/docs/models/gpt-6-astra), checked 4 October 2026: USD 10/M uncached input, 1/M cached, 12.50/M cache-write, 50/M output; requests above 272,000 use the documented input 2×/output 1.5× multipliers. Reasoning is already included in output. These are API-equivalent comparisons, not subscription bills.

Private accounting evidence: `/private/tmp/whr-build20-native-investigation-accounting.json`, `/private/tmp/whr-aggregate-distance-accounting-baseline.json` and `/private/tmp/whr-distance-phase-usage.py`. Native archives and simulator diagnostics remain private. Published code/fixtures contain only synthetic declared values; no personal Health record, signing credential or OAuth identity is committed.

Validation for the repair: 134 focused and 334 complete simulator tests passed; domain coverage 96.93% exceeded 95%; static analysis passed on 83 unchanged application/test/project/policy inputs. The separately generated native harness passed 13 cases through both actual selected-day phone queries and archive projections,728 independent fields per transport,26 canonical payloads and 13 exact direct/archive pairs. Eight naturally timed sample attempts were retained; no isolated final-only overlap was observed, and that limitation is explicit. Source-bound collection rejects stale outputs, changed source and zero-test results. Prior terminated/zero-test attempts remain retained and excluded, not relabelled as successful gates. Independent source and durable-harness review reported no remaining P1/P2 findings.

Implementation endpoint `2026-10-04T20:28:10.496Z`: input 129,686,698, cached 127,943,552, output 336,089, total 130,022,787; reasoning delta 32,720 is within output. Reconciled 209 requests, largest input 204,410, 0 above 272,000. Exact token-only API-equivalent USD 37.374688. Evidence: `/private/tmp/whr-accepted-distance-accounting-final.json`. The endpoint immediately precedes this final numeric insertion and commit.

## Preserve shipped build21 beside the workout reader — 4 October 2026

Change `WHR-BUILD21-COMPATIBILITY-2026-10-04` covers an isolated import of already distributed nutrition source, not new nutrition features or unpublished owner changes. The source-delivery/preflight phase and integration phase are contiguous exact child-session measurements; final counters are inserted immediately before committing. Parent, producer and independent reviewer usage are excluded, not estimated.

The first phase includes the preceding reader ledger insertion/commit, protected PR185 delivery, read-only App Store Connect discovery of build21, and frozen-source overlap preparation. The second begins before worktree creation/import and includes the architecture/provenance note, exact frozen-source import, combined privacy text, narrow boundary-check repair, offline tests, generated native consumer execution, full simulator/coverage/static-analysis gates, independent-review coordination and this documentation. It excludes subsequent protected integration delivery and signing/upload. Neither phase uploaded an app.

Model: `gpt-6-astra`, child session `01a10423-e413-7cd2-9170-60633cbb7eda`. Exact raw JSONL reconciliation verifies child/fork identity, per-event model and cumulative/request deltas; reasoning is a subset of output. Official rates checked 4 October 2026 remain USD 10/M uncached input, 1/M cached, 12.50/M cache-write and 50/M output, with documented long-context multipliers where triggered. Figures are API-equivalent comparisons, not subscription charges.

Validation: all 340 release-snapshot files verified; all 303 baseline app/test/project/package/config paths retained; 59 executable/package/test/resource/tool imports hash-identical. Only two prose changes and one boundary-check script deviation are declared. Offline food tests:689 passed,6 opt-in skips,0 failures. Boundary gate: normal pass,8 negative controls rejected,normal pass. Combined app:336 passed,1 explicit interactive skip,0 failures;96.93% domain coverage;analysis succeeded. Integrated native harness:13 cases,728 independent fields per transport,13 equal direct/archive pairs,2 named test methods passed,986 retained hashes verified. No personal Health access, provider calls or new Health writes. Initial sandbox/old-guard failures are retained and excluded from passing evidence.

Private evidence includes `/private/tmp/whr-accepted-source-delivery-accounting.json`, `/private/tmp/whr-build21-integration-accounting-baseline.json`, `/private/tmp/whr-build21-integrated-native-frozen`, and the `/private/tmp/whr-build21-integration-*` gate reports. The published [integration note](docs/releases/build21-reader-compatibility.md) describes source provenance and remaining device/release boundaries.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Source delivery and preflight | 4,686,784 (4,575,616) | 0 | 8,178 | 4,694,962 | $6.10 |
| Frozen build21 integration | 6,314,376 (6,246,784) | 0 | 15,362 | 6,329,738 | $7.69 |

Source delivery/preflight: `2026-10-04T20:28:10.496Z` → `2026-10-04T20:38:45.643Z`. Baseline input 129,686,698, cached 127,943,552, output 336,089, total 130,022,787; endpoint input 134,373,482, cached 132,519,168, output 344,267, total 134,717,749. 41 reconciled requests, maximum input 196,552, 0 above 272,000. Reasoning delta 1,545 is already in output. Exact API-equivalent USD 6.096196.

Integration: `2026-10-04T20:38:45.643Z` → `2026-10-04T20:51:18.447Z`. Baseline input 134,373,482, cached 132,519,168, output 344,267, total 134,717,749; endpoint input 140,687,858, cached 138,765,952, output 359,629, total 141,047,487. 51 reconciled requests, maximum input 143,257, 0 above 272,000. Reasoning delta 2,372 is already in output. Exact API-equivalent USD 7.690804.

The final endpoint precedes only this numeric insertion and commit. Those actions and subsequent delivery start the next measured phase; they are not counted twice.


## WHR-INTERNAL-22-2026-10-04 — compatible reader release

This bounded `gpt-6-astra` child-session phase starts at the preceding integration endpoint and includes final integration commit/rebase, protected PR187 delivery and CI observation, final-source privacy and Apple inventory verification, signed archive/local export, independent-review coordination, one internal-only upload and actual uploaded-package verification, Testing/group/notes readback, durable private retention, and the build22 receipt. Root coordination, producer work, independent reviewer tokens and future receipt-PR delivery are excluded. Exact raw JSONL request/cumulative reconciliation preserves the child/fork identity; no counters are inferred.

Pricing checked 4 October 2026: [official model rates](https://developers.openai.com/api/docs/models/gpt-6-astra), USD10/M uncached input,1/M cached input,12.50/M cache-write input,50/M output; above272,000 input,2× input and1.5× output rates apply per request. Reasoning is a subset of output. This is an API-equivalent comparison, not a ChatGPT subscription charge.

Private evidence: `whr-build22-delivery-accounting-final.json`; signed source and release evidence are described in [the build22 receipt](docs/releases/internal-testflight-build22.md).

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Protected compatible-reader delivery and build22 | 26,939,117 (26,691,584) | 0 | 38,733 | 26,977,850 | $31.10 |

Boundary: `2026-10-04T20:51:18.447Z` → `2026-10-04T21:59:41.693Z`. Baseline: input 140,687,858, cached 138,765,952, output 359,629, total 141,047,487. Endpoint: input 167,626,975, cached 165,457,536, output 398,362, total 168,025,337. 172 reconciled requests; maximum input 211,671; 0 long-context threshold crossings. Reasoning delta 13,109 is already included in output. Exact API-equivalent USD 31.103564.

The final endpoint precedes only numeric insertion, final review and commit; those and subsequent receipt delivery are outside this measured row.

## WHR-INTERNAL-23-2026-10-04 — current-main exporter release

Two contiguous bounded `gpt-6-astra` child-session phases are recorded here. The first covers the previous build22 ledger's numeric insertion/review/commit, receipt PR188 delivery/rebase, durable evidence supplements, bounded CI checks and initial read-only triage of the user's new exporter-build request. The second starts at the explicit new-release baseline and covers isolated protected508 source preparation, incremental independent-review coordination, current-source software/native gates, fresh Apple inventory/privacy checks, archive/local export, one internal-only upload, package verification, Testing readback, durable retention and this receipt. Root/producer/independent-reviewer tokens are excluded; subsequent receipt-PR delivery is outside the final endpoint.

Exact raw JSONL reconciliation verifies the child/fork identity, per-request model and cumulative deltas. Pricing checked4October2026: [official rates](https://developers.openai.com/api/docs/models/gpt-6-astra), USD10/M uncached input,1/M cached input,12.50/M cache-write,50/M output; per-request input above272,000 uses2× input and1.5× output. Reasoning remains a subset of output. API-equivalent estimates are comparisons, not ChatGPT subscription charges. Private reports retain exact endpoints and arithmetic.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Build22 receipt delivery and next-request triage | 3,900,529 (3,877,504) | 0 | 5,527 | 3,906,056 | $4.38 |
| Current-main build23 release | 19,088,075 (18,797,824) | 0 | 22,674 | 19,110,749 | $22.83 |

Build22 receipt delivery and next-request triage: `2026-10-04T21:59:41.693Z` → `2026-10-04T22:09:45.876Z`. Baseline: input 167,626,975, cached 165,457,536, output 398,362, total 168,025,337. Endpoint: input 171,527,504, cached 169,335,040, output 403,889, total 171,931,393. 37 reconciled requests; maximum input 112,424; 0 long-context crossings. Reasoning delta 633 is included in output. Exact API-equivalent USD 4.384104.

Current-main build23 release: `2026-10-04T22:09:45.876Z` → `2026-10-04T22:31:32.442Z`. Baseline: input 171,527,504, cached 169,335,040, output 403,889, total 171,931,393. Endpoint: input 190,615,579, cached 188,132,864, output 426,563, total 191,042,142. 123 reconciled requests; maximum input 204,268; 0 long-context crossings. Reasoning delta 4,264 is included in output. Exact API-equivalent USD 22.834034.

The final endpoint precedes only numeric insertion, final accounting review and commit. Those actions and later receipt delivery are outside these rows. Private reports: `whr-build22-receipt-delivery-accounting-end.json` and `whr-build23-delivery-accounting-final.json`.

## WHR-190-1: individual workout heart-rate readings

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Issue 190 implementation and synthetic validation | Unmeasured | Unmeasured | Unmeasured | Unmeasured | Not calculated |

An exact bounded usage baseline was not captured for this implementation phase; this row makes no token or cost estimate. The work includes implementation, schema/privacy documentation, regression tests, native synthetic-store validation and source review. No subscription charge or productivity inference is asserted.

## UX-REVAMP-V1-2026-10-11: Claude Code planning and rules

First Claude Code rows in this ledger. One top-level `claude-opus-5-5` session (session `7521cbba-58e0-451b-ad06-633ab6b5a737`) covers four contiguous phases bounded by the user's own messages: orientation and the UX revamp wireframes; GitHub issue restructuring (#193 to #200, six superseded issues closed) and the wireframe-source PR; the UX revamp spec plus the agent-rules, named-agent and docs-index revamp (#201, #202); and the Codex review responses, branch update and merges. No subagents ran in these phases. Codex's independent reviews of #201 and #202 ran in Codex and are not included. This accounting, the CI documentation-only gate (#203) and later work start the next phase and are outside these rows.

Measured with `agent-phase-accounting` from the session JSONL: assistant usage is de-duplicated by message ID (streaming writes one record per content block) and windowed by timestamp. Input is total input: uncached plus cache reads plus cache writes; "cached" is cache reads. Every cache write in the session used the 1-hour cache; every request ran at standard speed with global inference, and no paid server tools were called.

Pricing checked 11 October 2026: [official model rates](https://platform.claude.com/docs/en/about-claude/pricing), `claude-opus-5-5` USD 4/M base input, 8/M 1-hour cache write, 0.20/M cache read, 20/M output. The full 1M context is billed at standard rates. The work ran under a Claude subscription; these are API-equivalent comparisons, not charges.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Orientation and UX revamp wireframes | 7,857,459 (7,673,782) | 183,583 | 66,504 | 7,923,963 | $4.33 |
| Issue restructuring and wireframe-source PR | 4,040,509 (4,013,022) | 27,455 | 16,619 | 4,057,128 | $1.35 |
| UX revamp spec and agent-rules revamp (#201, #202) | 10,732,286 (10,652,512) | 79,704 | 46,558 | 10,778,844 | $3.70 |
| Codex review fixes, branch update and merges | 15,637,764 (15,589,835) | 47,845 | 29,033 | 15,666,797 | $4.08 |
| **Session subtotal** | **38,268,018 (37,929,151)** | **338,587** | **158,714** | **38,426,732** | **$13.47** |

Orientation and wireframes: `2026-10-11T07:19:03.979Z` → `2026-10-11T07:40:00.669Z`. 47 requests; maximum input 232,422. Exact API-equivalent USD 4.3338764.

Issue restructuring and wireframe-source PR: `2026-10-11T07:40:00.669Z` → `2026-10-11T07:45:54.360Z`. 16 requests; maximum input 261,084. Exact API-equivalent USD 1.3547524.

Spec and agent-rules revamp: `2026-10-11T07:45:54.360Z` → `2026-10-11T08:00:24.611Z`. 35 requests; maximum input 341,832. Exact API-equivalent USD 3.6995744.

Review fixes and merges: `2026-10-11T08:00:24.611Z` → `2026-10-11T08:55:01.358Z`. 42 requests; maximum input 394,126. Exact API-equivalent USD 4.081723.

The four rows sum exactly to a single whole-window measurement over `2026-10-11T07:19:03.979Z` → `2026-10-11T08:55:01.358Z` (38,426,732 tokens, USD 13.4699262). Token totals are not evidence of productivity, quality or provider efficiency, and these rows are not comparable to the Codex rows above without accounting for the different scope and rates.

## WHR-194-2026-10-11: Claude Code CI gate and phase 1 navigation shell

Same `claude-opus-5-5` session as the previous section, continuing from its final boundary. Two contiguous phases bounded by user messages: accounting plus the documentation-only CI gate (#203, #204) up to the user's message saying they were stepping away, then phase 1 (#194) through to this ledger edit. Phase 1 includes four subagents launched from this session (`phase1-implementer`, `architecture-gate`, `invariant-reviewer`, `journey-qa`), all on `claude-opus-5-5`; their transcripts are under the session's `subagents/` folder and are included. Codex's independent review of #203 ran in Codex and is excluded. This ledger edit, PR delivery and merge are outside the rows.

Pricing checked 11 October 2026: [official model rates](https://platform.claude.com/docs/en/about-claude/pricing), `claude-opus-5-5` USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output; full 1M context at standard rates. Every request ran at standard speed with global inference and no paid server tools. API-equivalent comparisons under a Claude subscription, not charges.

Measurement correction: subagents mostly write the 5-minute cache while the main session writes the 1-hour cache. `phase_usage.py` previously priced all cache writes at one rate, which would have overstated phase 1 as USD 13.35. It now splits writes by duration and refuses to price 5-minute writes without a 5-minute rate. The previous section's rows had no 5-minute writes and are unchanged.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Accounting and documentation-only CI gate (#203, #204) | 21,424,080 (21,324,251) | 99,737 | 40,957 | 21,465,037 | $5.88 |
| Phase 1 navigation shell and Settings (#194), with subagents | 30,143,626 (29,350,929) | 792,351 | 57,094 | 30,200,720 | $11.12 |

Accounting and CI gate: `2026-10-11T08:55:01.358Z` → `2026-10-11T09:42:01.694Z`. 46 requests; maximum input 497,790; all cache writes 1-hour. Exact API-equivalent USD 5.8822542.

Phase 1: `2026-10-11T09:42:01.694Z` → `2026-10-11T10:15:51.739Z`. 169 requests (20 main session, 149 subagents: implementer 87, architecture gate 18, invariant review 20, journey QA 24); maximum input 548,635. Cache writes: 742,693 5-minute, 49,658 1-hour. Exact API-equivalent USD 11.1241788.

Token totals are not evidence of productivity, quality or provider efficiency.

## WHR-195-2026-10-11: Claude Code phase 2 Confirm food

Same `claude-opus-5-5` session, continuing from the phase 1 endpoint. One phase covering the #205 merge, an unsuccessful simulator-control attempt, the confirmation v5 contract and phase gate, the owner's approval, implementation, the review fixes and the rendered Confirm states, up to this ledger edit. Includes five subagents on `claude-opus-5-5` (contract and implementation agent, architecture gate, invariant review, two journey-QA runs counted as one transcript each). This ledger edit, PR delivery and merge are outside the row.

Pricing as in the previous section (checked 11 October 2026): USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output; standard speed, global inference, no paid server tools. API-equivalent comparison under a Claude subscription, not a charge.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Phase 2 Confirm food (#195), with subagents | 92,429,236 (90,496,429) | 1,932,157 | 87,482 | 92,516,718 | $29.71 |

Boundary: `2026-10-11T10:15:51.739Z` → `2026-10-11T12:16:08.483Z`. 317 requests (31 main session, 286 subagents); maximum input 617,196. Cache writes: 1,867,104 5-minute, 65,053 1-hour. Exact API-equivalent USD 29.7074698.

Token totals are not evidence of productivity, quality or provider efficiency.

## WHR-196-2026-10-11: Claude Code phase 3 search and web lookup

Same `claude-opus-5-5` session, continuing from the phase 2 endpoint. The first row covers the main session (including the phase 2 tap-through and footer fix after its ledger edit, the review manifest v2 contract, its approval, implementation, review fixes and the overnight orchestration) plus four phase 3 subagents (implementation, invariant review, journey QA, review-fix agent). The second row covers seven subagents drafting the phase 5, 6 and 7 contracts and plans (#198, #199, #200) and their gate reviews; it is separated because that work belongs to later phases. This ledger edit, PR delivery and merge are outside both rows.

Pricing as in the previous section (checked 11 October 2026): USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output; standard speed, global inference, no paid server tools. API-equivalent comparison under a Claude subscription, not a charge.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Phase 3 search and web lookup (#196), with subagents | 197,883,798 (195,727,003) | 2,155,775 | 141,338 | 198,025,136 | $53.93 |
| Contract and plan drafting for phases 5 to 7 (#198, #199, #200), subagents only | 13,717,120 (13,038,177) | 678,611 | 44,605 | 13,761,725 | $6.89 |

Boundary: `2026-10-11T12:16:08.483Z` → `2026-10-11T15:29:00Z`. Phase 3: 492 requests (139 main session, 353 subagents); maximum input 964,357; cache writes 1,765,772 5-minute, 390,003 1-hour; exact USD 53.9251246. Drafting: 162 requests; maximum input 164,120; cache writes 678,611 5-minute, 0 1-hour; exact USD 6.8941184. The main session's high maximum input reflects a long-running orchestration context before compaction.

Token totals are not evidence of productivity, quality or provider efficiency.

## WHR-197-2026-10-11: Claude Code phase 4 Food Log and saved entry

Same `claude-opus-5-5` session, continuing from the phase 3 endpoint. The row covers the main session (orchestration of phases 4 and 7, the phase 3 delivery after its ledger edit, handovers and the phase 7 plan PR) plus four phase 4 subagents (plan, implementation and fix agent; architecture gate; invariant review; journey QA with two retests). The main session is attributed here rather than split, because its turns interleave both phases; phase 7's own subagents are recorded with that phase. This ledger edit, PR delivery and merge are outside the row.

Pricing as in the previous section (checked 11 October 2026): USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output; standard speed, global inference, no paid server tools. API-equivalent comparison under a Claude subscription, not a charge.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Phase 4 Food Log and saved entry (#197), with subagents and shared orchestration | 123,231,570 (120,453,920) | 2,776,522 | 177,264 | 123,408,834 | $41.86 |

Boundary: `2026-10-11T15:29:00Z` → `2026-10-11T17:23:44Z`. 525 requests (75 main session, 450 subagents); maximum input 525,235. Cache writes: 2,664,005 5-minute, 112,517 1-hour. Exact API-equivalent USD 41.860737.

Token totals are not evidence of productivity, quality or provider efficiency.

## WHR-200-2026-10-11: Claude Code phase 7 Health and Export

Same `claude-opus-5-5` session. The row covers the phase 7 subagents only: the plan agent's work after the drafting window, implementation and fix agent, invariant review (with a re-review of the fixes) and journey QA. The main session's orchestration in the same window is recorded with phase 4 (WHR-197-2026-10-11) because its turns interleave both phases. The plan's earlier drafting and gate review are in WHR-196-2026-10-11. This ledger edit, PR delivery and merge are outside the row.

Pricing as in the previous section (checked 11 October 2026): USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output; standard speed, global inference, no paid server tools. API-equivalent comparison under a Claude subscription, not a charge.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Phase 7 Health and Export (#200), subagents only | 50,517,063 (49,247,139) | 1,269,292 | 26,302 | 50,543,365 | $16.72 |

Boundary: `2026-10-11T15:29:00Z` → `2026-10-11T17:30:41Z`. 303 requests; maximum input 321,857. Cache writes: 1,269,292 5-minute, 0 1-hour. Exact API-equivalent USD 16.7244558.

Token totals are not evidence of productivity, quality or provider efficiency.

## WHR-198-2026-10-12: Claude Code phase 5 favourites, quick add and plain water

Same `claude-opus-5-5` session. The row covers the main session (owner decisions on the phase 5 and 6 contracts, release notes, the phase 7 merge-from-main and delivery, phase 5 orchestration and the phase 6 rebase hand-off) plus three phase 5 subagents (implementation and fix agent, invariant review, journey QA with one retest). The phase 6 subagent is excluded and recorded with that phase. This ledger edit, PR delivery and merge are outside the row.

Pricing as in the previous section (checked 11 October 2026): USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output; standard speed, global inference, no paid server tools. API-equivalent comparison under a Claude subscription, not a charge.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Phase 5 favourites, quick add and plain water (#198), with subagents and shared orchestration | 119,502,461 (116,698,531) | 2,803,066 | 92,762 | 119,595,223 | $39.35 |

Boundary: `2026-10-12T00:09:07Z` → `2026-10-12T01:45:29Z`. 420 requests (34 main session, 386 subagents); maximum input 576,636. Cache writes: 2,756,847 5-minute, 46,219 1-hour. Exact API-equivalent USD 39.3523892.

Token totals are not evidence of productivity, quality or provider efficiency.

## WHR-199-2026-10-12: Claude Code phase 6 Home with today so far

Same `claude-opus-5-5` session. The row covers the main session after the phase 5 row's end (phase 5 delivery, phase 6 orchestration) plus three phase 6 subagents (rebase, implementation and fix agent; invariant review with a re-review; journey QA). The phase 6 subagent started before the phase 5 row ended but was excluded from it, so nothing is counted twice. This ledger edit, PR delivery and merge are outside the row.

Pricing as in the previous section (checked 11 October 2026): USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output; standard speed, global inference, no paid server tools. API-equivalent comparison under a Claude subscription, not a charge.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Phase 6 Home with today so far (#199), with subagents and shared orchestration | 53,989,819 (52,422,482) | 1,566,713 | 54,252 | 54,044,071 | $19.51 |

Boundary: subagents `2026-10-12T01:40:03Z`, main session `2026-10-12T01:45:29Z`, both to `2026-10-12T02:50:10Z`. 305 requests (19 main session, 286 subagents); maximum input 352,757. Cache writes: 1,531,947 5-minute, 34,766 1-hour. Exact API-equivalent USD 19.5098954.

Token totals are not evidence of productivity, quality or provider efficiency.

## WHR-216-2026-10-16: Claude Code Health section groups

One `claude-opus-5-5` implementation subagent (branch `feat/216-health-section-groups`, contract `docs/health-report-section-groups-v1.md`). No phase boundary was captured when the work started, so no token count or API-equivalent is estimated.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Health section groups (#216), implementation subagent | Unmeasured | Unmeasured | Unmeasured | Unmeasured | Unmeasured |

Token totals are not evidence of productivity, quality or provider efficiency.

## WHR-215-2026-10-16: Claude Code steps trend versus the previous period

One `claude-opus-5-5` implementation subagent in session `7521cbba-58e0-451b-ad06-633ab6b5a737`. No usage boundary was captured when the phase started, so this row makes no token or cost estimate. The orchestrator may replace it with a measured row from the transcript.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Steps trend vs previous period (#215), implementation subagent | Unmeasured | Unmeasured | Unmeasured | Unmeasured | Not calculated |

Token totals are not evidence of productivity, quality or provider efficiency.

## WHR-214-2026-10-16: Claude Code Health food and water

One `claude-opus-5-5` implementation subagent (branch `feat/214-health-food-and-water`, contract `docs/health-food-and-water-v1.md`). No phase boundary was captured when the work started, so no token count or API-equivalent is estimated.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Health food and water (#214), implementation subagent | Unmeasured | Unmeasured | Unmeasured | Unmeasured | Unmeasured |

Token totals are not evidence of productivity, quality or provider efficiency.

## WHR-255-2026-10-17: Claude Code nutrition-label capture evaluation phase 1

One `claude-opus-5-5` implementation subagent (branch `feat/255-label-eval-phase-1`, plan `docs/nutrition-label-capture-evaluation-v1.md`), transcript `subagents/agent-adb85f81110e00f4d.jsonl` in session `7521cbba-58e0-451b-ad06-633ab6b5a737`. Covers the Inspect AI harness, the approved Open Food Facts Taiwan and FDA 188 downloads, muesli ingest, the Swift parser, the development dataset, the route A development run and the first-pass Taiwan ground truth, up to this ledger edit. No subagents were launched by this agent; the orchestrator's own usage is outside the row. This ledger edit, gates, commit and PR delivery are outside the row.

Pricing as in the previous sections (checked 11 October 2026): USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output. API-equivalent comparison under a Claude subscription, not a charge.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Label capture evaluation phase 1 (#255), implementation subagent | 24,279,351 (23,183,256) | 1,095,891 | 99,257 | 24,378,608 | $12.10 |

Boundary: `2026-10-16T17:25:56Z` → `2026-10-16T18:29:51Z` (`phase_usage.py --format claude --since … --until …`). Cache writes: 1,095,891 5-minute, 0 1-hour. Exact API-equivalent USD 12.1020622.

Token totals are not evidence of productivity, quality or provider efficiency.

## WHR-255-2026-10-17b: Claude Code label capture evaluation phase 1, follow-ups

Same `claude-opus-5-5` implementation subagent and transcript as the previous row, at the same pricing (checked 11 October 2026). The first row runs from the previous row's end to the end of the `c85d9ff` work: Inspect switch-over checks, the gates, the PR, the pyright and ruff pass, and the handover. The second row covers the invariant-review fixes and owner decisions A and B (refill downloads, contract, parser, route C guards, template cases, route A rerun), up to this ledger edit. This ledger edit, the final gates, the commit and the push are outside both rows. No subagents.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Phase 1 delivery, gates and pyright / ruff (#255) | 31,764,024 (29,599,618) | 2,164,248 | 5,374 | 31,769,398 | $16.85 |
| Phase 1 review fixes and owner decisions A and B (#255) | 33,726,008 (33,180,377) | 545,495 | 17,100 | 33,743,108 | $9.71 |

Boundaries: `2026-10-16T18:29:51Z` → `2026-10-16T19:50:47Z` (exact USD 16.8492756) and `2026-10-17T00:12:02Z` → `2026-10-17T00:24:17Z` (exact USD 9.7060944). All cache writes were 5-minute writes. Long waits for gates fall inside the first window and add no tokens.

Token totals are not evidence of productivity, quality or provider efficiency.

## WHR-255-2026-10-17c: Claude Code label capture evaluation phase 2

One `claude-opus-5-5` implementation subagent (branch `feat/255-label-eval-phase-2`), transcript `subagents/agent-ab52cafec8975bb17.jsonl` in session `7521cbba-58e0-451b-ad06-633ab6b5a737`. Covers route B (Vision CLI, serialiser, Inspect solver, development runs and tuning), the phase 1 review safeguards, the persistent spend ledger, the model slug rule, the untouched Taiwan truth drafting and its review sheet, the contract, plan and results documents and the gates, up to this ledger edit. No subagents were launched by this agent; the orchestrator's usage is outside the row. This ledger edit, the commit, the push and the PR are outside the row. The drafting's OpenRouter spend (USD 0.14616675 reported `usage.cost`, Qwen 3.5) is a separate actual charge, not part of this comparison.

Pricing as in the previous sections (checked 11 October 2026): USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output. API-equivalent comparison under a Claude subscription, not a charge.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Label capture evaluation phase 2 (#255), implementation subagent | 44,361,770 (44,018,431) | 343,009 | 55,209 | 44,416,979 | $11.62 |

Boundary: `2026-10-17T00:43:54Z` → `2026-10-17T01:40:15Z` (`phase_usage.py --format claude --since … --until …`). Cache writes: 343,009 5-minute, 0 1-hour. Exact API-equivalent USD 11.6242312.

Token totals are not evidence of productivity, quality or provider efficiency.

## WHR-255-2026-10-17d: Claude Code label capture evaluation phase 2, review fixes

Same `claude-opus-5-5` implementation subagent and transcript as WHR-255-2026-10-17c, at the same pricing (checked 11 October 2026). Runs from that row's end and so includes its ledger edit, the first commit, the push and the draft PR, then the invariant-review fixes (structural route B declines, parser attachment rule, required spend ledger with file locking, drafting mapper and runner hardening, offline draft regeneration, route B rerun) and the gates, up to this ledger edit. This ledger edit, the commit and the push are outside the row. No subagents. No OpenRouter call was made in this window.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Phase 2 delivery and review fixes (#255) | 32,298,994 (31,783,527) | 515,323 | 1,767 | 32,300,761 | $8.97 |

Boundary: `2026-10-17T01:40:15Z` → `2026-10-17T02:04:12Z`. Cache writes: 515,323 5-minute, 0 1-hour. Exact API-equivalent USD 8.9692364.

Token totals are not evidence of productivity, quality or provider efficiency.

## WHR-255-2026-10-17e: Claude Code label capture evaluation phase 2, second review fixes

Same `claude-opus-5-5` implementation subagent and transcript as the previous rows, at the same pricing (checked 11 October 2026). Runs from the WHR-255-2026-10-17d end, so it includes that row's ledger edit, commit, push and PR edit, then the second invariant-review fixes (parser v2 attachment rule and ready count, route C runner and header checks, review-sheet merge key, unknown-cost refusal, route A and B reruns, offline sheet regeneration) and the gates, up to this ledger edit. This ledger edit, the commit and the push are outside the row. No subagents and no OpenRouter call.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Phase 2 second review fixes (#255) | 27,001,743 (26,440,999) | 560,640 | 2,665 | 27,004,408 | $8.15 |

Boundary: `2026-10-17T02:04:12Z` → `2026-10-17T02:24:33Z`. Cache writes: 560,640 5-minute, 0 1-hour. Exact API-equivalent USD 8.1451158.

Token totals are not evidence of productivity, quality or provider efficiency.

## WHR-255-2026-10-17f: Claude Code label capture evaluation phase 3

One `claude-opus-5-5` implementation subagent (branch `feat/255-label-eval-phase-3`), transcript `subagents/agent-acc5861cbb67b22f7.jsonl` in session `7521cbba-58e0-451b-ad06-633ab6b5a737`. Covers the owner's round-1 answers merged into the review sheet, the owner-verified untouched truth, the refills and round-2 drafting, the muesli consent and its route A and B runs, the route C mapping, runner, catalogue gate and qualification, the held partial Luna run, the contract, plan and results documents and the gates, up to this ledger edit. No start boundary was captured, but the transcript holds only this phase, so the row is the whole transcript. No subagents were launched; the orchestrator's usage is outside the row. This ledger edit, the commit, the push and the PR are outside the row. The OpenRouter spend in this phase (USD 0.0651708 for Qwen drafting and USD 0.0345623 for route C, reported `usage.cost`) is a separate actual charge, not part of this comparison.

Pricing as in the previous sections (checked 11 October 2026): USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output. API-equivalent comparison under a Claude subscription, not a charge.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Label capture evaluation phase 3 (#255), implementation subagent | 46,707,030 (46,301,266) | 405,432 | 50,736 | 46,757,766 | $12.30 |

Boundary: whole transcript (`phase_usage.py --format claude`, no `--since`). Cache writes: 405,432 5-minute, 0 1-hour. Exact API-equivalent USD 12.3034612.

Token totals are not evidence of productivity, quality or provider efficiency.

## WHR-255-2026-10-17g: Claude Code label capture evaluation phase 3, owner decisions and route C runs

Same `claude-opus-5-5` implementation subagent and transcript as WHR-255-2026-10-17f, at the same pricing (checked 11 October 2026). Runs from that row's commit (`2026-10-17T14:06:32Z`) to this ledger edit: the owner's evaluation-only routing decisions (provider blocks, 16k tokens, $0.20 per call, $60 then $65 total, retry policy and the shared OpenRouter client, reasoning off and on, latest models, three extra arms), the ledger amendments and relabelling, the round-2 truth, the credit gate, the route C development runs and the documents and gates. No subagents. This ledger edit, the commit and the push are outside the row. The OpenRouter spend in this window (USD 5.88 in the ledger, reported `usage.cost` plus the $0.05 ceiling charge for the hold's in-flight call) is a separate actual charge, not part of this comparison.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Phase 3 owner decisions and route C runs (#255) | 83,381,030 (80,616,128) | 2,765,185 | 32,629 | 83,413,659 | $30.60 |

Boundary: `2026-10-17T14:06:32Z` → this edit (`phase_usage.py --format claude --since …`). Cache writes: 2,765,185 5-minute, 0 1-hour. Exact API-equivalent USD 30.6000116.

Token totals are not evidence of productivity, quality or provider efficiency.

## WHR-255-2026-10-17h: Claude Code label capture evaluation phase 3, final route C arms

Same subagent, transcript and pricing as WHR-255-2026-10-17g. Runs from the second phase 3 commit (`2026-10-17T15:21:11Z`) to this ledger edit: the PR body update, the reruns of Sol and Sol Pro after the account top-up, the Opus 5.5 and Fable 5.1 arms, the final results document and contract status. The previous row's ledger edit, gates and commit fall between the two rows and are unmeasured. No subagents. The OpenRouter spend in this window (USD 10.64 reported `usage.cost`) is a separate actual charge, not part of this comparison.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Phase 3 final route C arms (#255) | 11,033,356 (10,321,504) | 711,820 | 6,620 | 11,039,976 | $5.76 |

Boundary: `2026-10-17T15:21:11Z` → this edit. Cache writes: 711,820 5-minute, 0 1-hour. Exact API-equivalent USD 5.7559288.

Token totals are not evidence of productivity, quality or provider efficiency.

## WHR-255-2026-10-17i: Claude Code label capture evaluation phase 3, invariant review fixes

Same subagent, transcript and pricing as WHR-255-2026-10-17h. Runs from the third phase 3 commit (`2026-10-17T15:46:37Z`) to this ledger edit: the PR body update, the hand-back, and the invariant-review fixes for PR #258 (credit lookup failures refuse the gate, deadline wording, plan and contract corrections, ledger relabel and close hardening, the dropped OpenAI SDK pin, README run order, new tests) and the gates. No subagents. No OpenRouter call was made in this window.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Phase 3 invariant review fixes (#255) | 27,824,596 (24,920,623) | 2,903,895 | 2,788 | 27,827,384 | $19.56 |

Boundary: `2026-10-17T15:46:37Z` → this edit. Cache writes: 2,903,895 5-minute, 0 1-hour. Exact API-equivalent USD 19.5596716.

Token totals are not evidence of productivity, quality or provider efficiency.

## WHR-255-2026-10-18a: Claude Code label capture evaluation phase 4

One `claude-opus-5-5` implementation subagent (branch `feat/255-label-eval-phase-4`), transcript `subagents/agent-a257a632f85fc007f.jsonl` in session `7521cbba-58e0-451b-ad06-633ab6b5a737`. Covers the decline gate and its tests, the offline re-score of the saved development outputs of routes A, B and C, the UK diagnosis, the whole-call deadline and its tests, the contract, plan and results documents and the gates, up to this ledger edit. No subagents were launched; the orchestrator's usage is outside the row. This ledger edit, the commit, the push and the PR are outside the row. No OpenRouter call was made in this phase.

Pricing as in the previous sections (checked 11 October 2026): USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output. API-equivalent comparison under a Claude subscription, not a charge.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Label capture evaluation phase 4 (#255), implementation subagent | 18,212,184 (17,639,602) | 572,410 | 38,351 | 18,250,535 | $7.16 |

Boundary: `2026-10-17T15:48:42Z` (captured at the phase start) → this edit (`phase_usage.py --format claude --since …`). Cache writes: 572,410 5-minute, 0 1-hour. Exact API-equivalent USD 7.1576784.

Token totals are not evidence of productivity, quality or provider efficiency.

## WHR-255-2026-10-18b: Claude Code label capture evaluation phase 4, owner amendments

Same subagent, transcript and pricing as WHR-255-2026-10-18a. Runs from the orchestrator's message relaying the owner decisions (`2026-10-17T17:20:15Z` in the transcript, which records time in UTC) to this ledger edit. It covers the rebase onto `main` after #258, the baseline extension, amendments S1, M1, M2, M3 and T1 with their tests and contract record, the offline re-score, the round-3 review data (outside the repository) and the documents. The previous row's commit, push, PR and Swift gate wait fall between the two rows and are unmeasured. No subagents. No OpenRouter call.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Phase 4 owner amendments (#255) | 20,157,129 (20,080,650) | 76,371 | 6,574 | 20,163,703 | $4.53 |

Boundary: `2026-10-17T17:20:15Z` → this edit. Cache writes: 76,371 5-minute, 0 1-hour. Exact API-equivalent USD 4.529897.

Token totals are not evidence of productivity, quality or provider efficiency.

## WHR-255-2026-10-18c: Claude Code label capture evaluation phase 4, invariant review fixes

Same subagent, transcript and pricing as WHR-255-2026-10-18b. Runs from the orchestrator's message relaying the invariant review of PR #259 (`2026-10-17T18:04:33Z` in the transcript, UTC) to this ledger edit. It covers:

- the M3 unit match;
- decline gate v2;
- the bounded DNS and connect, and the spend rule after a cut, with their tests;
- the re-score hygiene;
- the offline gate v2 re-score;
- the documents and the contract.

The previous row's gates, commit, push and Swift wait fall between the two rows and are unmeasured. No subagents and no OpenRouter call. The output counter is as the transcript records it.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Phase 4 invariant review fixes (#255) | 21,217,037 (20,698,369) | 518,578 | 566 | 21,217,603 | $6.74 |

Boundary: `2026-10-17T18:04:33Z` → this edit. Cache writes: 518,578 5-minute, 0 1-hour. Exact API-equivalent USD 6.7442438.

Token totals are not evidence of productivity, quality or provider efficiency.

## WHR-255-2026-10-18d: Claude Code label capture evaluation phase 5

Same `claude-opus-5-5` implementation subagent, transcript and pricing as WHR-255-2026-10-18c (branch `feat/255-label-eval-phase-5`). Runs from the branch start (`2026-10-18T05:21:25Z`, captured with `date -u`) to this ledger edit. It covers:

- the round-3 truth answers and the offline re-score;
- the untouched runner and its tests;
- the freeze;
- the pre-run checks and the single untouched Taiwan run (route B and three route C arms);
- the results, plan and README;
- the gates.

The gap between the orchestrator's message (`2026-10-18T05:20:41Z` in the transcript) and the branch start (44 seconds) is unmeasured. Answer to the PR #260 review: `run_untouched_text.py` was not drafted in any unmeasured gap; the transcript shows it first written at `2026-10-18T06:11:44Z`, after the owner's route A decision (`06:10:33Z`), inside row WHR-255-2026-10-18e. No subagents. This ledger edit, the commit, the push and the PR are outside the row. The OpenRouter spend of the run (USD 1.4204 reported `usage.cost`: 120 untouched calls plus 6 qualification calls) is a separate actual charge, not part of this comparison.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Phase 5 untouched Taiwan run (#255) | 27,226,361 (27,144,700) | 81,567 | 13,628 | 27,239,989 | $6.11 |

Boundary: `2026-10-18T05:21:25Z` → this edit. Cache writes: 81,567 5-minute, 0 1-hour. Exact API-equivalent USD 6.109711.

Token totals are not evidence of productivity, quality or provider efficiency.

## WHR-255-2026-10-18e: Claude Code label capture evaluation phase 5, route A untouched and the correction path

Same subagent, transcript and pricing as WHR-255-2026-10-18d. Runs from the orchestrator's message relaying the owner decisions (`2026-10-18T06:10:33Z` in the transcript, UTC) to this ledger edit. It covers:

- the route A untouched pasted-text runner, its tests and its single run;
- the untouched-truth correction path and its tests;
- the photo AI write-up;
- the contract, plan, README and results updates;
- the gates.

The previous row's commit, push, PR and Swift wait fall between the two rows and are unmeasured. No subagents and no OpenRouter call. `run_untouched_text.py` was first written at `06:11:44Z` and its byte-for-byte test ran at `06:12:02Z`, both inside this row and after the owner's decision.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Phase 5 route A untouched and correction path (#255) | 12,395,574 (11,728,538) | 666,996 | 4,646 | 12,400,220 | $5.77 |

Boundary: `2026-10-18T06:10:33Z` → this edit. Cache writes: 666,996 5-minute, 0 1-hour. Exact API-equivalent USD 5.7737676.

Token totals are not evidence of productivity, quality or provider efficiency.

## WHR-255-2026-10-18f: Claude Code label capture evaluation phase 5, untouched truth correction

Same subagent, transcript and pricing as WHR-255-2026-10-18e. Runs from the orchestrator's message relaying the owner's correction (`2026-10-18T06:27:59Z` in the transcript, UTC) to this measurement. It covers:

- the corrections file, and the correction and re-pin as a recorded deviation;
- the offline re-score of the saved untouched outputs;
- the truth consistency check and its tests;
- the caveat in the results, plan and contract;
- the gates.

The previous row's commit, push, PR and Swift wait fall between the two rows and are unmeasured. No subagents and no OpenRouter call. The output counter is as the transcript records it.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Phase 5 untouched truth correction (#255) | 13,802,944 (13,101,446) | 701,458 | 1,054 | 13,803,998 | $6.15 |

Boundary: `2026-10-18T06:27:59Z` → `2026-10-18T06:34:40Z` (the row's ledger edit; `--until`). Cache writes: 701,458 5-minute, 0 1-hour. Exact API-equivalent USD 6.1488192. Corrected after the PR #260 review: the first figures (233 output tokens, $5.99) were an unbounded snapshot taken a few calls before the edit. The output count was confirmed from the transcript: 1,054 tokens over 20 assistant messages, taking the last usage record per message id. Some messages record only a small streaming-time output count, so the output figure may be a lower bound.

Token totals are not evidence of productivity, quality or provider efficiency.

## WHR-255-2026-10-18g: Claude Code label capture evaluation phase 5, PR #260 review fixes

Same subagent, transcript and pricing as WHR-255-2026-10-18f. Runs from the orchestrator's message relaying the invariant review (`2026-10-18T07:29:08Z` in the transcript, UTC) to `2026-10-18T07:39:02Z` (`--until`). It covers:

- the route A provenance and the byte-for-byte re-check;
- the reproducible correction re-score;
- the stale-claim fixes;
- the cell-count reconciliation from the review snapshots;
- the register guard;
- the consistency-check limits;
- these ledger corrections.

The gates, the commit and the push after the boundary are unmeasured. No subagents and no OpenRouter call.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Phase 5 PR #260 review fixes (#255) | 23,638,170 (22,911,658) | 726,446 | 350 | 23,638,520 | $8.22 |

Boundary: `2026-10-18T07:29:08Z` → `2026-10-18T07:39:02Z`. Cache writes: 726,446 5-minute, 0 1-hour. Exact API-equivalent USD 8.2218256. The output count is as the transcript records it: 350 tokens over 32 assistant messages, at most 32 per message. That looks like streaming-time snapshots, so it is a lower bound, not a measured total.

Token totals are not evidence of productivity, quality or provider efficiency.

## WHR-255-2026-10-18h: Claude Code label capture evaluation, correction-effort analysis

One `claude-opus-5-5` implementation subagent (branch `feat/255-correction-effort`), transcript `subagents/agent-a6cd61725b93c2954.jsonl` in session `7521cbba-58e0-451b-ad06-633ab6b5a737`. Covers the post-freeze correction-effort analysis approved by the owner on 18 October 2026: the reading, `correction_effort.py` and its tests, the offline analysis of the saved untouched and development outputs, the results, the README, the plan note, the contract record and the gates, up to this measurement. No subagents were launched; the orchestrator's usage is outside the row. This ledger edit, the commit, the push and the PR are outside the row. No OpenRouter call was made.

Pricing as in the previous sections (checked 11 October 2026): USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output. API-equivalent comparison under a Claude subscription, not a charge.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Correction-effort analysis (#255) | 8,633,812 (8,417,813) | 215,891 | 19,175 | 8,652,987 | $3.15 |

Boundary: `2026-10-18T08:21:42Z` (the transcript's first record) → `2026-10-18T08:34:05Z` (`phase_usage.py --format claude --since …`). Cache writes: 215,891 5-minute, 0 1-hour. Exact API-equivalent USD 3.1469496. The output count is as the transcript records it and may be a lower bound where messages record streaming-time snapshots.

Token totals are not evidence of productivity, quality or provider efficiency.

## WHR-93-2026-10-18a: Claude Code pasted nutrition label PR 1, parity ports

One `claude-opus-5-5` implementation subagent (branch `feat/93-pasted-label-pr1-parity`), transcript `subagents/agent-acd00fae13712625e.jsonl` in session `7521cbba-58e0-451b-ad06-633ab6b5a737`. Runs from the phase start (`2026-10-18T08:24:43Z`, captured with `date -u`) to `2026-10-18T09:10:47Z`, just before this ledger edit. It covers:

- reading the contract, the parser and the frozen Python reference;
- the export script and the frozen tables;
- the Swift gate, arithmetic, conversion and inference ports and their tests;
- the parity vectors;
- the README;
- the gates.

No subagents were launched; the orchestrator's usage is outside the row. This ledger edit, the commit, the push and the PR are outside the row. No OpenRouter or other provider call was made.

Pricing as in the previous sections (checked 11 October 2026): USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output. API-equivalent comparison under a Claude subscription, not a charge.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Pasted label PR 1 parity ports (#93), implementation subagent | 26,603,470 (26,024,516) | 578,742 | 64,849 | 26,668,319 | $9.40 |

Boundary: `2026-10-18T08:24:43Z` → `2026-10-18T09:10:47Z` (`phase_usage.py --format claude --since …`). Cache writes: 578,742 5-minute, 0 1-hour. Exact API-equivalent USD 9.3964412.

Token totals are not evidence of productivity, quality or provider efficiency.

## WHR-93-2026-10-18b: Claude Code pasted nutrition label PR 1, owner decisions and review fixes

Same subagent, transcript and pricing as WHR-93-2026-10-18a. Runs from the coordinator's message relaying the owner's decisions (`2026-10-18T10:05:33Z` in the transcript, UTC) to `2026-10-18T10:36:41Z`, just before this ledger edit. It covers:

- the rebase onto `main` after #261;
- the UK per-serving inference rule and contract section 5;
- the committed untouched FDA vectors and the 110/116 parity;
- the invariant review fixes (hard-decline split, fullwidth limit, Python 3.11 pin in CI, table self-checks, operand length, mutation-truth cross-check, locale run);
- the gates.

The previous row's commit, push and PR, and the gap before this message, are unmeasured. No subagents and no provider call. The rates are the ledger's documented ones (checked 11 October 2026); they were not re-checked on 18 October 2026, and the same applies to WHR-93-2026-10-18a.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Pasted label PR 1 decisions and review fixes (#93) | 22,986,640 (22,210,383) | 776,135 | 16,630 | 23,003,270 | $8.66 |

Boundary: `2026-10-18T10:05:33Z` → `2026-10-18T10:36:41Z`. Cache writes: 776,135 5-minute, 0 1-hour. Exact API-equivalent USD 8.6558396. The output count is as the transcript records it and may be a lower bound where messages record streaming-time snapshots.

Token totals are not evidence of productivity, quality or provider efficiency.

## WHR-49-2026-10-18: Claude Code HealthKit day bucketing implementation

One `claude-opus-5-5` implementation subagent (branch `fix/49-healthkit-day-bucketing`), transcript `subagents/agent-a5aff5a40eb7461b4.jsonl` in session `7521cbba-58e0-451b-ad06-633ab6b5a737`. Covers the owner-approved implementation of `docs/healthkit-day-bucketing-v1.md` (#49): the reading, recording the decisions in the proposal, the daily bucket plan, alignment check and per-day fallback, the nutrition context fix, the Developer tools section, the contract and golden tests and the full gates, up to this measurement. No subagents were launched; the orchestrator's usage is outside the row. This ledger edit, the commit, the push and the PR are outside the row.

Pricing as in the previous sections (checked 11 October 2026): USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output. API-equivalent comparison under a Claude subscription, not a charge.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| HealthKit day bucketing (#49), implementation subagent | 14,111,666 (13,891,203) | 220,283 | 17,181 | 14,128,847 | $4.22 |

Boundary: `2026-10-18T10:04:59Z` (the transcript's first record) → `2026-10-18T10:31:37Z` (`phase_usage.py --format claude`, whole transcript). Cache writes: 220,283 5-minute, 0 1-hour. Exact API-equivalent USD 4.2239956. The output count is as the transcript records it and may be a lower bound where messages record streaming-time snapshots.

Token totals are not evidence of productivity, quality or provider efficiency.

Review fix passes, same subagent and transcript: the invariant-review fixes (bucket end check, export diagnostics, stale-record clearing, nutrition golden) and the re-review items (reader-tagged records, published export snapshot, spring fixture, log removal test), with their gates, up to this measurement. The commit, the push and the ready-for-review change after it are outside the row.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| HealthKit day bucketing (#49), review fix passes | 12,680,548 (12,307,185) | 373,261 | 631 | 12,681,179 | $4.34 |

Boundary: `2026-10-18T10:31:37Z` (the first row's end) → `2026-10-18T11:09:37Z` (`phase_usage.py --format claude --since …`). Cache writes: 373,261 5-minute, 0 1-hour. Exact API-equivalent USD 4.34077. The output count is as the transcript records it: it looks like streaming-time snapshots, so it is a lower bound, not a measured total.

Token totals are not evidence of productivity, quality or provider efficiency.

## WHR-93-2026-10-18c: Claude Code pasted nutrition label PR 2, domain, manifest and storage

One `claude-opus-5-5` implementation subagent (branch `feat/93-pasted-label-pr2-domain`), transcript `subagents/agent-aa2b2f05a30656f71.jsonl` in session `7521cbba-58e0-451b-ad06-633ab6b5a737`. Runs from the phase start (`2026-10-18T14:50:32Z`, captured with `date -u`) to `2026-10-18T17:03:11Z`, just before this ledger edit. It covers:

- reading the contract, the domain, the confirmation service, the archive and the GRDB migrations;
- the derivation predicate, summary v3 and the identity constants;
- the manifest, the records derivation, panel admission and save and reopen verification;
- contract 7 and the `v7_pasted_label` migration;
- the fixture moves forced by test 32;
- the tests and goldens, including a contract-6 re-export golden from a temporary `origin/main` worktree;
- the release notes;
- the gates.

No subagents were launched; the orchestrator's usage is outside the row. This ledger edit, the commit, the push and the PR are outside the row. No OpenRouter or other provider call was made.

Pricing as in the previous sections (checked 11 October 2026, not re-checked on 18 October 2026): USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output. API-equivalent comparison under a Claude subscription, not a charge.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Pasted label PR 2 domain, manifest and storage (#93), implementation subagent | 42,615,752 (38,758,800) | 3,856,668 | 54,994 | 42,670,746 | $28.14 |

Boundary: `2026-10-18T14:50:32Z` → `2026-10-18T17:03:11Z` (`phase_usage.py --format claude --since … --until …`). Cache writes: 3,856,668 5-minute, 0 1-hour. Exact API-equivalent USD 28.136116. The output count is as the transcript records it and may be a lower bound where messages record streaming-time snapshots.

Token totals are not evidence of productivity, quality or provider efficiency.

## WHR-93-2026-10-18d: Claude Code pasted nutrition label PR 2, invariant review fixes

Same subagent, transcript and pricing as WHR-93-2026-10-18c. Runs from the coordinator's message relaying the invariant review (`2026-10-18T17:11:10Z` in the transcript, UTC) to `2026-10-18T18:25:54Z`, just before this ledger edit. It covers:

- `pasted-label-serving-v1`;
- canonical manifest bytes at build, save and reopen;
- the admitted pipelines pin;
- verifying a conversion beside a correction;
- the contract and release-note wording;
- the gates.

The gap between the previous row's end and this message (the commit, push and PR) is unmeasured. No subagents and no provider call.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Pasted label PR 2 invariant review fixes (#93) | 17,877,516 (14,499,106) | 3,378,332 | 2,883 | 17,880,399 | $19.85 |

Boundary: `2026-10-18T17:11:10Z` → `2026-10-18T18:25:54Z`. Cache writes: 3,378,332 5-minute, 0 1-hour. Exact API-equivalent USD 19.8494532. The output count is as the transcript records it and is likely a lower bound, because messages record streaming-time snapshots.

Token totals are not evidence of productivity, quality or provider efficiency.

## WHR-93-2026-10-18e: Claude Code pasted nutrition label PR 3, application and adapter

One `claude-opus-5-5` implementation subagent (branch `feat/93-pasted-label-pr3-application`), transcript `subagents/agent-abcacbb97a68e0dca.jsonl` in session `7521cbba-58e0-451b-ad06-633ab6b5a737`. Runs from the phase start (`2026-10-18T18:28:13Z`, captured with `date -u`) to `2026-10-18T20:33:23Z`, just before this ledger edit. It covers:

- reading the contract, PR 2's manifest and verification, PR 1's parity ports, the composition root and both boundary scripts;
- the `LabelTextReading` port, the reader, the launch scope, the code classification and the confirmation builder;
- the `FoodLabelTextCapture` adapter, the composition root wiring and the Xcode product link;
- the boundary script's import scan, edge rules and self-test;
- the contract tests and the frozen-case tally;
- the gates (the package test gate ran twice because the first run's summary was lost to a `tail` pipe).

No subagents were launched; the orchestrator's usage is outside the row. This ledger edit, the commit, the push and the PR are outside the row. No OpenRouter or other provider call was made.

Pricing: the rates checked on 11 October 2026, as in the previous sections. They were not re-checked on the day of this phase (18 October 2026), so the figure below uses the 11 October rates: USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output. API-equivalent comparison under a Claude subscription, not a charge.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Pasted label PR 3 application and adapter (#93), implementation subagent | 35,404,571 (32,766,650) | 2,637,643 | 42,341 | 35,446,912 | $20.59 |

Boundary: `2026-10-18T18:28:13Z` → `2026-10-18T20:33:23Z` (`phase_usage.py --format claude --since …`). Cache writes: 2,637,643 5-minute, 0 1-hour. Exact API-equivalent USD 20.589477. The output count is as the transcript records it and is likely a lower bound, because messages record streaming-time snapshots.

Token totals are not evidence of productivity, quality or provider efficiency.

## WHR-93-2026-10-19a: Claude Code pasted nutrition label PR 3, follow-up

Same subagent and transcript as WHR-93-2026-10-18e. It covers the work after that row: the commit, push and draft PR; the search-alias investigation (stopped and reported, no code); the contract record of the approved interpretations; the rebase onto `main` after #267 and the retarget; the re-run gates; and the section 6.4 and test 19 update to reuse through Recent foods and Favourites (search is #269).

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Pasted label PR 3 follow-up (#93) | Unmeasured | Unmeasured | Unmeasured | Unmeasured | Unmeasured |

Unmeasured: no start boundary was captured for this follow-up, so no figure is estimated.

## WHR-93-2026-10-19b: Claude Code pasted nutrition label PR 4, presentation and wiring

One `claude-opus-5-5` implementation subagent (branch `feat/93-pasted-label-pr4-ui`), transcript `subagents/agent-acf33c3f36ade20d3.jsonl` in session `7521cbba-58e0-451b-ad06-633ab6b5a737`. Runs from the phase start (`2026-10-19T07:38:08Z`, captured with `date -u`) to `2026-10-19T09:53:39Z`, just before this ledger edit. It covers:

- reading the contract, the UX revamp and privacy documents, PR 3's application code, Confirm, Add food and the composition root;
- `NutrientValueOrigin`, the misread report builder and the saved entry's origins in the application layer;
- the label text screen, Confirm's pasted-label source section with corrections, the origin formatter, the report preview, the Add food row, the flow wiring and the Developer tools lines;
- the verbatim privacy wording and the comment fix in `PastedLabelSource.swift`;
- presentation, contract and app tests, and every gate (the app test gate ran twice: the first run failed on a sub-millisecond `Date` comparison in a new test, fixed before the rerun).

No subagents were launched; the orchestrator's usage is outside the row. This ledger edit, the commit, the rebase, the push and the PR are outside the row. No OpenRouter or other provider call was made.

Pricing: the rates checked on 11 October 2026, as in the previous sections. They were not re-checked on the day of this phase (19 October 2026), so the figure below uses the 11 October rates: USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output. API-equivalent comparison under a Claude subscription, not a charge.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Pasted label PR 4 presentation and wiring (#93), implementation subagent | 35,099,413 (31,115,069) | 3,984,096 | 60,438 | 35,159,851 | $27.35 |

Boundary: `2026-10-19T07:38:08Z` → `2026-10-19T09:53:39Z` (`phase_usage.py --format claude --since … --until …`). Cache writes: 3,984,096 5-minute, 0 1-hour. Exact API-equivalent USD 27.3532458. The output count is as the transcript records it and is likely a lower bound, because messages record streaming-time snapshots.

Token totals are not evidence of productivity, quality or provider efficiency.

## WHR-93-2026-10-19c: Claude Code pasted nutrition label PR 4, review and QA fix round

Same subagent and transcript as WHR-93-2026-10-19b, resumed for the invariant review and journey QA findings on #271. Runs from the fix round's start (`2026-10-19T10:59:39Z`, captured with `date -u`) to `2026-10-19T12:13:27Z`, just before this ledger edit. It covers reading the findings, the code and test changes for R1 to R6, Q1 to Q3 and D2, the triage of D1, D3, D5 and R8 (no code), and every gate. The first PR's commit, push and PR (between the two windows) and this round's ledger edit, commit, push and PR update are outside both rows. The reviewers' and QA agents' usage is outside the row. No OpenRouter or other provider call was made.

Pricing: the 11 October 2026 rates, as in WHR-93-2026-10-19b, not re-checked on the day. API-equivalent comparison under a Claude subscription, not a charge.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Pasted label PR 4 review and QA fix round (#93), implementation subagent | 20,834,860 (17,952,302) | 2,882,466 | 9,077 | 20,843,937 | $18.18 |

Boundary: `2026-10-19T10:59:39Z` → `2026-10-19T12:13:27Z` (`phase_usage.py --format claude --since … --until …`). Cache writes: 2,882,466 5-minute, 0 1-hour. Exact API-equivalent USD 18.1846984. The output count is as the transcript records it and is likely a lower bound, because messages record streaming-time snapshots.

Token totals are not evidence of productivity, quality or provider efficiency.

## WHR-93-2026-10-19d: Claude Code pasted nutrition label serving v2 and PR #271 follow-ups

One `claude-opus-5-5` implementation subagent (branch `feat/93-pasted-label-serving-v2`), transcript `subagents/agent-ab1bd03d5f4af637c.jsonl` in session `7521cbba-58e0-451b-ad06-633ab6b5a737`. Runs from the phase start (`2026-10-19T12:17:27Z`, captured with `date -u`) to `2026-10-19T14:29:55Z`, just before this ledger edit. It covers:

- reading the contract, the serving policy, verification and Confirm code on the #271 head;
- `pasted-label-serving-v2` (decision 14): the policy, serving-size corrections on any stored column, save and reopen verification, contract, presentation and app tests, and the contract amendments;
- the PR #271 review and journey QA follow-ups the coordinator added mid-phase (L1 to L5, Q-D1 to Q-D3), with their tests and the section 3.5 amendment (decision 15);
- every gate, run twice (after serving v2, then after the follow-ups).

No subagents were launched; the orchestrator's and any reviewers' usage is outside the row. This ledger edit, the commit, the rebase, the push and the PR are outside the row. No OpenRouter or other provider call was made.

Pricing: the 11 October 2026 rates, as in WHR-93-2026-10-19b, not re-checked on the day: USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output. API-equivalent comparison under a Claude subscription, not a charge.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Pasted label serving v2 and PR #271 follow-ups (#93), implementation subagent | 34,100,702 (31,509,195) | 2,591,215 | 28,737 | 34,129,439 | $19.83 |

Boundary: `2026-10-19T12:17:27Z` → `2026-10-19T14:29:55Z` (`phase_usage.py --format claude --since … --until …`). Cache writes: 2,591,215 5-minute, 0 1-hour. Exact API-equivalent USD 19.833822. The output count is as the transcript records it and is likely a lower bound, because messages record streaming-time snapshots.

Token totals are not evidence of productivity, quality or provider efficiency.

## WHR-93-2026-10-19e: Claude Code pasted nutrition label serving v2, invariant review fix round

Same subagent and transcript as WHR-93-2026-10-19d, resumed for the invariant review of #275. Runs from the fix round's start (`2026-10-19T14:39:28Z`, captured with `date -u`) to `2026-10-19T15:20:44Z`, just before this ledger edit. It covers the closed v2 approximate serving-size rule (B1) with its contract text and tests, the Food Log bound row tests for other sources and the open zero bound (L-a), the Copy all and Developer tools check (L-b, no change), and every gate. The first PR's ledger edit, rebase, push and PR (between the two windows) and this round's ledger edit, commit, push and PR update are outside both rows. Reviewers' and QA agents' usage is outside the row. No OpenRouter or other provider call was made.

Pricing: the 11 October 2026 rates, as in WHR-93-2026-10-19b, not re-checked on the day. API-equivalent comparison under a Claude subscription, not a charge.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Pasted label serving v2 invariant review fix round (#93), implementation subagent | 11,942,514 (10,801,830) | 1,140,622 | 11,704 | 11,954,218 | $8.10 |

Boundary: `2026-10-19T14:39:28Z` → `2026-10-19T15:20:44Z` (`phase_usage.py --format claude --since … --until …`). Cache writes: 1,140,622 5-minute, 0 1-hour. Exact API-equivalent USD 8.097804. The output count is as the transcript records it and is likely a lower bound, because messages record streaming-time snapshots.

Token totals are not evidence of productivity, quality or provider efficiency.

## WHR-93-2026-10-19f: Claude Code pasted nutrition label serving v2, decision 15 and journey QA round

Same subagent and transcript as WHR-93-2026-10-19d, resumed for the owner's decision 15 wording and journey QA findings D1 to D3 on #275. Runs from the round's start (`2026-10-19T16:32:38Z`, captured with `date -u`) to `2026-10-19T17:46:09Z`, just before this ledger edit. It covers the contract wording, the code and test changes, and every gate. The previous round's ledger edit, push and PR update (between the windows) and this round's ledger edit, push and PR update are outside the rows. Reviewers' and QA agents' usage is outside the row. No OpenRouter or other provider call was made.

Pricing: the 11 October 2026 rates, as in WHR-93-2026-10-19b, not re-checked on the day. API-equivalent comparison under a Claude subscription, not a charge.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Pasted label serving v2 decision 15 and journey QA round (#93), implementation subagent | 9,019,683 (5,963,898) | 3,055,743 | 3,096 | 9,022,779 | $16.53 |

Boundary: `2026-10-19T16:32:38Z` → `2026-10-19T17:46:09Z` (`phase_usage.py --format claude --since … --until …`). Cache writes: 3,055,743 5-minute, 0 1-hour (the long gate waits expired the prompt cache, hence the high write share). Exact API-equivalent USD 16.5335826. The output count is as the transcript records it and is likely a lower bound, because messages record streaming-time snapshots.

Token totals are not evidence of productivity, quality or provider efficiency.

## WHR-93-2026-10-19g: Claude Code pasted nutrition label serving v2, final review and QA lows round

Same subagent and transcript as WHR-93-2026-10-19d, resumed for the final review of #275 (the v2 serving-size segment bound to the parser's quantity, its closed tails, the grammar parity test) and the final journey QA lows (Recent row energy bound, mL default and hint, "mL" in copy). Runs from the round's start (`2026-10-19T17:52:35Z`, captured with `date -u`) to `2026-10-19T20:13:11Z`, just before this ledger edit. It covers the code, contract and test changes and two full gate runs (after the segment fix, then after the lows), including time lost to wait loops that matched their own command lines and were stopped. The previous round's ledger edit, push and PR update and this round's ledger edit, push and PR update are outside the rows. Reviewers' and QA agents' usage is outside the row. No OpenRouter or other provider call was made.

Pricing: the 11 October 2026 rates, as in WHR-93-2026-10-19b, not re-checked on the day. API-equivalent comparison under a Claude subscription, not a charge.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Pasted label serving v2 final review and QA lows round (#93), implementation subagent | 22,763,696 (16,978,546) | 5,785,056 | 7,572 | 22,771,268 | $32.47 |

Boundary: `2026-10-19T17:52:35Z` → `2026-10-19T20:13:11Z` (`phase_usage.py --format claude --since … --until …`). Cache writes: 5,785,056 5-minute, 0 1-hour (long gate waits expired the prompt cache). Exact API-equivalent USD 32.4728052. The output count is as the transcript records it and is likely a lower bound, because messages record streaming-time snapshots.

Token totals are not evidence of productivity, quality or provider efficiency.

## WHR-93-2026-10-19h: Claude Code pasted nutrition label serving v2, bracketed piece-count round

Same subagent and transcript as WHR-93-2026-10-19d, resumed for the orchestrator's change to the v2 serving-size rule (a bracketed marker on a piece count stays exact). Runs from the round's start (`2026-10-19T20:14:50Z`, captured with `date -u`) to `2026-10-19T20:53:19Z`, just before this ledger edit. It covers the rule, contract and test changes and one full gate run. The previous round's ledger edit, push and PR update and this round's are outside the rows. Reviewers' and QA agents' usage is outside the row. No OpenRouter or other provider call was made.

Pricing: the 11 October 2026 rates, as in WHR-93-2026-10-19b, not re-checked on the day. API-equivalent comparison under a Claude subscription, not a charge.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Pasted label serving v2 bracketed piece-count round (#93), implementation subagent | 7,464,063 (5,840,070) | 1,623,965 | 1,282 | 7,465,345 | $9.31 |

Boundary: `2026-10-19T20:14:50Z` → `2026-10-19T20:53:19Z` (`phase_usage.py --format claude --since … --until …`). Cache writes: 1,623,965 5-minute, 0 1-hour. Exact API-equivalent USD 9.313591. The output count is as the transcript records it and is likely a lower bound, because messages record streaming-time snapshots.

Token totals are not evidence of productivity, quality or provider efficiency.

## WHR-93-2026-10-19i: Claude Code pasted nutrition label serving v2, remaining approximate forms and presentation lows

Same subagent and transcript as WHR-93-2026-10-19d, resumed for the final review's remaining approximate serving-size forms (±, ranges to listed units, separators, words after a bracket group, more weight and volume words, parser-realistic fixtures) and the final journey QA presentation lows (per 100 mL copy, approximate serving size and pack count shown as read and explained). Runs from the round's start (`2026-10-19T20:59:12Z`, captured with `date -u`) to `2026-10-19T22:32:53Z`, just before this ledger edit. It covers the code, contract and test changes and two full gate runs (after the rule fixes, then after the presentation lows). The previous round's ledger edit, push and PR update and this round's are outside the rows. Reviewers' and QA agents' usage is outside the row. No OpenRouter or other provider call was made.

Pricing: the 11 October 2026 rates, as in WHR-93-2026-10-19b, not re-checked on the day. API-equivalent comparison under a Claude subscription, not a charge.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Pasted label serving v2 remaining approximate forms and presentation lows (#93), implementation subagent | 20,710,192 (16,166,110) | 4,544,010 | 6,536 | 20,716,728 | $26.08 |

Boundary: `2026-10-19T20:59:12Z` → `2026-10-19T22:32:53Z` (`phase_usage.py --format claude --since … --until …`). Cache writes: 4,544,010 5-minute, 0 1-hour (long gate waits expired the prompt cache). Exact API-equivalent USD 26.08428. The output count is as the transcript records it and is likely a lower bound, because messages record streaming-time snapshots.

Token totals are not evidence of productivity, quality or provider efficiency.

## WHR-93-2026-10-19j: Claude Code pasted nutrition label serving v2, range dashes round

Same subagent and transcript as WHR-93-2026-10-19d, resumed for the final review's range dashes, word ranges, +/-, separators, bracket placements, 左右, the single exactness decision and the Confirm wording for ranges, unmatched sizes and pack phrases. Runs from the round's start (`2026-10-19T22:39:11Z`, captured with `date -u`) to `2026-10-19T23:50:08Z`, just before this ledger edit. It covers the code, contract and test changes and one full gate run. The previous round's ledger edit, push and PR update and this round's are outside the rows. Reviewers' and QA agents' usage is outside the row. No OpenRouter or other provider call was made.

Pricing: the 11 October 2026 rates, as in WHR-93-2026-10-19b, not re-checked on the day. API-equivalent comparison under a Claude subscription, not a charge.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Pasted label serving v2 range dashes round (#93), implementation subagent | 14,010,132 (9,459,987) | 4,550,101 | 1,597 | 14,011,729 | $24.67 |

Boundary: `2026-10-19T22:39:11Z` → `2026-10-19T23:50:08Z` (`phase_usage.py --format claude --since … --until …`). Cache writes: 4,550,101 5-minute, 0 1-hour (long gate waits expired the prompt cache). Exact API-equivalent USD 24.6746184. The output count is as the transcript records it and is likely a lower bound, because messages record streaming-time snapshots.

Token totals are not evidence of productivity, quality or provider efficiency.

## WHR-277-2026-10-20: Claude Code pasted-label serving v2 close (#277)

One implementation subagent, its own transcript (`subagents/agent-a7da60e104639aea1.jsonl`), for #277: the serving size's own range on Confirm, the remaining range marks (`\p{Pd}`, ─, ⁓, ﹏, 一 and ー between digits), the remaining words and marks (`approximate`, `ca`, `c.` before a number, `+-`, 上下), the parity set, contract section 6.3 and test 50, and one full gate run. Runs from the phase start (`2026-10-20T00:42:50Z`, captured with `date -u`) to `2026-10-20T02:38:53Z`, just before this ledger edit; this ledger edit, the commit, push and PR are outside the row. Reviewers' and QA agents' usage is outside the row. No OpenRouter or other provider call was made.

Pricing: the 11 October 2026 rates, as in WHR-93-2026-10-19b, not re-checked on the day. API-equivalent comparison under a Claude subscription, not a charge.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Pasted-label serving v2 close (#277), implementation subagent | 7,313,361 (6,148,510) | 1,164,737 | 3,105 | 7,316,466 | $7.12 |

Boundary: `2026-10-20T00:42:50Z` → `2026-10-20T02:38:53Z` (`phase_usage.py --format claude --since … --until …`). Cache writes: 1,164,737 5-minute, 0 1-hour (long gate waits expired the prompt cache). Exact API-equivalent USD 7.115943. The output count is as the transcript records it and is likely a lower bound, because messages record streaming-time snapshots.

Token totals are not evidence of productivity, quality or provider efficiency.

## WHR-277-2026-10-20b: Claude Code pasted-label serving v2 close, review round

Same subagent and transcript as WHR-277-2026-10-20, resumed for the review of #279: a range is the serving size's own only in the recorded unit family (`1 oz - 28g`, `1 kg-30g`, `1 l - 250ml`, `30g - 1 kg` show the recorded quantity), a trailing tilde or wave dash with no number is approximate, `c.a.` before a number counts like `ca.`, and the accepted lows are noted in 6.3. Runs from the round's start (`2026-10-20T02:44:21Z`, captured with `date -u`) to `2026-10-20T04:11:50Z`, just before this ledger edit. It covers the code, contract and test changes and one full gate run. The first round's ledger edit, commit, push and PR, and this round's ledger edit, commit, push and PR update are outside the rows. Reviewers' usage is outside the row. No OpenRouter or other provider call was made.

Pricing: the 11 October 2026 rates, as in WHR-93-2026-10-19b, not re-checked on the day. API-equivalent comparison under a Claude subscription, not a charge.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Pasted-label serving v2 close review round (#277), implementation subagent | 4,911,615 (3,711,889) | 1,199,670 | 4,391 | 4,916,006 | $6.83 |

Boundary: `2026-10-20T02:44:21Z` → `2026-10-20T04:11:50Z` (`phase_usage.py --format claude --since … --until …`). Cache writes: 1,199,670 5-minute, 0 1-hour (long gate waits expired the prompt cache). Exact API-equivalent USD 6.8287718. The output count is as the transcript records it and is likely a lower bound, because messages record streaming-time snapshots.

Token totals are not evidence of productivity, quality or provider efficiency.

## WHR-93-2026-10-20a: Claude Code pasted nutrition label reader v3 PR 1

One implementation subagent, its own transcript (`subagents/agent-a719b511711dbeda7.jsonl`), for reader v3 PR 1 (`docs/pasted-nutrition-label-reader-v3.md` section 8): parser v3 beside the frozen parser v2 (lines before the table, `taiwan-row-aliases-v1`, the Taiwan unit rule, layout precedence and gate input coverage), `pasted-label-serving-v3` with its parser-version method table and grammar copy, the admitted pipeline entry, golden parser-v2 and parser-v3 manifests, the non-regression test on the 314 frozen cases, the dev-set run outside the repository and one full gate run. Runs from the phase's start (`2026-10-20T04:17:11Z`, captured with `date -u`) to `2026-10-20T07:22:59Z`, just before this ledger edit.

Pricing: the 11 October 2026 rates, as in WHR-93-2026-10-19b, not re-checked on the day. API-equivalent comparison under a Claude subscription, not a charge.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Pasted label reader v3 PR 1 (#93), implementation subagent | 47,089,345 (43,578,491) | 3,510,548 | ≥ 51,135 (lower bound) | ≥ 47,140,480 | $27.29 (lower bound) |

Boundary: `2026-10-20T04:17:11Z` → `2026-10-20T07:22:59Z` (`phase_usage.py --format claude --since …`). Cache writes: 3,510,548 5-minute, 0 1-hour. Exact API-equivalent USD 27.2923622. The output count is as the transcript records it and is likely a lower bound, because messages record streaming-time snapshots. Reviews run after this point are not included.

Token totals are not evidence of productivity, quality or provider efficiency.

## WHR-93-2026-10-20b: Claude Code pasted nutrition label reader v3 PR 1, energy units round

Same subagent and transcript as WHR-93-2026-10-20a, resumed after coordinator review of #280: the Taiwan unit rule reads energy in kcal or kJ (consistent with v1 decision 6), the kJ-only reader and app tests keep their v1 expectations, new tests cover kcal plus kJ on one row and on two, the doc's section 3.9 records the clarification, and one full gate run and dev-set run. Runs from `2026-10-20T07:22:59Z` (the end of WHR-93-2026-10-20a) to `2026-10-20T07:49:25Z`, just before this ledger edit.

Pricing: the 11 October 2026 rates, as in WHR-93-2026-10-19b, not re-checked on the day. API-equivalent comparison under a Claude subscription, not a charge.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Pasted label reader v3 PR 1 energy units round (#93), implementation subagent | 14,134,147 (13,620,741) | 513,338 | ≥ 3,090 (lower bound) | ≥ 14,137,237 | $5.35 (lower bound) |

Boundary: `2026-10-20T07:22:59Z` → `2026-10-20T07:49:25Z` (`phase_usage.py --format claude --since … --until …`). Cache writes: 513,338 5-minute, 0 1-hour. Exact API-equivalent USD 5.3529102. The output count is as the transcript records it and is likely a lower bound, because messages record streaming-time snapshots.

Token totals are not evidence of productivity, quality or provider efficiency.

## WHR-93-2026-10-20c: Claude Code pasted nutrition label reader v3 PR 1, invariant review and journey QA round

Same subagent and transcript as WHR-93-2026-10-20a, resumed for the invariant review of #280 and journey QA finding D1:
- a "more than" value (`>`, `≥`, `＞`, 超過 and the rest) makes its row unread, and `>` is a marker only before a label;
- a `*` line repeating a read row is a footnote;
- bullets never chain rows;
- Han text between values declines `layout_ambiguous` (allow-list item 7);
- one joined-line warning per line, shown on its Confirm row, in the warnings and in the misread report;
- bound serving and pack lines are gate-scanned;
- the doc's 5.6 item 1 now matches the test.

The round also includes one full gate run and one dev-set run. It runs from `2026-10-20T07:49:25Z` (the end of WHR-93-2026-10-20b) to `2026-10-20T08:24:53Z`, just before this ledger edit.

Pricing: the 11 October 2026 rates, as in WHR-93-2026-10-19b, not re-checked on the day. API-equivalent comparison under a Claude subscription, not a charge.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Pasted label reader v3 PR 1 review and QA round (#93), implementation subagent | 25,126,286 (23,572,313) | 1,553,863 | ≥ 4,055 (lower bound) | ≥ 25,130,341 | $12.57 (lower bound) |

Boundary: `2026-10-20T07:49:25Z` → `2026-10-20T08:24:53Z` (`phase_usage.py --format claude --since … --until …`). Cache writes: 1,553,863 5-minute, 0 1-hour. Exact API-equivalent USD 12.5653176. The output count is as the transcript records it and is likely a lower bound, because messages record streaming-time snapshots. The reviewers' own sessions are not included.

Token totals are not evidence of productivity, quality or provider efficiency.

## WHR-93-2026-10-20d: Claude Code pasted nutrition label reader v3 PR 1, re-review round

Same subagent and transcript as WHR-93-2026-10-20a, resumed for the re-review of #280 at `613d4d60`. This round:
- a "more than" mark split from its value (after the label or on its own line) makes the row unread;
- the bound words ≦, 未滿 and 以下 stay bounds, while 以上 is not read;
- a serving size or pack count printed as "more than" is not read;
- known English top-level rows ignore bullets;
- duplicate rows are both unread;
- adds non-regression allow-list item 8.

It also includes one full gate run and one dev-set run. The round runs from `2026-10-20T08:24:53Z` (the end of WHR-93-2026-10-20c) to `2026-10-20T08:53:36Z`, just before this ledger edit.

Pricing: the 11 October 2026 rates, as in WHR-93-2026-10-19b, not re-checked on the day. API-equivalent comparison under a Claude subscription, not a charge.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Pasted label reader v3 PR 1 re-review round (#93), implementation subagent | 16,743,612 (16,695,684) | 47,864 | ≥ 1,873 (lower bound) | ≥ 16,745,485 | $3.62 (lower bound) |

Boundary: `2026-10-20T08:24:53Z` → `2026-10-20T08:53:36Z` (`phase_usage.py --format claude --since … --until …`). Cache writes: 47,864 5-minute, 0 1-hour. Exact API-equivalent USD 3.6161728. The output count is as the transcript records it and is likely a lower bound, because messages record streaming-time snapshots. The reviewers' own sessions are not included.

Token totals are not evidence of productivity, quality or provider efficiency.

## WHR-93-2026-10-20e: Claude Code pasted nutrition label reader v3 PR 1, unexplained-bound round

Same subagent and transcript as WHR-93-2026-10-20a, resumed for the re-review of #280 at `ec88a340`. The round adds:
- the structural unexplained-bound rule (a closed bound vocabulary and per-row text spans, with orphan mark lines making both adjacent rows unread);
- the same rule on serving and pack lines;
- note lines as unbound;
- the narrowed allow-list item 8;
- one full gate run and dev-set run.

Runs from `2026-10-20T08:53:36Z` (the end of WHR-93-2026-10-20d) to `2026-10-20T09:10:20Z`, just before this ledger edit.

Pricing: the 11 October 2026 rates, as in WHR-93-2026-10-19b, not re-checked on the day. API-equivalent comparison under a Claude subscription, not a charge.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Pasted label reader v3 PR 1 unexplained-bound round (#93), implementation subagent | 16,768,481 (16,161,128) | 607,291 | ≥ 1,553 (lower bound) | ≥ 16,770,034 | $6.30 (lower bound) |

Boundary: `2026-10-20T08:53:36Z` → `2026-10-20T09:10:20Z` (`phase_usage.py --format claude --since … --until …`). Cache writes: 607,291 5-minute, 0 1-hour. Exact API-equivalent USD 6.2999886. The output count is as the transcript records it and is likely a lower bound, because messages record streaming-time snapshots. The reviewers' own sessions are not included.

Token totals are not evidence of productivity, quality or provider efficiency.

## WHR-93-2026-10-20f: Claude Code pasted nutrition label reader v3 PR 1, span round

Same subagent and transcript as WHR-93-2026-10-20a, resumed for the fourth review of #280 at `8e4b88b3`:
- spans end only at a recognised row label;
- any line carrying an unexplained token that does not become a recognised row leaves the rows on both sides unread;
- spans are tokenised joined;
- a token line after a serving or pack line leaves it not read;
- vocabulary additions;
- one full gate run and dev-set run.

Runs from `2026-10-20T09:10:20Z` (the end of WHR-93-2026-10-20e) to `2026-10-20T09:29:11Z`, just before this ledger edit.

Pricing: the 11 October 2026 rates, as in WHR-93-2026-10-19b, not re-checked on the day. API-equivalent comparison under a Claude subscription, not a charge.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Pasted label reader v3 PR 1 span round (#93), implementation subagent | 17,918,076 (17,232,225) | 685,787 | ≥ 565 (lower bound) | ≥ 17,918,641 | $6.89 (lower bound) |

Boundary: `2026-10-20T09:10:20Z` → `2026-10-20T09:29:11Z` (`phase_usage.py --format claude --since … --until …`). Cache writes: 685,787 5-minute, 0 1-hour. Exact API-equivalent USD 6.886936 at the recorded counts. The output count is a lower bound, not a measurement: rechecked on review, the transcript's 56 usage entries in this window (26 messages) record only 549 to 565 output tokens, because each entry is a streaming-time snapshot taken before the reply completes, and the true output cannot be recovered from the transcript. The total and the API-equivalent figure are therefore lower bounds too. The reviewers' own sessions are not included.

Token totals are not evidence of productivity, quality or provider efficiency.

## WHR-93-2026-10-20g: Claude Code pasted nutrition label reader v3 PR 1, wrapped-label round

Same subagent and transcript as WHR-93-2026-10-20a, resumed for the fifth review of #280 at `629c1f37`. This round:
- makes a wrapped, merged row label a span boundary, with the non-regression span helper aligned;
- charges a value line's mark to its own row only;
- records the known limit for English footers;
- marks the output count of WHR-93-2026-10-20f as a lower bound;
- covers one full gate run and one dev-set run.

It runs from `2026-10-20T09:29:11Z` (the end of WHR-93-2026-10-20f) to `2026-10-20T09:45:42Z`, just before this ledger edit.

Pricing: the 11 October 2026 rates, as in WHR-93-2026-10-19b, not re-checked on the day. API-equivalent comparison under a Claude subscription, not a charge.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Pasted label reader v3 PR 1 wrapped-label round (#93), implementation subagent | 17,467,845 (16,751,816) | 715,973 | ≥ 2,777 (lower bound) | ≥ 17,470,622 | $6.99 (lower bound) |

Boundary: `2026-10-20T09:29:11Z` → `2026-10-20T09:45:42Z` (`phase_usage.py --format claude --since … --until …`). Cache writes: 715,973 5-minute, 0 1-hour. Exact API-equivalent USD 6.9859922 at the recorded counts. The output count is a lower bound: each transcript entry records a streaming-time snapshot, so the true output cannot be recovered from the transcript, and the total and the API-equivalent figure are lower bounds too. The reviewers' own sessions are not included.

Token totals are not evidence of productivity, quality or provider efficiency.

## WHR-93-2026-10-20h: Claude Code pasted nutrition label reader v3 PR 2

One implementation subagent, its own transcript (`subagents/agent-a65d4df3d1dc56830.jsonl`), for reader v3 PR 2 (`docs/pasted-nutrition-label-reader-v3.md` section 8, item 2):
- the carried-over fixes from the final review of #280 (duplicate rows counted over unread rows, values printed before their label, and the lower-bound marks on WHR-93-2026-10-20a to 20e);
- the stacked sequence rule and template order, partial reading, `too_little_read` and the ambiguous-number rule;
- "Printed but not read" on Confirm;
- the mutation suite with the pinned residual risk, and the stacked and `too_little_read` tests;
- the dev-set run outside the repository and one full gate run.

Runs from the phase's start (`2026-10-20T10:00:13Z`, captured with `date -u`) to `2026-10-20T10:47:49Z`, just before this ledger edit.

Pricing: the 11 October 2026 rates, as in WHR-93-2026-10-19b, not re-checked on the day. API-equivalent comparison under a Claude subscription, not a charge.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Pasted label reader v3 PR 2 (#93), implementation subagent | 32,782,513 (32,468,561) | 313,710 | ≥ 27,962 (lower bound) | ≥ 32,810,475 | $8.62 (lower bound) |

Boundary: `2026-10-20T10:00:13Z` → `2026-10-20T10:47:49Z` (`phase_usage.py --format claude --since … --until …`). Cache writes: 313,710 5-minute, 0 1-hour. Exact API-equivalent USD 8.6224702 at the recorded counts. The output count is a lower bound: 105 of the 121 messages in this window record at most 32 output tokens, the sign of streaming-time snapshots, so the true output cannot be recovered from the transcript, and the total and the API-equivalent figure are lower bounds too. Reviews run after this point are not included.

Token totals are not evidence of productivity, quality or provider efficiency.

## WHR-93-2026-10-20i: Claude Code pasted nutrition label reader v3 PR 3

One implementation subagent, its own transcript (`subagents/agent-a44ae73c74fed5a89.jsonl`), for reader v3 PR 3 (`docs/pasted-nutrition-label-reader-v3.md` section 8, item 3):
- the seven items carried over from the review and journey QA of #281;
- flattened lines, the basis in the energy line, bilingual tables and the complete-panels decline, with their copy;
- the mutation suite extended to the flattened and bilingual layouts, with every tally pinned;
- section 8.3 of the design;
- the dev-set run outside the repository and one full gate run.

Runs from the phase's start (`2026-10-20T11:20:27Z`, captured with `date -u`) to `2026-10-20T12:14:07Z`, just before this ledger edit.

Pricing: the 11 October 2026 rates, as in WHR-93-2026-10-19b, not re-checked on the day. API-equivalent comparison under a Claude subscription, not a charge.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Pasted label reader v3 PR 3 (#93), implementation subagent | 59,992,214 (59,577,249) | 414,621 | ≥ 84,728 (lower bound) | ≥ 60,076,942 | $15.68 (lower bound) |

Boundary: `2026-10-20T11:20:27Z` onwards (`phase_usage.py --format claude --since …`), measured at `2026-10-20T12:14:07Z`. Cache writes: 414,621 5-minute, 0 1-hour. Exact API-equivalent USD 15.6844908 at the recorded counts. The output count is a lower bound: 314 of the 372 messages in this window record at most 32 output tokens, the sign of streaming-time snapshots. The true output cannot be recovered from the transcript, so the total and the API-equivalent figure are lower bounds too. The coordinator's usage, and any reviews run after this point, are not included.

Token totals are not evidence of productivity, quality or provider efficiency.

## WHR-93-2026-10-20j: Claude Code pasted nutrition label reader v3 PR 3, decision 23 and review round

Same subagent and transcript as WHR-93-2026-10-20i, continued. It covers:
- the first round's ledger edit, commits, push and PR (outside the first row);
- decision 23 (a basis printed only in the energy line declines with a hint);
- the four findings of the invariant review of #283;
- the owner's transcription correction (outside the repository);
- the dev-set rerun and one full gate run.

Runs from `2026-10-20T12:14:07Z` (the end of the first row) to `2026-10-20T12:43:21Z`, just before this ledger edit. The reviewers' and QA agents' usage is outside the row.

Pricing: the 11 October 2026 rates, as in WHR-93-2026-10-19b, not re-checked on the day. API-equivalent comparison under a Claude subscription, not a charge.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Pasted label reader v3 PR 3 decision 23 and review round (#93), implementation subagent | 36,796,070 (35,693,547) | 1,102,371 | ≥ 30,041 (lower bound) | ≥ 36,826,111 | $13.25 (lower bound) |

Boundary: `2026-10-20T12:14:07Z` → `2026-10-20T12:43:21Z` (`phase_usage.py --format claude --since …`). Cache writes: 1,102,371 5-minute, 0 1-hour. Exact API-equivalent USD 13.2519924 at the recorded counts. The output count is a lower bound: 126 of the 161 messages in this window record at most 32 output tokens (streaming-time snapshots), so the total and the API-equivalent figure are lower bounds too.

Token totals are not evidence of productivity, quality or provider efficiency.

## WHR-93-2026-10-20k: Claude Code pasted nutrition label reader v3 PR 3, journey QA round

Same subagent and transcript, continued. It covers:
- the previous round's ledger edit, commits, push and PR update;
- the two journey QA findings on #283 (energy brackets on a first row, flavour headings between panels);
- the dev-set rerun and one full gate run.

Runs from `2026-10-20T12:43:21Z` to `2026-10-20T12:53:58Z`, just before this ledger edit. Pricing as in WHR-93-2026-10-20i; API-equivalent comparison, not a charge.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Pasted label reader v3 PR 3 journey QA round (#93), implementation subagent | 15,831,361 (15,798,210) | 33,089 | ≥ 1,929 (lower bound) | ≥ 15,833,290 | $3.36 (lower bound) |

Boundary: `phase_usage.py --format claude --since 2026-10-20T12:43:21Z`. Cache writes: 33,089 5-minute, 0 1-hour. Exact API-equivalent USD 3.363915 at the recorded counts. The output count is a lower bound: 66 of the 69 messages in this window record at most 32 output tokens, so the total and the API-equivalent figure are lower bounds too.

Token totals are not evidence of productivity, quality or provider efficiency.

## WHR-93-2026-10-20l: Claude Code pasted nutrition label reader v3 PR 3, re-review round

Same subagent and transcript, continued. It covers:
- the previous round's ledger edit, commits, push and PR update;
- the four findings of the re-review of `67ca1de7`;
- the dev-set rerun and one full gate run.

Runs from `2026-10-20T12:53:58Z` to `2026-10-20T13:56:58Z`, just before this ledger edit; much of the window was waiting on the gates. Pricing as in WHR-93-2026-10-20i; API-equivalent comparison, not a charge.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Pasted label reader v3 PR 3 re-review round (#93), implementation subagent | 19,387,664 (18,733,055) | 654,531 | ≥ 9,658 (lower bound) | ≥ 19,397,322 | $7.21 (lower bound) |

Boundary: `phase_usage.py --format claude --since 2026-10-20T12:53:58Z`. Cache writes: 654,531 5-minute, 0 1-hour. Exact API-equivalent USD 7.212738 at the recorded counts. The output count is a lower bound: 58 of the 71 messages in this window record at most 32 output tokens, so the total and the API-equivalent figure are lower bounds too.

Token totals are not evidence of productivity, quality or provider efficiency.

## WHR-93-2026-10-20m: Claude Code pasted nutrition label reader v3 PR 3, second re-review round

Same subagent and transcript, continued. It covers:
- the previous round's ledger edit, commits, push and PR update;
- the three findings of the re-review of `089fdf36` (serving and pack numbers cut at a separator, pack counts on a serving line, gram and millilitre spellings);
- the dev-set rerun and one full gate run.

Runs from `2026-10-20T13:56:58Z` to `2026-10-20T14:23:01Z`, just before this ledger edit. Pricing as in WHR-93-2026-10-20i; API-equivalent comparison, not a charge.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Pasted label reader v3 PR 3 second re-review round (#93), implementation subagent | 16,541,570 (15,860,878) | 680,634 | ≥ 2,323 (lower bound) | ≥ 16,543,893 | $6.62 (lower bound) |

Boundary: `phase_usage.py --format claude --since 2026-10-20T13:56:58Z`. Cache writes: 680,634 5-minute, 0 1-hour. Exact API-equivalent USD 6.6220376 at the recorded counts. The output count is a lower bound: 56 of the 59 messages in this window record at most 32 output tokens, so the total and the API-equivalent figure are lower bounds too.

Token totals are not evidence of productivity, quality or provider efficiency.

## WHR-93-2026-10-20n: Claude Code pasted nutrition label reader v3 PR 3, focused re-review round

Same subagent and transcript, continued. It covers:
- the previous round's ledger edit, commits, push and PR update;
- the four findings of the focused re-review of `e51f7940` (flattened pack counts, multiplied servings, count words, conflict warnings);
- the dev-set rerun and one full gate run.

Runs from `2026-10-20T14:23:01Z` to `2026-10-20T14:39:20Z`, just before this ledger edit. Pricing as in WHR-93-2026-10-20i; API-equivalent comparison, not a charge.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Pasted label reader v3 PR 3 focused re-review round (#93), implementation subagent | 15,948,952 (15,239,340) | 709,558 | ≥ 5,735 (lower bound) | ≥ 15,954,687 | $6.71 (lower bound) |

Boundary: `phase_usage.py --format claude --since 2026-10-20T14:23:01Z`. Cache writes: 709,558 5-minute, 0 1-hour. Exact API-equivalent USD 6.710574 at the recorded counts. The output count is a lower bound: 48 of the 55 messages in this window record at most 32 output tokens, so the total and the API-equivalent figure are lower bounds too.

Token totals are not evidence of productivity, quality or provider efficiency.

## WHR-93-2026-10-20o: Claude Code pasted nutrition label reader v3 PR 3, second focused re-review round

Same subagent and transcript, continued. It covers:
- the previous round's ledger edit, commits, push and PR update;
- the three findings of the focused re-review of `4ba790d5` (pack counts after servings-per phrases, footnote asterisks, folded full-width serving numbers);
- the dev-set rerun and one full gate run.

Runs from `2026-10-20T14:39:20Z` to `2026-10-20T14:54:28Z`, just before this ledger edit. Pricing as in WHR-93-2026-10-20i; API-equivalent comparison, not a charge.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Pasted label reader v3 PR 3 second focused re-review round (#93), implementation subagent | 12,905,571 (12,175,140) | 730,387 | ≥ 2,557 (lower bound) | ≥ 12,908,128 | $6.14 (lower bound) |

Boundary: `phase_usage.py --format claude --since 2026-10-20T14:39:20Z`. Cache writes: 730,387 5-minute, 0 1-hour. Exact API-equivalent USD 6.138279 at the recorded counts. The output count is a lower bound: 40 of the 41 messages in this window record at most 32 output tokens, so the total and the API-equivalent figure are lower bounds too.

Token totals are not evidence of productivity, quality or provider efficiency.

## WHR-93-2026-10-20p: Claude Code pasted nutrition label reader v3 PR 4

One implementation subagent, its own transcript (`subagents/agent-a5627c2aea40671fd.jsonl`), for reader v3 PR 4 (`docs/pasted-nutrition-label-reader-v3.md` section 8.4):
- stage 1, the design amendment (section 8.4, decisions 24 to 26) and its architecture gate re-check changes;
- the five lows carried from PR 3's final review;
- the unheaded table, asserted bases, `label-arithmetic-checks-v2`, manifest v2 and its dispatcher, the basis sheet, Chosen by you and Change;
- the gate's 24 contract tests, the app-level sheet journey, the dev-set run outside the repository and one full gate run.

Runs from the phase's start (`2026-10-20T15:00:56Z`, captured with `date -u`) to `2026-10-20T16:26:49Z`, just before this ledger edit.

Pricing: the 11 October 2026 rates, as in WHR-93-2026-10-19b, not re-checked on the day. API-equivalent comparison under a Claude subscription, not a charge.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Pasted label reader v3 PR 4 (#93), implementation subagent | 82,319,264 (80,192,558) | 2,126,280 | ≥ 74,507 (lower bound) | ≥ 82,393,771 | $28.16 (lower bound) |

Boundary: `phase_usage.py --format claude --since 2026-10-20T15:00:56Z`, measured at `2026-10-20T16:26:49Z`. Cache writes: 2,126,280 5-minute, 0 1-hour. Exact API-equivalent USD 28.1617556 at the recorded counts. The output count is a lower bound: 364 of the 430 messages in this window record at most 32 output tokens, the sign of streaming-time snapshots, so the total and the API-equivalent figure are lower bounds too. The coordinator's usage and its architecture gate re-check, and any later review, are not included.

Token totals are not evidence of productivity, quality or provider efficiency.

## WHR-93-2026-10-20q: Claude Code pasted nutrition label reader v3 PR 4, review and journey QA fix round

Same subagent and transcript as WHR-93-2026-10-20p, resumed for the invariant review and journey QA findings on #284: Confirm's pinned bar and the Fortified? picker at accessibility sizes (#282), the two-columns-without-serving-size copy, Current choice contrast, the G5 tests and copy, the percentage narrowing, the 8.4.6 alignment, the bare tilde, `at` re-stamping, a failed Change, tests for each, the dev-set run and one full gate run.

Runs from the round's start (`2026-10-20T16:59:27Z`, captured with `date -u`) to `2026-10-20T17:12:50Z`, just before this ledger edit.

Pricing: re-checked on 21 October 2026 (local date) against Anthropic's official pricing page for Claude Opus 5.5: USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output, unchanged from the 11 October 2026 rates used in WHR-93-2026-10-20p. API-equivalent comparison under a Claude subscription, not a charge.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Pasted label reader v3 PR 4 fix round (#93), implementation subagent | 25,719,411 (25,661,547) | 57,784 | ≥ 7,173 (lower bound) | ≥ 25,726,584 | $5.57 (lower bound) |

Boundary: `phase_usage.py --format claude --since 2026-10-20T16:59:27Z --until 2026-10-20T17:12:50Z`. Cache writes: 57,784 5-minute, 0 1-hour. Exact API-equivalent USD 5.5650094 at the recorded counts. The output count is a lower bound: 64 of the 86 messages in this window record at most 32 output tokens, so the total and the API-equivalent figure are lower bounds too. The reviewers' and QA agents' usage is not included.

Token totals are not evidence of productivity, quality or provider efficiency.

## WHR-93-2026-10-20r: Claude Code pasted nutrition label reader v3 PR 4, final review round

Same subagent and transcript as WHR-93-2026-10-20p, resumed for the final re-review and journey QA notes on #284: the choice time compared in whole milliseconds with a save-and-reopen test on both stores, the serving-size-not-in-g-or-ml copy, the short reason beside a disabled pinned Log, no empty "Before you log", the hint's styling, a failed choice never silent, the Change sheet's note, the doc, one full gate run and the dev-set run.

Runs from the round's start (`2026-10-20T17:32:44Z`, captured with `date -u`) to `2026-10-20T17:43:35Z`, just before this ledger edit.

Pricing: the Claude Opus 5.5 rates re-checked on the official pricing page on 21 October 2026 (WHR-93-2026-10-20q), unchanged. API-equivalent comparison under a Claude subscription, not a charge.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Pasted label reader v3 PR 4 final review round (#93), implementation subagent | 17,321,609 (17,291,160) | 30,399 | ≥ 4,274 (lower bound) | ≥ 17,325,883 | $3.70 (lower bound) |

Boundary: `phase_usage.py --format claude --since 2026-10-20T17:32:44Z --until 2026-10-20T17:43:35Z`. Cache writes: 30,399 5-minute, 0 1-hour. Exact API-equivalent USD 3.695907 at the recorded counts. The output count is a lower bound: 41 of the 51 messages in this window record at most 32 output tokens, so the total and the API-equivalent figure are lower bounds too. The reviewers' and QA agents' usage is not included.

Token totals are not evidence of productivity, quality or provider efficiency.

## WHR-93-2026-10-21a: Claude Code pasted nutrition label reader v3 freeze (step 5a)

One implementation subagent, its own transcript (`subagents/agent-a52730ba6529ab9db.jsonl`), for reader v3 step 5a (`docs/pasted-nutrition-label-reader-v3.md` section 12): the freeze of parser v3, `taiwan-row-aliases-v1`, checks v2, serving v3 and manifest v2 with `ReaderV3FreezeTests`, the fresh-set protocol (12.2), the carry-overs from the final review of #284 and one full gate run. No label was collected and nothing ran on real data.

Runs from the phase's start (`2026-10-20T17:56:32Z`, captured with `date -u`) to `2026-10-20T18:30:35Z`, just before this ledger edit.

Pricing: re-checked on 21 October 2026 (local date) against Anthropic's official pricing page for Claude Opus 5.5: USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output, unchanged. API-equivalent comparison under a Claude subscription, not a charge.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Pasted label reader v3 freeze (#93), implementation subagent | 19,905,582 (19,416,501) | 488,899 | ≥ 15,725 (lower bound) | ≥ 19,921,307 | $6.64 (lower bound) |

Boundary: `phase_usage.py --format claude --since 2026-10-20T17:56:32Z --until 2026-10-20T18:30:35Z` on the subagent transcript alone. Cache writes: 488,899 5-minute, 0 1-hour. Exact API-equivalent USD 6.6430232 at the recorded counts. The output count is a lower bound: 133 of the 164 messages in this window record at most 32 output tokens (streaming snapshots), so the total and the API-equivalent figure are lower bounds too. The orchestrating session and any reviewers are not included.

Token totals are not evidence of productivity, quality or provider efficiency.

## WHR-93-2026-10-21b: Claude Code pasted nutrition label reader v3 freeze, review round

Same subagent and transcript as WHR-93-2026-10-21a, continued for the review of #286: the first round's ledger edit, commit, push and pull request (after that row's boundary), then the review fixes. Pin 2 filtered to the frozen versions; the re-pin rules (a new version beside a frozen one, a new parser file, comment-only changes); the harness's reading and binding files pinned; the run harness and scorer committed as opt-in steps (`FreshSet/`) with synthetic tests; the protocol's unit table, scoring, calculated values, seal-2 finality, reruns, the device basis rule, residual errors, `other` notes and a transcriber who never sees the pasted text; one full gate run.

Runs from `2026-10-20T18:30:36Z` (one second after WHR-93-2026-10-21a's end) to `2026-10-20T18:54:46Z`, just before this ledger edit.

Pricing: the Claude Opus 5.5 rates re-checked on the official pricing page on 21 October 2026 (WHR-93-2026-10-21a), unchanged. API-equivalent comparison under a Claude subscription, not a charge.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Pasted label reader v3 freeze review round (#93), implementation subagent | 15,343,536 (14,901,321) | 442,117 | ≥ 20,139 (lower bound) | ≥ 15,363,675 | $5.59 (lower bound) |

Boundary: `phase_usage.py --format claude --since 2026-10-20T18:30:36Z` on the subagent transcript alone, taken at `2026-10-20T18:54:46Z`. Cache writes: 442,117 5-minute, 0 1-hour. Exact API-equivalent USD 5.5940212 at the recorded counts. The output count is a lower bound: 79 of the 91 messages in this window record at most 32 output tokens (streaming snapshots), so the total and the API-equivalent figure are lower bounds too. The reviewers' usage is not included.

Token totals are not evidence of productivity, quality or provider efficiency.

## WHR-93-2026-10-21c: Claude Code pasted nutrition label reader v3 freeze, rebase and scorer round

Same subagent and transcript as WHR-93-2026-10-21a, continued after #284 merged. Covers:
- the end of the previous round (its ledger edit, commit and push);
- the rebase of the freeze commits onto `main`, with the freeze tests rerun;
- the scorer fixes from the re-review of #286: the salt operand in grams; unrecognised cells matched by normalised label; values outside the tables recorded verbatim; the serving size scored without a canonical unit; the run-log audit; the git-checkout test; `PastedLabelManifest.swift` pinned; the seal-2 hash on the review page; the burden filtered to the stored column; a calculated kcal or sodium compared with a printed but unread one; columns that share a basis;
- one full gate run.

Runs from `2026-10-20T18:54:47Z` to `2026-10-20T19:22:33Z`, just before this ledger edit.

Pricing: the Claude Opus 5.5 rates re-checked on the official pricing page on 21 October 2026 (WHR-93-2026-10-21a), unchanged. API-equivalent comparison under a Claude subscription, not a charge.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Pasted label reader v3 freeze rebase and scorer round (#93), implementation subagent | 14,529,670 (13,683,040) | 846,554 | ≥ 6,866 (lower bound) | ≥ 14,536,536 | $7.11 (lower bound) |

Boundary: `phase_usage.py --format claude --since 2026-10-20T18:54:47Z` on the subagent transcript alone, taken at `2026-10-20T19:22:33Z`. Cache writes: 846,554 5-minute, 0 1-hour. Exact API-equivalent USD 7.107002 at the recorded counts. The output count is a lower bound: 62 of the 75 messages in this window record at most 32 output tokens (streaming snapshots), so the total and the API-equivalent figure are lower bounds too. The reviewers' usage is not included.

Token totals are not evidence of productivity, quality or provider efficiency.

## WHR-93-2026-10-21d: Claude Code pasted nutrition label reader v3 freeze, equivalence round

Same subagent and transcript as WHR-93-2026-10-21a. This round covers the end of the previous round (ledger edit, commit, rebase push, retarget, PR body) and the coordinator's decisions on the re-review of #286 at `84dca9cf`:
- closed comparator and unit equivalence tables in the scorer;
- a calculated value gated only by its operand, with calculated vs printed reported as a discrepancy and the unread printed target counted in the burden;
- printed targets marked `outside_table` never compared;
- same-basis positional matching over amount columns only;
- label normalisation for colons, row markers and unit groups;
- the serving count and weight rule;
- a decimal comma read as a point only off Taiwan rows;
- one full gate run.

Runs from `2026-10-20T19:22:34Z` to `2026-10-20T19:40:34Z`, just before this ledger edit.

Pricing: the Claude Opus 5.5 rates re-checked on the official pricing page on 21 October 2026 (WHR-93-2026-10-21a), unchanged. API-equivalent comparison under a Claude subscription, not a charge.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Pasted label reader v3 freeze equivalence round (#93), implementation subagent | 10,639,030 (10,168,070) | 470,910 | ≥ 1,050 (lower bound) | ≥ 10,640,080 | $4.41 (lower bound) |

Boundary: `phase_usage.py --format claude --since 2026-10-20T19:22:34Z` on the subagent transcript alone, taken at `2026-10-20T19:40:34Z`. Cache writes: 470,910 5-minute, 0 1-hour. Exact API-equivalent USD 4.409364 at the recorded counts. The output count is a lower bound: 41 of the 48 messages in this window record at most 32 output tokens (streaming snapshots), so the total and the API-equivalent figure are lower bounds too. The reviewers' usage is not included.

Token totals are not evidence of productivity, quality or provider efficiency.

## WHR-93-2026-10-21e: Claude Code pasted nutrition label reader v3 freeze, comma round

Same subagent and transcript as WHR-93-2026-10-21a. Covers the end of the previous round (ledger edit, commit, push, PR body and report) and the focused review of #286 at `56d8f2b3`:
- the scorer reads printed and read numbers with the reader's own per-row comma rule (`ParseStateV3.isAmbiguousNumber`), with a parity test against the reader on synthetic rows;
- a label that normalises to nothing never matches;
- `Cal` maps to the reader's `cal`, after a probe showed the reader binds it on unrecognised rows in a table that reaches Confirm;
- one full gate run.

Runs from `2026-10-20T19:40:35Z` to `2026-10-20T19:56:18Z`, just before this ledger edit.

Pricing: the Claude Opus 5.5 rates re-checked on the official pricing page on 21 October 2026 (WHR-93-2026-10-21a), unchanged. API-equivalent comparison under a Claude subscription, not a charge.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Pasted label reader v3 freeze comma round (#93), implementation subagent | 14,200,475 (14,157,977) | 42,438 | ≥ 2,440 (lower bound) | ≥ 14,202,915 | $3.09 (lower bound) |

Boundary: `phase_usage.py --format claude --since 2026-10-20T19:40:35Z` on the subagent transcript alone, taken at `2026-10-20T19:56:18Z`. Cache writes: 42,438 5-minute, 0 1-hour. Exact API-equivalent USD 3.0928254 at the recorded counts. The output count is a lower bound: 42 of the 55 messages in this window record at most 32 output tokens (streaming snapshots), so the total and the API-equivalent figure are lower bounds too. The reviewers' usage is not included.

Token totals are not evidence of productivity, quality or provider efficiency.

## WHR-285-2026-10-23a: Claude Code Food details sheet fixes (#285, #276)

One implementation subagent, its own transcript (`subagents/agent-a1a23672b1637b119.jsonl`), for the Food details sheet opened from Confirm: the sheet extracted into `FoodDetailsForm` with a `FoodDetailsDraft`, pickers that stack title above a wrapping value at accessibility text sizes, a visible reason label with Return finishing the field, Apply closing the sheet with a confirmation on Confirm announced to VoiceOver, view-model and hosted render tests, a partial simulator walk at the largest text size and one full gate run.

Runs from the phase's start (`2026-10-22T17:05:44Z`, captured with `date -u`) to `2026-10-22T17:30:48Z`, just before this ledger edit.

Pricing: re-checked on 23 October 2026 (local date) against Anthropic's official pricing page for Claude Opus 5.5: USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output, unchanged. API-equivalent comparison under a Claude subscription, not a charge.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Food details sheet fixes (#285, #276), implementation subagent | 21,363,543 (21,020,982) | 342,333 | ≥ 14,241 (lower bound) | ≥ 21,377,784 | $6.20 (lower bound) |

Boundary: `phase_usage.py --format claude --since 2026-10-22T17:05:44Z --until 2026-10-22T17:30:48Z` on the subagent transcript alone. Cache writes: 342,333 5-minute, 0 1-hour. Exact API-equivalent USD 6.2015934 at the recorded counts. The output count is a lower bound: 166 of the 249 messages in this window record at most 32 output tokens (streaming snapshots), so the total and the API-equivalent figure are lower bounds too. The orchestrating session and any reviewers are not included.

Token totals are not evidence of productivity, quality or provider efficiency.

## WHR-285-2026-10-23b: Claude Code Food details sheet fixes, journey QA fix round

Same subagent and transcript as WHR-285-2026-10-23a. Covers the end of the first round (its ledger edit, commit, push and PR #293) and the fixes from the invariant review and journey QA of #293: one normalised reason text shared by the field and the draft (pasted line breaks collapse to single spaces, any inserted line break ends editing, Return over a selection keeps the text); the refusal cleared when the answers change; "Correct food details" after Apply on a new entry; visible labels on the sheet's text fields and sentence-case values; the applied flag reset whenever the correction is gone; view-model tests, a hosted UITextView test of paste and Return; one full gate run.

Runs from `2026-10-22T17:30:49Z` (one second after WHR-285-2026-10-23a's end) to `2026-10-22T18:06:12Z`, just before this ledger edit.

Pricing: the Claude Opus 5.5 rates re-checked on the official pricing page on 23 October 2026 (WHR-285-2026-10-23a), unchanged. API-equivalent comparison under a Claude subscription, not a charge.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Food details sheet journey QA fix round (#285, #276), implementation subagent | 12,428,224 (12,062,989) | 365,165 | ≥ 10,198 (lower bound) | ≥ 12,438,422 | $4.44 (lower bound) |

Boundary: `phase_usage.py --format claude --since 2026-10-22T17:30:49Z --until 2026-10-22T18:06:12Z` on the subagent transcript alone. Cache writes: 365,165 5-minute, 0 1-hour. Exact API-equivalent USD 4.4426628 at the recorded counts. The output count is a lower bound: 59 of the 72 messages in this window record at most 32 output tokens (streaming snapshots), so the total and the API-equivalent figure are lower bounds too. The orchestrating session and the reviewers are not included.

Token totals are not evidence of productivity, quality or provider efficiency.

## WHR-288-2026-10-23a: Claude Code fibre on Today, Food Log and the Health report

One implementation subagent, its own transcript (`subagents/agent-a5d20ce9d01ad07f8.jsonl`), for #288. It covers the owner-approved contract amendments (phase 4 F10, the phase 6 Home amendment, `health-food-and-water-v1.md` v1.2 with decisions 8 and 9), the README update, the implementation, the tests, a simulator render check and one full gate run. The earlier stop-and-report pass of the same subagent (2026-10-22T17:05:44Z to 17:07:20Z, before the owner's approval) is outside this boundary.

Runs from the phase's start (`2026-10-22T17:07:20Z`, captured with `date -u` after the approval arrived) to `2026-10-22T17:30:22Z`, just before this ledger edit. Boundary times are UTC; the owner decisions are dated by the local calendar (UTC+8), where these UTC times fall on 23 October 2026, which is why the docs say 23 October while the boundary says 22 October.

Pricing: re-checked on 23 October 2026 (local date) against Anthropic's official pricing page for Claude Opus 5.5: USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output, unchanged. API-equivalent comparison under a Claude subscription, not a charge.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Fibre visibility (#288), implementation subagent | 11,546,895 (11,400,648) | 146,109 | ≥ 3,001 (lower bound) | ≥ 11,549,896 | $3.07 (lower bound) |

Boundary: `phase_usage.py --format claude --since 2026-10-22T17:07:20Z --until 2026-10-22T17:30:22Z` on the subagent transcript alone. Cache writes: 146,109 5-minute, 0 1-hour. Exact API-equivalent USD 3.0712466 at the recorded counts. The output count is a lower bound: 112 of the 122 messages in this window record at most 32 output tokens (streaming snapshots), so the total and the API-equivalent figure are lower bounds too. The orchestrating session and any reviewers are not included.

Token totals are not evidence of productivity, quality or provider efficiency.

## WHR-288-2026-10-23b: Claude Code fibre visibility, review round

This is the same subagent and transcript as WHR-288-2026-10-23a. It covers the end of the first round (that row's ledger edit, the commit, the push and PR #292) and then the review round for #292:
- "Unknown" now stays one word in the five-column strip at standard sizes and stacks at accessibility sizes, with a render test;
- a test that pins fibre in the strip keys the report reader uses;
- a real-ledger test for water plus a food without fibre (a known 0 g, so "0 g+", and an incomplete report day);
- the policy identifier is now explained in the contract;
- the UTC versus local dates are explained in the ledger;
- one full gate run.

The round runs from `2026-10-22T17:30:23Z` (one second after WHR-288-2026-10-23a's end) to `2026-10-22T18:06:08Z`, just before this ledger edit. These times are UTC, which is 23 October local time (UTC+8).

Pricing uses the Claude Opus 5.5 rates re-checked on the official pricing page on 23 October 2026 local time (WHR-288-2026-10-23a), which are unchanged. This is an API-equivalent comparison under a Claude subscription, not a charge.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Fibre visibility review round (#288), implementation subagent | 7,145,970 (6,674,402) | 471,508 | ≥ 895 (lower bound) | ≥ 7,146,865 | $3.71 (lower bound) |

Boundary: `phase_usage.py --format claude --since 2026-10-22T17:30:23Z --until 2026-10-22T18:06:08Z` on the subagent transcript alone. Cache writes were 471,508 5-minute and 0 1-hour. The exact API-equivalent is USD 3.7105604 at the recorded counts. The output count is a lower bound: 40 of the 44 messages in this window record at most 32 output tokens (streaming snapshots), so the total and the API-equivalent figure are lower bounds too. The orchestrating session and the reviewers are not included.

## WHR-287-2026-10-23a: Claude Code food daily export contract v1 (#287)

One Claude Code session (`24b00822-0d01-424f-8a4a-844576d995cb`) with its subagents: two read-only mapping agents (food document, Drive pipeline), three architecture-gate passes (one blocked, one interrupted by a restart, one passed with corrections) and the drafting of `docs/food-daily-export-contract-v1.md`, the egress amendment and the owner decisions D1 to D3. Design discussion with the owner is inside the boundary. No production code.

Runs for the whole session, from its first message (`2026-10-22T04:50:16Z`) to `2026-10-23T04:38:48Z`, just before this ledger edit. No phase boundary was captured at the start; the session contains only this work, so whole-session usage is the boundary.

Pricing: Claude Opus 5.5 at USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output, as recorded in WHR-93-2026-10-21a. Base input, cache read and output agree with the Claude API skill's model table (cached 6 October 2026); cache-write rates were not re-checked on 23 October. API-equivalent comparison under a Claude subscription, not a charge.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Food daily export contract v1 (#287), session and subagents | 13,065,356 (12,351,561) | 713,503 | 45,483 | 13,110,839 | $7.93 |

Boundary: `phase_usage.py --format claude --include-subagents` (whole session), taken at `2026-10-23T04:38:48Z`. Cache writes: 386,612 5-minute, 326,891 1-hour. Exact API-equivalent USD 7.9293282 at the recorded counts. Output may be undercounted where streaming snapshots record partial counts; this was not checked. The interrupted gate pass is included as far as its transcript reached.

Token totals are not evidence of productivity, quality or provider efficiency.

## WHR-93-2026-10-23a: Claude Code pasted nutrition label reader v3 fresh-set Amendment 3

Same subagent and transcript as WHR-93-2026-10-21a, resumed for Amendment 3 (`docs/pasted-nutrition-label-reader-v3.md` 12.2.5 and 12.2.8, owner decisions of 23 October 2026): compound bilingual units in the scorer's unit table, the transcription form and scoring of a non-numeric marker cell, synthetic tests, the scorer re-pin and one full gate run. Nothing in the private folder was read.

Runs from the phase's start (`2026-10-23T06:02:29Z`, captured with `date -u`) to `2026-10-23T06:22:34Z`, just before this ledger edit.

Pricing: re-checked on 23 October 2026 against Anthropic's official pricing page for Claude Opus 5.5: USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output, unchanged. API-equivalent comparison under a Claude subscription, not a charge.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Pasted label reader v3 fresh-set Amendment 3 (#93), implementation subagent | 11,106,329 (10,547,899) | 558,388 | 12,861 | 11,119,190 | $5.16 |

Boundary: `phase_usage.py --format claude --since 2026-10-23T06:02:29Z` on the subagent transcript alone, taken at `2026-10-23T06:22:34Z`. Cache writes: 558,388 5-minute, 0 1-hour. Exact API-equivalent USD 5.1589078 at the recorded counts. None of the 38 messages in this window records 32 output tokens or fewer, so the output count is not marked as a lower bound. The coordinator's and reviewers' usage is not included.

Token totals are not evidence of productivity, quality or provider efficiency.

## WHR-93-2026-10-24a: Claude Code pasted nutrition label release PR (step 5 of #93)

A fresh subagent preparing the release PR of `docs/pasted-nutrition-label-v1.md` section 8.6 item 5: the release-check results file of counts (`docs/pasted-nutrition-label-reader-v3-release-check.md`), the `docs/releases/unreleased.md` entry for the paste route, the privacy policy effective date and this row. Documentation only. Nothing in the private run folder was read; the counts were supplied by the coordinator.

Runs from the subagent transcript's first message (`2026-10-23T17:05:05Z`, 24 October 2026 local) to `2026-10-23T17:06:55Z`, just before this ledger edit. The start was taken from the transcript, which holds only this phase, rather than captured with `date -u` at the start.

Pricing: the rates recorded for WHR-93-2026-10-23a (checked on 23 October 2026 against Anthropic's official pricing page for Claude Opus 5.5: USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output), not re-checked on 24 October 2026. API-equivalent comparison under a Claude subscription, not a charge.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Pasted label release PR (#93), implementation subagent | 1,822,218 (1,722,949) | 99,227 | 9,833 | 1,832,051 | $1.04 |

Boundary: `phase_usage.py --format claude --since 2026-10-23T17:05:05Z` on the subagent transcript alone. Cache writes: 99,227 5-minute, 0 1-hour. Exact API-equivalent USD 1.0375528 at the recorded counts. None of the 22 messages in this window records 32 output tokens or fewer, so the output count is not marked as a lower bound. Excluded and unmeasured: the coordinator, the fresh-set collection, blind transcription, owner verification, the run and scoring (other agents and the owner), and the commit, push and PR steps after this edit.

## WHR-287-2026-10-23b: Claude Code food daily export implementation (#287)

One Claude Code session (`61ae142b-5df7-43e5-ad0b-55302df93dc7`), started from the contract session, with its two subagents (invariant-reviewer and journey-qa). It covers the implementation to `docs/food-daily-export-contract-v1.md`: summary v4, the builder, serializer and goldens, the food identity policy, registry and coordinator, the session controller and Export screen, Developer tools, the privacy policy wording, the tests, the review fixes and the gate runs. No owner discussion is inside the boundary.

Runs from the phase's start (`2026-10-23T04:48:14Z`, captured with `date -u` at the first command) to `2026-10-23T05:45:12Z`, just before this ledger edit. The final app test gate, the PR and the handover come after the boundary and are not included.

Pricing uses the Claude Opus 5.5 rates re-checked on the official pricing page on 23 October 2026 local time (WHR-288-2026-10-23a): USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output. API-equivalent comparison under a Claude subscription, not a charge.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Food daily export implementation (#287), session and subagents | 56,269,897 (55,643,118) | 626,285 | 203,060 | 56,472,957 | $19.45 |

Boundary: `phase_usage.py --format claude --include-subagents --since 2026-10-23T04:48:14Z --until 2026-10-23T05:45:12Z`. Cache writes: 251,787 5-minute, 374,498 1-hour. Exact API-equivalent USD 19.4467186 at the recorded counts. Output may be undercounted where streaming snapshots record partial counts; this was not checked.

Token totals are not evidence of productivity, quality or provider efficiency.

## WHR-296-2026-10-23: Claude Code egg count conversion label fix

One implementation subagent, its own transcript (`subagents/agent-ae2732c13ca727cda.jsonl`), for #296. It covers the reproduction in the simulator (iPhone Air), the contract reading, the presentation fix, the package and hosted render tests, one full gate run plus a rerun of the app tests after the render test was added, the issue and the commit.

Runs from the phase's start (`2026-10-23T06:02:45Z`, captured with `date -u` at the start) to `2026-10-23T06:40:19Z`, just before this ledger edit. These times are UTC, which is 23 October local time (UTC+8).

Pricing: re-checked on 23 October 2026 against Anthropic's official pricing page for Claude Opus 5.5: USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output, unchanged. API-equivalent comparison under a Claude subscription, not a charge.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Egg count conversion label (#296), implementation subagent | 19,957,315 (19,072,754) | 884,367 | 42,153 | 19,999,468 | $9.08 |

Boundary: `phase_usage.py --format claude --since 2026-10-23T06:02:45Z --until 2026-10-23T06:40:19Z` on the subagent transcript alone. Cache writes: 884,367 5-minute, 0 1-hour. Exact API-equivalent USD 9.0802218 at the recorded counts. None of the 229 usage entries in this window records 32 or fewer output tokens, so no streaming-snapshot lower bound applies. The orchestrating session is not included, and no reviewer subagents were run.

Token totals are not evidence of productivity, quality or provider efficiency.

## WHR-299-2026-10-23: Claude Code count conversion method picker

The same implementation subagent and transcript as WHR-296-2026-10-23 (`subagents/agent-ae2732c13ca727cda.jsonl`), for #299, after the owner's decision of 23 October 2026. It covers the issue, the contract amendment (`docs/count-conversion-method-v1.md` and its pointers), the implementation, the view-model, contract and hosted simulator tests, a simulator walk of the egg route, one full gate run and the commits.

Runs from the phase's start (`2026-10-23T06:46:13Z`, captured with `date -u` when the decision arrived) to `2026-10-23T07:02:29Z`, just before this ledger edit. These times are UTC (23 October local time, UTC+8). The gap after WHR-296-2026-10-23's end (`06:40:19Z`) is that phase's PR and handback and is in neither row.

Pricing uses the Claude Opus 5.5 rates re-checked on the official pricing page on 23 October 2026 (WHR-296-2026-10-23), unchanged. API-equivalent comparison under a Claude subscription, not a charge.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Count conversion method picker (#299), implementation subagent | 26,895,040 (26,133,235) | 761,651 | 50,513 | 26,945,553 | $10.05 |

Boundary: `phase_usage.py --format claude --since 2026-10-23T06:46:13Z --until 2026-10-23T07:02:29Z` on the subagent transcript alone. Cache writes: 761,651 5-minute, 0 1-hour. Exact API-equivalent USD 10.045778 at the recorded counts. The orchestrating session is not included, and no reviewer subagents were run.

Token totals are not evidence of productivity, quality or provider efficiency.

## WHR-305-2026-10-24: Claude Code first launch lands on Home

One `claude-opus-5-5` implementation subagent (branch `fix/305-first-launch-home`), transcript `subagents/agent-a839d4c3188627bdd.jsonl` in session `7521cbba-58e0-451b-ad06-633ab6b5a737`, for #305. It covers the issue, reading the navigation coordinator, routes, Settings and composition root, the simulator reproduction (iPhone Air: clean reinstalls, and a stored Export before and after the fix), the restore rule, the navigation tests and every gate (one earlier app test run was abandoned when the simulator failed to launch the test host).

Runs from the subagent's first transcript message (`2026-10-24T06:39:54Z`) to `2026-10-24T07:14:30Z`, just before this ledger edit. No start time was captured with `date -u`; the boundary is the transcript's own first timestamp, so the row covers the whole subagent transcript up to the edit. These times are UTC (24 October local time, UTC+8). No subagents were launched; the orchestrator's usage is outside the row. This ledger edit, the commit, the push and the PR are outside the row. No OpenRouter or other provider call was made.

Pricing: Claude Opus 5.5 rates re-checked on 24 October 2026 against Anthropic's official pricing page (the same check as WHR-304-2026-10-24), unchanged from 23 October: USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output. API-equivalent comparison under a Claude subscription, not a charge.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| First launch lands on Home (#305), implementation subagent | 6,363,330 (5,902,531) | 460,689 | 30,985 | 6,394,315 | $4.10 |

Boundary: `phase_usage.py --format claude --since 2026-10-24T06:39:54Z --until 2026-10-24T07:14:30Z` on the subagent transcript alone. Cache writes: 460,689 5-minute, 0 1-hour. Exact API-equivalent USD 4.1040912. The output count is as the transcript records it and is likely a lower bound, because messages record streaming-time snapshots.

Token totals are not evidence of productivity, quality or provider efficiency.

## WHR-304-2026-10-24: Claude Code plain water and unknown nutrients fix

One implementation subagent, its own transcript (`subagents/agent-a538a69644dda2695.jsonl`), for #304. It covers reading the issue and the contracts, the root cause, the failing tests, the `food-intake-summary-v5` fix across the projection, Home, Health and the food daily export, the contract clarification (`health-food-and-water-v1.md` v1.3) and one full gate run.

Runs from the phase's start (`2026-10-24T06:40:02Z`, captured with `date -u` at the start) to `2026-10-24T07:22:34Z`, just before this ledger edit. These times are UTC (24 October local time, UTC+8). The commit, push and PR that follow are not included.

Pricing: re-checked on 24 October 2026 against Anthropic's official pricing page for Claude Opus 5.5: USD 4/M base input, 5/M 5-minute cache write, 0.20/M cache read, 20/M output, unchanged. The page did not list the 1-hour cache write rate; the ledger's recorded 8/M is passed to the script but no 1-hour writes occurred. API-equivalent comparison under a Claude subscription, not a charge.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Plain water and unknown nutrients (#304), implementation subagent | 13,077,736 (12,743,337) | 334,235 | 50,031 | 13,127,767 | $5.22 |

Boundary: `phase_usage.py --format claude --since 2026-10-24T06:40:02Z --until 2026-10-24T07:22:34Z` on the subagent transcript alone. Cache writes: 334,235 5-minute, 0 1-hour. Exact API-equivalent USD 5.2211184 at the recorded counts. The orchestrating session is not included, and no reviewer subagents were run.

Review fold-in, same subagent and transcript, from `2026-10-24T07:22:34Z` to `2026-10-24T07:49:33Z`. It includes the first ledger edit, the first commit, push and PR #309, and then the invariant review and journey QA findings: accepting `food-intake-summary-v4` in the Drive policy, a frozen v4 golden, the full footnote assertion, the versioning rule and policy-identifier wording, the no-food state on Home and in the Food Log, and a second full gate run. The first row above stays frozen. Same rates.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Plain water and unknown nutrients (#304), review fold-in | 12,167,132 (11,637,984) | 529,044 | 28,810 | 12,195,942 | $5.55 |

Boundary: `phase_usage.py --format claude --since 2026-10-24T07:22:34Z --until 2026-10-24T07:49:33Z` on the subagent transcript alone. Cache writes: 529,044 5-minute, 0 1-hour. Exact API-equivalent USD 5.5494328 at the recorded counts. A single run over the whole window (`06:40:02Z` to `07:49:33Z`) reports 25,106,750 tokens and USD 10.7119244, which is less than the sum of the two rows (the windows share the `07:22:34Z` boundary; the cause of the difference was not investigated), so the rows are not added here. The reviewer subagents and the orchestrating session are not included.

Token totals are not evidence of productivity, quality or provider efficiency.

## WHR-306-2026-10-24: Claude Code pasted label Confirm (inline fortification, amount first, servings default)

One implementation subagent and transcript (`subagents/agent-a88e83af94fc0d003.jsonl`) for #306, owner-approved for autonomous delivery on 24 October 2026. Two phases:

- **Spec and architecture gate** (`docs/pasted-label-confirm-v1.md`, three gate rounds): Unmeasured. No start boundary was captured before the spec work began, so no figure is estimated.
- **Implementation**: the application policy, presentation and composition-root changes, the contract, presentation and app tests, one full gate run and the commits. It runs from `2026-10-24T06:56:31Z` (captured with `date -u` when implementation began) to `2026-10-24T07:37:02Z`, just before this ledger edit (UTC).

Pricing uses the Claude Opus 5.5 rates recorded in WHR-296-2026-10-23 (USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output); they were not re-checked on the day of this entry. API-equivalent comparison under a Claude subscription, not a charge.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Pasted label Confirm spec and gate (#306), implementation subagent | Unmeasured | Unmeasured | Unmeasured | Unmeasured | Unmeasured |
| Pasted label Confirm implementation (#306), implementation subagent | 27,635,404 (26,874,726) | 760,494 | 67,804 | 27,703,208 | $10.53 |
| Pasted label Confirm invariant-review fixes (#306), implementation subagent | 9,078,911 (8,677,186) | 401,677 | 17,928 | 9,096,839 | $4.10 |
| Pasted label Confirm journey-QA notes (#306), implementation subagent | 20,665,745 (19,300,378) | 1,365,271 | 30,966 | 20,696,711 | $11.31 |
| Pasted label Confirm re-check and journey-QA re-walk fixes (#306), implementation subagent | 30,416,923 (26,955,525) | 3,461,276 | 37,090 | 30,454,013 | $23.44 |

Boundary: `phase_usage.py --format claude --since 2026-10-24T06:56:31Z --until 2026-10-24T07:37:02Z` on the subagent transcript alone. Cache writes: 760,494 5-minute, 0 1-hour. Exact API-equivalent USD 10.5342312 at the recorded counts. The orchestrating session and the architecture-gate reviewer are not included.

Invariant-review fixes: `phase_usage.py --format claude --since 2026-10-24T07:37:02Z --until 2026-10-24T08:00:04Z` on the same transcript. The window also holds the PR opening and handback after the implementation row. Cache writes: 401,677 5-minute, 0 1-hour. Exact API-equivalent USD 4.1025742. The invariant reviewer and the journey QA run are not included.

Journey-QA notes: `phase_usage.py --format claude --since 2026-10-24T08:00:04Z --until 2026-10-24T08:53:14Z` on the same transcript, including the previous handback and a full gate run. Cache writes: 1,365,271 5-minute, 0 1-hour. Exact API-equivalent USD 11.3061346.

Re-check and re-walk fixes: `phase_usage.py --format claude --since 2026-10-24T08:53:14Z --until 2026-10-24T10:13:31Z` on the same transcript, including the previous handback and two full gate runs (one app-test rerun after a test compile fix). Cache writes: 3,461,276 5-minute, 0 1-hour. Exact API-equivalent USD 23.439773.

## WHR-307-2026-10-24: Claude Code assistive count amounts (spec and implementation)

One `claude-opus-5-5` subagent, transcript `subagents/agent-a47b37ffd7f2c1513.jsonl` in session `7521cbba-58e0-451b-ad06-633ab6b5a737`, for #307. Two rows on the same transcript, split at the coordinator's gate re-check message.

Spec row: from the transcript's first message (`2026-10-24T08:54:35Z`) to the gate re-check message (`2026-10-24T09:32:18Z`). It covers reading the contracts, code and UX review screenshots, the spec and architecture gate (`docs/count-portion-estimate-v1.md`), the owner's size amendment with the offline re-read of the USDA archive, and folding the first architecture-gate findings (F1 to F11). No start time was captured with `date -u`; the boundary is the transcript's own first timestamp.

Implementation row: from `2026-10-24T09:32:18Z` to `2026-10-24T11:17:15Z` (captured with `date -u`), just before this ledger edit. It covers folding G1 to G6 into the spec, the manifest projection, the application, adapter, presentation and app changes, the contract and presentation tests, the v5 golden freeze and v6 goldens, and the gate runs completed before the edit (the app test gate was still running and is outside the row only for its remaining minutes). This ledger edit, the commit, the push and the PR are outside both rows. The orchestrator and the architecture-gate reviewers are not included. Times are UTC (24 October local time, UTC+8).

Pricing: Claude Opus 5.5 rates as recorded by the 24 October 2026 check in WHR-305-2026-10-24 and WHR-304-2026-10-24 (not re-checked for this row): USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output. API-equivalent comparison under a Claude subscription, not a charge.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Assistive count amounts (#307), spec, amendment and gate fold-in | 5,383,256 (5,074,446) | 308,734 | 61,141 | 5,444,397 | $3.78 |
| Assistive count amounts (#307), implementation and gates | 68,030,769 (64,979,540) | 3,050,897 | 151,894 | 68,182,663 | $31.29 |
| Assistive count amounts (#307), merge, invariant review and journey QA fold-in | 71,520,992 (59,045,250) | 12,475,498 | 73,752 | 71,594,744 | $75.66 |
| Assistive count amounts (#307), journey QA D1 fix (separate subagent) | 3,413,050 (3,353,227) | 59,753 | 15,318 | 3,428,368 | $1.28 |

Boundary: `phase_usage.py --format claude --since 2026-10-24T08:54:35Z --until 2026-10-24T09:32:18Z` and `--since 2026-10-24T09:32:18Z --until 2026-10-24T11:17:15Z` on the subagent transcript alone. Cache writes are all 5-minute (308,734 and 3,050,897), 0 1-hour. Exact API-equivalent USD 3.7816832 and 31.289601. Output counts are as the transcript records them and are likely lower bounds, because messages record streaming-time snapshots.

Fold-in row: same transcript, `phase_usage.py --format claude --since 2026-10-24T11:17:15Z --until 2026-10-24T15:56:49Z` (end captured with `date -u`). It covers the PR, the merge of main after #311, the invariant review fixes (servings predicate, reopened corrected eggs, header method, reuse bound to the record, method as an estimate, contract tests 6, 9, 10 and 15), the USDA allow-list release fix and manifest regeneration, the journey QA fix (method shown once), and the gate reruns. It spans a session restart, whose context reload accounts for most of the 12,475,498 5-minute cache writes. Exact API-equivalent USD 75.662556. The final gate run, this ledger edit, the commit, push and PR edit are outside the row.

D1 fix row: a separate `claude-opus-5-5` subagent, transcript `subagents/agent-a5cb55c083a02f94b.jsonl` in the same session, working in the #307 worktree. `phase_usage.py --format claude --since 2026-10-25T03:47:33Z --until 2026-10-25T04:02:22Z` (both captured with `date -u`). It covers the journey QA D1 fix (no "Enter measured weight" beside the count's weight row after Change; "Use original amount instead" applies the visible count fields again), its presentation tests, the spec note and all gate runs. Cache writes are all 5-minute (59,753), 0 1-hour. Exact API-equivalent USD 1.2760504, same rates. This ledger edit, the commit, push and PR edit are outside the row; the orchestrator is not included.

Token totals are not evidence of productivity, quality or provider efficiency.

## WHR-308-2026-10-24: Claude Code presentation follow-ups (search, Health, Dynamic Type, Food Log, favourites)

One implementation subagent and transcript (`subagents/agent-a0bd4f1b781e0136d.jsonl`) for #308, owner-approved for autonomous delivery on 24 October 2026, plus one read-only invariant-review subagent (`subagents/agent-a52e8292a1648bd00.jsonl`) it launched. The implementation window runs from `2026-10-24T13:16:33Z` (captured with `date -u` at the start) to `2026-10-24T15:58:13Z`, just before this ledger edit (UTC). It includes exploration, the code, docs and tests, the review fixes, several narrow and full gate runs, and a session restart. The final gate rerun, the commit, the push and the PR come after the boundary and are not measured.

Pricing uses the Claude Opus 5.5 rates recorded in WHR-296-2026-10-23 (USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output); they were not re-checked on the day of this entry. API-equivalent comparison under a Claude subscription, not a charge.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Presentation follow-ups (#308), implementation subagent | 49,515,911 (46,973,183) | 2,542,332 | 116,748 | 49,632,659 | $24.44 |
| Presentation follow-ups (#308), invariant reviewer | 835,793 (769,502) | 66,255 | 8,735 | 844,528 | $0.66 |
| Presentation follow-ups (#308), review fold-in, implementation subagent | 16,867,179 (16,468,370) | 398,717 | 26,175 | 16,893,354 | $5.81 |

Boundary: `phase_usage.py --format claude --since 2026-10-24T13:16:33Z --until 2026-10-24T15:58:13Z` on the implementation transcript alone; the reviewer row is its whole transcript. Cache writes: 2,542,332 and 66,255 5-minute, 0 1-hour. Exact API-equivalent USD 24.4428406 and 0.6600194. The orchestrating session is not included.

Review fold-in: `phase_usage.py --format claude --since 2026-10-24T15:58:13Z --until 2026-10-24T16:21:37Z` on the implementation transcript. It includes the first commit, push and PR #314, and then the coordinator's review points: favourites matched on source, preparation and amount, one read per list refresh, and the docs index and section groups notes. It also covers a gate rerun in which the simulator-backed `xcodebuild` gates were blocked by a CoreSimulator version mismatch. Cache writes: 398,717 5-minute, 0 1-hour. Exact API-equivalent USD 5.811127. Same rates.

Token totals are not evidence of productivity, quality or provider efficiency.

## WHR-316-2026-10-25: Claude Code label photo AI pre-fill spec and L0

One `claude-opus-5-5` subagent, transcript `subagents/agent-aada712dd743c7b94.jsonl` in session `7521cbba-58e0-451b-ad06-633ab6b5a737`, for #316: the design spec, egress checklist and architecture gate, the owner approval and gate amendments, and phase L0 (offline locate-rate measurement, no egress). The two spec passes before L0 (heads `3b950f72` and `563f4603`) ran without a captured boundary and are recorded as Unmeasured. The L0 window runs from `2026-10-25T04:09:05Z` (captured with `date -u` at the start) to `2026-10-25T04:49:44Z`, just before this ledger edit (UTC): the re-check clarifications, the L0 Swift and Python tooling, the local Vision runs, the results, and the full gate run. The commit after the ledger edit, the push and the PR are outside the window. The orchestrating session and the architecture-gate reviewer are not included.

Pricing uses the Claude Opus 5.5 rates recorded in WHR-296-2026-10-23 (USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output); they were not re-checked on the day of this entry. API-equivalent comparison under a Claude subscription, not a charge.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Label photo spec, egress checklist and gate amendments (#316), subagent | Unmeasured | Unmeasured | Unmeasured | Unmeasured | Unmeasured |
| Label photo L0 locate rate and re-check clarifications (#316), subagent | 24,673,517 (23,752,036) | 921,339 | 67,206 | 24,740,723 | $10.70 |

Boundary: `phase_usage.py --format claude --since 2026-10-25T04:09:05Z --until 2026-10-25T04:49:44Z` on the subagent transcript alone. Cache writes: 921,339 5-minute, 0 1-hour. Exact API-equivalent USD 10.7017902. Local Vision and Swift builds use no API tokens and are not priced.

Token totals are not evidence of productivity, quality or provider efficiency.

## WHR-316-2026-10-25-L1A: Claude Code label photo L0 folds and L1a matcher

The same `claude-opus-5-5` subagent as WHR-316-2026-10-25, transcript `subagents/agent-aada712dd743c7b94.jsonl` in session `7521cbba-58e0-451b-ad06-633ab6b5a737`. Two windows, both bounded by `date -u` captures: the PR #319 commit, push and PR, the review folds and the wait for its merge (`2026-10-25T04:49:44Z` to `2026-10-25T05:13:29Z`); then L1a from a new branch off `main` (`2026-10-25T05:13:29Z` to `2026-10-25T05:37:41Z`, just before this ledger edit): the matcher ambiguity changes and tests, the L0 re-run at 240 px with local Vision, the package target with its hash pin, the boundary script and its fixtures, the spec and results, and every gate. The commit after this edit, the push and the PR are outside the windows. The orchestrating session and its reviewers are not included.

Pricing checked 25 October 2026: [official model rates](https://platform.claude.com/docs/en/about-claude/pricing), `claude-opus-5-5` USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache hit, 20/M output, unchanged from WHR-296-2026-10-23. API-equivalent comparison under a Claude subscription, not a charge.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Label photo L0 PR and review folds (#316), subagent | 6,515,793 (6,082,158) | 433,599 | 11,808 | 6,527,601 | $3.62 |
| Label photo L1a matcher and L0 re-run (#316), subagent | 19,943,982 (19,394,608) | 549,286 | 39,709 | 19,983,691 | $7.42 |
| Label photo L1a PR, paused L1b start and invariant-review fix (#316), subagent | 23,321,780 (22,191,124) | 1,130,568 | 55,315 | 23,377,095 | $11.20 |
| Label photo L1a re-check fix: row distance limit and unlisted column (#316), subagent | 18,327,635 (16,489,520) | 1,838,051 | 30,977 | 18,358,612 | $13.11 |
| Label photo L1a re-check fix: own row label must be located (#316), subagent | 14,407,255 (13,102,683) | 1,304,524 | 18,598 | 14,425,853 | $9.52 |
| Label photo L1a final re-check fix: value tokens and the mutation sweep (#316), subagent | 24,497,174 (22,292,293) | 2,204,805 | 46,389 | 24,543,563 | $16.41 |

Boundaries: `phase_usage.py --format claude --since 2026-10-25T04:49:44Z --until 2026-10-25T05:13:29Z` and `--since 2026-10-25T05:13:29Z --until 2026-10-25T05:37:41Z` on the subagent transcript alone. Cache writes: 433,599 and 549,286 5-minute, 0 1-hour. Exact API-equivalent USD 3.6207306 and 7.4198836. Third window: `--since 2026-10-25T05:37:41Z --until 2026-10-25T06:03:51Z`, just before this edit: the L1a commit, push and PR #320, the start of L1b (pure policies, parked as a local WIP commit when the review arrived), and the fix for the #320 invariant review (BLOCK) with its L0 re-run, the pricing re-check and every gate. Cache writes 1,130,568 5-minute, 0 1-hour; exact USD 11.1977168. Fourth window: `--since 2026-10-25T06:03:51Z --until 2026-10-25T07:52:33Z`, just before this edit: the ledger commit and PR update for the previous fix, the wait for the re-check, the row distance limit and unlisted-column rule with their tests, the L0 re-run and two uncommitted comparison runs, and every gate. Cache writes 1,838,051 5-minute, 0 1-hour; exact USD 13.107955. Fifth window: `--since 2026-10-25T07:52:33Z --until 2026-10-25T08:24:33Z`, just before this edit: the previous ledger commit and PR update, the own-label rule with its tests, the L0 re-run and every gate. Cache writes 1,304,524 5-minute, 0 1-hour; exact USD 9.5153086. Sixth window: `--since 2026-10-25T08:24:33Z --until 2026-10-25T09:05:21Z`, just before this edit: the previous ledger commit and PR update, the token-based matcher with its regression tests, the reviewer's sweep (run locally on synthetic data) and its port into the package tests, the L0 re-run and one uncommitted comparison run, and every gate. Cache writes 2,204,805 5-minute, 0 1-hour; exact USD 16.4105676. Local Vision and Swift builds use no API tokens and are not priced.

Token totals are not evidence of productivity, quality or provider efficiency.

## WHR-316-2026-10-25-L1C: Claude Code label photo locator v2 and attention policy measure

The same `claude-opus-5-5` subagent, transcript `subagents/agent-aada712dd743c7b94.jsonl` in session `7521cbba-58e0-451b-ad06-633ab6b5a737`, for #316 phase L1c (run before L1b at the owner's request). One window bounded by `date -u` captures, `2026-10-25T09:05:21Z` to `2026-10-25T10:00:51Z`, just before this ledger edit: the last #320 ledger commit and PR update, then L1c (branch started `2026-10-25T09:19:41Z`): locator v2 with its tests, the extended sweep and the two recovery faults it caught, the reviewer harness runs, the L0 v3 run with the attention policy measure, the spec and results, the rebase onto `main` after #320 merged, and every gate. The commit after this edit, the push and the PR are outside the window. The orchestrating session and its reviewers are not included.

Pricing checked 25 October 2026 (WHR-316-2026-10-25-L1A): `claude-opus-5-5` USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache hit, 20/M output. API-equivalent comparison under a Claude subscription, not a charge.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Label photo L1c locator v2 and attention policy measure (#316), subagent | 38,975,149 (35,782,175) | 3,192,870 | 60,137 | 39,035,286 | $24.32 |
| Label photo L1c review fix: recovery locates, never confirms (#316), subagent | 29,225,295 (26,643,101) | 2,582,122 | 34,244 | 29,259,539 | $18.92 |
| Label photo L1c re-check fix: header band, own header, whole words (#316), subagent | 34,920,301 (32,098,471) | 2,821,750 | 41,472 | 34,961,773 | $21.36 |
| Label photo L1c round-4 fix: every header in place (#316), subagent | 23,574,978 (20,673,020) | 2,901,906 | 24,073 | 23,599,051 | $19.13 |
| Label photo L1c round-5 fix: order pass under the own header (#316), subagent | 14,664,758 (14,501,380) | 163,222 | 67,990 | 14,732,748 | $5.08 |
| Label photo L1c round-6 fix: own header by span, one token per cell (#316), subagent | 14,196,348 (13,868,486) | 327,734 | 40,849 | 14,237,197 | $5.23 |

Boundary: `phase_usage.py --format claude --since 2026-10-25T09:05:21Z --until 2026-10-25T10:00:51Z` on the subagent transcript alone. Cache writes: 3,192,870 5-minute, 0 1-hour. Exact API-equivalent USD 24.323941. Review fix: `--since 2026-10-25T10:00:51Z --until 2026-10-25T10:33:39Z`, just before this edit: the L1c ledger commit, push and PR #321, then the fix for the #321 review (BLOCK) with its tests, the attack-scenario port, both reviewer harness runs, the L0 v3 re-run and every gate. Cache writes 2,582,122 5-minute, 0 1-hour; exact USD 18.9243982. Re-check fix: `--since 2026-10-25T10:33:39Z --until 2026-10-25T11:26:03Z`, just before this edit: the previous ledger commit and PR update, the header band, own-header, whole-word, offset-window and row-step fixes with their tests, the v3 attack harness port, both reviewer harness runs and two debugging builds, the L0 v3 re-run and every gate. Cache writes 2,821,750 5-minute, 0 1-hour; exact USD 21.3582042. Round-4 fix: `--since 2026-10-25T11:26:03Z --until 2026-10-25T12:04:55Z`, just before this edit: the previous ledger commit and PR update, the header-line, all-headers, header-above and unit-suffix fixes with their tests, the round-4 scenario port, all four reviewer harness runs, the L0 v3 re-run and one uncommitted comparison run, and every gate. Cache writes 2,901,906 5-minute, 0 1-hour; exact USD 19.125802. Round-5 fix: `--since 2026-10-25T12:04:55Z --until 2026-10-25T12:26:55Z`, just before this edit: the previous ledger commit and PR update, a context compaction, the start of L1d (branch, reading, its attack tests and a draft run in a scratch copy, which fell inside this window), the D1 order-pass fix with its regression test, the round-5 scenario port, all five reviewer harness runs, the L0 v3 re-run and every gate. Cache writes 163,222 5-minute, 0 1-hour; exact USD 5.07681. Round-6 fix: `--since 2026-10-25T12:26:55Z --until 2026-10-25T12:51:02Z`, just before this edit: the previous ledger commit and PR update, the report, applying L1d on its branch with an L0 run and one uncommitted comparison run (which fell inside this window), then the E2 fix with its regression test, the round-6 scenario port, all six reviewer harness runs and an E2 position sweep, the L0 v3 re-run and every gate. Cache writes 327,734 5-minute, 0 1-hour; exact USD 5.2298592. Local Vision and Swift builds use no API tokens and are not priced.

## WHR-316-2026-10-25-L1D: Claude Code label photo locator v3, header bases

The same `claude-opus-5-5` subagent and transcript as WHR-316-2026-10-25-L1C, for #316 phase L1d (owner delegation, Option 2). The window is bounded by `date -u` captures, `2026-10-25T12:51:02Z` to `2026-10-25T13:10:28Z`, just before this ledger edit. It covers:
- the round-6 ledger commit, push and report;
- moving L1d onto the round-6 matcher with the span and one-token rules;
- the E2 attack test with bases;
- every reviewer harness run three ways, and the E2 sweep;
- the L0 v4 run;
- the spec section and results;
- every gate.

L1d's earlier work falls inside the L1c round-5 and round-6 windows above, as their notes say. That earlier work is the branch, its attack tests written first, a draft run in a scratch copy, the first apply on the branch, the first L0 v4 run and one uncommitted comparison run. The commit after this edit, the rebase onto `main`, the push and the PR are outside the window. The orchestrating session and its reviewers are not included.

Pricing checked 25 October 2026 (WHR-316-2026-10-25-L1A): `claude-opus-5-5` USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache hit, 20/M output. API-equivalent comparison under a Claude subscription, not a charge.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Label photo L1d locator v3, header bases (#316), subagent | 7,788,714 (7,460,648) | 328,010 | 23,682 | 7,812,396 | $3.61 |
| Label photo L1d review round 1: serving lines outside the table, one % column (#316), subagent | 30,477,317 (29,460,641) | 1,016,506 | 50,394 | 30,527,711 | $11.98 |
| Label photo L1d review round 2: % positions by span, serving words beside the quantity (#316), subagent | 18,725,468 (18,139,300) | 586,090 | 55,881 | 18,781,349 | $7.68 |
| Label photo L1d review round 3: % tokens per row, serving line as a whole (#316), subagent | 34,486,802 (33,721,681) | 765,003 | 75,081 | 34,561,883 | $12.07 |

Boundary: `phase_usage.py --format claude --since 2026-10-25T12:51:02Z --until 2026-10-25T13:10:28Z` on the subagent transcript alone. Cache writes 328,010 5-minute, 0 1-hour; exact USD 3.6060436. Review round 1: `--since 2026-10-25T13:10:28Z --until 2026-10-25T13:49:38Z`, just before this edit: the L1d commits, rebase, push and PR #322, the start of L1b on `main` (reading the spec and the pasted source, fixing the two parked tests), then the G1, G2 and C1 fixes with their regression tests, every reviewer harness (rounds 2 to 7, the round-7 harness in four base modes and both sweeps), the L0 v4 re-run and every gate. The L1b part is not separated out. Cache writes 1,016,506 5-minute, 0 1-hour; exact USD 11.9832182. Review round 2: `--since 2026-10-25T13:49:38Z --until 2026-10-25T14:12:41Z`, just before this edit: the round-1 commits, push and report, L1b's wire mapping port with its parity vectors (not separated out; it falls inside this window), then the H4 and H1 fixes with their regression tests, every reviewer harness, the L0 v4 re-run and every gate. Cache writes 586,090 5-minute, 0 1-hour; exact USD 7.676242. Review round 3: `--since 2026-10-25T14:12:41Z --until 2026-10-25T14:42:32Z`, just before this edit: the round-2 commits, push and report, L1b's reader, manifest, source, serving, admission and ports (not separated out; they fall inside this window), then the I1, I3b and I4b fixes with their regression tests, every reviewer harness, the L0 v4 re-run and every gate. Cache writes 765,003 5-minute, 0 1-hour; exact USD 12.0714432. Local Vision and Swift builds use no API tokens and are not priced.

## WHR-316-2026-10-25-L1B: Claude Code label photo pure core

The same `claude-opus-5-5` subagent and transcript as WHR-316-2026-10-25-L1C, for #316 phase L1b, resumed from `main` while #322 was under review. Its own window is bounded by `date -u` captures, `2026-10-25T14:42:32Z` to `2026-10-25T15:21:33Z`, just before this ledger edit. It covers:
- the manifest fixtures and contract tests (codec golden, verifier rules, attention recomputation, cross-route, admission and serving parity);
- the prepared-image tests and the split of admission into its own file;
- the photo freeze pins and the spec section;
- squashing the work and rebasing it onto `main` after #322 merged, with conflicts resolved and locator v3 admitted;
- every gate.

L1b's earlier work falls inside the WHR-316-2026-10-25-L1D review rows for rounds 1 to 3, as their notes say: the two parked tests, the wire mapping and its parity vectors, the reader, manifest, source, serving, admission and ports. The commit after this edit, the push and the PR are outside the window. The orchestrating session and its reviewers are not included.

Pricing checked 25 October 2026 (WHR-316-2026-10-25-L1A): `claude-opus-5-5` USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache hit, 20/M output. API-equivalent comparison under a Claude subscription, not a charge.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Label photo L1b pure core (#316), subagent | 38,310,522 (36,808,128) | 1,502,282 | 52,264 | 38,362,786 | $15.92 |
| Label photo L1b invariant-review fix: left unknown, daily cap, ledger states (#316), subagent | 21,499,472 (19,221,912) | 2,277,500 | 25,775 | 21,525,247 | $15.75 |
| Label photo L1b re-check fix: repeated rows, E10 charge, factory (#316), subagent | 17,866,428 (17,044,566) | 821,812 | 23,508 | 17,889,936 | $7.99 |

Boundary: `phase_usage.py --format claude --since 2026-10-25T14:42:32Z --until 2026-10-25T15:21:33Z` on the subagent transcript alone. Cache writes 1,502,282 5-minute, 0 1-hour; exact USD 15.9187636. Invariant-review fix: `--since 2026-10-25T15:21:33Z --until 2026-10-25T15:50:21Z`, just before this edit: the L1b commit, push, PR #323 and report, then the left-unknown verifier rule with its regression tests, the daily cap, the per-attempt worst-case charge, the ledger's three states, the moved-back clock, the closed schema, media type and check names, the boundary rule for `PreparedLabelImage`, the retry timeout, the spec section and every gate. Cache writes 2,277,500 5-minute, 0 1-hour; exact USD 15.7476224. Re-check fix: `--since 2026-10-25T15:50:21Z --until 2026-10-25T16:04:55Z`, just before this edit: the previous commits, push and report, then the repeated-row projection and conversion rule with their tests, the E10 charge restored, the attention time bounds, the prepared-image factory and boundary rule, the spec bullets and every gate. Cache writes 821,812 5-minute, 0 1-hour; exact USD 7.9883332. Local Swift builds and the private parity run use no API tokens and are not priced.

## WHR-316-2026-10-25-L2: Claude Code label photo image preparation and Vision locator

The same `claude-opus-5-5` subagent and transcript as WHR-316-2026-10-25-L1C, for #316 phase L2. The window is bounded by `date -u` captures, `2026-10-25T16:04:55Z` to `2026-10-25T16:52:56Z`, just before this ledger edit. It covers:
- the last L1b spec note and its push, and the wait for #323 to merge;
- the ImageIO probe;
- the `FoodLabelPhotoCapture` target, the preparer, the segment stripper, the Vision locator and its query mapping;
- the boundary rules and the synthetic fixtures;
- tests 13, 14 and 23 and the end-to-end locator test;
- the spec section and every gate.

The commit after this edit, the push and the PR are outside the window. The orchestrating session and its reviewers are not included.

Pricing checked 25 October 2026 (WHR-316-2026-10-25-L1A): `claude-opus-5-5` USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache hit, 20/M output. API-equivalent comparison under a Claude subscription, not a charge.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Label photo L2 image preparation and Vision locator (#316), subagent | 37,216,073 (33,797,902) | 3,418,077 | 53,412 | 37,269,485 | $24.92 |
| Label photo L2 invariant-review fix: allow-listed JPEG, confinement, plan (#316), subagent | 42,172,997 (40,182,818) | 1,990,085 | 55,174 | 42,228,171 | $19.09 |

Boundary: `phase_usage.py --format claude --since 2026-10-25T16:04:55Z --until 2026-10-25T16:52:56Z` on the subagent transcript alone. Cache writes 3,418,077 5-minute, 0 1-hour; exact USD 24.9185814. Review fix: `--since 2026-10-25T16:52:56Z --until 2026-10-25T17:21:34Z`, just before this edit: the L2 commits, push, PR #324 and report, the start of L3 on its own branch (the read session, its ports and tests; not separated out), then the allow-listed JPEG sanitiser with its adversarial vectors, the confinement and factory rules, the plan with the subsampled decode, the short edge after scaling and the aspect ratio, the ladder and quarter-turn tests, the spec and every gate. Cache writes 1,990,085 5-minute, 0 1-hour; exact USD 19.0908446. Local Swift builds, ImageIO and Vision use no API tokens and are not priced.

Token totals are not evidence of productivity, quality or provider efficiency.

## WHR-316-2026-10-26-L3: Claude Code label photo read orchestrator, adapter, Confirm builder and atomic Log

The same `claude-opus-5-5` subagent and transcript as WHR-316-2026-10-25-L2, for #316 phase L3. The window runs from `2026-10-25T17:21:34Z` (where the L2 review-fix row ends, so no L3 token is counted twice) to `2026-10-25T18:10:50Z`, captured with `date -u` just before this ledger edit. It covers:
- the read session's tests after the rebase;
- the #324 re-review's Low hardening;
- the OpenRouter adapter over a fake transport, with tests 7, 8, 21, 22 and 23;
- the Confirm builder, atomic Log (test 15) and the mutation checks;
- spec 17.18, every gate and the commit split.

The read session itself was written inside the L2 review-fix window, which says so. The commit after this edit, the push and the PR are outside the window. The orchestrating session and its reviewers are not included.

Pricing checked 25 October 2026 (WHR-316-2026-10-25-L1A): `claude-opus-5-5` USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache hit, 20/M output. API-equivalent comparison under a Claude subscription, not a charge.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Label photo L3 orchestrator, adapter, Confirm builder and atomic Log (#316), subagent | 36,308,243 (35,090,724) | 1,217,255 | 116,398 | 36,424,641 | $15.43 |

Boundary: `phase_usage.py --format claude --since 2026-10-25T17:21:34Z --until 2026-10-25T18:10:50Z` on the subagent transcript alone. Cache writes 1,217,255 5-minute, 0 1-hour; exact USD 15.4334358. Local Swift and Xcode builds and the simulator use no API tokens and are not priced. These totals are a cost comparison, not productivity or quality evidence.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Label photo L3 invariant-review fix: tap reservation, fail-closed ledger, exact model (#316), subagent | 6,403,131 (5,932,248) | 470,853 | 22,436 | 6,425,567 | $3.99 |

L3 review fix (WHR-316-2026-10-26-L3): `phase_usage.py --format claude --since 2026-10-25T18:16:56Z --until 2026-10-25T18:26:58Z` on the subagent transcript alone. It covers parking the L4 work, the session reservation, the fail-closed ledger, the in-flight guard, the deadline guard, the key and per-day catalogue checks, the exact model rule, their tests, spec 17.18 and the gates. Cache writes 470,853 5-minute, 0 1-hour; exact USD 3.9895546. The L4 work from 18:12:28Z to 18:16:56Z is not in this row; it belongs to L4's row. Same pricing as above; an API-equivalent comparison, not a charge.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Label photo L3 re-check fix: atomic spend ledger update (#316), subagent | 4,737,482 (4,243,214) | 494,248 | 11,092 | 4,748,574 | $3.54 |

L3 re-check fix (WHR-316-2026-10-26-L3): `phase_usage.py --format claude --since 2026-10-25T18:32:33Z --until 2026-10-25T18:41:12Z` on the subagent transcript alone. It covers parking L4 again, the atomic `update` port, the delta reconcile and release, the retried final write, the two-session tests, 17.18 and the gates. Cache writes 494,248 5-minute, 0 1-hour; exact USD 3.5418028. L4's own minutes (18:12:28Z to 18:16:56Z, 18:26:58Z to 18:32:33Z, and from 18:41:12Z on) are not in this row. Same pricing as above; an API-equivalent comparison, not a charge.

## WHR-316-2026-10-26-L4: Claude Code label photo screens over the fake route

The same `claude-opus-5-5` subagent and transcript as WHR-316-2026-10-26-L3, for #316 phase L4. The phase was paused twice for #326 fixes, so it is measured in three windows, each bounded by `date -u` captures, that exclude both #326 fix rows above:
- `2026-10-25T18:12:28Z` to `18:16:56Z`: the start, up to the first #326 pause;
- `18:26:58Z` to `18:32:33Z`: the rebase and the Confirm source model, up to the second pause;
- `18:41:12Z` to `19:41:07Z`, just before this edit.

Together they cover:
- the read flow, the progress and today's reads, the preview and the quota failure;
- the file spend ledger with its atomic update, the scripted transport and the synthetic label;
- `LabelPhotoText`, the screen and source models with their views, Confirm's blocker and the fortification scope;
- the `FoodLabelPhotoUI` target, the boundary rules and the project links;
- the composition root, the saved entry, the view-model and composition tests, and the simulator walk with its fixes;
- spec 17.19, every gate and the commit split.

The push and the PR are outside the windows. The orchestrating session and its reviewers are not included.

Pricing checked 25 October 2026 (WHR-316-2026-10-25-L1A): `claude-opus-5-5` USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache hit, 20/M output. API-equivalent comparison under a Claude subscription, not a charge.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Label photo L4 screens, Confirm sections and UI target over the fake route (#316), subagent | 104,070,400 (100,874,406) | 3,195,632 | 165,463 | 104,235,863 | $39.46 |

Boundary: `phase_usage.py --format claude` on the subagent transcript alone, summed over the three windows (USD 2.7532234 + 1.9171006 + 34.7934252 = 39.4637492). Cache writes 3,195,632 5-minute, 0 1-hour. Local Swift and Xcode builds, Vision and the simulator use no API tokens and are not priced. These totals are a cost comparison, not productivity or quality evidence.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Label photo L4 follow-up: spend Lows, invariant review, journey QA, rebase and gates (#316), subagent | 31,278,318 (27,965,020) | 3,313,218 | 36,529 | 31,314,847 | $22.89 |

L4 follow-up (WHR-316-2026-10-26-L4): `phase_usage.py --format claude --since 2026-10-25T19:43:56Z --until 2026-10-25T20:32:42Z` on the subagent transcript alone. It starts where the L4 row ends. It covers:
- the two #326 re-check spend Lows, with the file-ledger contract tests;
- the seven #327 invariant-review items;
- the two journey QA Lows;
- the rebase onto main after #326 merged;
- 17.19 and every gate on the final tree.

Idle time between reports carries no tokens. Cache writes 3,313,218 5-minute, 0 1-hour; exact USD 22.889994. Same pricing as above; an API-equivalent comparison, not a charge.

## WHR-316-2026-10-26-SERVINGS: Claude Code label photo servings by default

The same `claude-opus-5-5` subagent and transcript as WHR-316-2026-10-26-L4, for the #316 follow-up after L4. The window runs from `2026-10-25T20:34:59Z` (after the L4 follow-up row ends) to `21:35:14Z`, just before this edit. It covers:
- the label serving composite and its call sites;
- `LabelPhotoServingsTests`;
- the simulator check on the fake route;
- spec 17.20 and the L5 obligation note;
- the rebase onto main after #327 merged, and every gate.

The waits for #327's merge carry no tokens. The push and the PR are outside the window.

Pricing checked 25 October 2026 (WHR-316-2026-10-25-L1A): `claude-opus-5-5` USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache hit, 20/M output. API-equivalent comparison under a Claude subscription, not a charge.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Label photo servings by default and L5 obligation note (#316), subagent | 26,394,199 (21,918,136) | 4,476,001 | 22,056 | 26,416,255 | $27.21 |

Boundary: `phase_usage.py --format claude --since 2026-10-25T20:34:59Z --until 2026-10-25T21:35:14Z` on the subagent transcript alone. Cache writes 4,476,001 5-minute, 0 1-hour; exact USD 27.2050002. Local Swift and Xcode builds and the simulator use no API tokens and are not priced. These totals are a cost comparison, not productivity or quality evidence.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Label photo servings review fold: favourites, saved serving size, saved source and fortification copy (#316), subagent | 23,103,030 (20,316,023) | 2,786,957 | 18,150 | 23,121,180 | $18.36 |

Servings review fold (WHR-316-2026-10-26-SERVINGS): `phase_usage.py --format claude --since 2026-10-25T21:38:23Z --until 2026-10-25T22:06:57Z` on the subagent transcript alone. It covers:
- the #328 review items: favourites through the composite, the saved serving size from the photo projection, the wider pasted-unchanged test and the 17.20 correction;
- the journey QA copy fixes: the Source row and the label fortification;
- their tests and every gate.

The window between 21:35:14Z and 21:38:23Z (pushing and opening #328) is outside both rows. Cache writes 2,786,957 5-minute, 0 1-hour; exact USD 18.3611896. Same pricing as above; an API-equivalent comparison, not a charge.

## WHR-316-2026-10-26-L5: Claude Code label photo L5 (live transport, route identity, records)

The same `claude-opus-5-5` subagent and transcript as WHR-316-2026-10-26-SERVINGS, for #316 L5 after the owner's approval. The window runs from `2026-10-26T00:59:13Z` (the first keyless catalogue GET) to `01:44:00Z`, just before this edit. It covers:
- the live transport, connectivity, the typed catalogue transport failure and their tests;
- the live launch mode, its consent key and spend ledger;
- the section 11 records and the camera string;
- the architecture gate's changes: the US route entry, the provider name, the price guards, the display name and the narrowed offline mapping;
- spec 17.21, the device check for the iPhone run, and every gate.

The paid E13 run did not happen, and the commit, push and PR are outside the window. The architecture gate ran as its own subagent and has its own row, so nothing is counted twice.

Pricing checked 25 October 2026 (WHR-316-2026-10-25-L1A): `claude-opus-5-5` USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache hit, 20/M output. API-equivalent comparison under a Claude subscription, not a charge.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Label photo L5: live transport, route identity and records (#316), subagent | 23,108,856 (22,347,830) | 760,840 | 77,371 | 23,186,227 | $9.82 |
| Label photo L5 architecture gate (#316), architecture-gate subagent | 370,816 (301,180) | 69,620 | 16,252 | 387,068 | $0.73 |

Boundary: `phase_usage.py --format claude --since 2026-10-26T00:59:13Z --until 2026-10-26T01:44:00Z` on the L5 subagent transcript alone. The gate's whole transcript (`agent-a1427b870f48ef214.jsonl`) is measured on its own. Cache writes: L5 760,840 5-minute and 0 1-hour, exact USD 9.82193; the gate 69,620 5-minute and 0 1-hour, exact USD 0.73344. The keyless catalogue GETs, local Swift and Xcode builds and the simulator use no API tokens and are not priced. No OpenRouter spend occurred. These totals are a cost comparison, not productivity or quality evidence.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Label photo L5 E13 preparation: live pricing guard, catalogue cap, E13 runner and scorer (#316), subagent | 22,578,085 (21,668,484) | 909,441 | 57,092 | 22,635,177 | $10.02 |

E13 preparation (WHR-316-2026-10-26-L5): `phase_usage.py --format claude --since 2026-10-26T01:44:00Z --until 2026-10-26T03:10:00Z` on the subagent transcript alone. It starts where the L5 row ends, so it also covers the commit, push and opening of #329 that the L5 row left out. It covers:
- the live pricing object and its guard;
- the catalogue reply cap;
- the ten refill downloads;
- the E13 runner, case list and scorer;
- the spec 17.21 update and every gate.

The paid run did not happen (the session's permission system refused loading the key), so there was no OpenRouter spend. Cache writes 909,441 5-minute, 0 1-hour; exact USD 10.0233818. Same pricing as above; an API-equivalent comparison, not a charge.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Label photo L5 E13 results and offline investigation (#316), subagent | 7,734,179 (6,676,881) | 1,057,254 | 18,446 | 7,752,625 | $6.99 |

E13 results (WHR-316-2026-10-26-L5): `phase_usage.py --format claude --since 2026-10-26T03:10:00Z --until 2026-10-27T02:50:00Z` on the subagent transcript alone. It covers:
- the fold commit, push and PR note;
- recording the owner's E13 run;
- the offline investigation: the preparation refusals, the token budget, the locator exposure (`e13_locate.py`, Vision on this Mac) and the two declines;
- spec 17.21, and the checks after 02:50Z, which fall outside the window.

The owner's E13 run cost **$0.7929 in OpenRouter charges** on the owner's key. That is a real charge, outside this agent's token use, and it is not included in the token row. Cache writes 1,057,254 5-minute, 0 1-hour; exact USD 6.9907422. Same pricing as above; an API-equivalent comparison, not a charge.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Label photo L5 route v2 (max_tokens 2,400), 160 px floor, re-run option and attention clarification (#316), subagent | 28,008,549 (26,537,256) | 1,471,159 | 49,712 | 28,058,261 | $13.66 |

Route v2 fold (WHR-316-2026-10-26-L5): `phase_usage.py --format claude --since 2026-10-27T02:50:00Z --until 2026-10-27T03:27:00Z` on the subagent transcript alone. It starts where the E13 results row ends. It covers:
- route v2 and its tests;
- the 160 px floor;
- the runner's `--only` and `--records` options and the scorer's `--overlay`;
- the attention-blocking check, and the correction to the locate report and the spec;
- every gate.

The commit, push and PR note fall after 03:27Z and are outside the window. There was no OpenRouter spend. Cache writes 1,471,159 5-minute, 0 1-hour; exact USD 13.6580222. Same pricing as above; an API-equivalent comparison, not a charge.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Label photo L5 E13 re-run record (#316), subagent | 3,763,382 (3,279,911) | 483,453 | 8,047 | 3,771,429 | $3.23 |

E13 re-run record (WHR-316-2026-10-26-L5): `phase_usage.py --format claude --since 2026-10-27T03:27:00Z --until 2026-10-27T04:40:00Z` on the subagent transcript alone. It starts where the route v2 row ends, so it covers:
- that fold's commit, push and PR note;
- checking the re-run results file;
- spec 17.21.

The commit and push for this record fall after 04:40Z and are outside the window. The coordinator ran the 4-photo re-run under the owner's approval, and it cost **$0.0796 in OpenRouter charges**. E13's total charge on the owner's key is $0.8540. Both are real charges, outside this agent's token use. Cache writes 483,453 5-minute, 0 1-hour; exact USD 3.2342592. Same pricing as above; an API-equivalent comparison, not a charge.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Label photo L5 invariant review low fixes (#316), subagent | 9,240,034 (9,216,532) | 23,462 | 15,097 | 9,255,131 | $2.26 |

Invariant review low fixes (WHR-316-2026-10-26-L5): `phase_usage.py --format claude --since 2026-10-27T04:40:00Z --until 2026-10-27T04:50:00Z` on the subagent transcript alone. It starts where the E13 re-run row ends and covers that row's push and CI check, plus the three fixes:
- no default for the route's tokens in `Prices`;
- the records-file identity guard;
- the true total stop.

It also covers the image-pricing wording and the gates. The commit and push fall after 04:50Z and are outside the window. There was no OpenRouter spend. Cache writes 23,462 5-minute, 0 1-hour; exact USD 2.2627164. Same pricing as above; an API-equivalent comparison, not a charge.

## WHR-317-2026-10-27: Claude Code query parser v9 count forms

One `claude-opus-5-5` subagent, transcript `subagents/agent-a992aa3757b7ca1a6.jsonl` in session `7521cbba-58e0-451b-ad06-633ab6b5a737`, for #317 and the query-parse part of #315 (`food-query-parser-v9`: hard boiled egg counts and "N pieces <item>"). The window is bounded by `date -u` captures, `2026-10-27T05:18:22Z` to `2026-10-27T05:37:04Z`, just before this ledger edit. It covers reading the issues and code, the parser change and tests, the synthetic-v8 evaluation (first run on parser v8, final on v9), the retrieval replay and every gate. The commit after this edit, the push and the PR are outside the window. The orchestrating session and any reviewers are not included.

Pricing checked 25 October 2026 (WHR-316-2026-10-25-L1A), not re-checked on the day of this entry: `claude-opus-5-5` USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache hit, 20/M output. API-equivalent comparison under a Claude subscription, not a charge.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Query parser v9 count forms (#317, #315 parse), subagent | 9,009,081 (8,712,515) | 296,426 | 34,176 | 9,043,257 | $3.91 |
| Query parser v9 invariant-review fold: end-anchored pieces, eggs-only hard boiled, Unicode hyphens (#317), subagent | 6,098,724 (5,719,441) | 379,213 | 20,532 | 6,119,256 | $3.45 |

Boundary: `phase_usage.py --format claude --since 2026-10-27T05:18:22Z --until 2026-10-27T05:37:04Z` on the subagent transcript alone. Cache writes 296,426 5-minute, 0 1-hour; exact USD 3.908713. Review fold: `--since 2026-10-27T05:37:04Z --until 2026-10-27T06:06:44Z`, just before this edit: the first commit, push and PR #330, then the fixes for the #330 invariant review (NEEDS-WORK) with their tests and evaluation cases, the regenerated evaluation, the retrieval replay and every gate (including one `xcodebuild test` rerun after an unrelated Daily export screen test failed once). Cache writes 379,213 5-minute, 0 1-hour; exact USD 3.4508732. Local Swift builds and tests use no API tokens and are not priced.

Token totals are not evidence of productivity, quality or provider efficiency.

## WHR-333-2026-10-27: Claude Code portion search text

One `claude-opus-5-5` subagent, transcript `subagents/agent-ab01ebd6f99531ed3.jsonl` in session `7521cbba-58e0-451b-ad06-633ab6b5a737`, for #333 (`food-query-interpretation-v2`: a household portion leaves the search text). The window is bounded by `date -u` captures, `2026-10-27T06:54:39Z` to `2026-10-27T07:15:41Z`, just before this ledger edit. It covers reading the issue and code, confirming the bug with parser v8, the fix, tests and doc, the parser evaluation, the retrieval replay and every gate. The commit after this edit, the push and the PR are outside the window. The orchestrating session and any reviewers are not included.

Pricing checked 25 October 2026 (WHR-316-2026-10-25-L1A), not re-checked on the day of this entry: `claude-opus-5-5` USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache hit, 20/M output. API-equivalent comparison under a Claude subscription, not a charge.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Portion search text (#333), subagent | 7,025,370 (6,786,507) | 238,755 | 35,697 | 7,061,067 | $3.27 |

Boundary: `phase_usage.py --format claude --since 2026-10-27T06:54:39Z --until 2026-10-27T07:15:41Z` on the subagent transcript alone. Cache writes 238,755 5-minute, 0 1-hour; exact USD 3.2654484. Local Swift builds and tests use no API tokens and are not priced.

Token totals are not evidence of productivity, quality or provider efficiency.

## WHR-318-2026-10-27: Claude Code count entry copy and layout (#318, #303)

One `claude-opus-5-5` subagent, transcript `subagents/agent-a5a5cd6b6e307793c.jsonl` in session `7521cbba-58e0-451b-ad06-633ab6b5a737`. The window runs from the subagent's first message (`2026-10-27T05:18:16Z`) to `2026-10-27T06:02:13Z`, just before this ledger edit (UTC). It covers reading the issues and the earlier count work, the Confirm, Food Log and saved entry changes, the tests, the contract amendment and the full gate run (twice for the app tests). The commit, push and PR fall after the window. The orchestrating session and any later review or journey QA are not included.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Count entry copy and layout (#318, #303), subagent | 15,278,954 (14,539,186) | 739,564 | 50,340 | 15,329,294 | $7.61 |

`phase_usage.py --format claude --since 2026-10-27T05:18:16Z --until 2026-10-27T06:02:13Z` on the subagent transcript alone. Cache writes 739,564 5-minute, 0 1-hour; exact USD 7.6132732. Pricing: the Claude Opus 5.5 rates recorded in WHR-93-2026-10-20q (USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output), not re-checked today. An API-equivalent comparison under a Claude subscription, not a charge. Token totals are not evidence of productivity, quality or provider efficiency.

## WHR-332-2026-10-27: Claude Code plate inputs together and AX5 wrapping (#332, #315)

One `claude-opus-5-5` subagent, transcript `subagents/agent-ac40cd70f208b47fa.jsonl` in session `7521cbba-58e0-451b-ad06-633ab6b5a737`. The window runs from the subagent's first message (`2026-10-27T07:01:44Z`) to `2026-10-27T07:46:41Z`, just before this ledger edit (UTC). It covers reading the issues and code, the Confirm plate layout, the AX5 wrapping fixes on Add food, Favourites and Search results, the tests, the simulator walk at the default size and AX5, and every gate (the app tests twice, after one native layout assertion was made independent of the picker style). The commit, push and PR fall after the window. The orchestrating session and any later review or journey QA are not included.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Plate inputs together and AX5 wrapping (#332, #315), subagent | 31,608,551 (30,796,083) | 812,178 | 86,171 | 31,694,722 | $11.94 |
| Plate path Log bar wording fold (#332), subagent | 6,776,923 (5,995,653) | 781,230 | 11,277 | 6,788,200 | $5.33 |
| Invariant review and walk-through fold (#332, #315), subagent | 16,771,732 (15,899,817) | 871,829 | 22,818 | 16,794,550 | $8.00 |

`phase_usage.py --format claude --since 2026-10-27T07:01:44Z --until 2026-10-27T07:46:41Z` on the subagent transcript alone. Cache writes 812,178 5-minute, 0 1-hour; exact USD 11.9446866. Pricing: the Claude Opus 5.5 rates recorded in WHR-93-2026-10-20q (USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output), not re-checked today. An API-equivalent comparison under a Claude subscription, not a charge. Simulator screenshots are image input inside the same transcript and are included. Fold: `--since 2026-10-27T07:46:41Z --until 2026-10-27T08:09:26Z`, just before this edit: the first commit, push and PR #336, then the plate-path Log bar wording requested by the coordinator, its test and the FoodLedgerKit, app test and diff-check gates. Cache writes 781,230 5-minute, 0 1-hour; exact USD 5.3309806. Second fold: `--since 2026-10-27T08:09:26Z --until 2026-10-27T08:33:10Z`, just before this edit: the fold commit and push, then the invariant review (NEEDS-WORK) fixes (contract amendment 3, the plate summary on the save path's calculation, the newline submit limited to wrapping sizes) and the walk-through fixes (wrapping titles, AX placeholder labels), a simulator check and the FoodLedgerKit, app test and diff-check gates. Cache writes 871,829 5-minute, 0 1-hour; exact USD 7.9958124. Token totals are not evidence of productivity, quality or provider efficiency.

## WHR-335-2026-10-30: Claude Code plural household containers (#335)

One `claude-opus-5-5` subagent, transcript `subagents/agent-a13ad724c5e0c36d8.jsonl` in session `7521cbba-58e0-451b-ad06-633ab6b5a737`, for #335 (`food-query-parser-v10` and `food-query-interpretation-v3`: "3 mugs of tea" and the other plural containers clarify as household portions and search the food text). The window is bounded by `date -u` captures, `2026-10-30T14:01:18Z` to `2026-10-30T14:19:24Z`, just before this ledger edit. It covers reading the issue and code, the parser and interpretation change, tests and docs, the synthetic-v9 evaluation (first run on parser v9, final on v10), the retrieval replay (including a replay on `main` for comparison) and the FoodLedgerKit and boundary gates. The commit after this edit, the push and the PR are outside the window. The orchestrating session and any reviewers are not included.

Pricing checked 25 October 2026 (WHR-316-2026-10-25-L1A), not re-checked on the day of this entry: `claude-opus-5-5` USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache hit, 20/M output. API-equivalent comparison under a Claude subscription, not a charge.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Plural household containers (#335), subagent | 5,187,100 (4,987,050) | 199,966 | 33,070 | 5,220,170 | $2.66 |
| Invariant review fold: route-change docs and cases (#335), subagent | 3,970,301 (3,793,088) | 177,163 | 23,187 | 3,993,488 | $2.11 |

Boundary: `phase_usage.py --format claude --since 2026-10-30T14:01:18Z --until 2026-10-30T14:19:24Z` on the subagent transcript alone. Cache writes 199,966 5-minute, 0 1-hour; exact USD 2.658976. Review fold: `--since 2026-10-30T14:19:24Z --until 2026-10-30T14:35:10Z`, just before this edit: the first commit, push and PR #340, then the fixes for the #340 invariant review (PASS with three low findings): the documented route changes, 11 more synthetic-v9 cases with both runs regenerated, the trailing-plural tests, the retrieval replay and the FoodLedgerKit, boundary and evaluation gates. Cache writes 177,163 5-minute, 0 1-hour; exact USD 2.1083726. Local Swift builds and tests use no API tokens and are not priced.

Token totals are not evidence of productivity, quality or provider efficiency.

## WHR-337-2026-10-30: Claude Code "How you got it" whole at AX5 (#337)

One `claude-opus-5-5` subagent, transcript `subagents/agent-a7df989ffa5015d6e.jsonl` in session `7521cbba-58e0-451b-ad06-633ab6b5a737`. The window runs from the subagent's first message (`2026-10-30T14:00:43Z`) to `2026-10-30T15:58:53Z`, just before this ledger edit (UTC). It covers reading the issue, PR #336 and the code, the shared stacking menu picker, the contract amendment, the tests (including a first hosted test that read the accessibility tree, replaced by a paged OCR render), the before and after renders in the iPhone 17 Pro simulator, and every gate (FoodLedgerKit run three times, one verbatim run exiting 1 with no failing test visible in the truncated output, then clean). The commit, push and PR fall after the window. The orchestrating session and any later review or journey QA are not included.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| "How you got it" whole at AX5 (#337), subagent | 9,735,248 (7,929,615) | 1,805,485 | 37,613 | 9,772,861 | $11.37 |

`phase_usage.py --format claude --since 2026-10-30T14:00:43Z --until 2026-10-30T15:58:53Z` on the subagent transcript alone. Cache writes 1,805,485 5-minute, 0 1-hour; exact USD 11.3662. Pricing: the Claude Opus 5.5 rates recorded in WHR-93-2026-10-20q (USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output), not re-checked today. An API-equivalent comparison under a Claude subscription, not a charge. Rendered screenshots are image input inside the same transcript and are included. Token totals are not evidence of productivity, quality or provider efficiency.

## WHR-342-2026-10-30: Claude Code label photo session test crash (#342)

One `claude-opus-5-5` subagent, transcript `subagents/agent-a58e4081a45d342c1.jsonl` in session `7521cbba-58e0-451b-ad06-633ab6b5a737`, for #342 (the intermittent signal 11 in `LabelPhotoReadSessionTests`, a racy held-attempt test double). The window runs from the subagent's first message (`2026-10-30T16:03:06Z`) to `2026-10-30T16:28:57Z` (a `date -u` capture just before this ledger edit). It covers reading the CI log, the repeated-run and Thread Sanitizer reproduction, filing the issue, the test double fix, the after-fix loops and the gate run. The commit, push and PR after this edit are outside the window. The orchestrating session is not included.

Pricing: the Claude Opus 5.5 rates recorded in WHR-316-2026-10-25-L1A (USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache hit, 20/M output), not re-checked on the day of this entry. API-equivalent comparison under a Claude subscription, not a charge.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Label photo session test crash (#342), subagent | 5,198,867 (4,871,627) | 327,146 | 32,640 | 5,231,507 | $3.26 |

Boundary: `phase_usage.py --format claude --since 2026-10-30T16:03:06Z --until 2026-10-30T16:28:57Z` on the subagent transcript alone. Cache writes 327,146 5-minute, 0 1-hour; exact USD 3.2632314. Local Swift builds, test loops and sanitiser runs use no API tokens and are not priced.

Token totals are not evidence of productivity, quality or provider efficiency.

## WHR-312-2026-10-31: Claude Code food daily export v2 contract draft (#312)

One `claude-opus-5-5` subagent, transcript `subagents/agent-ada8a2a2f258f14af.jsonl` in session `7521cbba-58e0-451b-ad06-633ab6b5a737`, for the docs-only draft of `docs/food-daily-export-contract-v2.md`. The window runs from the subagent's first message (`2026-10-30T16:18:16Z`) to `2026-10-30T16:23:29Z`, just before this ledger edit (UTC). It covers reading the issue, the export contracts, the egress list, the export builder, Drive identity policy, estimate rules and goldens, and writing the contract and its index entry. The commit, push and PR fall after the window. The orchestrating session, the owner's decisions and the later architecture gate are not included.

Pricing checked 25 October 2026 (WHR-316-2026-10-25-L1A), not re-checked on the day of this entry: `claude-opus-5-5` USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache hit, 20/M output. API-equivalent comparison under a Claude subscription, not a charge.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Food daily export v2 contract draft (#312), subagent | 3,643,087 (3,497,777) | 145,254 | 28,735 | 3,671,822 | $2.00 |
| Architecture gate fold and owner-delegated decisions (#312), subagent | 1,854,994 (1,838,854) | 16,118 | 13,294 | 1,868,288 | $0.71 |

Boundary: `phase_usage.py --format claude --since 2026-10-30T16:18:16Z --until 2026-10-30T16:23:29Z` on the subagent transcript alone. Cache writes 145,254 5-minute, 0 1-hour; exact USD 2.0007494. Fold: `--since 2026-10-30T16:23:29Z --until 2026-10-30T16:29:25Z`, just before this edit: the first commit, push and PR #343, then folding the architecture gate (PASS WITH CHANGES, F1 to F8) and the owner-delegated Q1 to Q8 decisions into the contract, and filing #344 for Q4. Cache writes 16,118 5-minute, 0 1-hour; exact USD 0.7143288. The gate reviewer is not included. Token totals are not evidence of productivity, quality or provider efficiency.

## WHR-346-2026-10-31: Claude Code AX5 Food details fields and Save bar line (#346, #347)

One `claude-opus-5-5` subagent, transcript `subagents/agent-a8372b57560224778.jsonl` in session `7521cbba-58e0-451b-ad06-633ab6b5a737`, with the two reviewers it launched in parallel: `invariant-reviewer` (`subagents/agent-a5d4933834a17a5d5.jsonl`) and `journey-qa` (`subagents/agent-a8fad306f52da7a59.jsonl`). The window runs from the subagent's first message (`2026-10-31T01:42:42Z`) to `2026-10-31T02:21:30Z`, just before this ledger edit (UTC). It covers waiting for PR #341, reading both issues and the code, the wrapping Food details field and the pinned line change, the presentation and hosted OCR tests (with one deliberate negative run against the one-line field), both reviews, the fold of the reviewer's question and every gate. The commit, push and PR fall after the window. The orchestrating session is not included.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| AX5 Food details fields and Save bar line (#346, #347), implementing subagent | 8,193,202 (7,608,501) | 584,561 | 36,800 | 8,230,002 | $5.18 |
| Invariant review | 90,397 (61,530) | 28,859 | 3,846 | 94,243 | $0.23 |
| Journey QA (simulator, screenshots as image input) | 8,781,927 (8,552,826) | 228,975 | 29,558 | 8,811,485 | $3.45 |
| **Subtotal** | 17,065,526 (16,222,857) | 842,395 | 70,204 | 17,135,730 | $8.86 |

`phase_usage.py --format claude --since 2026-10-31T01:42:42Z --until 2026-10-31T02:21:30Z` on each transcript separately; all cache writes are 5-minute, 0 1-hour; exact USD 5.1810652, 0.233553 and 3.4471042 (8.8617224 in total). Pricing: the Claude Opus 5.5 rates recorded in WHR-93-2026-10-20q (USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output), not re-checked today. An API-equivalent comparison under a Claude subscription, not a charge. Local builds, simulator runs and test loops use no API tokens and are not priced. Token totals are not evidence of productivity, quality or provider efficiency.

## WHR-349-2026-10-31: Claude Code Food details height after Done and Edit food footer (#349, #350)

One `claude-opus-5-5` subagent, transcript `subagents/agent-a9b71be8de1e6199f.jsonl` in session `7521cbba-58e0-451b-ad06-633ab6b5a737`, with the two reviewers it launched in parallel and later resumed for a re-check: `invariant-reviewer` (`subagents/agent-acc1f27abcb4b1c35.jsonl`) and `journey-qa` (`subagents/agent-af882040b97bbe504.jsonl`). The window runs from the subagent's first message (`2026-10-31T02:25:52Z`) to `2026-10-31T04:00:36Z`, just before this ledger edit (UTC). It covers waiting for PR #348, reading both issues and the code, a hosted reproduction attempt for #349 that could not tell the extra-height state apart (dropped), the first fix (renewing the field's identity), which the existing hosted reason-field test showed broke a second edit, the replacement fix (writing the shown text after focus is released, with the draft normalised at once), the Edit food footer and its test, both reviews and their re-checks, and every gate. The commit amend, push and PR fall after the window. The orchestrating session is not included.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Food details height after Done and Edit food footer (#349, #350), implementing subagent | 12,729,006 (11,287,091) | 1,441,735 | 62,949 | 12,791,955 | $10.73 |
| Invariant review and re-check | 410,517 (334,070) | 76,417 | 11,798 | 422,315 | $0.68 |
| Journey QA and re-run (simulator, screenshots as image input) | 32,982,065 (31,275,501) | 1,706,278 | 76,888 | 33,058,953 | $16.33 |
| **Subtotal** | 46,121,588 (42,896,662) | 3,224,430 | 151,635 | 46,273,223 | $27.74 |

`phase_usage.py --format claude --since 2026-10-31T02:25:52Z --until 2026-10-31T04:00:36Z` on each transcript separately; all cache writes are 5-minute, 0 1-hour; exact USD 10.7257932, 0.684979 and 16.3253942 (27.7361664 in total). Pricing: the Claude Opus 5.5 rates recorded in WHR-93-2026-10-20q (USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output), not re-checked today. An API-equivalent comparison under a Claude subscription, not a charge. Local builds, simulator runs and test loops use no API tokens and are not priced. Token totals are not evidence of productivity, quality or provider efficiency.

## WHR-355-2026-10-31: Claude Code Logged banner Undo recheck and regression test (#355)

One `claude-opus-5-5` subagent, transcript `subagents/agent-aa89c64bd352d0a4a.jsonl` in session `7521cbba-58e0-451b-ad06-633ab6b5a737`, with the `invariant-reviewer` it launched (`subagents/agent-a358b519b6341f71d.jsonl`). `journey-qa` was not launched because no UI behaviour changed. The window runs from the subagent's start (`2026-10-31T04:58:00Z`) to `2026-10-31T06:09:55Z`, just before this ledger edit (UTC). It covers reading the issue, the banner, its callers and the remove path, the simulator recheck at Large and AX5 (with a screen recording, and removing the synthetic entries afterwards), the hosted regression test (one attempt through the accessibility tree that SwiftUI does not expose in hosted tests, then the rendered banner's Undo closure), the review and its fold, and every gate. The commit, push and PR fall after the window. The orchestrating session is not included.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Logged banner Undo recheck and regression test (#355), implementing subagent (simulator, screenshots as image input) | 26,881,704 (25,718,280) | 1,163,092 | 73,405 | 26,955,109 | $12.43 |
| Invariant review | 145,344 (111,714) | 33,618 | 6,366 | 151,710 | $0.32 |
| **Subtotal** | 27,027,048 (25,829,994) | 1,196,710 | 79,771 | 27,106,819 | $12.75 |

`phase_usage.py --format claude --since 2026-10-31T04:58:00Z --until 2026-10-31T06:09:55Z` on each transcript separately; all cache writes are 5-minute, 0 1-hour; exact USD 12.428544 and 0.3178008 (12.7463448 in total). Pricing: the Claude Opus 5.5 rates recorded in WHR-93-2026-10-20q (USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output), not re-checked today. An API-equivalent comparison under a Claude subscription, not a charge. Local builds, simulator runs and test loops use no API tokens and are not priced. Token totals are not evidence of productivity, quality or provider efficiency.

## WHR-CI-2026-10-31: Claude Code FoodLedgerKit CI job timeout

One `claude-opus-5-5` subagent, transcript `subagents/agent-ae33ccb35c45b38cf.jsonl` in session `7521cbba-58e0-451b-ad06-633ab6b5a737`, with the `invariant-reviewer` it launched (`subagents/agent-a2384e75333219c87.jsonl`). The start was recorded at `2026-10-31T07:39:44Z`; the window opens at `2026-10-31T07:39:00Z` so the subagent's first turn before that recording is included, and runs to `2026-10-31T07:45:39Z`, just before this ledger edit (UTC). It covers reading the failing and cancelled runs and job logs, the workflow and CI analysis doc change, the review and its fold, the CI helper tests and `git diff --check`. The commit, push and PR fall after the window. The orchestrating session is not included.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| FoodLedgerKit CI job timeout, implementing subagent | 2,423,789 (2,316,663) | 107,070 | 12,721 | 2,436,510 | $1.25 |
| Invariant review | 263,458 (233,023) | 30,411 | 7,700 | 271,158 | $0.35 |
| **Subtotal** | 2,687,247 (2,549,686) | 137,481 | 20,421 | 2,707,668 | $1.61 |

`phase_usage.py --format claude --since 2026-10-31T07:39:00Z --until 2026-10-31T07:45:39Z` on each transcript separately; all cache writes are 5-minute, 0 1-hour; exact USD 1.2533266 and 0.3527556 (1.6060822 in total). Pricing: the Claude Opus 5.5 rates recorded in WHR-93-2026-10-20q (USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output), not re-checked today. An API-equivalent comparison under a Claude subscription, not a charge. GitHub Actions minutes use no API tokens and are not priced. Token totals are not evidence of productivity, quality or provider efficiency.

## WHR-357-2026-10-31: Claude Code Logged banner timing edges (#357)

One `claude-opus-5-5` subagent, transcript `subagents/agent-affef6839a2343ee4.jsonl` in session `7521cbba-58e0-451b-ad06-633ab6b5a737`, with the two reviewers it launched in parallel: `invariant-reviewer` (`subagents/agent-ac04288f5e023e32f.jsonl`) and `journey-qa` (`subagents/agent-a75ca033fde07ce0b.jsonl`, including its retest of the folds). The window runs from the subagent's start (`2026-10-31T06:20:36Z`) to `2026-10-31T07:08:08Z`, just before this ledger edit (UTC). It covers waiting for PR #356, reading the issue and the banner, the synchronous Undo start, the press-held expiry and the tap shield, the timing tests, the phase 4 doc amendment, both reviews and their folds (press reset per banner, the shield's hit shape and logged layout), and the gates up to analyze. The full app test gate, commit, push and PR fall after the window. The orchestrating session is not included.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Logged banner timing edges (#357), implementing subagent | 3,672,056 (3,257,877) | 414,111 | 32,083 | 3,704,139 | $3.36 |
| Invariant review | 292,794 (248,733) | 44,043 | 12,935 | 305,729 | $0.53 |
| Journey QA at default and AX5, with the fold retest (simulator, screenshots as image input) | 29,020,400 (28,512,519) | 507,555 | 90,598 | 29,110,998 | $10.05 |
| **Subtotal** | 32,985,250 (32,019,129) | 965,709 | 135,616 | 33,120,866 | $13.95 |
| Re-review fold (#360): bottom-pinned outcome card, lift-order test, deterministic hosted Undo test, implementing subagent | 3,341,699 (3,013,816) | 327,841 | 11,740 | 3,353,439 | $2.48 |
| Journey QA recheck of the outcome card position at default and AX5 | 10,631,284 (10,436,574) | 194,546 | 29,292 | 10,660,576 | $3.65 |
| **Total** | 46,958,233 (45,469,519) | 1,488,096 | 176,648 | 47,134,881 | $20.07 |

`phase_usage.py --format claude --since 2026-10-31T06:20:36Z --until 2026-10-31T07:08:08Z` on each transcript separately; all cache writes are 5-minute, 0 1-hour; exact USD 3.3640624, 0.5287336 and 10.0535428 (13.9463388 in total). Pricing: the Claude Opus 5.5 rates recorded in WHR-93-2026-10-20q (USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output), not re-checked today. An API-equivalent comparison under a Claude subscription, not a charge. Local builds, simulator runs and test loops use no API tokens and are not priced. Re-review fold: `--since 2026-10-31T07:25:00Z --until 2026-10-31T07:57:38Z`, just before this edit, on the subagent transcript and the new `journey-qa` transcript (`subagents/agent-aa2bd4ba0539bffc0.jsonl`): the coordinator's re-review finding (centred outcome card) and the main CI failure of the #356 hosted test, the fixes, a negative alignment run, 20 iterations of the hosted test and the gates up to the diff check; exact USD 2.4769362 and 3.6465408 (6.123477; 20.0698158 with the first window). The gap from 07:08:08Z to 07:25:00Z (commit, push, PR #360 and the first report) and the coordinator's re-review are not measured. Token totals are not evidence of productivity, quality or provider efficiency.

## WHR-353-2026-10-31: Claude Code list household containers (#353)

One `claude-opus-5-5` subagent, transcript `subagents/agent-afd3a95536649ab40.jsonl` in session `7521cbba-58e0-451b-ad06-633ab6b5a737`, with the two reviewers it launched in parallel: `invariant-reviewer` (`subagents/agent-a97ae734c90b5687d.jsonl`) and `journey-qa` (`subagents/agent-a9dc10122719b7d0f.jsonl`, resumed once for a retry). The window runs from the subagent's start boundary (`2026-10-31T04:58:00Z`, recorded at the start) to `2026-10-31T06:29:04Z`, just before this ledger edit (UTC). It covers reading the issue, contracts and code, a probe of search behaviour, the shared `HouseholdContainerRule`, `food-list-lexical-v6` and its contract, the tests, the base-commit replay comparison, the invariant review and its fold, and every gate (run twice, before and after the fold). Journey QA did not run: simulator access was declined or unanswered, and the retry waited behind another agent's simulator run until it was stood down; its stand-down reply falls after the window. The push and PR fall after the window. The orchestrating session is not included.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| List household containers (#353), implementing subagent | 22,235,882 (21,201,720) | 1,033,928 | 96,465 | 22,332,347 | $11.34 |
| Invariant review | 604,937 (542,066) | 62,843 | 12,281 | 617,218 | $0.67 |
| Journey QA (build only; not run) | 1,355,058 (1,186,782) | 168,240 | 5,336 | 1,360,394 | $1.19 |
| **Subtotal** | 24,195,877 (22,930,568) | 1,265,011 | 114,082 | 24,309,959 | $13.19 |

`phase_usage.py --format claude --since 2026-10-31T04:58:00Z --until 2026-10-31T06:29:04Z` on each transcript separately; all cache writes are 5-minute, 0 1-hour; exact USD 11.34022, 0.6683602 and 1.1854204 (13.1940006 in total). Pricing: the Claude Opus 5.5 rates recorded in WHR-93-2026-10-20q (USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output), not re-checked today. An API-equivalent comparison under a Claude subscription, not a charge. Local builds, simulator runs and test loops use no API tokens and are not priced. Token totals are not evidence of productivity, quality or provider efficiency.

## WHR-359-2026-10-31: Claude Code household measures in search and list queries (#359)

One `claude-opus-5-5` subagent, transcript `subagents/agent-a6da4fad6debc37a7.jsonl` in session `7521cbba-58e0-451b-ad06-633ab6b5a737`, with the two reviewers it launched: `architecture-gate` (`subagents/agent-a9570fc1ad69083d6.jsonl`) and `invariant-reviewer` (`subagents/agent-a7398ad2a873995d9.jsonl`). The window runs from the subagent's start boundary (`2026-10-31T12:50:48Z`, recorded at the start) to `2026-10-31T13:54:35Z`, just before this ledger edit (UTC). It covers reading the issue, contracts and code, a probe of search and list behaviour, the architecture gate and its fold, `food-query-interpretation-v4`, `food-list-lexical-v7` and their contracts, the tests, both evaluation steps, the invariant review and its fold, and the gates up to the app test run, which was still running at the window end. The app test result, the post-fold analysis, the commit, push, PR and handover fall after the window. Journey QA was not run. The orchestrating session is not included.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Household measures in search and lists (#359), implementing subagent | 12,697,339 (11,700,974) | 996,219 | 80,594 | 12,777,933 | $8.93 |
| Architecture gate | 128,663 (96,283) | 32,370 | 6,168 | 134,831 | $0.30 |
| Invariant review | 316,715 (251,333) | 65,366 | 9,443 | 326,158 | $0.57 |
| **Subtotal** | 13,142,717 (12,048,590) | 1,093,955 | 96,205 | 13,238,922 | $9.80 |

`phase_usage.py --format claude --since 2026-10-31T12:50:48Z --until 2026-10-31T13:54:35Z` on each transcript separately; all cache writes are 5-minute, 0 1-hour; exact USD 8.9337538, 0.3045066 and 0.5660206 (9.8042810 in total). Pricing: the Claude Opus 5.5 rates recorded in WHR-93-2026-10-20q (USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output), not re-checked today. An API-equivalent comparison under a Claude subscription, not a charge. Local builds, simulator runs, evaluations and test loops use no API tokens and are not priced. Token totals are not evidence of productivity, quality or provider efficiency.

## WHR-352-2026-10-31: Claude Code Food details Done key and Close discards unapplied edits (#352)

One `claude-opus-5-5` subagent, transcript `subagents/agent-a41c2e50ffd3db3a5.jsonl` in session `7521cbba-58e0-451b-ad06-633ab6b5a737`, with the two reviewers it launched in parallel: `invariant-reviewer` (`subagents/agent-a46af98254f490b69.jsonl`) and `journey-qa` (`subagents/agent-a34fe130c5c43cb6a.jsonl`). The start was recorded at `2026-10-31T12:50:47Z`; the window opens at `2026-10-31T12:50:00Z` so the subagent's first turn before that recording is included, and runs to `2026-10-31T14:20:43Z`, just before this ledger edit (UTC). It covers reading the issue and code, checking how the app's other editing sheets treat unapplied edits, the Done key and the `FoodDetailsDraftSession` change, the pure and hosted tests, both reviews (no fold needed), waiting for the shared simulator lock, and every gate. The commit amend, push and PR fall after the window. The orchestrating session is not included.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Food details Done key and Close discards unapplied edits (#352), implementing subagent | 5,284,491 (4,471,183) | 813,208 | 22,928 | 5,307,419 | $5.42 |
| Invariant review | 169,339 (143,530) | 25,793 | 4,262 | 173,601 | $0.24 |
| Journey QA at default and AX5 (simulator, screenshots as image input) | 15,512,998 (15,012,211) | 500,611 | 36,790 | 15,549,788 | $6.24 |
| **Subtotal** | 20,966,828 (19,626,924) | 1,339,612 | 63,980 | 21,030,808 | $11.90 |

`phase_usage.py --format claude --since 2026-10-31T12:50:00Z --until 2026-10-31T14:20:43Z` on each transcript separately; all cache writes are 5-minute, 0 1-hour; exact USD 5.4192366, 0.242975 and 6.2420012 (11.9042128 in total). Pricing: the Claude Opus 5.5 rates recorded in WHR-93-2026-10-20q (USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output), not re-checked today. An API-equivalent comparison under a Claude subscription, not a charge. Local builds, simulator runs and test loops use no API tokens and are not priced. Token totals are not evidence of productivity, quality or provider efficiency.

## WHR-363-2026-10-31: Claude Code Food Log Add food label centred (#363)

One `claude-opus-5-5` subagent, transcript `subagents/agent-a7422094433823452.jsonl` in session `7521cbba-58e0-451b-ad06-633ab6b5a737` (the same subagent as WHR-361, in a later window), with the two reviewers it launched in parallel: `invariant-reviewer` (`subagents/agent-a500df55ae1dcb313.jsonl`) and `journey-qa` (`subagents/agent-a1e8277290f79cf1b.jsonl`). The start was recorded at `2026-10-31T13:55:12Z`; the window runs from `2026-10-31T13:55:00Z` to `2026-10-31T15:05:00Z`, just before this ledger edit (UTC). It covers waiting for the shared simulator, the centring test, the simulator check that found the invisible icon, the fix, the gates, both reviews and the test fold. The ledger commit, push and PR fall after the window. The orchestrating session is not included.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Add food label centred (#363), implementing subagent | 9,193,353 (8,147,071) | 1,046,192 | 26,580 | 9,219,933 | $7.39 |
| Invariant review | 90,310 (67,357) | 22,943 | 4,610 | 94,920 | $0.22 |
| Journey QA at default, AX2 and AX5, light and dark (simulator, screenshots as image input) | 6,143,221 (5,843,052) | 300,049 | 20,729 | 6,163,950 | $3.08 |
| **Subtotal** | 15,426,884 (14,057,480) | 1,369,184 | 51,919 | 15,478,803 | $10.70 |

`phase_usage.py --format claude --since 2026-10-31T13:55:00Z --until 2026-10-31T15:05:00Z` on each transcript separately; all cache writes are 5-minute, 0 1-hour; exact USD 7.3923342, 0.2204264 and 3.0839154 (10.696676 in total). Pricing: the Claude Opus 5.5 rates recorded in WHR-93-2026-10-20q (USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output), not re-checked today. An API-equivalent comparison under a Claude subscription, not a charge. Local builds, simulator runs and test loops use no API tokens and are not priced. Token totals are not evidence of productivity, quality or provider efficiency.

## WHR-361-2026-10-31: Claude Code Logged banner dismissed on a Food Log day change (#361)

One `claude-opus-5-5` subagent, transcript `subagents/agent-a7422094433823452.jsonl` in session `7521cbba-58e0-451b-ad06-633ab6b5a737`, with the two reviewers it launched in parallel: `invariant-reviewer` (`subagents/agent-a8090886b215a5d15.jsonl`, resumed once for the fold re-review) and `journey-qa` (`subagents/agent-a71e131cd40ca6470.jsonl`). The start was recorded at `2026-10-31T12:50:59Z`; the window opens at `2026-10-31T12:50:00Z` so the subagent's first turns before that recording are included, and runs to `2026-10-31T13:42:00Z`, just before this ledger edit (UTC). It covers reading the issues, the banner and Food Log code, the day-change hook and its wiring, the tests, the review fold (dismiss only while Undo is offered), the re-review, journey QA at default and AX5, and the gates up to the second analyze. The second app test run, commit of this row, push and PR fall after the window. The orchestrating session is not included.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Logged banner on a day change (#361), implementing subagent | 7,580,576 (7,200,713) | 379,737 | 25,822 | 7,606,398 | $3.86 |
| Invariant review, with the fold re-review | 424,415 (341,603) | 82,784 | 7,958 | 432,373 | $0.64 |
| Journey QA at default and AX5, light and dark (simulator, screenshots as image input) | 19,413,793 (19,130,891) | 282,672 | 47,456 | 19,461,249 | $6.19 |
| **Subtotal** | 27,418,784 (26,673,207) | 745,193 | 81,236 | 27,500,020 | $10.69 |

`phase_usage.py --format claude --since 2026-10-31T12:50:00Z --until 2026-10-31T13:42:00Z` on each transcript separately; all cache writes are 5-minute, 0 1-hour; exact USD 3.8557716, 0.6415126 and 6.1895782 (10.6868624 in total). Pricing: the Claude Opus 5.5 rates recorded in WHR-93-2026-10-20q (USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output), not re-checked today. An API-equivalent comparison under a Claude subscription, not a charge. Local builds, simulator runs and test loops use no API tokens and are not priced. Token totals are not evidence of productivity, quality or provider efficiency.

## WHR-354-2026-10-31: Claude Code Food Log loading state hardened (#354, not reproduced)

One `claude-opus-5-5` subagent, transcript `subagents/agent-a7422094433823452.jsonl` in session `7521cbba-58e0-451b-ad06-633ab6b5a737` (the same subagent as WHR-361 and WHR-363, in a later window), with the two reviewers it launched in parallel: `invariant-reviewer` (`subagents/agent-ac5fb043f8644fd29.jsonl`) and `journey-qa` (`subagents/agent-a7d82439fe58b0627.jsonl`, 11 reproduction attempts and the Food Log states). The start was recorded at `2026-10-31T15:06:28Z`; the window runs from `2026-10-31T15:06:00Z` to `2026-10-31T15:39:30Z`, just before this ledger edit (UTC). It covers reading the navigation and barcode code, a failed manual reproduction attempt, the view model hardening and its tests, every gate, both reviews and the journey QA. The ledger commit, push and PR fall after the window. The orchestrating session is not included.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Food Log loading state (#354), implementing subagent | 6,925,064 (6,587,315) | 337,697 | 22,913 | 6,947,977 | $3.46 |
| Invariant review | 263,456 (215,968) | 47,472 | 12,310 | 275,766 | $0.53 |
| Journey QA: reproduction attempts and Food Log states (simulator, screenshots as image input) | 17,193,831 (16,776,843) | 416,802 | 53,275 | 17,247,106 | $6.51 |
| **Subtotal** | 24,382,351 (23,580,126) | 801,971 | 88,498 | 24,470,849 | $10.50 |

`phase_usage.py --format claude --since 2026-10-31T15:06:00Z --until 2026-10-31T15:39:30Z` on each transcript separately; all cache writes are 5-minute, 0 1-hour; exact USD 3.464416, 0.5268176 and 6.5056226 (10.4968562 in total). Pricing: the Claude Opus 5.5 rates recorded in WHR-93-2026-10-20q (USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output), not re-checked today. An API-equivalent comparison under a Claude subscription, not a charge. Local builds, simulator runs and test loops use no API tokens and are not priced. Token totals are not evidence of productivity, quality or provider efficiency.

## WHR-371-2026-11-02: Claude Code UK English pasted label plan (#371, P0)

One Claude Code session (`claude-opus-5-5`) wrote `docs/pasted-nutrition-label-uk-english-v1.md`, recorded the owner's eleven decisions and applied one `architecture-gate` subagent pass (PASS WITH CHANGES, 14 findings). Documentation only; no product code and no real label text.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| UK English pasted label plan and gate (#371), coordinator session | Unmeasured | Unmeasured | Unmeasured | Unmeasured | Unmeasured |
| UK English pasted label architecture gate (#371), subagent | Unmeasured | Unmeasured | Unmeasured | Unmeasured | Unmeasured |

Unmeasured: no start boundary was captured when the phase began, so no figure is estimated. Token totals are not evidence of productivity, quality or provider efficiency.

## WHR-371-2026-11-02b: Claude Code UK English development set (#371, P1)

The coordinator session (`claude-opus-5-5`, session `af79238e-bf1c-4e94-955a-e13124c352b8`) built the development-only harness and its tests, ran and scored the set and wrote the counts-only results; one collector subagent (`subagents/agent-a557fd761d22bafd9.jsonl`) collected and transcribed the 24 private labels. The coordinator window runs from `2026-11-02T20:45:34Z` (captured with `date -u` when P1 began) to `2026-11-02T21:36:46Z`; the subagent is measured over its whole transcript, which lies inside that window. Cache writes: coordinator 83,659 1-hour, subagent 266,389 5-minute.

Pricing uses the Claude Opus 5.5 rates recorded in WHR-296-2026-10-23 (USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output); they were not re-checked on the day of this entry. API-equivalent comparison under a Claude subscription, not a charge.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| UK development harness, run and results (#371), coordinator session | 10,043,829 (9,960,086) | 83,659 | 32,336 | 10,076,165 | $3.31 |
| UK development set collection and transcription (#371), collector subagent | 31,709,205 (31,442,434) | 266,389 | 86,772 | 31,795,977 | $9.36 |
| **Subtotal** | 41,753,034 (41,402,520) | 350,048 | 119,108 | 41,872,142 | $12.67 |

`phase_usage.py --format claude --since 2026-11-02T20:45:34Z --until 2026-11-02T21:36:46Z` on the session transcript and `phase_usage.py --format claude` on the subagent transcript; exact USD 3.3083452 and 9.3573998. Excluded: this ledger edit and anything after the window. Token totals are not evidence of productivity, quality or provider efficiency.

## WHR-369-2026-11-03: Claude Code Health report read errors (#369)

One Claude Code session (`claude-opus-5-5`) coordinated; one general-purpose subagent found the cause and wrote the fix and tests, and one `invariant-reviewer` subagent reviewed the diff (PASS). The owner approved the report following Home's D5 rule.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Health report read errors (#369), coordinator session | Unmeasured | Unmeasured | Unmeasured | Unmeasured | Unmeasured |
| Root cause, fix and tests (#369), subagent | 2,698,173 (2,588,735) | 109,378 | 17,752 | 2,715,925 | $1.42 |
| Invariant review (#369), subagent | 202,728 (171,420) | 31,292 | 4,999 | 207,727 | $0.29 |
| **Subtotal (subagents)** | 2,900,901 (2,760,155) | 140,670 | 22,751 | 2,923,652 | $1.71 |

`phase_usage.py --format claude` on each subagent transcript (whole transcript as the boundary); all cache writes are 5-minute; exact USD 1.4199 and 0.2908 (1.7087 in total). The coordinator session is Unmeasured: no start boundary was captured when the phase began, so no figure is estimated. Pricing: the Claude Opus 5.5 rates recorded in WHR-93-2026-10-20q (USD 4/M base input, 5/M 5-minute cache write, 0.20/M cache read, 20/M output), not re-checked today. An API-equivalent comparison under a Claude subscription, not a charge. Local builds and simulator test runs use no API tokens and are not priced. Token totals are not evidence of productivity, quality or provider efficiency.

## WHR-371-2026-11-03: Claude Code UK reader P2a (#371), with the #375 fix

The coordinator session (`claude-opus-5-5`, session `af79238e-bf1c-4e94-955a-e13124c352b8`) merged the plan and P1 PRs, wrote the P2a spec and took it through three `architecture-gate` rounds, built the UK reader target, adapter, identity v2 and tests, re-ran the private development set, and in the same window built the #375 shipped-path fix (its own PR). Subagents in the window: the architecture gate (three rounds), one `invariant-reviewer` and one `validator` for P2a. The window runs from `2026-11-03T06:17:16Z` (the owner's message that started this work, read from the transcript, since no `date -u` boundary was captured) to `2026-11-03T07:06:59Z`. The P2a and #375 work interleave in one window and are not separated; the #375 PR records this row rather than a figure of its own. Cache writes: coordinator 223,243 1-hour; subagents 390,259 5-minute and 1,035 1-hour.

Pricing uses the Claude Opus 5.5 rates recorded in WHR-296-2026-10-23 (USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output); they were not re-checked on the day of this entry. API-equivalent comparison under a Claude subscription, not a charge.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| UK reader P2a and #375 fix (#371), coordinator session | 28,269,712 (28,046,229) | 223,243 | 113,068 | 28,382,780 | $9.66 |
| P2a gate, review and validation (#371), subagents in the window | 4,789,683 (4,398,247) | 391,294 | 89,851 | 4,879,534 | $4.64 |
| **Subtotal** | 33,059,395 (32,444,476) | 614,537 | 202,919 | 33,262,314 | $14.29 |

`phase_usage.py --format claude --since 2026-11-03T06:17:16Z --until 2026-11-03T07:06:59Z` on the session transcript, without and with `--include-subagents` (the subagent row is the difference); exact USD 9.6575098 and 14.2943222. Excluded: the #375 validator, which was still running at the window's end, this ledger edit and anything after the window. Token totals are not evidence of productivity, quality or provider efficiency.

## WHR-375-2026-11-03: Claude Code per 100 header guard (#375)

Built by the coordinator session of WHR-371-2026-11-03 (UK reader P2a), interleaved with that work in one window, so it has no separate figure: its usage is inside that row, recorded with the P2a PR. The validator subagent that ran this fix's gates finished after that window and is not counted anywhere. Token totals are not evidence of productivity, quality or provider efficiency.

## WHR-381-2026-11-03: Claude Code dark chocolate nutrient sources investigation and plan (#381)

One Claude Code session (`claude-opus-5-5`, session `8abede54-9564-4edc-9de1-c099dbc90ead`) reproduced the dark chocolate search results with a throwaway probe test (removed), surveyed composition sources, wrote `docs/dark-chocolate-nutrient-sources-investigation.md`, recorded the owner's three decisions and opened #381 to #384. Documentation only; no product code. No subagents. The session began with this task, so its whole transcript up to `2026-11-03T08:28:16Z` is the boundary; all 207,273 cache writes are 1-hour.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Dark chocolate investigation and A, B, C plan (#381), coordinator session | 11,986,511 (11,779,092) | 207,273 | 59,641 | 12,046,152 | $5.21 |

`phase_usage.py --format claude --until 2026-11-03T08:28:16Z` on the session transcript; exact USD 5.2074064. Excluded: issue creation, this ledger edit, the commit and the PR after that time. Pricing: the Claude Opus 5.5 rates recorded in WHR-296-2026-10-23 (USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output), not re-checked today. An API-equivalent comparison under a Claude subscription, not a charge. Local builds and test runs use no API tokens and are not priced. Token totals are not evidence of productivity, quality or provider efficiency.

## WHR-370-2026-11-03: Claude Code named-dish amount pre-fill (#370)

One Claude Code session (`claude-opus-5-5`) coordinated; subagents investigated the cause, walked the journey twice in the simulator and reviewed the diff (`invariant-reviewer`, PASS); one general-purpose subagent wrote the v73 contract amendment, the discovery v4 and interpretation v5 change, the review message display and the tests. The owner approved pre-filling Confirm from a named dish's exact amount on 3 November 2026.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Named-dish amount pre-fill (#370), coordinator session | Unmeasured | Unmeasured | Unmeasured | Unmeasured | Unmeasured |
| Root-cause investigation (#370), subagent | 2,717,151 (2,586,235) | 130,862 | 12,600 | 2,729,751 | $1.42 |
| Journey QA: current behaviour (#370), subagent | 11,439,354 (11,248,521) | 190,667 | 17,710 | 11,457,064 | $3.56 |
| Contract, fix, tests and follow-ups (#370), implementation subagent | 13,410,263 (12,609,328) | 800,771 | 57,980 | 13,468,243 | $7.69 |
| Invariant review (#370), subagent | 430,584 (377,622) | 52,936 | 13,043 | 443,627 | $0.60 |
| Journey QA: named-dish pre-fill (#370), subagent | 5,406,277 (5,260,669) | 145,476 | 21,465 | 5,427,742 | $2.21 |
| **Subtotal (subagents)** | 33,403,629 (32,082,375) | 1,320,712 | 122,798 | 33,526,427 | $15.48 |

`phase_usage.py --format claude` on each subagent transcript (whole transcript as the boundary); all cache writes are 5-minute; exact USD 1.4238, 3.5579, 7.6860, 0.6012 and 2.2093 (15.4782 in total). Pricing: the Claude Opus 5.5 rates recorded in WHR-93-2026-10-20q (USD 4/M base input, 5/M 5-minute cache write, 0.20/M cache read, 20/M output), not re-checked today. An API-equivalent comparison under a Claude subscription, not a charge. The coordinator session is Unmeasured: no start boundary was captured when the phase began, so no figure is estimated. Local builds and simulator test runs use no API tokens and are not priced. Token totals are not evidence of productivity, quality or provider efficiency.

## WHR-371-2026-11-03b: Claude Code UK reader P2b, seam and energy labels (#371)

The coordinator session (`claude-opus-5-5`, session `af79238e-bf1c-4e94-955a-e13124c352b8`) recorded decision 11, wrote the P2b spec, applied its `architecture-gate` pass, built the reading policy seam, rule N5 (UK parser v2) and the tests, and re-ran the private development set; it also rebased #377 and P2a onto a moving `main`. Subagents in the window: the P2b architecture gate and the tail of the #375 validator (excluded from WHR-371-2026-11-03, so counted here). The window runs from `2026-11-03T07:06:59Z` (the end of WHR-371-2026-11-03) to `2026-11-03T07:49:04Z`. Cache writes: coordinator 82,680 1-hour; subagents 117,102 5-minute and 288 1-hour.

Pricing uses the Claude Opus 5.5 rates recorded in WHR-296-2026-10-23 (USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output); they were not re-checked on the day of this entry. API-equivalent comparison under a Claude subscription, not a charge.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| UK reader P2b (#371), coordinator session | 22,184,845 (22,102,041) | 82,680 | 51,835 | 22,236,680 | $6.12 |
| P2b gate and #375 validator tail (#371), subagents in the window | 1,563,894 (1,446,448) | 117,390 | 23,842 | 1,587,736 | $1.35 |
| **Subtotal** | 23,748,739 (23,548,489) | 200,070 | 75,677 | 23,824,416 | $7.47 |

`phase_usage.py --format claude --since 2026-11-03T07:06:59Z --until 2026-11-03T07:49:04Z` on the session transcript, without and with `--include-subagents` (the subagent row is the difference); exact USD 6.1190442 and 7.4732118. Excluded: the P2b validator and invariant review, which start after the window, this ledger edit and anything after the window. Token totals are not evidence of productivity, quality or provider efficiency.

## WHR-389-2026-11-03: Copy daily JSON and bound the exact-file preview

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Codex implementation, signed device build and PR preparation | Unmeasured | Unmeasured | Unmeasured | Unmeasured | Unmeasured |

No implementation baseline was captured for this phase. Hosted CI and subsequent review are outside this record.

## WHR-382-2026-11-03: Claude Code cocoa-aware generic search (#382, phase A of #381)

The coordinator session (`claude-opus-5-5`, session `8abede54-9564-4edc-9de1-c099dbc90ead`) wrote `docs/cocoa-aware-search-v1.md`, froze FoodQueryEvaluation v10 and FoodSearchQuality v7, and implemented parser v11 and `cocoa-percent-policy-v1` with their tests. Five subagents ran inside the window: one Explore map of the evaluation harnesses, one `architecture-gate` (PASS WITH CHANGES, 14 findings), one `invariant-reviewer` (PASS WITH CHANGES, 7 findings), one `validator` run stopped early when the review fixes began, and one complete `validator` run (PASS). The window runs from the owner's go-ahead at `2026-11-03T08:38:41Z` (the logged message time) to `2026-11-03T09:43:36Z`. Cache writes: coordinator 219,138 1-hour, subagents 392,935 5-minute.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Cocoa-aware search spec, evals and code (#382), coordinator session | 34,172,825 (33,953,499) | 219,138 | 124,290 | 34,297,115 | $11.03 |
| Harness map, architecture gate, invariant review and validation (#382), subagents | 5,650,446 (5,257,317) | 392,935 | 78,651 | 5,729,097 | $4.59 |
| **Subtotal** | 39,823,271 (39,210,816) | 612,073 | 202,941 | 40,026,212 | $15.62 |

`phase_usage.py --format claude --since 2026-11-03T08:38:41Z --until 2026-11-03T09:43:36Z` on the session transcript, without and with `--include-subagents` (the subagent row is the difference); exact USD 11.0303558 and 15.6202902. Excluded: this ledger edit, the merge of `main`, the final re-check, the commit, the push and the PR after that time. Pricing: the Claude Opus 5.5 rates recorded in WHR-296-2026-10-23 (USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output), not re-checked today. An API-equivalent comparison under a Claude subscription, not a charge. Local builds, simulator runs and test loops use no API tokens and are not priced. Token totals are not evidence of productivity, quality or provider efficiency.

## WHR-371-2026-11-03c: Claude Code UK reader P3, freeze and fresh-set protocol (#371)

The coordinator session (`claude-opus-5-5`, session `af79238e-bf1c-4e94-955a-e13124c352b8`) wrote the P3 spec, applied its `architecture-gate` pass (eight changes), reviewed and corrected the implementation (unit agreement in the scorer), re-scored the private development set and wrote the docs. Subagents in the window: the P3 architecture gate, the implementation subagent (UK harness, scorer, freeze tests), the validator and the invariant review. The window runs from `2026-11-03T13:20:04Z` (the owner's message starting P3) to `2026-11-03T13:52:53Z`. Cache writes: coordinator 168,773 1-hour; subagents 453,773 5-minute.

Pricing uses the Claude Opus 5.5 rates recorded in WHR-296-2026-10-23 (USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output); they were not re-checked on the day of this entry. API-equivalent comparison under a Claude subscription, not a charge.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| UK reader P3 (#371), coordinator session | 7,392,798 (7,223,933) | 168,773 | 39,131 | 7,431,929 | $3.58 |
| P3 gate, implementation, validator and review (#371), subagents in the window | 10,937,856 (10,483,897) | 453,773 | 106,800 | 11,044,656 | $6.50 |
| **Subtotal** | 18,330,654 (17,707,830) | 622,546 | 145,931 | 18,476,585 | $10.08 |

`phase_usage.py --format claude --since 2026-11-03T13:20:04Z --until 2026-11-03T13:52:53Z` on the session transcript, without and with `--include-subagents` (the subagent row is the difference); exact USD 3.5779586 and 10.0803470. Excluded: the merge of P2b between `2026-11-03T07:49:04Z` and the start of this window (unmeasured), this ledger edit, the PR and anything after the window. Token totals are not evidence of productivity, quality or provider efficiency.

## WHR-383-2026-11-03: Claude Code label plus estimate spec (#383, phase B of #381)

The coordinator session (`claude-opus-5-5`, session `8abede54-9564-4edc-9de1-c099dbc90ead`) took three owner decisions one at a time, recorded them on #383, and wrote `docs/label-estimate-merge-v1.md`. Two subagents ran inside the window: one Explore map of the Confirm, save, reopen and label routes, and one `architecture-gate` (PASS WITH CHANGES, 12 findings, all applied). The window runs from the owner's merge approval for #392 at `2026-11-03T19:49:50Z` (the logged message time) to `2026-11-03T20:19:13Z`. Cache writes: coordinator 40,527 1-hour, subagents 286,834 5-minute.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Owner decisions and phase B spec (#383), coordinator session | 5,178,142 (5,137,561) | 40,527 | 23,356 | 5,201,498 | $1.82 |
| Code map and architecture gate (#383), subagents | 6,921,643 (6,634,679) | 286,834 | 36,755 | 6,958,398 | $3.50 |
| **Subtotal** | 12,099,785 (11,772,240) | 327,361 | 60,111 | 12,159,896 | $5.32 |

`phase_usage.py --format claude --since 2026-11-03T19:49:50Z --until 2026-11-03T20:19:13Z` on the session transcript, without and with `--include-subagents` (the subagent row is the difference); exact USD 1.8190642 and 5.31579. Included: enabling auto-merge on #392. Excluded: this ledger edit, the commit, the push and the PR after that time. Pricing: the Claude Opus 5.5 rates recorded in WHR-296-2026-10-23 (USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output), not re-checked today. An API-equivalent comparison under a Claude subscription, not a charge. Token totals are not evidence of productivity, quality or provider efficiency.

## WHR-383-2026-11-03b: Claude Code label estimate policies, slice B1 (#383, phase B of #381)

The coordinator session (`claude-opus-5-5`, session `8abede54-9564-4edc-9de1-c099dbc90ead`) implemented `label-estimate-compatibility-v1` and `label-estimate-merge-v1` as pure application policies with contract tests, amended spec rule 2 for the label "cocoa solids N% minimum" form, and registered the spec as code-read for CI. One `validator` subagent ran inside the window (PASS). The window runs from the owner's yes to merge and start at `2026-11-03T20:33:10Z` (the logged message time) to `2026-11-03T20:55:16Z`. Cache writes: coordinator 48,212 1-hour, subagent 46,563 5-minute.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Label estimate policies and tests (#383 B1), coordinator session | 9,626,639 (9,578,361) | 48,212 | 23,602 | 9,650,241 | $2.77 |
| Validation gates (#383 B1), subagent | 799,816 (753,203) | 46,563 | 7,882 | 807,698 | $0.54 |
| **Subtotal** | 10,426,455 (10,331,564) | 94,775 | 31,484 | 10,457,939 | $3.31 |

`phase_usage.py --format claude --since 2026-11-03T20:33:10Z --until 2026-11-03T20:55:16Z` on the session transcript, without and with `--include-subagents` (the subagent row is the difference); exact USD 2.7736722 and 3.3149678. Included: merging #393 and resolving the #392 ledger conflict. Excluded: this ledger edit, the commit, the push and the PR after that time. Pricing: the Claude Opus 5.5 rates recorded in WHR-296-2026-10-23 (USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output), not re-checked today. An API-equivalent comparison under a Claude subscription, not a charge. Local builds, simulator runs and test loops use no API tokens and are not priced. Token totals are not evidence of productivity, quality or provider efficiency.

## WHR-391-2026-11-03: Claude Code cocoa rows in Best matches (#391, follow-up to #382)

The coordinator session (`claude-opus-5-5`, session `8abede54-9564-4edc-9de1-c099dbc90ead`) walked the merged phase A Search screen in the iPhone 17 Pro simulator, found that the #308 Best matches split moved the approved 100% estimate to Other matches, opened #391, and fixed the grouping with a presentation test, a spec amendment and a second simulator walk. One `validator` subagent ran inside the window (PASS). The window runs from the owner's go-ahead at `2026-11-03T19:05:44Z` (the logged message time) to `2026-11-03T19:27:43Z`. Cache writes: coordinator 167,323 1-hour, subagent 63,045 5-minute.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Simulator walk, grouping fix and spec amendment (#391), coordinator session | 9,043,834 (8,876,393) | 167,323 | 21,617 | 9,065,451 | $3.55 |
| Validation gates (#391), subagent | 588,558 (525,467) | 63,045 | 6,409 | 594,967 | $0.55 |
| **Subtotal** | 9,632,392 (9,401,860) | 230,368 | 28,026 | 9,660,418 | $4.10 |

`phase_usage.py --format claude --since 2026-11-03T19:05:44Z --until 2026-11-03T19:27:43Z` on the session transcript, without and with `--include-subagents` (the subagent row is the difference); exact USD 3.5466746 and 4.095357. Excluded: the #387 CI classifier fix and auto-merge between `2026-11-03T13:19:33Z` and this window (unmeasured), and this ledger edit, the commit, the push and the PR after it. Pricing: the Claude Opus 5.5 rates recorded in WHR-296-2026-10-23 (USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output), not re-checked today. An API-equivalent comparison under a Claude subscription, not a charge. Local builds, simulator runs and test loops use no API tokens and are not priced. Token totals are not evidence of productivity, quality or provider efficiency.

## WHR-383-2026-11-03c: Claude Code label estimate storage, slice B2 (#383, phase B of #381)

The coordinator session (`claude-opus-5-5`, session `8abede54-9564-4edc-9de1-c099dbc90ead`) briefed and reviewed B2, amended the spec to store the generic row's name and description so reopen can rerun rule 3, fixed the Daily export contract pin, and resolved the #392 ledger conflict in a temporary worktree. Four subagents ran inside the window: one general-purpose implementer (three turns: the storage layer, the reopen gap and test flake, then the four invariant findings), one `invariant-reviewer` (PASS WITH CHANGES, 4 low findings, all applied), one `validator` stopped early when the review fixes began, and one complete `validator` run (one stale app pin, fixed; the coordinator reran the full app tests to pass). The window runs from the owner's yes to merge and carry on at `2026-11-03T21:01:57Z` (the logged message time) to `2026-11-03T22:43:10Z`. Cache writes: coordinator 44,455 1-hour, subagents 536,290 5-minute.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Label estimate storage (#383 B2), coordinator session | 11,298,326 (11,253,797) | 44,455 | 17,447 | 11,315,773 | $2.96 |
| Implementation, invariant review and validation (#383 B2), subagents | 38,849,687 (38,313,009) | 536,290 | 146,429 | 38,996,116 | $13.27 |
| **Subtotal** | 50,148,013 (49,566,806) | 580,745 | 163,876 | 50,311,889 | $16.23 |

`phase_usage.py --format claude --since 2026-11-03T21:01:57Z --until 2026-11-03T22:43:10Z` on the session transcript, without and with `--include-subagents` (the subagent row is the difference); exact USD 2.9556354 and 16.2298192. Included: enabling auto-merge on #395 and the #392 conflict fix. Excluded: this ledger edit, the commit, the push and the PR after that time. Pricing: the Claude Opus 5.5 rates recorded in WHR-296-2026-10-23 (USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output), not re-checked today. An API-equivalent comparison under a Claude subscription, not a charge. Local builds, simulator runs and test loops use no API tokens and are not priced. Token totals are not evidence of productivity, quality or provider efficiency.

## WHR-383-2026-11-04: Claude Code label estimate Confirm section and status, slice B3 (#383, phase B of #381)

The coordinator session (`claude-opus-5-5`, session `8abede54-9564-4edc-9de1-c099dbc90ead`) merged #396, briefed B3, triaged the review and journey findings into one fix batch, spot-checked the quick-add and status rules, and decided to leave the food daily export and Copy all unchanged (recorded in spec section 8). Three subagents ran inside the window: one general-purpose implementer (two turns: the Confirm section, wiring and status, then ten review and journey fixes), one `invariant-reviewer` (PASS WITH CHANGES, 2 medium and 8 low findings, all applied or recorded), and one `journey-qa` simulator walk of the pasted label route (label photo route not covered: it needs a provider key). The window runs from the owner's instruction to make sure every open PR was merged and then proceed at `2026-11-04T04:17:37Z` (the logged message time) to `2026-11-04T05:44:53Z`. Cache writes: coordinator 120,326 1-hour, subagents 1,914,793 5-minute.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Label estimate Confirm and status (#383 B3), coordinator session | 3,160,951 (3,040,567) | 120,326 | 18,315 | 3,179,266 | $1.94 |
| Implementation, invariant review and journey QA (#383 B3), subagents | 83,441,650 (81,526,137) | 1,914,793 | 242,451 | 83,684,101 | $30.73 |
| **Subtotal** | 86,602,601 (84,566,704) | 2,035,119 | 260,766 | 86,863,367 | $32.67 |

`phase_usage.py --format claude --since 2026-11-04T04:17:37Z --until 2026-11-04T05:44:53Z` on the session transcript, without and with `--include-subagents` (the subagent row is the difference); exact USD 1.9372534 and 32.6683458. Included: merging #396. Excluded: this ledger edit, the commit, the push and the PR after that time. Pricing: the Claude Opus 5.5 rates recorded in WHR-296-2026-10-23 (USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output), not re-checked today. An API-equivalent comparison under a Claude subscription, not a charge. Local builds, simulator runs and test loops use no API tokens and are not priced. Token totals are not evidence of productivity, quality or provider efficiency.

## WHR-384-2026-11-04: Claude Code Ciqual 2025 admission spec (#384, phase C of #381), with the B3 Qodo follow-up

The coordinator session (`claude-opus-5-5`, session `8abede54-9564-4edc-9de1-c099dbc90ead`) did the work in two windows.

**First window, the #397 follow-up after the B3 row (WHR-383-2026-11-04) closed.** The coordinator:
- read the Qodo review of #397;
- fixed its three findings by hand, with a regression test proven to fail without the fix;
- reran the full gates;
- merged main and pushed;
- confirmed Qodo was clean at the new head and enabled auto-merge.

No subagents ran in this window. It runs from `2026-11-04T05:44:53Z`, the end of the B3 window, to the owner's acceptance of the recommendation at `2026-11-04T06:28:53Z`.

**Second window, the phase C specification.** The coordinator recorded owner decisions 4 and 5 on #384, added the owner-approved egress sentence to `docs/privacy-and-egress.md`, and made decisions D2 to D10 under the owner's delegation. Two subagents ran in it:
- one general-purpose spec writer, in two turns: the draft, including downloading the five Ciqual 2025 XML files from Recherche Data Gouv and checking their MD5s, then applying the gate's findings;
- one `architecture-gate` run, PASS WITH CHANGES: 2 high, 7 medium and 5 low findings, all applied.

This window runs to `2026-11-04T06:55:28Z`. Cache writes: coordinator 67,405 and 36,747 1-hour; subagents 562,651 5-minute.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| #397 Qodo fixes and merge (#383 B3 follow-up), coordinator session | 10,992,907 (10,925,378) | 67,405 | 27,364 | 11,020,271 | $3.27 |
| Ciqual admission spec (#384), coordinator session | 4,963,138 (4,926,339) | 36,747 | 15,412 | 4,978,550 | $1.59 |
| Spec draft and architecture gate (#384), subagents | 8,971,683 (8,408,886) | 562,651 | 102,678 | 9,074,361 | $6.55 |
| **Subtotal** | 24,927,728 (24,260,603) | 666,803 | 145,454 | 25,073,182 | $11.41 |

`phase_usage.py --format claude` on the session transcript for each window, without and with `--include-subagents`; the subagent row is the difference. Exact USD: 3.2720916, 1.5876918 and 8.1368680. Included: the Ciqual downloads, the issue comments, and enabling auto-merge on #397. Excluded: this ledger edit, the commit, the push and the PR after `06:55:28Z`.

Pricing: the Claude Opus 5.5 rates recorded in WHR-296-2026-10-23 (USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output), not re-checked today. This is an API-equivalent comparison under a Claude subscription, not a charge. Local builds and test loops use no API tokens and are not priced. Token totals are not evidence of productivity, quality or provider efficiency.

## WHR-384-2026-11-04b: Claude Code Ciqual 2025 tooling and corpus, slice C1 (#384, phase C of #381)

The coordinator session (`claude-opus-5-5`, session `8abede54-9564-4edc-9de1-c099dbc90ead`) did the following in this window:
- opened and merged the spec PR #398, after resolving a ledger conflict and checking that Qodo was clean at its head;
- briefed C1;
- recorded three programme lead calls in the spec: pinned out-of-scope `< 0` rows, vitamin A unknown, and decimal strings;
- applied the review's low findings itself: exact bound and number forms, the audit deriving the admitted foods from the foods file, and more rejection tests;
- rebuilt the corpus and audit from the pinned downloads to show both are byte-identical.

Two subagents ran in the window:
- One general-purpose implementer: the projector, audit, Python tests, bundled corpus, Swift pin test and spec amendments, deciding A3 and A7 from the Ciqual documentation PDF it downloaded from Recherche Data Gouv.
- One `invariant-reviewer`: PASS, with 4 low findings, all applied.

The window runs from `2026-11-04T06:55:28Z` (the end of WHR-384-2026-11-04) to `2026-11-04T07:56:56Z`. Cache writes: coordinator 46,251 1-hour, subagents 489,325 5-minute.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Spec merge and Ciqual tooling and corpus (#384 C1), coordinator session | 11,008,841 (10,962,504) | 46,251 | 22,587 | 11,031,428 | $3.01 |
| Implementation and invariant review (#384 C1), subagents | 9,318,160 (8,828,701) | 489,325 | 72,644 | 9,390,804 | $5.67 |
| **Subtotal** | 20,327,001 (19,791,205) | 535,576 | 95,231 | 20,422,232 | $8.68 |

`phase_usage.py --format claude --since 2026-11-04T06:55:28Z --until 2026-11-04T07:56:56Z` on the session transcript, run without and with `--include-subagents`; the subagent row is the difference. Exact USD: 3.0145928 and 8.6803740.

Included: merging #398 and the PDF download. Excluded: this ledger edit, the commit, the push and the PR after that time.

Pricing: the Claude Opus 5.5 rates recorded in WHR-296-2026-10-23 (USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output), not re-checked today. This is an API-equivalent comparison under a Claude subscription, not a charge. Local builds and test loops use no API tokens and are not priced. Token totals are not evidence of productivity, quality or provider efficiency.

## WHR-384-2026-11-04c: Claude Code Ciqual search, cocoa policy v2 and composite v11, slice C2 (#384, phase C of #381)

The coordinator session (`claude-opus-5-5`, session `8abede54-9564-4edc-9de1-c099dbc90ead`) did the following in this window:
- fixed two Qodo findings on #400 (the audit now checks group codes and every nutrient key);
- dismissed a third as deferred to C2, with the owner's approval;
- merged #400;
- briefed C2 and triaged its review;
- decided the pool version bump to `label-estimate-pool-v2` under the owner's delegation;
- checked the app test count against the log.

Two subagents ran in the window:
- One general-purpose implementer, in two turns: first `CiqualGenericFoodSearch`, `cocoa-percent-policy-v2`, `composite-generic-ranking-v11`, the French reference labels and FoodSearchQuality v8; then the eight review fixes, including running the subsequence test concurrently (313 s to 56 s locally).
- One `invariant-reviewer`: PASS WITH CHANGES, with 4 medium and 4 low findings, all applied.

The window runs from `2026-11-04T07:56:56Z` (the end of WHR-384-2026-11-04b) to `2026-11-04T10:37:07Z`. Cache writes: coordinator 47,312 1-hour, subagents 1,656,042 5-minute.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| C1 Qodo follow-up and Ciqual search (#384 C2), coordinator session | 9,728,077 (9,680,689) | 47,312 | 22,084 | 9,750,161 | $2.76 |
| Implementation and invariant review (#384 C2), subagents | 45,055,349 (43,398,947) | 1,656,042 | 189,464 | 45,244,813 | $20.75 |
| **Subtotal** | 54,783,426 (53,079,636) | 1,703,354 | 211,548 | 54,994,974 | $23.51 |

Method: `phase_usage.py --format claude --since 2026-11-04T07:56:56Z --until 2026-11-04T10:37:07Z` on the session transcript, without and with `--include-subagents`; the subagent row is the difference. Exact USD 2.7566178 and 23.5073372.

Included: merging #400 and the Qodo dismissal. Excluded: this ledger edit, the commit, the push and the PR after that time.

Pricing: the Claude Opus 5.5 rates recorded in WHR-296-2026-10-23 (USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output), not re-checked today. This is an API-equivalent comparison under a Claude subscription, not a charge. Local builds and test loops use no API tokens and are not priced. Token totals are not evidence of productivity, quality or provider efficiency.

## WHR-384-2026-11-05: Claude Code Ciqual Developer tools lines, export check and journey QA, slice C3 (#384, phase C of #381)

The coordinator session (`claude-opus-5-5`, session `8abede54-9564-4edc-9de1-c099dbc90ead`) did the following in this window:
- synced #401 with main, dismissed its two Qodo findings with the owner's approval (timeout intentional, attribution false positive), checked the PR diff was unchanged since the last completed review, and merged #401;
- briefed C3 and reviewed its diff;
- applied the invariant review's missing-release suggestion and the journey QA's findings (spec wording for the row label and the #308 grouping, a spoken label for Confirm's source line);
- ran the gates itself after the validator subagent stalled without reporting.

Four subagents ran in the window:
- One general-purpose implementer: `GenericSourceRecordDetails`, the Ciqual details lookup, `GenericSourceDetailsText`, the composition root wiring and the export contract test.
- One `invariant-reviewer`: PASS, with three optional notes (one applied).
- One `journey-qa`: the Ciqual search, Developer tools, Confirm estimate (70%, 50%, 40%) and saved-entry walk in the simulator; three low findings, all addressed.
- One `validator`: started the gates but stalled without a report; its tokens are counted here, its results are not used.

The window runs from `2026-11-04T10:37:07Z` (the end of WHR-384-2026-11-04c) to `2026-11-05T05:32:00Z`. Cache writes: coordinator 259,828 1-hour, subagents 653,763 5-minute.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| C2 merge and Ciqual surfaces (#384 C3), coordinator session | 17,556,588 (17,296,584) | 259,828 | 40,079 | 17,596,667 | $6.34 |
| Implementation, invariant review, journey QA and validator (#384 C3), subagents | 37,117,127 (36,462,874) | 653,763 | 95,492 | 37,212,619 | $12.47 |
| **Subtotal** | 54,673,715 (53,759,458) | 913,591 | 135,571 | 54,809,286 | $18.81 |

Method: `phase_usage.py --format claude --since 2026-11-04T10:37:07Z --until 2026-11-05T05:32:00Z` on the session transcript, without and with `--include-subagents`; the subagent row is the difference. Exact USD 6.3402248 and 18.8134146.

Included: merging #401 and its Qodo dismissals. Excluded: the app test run, this ledger edit, the commit, the push and the PR after that time.

Pricing: the Claude Opus 5.5 rates recorded in WHR-296-2026-10-23 (USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output), not re-checked today. This is an API-equivalent comparison under a Claude subscription, not a charge. Local builds and test loops use no API tokens and are not priced. Token totals are not evidence of productivity, quality or provider efficiency.
## WHR-402-2026-11-05a: Claude Code README front page

The README becomes a short front page and its previous content moves unchanged into `docs/app-reference.md` (#402). Work done in the main coordinator session `7521cbba-58e0-451b-ad06-633ab6b5a737`, without subagents.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| README front page (#402), coordinator session | Unmeasured | Unmeasured | Unmeasured | Unmeasured | Unmeasured |

Unmeasured: no start boundary was captured for this documentation change, so no figure is estimated. Token totals are not evidence of productivity, quality or provider efficiency.

## WHR-371-2026-11-05: Claude Code UK release check P4, collection to harness run (#371)

The coordinator session (`claude-opus-5-5`, session `af79238e-bf1c-4e94-955a-e13124c352b8`) set up and amended the fresh-set protocol (Amendments 1 and 2), prepared the private folders, relayed the owner's Google pastes and approvals, downloaded the approved PDFs, ran the committed seal, validate, run and score steps, and wrote this results file. Two independent sessions did the protocol roles: the collector (session `d923e950-26ab-4a33-9c1f-9c4f0070b00b`) and the blind transcriber (session `83a3db40-507c-4358-a220-db274ddda647`), both `claude-opus-5-5`, run in the private folders. The window runs from the owner's go-ahead for an agent collector at `2026-11-03T19:05:25Z` to the owner's request for this PR at `2026-11-05T07:41:27Z`. All cache writes were 1-hour.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| UK P4 coordination, seals, run and results (#371), coordinator session | 43,188,402 (42,567,548) | 620,328 | 88,527 | 43,276,929 | $15.25 |
| UK P4 fresh-set collection (#371), collector session | 110,608,663 (109,704,053) | 903,776 | 280,002 | 110,888,665 | $34.77 |
| UK P4 blind transcription (#371), transcriber session | 2,498,267 (2,374,652) | 123,575 | 48,427 | 2,546,694 | $2.43 |
| **Subtotal** | 156,295,332 (154,646,253) | 1,647,679 | 416,956 | 156,712,288 | $52.46 |

Method: `phase_usage.py --format claude --since 2026-11-03T19:05:25Z --until 2026-11-05T07:41:27Z` on the coordinator transcript (with and without `--include-subagents`, which gave the same figures), and `--until 2026-11-05T07:41:27Z --include-subagents` on each side session's whole transcript. Exact USD 15.2487776, 34.7743946 and 2.4322304 (52.4554026 in all).

Included: the rebase and re-push of #388 at the start of the window, the docs PR #394 and its CI re-run. Excluded: the owner's own browsing and checking time, this ledger edit, the commit, the push and the PR after the window, and the P4 device step, which has not run.

Pricing: the Claude Opus 5.5 rates recorded in WHR-296-2026-10-23 (USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output), not re-checked today. This is an API-equivalent comparison under a Claude subscription, not a charge. Local builds and test loops use no API tokens and are not priced. Token totals are not evidence of productivity, quality or provider efficiency.

## WHR-399-2026-11-05a: Claude Code Add food freeze fix (#399)

Device profiling on 5 Nov 2026 showed Add food freezing for 2.3 to 3.4 s behind the Health report's food refresh, which decoded the whole archive once per date and once or twice per entry. This phase reads the archive once per refresh and loads Add food's recents and favourites off the main thread. One `claude-opus-5-5` implementation subagent in session `7521cbba-58e0-451b-ad06-633ab6b5a737`, plus reviewers.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Add food freeze fix (#399), coordinator and subagents | Unmeasured | Unmeasured | Unmeasured | Unmeasured | Unmeasured |

Unmeasured: no start boundary was captured for this phase, so no figure is estimated. Token totals are not evidence of productivity, quality or provider efficiency.

## WHR-371-2026-11-05b: Claude Code UK v1 hold-off record and UK reader v2 plan draft (#371)

The coordinator session (`claude-opus-5-5`, session `af79238e-bf1c-4e94-955a-e13124c352b8`) probed the declined v1 fresh texts on scratch copies in a throwaway worktree (never committed), recorded the owner's decision not to ship v1, and drafted the v2 plan. No subagents. The window runs from the owner's decision at `2026-11-05T08:19:01Z` to `2026-11-05T08:38:06Z`. All cache writes were 1-hour.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| UK v1 decline probe and v2 plan draft (#371), coordinator session | 8,756,535 (8,726,430) | 30,051 | 18,177 | 8,774,712 | $2.35 |
| **Subtotal** | 8,756,535 (8,726,430) | 30,051 | 18,177 | 8,774,712 | $2.35 |

Method: `phase_usage.py --format claude --since 2026-11-05T08:19:01Z --until 2026-11-05T08:38:06Z --include-subagents` on the session transcript; exact USD 2.34945. Excluded: this ledger edit, the commits, the push and the PR after that time.

Pricing: the Claude Opus 5.5 rates recorded in WHR-296-2026-10-23 (USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output), not re-checked today. This is an API-equivalent comparison under a Claude subscription, not a charge. Local builds and test loops use no API tokens and are not priced. Token totals are not evidence of productivity, quality or provider efficiency.

## WHR-406-2026-11-05a: Claude Code Today food card off the main thread (#406)

After #399, the device trace on 5 Nov 2026 still showed 0.3 to 0.5 s hitches when returning to Today, because the food card decoded the whole archive on the main thread, twice per refresh. This phase reads the card and quick add once, off the main actor, keeps the shown values on the same day (loading on a new day, so Today's Full Page never pairs a new date with the previous day's totals), applies only the newest of overlapping reads and refreshes Today's cards together. Coordinator only in session `7521cbba-58e0-451b-ad06-633ab6b5a737` (`claude-opus-5-5`), plus reviewers.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Today food card off the main thread (#406), coordinator and reviewers | Unmeasured | Unmeasured | Unmeasured | Unmeasured | Unmeasured |

Unmeasured: no start boundary was captured for this phase, so no figure is estimated. Token totals are not evidence of productivity, quality or provider efficiency.

## WHR-371-2026-11-06: Claude Code UK reader v2 P1 rule spec (#371)

The coordinator session (`claude-opus-5-5`, session `af79238e-bf1c-4e94-955a-e13124c352b8`) re-probed both UK development sets on scratch copies in a throwaway worktree (never committed), wrote the P1 rule spec in three revisions, and ran the `architecture-gate` subagent twice (FAIL, then PASS WITH CHANGES). The window runs from the phase start at `2026-11-06T03:20:33Z`, after #410 merged, to `2026-11-06T03:30:12Z`. Of the cache writes, 68,759 tokens were 5-minute writes and the rest 1-hour.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| UK v2 P1 rule spec (#371), coordinator and gate subagent | 8,182,790 (8,042,885) | 139,805 | 51,833 | 8,234,623 | $3.56 |
| **Subtotal** | 8,182,790 (8,042,885) | 139,805 | 51,833 | 8,234,623 | $3.56 |

Method: `phase_usage.py --format claude --since 2026-11-06T03:20:33Z --until 2026-11-06T03:30:12Z --include-subagents` on the session transcript; exact USD 3.5578. Excluded: this ledger edit, the commit, the push and the PR after that time. Not measured anywhere: the owner decisions 3 to 5 and the copy check recorded on #410 after its ledger row (WHR-371-2026-11-05b), whose boundary was not captured.

Pricing: the Claude Opus 5.5 rates recorded in WHR-296-2026-10-23 (USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output), not re-checked today. This is an API-equivalent comparison under a Claude subscription, not a charge. Local builds and test loops use no API tokens and are not priced. Token totals are not evidence of productivity, quality or provider efficiency.

## WHR-371-2026-11-06b: Claude Code UK reader v2 P2 rules (#371)

The coordinator session (`claude-opus-5-5`, session `af79238e-bf1c-4e94-955a-e13124c352b8`) implemented parser `nutrition-label-text-parser-uk-v3` and identity `pasted-label-identity-v3`, wrote spec amendment 1, re-ran both development sets on private copies, and ran the `architecture-gate`, `invariant-reviewer` and `validator` subagents (one earlier validator run was stopped as out of date). The window runs from the phase start at `2026-11-06T03:38:50Z` to `2026-11-06T04:39:46Z`. Of the cache writes, 204,479 tokens were 5-minute writes and the rest 1-hour.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| UK v2 P2 rules (#371), coordinator and subagents | 36,986,305 (36,574,868) | 411,133 | 155,567 | 37,141,872 | $13.10 |
| **Subtotal** | 36,986,305 (36,574,868) | 411,133 | 155,567 | 37,141,872 | $13.10 |

Method: `phase_usage.py --format claude --since 2026-11-06T03:38:50Z --until 2026-11-06T04:39:46Z --include-subagents` on the session transcript; exact USD 13.1031566. Excluded: this ledger edit, the commit, the push and the PR after that time.

Pricing: the Claude Opus 5.5 rates recorded in WHR-296-2026-10-23 (USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output), not re-checked today. This is an API-equivalent comparison under a Claude subscription, not a charge. Local builds and test loops use no API tokens and are not priced. Token totals are not evidence of productivity, quality or provider efficiency.

## WHR-371-2026-11-06c: Claude Code UK reader v2 P3 freeze and fresh-set protocol (#371)

The coordinator session (`claude-opus-5-5`, session `af79238e-bf1c-4e94-955a-e13124c352b8`) wrote the P3 spec (three revisions), added scorer `uk-fresh-scorer-v2` (rules R1 to R3) and the release run's set-aside files, recorded freeze re-pin 2 with a new pin 4, re-scored both development sets on private copies, and ran the `architecture-gate` (gate and re-gate), `invariant-reviewer` and `validator` subagents. The window runs from the phase start at `2026-11-06T13:03:06Z` to `2026-11-06T13:44:27Z`. Of the cache writes, 310,210 tokens were 5-minute writes and the rest 1-hour. The P2 review fixes and merge between `2026-11-06T04:39:46Z` and the phase start are in no row (Unmeasured).

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| UK v2 P3 freeze and protocol (#371), coordinator and subagents | 18,504,020 (18,050,249) | 453,535 | 103,035 | 18,607,055 | $8.37 |
| **Subtotal** | 18,504,020 (18,050,249) | 453,535 | 103,035 | 18,607,055 | $8.37 |

Method: `phase_usage.py --format claude --since 2026-11-06T13:03:06Z --until 2026-11-06T13:44:27Z --include-subagents` on the session transcript; exact USD 8.3693438. Excluded: this ledger edit, the commit, the push and the PR after that time.

Pricing: the Claude Opus 5.5 rates recorded in WHR-296-2026-10-23 (USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output), not re-checked today. This is an API-equivalent comparison under a Claude subscription, not a charge. Local builds and test loops use no API tokens and are not priced. Token totals are not evidence of productivity, quality or provider efficiency.

## WHR-371-2026-11-07: Claude Code UK reader v2 P4 release check (#371)

The coordinator session (`claude-opus-5-5`, session `af79238e-bf1c-4e94-955a-e13124c352b8`):

- wrote Amendments 1 to 6 and prepared the private folders;
- relayed the owner's rulings and the independent Codex reviews;
- ran the committed seal, validate, run and score steps;
- wrote the results and the owner's decisions not to ship v2 and to park deterministic parsing.

Two independent `claude-opus-5-5` sessions did the protocol roles in the private folders: the collector (session `6fbfec22-24b3-46b2-91ab-58761d2d1d4b`) and the blind transcriber (session `11318d7c-2428-4641-90b3-bcf463b1b2fb`). Both started after the phase start, so their whole transcripts fall in the window. The window runs from the phase start at `2026-11-06T17:47:15Z` to `2026-11-07T16:56:35Z`. All cache writes were 1-hour.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| UK v2 P4 coordination, amendments, seals, run and results (#371), coordinator session | 25,175,068 (24,857,232) | 317,448 | 89,968 | 25,265,036 | $9.31 |
| UK v2 P4 fresh-set collection and Amendment 4 recheck (#371), collector session | 193,248,934 (191,989,025) | 1,258,487 | 408,846 | 193,657,780 | $56.65 |
| UK v2 P4 blind transcription (#371), transcriber session | 10,770,454 (10,539,484) | 230,822 | 68,495 | 10,838,949 | $5.32 |
| **Subtotal** | 229,194,456 (227,385,741) | 1,806,757 | 567,309 | 229,761,765 | $71.29 |

Method: `phase_usage.py --format claude --since 2026-11-06T17:47:15Z --until 2026-11-07T16:56:35Z --include-subagents` on the coordinator transcript, and `--until 2026-11-07T16:56:35Z --include-subagents` on each side session's whole transcript. Exact USD 9.3119424, 56.648309 and 5.3249648 (71.2852162 in all).

Excluded:
- the Codex reviews (the collection review and the transcription check), run outside Claude Code and unmeasured;
- the owner's own browsing and checking time;
- this ledger edit, the commit, the push and the PR after the window.

The P4 device step was not run.

Pricing: the Claude Opus 5.5 rates recorded in WHR-296-2026-10-23 (USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output), not re-checked today. This is an API-equivalent comparison under a Claude subscription, not a charge. Local builds and test loops use no API tokens and are not priced. Token totals are not evidence of productivity, quality or provider efficiency.

## WHR-416-2026-11-07: Claude Code pasted label AI text route spec, A0 (#416)

The coordinator session (`claude-opus-5-5`, session `af79238e-bf1c-4e94-955a-e13124c352b8`):

- drafted `docs/pasted-label-ai-text-v1.md` and revised it five times;
- put the owner's decisions D2 to D20 to the owner one at a time;
- opened #416 and posted each gate handover there;
- ran two local Qodo reviews (Qodo usage is not in these figures).

Four `architecture-gate` subagent passes, all `claude-opus-5-5`, ran in the window. The window runs from the owner's go-ahead at `2026-11-07T16:58:25Z` to the request for this PR at `2026-11-07T18:08:34Z`. Of the cache writes, 308,493 tokens were 5-minute writes (the subagents) and the rest 1-hour.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| AI text route spec A0 (#416), coordinator and gate subagents | 29,241,117 (28,790,939) | 449,814 | 149,331 | 29,390,448 | $11.42 |
| **Subtotal** | 29,241,117 (28,790,939) | 449,814 | 149,331 | 29,390,448 | $11.42 |

Method: `phase_usage.py --format claude --since 2026-11-07T16:58:25Z --until 2026-11-07T18:08:34Z --include-subagents` on the session transcript. Exact USD 11.4192968, of which 7.1984074 was the coordinator alone.

Excluded:
- the Qodo review runs, which are billed by Qodo and unmeasured here;
- the #415 PR opening between the P4 window's end (`2026-11-07T16:56:35Z`, WHR-371-2026-11-07) and this window, which is unmeasured;
- this ledger edit, the commit, the push and the PR after the window.

Pricing: the Claude Opus 5.5 rates recorded in WHR-296-2026-10-23 (USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output), not re-checked today. This is an API-equivalent comparison under a Claude subscription, not a charge. Token totals are not evidence of productivity, quality or provider efficiency.

## WHR-416-2026-11-07b: Claude Code AI text evaluation framework and metrics, A0 amendment (#416)

The coordinator session (`claude-opus-5-5`, session `af79238e-bf1c-4e94-955a-e13124c352b8`) did four things:
- compared evaluation frameworks;
- checked promptfoo's documentation;
- amended spec sections 5.2 and 5.2.1 with decisions D21 and D22;
- ran two local Qodo reviews.

The window runs from the owner's question at `2026-11-07T18:19:01Z` to `2026-11-07T18:35:10Z`. No subagent ran, and all cache writes were 1-hour.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| AI text evaluation framework and metrics (#416), coordinator session | 6,260,735 (6,236,847) | 23,844 | 17,421 | 6,278,156 | $1.79 |
| **Subtotal** | 6,260,735 (6,236,847) | 23,844 | 17,421 | 6,278,156 | $1.79 |

Method: `phase_usage.py --format claude --since 2026-11-07T18:19:01Z --until 2026-11-07T18:35:10Z --include-subagents` on the session transcript; exact USD 1.7867174.

Excluded:
- the Qodo review runs;
- the merges of #415 and #417 between `2026-11-07T18:13:39Z` and this window, which are unmeasured;
- this ledger edit, the commit, the push and the PR after the window.

Pricing: the Claude Opus 5.5 rates recorded in WHR-296-2026-10-23 (USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output), not re-checked today. This is an API-equivalent comparison under a Claude subscription, not a charge. Token totals are not evidence of productivity, quality or provider efficiency.

## WHR-419-2026-11-07: Claude Code personal food database import contract and build skill (#419)

The coordinator session (`claude-opus-5-5`, session `93e9e82e-ef3d-4d2f-9186-58c67056c1ca`) built the owner's private nutrition database outside the repository (receipt extraction, enrichment, owner notes), then wrote the import contract (five revisions), the `personal-food-catalogue` skill and its synthetic fixtures, and ran `architecture-gate` and `invariant-reviewer` subagents for five rounds, mapping subagents, and three Qodo local reviews (one failed in transport and was retried once). No phase boundary was captured at the start, so this row is the **whole session** up to `2026-11-07T19:10:52Z`, and it includes the private database build, which produced no repository files. Of the cache writes, 1,789,290 tokens were 5-minute writes and the rest 1-hour.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Personal food database contract and skill (#419), whole session with subagents | 183,648,308 (181,086,427) | 2,560,439 | 809,681 | 184,457,989 | $67.53 |
| **Subtotal** | 183,648,308 (181,086,427) | 2,560,439 | 809,681 | 184,457,989 | $67.53 |

Method: `phase_usage.py --format claude --include-subagents` (no `--since`, so whole-session) on the session transcript; exact USD 67.5323154. Excluded: this ledger edit, the commit, the push and the PR after `2026-11-07T19:10:52Z`, and Qodo's own review compute, which is not in the transcript.

Pricing: the Claude Opus 5.5 rates recorded in WHR-296-2026-10-23 (USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output), not re-checked today. This is an API-equivalent comparison under a Claude subscription, not a charge. Local builds and test loops use no API tokens and are not priced. Token totals are not evidence of productivity, quality or provider efficiency.

## WHR-416-2026-11-07c: Claude Code AI text route A1, pure checks and evaluation core (#416)

The coordinator session (`claude-opus-5-5`, session `af79238e-bf1c-4e94-955a-e13124c352b8`) did six things:
- scoped A1;
- briefed one implementation subagent and sent it four rounds of fixes;
- ran the architecture gate, invariant reviewer and validator subagents (one validator run was stopped and restarted on the fixed tree);
- recorded D23 and spec revision 6;
- made the last unit-check fix itself;
- ran three local Qodo reviews (one failed in transport and was retried once).

All the subagents were `claude-opus-5-5`. The window runs from the owner's go-ahead at `2026-11-07T18:47:31Z` to `2026-11-07T20:05:39Z`. Of the cache writes, 1,777,177 tokens were 5-minute writes (the subagents) and the rest 1-hour. The window also contains the last report of a validator subagent from an earlier phase, whose few tokens are included.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| AI text route A1 (#416), coordinator and subagents | 53,706,560 (51,852,592) | 1,853,434 | 266,657 | 53,973,217 | $25.20 |
| **Subtotal** | 53,706,560 (51,852,592) | 1,853,434 | 266,657 | 53,973,217 | $25.20 |

Method: `phase_usage.py --format claude --since 2026-11-07T18:47:31Z --until 2026-11-07T20:05:39Z --include-subagents` on the session transcript. Exact USD 25.2017354, of which 5.877457 was the coordinator alone.

Excluded:
- the Qodo review runs;
- local builds, simulator runs and test loops, which use no API tokens;
- this ledger edit, the commit, the push and the PR after the window.

Pricing: the Claude Opus 5.5 rates recorded in WHR-296-2026-10-23 (USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output), not re-checked today. This is an API-equivalent comparison under a Claude subscription, not a charge. Token totals are not evidence of productivity, quality or provider efficiency.

## WHR-E0-2026-11-07: Claude Code personal food database evaluation plan (phase E0)

The coordinator session (`claude-opus-5-5`, session `93e9e82e-ef3d-4d2f-9186-58c67056c1ca`) continued after the #419 window. It did five things:
- merged #420 and opened the follow-up issue #422;
- drafted the evaluation plan (three revisions) and took seven owner decisions;
- moved the catalogue skill's shop and brand names into a private configuration and proved the rebuild unchanged;
- trimmed the food source evidence files (#423);
- ran two rounds of architecture-gate and invariant-reviewer subagents, a document-editing subagent, and five local Qodo reviews.

The window runs from the end of the #419 window at `2026-11-07T19:10:52Z` to `2026-11-07T23:32:16Z`. It includes the #423 work, which has no row of its own. Of the cache writes, 309,743 tokens were 5-minute writes (the subagents) and the rest 1-hour.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Evaluation plan E0 with the skill configuration and #423, coordinator and subagents | 128,997,782 (128,267,628) | 729,464 | 273,320 | 129,271,102 | $36.03 |
| **Subtotal** | 128,997,782 (128,267,628) | 729,464 | 273,320 | 129,271,102 | $36.03 |

Method: `phase_usage.py --format claude --since 2026-11-07T19:10:52Z --until 2026-11-07T23:32:16Z --include-subagents` on the session transcript, with the rates below. Exact USD 36.0291686.

Excluded:
- the Qodo review runs;
- local builds, private rebuilds and test loops, which use no API tokens;
- this ledger edit, the commit, the push and the PR after the window.

Pricing: the Claude Opus 5.5 rates recorded in WHR-296-2026-10-23 (USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output), not re-checked today. This is an API-equivalent comparison under a Claude subscription, not a bill, and not evidence of productivity or quality.

## WHR-416-2026-11-07d: Claude Code AI text route A2, harness over a fake transport (#416)

The coordinator session (`claude-opus-5-5`, session `af79238e-bf1c-4e94-955a-e13124c352b8`) did five things:
- scoped A2 and got the owner's approval to install promptfoo 0.125.0 with `--ignore-scripts`;
- briefed one implementation subagent and sent it four rounds of fixes;
- ran the architecture gate, invariant reviewer and two validator subagents;
- wrote spec revision 7, the shared-cap egress wording and D24 and D25;
- ran two local Qodo reviews.

All the subagents were `claude-opus-5-5`. The window runs from the owner's go-ahead at `2026-11-07T21:10:27Z` to `2026-11-07T23:46:43Z`. Of the cache writes, 4,891,411 tokens were 5-minute writes (the subagents) and the rest 1-hour.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| AI text route A2 (#416), coordinator and subagents | 145,074,227 (140,101,798) | 4,971,605 | 450,641 | 145,524,868 | $62.14 |
| **Subtotal** | 145,074,227 (140,101,798) | 4,971,605 | 450,641 | 145,524,868 | $62.14 |

Method: `phase_usage.py --format claude --since 2026-11-07T21:10:27Z --until 2026-11-07T23:46:43Z --include-subagents` on the session transcript. Exact USD 62.1350826, of which 5.452324 was the coordinator alone.

Excluded:
- the Qodo review runs;
- the npm registry traffic (one approved install and two read-only metadata or audit queries);
- local builds, simulator runs, promptfoo smoke runs over the fake transport and test loops, which use no API tokens;
- this ledger edit, the commit, the push and the PR after the window.

No call reached OpenRouter.

Pricing: the Claude Opus 5.5 rates recorded in WHR-296-2026-10-23 (USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output), not re-checked today. This is an API-equivalent comparison under a Claude subscription, not a charge. Token totals are not evidence of productivity, quality or provider efficiency.

## WHR-416-2026-11-08: Claude Code fixes for the four #426 Qodo findings (#416)

The coordinator session (`claude-opus-5-5`, session `af79238e-bf1c-4e94-955a-e13124c352b8`) made the four fixes and their tests, wrote spec revision 8 (D26), ran one local Qodo review and briefed one validator subagent (`claude-opus-5-5`). The window runs from the owner's go-ahead to fix at `2026-11-08T08:43:29Z` to `2026-11-08T09:12:05Z`. Of the cache writes, 75,464 tokens were 5-minute writes (the subagent) and the rest 1-hour.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| #426 Qodo follow-ups (#416), coordinator and subagent | 6,037,178 (5,829,926) | 207,126 | 29,209 | 6,066,387 | $3.18 |
| **Subtotal** | 6,037,178 (5,829,926) | 207,126 | 29,209 | 6,066,387 | $3.18 |

Method: `phase_usage.py --format claude --since 2026-11-08T08:43:29Z --until 2026-11-08T09:12:05Z --include-subagents` on the session transcript. Exact USD 3.1812852.

Excluded: the Qodo review run; local builds and test loops, which use no API tokens; this ledger edit, the commit, the push and the PR after the window. No call reached OpenRouter.

Pricing: the Claude Opus 5.5 rates recorded in WHR-296-2026-10-23 (USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output), not re-checked today. This is an API-equivalent comparison under a Claude subscription, not a charge. Token totals are not evidence of productivity, quality or provider efficiency.

## WHR-427-2026-11-08: Claude Code personal food database evaluation scorers (phase E1a, #427)

The coordinator session (`claude-opus-5-5`, session `93e9e82e-ef3d-4d2f-9186-58c67056c1ca`) built E1a under the owner's autonomy grant. It did four things:
- wrote the design and had the architecture gate check it before code;
- wrote the tool, its 37 synthetic tests and plan revision 4;
- ran the invariant reviewer and a validator subagent (the validator could not run the gates, because its shell would not stay in this worktree);
- ran two local Qodo reviews and fixed their new findings.

All the subagents were `claude-opus-5-5`. The window runs from the start of E1a at `2026-11-07T23:53:49Z` to `2026-11-08T00:22:59Z`. Of the cache writes, 126,998 tokens were 5-minute writes (the subagents) and the rest 1-hour.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Evaluation scorers E1a (#427), coordinator and subagents | 15,890,291 (15,656,748) | 233,423 | 96,093 | 15,986,384 | $6.54 |
| **Subtotal** | 15,890,291 (15,656,748) | 233,423 | 96,093 | 15,986,384 | $6.54 |

Method: `phase_usage.py --format claude --since 2026-11-07T23:53:49Z --until 2026-11-08T00:22:59Z --include-subagents` on the session transcript, with the rates below. Exact USD 6.5400796.

Excluded:
- the Qodo review runs;
- local test loops, which use no API tokens;
- this ledger edit, the commit, the push and the PR after the window.

Pricing: the Claude Opus 5.5 rates recorded in WHR-296-2026-10-23 (USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output), not re-checked today. This is an API-equivalent comparison under a Claude subscription, not a bill, and not evidence of productivity or quality.


## WHR-430-2026-11-08: query tools E1d

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| E1d Codex, bounded fixes and checks | 245,852 (239,104) | 0 | 1,204 | 247,056 | $0.37 |
| E1d Claude Code implementation | Unmeasured | Unmeasured | Unmeasured | Unmeasured | Unmeasured |

Codex session `01a1aa77-f626-7df3-a33b-3871dbc6159f`; measured with the agent-phase-accounting helper using baseline counters 10,465,920 input, 9,890,816 cached input and 24,873 output. The boundary starts after initial inspection and ends before this ledger edit. Initial Codex inspection is unmeasured; Claude Code has no captured boundary. No subagents were used. External review, local test execution costs, this ledger edit and subsequent delivery are excluded. Qodo review runs are outside this measured boundary.

Comparison uses the ledger's historical Astra Standard assumptions of USD 10/M uncached input, 1/M cached input and 50/M output, not current verified prices or actual subscription billing. Exact comparison: USD 0.366784. Token counts are not evidence of productivity or quality.

## WHR-431-2026-11-08: Claude Code personal food database evaluation release pin (phase E1b, #431)

The coordinator session (`claude-opus-5-5`, session `93e9e82e-ef3d-4d2f-9186-58c67056c1ca`) pinned the release on the owner's approval. It checked the private release with the evaluation tool's own parser, rebuilt a private copy offline with the committed skill to confirm the entries were reproduced, recorded the release ID in the freeze record and the skill commit and mapping-file hashes in the plan, and ran the evaluation tests. No subagents. The window runs from the owner's approval at `2026-11-08T13:58:52Z` to `2026-11-08T14:50:00Z`.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Evaluation release pin E1b (#431), coordinator | 4,501,141 (4,466,896) | 34,177 | 17,734 | 4,518,875 | $1.52 |
| **Subtotal** | 4,501,141 (4,466,896) | 34,177 | 17,734 | 4,518,875 | $1.52 |

Method: `phase_usage.py --format claude --since 2026-11-08T13:58:52Z --until 2026-11-08T14:50:00Z --include-subagents` on the session transcript, with the rates below. Exact USD 1.5217472.

Excluded:
- the Qodo review runs;
- local test loops and the offline rebuild, which use no API tokens;
- this ledger edit, the push and the PR after the window.

Pricing: the Claude Opus 5.5 rates recorded in WHR-296-2026-10-23 (USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output), not re-checked today. This is an API-equivalent comparison under a Claude subscription, not a bill, and not evidence of productivity or quality.

## WHR-434-2026-11-08: Claude Code personal food database evaluation seed and sample (phase E1c, #434)

The coordinator session (`claude-opus-5-5`, session `93e9e82e-ef3d-4d2f-9186-58c67056c1ca`) ran E1c on the owner's go-ahead. It did four things:
- wrote the skill's purchase counts script and its synthetic tests;
- drew the seed, committed and pushed it, then generated the private sample from it;
- reran the sample to confirm byte-identical output;
- recorded the hashes and the plan record.

No subagents. The window runs from the owner's go-ahead at `2026-11-08T16:29:03Z` to `2026-11-08T16:32:07Z`.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Evaluation seed and sample E1c (#434), coordinator | 4,164,630 (4,140,587) | 24,005 | 13,992 | 4,178,622 | $1.30 |
| **Subtotal** | 4,164,630 (4,140,587) | 24,005 | 13,992 | 4,178,622 | $1.30 |

Method: `phase_usage.py --format claude --since 2026-11-08T16:29:03Z --until 2026-11-08T16:32:07Z --include-subagents` on the session transcript, with the rates below. Exact USD 1.3001494. As in earlier rows, the cache-write tokens are part of the input figure, so the total is input plus output.

Excluded:
- the Qodo review runs;
- local test loops and the sample runs, which use no API tokens;
- this ledger edit, the push and the PR after the window.

Pricing: the Claude Opus 5.5 rates recorded in WHR-296-2026-10-23 (USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output), not re-checked today. This is an API-equivalent comparison under a Claude subscription, not a bill, and not evidence of productivity or quality.


## WHR-436-2026-11-08: evaluation plan revision 5

| Phase | Input (cached) | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: |
| Codex plan drafting and handover inspection | 2,642,354 (2,602,880) | 3,742 | 2,646,096 | $3.18 |

Bounded session `01a1aa77-f626-7df3-a33b-3871dbc6159f`, baseline 18,883,425 input, 18,268,672 cached input and 38,597 output; measured before this ledger edit using the agent-phase-accounting helper. Cached input is included in input; total is input plus output; cache writes are zero. This excludes earlier work in the reused session, external review, private drafting, this ledger edit and delivery. No subagents were used.

Historical ledger comparison rates: USD 10/M uncached input, 1/M cached input and 50/M output; exact USD 3.184720. These are explicitly historical assumptions, not verified current prices or subscription charges. Counts are not measures of productivity or quality.


### WHR-436 best-estimate follow-up

| Phase | Input | Cached input | Output | Total | API-equivalent cost |
|---|---:|---:|---:|---:|---:|
| Revised rubric, private evidence proposals and research follow-up | Unmeasured | Unmeasured | Unmeasured | Unmeasured | Unmeasured |

No reliable start boundary was captured for this follow-up. The earlier measured row is unchanged;
no usage or cost is inferred. External research and hosted reviews are also unmeasured.

### WHR-436 lead review (Claude Code)

The coordinator session (`claude-opus-5-5`, session `93e9e82e-ef3d-4d2f-9186-58c67056c1ca`) took over PR #437 on the owner's instruction. It did four things:
- reviewed the plan and the private proposals;
- corrected the private state flags, coverage counts and unit transforms;
- restored the accepted Part A bars and the strata definitions in the plan;
- aligned the README and privacy policy text with the best-estimate amendment.

No subagents. The window runs from the takeover at `2026-11-08T19:02:27Z` to `2026-11-08T19:08:40Z`.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Lead review of revision 5 (#436), coordinator | 7,568,598 (7,497,468) | 71,058 | 28,916 | 7,597,514 | $2.65 |

Method: `phase_usage.py --format claude --since 2026-11-08T19:02:27Z --until 2026-11-08T19:08:40Z --include-subagents` on the session transcript. Exact USD 2.6465656. The cache-write tokens are part of the input figure, so the total is input plus output.

Excluded:
- the Qodo review runs;
- this ledger edit, the commit, the push and the handover after the window.

Pricing: the Claude Opus 5.5 rates recorded in WHR-296-2026-10-23 (USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output), not re-checked today. This is an API-equivalent comparison under a Claude subscription, not a bill, and not evidence of productivity or quality.

## WHR-416-2026-11-08-A3: Claude Code A3 tuning and freeze (#416)

The coordinator session (`claude-opus-5-5`, session `af79238e-bf1c-4e94-955a-e13124c352b8`) prepared and ran A3: the live evaluation transport, case building, the adversarial gate, the tuning matrix, the reader and scorer revisions (spec revisions 9 to 19, D27 to D36), prompt v2, the blind second transcription and the freeze. It delegated to subagents on `claude-opus-5-5` (implementation, triage, the validator) and `claude-fable-5-1` (the scorer v3 plan and the blind transcription), all inside the window. The window runs from the owner's approval to proceed at `2026-11-08T10:19:47Z` to `2026-11-08T20:18:40Z` and includes one context compaction. Of the cache writes, 3,881,601 tokens were 5-minute writes (mostly subagents) and the rest 1-hour.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| A3 tuning and freeze (#416), coordinator and subagents | 206,971,440 (202,518,972) | 4,449,152 | 949,394 | 207,920,834 | $83.45 |
| **Subtotal** | 206,971,440 (202,518,972) | 4,449,152 | 949,394 | 207,920,834 | $83.45 |

Method: `phase_usage.py --format claude --since 2026-11-08T10:19:47Z --until 2026-11-08T20:18:40Z --include-subagents` on the session transcript. Exact USD 83.4533514. The Fable subagents' tokens are priced at the Opus rate, so their share is a comparison only.

Evaluation spend, separate from the above and an actual charge: OpenRouter reported USD 8.14 for the A3 evaluation calls (the spend ledger's `reported_spend_usd`); the ledger counted USD 9.39 against the $25 programme stop, including worst-case reservations for 36 calls refused with 401 before the key was replaced. One call had an unknown cost.

Excluded: the Codex data review (run by the owner outside this session, unmeasured); the local Qodo review; local builds and test loops, which use no API tokens; this ledger edit, the commit, the push and the PR after the window.

Pricing: the Claude Opus 5.5 rates recorded in WHR-296-2026-10-23 (USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output), not re-checked today. This is an API-equivalent comparison under a Claude subscription, not a charge. Token totals are not evidence of productivity, quality or provider efficiency.

## WHR-440-2026-11-08: Claude Code Part A review v2 design (#440)

The coordinator session (`claude-opus-5-5`, session `93e9e82e-ef3d-4d2f-9186-58c67056c1ca`) drafted the Part A review v2 design under the owner's overnight instruction. One `architecture-gate` subagent reviewed it (NEEDS WORK), and the coordinator revised the design to answer every point. The window runs from the owner's instruction at `2026-11-08T20:34:03Z` to `2026-11-08T20:39:52Z`.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Review v2 design and gate (#440), coordinator and subagent | 5,081,351 (4,999,453) | 81,844 | 32,260 | 5,113,611 | $2.16 |

Method: `phase_usage.py --format claude --since 2026-11-08T20:34:03Z --until 2026-11-08T20:39:52Z --include-subagents` on the session transcript. Exact USD 2.1617856. The cache-write tokens (46,091 of them 5-minute writes) are part of the input figure, so the total is input plus output.

Excluded:
- the Qodo review runs;
- this ledger edit, the commit, the push and the PR after the window.

Pricing: the Claude Opus 5.5 rates recorded in WHR-296-2026-10-23 (USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output), not re-checked today. This is an API-equivalent comparison under a Claude subscription, not a bill, and not evidence of productivity or quality.

## WHR-443-2026-11-08: Claude Code Part A review v2 tool (#443)

The coordinator session (`claude-opus-5-5`, session `93e9e82e-ef3d-4d2f-9186-58c67056c1ca`) implemented the owner-approved review v2 design. One general-purpose subagent wrote the v2 modules and their synthetic tests. The coordinator then:
- reviewed the code against the design;
- made the A1 and A5 value bar a single bar over macro and micro values together;
- regenerated `freeze-v2.json`;
- added the README section, the CI document entry and the design implementation notes.

The window runs from the owner's go-ahead (`2026-11-08T21:18:30Z`) to `2026-11-08T21:35:57Z`.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Review v2 tool (#443), coordinator and subagent | 13,615,382 (13,358,298) | 256,982 | 107,629 | 13,723,011 | $6.23 |

Method: `phase_usage.py --format claude --since 2026-11-08T21:18:30Z --until 2026-11-08T21:35:57Z --include-subagents` on the session transcript. Exact USD 6.2314926. The cache-write tokens (216,337 of them 5-minute writes) are part of the input figure, so the total is input plus output.

Excluded:
- the Qodo review runs;
- local test runs, which use no API tokens;
- this ledger edit, the commit, the push and the PR after the window.

Pricing: the Claude Opus 5.5 rates recorded in WHR-296-2026-10-23 (USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output), not re-checked today. This is an API-equivalent comparison under a Claude subscription, not a bill, and not evidence of productivity or quality.

## WHR-416-2026-11-09-A4R: Claude Code A3 merge and A4 held-out runner (#416)

The coordinator session (`claude-opus-5-5`, session `af79238e-bf1c-4e94-955a-e13124c352b8`) did two things in this window:
- merged `main` into the A3 PR, #444, and merged it after green CI and a clean Qodo review at the head;
- built the A4 held-out runner (spec 5.5).

The runner work had three subagents (an `architecture-gate`, a general-purpose implementer and a `validator`), followed by the coordinator's review and fixes and three local Qodo passes. The window runs from the owner's go-ahead (`2026-11-09T06:46:51Z`) to `2026-11-09T10:30:04Z`. The held-out run itself is not in it: no held-out text was read and nothing was sent to OpenRouter.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| A3 merge and A4 runner (#416), coordinator and subagents | 40,091,382 (39,380,785) | 710,115 | 178,182 | 40,269,564 | $15.83 |

Method: `phase_usage.py --format claude --since 2026-11-09T06:46:51Z --include-subagents` on the session transcript. Exact USD 15.834115. The cache-write tokens (429,510 of them 5-minute writes) are part of the input figure, not added to it.

Excluded:
- the separate dark chocolate session the owner asked for in this window (its own transcript);
- the Qodo review runs;
- local builds and test loops, which use no API tokens;
- this ledger edit, the commit, the push and the PR after the window.

Pricing: the Claude Opus 5.5 rates recorded in WHR-296-2026-10-23 (USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output), not re-checked today. This is an API-equivalent comparison under a subscription, not a bill, and not evidence of productivity or quality.

## WHR-405-2026-11-09: Claude Code FoodLedgerKit CI trim (#405)

The trim itself (commit `71bfd48`, 5 November 2026, which runs the slowest FoodLedgerKit test cases concurrently) had no boundary captured, so its row is Unmeasured. On 9 November the coordinator session (`claude-opus-5-5`, session `0dabb926-21ba-45d7-b0c2-2ab29f9918fd`) finished the draft:
- merged `main` into the branch;
- ran the FoodLedgerKit suite, the boundary check and the diff check locally;
- read the new job time from CI;
- lowered the timeout from 40 to 30 minutes and recorded the measurement in the CI analysis document.

The measured window runs from the owner's go-ahead (`2026-11-09T08:19:42Z`) to `2026-11-09T08:52:48Z`.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| CI trim (#405), 5 November implementation | Unmeasured | Unmeasured | Unmeasured | Unmeasured | Unmeasured |
| CI trim (#405), 9 November completion, coordinator | 4,143,813 (4,105,370) | 38,367 | 11,953 | 4,155,766 | $1.37 |

Method: `phase_usage.py --format claude --since 2026-11-09T08:19:42Z --until 2026-11-09T08:52:48Z` on the session transcript, with no subagents. Exact USD 1.367374. The cache-write tokens are part of the input figure, so the total is input plus output.

Excluded:
- the read-only investigation of #381 before the go-ahead;
- the Qodo review runs;
- local and CI test runs, which use no API tokens;
- this ledger edit, the commit, the push, the CI wait and the merge after the window.

Pricing: the Claude Opus 5.5 rates recorded in WHR-296-2026-10-23 (USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output), not re-checked today. This is an API-equivalent comparison under a Claude subscription, not a bill, and not evidence of productivity or quality.

## WHR-424-E1d-2026-11-09: Claude Code held-out hash in the Freeze list (#424)

The coordinator session (`claude-opus-5-5`, session `93e9e82e-ef3d-4d2f-9186-58c67056c1ca`) recorded the `seal-heldout` bundle hash in `freeze-v1.json` and added the plan's E1d record, after checking the hash against the private seal log. The window runs from the owner's yes at `2026-11-09T10:29:18Z` (approval to open this docs PR; the query approval and the seals came earlier, in the drafting session) to `2026-11-09T10:30:31Z`.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| E1d held-out pin (#424), coordinator | 1,609,085 (1,592,880) | 16,179 | 5,468 | 1,614,553 | $0.56 |

Method: `phase_usage.py --format claude --since 2026-11-09T10:29:18Z --until 2026-11-09T10:30:31Z --include-subagents` on the session transcript. Exact USD 0.557472. The cache-write tokens are part of the input figure, so the total is input plus output.

Excluded:
- local test runs, which use no API tokens;
- this ledger edit, the commit, the push and the PR after the window.

Pricing: the Claude Opus 5.5 rates recorded in WHR-296-2026-10-23 (USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output), not re-checked today. This is an API-equivalent comparison under a Claude subscription, not a bill, and not evidence of productivity or quality.

## WHR-416-2026-11-09-A4: Claude Code A4 runner merge, held-out run and result (#416)

The coordinator session (`claude-opus-5-5`, session `af79238e-bf1c-4e94-955a-e13124c352b8`) did three things in this window:
- fixed the open Qodo findings on #446, merged `main` in, and merged #446 after green CI and a Qodo review at its head with only the three accepted limits open;
- ran A4 once from merged `main` (`6e2fd69`);
- read the bar and wrote the result (spec 5.6).

There were no subagents. The window runs from `2026-11-09T10:30:04Z`, the end of WHR-416-2026-11-09-A4R, to `2026-11-09T12:52:11Z`.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| A4 runner merge, held-out run and result (#416), coordinator | 9,701,027 (9,567,856) | 133,061 | 30,761 | 9,731,788 | $3.59 |

Method: `phase_usage.py --format claude --since 2026-11-09T10:30:04Z --include-subagents` on the session transcript. Exact USD 3.5937192. The cache-write tokens (none of them 5-minute writes) are part of the input figure, not added to it.

Excluded:
- the held-out run's own OpenRouter spend ($0.244, recorded in the evaluation's spend ledger, not here);
- the separate dark chocolate session (its own transcript);
- the Qodo review runs;
- local builds and test loops, which use no API tokens;
- this ledger edit, the commit, the push and the PR after the window.

Pricing: the Claude Opus 5.5 rates recorded in WHR-296-2026-10-23 (USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output), not re-checked today. This is an API-equivalent comparison under a subscription, not a bill, and not evidence of productivity or quality.

## WHR-424-E3-2026-11-09: Claude Code E3 disposition, estimates contract and R1 tool (#424)

The unexposed implementation session (`claude-opus-5-5`, session `9a30287d-2461-44e3-836e-4b9789374ac5`) worked from the counts-only handover and read no private query, answer, held-out file, review note or estimate companion. In this window it:
- wrote the E3 disposition and the approved estimates v1 contract, with their architecture gate;
- asked the owner decisions D1 to D5 and C1 to C6 one at a time;
- wrote plan revision 6 and the review v2 amendment note;
- built the R1 drops-only export tool with synthetic tests.

Read-only `architecture-gate` and `invariant-reviewer` subagents reviewed the contract (twice) and the R1 tool, blind to each other. The window runs from `2026-11-09T12:39:13Z` to `2026-11-09T19:28:42Z`, and it includes the design discussion with the owner.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| E3 disposition, estimates contract and R1 tool (#424), coordinator and subagents | 22,552,263 (21,873,047) | 678,796 | 184,407 | 22,736,670 | $12.47 |

Method: `phase_usage.py --format claude --since 2026-11-09T12:39:13Z --until 2026-11-09T19:28:42Z --include-subagents` on the session transcript. Exact USD 12.4739364. The cache-write tokens (340,287 of them 5-minute writes) are part of the input figure, so the total is input plus output.

Excluded:
- local test runs, which use no API tokens;
- this ledger edit, the Qodo review, the commit, the push and the PR after the window;
- the separate private-data evaluator, which has not run R1 yet.

## WHR-416-2026-11-09-V6: Claude Code scorer v6 field counts (#416, D37)

The coordinator session (`claude-opus-5-5`, session `af79238e-bf1c-4e94-955a-e13124c352b8`) did two things in this window:
- found why the A4 field F1 interval exceeded 1, and recorded the cause and the recognised-row figures in the A4 result PR (#448);
- built `pasted-label-ai-text-scorer-v6` (D37) with its tests, the re-pin and the spec text, and ran a local Qodo review.

There were no subagents. The window runs from `2026-11-09T12:52:11Z`, the end of WHR-416-2026-11-09-A4, to `2026-11-09T16:42:24Z`.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Scorer v6 field counts (#416), coordinator | 6,610,155 (6,409,515) | 200,572 | 31,060 | 6,641,215 | $3.51 |

Method: `phase_usage.py --format claude --since 2026-11-09T12:52:11Z --include-subagents` on the session transcript. Exact USD 3.507951. The cache-write tokens (none of them 5-minute writes) are part of the input figure, not added to it.

Excluded:
- the Qodo review runs;
- local builds and test loops, which use no API tokens;
- this ledger edit, the commit, the push and the PR after the window.

Pricing: the Claude Opus 5.5 rates recorded in WHR-296-2026-10-23 (USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output), not re-checked today. This is an API-equivalent comparison under a subscription, not a bill, and not evidence of productivity or quality.

## WHR-312-2026-11-09: Claude Code food daily export v2 contract refresh (#312)

The coordinator session (`claude-opus-5-5`, session `0dabb926-21ba-45d7-b0c2-2ab29f9918fd`) brought the 31 October contract draft (#343) up to date with `main` and added the edge cases for the label estimate layer (#383) and Ciqual 2025 rows (#384), plus one extension axis. No field, code or rule changes. The window runs from the owner's go-ahead (`2026-11-09T19:18:21Z`) to `2026-11-09T19:19:45Z`.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Export v2 contract refresh (#312), coordinator | 2,006,056 (1,845,168) | 160,866 | 5,186 | 2,011,242 | $1.76 |

Method: `phase_usage.py --format claude --since 2026-11-09T19:18:21Z --until 2026-11-09T19:19:45Z` on the session transcript, with no subagents. Exact USD 1.7597696. The cache-write tokens are part of the input figure, so the total is input plus output.

Excluded:
- the read-only assessment of #343 before the go-ahead;
- the Qodo review runs;
- this ledger edit, the commit, the push, the CI wait and the merge after the window.

Pricing: the Claude Opus 5.5 rates recorded in WHR-296-2026-10-23 (USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output), not re-checked today. This is an API-equivalent comparison under a Claude subscription, not a bill, and not evidence of productivity or quality.

## WHR-416-2026-11-09-CLOSE: Claude Code #416 merges, A3 v6 re-score and not-shipped closure (#416, D38)

The coordinator session (`claude-opus-5-5`, session `af79238e-bf1c-4e94-955a-e13124c352b8`) did four things in this window:
- re-ran the two #448 and #449 CI jobs that never got a runner, read Qodo at each head, merged #448, brought `main` into #449 with both ledger rows kept, and merged #449;
- scored every stored A3 tuning reply again offline under v5 and v6 against the same cases (no egress);
- recorded the owner's not-shipped decision (D38) and the supplementary v6 figures in the spec;
- wrote this PR.

There were no subagents. The window runs from `2026-11-09T16:42:24Z`, the end of WHR-416-2026-11-09-V6, to `2026-11-09T20:22:43Z`.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| #416 merges, A3 v6 re-score and closure, coordinator | 8,623,155 (8,488,246) | 134,775 | 32,003 | 8,655,158 | $3.42 |

Method: `phase_usage.py --format claude --since 2026-11-09T16:42:24Z --include-subagents` on the session transcript. Exact USD 3.4164452. The cache-write tokens are part of the input figure, so the total is input plus output.

Excluded:
- the Qodo review runs;
- CI runs and local builds, which use no API tokens;
- this ledger edit, the commit, the push and the PR after the window.

Pricing: the Claude Opus 5.5 rates recorded in WHR-296-2026-10-23 (USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output), not re-checked today. This is an API-equivalent comparison under a Claude subscription, not a bill, and not evidence of productivity or quality.

## WHR-424-E3-2026-11-10-R1: Claude Code #450 review fixes and merge, R1 results docs (#424)

The implementation session (`claude-opus-5-5`, session `9a30287d-2461-44e3-836e-4b9789374ac5`) did four things in this window:
- kept #450 current with `main` and fixed four Qodo findings: Part A results now required, a linked output folder refused, the estimates egress line aligned, and unresolved values the entry does not show counted rather than refused;
- merged #450 once CI and Qodo were clean at its head;
- wrote the evaluator hand-off for `build-r1`;
- recorded the evaluator's counts-only R1 report and committed the counts-only Part A results file (this PR).

There were no subagents. The window runs from `2026-11-09T19:28:42Z`, the end of WHR-424-E3-2026-11-09, to `2026-11-10T10:49:56Z`. It includes waiting time between owner messages, which uses no tokens.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| #450 fixes and merge, R1 results docs, implementation session | 28,718,283 (28,396,168) | 321,805 | 82,817 | 28,801,100 | $9.91 |

Method: `phase_usage.py --format claude --since 2026-11-09T19:28:42Z --until 2026-11-10T10:49:56Z --include-subagents` on the session transcript. Exact USD 9.9112536. The cache-write tokens are part of the input figure, so the total is input plus output.

Excluded:
- the separate evaluator's Codex session that ran `build-r1`;
- the Qodo review runs;
- CI runs, which use no API tokens;
- this ledger edit, the commit, the push and the PR after the window.

## WHR-454-2026-11-10: Claude Code Nutrition label entry, spec to PR (#454)

The coordinator session (`claude-opus-5-5`, session `af79238e-bf1c-4e94-955a-e13124c352b8`) did the following in this window:
- wrote the spec `docs/nutrition-label-entry-v1.md` and opened #454;
- put owner questions Q1 to Q3 to the owner one at a time;
- ran three architecture-gate passes (revisions 1 to 3, the last a PASS);
- delegated the implementation;
- ran the invariant review, fixed its one Medium finding (a photo kept in memory after Back) with a test, and ran the validator and journey QA;
- wrote this PR.

The subagents are included: the architecture gate, the implementer, the invariant reviewer, the validator and journey QA. The window runs from `2026-11-10T07:40:40Z`, the owner's go-ahead to proceed as suggested, to `2026-11-10T10:22:07Z`. It also covers some unrelated work interleaved with this phase:
- two prompts for collecting UK label photos (Codex did the collection, outside this session);
- a check of the collected set;
- relaying the separate dark chocolate session's notes.
These could not be separated by time.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| #454 spec, gate, implementation, reviews and QA, coordinator and subagents | 56,758,026 (55,508,355) | 1,248,835 | 243,959 | 57,001,985 | $22.69 |

Method: `phase_usage.py --format claude --since 2026-11-10T07:40:40Z --include-subagents` on the session transcript. Exact USD 22.692608. The cache-write tokens are part of the input figure, and 1,094,089 of them are 5-minute writes. The total is input plus output.

Excluded:
- the Codex UK photo collection session;
- the separate dark chocolate session (#453);
- the Qodo review runs;
- CI runs and local builds, which use no API tokens;
- this ledger edit, the push and the PR after the window.

Pricing: the Claude Opus 5.5 rates recorded in WHR-296-2026-10-23 (USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output), not re-checked today. This is an API-equivalent comparison under a Claude subscription, not a bill, and not evidence of productivity or quality.

## WHR-452-2026-11-10: Claude Code cocoa percentage phrasings (#452)

A side session (`claude-opus-5-5`, session `ba5b9bdb-7454-4146-802e-71c326cae729`) started by the coordinator reproduced the owner's report that 90% to 95% dark chocolate searches still failed, found the two `FoodQueryInterpretation` rules and the Open Food Facts ordering rule that dropped the cocoa percentage, opened #452, and built `food-query-interpretation-v6` and `off-search-detail-transport-v5` with their tests and the contract amendment. There were no subagents. The window runs from the task's arrival (`2026-11-10T07:04:55Z`) to `2026-11-10T07:36:42Z`.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Cocoa percentage phrasings (#452), side session | 13,706,583 (13,506,668) | 199,753 | 43,920 | 13,750,503 | $5.18 |
| Qodo follow-up fixes (#452), same session | 4,491,808 (4,452,487) | 39,249 | 16,643 | 4,508,451 | $1.54 |

Method: `phase_usage.py --format claude --since 2026-11-10T07:04:55Z --include-subagents` on the session transcript. Exact USD 5.1784056. The follow-up row covers the owner's go-ahead to fix the three Qodo PR findings and one local Qodo finding, from `2026-11-10T12:28:48Z` to `2026-11-10T12:54:44Z` (`--until`), exact USD 1.5376374; the merge request and branch update between the two windows are not measured. The cache-write tokens (none of them 5-minute writes) are part of the input figure, not added to it.

Excluded:
- the coordinator session that started this one (its own transcript);
- the Qodo review runs;
- local builds, test loops and the live Open Food Facts checks, which use no API tokens;
- this ledger edit, the commit, the push and the PR after the window.

Pricing: the Claude Opus 5.5 rates recorded in WHR-296-2026-10-23 (USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output), not re-checked today. This is an API-equivalent comparison under a Claude subscription, not a bill, and not evidence of productivity or quality.

## WHR-458-2026-11-10: Claude Code Open Food Facts panel-stated basis (#458)

The same side session as WHR-452-2026-11-10 (`claude-opus-5-5`, session `ba5b9bdb-7454-4146-802e-71c326cae729`) built `off-product-projection-v5` after the owner approved loosening the pack quantity rule: the issue, the projection change, two synthetic test methods, an offline replay of five real Open Food Facts responses, and the contract amendments. There were no subagents. The window runs from the owner's go-ahead (`2026-11-10T21:33:41Z`) to `2026-11-10T21:49:59Z`; the diagnosis and proposal before it are not measured.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Open Food Facts panel-stated basis (#458), side session | 4,701,050 (4,663,529) | 37,473 | 17,995 | 4,719,045 | $1.59 |
| Catalogue port aligned after Qodo (#458), same session | 4,518,079 (4,488,945) | 29,098 | 11,525 | 4,529,604 | $1.36 |
| Malformed panel `per` fix after Qodo (#458), same session | 538,171 (535,657) | 2,510 | 1,589 | 539,760 | $0.16 |

Method: `phase_usage.py --format claude --since 2026-11-10T21:33:41Z --until 2026-11-10T21:49:59Z --include-subagents` on the session transcript. Exact USD 1.5925818. The second row covers the Qodo PR finding that the personal food catalogue port still used v4: aligning `off_rules.py` and the export check, from `2026-11-10T22:07:23Z` to `2026-11-10T22:09:56Z` (`--until`), exact USD 1.361217. The third row covers Qodo's second PR finding (a list or object panel `per` raised in the Python port instead of declining), from `2026-11-10T22:13:55Z` to `2026-11-10T22:14:03Z`, exact USD 0.1590074; reading that review just before the window is not measured. The PR, Auto-fix, the merge of main and waiting between the windows are not measured either. The cache-write tokens are part of the input figure, not added to it.

Excluded:
- the coordinator session that started this one (its own transcript);
- the Qodo review runs;
- local builds and test loops, which use no API tokens;
- this ledger edit, the commit, the push and the PR after the window.

Pricing: the Claude Opus 5.5 rates recorded in WHR-296-2026-10-23 (USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output), not re-checked today. This is an API-equivalent comparison under a Claude subscription, not a bill, and not evidence of productivity or quality.

## WHR-424-R2A-2026-11-10: Claude Code R2 builder, spec to reviewed code (#424)

The implementation session (`claude-opus-5-5`, session `9a30287d-2461-44e3-836e-4b9789374ac5`) did the following in this window:
- wrote the R2 builder spec and architecture gate `docs/personal-food-database-r2-builder-v1.md`, including the `pfd-estimate-companion-v1` format;
- wrote `r2/estimates_v1.py`, `r2/r2_export.py`, `r2/pfd_r2.py` and the synthetic tests `tests/test_r2.py`;
- ran an architecture gate (PASS WITH CHANGES) and an invariant review (NEEDS WORK) blind to each other, and folded their findings;
- ran local Qodo reviews.

The subagents are included: the architecture gate and the invariant reviewer. The window runs from `2026-11-10T22:10:09Z`, the owner's yes to start R2a, to `2026-11-10T22:21:46Z`.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| R2 builder spec, code, tests and reviews, implementation session and subagents | 12,219,569 (11,961,859) | 257,562 | 94,797 | 12,314,366 | $5.91 |

Method: `phase_usage.py --format claude --since 2026-11-10T22:10:09Z --include-subagents` on the session transcript. Exact USD 5.9117118. The cache-write tokens are part of the input figure, and 145,896 of them are 5-minute writes. The total is input plus output.

Excluded:
- the Qodo review runs;
- local test runs, which use no API tokens;
- any review fixes, this ledger edit, the commit, the push and the PR after the window.

Pricing: the Claude Opus 5.5 rates recorded in WHR-296-2026-10-23 (USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output), not re-checked today. This is an API-equivalent comparison, not billing, and token totals do not measure quality or productivity.

## WHR-424-IMPORT-P1A-2026-11-11: Claude Code import v1 phase 1 plan and P1a codec (#424)

The implementation session (`claude-opus-5-5`, session `9a30287d-2461-44e3-836e-4b9789374ac5`) did the following in this window:
- read import v1 and the estimates contract, found that the estimates importer depends on the unimplemented import v1 app code, and wrote `docs/personal-food-database-import-v1-phase-1.md` (the P1a, P1b and P1c split and the P1a architecture gate);
- ran an architecture gate (PASS WITH CHANGES) and folded its eleven changes into the plan;
- wrote the pure `FoodLedgerDomain` codec (`PersonalFoodDatabaseJSON.swift`, `PersonalFoodDatabaseCodec.swift`, `PersonalFoodDatabaseModel.swift`) and `PersonalFoodDatabaseCodecTests`;
- tightened the skill's `export_v1.check_bytes` (explicit depth limit, unpaired surrogates, two `malformed` paths now given their rule codes), extended the fixture generator and regenerated the shared fixtures, with a CI step that verifies them;
- ran the validator on the full gates and a local Qodo review.

The subagents are included: the architecture gate and the validator. The window runs from `2026-11-11T13:04:36Z`, the owner's yes to start the importer, to `2026-11-11T13:39:16Z`.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Import v1 phase 1 plan, P1a gate, codec, tests and reviews, implementation session and subagents | 11,937,066 (11,630,497) | 306,375 | 103,078 | 12,040,144 | $6.40 |

Method: `phase_usage.py --format claude --since 2026-11-11T13:04:36Z --include-subagents` on the session transcript. Exact USD 6.3997914. The cache-write tokens are part of the input figure, and 146,548 of them are 5-minute writes. The total is input plus output.

Excluded:
- the Qodo review run;
- local test and gate runs, which use no API tokens;
- this ledger edit, the commit, the push and the PR after the window.

Pricing: the Claude Opus 5.5 rates recorded in WHR-296-2026-10-23 (USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output), not re-checked today. This is an API-equivalent comparison, not billing, and token totals do not measure quality or productivity.

## WHR-462-2026-11-11: Claude Code cocoa exact match (#462)

The coordinator session (`claude-opus-5-5`, session `af79238e-bf1c-4e94-955a-e13124c352b8`) took the owner's device check of 0.3.0 (30), drafted `cocoa-exact-match-v1.md` with three owner decisions, ran the architecture gate and applied its five findings, built the `displayBand` reading and the exact online section with their tests, and ran the validation gates. Subagents are included: two architecture gates, one read-only Open Food Facts investigation and one validator. The window runs from the owner's go-ahead to draft it (`2026-11-11T07:23:25Z`) to `2026-11-11T13:02:45Z`, and also covers drafting the separate Open Food Facts estimate contract (`off-label-estimate-v1.md`, its gate and five owner decisions), which ran alongside and is not split out.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Cocoa exact match (#462) and the Open Food Facts estimate draft, with subagents | 21,511,270 (20,703,258) | 807,656 | 115,004 | 21,626,274 | $11.56 |

Method: `phase_usage.py --format claude --since 2026-11-11T07:23:25Z --include-subagents` on the session transcript. Exact USD 11.5558576. The cache-write tokens (449,182 of them 5-minute writes) are part of the input figure, not added to it.

Excluded:
- the Qodo review runs;
- local builds, test loops and xcodebuild gates, which use no API tokens;
- this ledger edit, the commit, the push and the PR after the window.

Pricing: the Claude Opus 5.5 rates recorded in WHR-296-2026-10-23 (USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output), not re-checked today. This is an API-equivalent comparison under a Claude subscription, not a bill, and not evidence of productivity or quality.

## WHR-464-2026-11-11: Claude Code Open Food Facts estimate (#464)

The coordinator session (`claude-opus-5-5`, session `af79238e-bf1c-4e94-955a-e13124c352b8`) took the owner's go-ahead to build `off-label-estimate-v1.md` on top of #462: the issue, the stacked branch, owner decision 6 (identity-only corrections keep the estimate) found during implementation, and delivery. Subagents are included: one implementer (three rounds), one invariant reviewer, one validator and one journey QA run in the simulator. The window runs from the owner's go-ahead to start (`2026-11-11T13:43:15Z`) to `2026-11-11T16:05:14Z`. The contract drafting, its gate and decisions 1 to 5 are in WHR-462-2026-11-11.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Open Food Facts estimate (#464), with subagents | 69,437,078 (67,441,602) | 1,994,784 | 210,102 | 69,647,180 | $27.80 |

Method: `phase_usage.py --format claude --since 2026-11-11T13:43:15Z --until 2026-11-11T16:05:14Z --include-subagents` on the session transcript. Exact USD 27.7976474. The cache-write tokens (1,951,251 of them 5-minute writes) are part of the input figure, not added to it. The #463 merge-conflict fix ran inside this window and is not split out.

Excluded:
- the Qodo review runs;
- local builds, test loops, xcodebuild gates and simulator time, which use no API tokens;
- this ledger edit, the commit, the push and the PR after the window.

Pricing: the Claude Opus 5.5 rates recorded in WHR-296-2026-10-23 (USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output), not re-checked today. This is an API-equivalent comparison under a Claude subscription, not a bill, and not evidence of productivity or quality.

## WHR-470-2026-11-11: Claude Code Confirm rules review (#470)

The coordinator session (`claude-opus-5-5`, session `af79238e-bf1c-4e94-955a-e13124c352b8`) took the owner's report that logging an Open Food Facts product, and a favourite of one, kept asking for the same food details. The window covers:
- tracing the cause in the re-log and quick add code;
- drafting `confirm-rules-review-v1.md`, two architecture gate rounds and owner decisions 1 to 5;
- the docs PR (#471);
- the implementation on a stacked branch;
- an invariant review, two local Qodo reviews and three validator runs;
- two journey QA rounds in the simulator, the first of which found the one-tap button bug.

Subagents are included: one survey (Explore), the architecture gate (two rounds), the invariant reviewer, four validator runs (one stopped and re-run after an edit landed mid-run) and the journey QA (two rounds). The window runs from the owner's first message about the friction (`2026-11-11T22:02:58Z`) to `2026-11-12T00:19:45Z`.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Confirm rules review (#470): contract, gates, build, reviews and journey, with subagents | 71,924,791 (70,467,583) | 1,456,292 | 227,636 | 72,152,427 | $26.55 |

Method: `phase_usage.py --format claude --since 2026-11-11T22:02:58Z --include-subagents` on the session transcript, run at the end of the window. Exact USD 26.5540376. The cache-write tokens (1,248,733 of them 5-minute writes) are part of the input figure, not added to it.

Excluded:
- the Qodo review runs;
- local builds, test loops, xcodebuild gates and simulator time, which use no API tokens;
- this ledger edit, the commit, the push and the PR after the window.

Pricing: the Claude Opus 5.5 rates recorded in WHR-296-2026-10-23 (USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output), not re-checked today. This is an API-equivalent comparison under a Claude subscription, not a bill, and not evidence of productivity or quality.

## WHR-424-IMPORT-P1B-2026-11-11: Claude Code import v1 P1b store, importer and Settings row (#424)

The implementation session (`claude-opus-5-5`, session `9a30287d-2461-44e3-836e-4b9789374ac5`) did the following in this window:
- wrote the P1b architecture gate in `docs/personal-food-database-import-v1-phase-1.md` section 3, ran an architecture gate (PASS WITH CHANGES) and bound its eleven changes in section 3.1, with a dated layout clarification in import v1 section 3 that the owner approved the same day;
- wrote `PersonalFoodDatabaseImporting` and the `PersonalFoodDatabaseImporter` actor in `FoodLedgerApplication`, the new `FoodLedgerPersonalDatabase` target (`FilePersonalFoodDatabaseStore`), the in-memory test store, the Settings view model and copy, the "Your food database" Settings row and screen, and the boundary rules with eight failing self-test fixtures;
- ran an invariant review (PASS, six Low items fixed) and a local Qodo review (six findings fixed), and the full gates.

The subagents are included: the architecture gate and the invariant reviewer. The window runs from `2026-11-11T18:25:37Z`, the owner's yes to start P1b, to `2026-11-11T19:36:46Z`.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Import v1 P1b gate, store, importer, Settings row, tests and reviews, implementation session and subagents | 26,666,262 (26,372,441) | 293,557 | 129,513 | 26,795,775 | $9.93 |

Method: `phase_usage.py --format claude --since 2026-11-11T18:25:37Z --until 2026-11-11T19:36:46Z --include-subagents` on the session transcript. Exact USD 9.9259152. The cache-write tokens are part of the input figure, and 96,115 of them are 5-minute writes. The total is input plus output.

Excluded:
- the Qodo review run;
- local test and gate runs, which use no API tokens;
- this ledger edit, the commit, the push and the PR after the window.

Pricing: the Claude Opus 5.5 rates recorded in WHR-296-2026-10-23 (USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output), not re-checked today. This is an API-equivalent comparison, not billing, and token totals do not measure quality or productivity.

## WHR-469-2026-11-11: Claude Code glucose readings in the Daily JSON export, contract to reviewed code (#469)

The coordinator session (`claude-fable-5-2`, session `13ce3330-ab42-40c1-a9cb-7531ea566380`) drafted `glucose-readings-export-contract-v1.md`, ran the architecture gate and folded in its eight changes, took the owner's decisions D1 to D8 and egress terms E1 to E4 (E3 amended the same day), built the schema 9 readings block with its HealthKit read, Drive admission, Export screen toggle and Developer tools rows, wrote the tests, amended the privacy and export documents, ran the invariant review and applied its findings, and ran the validation gates. Subagents are included: one architecture gate and one invariant review. The window runs from the start of the contract proposal (`2026-11-11T21:45:11Z`) to `2026-11-11T22:28:43Z`.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Glucose readings export (#469), contract to gates, with subagents | 26,271,760 (25,891,630) | 379,892 | 163,091 | 26,434,851 | $10.92 |

Method: `phase_usage.py --format claude --since 2026-11-11T21:45:11Z --include-subagents` on the session transcript. Exact USD 10.921943. The cache-write tokens (186,097 of them 5-minute writes) are part of the input figure, not added to it.

Excluded:
- the same session's earlier discussion before the window (rating the feature, opening issue #469);
- local builds, test loops and xcodebuild gates, which use no API tokens;
- this ledger edit, and any Qodo review, commit, push or PR after the window.

Pricing: this session ran on `claude-fable-5-2`, for which this ledger records no rate. It is priced at the Claude Opus 5.5 rates recorded in WHR-296-2026-10-23 (USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output), not re-checked today, as the Fable subagents were in WHR-416-2026-11-08-A3, so the figure is a comparison only. This is an API-equivalent comparison under a Claude subscription, not a bill, and not evidence of productivity or quality.

## WHR-OFF-LABEL-2026-11-12: Claude Code Open Food Facts values label

The coordinator session (`claude-opus-5-5`, session `af79238e-bf1c-4e94-955a-e13124c352b8`) picked up the #470 journey finding D3 (Open Food Facts entries reading a bare "Estimate"). The window covers:
- tracing the label to the barcode contract, which stores Open Food Facts values as estimates;
- the owner's decision to keep them as estimates and name the source;
- `docs/off-values-label-v1.md`, the `OpenFoodFactsValues` predicate, the Food Log row, Recent foods and saved-entry labels, and their tests;
- an invariant review (PASS, two low findings and the wording question applied), a local Qodo review (no findings) and the full gates.

Subagents are included: the invariant reviewer. The window runs from the owner's choice of the Estimate label to the end of the gates.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Open Food Facts values label: spec, code, review and gates, with subagents | 17,299,549 (17,123,873) | 175,490 | 53,119 | 17,352,668 | $5.65 |

Method: `phase_usage.py --format claude --since 2026-11-12T18:47:15Z --include-subagents` on the session transcript, run at 2026-11-12T19:26:43Z. Exact USD 5.6518066. The cache-write tokens (80,004 of them 5-minute writes) are part of the input figure.

Excluded:
- the Qodo review run;

## WHR-OFF-SERVING-2026-11-12: Claude Code Open Food Facts per-serving panels (projection v6)

The coordinator session (`claude-opus-5-5`, session `af79238e-bf1c-4e94-955a-e13124c352b8`) covered, in this window:
- the owner's review of the import, barcode and label programmes;
- diagnosing why barcode scans found no product: replaying the app's lookup offline over cached records and live against Open Food Facts, then the owner's Birds Eye scan (5000116127801), whose only pack panel is per serving;
- the owner's decision to scale per-serving panels to per 100 g, the v6 section of `off-barcode-candidate-plan-v1.md`, the projection change and its tests;
- an invariant review (PASS; conflict rule, plausibility check and counts applied), two local Qodo reviews (two findings fixed) and the full gates, including one app test rerun after simulator-clone failures.

Subagents are included: the invariant reviewer. The window also holds the #475 PR opening and a message to the bounds session (#476), which are small. The window runs from the end of WHR-OFF-LABEL-2026-11-12 to the end of the gates.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Programme review, barcode diagnosis and projection v6, with subagents | 42,610,784 (42,387,954) | 222,516 | 77,018 | 42,687,802 | $11.58 |

Method: `phase_usage.py --format claude --since 2026-11-12T19:26:43Z --until 2026-11-12T20:35:41Z --include-subagents` on the session transcript. Exact USD 11.5779558. The cache-write tokens (73,793 of them 5-minute writes) are part of the input figure.

Excluded:
- the Qodo review runs and the bounds session's own work (#476);
- local builds, test loops, xcodebuild gates and simulator time, which use no API tokens;
- this ledger edit, the commit, the push and the PR after the window.

Pricing: the Claude Opus 5.5 rates recorded in WHR-296-2026-10-23 (USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output), not re-checked today. This is an API-equivalent comparison under a Claude subscription, not a bill, and not evidence of productivity or quality.

## WHR-424-IMPORT-P1C-2026-11-12: Claude Code import v1 P1c search, merge, Confirm and records (#424)

The implementation session (`claude-opus-5-5`, session `9a30287d-2461-44e3-836e-4b9789374ac5`) did the following in this window:
- wrote the P1c architecture gate in `docs/personal-food-database-import-v1-phase-1.md` section 5 from a code map, ran an architecture gate (PASS WITH CHANGES) and bound its thirteen changes in section 5.1, and recorded the owner's stricter Confirm decision as a dated amendment in import v1 section 7;
- wrote the resolver port and the CoFID, USDA and TFDA resolvers, the candidate builder with the A1 merge, the background-loaded index, the search route, the composite's database route and dedupe, the re-resolution provider, the linked-release save fix (section 5.2), the source family, Generic row titles, Confirm's mixed-source details, the Settings count and wording, the composition-root wiring, two boundary rules with failing fixtures and the A1 amendment rows;
- ran an invariant review (PASS WITH CHANGES, four items fixed), a local Qodo review (two findings fixed), the full gates through the validator (one stale app test fixed) and a simulator journey (seven of seven items passed; two defects fixed).

The subagents are included: a code-map explorer, the architecture gate, an Open Food Facts parity test writer, the invariant reviewer, the validator and the journey QA agent. The window runs from `2026-11-12T19:32:13Z`, just after the owner's go-ahead to proceed, to `2026-11-12T21:29:30Z`.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Import v1 P1c gate, search, merge, Confirm, records, tests and reviews, implementation session and subagents | 76,202,788 (75,127,380) | 1,074,528 | 283,104 | 76,485,892 | $26.93 |

Method: `phase_usage.py --format claude --since 2026-11-12T19:32:13Z --include-subagents` on the session transcript, run at `2026-11-12T21:29:30Z`. Exact USD 26.926633. The cache-write tokens are part of the input figure, and 786,889 of them are 5-minute writes. The total is input plus output.

Excluded:
- the Qodo review run;
- local test, gate and simulator runs, which use no API tokens;
- this ledger edit, the commit, the push and the PR after the window.

Pricing: the Claude Opus 5.5 rates recorded in WHR-296-2026-10-23 (USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output), not re-checked today. This is an API-equivalent comparison, not billing, and token totals do not measure quality or productivity.

## WHR-CATALOGUE-V2-2026-11-13: Claude Code catalogue import v2 with Open Food Facts projection v6

On 13 November 2026 the owner approved moving the personal food catalogue skill and the import to the v6 projection, with a new `personal-food-catalogue-v2` schema. Four subagents of the coordinator session (`claude-opus-5-5`, session `af79238e-bf1c-4e94-955a-e13124c352b8`) did the work:
- a read-only design pass that wrote the proposal the owner approved;
- the implementer, which ported v6 to the skill, added the v2 codec, the per-serving provenance and the Confirm serving line, fixtures, tests and docs, and ran the gates;
- the architecture gate (PASS WITH CHANGES, six changes applied before production code);
- a blind invariant review (PASS, one low finding fixed).

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Catalogue import v2 design, gate, implementation, tests and review, four subagents | 31,813,544 (30,844,425) | 968,803 | 152,143 | 31,965,687 | $14.06 |

Method: `phase_usage.py --format claude` on each of the four subagent transcripts in full (`agent-a96b4bac3ca91f47d`, `agent-a8dbe048319ce7bc0`, `agent-aa8428e6b95a88fdf`, `agent-adcecf0ae973b18ae`), summed. Exact USD 14.057024. All cache writes are 5-minute writes, and the cache-write tokens are part of the input figure.

Excluded:
- the coordinator session's own turns (briefing, review of the result, this ledger edit, the commit, the push and the PR), because no boundary was captured for them;
- the Qodo review runs;
- local test, gate and simulator runs, which use no API tokens.

Pricing: the Claude Opus 5.5 rates recorded in WHR-296-2026-10-23 (USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output), not re-checked today. This is an API-equivalent comparison under a Claude subscription, not a bill, and token totals do not measure quality or productivity.

## WHR-316-SWITCH-2026-11-14: Claude Code label photo Settings switch for internal TestFlight (#316)

The coordinating session (`claude-opus-5-5`, session `af79238e-bf1c-4e94-955a-e13124c352b8`) did the following in this window:
- wrote spec section 17.22 (the switch, its blockers and the internal-only release rule) and the matching privacy and egress entry;
- built the Settings › Food search switch, the Release route resolution and the turned-off blocker, with tests;
- ran an architecture gate (seven changes made), an invariant review (three low findings: two fixed, one accepted), a keyless route check and the full gates;
- recorded the owner's waiver of the iPhone run for internal builds.

The window also holds interleaved backlog work from the same session: issue triage updates, the #467 and #422 decisions and the #487 review checks. They could not be separated by time, so the figure overstates this phase. Subagents are included. The window runs from `2026-11-14T11:27:08Z`, the owner's yes to prepare #316, to the measurement run.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| #316 switch spec, code, reviews and gates, with interleaved backlog work and subagents | 25,816,979 (24,955,158) | 861,481 | 89,452 | 25,906,431 | $11.42 |

Method: `phase_usage.py --format claude --since 2026-11-14T11:27:08Z --include-subagents` on the session transcript. Exact USD 11.4160376. The cache-write tokens are part of the input figure, and 752,414 of them are 5-minute writes. The total is input plus output.

Excluded:
- the Qodo review runs;
- local test, gate and simulator runs, which use no API tokens;
- this ledger edit, the commit, the push and the PR after the measurement.

Pricing: the Claude Opus 5.5 rates recorded in WHR-296-2026-10-23 (USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output), not re-checked today. This is an API-equivalent comparison under a Claude subscription, not a bill, and not evidence of productivity or quality.

## WHR-493-KEYCHAIN-RECHECK-2026-11-15: Claude Code OpenRouter key recheck after unlock (#493)

One implementation subagent (`claude-opus-5-5`, transcript `agent-a0b6d31b89f07ce09` under session `af79238e-bf1c-4e94-955a-e13124c352b8`) did the following:
- told a failed Keychain read apart from "no key", and read the key again on unlock and on return to the foreground, without validating it or sending anything;
- made Add food and the Settings row follow the key state, with view-model, composition and Settings tests;
- ran the full gates and a local Qodo review (one finding, fixed).

The whole subagent transcript is measured, from `2026-11-15T12:21:55Z` to its hand-back. The coordinating session's briefing and checks are excluded.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| #493 Keychain recheck, implementation subagent | 14,400,861 (14,188,170) | 212,501 | 49,156 | 14,450,017 | $4.88 |

Method: `phase_usage.py --format claude` on the subagent transcript. Exact USD 4.884019. The cache-write tokens are part of the input figure, and all of them are 5-minute writes. The total is input plus output.

Excluded:
- the coordinating session's turns;
- the Qodo review run;
- local test and gate runs, which use no API tokens;
- this ledger edit.

Pricing: the Claude Opus 5.5 rates recorded in WHR-296-2026-10-23 (USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output), not re-checked today. This is an API-equivalent comparison under a Claude subscription, not a bill, and not evidence of productivity or quality.

## WHR-467-COCOA-CLAUSE-2026-11-15: Claude Code cocoa trailing clause rule (#467)

One implementation subagent (`claude-opus-5-5`, transcript `agent-a4124792db9c4ee01` under session `af79238e-bf1c-4e94-955a-e13124c352b8`) did the following:
- moved the cocoa policy to v4: no estimate when the trailing comma clause names an inclusion, decimal percentages written into rule 1.1, and saved layered entries still open;
- amended `docs/cocoa-exact-match-v1.md` and `docs/off-label-estimate-v1.md`, with tests;
- ran the full gates and a local Qodo review (one informational finding, fixed).

The whole subagent transcript is measured, from `2026-11-15T12:21:53Z` to its hand-back. The coordinating session's briefing and checks are excluded.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| #467 cocoa clause rule, implementation subagent | 9,944,081 (9,759,973) | 183,972 | 36,685 | 9,980,766 | $3.61 |

Method: `phase_usage.py --format claude` on the subagent transcript. Exact USD 3.6060986. The cache-write tokens are part of the input figure, and all of them are 5-minute writes. The total is input plus output.

Excluded:
- the coordinating session's turns;
- the Qodo review run;
- local test and gate runs, which use no API tokens;
- this ledger edit.

Pricing: the Claude Opus 5.5 rates recorded in WHR-296-2026-10-23 (USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output), not re-checked today. This is an API-equivalent comparison under a Claude subscription, not a bill, and not evidence of productivity or quality.

## WHR-424-ESTIMATES-V2-PROPOSAL-2026-11-15: Claude Code estimates on catalogue v2, proposal (#424)

The session (`claude-fable-5-2`, session `da6b123c-cf92-4d58-9bb7-540385b44d83`) did the following:
- read the import v1 and v2, estimates v1, R2 builder and egress contracts;
- measured the owner's private catalogue (counts only) and drafted private review sheets, outside the repository;
- wrote `docs/personal-food-catalogue-estimates-v2-proposal.md` with its architecture gate and owner decisions P1 to P5. No code.

The whole session is measured, from `2026-11-15T21:22:16Z` to `2026-11-15T21:30:58Z` (transcript timestamps), so the private catalogue work is inside the boundary. One web research subagent was still running at the cut-off; its tokens up to then are included and the rest are unmeasured.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| #424 estimates v2 proposal, whole session with subagent | 3,572,261 (3,318,227) | 253,988 | 55,489 | 3,627,750 | $3.66 |
| #424 estimates v2 proposal, revision after the blind review (16 November) | 1,785,413 (1,668,591) | 116,796 | 19,060 | 1,804,473 | $1.65 |
| #424 estimates v2 proposal, two gate rounds with four subagents and two further revisions (16 November) | 6,483,682 (5,794,097) | 689,455 | 154,541 | 6,638,223 | $8.36 |
| #424 estimates v2 proposal, P6 decided and section 5 reduced to leave out only (16 November) | 1,945,079 (1,868,325) | 76,734 | 8,978 | 1,954,057 | $1.17 |
| #424 estimates v2 proposal, P1, P2, P3 and P5 decided, re-admission rule written (16 November) | 1,956,050 (1,938,656) | 17,358 | 12,345 | 1,968,395 | $0.77 |
| #424 estimates v2 proposal, fourth gates with two subagents and the revision (16 November) | 3,042,426 (2,844,893) | 197,463 | 53,326 | 3,095,752 | $2.72 |
| #424 estimates v2 proposal, close matches admitted and the quality tier added (16 November) | 3,493,335 (3,470,183) | 23,100 | 21,637 | 3,514,972 | $1.31 |
| #424 estimates v2 proposal, fifth gates with two subagents and the revision (16 November) | 3,180,268 (2,984,156) | 196,058 | 44,870 | 3,225,138 | $2.56 |
| #424 estimates v2 proposal, sixth gates with two subagents and the revision, with private classifier work in the window (16 November) | 18,250,039 (17,967,842) | 282,007 | 91,330 | 18,341,369 | $7.09 |
| #424 estimates v2 proposal, egress record and seventh gates with two subagents and the revision (16 November) | 5,989,901 (5,779,117) | 210,712 | 47,321 | 6,037,222 | $3.23 |
| #424 estimates v2 contract, egress record completed, owner acceptance and amendment notes (16 November) | 3,677,088 (3,664,829) | 12,235 | 10,902 | 3,687,990 | $1.05 |

Method: `phase_usage.py --format claude --since 2026-11-15T00:00:00Z --until 2026-11-15T21:30:58Z --include-subagents` on the session transcript. Exact USD 3.6627944. The cache-write tokens are part of the input figure; 47,573 of them are 5-minute writes. The total is input plus output.

Revision row: the same session, window `2026-11-16T11:53:30Z` to `2026-11-16T12:10:09Z`, same script and rates, exact USD 1.6493902, all cache writes 1-hour. It covers checking the review's findings against the code, the revision and two local Qodo passes' handling. The reviewing agent's own session, the Qodo runs and the turns after the window are unmeasured.

Gate rounds row: the same session with its four review subagents, window `2026-11-16T12:10:09Z` to `2026-11-16T16:46:11Z`, same script and rates, exact USD 8.3614934; 468,102 of the cache writes are 5-minute writes. It continues from the revision row with no gap, so it also holds that row's push and handover. The document now has decisions P1 to P6. Qodo runs and the turns after the window are unmeasured.

P6 row: the same session, window `2026-11-16T16:46:11Z` to `2026-11-16T18:29:03Z`, same script and rates, exact USD 1.167177, all cache writes 1-hour, no subagent. It continues from the gate rounds row with no gap, so it also holds that row's push and handover, and it covers the owner's P6 decision and the edit that removed the typed label value. The commit, push and handover after the window are unmeasured.

Decisions row: the same session, window `2026-11-16T18:29:03Z` to `2026-11-16T19:00:09Z`, same script and rates, exact USD 0.7736392, all cache writes 1-hour, no subagent. It continues from the P6 row with no gap, so it also holds that row's commit, push and handover, and it covers recording the owner's decisions P1, P2, P3 and P5 and writing the row-by-row re-admission rule. All six decisions are now recorded. The commit, push and handover after the window are unmeasured.

Fourth gates row: the same session with its two review subagents, window `2026-11-16T19:00:09Z` to `2026-11-16T19:12:10Z`, same script and rates, exact USD 2.7150676; 166,805 of the cache writes are 5-minute writes. It continues from the decisions row with no gap, so it also holds that row's commit, push and handover. The Qodo run, and the commit, push and handover after the window, are unmeasured.

Close matches row: the same session, window `2026-11-16T19:12:10Z` to `2026-11-16T19:23:30Z`, same script and rates, exact USD 1.3117846, all cache writes 1-hour, no subagent. It continues from the fourth gates row with no gap, so it also holds that row's commit, push and handover, the owner's confirmation of the re-admission list, the as sold decision, and the rewrite that admits close matches and adds the quality tier (decisions P4 reopened and P7). The commit, push and handover after the window are unmeasured.

Fifth gates row: the same session with its two review subagents, window `2026-11-16T19:23:30Z` to `2026-11-16T19:35:31Z`, same script and rates, exact USD 2.5557522; 169,053 of the cache writes are 5-minute writes. It continues from the close matches row with no gap, so it also holds that row's commit, push and handover, and reading public classifier documentation and drafting a private trial payload outside the repository. The Qodo run, and the commit, push and handover after the window, are unmeasured.

Sixth gates row: the same session with its two review subagents, window `2026-11-16T19:35:31Z` to `2026-11-16T21:15:56Z`, same script and rates, exact USD 7.0934424; 194,514 of the cache writes are 5-minute writes. It continues from the fifth gates row with no gap. Most of this window is not proposal work: it also holds that row's commit, push and handover and about an hour and a half of private catalogue work outside the repository (a classifier trial and two classifier passes, with their preparation and merging), which cannot be separated by time alone. The classifier's own requests and the Qodo run are unmeasured, as are the commit, push and handover after the window.

Seventh gates row: the same session with its two review subagents, window `2026-11-16T21:15:56Z` to `2026-11-16T21:47:43Z`, same script and rates, exact USD 3.2349014; 184,442 of the cache writes are 5-minute writes. It continues from the sixth gates row with no gap, so it also holds that row's commit, push and handover, and the two commits that added the egress policy paragraph. The Qodo run, and the commit, push and handover after the window, are unmeasured.

Acceptance row: the same session, window `2026-11-16T21:47:43Z` to `2026-11-16T21:52:07Z`, same script and rates, exact USD 1.0489818, all cache writes 1-hour, no subagent. It continues from the seventh gates row with no gap, so it also holds that row's commit, push and handover, the completed egress record, the owner's acceptance and the amendment notes in three contracts. The commit, push and handover after the window are unmeasured. The rows of this section add up to the measured part of the phase; they are a comparison at recorded rates, not a bill and not evidence of quality or productivity.

Excluded:
- the session's turns after the cut-off (local Qodo review, commit, pull request, handover);
- the subagent's turns after the cut-off;
- the Qodo review run;
- this ledger edit.

Pricing: this session ran on `claude-fable-5-2`, for which this ledger records no rate. It is priced at the Claude Opus 5.5 rates recorded in WHR-296-2026-10-23 (USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output), not re-checked today, so the figure is a comparison only. This is an API-equivalent comparison under a Claude subscription, not a bill, and not evidence of productivity or quality.

## WHR-500-LOOKUP-RETRY-2026-11-16: Claude Code web lookup selection failure and retries (#500)

One implementation subagent (`claude-opus-5-5`, transcript `agent-a3422508c334646b3` under session `af79238e-bf1c-4e94-955a-e13124c352b8`) did the following:
- recorded why the web lookup applicability check failed, with plain copy and Look up again, and named the failure in Developer tools;
- added bounded, identical-bytes retries of transient web lookup model-call failures (3 attempts, 120 s per call), with the contract, egress, privacy policy and key screen amendments the owner approved on 16 November 2026;
- told duplicate candidate names apart and collapsed whitespace in lead titles;
- ran the full gates, the CI search and query evaluations, and a local Qodo review (two findings, fixed).

The whole subagent transcript is measured, from `2026-11-16T19:06:40Z` to its hand-back. The coordinating session's briefing, checks and approval edits are excluded.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| #500 web lookup retry, implementation subagent | 26,530,556 (26,255,140) | 275,158 | 91,050 | 26,621,606 | $8.45 |

Method: `phase_usage.py --format claude` on the subagent transcript. Exact USD 8.44885. The cache-write tokens are part of the input figure, and all of them are 5-minute writes. The total is input plus output.

Excluded:
- the coordinating session's turns;
- the Qodo review runs;
- local test and gate runs, which use no API tokens;
- this ledger edit.

Pricing: the Claude Opus 5.5 rates recorded in WHR-296-2026-10-23 (USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output), not re-checked today. This is an API-equivalent comparison under a Claude subscription, not a bill, and not evidence of productivity or quality.

## WHR-424-ASSISTANT-ESTIMATES-PROPOSAL-2026-11-16: Claude Code assistant-pasted estimates, proposal (#424)

The session (`claude-fable-5-2`, session `d0504ad2-ae29-4c47-92ae-906da8e3fb07`), started by another session, did the following:
- read `AGENTS.md`, estimates v2, estimates v1, the egress list and daily export v2 in full, and the Confirm save path and the pasted-label AI text contract in part;
- wrote `docs/assistant-pasted-estimates-v1-proposal.md` with its architecture gate and owner decisions A1 to A7, and the index line. No code;
- ran one local Qodo pass and folded in its four findings.

The window is `2026-11-16T22:01:11Z` (recorded when PR #499 was confirmed merged and the branch was cut) to `2026-11-16T22:12:09Z`. No subagent was used.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| #424 assistant-pasted estimates proposal, reading, drafting and one Qodo pass folded in | 2,678,206 (2,526,308) | 151,864 | 44,954 | 2,723,160 | $2.62 |
| #424 assistant-pasted estimates proposal, blind gate and invariant reviews with two subagents and the revision | 2,833,249 (2,546,766) | 286,433 | 71,122 | 2,904,371 | $3.42 |

Method: `phase_usage.py --format claude --since 2026-11-16T22:01:11Z --until 2026-11-16T22:12:09Z --include-subagents` on the session transcript. Exact USD 2.6193896. The cache-write tokens are part of the input figure, and all of them are 1-hour writes. The total is input plus output.

Reviews row: the same session with its two review subagents, window `2026-11-16T22:16:26Z` to `2026-11-16T22:23:26Z`, same script and rates, exact USD 3.4191362; 268,107 of the cache writes are 5-minute writes. It covers launching the reviews, checking their findings against the code and the revision. The turns between the two windows (the first commit, push, pull request and handover) and after the second (this edit, commit, push and handover) are unmeasured.

Excluded:
- the session's turns before the window (two checks that found PR #499 still open);
- the Qodo review run itself;
- the turns after the cut-off (this ledger edit, commit, push, pull request and handover).

## WHR-312-PR2-2026-11-16: Claude Code food daily export v2, readers accept schema 2 (#312)

One session (`claude-fable-5-2`, `32ff8170-52ac-43c9-801e-2e408752f002`) with its two review subagents (`architecture-gate`, `invariant-reviewer`) did the following:
- read the v2 contract, the export code and the frozen v1 goldens, and wrote the PR 2 architecture gate;
- added the `amount_method` DTO, the optional schema-2 fields, the pure per-version shape rule and the Drive policy switch, with no writer change;
- hand-built four synthetic schema-2 fixtures from the frozen v1 goldens;
- added contract tests 7, 8, 11 and 12, ran the gates and folded in both reviews.

The window is `2026-11-16T22:12:41Z` to `2026-11-16T22:42:49Z`, from the task brief to the first commit.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| #312 PR 2 readers, gate to first commit | 12,130,487 (11,746,110) | 384,229 | 96,811 | 12,227,298 | $6.75 |

Method: `phase_usage.py --format claude --since 2026-11-16T22:12:41Z --include-subagents` on the session transcript. Exact USD 6.746042. The cache-write tokens are part of the input figure, and 204,608 of them are 5-minute writes. The total is input plus output.

Excluded:
- the session's turns after the window (this ledger edit, the pull request, the handover and any later fix);
- the Qodo review run;
- local test and gate runs, which use no API tokens.

Pricing: this session ran on `claude-fable-5-2`, for which this ledger records no rate. It is priced at the Claude Opus 5.5 rates recorded in WHR-296-2026-10-23 (USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output), not re-checked today, so the figure is a comparison only. This is an API-equivalent comparison under a Claude subscription, not a bill, and not evidence of productivity or quality.

## WHR-312-PR3-2026-11-16: Claude Code food daily export v2, the writer emits schema 2 (#312)

One session (`claude-fable-5-2`, `32ff8170-52ac-43c9-801e-2e408752f002`, the same session as WHR-312-PR2-2026-11-16) with its two review subagents (`architecture-gate`, `invariant-reviewer`) did the following:
- wrote the PR 3 architecture gate and folded in its review before production code;
- added the builder's `amount_method` derivation, the notes sentence, the missing-conversion block and the builder's own shape check, and moved the writer to schema 2;
- showed that the builder reproduces PR 2's four hand-built fixtures byte for byte without re-recording, and generated two more goldens;
- added contract tests 1 to 6, 9 and 10, reworked the tests that assumed a schema-1 writer, updated the contracts, the egress links, the docs index and the release notes, ran the gates and folded in the blind review.

The window is `2026-11-16T23:26:28Z` to `2026-11-17T00:00:42Z`, from the PR 3 brief to the first commit. It does not overlap the PR 2 row; the session's turns between the two windows (the PR 2 pull request, its decisions and its merge) are in neither.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| #312 PR 3 writer, gate to first commit | 21,438,164 (21,053,200) | 384,820 | 114,015 | 21,552,179 | $8.80 |

Method: `phase_usage.py --format claude --since 2026-11-16T23:26:28Z --include-subagents` on the session transcript. Exact USD 8.803624. The cache-write tokens are part of the input figure, and 255,484 of them are 5-minute writes. The total is input plus output.

Excluded:
- the session's turns after the window (this ledger edit, the pull request, the handover and any later fix);
- the Qodo review run;
- local test and gate runs, which use no API tokens.

Pricing: this session ran on `claude-fable-5-2`, for which this ledger records no rate. It is priced at the Claude Opus 5.5 rates recorded in WHR-296-2026-10-23 (USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output), not re-checked today, so the figure is a comparison only. This is an API-equivalent comparison under a Claude subscription, not a bill, and not evidence of productivity or quality.

## WHR-BUILD37-RELEASE-2026-11-17: Claude Code TestFlight 0.3.0 (37) delivery

The session (`claude-fable-5-2`, session `da6b123c-cf92-4d58-9bb7-540385b44d83`) verified and merged PR 506 under the owner's overnight authorisation, archived `main` at `34a29d1`, exported and uploaded build 37, set What to Test, added the build to Internal Testing and wrote [the build 37 record](docs/releases/internal-testflight-0.3.0-build37.md).

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Build 37 delivery, merge to release record | 11,730,589 (11,703,122) | 27,425 | 17,759 | 11,748,348 | $2.92 |

Method: `phase_usage.py --format claude --since 2026-11-17T00:40:00Z --until 2026-11-17T00:55:08Z --include-subagents` on the session transcript. Exact USD 2.9153724. The cache-write tokens are part of the input figure, all 1-hour writes; no subagent ran in the window. The total is input plus output.

Excluded:
- the session's earlier work that night on a private catalogue, and the turns after the window (this ledger edit, the pull request and the handover);
- the PR 506 session, which has its own row;
- the Qodo review run, and the archive, export and upload, which use no API tokens.

Pricing: as in the row above, `claude-fable-5-2` is priced at the Claude Opus 5.5 rates recorded in WHR-296-2026-10-23. It is an API-equivalent comparison, not a bill, and says nothing about quality or productivity.

## WHR-508-PROPOSAL-2026-11-17: Claude Code Web lookup part-read pages, proposal (#508)

The session (`claude-fable-5-2`, session `da6b123c-cf92-4d58-9bb7-540385b44d83`) diagnosed a device report that Web lookup refuses an ordinary product page, designed a bounded selection, measured seven public pages offline with a scratch copy of the projector, and wrote [the part-read pages proposal](docs/web-lookup-part-read-pages-v1-proposal.md). Documentation only. The owner accepted the proposal on 17 November 2026; nothing is implemented.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Part-read pages, design to proposal | 11,228,135 (10,930,914) | 297,119 | 108,072 | 11,336,207 | $6.12 |
| Owner decisions W1 to W9, wider measurement, revised proposal | 12,251,853 (12,069,495) | 182,264 | 80,627 | 12,332,480 | $5.10 |
| Owner answers O1 to O3, narrowed offer rule | 4,347,713 (4,169,778) | 177,899 | 18,835 | 4,366,548 | $2.63 |
| Acceptance, independent review, merge, answer O4 | 4,269,795 (4,069,699) | 200,024 | 34,794 | 4,304,589 | $2.88 |
| Subtotal | 32,097,496 (31,239,886) | 857,306 | 242,328 | 32,339,824 | $16.73 |

Method: `phase_usage.py --format claude --since 2026-11-17T08:33:45Z --until 2026-11-17T09:06:55Z --include-subagents` on the session transcript. Exact USD 6.1207798. The cache-write tokens are part of the input figure: 201,401 are 5-minute writes and 95,718 are 1-hour writes. The window includes two blind review subagents. The total is input plus output.

Second row: the same command with `--since 2026-11-17T09:06:55Z --until 2026-11-17T11:16:08Z`. Exact USD 5.095695. Of its cache-write tokens, 129,744 are 5-minute writes and 52,520 are 1-hour writes. The window includes one blind review subagent, and the commit, pull request and handover turns of the first row. The subtotal is the sum of the four rows (exact USD 16.7334532).

Third row: the same command with `--since 2026-11-17T11:16:08Z --until 2026-11-17T15:04:53Z`. Exact USD 2.6339916. All of its cache-write tokens are 1-hour writes. The window includes the second ledger edit, commit, push and pull request update of the second row, the owner's answers and the edit that records them; it has no subagent.

Fourth row: the same command with `--since 2026-11-17T15:04:53Z --until 2026-11-17T17:07:56Z`. Exact USD 2.8829868. Of its cache-write tokens, 75,771 are 5-minute writes and 124,253 are 1-hour writes. The window includes the third ledger edit and its commit, the acceptance edits, one blind invariant-review subagent, the merge of the accepted text and the edit that records answer O4, which went in a separate pull request.

Included although not part of this phase: one short answer about a private catalogue given inside the window.

Excluded:
- the diagnosis turn before the window, and the session's earlier work that day on a private catalogue and on the build 37 record;
- the turns after the fourth window (the fourth ledger edit, commit, push and pull request);
- the four local Qodo review runs, and the scratch build, page downloads and offline projection, which use no API tokens.

Pricing: as in the rows above, `claude-fable-5-2` is priced at the Claude Opus 5.5 rates recorded in WHR-296-2026-10-23 (USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output), not re-checked today. It is an API-equivalent comparison under a Claude subscription, not a bill, and says nothing about quality or productivity.

## WHR-508-PHASE1-2026-11-17: Claude Code Web lookup larger pages, phase 1 (#508)

The session (`claude-opus-5-5`, session `53477cde-964b-4887-b49c-4409aa61450e`) implemented phase 1 of [the part-read pages contract](docs/web-lookup-part-read-pages-v1-proposal.md): the larger page bounds and the stored format and admission of manifest v3, under [its gate](docs/web-lookup-larger-pages-phase1-gate.md), delivered as one pull request.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Larger pages phase 1, pickup to gates | 31,437,710 (30,897,034) | 540,314 | 159,203 | 31,596,913 | $12.92 |

Method: `phase_usage.py --format claude --since 2026-11-17T18:20:31Z --until 2026-11-17T19:40:52Z --include-subagents` on the session transcript. Exact USD 12.9155148. The cache-write tokens are part of the input figure: 257,304 are 5-minute writes and 283,010 are 1-hour writes. The boundary is the session's first message, so the window holds the whole phase from pickup: reading the issue and contract, the gate, one blind architecture-gate subagent, two owner questions, the implementation and tests, the validation gates and one blind invariant-review subagent. The total is input plus output.

Excluded: this ledger edit and everything after the window (the gate reruns, handover, and any commit, push or pull request). The validation gates and evaluation steps use no API tokens.

Pricing: the Claude Opus 5.5 rates recorded in WHR-296-2026-10-23 (USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output), not re-checked today. It is an API-equivalent comparison under a Claude subscription, not a bill, and says nothing about quality or productivity.

## WHR-312-BLOCK-LINE-2026-11-17: Claude Code food daily export v2, a block line for an amount the file cannot describe (#312)

One session (`claude-fable-5-2`, `32ff8170-52ac-43c9-801e-2e408752f002`, the same session as WHR-312-PR3-2026-11-16) with one review subagent (`invariant-reviewer`) did the following, as a follow-up to PR 506 after its merge:
- gave the builder one public error, `unsupportedAmount`, for a stored amount the closed `amount_method` table has no row for, and for a document its own shape check rejects;
- mapped it in the Drive export service to a new block case with its own line, in place of the general "could not be read" line;
- added a package test and an app test, updated the v2 contract's section 7 bullet and layer table, folded in the blind review and ran the gates.

The window is `2026-11-17T20:45:02Z` to `2026-11-17T21:17:50Z`, from the new worktree to the last gate.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| #312 block line, worktree to last gate | 3,356,666 (3,267,874) | 88,728 | 18,621 | 3,375,287 | $1.58 |

Method: `phase_usage.py --format claude --since 2026-11-17T20:45:02Z --until 2026-11-17T21:17:50Z --include-subagents` on the session transcript. Exact USD 1.5812868. The cache-write tokens are part of the input figure, and 51,596 of them are 5-minute writes. The total is input plus output.

Excluded:
- the session's turns before the window (the PR 506 report and the owner's decision to add the line) and after it (this ledger edit, the pull request and the handover);
- any hosted review run;
- local test and gate runs, which use no API tokens.

Pricing: as in WHR-312-PR3-2026-11-16, `claude-fable-5-2` is priced at the Claude Opus 5.5 rates recorded in WHR-296-2026-10-23 (USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output), not re-checked today, so the figure is a comparison only. This is an API-equivalent comparison under a Claude subscription, not a bill, and not evidence of productivity or quality.

## WHR-508-PHASE2-2026-11-18: Claude Code Web lookup panel choice, phase 2 (#508)

The session (`claude-opus-5-5`, session `53477cde-964b-4887-b49c-4409aa61450e`, the same one that delivered phase 1) implemented phase 2 of [the part-read pages contract](docs/web-lookup-part-read-pages-v1-proposal.md): panel choice, under [its gate](docs/web-lookup-panel-choice-phase2-gate.md), delivered as one pull request.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Panel choice phase 2, start to gates | 41,126,867 (40,753,512) | 373,113 | 124,045 | 41,250,912 | $12.88 |

Method: `phase_usage.py --format claude --since 2026-11-17T23:08:46Z --until 2026-11-18T00:45:52Z --include-subagents` on the session transcript. Exact USD 12.8778664. The cache-write tokens are part of the input figure: 246,536 are 5-minute writes and 126,577 are 1-hour writes. The boundary is the owner's go-ahead for phase 2; the window holds the worktree, the gate, one blind architecture-gate subagent, three owner questions, the implementation and tests, one blind invariant-review subagent and the validation gates. The cached input is high because the session already carried the whole phase 1 conversation; a fresh session would have read less context per turn. The total is input plus output.

Excluded: this ledger edit and everything after the window (handover, and any commit, push or pull request). The validation gates and evaluation steps use no API tokens.

Pricing: the Claude Opus 5.5 rates recorded in WHR-296-2026-10-23 (USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output), not re-checked today. It is an API-equivalent comparison under a Claude subscription, not a bill, and says nothing about quality or productivity.

## WHR-508-PHASE3-2026-11-18: Claude Code Web lookup part-read selection, phase 3 (#508)

The session (`claude-opus-5-5`, session `1bfef674-abf4-4d8f-843d-5ac7ea6da55a`, started from the session that coordinated phases 1 and 2) implemented phase 3 of [the part-read pages contract](docs/web-lookup-part-read-pages-v1-proposal.md): part-read selection and source order, under [its gate](docs/web-lookup-part-read-phase3-gate.md).

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Part-read selection phase 3, start to gates | 34,222,515 (33,379,682) | 842,485 | 168,420 | 34,390,935 | $16.02 |

Method: `phase_usage.py --format claude --since 2026-11-18T12:53:08Z --include-subagents` on the session transcript, run at `2026-11-18T16:26:30Z`. Exact USD 16.0207764. The cache-write tokens are part of the input figure: 254,944 are 5-minute writes and 587,541 are 1-hour writes. The boundary was captured at the start of the phase; the window holds the worktree, the gate, one blind architecture-gate subagent, one owner question (the egress wording), a pause while the disk was full, the implementation and tests, one blind invariant-review subagent and the validation gates. The total is input plus output.

Excluded: this ledger edit and everything after the window (the final suite re-run, the handover, and any commit, push or pull request). The validation gates and evaluation steps use no API tokens.

Pricing: the Claude Opus 5.5 rates recorded in WHR-296-2026-10-23 (USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output), not re-checked today. It is an API-equivalent comparison under a Claude subscription, not a bill, and says nothing about quality or productivity.

## WHR-508-TEST21-2026-11-18: Claude Code Web lookup test 21 live measurement (#508)

The session (`claude-opus-5-5`, session `3f60b5c9-ba83-4f94-b09c-34359ab95bf1`, started from the session that coordinated phases 1 to 3) ran contract test 21 of [the part-read pages contract](docs/web-lookup-part-read-pages-v1-proposal.md) after PR 519 merged, and wrote [the results](docs/web-lookup-part-read-test21-results.md). Documentation only; the harness stayed outside the repository.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Test 21 live measurement, start to results | 19,381,488 (19,092,644) | 288,596 | 75,462 | 19,456,950 | $7.64 |

Method: `phase_usage.py --format claude --since 2026-11-18T20:20:32Z --include-subagents` on the session transcript, run at `2026-11-18T21:52:37Z`, where the start is the session's first message. Exact USD 7.6375288. The cache-write tokens are part of the input figure and are all 1-hour writes. The total is input plus output. The window holds reading the contract and gates, choosing fresh pages, the scratch harness, the wait for PR 519, the live runs, the timing test and the results document; no subagents ran.

Excluded: this ledger edit and everything after the window (the self-check, the handover, and any commit, push or pull request). The OpenRouter calls of the measurement itself (USD 0.854 as reported by OpenRouter, on the owner's key) are a separate provider cost, not part of this figure.

Pricing: the Claude Opus 5.5 rates recorded in WHR-296-2026-10-23 (USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output), not re-checked today. It is an API-equivalent comparison under a Claude subscription, not a bill, and says nothing about quality or productivity.

## WHR-511-2026-11-17: Claude Code Personal food database labelled estimates on catalogue v2, implementation (#511)

The session (`claude-fable-5-2`, session `1af49c68-648f-479f-928a-ec44cfdcace9`) implemented the accepted contract [estimates on catalogue v2](docs/personal-food-catalogue-estimates-v2-proposal.md) in one phase under its [phase gate](docs/personal-food-catalogue-estimates-v2-phase.md): the catalogue skill's checker and writer, the app's codec, importer checks, provenance kind and food contract 10, Confirm with leave-out and withholding, re-resolution, daily export schema 3, and their tests and synthetic fixtures. Not merged; no private catalogue was read or written.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Estimates v2, gate to reviewed implementation | 170,173,668 (167,997,900) | 2,174,716 | 613,252 | 170,786,920 | $59.15 |

Method: `phase_usage.py --format claude --since 2026-11-17T19:54:09Z --until 2026-11-17T22:37:04Z --include-subagents` on the session transcript, where the start is the session's first message. Exact USD 59.149689. The cache-write tokens are part of the input figure: 1,372,289 are 5-minute writes and 802,427 are 1-hour writes. The total is input plus output. The window includes seven subagents: one read-only site map, two blind architecture-gate reviews, the skill writer, one simulator journey, one blind invariant review and their hand-backs.

Excluded:
- the turns after the window: the fixes from the simulator journey, the last re-run of the gates, this ledger edit and the handover;
- the three local Qodo review runs, and the builds, test runs and simulator, which use no API tokens.

Pricing: as in the rows above, `claude-fable-5-2` is priced at the Claude Opus 5.5 rates recorded in WHR-296-2026-10-23 (USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output), not re-checked today. It is an API-equivalent comparison under a Claude subscription, not a bill, and says nothing about quality or productivity.

## WHR-424-OFF-ESTIMATES-PROPOSAL-2026-11-18: Claude Code estimates read from Open Food Facts label photos, proposal (#424)

The session (`da6b123c-cf92-4d58-9bb7-540385b44d83`, the same session as WHR-508-PROPOSAL-2026-11-17, running `claude-opus-5-5` for this window) did the following after the owner asked for Open Food Facts to be used for estimates and for fibre always to be provided:
- checked the estimates v2 implementation (PR 514) and the accepted contracts for the Open Food Facts rule;
- wrote [the label photo estimates proposal](docs/personal-food-catalogue-off-estimates-v1-proposal.md) and folded in two blind review rounds (`architecture-gate` role);
- recorded the owner's decisions F1 to F7 and the acceptance, and added dated amendment notes to estimates v1, estimates v2 and the E3 disposition.

Documentation only; nothing is implemented. The window is `2026-11-18T00:53:41Z` to `2026-11-18T01:29:58Z`, from the owner's request to this ledger edit.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Label photo estimates, request to acceptance | 11,979,112 (11,772,085) | 206,845 | 70,151 | 12,049,263 | $5.03 |

Method: `phase_usage.py --format claude --since 2026-11-18T00:53:41Z --include-subagents` on the session transcript, run at `2026-11-18T01:29:58Z`. Exact USD 5.032933. The cache-write tokens are part of the input figure: 126,664 are 5-minute writes and 80,181 are 1-hour writes. The window includes the two blind review subagents. The total is input plus output.

Excluded:
- the session's turns before the window (the read-only review of the owner's 18 November approvals) and after it (the commit, the invariant review of the diff, the pull request and the handover);
- any hosted review run.

Pricing: `claude-opus-5-5` at the Claude Opus 5.5 rates recorded in WHR-296-2026-10-23 (USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output), not re-checked today, so the figure is a comparison only. This is an API-equivalent comparison under a Claude subscription, not a bill, and not evidence of productivity or quality.

## WHR-518-2026-11-18: Claude Code label photo estimates, implementation (#518)

The session (`da6b123c-cf92-4d58-9bb7-540385b44d83`, running `claude-opus-5-5`) implemented the accepted contract [label photo estimates v1](docs/personal-food-catalogue-off-estimates-v1-proposal.md) through its [phase gate](docs/personal-food-catalogue-off-estimates-v1-phase.md):
- opened the issue and wrote the gate, then folded in two blind gate reviews (`architecture-gate`, `invariant-reviewer`);
- built the skill side (estimates v3 rules, input v2, refusal matching, v3 output) and the app side (per-version token lists, the v3 codec, food contract 11, store migration 11, daily food export schema 5, the details text), with the shared v3 fixtures and tests;
- folded in an `invariant-reviewer` review of the implementation, and ran the gates.

The window is `2026-11-18T18:44:43Z` to `2026-11-18T20:20:17Z`, from the owner's request to this ledger edit. It also includes two short side requests: a status check and archiving three finished sessions.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Label photo estimates, request to gates | 94,524,954 (93,990,395) | 534,099 | 166,707 | 94,691,661 | $25.62 |

Method: `phase_usage.py --format claude --since 2026-11-18T18:44:43Z --until 2026-11-18T20:20:17Z --include-subagents` on the session transcript. Exact USD 25.623794. The cache-write tokens are part of the input figure: 261,019 are 5-minute writes and 273,080 are 1-hour writes. The window includes three review subagents. The total is input plus output.

Excluded:
- the turns after the window (this ledger edit, the pull request and the handover);
- the builds, test runs and simulator, which use no API tokens.

## WHR-BUILD38-RELEASE-2026-11-18: Claude Code TestFlight 0.3.0 (38) delivery

The session (`da6b123c-cf92-4d58-9bb7-540385b44d83`, running `claude-opus-5-5` for this window) archived `main` at `74c1fa4` (PR514, labelled estimates) at the owner's request, exported it for internal testing only, uploaded build 38 on the owner's explicit yes, set What to Test, added the build to Internal Testing and wrote [the build 38 record](docs/releases/internal-testflight-0.3.0-build38.md).

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Build 38 delivery, request to release record | 11,968,446 (11,588,757) | 379,619 | 16,088 | 11,984,534 | $5.68 |

Method: `phase_usage.py --format claude --since 2026-11-18T18:23:07Z --until 2026-11-18T18:39:42Z --include-subagents` on the session transcript. Exact USD 5.6767434. The cache-write tokens are part of the input figure, all 1-hour writes; no subagent ran in the window. The total is input plus output.

Excluded:
- the session's earlier work that day (the label photo contract, the PR514 merge and the private catalogue rebuild), and the turns after the window (this ledger edit, the pull request and the handover);
- the archive, export, upload and App Store Connect calls, which use no API tokens.

Pricing: `claude-opus-5-5` at the Claude Opus 5.5 rates recorded in WHR-296-2026-10-23 (USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output), not re-checked today, so the figure is a comparison only. This is an API-equivalent comparison under a Claude subscription, not a bill, and not evidence of productivity or quality.

## WHR-COFID-UNIT-2026-11-18: Claude Code estimates writer reads CoFID units as the app does

The session (`da6b123c-cf92-4d58-9bb7-540385b44d83`, `claude-opus-5-5`) found, while validating the owner's private catalogue with the app's own importer, that the estimates writer wrote CoFID water (held in g, canonical mL) as an estimate the app refuses (`value-unquantified`), failing the whole file. The fix makes the writer read a CoFID value in another unit as unknown, as the app's adapter does, with two tests. Reviewed by a blind `invariant-reviewer` (pass with notes, applied); the configured local Codex model was not available for a ChatGPT login.

Unmeasured: no boundary was captured for this fix separately from the private catalogue work it was found in, so no token figure is recorded rather than an estimate.

## WHR-BUILD39-RELEASE-2026-11-19: Claude Code TestFlight 0.3.0 (39) delivery

The session (`da6b123c-cf92-4d58-9bb7-540385b44d83`, `claude-opus-5-5`) waited for PR521 and PR522 to merge, checked that `main` at `7175693` holds every #508 merge, PR520 and PR522, archived it, exported it for internal testing only, uploaded build 39 under the owner's yes to all TestFlight preparation for this build, set What to Test, added the build to Internal Testing and wrote [the build 39 record](docs/releases/internal-testflight-0.3.0-build39.md).

Unmeasured: no boundary was captured at the start of this delivery, separately from the private catalogue rebuild done in the same window, so no token figure is recorded rather than an estimate.

## WHR-524-2026-11-19: Claude Code gap estimates amendments G1 to G3

The session (`798fe8c6-41ec-426c-ba38-2bfe4f678123`, `claude-opus-5-5`) wrote the gap estimates amendments (#524) after the owner's decisions of 18 and 19 November 2026: generic dish records for composite dishes at `low` with a codec ceiling, per 100 ml estimates from per 100 ml records or a quantified zero with `estimate-basis` moved from the codec to the importer, owner basis decisions in the skill's export, and label photo re-admission over an `open_food_facts` refusal row. A blind `architecture-gate` review returned concerns, which the document and code address; a blind `invariant-reviewer` pass runs at the PR head.

Unmeasured: no boundary was captured at the start of this phase, separately from the private catalogue gap work done in the same session, so no token figure is recorded rather than an estimate.

## WHR-526-2026-11-19: Claude Code own merge amendment G4

The session (`798fe8c6-41ec-426c-ba38-2bfe4f678123`, `claude-opus-5-5`) wrote the own merge amendment (#526) after the owner's decision of 19 November 2026: `estimate-own-merge` moves from the codec to the importer and is raised only when the app would merge the record; otherwise an estimate from the entry's own merge record is judged as an own same-food record at most `medium`, and the candidate builder never lets an estimate from a merged record fill a key. A blind `architecture-gate` review returned concerns, which the document and code address; a blind `invariant-reviewer` pass runs at the PR head.

Unmeasured: no boundary was captured at the start of this phase, separately from the private catalogue rebuild done in the same session, so no token figure is recorded rather than an estimate.

## WHR-528-2026-11-19: Claude Code composite web amendment G5

The session (`798fe8c6-41ec-426c-ba38-2bfe4f678123`, `claude-opus-5-5`) wrote the composite web amendment (#528) after the owner's decision of 19 November 2026: a generic web page for the same kind of dish may fill a packaged composite entry on G1's terms (`low`, similar food, the fixed sentence), a manufacturer page about another product never does, and the codec caps a similar-food web page value on a composite entry at `low`. A blind `architecture-gate` review blocked the first plan (a cap on every aggregator method would have changed the golden file and 15 accept fixtures); the cap was scoped to `carried_from_similar_food` and the other findings addressed. A blind `invariant-reviewer` pass runs at the PR head.

## WHR-530-2026-11-19: Claude Code MyFoodData as a named catalogue source

The session (`798fe8c6-41ec-426c-ba38-2bfe4f678123`, `claude-opus-5-5`) added MyFoodData (`tools.myfooddata.com`, a viewer of USDA FoodData Central records) as a named aggregator source in the personal food catalogue skill, at the owner's request of 19 November 2026, and recorded in the privacy and egress policy that its pages are read in the agent's built-in browser because the site refuses the web-fetch tool. Documentation only; a blind `invariant-reviewer` pass runs at the PR head.

Unmeasured: no boundary was captured at the start of this phase, separately from the private catalogue work done in the same session, so no token figure is recorded rather than an estimate.

## WHR-merge-rule-2026-11-19: Claude Code merge rule after the Qodo trial

The session (`d0fc3a48-a687-41a1-8f22-15d1b5ec0935`, `claude-fable-5-2`) amended the Delivery merge rule in `AGENTS.md` at the owner's request of 19 November 2026, after the Qodo trial ended on 18 November 2026: the wait for a Qodo review at the new head is replaced by a blind `invariant-reviewer` pass over the PR's own changes, and the authorised merge now enables auto-merge instead of waiting on CI by hand, turning it off before any later push because the head is checked only when it is enabled. A blind `invariant-reviewer` pass at the first PR head (`88e55bc`) returned two wording findings, both folded in. Documentation only; there is no issue for this change, so the heading carries no issue number.

Unmeasured: no boundary was captured at the start of this change, separately from the usage-report follow-ups done in the same session, so no token figure is recorded rather than an estimate.

## WHR-532-2026-11-19: Claude Code amendments G7 and G8

The session (`798fe8c6-41ec-426c-ba38-2bfe4f678123`, `claude-opus-5-5`) wrote amendments G7 (another brand's label may fill a composite dish at `low` with the fixed sentence) and G8 (a closed list of composition-table record addresses may carry their query string) after the owner's decisions of 19 November 2026, with G6 (density) deferred by the owner after a blind `architecture-gate` review returned concerns about its stored-record and provenance changes. A blind `invariant-reviewer` pass runs at the PR head.

Unmeasured: no boundary was captured at the start of this phase, separately from the private catalogue work done in the same session, so no token figure is recorded rather than an estimate.

## WHR-BUILD40-RELEASE-2026-11-19: Claude Code TestFlight 0.3.0 (40) delivery

The session (`798fe8c6-41ec-426c-ba38-2bfe4f678123`, `claude-opus-5-5`) checked that `main` at `f4a6db95` holds PR525, PR527, PR529, PR531 and PR533, archived it from a clean worktree (one re-run after a disk I/O error in the shared Xcode build database), exported it for internal testing only, uploaded build 40 on the owner's yes, set What to Test and added the build to Internal Testing on the owner's yes, and wrote [the build 40 record](docs/releases/internal-testflight-0.3.0-build40.md).

Unmeasured: no boundary was captured at the start of this delivery, separately from the private catalogue work done in the same session, so no token figure is recorded rather than an estimate.

## WHR-536-2026-11-19: Claude Code composite search keeps database estimate evidence

The session (`798fe8c6-41ec-426c-ba38-2bfe4f678123`, `claude-opus-5-5`) diagnosed the owner's report from build 40 that food search showed no offline rows after importing a catalogue with estimates: the composite search built its confirmation from the first route's evidence only, dropping Your food database's estimate capture manifests and throwing `missingProvenance`. It reproduced the failure with the app's own wiring on the private file (counts only), fixed the composite to keep every route's evidence once, and added a test that fails without the fix. A blind `invariant-reviewer` pass runs at the PR head.

Unmeasured: no boundary was captured at the start of this phase, separately from the private catalogue and build work done in the same session, so no token figure is recorded rather than an estimate.

## WHR-BUILD41-RELEASE-2026-11-19: Claude Code TestFlight 0.3.0 (41) delivery

The session (`798fe8c6-41ec-426c-ba38-2bfe4f678123`, `claude-opus-5-5`) archived the PR537 head `8efa6835` before merging, at the owner's request, exported it for internal testing only, uploaded build 41, set What to Test and added it to Internal Testing on the owner's yes, then merged PR537 on the owner's yes and wrote [the build 41 record](docs/releases/internal-testflight-0.3.0-build41.md). The owner confirmed on the device that food search works.

Unmeasured: no boundary was captured at the start of this delivery, separately from the fix and catalogue work done in the same session, so no token figure is recorded rather than an estimate.

## WHR-491-2026-11-19: Claude Code one spelling for millilitres

The session (`798fe8c6-41ec-426c-ba38-2bfe4f678123`, `claude-opus-5-5`) found that contracts pinned both "mL" and "ml", recorded the findings on #491, and on the owner's choice of "mL" changed the remaining "ml" copy (barcode source line and serving note, pasted-label G5 message, label photo basis label, re-resolution basis label, inventory unit picker) with dated notes on the four contracts that showed "ml" (pasted label, catalogue import v2, label photo, barcode candidate plan); the manufacturer source route, not yet wired into the app, also writes "mL". Stored and exported unit codes are unchanged.

Unmeasured: no boundary was captured at the start of this phase, separately from the other work done in the same session, so no token figure is recorded rather than an estimate.

## WHR-490-2026-11-19: Claude Code scaled-serving line on barcode Confirm

The session (`798fe8c6-41ec-426c-ba38-2bfe4f678123`, `claude-opus-5-5`) let Confirm's scaled-serving line ("Some values scaled from a 28 g serving") apply to barcode (Open Food Facts) products as well as Your food database entries, with a presentation test for a barcode release and a dated note on the barcode candidate plan.

Unmeasured: no boundary was captured at the start of this phase, separately from the other work done in the same session, so no token figure is recorded rather than an estimate.

## WHR-47-2026-11-19: Claude Code one error for an over-limit dictation result

The session (`798fe8c6-41ec-426c-ba38-2bfe4f678123`, `claude-opus-5-5`) made the daily notes speech path report a refused transcript (over the per-note or daily limit) once, on the speech review card, instead of also setting the notes controller's error: a new `speechTranscriptRejection` returns the refusal without publishing it, and the unused `appendSpeechTranscript` is removed. The speech tests now assert one error channel and an editable candidate for final and reviewed over-limit transcripts.

Unmeasured: no boundary was captured at the start of this phase, separately from the other work done in the same session, so no token figure is recorded rather than an estimate.

## WHR-543-2026-11-20: Claude Code Your food database no longer stays locked after a missed unlock (#543)

The session (`798fe8c6-41ec-426c-ba38-2bfe4f678123`, `claude-opus-5-5`) traced an owner report of Your food database staying "Locked" on an unlocked iPhone until the next lock and unlock. A pending lock cleared only on "protected data did become available", which a suspended app does not receive. The protected-data rules moved into a pure `ProtectedDataLockState`; becoming active with protected data readable now clears a pending lock, warms the search index and reloads a locked Settings row. Pure tests cover the missed-notification case.

Unmeasured: no boundary was captured at the start of this phase, separately from the other work done in the same session, so no token figure is recorded rather than an estimate.

## WHR-BUILD42-RELEASE-2026-11-20: Claude Code TestFlight 0.3.0 (42) delivery

The session (`798fe8c6-41ec-426c-ba38-2bfe4f678123`, `claude-opus-5-5`) archived `main` at `25b855e3` on the owner's request, exported it for internal testing only, uploaded build 42, set What to Test and added it to Internal Testing on the owner's yes, and wrote [the build 42 record](docs/releases/internal-testflight-0.3.0-build42.md).

Unmeasured: no boundary was captured at the start of this delivery, separately from the fix work done in the same session, so no token figure is recorded rather than an estimate.

## WHR-546-2026-11-20: Claude Code food details from the catalogue, amendment I1 (#546)

The session (`798fe8c6-41ec-426c-ba38-2bfe4f678123`, `claude-opus-5-5`) traced why every Your food database entry blocks Log on Confirm (import v1 leaves bone, skin, drained state, packing medium and fortification unknown), and wrote amendment I1: a `personal-food-catalogue-estimates-v4` schema whose entries carry owner-reviewed food details, a facts-aware merge and estimate check, and a `composite-generic-ranking-v12` database route filter. Three blind architecture-gate rounds (FAIL, FAIL, PASS WITH CHANGES) are recorded in the document's section 7.

After the owner approved I1 with the recommendations for I1-D1 to I1-D3, an implementation subagent in the same session implemented sections I1.1 to I1.5, 4 and 5 on the same branch: the v4 schema, `identity_facts` and the three `facts-*` codes in the Swift codec and the skill's checker, the facts-aware candidate identity and merge, the v4 `estimate-contradiction` addition, `pfc-resolution-v2` as a function of schema, the v12 database route filter, the Confirm line, decision I1-D1 in `FoodDetailsFillPolicy`, the skill's `apply_identity_facts.py` writer and checker reports, the shared v4 fixtures and the contract tests. Section I1.6 (Jev) was not implemented.

Unmeasured: no boundary was captured at the start of this phase, separately from the other work done in the same session, so no token figure is recorded rather than an estimate.

## WHR-BUILD43-RELEASE-2026-11-20: Claude Code TestFlight 0.3.0 (43) delivery

The session (`798fe8c6-41ec-426c-ba38-2bfe4f678123`, `claude-opus-5-5`) archived `main` at `91fa7479` on the owner's request, exported it for internal testing only, uploaded build 43, set What to Test and added it to Internal Testing on the owner's yes, and wrote [the build 43 record](docs/releases/internal-testflight-0.3.0-build43.md).

Unmeasured: no boundary was captured at the start of this delivery, separately from the other work done in the same session, so no token figure is recorded rather than an estimate.

## WHR-551-2026-11-20: Claude Code one OpenRouter consent, amendment O1 (#551)

The session (`8d9b7f8d-3fee-4b04-b3ff-ceb2371a648e`, `claude-opus-5-5`) inventoried every OpenRouter request, stored consent and egress string in the app (web lookup, label photo reading and its catalogue checks, key validation; the pasted label text route is not wired) and wrote amendment O1: one Settings › OpenRouter switch, off by default, enforced in presentation and at each OpenRouter adapter through one `OpenRouterEgressPermitting` port; one OpenRouter section in the privacy policy listing each use; the per-feature egress statements, first-use sheet and repeated warnings removed from the food journeys in favour of one blocked row; and no earlier consent key read as the new one. Documentation only until the owner approves; the blind architecture-gate rounds are recorded in the document's section 8.

The implementation (#554, same session, a subagent) added the closed `OpenRouterUse` list, the `OpenRouterEgressPermitting` port and `OpenRouterAccess` to the application layer; made the gate a required parameter of every OpenRouter adapter, the web lookup reviewer, the label photo session and both web lookup view models; added the refusal outcomes; replaced the label photo switch, first-use sheet, egress statement and under-button line with Settings › OpenRouter and the one blocked row; split the privacy policy screen into sections with an OpenRouter anchor; applied the amended text to the six records; gave the three developer tools their own permitting gates; and extended `check-boundaries.sh` with a request-site check and its self-test fixtures. Web lookup request goldens were captured before the gate and are unchanged with it on.

## WHR-549-2026-11-20: Claude Code Confirm enrichment through OpenRouter contract, CE1 (#549)

The session (`8d9b7f8d-3fee-4b04-b3ff-ceb2371a648e`, `claude-opus-5-5`) wrote contract CE1 after the owner approved amendment O1 (#551): on Confirm, Jev (`jev-1.13` through OpenRouter's System One endpoint) answers I1's closed questions for unknown food details only, pre-filled at or above a confidence threshold through the fill path with a new frozen reason, fortified never a choice; and one named chat model on a zero-data-retention endpoint estimates only eligible unknown nutrients as strict JSON on the candidate's basis, validated (units, ranges, parents, energy against macros) and shown as an `est.` layer kept or left out per nutrient, stored under a new `openrouter_estimate` provenance kind. Trigger, debounce, cache, caps, exact payload, failure states, records and export fields, the evaluation bar and the egress rows are written; the owner approved decisions CE-D1 to CE-D5 and terms CE-T1 to CE-T15 on 20 November 2026; no app egress or code. The blind architecture-gate rounds are recorded in the document's section 17.

Unmeasured: no boundary was captured at the start of this phase, separately from the other work done in the same session, so no token figure is recorded rather than an estimate.

## WHR-549-2026-11-21: Claude Code Confirm enrichment phase gate, CE1 implementation (#549)

The session (`32bf77db-03f3-4072-bcf4-73859f27bd92`, `claude-opus-5-5`, started from another session) wrote the implementation phase gate for contract CE1 (`docs/confirm-enrichment-openrouter-v1-phase.md`): food contract 13 with 12 refused, store 13, daily food export 7, the `openrouter_estimate` provenance and source release fields, the three capture formats, the cache and day record formats (the cache holds only the approved CE1.2 value, with a rebuild-equals-live test), ports and contract suites, consent gating through O1's gate, when the privacy records take effect, the evaluation order before release and a six-PR split (1 to 5, with 4 in two parts). Documentation only; no code or egress. The blind architecture-gate rounds are recorded in the document's section 13.

Unmeasured: no token boundary was captured at the start of this phase, so no figure is recorded rather than an estimate.

## WHR-549-2026-11-21-PR1: Claude Code Confirm enrichment PR 1, formats (#549)

The session (`32bf77db-03f3-4072-bcf4-73859f27bd92`, `claude-opus-5-5`) implemented PR 1 of the CE1 phase gate:

- the `openrouter_estimate` provenance kind with its pinned form, augmented only and standing alone;
- the three capture formats with strict keys, the request input objects and the pure response, row and energy checks, with an energy parity test against the label checks;
- food contract 13 with 12 refused at every range site, store 13 (metadata only) and daily export 7;
- the strip, skip and drop rules for CE1 evidence, a pure verifier for saved B values, and a save guard that refuses any such value before the suggestion layer exists;
- the four Confirm enrichment uses, not in force, and dated notes in assistant-pasted estimates v1 and food daily export v2.

No app egress and no UI. The window is `2026-11-21T11:24:07Z` to `2026-11-21T12:38:11Z`, from the owner's request to start PR 1 to this ledger edit.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Confirm enrichment PR 1, formats | 93,062,491 (92,309,053) | 752,896 | 207,405 | 93,269,896 | $27.12 |

Method: `phase_usage.py --format claude --since 2026-11-21T11:24:07Z --include-subagents` on the session transcript, run at `2026-11-21T12:38:11Z`. Exact USD 27.1228866. The cache-write tokens are part of the input figure: 504,120 are 5-minute writes and 248,776 are 1-hour writes. The window includes the three review subagents (a blind invariant review, its re-review and a general defect review). The total is input plus output.

Excluded:
- the session's turns before the window (the phase gate, recorded in WHR-549-2026-11-21) and after it (the final gates, the pull request and the handover);
- any hosted review run.

Pricing: `claude-opus-5-5` at the Claude Opus 5.5 rates recorded in WHR-296-2026-10-23 (USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output), not re-checked today, so the figure is a comparison only. This is an API-equivalent comparison under a Claude subscription, not a bill, and not evidence of productivity or quality.

## WHR-549-2026-11-21-PR2: Claude Code Confirm enrichment PR 2, Confirm layer (#549)

The session (`4f99e76d-c94a-4aba-936f-aa56bef648c4`, `claude-opus-5-5`) implemented PR 2 of the CE1 phase gate:

- the enrichment policy, session, ports and the spend, retry and cache policies, with shared port contract suites and test doubles;
- the `FoodConfirmEnrichment` target with its file cache and day ledger, the routes file and its exemption, the timing adapters, and the Debug-only scripted adapters, gate and in-memory stores; request goldens per route;
- the Your food database read port, the suggestion layer and reducer, the fill builder, the Log requirement, the re-log, quick add, re-resolution and reopen rules, and save-side captures and choices items;
- presentation, `ConfirmEnrichmentPreference` with its seed, and the Debug scripted root branch; boundary items 1, 2 and 4 with self-tests;
- PR 1's deferred items: verification on reopen, the mixed-day schema 7 golden, `-0` as a value row and an explicit `unattributedEntry`.

No app egress: the four uses stay out of force and the live branch builds nothing. The window is `2026-11-21T16:27:02Z` to `2026-11-21T18:12:53Z`, from the start of the phase to this ledger edit.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Confirm enrichment PR 2, Confirm layer | 162,908,534 (161,485,984) | 1,421,656 | 427,498 | 163,336,032 | $49.75 |

Method: `phase_usage.py --format claude --since 2026-11-21T16:27:02Z --include-subagents` on the session transcript, run at `2026-11-21T18:12:53Z`. Exact USD 49.7452308. The cache-write tokens are part of the input figure: 826,250 are 5-minute writes and 595,406 are 1-hour writes. The window includes every subagent of the phase: two test-writing forks, the simulator journey, a blind invariant review, a general defect review and a re-review of the fixes. The total is input plus output.

Excluded:
- the session's turns after the window (the final analyse and app test gates, the pull request and the handover);
- any hosted review run.

Pricing: `claude-opus-5-5` at the Claude Opus 5.5 rates recorded in WHR-296-2026-10-23 (USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output), not re-checked today, so the figure is a comparison only. This is an API-equivalent comparison under a Claude subscription, not a bill, and not evidence of productivity or quality.

## WHR-549-2026-11-21-PR3: Claude Code Confirm enrichment PR 3, adapters and tooling (#549)

The session (`4f99e76d-c94a-4aba-936f-aa56bef648c4`, `claude-opus-5-5`) implemented PR 3 of the CE1 phase gate:

- `ConfirmEnrichmentTransport`, the one file in `FoodConfirmEnrichment` that loads URLs, with the Jev and nutrient adapters and `ConfirmEnrichmentRouteChecker`; boundary item 3 (request sites) with self-tests;
- `OpenFoodFactsProductMapping`, the Open Food Facts projection moved unchanged and made public;
- `Tools/ConfirmEnrichmentEval` with its 11.1a preflight, CE-T15 ledger, first-request stop, retry loop matching the app's and hash-only console, its CI job, and boundary item 5 with self-tests;
- the section 11.1a paragraph, word for word.

Not wired into the app: the four uses stay out of force. The tool sends nothing until the 11.1a paragraph is on `main`. The window is `2026-11-21T19:08:44Z` to `2026-11-21T20:16:53Z`, from the start of the phase to this ledger edit.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Confirm enrichment PR 3, adapters and tooling | 104,078,706 (103,427,811) | 650,471 | 202,619 | 104,281,325 | $28.44 |

Method: `phase_usage.py --format claude --since 2026-11-21T19:08:44Z --include-subagents` on the session transcript, run at `2026-11-21T20:16:53Z`. Exact USD 28.4440752. The cache-write tokens are part of the input figure: 499,777 are 5-minute writes and 150,694 are 1-hour writes. The window includes every subagent of the phase: two building forks (the mapping move and the evaluation tool), a blind invariant review, a general defect review and a re-review of the fixes. The total is input plus output.

Excluded:
- the session's turns before the window (PR 2, recorded in WHR-549-2026-11-21-PR2) and after it (the final app gates, the pull request and the handover);
- any hosted review run.

Pricing: `claude-opus-5-5` at the Claude Opus 5.5 rates recorded in WHR-296-2026-10-23 (USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output), not re-checked today, so the figure is a comparison only. This is an API-equivalent comparison under a Claude subscription, not a bill, and not evidence of productivity or quality.

## WHR-549-2026-11-21-SEL: Claude Code Confirm enrichment case selection (#549)

Two sessions (`claude-opus-5-5`) delivered the evaluation's case selection, a prerequisite for PR 4a:

- the owner-approved case-selection paragraph in `docs/privacy-and-egress.md` and the dated amendment in phase gate section 9;
- `select` in `Tools/ConfirmEnrichmentEval`: a streaming scan of a downloaded Open Food Facts export, a seeded draw of the development and sealed sets, and writes only into the owner's private folder, printing counts, manifests and stop codes only;
- the fixes from a blind invariant review and a general defect review (bounded memory, reproducible manifests, a fail-closed work-tree check, an even country split, a pass 2 identity check and staged writes), with a re-review of the fixes.

No evaluation data was downloaded, opened or read. The window starts at `2026-11-21T21:02:27Z`, the start of the phase.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Case selection, session `4f99e76d` (the paragraph, and the fork that wrote `select`) | 48,553,731 (48,465,514) | 88,093 | 52,563 | 48,606,294 | $11.25 |
| Case selection, session `caf41dcb` (pickup, fixes, reviews, gates) | 10,808,815 (10,383,467) | 425,164 | 69,748 | 10,878,563 | $6.01 |
| **Subtotal** | 59,362,546 (58,848,981) | 513,257 | 122,311 | 59,484,857 | $17.26 |

Method: `phase_usage.py --format claude --since 2026-11-21T21:02:27Z --include-subagents` on each transcript. Session `4f99e76d` was measured to `2026-11-21T21:23:09Z`, when it handed the worktree over (exact USD 11.2470578; 67,515 5-minute and 20,578 1-hour cache writes). Session `caf41dcb` was measured at `2026-11-21T21:37:07Z`, just before this ledger edit (exact USD 6.0090084; 288,231 5-minute and 136,933 1-hour cache writes). The two sessions overlap in time but not in tokens: each transcript holds only its own usage. The cache-write tokens are part of each input figure, and each total is input plus output. The subtotal is the sum of the two rows (exact USD 17.2560662).

Excluded:
- session `4f99e76d`'s turns before the window (PR 3, recorded in WHR-549-2026-11-21-PR3) and after `21:23:09Z`;
- session `caf41dcb`'s turns after `21:37:07Z` (the last gate, the pull request and the handover);
- any hosted review run.

Pricing: `claude-opus-5-5` at the Claude Opus 5.5 rates recorded in WHR-296-2026-10-23 (USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output), not re-checked today, so the figures are a comparison only. This is an API-equivalent comparison under a Claude subscription, not a bill, and not evidence of productivity or quality.

## WHR-549-2026-11-21-PR4A: Codex Confirm enrichment scorer and bars (#549)

| Phase | Input (cached) | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: |
| Scorer, synthetic tests and local review | 5,785,859 (5,656,832) | 31,468 | 5,817,327 | $1.14 |

Measured from the intake snapshot of 65,989 input tokens (42,752 cached) and 456 output tokens in
Codex session `01a20076-5e4c-7193-82dd-329ad2a55e39` to the pre-ledger snapshot. The
recorded phase had no cache-write tokens. The snapshot excludes the initial intake, ledger edit,
later verification, GitHub delivery, hosted checks and private owner runs. No external review
usage is included.

Comparison at [GPT-6.2 Sol Standard short-context rates](https://developers.openai.com/api/docs/models/gpt-6.2-sol),
checked on 21 November 2026: $2/M uncached input, $0.10/M cached input and $10/M output.
129,027 uncached input, 5,656,832 cached input and 31,468 output give $1.1384172 before rounding.
This is an API-equivalent comparison under a subscription. Separate tool charges are unmeasured.

### PR 4a review follow-up, 22 November 2026

| Phase | Input (cached) | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: |
| Review fixes, synthetic tests and privacy PR split | 3,884,694 (3,849,344) | 17,064 | 3,901,758 | $0.63 |

Measured in the same session from the follow-up intake snapshot of 16,520,686 input tokens
(16,174,592 cached) and 47,839 output tokens to the pre-ledger snapshot. At the
[Standard short-context rates](https://developers.openai.com/api/docs/models/gpt-6.2-sol),
checked again on 22 November 2026, 35,350 uncached input, 3,849,344 cached input and
17,064 output give $0.6262744 before rounding. The two measured periods are disjoint.
Later validation, the ledger edit, hosted checks, external reviews and owner runs are outside
this measurement.

### PR 4a freeze items, Claude Code, 22 November 2026

Claude Code (`claude-opus-5-5`, session `caf41dcb`) took over the branch from Codex's handover and added the three freeze items: a budget check before a sealed claim, the offline `check-plan` command, and a test that pins a sealed part as used up after a failed send.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Freeze items, synthetic tests and doc wording | 2,995,318 (2,935,273) | 60,001 | 15,721 | 3,011,039 | $1.38 |

Method: `phase_usage.py --format claude --since 2026-11-22T09:51:13Z --until 2026-11-22T09:56:22Z --include-subagents`, from the owner's handover message to just before this ledger edit (exact USD 1.3816586; all cache writes at the 1-hour rate). The cache-write tokens are part of the input figure. Excluded: the session's earlier turns (case selection, recorded in WHR-549-2026-11-21-SEL, and the PR 564 reviews, unmeasured), the later gates, review, push and handover, hosted checks and owner runs.

## WHR-549-2026-11-22-JEV: Claude Code Jev request and answer shape fix (#549)

Claude Code (`claude-opus-5-5`, session `caf41dcb`) fixed A's wire shape after the evaluation's first request returned a 400. It checked System One's documented shape and sent one synthetic request (a made-up food, nothing from the evaluation). Then it changed the details body to keyed `questions` with `criteria` and per-question `instructions`, the answer check to read `choice`, and the usage parse to accept `input_tokens`, regenerated the request goldens, and re-ran the owner-requested probe, which passed. The agent read only the tool's console lines and a structure-only summary of the failed reply.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Diagnosis, fix, goldens and probe | 6,425,583 (6,335,733) | 125,616 | 28,516 | 6,454,099 | $2.45 |

Method: `phase_usage.py --format claude --since 2026-11-22T11:05:43Z --until 2026-11-22T11:18:15Z --include-subagents`, from the owner's paste of the failed reply's structure to just before this ledger edit (exact USD 2.4484366; 35,842 5-minute and 89,774 1-hour cache writes; the documentation fetch subagent included). The cache-write tokens are part of the input figure. Excluded: earlier turns of the session, the pull request, reviews, hosted checks and OpenRouter charges (the synthetic request and the probe, both on the owner's key).

Pricing: `claude-opus-5-5` at the Claude Opus 5.5 rates recorded in WHR-296-2026-10-23 (USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output), not re-checked today, so the figure is a comparison only. This is an API-equivalent comparison under a Claude subscription, not a bill, and not evidence of productivity or quality.

## WHR-549-2026-11-22-STOP: Claude Code CE1 evaluation programme stop (#549)

Claude Code (`claude-opus-5-5`, session `caf41dcb`) raised the CE-T15 programme stop from $5 to $25. The owner approved the size, which came from the development run's measured cost: $3.54 for 406 B and 62 A requests. The change touches the ledger constant, the approved privacy paragraph and its preflight copy, and the contract. The same window covers the B cost-bar change pushed to PR 564.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Sizing changes | 2,878,762 (2,866,399) | 12,341 | 7,510 | 2,886,272 | $0.82 |

Method: `phase_usage.py --format claude --since 2026-11-22T13:41:45Z --until 2026-11-22T13:45:24Z --include-subagents`, from the owner's approval to just before this ledger edit (exact USD 0.8222958; all cache writes at the 1-hour rate). The cache-write tokens are part of the input figure. Excluded: earlier turns, the pull request, reviews, hosted checks and OpenRouter charges.

Pricing: `claude-opus-5-5` at the Claude Opus 5.5 rates recorded in WHR-296-2026-10-23 (USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output), not re-checked today, so the figure is a comparison only. This is an API-equivalent comparison under a Claude subscription, not a bill, and not evidence of productivity or quality.

## WHR-549-2026-11-22-4B: Claude Code CE1 sealed report, PR 4b (#549)

Claude Code (`claude-opus-5-5`, session `caf41dcb`) wrote the sealed report in the phase gate: per bar, pass or fail and the counts within and outside, for development and sealed sets, with the changes made during the development run and the limits of the result. It is documentation only.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Sealed report and its review | 3,862,304 (3,798,256) | 116,067 | 16,258 | 3,878,562 | $1.44 |

Method: `phase_usage.py --format claude --since 2026-11-22T19:06:02Z --until 2026-11-22T19:09:36Z --include-subagents`, from the owner's yes through the blind review and its wording fixes, to just before this ledger edit (exact USD 1.4408022; 52,067 5-minute and 64,000 1-hour cache writes; the review subagent included). The cache-write tokens are part of the input figure. Excluded: the sealed and development runs, the freeze work (PR 564's rows), the pull request and OpenRouter charges.

Pricing: `claude-opus-5-5` at the Claude Opus 5.5 rates recorded in WHR-296-2026-10-23 (USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output), not re-checked today, so the figure is a comparison only. This is an API-equivalent comparison under a Claude subscription, not a bill, and not evidence of productivity or quality.

## WHR-549-2026-11-22-PR5: Claude Code CE1 PR 5, wiring (#549)

Claude Code (`claude-opus-5-5`, session `caf41dcb`) wired Confirm enrichment live. The work covers:
- the composed gate, and the four uses in force;
- the Settings rows;
- the widened O1 title, with a minimal truthful framing edit;
- the 11.1 and 11.2 records;
- the Developer tools disclosure;
- the tests.

A mapping agent and an implementation agent did most of the work. An invariant review, a defect review and a simulator journey then checked it, and a fix pass followed.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Wiring, reviews, journey QA and fixes | 239,094,968 (237,979,381) | 2,165,527 | 249,782 | 239,344,750 | $58.35 |

Method: `phase_usage.py --format claude --since 2026-11-22T19:43:03Z --until 2026-11-22T20:55:41Z --include-subagents`, from the owner's request to just before this ledger edit (exact USD 58.3543522; 1,051,660 5-minute and 1,113,867 1-hour cache writes; all five subagents included, the implementation agent being most of it). The cache-write tokens are part of the input figure. Excluded: later gates, the pull request, hosted checks, the TestFlight upload and the owner's device check.

Pricing: `claude-opus-5-5` at the Claude Opus 5.5 rates recorded in WHR-296-2026-10-23 (USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output), not re-checked today, so the figure is a comparison only. This is an API-equivalent comparison under a Claude subscription, not a bill, and not evidence of productivity or quality.

## WHR-549-2026-11-22-SHEET: Claude Code Food details sheet starts from the Jev fill (#549)

Claude Code (`claude-opus-5-5`, session `caf41dcb`) fixed a bug found in the owner's device check: the Food details sheet's draft was captured when Confirm opened, before a Jev fill landed, so the sheet showed the filled facts as Unknown. Opening the sheet now starts from Confirm's current details while no correction is applied; an applied correction still reopens on its answers (#352). Two blind reviews shaped the final rule and the test.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Diagnosis, fix, reviews and tests | 16,966,145 (16,825,216) | 251,413 | 35,394 | 17,001,539 | $4.87 |

Method: `phase_usage.py --format claude --since 2026-11-22T21:46:20Z --until 2026-11-22T22:33:58Z --include-subagents`, from the owner's yes to just before this ledger edit (exact USD 4.8680072; 110,612 5-minute and 140,801 1-hour cache writes; both review subagents included). The cache-write tokens are part of the input figure. Excluded: the pull request and hosted checks.

Pricing: `claude-opus-5-5` at the Claude Opus 5.5 rates recorded in WHR-296-2026-10-23 (USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output), not re-checked today, so the figure is a comparison only. This is an API-equivalent comparison under a Claude subscription, not a bill, and not evidence of productivity or quality.

## WHR-572-2026-11-28: Claude Code recipes v1, phase 0 contract (#572)

Claude Code (`claude-opus-5-5`, session `483a7925`) ran phase 0 of recipes v1:
- the brainstorm with the owner;
- the source reading behind the contract;
- three revisions of `docs/recipes-v1-contract.md`;
- two blind architecture gate reviews (FAIL, then PASS WITH CHANGES) and their folds;
- the owner's answers to Q1 to Q8;
- the measurement plan, with the core rework prototype (`Tools/CoreRework/core_rework.py`).

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Phase 0, whole window | 15,767,798 (15,425,045) | 342,463 | 104,100 | 15,871,898 | $7.38 |
| Excluded window: measurement design and revision 3 fold | 4,547,354 (4,470,527) | 76,741 | 34,324 | 4,581,678 | $2.06 |

Method: `phase_usage.py --format claude --since 2026-11-28T17:35:48Z --until 2026-11-28T18:54:51Z --include-subagents`, from the session's first message (the owner's brainstorm request) to the owner's yes to delivery, before the issue, this ledger edit and the pull request (exact USD 7.378724; 176,383 5-minute and 166,080 1-hour cache writes; both gate review subagents included). The cache-write tokens are part of the input figure.

The excluded window (`--since 2026-11-28T17:57:35Z --until 2026-11-28T18:02:14Z`, exact USD 2.0564464; 46,137 5-minute and 30,604 1-hour cache writes) holds the turn where the owner asked for these measurements. That turn also folded gate review 2 into revision 3, and the two cannot be split by message. Phase 0 without that window is therefore **USD 5.32 to 5.45**:
- USD 5.32 is the whole window minus the excluded window;
- USD 5.45 is the two remaining windows measured separately (USD 3.8453038 for 17:35:48Z to 17:57:35Z, and USD 1.600736 for 18:02:14Z to 18:54:51Z).

Separate runs count a message that straddles a window boundary in each run, so the two-window sum is the upper figure. No figure is estimated.

Excluded: the issue, this ledger edit, the pull request, hosted checks and any later review.

Core rework: none. The phase changes only `docs/` and `Tools/`, and no domain or application source.

Pricing: `claude-opus-5-5` at the official Claude API rates checked on 28 November 2026 on the pricing page (USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output). These match the WHR-296-2026-10-23 rates. This is an API-equivalent comparison under a Claude subscription, not a bill, and not evidence of productivity or quality.

## WHR-572-2026-11-28-P1: Claude Code recipes v1, phase 1 domain, application and storage (#572)

Claude Code (`claude-opus-5-5`, session `483a7925`) delivered phase 1 of recipes v1:
- the phase gate and rework prediction (`docs/recipes-v1-phase-1.md`);
- an implementation agent for the domain, application, GRDB and in-memory work, migration v14 and archive contract 14;
- a blind invariant review (PASS WITH CHANGES, five findings) and the implementation agent's fold;
- the AGENTS.md gates run verbatim, one app test pin updated to contract 14.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Phase 1 gate, implementation, review, fixes and gates | 73,766,622 (70,879,404) | 2,886,752 | 262,113 | 74,028,735 | $34.02 |

Method: `phase_usage.py --format claude --since 2026-11-28T20:49:36Z --until 2026-11-28T22:25:11Z --include-subagents`, from the owner's message asking what was next to just before this ledger edit (exact USD 34.0155758; 2,832,815 5-minute and 53,937 1-hour cache writes). Every subagent is included: the implementation agent (most of the usage), the reviewer, and a validator run that stopped without running any gate because its shell could not reach the worktree. The cache-write tokens are part of the input figure.

This phase ran in the same long session as phase 0. Each top-level turn re-read that history from cache, so the main-session share is higher than a fresh session would have needed.

Excluded: this ledger edit, the pull request, hosted checks and any later review.

Core rework (`Tools/CoreRework/core_rework.py` definitions on `42fbc262..c4da6e05`): 855 lines added in new files, 723 added and 98 removed in existing files, 80 of the removed lines settled, 4 settled files modified; extension share 54%, rework ratio 6%. Predicted against actual is in `docs/recipes-v1-phase-1.md`: 10 of 11 predicted files changed, and 4 files changed that were not predicted, all following from contract rules.

Pricing: `claude-opus-5-5` at the official Claude API rates checked on 28 November 2026 (USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output). This is an API-equivalent comparison under a Claude subscription, not a bill, and not evidence of productivity or quality.

### Phase 1 head review and fold, 28 November 2026

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| PR, head review, fold and gates | 22,570,045 (21,202,621) | 1,367,244 | 64,703 | 22,634,748 | $12.45 |
| **Phase 1 subtotal** | 96,336,667 (92,082,025) | 4,253,996 | 326,816 | 96,663,483 | **$46.47** |

Method: `phase_usage.py --format claude --since 2026-11-28T22:25:11Z --until 2026-11-28T23:34:39Z --include-subagents`, from the end of the row above to just before this edit (exact USD 12.4514682; 1,340,596 5-minute and 26,648 1-hour cache writes). The window covers:
- the first ledger edit;
- opening the PR and posting its handover;
- the Auto-fix and Codecov replies;
- the owner-requested blind review at `5b2dac26` (PASS WITH CHANGES, two medium and three low findings);
- the implementation agent's fold;
- every gate re-run verbatim (package tests, boundary check, analyze with 0 warnings, app tests with 775 passed, 0 failed and 1 skipped).

The subtotal adds the two recorded rows. Excluded: this edit, the re-review at the new head, the merge and hosted checks. Pricing and labelling are as in the row above.

## WHR-572-2026-11-29-P2: Claude Code recipes v1, phase 2 Recipes list, editor, ingredient-mode Confirm and pasted list (#572)

Claude Code (`claude-opus-5-5`, session `1641c029`) delivered phase 2 of recipes v1:
- the phase gate (`docs/recipes-v1-phase-2.md`), a blind architecture-gate review (PASS WITH CHANGES, 21 findings, all folded) and contract revision 4, which the owner accepted, with decision D14;
- an implementation agent for the characterisation goldens, the prepare and commit split, ingredient captures, `record_recipe_ingredients_v1`, the recipe editing service, the Recipes list and editor, ingredient-mode Confirm, the pasted list and the Debug-only routes;
- two rounds of blind invariant and defect reviews (four reviews, all folded) and two journey QA runs in the simulator, with their fixes;
- the AGENTS.md gates run verbatim at `8dc557ff`, and a Release build checked to hold no recipe screens.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Phase 2 gate, implementation, reviews, journey QA, fixes and gates | 210,189,751 (203,849,033) | 6,339,178 | 533,316 | 210,723,067 | $83.79 |

Method: `phase_usage.py --format claude --since 2026-11-29T00:08:34Z --until 2026-11-29T03:22:46Z --include-subagents`, from the first message of the phase to just before this ledger edit (exact USD 83.7910216; 6,121,563 5-minute and 217,615 1-hour cache writes). Every subagent is included: the gate reviewer, the implementation agent (most of the usage), four blind reviewers, two journey QA runs and a pricing lookup. The cache-write tokens are part of the input figure.

Excluded: this ledger edit, the pull request, hosted checks, the review at the pull request head and the merge.

Core rework (`Tools/CoreRework/core_rework.py` definitions on `9ca20c56..f9368fad`, after the head review folds below): 729 lines added in new files, 234 added and 47 removed in existing files, 13 of the removed lines settled, 0 settled files modified; extension share 76%, rework ratio 5%. Predicted against actual is in `docs/recipes-v1-phase-2.md`: 5 of the 5 files predicted to change did, 3 files listed to check needed no change, and no file changed that was not predicted.

Pricing: `claude-opus-5-5` at the official Claude API rates checked on 29 November 2026 on the pricing page (USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output). This is an API-equivalent comparison under a Claude subscription, not a bill, and not evidence of productivity or quality.

### Phase 2 PR, head review and fold, 29 November 2026

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| PR, head review, fold and gates | 37,236,292 (35,437,352) | 1,798,668 | 79,441 | 37,315,733 | $17.80 |
| **Phase 2 subtotal (two rows; superseded below)** | 247,426,043 (239,286,385) | 8,137,846 | 612,757 | 248,038,800 | $101.59 |

Method: `phase_usage.py --format claude --since 2026-11-29T03:23:24Z --until 2026-11-29T04:02:03Z --include-subagents`, from the commit of the row above to just before this edit (exact USD 17.7964094; 1,756,771 5-minute and 41,897 1-hour cache writes). The window covers:
- opening PR #576 and binding it;
- the Classify changes fix (the phase page added to `CODE_READ_DOCS`);
- the blind invariant review at `2752d426` (PASS, four nits) and the blind defect review at the same head (two medium and three low findings);
- the implementation agent's fold, with tests, of the defect review's five findings and two of the invariant nits (the third nit repeated a defect finding and the fourth needed no change);
- every gate re-run verbatim at `fc49eddf` (package tests, boundary check, analyze with no new warnings, app tests with 783 passed, 0 failed and 1 skipped).

The accounting turn between the two rows (2026-11-29T03:22:46Z to 03:23:24Z) is excluded. The subtotal adds the two recorded rows. Excluded: this edit, the re-review at the new head, the merge and hosted checks. Pricing and labelling are as in the row above.

### Phase 2 second head review and fold, 29 November 2026

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Second head review, fold and gates | 31,254,615 (29,387,352) | 1,867,015 | 81,828 | 31,336,443 | $16.93 |
| **Phase 2 subtotal (three rows; superseded below)** | 278,680,658 (268,673,737) | 10,004,861 | 694,585 | 279,375,243 | $118.52 |

Method: `phase_usage.py --format claude --since 2026-11-29T04:02:18Z --until 2026-11-29T04:39:37Z --include-subagents`, from the commit of the row above to just before this edit (exact USD 16.9348414; 1,838,767 5-minute and 28,248 1-hour cache writes). The window covers the blind invariant review at `708a0060` (PASS WITH CHANGES: one low-medium finding and three nits), the blind defect review at the same head (one medium test gap and three low findings), the implementation agent's fold of all five code items with tests, the two doc nits, the decision to keep the list import's alert in the food log path (same copy, a visible Cancel), and every gate re-run verbatim at `69d542b8` (package tests, boundary check, analyze with no new warnings, app tests with 783 passed, 0 failed and 1 skipped).

The accounting turn between the rows (2026-11-29T04:02:03Z to 04:02:18Z) is excluded. The subtotal adds the three recorded rows. Excluded: this edit, the re-review at the new head, the merge and hosted checks. Pricing and labelling are as in the first phase 2 row.

### Phase 2 third head review and fold, 29 November 2026

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Third head review, fold and gates | 19,765,867 (19,351,718) | 413,947 | 74,395 | 19,840,262 | $7.52 |
| **Phase 2 subtotal (four rows; superseded below)** | 298,446,525 (288,025,455) | 10,418,808 | 768,980 | 299,215,505 | $126.04 |

Method: `phase_usage.py --format claude --since 2026-11-29T04:39:59Z --until 2026-11-29T05:02:27Z --include-subagents`, from the commit of the row above to just before this edit (exact USD 7.5172746; 384,451 5-minute and 29,496 1-hour cache writes). The window covers the blind invariant review at `4154b550` (PASS, one question and two nits carried to phase 3), the blind defect review at the same head (one medium and six low findings), the fold of five of them with tests (the two hardening notes: the registry now refuses incomplete groups, and the plain amount rule stays as the contract words it), and every gate re-run verbatim at `a03c6f5c` (package tests, boundary check, analyze with no warnings, app tests with 783 passed, 0 failed and 1 skipped).

The accounting turn between the rows (2026-11-29T04:39:37Z to 04:39:59Z) is excluded. The subtotal adds the four recorded rows. Excluded: this edit, the re-review at the new head, the merge and hosted checks. Pricing and labelling are as in the first phase 2 row.

### Phase 2 fourth head review and fold, 29 November 2026

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Fourth head review, fold and gates | 20,113,573 (19,713,628) | 399,741 | 67,555 | 20,181,128 | $7.37 |
| **Phase 2 subtotal** | 318,560,098 (307,739,083) | 10,818,549 | 836,535 | 319,396,633 | **$133.41** |

Method: `phase_usage.py --format claude --since 2026-11-29T05:02:54Z --until 2026-11-29T05:24:31Z --include-subagents`, from the commit of the row above to just before this edit (exact USD 7.3748536; 372,572 5-minute and 27,169 1-hour cache writes). The window covers the blind invariant review at `c1d68a0d` (PASS, one hardening note and two questions, the egress question checked and closed: the estimate pool searches bundled and personal records only), the blind defect review at the same head (four low findings), the fold of three of them with tests (a Release build step in CI is left as a follow-up), and every gate re-run verbatim at `f9368fad` (package tests, boundary check, analyze with only the warning older than this branch, app tests with 783 passed, 0 failed and 1 skipped).

The accounting turn between the rows (2026-11-29T05:02:27Z to 05:02:54Z) is excluded. The subtotal adds the five recorded rows. Excluded: this edit, the re-review at the new head, the merge and hosted checks. Pricing and labelling are as in the first phase 2 row.

## WHR-560-2026-11-29-P0: Claude Code background daily export v1, P0 specification (#560)

Claude Code (`claude-opus-5-5`, session `3ce000f1`) ran P0 of background daily export in its own worktree:
- the source reading behind the specification (contracts, the Drive transport, identity and ordering, the Keychain store and the unlock handler);
- synthetic payload measurements from the repository's goldens and fixtures;
- four owner questions, P0-Q1 to P0-Q4, asked one at a time;
- seven revisions of `docs/background-export-v1.md` and the accepted, not-in-force amendments to the daily, food, Drive plan and egress documents;
- four blind architecture gate reviews (FAIL, FAIL, FAIL, then PASS WITH CHANGES) and four blind invariant reviews (each PASS WITH CHANGES), with every finding folded;
- the pull request.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| P0, specification, reviews and folds | 43,717,689 (42,116,212) | 1,600,881 | 332,781 | 44,050,470 | $25.42 |

Method: `phase_usage.py --format claude --since 2026-11-29T00:22:54Z --until 2026-11-29T10:43:39Z --include-subagents`, from the session's first message (the owner's P0 request) to just before this ledger edit (exact USD 25.4169004; 823,798 5-minute and 777,083 1-hour cache writes). All eight review subagents are included. The cache-write tokens are part of the input figure. The wall-clock window includes idle time waiting for the owner's answers, which uses no tokens.

Excluded: this ledger edit and everything after it (the invariant reviews at `b6b21270` and later, their folds in revisions 8 onwards, the `origin/main` merge, CI, the merge, the issue comments and the worktree clean-up).

Core rework: none. The phase changes only `docs/` and this ledger, with no source.

Pricing: `claude-opus-5-5` at the official Claude API rates checked on 29 November 2026 on the pricing page (USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output), unchanged from the WHR-572-2026-11-28 rows. This is an API-equivalent comparison under a Claude subscription, not a bill, and not evidence of productivity or quality.

### P0 review rounds after the first row, 29 November 2026

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Invariant reviews at `b6b21270` to `602a8c5e` and folds (revisions 8 to 17) | 64,448,888 (63,233,727) | 1,214,413 | 265,702 | 64,714,590 | $24.35 |
| **P0 subtotal** | 108,166,577 (105,349,939) | 2,815,294 | 598,483 | 108,765,060 | **$49.76** |

Method: `phase_usage.py --format claude --since 2026-11-29T10:43:39Z --until 2026-11-29T11:34:47Z --include-subagents`, from the end of the row above to just before this edit (exact USD 24.3472214; 1,110,620 5-minute and 103,793 1-hour cache writes). The window covers:
- the merge of `origin/main` with both sides' ledger rows kept;
- ten blind invariant reviews, each PASS WITH CHANGES with no blocking finding, and their folds;
- CI watching.

All review subagents are included. This window starts where the row above ends, so it includes that row's ledger edit turn; nothing is counted twice. The subtotal adds the two recorded rows. Excluded: this edit, the review at the final head, the merge, the issue comments and the worktree clean-up. Pricing and labelling are as in the row above.

## WHR-572-2026-11-29-P3: Claude Code recipes v1, phase 3 recipe logging, food log, Home and Health rows (#572)

Claude Code (`claude-opus-5-5`, session `1641c029`) delivered phase 3 of recipes v1:
- a read-only survey of the surfaces, the phase gate (`docs/recipes-v1-phase-3.md`) and a blind architecture-gate review (PASS WITH CHANGES, 13 findings, all folded, no contract change);
- an implementation agent for `RecipeLogSession`, Confirm in recipe mode, the logged recipe entry, the food log row text, D14 on the three counting paths and the phase 2 follow-ups, and four fold rounds;
- five rounds of blind invariant and defect reviews (ten reviews, the last at `e577bf2b` with no High or Medium finding) and one journey QA run in the simulator, with their folds;
- the AGENTS.md gates run verbatim at each folded head, and Release builds checked to hold no recipe flow screens;
- PR #577 and the core rework measure.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Phase 3 survey, gate, implementation, reviews, journey QA, folds and gates | 154,806,604 (148,735,452) | 6,069,670 | 594,898 | 155,401,502 | **$72.64** |

Method: `phase_usage.py --format claude --since 2026-11-29T10:25:39Z --until 2026-11-29T13:42:00Z --include-subagents`, from the first message of the phase to just before this ledger edit (exact USD 72.6406234; 5,855,905 5-minute and 213,765 1-hour cache writes). Every subagent is included: the survey, the gate reviewer, the implementation agent, ten blind reviewers, one journey QA run and one validator run that stopped before running a gate. The cache-write tokens are part of the input figure. The window includes the short turn that read this ledger's format.

Excluded: this ledger edit, the final review of this docs-only commit (none: it touches no rule or contract), hosted checks, the merge, the issue comment and the worktree clean-up.

Core rework (`Tools/CoreRework/core_rework.py` definitions on `origin/main..e577bf2b`): 736 lines added in new files, 140 added and 12 removed in existing files, 2 of the removed lines settled, 0 settled files modified; extension share 84%, rework ratio 1%. Predicted against actual is in `docs/recipes-v1-phase-3.md`: 7 of the 8 files predicted to change did (the eighth became a new file), 6 files listed to check needed no change, and no file changed that was not predicted.

Pricing: `claude-opus-5-5` at the official Claude API rates checked on 29 November 2026 on the pricing page (USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output), unchanged from the phase 2 rows. This is an API-equivalent comparison under a Claude subscription, not a bill, and not evidence of productivity or quality.

## WHR-560-2026-11-29-P1: Claude Code background daily export v1, P1 capture diagnostic (#560)

Claude Code (`claude-opus-5-5`, session `3ce000f1`) ran P1 of background daily export in its own worktree. The work covered:
- the P1 phase gate (`docs/background-export-v1-p1.md`, five revisions), with four blind architecture gate reviews: FAIL, FAIL, FAIL, then PASS WITH CHANGES;
- the pure `BackgroundExportKit` due policy and its boundary checks and CI job;
- an implementation agent for the lock-aware app root, the opt-in diagnostic, platform registration, the project wiring and the part A egress edits;
- three rounds of blind invariant and defect reviews, the last invariant review a PASS;
- a `journey-qa` simulator walk;
- every gate run by the implementation agent.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| P1 gate, implementation, reviews and folds | 150,571,403 (146,099,519) | 4,470,510 | 701,113 | 151,272,516 | $66.13 |

Method: `phase_usage.py --format claude --since 2026-11-29T12:57:03Z --until 2026-11-29T15:38:50Z --include-subagents`, from the owner's go-ahead for P1 to just before this edit (exact USD 66.1251828; 4,295,519 5-minute and 174,991 1-hour cache writes). Every subagent is included; the implementation agent accounts for most of the usage. The cache-write tokens are part of the input figure.

Excluded: this edit, the commit, the pull request, the merge of main, its reviews at the PR head and the folds of their findings, hosted checks and the owner's device run.

Core rework: not measured for this phase.

Pricing: `claude-opus-5-5` at the official Claude API rates checked on 29 November 2026 (USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output). This is an API-equivalent comparison under a Claude subscription, not a bill, and not evidence of productivity or quality.

## WHR-572-2026-11-29-P4: Claude Code recipes v1, phase 4 food daily export version 8, Copy all and Developer tools (#572)

Claude Code (`claude-opus-5-5`, session `1641c029`) delivered phase 4 of recipes v1:
- the phase gate (`docs/recipes-v1-phase-4.md`), one owner question (Copy all, answered: amend the contract) and a blind architecture-gate review (PASS WITH CHANGES, 11 findings, all folded before code);
- two implementation agents, one for the package (schema 8 writer, shape rule, parity check, goldens, contract revision 5) and one for the app (export reader, Drive identity policy, Developer tools fields, release switch removal, the phase 3 Low items), and one fold round;
- two rounds of blind invariant and defect reviews (four reviews, the last at `5d29be53` with no High or Medium finding) and one journey QA run in the simulator;
- the AGENTS.md gates run verbatim at `4d24a687`, and the core rework measure.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Phase 4 gate, implementation, reviews, journey QA, fold and gates | 75,291,433 (72,177,919) | 3,112,610 | 304,179 | 75,595,612 | **$36.76** |

Method: `phase_usage.py --format claude --since 2026-11-29T16:38:33Z --until 2026-11-29T18:55:59Z --include-subagents`, from the first message of the phase to just before this ledger edit (exact USD 36.7644418; 2,886,406 5-minute and 226,204 1-hour cache writes). Every subagent is included: the gate reviewer, two implementation agents (one resumed for the fold), four blind reviewers and one journey QA run. The cache-write tokens are part of the input figure.

Excluded: this ledger edit and the rework measure, hosted checks, the merge, the issue comment and the worktree clean-up.

Core rework (`Tools/CoreRework/core_rework.py` definitions on `origin/main..5d29be53`): 319 lines added in new files, 240 added and 64 removed in existing files, 21 of the removed lines settled, 0 settled files modified; extension share 57%, rework ratio 11%. Predicted against actual is in `docs/recipes-v1-phase-4.md`: the 4 existing files predicted to change did and the 2 predicted new files were added, the files listed to check needed no change, and no file changed that was not predicted.

Pricing: `claude-opus-5-5` at the official Claude API rates checked on 29 November 2026 on the pricing page (USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output), unchanged from the phase 3 row. This is an API-equivalent comparison under a Claude subscription, not a bill, and not evidence of productivity or quality.

## WHR-572-2026-11-29-F1: Claude Code recipes v1, phase 4 follow-ups (#572)

Claude Code (`claude-opus-5-5`, session `9cd864bb`) settled the "Open after phase 4" list in `docs/recipes-v1-phase-4.md`:
- the recipe log's amount subtitle and estimate label, the export's scaling order (`(amount × scale) × share`, as the summary), four new tests (overflow order, plain water reference, estimate label, background export outcome), one strengthened subtitle test and the doc notes (contract section 7, the Drive egress row's schema 7, background export D16);
- one blind invariant review (PASS, one should-fix) and one blind defect review (two should-fix), all folded, with a mutation check that the overflow order and estimate label tests fail on the old behaviour; a blind invariant and defect review at the PR head (`13b55a78`) found a test deleted by mistake, restored before merge;
- the AGENTS.md gates run by the validator before the fold (the app test files were final by then), and FoodLedgerKit run again after it.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Follow-ups, reviews, fold and gates | 16,658,095 (16,121,845) | 535,958 | 72,963 | 16,731,058 | **$7.75** |

Method: `phase_usage.py --format claude --since 2026-11-29T22:15:22Z --until 2026-11-29T22:39:25Z --include-subagents` (exact USD 7.747282; 408,393 5-minute and 127,565 1-hour cache writes). The start is the worktree creation, after a short sizing discussion that is excluded. Every subagent is included: the validator and both reviewers. The cache-write tokens are part of the input figure.

Excluded: this ledger edit, the final FoodLedgerKit run, the review at the PR head and its fold, hosted checks, the merge and the handover comment. Core rework was not measured for this follow-up PR.

Pricing: `claude-opus-5-5` at the official Claude API rates checked on 29 November 2026 on the pricing page (USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output), as checked for the phase 4 row earlier the same day and not checked again for this row. This is an API-equivalent comparison under a Claude subscription, not a bill, and not evidence of productivity or quality.

## WHR-560-2026-11-30-P2: Claude Code background daily export v1, P2 queue, lane and transfer machinery (#560)

Claude Code (`claude-opus-5-5`, session `3ce000f1`) built P2 of background daily export in its own worktree under the owner's standing approval of 29 November 2026. The work covered:
- the P2 phase gate (`docs/background-export-v1-p2.md`, seven revisions) with three blind architecture gate reviews: FAIL, PASS WITH CHANGES, then folded;
- one implementation agent for seven slices: the DriveExportKit additions, the remaining `BackgroundExportDomain` policies, the `BackgroundExportApplication` coordinator and port contract suites, the `BackgroundExportFileQueue` store, the shared lane and `DailyDriveServices` at the root, the snapshot readers and Drive transfer adapter, and the Debug-only synthetic transfer route;
- three rounds of blind invariant and defect reviews (six reviews; the last invariant review PASS, the last defect review one Medium), each folded with regression tests, and one `journey-qa` simulator walk;
- spec revisions 19 and 20 (unshipped queue fields, `pendingOther` scope, reconcile outcomes) and a Release build check that the Debug route compiles out.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| P2 gate, implementation, reviews and folds | 219,742,012 (214,384,317) | 5,356,205 | 920,391 | 220,662,403 | **$88.48** |

Method: `phase_usage.py --format claude --since 2026-11-29T23:02:58Z --until 2026-11-30T01:52:06Z --include-subagents`, from the owner's go-ahead for P2 to just before this edit (exact USD 88.4783514; 5,220,644 5-minute and 135,561 1-hour cache writes). Every subagent is included; the implementation agent accounts for most of the usage, much of it re-reading its own long context across slices and fix rounds. The cache-write tokens are part of the input figure.

Excluded: this edit, the final gate run, the review at the PR head and any fold, the pull request, hosted checks, the merge and the owner's device steps (the synthetic transfer run and timings, the manual export device check).

Core rework: to be measured on the merge commit with `Tools/CoreRework/core_rework.py --merge SHA --categories --details` and reported in the PR.

Pricing: `claude-opus-5-5` at the official Claude API rates checked on 29 November 2026 (USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output), not rechecked on 30 November. This is an API-equivalent comparison under a Claude subscription, not a bill, and not evidence of productivity or quality.

## WHR-560-2026-11-30-P3: Claude Code background daily export v1, P3 automatic export behind the offer gate (#560)

Claude Code (`claude-opus-5-5`, session `3ce000f1`) built P3 of background daily export in its own worktree under the owner's standing approval of 29 November 2026. The work covered:
- the P3 phase gate (`docs/background-export-v1-p3.md`, nine revisions) with two blind architecture gate reviews (PASS WITH CHANGES twice, the first with two blocking findings on the offer gate), all folded before code;
- one implementation agent for eight slices: the offer gate and boundary rules, coordinator rules and status, file queue reset and retention, the shared background task platform, the composition root, the consent and status UI, Developer tools, and records (egress part B, the privacy policy wording, the contract notes and sweep);
- three rounds of blind invariant and defect reviews (six reviews) and one focused review of the last fix, each folded with regression tests, the last rounds restoring the P1 diagnostic's exact behaviour on the offer-off path; two `journey-qa` simulator walks.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| P3 gate, implementation, reviews and folds | 298,871,143 (291,466,238) | 7,402,811 | 922,946 | 299,794,089 | **$114.11** |

Method: `phase_usage.py --format claude --since 2026-11-30T02:52:24Z --until 2026-11-30T06:25:17Z --include-subagents`, from the start of P3 after the P2 merge to just before this edit (exact USD 114.1105476; 7,290,828 5-minute and 111,983 1-hour cache writes). Every subagent is included. Split: the main session alone, measured over the same window without `--include-subagents`, is USD 4.9287544 (16,920,675 tokens); the subagents' USD 109.18 is derived by subtraction, most of it the implementation agent re-reading its own long context across fix rounds. The cache-write tokens are part of the input figure.

Excluded: this edit, the final gate run, the review at the PR head and its fold, the pull request, hosted checks, the merge, and the owner's P4 approval and device runs.

Core rework: measured on the merge commit with `Tools/CoreRework/core_rework.py --merge SHA --categories --details` and reported on #560.

Pricing: `claude-opus-5-5` at the official Claude API rates checked on 29 November 2026 (USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output), not rechecked on 30 November. This is an API-equivalent comparison under a Claude subscription, not a bill, and not evidence of productivity or quality.

## WHR-590-2026-12-01: Claude Code Japan food catalogue v1 (#590)

Claude Code (`claude-opus-5-5`, session `a8edc589`) scoped app changes for the owner's trip to Japan, mapped what a Japanese label photo route would need (not built), then built the Japan food catalogue in its own worktree after the owner chose it:
- the contract and architecture gate (`docs/japan-food-catalogue-v1.md`), the licence check and the owner-approved download of the MEXT workbook (kept outside the repository);
- a standard-library projector with its tests, a 156-record reviewed selection with 591 aliases, and the `MEXTGenericFoodSearch` adapter, a Japan food market and `regional-source-order-v2`, with tests;
- one validator run and two blind reviews (invariant and defect), whose findings were folded (one source record dropped after an energy cross-check, misleading aliases removed, one reviewed override), then a second full gate run.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Trip scoping and label route mapping | 5,347,875 (5,186,606) | 161,183 | 27,052 | 5,374,927 | $2.83 |
| Catalogue contract, build, reviews and folds | 40,644,672 (40,046,424) | 597,848 | 176,667 | 40,821,339 | $15.24 |
| **Total** | 45,992,547 (45,233,030) | 759,031 | 203,719 | 46,196,266 | **$18.07** |

Method: `phase_usage.py --format claude --include-subagents` over this session, `--since 2026-12-01T20:04:38Z` (the owner's first message) and `--since 2026-12-01T20:35:32Z` (the owner's choice of the catalogue), both `--until 2026-12-01T22:15:40Z` (the owner's yes to delivery); the scoping row is the difference (exact USD 18.069608 and 15.2410448). The main session alone over the whole window is USD 12.5216996; the subagents' share is derived by subtraction. The cache-write tokens are part of the input figure.

Excluded: this edit, the commit, the pull request, the review at the PR head and any fold, hosted checks, the merge, any TestFlight build and the owner's device check.

Core rework: to be measured on the merge commit with `Tools/CoreRework/core_rework.py --merge SHA --categories --details` and reported on #590.

Pricing: `claude-opus-5-5` at the official Claude API rates recorded on 29 November 2026 (USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output), not rechecked on 1 December. This is an API-equivalent comparison under a Claude subscription, not a bill, and not evidence of productivity or quality.

## WHR-586-587-2026-12-01: Claude Code key validation on first use (#586) and automatic export offered in Release builds (#587)

Claude Code (`claude-opus-5-5`, session `3ce000f1`) did both changes from one boundary, on the owner's request of 1 December 2026 after the P4 device run on build 49:
- #587 (PR 588): Release turns the automatic export offer on, Debug keeps it off; boundary rule and fixtures, P3 and egress amendments; two blind invariant reviews, both folded. Done in the main session.
- #586 (PR 589): one implementation agent for the K1 amendment, the shared first-use key check and its four journeys, then one blind invariant review and one blind defect review (both NEEDS-WORK, minor), folded by the same agent with regression tests.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| #586 and #587 design, implementation, reviews and folds | 52,446,671 (50,488,301) | 1,957,804 | 209,137 | 52,655,808 | **$24.36** |

Method: `phase_usage.py --format claude --since 2026-12-01T19:55:59Z --until 2026-12-01T21:07:38Z --include-subagents` (exact USD 24.3589612; 1,862,045 5-minute and 95,759 1-hour cache writes). Every subagent is included. Split: the main session alone over the same window is USD 4.0087448 (13,123,818 tokens); the subagents' USD 20.35 is derived by subtraction, most of it the implementation agent. The cache-write tokens are part of the input figure. Both PRs share this one row; PR 588 carries none.

Excluded: this edit, the review of the fold at the PR 589 head, hosted checks, the merges, the TestFlight build 50 release and the owner's device check.

Pricing: `claude-opus-5-5` at the official Claude API rates checked on 29 November 2026 (USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output), not rechecked on 1 December. This is an API-equivalent comparison under a Claude subscription, not a bill, and not evidence of productivity or quality.

## WHR-593-2026-12-02-J0: Claude Code Japanese label photo contract (#593)

Claude Code (`claude-opus-5-5`, session `a8edc589`) wrote the J0 contract and architecture gate for Japanese label photos (`docs/label-photo-ai-japan-v1.md`):
- two research agents (a code map of every Taiwan-only point in the photo route, and the Consumer Affairs Agency labelling rules);
- the contract, a blind architecture gate (FAIL), a rewrite, a re-check (PASS WITH CHANGES) and the folded changes;
- the owner's decisions J1 to J8 and the E2 and E13 egress amendments, asked one at a time.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| J0 contract, research, gate and re-check | 17,924,916 (17,355,574) | 569,066 | 111,009 | 18,035,925 | **$8.76** |

Method: `phase_usage.py --format claude --include-subagents --since 2026-12-02T08:23:15Z --until 2026-12-02T09:05:29Z` (from the start of the work after the owner's request to the owner's "proceed autonomously"; exact USD 8.7648138; 493,371 5-minute and 75,695 1-hour cache writes). The cache-write tokens are part of the input figure.

Excluded: the internal TestFlight build 50 earlier the same session, this edit, the commit and the pull request, hosted checks and the merge.

Pricing: `claude-opus-5-5` at the official Claude API rates recorded on 29 November 2026 (USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output), not rechecked on 2 December. This is an API-equivalent comparison under a Claude subscription, not a bill, and not evidence of productivity or quality.

## WHR-593-2026-12-02-J1: Claude Code Japanese label photo core, records and contract 15 (#593)

Claude Code (`claude-opus-5-5`, session `a8edc589`) built J1 of `docs/label-photo-ai-japan-v1.md` through one implementation agent, resumed for each review fold:
- the Japan wire, mapping, gate, attention, serving policy, manifest codec, verifier, source admission, a salt conversion port and adapter, and food contract and store schema 15, with contract, tamper, end-to-end and an enumerated Confirm property test;
- folds of the J0 contract after four Codex (`gpt-6-astra`) reviews, then two Codex reviews of J1 and eleven whole-phase Codex re-reviews, each finding folded until a PASS at `667226d7`.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| J1 build, reviews and folds | 303,773,465 (293,123,357) | 10,648,800 | 567,148 | 304,340,613 | **$123.70** |

Method: `phase_usage.py --format claude --include-subagents --since 2026-12-02T09:05:29Z --until 2026-12-02T16:47:21Z` (exact USD 123.7003704; 10,487,631 5-minute and 161,169 1-hour cache writes). The main session alone over the same window is USD 11.211559; the implementation agent's share, about USD 112.49, is derived by subtraction and is dominated by cache reads of its growing context across thirteen resumed folds. The cache-write tokens are part of the input figure.

Excluded: the Codex reviews (a separate OpenAI subscription, not measured), this edit, the pushes, hosted checks and the merge.

Rework note: most of the cost is review-driven rework. The first build passed every local gate; the Codex rounds then found successive gaps between the reader, the Confirm builder and the reopen verifier, closed in the end by whole-string whitelists, explicit correction binding, per-rule reopen checks and a v1 simplification of serving bases (contract 12.1).

Pricing: `claude-opus-5-5` at the official Claude API rates recorded on 29 November 2026 (USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output), not rechecked on 2 December. This is an API-equivalent comparison under a Claude subscription, not a bill, and not evidence of productivity or quality.

## WHR-597-2026-12-02: Claude Code label photo route v3 on google-vertex/global (#597)

Claude Code (`claude-opus-5-5`, session `a8edc589`) found the delisting while starting the #593 J4 run, put the endpoint, cost and retention choices to the owner one at a time, and had one implementation agent build route v3, the caps, the retention check, the catalogue fixtures and the 17.23 amendment; then added the owner-approved privacy wording and its verbatim test after a Codex (`gpt-6-astra`) review asked for it.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Diagnosis, owner decisions and route v3 (with the implementation agent) | 23,252,365 (22,957,861) | 294,304 | 69,373 | 23,321,738 | $7.49 |
| Safety Retention follow-up, privacy wording, review and delivery (main session) | 22,042,807 (22,006,690) | 36,013 | 21,975 | 22,064,782 | $5.13 |
| **Total** | 45,295,172 (44,964,551) | 330,317 | 91,348 | 45,386,520 | **$12.62** |

Method: `phase_usage.py --format claude`, `--include-subagents --since 2026-12-02T20:14:47Z --until 2026-12-02T21:30:00Z` (exact USD 7.4895902), then the main session only `--since 2026-12-02T21:30:00Z --until 2026-12-02T22:40:02Z` (exact USD 5.129358). Both windows also contain main-session work on #593 J2 and J4 done alongside (reading run results, briefing that agent), which cannot be separated by time; the #593 J2 agent's own usage after 21:30 is excluded from this row. The cache-write tokens are part of the input figure.

Excluded: the Codex review (separate subscription), the J4 run's OpenRouter spend (recorded on #593), hosted checks and the merge.

## WHR-593-2026-12-02-J2: Claude Code Japanese label photo request path, J4 development run and tooling (#593)

Claude Code (`claude-opus-5-5`, session `a8edc589`) delivered J2 of `docs/label-photo-ai-japan-v1.md` through one implementation agent, resumed for each fold:
- the Japan instruction and wire schema, a format-selected request with pinned digests, format-specific response decoding, and a Japan mode for `Tools/LabelPhotoE13`;
- `acquire_off_japan.py` (adapted twice to Search-a-licious changes found live) and the owner-approved download of 20 Open Food Facts Japan photos (3.7 MB, kept outside the repository);
- the J4 development run, after #597 moved the route to `google-vertex/global`: 18 of 20 usable, 1 declined, 1 timed out, USD 0.447 charged on OpenRouter;
- two whitelist widenings the run found (当り and 当; more serving units), and five rounds of Codex (`gpt-6-astra`) findings on the evaluation tooling, which now fails closed on spend, output location and records.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| J2 build, download and run preparation | 39,299,228 (38,146,390) | 1,152,550 | 94,867 | 39,394,095 | $15.43 |
| J2 agent: whitelist and first tooling folds | 15,434,386 (14,489,775) | 944,501 | 37,342 | 15,471,728 | $8.37 |
| J4 report, tooling folds, gates and delivery | 46,890,216 (46,424,253) | 465,729 | 87,460 | 46,977,676 | $13.57 |
| **Total** | 101,623,830 (99,060,418) | 2,562,780 | 219,669 | 101,843,499 | **$37.37** |

Method: `phase_usage.py --format claude`: `--include-subagents --since 2026-12-02T18:45:47Z --until 2026-12-02T20:14:47Z` (exact USD 15.434016); the J2 agent's share of 21:30:00Z to 22:40:02Z, derived as that window with subagents (USD 13.497098) minus the main session alone (USD 5.129358, already in WHR-597-2026-12-02); and `--include-subagents --since 2026-12-02T22:40:02Z --until 2026-12-02T23:30:31Z` (exact USD 13.5692786). The window 20:14:47Z to 21:30:00Z is in WHR-597-2026-12-02. The last window also holds main-session work watching PR 599's checks, which cannot be separated by time. The cache-write tokens are part of the input figure.

Excluded: the Codex reviews (separate subscription), the OpenRouter spend of the J4 run (USD 0.447 charged, reported above, not an API-equivalent figure), hosted checks and the merge.

Pricing: `claude-opus-5-5` at the official Claude API rates recorded on 29 November 2026 (USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output), not rechecked on 2 December. This is an API-equivalent comparison under a Claude subscription, not a bill, and not evidence of productivity or quality.

## WHR-593-2026-12-03-J3: Claude Code Japanese label switch, wiring and Confirm (#593)

Claude Code (`claude-opus-5-5`, session `a8edc589`) delivered J3 of `docs/label-photo-ai-japan-v1.md` through a read-only planning agent and one implementation agent, resumed once to fold the reviews:
- the per-device "Japanese label" switch, the composition-root wiring of the Japan attempt, reader, Vision languages (ja-JP, en-US) and confirmation, a scripted Japanese fixture and an app-hosted journey test;
- Confirm with one resolution per value, the zero, estimate and not-stored notes, and Japan branches in the saved entry;
- folds from a blind invariant review, two Codex (`gpt-6-astra`) passes and three simulator journey passes: correction titles and units from the conversion target, a corrected salt row named as sodium, estimate notes including unread rows, "Seen on the photo" for unread rows, Confirm layout at accessibility text sizes, and the entry copy.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| J3 build, reviews, journey and folds | 87,865,566 (84,788,690) | 3,076,110 | 241,181 | 88,106,747 | **$37.41** |

Method: `phase_usage.py --format claude --include-subagents --since 2026-12-03T07:19:15Z --until 2026-12-03T08:40:15Z` (exact USD 37.405452). The planning agent started before the boundary; only its messages after it are counted. The cache-write tokens are part of the input figure. Work after 08:40:15Z (the final gates, this row, the push and the pull request) is not measured.

Excluded: the Codex reviews (separate subscription), the merge of PR 600 before the boundary, hosted checks and any merge of this phase.

Pricing: `claude-opus-5-5` at the official Claude API rates recorded on 29 November 2026 (USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output), not rechecked on 3 December. This is an API-equivalent comparison under a Claude subscription, not a bill, and not evidence of productivity or quality.

## WHR-LP-2026-12-03-READ-RULE: Claude Code label photo read first, name later, and Confirm action layout

Claude Code (`claude-opus-5-5`, session `a8edc589`) delivered two J3 follow-ups on the Label photo route:
- read first, name later (owner-approved amendment to `docs/label-photo-ai-prefill-v1.md`): Read label with AI no longer waits for a Name, which is never sent; a usable reading made with no name is held until a name is entered and Continue to Confirm is tapped, and is dropped with the photo, the crop or the Japanese label switch;
- Confirm row actions at the default text size: one line when they fit, otherwise the first action on its own line and the others side by side under it;
- folds from a blind invariant review (Adjust crop keeping a held reading, a superseded walk-record line) and a Codex (`gpt-6-astra`) defect review (two tests strengthened, one Japan held-reading test added); one simulator journey pass.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Read rule, action layout, reviews, journey and folds | 21,043,541 (20,617,746) | 425,551 | 59,929 | 21,103,470 | **$7.71** |

Method: `phase_usage.py --format claude --include-subagents --since 2026-12-03T20:49:37Z --until 2026-12-03T21:37:51Z` (exact USD 7.7136152). The cache-write tokens are part of the input figure. Work after 21:37:51Z (this row, the commit, the push and the pull request) is not measured.

Excluded: the Codex review (separate subscription), the build 52 upload and the #598 closure before the boundary, hosted checks and any merge of this change.

Pricing: `claude-opus-5-5` at the official Claude API rates recorded on 29 November 2026 (USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output), not rechecked on 3 December. This is an API-equivalent comparison under a Claude subscription, not a bill, and not evidence of productivity or quality.

## WHR-DOC-2026-12-03-ENTRY-COPY: Claude Code nutrition label entry copy table after J3

Claude Code (`claude-opus-5-5`, session `a8edc589`) brought the copy in `docs/nutrition-label-entry-v1.md` (3.1, 3.2, 6.2 and section 7) in line with the strings J3 shipped in `NutritionLabelEntryText`, which name Japanese labels and the Japanese label switch. It also looked at the Dependabot alerts on the pasted-text evaluation tool's lockfile and left the lockfile unchanged, because `FreezePinTests` pins it under D35.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Entry copy table and alert check | 2,497,117 (2,485,802) | 11,295 | 4,930 | 2,502,047 | **$0.69** |

Method: `phase_usage.py --format claude --include-subagents --since 2026-12-03T23:05:06Z --until 2026-12-03T23:06:05Z` (exact USD 0.6862004). The cache-write tokens are part of the input figure. Work after the boundary (this row, the commit, the push and the pull request) is not measured.

Excluded: hosted checks and any merge of this change.

Pricing: `claude-opus-5-5` at the official Claude API rates recorded on 29 November 2026 (USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output), not rechecked on 3 December. This is an API-equivalent comparison under a Claude subscription, not a bill, and not evidence of productivity or quality.

## WHR-272-2026-12-05: Claude Code re-log carries food details answers (#272)

Claude Code (`claude-opus-5-5`, a subagent of session `a8edc589`) checked #272 at `origin/main` 293cead6 and found the requested behaviour already shipped with the Confirm rules review (#470 rule 3). Recent foods, Favourites and recipe ingredient lines re-log a fill-only food details answer (for example Unfortified on a pasted label) as "Food details from your last entry", with no Fortification question. The change adds regression tests only: a contract suite replaying the issue's journey over every store harness, through `relogState`, the Favourites service and `ingredientState`, and an app-level route test through the composition root. A defensive guard in `carriedFill` was considered and dropped after the architecture gate, because no route reaches it and it would have changed quick add eligibility.

Unmeasured: the work ran as a subagent whose usage shares the parent session's transcript, so it cannot be separated from the other work in that session. Wall-clock boundary 2026-12-05T15:29:32Z to 2026-12-05T15:56:19Z (before the final gates, commit and pull request). No token figure is recorded rather than an estimate.

Excluded: the Codex review (separate subscription), hosted checks and any merge of this change.

## WHR-373-2026-12-05: Claude Code fat parts in the Food Log day summary (#373)

A Claude Code subagent (`claude-opus-5-5`, session `a8edc589`, agent `a0f1d02a1424db37f`) delivered #373 on `feat/373-saturated-fat-strip`: saturated, monounsaturated and polyunsaturated fat as their own rows under the Food Log totals strip (phase 4 decision F12), each the day's stated total with the strip's known-minimum and unknown rules and no derived unsaturated figure. It also ran the validation gates, one blind invariant review (folded: a stronger test assertion, and the phase 4 spec's row order and strip note) and a Codex (`gpt-6-astra`) defect review (its one finding, asserting the rows from the hosted accessibility tree, was tried and dropped because the hosted SwiftUI tree exposed no labels without an accessibility client; the attached renders remain the visual evidence).

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Design, code, tests, gates, reviews and folds | 20,805,085 (20,513,932) | 290,873 | 69,583 | 20,874,668 | **$6.95** |

Method: `phase_usage.py --format claude --since 2026-12-05T15:29:33Z --until 2026-12-05T16:05:34Z` on the delivery agent's transcript (exact USD 6.3188974) and on the invariant reviewer's transcript (exact USD 0.631034), summed (USD 6.9499314). The cache-write tokens are part of the input figure. Work after 16:05:34Z (this row, the commit, the push and the pull request) is not measured.

Excluded: the Codex reviews (separate subscription), the orchestrating session's own messages, hosted checks and any merge of this change.

Pricing: `claude-opus-5-5` at the official Claude API rates recorded on 29 November 2026 (USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output), not rechecked on 5 December. This is an API-equivalent comparison under a Claude subscription, not a bill, and not evidence of productivity or quality.

## WHR-344-2026-12-05: Claude Code food intake summary v8 (#344)

A Claude Code subagent (`claude-opus-5-5`, session `a8edc589`, agent `ad35c15c04267352c`) delivered #344 on `feat/344-food-summary-v7`: `food-intake-summary-v8`, in which only a contribution that adds a known amount marks a day total as including estimates (owner decision of 5 December 2026; v8 because recipes v1 had already published v7). It wrote the contract and architecture gate (`docs/food-intake-summary-v8.md`), ran the read-only architecture gate (PASS WITH CHANGES, nine findings folded), implemented the rule, the per-schema admission, the version-aware recipe parity and the frozen goldens, ran the validation gates, a blind invariant review (PASS, two findings folded) and a Codex (`gpt-6-astra`) defect review (one test gap folded).

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Design, gate, code, tests, gates, reviews and folds | 38,831,481 (38,029,128) | 801,939 | 144,078 | 38,975,559 | **$14.50** |

Method: `phase_usage.py --format claude --since 2026-12-05T23:16:00Z --until 2026-12-06T00:06:32Z` on the delivery agent's transcript (exact USD 11.9939836), the architecture gate's (USD 1.3808714) and the invariant reviewer's (USD 1.1238816), summed (USD 14.4987366). The cache-write tokens are part of the input figure. Work after 00:06:32Z (this row, the final gate rerun, the push and the pull request) is not measured.

Excluded: the Codex review (separate subscription), the orchestrating session's own messages, hosted checks and any merge of this change.

Pricing: `claude-opus-5-5` at the official Claude API rates recorded on 29 November 2026 (USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output), not rechecked on 5 December. This is an API-equivalent comparison under a Claude subscription, not a bill, and not evidence of productivity or quality.

Feature cost and rework: the whole feature is this one window (USD 14.50 API-equivalent, measured as above). Rework cannot be measured with `Tools/CoreRework/core_rework.py` until the pull request merges; at the pull request head the change against `main` is 63 files, +766 / -152: production 10 files (+119 / -67, mostly the summary rule, the shape rule and recipe parity, plus comment edits), tests 17 files (+494 / -61, two new suites) and docs and fixtures 35 files (+151 / -24, with ten frozen goldens added byte for byte). No settled domain rule other than the estimate flag was changed, and nothing persisted changed.


## WHR-610-2026-12-06: Claude Code OpenRouter key verification (#610)

A Claude Code subagent (`claude-opus-5-5`, session `a8edc589`, agent `aa89ac9f6f0c0512a`) delivered #610 on `feat/610-openrouter-key-verify`. Adding or replacing the web lookup key now sends one fixed-text call to each model endpoint the composed lookup uses, and the key is saved only when every call works. The change also adds Verify saved key, a new OpenRouter use `keyVerification`, its egress row, policy entry and contract amendment, and the owner's scope change to verify before saving. The agent ran the read-only architecture gate (CONCERNS, five findings folded before code), implemented and tested the change, ran a blind invariant review (PASS, two Low findings folded) and two Codex (`gpt-6-astra`) defect reviews (four findings, then one, all folded), and ran the validation gates.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Design, gate, code, tests, gates, reviews and folds | 37,821,482 (36,046,230) | 1,774,886 | 134,219 | 37,955,701 | **$18.77** |

Method: `phase_usage.py --format claude --since 2026-12-06T01:35:00Z --until 2026-12-06T02:58:00Z`, run separately on three transcripts and summed (USD 18.7695200): the delivery agent (exact USD 17.6495946), the architecture gate (USD 0.4903530) and the invariant reviewer (USD 0.6295724). The cache-write tokens are part of the input figure, and all cache writes were 5-minute writes. Not measured: work after 02:58:00Z, which covers this row, the last app test gate, the push and the pull request.

Excluded: the two Codex reviews (separate subscription), the orchestrating session's own messages, including relaying the owner's two decisions, hosted checks and any merge of this change.

Pricing: `claude-opus-5-5` at the official Claude API rates recorded on 29 November 2026 (USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output). These rates were not rechecked on 6 December. The figure is an API-equivalent comparison under a Claude subscription, not a bill, and is not evidence of productivity or quality.

Feature cost and rework: the whole feature is this one window (USD 18.77 API-equivalent, measured as above). `Tools/CoreRework/core_rework.py` cannot measure rework until the pull request merges. At the code head the change against `main` is 21 files, +1,322 / -58:

- **Production:** 9 files (+552 / -50). Three are new files: the pure verification types and port, the provider extension, and the copy and result section. The view model gains the verify-before-save and Verify flows. The provider's `request()` now takes its use explicitly. One shared request builder serves both the lookup and the check. The transport and attempt classify every non-200 status before any body check.
- **Tests:** 7 files (+632 / -8), with three new suites.
- **Configuration and boundary script:** 2 files (+6).
- **Docs:** 4 files (+132).

The seam was easy to add because `OpenRouterFoodProvider` already held the routes and the gate. The friction was the use inferred from the path and a status-losing error classification, both repaired here. Nothing persisted changed.

## WHR-379-2026-12-06: Claude Code Add food route tap guard (#379)

A Claude Code subagent (`claude-opus-5-5`, session `a8edc589`, agent `a6562b44f6e6d0e9e`) delivered #379 on `fix/379-add-food-tap-guard`. Following the owner's decision of 6 December 2026, Add food's route rows ignore taps for half a second after the screen appears, so a second tap carried over from Home's Add food row cannot open Paste food list. The guard is a pure presentation type with one named window constant and an injectable monotonic clock; the layout is unchanged. The agent ran the validation gates, a blind invariant review (PASS, one Low test-coverage finding answered with a simulator check) and a Codex (`gpt-6-astra`) defect review (no confirmed defects, the same Low finding), and checked the two-tap repro in the simulator.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Code, tests, gates, reviews and simulator check | 6,532,281 (6,111,240) | 420,899 | 27,709 | 6,559,990 | **$3.88** |

Method: `phase_usage.py --format claude --since 2026-12-06T10:22:45Z --until 2026-12-06T11:08:22Z`, run on the delivery agent's transcript (exact USD 3.6217288) and on the invariant reviewer's (USD 0.2597622), summed (USD 3.8814910). The cache-write tokens are part of the input figure, and all cache writes were 5-minute writes. Not measured: work after 11:08:22Z, which covers this row, the push and the pull request.

Excluded: the Codex review (separate subscription), the orchestrating session's own messages, hosted checks and any merge of this change.

Pricing: `claude-opus-5-5` at the official Claude API rates recorded on 29 November 2026 (USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output). These rates were not rechecked on 6 December. The figure is an API-equivalent comparison under a Claude subscription, not a bill, and is not evidence of productivity or quality.

## WHR-502-2026-12-06: Claude Code Confirm column choice proposal (#502)

A Claude Code subagent (`claude-opus-5-5`, session `a8edc589`, agent `a911565a40cbd79f8`) wrote the docs-only UX proposal for #502 on `docs/502-confirm-column-choice`: `docs/confirm-column-choice-v1.md` (problem, what the readers already extract, states, copy, accessibility, architecture gate, record and export effects, phases and five owner questions) and a wireframe at default and accessibility text sizes. It ran one blind invariant review (PASS WITH CHANGES; every finding folded). No production code.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Research, proposal, wireframe, review and fold | 5,139,586 (4,895,772) | 243,702 | 54,137 | 5,193,723 | **$3.28** |

Method: `phase_usage.py --format claude --since 2026-12-06T10:22:45Z`, run separately on two transcripts and summed (USD 3.2808524): the proposal agent (exact USD 2.421166, measured at 10:33:39Z) and the invariant reviewer (USD 0.8596864). The cache-write tokens are part of the input figure, and all cache writes were 5-minute writes. Not measured: work after 10:33:39Z, which covers this row, the commit, the push and the pull request.

Excluded: the orchestrating session's own messages, hosted checks and any merge of this change.

Pricing: `claude-opus-5-5` at the official Claude API rates recorded on 29 November 2026 (USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output), not rechecked on 6 December. The figure is an API-equivalent comparison under a Claude subscription, not a bill, and is not evidence of productivity or quality.

## WHR-611-2026-12-06: Claude Code OpenRouter route canary proposal (#611)

A Claude Code subagent (`claude-opus-5-5`, session `a8edc589`, agent `aa413869cc174c9ea`) wrote the #611 decision documents on `docs/611-route-canary-proposal`, documents only. They cover the routes the app composes, read from source; the fixed probe text; adapter-owned probe definitions run by a Swift executable, with parity tests; egress terms RC1 to RC8, mirrored as a proposed note in the egress record; a cost estimate with prices checked on the day; a recommended credit limit; and the owner's key and secret steps. It ran one blind invariant review (NEEDS-WORK, three Medium and five Low wording findings, all folded).

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Source reading, price check, documents, review and folds | 6,587,518 (6,326,845) | 260,543 | 54,054 | 6,641,572 | **$3.65** |

Method: `phase_usage.py --format claude --since 2026-12-06T10:22:45Z`, read at 10:33:44Z, run separately on two transcripts and summed (USD 3.6496840): the delivery agent (USD 2.6863874) and the invariant reviewer (USD 0.9632966). The cache-write tokens are part of the input figure, and all cache writes were 5-minute writes. Not measured: work after 10:33:44Z, which covers this row, the push and the pull request.

Excluded: the orchestrating session's own messages, the web page fetches' own model use, and hosted checks.

Pricing: `claude-opus-5-5` at the official Claude API rates recorded on 29 November 2026 (USD 4/M base input, 5/M 5-minute cache write, 0.20/M cache read, 20/M output). These rates were not rechecked on 6 December. The figure is an API-equivalent comparison under a Claude subscription, not a bill, and is not evidence of productivity or quality.

Feature cost and rework: this is the design window only; the implementation is not started. The change is 4 documentation files and no code.

## WHR-502-P1-2026-12-07: Claude Code Confirm column choice P1, Read from row (#502)

A Claude Code subagent (`claude-opus-5-5`, session `a8edc589`, agent `a6b18332a8b1c29ca`) delivered phase P1 of #502 on `feat/502-confirm-read-from-p1`: `LabelColumnOptions` and the column formatter, a read-only Read from row on every label route, the opening unit following the stored column (decision 2, the C8 amendment in force), re-log with the saved column and no switch, contract, view-model and render tests, and dated documentation amendments. No persisted change. It ran four blind invariant reviews and six Codex defect reviews, folding the sound findings; the work was resumed once after the machine slept.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Implementation, tests, gates, simulator check, reviews and folds | 63,690,139 (61,375,422) | 2,314,003 | 194,653 | 63,884,792 | **$27.74** |

Method: `phase_usage.py --format claude --since 2026-12-07T00:47:31Z`, run separately on five transcripts and summed (USD 27.7410154): the delivery agent (USD 24.2671134, read at 14:28:56Z) and the four invariant reviewers (agents `a2cf73fa9d7d56785` USD 1.431245, `a7fd2a64a679f59d9` USD 0.6025844, `a113c978296cb7a22` USD 0.7555964 and `a8ef03a17f19ed9d0` USD 0.6844762). The cache-write tokens are part of the input figure, and all cache writes were 5-minute writes. Not measured: the delivery agent's work after 14:28:56Z (this row's update, the push and the pull request) and the six Codex reviews, which ran outside these transcripts.

Excluded: the orchestrating session's own messages, the Codex reviews' model use and hosted checks.

Pricing: `claude-opus-5-5` at the official Claude API rates recorded on 29 November 2026 (USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output), not rechecked on 7 December. The figure is an API-equivalent comparison under a Claude subscription, not a bill, and is not evidence of productivity or quality.

Feature cost and rework: the phase took five review rounds that each found a presentation defect in how serving weights are worded (small weights, approximate and range sizes, unlocated serving lines, the selected header, an uncorrected approximate selected serving); none touched stored data. The long FoodLedgerKit runs on this machine (about 2.5 hours for one full run while other sessions shared the build) were the main time cost.

## WHR-502-P2-2026-12-08: Claude Code Confirm column choice P2, column switch on pasted text (#502)

A Claude Code subagent (`claude-opus-5-5`, session `a8edc589`, agent `ab817e9f5348d15dd`) delivered phase P2 of #502 on `feat/502-column-switch-p2`: the architecture gate (contract section 15), manifest `pasted-nutrition-label-v3` with its verification, the per-column usability rule, the column converter port and adapter, the switch control, ask-first dialog, amount rule and copy on the pasted text route, the cross-surface Read from line, contract, view-model and app-hosted simulator tests, and the reader v3 and UK freeze re-pins. The work was resumed once after the context was compacted. Two blind reviews (a Codex defect review and the invariant reviewer, run by the orchestrating session at `af2a6b9f`) found six items, folded in a second commit with tests; the fresh reviews at `7c305095` found one Low, folded in a third.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Gate, implementation, tests, gates and review folds | 70,096,591 (69,437,564) | 658,399 | 210,752 | 70,307,343 | **$21.40** |

Method: `phase_usage.py --format claude --since 2026-12-08T00:07:25Z` on the delivery agent's transcript, read at 01:52:16Z (USD 21.3970598). The cache-write tokens are part of the input figure, and all cache writes were 5-minute writes. Not measured: the delivery agent's work after 01:52:16Z (this row's update and the commit) and the two reviews, which ran outside this transcript.

Excluded: the orchestrating session's own messages, reviews run outside this transcript and hosted checks.

Pricing: `claude-opus-5-5` at the official Claude API rates recorded on 29 November 2026 (USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output), not rechecked on 8 December. The figure is an API-equivalent comparison under a Claude subscription, not a bill, and is not evidence of productivity or quality.

Feature cost and rework: the persisted change is one new manifest version written only on a switch; unswitched saves keep today's bytes. Rework in the phase came from two freeze tests (reader v3 and UK) that pin the shared application files, which needed recorded re-pins, from two P1 render expectations that the switch control replaced, and from six review findings (an unparsable amount erased silently, an unattributable serving-size correction offered, a stale column note, accumulating Developer tools lines, unguarded dialog confirmation, and an undocumented flags decision); none touched stored bytes. The long FoodLedgerKit runs remained the main time cost.

## WHR-502-P3-2026-12-08: Claude Code Confirm column choice P3, column switch on label photos (#502)

A Claude Code subagent (`claude-opus-5-5`, session `a8edc589`, agent `a7b128b61f8de8ba0`) delivered phase P3 of #502 on `feat/502-column-switch-p3`: the architecture gate (contract section 16) and the photo contract notes, manifests `label-photo-ai-v2` and `label-photo-ai-japan-v2` written only on a switch with strict verification, the photo check reset, the switched serving reader that calls the frozen serving policies, the shared switching source protocol so both photo routes reuse the P2 dialog, amount rule and copy, the cleared-checks sentence, the Developer tools line, contract, view-model and app-hosted simulator tests. The work was resumed once after the context was compacted. Blind reviews by the orchestrating session at `9d2cf139` (invariant reviewer PASS; a Codex defect review with two defects) were folded in a third commit with regression tests: a sparse starting photo column could not be returned to, and the Developer tools column line went stale after a serving-size correction (on both the photo and pasted routes).

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Gate, implementation, tests, gates and review folds | 53,607,460 (52,297,249) | 1,309,691 | 220,463 | 53,827,923 | **$21.42** |

Method: `phase_usage.py --format claude --since 2026-12-08T04:33:13Z` on the delivery agent's transcript, read at 05:52:21Z (USD 21.4192448). The cache-write tokens are part of the input figure, and all cache writes were 5-minute writes. Not measured: the delivery agent's work after 05:52:21Z (this row's update and the commit) and the two reviews, which ran outside this transcript.

Excluded: the orchestrating session's own messages, reviews run outside this transcript and hosted checks.

Pricing: `claude-opus-5-5` at the official Claude API rates recorded on 29 November 2026 (USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output), not rechecked on 8 December. The figure is an API-equivalent comparison under a Claude subscription, not a bill, and is not evidence of productivity or quality.

Feature cost and rework: the persisted change is one new manifest version per photo route, written only on a switch; unswitched saves keep today's bytes (pinned by golden digests) and no frozen photo file changed, so the switched serving reader and the v2 codecs sit beside the frozen ones rather than inside them. Rework in the phase came from the package boundary check (a shared test fixture built a prepared image, moved into the test targets, and an explicit Foundation import in presentation) from test fixtures that needed the Japan release request and a stored attachment, and from the two review findings (the starting column's usability on the photo routes, recorded as 16.9, and the diagnostic refresh); none touched stored bytes. The long FoodLedgerKit runs remained the main time cost.

## WHR-502-P4-2026-12-08: Claude Code Confirm column choice P4, simulator journey walk and serving caption (#502)

The orchestrating Claude Code session (`claude-opus-5-5`, session `a8edc589`) ran phase P4 of #502 on `fix/502-column-switch-p4`: a `journey-qa` walk in the iPhone 17 Pro simulator across pasted text (headed and unheaded), the Taiwan label photo through the scripted transport and the Japan photo route, recorded in contract section 17. The walk found one defect against the contract, the missing "1 serving = 30 g" caption under an amount in servings, which was fixed with tests. Blind reviews: the invariant reviewer passed; Codex defect reviews found three successive issues in the fix (an approximate serving size shown as exact, a corrected serving size keeping "about", and "about" depending on a per-serving column being printed), all folded with regression tests; the Japan constructors now also pass the correction flag, for consistency only (the Japan weight rule never reads it, and no Japan test covers it). The fourth review was clean.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Journey walk, caption fix, review folds and gates | 48,156,789 (46,737,800) | 1,418,341 | 120,663 | 48,277,452 | **$19.12** |

Method: `phase_usage.py --format claude --since 2026-12-08T12:01:32Z --include-subagents` on the orchestrating session's transcript, read at 13:07:56Z (USD 19.123632). It includes the journey-qa walk, three validator runs (two stopped early because a fold made them stale), the invariant reviewer and the session's own work. The cache-write tokens are part of the input figure; 1,328,836 were 5-minute writes and 89,505 1-hour writes. Not measured: the four Codex reviews, which ran outside this transcript, and this row's edit, the commit, push and PR after 13:07:56Z.

Excluded: Codex usage, hosted checks and the owner's device check, which has not run.

Pricing: `claude-opus-5-5` at the official Claude API rates recorded on 29 November 2026 (USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output), not rechecked on 8 December. The figure is an API-equivalent comparison under a Claude subscription, not a bill, and is not evidence of productivity or quality.

Feature cost and rework: presentation only; no stored value, manifest, rule or schema changes. `LabelColumnOptions` gains two derived properties (the correction flag and the approximate printed serving), so the caption and the "Read from" row read one source of truth for "about". Rework came from the three review rounds on the "about" rule, each a narrower edge case of 14.6; the stale gate runs cost time but no code. Four Low walk findings are recorded in section 17 and left for separate changes.

## WHR-621-2026-12-09: Claude Code automatic export false sign-in and folder blocks (#621)

The orchestrating Claude Code session (`claude-opus-5-5`, session `a8edc589`) fixed #621 on `fix/621-automatic-export-false-blocks`. The owner reported automatic Drive uploads stopping although Google stayed connected. Drive showed a 28-hour gap and a missing full-day upload, and the device showed "Folder changed; confirm automatic export again" with the same account and folder. The trace found two departures from the spec 6.1 table. First, the automatic token provider never restored a saved session that was not yet in memory, so a background run reported `credentials(.missing)` and blocked on sign-in. Second, the adapter turned a locked Keychain read of the binding into a destination block. The fix restores the session first (a locked Keychain waits), passes a token provider's lock through the Drive coordinator, tells a locked or unreadable binding store apart from a missing reference, and shows a saved but unchecked account as "Saved on this device". The spec gains a #621 amendment under its outcome table. Blind reviews: the invariant reviewer gave PASS WITH CHANGES with two Lows (the account wording was folded; a corrupt binding document has no recovery path, which predates this change and is left as a possible follow-up). Codex found no correctness bugs and one Low on test wiring, which was folded; its review of the fold was clean.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Trace, fix, review folds and gates | 17,901,626 (17,719,872) | 181,538 | 54,837 | 17,956,463 | **$5.80** |

Method: `phase_usage.py --format claude --since 2026-12-08T21:47:04Z --include-subagents` on the orchestrating session's transcript, read at 22:12:09Z (USD 5.8042294). It includes the code trace, the validator run, the invariant reviewer and the session's own work. The cache-write tokens are part of the input figure; 96,551 were 5-minute writes and 84,987 1-hour writes. Not measured: the two Codex reviews, which ran outside this transcript, and this row's edit, the commit, push and PR after 22:12:09Z. The Drive and screenshot diagnosis before the boundary is not in this row.

Excluded: Codex usage, hosted checks and a device check, which has not run.

Pricing: `claude-opus-5-5` at the official Claude API rates recorded on 29 November 2026 (USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output), not rechecked on 9 December. The figure is an API-equivalent comparison under a Claude subscription, not a bill, and is not evidence of productivity or quality.

Feature cost and rework: no stored format, queue model, consent rule or egress change. The token provider and the binding read each gained one small, tested decision, and the coordinator one pass-through. Rework was limited to the two review folds. The re-confirm sheet still starts with both files off (owner decision P0-Q1); already stuck devices still need one re-confirm after updating.

## WHR-620-2026-12-09: Claude Code CI timing step retry (#620)

The orchestrating Claude Code session (`claude-opus-5-5`, session `a8edc589`) fixed #620 on `fix/620-ci-timing-retry`. The "Collect workflow step timings" step ran under `set -euo pipefail`, so a single GitHub API error (HTTP 502 twice on PR 619) ended the step and failed "Build and test" after every test had passed. A failed `gh api` call now counts as one unsuccessful attempt, the back-off grows from 5 to 30 seconds over five attempts, and the step still exits 1 when every attempt fails, so a missing timing record still shows. Checked locally by running the step's script against a fake `gh` that fails 0, 2, 4 and 5 times (the first three pass, the last fails as intended), plus `actionlint`. Codex review of the diff found no defects. CI then showed a second cause: after two runner-starved attempts, the third ran and `BackgroundExportDiagnosticTests.testABudgetCancelledReadDoesNotThrottleTheNextOpportunity` failed and hung until the 30-minute job limit. The test fired the fake clock before the budget's sleep was armed, so the gated read was never cancelled; the two other tests in the file already wait for the sleeper. The test now waits for it too, and opens the gate before its second call, so a failed wait fails instead of hanging (a Codex P2, folded; its re-review was clean). Twenty local runs of the diagnostic suite passed. The invariant reviewer was skipped: the change touches CI and one test only, with no product rule, contract or egress.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Fix, local simulation, flaky test fix and reviews | 4,350,161 (4,321,309) | 28,766 | 15,324 | 4,365,485 | **$1.40** |

Method: `phase_usage.py --format claude --since 2026-12-09T14:15:15Z --include-subagents` on the orchestrating session's transcript, read at 16:04:44Z. The cache-write tokens are part of the input figure and were all 1-hour writes. Not measured: the three Codex reviews, which ran outside this transcript, and this row's edit, the commit and push after 16:04:44Z.

Excluded: Codex usage and hosted checks.

Pricing: `claude-opus-5-5` at the official Claude API rates recorded on 29 November 2026 (USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output), not rechecked on 9 December. The figure is an API-equivalent comparison under a Claude subscription, not a bill, and is not evidence of productivity or quality.

Feature cost and rework: one workflow step and one test changed; no app code, stored format or rule. Rework was the one review fold.

## WHR-624-2026-12-10: Claude Code FoodLedgerKit contract tests east of UTC (#624)

The orchestrating Claude Code session (`claude-opus-5-5`, session `a8edc589`) fixed #624 on `fix/jst-test-timezone`. On a machine east of UTC, 14 assertions failed in three FoodLedgerKit contract tests (two recipe tests and one Confirm enrichment export test). The tests built `FoodConfirmationService` without a calendar, so it used the device calendar, and the fixture time (22:13 UTC on 14 November 2023) is already the 15th in Tokyo. The tests now pass the calendar they already assume: the recipe fixtures' London calendar and a new UTC `LedgerFixtures.calendar` for the Open Food Facts estimate service helper. The app's device-calendar default is unchanged and correct. Evidence: the contract target passed (856 tests, 0 failures) under `TZ=Asia/Tokyo`, `America/Los_Angeles` and `Europe/London`; the verbatim FoodLedgerKit gate on this JST machine passed every contract test but had 5 failures in `FoodLabelPhotoCaptureTests`, each an `e5rtError` from the on-device Vision runtime, and that target then passed on its own (98 tests, 0 failures), as it had in two earlier full runs the same day. The boundaries gate passed. Codex review found no defects. The invariant reviewer was skipped: the change is test-only, with no product rule, contract or egress.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Reproduce, fix, time-zone runs and review | 5,798,488 (5,633,125) | 165,291 | 11,585 | 5,810,073 | **$2.68** |

Method: `phase_usage.py --format claude --since 2026-12-10T08:17:25Z --include-subagents` on the orchestrating session's transcript, read at 10:22:39Z. The cache-write tokens are part of the input figure and were all 1-hour writes. Not measured: the Codex review, which ran outside this transcript, and this row's edit, the commit, push and PR after 10:22:39Z.

Excluded: Codex usage and hosted checks.

Pricing: `claude-opus-5-5` at the official Claude API rates recorded on 29 November 2026 (USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output), not rechecked on 10 December. The figure is an API-equivalent comparison under a Claude subscription, not a bill, and is not evidence of productivity or quality.

Feature cost and rework: three test files; no app code, stored format or rule. No rework.

## WHR-626-2026-12-10: Claude Code Build and test time limit (#626)

The orchestrating Claude Code session (`claude-opus-5-5`, session `a8edc589`) fixed #626 on `fix/626-build-and-test-time-limit`. Successful "Build and test" runs took 17 to 29 minutes across 20 recent runs against a 30-minute job limit, and on PR 625 a slow runner hit the limit with every test passing. The latest successful test step spent about 7 minutes compiling and 15 minutes running 1,095 tests. The job limit is now 45 minutes, and the test step turns on XCTest per-test time limits (`-test-timeouts-enabled YES`, 180 seconds each; the slowest test takes 64 seconds and none sets its own allowance), so a hung test fails in about 3 minutes and names itself instead of using up the job. Evidence: a temporary hanging test, run alone with a 60-second allowance, failed with "exceeded execution time allowance of 1 minute" and was then removed; `actionlint` and `git diff --check` clean. Codex review found no defects. The invariant reviewer was skipped: the change touches CI only, with no product rule, contract or egress.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Measure, fix, hang probe and review | 2,159,491 (2,148,544) | 10,925 | 6,993 | 2,166,484 | **$0.66** |

Method: `phase_usage.py --format claude --since 2026-12-10T11:53:11Z --include-subagents` on the orchestrating session's transcript, read at 12:00:58Z. The cache-write tokens are part of the input figure and were all 1-hour writes. Not measured: the Codex review, which ran outside this transcript, and this row's edit, the commit, push and PR after 12:00:58Z.

Excluded: Codex usage and hosted checks.

Pricing: `claude-opus-5-5` at the official Claude API rates recorded on 29 November 2026 (USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output), not rechecked on 10 December. The figure is an API-equivalent comparison under a Claude subscription, not a bill, and is not evidence of productivity or quality.

Feature cost and rework: one workflow job changed; no app code, stored format or rule. No rework. Making the suite faster (parallel testing, cheaper rendering tests) is left as a separate change.

## WHR-628-2026-12-11: Claude Code corrupt binding document recovery (#628)

The orchestrating Claude Code session (`claude-opus-5-5`, session `a8edc589`) fixed #628 on `fix/628-corrupt-binding-recovery`. A corrupt background-export binding document had no way out: every run read it as `blocked(.internal)`, Retry read it again, and Turn on failed with "Unlock your iPhone and try again" because adding the binding loaded the document first. The owner chose to keep the `internal` read and repair on the person's confirmation. Turn on now retains held queue items whose binding reference the document does not hold (all of them, when it is corrupt) for "Check pending uploads", removes replaceable ones and clears their tracks' `pendingOther`, then replaces only a corrupt document (never one of another `binding_version`), writes consent and clears `internal` as well as `destination`, reporting a failed clear. A new `ExportQueueTransaction.retainedForCheck` keeps those payloads under the existing reset file name, so there is no format change, and "Check pending uploads" clears `pendingOther` for a settled retained payload's day and kind before removing it. The spec gains an amendment under 6.1. Evidence: all seven gates passed (FoodLedgerKit 856 XCTest and 145 Swift Testing, boundaries, DriveExportKit 46, BackgroundExportKit 90 plus file-queue tests after one test fix, analyze, app tests, `git diff --check`). Three rounds of blind invariant review (FAIL, FAIL, then PASS WITH CHANGES) and four Codex passes; every sound finding was fixed, including a shared port contract case for the new field.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Investigate, fix, three review rounds and gates | 31,028,873 (30,485,455) | 543,094 | 119,780 | 31,148,653 | **$12.05** |

Method: `phase_usage.py --format claude --since 2026-12-10T21:02:58Z --include-subagents` on the orchestrating session's transcript, read at 2026-12-10T21:42:08Z. The cache-write tokens are part of the input figure: 264,116 were 5-minute writes and 278,978 1-hour writes. Not measured: the Codex reviews, which ran outside this transcript, and this row's edit, the commit, push and PR after 21:42:08Z.

Excluded: Codex usage and hosted checks.

Pricing: `claude-opus-5-5` at the official Claude API rates recorded on 29 November 2026 (USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output), not rechecked on 11 December. The figure is an API-equivalent comparison under a Claude subscription, not a bill, and is not evidence of productivity or quality.

Feature cost and rework: one queue port field with both implementations and a shared contract case, a coordinator method, one binding store method and the Turn on order; no stored format change. Rework: two review rounds redesigned where orphaned held items go (first forgotten-folder retention, then checkable retention with `pendingOther` clears). Accepted Low: a readable but unwritable empty queue can let the document be replaced before the consent write fails; the next confirmation recovers. Open owner question: a document of another `binding_version` still shows the unlock message, as before.

## WHR-630-2026-12-11: Claude Code newer-version binding message (#630)

The orchestrating Claude Code session (`claude-opus-5-5`, session `a8edc589`) fixed #630 on `fix/binding-newer-version-message`, a follow-up to #628. Turn on over a binding document of another `binding_version` refused it, correctly, but said "Unlock your iPhone and try again", which unlocking cannot fix. The owner agreed a clear message, and Turn on now says "Automatic export was set up by a newer version of the app. Update the app and try again" in that case, at both places the document is read; every other failure keeps the unlock message, and nothing is written or replaced. The #628 amendment in `docs/background-export-v1.md` says so. Evidence: all seven gates passed (FoodLedgerKit 856 XCTest, boundaries, DriveExportKit 46, BackgroundExportKit 90, analyze, app tests, `git diff --check`); a model test covers the newer-version message and a locked Keychain keeping the unlock message. A blind invariant review (PASS WITH CHANGES) found the helper had been placed between `@discardableResult` and `turnOn`, detaching that attribute and the doc comment, plus two wording points and the lock test gap; all fixed. Codex review found no defects. This row also corrects the read time in WHR-628-2026-12-11 to 2026-12-10T21:42:08Z (UTC; the 11th was the local date).

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Message, test, review and gates, with interleaved blog work | 21,824,087 (21,183,253) | 640,546 | 102,040 | 21,926,127 | **$10.13** |

Method: `phase_usage.py --format claude --since 2026-12-11T04:42:47Z --include-subagents` on the orchestrating session's transcript, read at 05:22:01Z. The cache-write tokens are part of the input figure: 422,907 were 5-minute writes and 217,639 1-hour writes. The window also holds work outside this repository done in the same session (merging PR 629, recording a device result, and drafting and fact-checking a blog post, including two research subagents), so this figure overstates #630 and is a ceiling, not its cost. Not measured: the Codex review, and this row's edit, the commit, push and PR after 05:22:01Z.

Excluded: Codex usage and hosted checks.

Pricing: `claude-opus-5-5` at the official Claude API rates recorded on 29 November 2026 (USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output), not rechecked on 11 December. The figure is an API-equivalent comparison under a Claude subscription, not a bill, and is not evidence of productivity or quality.

Feature cost and rework: one copy string, one message helper, one test and a spec sentence; no format or rule change. Rework: one review fold (attribute placement and test).

## WHR-632-2026-12-13-U0: Claude Code UK English label photo contract (#632)

Claude Code (`claude-opus-5-5`, session `21c1c5c5`, started from another session) wrote the U0 contract for UK English label photos (`docs/label-photo-ai-uk-v1.md`):
- two research agents (a code map of every Taiwan and Japan assumption in the photo route, and the GB nutrition labelling rules);
- the contract, a blind architecture gate (PASS WITH CHANGES), the folded changes, a blind re-check (PASS WITH CHANGES) and its folded changes;
- the owner's decisions U1 to U10 and the E2 and E13 amendments listed as open questions; none decided in this window (the owner decided all ten afterwards, outside the measured window).

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| U0 contract, research, gate and re-check | 16,015,804 (15,413,667) | 601,845 | 115,547 | 16,131,351 | **$9.02** |

Method: `phase_usage.py --format claude --include-subagents --since 2026-12-12T20:25:50Z` (UTC, from the session's first message to the measurement before this edit; exact USD 9.0188804; 396,907 5-minute and 204,938 1-hour cache writes). The cache-write tokens are part of the input figure.

Excluded: this edit, the commit and the pull request, the owner's decisions asked afterwards, the session that started this one, and hosted checks.

Pricing: `claude-opus-5-5` at the official Claude API rates recorded on 29 November 2026 (USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output), not rechecked on 13 December. This is an API-equivalent comparison under a Claude subscription, not a bill, and not evidence of productivity or quality.

## WHR-632-2026-12-13-U1: Claude Code UK English label photo core, records and contract 16 (#632)

Claude Code (`claude-opus-5-5`, session `21c1c5c5`) built U1 of `docs/label-photo-ai-uk-v1.md` through one implementation agent, resumed for the review fold:
- the UK wire decoder and mapping, gate v2 `.uk` called unchanged, attention, serving policy, manifests v1 and v2, verifier, source admission before the v1 fallthrough, and food contract and store schema 16, with contract, tamper and end-to-end tests on synthetic fixtures;
- a blind invariant review and a blind defect review (both PASS WITH CHANGES; the as-prepared state checked against preparation words and the retained answer, prepared-only rows as unread cells, the %RI basis guard, a specific refusal test), folded before the PR;
- the validation gates by the validator role, then the FoodLedgerKit suite again after the fold.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| U1 implementation, reviews, fold and gates | 63,148,726 (61,601,381) | 1,546,705 | 287,038 | 63,435,764 | **$25.91** |

Method: `phase_usage.py --format claude --include-subagents --since 2026-12-12T21:25:37Z` (UTC, from the U1 branch to the measurement before this edit; exact USD 25.9087032; 1,509,511 5-minute and 37,194 1-hour cache writes). The cache-write tokens are part of the input figure. The window also holds the owner's question about the worktree and the PR #633 merge hand-back.

Excluded: this edit, the commit and the pull request, hosted checks, and any later review or merge.

Pricing: `claude-opus-5-5` at the official Claude API rates recorded on 29 November 2026 (USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output), not rechecked on 13 December. This is an API-equivalent comparison under a Claude subscription, not a bill, and not evidence of productivity or quality.

## WHR-632-2026-12-13-U2: Claude Code UK English label photo request, validation and E13 format (#632)

Claude Code (`claude-opus-5-5`, session `21c1c5c5`) built U2 of `docs/label-photo-ai-uk-v1.md` through one implementation agent:
- the UK instruction and schema resources, their pins, the UK request body golden, UK-only answer validation, `--format uk` in `Tools/LabelPhotoE13`, the T1 to T4 developer tooling paragraph and contract section 12.2;
- a blind invariant review and a blind defect review (PASS WITH CHANGES and no high or medium defect), folded before the PR: a $6 UK stop cap, UK cases refused outside a development folder, the tooling wording, and two instruction layouts (shared energy label, unit column) the U1 mapping would leave unread;
- the app-target gates by the validator role, then the FoodLedgerKit suite again after the fold.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| U2 implementation, reviews, fold and gates | 22,046,882 (21,269,812) | 776,762 | 112,885 | 22,159,767 | **$10.55** |

Method: `phase_usage.py --format claude --include-subagents --since 2026-12-13T11:07:30Z` (UTC, from the U2 branch to the measurement before this edit; exact USD 10.5540244; 724,322 5-minute and 52,440 1-hour cache writes). The cache-write tokens are part of the input figure.

Excluded: this edit, the commit and the pull request, hosted checks, the T1 run (not run; it needs the owner's yes), and any later review or merge.

Pricing: `claude-opus-5-5` at the official Claude API rates recorded on 29 November 2026 (USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output), not rechecked on 13 December. This is an API-equivalent comparison under a Claude subscription, not a bill, and not evidence of productivity or quality.

## WHR-636-2026-12-14-J7: Claude Code Japanese label ranges, replay verification and contract 17 (#636)

Claude Code (`claude-opus-5-5`, session `a8edc589`) built `docs/label-photo-ai-japan-ranges-v1.md` through implementation agents, resumed for each fold:
- the contract and its two architecture gates, then the replay amendment (section 7.3) and its gate (PASS WITH CHANGES, seven changes applied);
- mapping v2, manifest v3, the R4 range grammar, the source and verifier with replay through an injected port, the Confirm range item and its restore action, outward rounding and display locale on Confirm and the saved entry, and food contract and store schema 17 after UK's 16, with contract, replay, tamper and presentation tests on synthetic fixtures and an opt-in local check over the stored J4 responses;
- blind invariant reviews (the last at the merge with main, PASS WITH CHANGES, one Low folded), a journey QA walk in the simulator (8 of 8), the validation gates, and the merges with main for UK contract 16 and U2.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| J7 ranges contract, implementation, reviews, folds and gates | 265,958,357 (255,064,548) | 10,890,841 | 916,613 | 266,874,970 | **$126.00** |

Method: `phase_usage.py --format claude --include-subagents --since 2026-12-12T08:08:24Z` (UTC, from the start of the ranges contract to the measurement before this edit at 2026-12-13T20:37:37Z; exact USD 126.0039046; 10,159,955 5-minute and 730,886 1-hour cache writes). The cache-write tokens are part of the input figure. The window also holds the owner's ordering decision with the UK session and the Codex CLI update.

Codex reviews (`gpt-6.3-astra`, one resumed session `01a26c18`, six rounds ending in PASS): 12,198,601 input (11,971,840 cached) and 23,963 output tokens, whole session. Not priced: no official rate for this model is recorded in this ledger. The earlier `gpt-6-astra` review rounds ran in other Codex sessions and are unmeasured.

Excluded: this edit, the commit and the pull request, the app test run after this measurement, hosted checks, the device check, and any later review or merge.

Pricing: `claude-opus-5-5` at the official Claude API rates recorded on 29 November 2026 (USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output), not rechecked on 14 December. This is an API-equivalent comparison under a Claude subscription, not a bill, and not evidence of productivity or quality.

## WHR-632-2026-12-14-U3: Claude Code UK English Label choice, wiring, Confirm and T1 (#632)

Claude Code (`claude-opus-5-5`, session `21c1c5c5`) built U3 of `docs/label-photo-ai-uk-v1.md` through one implementation agent, resumed after two network errors and for each review fold:
- the Label choice replacing the Japanese label switch, with its preference migration and Debug seeds; UK reads wired through the read session, flow and composition root with the `en-US` locator; the UK Confirm rows, notes and decline copy; entering and removing a value for a not-declared cell; a scripted synthetic UK label; the reworded label photo egress row; contract sections 12.3 and 12.4;
- a blind invariant review (PASS WITH CHANGES) and a blind defect review (no high or medium defect), then five Codex review rounds ending in PASS, each folded: not-declared cells re-derived from the retained answer, explicit restore and remove actions, distinguishable serving columns, kept comparators, and header rules for added ingredients, adult reference columns and whitespace;
- the T1 development check and its two-photo re-run (section 12.4), and the validation gates at each fold, run by the implementation agent.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| U3 implementation, T1, reviews, folds and gates | 116,725,192 (112,499,728) | 4,224,242 | 385,910 | 117,111,102 | **$53.69** |

Method: `phase_usage.py --format claude --include-subagents --since 2026-12-13T21:46:32Z` (UTC, from the U3 branch to the measurement before this edit at 2026-12-14T10:38:06Z; exact USD 53.6882696; 3,442,900 5-minute and 781,342 1-hour cache writes). The cache-write tokens are part of the input figure. The window also holds the merge of PR #635 and its handover.

Codex reviews (`gpt-6.3-astra`, one resumed session `01a27371`, five rounds ending in PASS): each round reported between 104,106 and 202,657 tokens used. Not priced: no official rate for this model is recorded in this ledger.

T1 route spend (OpenRouter, the approved label photo route, not agent usage): $0.674192 for 22 requests.

Excluded: this edit, the commit and the push, hosted checks, simulator journey QA (not run), and any later review or merge.

Pricing: `claude-opus-5-5` at the official Claude API rates recorded on 29 November 2026 (USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output), not rechecked on 14 December. This is an API-equivalent comparison under a Claude subscription, not a bill, and not evidence of productivity or quality.

## WHR-632-2026-12-14-U3P: Claude Code label photo Confirm polish after the U3 walk-through (#632)

Claude Code (`claude-opus-5-5`, session `21c1c5c5`) fixed the findings of the U3 simulator walk-through through one implementation agent:
- Confirm's Source footer on the label photo routes no longer points to the pasted route's Edit label text; a saved entry marks calculated values as Confirm does; the UK stored-column salt row says what it is, or would be, stored as;
- clearer decline, retry and value dialog copy, Change my value prefilled, the printed value kept as a secondary line on entered and left-unknown rows, a single Try again after a failure, an icon-only Rotate at accessibility sizes, and a Taiwan footer in the Japanese and UK pattern;
- a blind invariant review (PASS WITH CHANGES) and a blind defect review, which both found that the prefill could read a value of 1000 or more back a thousand times smaller; that and three Lows were folded; a simulator re-check of every fixed screen passed.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Polish implementation, reviews, simulator re-check, folds and gates | 43,982,298 (42,932,282) | 1,049,428 | 155,452 | 44,137,750 | **$17.10** |

Method: `phase_usage.py --format claude --include-subagents --since 2026-12-14T12:34:01Z` (UTC, from this branch to the measurement before this edit at 2026-12-14T13:18Z; exact USD 17.1037394; 996,511 5-minute and 52,917 1-hour cache writes). The cache-write tokens are part of the input figure.

Excluded: the U3 walk-through and merge before the window, this edit, the last two gates, the commit and the push, hosted checks, and any later review or merge. No route spend: the simulator used only the scripted route.

Pricing: as the U3 row above (rates recorded on 29 November 2026, not rechecked on 14 December). This is an API-equivalent comparison under a Claude subscription, not a bill, and not evidence of productivity or quality.

## WHR-642-2026-12-17-MD: Claude Code missed-day notice for automatic export (#642)

Claude Code (`claude-opus-5-5`, session `a8edc589`) built the "Days to check" notice on the Export screen:
- the pure `ExportMissedDayPolicy` over the records the queue already keeps, its coordinator read, the Export section with Select, the Food log hint, a repeating local refresh, a Debug simulator fixture, and the amendments to the background export contract, its P3 gate and the app reference;
- a blind invariant review (NEEDS-WORK, then PASS after the fixes) and two Codex rounds, all folded except one Low item recorded in the pull request; the mirror now follows a single status load; a simulator check of the first version, and the validation gates.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Missed-day notice, reviews, folds and gates | 9,371,964 (8,671,887) | 699,975 | 57,300 | 9,429,264 | **$8.07** |

Method: `phase_usage.py --format claude --include-subagents --since 2026-12-16T22:14:41Z --until 2026-12-17T11:33:42Z` (UTC, from the owner's go-ahead to the delivery request; exact USD 8.0735604; 135,675 5-minute and 564,300 1-hour cache writes). The cache-write tokens are part of the input figure.

Codex reviews (`gpt-6.3-astra`, one resumed session `01a280f1`, two rounds): 52,893 and 70,494 tokens reported. Not priced: no official rate for this model is recorded in this ledger.

Excluded: the investigation before the window, this edit, the commit and the pull request, hosted checks, the device check, and any later review or merge.

Pricing: `claude-opus-5-5` at the official Claude API rates checked on 17 December 2026 (USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output). This is an API-equivalent comparison under a Claude subscription, not a bill, and not evidence of productivity or quality.

## WHR-632-2026-12-20-U4G: Claude Code freeze guard for the sealed UK label photos (#632)

Claude Code (`claude-opus-5-5`, session `21c1c5c5`) built the first part of U4, the guard of test 13:
- `E13Freeze` in the E13 runner and `uk_freeze.py` for the truth scripts, which refuse every sealed `off-uk-v1` photo until the contract records the freeze record's SHA-256 and every frozen file still matches; nothing was frozen, unsealed, downloaded or sent;
- a blind invariant review (PASS WITH CHANGES) and a blind defect review with one re-check (no High). Folded: a sealed run that could be partial or repeated, files that decide a UK result missing from the freeze, two readings of one record, and a sealed photo lost for good after a key or route failure.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Freeze guard, reviews, folds and tool checks | 6,430,483 (6,030,170) | 400,239 | 71,035 | 6,501,518 | **$5.02** |

Method: `phase_usage.py --format claude --include-subagents --since 2026-12-20T19:49:07Z` (UTC, from the branch to the measurement before this edit at 2026-12-20T20:10Z; exact USD 5.015591; 271,117 5-minute and 129,122 1-hour cache writes). The cache-write tokens are part of the input figure.

Excluded: this edit, the last package test run, the commit, the push and the pull request, hosted checks, and any later review or merge. No route spend: no paid call was made.

Pricing: `claude-opus-5-5` at the official Claude API rates checked on 20 December 2026 (USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output). This is an API-equivalent comparison under a Claude subscription, not a bill, and not evidence of productivity or quality.

## WHR-632-2026-12-22-U4T: Claude Code tools for the sealed UK label photo run (#632)

Claude Code (`claude-opus-5-6`, session `21c1c5c5`) built the rest of the U4 tools:
- the freeze record writer, T2 refills, T3 truth drafting, the owner's review page, the truth format and the scorer to be frozen, with the runner recording the app's own reading and the sealed run waiting for the pinned truth fixture; synthetic data only, nothing was frozen, unsealed, downloaded or sent;
- a blind invariant review (NEEDS-WORK), a blind defect review (do not freeze yet) and one defect recheck (no High). Folded: the app's parsed portion weight never compared, a lost connection or empty credit using up the remaining photos, equal printed texts scored as silent errors, cut-off downloads accepted and uncounted bytes, a truth that could be rewritten once pinned, and seven result-deciding app files missing from the freeze.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Tools, reviews, folds and checks | 15,961,351 (14,577,153) | 1,384,060 | 212,550 | 16,173,901 | **$15.85** |

Method: `phase_usage.py --format claude --include-subagents --since 2026-12-22T08:45:54Z` (UTC, from the branch to the measurement before this edit at 2026-12-22T09:20Z; exact USD 15.8515436; 795,973 5-minute and 588,087 1-hour cache writes). The cache-write tokens are part of the input figure.

Excluded: this edit, the commit, the push and the pull request, hosted checks, and any later review or merge. No route spend: no paid call was made.

Pricing: `claude-opus-5-6` at the official Claude API rates checked on 22 December 2026 (USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output). This is an API-equivalent comparison under a Claude subscription, not a bill, and not evidence of productivity or quality.

## WHR-632-2026-12-22-U4L: Claude Code send limits for the sealed UK label photo run (#632)

Claude Code (`claude-opus-5-6`, session `21c1c5c5`) closed the last review findings on the U4 tools before the freeze:
- a limit on how often one sealed photo can be sent (15 in drafting, nine in the sealed run), a killed read recorded and counted on resume, a missing route or a timed-out route check no longer using up photos, and headings that differ only in a number paired by it; synthetic data only, nothing was frozen, unsealed, downloaded or sent;
- one blind defect review and one blind invariant review of the first commit (PASS WITH CHANGES, nothing blocking); their findings are folded in the second.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Fixes, reviews, folds and checks | 5,325,429 (4,646,749) | 678,622 | 46,680 | 5,372,109 | **$5.84** |

Method: `phase_usage.py --format claude --include-subagents --since 2026-12-22T15:34:48Z` (UTC, from the go-ahead to the measurement before this edit at 2026-12-22T15:42Z; exact USD 5.8362068; 485,317 5-minute and 193,305 1-hour cache writes). The cache-write tokens are part of the input figure.

Excluded: this edit, the commit, the final review, the push and the pull request, hosted checks and any merge. No route spend: no paid call was made.

Pricing: `claude-opus-5-6` at the official Claude API rates checked on 22 December 2026 (USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output). This is an API-equivalent comparison under a Claude subscription, not a bill, and not evidence of productivity or quality.

## WHR-EXPORT-2026-12-25: Claude Code automatic export reliability

Claude Code (`claude-opus-5-6`, session `07255d64`) diagnosed why automatic Drive export stopped silently and fixed the causes in the code:
- the diagnosis in `docs/export-reliability.md`, the refused-refresh classification, release of parked days after a sign-in or Fix now, the ignored same-destination reconnection, local alerts, the status rows and the run after an update; no schema, file name, folder, queue format, client or scope change;
- an architecture gate (pass with changes), a blind invariant review (NEEDS-WORK), a blind defect review, one recheck, and two blind reviews of later commits (both NEEDS-WORK). Folded: a possible crash on tapping an alert, a corrupt-queue alert that removed itself, Google's requested delay cut short by Fix now, an unbounded run after an update, and an automatic resume that could have ignored the person's choice (replaced by a confirmation). The last fold was not reviewed again.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Diagnosis, fix, reviews, folds and checks | 22,183,440 (20,313,052) | 1,870,154 | 228,293 | 22,411,733 | **$20.74** |

Method: `phase_usage.py --format claude --include-subagents --since 2026-12-25T16:28:39Z` (UTC, from the start of the session to the measurement before this edit at 2026-12-25T17:07Z; exact USD 20.7384214; 950,739 5-minute and 919,415 1-hour cache writes). The cache-write tokens are part of the input figure.

Excluded: this edit, the final gates, the push and the pull request, hosted checks, and any later review or merge. No route spend: no paid call was made.

Pricing: `claude-opus-5-6` at the official Claude API rates checked on 25 December 2026 (USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output). This is an API-equivalent comparison under a Claude subscription, not a bill, and not evidence of productivity or quality.

## WHR-EXPORT-2026-12-25b: Claude Code missing days up to 60 back

Claude Code (`claude-opus-5-6`, session `07255d64`) added the owner-approved filling of missing days up to 60 days back to the same pull request:
- the draft and approved wording for the contracts, the egress document, the consent text and the privacy policy; the rules in `docs/background-export-v1.md` 4.1; `ExportOlderDayPolicy`, the coordinator stage, the start date in the confirmation, and tests; no schema, file name, folder, queue format, client or scope change;
- a hostile review of the draft, a blind invariant review (NEEDS-WORK), a defect review and its rechecks. Folded: a later complete file could have replaced the only copy of a day's notes, one stopped file held back the other, a read that iOS ended was always first again, and days that can never be queued were read every interval.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Draft, implementation, reviews, folds and checks | 24,029,485 (22,814,141) | 1,215,126 | 184,583 | 24,214,068 | **$16.14** |

Method: `phase_usage.py --format claude --include-subagents --since 2026-12-25T17:07:59Z` (UTC, from the end of the row above to the measurement at 2026-12-25T18:53:35Z; exact USD 16.1396662; 612,234 5-minute and 602,892 1-hour cache writes). The window includes the delivery of the first part. The cache-write tokens are part of the input figure.

Excluded: this edit, the last recheck, the end of the final gates, the push, hosted checks, and any later review or merge. No route spend. Pricing and its limits are as in the row above.

## WHR-EXPORT-2026-12-26: Claude Code keeping notes when a past day is replaced

Claude Code (`claude-opus-5-6`, session `07255d64`) added the owner-approved notes rule to the same pull request:
- a past day's health file keeps the notes of the file it replaces, automatically and by hand; a digest marker for deleted notes in the local notes file; part-day health files from older days are completed; the approved wording in three documents, and tests; no export schema, file name, folder, client or scope change;
- a blind invariant review (NEEDS-WORK), a defect review and a recheck. Folded: a shortcut that lost notes after a time zone change, dead ends for a changed or binned file, stalled reads holding up today's file, and markers for duplicate notes.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Design, implementation, reviews, folds and checks | 16,982,205 (15,811,140) | 1,170,917 | 130,245 | 17,112,450 | **$13.28** |
| Today's file after a time zone change, and a CI guard fix | 3,652,523 (3,476,361) | 176,130 | 18,326 | 3,670,849 | **$2.02** |

Method: `phase_usage.py --format claude --include-subagents --since 2026-12-25T18:53:35Z` (UTC, from the end of the row above to the measurement at 2026-12-26T05:14:19Z; exact USD 13.282922; 617,378 5-minute and 553,539 1-hour cache writes). The second row runs from there to 2026-12-26T05:56:27Z (exact USD 2.0205162; 150,148 5-minute and 25,982 1-hour cache writes) and includes the delivery of the first. The first window includes the last recheck and delivery of the part above. The cache-write tokens are part of the input figure.

Excluded: this edit, the push, hosted checks, and any later review or merge. No route spend. Pricing and its limits are as in the row above.

## WHR-648-2026-12-28: Claude Code fewer macOS CI jobs (#648)

Claude Code (`claude-opus-5-6`, session `92848e5e`) regrouped the CI workflow so a run needs five hosted macOS runners instead of 14:
- six export and Synthetic Drive jobs in one, two evaluation tool jobs in one, three text and Python jobs on Linux; every command still runs once, and each step of the two combined jobs has its own time limit;
- one blind invariant review (PASS) and one blind defect review (three Low). Folded: a wrong job count, step time limits so a hang cannot stop later checks, and a NUL byte that could hide a violation from the app boundary script, with two new self-test cases. A second pair of blind reviews covered the folds (invariants PASS; defects one Medium). Folded: `head -n 1` closing a pipe early could fail the app boundary script at random on Linux. That last fix was not reviewed again.

| Phase | Input (cached) | Cache-write | Output | Total | API-equivalent |
| --- | ---: | ---: | ---: | ---: | ---: |
| Workflow, docs, reviews, folds and checks | 3,929,534 (3,578,155) | 351,321 | 36,052 | 3,965,586 | **$3.36** |
| CI checks, second reviews and the pipe fix | 8,293,375 (8,064,048) | 229,221 | 32,888 | 8,326,263 | **$3.52** |

Method: `phase_usage.py --format claude --include-subagents --since 2026-12-28T09:08:48Z` (UTC, from the start of the work to the measurement before this edit at 2026-12-28T09:16:07Z; exact USD 3.361589; 295,294 5-minute and 56,027 1-hour cache writes). The second row runs from there to 2026-12-28T13:11:29Z (exact USD 3.5164796; 196,094 5-minute and 33,127 1-hour cache writes) and includes the delivery of the first. The cache-write tokens are part of the input figure.

Excluded: the investigation and proposal before the window, this edit, the final push, hosted checks, and any later review or merge. No route spend: no paid call was made.

Pricing: `claude-opus-5-6` at the official Claude API rates checked on 28 December 2026 (USD 4/M base input, 5/M 5-minute cache write, 8/M 1-hour cache write, 0.20/M cache read, 20/M output). This is an API-equivalent comparison under a Claude subscription, not a bill, and not evidence of productivity or quality.
