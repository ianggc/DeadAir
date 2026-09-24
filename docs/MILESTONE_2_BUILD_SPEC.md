# Dead Air — Milestone 2 Build Spec

Last updated: 2026-09-24

Status: **Milestone 2 COMPLETE.** Steps 1–7 were implemented, validated, reviewed, and checkpointed through `dccb7ae`; `SplitOrSteal` is production-registered. The complete harness passed **69/69** in **371.110 seconds**. Harness-disabled production and real three-client, adversarial, disconnect, final-two, reset, and device-emulation validation satisfied §8.8. `PROJECT_STATUS.md` holds the final evidence and non-blocking observation limits.

Sections 1–7 remain the as-built contract for Steps 1–6, and section 8 records the approved Step 7 contract and historical STOP gates. Imperative checkpoint language below is preserved as build history, not as pending work. Milestone 3 planning may add a shared `EventProtocol` input variant carrying a Vote-Off target; this is an additive extension, not a redesign of `RoundManager`, `EventRegistry`, or `EventNetService`.

`docs/MILESTONE_2_PLAN.md` is the approved architecture — what to build and why. This document removes the ambiguity: exact values, exact types, exact signatures, exact copy, exact test assertions. Where the plan says "from config" or "shape-checked" or names a scenario without defining it, this document fills the hole so the implementer does not have to invent one.

Read `AGENTS.md`, `docs/LORE_BIBLE.md`, and `docs/MILESTONE_2_PLAN.md` first. Where this document and the plan disagree, **this document wins** — it was written later and against the actual Milestone 1 source. Section 6 lists every correction it makes to the plan and why.

---

## 1. Config values

All values below are final. `TimeoutSeconds` is **computed from its components in code**, never written as a literal.

### 1.1 `GameConfig.Events.SplitOrSteal` — production (D-6, approved)

| Key | Value |
| --- | --- |
| `MinParticipants` | `2` |
| `ParticipantCount` | `2` |
| `AnnounceSeconds` | `3` |
| `DecisionSeconds` | `12` |
| `SuspenseSeconds` | `2` |
| `RevealSeconds` | `4` |
| `TimeoutBufferSeconds` | `5` |
| `TimeoutSeconds` | *derived* = `3 + 12 + 2 + 4 + 5` = **26** |

### 1.2 `GameConfig.Debug.SplitOrSteal` — accelerated harness profile

| Key | Value |
| --- | --- |
| `AnnounceSeconds` | `0.25` |
| `DecisionSeconds` | `2` |
| `SuspenseSeconds` | `0.25` |
| `RevealSeconds` | `0.25` |
| `TimeoutBufferSeconds` | `2.25` |
| `TimeoutSeconds` | *derived* = `0.25 + 2 + 0.25 + 0.25 + 2.25` = **5.0** |

**Timings only.** This profile deliberately does **not** restate `MinParticipants` or `ParticipantCount`; those are rules, not pacing, and are identical in both profiles. Read them from `Config.Events.SplitOrSteal` regardless of `TestProfile`, and select only the five timing values (plus the derived `TimeoutSeconds`) from the profile. The two tables have different shapes, so a single ternary returning one or the other and then reading `.MinParticipants` off the result is a `luau-lsp` error, not a silent `nil`.

**Derivation.** The timeout must cover `Start` + one `_stageSeconds` wait + the whole of `Run`, because `RoundManager` sets the deadline before spawning the worker. Worst-case debug `Run` is `0.25 + 2 + 0.25 + 0.25` = 2.75s, plus `Debug.StageDelaySeconds` 0.5 = **3.25s**, against a 5.0s budget — 1.75s margin.

**Scenario budget.** Fixed harness overhead per match is `Debug.CountdownSeconds` 3 + Intro 0.5 + finish 1.0 = **4.5s**. Per round it is `Run` + 1.0 (the pre-`Run` stage wait plus the `EventEnding` wait). Split or Steal eliminates at most 2 of 6 contestants per round, so a match needs 3 rounds (both Steal twice, then Split+Steal) to 5 rounds (one elimination per round).

| Scenario shape | Per round | Rounds | Matches | Total | vs 45s |
| --- | --- | --- | --- | --- | --- |
| Choices submitted promptly, fast finish | 1.75s | 3 | 1 | ~9.8s | ample |
| Choices submitted promptly, slow finish | 1.75s | 5 | 1 | ~13.3s | ample |
| Two-match (`CompletedMatchCount` = 2) | 1.75s | 5 | 2 | ~26.5s | comfortable |
| One round running the full decision window | 3.75s | 1 | 1 | ~9.3s | ample |
| Every round running the full window | 3.75s | 5 | 2 | ~48.5s | **exceeds** |

**Rule this implies:** a scenario that runs the full decision window must be single-match and should use as few rounds as its assertion needs. `SplitOrStealTimeout` verifies the D-1 default — one round proves it. Do not combine a full-window decision with `CompletedMatchCount`.

`Config.Debug.ScenarioTimeoutSeconds` stays at **45**. Do not raise it.

**Step 7 addition.** The §3.9 presentation hold costs at most `AnnounceSeconds + SuspenseSeconds + RevealSeconds` = **0.75s** per match under this profile, and only on the round that decides the match, because the hold is an upper bound that a completed `Run` pre-empts. Add 0.75s per match to the rows above; every permitted shape keeps its margin, and the prohibited last row stays prohibited for the same reason as before.

### 1.3 `GameConfig.Net`

| Key | Value | Rationale |
| --- | --- | --- |
| `MaxInputsPerSecond` | `5` | A legitimate client sends one `Choose` per event. Five absorbs a double-tap and a retry while still blunting a spam loop. |
| `InputBurst` | `5` | Token bucket capacity; refills at `MaxInputsPerSecond`. |
| `MaxInstanceIdLength` | `64` | Real ids are ~20 characters. The cap exists to bound a hostile string before any comparison. |
| `ClientWatchdogSeconds` | `2` | Slack past a phase deadline before the client drops to its neutral waiting state (7.4). Presentation only — it never resolves an outcome. Deliberately **not** `TimeoutBufferSeconds`, which is a server abort budget and far too slow for UI feedback. |

Rate-limit state is keyed by `Player`, cleared on `PlayerRemoving` and on scope release.

### 1.4 Instance id format

`RoundManager` owns a monotonic `_nextInstanceId` counter, starting at 0 and incremented per event instance. Format:

```
string.format("%d:%d:%d:%d", matchId, round, sequence, self._random:NextInteger(100000, 999999))
```

The counter is what rejects replays. The random suffix costs nothing and removes any value in guessing a future id. Never derive the id from a client value.

### 1.5 Simulated participant identity

The client protocol represents contestants numerically by `UserId` (2.1). Real participants use their actual `Player.UserId`. Simulated harness contestants have no `Player`, so they need a numeric identity of their own — and it must be unique, because the harness can select **two** simulated contestants in the same round whenever the real Studio player is not selected. Scenario 26 forces exactly that.

**Convention: negative integers, assigned from `-1` downward.**

| Property | How it holds |
| --- | --- |
| Collision-free among simulated contestants | Monotonic decrement; a value is never issued twice. |
| No collision with a real `Player.UserId` | Roblox `UserId` is always ≥ 1, so the two ranges are **structurally** disjoint. This is not an estimate of how large real ids may grow. |
| Deterministic | The fixture adds `test:01`…`test:05` in a fixed loop, so they are always `-1`…`-5`; `test:late` is always `-6`. |
| Legal for the protocol | Ordinary Luau numbers; valid as `{ number }` values and as `{ [number]: Choice }` keys. Small negative integers are exact as doubles. |
| Obviously test-only | A negative id in a log, a captured payload, or a client print is unmistakably synthetic. |

**Assignment is sticky per participant id** for the lifetime of the `PlayerStateService` instance. `PlayerStateService` holds a private `_simulatedUserIds: { [string]: number }` and `_nextSimulatedUserId: number` (starting at `-1`); `AddSimulatedParticipant` reuses an existing entry if one exists and otherwise assigns and decrements. **Neither field is cleared by `RemoveParticipant` or `ResetMatch`.** Stickiness is required, not cosmetic: the harness removes and re-adds `test:01` inside a single scenario, and a non-sticky counter would give that id a different number the second time, so a payload captured across the boundary would disagree with itself.

Derivation from the id string was rejected: parsing the numeric suffix breaks on `test:late`, which has none, and hashing yields unreadable values plus a collision argument to maintain.

**Gating.** Synthetic ids are written only inside `AddSimulatedParticipant`, which already asserts `self._studioHarness and RunService:IsStudio() and Config.Debug.EnableStudioHarness`. Production constructs `PlayerStateService.new()` with no flag, so that assert fires and **no synthetic id can exist in a production server**. Synthetic ids are outbound-only and are never used for authentication (6.6).

---

## 2. Wire protocol — `src/shared/Net/EventProtocol.luau`

Exact exported types. Client and server both import these; neither defines its own shape.

```
export type Kind = "Started" | "Locked" | "Suspense" | "Revealed" | "Ended"
export type Choice = "Split" | "Steal"
export type Role = "Participant" | "Observer"
export type Outcome = "Resolved" | "Forfeit" | "NoContest"

export type ParticipantCard = { UserId: number, DisplayName: string }
export type ChoiceRecord = { UserId: number, Choice: Choice }

export type Header = {
    Kind: Kind,
    EventId: string,
    InstanceId: string,
    MatchId: number,
    Round: number,
}
```

### 2.1 Server → client (`EventState`)

