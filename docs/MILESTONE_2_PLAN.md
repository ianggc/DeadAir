# Dead Air — Milestone 2 Architecture Plan

Last updated: 2026-09-21

Status: **Approved architecture direction. Not implemented.**

Read `AGENTS.md` for operating rules, `docs/MASTER_GAME_PLAN.md` for game design, and `PROJECT_STATUS.md` for current build state. This document is the implementation contract for Milestone 2 only.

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

### New — server

| File | Responsibility |
| --- | --- |
| `src/server/Services/EventNetService.luau` | Owns the two remotes, holds the single persistent `OnServerEvent` connection, performs all transport-level validation and rate limiting, dispatches to the active event scope. |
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
| `src/shared/Config/GameConfig.luau` | Add `Net` and `Events.SplitOrSteal` blocks. |
| `src/server/Events/EventTypes.luau` | Extend `EventContext`; document the reveal-before-eliminate rule, the input-handler non-yield rule, and the RemoteFunction ban. |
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
  ├─ generates EventToken (InstanceId)
  ├─ builds EventContext { ..., Random, GetPlayer,
  │                        GetParticipantId, Net }
  └─ SplitOrSteal:Start(context)              [non-yielding]
       ├─ selects 2 ids via context.Random
       ├─ registers input handler
       ├─ Net.SendTo(participant, Started + Token) ──────►  Router: role = Participant
       └─ Net.Broadcast(Started, no Token)         ──────►  Router: role = Observer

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
  ├─ cancels worker, releases net scope
  └─ SplitOrSteal:Cleanup(context)              [non-yielding, idempotent]
       └─ Net.Broadcast(Ended)                  ──────────►  Router tears down UI
```

**Privacy invariant.** A choice value exists only in server memory and in the `Revealed` payload. It is never written to an Attribute, a ValueObject, any replicated instance, or any pre-reveal payload. No payload before `Revealed` contains a choice, and `Locked` carries a count only — never who, never what.

---

## 4. Remote architecture

Two RemoteEvents. **No RemoteFunction anywhere.** `InvokeClient` yields, can hang indefinitely, and errors if the client leaves; that is incompatible with the Milestone 1 non-yield contract on `Eliminate`/`Cleanup` and with cancellation. Record this as a standing rule in `EventTypes.luau`.

### `EventState` (server → client)

Every payload carries the header `{ Kind, EventId, InstanceId, MatchId, Round }`.

| Kind | Audience | Contents |
| --- | --- | --- |
| `Started` | each in-match player individually | `Role` (`Participant`/`Observer`), `Participants` (`{UserId, DisplayName}` ×2), `AnnounceUntil`, `DecisionDeadline`, `MartyLine`; `Token` **only** in the two participant messages |
| `Locked` | all in-match | `LockedCount` (0–2) only |
| `Suspense` | all in-match | `SuspenseUntil` only — carries no result information |
| `Revealed` | all in-match | `Outcome`, `Choices` (Resolved only), `EliminatedUserIds`, `DisplayUntil` |
| `Ended` | all in-match | header only |

`Started` is sent per player rather than broadcast so the token cannot physically reach a non-participant. At 24 players or fewer the cost is irrelevant.

`Started` carries both `AnnounceUntil` and `DecisionDeadline` as absolute `workspace:GetServerTimeNow()` timestamps, so the client renders the announce and decision phases from one message and survives a dropped packet. `Suspense` and `Revealed` are explicit messages because, under D-5, the decision phase can end early.

### `EventInput` (client → server)

Single shape: `{ InstanceId: string, Action: "Choose", Choice: "Split" | "Steal" }`.

There is no target, player, result, or timer field. The client cannot express one.

### `EventNetService` validation ladder

Applied in order. Every failure is silent: drop the message, never error, never reply. No feedback channel an exploiter could probe.

1. **Shape.** `type(payload) == "table"`; every field type-checked individually; `InstanceId` length-capped. Never iterate or `pairs()` a client table, and read only known keys — client tables can contain Instances and cycles.
2. **Rate limit.** Per-`Player` token bucket from config. Excess dropped. State is keyed by `Player` and cleared on `PlayerRemoving` and on scope release, so memory is bounded.
3. **Active scope.** An event scope must be registered and not cancelled. Between rounds nothing is registered, so all traffic is dropped.
4. **Instance token.** `payload.InstanceId` must equal the active scope's id. This is what rejects replays from a previous round.
5. **Identity.** The participant id is derived from the authenticated `player` argument via `PlayerStateService`. A client-supplied id or target is never read, because the payload has no such field.
6. **Eligibility.** The resolved id must be one of the two selected participants, must still be `InMatch`, and must be `Alive` (or `Revived`).
7. **Dispatch.** Handed to the event's registered handler through the existing `immediate()` helper, so a yielding or erroring handler cannot strand the event worker.

Steps 1–6 live in one reviewable module. The event only ever sees `(participantId, choice)`.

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

### Phases

**Announce → Decision → Suspense → Reveal → End.**

#### Create — non-yielding

Allocate the instance table only. No instances, no connections.

#### Start(context) — non-yielding, then returns

1. Snapshot `context.GetAliveIds()`.
2. Select two distinct ids uniformly at random using `context.Random` (D-9). Using the manager's seeded instance is what makes harness selection reproducible.
3. Record `_selected`, `_choices = {}`, `_announceUntil = now + 3`, `_decisionDeadline = _announceUntil + 12`.
4. Register the input handler via `context.Net.OnInput`.
5. Send `Started` — per player, tokens only to the two participants, including the text-only Marty announce line (D-10).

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

**Reveal-before-eliminate is mandatory, not stylistic.** Milestone 1's `_runEvent` breaks its poll loop the instant `#GetAliveIds() <= 1` and cancels the worker. Under D-7, Steal+Steal at exactly two contestants remaining drops the match to zero alive; at three contestants it drops to one. In both cases the event can be cancelled the moment the elimination lands. Firing the reveal first makes that unobservable to players.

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

