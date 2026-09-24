# Dead Air — Milestone 2 Architecture Plan

Last updated: 2026-09-24

Status: **Milestone 2 COMPLETE.** Steps 1–7 were implemented, validated, reviewed, and checkpointed through `dccb7ae`. `SplitOrSteal` is registered in production. The full harness passed **69/69** in **371.110 seconds**; harness-disabled production, real three-client, adversarial, disconnect, final-two, reset, and device-emulation validation satisfied the build spec §8.8 gate. `PROJECT_STATUS.md` records the evidence and non-blocking limits.

The implementation-order and checkpoint language below is retained as the approved build history, not as outstanding work. Milestone 3 planning starts from this completed one-event reference slice; Vote-Off is expected to need an additive shared `EventProtocol` input variant carrying a target, without redesigning `RoundManager`, `EventRegistry`, or `EventNetService`.

Read `AGENTS.md` for operating rules, `docs/MASTER_GAME_PLAN.md` for game design, `PROJECT_STATUS.md` for current build state, and **`docs/LORE_BIBLE.md` before writing any player-facing text** — it is authoritative for narrative canon. This document is the implementation contract for Milestone 2 only.

---

## 1. Scope

**Goal:** prove the Milestone 1 framework can run one real, networked, production-quality Dead Air event end to end in multiplayer. The vertical slice is **Split or Steal**.

**In scope:**

- A client↔server event transport (two RemoteEvents) with a single hardened server-side validator.
- The smallest possible extension to `EventContext` so events can reach clients and select participants deterministically.
- `SplitOrSteal` server module implementing the Established rules and the approved lifecycle.
- A minimal client event router plus only the UI Split or Steal requires.
- Harness coverage of everything testable without a second client, plus a defined multi-client Studio matrix.

**Out of scope.** Do not architect or implement: Vote-Off, Mystery Doors, Hot Mic, Marty Says, Red Light Green Light, Airtime, XP, levels, persistence, cosmetics, shop, inventory, power-ups, Marty's Mercy, paid revive, monetization, final visual polish, multiple maps, lobby overhaul, Marty voice/audio, the match HUD (LIVE bug, contestants-remaining counter), and the spectator camera.

**Deliberate non-goal — match pacing.** With only one registered event, Milestone 1's sole-eligible fallback repeats Split or Steal every round, eliminating at most two contestants per round. A 24-contestant match would take twelve or more rounds. That is expected. Test Milestone 2 at 2–6 contestants. Pacing is a Milestone 3 concern once more events exist.

---

## 2. Files to create and modify

### New — shared

| File | Responsibility |
| --- | --- |
| `src/shared/Net/EventProtocol.luau` | Payload `Kind` constants, exported payload types, and a pure inbound-shape validator used by both sides so client and server cannot drift. |
| `src/shared/Copy/EventCopy.luau` | **The single home for every player-facing string in Milestone 2** — event display name, Marty's announce line, choice labels, status and lock text, reveal and forfeit wording, elimination reasons. No player-facing text is written inline anywhere else. Reviewed as lore against `docs/LORE_BIBLE.md` §16, not as code. |

### New — server

| File | Responsibility |
| --- | --- |
| `src/server/Services/EventNetService.luau` | Owns the two remotes and holds exactly one `OnServerEvent` connection per inbound remote. Performs transport validation steps 1–6 and rate limiting, then dispatches to the active event scope. **Server-lifetime singleton** (see 4.1). It does **not** own the non-yield guarantee. |
| `src/server/Events/SplitOrSteal.luau` | The event definition and instance logic. |

### New — client

| File | Responsibility |
| --- | --- |
| `src/client/Events/EventClientRouter.luau` | Subscribes to the state remote, dispatches by `EventId`, guarantees teardown between rounds. |
| `src/client/Events/SplitOrStealClient.luau` | This event's view and intent logic. |
| `src/client/Ui/EventUi.luau` | Minimal reusable widgets: ScreenGui root, deadline-bound countdown, choice button row, status line, subtitle line, reveal panel. |

### Modified

| File | Change |
| --- | --- |
| `default.project.json` | Declare `ReplicatedStorage.DeadAirRemotes` containing `EventState` and `EventInput` RemoteEvents. |
| `src/shared/Config/GameConfig.luau` | Add `Net` and `Events.SplitOrSteal` blocks, plus the `Debug.SplitOrSteal` accelerated test profile (see 5.2). |
| `src/server/Events/EventTypes.luau` | Extend `EventContext`; document the reveal-before-eliminate rule, the input-handler non-yield rule, the RemoteFunction ban, and the test-profile flag. |
| `src/server/Services/PlayerStateService.luau` | Participant↔`Player` mapping and `GetInMatchIds()`. |
| `src/server/RoundManager.luau` | Build the per-event net scope and seeded `Random` into the context; release the scope in `_cleanup`. |
| `src/server/init.server.luau` | Construct `EventNetService`, register `SplitOrSteal`. |
| `src/client/init.client.luau` | Replace the Hello stub with the router bootstrap. |
| `src/server/Debug/StudioTestHarness.luau` | New scenarios (section 9). |
| `PROJECT_STATUS.md` | Milestone record. |

**Why the remotes are declared in `default.project.json` rather than created at runtime:** they exist before any script runs, so there is no ordering race and no `WaitForChild` timeout risk; they appear in the git diff; and instance creation stays out of code. Milestone 1 deliberately left this file untouched — Milestone 2 is the right time to change it.

---

## 3. Server/client data flow

