# Dead Air — Project Status

Last updated: 2026-09-24

This file is the fast session-context document.

- `AGENTS.md` — operating rules. Read first, in full, every session.
- `docs/LORE_BIBLE.md` — **authoritative for all narrative canon.** Read before writing or reviewing any player-facing text.
- `docs/MASTER_GAME_PLAN.md` — detailed game and systems design.
- `docs/MILESTONE_2_PLAN.md` — **mandatory for Milestone 2 work.** Architecture.
- `docs/MILESTONE_2_BUILD_SPEC.md` — **mandatory for Milestone 2 work.** Exact values, types, copy, and test assertions. Wins over the plan where they differ.

## Current phase

**Milestone 2 Steps 1–6 implemented and committed (`73a805d`, `origin/master`). Step 7 specified and not started. Milestone 2 is NOT complete.**

Milestone 1's server match foundation and Studio harness remain committed (`34c661f`); the lore bible and Milestone 2 plan at `61b429b`.

Milestone 2 is the Split or Steal vertical slice. Implemented and committed so far: `GameConfig` `Net`/`Events`/`Debug.SplitOrSteal` blocks, `EventProtocol`, the `DeadAirRemotes` declaration, the `PlayerStateService` identity mapping, `EventNetService`, the `EventContext` extension and `RoundManager` wiring, `EventCopy`, the `SplitOrSteal` server module, and the Step 6 client slice (`EventClientRouter`, `SplitOrStealClient`, `EventUi`, the `init.client.luau` bootstrap). The harness carries 61 scenarios and last ran 61 passed / 0 failed.

**`SplitOrSteal` is deliberately not registered in `init.server.luau` yet.** Step 7 is the production integration: the match-ending presentation-hold correction, registration, and the end-to-end plus multi-client validation that registration makes reachable. Its normative contract is `docs/MILESTONE_2_BUILD_SPEC.md` §8, and §8.8 is the gate that must be satisfied before any document calls Milestone 2 complete. The other five launch events and all later systems remain unimplemented.

`docs/LORE_BIBLE.md` is authoritative for narrative canon and now governs where it conflicts with other documents.

## Tooling status

- Rojo 7.7.0 installed and connected to Roblox Studio.
- Git/GitHub repo active.
- VS Code project root: `C:\Dev\DeadAir`.
- StyLua 2.5.2 installed.
- Selene 0.31.0 installed.
- `selene src` currently passes with 0 errors / warnings / parse errors.
- `stylua --check src` currently passes.
- `AGENTS.md` and `CLAUDE.md` are active agent instructions.
- Codex CLI is installed; Studio MCP connection, Rojo synchronization, Output reading, and Play/Stop controls were verified during Milestone 1 validation.
- Claude ↔ Codex MCP bridge is not confirmed working yet; Claude usage limits interrupted troubleshooting. Do not depend on that bridge for development.

## Approved game foundation

- Name/working brand: **Dead Air**.
- Genre: round-based elimination / party survival TV game show.
- Target contestant count: 16–24; minimum 6 to start.
- Lobby countdown: 30 seconds.
- Target match length: 10–15 minutes.
- Host: **Marty Sterling**.
- Launch events: Split or Steal, Vote-Off, Mystery Doors, Hot Mic, Marty Says, Red Light Green Light.
- Do not repeat the previous event when another eligible event exists. Repeat the previous event only if it is the sole eligible event, including in production.
- Eliminated players spectate; earned comeback mechanic is **Marty's Mercy**.
- Airtime is the only launch currency.
- XP/levels cap at 25 at launch.
- Paid revive is Update 1, not MVP.
- Mobile and PC have equal priority.

## Approved economy values

### Airtime
- Participation: 10
- Per round survived: 12
- Final 3 bonus: +25
- Win bonus: +100

### XP
- Participation: 25
- Per round survived: 20
- Final 3 bonus: +50
- Win bonus: +150
- XP to next level: `100 + ((Level - 1) * 25)`
- Total XP from Level 1 to 25: 9,300