Guard flag; release the net scope; clear `_choices`; broadcast `Ended`. Must tolerate a partially completed `Start` — for example, cancellation between selection and the first send.

### 5.1 Derived behaviours

These follow from the locked decisions but were not stated verbatim. They are listed so they can be vetoed rather than discovered in code.

1. **Early decision exit when a participant is lost.** If a selected contestant is no longer live, the outcome is already determined as Forfeit or NoContest, so the loop exits instead of burning the remainder of the 12 seconds. Derived from D-2 + D-3 + D-5. Without this the show sits in genuine dead air for up to twelve seconds after the outcome is fixed.
2. **Re-validation at the end of Suspense.** Liveness is re-checked immediately before the reveal fires, so the revealed outcome always matches what is actually applied. A participant lost during the two-second suspense downgrades the outcome to Forfeit or NoContest. The transition is one-way — a departed contestant cannot return mid-event.
3. **Forfeit hides the absent contestant's choice.** Direct consequence of D-2.
4. **Reveal precedes elimination.** Technical necessity described above.
5. **Announce-phase and post-decision input is rejected.** The 12-second window in D-6 is the decision window specifically.

---

## 6. UI / client architecture

`src/client/init.client.luau` becomes a three-line bootstrap that requires the router.

### `EventClientRouter`

Owns all lifecycle:

- A single `EventState.OnClientEvent` connection.
- A registry of `{ [EventId] = clientModule }`.
- Tracks `_activeInstanceId`. **Any payload whose `InstanceId` differs from the active one tears down the previous view first.** This is the client-side stale-message guard and the between-rounds cleanup guarantee in one mechanism.
- Calls the module's `Teardown()` on `Ended`, on a new `Started`, and on `LocalPlayer` respawn.
- **Watchdog.** If a phase deadline passes with no follow-up message, the client falls back to a neutral waiting state. It never self-resolves, never auto-submits, and never guesses an outcome.