```
                SERVER (authoritative)                            CLIENT (display + intent)

RoundManager._runEvent
  ├─ generates InstanceId
  ├─ creates and RegisterScope (identity/eligibility set, no handler yet)
  ├─ builds EventContext { ..., Random, GetPlayer,
  │                        GetParticipantId, Net }
  └─ SplitOrSteal:Start(context)              [non-yielding]
       ├─ selects 2 ids via context.Random
       ├─ calls context.Net.OnInput(handler, isEligible)  ← binds handler, scope active
       │    (selection first: isEligible closes over the two selected ids)
       ├─ Net.SendTo(participant, Started)        ──────►  Router: role = Participant
       └─ Net.SendTo(observer, Started)           ──────►  Router: role = Observer

     :Run(context)                              [yielding]
       ├─ ANNOUNCE   Wait(3s)                               Marty subtitle + participant cards
       ├─ DECISION   poll until both locked / lost / 12s
       │                                        ◄──────────  EventInput {InstanceId, "Choose", Choice}
       │    EventNetService validates ─► scope ─► _submit(id, choice)
       │    └─ Net.Broadcast(Locked, count only) ──────────►  "1 of 2 locked in"
       ├─ resolve internally (server memory only)
       ├─ SUSPENSE   Net.Broadcast(Suspense)     ──────────►  suspense beat, still no result
       │             Wait(2s); re-validate liveness
       ├─ REVEAL     Net.Broadcast(Revealed)     ──────────►  both choices + outcome
       ├─ context.Eliminate(...)   ← strictly AFTER the reveal fires
       └─ Wait(4s) best effort

RoundManager._cleanup
  ├─ token.Cancelled = true          ← inbound EventInput now rejected
  ├─ task.cancel(worker)             ← existing M1 protected cancellation
  ├─ SplitOrSteal:Cleanup(context)              [non-yielding, idempotent]
  │   └─ Net.Broadcast(Ended)                  ──────────►  Router tears down UI
  │        (outbound still permitted: scope registered, not yet released)
  └─ ReleaseScope (scope inactive; outbound now no-ops too)
```

**Privacy invariant.** A choice value exists only in server memory and in the `Revealed` payload. It is never written to an Attribute, a ValueObject, any replicated instance, or any pre-reveal payload. No payload before `Revealed` contains a choice, and `Locked` carries a count only — never who, never what.

---

## 4. Remote architecture

Two RemoteEvents. **No RemoteFunction anywhere.** `InvokeClient` yields, can hang indefinitely, and errors if the client leaves; that is incompatible with the Milestone 1 non-yield contract on `Eliminate`/`Cleanup` and with cancellation. Record this as a standing rule in `EventTypes.luau`.

### `EventState` (server → client)

Every payload carries the header `{ Kind, EventId, InstanceId, MatchId, Round }`.

| Kind | Audience | Contents |
| --- | --- | --- |
| `Started` | each in-match player individually | `Role` (`Participant`/`Observer`), `Participants` (`{UserId, DisplayName}` ×2), `AnnounceUntil`, `DecisionDeadline`, `MartyLine` |
| `Locked` | all in-match | `LockedCount` (0–2) only |
| `Suspense` | all in-match | `SuspenseUntil` only — carries no result information |
| `Revealed` | all in-match | `Outcome`, `Choices` (Resolved only), `AbsentUserIds`, `EliminatedUserIds`, `DisplayUntil` |
| `Ended` | all in-match | header only |

`Started` is sent per player rather than broadcast because `Role` differs per recipient. At 24 players or fewer the cost is irrelevant. There is no secret token: build spec §6.2 removed it, since the `Player` argument on `OnServerEvent` is unforgeable and eligibility already restricts submission to the two selected contestants.

`Started` carries both `AnnounceUntil` and `DecisionDeadline` as absolute `workspace:GetServerTimeNow()` timestamps, so the client renders the announce and decision phases from one message and survives a dropped packet. `Suspense` and `Revealed` are explicit messages because, under D-5, the decision phase can end early.

### `EventInput` (client → server)

Single shape: `{ InstanceId: string, Action: "Choose", Choice: "Split" | "Steal" }`.

There is no target, player, result, or timer field. The client cannot express one.

### `EventNetService` validation ladder

Applied in order. Every failure is silent: drop the message, never error, never reply. No feedback channel an exploiter could probe.

1. **Shape.** `type(payload) == "table"`; read only known keys (`InstanceId`, `Action`, `Choice`), validate each individually; cap `InstanceId` length. Never iterate or `pairs()` a client table, because it can contain Instances and cycles — which is also why unknown keys cannot be *detected*, only ignored. The validator returns a **fresh** table holding exactly the three known fields, so unknown extras are stripped at this boundary and the client's own table is never retained. A malformed known field rejects the message; an unknown extra field does not.
2. **Rate limit.** Per-`Player` token bucket from config. Excess dropped. State is keyed by `Player` and cleared on `PlayerRemoving` and on scope release, so memory is bounded.
3. **Active scope.** A scope must be registered **and** `scope.IsCancelled()` must be false. Between rounds nothing is registered, so all traffic is dropped. Inbound dispatch is gated on `IsCancelled()`, never on `IsActive()` — see 4.2.
4. **Instance token.** `payload.InstanceId` must equal the active scope's id. This is what rejects replays from a previous round.
5. **Identity.** The participant id is derived from the authenticated `player` argument via `PlayerStateService`. A client-supplied id or target is never read, because the payload has no such field.
6. **Eligibility.** The resolved id must be one of the two selected participants, must still be `InMatch`, and must be `Alive` (or `Revived`).

**Steps 1–6 are the whole of `EventNetService`'s responsibility.** After step 6 it calls the handler that was registered with it. The event only ever sees `(participantId, choice)`.

7. **Dispatch — owned by `RoundManager`, not the net service.** `immediate()` is a file-local function in `RoundManager.luau`. It is **not** exported and must **not** be duplicated. `RoundManager._makeContext` builds `context.Net.OnInput`, and that is where the event's handler is wrapped in `immediate()` before being registered with the net service. The net service therefore calls an already-guarded function and needs no knowledge of the non-yield contract.

### 4.1 `EventNetService` lifetime

`EventNetService` is a **server-lifetime singleton**: one instance per server, constructed once, holding exactly one `OnServerEvent` connection per inbound remote, and injected into every `RoundManager`.

This matters because `StudioTestHarness.luau` builds a fresh fixture per scenario across 26-plus scenarios. Constructing a net service per fixture would double-connect `OnServerEvent` and process every payload once per surviving connection. Construct it once at harness module scope and pass the same instance to every fixture's manager, exactly as production constructs it once in `init.server.luau`.

Scope registration is per event instance and is released in `RoundManager._cleanup`; the service itself is never torn down.

### 4.2 Scope state — two predicates, two directions

A scope carries **both** predicates. They are not interchangeable, and each direction reads exactly one:

| Predicate | True when | Gates | Used by |
| --- | --- | --- | --- |
| `IsCancelled()` | the event token is cancelled — stop, timeout, alive ≤ 1 (after any declared presentation hold, build spec §3.9), recovery, or a newer event | **inbound** `EventInput` dispatch (ladder step 3) | `EventNetService.OnServerEvent` |
| `IsActive()` | the scope is registered and `ReleaseScope` has not yet run | **outbound** `SendTo` / `Broadcast` | `context.Net.SendTo`, `context.Net.Broadcast` |

