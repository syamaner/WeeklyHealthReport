# OpenRouter key validated on first use in a session (K1)

Status: **amendment dated 1 December 2026, written for #586 at the owner's direction of the same day;
implemented in the same PR.** It is a delta on [one OpenRouter consent O1](openrouter-single-consent-v1-amendment.md)
(O1.2, O1.4 and decision O1-D2), [label photo AI pre-fill v1](label-photo-ai-prefill-v1.md) (P21, E8,
7.2 and 9), [Confirm enrichment through OpenRouter v1](confirm-enrichment-openrouter-v1.md) (CE1.1
rule 5, the CE1 section 6 note table and CE-T7), web lookup ([generic food proposal integration v1](generic-food-proposal-integration-v1.md)),
[privacy and egress](privacy-and-egress.md) and the [privacy policy](privacy-policy.txt). Everything
those documents say that this one does not name stays as written; each amended document gains a dated
note pointing here.

## 1. Why

The saved OpenRouter key stays in this-device-only Keychain storage across launches, but the fact that
it was validated is held only in memory (`FoodWebDiscoveryViewModel.validatedKey` and `keyIsUsable`),
and every new process starts with the key not validated. Each time iOS ends the app (an update, a
restart, memory pressure) the owner had to open Settings and tap Revalidate saved key before web
lookup, label photo reading or Confirm suggestions would send anything. The owner asked for the saved
key to be validated automatically as part of the first OpenRouter action of a session instead.

## 2. Behaviour

### K1.1 What does not change

- Nothing is sent at launch, on returning to the foreground, on the unlock recheck or on opening a
  screen. `recheckSavedKey()` still only rereads whether a key is saved and never validates.
- The key-only check is the existing one: `provider.validate(key:)`, OpenRouter's `v1/key` request,
  which sends only the key in the Authorization header. No new destination, payload or data category.
- Settings › OpenRouter is asked first, as today (O1.2, O1-D2): with the switch off, nothing is sent,
  key validation included, and no key state changes.
- `OpenRouterKeyState.notValidated` stays a state. Settings keeps its `Revalidate key` detail and the
  key screen keeps Save and validate key, Revalidate saved key and Remove key.
- A key OpenRouter rejects (401) is removed as today (`invalidateRejectedKey`), wherever the rejection
  is seen.

### K1.2 One shared first-use step

`FoodWebDiscoveryViewModel.ensureValidatedKey() async -> OpenRouterKeyReadiness` is the one entry
point, declared by the application-owned protocol `OpenRouterKeyReadying` (which
`FoodWebCredentialAuthorizing` refines). It is called only by a send site, immediately before that
site would send an OpenRouter request it sends anyway:

1. A key validated earlier in this session answers `ready` at once, with nothing sent.
2. Otherwise Settings › OpenRouter is asked for `keyValidation`; a refusal answers `notPermitted`.
3. No saved key, or a key whose removal failed in this session, answers `noKey`.
4. Otherwise it runs the existing Revalidate saved key path (`revalidateSavedKey()`, then
   `validate(key:saveNewKey: false)`), and answers `ready` when the key is now usable, `rejected` when
   OpenRouter rejected it (the key is then removed), `notPermitted` when the provider's own gate
   refused, and `notValidated` for anything else (connection, timeout, provider error, cancellation).
5. Concurrent callers share one in-flight check: a second caller awaits the first one's answer and
   no second `v1/key` request is sent. While an explicit validation from Settings is running, a send
   site answers `notValidated` without waiting for or repeating it.

The send site sends its own request only after `ready`.

A key-only check, once started by an action, is not cancelled when that action is: if the journey
closes, the tap is cancelled or the app goes inactive while it is in flight, the check may still
complete in the background. Its result updates only the shared key model (a valid key for the session,
or a rejected key removed); the cancelled action sends nothing else, and on label photo Cancel returns
to editing at once. This is accepted: the check sends only the key, which the action had already
authorised.

### K1.3 Journeys