| Kind | Extra fields |
| --- | --- |
| `Started` | `Role: Role`, `Participants: { ParticipantCard }` (exactly 2 for Split or Steal, ordered by participant id so both clients agree — **superseded from Milestone 3: the array carries the event's candidate set of N; see MILESTONE_3_BUILD_SPEC §2.2**), `AnnounceUntil: number`, `DecisionDeadline: number`, `MartyLine: string` |
| `Locked` | `LockedCount: number` (0–2) |
| `Suspense` | `SuspenseUntil: number` |
| `Revealed` | `Outcome: Outcome`, `Choices: { ChoiceRecord }?` (one record per selected contestant; **present only when `Outcome == "Resolved"`**), `AbsentUserIds: { number }`, `EliminatedUserIds: { number }`, `DisplayUntil: number` |
| `Ended` | none |

All timestamps are absolute `workspace:GetServerTimeNow()` values.

`Started` is still sent per player rather than broadcast, because `Role` differs per recipient. The client identifies itself by matching `Players.LocalPlayer.UserId` against `Participants`. **Harness note:** Simulated contestants (test-only, not in production) carry the synthetic negative `UserId` defined in 1.5 — one per simulated contestant, never shared. Multi-client tests must use real players only; simulated fill occurs server-side to reach minimum player count.

**Every numeric identity in an outbound payload comes from a cached `ParticipantCard`.** `SplitOrSteal` resolves both selected contestants' cards **once, at selection**, via `context.GetCard` (3.5) and stores them on the event instance. `Started.Participants[].UserId`, the `Revealed.Choices` keys, `EliminatedUserIds`, and `AbsentUserIds` are all built from those two cached cards and are never re-resolved later.

This is a correctness requirement, not an optimisation. `RemoveParticipant` deletes the participant record outright, so after a disconnect there is no card left to resolve — and the forfeit path must still name the absent contestant in `AbsentUserIds`. Resolving at selection is the only point at which both cards are guaranteed to exist.

These four fields are the complete set of numeric identity in the protocol. `Header.MatchId` and `Round` are not identity; `Locked.LockedCount` is a count and must never identify a contestant; `InputPayload` carries no identity field at all (2.2).

**Identity is never a table key.** `Choices` is an **array of `ChoiceRecord`**, not a map keyed by `UserId`. Roblox coerces every table key to a string when a table crosses a `RemoteEvent`, so a `UserId`-keyed map arrives with string keys and cannot be indexed by the number the client holds. Numbers inside arrays — and numbers stored as record *values* — survive intact. See 6.6 for the experiment that settled this.

The client must therefore read identity from `record.UserId` and must **not** infer it from array position. The two records follow the same participant-id ordering as `Participants`, which keeps payloads deterministic and diff-friendly, but correctness may not depend on that ordering.

### 2.1.1 `Locked` is never sent with a count of zero

`SplitOrSteal` broadcasts `Locked` only after a submission is accepted, so the first `Locked` a client sees carries `LockedCount == 1`. Zero is the **initial render state** of the decision phase, not a message. A round where nobody submits produces no `Locked` at all. The client renders `EventCopy.SplitOrSteal.ObserverLocked0` on entering Decision and updates it only when a `Locked` arrives.

### 2.2 Client → server (`EventInput`)

```
export type InputPayload = {
    InstanceId: string,
    Action: "Choose",
    Choice: Choice,
}
```

No target, player, result, timer, or state field exists. The client cannot express one.

### 2.3 The validator

`EventProtocol` exports **one** pure function:

```
ValidateInput(payload: unknown) -> InputPayload?
```

It returns a new validated payload if and only if: the input is a table; `InstanceId` is a string of length 1–`MaxInstanceIdLength`; `Action == "Choose"`; `Choice` is `"Split"` or `"Steal"`. The function reads only those three keys by name and never iterates the table. Any extra fields in the input are silently stripped from the returned payload (if valid). It returns `nil` if any known field is invalid or missing, and never throws.

Server → client payloads are **not** validated on the client. The server is trusted; adding a client-side gate would only create a second place for the shape to drift.

---

## 3. Exact signatures

### 3.1 `EventProtocol` placement

`src/shared/Net/EventProtocol.luau` → `ReplicatedStorage.Shared.Net.EventProtocol`.

### 3.2 Remotes in `default.project.json`

Declared as a **sibling** of `Shared`, because `Shared` uses `$path` and cannot take declared children:

```json
"ReplicatedStorage": {
  "Shared": {
    "$path": "src/shared"
  },
  "DeadAirRemotes": {
    "$className": "Folder",
    "EventState": { "$className": "RemoteEvent" },
    "EventInput": { "$className": "RemoteEvent" }
  }
}
```

**Verified:** `rojo sourcemap` parses and builds this successfully. (File-less instances do not appear in sourcemap output; a clean exit is the confirmation.)

### 3.3 `PlayerStateService` — four additions

```
function PlayerStateService.GetPlayer(self: Service, id: string): Player?
function PlayerStateService.GetIdForPlayer(self: Service, player: Player): string?
function PlayerStateService.GetInMatchIds(self: Service): { string }
function PlayerStateService.GetCard(self: Service, id: string): EventProtocol.ParticipantCard?
```

Backed by a private `_playerById: { [string]: Player }` added to the sealed `Service` type, populated in `AddPlayer`, cleared in `RemoveParticipant`. `GetInMatchIds` returns sorted ids where `record.InMatch` is true, regardless of state — alive, eliminated, and spectating contestants all receive event broadcasts.

`GetCard` is the **single** conversion from a participant id to the protocol's numeric identity. It returns `nil` for an unknown id, and otherwise:

```
{ UserId = record.UserId, DisplayName = if player then player.DisplayName else record.Name }
```

where `player = self._playerById[id]`. A real contestant yields its actual `Player.UserId`; a simulated one yields the synthetic negative id from 1.5 and its `test:NN` name. **The caller never branches on `Simulated` and never sees a sentinel** — that branching was the source of the `UserId = 0` collision (6.6).

Two private fields support 1.5, both added to the sealed `Service` type and both initialised in `new()`:

```
_simulatedUserIds: { [string]: number },   -- sticky; never cleared
_nextSimulatedUserId: number,              -- starts at -1, decrements on each new id
```

`AddSimulatedParticipant` sets `record.UserId` from that map. It keeps its existing `self._studioHarness and RunService:IsStudio() and Config.Debug.EnableStudioHarness` assert, which is what makes synthetic identity unreachable in production.

`Types.ParticipantSnapshot.UserId` stays `number?` and needs no change: the field already exists, and before this reconciliation it had **no readers anywhere in `src/`**, so populating it for simulated records alters no existing behaviour. It is not tightened to `number` — that would be a Milestone 1 type change with no benefit here.

**`Player` must not be added to `Types.ParticipantSnapshot`.** That type is shared and is cloned into snapshots; a live Instance reference does not belong there. `GetCard` returns a plain data table and does not breach that rule.

### 3.4 `EventNetService` — public surface

```
export type Scope = {
    InstanceId: string,
    IsCancelled: () -> boolean,  -- gates INBOUND dispatch (ladder step 3)
    IsActive: () -> boolean,     -- gates OUTBOUND SendTo/Broadcast; true until ReleaseScope
    ResolveParticipant: (player: Player) -> string?,
    IsEligible: (participantId: string) -> boolean,
    Handler: (participantId: string, payload: EventProtocol.InputPayload) -> (),
}

function EventNetService.new(): Service
function EventNetService.RegisterScope(self: Service, scope: Scope)
function EventNetService.ReleaseScope(self: Service, instanceId: string)
function EventNetService.SendTo(self: Service, player: Player, payload: any)
function EventNetService.Broadcast(self: Service, players: { Player }, payload: any)
```

**`EventNetService` requires neither `PlayerStateService` nor `RoundManager`.** Identity resolution and eligibility arrive through the scope as functions. This is not stylistic — see 6.1.

At most one scope is registered at a time. `RegisterScope` while another is active is a programming error and should assert.

**Which predicate each path reads** (plan §4.2 carries the rationale):

| Path | Reads | Behaviour when true |
| --- | --- | --- |
| `OnServerEvent` → validation ladder step 3 | `scope.IsCancelled()` | reject the submission silently |
| `SendTo` / `Broadcast` | `scope.IsActive()` | send; when false, no-op |

Never substitute one for the other. Gating outbound on `IsCancelled()` would make `Ended` undeliverable on every cancellation path; gating inbound on `IsActive()` would accept a contestant's choice after the event was cancelled.

### 3.5 `EventContext` — eight additions

The first seven shipped in Steps 3–5. `HoldPresentation` is added by Step 7; its contract is §3.9.

```
export type EventContext = {
    MatchId: number,
    Round: number,
    GetAliveIds: () -> { string },
    Eliminate: (id: string, reason: string) -> boolean,
    IsCancelled: () -> boolean,
    Wait: (seconds: number) -> boolean,
    Log: (message: string) -> (),

    Random: Random,
    TestProfile: boolean,
    GetInMatchIds: () -> { string },
    GetPlayer: (id: string) -> Player?,
    GetParticipantId: (player: Player) -> string?,
    GetCard: (id: string) -> EventProtocol.ParticipantCard?,
    Net: {
        SendTo: (id: string, payload: any) -> (),
        Broadcast: (payload: any) -> (),
        OnInput: (handler: (participantId: string, payload: EventProtocol.InputPayload) -> (), isEligible: (participantId: string) -> boolean) -> (),
    },

    HoldPresentation: (seconds: number) -> (),   -- Step 7; see 3.9
}
```

`Net.Broadcast` sends to every in-match player. `Net.SendTo` and `Net.Broadcast` no-op once the scope is **inactive**, which means `ReleaseScope` has run — **not** merely that the token was cancelled. `Cleanup` therefore still reaches clients, which is how `Ended` is delivered on a cancelled event (§3.4, plan §4.2). `OnInput` may be called once per event instance, and its dispatch stops as soon as the token is cancelled.

`GetInMatchIds` returns sorted in-match participant ids regardless of state — alive, eliminated and spectating — and returns `{}` once the token is cancelled, mirroring `GetAliveIds`. It exists because `Started` is recipient-specific and `Broadcast` cannot deliver it. It exposes ids only; `GetPlayer` remains the sole controlled route to a `Player`.

`GetCard` is scope-aware in the same way as `GetPlayer`: it returns `nil` once the token is cancelled. It is the only route by which an event obtains a contestant's numeric identity, so no event module invents its own id conversion (1.5, 3.3). Events call it at selection and cache the result; see the caching requirement in 2.1.

### 3.6 `RoundManager` — exact changes

New parameter, inserted before `onTransition`:

```
function RoundManager.new(
    players: PlayerStateService.Service,
    match: MatchStateService.Service,
    registry: EventRegistry.Registry,
    net: EventNetService.Service,
    onTransition: ((Types.MatchSnapshot) -> ())?
): Manager
```

The sealed `Manager` type gains `_net: EventNetService.Service` and `_nextInstanceId: number`. **Both must be added to the `typeof(setmetatable({} :: { ... }, RoundManager))` field list or step 3 will not pass `luau-lsp`.**

`EventToken` gains `InstanceId: string`, and at Step 7 also `HoldSeconds: number` (default `0`, written only by `context.HoldPresentation`; see 3.9).

In `_runEvent`, **before** `token.Context` is handed to the event:
1. Generate the instance id.
2. Create and register a scope object with identity (`ResolveParticipant`) and eligibility callbacks (manager's base check: `InMatch` and `Alive`/`Revived`).
3. The scope object is registered but has no handler yet.

In `_makeContext`, when the event calls `context.Net.OnInput(handler, isEligible)` during Start:
- Bind the event's handler to the scope (wrapping it in `immediate()`).
- Merge the event's `isEligible` predicate with the manager's base eligibility check.
- The scope is now **active** and ready to validate input.

`_makeContext` also exposes `GetInMatchIds` as `if cancelled() then {} else self._players:GetInMatchIds()`, matching how it already guards `GetAliveIds`, and `GetCard` as `if cancelled() then nil else self._players:GetCard(id)`, matching how it already guards `GetPlayer`.

In `_cleanup`, the existing Milestone 1 sequence is **extended, not rewritten**. One step is added; nothing is removed or reordered:

1. `token.Cancelled = true`, then `self._active = nil` — existing M1 behaviour. Inbound dispatch stops here (`IsCancelled()` is now true).
2. `task.cancel(worker)` when the worker is not already dead, **keeping M1's `pcall` wrapper and its `cancellationError` capture**. This step is load-bearing: it is what actually stops a live worker, and its error is folded into the value `_cleanup` returns. Do not drop it, do not move it after `Cleanup`, and do not let step 1's flag stand in for it.
3. `event:Cleanup(context)` inside the existing `pcall(immediate, ...)` — existing M1 behaviour. The scope is still **active** here (`IsActive() == true`), so `Cleanup` may broadcast `Ended`.
4. **New:** `ReleaseScope(token.InstanceId)` — scope becomes **inactive** (`IsActive() == false`). Outbound calls no-op from this point.

The return value keeps M1's semantics exactly: the `Cleanup` error when one occurred, otherwise the `cancellationError` from step 2, otherwise `nil`. `ReleaseScope` must not be able to mask either — release the scope so it runs regardless of how steps 2 and 3 resolved, without changing what is returned.

`immediate()` stays file-local. It is not exported and must not be duplicated.

Two call sites need updating for the new parameter: `StudioTestHarness.luau`'s `fixture()` function and `init.server.luau`'s server bootstrap.

**Step 7 addition.** `_makeContext` also exposes `HoldPresentation`, and `_runEvent`'s poll loop honours the resulting hold before its `#GetAliveIds() <= 1` exit. The loop body and its four invariants are fixed in 3.9; nothing else in `_runEvent`, `_cleanup` or the state machine changes.

### 3.7 Construction

`init.server.luau` has two mutually exclusive branches. The production branch constructs `EventNetService.new()` once and passes it to `RoundManager.new`. **The harness branch never reaches that code**, so the harness constructs its own single instance at module scope — not inside `fixture()` — and passes the same instance to every fixture's manager. See 6.1.

### 3.8 The input acceptance window is the advertised deadlines

`SplitOrSteal` accepts a choice **iff** `AnnounceUntil <= workspace:GetServerTimeNow() < DecisionDeadline`, the event has not moved past Decision, and the ordinary identity/liveness/duplicate rules pass. Those two timestamps are exactly what `Started` carried to the client, so the authoritative boundary and the advertised boundary are the same instant.

The window may **not** be gated on the event's internal phase variable alone. `RoundManager` waits `_stageSeconds` between `Start` and `Run` (`RoundManager:379`), and `_announceUntil` is fixed inside `Start`. A phase-only gate therefore rejects valid input for the whole stage delay *after* the client's announce countdown has visibly reached zero — silently, since a rejected submit produces no reply. `Config.Match.StageDelaySeconds` is `0` today, which is why Step 5 shipped without the defect surfacing, but the harness profile uses `0.5` and any future presentation pause would reintroduce it in production.

Two consequences for the implementation:

- `_submit` gates on the absolute timestamps and admits phase `Announce` as well as `Decision`. A choice locked in that pre-`Run` sliver is honoured, and the decision loop's existing early-resolve check picks it up on its first iteration.
- `Run` waits to the absolute `_announceUntil` rather than re-waiting `AnnounceSeconds`, so the phase the server keeps matches the one it advertised.

Submissions before `AnnounceUntil` are still rejected, which is what keeps the Announce guard in scenario 18 meaningful.

### 3.9 The presentation hold — a decided match does not truncate the event's reveal

**Added by the Step 7 reconciliation and approved by Ian on 2026-09-24. Normative, not advisory.** `HoldPresentation` is the authoritative Step 7 solution to this defect. The invariants below are binding, the rejected alternatives stay rejected, and the client must not compensate by ignoring `Ended`.

**Root cause.** `RoundManager._runEvent`'s poll loop breaks as soon as `#self._players:GetAliveIds() <= 1`, and `_cleanup` then cancels the worker and broadcasts `Ended`. `SplitOrSteal.Run` broadcasts `Revealed`, applies eliminations, and only then waits out `RevealSeconds`. On any round that decides the match, the eliminations satisfy the break condition and `Ended` lands roughly one `Config.Match.ActivePollSeconds` (0.05s) after `Revealed`. Step 6 review reproduced this on a real client.

The same break also fires **before** the event resolves anything when the alive count drops for another reason. At exactly two contestants a disconnect leaves one alive, the manager cancels during the decision loop, and the survivor receives `Ended` with **no `Forfeit` reveal at all**. Both selected contestants disconnecting suppresses the `NoContest` reveal the same way, even though the eliminated/spectating audience is still `InMatch` and still receiving payloads.

**Lifecycle ownership (normative).**

- The **event** owns its own presentation lifecycle and declares how long its terminal presentation needs.
- **`RoundManager`** owns orchestration: when an event may be stopped, and when the winner is evaluated. It never learns anything event-specific, and it enforces the bound.
- **`PlayerStateService`** continues to own contestant state. Unchanged.
- The **client** continues to obey authoritative event state. It tears down on `Ended` exactly as §7.1 requires. **Solving this on the client — by ignoring, delaying or overriding `Ended` — is prohibited.**

**The rejected alternatives, recorded so they are not re-proposed.**

| Alternative | Why it is rejected |
| --- | --- |
| Remove the `alive <= 1` early exit and let every event run to completion | `scenarios.ActiveDepartures` depends on it: its fixture removes every simulated participant and then deliberately waits out `Config.Debug.EventTimeoutSeconds`. Without the exit the event reaches its timeout, `token.Error` is set, and the match returns **`Aborted`** instead of `Winner`. The exit is a correct safety property — a decided match must not be held hostage by an event that keeps running. |
| Delay `context.Eliminate` until after the reveal window | A `Stop` or timeout inside that window makes `context.Wait` return `false`, the event returns, and nothing is applied — clients would have seen an elimination the server never performed. It also reopens the liveness gap that derived behaviour 5.1.2 closes. |
| Have `Ended` carry a client-side display hold | Leaves the server truth wrong (the event really was cancelled mid-reveal) and is the prohibited client-side solution in another form. |

**Approved mechanism.** `EventContext` gains an eighth member:

```
HoldPresentation: (seconds: number) -> ()
```

- Non-yielding plain setter. Asserts `seconds` is a finite number `>= 0`. Writes `HoldSeconds` on the active `EventToken`; default `0`.
- Called **once, in `Start`**, where the event has already resolved its timing profile. It is not scope-aware: it is meaningful only before cancellation, because deferring cancellation is exactly its purpose.
- An event that never calls it keeps today's behaviour byte for byte.

`RoundManager._runEvent`'s poll loop becomes:

```lua
local holdUntil: number? = nil
while not done and self._running and not token.Error do
    if #self._players:GetAliveIds() <= 1 then
        if token.HoldSeconds <= 0 then break end
        holdUntil = holdUntil
            or math.min(workspace:GetServerTimeNow() + token.HoldSeconds, deadline or math.huge)
        if workspace:GetServerTimeNow() >= holdUntil then break end
    end
    if deadline and workspace:GetServerTimeNow() >= deadline then
        token.Error = "Event timed out: " .. definition.Id
        break
    end
    task.wait(Config.Match.ActivePollSeconds)
end
```

**Four invariants. All four are required; an implementation that drops any of them is wrong.**

1. **Latched, not extended.** `holdUntil` is computed on first detection only, so a persistently decided match cannot ratchet the hold forward.
2. **Clamped to the event deadline.** The hold can never reach `TimeoutSeconds`, so it can never convert a decided match into an `Aborted` result. The clamp is required; relying on the timeout check alone is not equivalent.
3. **An upper bound, never a fixed delay.** A normal `Run` returns first, `done` flips, and the loop exits before the hold expires. The hold costs nothing on rounds that do not decide the match, because the break condition is never met.
4. **`Stop` always wins.** `self._running` is evaluated every iteration, so shutdown, cancellation and recovery are never delayed by a hold. `token.Error` pre-empts it identically.

**When `RoundManager` may stop or cancel an active event.** Exhaustively: `Stop`/shutdown (`self._running` false); a recorded `token.Error`, including an `Eliminate` callback failure; the event's own `TimeoutSeconds` deadline; the event finishing (`done`); or `#GetAliveIds() <= 1` **once any declared hold has expired or been clamped away**. There is no other early exit, and none may be added without amending this section.

**When winner/no-winner evaluation occurs.** Unchanged and still exclusively in `_runMatch`: after `_runEvent` returns, the manager transitions to `CheckWinner` and reads `GetAliveIds()`. One alive is `Winner`, zero is `NoWinner`. The hold moves the instant of that evaluation later by at most `HoldSeconds`; it changes no outcome. `_runEvent`'s post-cleanup `SetSpectating` sweep is unchanged and only converts `Eliminated` records.

**Value for `SplitOrSteal`.** In `Start`, after the profile is resolved:

```
context.HoldPresentation(profile.AnnounceSeconds + profile.SuspenseSeconds + profile.RevealSeconds)
```

That is **9s** in production (3 + 2 + 4) and **0.75s** under the harness profile (0.25 + 0.25 + 0.25). The event's `TimeoutSeconds` is unchanged at **26s** production / **5s** harness; the hold is a bound on the manager's early exit, never an addition to the timeout budget.

**Why Announce is included — corrected 2026-09-24 after Pass 1 review (D-1).** This value was first derived as `Suspense + Reveal`, on the assumption that the hold latches at the same moment the event's decision loop breaks on liveness. That assumption holds for a Decision-phase loss and for the post-elimination case, but **not** during Announce. The manager latches the instant `#GetAliveIds() <= 1`, while `Run` is still inside `context.Wait(announceUntil - now)` and cannot resolve anything until Announce ends. Traced at production timings with exactly two contestants and a selected contestant lost at T₀+0.5:

```
T₀+0.5  alive → 1; manager latches holdUntil = T₀+6.5   (old 6s value)
T₀+3    announce ends; decision loop breaks on liveness immediately
T₀+3    Suspense broadcast; Wait(2)
T₀+5    Revealed (Forfeit) broadcast; Wait(4) would return at T₀+9
T₀+6.5  hold expires → break → _cleanup → Ended
```

The survivor saw 1.5s of a 4s reveal. Including `AnnounceSeconds` closes the blind window: the gap between the earliest possible latch and the event's first opportunity to react is at most `AnnounceSeconds` (plus `StageDelaySeconds`, which is 0 in production).

**Decision never contributes to the required hold.** At exactly two alive, the only two alive contestants *are* the selected pair, so any drop to `alive <= 1` means a selected contestant is gone and the decision loop breaks within one `ActivePollSeconds` tick. `Announce + Suspense + Reveal` is therefore both sufficient and minimal for every reachable shape: an Announce-phase loss, a Decision-phase loss, and a post-elimination decided match.

**Budgets.** The worst case is a liveness loss at the decision deadline, which latches the hold at its latest possible moment: production `3 + 12 + 9 = 24s` against a 26s timeout, harness `0.25 + 2 + 0.75 = 3.0s` plus the 0.5s `Debug.StageDelaySeconds` the deadline also covers = 3.5s against 5s. Invariant 2's clamp means even a misdeclared hold cannot breach either budget.

**The extra `AnnounceSeconds` also resolves Pass 1's D-2.** At the old value the Decision-phase path finished within ~0.1s of hold expiry — correct, but with no slack, so any future pause added after the decision loop would have silently reintroduced truncation. The corrected value leaves roughly three seconds of margin on that path.

**Timeout, error and cancellation behaviour is otherwise unchanged.** `Cleanup` still runs on every path, still broadcasts `Ended` while the outbound scope is active, and `ReleaseScope` still follows it (§4.2 of the plan). Zero-survivor and one-survivor outcomes keep their existing results and differ only in that the reveal which produced them is now actually visible.

---

## 4. Player-facing copy — `src/shared/Copy/EventCopy.luau`

Approved text. Reviewed against `docs/LORE_BIBLE.md` §16. Transcribe as written; do not paraphrase. `{braces}` are substitution points.

**Event name:** `Split or Steal`

**Marty's announce line** (Stage 1, "the show holds" — polished, warm, practiced, in control):

> Two contestants, one very simple choice. Split together and you both stay. Steal from a splitter and they're out. Steal from a stealer and you're both out. Twelve seconds — do try to look like you're enjoying it.

**Participant UI**

| Key | Text |
| --- | --- |
| `ChoiceSplit` | `SPLIT` |
| `ChoiceSteal` | `STEAL` |
| `Prompt` | `Your choice stays hidden until the reveal.` |
| `Locked` | `Locked in.` |
| `WaitingOnOpponent` | `Waiting on {opponent}…` |

**Observer UI**

| Key | Text |
| --- | --- |
| `ObserverTitle` | `{a} vs {b}` |
| `ObserverLocked0` | `Nobody has committed yet.` |
| `ObserverLocked1` | `1 of 2 locked in.` |
| `ObserverLocked2` | `Both locked in.` |

**Suspense:** `Let's see what you're made of.`

**Reveal**

| Outcome | Text |
| --- | --- |
| Split + Split | `Split and split. Everyone stays. Isn't that lovely.` |
| Split + Steal | `{stealer} steals. {splitter} is eliminated.` |
| Steal + Steal | `Both of you. Greedy. Both of you are eliminated.` |
| Forfeit | `{absent} has dropped out. {survivor} stays in the game.` |
| NoContest | `Well. That's awkward. Nobody left to play — we'll move on.` |

**Elimination reasons** (server-side, passed to `context.Eliminate`; these reach logs and `ParticipantSnapshot.EliminationReason`)

| Case | Text |
| --- | --- |
| Split against a Steal | `Split or Steal — split against a steal` |
| Mutual Steal | `Split or Steal — mutual steal` |

**Why the forfeit line is deliberately flat.** A disconnect is an implementation accident, and `LORE_BIBLE.md` §16.13 forbids deriving lore from those. "Dropped out" is neutral game-show language that creates no fiction. Do not replace it with anything that implies the contestant left the broadcast, the studio, or the world.

**Constraints on any future edit:** Stage 1 register only; no death words; nothing that settles what Marty is, what winning does, where Studio 9 is, or what the audience is; modal language stays modal.

---

## 5. Test specifications

Every scenario below runs on the accelerated profile from 1.2. Assertions are exact.

Fixtures need one shared helper beyond the existing ones: a way to submit a choice for a participant id without a real client. The harness constructs the event directly, so it calls the event instance's internal submit path — **no production-reachable bypass is added.**

| # | Scenario | Setup | Action | Assertions |
| --- | --- | --- | --- | --- |
| 1 | `SplitOrStealSelection` | Register the event, seeded `Random` | Run one round | Exactly 2 ids selected; both distinct; both in `GetAliveIds()` at selection time; identical selection across two runs with the same seed |
| 2 | `SplitOrStealSplitSplit` | Both participants submit `Split` | Resolve | `Outcome == "Resolved"`; `EliminatedUserIds` empty; both still `Alive` |
| 3 | `SplitOrStealSplitSteal` | A `Split`, B `Steal` | Resolve | A eliminated, B alive; `EliminatedUserIds` = {A}; A's `EliminationReason` equals the split-against-steal string **read from `EventCopy`**, never a literal repeated in the test |
| 4 | `SplitOrStealStealSplit` | A `Steal`, B `Split` | Resolve | Mirror of 3 — proves the truth table is not order-dependent |
| 5 | `SplitOrStealStealSteal` | Both `Steal` | Resolve | Both eliminated; both reasons equal the mutual-steal string **read from `EventCopy`**, never a literal repeated in the test |
| 6 | `SplitOrStealTimeout` | Neither submits. **Single match, one round** | Let the decision window expire | Both treated as `Split`; nobody eliminated; no abort; round completes. Each contestant's `Split` is located by matching `record.UserId`, never by array position |
| 7 | `SplitOrStealOneSilent` | A submits `Steal`, B never submits | Let the window expire | B defaults to `Split` and is eliminated; A survives |
| 8 | `SplitOrStealEarlyResolve` | Both submit immediately | Measure | Suspense begins before `DecisionDeadline`; total round time is well under the full window |
| 9 | `SplitOrStealDisconnect` | A submits `Steal`, then `RemoveParticipant(B)` | Resolve | `Outcome == "Forfeit"`; `EliminatedUserIds` empty; A alive; `AbsentUserIds` = {B's `UserId` **from the card cached at selection**} — B's record no longer exists by this point, so a late `GetCard` would return `nil` |
| 10 | `SplitOrStealDisconnectHonoursNothing` | A submits `Split`, B submits `Steal`, then remove B | Resolve | A survives despite having split against a steal; `Revealed.Choices` is `nil` — D-2 means B's locked choice is neither honoured nor shown |
| 11 | `SplitOrStealDisconnectDuringSuspense` | Both submit, then remove A during the suspense window | Resolve | Outcome downgrades to `Forfeit`; the revealed outcome matches what is applied |
| 12 | `SplitOrStealBothDisconnect` | Remove both mid-decision | Resolve | `Outcome == "NoContest"`; no eliminations; clean end |
| 13 | `SplitOrStealMutualGreedNoWinner` | Reduce to exactly 2 contestants, both `Steal` | Finish the match | Match result `NoWinner`; `WinnerId` nil; full reset (D-7) |
| 14 | `SplitOrStealRevealOrdering` | Instrument broadcast and elimination order | Steal+Steal round | The `Revealed` broadcast is recorded **before** the first elimination |
| 15 | `SplitOrStealStaleInstance` | Capture round 1's `InstanceId`, advance to round 2 | Submit with the stale id | Rejected; round 2's choices unaffected |
| 16 | `SplitOrStealDuplicate` | A submits `Split` | A submits `Steal` | Second submission rejected; A's recorded choice stays `Split` (D-8) |
| 17 | `SplitOrStealIneligible` | — | Submit as a non-selected contestant, an eliminated contestant, and a lobby-waiting participant | All three rejected; no choice recorded |
| 18 | `SplitOrStealWindowGuards` | — | Submit during Announce, during Suspense, and during Reveal | All three rejected |
| 19 | `SplitOrStealCancellation` | Stop the manager mid-decision | — | Zero eliminations; `Cleanup` called exactly once; no `Revealed` broadcast; **`Ended` *is* broadcast** even though the token is cancelled (proves outbound survives to `ReleaseScope`); a submission arriving after cancellation is rejected (proves inbound stops at `IsCancelled()`); scope released afterwards |
| 20 | `SplitOrStealCleanupIdempotent` | — | Call `Cleanup` twice | Second call is a no-op; no double broadcast; no error |
| 21 | `SplitOrStealTimeoutBudget` | — | Inspect config | `TimeoutSeconds` exceeds `Announce + Decision + Suspense + Reveal` in **both** profiles, and equals the component sum |
| 22 | `SplitOrStealProfileIsolation` | Registry built without the harness flag | Inspect | `TestProfile == false`; production D-6 timings selected; the accelerated profile is unreachable |
| 23 | `EventNetValidation` | — | **(a) Reject cases:** feed `nil`, a string, a number, `{}`, missing `Choice`, `Choice = "split"` (wrong case), `Choice = 1`, an oversized `InstanceId`, and an Instance **in a known field** (e.g. `Choice = <Instance>`). **(b) Strip cases:** feed otherwise-valid payloads carrying unknown extras — `Target = <userId>`, `Outcome = "Win"`, `Evil = <Instance>` | (a) All rejected — `ValidateInput` returns `nil`; no error raised. (b) All **accepted** as that participant's own valid choice; the returned table contains exactly `InstanceId`, `Action`, `Choice` and is **not** the client's table; the extras are absent and never reach event logic. In both cases a subsequent ordinary submission still works |
| 24 | `EventNetRateLimit` | — | Burst well past `MaxInputsPerSecond` | Excess dropped; connection survives; a later legitimate submission succeeds |
| 25 | `EventNetScopeIsolation` | Two fixtures in sequence, one shared net service | Submit against fixture 1's id after fixture 2 starts | Rejected; fixture 2 unaffected; exactly one `OnServerEvent` connection exists |
| 26 | `SplitOrStealStartedAudience` | Capture outbound state with the existing `withCapturedState` helper | Run one round, then repeat with the real player eliminated and `Spectating` | The real Studio player receives exactly one `Started`: `Role == "Participant"` when selected, `Role == "Observer"` when not, and it still arrives while `Spectating` — proving the audience comes from `GetInMatchIds`, not `GetAliveIds`. Simulated contestants have no `Player`, so `SendTo` skips them; full fan-out across several real clients stays with plan §9 item 4 |
| 27 | `HarnessSyntheticIdentity` | A fixture only — no event, no manager | Inspect the roster, then `RemoveParticipant("test:01")` and `AddSimulatedParticipant("test:01")` | The five simulated contestants hold five **distinct negative** `UserId`s; none equals the real player's `UserId`; the real player's record holds its actual `Player.UserId`; the re-added `test:01` holds the **same** synthetic id as before removal; `GetCard` returns `{ UserId, DisplayName }` for both a real and a simulated participant and `nil` for an unknown id |
| 28 | `SplitOrStealSimulatedPairIdentity` | `withCapturedState`; eliminate the real player **before** the event so selection must pick two simulated contestants, leaving the real player as the `Spectating` observer that receives the payloads | Three sub-cases: (a) one `Split`, one `Steal`; (b) both `Steal`; (c) both removed mid-decision | (a) `Choices` holds **exactly two records with distinct negative `UserId`s**, each `UserId` still typed `number`, each carrying that contestant's own choice, located by matching `record.UserId` rather than by position; and `EliminatedUserIds` is exactly the splitter's synthetic id. (b) `EliminatedUserIds` holds **two distinct** synthetic ids. (c) `AbsentUserIds` holds **two distinct** synthetic ids — which also proves the cards were cached at selection, since neither record still exists. Throughout, `Started.Participants` carries two distinct negative `UserId`s |

All 26 existing Milestone 1 scenarios must pass unchanged after every step. That 26 is the Milestone 1 suite size and is unrelated to the 28 rows in the table above.

### 5.1 Multi-client checks that cannot be harness-covered

Unchanged from `MILESTONE_2_PLAN.md` §9. The privacy check (item 2) and the exploit smoke test (item 9) are the two that must not be skipped.

### 5.2 Step 6 client validation matrix

**The harness cannot test the client.** It is server-side, so nothing below in group B or C may be described as automated. Claiming otherwise would manufacture confidence that does not exist.

**How to run group B.** `SplitOrSteal` is not registered in `init.server.luau` until step 7, and `Config.Match.MinimumPlayers` is 6, so a lone Studio player cannot start a production match. Step 6 therefore validates through the **harness path**: set `Config.Debug.EnableStudioHarness = true` and `Config.Debug.Scenario` to a single Split-or-Steal scenario, Play, observe, then revert the flag. The harness drives real `RoundManager` rounds through the real `EventNetService`, so the real Studio client receives genuine `EventState` traffic. Revert `EnableStudioHarness` to `false` before committing.

**A — automated.** `stylua --check src`, `selene src`, the pinned Luau analysis, and the full existing harness suite staying green.

**B — Studio single-client** (harness-driven, one real player): Participant `Started`; Observer `Started`; Spectating-Observer `Started`; Split submission; Steal submission; first local click disables further local submission; server `Locked` handling; `LockedCount` stays anonymous; `ObserverLocked0` renders without any `Locked` message; stale `InstanceId` ignored; unknown `EventId` ignored; a newer `Started` replaces the older UI; `Ended` teardown; **respawn does not tear down an active event**; countdown derives from `GetServerTimeNow`; countdown reaching zero resolves nothing; watchdog neutral state; a delayed `Revealed` recovers the normal Reveal; all four reveal combinations; one-disconnect forfeit; both-disconnect; `Choices` records read back by `UserId` on a real client; no connection accumulation across repeated rounds; mobile interaction sizing under device emulation; zero client errors or warnings in Output.

**C — multi-client, genuinely required.** Privacy (inspect client B while A has chosen — the choice must be absent until `Revealed`); simultaneous reveal across clients; countdown agreement across clients; Participant and Observer rendering at once; real disconnect mid-decision. These remain plan §9 items 1–5 and are reachable only once step 7 registers the event. §5.3 makes them mandatory before Milestone 2 may be called complete.

### 5.3 Step 7 scenario specifications

New harness scenarios for the §3.9 presentation hold and the §8.2 registration contract. All run on the accelerated profile; assertions are exact. The existing helpers `withCapturedState` and `stateMessage` supply the ordering evidence.

| # | Scenario | Setup | Assertions |
| --- | --- | --- | --- |
| 29 | `EventHoldNotRequested` | A fixture event that never calls `HoldPresentation`, eliminating down to one alive and then waiting | The manager still breaks immediately at `alive <= 1`; `Cleanup` once; result `Winner`. Pins the behaviour `ActiveDepartures` depends on, so the §3.9 change cannot regress it |
| 30 | `SplitOrStealFinalRevealHold` | Reduce to exactly 2 contestants; Split + Steal | `Revealed` is broadcast, and the `Ended` broadcast follows **no earlier than** `Config.Debug.SplitOrSteal.RevealSeconds` after it; result `Winner`, `WinnerId` = the stealer |
| 31 | `SplitOrStealFinalForfeitReveal` | Exactly 2 contestants; remove one **mid-decision** | A `Revealed` with `Outcome == "Forfeit"` is broadcast **before** `Ended`, and `Ended` follows it by **no less than `Config.Debug.SplitOrSteal.RevealSeconds`**; `EliminatedUserIds` empty; `AbsentUserIds` = the removed contestant's card id; result `Winner` = survivor. Without §3.9 no `Revealed` is broadcast at all. **The gap assertion is required, not optional — a zero gap pins ordering only and cannot detect an undersized hold (Pass 1 finding D-3)** |
| 32 | `SplitOrStealFinalNoWinnerHold` | Exactly 2 contestants; both `Steal` | `Revealed` precedes `Ended` by at least the reveal duration; both eliminated; result `NoWinner` with `WinnerId` nil (D-7) |
| 33 | `EventHoldRespectsTimeout` | A fixture declaring a hold longer than its `TimeoutSeconds`, decided early | The hold is clamped: the event ends at or before its deadline, the match does **not** return `Aborted` because of the hold, and no event stays active past `TimeoutSeconds` |
| 34 | `EventHoldRespectsStop` | A fixture declaring a long hold; `Stop` during the hold | Cancellation is immediate, not deferred; `Cleanup` exactly once; `Ended` still broadcast; scope released afterwards |
| 35 | `ProductionRegistrationContract` | A registry constructed **without** the harness flag | `Register(SplitOrSteal)` succeeds with `Id == "SplitOrSteal"`, `MinParticipants == 2`, `TimeoutSeconds == Config.Events.SplitOrSteal.TimeoutSeconds` and that value equal to its component sum; `Register(DebugEvent)` **fails**; `GetEligible(nil, 2)` includes `SplitOrSteal`; `GetEligible(nil, 1)` does not |
| 36 | `SplitOrStealAnnounceDisconnectHold` | Exactly 2 contestants; remove a selected contestant **during Announce** — before `_phase` reaches `"Decision"`, which is what distinguishes this from scenario 31 | `Revealed` is broadcast with `Outcome == "Forfeit"` (or `"NoContest"` if both are removed); `AbsentUserIds` carries the id **from the card cached at selection**, since the record no longer exists; `Ended` follows `Revealed` by **no less than `Config.Debug.SplitOrSteal.RevealSeconds`**; the match result is still the correct `Winner` = survivor (or `NoWinner` with a nil `WinnerId` for the both-removed variant). **This is the scenario that fails at the old `Suspense + Reveal` value and passes at `Announce + Suspense + Reveal`** |

Scenarios 30–32 and 36 are the regression net for §3.9 and must fail if the hold is removed or undersized. Assert the ordering and the elapsed gap between the captured `Revealed` and `Ended` payloads, not a wall-clock sleep. Scenario 36 must inject the removal **before** the event's phase reaches `Decision`; a helper that waits for `Decision` first (as scenario 31's does) silently tests the covered path instead of the blind Announce window.

---

## 6. Corrections to the Milestone 2 plan

Each of these came from tracing the plan against the actual Milestone 1 source. They supersede the plan.

### 6.1 `EventNetService` must not hold a `PlayerStateService` reference

The plan makes the net service a server-lifetime singleton (§4.1) and separately has it resolve identity via `PlayerStateService` (§4, step 5). **Those two requirements conflict in the harness.** `StudioTestHarness.luau`'s `fixture()` constructs a fresh `PlayerStateService` per scenario, across 26-plus scenarios, while the singleton net service persists across all of them. A captured reference would resolve identities against a dead fixture's roster.

Resolution: identity resolution and eligibility reach the net service **through the scope**, as the `ResolveParticipant` and `IsEligible` functions in 3.4. The net service depends on neither service and holds no state that outlives a scope except its rate-limit buckets.

### 6.2 Drop the `Token` field

The plan's `Started` payload carries a `Token` sent only to participants (§4), but the input payload it specifies carries `InstanceId`, not `Token` — so the token is never checked. The redundancy hides the fact that **the token adds no security.** The `Player` argument on `OnServerEvent` is unforgeable, and eligibility (step 6) already restricts submission to the two selected contestants. A secret token defends against nothing: a participant knows their own, and a non-participant is rejected regardless.

Resolution: no `Token` field. `InstanceId` lives in the header and is visible to everyone, which the client router already needs for its stale-payload guard. One less secret to leak.

### 6.3 With one event registered, a match can fail to progress

Split or Steal is the only registered event in Milestone 2, and Split+Split eliminates nobody. `RoundManager` has no round cap, so a lobby where the selected pair splits every round never reaches a winner.

This is a real consequence of the approved scope, not a defect to fix in Milestone 2 — the plan already flags pacing as a deliberate non-goal, and it disappears once the other five events exist. But it has two immediate implications:

- Every harness scenario must be designed to terminate. Never leave the outcome to a default that eliminates nobody across an unbounded number of rounds.
- Multi-client testing should include at least one Steal so the session ends.

**Flagging rather than resolving:** a round cap, a forced-elimination fallback, or an escalating event would each be new gameplay behaviour and need approval. Recommend revisiting at Milestone 3 when event variety makes it moot.

### 6.4 The sealed `Manager` type must be updated in the same step

`RoundManager.Manager` is declared as `typeof(setmetatable({} :: { ...explicit field list... }, RoundManager))`. Adding `_net` and `_nextInstanceId` to the constructor without adding them to that list fails `luau-lsp analyze`. Same for `InstanceId` on `EventToken`. This is a two-line detail that will otherwise stall step 3. **The same trap applies at Step 7:** `HoldSeconds` must be added to the `EventToken` type, and `HoldPresentation` to `EventTypes.EventContext`, in the same edit that introduces them.

### 6.5 Implementation-order refinement

The plan's order stands apart from one swap. Three notes (Step 7 was later restructured as well — the plan's old steps 7 and 8 are merged, and §8.9 is now the authoritative Step 7 sequence):

- Step 1 must now also pick nothing — all config values are fixed in section 1 of this document.
- `EventCopy` becomes transcription from section 4 rather than authoring. The lore review has already happened.
- **Steps 4 and 5 are swapped: `EventCopy` is transcribed first, then `SplitOrSteal` consumes it.** `Started.MartyLine` and the `context.Eliminate` reasons are required by the `SplitOrSteal` module, and plan §6.1 forbids any player-facing literal inside it, so the event cannot be written first without duplicating canonical strings. Step 4 transcribes the whole of section 4 rather than a server-only subset: tracing section 2.1, the only server-delivered string is `Started.MartyLine` — `Revealed` carries no wording — so a subset would be three strings out of roughly fifteen, and would mean writing and reviewing the file twice.

### 6.6 Simulated contestants cannot share `UserId = 0`

**The defect.** This document previously assigned every simulated contestant `UserId = 0` in `Started.Participants`. That is unusable. `Revealed.Choices` is keyed by `UserId`, and the harness can select **two** simulated contestants in one round — necessarily so whenever the real Studio player is not selected, which scenario 26 deliberately forces. `test:01 = Split` and `test:02 = Steal` would both write `Choices[0]`, and one would silently overwrite the other. `EliminatedUserIds` collapses the same way on a mutual steal, and `AbsentUserIds` on a double disconnect.

`0` is also a poor sentinel independently of the collision: it sits in the same non-negative range as real ids, so it reads as a plausible value rather than an obvious placeholder.

**The correction.** 1.5 defines sticky negative synthetic ids stored on the participant record; 3.3 adds `GetCard` as the single conversion from participant id to numeric identity; 2.1 requires `SplitOrSteal` to cache both cards at selection. `UserId = 0` no longer appears anywhere in this document.

**Why it is stored on the record rather than derived by the harness.** `Types.ParticipantSnapshot.UserId` already exists as `number?` and, before this correction, had no readers anywhere in `src/` — so populating it for simulated records changes no existing behaviour, and it gives all four affected payload fields exactly one place to read from. Deriving the value in the harness would leave the event module converting ids itself in four places, which is how the collision arose.

**What is explicitly unchanged.** Production authentication and identity are untouched. `AddPlayer`, `GetPlayer`, `GetIdForPlayer`, and `_playerById` keep their current behaviour; `EventNetService` still resolves a sender from the authenticated `Player` argument of `OnServerEvent`; and `ValidateInput` still reads only `InstanceId`, `Action`, and `Choice`, so **a client cannot express a `UserId` at all**, synthetic or real. Synthetic ids are outbound-only, are never authenticated against, and are unreachable in a production server (1.5).

**The one item this correction left open has since been settled — see 6.7.**

### 6.7 Numeric table keys do not survive a `RemoteEvent`

**Settled empirically during Step 6 reconciliation.** A temporary `RemoteEvent` was created at runtime in a Studio Play session, fired server→client with the production `Revealed` shape, and destroyed; no source file or production semantic was touched. Observed on the client:

| Sent | Received |
| --- | --- |
| `Choices = { [123456789] = "Split", [987654321] = "Steal" }` | 2 entries, values intact, **keys are strings** `"123456789"` / `"987654321"` |
| `choices[123456789]` | `nil` |
| `choices["123456789"]` | `"Split"` |
| `{ [-1] = "Split", [-2] = "Steal" }` (synthetic ids) | keys `"-1"` / `"-2"`, same coercion |
| `AbsentUserIds = { -1, -2 }` | intact array, values still `number` |

Roblox coerces **every** table key to a string across a `RemoteEvent`. No data is lost, but the approved `{ [number]: Choice }` type was not honoured and the client could not index by the `UserId` it holds. Arrays are unaffected, which is why `AbsentUserIds`, `EliminatedUserIds` and `Participants[].UserId` needed no change — in those, numbers are *values*, never keys.

**The correction (approved).** `Choices` becomes an ordered array of explicit records:

```
export type ChoiceRecord = { UserId: number, Choice: Choice }
Choices: { ChoiceRecord }?
```

Self-describing, ordering-independent for identity, and built only from structures this experiment proved wire-safe. Positional `Choice`-only alignment was considered and **rejected**: it would have made a misordered `Participants` array silently misattribute choices, and identity is precisely what this field exists to convey.

This supersedes the contingency floated in 6.6, which proposed exactly that positional form.

### 6.8 A decided match truncated the event's own reveal

**Found by the independent Step 6 review and settled during Step 7 reconciliation.**

Reveal-before-eliminate (plan §5) was written to guarantee that the `Revealed` payload leaves the server before an elimination can cancel the event. It does that. What it does not do — and what the plan implied it did — is keep the payload *on screen*: `RoundManager` cancels the event about 0.05s after the eliminations land, `Cleanup` broadcasts `Ended`, and the compliant client tears down. Every match-deciding reveal, including the D-7 mutual-steal finale, was visible for roughly fifty milliseconds. At exactly two contestants, a disconnect suppressed the forfeit reveal entirely, because the manager cancelled before the event ever resolved.

The correction is §3.9's bounded, event-declared presentation hold. It is not a client change, and the ordering rule is unchanged: delivery and display window are two separate guarantees and Milestone 2 now states both. Plan §5.1 records the new derived behaviour as item 6, and plan §5's reveal-before-eliminate paragraph was amended so it no longer claims ordering alone makes cancellation unobservable.

---

## 7. Step 6 client contracts

Rojo maps `src/client` to `StarterPlayer.StarterPlayerScripts.Client`, so `init.client.luau` is a **LocalScript** and its siblings are ModuleScript children (`script.EventClientRouter`). StarterPlayerScripts runs **once per player, not once per spawn**, which is why respawn handling is an explicit decision rather than a free restart (7.5).

### 7.1 `EventClientRouter` — generic, event-agnostic

> **Superseded in part from Milestone 3.** The kind whitelist (`Locked`/`Suspense`/`Revealed`/`Ended`) and the `SuspenseUntil`/`DisplayUntil` field reads described below were correct for the Milestone 2 implementation. Milestone 3 replaces them with generic forwarding of any non-`Started` payload plus a module-supplied next deadline — see `MILESTONE_3_BUILD_SPEC` §5.1 and §5.2. Everything else in this section stands.

Owns the single `EventState.OnClientEvent` connection for the whole session, the `{ [EventId] = module }` registry, `_activeInstanceId`, the active module, and the watchdog timer. It contains **no** Split-or-Steal logic, no GUI and no copy.

| Input | Behaviour |
| --- | --- |
| `Started`, unknown `EventId` | Ignore. Do **not** touch `_activeInstanceId` |
| `Started`, known `EventId` | Teardown the current module if any → adopt the new `InstanceId` → `module:Start(payload)`. Always transitions, including mid-event |
| Non-`Started`, `InstanceId == _activeInstanceId` | `module:Update(payload)` |
| Non-`Started`, any other `InstanceId` | Silently drop. **Never** a teardown trigger — this is the stale-message guard |
| Non-`Started` with no active instance | Drop |
| `Ended` for the active instance | `module:Teardown()` → clear `_activeInstanceId` |
| Duplicate or post-teardown message | Falls through the rules above; teardown is idempotent regardless |
| Malformed payload | Drop. The client does not structurally validate server payloads (2.3: the server is trusted) |
| `CharacterAdded` | **No teardown** (7.5) |

### 7.2 `SplitOrStealClient` — owns event-specific state

`Start(payload)`, `Update(payload)`, `Teardown()`. State model: Announce → Decision (Participant-Open / Participant-Locked / Observer) → Suspense → Reveal → End, plus the neutral Waiting state of 7.4.

**Announce→Decision has no server message.** The client makes that transition on `AnnounceUntil`. It is presentation-only and decides nothing; 3.8 is what makes the server agree with it.

**Participant.** Both buttons only while in Decision with `Role == "Participant"`. Sends exactly `{ InstanceId, Action = "Choose", Choice }`. On click, disable both buttons and set a local `_submitted` flag — a **local input guard, not an acknowledgement**. The status line must not claim the server accepted anything; server truth arrives as `Locked`. Keep `_submitted` and the server `LockedCount` as separate values: they answer different questions and a rejected submit leaves them disagreeing.

**Observer.** Identical minus the buttons, plus the anonymous lock indicator. Initial Decision render uses `ObserverLocked0` (2.1.1).

**Reveal.** Read each contestant's choice by matching `record.UserId` against the cards from `Started`, never by array position (2.1).

### 7.3 `EventUi` — deliberately small

> **Superseded from Milestone 3.** The surface below was correct for the Milestone 2 implementation, which had one consumer. Vote-Off is the concrete second consumer and requires caller-supplied labels and an N-row scrollable option list, so `SetParticipants`/`SetChoices`/`SetChoicesEnabled` become `SetHeadline`/`SetOptions`/`SetOptionsEnabled` and `EventUi` no longer imports any event copy — see `MILESTONE_3_BUILD_SPEC` §5.3. This is what resolves carried item L-2. Split or Steal's behaviour is unchanged.

```
EventUi.new()                            -- ScreenGui, ResetOnSpawn = false, parented to PlayerGui
:SetParticipants(cards)
:SetHeader(eventName)
:SetSubtitle(text)                       -- Marty line, bottom-centre
:SetStatus(text)                         -- "" clears
:SetCountdown(deadline: number?)         -- nil clears; owns the single RenderStepped
:SetChoices(handler: ((Choice) -> ())?)  -- nil hides the button row
:SetChoicesEnabled(enabled)              -- local lock without hiding
:SetReveal(text, choices?)               -- nil hides
:Format(template, values)                -- the one substitution helper (below)
:Destroy()
```

No theming pass, no animation system, no general-purpose framework. Buttons at least 44 px, anchored centre-upper so the thumbstick and jump zones stay clear.

**`EventUi:Format` is the only place `{brace}` templates are substituted.** `EventCopy` stays data-only, and no event client writes its own `gsub`. Section 4's templates use `{opponent}`, `{a}`, `{b}`, `{stealer}`, `{splitter}`, `{absent}`, `{survivor}`.

### 7.4 Countdown and watchdog

`remaining = math.max(0, deadline - workspace:GetServerTimeNow())`, recomputed on `RenderStepped` from the absolute deadline. **Never** a locally decremented timer. At zero the label holds `0` and the UI keeps waiting.

The watchdog arms whenever a phase deadline is set and fires at `deadline + Config.Net.ClientWatchdogSeconds`. It enters a **silent neutral state**: interaction disabled or hidden, timer held at zero, cards/context/subtitle retained. It shows **no new copy** — Milestone 2 adds no watchdog string. It is cancelled by any payload for the active instance, by `Ended`, by a new `Started`, and by teardown; a late `Revealed` resumes the normal Reveal presentation.

It may never synthesise a result, reveal, elimination, Marty line, winner state or event completion. **The client never decides an outcome because its timer reached zero.**

### 7.5 Respawn and teardown

**Character respawn does not tear down an active event.** `CharacterAdded` is ignored by the router. The `ScreenGui` uses `ResetOnSpawn = false` and the router lives in StarterPlayerScripts, so both already survive a respawn.

The reason is a rule, not a convenience: **character lifecycle is not contestant lifecycle.** A contestant's standing in the episode is server state; dying, falling off the map or respawning changes none of it. Tearing the UI down on respawn would strip a selected participant's buttons mid-decision for an incidental death and cost them their choice — the client would have destroyed the only way to exercise a right the server still recognised.

`Teardown()` is idempotent and must release: the `RenderStepped` countdown connection, both button connections, any watchdog task, and the `ScreenGui`. It runs on `Ended`, on a new `Started`, and on explicit router teardown. The router's single `OnClientEvent` connection is never reconnected per event — that is what prevents accumulation across rounds.

### 7.6 Input security — unchanged

The client sends only `{ InstanceId, Action = "Choose", Choice }`. There is no client-selected target, `UserId`, result, outcome, timer, eligibility or elimination, and `ValidateInput` reads only those three fields (2.3). **No `EventNetService` change is required by Step 6** beyond the shared `ChoiceRecord` type. The server-authoritative model is untouched.

---

## 8. Step 7 production integration contracts

**Added by the Step 7 reconciliation against commit `73a805d`. Normative.** Step 7 connects the approved Step 5 server module and the approved Step 6 client slice through the real production path. Codex executes §8.9 in order and makes no architecture decisions of its own; anything this section does not settle is a question for Ian, not an implementation choice.

### 8.1 Exact scope

**In scope.** The §3.9 lifecycle correction and its scenarios; production registration of `SplitOrSteal` in `init.server.luau`; the first real end-to-end path (selection → `Started` → client input → `Locked`/`Suspense`/`Revealed`/`Ended` → eliminations → `CheckWinner`); the final-two outcome and disconnect contracts; the deferred multi-client matrix; the adversarial-input pass; the Milestone 2 completion record.

**Out of scope, unchanged from §1 of the plan.** The other five events, Airtime, XP, levels, persistence, cosmetics, shop, inventory, power-ups, Marty's Mercy, paid revive, monetization, the match HUD, the spectator camera, Marty voice/audio, map or environment work, any UI redesign or Figma-driven visual pass, and unrelated cleanup. Step 7 integrates **one** event.

**No `default.project.json` change is required**; the remotes have existed since step 1.

### 8.2 `SplitOrSteal` production registration contract

The production branch of `src/server/init.server.luau` requires the module and registers it on the existing registry. The comment `-- Real events are deliberately absent from Milestone 1.` is replaced. Nothing else in that file changes.

| Property | Required value | Why it holds |
| --- | --- | --- |
| `Id` | `"SplitOrSteal"` | Non-empty and unique; becomes `Header.EventId`, which `EventClientRouter` keys its registry on. The client's registry key must match this string exactly. |
| `MinParticipants` | `2`, from `Config.Events.SplitOrSteal.MinParticipants` | Passes the `>= 1` assert. D-7 preserved. |
| `StudioOnly` | absent (`nil`) | It is a production event, so it must pass `assert(not StudioOnly or IsStudioHarness())`. |
| Production `TimeoutSeconds` | `Config.Events.SplitOrSteal.TimeoutSeconds` = **26**, written as the component sum, never a literal | Satisfies "production events require `TimeoutSeconds`" and the finite-and-positive assert. |
| Debug timeout | Unchanged. The harness registers its **own** wrapper definitions carrying `Config.Debug.SplitOrSteal.TimeoutSeconds` (5s); production registration must not consult the debug block at all | Keeps 1.2's profile isolation intact. |
| `TestProfile` | `false` in production, because `RoundManager.new` reads `registry:IsStudioHarness()` and the production registry is constructed with no flag | `SplitOrStealProfileIsolation` already pins this; the production D-6 timings are selected. |
| Factory | `Create` returns a fresh instance per event; non-yielding, `immediate()`-wrapped by the manager | Unchanged from step 5. |
| Dependency injection | `EventNetService.new()` is constructed **once** and injected into the single `RoundManager`. The module-level `constructed` guard must not be weakened | Plan §4.1. |
| Eligibility | `GetEligible` requires `participantCount >= MinParticipants` | Selectable from 2 contestants upward. |
| **Final-two eligibility** | At exactly 2 alive, `2 >= 2` is true, so Split or Steal **is** legitimately selectable | D-7. Do not add a guard against it. |
| No-repeat interaction | With one registered event, round 2 onward finds `#eligible == 0` and falls back to the previous definition | The approved sole-eligible repeat. Not a bug, and not to be "fixed" in Step 7. |
| Random selection | Production `RoundManager` uses an unseeded `Random.new()`; the event picks two distinct ids uniformly | D-9, no recent-selection weighting. |
| **DebugEvent production exclusion** | `DebugEvent` must never be required or registered by the production branch, and `EventRegistry.Register` independently rejects `StudioOnly` definitions outside the harness | Two independent barriers. **Keep both**; scenario 35 asserts the second. |

### 8.3 Final-two outcome contract

Evaluated in `_runMatch` after `_runEvent` returns and the manager transitions to `CheckWinner`.

| Final-two outcome | Eliminations | Alive after | Match result |
| --- | --- | --- | --- |
| Split + Split | none | 2 | **No result. The match continues.** `_runMatch` loops, `_runEvent` selects again, and the sole-eligible fallback repeats Split or Steal. A winner must **not** be declared here. |
| Split + Steal | the splitter | 1 | `Winner`, `WinnerId` = the stealer |
| Steal + Split | the splitter | 1 | `Winner`, `WinnerId` = the stealer — the truth table is order-independent |
| Steal + Steal | both | 0 | `NoWinner`, `WinnerId` nil. Intentional under D-7; not an error path |

With §3.9 in force each of these is preceded by a `Revealed` that is actually displayed for its approved duration.

**Known Milestone 2 limitation, no code change.** With one registered event, two contestants who keep choosing Split produce a match that cannot end. §6.3 identified this; Step 7 makes it production-reachable. It resolves itself once more events exist. A round cap, forced resolution or sudden-death rule would be new gameplay and requires Ian's approval — Step 7 must not invent one. Record it in the Milestone 2 completion notes.

### 8.4 Final-two disconnect semantics

Unchanged from the approved D-2/D-3 semantics; Step 7 only makes them visible.

| Case | Server behaviour | Match result |
| --- | --- | --- |
| One of the final two disconnects | `PlayerRemoving` → `RemovePlayer` → `RemoveParticipant` deletes the record, so the id leaves `GetAliveIds` and `GetInMatchIds`. The decision loop breaks on liveness, `_resolve` returns `Forfeit`, `AbsentUserIds` comes from the card **cached at selection**, `EliminatedUserIds` is empty, and the locked choice is not honoured | `Winner` = the survivor, who now actually sees the forfeit reveal (§3.9) |
| Both of the final two disconnect | `NoContest`, no eliminations. The eliminated/spectating audience is still `InMatch` and still receives the reveal | `NoWinner` |
| Disconnect during Suspense | Derived behaviour 5.1.2 re-resolves before the reveal, so the revealed outcome always equals what is applied | As above |

### 8.5 Event lifecycle ordering — normative production sequence

Codex must preserve this order exactly. Any change that lets `Ended` precede the end of the reveal window reintroduces the §6.8 defect.

```
RoundManager._runEvent
  ├─ RegisterScope, build context, Start(context)          [non-yielding]
  │    └─ select 2 → cache cards → HoldPresentation(Suspense+Reveal) → OnInput → per-player Started
  ├─ Run(context)                                          [yielding]
  │    ├─ wait to absolute AnnounceUntil
  │    ├─ DECISION until both locked, liveness lost, or DecisionDeadline
  │    ├─ resolve → Broadcast(Suspense) → wait → re-resolve
  │    ├─ Broadcast(Revealed)          ← ALWAYS before any elimination
  │    ├─ context.Eliminate(...)       ← may make the match decided
  │    └─ context.Wait(RevealSeconds)  ← protected by the §3.9 hold
  └─ poll loop exits on: done | Stop | token.Error | timeout | (alive<=1 AND hold expired)
       ├─ _cleanup: token.Cancelled = true → cancel worker → Cleanup(context) → Broadcast(Ended)
       └─ ReleaseScope
  → SetSpectating sweep → EventEnding → CheckWinner → Winner / NoWinner / continue
```

Two orderings are load-bearing and must both survive: `Revealed` **before** `Eliminate` (delivery), and `Ended` **after** the reveal window (display).

### 8.6 Cleanup and scope contract — preserved unchanged

- Cancellation stops inbound dispatch immediately via `IsCancelled()`; outbound `SendTo`/`Broadcast` remain available until `ReleaseScope`.
- `Cleanup` is idempotent behind its guard flag, must not yield, and tolerates a partially completed `Start`.
- `Ended` is broadcast from inside `Cleanup`, while the scope is still registered — the deliberate asymmetry of plan §4.2.
- `ReleaseScope` runs after `Cleanup` returns, after which outbound calls no-op and the rate-limit buckets are cleared.
- `Ended` reaches clients on **every** path: normal completion, decided-match exit after the hold, timeout, `Stop`/shutdown, an event error, and recovery.
- No event can remain active indefinitely: `TimeoutSeconds` bounds `Start` + stage delay + `Run`, and the §3.9 hold is clamped strictly inside it.
- Failure recovery is unchanged: a timeout or error still aborts the match, cleans up, resets both services, and returns to `WaitingForPlayers`.

### 8.7 Security and adversarial-input requirements

**No `EventProtocol` or `EventNetService` redesign.** §7.6 stands: the client sends only `{ InstanceId, Action = "Choose", Choice }`, and `ValidateInput` reads exactly those three keys and returns a fresh sanitized table. What changes at Step 7 is reachability — before registration no scope was ever registered in production, so all inbound traffic died at ladder step 3. The server retains sole ownership of authenticated identity, participant identity, selected eligibility, active scope, `InstanceId`, the decision window, duplicate rejection, the outcome and eliminations.

Every case below must be re-verified live from a real client console before Milestone 2 closes:

| Input | Required result |
| --- | --- |
| Extra `Target`, `Outcome`, or any unknown field (including an Instance) | Stripped by the validator; the submission is still counted as that participant's own valid choice; the extra reaches no event logic and grants no capability |
| Fake `UserId` | Not expressible; identity comes from the authenticated `Player` argument |
| Fake timer or deadline | Not expressible; the server compares its own `workspace:GetServerTimeNow()` against `AnnounceUntil`/`DecisionDeadline` |
| Stale `InstanceId` | Rejected at ladder step 4 |
| Wrong `Action` | Rejected |
| Malformed `Choice` (wrong case, wrong type, Instance) | Rejected |
| Observer attempting to choose | Rejected by the event-supplied eligibility predicate |
| Non-selected alive contestant attempting to choose | Rejected by the same predicate plus the `InMatch` and `Alive`/`Revived` re-check |
| Duplicate valid input | Rejected; the first valid choice stands (D-8) |
| Spam burst | Excess dropped by the per-`Player` token bucket; the connection survives and a later legitimate submission works |

Every rejection stays silent: no error, no reply, no probe channel.

### 8.8 Documentation and Milestone 2 completion gate

**`PROJECT_STATUS.md` may not describe Milestone 2 as complete until all of the following are true**, and each claim must name how it was verified:

1. `stylua --check src`, `selene src`, and the pinned `luau-lsp` analysis all pass on the final tree.
2. The full harness suite passes with **zero** failures, including scenarios 29–36, and the measured runtime is recorded.
3. `SplitOrSteal` is registered in the production branch, and a harness-disabled Play session boots cleanly with it registered.
4. Group B (single-client) is complete with Output free of project errors and warnings.
5. Group C (multi-client) is complete, **including privacy and simultaneous reveal**, which may no longer be deferred.
6. Group D (adversarial) is complete with no input having any trusted effect.
7. `Config.Debug.EnableStudioHarness` is `false` and `Config.Match.MinimumPlayers` is `6` in the committed tree.
8. Anything still unverified is listed explicitly as a known limitation rather than implied to be working.

Before Step 7 implementation begins, `PROJECT_STATUS.md` is corrected to state that Steps 1–6 are implemented and committed at `73a805d` and Step 7 has not started. During Step 7 no further documentation changes are made beyond the session changelog required by AGENTS rule 9.

**Deferred Step 6 validations that are now mandatory:** **all eleven** plan §9 multi-client items. Items 1, 3, 4 and 10 were the original step 7 checkpoint; items 2, 5, 6, 7, 8, 9 and 11 were deferred to the old step 8 and are no longer optional. Group C covers items 1–8, 10 and 11 — the real round trip, cross-client privacy, countdown agreement, simultaneous participant/observer rendering, real disconnects, the late joiner, mobile emulation, consecutive rounds with correct teardown, and the mutual-greed finale. Group D covers item 9, the exploit smoke test. Only genuinely impractical judgements stay manual: simultaneity is observed visually, and mobile ergonomics are judged by a human under device emulation.

**Multi-client run procedure — approved topology.** `Config.Match.MinimumPlayers` is 6, so a smaller group cannot start a production match, and the harness's simulated fill lives in the other bootstrap branch and is unreachable from production. The approved procedure is therefore:

**Preferred topology: three real Studio clients**, where practical — Start Server + 3 Players:

| Client | Role |
| --- | --- |
| **A** | selected Participant |
| **B** | selected Participant |
| **C** | non-selected Observer (in-match, and `Spectating` once eliminated) |

Three clients is the smallest topology that exercises every distinct production role at once, which is what groups C and D actually need: two participants for privacy, simultaneous reveal and countdown agreement, and a third non-selected client for the observer view and the anonymity of `LockedCount`.

**Temporary `Config.Match.MinimumPlayers` reduction.** To make the real production match path reachable at that topology, `Config.Match.MinimumPlayers` may be temporarily lowered for the duration of the Studio session, exactly mirroring the established `EnableStudioHarness` procedure in 5.2. Binding rules:

1. It is **validation scaffolding only**. It does not change the production game requirement, which remains **6**.
2. It **must never be committed**. Lower it, run the session, restore it.
3. It must be **restored to 6 immediately after the test**, not at the end of the day and not at the next checkpoint.
4. The final working tree must be **verified** to hold `MinimumPlayers = 6` before checkpointing — this is condition 7 of the gate above, and it is checked by reading the file, not by memory.

**Nothing else may be weakened to make a test pass.** Specifically, and exhaustively: `SplitOrSteal.MinParticipants` stays 2; production event eligibility in `EventRegistry` is untouched; the final-two behaviour of 8.3 is untouched; `EventProtocol.ValidateInput` and the 8.7 validation ladder are untouched; and no other production gameplay rule is relaxed, disabled or special-cased for Studio. The player-count gate is the **only** thing this procedure is permitted to move, because it is a lobby-start threshold rather than a gameplay rule. If a matrix item appears to require weakening anything else, that is a finding to report, not a change to make.

**Six real Studio clients are not required for Step 7 completion.** If the three-client topology plus the temporary reduction exercises the real production path and satisfies the group A–D matrix, Step 7's validation is complete. A six-client run remains available if Ian wants extra fidelity, and a full-count run is the honest way to observe fan-out across more than three clients — but the completion gate above is the gate, and it does not include a client count. Whatever count was actually used is recorded in the Milestone 2 completion notes, and any assertion that a smaller topology could not reach is listed there as a known limitation rather than implied to have passed.

**Every mandatory assertion above still applies unchanged.** Reducing the player count changes who is in the lobby, not what must be proven: all eleven plan §9 items, the privacy and simultaneous-reveal STOP conditions of 8.9 gate 7, and the full 8.7 adversarial table remain required.

A Studio-only minimum-player override baked into `Config.Debug` is **not** approved: a temporary edit that must be reverted is visible in `git status`, whereas a permanent debug branch is production-path behaviour that can silently ship.

### 8.9 Implementation order and STOP gates

Every gate ends with `stylua --check src`, `selene src`, and the pinned Luau analysis. **At a STOP condition Codex halts and reports; it does not continue to the next gate or improvise a fix to the contract.**

| Gate | Work | Passes when | **STOP if** |
| --- | --- | --- | --- |
| 1 | `EventTypes`: add `HoldPresentation` to `EventContext` and document it in the header contract comment | Static checks pass | the signature or the non-yield rule cannot be honoured as written |
| 2 | `RoundManager`: `EventToken.HoldSeconds`, the `_makeContext` setter, and the §3.9 poll loop with all four invariants. **No registration yet** | Static checks; **all 61 existing scenarios green and unchanged** | any of the 61 regresses — watch `ActiveDepartures`, `ZeroSurvivors`, `Timeout`, `StopDuringEvent`, `StopDuringFinalElimination` |
| 3 | `SplitOrSteal.Start` calls `HoldPresentation(profile.SuspenseSeconds + profile.RevealSeconds)` | Static checks; every existing Split-or-Steal scenario green | any scenario exceeds `ScenarioTimeoutSeconds` |
| 4 | Scenarios 29–36 (§5.3) | Full suite green at 69; runtime recorded | any new scenario fails, or the suite no longer fits `ScenarioTimeoutSeconds` without raising it. **Safe stopping point: the lifecycle correction is complete and proven with the event still unregistered** |
| 5 | Register `SplitOrSteal` in the production branch of `init.server.luau` | Static checks; full suite green; a harness-disabled Play session boots with the event registered, runs no harness, and waits below six players | the production boot warns or errors, or `DebugEvent` becomes selectable in production |
| 6 | Group B single-client pass through the production path | Group B complete; Output clean | any project error or warning, or any GUI/connection accumulation across rounds |
| 7 | Group C multi-client pass using an §8.8 procedure | Plan §9 items 1–8, 10 and 11 observed and recorded | **privacy or simultaneous reveal fails.** That is a correctness and security failure, not polish — stop immediately |
| 8 | Group D adversarial pass from a real client console | Every §8.7 row behaves as required and the legitimate flow still works afterwards | any forged or extra field has a trusted effect, or any server error is raised |
| 9 | Final static checks, full suite, `PROJECT_STATUS.md` completion record; confirm both test flags restored | §8.8's eight conditions are all satisfied | any temporary test flag remains set in the tree |

### 8.10 Step 6 follow-up disposition

| ID | Issue | Disposition |
| --- | --- | --- |
| **L-2** | `EventUi` imports Split-or-Steal-specific copy for its button labels and card template | **DEFER to Milestone 3** — *deferral discharged.* Milestone 3 promoted and resolves it inside C-3, because Vote-Off is the second consumer that the deferral anticipated. See `MILESTONE_3_BUILD_SPEC` §5.3. |
| **L-3** | `EventUi.new()` yields through `WaitForChild("PlayerGui")`, allowing a theoretical boot-time overlapping-`Started` race | **DEFER.** It requires two `Started` payloads inside the client's boot-time `PlayerGui` wait. A joining player is not `InMatch` and receives nothing, so the earliest `Started` they can receive belongs to a later match, long after boot. Unreachable in practice. |
| **L-4** | Forfeit rendering treats an unmatched `AbsentUserIds[1]` as contestant B | **DEFER.** Reachable only via a malformed server payload. The server builds `AbsentUserIds` exclusively from the two cards cached at selection, so an unmatched id cannot occur, and §2.3 deliberately declines client-side validation of server payloads. |

None of the three is fixed in Step 7. **Codex must not silently fix them**; touching them is out of scope and will be treated as scope creep in review.

---

## 9. What this document does not decide

- Anything in `LORE_BIBLE.md` §14's BLACK BOX register, or its TBD items.
- Visual design, layout, colour, or animation for the client UI. Sections 4 and 7 fix the words and the behaviour, not the presentation.
- Whether a round cap or pacing fallback should exist (6.3, 8.3). Step 7 documents the limitation and changes no gameplay.
- Whether the Step 6 follow-ups L-2, L-3 and L-4 are ever fixed — 8.10 defers all three, it does not schedule them.
- End-of-match presentation. With `StageDelaySeconds` at 0 and no match HUD in Milestone 2, `MatchEnding` → `Reset` is instantaneous and invisible to clients. The HUD is Milestone 3 scope.
- Milestone 3 scope of any kind.