They deliberately disagree during one window: between `token.Cancelled = true` and `ReleaseScope`, `IsCancelled()` is true while `IsActive()` is still true. That window **is** `Cleanup`, and the asymmetry is the point — a cancelled event must no longer *accept* a contestant's choice, but must still be able to *tell* clients the event ended. Without it, `Ended` could never be delivered on any cancellation path and every client would sit on the router watchdog until the next `Started`.

After `ReleaseScope` both are terminal: inbound is rejected (no registered scope) and outbound no-ops.

---

## 5. Split or Steal lifecycle

### Definition

```
Id             = "SplitOrSteal"
MinParticipants = 2                     -- D-7
StudioOnly     = nil                    -- production event
TimeoutSeconds = derived in GameConfig  -- never a literal
```

`TimeoutSeconds` is computed in `GameConfig` as `Announce + Decision + Suspense + Reveal + Buffer` = `3 + 12 + 2 + 4 + 5` = **26 seconds**. Write the sum, not the number. A harness scenario asserts the derivation.

The event reads its phase timings from a profile rather than from fixed fields, so the harness can run deterministically (see 5.2). Production values are exactly the D-6 approved numbers and are not altered by this.

### Phases

**Announce → Decision → Suspense → Reveal → End.**

#### Create — non-yielding

Allocate the instance table only. No instances, no connections.

#### Start(context) — non-yielding, then returns

1. Snapshot `context.GetAliveIds()`.
2. Select two distinct ids uniformly at random using `context.Random` (D-9). Using the manager's seeded instance is what makes harness selection reproducible.
3. Record `_selected`, `_choices = {}`, `_announceUntil = now + 3`, `_decisionDeadline = _announceUntil + 12`.
4. Register the input handler via `context.Net.OnInput`. **This must follow step 2**, because the event-supplied `isEligible` predicate closes over the two selected ids and cannot be built before selection.
5. Send `Started` — per player, because `Role` differs per recipient — including the text-only Marty announce line (D-10). There is no token field; `InstanceId` travels in the header and is not a secret (build spec §6.2).

#### Run(context) — the only yielding phase

```
-- ANNOUNCE
if not context.Wait(AnnounceSeconds) then return end

-- DECISION  (D-5: no waiting out the clock)
while GetServerTimeNow() < _decisionDeadline do
    if bothLocked() then break end
    if not bothParticipantsLive() then break end     -- derived, see 5.1
    if not context.Wait(pollInterval) then return end
end

outcome = resolve()

-- SUSPENSE
Net.Broadcast(Suspense, { SuspenseUntil = now + SuspenseSeconds })
if not context.Wait(SuspenseSeconds) then return end
outcome = resolve()                                   -- re-validate, see 5.1

-- REVEAL
Net.Broadcast(Revealed, outcome)                      -- fires BEFORE any elimination
for each id in outcome.Eliminated do
    context.Eliminate(id, reason)
end
context.Wait(RevealSeconds)                           -- best effort; may be truncated
```

Input submitted during Announce is rejected — the decision window has not opened. Input submitted during Suspense or Reveal is rejected — the window has closed.

`context.Wait` returning `false` is the cancellation path. The event returns immediately and applies nothing. Cancellation before the reveal therefore produces **zero eliminations**.

**Reveal-before-eliminate is mandatory, not stylistic.** Milestone 1's `_runEvent` breaks its poll loop the instant `#GetAliveIds() <= 1` and cancels the worker. Under D-7, Steal+Steal at exactly two contestants remaining drops the match to zero alive; at three contestants it drops to one. In both cases the event can be cancelled the moment the elimination lands. Firing the reveal first is what guarantees the payload has already left the server.

Ordering alone is necessary but **not sufficient**, which Step 6 review proved on a real client: the payload arrives, and `Ended` follows roughly one 0.05s poll later, so the reveal is visible for about fifty milliseconds. The presentation hold of 5.1.6 and build spec §3.9 is the other half of the fix. Keep both — the ordering guarantees delivery, the hold guarantees the display window.

#### Resolution algorithm

```
liveA, liveB = isLive(A), isLive(B)          -- present, InMatch, Alive/Revived

if not liveA and not liveB:   Outcome = NoContest,  Eliminated = {}          -- D-3
elif not liveA:               Outcome = Forfeit(absent=A, survivor=B), {}    -- D-2
elif not liveB:               Outcome = Forfeit(absent=B, survivor=A), {}    -- D-2
else:
    choiceA = _choices[A] or "Split"                                         -- D-1
    choiceB = _choices[B] or "Split"
    Outcome = Resolved
    Split + Split  -> Eliminated = {}
    Split + Steal  -> Eliminated = { the Split contestant }
    Steal + Split  -> Eliminated = { the Split contestant }
    Steal + Steal  -> Eliminated = { A, B }                                  -- D-7: NoWinner is legal
```

`Forfeit` never reveals the absent contestant's locked choice, because D-2 says that choice is not honoured. Showing it would imply it mattered.

#### Eliminate(context, id, reason) — non-yielding

Notification only. Logging and an optional targeted payload. No state change.

#### Cleanup(context) — non-yielding, idempotent

Guard flag; clear `_choices`; broadcast `Ended`. Must tolerate a partially completed `Start` — for example, cancellation between selection and the first send.

**The event does not release the net scope.** `ReleaseScope` is `RoundManager`'s, and it runs *after* `Cleanup` returns (see §4.2 and the build spec §3.6) — which is precisely what lets this `Ended` broadcast leave the server on a cancelled event.

### 5.1 Derived behaviours

These follow from the locked decisions but were not stated verbatim. They were listed so they could be vetoed rather than discovered in code. **All six are now settled:** items 1–5 were approved and shipped in Steps 5–6, and item 6 was approved by Ian on 2026-09-24 for Step 7. Treat them as binding, not provisional.

