# Dead Air — Milestone 3 Architecture Plan

Last updated: 2026-09-26

Status: **Approved architecture. Implemented, validated and closed (2026-09-26).** Frozen from the Milestone 3 architecture proposal and the owner decisions of 2026-09-24. Baseline: `c4cbdd3` (Milestone 2 formally closed).

Read `AGENTS.md` for operating rules, `docs/MASTER_GAME_PLAN.md` for game design, `PROJECT_STATUS.md` for current build state, and **`docs/LORE_BIBLE.md` before writing any player-facing text** — it is authoritative for narrative canon. This document is the implementation contract for Milestone 3 only.

`docs/MILESTONE_3_BUILD_SPEC.md` fixes the exact values, types, signatures, copy and assertions. Where it and this plan disagree, **the build spec wins**.

---

## 1. Milestone identity and purpose

**Milestone 3 is: VOTE-OFF — SECOND PRODUCTION EVENT / EVENT-FRAMEWORK REUSABILITY PROOF.**

Its purpose is not to add another minigame. Milestone 2 proved that *one* event can run through the framework; it did not prove the framework is a framework. Milestone 3's thesis is narrow and falsifiable:

> A second, structurally different production event plugs in with **zero changes** to `RoundManager`, `EventRegistry`, `EventNetService` and `PlayerStateService`, requiring only additive shared-protocol entries, additive config and copy, a new server event, a new client module, and bounded generic client-presentation extensions.

Milestone 3 must prove all of the following:

- a second production event plugs into the framework
- N-player participation rather than a selected pair
- target-bearing authenticated input
- private voting
- multi-stage interaction through a runoff
- two real client event modules dispatched by `EventId`
- generic `EventUi` reuse through generalisation
- real two-event no-repeat selection
- eligibility divergence and the sole-eligible fallback
- **no core event-system redesign**

If implementation appears to require changing a protected core module, that is a finding to return to the architect — **not** a change to make. This document does not pre-authorise any such change.

---

## 2. Why Vote-Off is the correct second event

Vote-Off adds every architectural dimension Milestone 2 lacked except world/movement, and it needs no environment work. Two properties make it uniquely valuable as event two:

**It exercises the registry's full contract for free.** Vote-Off's `MinParticipants = 5` against Split or Steal's `2` creates the first genuine eligibility divergence. At five or more alive both events are eligible, so no-repeat selection strictly alternates. At four or fewer, Vote-Off drops out and the sole-eligible fallback legitimately repeats Split or Steal. Milestone 2 could only ever exercise the fallback branch; Milestone 3 exercises both through ordinary play.

**It converts client `EventId` dispatch from theory to fact.** The router's registry has held one entry since Step 6; the unknown-`EventId` path has only ever been tested with a fabricated id.

Mystery Doors, Hot Mic, Marty Says and Red Light Green Light remain future events. Marty Says and Red Light Green Light open the movement/world-authority domain and should follow a proven multi-event baseline, not precede it.

---

## 3. Scope

### In scope

1. Additive `EventProtocol` extensions: a `"Vote"` input action carrying `TargetUserId`; a `Runoff` server→client kind; an optional aggregate tally on `Revealed`; `Started.Participants` generalised from exactly two to N.
2. `EventCopy.VoteOff` — every player-facing Vote-Off string, reviewed as lore against `LORE_BIBLE.md` §16.
3. `GameConfig.Events.VoteOff` and `Config.Debug.VoteOff` timing blocks, with `TimeoutSeconds` derived from its components in both profiles.
4. `VoteOff` server event module — full lifecycle, tally, tie and runoff, disconnect handling.
5. Generic client extensions C-1, C-2 and C-3 (§5.3), each demanded by a concrete Vote-Off requirement.
6. `VoteOffClient` — voter and observer presentation.
7. Production registration of Vote-Off alongside Split or Steal.
8. Harness scenarios for Vote-Off plus the multi-event registry contract.
9. Real five-client Studio validation, including two-event alternation and eligibility divergence.
10. Resolution of carried item L-2, only to the extent C-3 requires.

### Out of scope

Mystery Doors, Hot Mic, Marty Says, Red Light Green Light; Airtime, XP, levels, persistence, saves, cosmetics, shop, inventory, power-ups; Marty's Mercy; paid revive and all monetization; spectator camera; Marty voice/audio; the match HUD (LIVE bug, contestants-remaining counter); stage or environment construction; deterioration systems; audience implementation; visual polish or any Figma-driven pass; lore expansion; carried items L-3 and L-4; the two-splitters pacing limitation; and any change to `RoundManager`, `EventRegistry`, `EventNetService` or `PlayerStateService`.

---

