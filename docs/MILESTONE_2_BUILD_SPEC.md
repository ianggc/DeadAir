# Dead Air — Milestone 2 Build Spec

Last updated: 2026-09-21

Status: **Specification. No code written. Input for implementation.**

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

### 1.3 `GameConfig.Net`

| Key | Value | Rationale |
| --- | --- | --- |
| `MaxInputsPerSecond` | `5` | A legitimate client sends one `Choose` per event. Five absorbs a double-tap and a retry while still blunting a spam loop. |
| `InputBurst` | `5` | Token bucket capacity; refills at `MaxInputsPerSecond`. |
| `MaxInstanceIdLength` | `64` | Real ids are ~20 characters. The cap exists to bound a hostile string before any comparison. |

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
| `Started` | `Role: Role`, `Participants: { ParticipantCard }` (exactly 2, ordered by participant id so both clients agree), `AnnounceUntil: number`, `DecisionDeadline: number`, `MartyLine: string` |
| `Locked` | `LockedCount: number` (0–2) |
| `Suspense` | `SuspenseUntil: number` |
| `Revealed` | `Outcome: Outcome`, `Choices: { [number]: Choice }?` (keyed by UserId; **present only when `Outcome == "Resolved"`**), `AbsentUserIds: { number }`, `EliminatedUserIds: { number }`, `DisplayUntil: number` |
| `Ended` | none |

All timestamps are absolute `workspace:GetServerTimeNow()` values.

`Started` is still sent per player rather than broadcast, because `Role` differs per recipient. The client identifies itself by matching `Players.LocalPlayer.UserId` against `Participants`. **Harness note:** Simulated contestants (test-only, not in production) carry the synthetic negative `UserId` defined in 1.5 — one per simulated contestant, never shared. Multi-client tests must use real players only; simulated fill occurs server-side to reach minimum player count.

**Every numeric identity in an outbound payload comes from a cached `ParticipantCard`.** `SplitOrSteal` resolves both selected contestants' cards **once, at selection**, via `context.GetCard` (3.5) and stores them on the event instance. `Started.Participants[].UserId`, the `Revealed.Choices` keys, `EliminatedUserIds`, and `AbsentUserIds` are all built from those two cached cards and are never re-resolved later.

This is a correctness requirement, not an optimisation. `RemoveParticipant` deletes the participant record outright, so after a disconnect there is no card left to resolve — and the forfeit path must still name the absent contestant in `AbsentUserIds`. Resolving at selection is the only point at which both cards are guaranteed to exist.

These four fields are the complete set of numeric identity in the protocol. `Header.MatchId` and `Round` are not identity; `Locked.LockedCount` is a count and must never identify a contestant; `InputPayload` carries no identity field at all (2.2).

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

### 3.5 `EventContext` — seven additions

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

`EventToken` gains `InstanceId: string`.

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

### 3.7 Construction

`init.server.luau` has two mutually exclusive branches. The production branch constructs `EventNetService.new()` once and passes it to `RoundManager.new`. **The harness branch never reaches that code**, so the harness constructs its own single instance at module scope — not inside `fixture()` — and passes the same instance to every fixture's manager. See 6.1.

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
| 6 | `SplitOrStealTimeout` | Neither submits. **Single match, one round** | Let the decision window expire | Both treated as `Split`; nobody eliminated; no abort; round completes |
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
| 28 | `SplitOrStealSimulatedPairIdentity` | `withCapturedState`; eliminate the real player **before** the event so selection must pick two simulated contestants, leaving the real player as the `Spectating` observer that receives the payloads | Three sub-cases: (a) one `Split`, one `Steal`; (b) both `Steal`; (c) both removed mid-decision | (a) `Choices` has **exactly two entries under distinct negative keys**, each mapped to that contestant's own choice, and `EliminatedUserIds` is exactly the splitter's synthetic id. (b) `EliminatedUserIds` holds **two distinct** synthetic ids. (c) `AbsentUserIds` holds **two distinct** synthetic ids — which also proves the cards were cached at selection, since neither record still exists. Throughout, `Started.Participants` carries two distinct negative `UserId`s |

All 26 existing Milestone 1 scenarios must pass unchanged after every step. That 26 is the Milestone 1 suite size and is unrelated to the 28 rows in the table above.

### 5.1 Multi-client checks that cannot be harness-covered