1. **Early decision exit when a participant is lost.** If a selected contestant is no longer live, the outcome is already determined as Forfeit or NoContest, so the loop exits instead of burning the remainder of the 12 seconds. Derived from D-2 + D-3 + D-5. Without this the show sits in genuine dead air for up to twelve seconds after the outcome is fixed.
2. **Re-validation at the end of Suspense.** Liveness is re-checked immediately before the reveal fires, so the revealed outcome always matches what is actually applied. A participant lost during the two-second suspense downgrades the outcome to Forfeit or NoContest. The transition is one-way — a departed contestant cannot return mid-event.
3. **Forfeit hides the absent contestant's choice.** Direct consequence of D-2.
4. **Reveal precedes elimination.** Technical necessity described above.
5. **Announce-phase and post-decision input is rejected.** The 12-second window in D-6 is the decision window specifically.
6. **The event keeps its terminal presentation when the match is already decided.** `RoundManager` stops polling an active event as soon as `#GetAliveIds() <= 1`, which would otherwise cancel Split or Steal roughly one 0.05s poll after its own eliminations land — truncating the reveal on exactly the rounds that decide a match, and suppressing the forfeit/no-contest reveal entirely at two contestants. The event therefore declares a bounded presentation hold that the manager honours before that early exit. Normative contract: build spec §3.9. Derived from D-6 (the reveal is an approved 4-second phase) plus the reveal-before-eliminate rule in 5.1.4. **Added at Step 7 reconciliation and approved by Ian on 2026-09-24. `HoldPresentation` is the authoritative Step 7 solution and is binding, not optional.** `SplitOrSteal` requests `AnnounceSeconds + SuspenseSeconds + RevealSeconds`: **9s** in production (3 + 2 + 4) and **0.75s** under the harness profile (0.25 + 0.25 + 0.25). The event's `TimeoutSeconds` is unchanged at 26s. **Corrected 2026-09-24** from the original `Suspense + Reveal` (6s / 0.5s): the manager latches the hold the instant `alive <= 1`, but a final-two contestant lost during Announce cannot be resolved until Announce ends, so the shorter hold could expire mid-reveal. Build spec §3.9 carries the trace and the reason Decision never contributes.

### 5.2 Studio harness test profile

**Problem.** At the approved D-6 timings a single Split or Steal round takes up to 21 seconds. Every harness fixture is seeded with `Config.Match.MinimumPlayers` = 6 contestants (`StudioTestHarness.luau`), and the event eliminates at most 2 per round, so a full match needs 3–5 rounds. Against `Config.Debug.ScenarioTimeoutSeconds` = 45 that is not survivable:

| Scenario shape | Per round | Rounds | Total | Result |
| --- | --- | --- | --- | --- |
| Choices submitted immediately (D-5 early resolve) | ~10s | 3 | ~35s | passes, no margin |
| Same, with one Split+Split round | ~10s | 5 | ~53s | **times out** |
| No submission, full 12s decision window | ~22s | 2+ | ~47s | **times out** |
| Two-match scenarios (`CompletedMatchCount` = 2) | — | — | 70–110s | **times out** |

**Resolution.** Add `Config.Debug.SplitOrSteal` with accelerated Announce, Decision, Suspense, and Reveal values, mirroring the existing precedent where `RoundManager` swaps `Config.Match.CountdownSeconds` for `Config.Debug.CountdownSeconds` when `registry:IsStudioHarness()` is true. The debug `TimeoutSeconds` is derived from the debug components by the same sum.

`SplitOrSteal` selects the profile from a new `EventContext.TestProfile: boolean`, set by `RoundManager.new` from `registry:IsStudioHarness()`.

**This cannot leak into production.** `IsStudioHarness()` already requires both `RunService:IsStudio()` and `Config.Debug.EnableStudioHarness`, and a published server satisfies neither. A harness scenario must assert that a registry constructed without the harness flag reports `TestProfile = false` and yields the production timings.

Choose debug values that keep every scenario, including two-match ones, comfortably inside `ScenarioTimeoutSeconds`, and record the measured full-suite runtime in `PROJECT_STATUS.md`. Do not change `ScenarioTimeoutSeconds` instead — a longer timeout hides slow scenarios rather than fixing them.


---

## 6. UI / client architecture

`src/client/init.client.luau` becomes a three-line bootstrap that requires the router.

### `EventClientRouter`

Owns all lifecycle:

- A single `EventState.OnClientEvent` connection.
- A registry of `{ [EventId] = clientModule }`.
- Tracks `_activeInstanceId`. **Started payloads always transition:** tear down old view, set `_activeInstanceId` to the new instance, set up new view. **All other payloads (Locked, Suspense, Revealed, Ended) must have `InstanceId == _activeInstanceId` to be processed; payloads for any other InstanceId are silently dropped.** This is the client-side stale-message guard: delayed packets from earlier events are rejected, not teardown triggers.
- Calls the module's `Teardown()` on `Ended` and on a new `Started`. **Not on respawn** — see below.
- **Watchdog.** If a phase deadline passes with no follow-up message for `Config.Net.ClientWatchdogSeconds`, the client falls back to a silent neutral waiting state with no new copy. It never self-resolves, never auto-submits, and never guesses an outcome.

**Respawn does not end an event.** `CharacterAdded` is ignored: the `ScreenGui` uses `ResetOnSpawn = false` and the router lives in StarterPlayerScripts, which runs once per player rather than once per spawn. **Character lifecycle is not contestant lifecycle** — standing in the episode is server state, and dying or respawning changes none of it. Tearing down on respawn would strip a selected participant's buttons mid-decision for an incidental death, destroying the only way to exercise a right the server still recognised. Build spec §7.5.

### `SplitOrStealClient`

Exposes `Start(payload)`, `Update(payload)`, `Teardown()`.

- **Announce (both roles):** participant cards, Marty subtitle bottom-centre, countdown to `AnnounceUntil`.
- **Decision — participant:** opponent name, countdown to `DecisionDeadline`, two large buttons. After submitting: buttons disabled, locked state shown, no re-send (D-8).
- **Decision — observer (D-4):** identical minus the buttons, plus the anonymous lock indicator. It opens on `ObserverLocked0`, which is an initial render state: the server never sends a `Locked` with a count of zero (build spec §2.1.1).
- **Suspense (both roles):** neutral tension state driven by `SuspenseUntil`. No result information is present client-side at this point.
- **Reveal (both roles):** both choices side by side with the outcome, driven by `DisplayUntil`. `Choices` is an array of `{ UserId, Choice }` records; each contestant's choice is found by matching `UserId` against the cards from `Started`, **never** by array position (build spec §2.1, §6.7).

Announce→Decision is the one transition with no server message; the client makes it locally on `AnnounceUntil`. It is presentation-only, and build spec §3.8 is what keeps the server's acceptance window aligned with it.

### `EventUi`

Deliberately thin: a `ScreenGui` root with `ResetOnSpawn = false`; a countdown label that recomputes `deadline - workspace:GetServerTimeNow()` on `RenderStepped` and never runs a local countdown; a horizontal button row; a status line; a subtitle line; a reveal panel. Mobile: buttons at least 44 px, anchored centre-upper so the thumbstick and jump zones stay clear per the Established UI rules. No theming pass, no animation system.