## 4. Approved product rules

Locked by Ian on 2026-09-24. These are **Established** and are authoritative for Milestone 3.

| ID | Decision |
| --- | --- |
| **V-1** | **Abstention.** An eligible contestant who does not vote before the deadline has no vote recorded. There is no default target and no random target. |
| **V-2** | **Zero votes.** If no valid votes exist when the window closes, nobody is eliminated and the event ends cleanly. Nobody is randomly eliminated. |
| **V-3** | **Runoff.** A tie for the highest total produces exactly **one** runoff: 10 seconds; ballot contains only the tied candidates; **all** currently alive contestants may vote, including the tied; self-voting remains prohibited; ballots are fresh and first-round votes do not carry forward; the first valid runoff vote is final; abstention remains allowed. If the runoff ends in another tie for the highest total, nobody is eliminated and the event ends cleanly. **There is never a second runoff.** |
| **V-4** | **Privacy.** Before the reveal, never expose who voted for whom and never expose partial per-candidate totals; `Locked` may carry anonymous progress only. At the reveal, expose per-candidate **totals** only — never individual ballots and never voter identity. The wire protocol therefore carries aggregate tally records, not ballot records. |
| **V-5** | **Timings (production).** Announce 3s, Vote 15s, Suspense 2s, Reveal 5s, Runoff 10s, timeout buffer 5s. Derived worst-case `TimeoutSeconds` = **40s**. Values stay centralized and configurable. |
| **V-6** | **Copy.** The concept was approved with exact wording withheld; the owner approved the exact strings on 2026-09-24, with one revision to the announce line. Build spec §4 is authoritative and frozen. **Codex may not invent, extend or alter Marty dialogue or any other player-facing string**; any change requires fresh owner approval. |
| **V-7** | **Large runoffs are allowed.** At exactly five alive, a 4-way or 5-way runoff is valid. The tied candidate set is never capped and never reduced to an arbitrary subset. |
| **V-8** | **Validation topology.** Definitive production validation uses **five real Studio clients**. `VoteOff.MinParticipants` must **not** be lowered to fit a smaller topology. A sixth dedicated observer is not mandatory; observer behaviour may be validated through a contestant who becomes `Spectating`, or a separate targeted setup. A temporary `Config.Match.MinimumPlayers` reduction may still be used to launch the session under the established rules: temporary only, never committed, restored immediately, final value verified as 6. |
| **V-9** | **Milestone identity.** Milestone 3 is Vote-Off as the second production event and the event-framework reusability proof (§1). |

### Derived behaviours

These follow from the approved decisions and from Milestone 2's established patterns. They are listed so they can be vetoed rather than discovered in code.

1. **Every alive contestant is both a voter and a candidate.** Eliminated and spectating contestants remain `InMatch` and receive the observer presentation; they neither vote nor appear on the ballot. Direct parallel to D-4.
2. **Early resolve.** Resolve as soon as every currently eligible voter has locked a vote; do not wait out the remaining window. Direct parallel to D-5.
3. **First valid vote is final.** Direct parallel to D-8.
4. **Anonymous progress only.** `Locked` carries "N of M have voted" and never identity. Direct parallel to the Milestone 2 privacy invariant.
5. **Departed voters and departed candidates are removed from authoritative resolution** and the tally is recomputed. Direct parallel to D-2's principle that a departed contestant's locked input is not honoured.
6. **Liveness is re-validated immediately before the reveal**, so the revealed tally always matches what is applied. Direct parallel to Milestone 2 derived behaviour 5.1.2.
7. **The reveal precedes the elimination.** Mandatory for the same reason as Milestone 2.
8. **Vote-Off declares no presentation hold.** At five or more contestants it eliminates at most one, so `alive` can never drop to `<= 1` through its own resolution, and the hold exists only for the manager's decided-match early exit. This is deliberate evidence that `HoldPresentation` is genuinely opt-in.
9. **`MinParticipants` is an entry requirement, not a continuous one.** A roster that falls below five after the event starts does not abort the event; the event completes on its cached candidate set with departed contestants removed from resolution.

---

## 5. Architecture

### 5.1 Protected core — zero changes expected

`RoundManager`, `EventRegistry`, `EventNetService` and `PlayerStateService` are expected to receive **no changes**. Each requirement was traced against the committed source:

| Requirement | Why no core change is needed |
| --- | --- |
| N participants | `GetAliveIds` supplies the set; `Net.SendTo` addresses individuals; `OnInput`'s `isEligible` closure covers "any alive contestant" as easily as "one of two" |
| Target resolution | The event caches candidate cards at announce time and maps `TargetUserId → participantId` from that cache, exactly as Split or Steal caches cards at selection. `PlayerStateService` needs no reverse index |
| Semantic target validation | Belongs to the event, exactly as `Choice` semantics do today. The net service's responsibility is unchanged: shape, rate limit, active scope, instance token, authenticated identity, submit-eligibility |
| Rate limiting | One vote per contestant per window plus one runoff vote, against a 5/s bucket |
| Eligibility by count | `MinParticipants` is an existing `Definition` field |
| Timeout | Uses the existing derived-sum convention |
| Presentation hold | Not called (derived behaviour 8) |

The only new server file is the event module itself. **That is the milestone's thesis and its eighth completion gate.**

### 5.2 Shared protocol — additive only

A discriminated input union keyed on `Action`, a new `Runoff` kind, an optional aggregate tally on `Revealed`, and the generalisation of `Started.Participants` to the event's candidate set. `Started` is otherwise **reused verbatim**: `AnnounceUntil` is the announce boundary, `DecisionDeadline` is the interaction boundary, and `Role`, `MartyLine` and `Participants` are already generic. Exact shapes are frozen in build spec §2.

`TargetUserId` is identity, never a participant-array position. Identity travels in the record, consistent with build spec §2.1 and §6.7 of Milestone 2; positional identity was rejected there and is rejected here for the same reason.

### 5.3 Client — three bounded generalisations

Each removes event-specific knowledge from a generic component rather than adding it. Exact contracts are frozen in build spec §5.

**C-1 — the router stops knowing Split-or-Steal kinds.** It currently forwards only `Locked`, `Suspense`, `Revealed` and `Ended`, so a `Runoff` payload would be silently dropped. The router will forward any non-`Started` payload for the active instance to the active module and let the module ignore what it does not understand. The router retains generic ownership of `Started` routing, the active `InstanceId`, stale-instance rejection, `Ended` teardown and the watchdog lifecycle. Adding `Runoff` to a whitelist was rejected: it would plant exactly the per-event branch the architecture forbids.

**C-2 — the module supplies its next deadline.** The router currently re-arms the watchdog by reading `SuspenseUntil` and `DisplayUntil` by name, which is event-specific knowledge. The client module interface gains a next-deadline accessor that the router queries after each update. Ownership is unchanged — the router still arms, cancels and fires — only the number comes from the component that knows what phase it is in. No protocol change.

**C-3 — `EventUi` takes caller-supplied labels and an N-row option list.** Vote-Off needs a scrollable ballot of up to 24 candidates; the current surface hard-codes two buttons and imports Split-or-Steal copy. `SplitOrStealClient` is refitted onto the generic surface and its behaviour must remain functionally identical. This resolves carried item L-2 — not as cleanup, but because the second event cannot render otherwise.

This supersedes the Milestone 2 build spec §7.3 `EventUi` surface and its §2.1 "exactly 2" statement. Both are labelled superseded in place; Milestone 2 history is not rewritten.

---

## 6. Event lifecycle summary

```
Eligibility     alive >= 5, plus the standard no-repeat and fallback rules
Participants    every alive contestant is voter and candidate
Observers       eliminated/spectating, still InMatch
Create          allocate only; non-yielding
Start           cache candidate cards → OnInput(handler, eligible = alive set)
                → per-player Started (Role, Participants, AnnounceUntil,
                  DecisionDeadline = vote deadline, MartyLine)
                → no HoldPresentation
Run  ANNOUNCE   wait to absolute AnnounceUntil
     VOTE       poll until every eligible voter has locked, or the deadline passes;
                each accepted vote broadcasts Locked{LockedCount}
     TALLY      discard departed voters and departed candidates; revalidate; recompute
     ── zero votes ──► clean end, no elimination
     ── tie ──►  RUNOFF  broadcast Runoff{Candidates, VoteDeadline}
                 fresh ballots, one round only
                 ── repeat tie or zero votes ──► clean end, no elimination
     SUSPENSE   broadcast Suspense{SuspenseUntil}; wait; re-validate
     REVEAL     broadcast Revealed{Tally, EliminatedUserIds, AbsentUserIds, DisplayUntil}
                ← ALWAYS before any elimination
                then context.Eliminate(loser, reason)
                then wait RevealSeconds (best effort)
Cleanup         guard flag, clear ballots, broadcast Ended; non-yielding, idempotent
```

Input outside `[AnnounceUntil, VoteDeadline)` — and outside the runoff window once open — is rejected. Cancellation at any point returns immediately and applies nothing.

---

## 7. Implementation passes

Each pass is independently reviewable and ends with the three static checks. Build spec §9 is authoritative for the gates and STOP conditions.