## Approved launch power-ups

- Second Chance
- Backstage Hint
- Safety Pass
- Quick Recovery

Rules: small-edge/defensive only; no guaranteed-win, direct-elimination, permanent-speed, vote-immunity, guaranteed-answer, or automatic-command-protection effects.

## Approved cosmetic rarity bands

- Common: 100–250 Airtime
- Rare: 400–800 Airtime
- Showstopper: 1,000–2,000 Airtime

Power-ups do not use rarity tiers.

## Approved presentation direction

- Glossy TV broadcast look with creepy undertone.
- LIVE bug during active rounds.
- Current event/round + timer at top.
- Contestants remaining visible.
- Airtime gain notifications.
- Marty subtitles bottom-center.
- Lobby-only shop/inventory.
- Mobile thumb zones remain clear.
- Short game-show stings, sparse applause/laugh track, distinct elimination sounds.
- Music becomes subtly less stable/off-key as players are eliminated.
- Separate Music / Host Voice / SFX volume controls.

## First implementation milestone

**Foundation only. Do not build the six real launch events yet.**

Implemented files:

- `src/shared/Config/GameConfig.luau`: centralized settings and state constants; harness disabled by default.
- `src/shared/Types/GameTypes.luau`: match/player state and snapshot types.
- `src/server/Services/PlayerStateService.luau`: roster membership, elimination/spectating, disconnect handling, and reset.
- `src/server/Services/MatchStateService.luau`: validated state transitions and copied snapshots.
- `src/server/RoundManager.luau`: countdown, locked roster, event lifecycle, winner checks, cancellation, cleanup, and reset.
- `src/server/Events/EventTypes.luau`: consistent Start/Run/Eliminate/Cleanup interface and restricted server context.
- `src/server/Events/EventRegistry.luau`: eligibility and random selection, with sole-eligible-event repeat fallback and required production timeouts.
- `src/server/Events/DebugEvent.luau`: deterministic internal test event, excluded from normal registration.
- `src/server/Debug/StudioTestHarness.luau`: solo validation with one real player and simulated participant records.
- `src/server/init.server.luau`: server bootstrap and player join/leave wiring.

Approved foundation behavior:

- Normal flow: WaitingForPlayers → Countdown → Intro → EventStarting → EventActive → EventEnding → CheckWinner → next event or MatchEnding → Reset → WaitingForPlayers.
- Countdown cancels below six, including a brief drop between manager updates. The roster locks at Intro; late joins wait for the next match.
- Eliminations take effect immediately; eliminated contestants become Spectating during EventEnding. No spectator camera is implemented.
- Zero survivors means no winner. Event errors abort/reset without a winner. Character death does not automatically eliminate a contestant.
- Revived is reserved in the state types; no revive mechanic or production revive operation exists.
- Prefer another eligible event over the previous event. If the previous event is the sole eligible event, it may repeat in production as well as the harness. Actual ineligibility (for example, not meeting an event's minimum count) still produces a safe abort, never multiple winners.
- The start gate ignores previous-match history, and event history resets between matches. Unexpected manager errors trigger cleanup and reset both services; failed recovery attempts retry before starting another match. Completed Winner/NoWinner results survive shutdown.
- MatchStateService supports explicit `ClearEventId` transitions and an emergency `Recover()` that restores WaitingForPlayers and clears round/event/deadline/result fields.
- Harness execution and simulated contestants require both `RunService:IsStudio()` and `Debug.EnableStudioHarness = true`.
- Production/non-StudioOnly events must supply a finite, positive `TimeoutSeconds`; the registry supplies no default. The configured 10-second value remains DebugEvent/test-only.
- Deadlines use absolute `workspace:GetServerTimeNow()` timestamps. Future clients calculate `deadline - workspace:GetServerTimeNow()`; the server remains authoritative over completion. EventTypes documents cooperative cancellation, event-owned resource cleanup, and the timeout covering Start + preparation + Run.
- Idle polling is 0.5 seconds, active polling is 0.05 seconds, and incomplete recovery retries after 1 second; all are in GameConfig.
- Production presentation timings remain undecided. The foundation has no presentation pauses outside the test profile.

Validation on 2026-09-21:

- `stylua --check src`: passed.
- `selene src`: passed with 0 errors, 0 warnings, 0 parse errors.
- Studio Play in `Dead Air.rbxl`, with one real player: **26 scenarios passed, 0 failed** in the final cleanup run. All 25 previous review scenarios remain; `StopDuringFinalElimination` verifies shutdown inside the final elimination callback preserves the winner and cleans up exactly once.
- Scenarios: ActiveDepartures, BelowMinimum, CleanupFailure, ClearEventAndRecoverState, CountdownDrop, EligibilityChanges, EliminateFailure, EliminationAndLateJoin, FullLoop, NoEligibleEvent, ProductionFallbackAndNewMatch, ProductionTimeoutValidation, RecoveryRetriesBothServices, RunFailure, ServerDeadlines, ServicesAndRegistry, ShutdownPreservesNoWinner, ShutdownPreservesWinner, StaleCallbackNextEvent, StartFailure, StartGateRecovery, StopDuringEvent, Timeout, UnexpectedRecovery, ZeroSurvivors.
- FullLoop completed two matches with five DebugEvent rounds each and checked the exact lifecycle sequence and reset state.
- The first run exposed an error-reporting bug: a later failure could replace the original elimination-callback error. It was fixed before the final passing run.
- The first final-review run had 24 passes and 1 failure: immediate countdown cancellation could complete the background loop before Start returned, defeating the duplicate-start assertion. Startup now reserves the loop and uses `task.defer`; the subsequent full run passed all 25 scenarios.
- Strict analysis with the installed Luau LSP 1.70.0 analyzer, cached Roblox definitions, and a temporary Rojo source map: exit code 0, no code diagnostics. `--!strict` is retained; legitimate issues were fixed with explicit service/self, event-token, state, transition, and test-fixture types. Deliberate test-only fault injection has narrowly scoped casts for replacing sealed instance methods.
- The analyzer prints one tooling warning that file-watcher registration is unavailable in standalone mode; the check reads a freshly generated source map and current files and does not depend on watch mode.
- Final cleanup pins Luau LSP 1.70.0 in `rokit.toml`. The exact PowerShell sequence in `AGENTS.md` downloads version-pinned upstream Roblox definitions, generates a fresh Rojo source map, and runs the analyzer without a VS Code dependency: exit 0, no code diagnostics. StyLua and Selene also passed again.
- The final cleanup removes the early shutdown exit before CheckWinner after successful event unwinding. Event errors still abort, and Stop with multiple survivors still aborts; existing failure/shutdown scenarios passed.
- No-eligible-event logging now waits until the minimum player count is present; selection behavior is unchanged. A separate Studio runtime check confirmed zero logs at zero waiting players and one diagnostic at six waiting players with an empty registry. Its first attempt used an invalid simulated ID prefix; the corrected check passed.
- Failure scenarios intentionally emit abort warnings; their assertions verify cleanup, no winner, and reset.
- A separate Play session with the harness disabled confirmed no automatic harness execution; test registry, simulated-player service, DebugEvent creation, and harness execution were rejected. Normal settings remained 6 players and 30 seconds.
- Studio was returned to Edit mode. No scripts were edited through MCP, and no world layout was changed.

Rerunning the harness:

1. Set `Debug.EnableStudioHarness = true` in `src/shared/Config/GameConfig.luau` through the filesystem; keep `Scenario = "All"` or use one scenario name above.
2. Confirm Rojo is connected, then start Studio Play with exactly one real player.
3. Inspect server Output for `[DeadAir Harness] COMPLETE: 26 passed, 0 failed` when running All.
4. Stop Play and restore the flag to `false`.

Known limitations:

- This proves server orchestration with simulated contestants, not six real networked clients, mobile behavior, or a published server.
- Built-in Studio Script Analysis diagnostics could not be retrieved through the available MCP APIs. ScriptEditorService access was verified, but its documented API does not expose those results. The separate installed Luau analyzer passed; that does not claim verification of Studio's exact analysis-window output or solver version.
- MCP's module-require environment returned a separate harness module state during inspection. Use Output and the running harness ModuleScript's runtime attributes (`Running`, `CurrentScenario`, and final `Passed`/`Failed`) for cross-environment inspection.
- With the harness disabled, there are no production events, so the foundation intentionally remains waiting. It logs the no-eligible-event diagnostic only once enough players are waiting to start a match.
- Starter client/Hello scripts and `default.project.json` are unchanged. No client remotes, UI, real events, economy, progression, persistence, purchases, or comeback systems were added.
- No commit or push was performed.

## Narrative canon reconciliation (2026-09-21)

`docs/LORE_BIBLE.md` is **authoritative for narrative canon**. Where any other document conflicted with it on a narrative point, the other document was corrected.

**Marty Sterling — B1 resolved as Option A.** His nature, agency, and responsibility are deliberately unresolved. He is no longer described as human, evil, culpable, or secretly unhinged. Established: a composed, practiced host while the show holds together, whose performance strains and recedes as the broadcast deteriorates, with abnormal persistence and a deep fear of the broadcast ending. The cause of that change stays unexplained. See `docs/LORE_BIBLE.md` §7 and §14.

Also established by this pass:

- Player-facing copy is reviewed as lore against `docs/LORE_BIBLE.md` §16, and lives in one centralized module per milestone.
- Elimination is never described as death. Use "eliminated"; never "killed", "died", "dead", "destroyed", or wording implying permanent erasure or confirmed escape. Applies to log strings too.
- The studio's narrative identity is **Studio 9**, per `docs/LORE_BIBLE.md` §5. This does not expand Milestone 3 environment scope, approve an audience implementation, or authorize deterioration systems.

Still deliberately unresolved and not to be filled in: everything in the lore bible's §14 BLACK BOX register, plus its TBD items (original-era dates, location, show title, network, ownership, staff, original-contestant names and biographies, and memory persistence).

## Second implementation milestone — Steps 1–6 implemented, Step 7 not started

**Split or Steal vertical slice only.** Full architecture, remote contract, lifecycle, test matrix, and implementation order: `docs/MILESTONE_2_PLAN.md`.

Approved Split or Steal decisions (Established 2026-09-21):

- Lifecycle: Announce → Decision → Suspense → Reveal → End. The server resolves before the reveal, but no choice or result information reaches any client until the reveal payload.
- Timings: Announce 3s, Decision 12s maximum, Suspense 2s, Reveal 4s, timeout buffer 5s, derived event timeout 26s. Centralized and configurable.
- No choice by the deadline counts as Split.
- First valid choice is final; no changing after lock.
- Resolve as soon as both valid choices are locked; do not wait out the timer.
- A disconnected selected contestant forfeits; the other survives regardless of their own choice; the disconnected contestant's locked choice is not honoured.
- Both disconnect: no event eliminations, clean end. Normal match/player-state handling owns their departures.
- MinParticipants 2. Mutual Steal at two remaining ends the match with no winner — intentional.
- Uniform random selection, no recent-selection weighting.
- Non-selected in-match contestants get the live simplified observer view.
- Text-only Marty subtitle during Announce; no voice/audio system yet.

As-built files (Steps 1–6, committed): `src/shared/Net/EventProtocol.luau`, `src/shared/Copy/EventCopy.luau`, `src/server/Services/EventNetService.luau`, `src/server/Events/SplitOrSteal.luau`, `src/client/EventClientRouter.luau`, `src/client/SplitOrStealClient.luau`, `src/client/Ui/EventUi.luau`; plus modifications to `default.project.json`, `GameConfig`, `EventTypes`, `PlayerStateService`, `RoundManager`, `init.client.luau`, and the Studio harness. The client modules are siblings of `init.client.luau` per build spec §7, not under a `Events/` folder as the plan's §2 table first sketched.

Still to change in Step 7: `EventTypes` and `RoundManager` for the presentation hold, `SplitOrSteal.Start` to declare it, `init.server.luau` for registration, and the Studio harness for scenarios 29–36.

Architectural rules settled before implementation: `EventNetService` is a server-lifetime singleton performing transport validation only; `RoundManager` keeps sole ownership of the `immediate()` non-yield wrapper; `EventContext.TestProfile` selects an accelerated `Debug.SplitOrSteal` timing profile so the harness stays inside `ScenarioTimeoutSeconds` without changing the approved D-6 production timings.

Out of Milestone 2 scope: the other five events, Airtime, XP, levels, persistence, cosmetics, shop, inventory, power-ups, Marty's Mercy, paid revive, monetization, final polish, multiple maps, lobby overhaul, Marty voice, match HUD, spectator camera.

## Still unresolved / approval gates

- Final public-facing subtitle/name and trademark/search clearance.
- Exact cosmetic catalog.
- Exact per-level unlock schedule beyond approved categories.
- Exact timers/cooldowns not already established. Split or Steal's are now Established; the other five events' are not.
- Exact Marty's Mercy trigger/eligibility math where not explicitly defined.
- Save-system implementation details.
- Any new event, power-up, rarity, currency, monetization mechanic, progression track, or major system.

## Next recommended action

Milestone 1 is committed as `34c661f`; the lore bible and Milestone 2 plan as `61b429b`; Milestone 2 Steps 1–6 as `73a805d`, which matches `origin/master`.

Step 7 is the final Milestone 2 production integration. Its contract was reconciled against the committed source on 2026-09-23 and is normative in `docs/MILESTONE_2_BUILD_SPEC.md` §8.

1. Review the Step 7 amendments: build spec §3.9 (presentation hold), §5.3 (new scenarios 29–36), §6.8 (why the truncation happened), §8 (the whole Step 7 contract), and plan §5.1 item 6, §7 and §11.
2. Hand Codex build spec §8.9 and have it execute the gates in order. It stops at any STOP condition rather than improvising. Gate 4 is the safe stopping point: the lifecycle correction proven, the event still unregistered.
3. **Multi-client procedure — decided 2026-09-24.** Three real Studio clients (Participant A, Participant B, Observer C), with a temporary `Config.Match.MinimumPlayers` reduction as validation scaffolding only: never committed, restored to the production value of **6** immediately after the test, and verified as 6 in the working tree before checkpointing. Six clients are not required for Step 7 completion. Nothing else may be weakened to make a test pass. Build spec §8.8 is normative.
4. **Pacing remains yours to decide.** With one registered event, two contestants who both keep splitting produce a match that cannot end (§6.3, §8.3). Step 7 documents it and changes no gameplay; a round cap would be new gameplay and needs your approval.
5. **Presentation hold — approved 2026-09-24.** `HoldPresentation` is the authoritative Step 7 solution to the match-ending reveal truncation (plan §5.1 item 6, build spec §3.9). `SplitOrSteal` requests `AnnounceSeconds + SuspenseSeconds + RevealSeconds` — **9s production, 0.75s harness**, corrected 2026-09-24 from the original 6s/0.5s so the hold also covers a final-two contestant lost during Announce. The event timeout is unchanged at 26s. `RoundManager` honours the bounded hold under the documented invariants: the event deadline stays the hard upper bound, a completed `Run` pre-empts it, explicit `Stop` always wins, winner/no-winner evaluation follows the settled event lifecycle, and the client must not compensate by ignoring `Ended`. The rejected alternatives and why they fail are recorded in §3.9 so they are not re-proposed.
6. Step 6 follow-ups L-2, L-3 and L-4 are all deferred (build spec §8.10). Do not let them creep into Step 7.
7. Milestone 2 may not be called complete until every condition in build spec §8.8 is satisfied, each with named evidence.