It also owns the **single** `{brace}` substitution helper for the §4 copy templates, so `EventCopy` stays data-only and no event client scatters its own `gsub`. Exact surface in build spec §7.3.

### 6.1 Player-facing copy

**Every string a player can read lives in `src/shared/Copy/EventCopy.luau`.** No inline player-facing text anywhere else — not in the event module, not in the client modules, not in `context.Eliminate` reason arguments. One file so the whole narrative surface can be reviewed at once.

Milestone 2's copy surface: the event display name, Marty's announce line, the two choice labels, the locked/waiting status strings, the suspense line, the reveal and forfeit wording, and the elimination reasons.

It is reviewed as lore, not as code, against the checklist in `docs/LORE_BIBLE.md` §16. Binding constraints:

- **Marty's announce line is Stage 1 register** — "the show holds" (`LORE_BIBLE.md` §12). Polished, warm, practiced, in control. Not menacing, not knowing, not winking at the player. His nature and intent stay unresolved; a single line must not imply otherwise.
- **Elimination is not death.** Use "eliminated". Never "killed", "died", "dead", "destroyed", "gone for good", or anything implying permanent erasure or a confirmed exit.
- **Nothing settles a protected mystery**, including by implication. No copy asserts what Marty is, what winning does, where Studio 9 is, or what the audience is.
- **Preserve modal language.** "May" stays "may".

### Spectating during an event

Eliminated contestants are `Spectating` and remain `InMatch`, so they receive the observer view. They keep whatever camera Milestone 1 gives them. No spectator camera in Milestone 2.

---

## 7. Changes to Milestone 1 interfaces

Each change is justified by a concrete Split or Steal requirement. Nothing else is touched.

### `EventContext` — eight additions

The first seven were approved before Step 1. `HoldPresentation` was added by the Step 7 reconciliation; nothing else about the context changed.

| Addition | Why it is required |
| --- | --- |
| `Random: Random` | The event must select two contestants at random. Handing it the manager's seeded instance is the only way harness selection is reproducible. Events currently have no random source at all. |
| `GetInMatchIds() -> { string }` | `Started` is recipient-specific because `Role` differs per player, so `Broadcast` cannot deliver it. The event must address every in-match contestant individually, including the eliminated/spectating observers of §6 and D-4, and `GetAliveIds` excludes them. Returns participant ids only; `GetPlayer` remains the controlled lookup when a `Player` is needed. |
| `GetPlayer(id) -> Player?` | Needed to send to a participant. Returns `nil` for simulated or disconnected participants. |
| `GetParticipantId(player) -> string?` | Needed by the net validator to resolve the authenticated sender. Never reads a client-supplied id. |
| `GetCard(id) -> ParticipantCard?` | The protocol identifies contestants numerically, and the event has no other way to turn a participant id into a `UserId`/`DisplayName` pair. Making this the single conversion is what keeps `Started.Participants`, the `Revealed.Choices` keys, `EliminatedUserIds`, and `AbsentUserIds` consistent — and is what removed the simulated-contestant id collision (build spec §6.6). |
| `Net: { SendTo, Broadcast, OnInput }` | The event has no way to reach a client today. Scoping this through the context rather than requiring a service directly lets the manager auto-stamp the instance token, no-op every outbound call once the scope is released, and release the handler in `_cleanup` — which is exactly what makes the lifecycle safe. `OnInput` wraps the handler in `RoundManager`'s local `immediate()` before registering it with the net service. |
| `TestProfile: boolean` | Lets an event choose accelerated harness timings without a second definition. Set by `RoundManager.new` from `registry:IsStudioHarness()`, which already requires both `RunService:IsStudio()` and `Config.Debug.EnableStudioHarness`. Required by 5.2; mirrors how the manager already picks `_countdownSeconds` and `_stageSeconds`. |
| `HoldPresentation(seconds) -> ()` | The manager cancels an active event the moment `#GetAliveIds() <= 1`, so an event that eliminates its way to a decided match loses its own reveal. The event is the only party that knows how long its terminal presentation needs, and — because it reads a profile — the only party that knows the right number in both the production and harness profiles. Declaring it once in `Start` lets the manager grant a bounded grace without learning anything event-specific. Non-yielding setter; latched and clamped by the manager. Required by 5.1.6; normative contract in build spec §3.9. |

`Random`, `GetPlayer`, `GetParticipantId`, and `Net` are scope-aware, and the two directions part ways at cancellation (§4.2). On cancellation, `OnInput` dispatch stops immediately, matching the existing behaviour where `GetAliveIds` returns `{}`. Outbound `SendTo` and `Broadcast` keep working until `ReleaseScope` runs after `Cleanup`, so a cancelled event can still deliver `Ended`. `TestProfile` is a constant for the lifetime of the manager. `HoldPresentation` is not scope-aware: it writes a per-event-token number and is meaningful only before cancellation, because cancellation is precisely what it exists to defer.

`GetInMatchIds` is scope-aware in the same way as `GetAliveIds`: it returns `{}` once the token is cancelled. `Net.Broadcast` derives its audience inside the manager gated on `IsActive()`, so `Ended` still reaches clients during `Cleanup`. `GetCard` is scope-aware like `GetPlayer` and returns `nil` once cancelled.

**Cards are resolved once, at selection.** `SplitOrSteal` calls `GetCard` for both selected contestants when it picks them and caches the two results on the event instance; every later numeric reference reads from that cache. This is required for correctness, not speed: `RemoveParticipant` deletes the record, so a disconnected contestant has no card left to resolve — yet the forfeit path must still name them in `AbsentUserIds`. See build spec §2.1.

### `PlayerStateService` — three additions

A private `_playerById` map, populated in `AddPlayer` and cleared in `RemoveParticipant`, exposed as `GetPlayer(id)` and `GetIdForPlayer(player)`; plus `GetInMatchIds()` for the broadcast audience; plus `GetCard(id)` as the single participant-id-to-`ParticipantCard` conversion.

Simulated contestants have no `Player` and so need a numeric identity of their own. They receive **sticky negative synthetic `UserId`s assigned from `-1` downward**, stored on the participant record and written only inside the already Studio-harness-gated `AddSimulatedParticipant`. Real participants keep their actual `Player.UserId`, and production authentication is untouched. Build spec §1.5 fixes the convention; §6.6 records why the previous `UserId = 0` rule was defective.

