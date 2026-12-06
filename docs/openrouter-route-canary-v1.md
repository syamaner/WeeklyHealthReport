# OpenRouter route canary v1

Status: **accepted by the owner on 6 December 2026, not yet in force** (#611; decisions D1 to D6 in section 11, recorded on PR 614). The owner approved egress terms RC1 to RC8 (section 5), the $3 monthly credit limit (section 9), the probe design (section 4), a cap of 5 manual dispatches a day and leaving the privacy policy unchanged for now. Nothing sends yet: the terms take effect only when the implementation lands and the owner has created the key, the environment and the secret (section 10, D3, outstanding). No workflow, script, key or secret exists yet.

## 1. Purpose

On 6 December 2026 web lookup failed on the device with HTTP 403 although the key check passed. Every OpenRouter call the app makes is pinned to one model and one provider endpoint, with zero data retention, data collection denied and no fallbacks. That is the right privacy posture, but it means a change outside the app (a provider dropping a model or its ZDR listing, an endpoint rename, a model retirement, a change to the Exa web plugin, a provider no longer accepting a parameter the request requires, or an account setting) breaks a feature silently until someone tries it on the phone.

The canary detects that proactively. A GitHub Actions workflow, run daily and on manual dispatch, sends one fixed synthetic message (never user data) to every model route the app composes, checks the reply came back from the expected model and provider in the expected shape, and keeps one issue open while any route fails.

The owner chose this design on 6 December 2026 (issue #611 decision comment): a scheduled workflow with its own low-limit key, held as an Actions secret, which opens or updates one issue on failure and closes it when every route is green again.

Out of scope for v1: the "check all routes" action in Developer tools that the issue also mentions. That would be app egress with its own trigger and needs its own row and approval; it can reuse the same probe definitions (section 4) later.

## 2. Routes the app composes

Read from source at `main` 22f39e1d on 6 December 2026. The composition root builds web lookup as `OpenRouterFoodProvider(egress: consent, extractionRoute: .grok, selectionRoute: .applicability, retry: .live)` (`WeeklyHealthReport/FoodLedger/FoodLedgerCompositionRoot.swift:155`), so the Jev selection route (`alpha/decisions`) is not composed today and the app's web lookup never calls Jev.

Every route below, System One included, sends the provider block `{"only": [tag], "order": [tag], "allow_fallbacks": false, "require_parameters": true, "data_collection": "deny", "zdr": true}` (`OpenRouterFoodProvider.routing`, `OpenRouterLabelPhotoRequest.providerBlock`, `ConfirmEnrichmentPolicy.ProviderBlock`). All go to `https://openrouter.ai/api/` with the key only in the Authorization header.

| ID | Feature and call | Path | Model | Endpoint tag (reply provider) | Token parameter | Reasoning | Other parameters | Source |
|---|---|---|---|---|---|---|---|---|
| W1 | Web lookup: search (`discover`) | `v1/chat/completions` | `openai/gpt-6-luna` | `azure` (Azure) | `max_completion_tokens` 1,800 | `effort: none` | plugin `{"id": "web", "engine": "exa", "max_results": 3}`; `stream: false` | `OpenRouterFoodProvider.discover` |
| W2 | Web lookup: source choice (`chooseSource`) and the applicability check (`select` with `.applicability`) | `v1/chat/completions` | `openai/gpt-6-luna` | `azure` (Azure) | `max_completion_tokens` 1,800 | `effort: none` | strict `response_format` JSON schema; `stream: false` | `leadSelectionBody`, `applicabilityBody` |
| W3 | Web lookup: extraction (`extract`, route `.grok`) | `v1/chat/completions` | `x-ai/grok-4.7` | `xai/zdr` (xAI) | `max_tokens` 4,096 | `effort: low` | strict `response_format` JSON schema; `stream: false` | `extractionBody`, `OpenRouterFoodExtractionRoute.grok` |
| C1 | Confirm suggestions: food details (`confirm-details-route-v1`) | `v1/systemone` | `typesafe/jev-1.13` (reply may also be `typesafe/jev-1.13-20260917`) | `typesafe` (TypeSafe) | `max_tokens` 400 | none sent | `state` and choice `questions` | `ConfirmEnrichmentRoutes.details`, `ConfirmEnrichmentPolicy.DetailsBody` |
| C2 | Confirm suggestions: nutrient estimates (`confirm-nutrient-route-v1`) | `v1/chat/completions` | `openai/gpt-6.1-sol` | `azure` (Azure) | `max_tokens` 1,200 | `max_tokens: 500` (billed separately) | strict `response_format` JSON schema; `stream: false`; `usage: {include: true}` | `ConfirmEnrichmentRoutes.nutrients`, `ConfirmEnrichmentPolicy.NutrientBody` |
| L1 | Label photo reading (`label-photo-ai-route-v3`; the Taiwan and Japanese formats share it and differ only in instruction and schema) | `v1/chat/completions` | `google/gemini-4-argon` | `google-vertex/global` (Google) | `max_tokens` 2,400 (includes reasoning) | `max_tokens: 500` | strict `response_format` JSON schema; `stream: false`; `usage: {include: true}`; image input in the app | `LabelPhotoRoute.current`, `OpenRouterLabelPhotoRequest.body` |

Keyless catalogue checks the app already makes: label photo and both Confirm routes read the model's endpoint listing (`/api/v1/models/{author}/{slug}/endpoints`) and the ZDR listing (`/api/v1/endpoints/zdr`) before their first request of a session or day (`OpenRouterLabelRouteChecker`, `ConfirmEnrichmentRouteChecker`). L1 accepts Google's Safety Retention flag on its endpoint (`acceptsGoogleSafetyRetention: true`, owner decision 2 December 2026); no other route does. Web lookup has no catalogue check.

Not composed, so not probed: the pasted label AI text route (`OpenRouterUse.pastedLabelTextRead` is not permitted and nothing in the app target wires `OpenRouterPastedLabelAITextRequest`), the Jev selection route of web lookup, and the other extraction routes (`.luna`, `.sol`, `.qwen`, `.opus`). If the composition changes, the probe set changes with it (section 4).

### 2.1 What Verify saved key already covers

Verify saved key (#610, `OpenRouterKeyVerification.swift`) sends the fixed text once, on demand, to the endpoints web lookup composes, with a 16-token limit.

| Route | Covered by Verify saved key | Gap the canary closes |
|---|---|---|
| W1 | No: the web plugin is never turned on, so Exa is not tested | Exa plugin acceptance, the plugin fee path, and the 6 December failure class |
| W2 | Endpoint only (Luna on Azure, `effort: none`) | `response_format` support under `require_parameters` |
| W3 | Endpoint only (Grok on xAI, its token parameter and reasoning) | `response_format` support under `require_parameters` |
| C1 | No | Whole route (System One, Jev on TypeSafe) |
| C2 | No | Whole route (Sol on Azure, reasoning limit, structured output) |
| L1 | No | Whole route (Gemini 4 Argon on Google Vertex global, reasoning limit, structured output); image input stays untested (section 6) |
| Catalogue | No | Endpoint listed, and listed as ZDR, for every route, including the web lookup routes that have no catalogue check today |

Verify also runs only when the person taps it, and only against their key. The canary runs daily against its own key (section 10 explains what that does and does not detect).

## 3. Data sent (exact)

Every model call carries the same fixed text, the constant the app already uses for key verification (`OpenRouterFoodProvider.keyVerificationText`):

```text
Fixed connection check with no food, personal or user data. Reply with: ok
```

Per route shape:

- **Chat routes (W1, W2, W3, C2, L1):** one user message with the fixed text and nothing else. No system prompt, no app instruction resource, no image.
- **Routes that send a strict `response_format` (W2, W3, C2, L1):** the same parameter, with this fixed schema in place of the app's schema:

  ```json
  {"type": "json_schema", "json_schema": {"name": "route_canary_v1", "strict": true,
   "schema": {"type": "object", "additionalProperties": false, "required": ["reply"],
              "properties": {"reply": {"type": "string", "enum": ["ok"]}}}}}
  ```

- **W1:** the web plugin exactly as the app sends it, `{"id": "web", "engine": "exa", "max_results": 3}`, so Exa receives only a search query that OpenRouter builds from the fixed text (OpenRouter does not document how it builds the query; see section 6), and nothing from any user.
- **C1 (System One):** `state` is `{"text": <fixed text>}` and `questions` is one fixed choice question, the question defined in key verification's Jev step (that step is not sent today, because it runs only when web lookup ranks with Jev, which the app does not compose): `{"check": {"type": "choice", "criteria": {"ok": "The text is a fixed connection check.", "other": "Anything else."}, "instructions": "Choose ok for a fixed connection check."}}`.

Everything else in the body (model, provider block, token parameter and value, reasoning, `stream`, `usage`, plugins) is the app's value for that route, so the canary exercises the same parameter set the provider must accept under `require_parameters: true`. A probe never contains food terms, page text, anything a person typed, photos, Health data, identifiers or the key.

Catalogue checks are keyless GETs with no body: one endpoint listing per distinct model and one ZDR listing per run.

## 4. How routes stay in step with the app

**Design (D4, approved 6 December 2026): a Swift executable target in FoodLedgerKit, `OpenRouterRouteCanary` (under `Packages/FoodLedgerKit/Tools/OpenRouterRouteCanary`, next to `FoodProposalProbe`), built on a macOS runner in a step that has no secret, then run as the built binary in a separate step that alone holds the secret.** Each route owner exposes a pure probe definition built from the same constants and helpers its real request uses; the executable owns transport, retry, classification and output.

1. **One composition constant.** Move the web lookup composition (`.grok`, `.applicability`) into a public package constant, for example `OpenRouterFoodProvider.Composition.app`, and make the composition root construct the provider from it. The canary reads the same constant, so changing the app's composition changes the probe set in the same commit. A test in the app target asserts the root uses it.
2. **Probe definitions next to the request builders.** A Foundation-only value type `OpenRouterRouteProbe` (path, body bytes, accepted reply models, expected reply provider, catalogue model and endpoint tag, whether Safety Retention is accepted) lives in `FoodLedgerApplication`. Each adapter adds one pure static function that returns its probes from its own constants: `OpenRouterFoodProvider` (W1 to W3, from `routing`, `extractionModel`, `searchEndpoint` and the composed extraction route), the Confirm enrichment routes (C1 and C2, from `ConfirmEnrichmentRoutes` and `ConfirmEnrichmentPolicy.ProviderBlock`) and `OpenRouterLabelPhotoRequest` (L1, from `LabelPhotoRoute.current`, `providerBlock` and `LabelPhotoSpendPolicy.reasoningLimit`). The functions build bodies only; they send nothing and take no key.
3. **Contract tests (package, run in the ordinary gates, no network):**
   - Probe parity: for each route, the probe body equals the app's real body built from synthetic inputs, key by key, except `messages`, the `response_format` schema, and System One's `state` and `questions`.
   - Probe set: the probes for `Composition.app` are exactly W1, W2 and W3 (W2 being Luna on Azure without the plugin, W3 the composed extraction route), plus C1, C2 and L1.
   - Payload: every probe's free text is the fixed text, and the bodies contain no other user-visible string.
   - Secrecy: with a fake transport that echoes the key in a reply and an error, the canary's output and issue text never contain the key or a reply body.
   - Classification and retry: one retry only for the retryable classes of section 7, with `Retry-After` honoured and capped.

Why not a script that parses the Swift constants: it would duplicate the provider block, the token parameter names and the reasoning shapes in a second language, a refactor that moved a constant would leave it reading stale text without failing, and it could not prove parity with the real body builders. The architecture rules ask for one home per rule and no drift between query windows; the same applies to routes.

Why not an XCTest target: tests run in every PR gate, where a networked test would need the secret or be skipped. An executable keeps the network out of the test suite and runs only from the canary workflow.

**Architecture gate (the change in outline, for the implementation PR to restate and the `architecture-gate` role to check):**

- *Responsibilities.* Adapters own their route constants and now also their probe definitions; the canary executable owns the network call, one retry, classification and the report; the workflow owns scheduling, the secret and the issue.
- *Dependency direction.* `OpenRouterRouteProbe` is a plain value in `FoodLedgerApplication` with no framework, network or clock. The executable depends on `FoodLedgerApplication`, `FoodGenericSearch`, `FoodConfirmEnrichment` and `FoodLabelPhotoCapture`. Nothing in the app or in any library target imports the executable.
- *Boundaries script.* `FoodLabelPhotoCapture` may today be imported only by the composition root and its own tests, and depended on only by its test target. The implementation adds `OpenRouterRouteCanary` (its one tool file and its manifest declaration) to both allow-lists, with a self-test fixture, and a new rule that no file under `Sources` or the app target imports `OpenRouterRouteCanary`. `FoodConfirmEnrichment` is already a library product the evaluation tool links. The OpenRouter request-site rule scans `Sources` and the app only; the canary sits under `Tools`, like the evaluation tools, and is not app egress. `bash Packages/FoodLedgerKit/Scripts/check-boundaries.sh` must pass.
- *Invariants.* Fixed text only (RC2); the key never leaves the Authorization header, and a body containing it is refused before sending (`OpenRouterFoodProvider.makeRequest` already does this, and the canary uses the same check); no reply body, header or key is ever printed or written to an issue.
- *Extension axis.* A new composed route is added by giving its adapter a probe function; the parity test fails until it exists.
- *No change* to any app request, egress gate, `OpenRouterUse`, persisted format or user-visible copy.

## 5. Egress terms (RC1 to RC8, approved 6 December 2026, not yet in force)

These terms are mirrored, marked as approved and not yet in force, in [`privacy-and-egress.md`](privacy-and-egress.md). They describe developer tooling that runs on GitHub's hosted runners, not in the app; it is not app egress, and it adds nothing to the app's allowed egress table.

- **RC1, sender and trigger.** A GitHub Actions workflow in this repository sends, only on its daily schedule and on manual dispatch from `main`. It has no `pull_request`, `pull_request_target` or `push` trigger. GitHub lets a dispatch name any branch, so the control is the `route-canary` environment, whose deployment branches are limited to `main`: a run from any other branch gets no secret and sends nothing.
- **RC2, payload.** Each model call carries only the fixed text of section 3, with the fixed reply schema or fixed choice question where the route needs one. Never food terms, page text, typed text, photos, Health data, owner data, catalogue data or identifiers.
- **RC3, destinations.** `https://openrouter.ai/api/v1/chat/completions` and `https://openrouter.ai/api/v1/systemone` (the paths of today's composed routes), pinned to the composed routes of section 2 with the app's provider block (ZDR, data collection denied, no fallbacks), and so on to Azure, xAI, TypeSafe and Google Vertex global as the routes name them. Also to Exa through the W1 web plugin: Exa receives only a search query that OpenRouter builds from the fixed text, and nothing from any user; Exa's handling is not governed by the provider block, which pins model endpoints only. Plus keyless GETs of OpenRouter's endpoint and ZDR listings. Nothing else.
- **RC4, volume.** One call per route per run (six today), each retried at most once (section 7); at most one scheduled run a day plus at most 5 manual dispatches a day, a cap the workflow enforces (D5).
- **RC5, key.** A dedicated OpenRouter key used for nothing else, created by the owner with the credit limit of section 9 and stored by the owner as an Actions environment secret (section 10). It is passed only to the canary step, read into memory, sent only in the Authorization header and never printed, logged or written to an issue or artefact.
- **RC6, what is kept (and public).** The repository is public, so Actions logs, the job summary and the issue are public; that is why this list is closed. They hold route identifiers, feature names, model and endpoint tags, outcome classes, HTTP status codes, attempt counts, reply sizes, citation counts, the reported cost and the run link. Never a reply body, a citation address, a response header or the key.
- **RC7, spend.** Bounded by the key's credit limit; a limit reached shows as HTTP 402 and is reported like any other failure.
- **RC8, change control.** A route the app newly composes joins the canary through its probe (section 4) without a new approval only when it uses one of the RC3 paths and providers already approved for the app. A route on any other path (for example `alpha/decisions`, if web lookup were recomposed to rank with Jev), a route that adds a different plugin or any third party beyond Exa, a change to the fixed text, a new trigger or sending anything other than RC2 needs a new approval and an update to this document and the egress record.

The privacy policy is unchanged for now (D6): it describes what happens to the user's data, and the canary handles none. The implementation PR adds the approved wording under the policy's "Private evaluation tooling outside the app" heading, so the policy, which ships inside the app, never describes tooling that does not exist yet.

## 6. What is checked

For each model call, after at most one retry:

1. HTTP status 200.
2. No `error` object inside the 200 envelope (OpenRouter can carry an upstream failure that way; key verification already checks this).
3. `model` is one of the route's accepted reply models, and `provider` equals the route's expected provider name. A mismatch is `unexpectedReply`.
4. Reply shape: chat routes have `choices[0].message`; for the `response_format` routes the message content parses as the fixed schema's object; the System One reply has an `answers` object with a `choice` answer for the `check` question (the shape `ConfirmDetailsResponseCheck` reads, with `model` and `provider` at the top level). A malformed reply is `unreadableReply`.
5. W1 also records how many `url_citation` annotations came back. Zero citations are reported but do not fail the run, because the fixed text is not a food query and may legitimately find nothing.
6. Size and secrecy: a body over 200,000 bytes is `unreadableReply` and is never read further (the key verification rule). A body that contains the key is `keyEchoed`, is never read further, and is never retried.

Catalogue checks use the app's own parsers, so the canary fails exactly where the app would refuse to send: `ConfirmEnrichmentRouteChecker.parse` for C1 and C2 and `OpenRouterLabelRouteChecker.parse` for L1 (endpoint listed, ZDR listed, pricing shape modelled, and for L1 the Safety Retention rule of its route). A parity test asserts the canary calls those parsers rather than a copy. Web lookup (W1 to W3) has no app checker, so for those the canary's rule is stated here and reported as informational only: the endpoint tag is listed for the model and appears in the ZDR listing. A W catalogue result does not fail the run, because the app does not check it before sending; the model call is the binding check.

Not checked: whether the web plugin builds its Exa query the same way for the canary's lone user message as for the app's system prompt plus user message (OpenRouter documents the plugin, not its query construction), image input on L1 (the canary sends no image, by the owner's fixed-text choice), extraction or answer quality, the app's spend caps, and the person's own key and its guardrails (section 10).

Outcome classes, reusing the key verification names: `working`, `keyRejected` (401), `refused` (403), `limited` (402 or 429), `failed(status)`, `unreachable`, `unexpectedReply`, `unreadableReply`, `keyEchoed`, `catalogueRefused` (the app's parser would refuse the route), `keyMissing`.

## 7. Failure handling and flakes

- **One retry**, for network errors, timeouts, 408, 429, 500, 502, 503, 504, the same codes inside a 200 envelope, and `unreadableReply`. The wait is the `Retry-After` header when present (seconds or HTTP date), capped at 60 seconds, otherwise 10 seconds with up to 5 seconds of jitter. The retry resends the identical bytes.
- **No retry** for 400, 401, 402, 403, 404, 422, `keyEchoed` or a model or provider mismatch: these are the route breaks the canary exists to report.
- Each request has a 60-second timeout; the job has a 20-minute limit and one concurrency group, so runs never overlap.
- The run fails when any model call fails after its retry, or when any catalogue check for C1, C2 or L1 fails. W1 to W3 catalogue results are informational (section 6). A missing secret fails the run with the class `keyMissing` before anything is sent.

## 8. The issue

The workflow keeps at most one open issue, labelled `route-canary`, titled "OpenRouter route canary: failing routes".

- **On failure:** if no such issue is open, open one; otherwise replace its body. The body lists each failing route (ID, feature, model, endpoint tag, outcome class, HTTP status, attempts) and links the run. A comment is added only when the set of failing routes or their classes changes, so a long outage does not post daily.
- **On success:** if the issue is open, comment that every route passed (with the run link) and close it.
- The workflow uses `GITHUB_TOKEN` with `contents: read` and `issues: write` only, and `gh` with `--body-file`. It never writes reply bodies, citation addresses or headers.

## 9. Cost estimate (checked 6 December 2026)

Prices read from the OpenRouter model pages and the web search plugin guide on 6 December 2026. The pages list several price tiers for some providers without saying which applies to a request, so the estimate takes the **highest listed tier** for the pinned provider. It is an estimate, not a bill; the canary reports each call's actual `usage.cost` when OpenRouter returns it, so the figure can be checked after the first week.

| Route | Provider prices used (per million tokens, input / output) |
|---|---|
| W1, W2 | Luna on Azure: $0.12 / $0.60 (listed Azure tiers $0.10 to $0.12 / $0.50 to $0.60); Exa web plugin: $0.007 per request, up to 10 results included (`max_results` 3) |
| W3 | Grok 4.7 on xAI: $4 / $12 (listed xAI tiers $2 to $4 / $6 to $12) |
| C1 | Jev 1.13 on TypeSafe: $0.042 / $0 |
| C2 | GPT-6.1 Sol on Azure: $2.40 / $12 (listed Azure tiers $2 to $2.40 / $10 to $12) |
| L1 | Gemini 4 Argon on Google Vertex: $7.20 / $36 (highest listed Vertex tier; the page does not name the global endpoint separately) |
| Catalogue | free (keyless) |

Token assumptions: about 40 input tokens for the fixed text and request overhead, 100 with the fixed schema, 150 for System One; W1 adds the injected Exa results, assumed 6,000 tokens typically and 10,000 at most; a typical reply is 10 visible tokens plus 300 reasoning tokens on the routes with reasoning (W3, C2, L1); the upper bound assumes every completion cap is reached (C2's 500 reasoning tokens billed on top of its 1,200).

| Route | Typical per run | Upper bound per run |
|---|---:|---:|
| W1 (Luna and Exa) | $0.0077 | $0.0093 |
| W2 (Luna) | $0.0000 | $0.0011 |
| W3 (Grok) | $0.0041 | $0.0496 |
| C1 (Jev) | $0.0000 | $0.0000 |
| C2 (Sol) | $0.0040 | $0.0206 |
| L1 (Gemini) | $0.0119 | $0.0871 |
| **Per run** | **about $0.03** | **$0.17** ($0.34 if every call is retried) |

Per month: 31 scheduled runs at the typical figure is about **$0.86**, or about **$1.15** with ten manual dispatches. The theoretical worst case for the scheduled runs alone (every call at every cap, every call retried, every day) is about $10.40; with the 5 manual dispatches a day that D5 allows also used every day, it is about $63 (6 runs a day at $0.34). The $3 credit limit stops spending well before either.

GitHub Actions minutes cost nothing here: this is a public repository on GitHub-hosted runners. The macOS runner is needed because `FoodLabelPhotoCapture` links Apple frameworks.

**Credit limit (D2, approved 6 December 2026): $3 per month on the dedicated key**, with a monthly reset if the key settings offer one (otherwise $3, reviewed and topped up by the owner). That is about 2.5 times the typical month with dispatches. Reaching it surfaces as `limited` (402) in the issue, so a wrong estimate announces itself rather than spending further.

## 10. Key and secret setup (owner steps)

The owner does these; no agent creates, reads or handles the key.

1. In OpenRouter, create a new API key named `whr-route-canary`, with a credit limit of **$3** (monthly reset if offered). Use it for nothing else.
2. Give it the same account and key settings the app's key relies on: ZDR-only and data collection denied are set by the request, but any guardrail, allowed-models or allowed-providers list applied to the app's key should be applied to this key too, so the canary is refused where the app would be, and not otherwise.
3. In GitHub, repository Settings, Environments, create an environment named `route-canary`, with deployment branches limited to `main`.
4. In that environment, add the secret **`OPENROUTER_ROUTE_CANARY_KEY`** with the key as its value. Do not add it as a repository-wide secret.
5. Create the label `route-canary` (or let the first run create it).

What the dedicated key does and does not detect: provider, endpoint, model, ZDR, plugin and parameter changes, and account-level settings shared by every key, are detected. Guardrails attached only to the person's own app key are not; Verify saved key (#610) remains the check for that key.

**Secret handling in the workflow.** Triggers are `schedule` and `workflow_dispatch` only, so no pull request (and no fork) can run it or read the secret; GitHub does not pass secrets to workflows from forks in any case. The job uses the `route-canary` environment, builds the executable (`swift build`, which compiles the pinned third-party dependencies GRDB and SwiftSoup) in an earlier step with no secret, then sets the secret only in the step that runs the built binary, never echoes it, and relies on GitHub's masking only as a backstop. Third-party actions are pinned by full commit SHA, as in `ios-ci.yml`. The checkout step runs with `persist-credentials: false`. Linked dependencies run in the same process as the key during the run step, so they stay pinned to exact versions in `Package.swift` and the canary links only the targets it needs.

If the key leaks or the canary misbehaves, the owner deletes the key in OpenRouter; the next run then fails as `keyRejected` and opens the issue.

## 11. Owner decisions

The owner took the recommendation on every decision on 6 December 2026 (recorded on PR 614).

| # | Decision | Recommendation | Owner decision (6 December 2026) |
|---|---|---|---|
| D1 | Approve egress terms RC1 to RC8 (section 5) and the note in `privacy-and-egress.md` | Approve | Approved, to take effect when the implementation lands |
| D2 | Credit limit on the dedicated key | $3 per month (monthly reset if offered) | $3 a month, monthly reset if OpenRouter offers one |
| D3 | Create the key `whr-route-canary` and the environment secret `OPENROUTER_ROUTE_CANARY_KEY` in environment `route-canary` (section 10) | Create after D1 and D2, before the implementation PR merges | Owner action, outstanding; no agent touches the key |
| D4 | Probe design: a Swift executable with adapter-owned probe definitions and parity tests (section 4), rather than a script | Executable | Executable |
| D5 | Whether RC4 caps manual dispatches per day, or the credit limit is the only bound | A cap of 5 manual dispatches a day, enforced by the workflow | Cap of 5 a day, enforced by the workflow |
| D6 | Whether the privacy policy stays unchanged now, because this is developer tooling and not app egress (section 5) | Yes; add the approved wording under "Private evaluation tooling outside the app" in the implementation PR | Yes; the wording is added in the implementation PR |

The implementation PR adds the composition constant, the probe definitions and their tests, the executable, the boundaries changes and the workflow, adds the approved privacy policy wording, turns the approved egress note into an in-force entry once D3 is done, and records here the date the canary came into force.