A saved key not yet validated in this session no longer blocks a journey's send action: the O1.4
blocked row is shown for the switch off and for no saved key only, and the tap (or Confirm
suggestions' automatic start) validates the key first. When the first-use step does not answer
`ready`, the journey sends nothing else and shows its existing copy:

| Answer | Web lookup | Label photo | Confirm suggestions |
|---|---|---|---|
| `notPermitted` | the O1.4 switch-off row | the O1.4 switch-off row | nothing on automatic; the switch-off row on Ask again |
| `noKey` | the O1.4 no-key row | the O1.4 no-key row | nothing on automatic; the no-key row on Ask again |
| `rejected` | `OpenRouter rejected the API key. Replace or revalidate it in Settings.` | `LabelPhotoText.failedKeyRejected` | nothing on automatic; the no-key row on Ask again (the key was removed) |
| `notValidated` | `Validate your OpenRouter key in Settings.` | `Validate your OpenRouter key in Settings.` | nothing on automatic; `Validate your OpenRouter key in Settings.` on Ask again |

- **Web lookup** (`GenericFoodProposalReviewViewModel.search`, and the legacy
  `FoodWebDiscoveryViewModel.searchTheWeb`): the step runs after the address check and the O1.4 row,
  with Look up disabled while it runs; a change of terms, market or source cancels the tap. The view
  cancels a lookup only when the key stops being usable, never when the first-use check publishes "not
  usable" again while it runs.
- **Label photo** (`LabelPhotoScreenModel`): Read label with AI stays enabled for a saved key not yet
  validated; after the tap the screen awaits the step and only then sends the read. The composition
  root's `labelPhotoReadRefusal` keeps letting a not-validated key pass, since the screen checks it
  first.
- **Confirm suggestions** (`ConfirmEnrichmentSession`): the precondition is now "a key is saved", not
  "the key is valid in this session". The step runs inside the request loop after the cache, the
  cache-only stop, the closed-part stop, the ledger's admission, the gate for the part's use and the
  part-unavailable-today stop, and before the route check and the reservation, so the key is validated only when a request would be sent
  anyway, under the existing automatic-start rules (both switches on, a fresh Confirm, the debounce, once
  per subject) or on Ask again. A cached answer for the subject is shown without validating, as a cache
  hit sends nothing. Three new failures, `keyNotValidated`, `keyRejected` and `keyMissing` (diagnostics
  `key_not_validated`, `key_rejected`, `key_missing`), show no note (CE1 section 6) and on Ask again set
  the row above (`keyMissing`, like `keyRejected`, the no-key row).
- **Unwired adapter.** `GeminiFoodSearch` takes the same step before it asks for a request credential.

### K1.4 Key screen copy

The message shown for a saved key read at launch changes from `Revalidate the saved key before searching
the web.` to `The saved key is checked with OpenRouter the first time you use a feature that needs it.`
The legacy Gemini key screen's `Saved key needs revalidation` becomes `Saved key is checked when first
used`. No other string changes.

### K1.5 A key whose removal failed

If Remove key fails (the Keychain could not delete the key), or OpenRouter rejects the key (401) and
the Keychain cannot delete it or cannot even read it at that moment (the device locked during the
check), the retained key is never validated on first use for the rest of that
session, so a key the person asked to remove, or a key known to be rejected, is never sent again: the
step answers `noKey`, and the shared key model's journey state (`keyState`, which the composition root
passes to web lookup, label photo and Confirm suggestions) reads `missing`, so each journey shows the
O1.4 no-key row. Settings › OpenRouter follows the same state: the API key detail reads `Key missing`
and the label reads and Confirm suggestions rows are hidden. The unlock recheck does not clear this;
saving a new key, or an explicit Revalidate saved key that passes, does. After the app restarts, the retained key is a saved key like any other (the app
cannot tell it apart), so it is validated on first use; Settings still shows it saved, with Remove key.
Before this amendment it needed an explicit Revalidate in the new session.

Accepted limit: a key typed into the key field and rejected while the Keychain cannot be read is
treated as a new key, because the app cannot tell whether it matches the saved one at that moment.
If the person re-typed their saved key, that saved key is not marked as retained and may be checked
once more on first use after unlock (one extra key-only `v1/key` request to the listed destination,
no food data). With the Keychain readable, the same case removes the key as usual.

### K1.6 Scripted and test modes

- `-LabelPhotoKey unvalidated` (Debug, scripted label photo): the key now validates on first use with
  a scripted check owned by the screen's composition (`ScriptedLabelPhotoKeyCheck`): with
  Settings › OpenRouter on it always passes, sends nothing and makes the key valid for that screen; with
  the switch off it answers `notPermitted`. The blocked row no longer shows for that argument. This
  keeps the scripted route deterministic.
- `-LabelPhotoKey missing` and the default (valid) are unchanged. The scripted Confirm enrichment key
  source stays `valid`.

### K1.7 Contract tests

The tests listed in section 3 under "Contract tests"; code and tests cite them as K1.7.

## 3. Architecture gate

- **Responsibilities.** Application (`FoodLedgerApplication/OpenRouterEgress.swift`): the
  `OpenRouterKeyReadiness` answer, its O1.4 row mapping and the `OpenRouterKeyReadying` port;
  `OpenRouterAccess.blockedReason` no longer blocks on `notValidated`; `ConfirmEnrichmentSession` asks
  an injected `OpenRouterKeyReadying` at step 3a. Presentation: `FoodWebDiscoveryViewModel` implements
  the step over its existing validation path and owns the single in-flight task; each journey's view
  model calls the step at its send point and maps the answer to existing copy. Composition root: passes
  the shared key model to the live Confirm session and to the label photo screen, and the scripted
  check in scripted label photo mode.
- **Dependency direction.** Unchanged: presentation and the composition root depend on the application
  port; the application layer depends on no framework. The port is `@MainActor` and `Sendable`, as
  `FoodWebCredentialAuthorizing` already is; the session actor calls it across actors.
- **Invariants.** Nothing is sent at launch, on foreground, on the unlock recheck or on opening a
  screen; the switch is asked before validation; at most one `v1/key` request is in flight; a journey
  sends its request only after `ready`; a 401 removes the key; Confirm suggestions validate only where
  they would otherwise send; no new egress, payload, persisted state or format.
- **Extension axes.** A later OpenRouter route calls the same step at its send point; no route adds
  its own validation.
- **Contract tests** (synthetic keys and fakes only, `Packages/FoodLedgerKit/Tests`):
  1. Launch, the unlock recheck and reading the key state send nothing (`FoodWebDiscoveryFirstUseTests`).
  2. The first search validates once, then searches; a second search does not validate again.
  3. Three concurrent callers share one validation (`[1, 0]` requests).
  4. A 401 on the first-use check removes the key, sends nothing else and shows the rejected-key copy.
  5. A connection failure keeps the key, sends nothing else and answers `notValidated`.
  6. With the switch off nothing is sent and no key state changes; no saved key sends nothing.
  6a. A 401 whose delete fails, or a failed Remove key, leaves the key state `missing`; a second first
     use sends nothing.
  7. Web lookup review: a not-validated key is checked once before Look up; each non-ready answer
     sends no lookup and grants no credential; only a key that stops being usable cancels a lookup.
  8. Label photo: the tap validates once, then reads; each non-ready answer sends no read and shows its
     copy; Cancel during a pending check returns to editing at once and its later answer starts no read; the screen with a not-validated key is not blocked and sends nothing.
  9. Confirm suggestions: a not-validated key is validated once immediately before the first send; a
     cache hit, a cache-only Confirm, a closed part, a part unavailable today and a day at its limit or
     paused never validate; each non-ready answer sends nothing else and
     makes no route check; with the switch off the key is never checked; without a step a not-validated
     key sends nothing.
  10. `OpenRouterAccess.blockedReason` returns nil for `notValidated`, and each readiness maps to its
      O1.4 row.

## 4. Exact text changes

- [O1](openrouter-single-consent-v1-amendment.md): a dated note at the top; O1.4's table row `Key not
  validated this session` gains "Shown only when the first-use check of K1 did not complete; a saved key
  is otherwise validated on first use."; O1-D2's "turning the switch on validates nothing by itself (the
  owner taps Revalidate saved key, or the journey's blocked row says to)" gains "; since K1 the first
  OpenRouter action of the session validates it"; the section 3.5a policy text takes the Key validation
  entry below.
- [Label photo v1](label-photo-ai-prefill-v1.md): a dated note; P21 drops "when the key has not been
  validated this session" and adds "a saved key not yet validated this session is validated on the tap,
  before the read (K1)"; E8 gains "A saved key not yet validated in this session is validated on the
  first tap of the session, immediately before the read (K1)."; the 7.2 `Key not validated this session`
  row and the section 9 table name K1.
- [Confirm enrichment v1](confirm-enrichment-openrouter-v1.md): a dated note; CE1.1 rule 5 reads
  "**Key validated on first use (K1).** A saved key not yet validated in this session is validated by
  the shared first-use check immediately before the first request that would be sent, never for a cache
  hit or a Confirm that reads the cache only. If the check does not pass, nothing is sent and no note is
  shown."; the section 6 table row names K1; CE-T7 gains "or, for a saved key not yet validated in the
  session, validated by the shared first-use check immediately before the first request (K1)". The two section 11.1 rows take the same change as the privacy and egress rows below, so they stay
  identical to the egress list; CE1.1's trigger sentence reads "a key is saved (validated in this
  session, or on first use under rule 5)".
- [Privacy and egress](privacy-and-egress.md): each OpenRouter row's "with the user's own validated
  key" becomes "with the user's own key, validated in the session (on first use, immediately before the
  first request, K1)"; the One OpenRouter consent bullet gains a K1 sentence.
- [Privacy policy](privacy-policy.txt), OpenRouter section, Key validation entry:

```text
Key validation. When you save or revalidate a key, or, the first time in a session you use a feature that needs it, immediately before that request. Sends only the key, to check it; never food terms or any other data.
```

  and the Effective date moves to 1 December 2026.
- [App reference](app-reference.md): "Add or revalidate your key under **API key and privacy**, then
  submit" becomes "Add your key under **API key and privacy** (a saved key is checked the first time you
  use it in a session), then submit".

## 5. Compatibility and rollback

No stored record, archive, export or schema changes; the key, the consent switch and every format are
untouched. Rolling back restores the Revalidate step; nothing needs migrating.