**The `Player` instance must not be added to `ParticipantSnapshot`.** That type is shared and is cloned into snapshots; a live Instance reference does not belong there.

### `RoundManager` — three surgical edits, plus one at Step 7

Steps 3–5: accept `net` as an injected dependency so the harness can pass a stub; generate an `InstanceId` per event token; extend `_makeContext`; release the net scope in `_cleanup`.

Step 7 adds exactly one more: the `#GetAliveIds() <= 1` early exit in `_runEvent`'s poll loop honours a bounded, event-declared presentation hold before it breaks (build spec §3.9). The state machine, recovery, timeout, stop and cancellation logic are otherwise untouched, and the hold is clamped so it can never defer the timeout.

### No changes required

`EventRegistry`, `MatchStateService`, the `GameTypes` match types, the transition graph, and the recovery path are sufficient as written. The Milestone 1 timeout, stop and cancellation *contracts* need no modification — the Step 7 hold is evaluated inside them, never around them.

---

## 8. Failure, disconnect, and timeout handling

| Situation | Behaviour |
| --- | --- |
| A participant never chooses | Treated as Split at the deadline (D-1); resolve normally. |
| One participant disconnects | Their record is already deleted by `PlayerRemoving`, so they vanish from `GetAliveIds`. Forfeit: the remaining contestant survives regardless of their own choice (D-2). No eliminations. `context.Eliminate` on a deleted id returns `false` — treat that as "already gone", not an error. |
| Both participants disconnect | NoContest (D-3). No eliminations. Fire `Ended` and return. If this drops the match to one or zero alive, Milestone 1's poll loop ends the match correctly. |
| Both choose Steal | Both eliminated. At exactly two contestants remaining this legitimately ends the match with `NoWinner` (D-7). Intentional. |
| Manager cancels mid-event (stop, timeout, alive ≤ 1) | `context.Wait` returns `false` → return immediately, apply nothing, `Cleanup` releases everything. No partial elimination. |
| Match becomes decided mid-event (alive ≤ 1) | The manager grants the event its declared presentation hold before cancelling, so the reveal that decided the match is actually seen (build spec §3.9). The hold is an upper bound: a normal `Run` returns first. `Stop`, an event error and the timeout all still pre-empt it. |
| Event exceeds `TimeoutSeconds` | Milestone 1 aborts the match. This must never happen in normal play, which is why `TimeoutSeconds` is a config sum with a five-second buffer and a harness scenario asserts the sum exceeds the worst-case lifecycle. |
| Server shutdown | `BindToClose` → `Stop` → the cancellation path above. |
| Input handler errors | Caught by `immediate()`. The submission is dropped and the event continues. A malformed client cannot abort a match. |
| Client never receives `Revealed` | Router watchdog shows a neutral waiting state. The server outcome is already authoritative and unaffected. |
| Rate-limited, invalid, or replayed input | Silently dropped. |

---

## 9. Multiplayer test plan

### Stays in the Studio harness

One real Studio player plus simulated `test:NN` participants. The harness constructs the event directly, so it can call the event's internal `_submit(id, choice)` and bypass only the remote transport. **No production-reachable backdoor is introduced** — the seam exists because the harness owns the instance, not because a gate was added.

New scenarios:

- `SplitOrStealSelection` — seeded selection picks exactly two distinct alive ids, reproducibly across runs.
- `SplitOrStealOutcomes` — all four combinations produce the Established eliminations.
- `SplitOrStealTimeout` — no choice submitted; D-1 default applied; no abort.
- `SplitOrStealEarlyResolve` — both lock at t+2s; the event does not wait out the remaining decision window (D-5).
- `SplitOrStealDisconnect` — one participant removed mid-decision; forfeit; survivor survives regardless of their choice; zero eliminations (D-2).
- `SplitOrStealDisconnectDuringSuspense` — participant removed after resolution but before reveal; outcome downgrades to Forfeit; revealed outcome matches what is applied (derived behaviour 2).
- `SplitOrStealBothDisconnect` — NoContest; no eliminations; clean end (D-3).
- `SplitOrStealMutualGreedNoWinner` — two contestants remaining, both Steal, match ends `NoWinner` (D-7).
- `SplitOrStealRevealOrdering` — asserts the `Revealed` broadcast is recorded **before** any elimination.
- `SplitOrStealStaleInstance` — a submission carrying a previous round's `InstanceId` is rejected.
- `SplitOrStealDuplicate` — a second submission from the same participant is rejected (D-8).
- `SplitOrStealIneligible` — submissions from a non-selected contestant, an eliminated contestant, and a lobby-waiting player are all rejected.
- `SplitOrStealWindowGuards` — submissions during Announce, Suspense, and Reveal are all rejected.
- `SplitOrStealCancellation` — manager `Stop` mid-decision; zero eliminations; `Cleanup` once; `Ended` still broadcast while a post-cancellation submission is rejected (§4.2); net scope released afterwards.
- `SplitOrStealCleanupIdempotent` — double `Cleanup` is safe.
- `EventNetValidation` — payloads with a malformed **known** field (non-table, wrong types, oversized `InstanceId`, missing field, an Instance *in a known field*) are all dropped without erroring. A payload whose three known fields are valid stays valid even when it carries unknown extra fields; those are stripped and never reach event logic.
- `EventNetRateLimit` — a burst beyond the budget is dropped, the connection survives, and a later legitimate submission still works.
- `SplitOrStealTimeoutBudget` — asserts `TimeoutSeconds > Announce + Decision + Suspense + Reveal` for both the production and the debug profile.
- `SplitOrStealProfileIsolation` — a registry constructed without the harness flag reports `TestProfile = false` and yields the production D-6 timings; the accelerated profile is unreachable outside the harness.
- `SplitOrStealWindowGuards` additionally pins build spec §3.8: input before `AnnounceUntil` is rejected, and the acceptance window is the advertised `[AnnounceUntil, DecisionDeadline)` rather than the moment `Run` flips the phase.
- `EventNetScopeIsolation` — a submission against a previous fixture's instance id is rejected after a second fixture starts, the second fixture is unaffected, and exactly one `OnServerEvent` connection exists.
- `SplitOrStealStartedAudience` — the real Studio player receives exactly one `Started`, with `Role == "Participant"` when selected and `Role == "Observer"` when not, and still receives it while `Spectating` — proving the audience comes from `GetInMatchIds`, not `GetAliveIds`.
- `HarnessSyntheticIdentity` — the five simulated contestants hold five distinct negative `UserId`s, none equal to the real player's; the real player keeps its actual `Player.UserId`; a removed and re-added `test:01` keeps the same synthetic id; `GetCard` returns a well-formed card for a real and a simulated participant and `nil` for an unknown id.
- `SplitOrStealSimulatedPairIdentity` — with the real player eliminated so that two simulated contestants must be selected, `Choices` carries two distinct negative keys with each contestant's own choice, a mutual steal yields two distinct `EliminatedUserIds`, and a double disconnect yields two distinct `AbsentUserIds` — the last of which also proves the cards were cached at selection.