### `SplitOrStealClient`

Exposes `Start(payload)`, `Update(payload)`, `Teardown()`.

- **Announce (both roles):** participant cards, Marty subtitle bottom-centre, countdown to `AnnounceUntil`.
- **Decision — participant:** opponent name, countdown to `DecisionDeadline`, two large buttons. After submitting: buttons disabled, locked state shown, no re-send (D-8).
- **Decision — observer (D-4):** identical minus the buttons, plus the anonymous "1 of 2 locked in" indicator.
- **Suspense (both roles):** neutral tension state driven by `SuspenseUntil`. No result information is present client-side at this point.
- **Reveal (both roles):** both choices side by side with the outcome, driven by `DisplayUntil`.

### `EventUi`

Deliberately thin: a `ScreenGui` root with `ResetOnSpawn = false`; a countdown label that recomputes `deadline - workspace:GetServerTimeNow()` on `RenderStepped` and never runs a local countdown; a horizontal button row; a status line; a subtitle line; a reveal panel. Mobile: buttons at least 44 px, anchored centre-upper so the thumbstick and jump zones stay clear per the Established UI rules. No theming pass, no animation system.

### Spectating during an event

Eliminated contestants are `Spectating` and remain `InMatch`, so they receive the observer view. They keep whatever camera Milestone 1 gives them. No spectator camera in Milestone 2.

---

## 7. Changes to Milestone 1 interfaces

Each change is justified by a concrete Split or Steal requirement. Nothing else is touched.

### `EventContext` — four additions

| Addition | Why it is required |
| --- | --- |
| `Random: Random` | The event must select two contestants at random. Handing it the manager's seeded instance is the only way harness selection is reproducible. Events currently have no random source at all. |
| `GetPlayer(id) -> Player?` | Needed to send to a participant. Returns `nil` for simulated or disconnected participants. |
| `GetParticipantId(player) -> string?` | Needed by the net validator to resolve the authenticated sender. Never reads a client-supplied id. |
| `Net: { SendTo, Broadcast, OnInput }` | The event has no way to reach a client today. Scoping this through the context rather than requiring a service directly lets the manager auto-stamp the instance token, no-op every call after cancellation, and release the handler in `_cleanup` — which is exactly what makes the lifecycle safe. |

All four are cancellation-aware. After cancellation, `SendTo` and `Broadcast` no-op and `OnInput` dispatch stops, matching the existing behaviour where `GetAliveIds` returns `{}`.

### `PlayerStateService` — two additions

A private `_playerById` map, populated in `AddPlayer` and cleared in `RemoveParticipant`, exposed as `GetPlayer(id)` and `GetIdForPlayer(player)`; plus `GetInMatchIds()` for the broadcast audience.

**The `Player` instance must not be added to `ParticipantSnapshot`.** That type is shared and is cloned into snapshots; a live Instance reference does not belong there.

### `RoundManager` — three surgical edits

Accept `net` as an injected dependency so the harness can pass a stub; generate an `InstanceId` per event token; extend `_makeContext`; release the net scope in `_cleanup`. The state machine, recovery, timeout, and cancellation logic are untouched.

### No changes required

`EventRegistry`, `MatchStateService`, the `GameTypes` match types, the transition graph, and the recovery path are sufficient as written. The Milestone 1 timeout and cancellation contracts need no modification.

---

## 8. Failure, disconnect, and timeout handling