Unchanged from `MILESTONE_2_PLAN.md` §9. The privacy check (item 2) and the exploit smoke test (item 9) are the two that must not be skipped.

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

`RoundManager.Manager` is declared as `typeof(setmetatable({} :: { ...explicit field list... }, RoundManager))`. Adding `_net` and `_nextInstanceId` to the constructor without adding them to that list fails `luau-lsp analyze`. Same for `InstanceId` on `EventToken`. This is a two-line detail that will otherwise stall step 3.

### 6.5 Implementation-order refinement

The plan's order stands apart from one swap. Three notes:

- Step 1 must now also pick nothing — all config values are fixed in section 1 of this document.
- `EventCopy` becomes transcription from section 4 rather than authoring. The lore review has already happened.
- **Steps 4 and 5 are swapped: `EventCopy` is transcribed first, then `SplitOrSteal` consumes it.** `Started.MartyLine` and the `context.Eliminate` reasons are required by the `SplitOrSteal` module, and plan §6.1 forbids any player-facing literal inside it, so the event cannot be written first without duplicating canonical strings. Step 4 transcribes the whole of section 4 rather than a server-only subset: tracing section 2.1, the only server-delivered string is `Started.MartyLine` — `Revealed` carries no wording — so a subset would be three strings out of roughly fifteen, and would mean writing and reviewing the file twice.

### 6.6 Simulated contestants cannot share `UserId = 0`

**The defect.** This document previously assigned every simulated contestant `UserId = 0` in `Started.Participants`. That is unusable. `Revealed.Choices` is keyed by `UserId`, and the harness can select **two** simulated contestants in one round — necessarily so whenever the real Studio player is not selected, which scenario 26 deliberately forces. `test:01 = Split` and `test:02 = Steal` would both write `Choices[0]`, and one would silently overwrite the other. `EliminatedUserIds` collapses the same way on a mutual steal, and `AbsentUserIds` on a double disconnect.

`0` is also a poor sentinel independently of the collision: it sits in the same non-negative range as real ids, so it reads as a plausible value rather than an obvious placeholder.

**The correction.** 1.5 defines sticky negative synthetic ids stored on the participant record; 3.3 adds `GetCard` as the single conversion from participant id to numeric identity; 2.1 requires `SplitOrSteal` to cache both cards at selection. `UserId = 0` no longer appears anywhere in this document.

**Why it is stored on the record rather than derived by the harness.** `Types.ParticipantSnapshot.UserId` already exists as `number?` and, before this correction, had no readers anywhere in `src/` — so populating it for simulated records changes no existing behaviour, and it gives all four affected payload fields exactly one place to read from. Deriving the value in the harness would leave the event module converting ids itself in four places, which is how the collision arose.

**What is explicitly unchanged.** Production authentication and identity are untouched. `AddPlayer`, `GetPlayer`, `GetIdForPlayer`, and `_playerById` keep their current behaviour; `EventNetService` still resolves a sender from the authenticated `Player` argument of `OnServerEvent`; and `ValidateInput` still reads only `InstanceId`, `Action`, and `Choice`, so **a client cannot express a `UserId` at all**, synthetic or real. Synthetic ids are outbound-only, are never authenticated against, and are unreachable in a production server (1.5).

**One item left open, and it predates this correction.** `Revealed.Choices` is the only field in the protocol that uses numbers as table **keys**. Roblox's remote-argument documentation warns against mixing numeric and string keys and says non-string indices "such as an Instance, userdata, or function" are coerced to strings, but it does not state whether plain number keys survive the round trip with their type intact. This is not caused by synthetic ids — `{ [1234567] = "Split" }` raises the identical question — and it does not affect `AbsentUserIds` or `EliminatedUserIds`, which are plain arrays whose values happen to be numbers. Settle it empirically in step 6, when a real client first exists, by printing the received key type. If number keys do not survive, the minimal fix is to make `Choices` a two-element array positionally aligned with the already-ordered `Started.Participants`; that change is **not** approved now and would need Ian's sign-off, because it alters the approved representation.

---

## 7. What this document does not decide

- Anything in `LORE_BIBLE.md` §14's BLACK BOX register, or its TBD items.
- Visual design, layout, colour, or animation for the client UI. Section 4 fixes the words, not the presentation.
- Whether a round cap or pacing fallback should exist (6.3).
- Milestone 3 scope of any kind.