1. **Protocol, copy, config, plus the minimal existing-consumer compatibility edits the protocol migration mechanically requires.** No Vote-Off behaviour.
2. **Client generic extensions** C-1, C-2, C-3 and the Split-or-Steal refit. No Vote-Off yet.
3. **`VoteOff` server module** plus its harness scenarios. **Unregistered.**
4. **`VoteOffClient`** plus client bootstrap registration.
5. **Production registration** plus the multi-event registry scenarios.
6. **Five-client real validation** and the adversarial matrix.
7. **Documentation closeout.**

Passes 1–3 are server- and shared-verifiable. Stopping after pass 3 leaves a coherent, tested, unregistered module — the same safe stopping point Milestone 2 used after its step 5.

---

## 8. Risks and ambiguities

1. **Pass 2 is the riskiest work in the milestone.** It touches validated Milestone 2 client code before any new event exists to justify it. Its acceptance criterion is deliberately "Split or Steal behaviour functionally identical".
2. **A 24-contestant ballot is the first UI list that can overflow a phone screen.** Scrolling is in scope as functionality; visual treatment is not.
3. **Vote-Off's five-contestant minimum needs five real clients** (V-8). This is the first validation the three-client Milestone 2 topology cannot absorb.
4. **Two approved Milestone 2 build-spec statements are superseded** — §2.1's "exactly 2" and §7.3's fixed `EventUi` surface. Both are amended openly and labelled superseded.
5. **Studio local multi-client assigns test players negative `UserId`s**, which collide with the harness's synthetic identity space. This matters more now that `TargetUserId` keys identity. Constraint: **never run the Studio harness inside the real multi-client validation session.**
6. No contradiction was found between the master plan, the lore bible, `AGENTS.md`, the Milestone 2 documents and the source.

---

## 9. Carried Milestone 2 items

| Item | Disposition in Milestone 3 |
| --- | --- |
| **NEW-1** (LOW) | **Deferred.** Production `StageDelaySeconds` remains 0 and Vote-Off declares no hold. Build spec §3.7 restates the hold rule generically so event three inherits the reasoning rather than the number. |
| **L-2** | **Promoted and resolved**, only to the extent C-3 requires. Not cleanup: the second event cannot render through the Milestone 2 `EventUi` surface. |
| **L-3** | **Deferred.** Vote-Off creates no new boot-race exposure. |
| **L-4** | **Deferred.** Split-or-Steal-specific forfeit rendering, untouched by Milestone 3. |
| Two-splitters pacing | **Documented, unfixed.** Milestone 3 narrows it — alternation guarantees progress above five contestants — but the final-two stall persists and remains intentional gameplay until more events exist. |
| Studio negative `UserId`s | **Recorded as a validation constraint** (§8.5). Documentation only; no code change. |

---

## 10. Completion gates

All gates satisfied — see build spec §12 closeout record and PROJECT_STATUS.md.

Milestone 3 may not be described as complete until every condition in build spec §12 is satisfied, each claim naming its evidence. In summary:

1. Static checks clean on the final tree.
2. Full harness zero failures including every new scenario, runtime recorded.
3. Both events registered in production; harness-disabled boot clean; `DebugEvent` still excluded.
4. Single-client validation complete, Output free of project errors.
5. Five-client validation complete, including private ballots, a real runoff, and observed two-event alternation.
6. Adversarial matrix complete with no forged target having any trusted effect.
7. `Config.Match.MinimumPlayers = 6` and `Config.Debug.EnableStudioHarness = false` verified in the committed tree, with no temporary validation edit remaining and **no `VoteOff.MinParticipants` reduction anywhere**.
8. **Zero changes to `RoundManager`, `EventRegistry`, `EventNetService` and `PlayerStateService`**, verified by diff.
9. Anything unverified listed explicitly as a known limitation rather than implied to be working.

---

## 11. Standing constraints

- The server remains authoritative over contestant state, event outcomes, eliminations, tallies, tie resolution and match flow.
- Clients submit intent only. A client never supplies trusted voter identity, tally, tie result, elimination, winner, deadline, state transition or event result.
- Never trust a client-provided target as legitimate; resolve it against the server's own cached candidate set.
- Milestone 1 and Milestone 2 architecture is extended, never replaced, unless a concrete defect requires otherwise — and such a defect is reported, not silently resolved.
- Deadlines use `workspace:GetServerTimeNow()` absolute timestamps.
- The event cleans up safely on cancellation, timeout, match abort, disconnect and server shutdown.
- Do not silently invent gameplay behaviour. Flag it instead.
- `docs/LORE_BIBLE.md` is authoritative for narrative canon. Do not resolve a BLACK BOX mystery, promote Working Direction to Established Canon, or invent a date, name, organization or historical event.