| Situation | Behaviour |
| --- | --- |
| A participant never chooses | Treated as Split at the deadline (D-1); resolve normally. |
| One participant disconnects | Their record is already deleted by `PlayerRemoving`, so they vanish from `GetAliveIds`. Forfeit: the remaining contestant survives regardless of their own choice (D-2). No eliminations. `context.Eliminate` on a deleted id returns `false` — treat that as "already gone", not an error. |
| Both participants disconnect | NoContest (D-3). No eliminations. Fire `Ended` and return. If this drops the match to one or zero alive, Milestone 1's poll loop ends the match correctly. |
| Both choose Steal | Both eliminated. At exactly two contestants remaining this legitimately ends the match with `NoWinner` (D-7). Intentional. |
| Manager cancels mid-event (stop, timeout, alive ≤ 1) | `context.Wait` returns `false` → return immediately, apply nothing, `Cleanup` releases everything. No partial elimination. |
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
- `SplitOrStealCancellation` — manager `Stop` mid-decision; zero eliminations; `Cleanup` once; net scope released.
- `SplitOrStealCleanupIdempotent` — double `Cleanup` is safe.
- `EventNetValidation` — malformed payloads (non-table, wrong types, oversized string, missing fields, an Instance in a field) are all dropped without erroring.
- `EventNetRateLimit` — a burst beyond the budget is dropped, the connection survives, and a later legitimate submission still works.
- `SplitOrStealTimeoutBudget` — asserts `TimeoutSeconds > Announce + Decision + Suspense + Reveal`.

All 26 existing Milestone 1 scenarios must continue to pass unchanged.

### Requires real multi-client Studio

Start Server plus two or three players. These cannot be faked in the harness.

1. Full remote round trip in both directions with real `Player` instances.
2. **Privacy.** With client A having chosen, inspect client B — the choice must be absent from B's memory and from replicated state until `Revealed`. Repeat with the roles reversed.
3. Countdown agreement across two clients against `workspace:GetServerTimeNow()`, through all four timed phases.
4. Participant and observer views rendering simultaneously and correctly (D-4).
5. Real disconnect: close one participant's client mid-decision; verify the forfeit and that the survivor's UI resolves.
6. Both participants close during the decision window.
7. Late joiner arrives mid-event — receives nothing, UI stays clean, joins the next match.
8. Mobile emulation on one client: touch targets usable, thumbstick and jump zones unobstructed.
9. **Exploit smoke test** from one client's console: fire `EventInput` with a forged `InstanceId`, with a fabricated target field, with garbage types, and in a spam loop. Expected: all dropped, no server error, no state change, and the legitimate flow still works afterwards.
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

1. **Config, protocol, project file.** `GameConfig` blocks, `EventProtocol`, `default.project.json` remotes. No behaviour yet.
   *Checkpoint: static checks pass; Rojo syncs and the remotes appear in Studio.*
2. **`PlayerStateService` mapping.** `_playerById`, `GetPlayer`, `GetIdForPlayer`, `GetInMatchIds`.
   *Checkpoint: all 26 existing harness scenarios still pass unchanged.*
3. **`EventNetService`, `EventContext` extension, `RoundManager` wiring.** The full validation ladder, scope registration, rate limiting, `_cleanup` release.
   *Checkpoint: `EventNetValidation` and `EventNetRateLimit` pass; all 26 existing scenarios still pass.*
4. **`SplitOrSteal` server module.** Full five-phase lifecycle, no client yet.
   *Checkpoint: all Split or Steal harness scenarios pass; `DebugEvent` and the full Milestone 1 suite unaffected.*
5. **Client router, `EventUi`, `SplitOrStealClient`.**
   *Checkpoint: static checks pass; single-client Studio Play shows the UI appear and tear down.*
6. **Register in `init.server.luau`.** First real end-to-end path.
   *Checkpoint: multi-client matrix items 1, 3, 4, 10.*
7. **Hardening pass.** Multi-client items 2, 5, 6, 7, 8, 9, 11 — privacy, disconnects, mobile, exploit smoke test, mutual-greed finale.
8. **`PROJECT_STATUS.md`** update and session changelog per AGENTS rule 9.

Steps 1–4 are server-only and fully harness-verifiable. If Milestone 2 has to stop early, stopping after step 4 leaves a coherent, tested, unregistered module rather than a half-wired feature.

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

Derived behaviours that follow from these decisions are listed in section 5.1 and remain open to veto.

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