Added at Step 7 for the presentation hold and production registration (build spec §5.3 is authoritative for the exact assertions):

- `EventHoldNotRequested` — an event that declares no hold still exits immediately at `alive ≤ 1`. Pins the behaviour `ActiveDepartures` depends on.
- `SplitOrStealFinalRevealHold` — final two, Split+Steal: `Revealed` is broadcast and `Ended` follows no earlier than `RevealSeconds` later; result `Winner`.
- `SplitOrStealFinalForfeitReveal` — final two, one contestant removed mid-decision: a `Forfeit` `Revealed` is broadcast **before** `Ended`; result `Winner` = survivor.
- `SplitOrStealFinalNoWinnerHold` — final two mutual steal: `Revealed` precedes `Ended` by the hold; result `NoWinner` with a nil `WinnerId`.
- `EventHoldRespectsTimeout` — a hold longer than the event timeout neither defers the deadline nor converts a decided match into `Aborted`.
- `EventHoldRespectsStop` — `Stop` during a hold cancels immediately, `Cleanup` runs once, `Ended` is still broadcast.
- `ProductionRegistrationContract` — a registry built without the harness flag accepts `SplitOrSteal` and rejects `DebugEvent`.
- `SplitOrStealAnnounceDisconnectHold` — final two, a selected contestant removed **during Announce**: the forfeit reveal is broadcast and still displayed for the full `RevealSeconds` before `Ended`, and the match result stays correct. Added 2026-09-24; this is the scenario that fails at the superseded 6s hold.

All 26 existing Milestone 1 scenarios must continue to pass unchanged. Build spec §5 is authoritative for the exact assertions; this list is the summary.

Scenarios run on the accelerated profile from 5.2. Every scenario, including two-match ones, must finish inside `Config.Debug.ScenarioTimeoutSeconds` without raising that value, and the measured full-suite runtime is recorded in `PROJECT_STATUS.md`.

### Requires real multi-client Studio

Start Server plus three real players — Participant A, Participant B, and non-selected Observer C. These cannot be faked in the harness.

**Correction made at Step 7 reconciliation.** This section originally said the harness would add simulated contestants to reach `Config.Match.MinimumPlayers = 6` so 2–3 human testers would suffice. That is wrong for these items: simulated fill exists only in the harness bootstrap branch and is unreachable from the production path these tests must exercise. The approved procedure is instead a temporary, never-committed reduction of `Config.Match.MinimumPlayers` for the duration of the session, with the production value of 6 restored and verified before checkpointing. Build spec §8.8 is normative for the topology, the rules governing the temporary value, and the list of things that may **not** be weakened to make a test pass.

1. Full remote round trip in both directions with real `Player` instances.
2. **Privacy.** With client A having chosen, inspect client B — the choice must be absent from B's memory and from replicated state until `Revealed`. Repeat with the roles reversed.
3. Countdown agreement across two clients against `workspace:GetServerTimeNow()`, through all four timed phases.
4. Participant and observer views rendering simultaneously and correctly (D-4).
5. Real disconnect: close one participant's client mid-decision; verify the forfeit and that the survivor's UI resolves.
6. Both participants close during the decision window.
7. Late joiner arrives mid-event — receives nothing, UI stays clean, joins the next match.
8. Mobile emulation on one client: touch targets usable, thumbstick and jump zones unobstructed.
9. **Exploit smoke test** from one client's console: fire `EventInput` with a forged `InstanceId`, with garbage types in the known fields, with fabricated extra fields (`Target`, `Outcome`, an Instance), and in a spam loop. Expected: forged ids, garbage known fields, and the spam excess are all dropped; a fabricated extra field is stripped and has **zero effect** — it never reaches event logic, changes no outcome, and grants no capability, so a submission carrying one is still counted as that participant's own valid choice. No server error, no unauthorized state change, and the legitimate flow still works afterwards.
10. Two consecutive Split or Steal rounds, exercising the sole-eligible fallback, with correct teardown between them.
11. Mutual greed at two contestants remaining: confirm the match ends `NoWinner` and resets cleanly (D-7).

---

## 10. Static and runtime validation plan

Every checkpoint ends with the three checks mandated by `AGENTS.md`:

1. `stylua --check src`
2. `selene src`
3. The pinned Luau analysis sequence — fetch `globalTypes.PluginSecurity.d.luau` for luau-lsp 1.70.0, regenerate the sourcemap with `rojo sourcemap`, then `luau-lsp analyze --platform roblox --sourcemap … --definitions … src`.

Every new file carries `--!strict` and uses the same sealed `typeof(setmetatable(...))` class pattern Milestone 1 uses.

Then the full harness run, then the multi-client matrix, then a harness-disabled Play session confirming the production path boots with the event registered and no harness execution.

---

## 11. Implementation order

Each step is independently reviewable and ends with the three static checks.

1. **Config, protocol, project file.** `GameConfig` `Net` + `Events.SplitOrSteal` + `Debug.SplitOrSteal` blocks with `TimeoutSeconds` derived from its components in both profiles; `EventProtocol`; `default.project.json` remotes. No behaviour yet.
   *Checkpoint: static checks pass; Rojo syncs and the remotes appear in Studio.*
2. **`PlayerStateService` mapping.** `_playerById`, `GetPlayer`, `GetIdForPlayer`, `GetInMatchIds`.
   *Checkpoint: all 26 existing harness scenarios still pass unchanged.*
3. **`EventNetService`, `EventContext` extension, `RoundManager` wiring.** Validation steps 1–6 in the net service; `immediate()` wrapping stays in `_makeContext`; the service is constructed once per server and once at harness module scope; `TestProfile` and `Random` on the context; scope registration, rate limiting, `_cleanup` release.
   *Checkpoint: `EventNetValidation` and `EventNetRateLimit` pass; all 26 existing scenarios still pass; no duplicate `immediate()` exists in the tree.*
