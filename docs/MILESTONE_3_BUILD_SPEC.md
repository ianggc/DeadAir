# Dead Air — Milestone 3 Build Spec

Last updated: 2026-09-26

Status: **Implemented, validated and closed (2026-09-26).** Originally frozen as specification on 2026-09-24: **Specification. No code written. Input for implementation.** Baseline `c4cbdd3`. §4 player-facing copy is **OWNER APPROVED** (2026-09-24) — see §4.0.

`docs/MILESTONE_3_PLAN.md` is the approved architecture — what to build and why. This document removes the ambiguity: exact values, exact types, exact signatures, exact copy, exact test assertions. Where this document and the plan disagree, **this document wins**.

Read `AGENTS.md`, `docs/LORE_BIBLE.md` and `docs/MILESTONE_3_PLAN.md` first. Milestone 2's plan and build spec remain authoritative for Split or Steal except where §8 of this document explicitly supersedes them.

---

## 1. Config values

All values are final. `TimeoutSeconds` is **computed from its components in code**, never written as a literal.

### 1.1 `GameConfig.Events.VoteOff` — production (V-5, approved)

| Key | Value |
| --- | --- |
| `MinParticipants` | `5` |
| `AnnounceSeconds` | `3` |
| `VoteSeconds` | `15` |
| `RunoffSeconds` | `10` |
| `SuspenseSeconds` | `2` |
| `RevealSeconds` | `5` |
| `TimeoutBufferSeconds` | `5` |
| `TimeoutSeconds` | *derived* = `3 + 15 + 10 + 2 + 5 + 5` = **40** |

**No `ParticipantCount` field.** Unlike Split or Steal, Vote-Off's participant count is dynamic; the candidate set is whatever `GetAliveIds()` returns at announce time.

**Timeout derivation, verified against the source contract.** `RoundManager._runEvent` sets `deadline = now + TimeoutSeconds` **before** spawning the worker, and the worker runs `Start` → `context.Wait(_stageSeconds)` → `Run`. Production `Config.Match.StageDelaySeconds` is `0`. Worst-case `Run` is `3 + 15 + 10 + 2 + 5` = **35s**, so the budget is `35 + 0 = 35` against **40**, leaving exactly the approved 5-second buffer. The worst case includes one runoff; a round without a tie uses 25s. **No arithmetic issue exists.**

### 1.2 `GameConfig.Debug.VoteOff` — accelerated harness profile

| Key | Value |
| --- | --- |
| `AnnounceSeconds` | `0.25` |
| `VoteSeconds` | `2` |
| `RunoffSeconds` | `1.5` |
| `SuspenseSeconds` | `0.25` |
| `RevealSeconds` | `0.25` |
| `TimeoutBufferSeconds` | `2.25` |
| `TimeoutSeconds` | *derived* = `0.25 + 2 + 1.5 + 0.25 + 0.25 + 2.25` = **6.5** |

**Timings only.** This profile deliberately does not restate `MinParticipants`; that is a rule, not pacing, and is identical in both profiles. Read it from `Config.Events.VoteOff` regardless of `TestProfile`, and select only the six timing values (plus the derived `TimeoutSeconds`) from the profile. The two tables have different shapes, so a single ternary returning one or the other and then reading `.MinParticipants` off the result is a `luau-lsp` error — the same trap Milestone 2 §1.2 documents.

**Derivation.** Worst-case debug `Run` is `0.25 + 2 + 1.5 + 0.25 + 0.25` = 4.25s, plus `Debug.StageDelaySeconds` 0.5 = **4.75s** against a 6.5s budget — 1.75s margin, matching the Milestone 2 profile's margin.

**Scenario budget.** A Vote-Off round costs `Run` + 1.0 (the pre-`Run` stage wait plus the `EventEnding` wait): 3.25s without a runoff, 5.25s worst case. Fixed harness overhead per match is 4.5s. A six-contestant match eliminating one per round needs five rounds ≈ 21s, comfortably inside `Config.Debug.ScenarioTimeoutSeconds` = **45**, which stays at 45 and must not be raised.

### 1.3 Profile selection

`VoteOff` selects its profile from `EventContext.TestProfile` exactly as `SplitOrSteal` does. `IsStudioHarness()` already requires both `RunService:IsStudio()` and `Config.Debug.EnableStudioHarness`, so the accelerated profile is unreachable in production. A harness scenario asserts this.

---

## 2. Wire protocol — additive changes to `src/shared/Net/EventProtocol.luau`

### 2.1 New and changed types

```luau
-- CHANGED: discriminated input union. Existing ChooseInput is byte-identical
-- to Milestone 2's InputPayload; the union is additive.
export type Action = "Choose" | "Vote"

export type ChooseInput = {
    InstanceId: string,
    Action: "Choose",
    Choice: Choice,
}

export type VoteInput = {
    InstanceId: string,
    Action: "Vote",
    TargetUserId: number,
}

export type InputPayload = ChooseInput | VoteInput

-- NEW: aggregate tally. Identity travels in the record, never as a table key
-- (Milestone 2 §6.7). This is a TOTAL, never a ballot: it names a candidate and
-- a count, never a voter (V-4).
export type VoteRecord = { UserId: number, Votes: number }

-- NEW: a second interaction window inside one event instance.
export type RunoffPayload = Header & {
    Kind: "Runoff",
    Candidates: { ParticipantCard }, -- the tied set, ordered by participant id
    VoteDeadline: number,            -- absolute workspace:GetServerTimeNow()
}

-- CHANGED: Revealed gains an optional aggregate tally. Choices is unchanged.
Tally: { VoteRecord }?

-- CHANGED: Kind gains "Runoff"
export type Kind = "Started" | "Locked" | "Suspense" | "Revealed" | "Runoff" | "Ended"
export type StatePayload = StartedPayload | LockedPayload | SuspensePayload
    | RevealedPayload | RunoffPayload | EndedPayload
```

`EventProtocol.Kind` gains a frozen `Runoff = "Runoff"` constant alongside the existing five.

### 2.2 `Started` is reused verbatim

Vote-Off sends the existing `StartedPayload` with no new fields:

| Field | Vote-Off meaning |
| --- | --- |
| `Role` | `"Participant"` for an alive contestant (voter and candidate), `"Observer"` for eliminated/spectating in-match contestants |
| `Participants` | **The candidate set** — every alive contestant, ordered by participant id so all clients agree |
| `AnnounceUntil` | Absolute announce boundary |
| `DecisionDeadline` | Absolute vote deadline |
| `MartyLine` | The Vote-Off announce line |

This supersedes Milestone 2 build spec §2.1's parenthetical "(exactly 2, ordered by participant id)". The field was always an array; only the prose was event-specific. See §8.

### 2.3 Validation rules — `ValidateInput`

`EventProtocol` continues to export exactly one pure function:

```
ValidateInput(payload: unknown) -> InputPayload?
```

It returns a **new** validated payload if and only if:

1. `type(payload) == "table"`.
2. `InstanceId` is a string of length 1 to `Config.Net.MaxInstanceIdLength`.
3. `Action` is `"Choose"` or `"Vote"`.
4. **Branching on `Action`:**
   - `"Choose"` → `Choice` is `"Split"` or `"Steal"`; returns `{ InstanceId, Action = "Choose", Choice }`.
   - `"Vote"` → `TargetUserId` is a number, is finite, and is an integer (`TargetUserId % 1 == 0`); returns `{ InstanceId, Action = "Vote", TargetUserId }`.

Binding rules, unchanged in spirit from Milestone 2 §2.3:

- Read only the keys that the resolved action defines, **by name, via `rawget`**. Never iterate a client table, never invoke its metamethods, never call `pairs`.
- The returned table is **fresh** and contains exactly the fields listed above; the client's table is never retained.
- Unknown extra fields are unreachable by construction, because the reader is a name whitelist rather than a name blacklist. A valid payload carrying extras is still accepted as that participant's own valid input, and the extras have zero effect.
- A malformed known field rejects the whole message.
- Never throw. Every rejection returns `nil`, silently — no error, no reply, no probe channel.
- **No range check on `TargetUserId`.** Whether a number identifies a legal candidate is a semantic question owned by the event (§3.3), not a transport question. Studio test players legitimately carry negative `UserId`s, so a positivity check would be wrong.

Server → client payloads are still **not** validated on the client. The server is trusted; a client-side gate would only create a second place for the shape to drift.

### 2.4 Privacy invariant

A ballot — the pairing of a voter with a target — exists only in server memory. It is never written to an Attribute, a ValueObject, any replicated instance, or any payload. No payload before `Revealed` contains a target, a partial total, or any per-candidate figure. `Locked` carries `LockedCount` only. `Revealed` carries **aggregate totals** only, never voter identity (V-4).

---

## 3. Server — `src/server/Events/VoteOff.luau`

### 3.1 Definition

```
Id              = "VoteOff"
MinParticipants = Config.Events.VoteOff.MinParticipants   -- 5
StudioOnly      = nil                                      -- production event
TimeoutSeconds  = Config.Events.VoteOff.TimeoutSeconds     -- derived, never a literal
Create          = function() return VoteOff.new() end      -- fresh instance per event
```

### 3.2 Instance state

`_candidates: { string }` (participant ids, sorted) · `_cards: { ParticipantCard }` (cached at announce, index-aligned with `_candidates`) · `_userIdToId: { [number]: string }` (built once from the cached cards) · `_ballots: { [string]: string }` (voter id → target id) · `_runoffCandidates: { string }?` · `_phase` · `_announceUntil` · `_voteDeadline` · `_runoffDeadline` · `_cleaned`.

**Cards are resolved once, at announce.** `RemoveParticipant` deletes the record, so a departed contestant has no card left to resolve — yet the tally and the reveal must still be able to name them. Resolving at announce is the only point at which every card is guaranteed to exist. This is the same correctness requirement as Milestone 2 §2.1, not an optimisation.

### 3.3 `_submit(context, voterId, targetUserId) -> boolean`

Accepts **iff** every one of the following holds. Any failure returns `false` silently:

1. `not self._cleaned` and `not context.IsCancelled()`.
2. The phase is `Announce`, `Vote` or `Runoff` — the same pre-`Run` tolerance Milestone 2 §3.8 requires, because `RoundManager` waits `_stageSeconds` between `Start` and `Run`.
3. `workspace:GetServerTimeNow()` is within the advertised window: `[AnnounceUntil, VoteDeadline)` in the first round, `[runoff broadcast, RunoffDeadline)` in the runoff. The gate is on the absolute timestamps the client was given, never on the internal phase variable alone.
4. `voterId` is currently alive and in-match (the manager's base eligibility has already checked this; the event re-checks because liveness can change).
5. The voter has no recorded ballot for the **current round** (V-3: runoff ballots are fresh, so the runoff clears `_ballots` first).
6. `targetUserId` resolves through `_userIdToId` to a candidate id.
7. That candidate is in the **current** ballot set — `_candidates`, or `_runoffCandidates` during a runoff.
8. The candidate is still alive and in-match.
9. `targetId ~= voterId` — **no self-voting**, in both rounds.

On acceptance: record the ballot, then broadcast `Locked` with the count of recorded ballots for the current round. `Locked` is never broadcast with a count of zero; zero is the client's initial render state, exactly as Milestone 2 §2.1.1 established.

### 3.4 Lifecycle

**`Start(context)` — non-yielding.**
1. Snapshot `context.GetAliveIds()`; return without arming if fewer than `MinParticipants`.
2. Store as `_candidates` (already sorted by `GetAliveIds`); resolve and cache every card through `context.GetCard`; build `_userIdToId`.
3. `_announceUntil = now + AnnounceSeconds`; `_voteDeadline = _announceUntil + VoteSeconds`.
4. Register the input handler via `context.Net.OnInput`, with `isEligible` returning true for any id in `_candidates`. **This must follow step 2.**
5. Send `Started` per player via `context.GetInMatchIds()`, `Role` per recipient.
6. **Do not call `context.HoldPresentation`.** Vote-Off eliminates at most one contestant from a set of at least five, so `alive` can never reach `<= 1` through its own resolution (plan derived behaviour 8).

**`Run(context)` — the only yielding phase.**
1. Wait to the absolute `_announceUntil`, not a re-waited duration.
2. Vote loop until `_voteDeadline`, breaking early when every currently alive candidate has a recorded ballot, or when fewer than two candidates remain live.
3. Tally (§3.5). Zero valid votes → clean end with no elimination (V-2).
4. Tie for the highest total → one runoff (§3.6). Otherwise continue.
5. Suspense: broadcast `Suspense { SuspenseUntil }`, wait `SuspenseSeconds`, then **re-tally** so the revealed result matches what is applied.
6. Reveal: broadcast `Revealed { Tally, EliminatedUserIds, AbsentUserIds, DisplayUntil }` **before** any elimination, then `context.Eliminate(loserId, reason)`, then wait `RevealSeconds` best-effort.

**`Eliminate` — non-yielding.** Notification only; the manager has already applied the authoritative elimination.

**`Cleanup` — non-yielding, idempotent.** Guard flag, clear ballots, broadcast `Ended`. Must tolerate a partially completed `Start`. The event never releases the net scope; `ReleaseScope` is `RoundManager`'s and runs after `Cleanup` returns, which is what lets this `Ended` leave the server on a cancelled event.

### 3.5 Tally algorithm

```
live(id)  := id is present, InMatch, and Alive or Revived

for each (voterId, targetId) in _ballots:
    discard if not live(voterId)          -- V-1 derived: departed voters do not vote
    discard if not live(targetId)         -- departed candidates receive no votes
    else totals[targetId] += 1

Tally payload := one VoteRecord per candidate that is still live, ordered by
                 participant id, including candidates with zero votes
AbsentUserIds := cached UserIds of candidates that are no longer live
highest       := max total, or 0 if no votes survived

if highest == 0                  -> Outcome "NoContest", no elimination        (V-2)
elif exactly one candidate at highest -> Outcome "Resolved", eliminate that candidate
else                              -> tie; first round goes to runoff, runoff ends clean (V-3)
```

`Outcome` reuses the existing enum: `"Resolved"` when a contestant is eliminated, `"NoContest"` when nobody is. `"Forfeit"` is not used by Vote-Off.

### 3.6 Runoff — exactly one, never two

Entered only from the first round's tie. Steps:

1. `_runoffCandidates` = the full tied set — **never capped, never reduced to a subset** (V-7).
2. **Clear `_ballots`.** First-round votes do not carry forward (V-3).
3. `_runoffDeadline = now + RunoffSeconds`.
4. Broadcast `Runoff { Candidates = cards for the tied set, VoteDeadline = _runoffDeadline }`.
5. Vote loop as before. **All** currently alive contestants may vote, including the tied ones; self-voting remains prohibited; abstention remains allowed; the first valid runoff vote is final; resolve early once every eligible voter has locked.
6. Re-tally over `_runoffCandidates`. A unique highest total eliminates that contestant. **Another tie, or zero votes, ends cleanly with no elimination.** There is never a second runoff.

A contestant who is alive but not on the runoff ballot still votes and still sees the runoff presentation.

### 3.7 Presentation-hold rule, stated generically

Vote-Off declares no hold. For any future event the rule is: **an event's declared hold must cover its own terminal lifecycle measured from the earliest moment the manager could latch the decided-match exit** — which is the first instant `alive <= 1` becomes true, not the moment the event notices. Milestone 2 §3.9 derives this for Split or Steal. It is restated here so event three inherits the reasoning rather than the number. Production `Config.Match.StageDelaySeconds` remains `0`; carried item NEW-1 stays deferred.

---

## 4. Player-facing copy — `src/shared/Copy/EventCopy.luau`

### 4.0 APPROVAL STATUS — **OWNER APPROVED 2026-09-24**

Owner decision Q6 approved the Vote-Off copy concept and withheld exact wording; the owner approved the exact strings below on 2026-09-24, with one revision to `MartyLine`. **Every string in §4 is now authoritative.**

Transcribe as written; do not paraphrase. **Codex must never invent, extend or alter Marty dialogue or any other player-facing string** — a change to any line below requires fresh owner approval. `{braces}` are substitution points resolved by the single `EventUi:Format` helper.

### 4.1 Approved strings

**Event name:** `Vote-Off`

**Marty's announce line** (Stage 1, "the show holds" — polished, warm, practiced, in control):

> Everyone gets one name. Not your own, and no one sees your ballot. Whoever collects the most votes is eliminated. Fifteen seconds. Choose carefully.

**Marty's runoff line (`MartyRunoffLine`):**

> A tie. How democratic. Tied names only, ten seconds, same rules — and still not your own.

**Voter UI**

| Key | Text |
| --- | --- |
| `Prompt` | `Your ballot stays hidden until the reveal.` |
| `WaitingOnVoters` | `Waiting on the other ballots…` |
| `Locked` | `Every ballot is in.` |
| `RunoffPrompt` | `Runoff. Choose one of the tied names.` |

**Shared and observer UI**

| Key | Text |
| --- | --- |
| `Headline` | `{count} on the ballot` |
| `ObserverVoted0` | `No ballots yet.` |
| `ObserverVotedSome` | `{voted} of {total} have voted.` |
| `ObserverVotedAll` | `Every ballot is in.` |
| `TallyRow` | `{name} — {votes}` |

**Suspense:** `Let's see whose name came up.`

**Reveal**

| Case | Text |
| --- | --- |
| `Reveal.VotedOut` — a contestant is voted out | `The votes are in, and they are not kind. {eliminated} is eliminated.` |
| `Reveal.ZeroVotes` — zero valid votes (V-2) | `Not a single ballot. Nobody is eliminated — we'll move on.` |
| `Reveal.RunoffTie` — runoff ties again (V-3) | `Still tied. No decision, so nobody is eliminated — we'll move on.` |

**Elimination reason** (server-side, passed to `context.Eliminate`; reaches logs and `ParticipantSnapshot.EliminationReason`)

| Case | Text |
| --- | --- |
| Voted out | `Vote-Off — voted out` |

Key names were aligned to the Pass 1 implementation on 2026-09-24. No approved player-facing string changed; the owner-approved text of §4.1 stands exactly as approved.

### 4.2 Lore review notes

Reviewed against `LORE_BIBLE.md` §7, §10, §11, §12 and the §16 checklist, and against the `AGENTS.md` elimination-terminology rule.

- **Stage 1 register throughout.** Polished, practiced, dry. Nothing menacing, nothing knowing, nothing that winks at the player.
- **Elimination terminology.** "Eliminated" only. No "killed", "died", "dead", "destroyed", "gone for good", and nothing implying permanent erasure or a confirmed exit. The elimination reason string follows the same rule because it surfaces in logs and screenshots.
- **No collective noun for the voting body.** Wordings such as "the room", "the crowd" or "the floor" were deliberately avoided: `LORE_BIBLE.md` §10 makes the audience a protected mystery, and a collective noun risks reading as the studio audience deciding an elimination. Every line refers to ballots and votes instead.
- **No BLACK BOX is touched.** Nothing states what Marty is, how much he knows, what winning does, where Studio 9 is, or what the audience is.
- **No invented specifics.** No dates, proper names, organizations or historical events.
- **Modal language preserved**; no conditional possibility is made universal.
- **Counts avoided in prose.** The reveal sentence deliberately carries no vote number, so no singular/plural agreement logic is needed anywhere; totals live in the `TallyRow` list.
- **Two items the owner may want to weigh** are recorded in the copy-approval handoff rather than decided here: whether "no one sees your ballot" as a statement by Marty is acceptable (§2.3 separates what Marty claims from what is true; here it happens to be true), and whether "How democratic." is the right amount of dry irony for Stage 1.

**Every string a player can read lives in `EventCopy`.** No inline player-facing text anywhere else — not in the event module, not in the client module, not in `context.Eliminate` reason arguments. `EventCopy` stays data-only; `EventUi:Format` remains the only place `{brace}` templates are substituted.

---

## 5. Client module contract

### 5.1 `ClientModule` interface — C-2

```luau
export type ClientModule = {
    Start: (self: any, payload: any) -> (),
    Update: (self: any, payload: any) -> (),
    EnterNeutral: (self: any) -> (),
    NextDeadline: (self: any) -> number?,   -- NEW (C-2)
    Teardown: (self: any) -> (),
}
```

`NextDeadline()` returns the absolute `workspace:GetServerTimeNow()` timestamp of the phase the module is currently waiting on, or `nil` when it is waiting on nothing. It must be non-yielding and side-effect free. Both `SplitOrStealClient` and `VoteOffClient` implement it.

### 5.2 `EventClientRouter` — C-1

The router keeps generic ownership of `Started` routing, the active `InstanceId`, stale-instance rejection, `Ended` teardown and the watchdog lifecycle. Its dispatch table becomes:

| Input | Behaviour |
| --- | --- |
| Not a table, or missing a string `Kind`, `InstanceId` or `EventId` | Drop |
| `Started`, unknown `EventId` | Ignore. Do **not** touch `_activeInstanceId` |
| `Started`, known `EventId` | Teardown the current module if any → adopt the new `InstanceId` → `module:Start(payload)` → arm the watchdog from `module:NextDeadline()` |
| Non-`Started`, `InstanceId == _activeInstanceId`, `Kind == "Ended"` | `module:Teardown()` → clear `_activeInstanceId` → cancel the watchdog |
| Non-`Started`, `InstanceId == _activeInstanceId`, any other `Kind` | Cancel the watchdog → `module:Update(payload)` → re-arm from `module:NextDeadline()` |
| Non-`Started`, any other `InstanceId` | Silently drop. **Never** a teardown trigger — this is the stale-message guard |
| Non-`Started` with no active instance | Drop |
| `CharacterAdded` | **No teardown** |

**The router must contain no event-specific `Kind` name other than `Started` and `Ended`**, which are lifecycle rather than gameplay. The `Locked`/`Suspense`/`Revealed` whitelist and the `SuspenseUntil`/`DisplayUntil` field reads are both removed. A module that receives a `Kind` it does not understand ignores it.

The watchdog is unchanged in every other respect: it fires at `deadline + Config.Net.ClientWatchdogSeconds`, enters a silent neutral state, shows no new copy, synthesises nothing, and is cancelled by any payload for the active instance, by `Ended`, by a new `Started` and by teardown. A late authoritative payload still recovers the normal presentation.

### 5.3 `EventUi` — C-3

```luau
EventUi.new()                               -- ScreenGui, ResetOnSpawn = false, PlayerGui
:SetHeader(eventName: string)
:SetHeadline(text: string)                  -- REPLACES SetParticipants(cards)
:SetSubtitle(text: string)                  -- Marty line, bottom-centre
:SetStatus(text: string)                    -- "" clears
:SetCountdown(deadline: number?)            -- nil clears; owns the single RenderStepped
:SetOptions(options: { Option }?, handler: ((id: string) -> ())?)  -- REPLACES SetChoices
:SetOptionsEnabled(enabled: boolean)        -- REPLACES SetChoicesEnabled
:SetReveal(text: string?, rows: { string }?) -- rows REPLACES the typed choices table
:Format(template: string, values: { [string]: string }): string
:Destroy()

export type Option = { Id: string, Label: string }
```

Binding requirements:

- **`EventUi` imports no event copy.** The `require(...).SplitOrSteal` import is removed; every label and every line arrives from the caller. This is what resolves L-2.
- `SetOptions` renders **N rows** in a scrolling container, each at least **44 px** tall, with the row's `Id` passed to the handler on activation. `nil` hides the container.
- **Viewport containment and minimum supported viewport (added 2026-09-24, revised 2026-09-25, Pass 4 reconciliations).** Panel height and visible option-region height are both clamped to the space between the panel's top edge and the reserved bottom subtitle band, so the panel stays inside the viewport and does not overlap the subtitle. The generic clamp reads only live `ScreenGui.AbsoluteSize` and fixed panel geometry; it uses no event id, option-count semantic special case, or label-text inspection, and reapplies on viewport resize. `CanvasSize` spans the full content height so every row remains reachable by scrolling. `ROW_HEIGHT` stays **52 px** and never shrinks; the visible option region uses `MIN_OPTIONS_HEIGHT = 24` and may be shorter than one row on very short viewports. The minimum supported vertical viewport is `ScreenGui.AbsoluteSize.Y >= 360 px`. At or above that height, all interaction and containment guarantees apply, including at least two full rows visible for a long ballot at 360 px. Below it, the contained, scrollable list may have less than one row visible; this is graceful degradation outside the supported-device contract, not a Pass 4 gate. Pass 4 acceptance uses a measured height of at least 360 px. Pass 6 must record `AbsoluteSize.Y` for every emulated target and confirm that each meets the minimum.
- **Reveal capacity (revised 2026-09-26, Pass 4 fourth reconciliation).** This supersedes the third reconciliation's automatic-size approach: live validation exposed a circular sizing dependency between the auto-height reveal label and its scrolling parent at supported narrow viewports. The generic reveal uses a bounded, viewport-aware `ScrollingFrame`, a fixed-height two-row headline band, and one fixed-height `TextLabel` per supplied reveal row. `REVEAL_ROW_HEIGHT = 20`, `REVEAL_ROW_GAP = 2`, `REVEAL_HEADLINE_ROWS = 2`, `REVEAL_PADDING = 8`, `MIN_REVEAL_HEIGHT = 55`, `REVEAL_TOP = 125`, and `REVEAL_BOTTOM_PADDING = 6`. The headline is at Y = 0 with size `UDim2.new(1, -12, 0, 40)` and wraps; each supplied row has size `UDim2.new(1, -12, 0, 20)`, does not wrap, and sits at Y = `(REVEAL_HEADLINE_ROWS + index - 1) * (REVEAL_ROW_HEIGHT + REVEAL_ROW_GAP)` for one-based `index`. All reveal labels use `TextSize = 16`, `TextScaled = false`, and `AutomaticSize = None`, retaining the existing generic font, color, alignment and transparency. The frame uses `AutomaticCanvasSize = None`; no engine-computed text height, `TextBounds`, `GetTextBoundsAsync`, async measurement, polling, or `RenderStepped` sizing is used.
- **Deterministic reveal layout.** Every `SetReveal` destroys and rebuilds the supplied row labels, with no row callbacks or connections. For `slots = REVEAL_HEADLINE_ROWS + rowCount`, `canvasHeight = slots * REVEAL_ROW_HEIGHT + (slots - 1) * REVEAL_ROW_GAP`. Every call explicitly sets `CanvasSize = UDim2.fromOffset(0, canvasHeight)` and resets `CanvasPosition = Vector2.zero`. Canvas height is width-independent. `naturalReveal = canvasHeight + REVEAL_PADDING`; `maxRevealAvailable = maxPanelHeight - REVEAL_TOP - REVEAL_BOTTOM_PADDING`; visible height is `clamp(naturalReveal, min(MIN_REVEAL_HEIGHT, maxRevealAvailable), maxRevealAvailable)`, preserving reconciliation 2's lower clamp. Panel precedence stays options, else reveal, else base. The existing single `AbsoluteSize` layout connection handles viewport resize; no additional connection is added.
- **Reveal content and acceptance.** `SetReveal(self, value: string?, rows: { string }?)` is unchanged; all rows are caller-supplied generic strings, including Vote-Off's `{name} — {votes}`. There is no event-specific rendering, truncation, ellipsis, pagination, hiding, or shrinking. All rows must remain reachable by scrolling; short reveals fit without unnecessary scrolling. A 24-row reveal has 26 slots and an exact **570 px** canvas: reference reveal/panel heights are approximately **113.5 / 244.5 px** at 799×361 (maximum scroll approximately **456.5 px**) and **431.1 / 562.1 px** at 1364×710. Both require actual Studio measurements, final-row reachability, containment, and subtitle/status clearance. Split or Steal's two rows give an exact **86 px** canvas, **94 px** natural reveal height, and approximately **225 px** panel without unnecessary scrolling; these revised dimensions are not regressions against the superseded design. If any supplied row visibly overflows at a supported viewport, stop and report rather than wrap, shrink, or remove information. These are acceptance requirements and reference calculations, not claims of completed fourth-reconciliation Studio validation.
- `SetOptionsEnabled(false)` sets both `Active = false` **and `Interactable = false`** on every row, preserving the Milestone 2 L-1 fix. The caller's closure guard remains the authority.
- The countdown still recomputes `math.max(0, deadline - workspace:GetServerTimeNow())` on a single `RenderStepped` connection and never runs a local timer.
- `Destroy` still disconnects the countdown, every row connection, and destroys the `ScreenGui`. Row connections are disconnected on every `SetOptions` call, so repeated rounds cannot accumulate them.
- Buttons stay anchored centre-upper so the mobile thumbstick and jump zones remain clear.
- **No theming pass, no animation system, no general-purpose framework.** This is a bounded generalisation, not a visual refactor.

`SplitOrStealClient` is refitted onto this surface, supplying its own two labels from `EventCopy.SplitOrSteal` and its own headline via `Format(ObserverTitle, …)`. **Its behaviour must remain functionally identical**, which is pass 2's acceptance criterion.

### 5.4 `VoteOffClient`

`Start`, `Update`, `EnterNeutral`, `NextDeadline`, `Teardown`. State model: Announce → Vote (Voter-Open / Voter-Cast / Observer) → optional Runoff (same three) → Suspense → Reveal → End, plus the neutral Waiting state.

- **Announce → Vote has no server message.** The client makes that transition on `AnnounceUntil`; §3.3's absolute-timestamp gate is what makes the server agree.
- **Voter.** Ballot rows for every candidate **except the local player**, only while in a voting window with `Role == "Participant"`. Sends exactly `{ InstanceId, Action = "Vote", TargetUserId }`. On click: disable rows, set a local `_voted` flag, and show `WaitingOnVoters` — a **local input guard, not an acknowledgement**. Server truth arrives as `Locked`. Keep `_voted` and the server count as separate values.
- **Observer.** Identical minus selectable rows, plus the anonymous progress line, opening on `ObserverVoted0` as an initial render state rather than a message.
- **Runoff.** On a `Runoff` payload: clear `_voted`, rebuild the ballot from `Candidates`, reset the countdown to `VoteDeadline`, show `RunoffPrompt`. A contestant not on the runoff ballot still votes and still sees the presentation.
- **Reveal.** Render the tally rows and the outcome line. Identity is read by matching `record.UserId` against the cached cards, **never** by array position.
- `NextDeadline` returns the vote deadline, runoff deadline, `SuspenseUntil` or `DisplayUntil` as appropriate, and `nil` in the neutral and ended states.
- `EnterNeutral` disables interaction, holds the countdown at zero, retains cards, subtitle and any delivered reveal, and adds no copy — the Milestone 2 M-1 rule.
- `Teardown` is idempotent and releases every connection, task and the `ScreenGui`.

---

## 6. Security and trust boundary

**No `EventNetService` change and no ladder change.** The validation ladder is unchanged: shape → rate limit → active scope → instance token → authenticated identity → submit-eligibility → dispatch to the already-`immediate()`-guarded handler. What is new is a second action shape and the event-owned semantic validation of a target.

| Layer | Vote-Off |
| --- | --- |
| Client **may request** | `{ InstanceId, Action = "Vote", TargetUserId }` — nothing else is expressible |
| Server **authenticates** | The voter, from the `Player` argument of `OnServerEvent`. Never from the payload |
| Server **derives** | Voter participant id, candidate set, tally, tie set, loser, eliminations |
| Server **validates** | Transport in the net service; then in the event: target resolves to a cached candidate, target is on the current ballot, target ≠ self, target still live, window open, no prior vote this round |
| Server **decides** | Everything — who is eliminated, whether a runoff occurs, when phases end, the match result |
| Client is **never trusted** for | Voter identity, target legitimacy, tally, tie result, elimination, winner, deadline, state transition, event result |

Required outcomes, all silent drops:

| Attack | Required result |
| --- | --- |
| Forged `TargetUserId` — a non-candidate or a fabricated number | Rejected by the `_userIdToId` lookup |
| Self-target | Rejected in both rounds |
| Eliminated or spectating target | Rejected — not live |
| Departed target | Rejected at submit; and if the departure follows, the tally discards the vote |
| Stale target from a previous round or a non-runoff candidate during a runoff | Rejected — the ballot set is per round |
| Duplicate vote in the same round | Rejected; the first valid vote stands |
| Vote before `AnnounceUntil`, after the deadline, during Suspense or Reveal, or between rounds | Rejected on absolute timestamps |
| Observer, spectating or non-alive submission | Rejected by the manager's base eligibility before the event sees it |
| Stale `InstanceId` or wrong active scope | Rejected at ladder steps 3–4 |
| Malformed payload, unknown `Action`, non-numeric or non-integer `TargetUserId` | Rejected by `ValidateInput` |
| Unknown extra fields, including an Instance | Stripped; unreachable because the reader is a name whitelist |
| `Choose` sent to Vote-Off, or `Vote` sent to Split or Steal | Rejected by the receiving event's handler |
| Vote spam | Token bucket drops the excess; the connection survives; a later legitimate vote works |

---

## 7. Disconnect contract

`MinParticipants = 5` is an **entry** requirement. A roster that later falls below five does **not** abort the event.

| Case | Behaviour |
| --- | --- |
| Voter disconnects before voting | No ballot exists; treated as an abstention |
| Voter disconnects after voting | Their ballot is discarded and the tally recomputed |
| Candidate disconnects before receiving votes | Removed from the live candidate set; appears in `AbsentUserIds` from the cached card; never eliminated by the event |
| Candidate disconnects after receiving votes | Votes for them are discarded and the tally recomputed |
| Leading candidate disconnects | The recomputed tally decides; a different contestant may be eliminated, or nobody |
| Disconnect during the runoff | Same rules, applied to the runoff ballots |
| Disconnect during Suspense | The pre-reveal re-tally downgrades the outcome so the revealed result always matches what is applied |
| Disconnect immediately before the reveal | Same; the re-tally is the last word |
| Roster falls below five after start | The event completes on its cached candidate set. **No abort** |
| Fewer than two live candidates remain | Vote loop exits; if no votes survive, clean end with no elimination |
| Roster falls to `<= 1` | The manager's decided-match exit cancels the event. Vote-Off declares no hold, so cancellation is immediate and correct |
| Manager cancels — stop, timeout, recovery | Return immediately, apply nothing; `Cleanup` still broadcasts `Ended` while the scope is active, and `ReleaseScope` follows |

---

## 8. Milestone 2 statements superseded by Milestone 3

Recorded here, and labelled in place in the Milestone 2 build spec. **Milestone 2 history is not rewritten** — these statements were correct for the Milestone 2 implementation at the time and are superseded only from Milestone 3 onward.

| Milestone 2 statement | Superseded by |
| --- | --- |
| §2.1 — `Started.Participants` is "(exactly 2, ordered by participant id)" | §2.2 here: the array carries the event's candidate set, ordered by participant id. Split or Steal still sends exactly two |
| §7.3 — the fixed `EventUi` surface with `SetChoices`, `SetChoicesEnabled`, `SetParticipants` and `EventCopy.SplitOrSteal` imported | §5.3 here (C-3) |
| §7.1 — the router's `Locked`/`Suspense`/`Revealed`/`Ended` kind whitelist and its `SuspenseUntil`/`DisplayUntil` field reads | §5.2 here (C-1) and §5.1 (C-2) |
| §8.10 — L-2 recorded as deferred | Plan §9: promoted and resolved within C-3 |

No Milestone 2 *behaviour* is superseded. Split or Steal's rules, timings, protocol shapes and validated semantics are unchanged.

---

## 9. Implementation passes, acceptance criteria and STOP gates

Every pass ends with `stylua --check src`, `selene src`, the pinned `luau-lsp` analysis, and `git diff --check`. **At a STOP condition Codex halts and reports; it does not continue or improvise a contract change.**

| Pass | Work | Passes when | **STOP if** |
| --- | --- | --- | --- |
| **1** | `EventProtocol` additive types and the `ValidateInput` branch; `EventCopy.VoteOff` (only after owner copy approval); `GameConfig` `Events.VoteOff` and `Debug.VoteOff`. Plus the minimal existing-consumer edits the discriminated-union migration mechanically requires: a cross-action guard in each already-registered event handler before it reads an action-specific field, and static narrowing at any harness site that reads one. These are not scope expansion — Pass 1's own acceptance criterion requires static checks to pass, and §6 already assigns cross-action rejection to the receiving event's handler. Authorized files beyond the three shared ones: `src/server/Events/SplitOrSteal.luau` and `src/server/Debug/StudioTestHarness.luau`, for this purpose only. Still prohibited in Pass 1: any Vote-Off runtime implementation, `VoteOffClient`, production registration, router or `EventUi` generalisation, the `SplitOrStealClient` refit, and any protected-core change. Narrowing must come from a real runtime check — no casts — and no existing assertion may be removed or relaxed. | Static checks; **all 69 existing scenarios green and unchanged**; every malformed `Vote` shape rejected | the union cannot be expressed without iterating a client table, or without weakening the fresh-table rule — or if any consumer beyond those two files requires a change |
| **2** | C-1, C-2, C-3 and the `SplitOrStealClient` refit | Static checks; **all 69 green**; a Studio check confirms Split or Steal client behaviour is functionally identical | any Split-or-Steal client regression, or the router retains any event-specific `Kind` or field name |
| **3** | `VoteOff` server module plus its harness scenarios. **Unregistered** | All Vote-Off scenarios green inside `ScenarioTimeoutSeconds`; total scenario count recorded | **any change proves necessary to `RoundManager`, `EventRegistry`, `EventNetService` or `PlayerStateService`** — stop and report; the milestone thesis is in question |
| **4** | `VoteOffClient` plus client bootstrap registration | Static checks; voter and observer render through the harness path; a runoff renders | a candidate list cannot render within the generalised `EventUi` |
| **5** | Production registration in `init.server.luau`; multi-event registry scenarios | Full suite green; harness-disabled boot clean with two events; `DebugEvent` still excluded | `DebugEvent` becomes selectable, or either event stops being selected correctly |
| **6** | Five-client real validation and the adversarial matrix | §11 matrix observed and recorded | **ballot privacy fails, or any forged target has a trusted effect** — security failure, stop immediately |
| **7** | Documentation closeout | §12 gates satisfied | any temporary test flag remains in the tree |

Passes 1–3 are server- and shared-verifiable. Gate 3 is the safe stopping point.

---

## 10. Automated test matrix

All scenarios run on the accelerated profile. Assertions are exact. Reuse the existing `withCapturedState`, `stateMessage` and fixture helpers; assert the ordering and elapsed gaps between captured payloads, never a wall-clock sleep.

### 10.1 Regression

All **69** existing Milestone 2 scenarios must pass unchanged after every pass. Pass 2 is the highest-risk one.

### 10.2 Vote-Off lifecycle

| Scenario | Assertions |
| --- | --- |
| `VoteOffCandidateSet` | Candidates equal `GetAliveIds()` at announce; cards cached; ordering deterministic by participant id; `Started` reaches every in-match id with the correct `Role` |
| `VoteOffSelfVoteRejected` | A vote for one's own `UserId` is rejected in both the first round and the runoff; no `Locked` is broadcast for it |
| `VoteOffValidVote` | A valid target records a ballot and broadcasts `Locked` with the running count |
| `VoteOffFirstVoteFinal` | A second vote from the same voter in the same round is rejected; the first target stands |
| `VoteOffAbstention` | A voter who never votes has no ballot; the round resolves on the remaining votes |
| `VoteOffZeroVotes` | No votes at all → `Outcome == "NoContest"`, `EliminatedUserIds` empty, clean end, no abort |
| `VoteOffAllVotedEarlyResolve` | Suspense begins before the vote deadline once every eligible voter has locked |
| `VoteOffClearPlurality` | The highest total is eliminated; `Tally` totals match the ballots cast |
| `VoteOffUnanimous` | Every voter targets one contestant; that contestant is eliminated |
| `VoteOffTwoWayTie` | A two-way tie broadcasts exactly one `Runoff` with exactly the tied candidates |
| `VoteOffLargeTie` | At five alive, a 4-way and a 5-way tie both produce a runoff carrying the **full** tied set (V-7) |
| `VoteOffRunoffResolves` | A unique runoff winner eliminates that contestant; first-round ballots did not carry forward |
| `VoteOffRunoffRepeatTie` | A second tie → no elimination, clean end, and **no second `Runoff` payload** |
| `VoteOffRunoffZeroVotes` | No runoff votes → no elimination, clean end |
| `VoteOffVoterDisconnectBeforeVote` | Treated as an abstention |
| `VoteOffVoterDisconnectAfterVote` | Their ballot is discarded; the tally changes accordingly |
| `VoteOffCandidateDisconnect` | Votes for the departed candidate are discarded; their cached `UserId` appears in `AbsentUserIds`; they are never eliminated |
| `VoteOffLeadingCandidateDisconnect` | The recomputed tally elects a different loser, or none |
| `VoteOffDisconnectDuringRunoff` | Runoff resolution honours the same discard rules |
| `VoteOffDisconnectDuringSuspense` | The pre-reveal re-tally downgrades the outcome; revealed equals applied |
| `VoteOffRevealOrdering` | The `Revealed` broadcast is recorded **before** the first elimination |
| `VoteOffCancellation` | Manager `Stop` mid-vote → zero eliminations, `Cleanup` once, no `Revealed`, **`Ended` still broadcast**, post-cancellation votes rejected, scope released afterwards |
| `VoteOffCleanupIdempotent` | Double `Cleanup` is a no-op; no double broadcast; no error |
| `VoteOffTimeoutBudget` | `TimeoutSeconds` equals its component sum and exceeds `Announce + Vote + Runoff + Suspense + Reveal` in **both** profiles |
| `VoteOffProfileIsolation` | A registry built without the harness flag reports `TestProfile == false` and yields the production timings |
| `VoteOffNoHold` | Vote-Off never calls `HoldPresentation`; `token.HoldSeconds` remains 0 |

### 10.3 Privacy

| Scenario | Assertions |
| --- | --- |
| `VoteOffBallotPrivacy` | No payload before `Revealed` contains any target, ballot or per-candidate figure; `Locked` carries only `LockedCount` |
| `VoteOffAggregateTallyOnly` | `Revealed.Tally` contains one `VoteRecord` per live candidate with `UserId` and `Votes` only — no voter identity anywhere in the payload |

### 10.4 Security

| Scenario | Assertions |
| --- | --- |
| `VoteOffTargetForgery` | A fabricated `TargetUserId`, a non-candidate's id and a non-runoff candidate's id during a runoff are all rejected |
| `VoteOffStaleTarget` | A target valid in a previous round is rejected in the current one |
| `VoteOffIneligibleTarget` | Eliminated and spectating targets are rejected |
| `VoteOffMalformedTarget` | Non-number, non-finite and non-integer `TargetUserId` values are rejected by `ValidateInput` |
| `VoteOffUnknownExtras` | A valid vote carrying `Target`, `Outcome`, `Timer` and an Instance is accepted as that voter's own valid vote; the returned table holds exactly three fields and is not the client's table |
| `VoteOffStaleInstance` | A vote carrying a previous round's `InstanceId` is rejected |
| `VoteOffWrongScope` | A vote arriving with no registered scope, or against another instance, is rejected |
| `VoteOffObserverSubmission` | Votes from a non-selected observer, an eliminated contestant and a lobby-waiting participant are all rejected |
| `VoteOffWindowGuards` | Votes before `AnnounceUntil`, after the vote deadline, during Suspense and during Reveal are all rejected |
| `VoteOffRateLimit` | A burst beyond the budget is dropped, the connection survives, and a later legitimate vote still works |
| `EventCrossActionIsolation` | A `Choose` payload reaching Vote-Off and a `Vote` payload reaching Split or Steal are both rejected with no state change |

### 10.5 Multi-event registry — the milestone's headline proof

| Scenario | Assertions |
| --- | --- |
| `TwoEventAlternation` | With both registered and ≥5 alive, consecutive rounds alternate; the immediately previous event never repeats while the other is eligible |
| `EligibilityDivergence` | At 4 alive, `GetEligible` returns Split or Steal only; Vote-Off is never selected below 5 |
| `SoleEligibleFallbackWithTwoRegistered` | At 4 alive with Split or Steal as the previous event, the fallback legitimately repeats it |
| `ProductionRegistrationContractVoteOff` | A registry built without the harness flag accepts Vote-Off with `Id == "VoteOff"`, `MinParticipants == 5`, `StudioOnly == nil`, and `TimeoutSeconds` equal both to `Config.Events.VoteOff.TimeoutSeconds` and to its component sum; `GetEligible(nil, 5)` includes it and `GetEligible(nil, 4)` does not; `Register(DebugEvent)` fails; `Create() ~= Create()` |

---

## 11. Real Studio validation procedure

**The harness cannot test the client.** Nothing in §11 may be described as automated.

### 11.1 Topology (V-8)

**Five real Studio clients** — Start Server + 5 Players. `VoteOff.MinParticipants` is **never** reduced. A temporary `Config.Match.MinimumPlayers` reduction may be used to launch the session under the established rules: temporary only, never committed, restored immediately, and the final value verified as `6` by reading the file. A sixth dedicated observer is not mandatory; observer behaviour is validated through a contestant who becomes `Spectating`, or a separate targeted setup.

**Constraint:** **never run the Studio harness inside the real multi-client session.** Studio local multi-client assigns test players negative `UserId`s, which collide with the harness's synthetic identity space — and `TargetUserId` now keys identity.

**Pass 7 reconciliation (2026-09-26):** the Studio path used in Pass 6 was **Test → Clients and Servers → Local Server → 5 players**. Player1..5 mapped explicitly per instance to UserId -1..-5. The optional six-client session was attempted but is **NOT OBSERVED** (S7: identity queries became unresponsive; no inputs sent; cleaned up). The temporary five-client `MinimumPlayers = 5` was restored and never committed. At closeout, reading `src/shared/Config/GameConfig.luau` verified `MinimumPlayers = 6`; `VoteOff.MinParticipants` remains 5.

### 11.2 Matrix

Production boot with two events · Vote-Off participant UI · private ballots across clients before the reveal · anonymous lock progress · real target selection · a real plurality elimination · a real runoff · a repeat-tie clean end if practical · real disconnect behaviour · adversarial target submission from a real client console · **two-event alternation observed across consecutive production rounds** · **eligibility divergence observed as the roster shrinks below five** · observer behaviour · countdown agreement across clients · reveal agreement across clients · GUI lifecycle · connection lifecycle by behavioural evidence · respawn during an active event · mobile long-list scrolling with ≥44 px rows and controls clearance · reset and next match · Output free of project warnings and errors.

**Record anything not directly observed as a limitation rather than claiming it.**

### Pass 6 record (2026-09-26)

The original matrix above, including "if practical", remains the frozen requirement. The following records the evidence supplied for Pass 6; Pass 7 did not rerun Studio. Full session evidence, the discarded first S1 run, restoration and all evidence boundaries are in `PROJECT_STATUS.md`, under **Third implementation milestone — complete (Vote-Off)** and **Known limitations — Pass 6 evidence boundaries** (the Pass 7 brief's §2.7 limitations).

| Matrix item | Classification | Evidence / boundary |
| --- | --- | --- |
| Production boot with two events | OBSERVED | Pass 5 harness-disabled boot and production registration; S0 clean below six, S1 real production events, no DebugEvent activity. Router construction in S0 is INFERRED from the error-free enabled bootstrap. |
| Vote-Off participant UI | OBSERVED | S1/S2 real five-client voting; S8 single-client fixtures. |
| Private ballots across clients before the reveal | OBSERVED | No voter/target pairing or partial tally; aggregate totals only at reveal. |
| Anonymous lock progress | OBSERVED | Locked carried anonymous progress only; controlled lock sequences. |
| Real target selection | OBSERVED | S1 P3/P4 real UI clicks; S8 emulator touch selected synthetic final candidate 820024. |
| A real plurality elimination | OBSERVED | S1 `1:8:8`: P1=2, P2=1, P3=1; only P1 eliminated. |
| A real runoff | OBSERVED | S2 `1:4:4`: 2–2 tie, one P1/P2 runoff, fresh ballots, 4–1, only P1 eliminated; early resolve about 5.91 s before deadline. |
| A repeat-tie clean end if practical | OBSERVED | S3 A `1:5:5`: 2–2 repeat tie, no elimination or second runoff, continuation. S3 `1:7:7` also observed a 0–0 runoff ending cleanly. |
| Real disconnect behaviour | OBSERVED; Runoff/Suspense NOT OBSERVED live / INFERRED | S4 departed voter/target, S5 departed leader and rejected departed target; tally recomputed, event completed below five connected. Runoff/Suspense coverage is from `VoteOffDisconnectDuringRunoff` / `VoteOffDisconnectDuringSuspense`. |
| Adversarial target submission from a real client console | OBSERVED; spectator cases NOT OBSERVED live / INFERRED | S6 malformed, forged, stale, self, duplicate, wrong-window, cross-action and burst inputs had no trusted effect; valid input recovered. Spectator submission/target coverage is from `VoteOffObserverSubmission` / `VoteOffIneligibleTarget`. |
| Two-event alternation across consecutive production rounds | OBSERVED | S1 Split → Vote → Split → Vote at `1:1:1`, `1:2:2`, `1:3:3`, `1:4:4`. |
| Eligibility divergence below five | OBSERVED | S1 at four alive: Split repeated; Vote-Off never appeared. |
| Observer behaviour | OBSERVED for presentation; Vote-Off spectator submission/target NOT OBSERVED live / INFERRED | S8 observer fixture and Split-or-Steal observer UI; optional six-client S7 NOT OBSERVED. |
| Countdown agreement across clients | OBSERVED | Identical absolute deadlines. S1-C receipt spread 0.761 s versus ≤0.091 s elsewhere is delivery timing, not deadline disagreement. |
| Reveal agreement across clients | OBSERVED; exact internal ordering INFERRED | Identical candidate identities and aggregate results; Revealed preceded Ended and eliminations matched. Internal reveal-before-elimination ordering is supported by `VoteOffRevealOrdering`. |
| GUI lifecycle | OBSERVED within captured checks; continuous zero UI between every round NOT OBSERVED | At most one event UI per client, teardown at match end/fixture end; S8 stale Revealed after Ended did not revive UI and watchdog removed ballot controls after deadline + grace. |
| Connection lifecycle by behavioural evidence | OBSERVED | Non-duplicated lock sequences and at most one event UI per client. Internal connection counts were not enumerated. |
| Respawn during an active event | OBSERVED | S1 retained one coherent UI and the later vote counted. |
| Mobile long-list scrolling with ≥44 px rows and controls clearance | OBSERVED in emulator; physical phone NOT OBSERVED | S8 iPhone 16 Pro Max at 831×360 (supported height ≥360), 24 × 52 px rows, contained scrolling, final candidate readable and emulator touch submitted Vote. Option area 288×109, about two visible rows, meets frozen containment rules. |
| Reset and next match | OBSERVED; match-2 history reset not proven live | S1 P5 won; match 2 Started on all clients at `2:1:14`. Starting Vote-Off after ending on Split does not prove a history reset; automated support is `ProductionFallbackAndNewMatch` / `FullLoop`. |
| Output free of project warnings and errors | OBSERVED | Validated runs had none. Expected S4/S5 kick messages; first S8 desktop CorePackages startup timeouts were Roblox startup noise; fresh mobile run had zero. S0 was carried forward from its original run. |

S8 additionally observed long-name reveal fit at 639×479 (`MidnightButterscotch`, 20×`W`; `TextFits = true`, headline height 32 ≤ 40, first row 212.11 below headline band 208.11, five rows fit). Some captures began mid-round; only fully captured rounds support the recorded claims. The final-candidate touch was tool-driven emulator touch; the owner's own tap exercised the same path on Contestant1. Physical-phone validation remains a separate workstream. No evidence classification is upgraded by this closeout.

---

## 12. Milestone 3 completion gates

`PROJECT_STATUS.md` may not describe Milestone 3 as complete until all of the following are true, each claim naming how it was verified:

1. `stylua --check src`, `selene src`, the pinned `luau-lsp` analysis and `git diff --check` all pass on the final tree.
2. The full harness suite passes with **zero** failures including every §10 scenario, and the measured runtime is recorded.
3. Both events are registered in production; a harness-disabled Play session boots cleanly with both; `DebugEvent` remains excluded by both barriers.
4. Single-client validation is complete with Output free of project errors and warnings.
5. Five-client validation is complete, **including private ballots, a real runoff, and observed two-event alternation**.
6. The adversarial matrix is complete with no forged target having any trusted effect.
7. `Config.Match.MinimumPlayers = 6` and `Config.Debug.EnableStudioHarness = false` in the committed tree, with no temporary validation edit remaining and **no `VoteOff.MinParticipants` reduction anywhere**.
8. **Zero changes to `RoundManager`, `EventRegistry`, `EventNetService` and `PlayerStateService`**, verified by diff. This is the milestone thesis.
9. Anything unverified is listed explicitly as a known limitation rather than implied to be working.

### Closeout record (2026-09-26)

Pass 7 reconciliation (2026-09-26): the nine gates above retain their original wording. Their evidence is recorded below and in `PROJECT_STATUS.md`; Pass 7's documentation diff stops for Opus review before Ian's checkpoint.

| Gate | Verdict | Evidence |
| --- | --- | --- |
| G1 — Static | PASS | Pass 6 checks on unchanged `4e1440f`; Pass 7 brief §6 rerun: StyLua exit 0, Selene 0 errors / 0 warnings / 0 parse errors, pinned luau-lsp 1.70.0 exit 0 with only the watcher-registration warning, `git diff --check` exit 0. See PROJECT_STATUS.md Pass 7 verification record. |
| G2 — Harness | PASS | Pass 5: 117/0 in 667.2270632 s on the working tree over `62bcf29`, committed unchanged as `4e1440f`. Prior Pass 4: 113/0 in 659.369 s. Not rerun in Pass 6/7 because source is unchanged. |
| G3 — Production registration | PASS | Pass 5 both events registered, harness-disabled boot clean below minimum, DebugEvent excluded; Pass 6 S0/S1 no DebugEvent activity. |
| G4 — Single-client | PASS with stated evidence boundaries | S0 OBSERVED one real player below minimum six, no event/DebugEvent activity, zero event GUIs, no project errors/warnings; router construction INFERRED. S8 fixtures OBSERVED. |
| G5 — Five-client | PASS | S1–S5 OBSERVED private ballots, real runoff, two-event alternation and disconnect resolution. Full record in PROJECT_STATUS.md. |
| G6 — Adversarial | PASS with stated evidence boundaries | S6 OBSERVED no forged input with any trusted effect. Spectator submission/target remains NOT OBSERVED live / INFERRED from named harness scenarios. |
| G7 — Config | PASS | Read GameConfig at Pass 7: MinimumPlayers 6, Match.StageDelaySeconds 0, EnableStudioHarness false, Scenario "All", VoteOff.MinParticipants 5. Source unchanged from HEAD; no temporary flag or Vote-Off minimum reduction. |
| G8 — Protected core | PASS | `git diff c4cbdd3 HEAD -- src/server/RoundManager.luau src/server/Events/EventRegistry.luau src/server/Services/EventNetService.luau src/server/Services/PlayerStateService.luau` → EMPTY, exit 0; working-tree src diff also empty. |
| G9 — Limitations | PASS | Explicit OBSERVED / INFERRED / NOT OBSERVED / DEFERRED boundaries in PROJECT_STATUS.md, including physical phone, Runoff/Suspense departures, spectator attacks, internal ordering/counts, inter-round GUI checks and match-2 history reset. |

---

## 13. What this document does not decide

- Anything in `LORE_BIBLE.md` §14's BLACK BOX register, or its TBD items.
- Visual design, layout, colour or animation. §4 and §5 fix the words and the behaviour, not the presentation.
- The exact player-facing wording, until the owner approves §4 (Q6).
- Whether a round cap or pacing fallback should exist. Milestone 3 narrows the two-splitters limitation through alternation and changes no gameplay.
- Whether carried items L-3 and L-4 are ever fixed — plan §9 defers both; it does not schedule them.
- Milestone 4 scope of any kind.