4. **`EventCopy` module.** Transcribe every Milestone 2 player-facing string from build spec §4 into `src/shared/Copy/EventCopy.luau`, against `docs/LORE_BIBLE.md` §16 and the constraints in 6.1. No consumer yet. This precedes `SplitOrSteal` because `Started.MartyLine` and the `context.Eliminate` reasons are required by that module, and 6.1 forbids any player-facing literal inside it.
   *Checkpoint: static checks pass; the file matches build spec §4 exactly; no player-facing literal exists anywhere else in `src/`.*
5. **`SplitOrSteal` server module, plus the identity wiring it depends on.** Full five-phase lifecycle, profile-driven timings, consuming `EventCopy` for the Marty announce line and the elimination reasons. No client yet. This step also owns three pieces of context wiring that step 3 was committed without, because the event is their first consumer:
   - `EventContext.GetInMatchIds` — declared in build spec §3.5 and §3.6 and in section 7 above, but absent from `EventTypes.luau` and `RoundManager._makeContext`. `SplitOrStealStartedAudience` depends on it.
   - `PlayerStateService.GetCard` and the sticky synthetic-id fields of build spec §1.5 and §3.3, exposed as `EventContext.GetCard`.
   - The selection-time card caching required by build spec §2.1.

   *Checkpoint: all Split or Steal harness scenarios pass inside `ScenarioTimeoutSeconds`, including `SplitOrStealProfileIsolation`, `SplitOrStealStartedAudience`, `HarnessSyntheticIdentity`, and `SplitOrStealSimulatedPairIdentity`; `DebugEvent` and the full Milestone 1 suite unaffected.*
6. **Client router, `EventUi`, `SplitOrStealClient`,** consuming `EventCopy`. Contracts are fixed in build spec §7; the substeps are:
   1. Prerequisites: the `ChoiceRecord` wire correction (build spec §6.7) and the input-acceptance-window correction (build spec §3.8). *Checkpoint: static checks; full harness suite green.*
   2. `EventUi` shell, no router. *Checkpoint: static checks.*
   3. `EventClientRouter` against a stub module. *Checkpoint: stale / unknown / duplicate routing observed in Studio.*
   4. `SplitOrStealClient`. *Checkpoint: build spec §5.2 group B.*
   5. `init.client.luau` bootstrap. *Checkpoint: full group B, clean Output.*

   *Checkpoint: static checks pass; build spec §5.2 group B passes via the harness path.* **Not** a production Play session: `SplitOrSteal` is unregistered until step 7 and `MinimumPlayers` is 6, so a lone Studio player cannot start a match. Group C multi-client items are unreachable until step 7.
7. **Production integration.** The lifecycle correction, registration, and the end-to-end validation that only registration makes reachable. Build spec §8 is the normative Step 7 contract and §8.9 is the ordered sequence with its STOP gates; do not improvise an order from this summary.
   *Checkpoint: build spec §8.9 gates 1–9 all green, including the full harness suite and all eleven §9 multi-client items across groups C and D.*
8. **`PROJECT_STATUS.md`** record: the measured harness suite runtime, the group A–D results with VERIFIED and DEFERRED separated, and the session changelog per AGENTS rule 9. Milestone 2 may be called complete only when build spec §8.8's gate is satisfied.

Steps 1–5 are server-only and fully harness-verifiable. If Milestone 2 has to stop early, stopping after step 5 leaves a coherent, tested, unregistered module rather than a half-wired feature. Within step 7 the equivalent safe stopping point is build spec §8.9 gate 4: the lifecycle correction is complete and proven, with the event still unregistered.

**Renumbering note.** Step 7 previously read "Register in `init.server.luau`" and step 8 was a separate hardening pass. The Step 7 reconciliation merged them, because the hardening items and the lifecycle correction are prerequisites for calling the integration done rather than a later polish pass. The old step 9 is now step 8.

---

## 12. Approved decisions

Locked by Ian on 2026-09-21. These are **Established**.

| ID | Decision |
| --- | --- |
| D-1 | No choice by the 12-second deadline counts as **Split**. |
| D-2 | A selected contestant who disconnects **forfeits**. The remaining selected contestant survives regardless of their own choice. A disconnected contestant's previously locked choice is **not** honoured. |
| D-3 | If both selected contestants disconnect, apply no additional event eliminations and end the event cleanly. Normal match and player-state handling owns their departures. |
| D-4 | Non-selected in-match contestants receive the **live simplified observer view**: selected contestants, shared countdown, anonymous locked count, suspense, then simultaneous reveal. Choice values are never exposed before reveal. |
| D-5 | Resolve as soon as both valid choices are locked. Do not wait out the remaining decision timer. Enter suspense immediately. |
| D-6 | Announce 3s, Decision 12s maximum, Suspense 2s, Reveal 4s, timeout safety buffer 5s. Derived worst-case `TimeoutSeconds` = **26s**. Values stay centralized and configurable. |
| D-7 | `MinParticipants = 2`. At exactly two contestants remaining Split or Steal is allowed. If both choose Steal, both are eliminated and the match may legitimately end with `NoWinner`. Mutual greed resulting in nobody winning is intentional Dead Air gameplay. |
| D-8 | The first valid choice is final. No changing after lock. |
| D-9 | Pure uniform random participant selection. No recent-selection weighting. |
| D-10 | A minimal text-only Marty subtitle during the announce phase. No voice or audio system yet. |

**Presentation lifecycle (clarified and Established):** Announce → Decision → Suspense → Reveal → End. The server determines the result before the reveal, but no choice or result information reaches any client until the `Revealed` payload.

Derived behaviours that follow from these decisions are listed in section 5.1. All six are settled: 1–5 shipped in Steps 5–6, and 6 — the presentation hold — was approved on 2026-09-24.

---

## 13. Standing constraints

- The server remains authoritative over contestant state, event outcomes, eliminations, and match flow.
- Clients submit intent only.
- Never trust a client-provided player target, result, timer, elimination, or event state.
- Milestone 1 architecture is extended, never replaced, unless a concrete defect requires otherwise.
- Production events obey the Established timeout and cancellation contracts.
- Deadlines use `workspace:GetServerTimeNow()` absolute timestamps wherever client countdown synchronization is needed.
- The event cleans up safely on cancellation, timeout, match abort, disconnect, and server shutdown.
- Do not silently invent gameplay behaviour. Flag it instead.
- `docs/LORE_BIBLE.md` is authoritative for narrative canon. Do not resolve a BLACK BOX mystery, promote Working Direction to Established Canon, or invent a date, name, organization, or historical event. Flag the conflict instead.
