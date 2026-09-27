# Dead Air — Project Status

Last updated: 2026-09-26

This file is the fast session-context document.

- `AGENTS.md` — operating rules. Read first, in full, every session.
- `docs/LORE_BIBLE.md` — **authoritative for all narrative canon.** Read before writing or reviewing any player-facing text.
- `docs/MASTER_GAME_PLAN.md` — detailed game and systems design.
- `docs/MILESTONE_2_PLAN.md` — **mandatory for Milestone 2 work.** Architecture.
- `docs/MILESTONE_2_BUILD_SPEC.md` — **mandatory for Milestone 2 work.** Exact values, types, copy, and test assertions. Wins over the plan where they differ.
- `docs/MILESTONE_3_PLAN.md` — **mandatory for Milestone 3 work.** Vote-Off architecture.
- `docs/MILESTONE_3_BUILD_SPEC.md` — **mandatory for Milestone 3 work.** Exact values, types, copy, and test assertions. Wins over the plan where they differ.

## Current phase

**Milestone 3 COMPLETE.** Vote-Off is the second production event and the event-framework reusability proof: both events run through the existing protected core without changes to it. Implementation is checkpointed through `4e1440f`; Pass 6 validated real clients, and Pass 7 records the completion evidence below. This documentation diff awaits Opus review before Ian's Milestone 3 checkpoint. Milestone 2 remains the prior completed milestone.

Final configuration, read at Pass 7 closeout: `Config.Match.MinimumPlayers = 6`, `Config.Debug.EnableStudioHarness = false`, `Config.Match.StageDelaySeconds = 0`, `Config.Debug.Scenario = "All"`, `Config.Events.VoteOff.MinParticipants = 5`.

### Milestone 2

**Milestone 2 COMPLETE.** Steps 1–7 are implemented, validated, reviewed, and checkpointed through `dccb7ae` (the Step 7 production-integration commit). The Opus architect approved final completion after the Step 7 production evidence review; this documentation closeout records that verdict.

Milestone 1's server match foundation and Studio harness remain committed (`34c661f`); the lore bible and Milestone 2 plan at `61b429b`.

Milestone 2 delivered **one production event**, Split or Steal, as the reference vertical slice. Its reusable event architecture remains intact: the production registry selects it; the server-lifetime `EventNetService` handles authoritative `EventState`/`EventInput` scope, identity, validation, and rate limiting; the generic `EventContext` and `RoundManager` retain lifecycle and elimination authority; and `EventClientRouter` with `EventUi` provides the client event view. The generic presentation hold protects the reveal before final-two `Winner` or `NoWinner` evaluation. Disconnects resolve as `Forfeit` or `NoContest` under the approved rules. The other five launch events and later systems remain unimplemented.

Pass 7 reconciliation (2026-09-26): the paragraph above records the Milestone 2 state. Vote-Off is now implemented and validated; the remaining four launch events and later systems remain unimplemented.

The completed Step 7 production integration and validation satisfy `docs/MILESTONE_2_BUILD_SPEC.md` §8.8. The final configuration is `Config.Match.MinimumPlayers = 6`, `Config.Debug.EnableStudioHarness = false`, and production `Config.Match.StageDelaySeconds = 0`.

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

## Second implementation milestone — complete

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

As-built files (Steps 1–7, checkpointed through `dccb7ae`): `src/shared/Net/EventProtocol.luau`, `src/shared/Copy/EventCopy.luau`, `src/server/Services/EventNetService.luau`, `src/server/Events/SplitOrSteal.luau`, `src/client/EventClientRouter.luau`, `src/client/SplitOrStealClient.luau`, `src/client/Ui/EventUi.luau`; plus modifications to `default.project.json`, `GameConfig`, `EventTypes`, `PlayerStateService`, `RoundManager`, `init.server.luau`, `init.client.luau`, and the Studio harness. The client modules are siblings of `init.client.luau` per build spec §7, not under a `Events/` folder as the plan's §2 table first sketched.

Step 7 added `HoldPresentation` to `EventContext` and `RoundManager`, declared `AnnounceSeconds + SuspenseSeconds + RevealSeconds` in `SplitOrSteal.Start` (**9s production, 0.75s harness**), registered `SplitOrSteal` in production, and expanded the Studio harness to 69 scenarios. The hold is bounded by the event deadline, ends early when `Run` completes, and never delays explicit `Stop`; reveal precedes eliminations and `Ended` follows the approved reveal window. Final-two Split/Steal can yield `Winner`; mutual Steal yields `NoWinner`; both remain match-manager decisions.

### Milestone 2 completion evidence (2026-09-24)

- **Automated:** complete Studio harness **69 passed / 0 failed**, measured runtime **371.110 seconds**. This includes the original Milestone 1 cases, Step 1–6 cases, and Step 7 hold/registration regressions. `ActiveDepartures`, zero-survivor, timeout, cancellation, cleanup/scope release, and production `DebugEvent` exclusion remained green.
- **Production boot and routing:** harness-disabled production boot was clean and waited below the six-player minimum. `SplitOrSteal` was registered; `DebugEvent` remained production-excluded. The client router/UI booted normally, and the production event path sent real `EventState` and accepted a real participant `EventInput`.
- **Real multi-client:** Studio Server + three real clients, with a temporary minimum-player reduction used only for validation and then restored to 6. Participant A / Participant B / Observer C roles were observed. The observer had no private choice controls or pre-reveal choice; `LockedCount` was anonymous. The shared reveal reached all three clients in one recorded round within **0.007977 seconds** by server-clock receipt timestamps. Identical absolute phase deadlines supported countdown agreement across clients.
- **Security and departures:** live adversarial input checks covered malformed/missing/stale instances, wrong actions and choices, unknown extra fields, forged identity/target/outcome/timer data, duplicate input, observer submission, and rate-limit exhaustion/recovery; invalid data had no trusted effect. Real selected-player disconnects during Announce and Decision produced `Forfeit` with cached absent identity and no event elimination. Both selected players disconnecting produced `NoContest`, no additional event eliminations, and observer reveal delivery. Recorded deciding `Revealed`→`Ended` gaps were about four seconds.
- **Outcomes and continuity:** Split/Split continued without a false winner; Split/Steal and Steal/Split eliminated the splitter; final-two Steal/Steal produced `NoWinner`. `Winner` and `NoWinner` both completed end to end and reset to `WaitingForPlayers`; another match started cleanly. A late joiner received no current-event UI and entered the next match. Active UI survived respawn, then tore down on `Ended`; repeated rounds showed no accumulating GUI. Device emulation covered portrait **360×719** and landscape, with observed choice buttons about **132×52** and **140×52** pixels respectively; a portrait tap submitted a real choice.
- **Final checks:** `stylua --check src`, `selene src` (0 errors/warnings/parse errors), Rojo sourcemap, pinned `luau-lsp` 1.70 analysis (exit 0, no code diagnostics), and `git diff --check` passed on the final validated source. The standalone analyzer emitted only its documented file-watcher warning. No temporary validation source edits remained.

### Carried items and observation limits

- **NEW-1 (LOW):** `HoldPresentation` accounting assumes production `StageDelaySeconds = 0`, which is the current value. Revisit the accounting if a future milestone makes that production delay non-zero.
- **L-2 (DEFER):** `EventUi` still imports Split-or-Steal-specific copy. **L-3 (DEFER):** a theoretical `PlayerGui` `WaitForChild` boot race remains. **L-4 (DEFER):** a malformed server `Forfeit` payload could theoretically misattribute an unmatched absent id. These are not Milestone 2 blockers; build spec §8.10 records their disposition.
- **Pass 7 reconciliation (2026-09-26):** L-2 is resolved in Milestone 3 through the required generic `EventUi` surface; NEW-1, L-3 and L-4 remain DEFERRED. The preceding Milestone 2 disposition is historical.
- **Pacing:** with Split or Steal as the only registered event, two contestants who always choose Split can repeat forever. A round cap or forced result would be new gameplay and was not added (build spec §6.3/§8.3).
- **Explicit Pass 2 observation limits, non-blocking:** exhaustive client-memory inspection was not performed; controlled same-pair A/B privacy reversal was not recorded; the displayed mobile virtual-controller overlay clearance was not directly observed; internal `RBXScriptConnection` counts were not enumerated; `WinnerId = nil` was not separately printed in the live `NoWinner` run; a departed player's previously locked choice was not separately exercised live; and exact extra-key spellings `Result` and `State` were not separately sent live. The live privacy, UI-lifecycle, outcome and adversarial observations above stand. Source contracts and automated harness coverage additionally pin `NoWinner`/nil `WinnerId`, locked-choice forfeit behavior, sanitized extra fields, and scope/connection cleanup; those specific live observations are not claimed.

Architectural rules settled before implementation: `EventNetService` is a server-lifetime singleton performing transport validation only; `RoundManager` keeps sole ownership of the `immediate()` non-yield wrapper; `EventContext.TestProfile` selects an accelerated `Debug.SplitOrSteal` timing profile so the harness stays inside `ScenarioTimeoutSeconds` without changing the approved D-6 production timings.

Out of Milestone 2 scope: the other five events, Airtime, XP, levels, persistence, cosmetics, shop, inventory, power-ups, Marty's Mercy, paid revive, monetization, final polish, multiple maps, lobby overhaul, Marty voice, match HUD, spectator camera.

## Still unresolved / approval gates

- Final public-facing subtitle/name and trademark/search clearance.
- Exact cosmetic catalog.
- Exact per-level unlock schedule beyond approved categories.
- Exact timers/cooldowns not already established. Split or Steal's and Vote-Off's are now Established; the other four events' are not.
- Exact Marty's Mercy trigger/eligibility math where not explicitly defined.
- Save-system implementation details.
- Any new event, power-up, rarity, currency, monetization mechanic, progression track, or major system.

## Historical planning handoff — Milestone 3 (2026-09-24)

Pass 7 reconciliation (2026-09-26): this handoff is preserved as history and superseded by the Milestone 3 completion record and Milestone 4 planning handoff below.

Plan Milestone 3 from the completed Milestone 2 baseline; do not treat the other five launch events or later systems as already implemented. Vote-Off is expected to need an **additive shared `EventProtocol` input variant that carries a target**. Plan that protocol extension when Vote-Off is scoped; it does **not** require redesign of `RoundManager`, `EventRegistry`, or `EventNetService`. The carried items above remain visible for that planning pass.

### Milestone 3 planning — architecture frozen, not implemented (2026-09-24)

Superseded by the Milestone 3 completion record below.

Milestone 3 is **Vote-Off — second production event / event-framework reusability proof**, approved from the completed Milestone 2 baseline `c4cbdd3`. Its authoritative documents are `docs/MILESTONE_3_PLAN.md` and `docs/MILESTONE_3_BUILD_SPEC.md`; no source has been written.

Approved product decisions: abstention with no default or random target; zero votes means nobody is eliminated; exactly one 10-second runoff carrying the full tied set, all alive contestants voting, fresh ballots, no self-voting, and a clean end on a repeat tie; private voting with aggregate totals only at the reveal; production timings 3 / 15 / 2 / 5 / 10 plus a 5-second buffer for a derived `TimeoutSeconds` of **40**; large ties uncapped; definitive validation on **five real Studio clients** with `VoteOff.MinParticipants` never reduced. Exact player-facing copy is frozen in build spec §4 and was **owner-approved on 2026-09-24**.

Expected shape: additive `EventProtocol` work (a `"Vote"` action carrying `TargetUserId`, a `Runoff` kind, an aggregate tally on `Revealed`), additive config and copy, a new server event, a new client module, three bounded generic client extensions, production registration, and tests. `RoundManager`, `EventRegistry`, `EventNetService` and `PlayerStateService` are expected to receive **zero changes**; if implementation appears to require one, Codex stops and returns the finding.

Carried items: NEW-1 deferred (production `StageDelaySeconds` stays 0); **L-2 promoted and resolved** within the `EventUi` generalisation that Vote-Off concretely requires; L-3 and L-4 deferred; the two-splitters pacing limitation documented and unfixed. New constraint: **never run the Studio harness inside a real multi-client session**, because Studio test players use negative `UserId`s that collide with the harness's synthetic identity space — which matters more now that `TargetUserId` keys identity.

Milestone 2 build spec §2.1, §7.1, §7.3 and §8.10 carry in-place **superseded-from-Milestone-3** labels. Milestone 2 history and behaviour are unchanged.

Session changelog (Milestone 3 architecture freeze, 2026-09-24): created `docs/MILESTONE_3_PLAN.md` and `docs/MILESTONE_3_BUILD_SPEC.md`; labelled the four superseded Milestone 2 build-spec statements in place; recorded this planning entry. No `src/` file was changed, no protected core module was touched, no tests were run, and nothing was committed. Next step is owner approval of the Vote-Off copy in build spec §4, which is the only remaining gate before the Milestone 3 documents can be committed and implementation can begin.

Session changelog (documentation closeout, 2026-09-24): aligned `PROJECT_STATUS.md`, `docs/MILESTONE_2_PLAN.md`, and `docs/MILESTONE_2_BUILD_SPEC.md` with the approved completion verdict and validation evidence. No game files or Studio instances were changed; no new tests were run for this documentation-only batch. Known items are listed above. Next step is Milestone 3 planning.

## Third implementation milestone — complete (Vote-Off)

Pass 7 reconciliation (2026-09-26): this completion record supersedes the historical Milestone 3 planning status above. Vote-Off is the second production event and proves framework reuse without a protected-core change. Pass 6 evidence below is carried from the architect's execution brief; Pass 7 performed documentation and static verification only.

### As-built passes and files

| Pass | Commit | Delivered |
| --- | --- | --- |
| 1 | `b855b81` | Protocol / copy / config contracts |
| 2 | `e199a2d` | Generic client event framework and SplitOrSteal refit |
| 3 | `a21d57f` | VoteOff server event, unregistered at this pass |
| 4 | `d7ae1a1` (WIP checkpoint), then `62bcf29` | VoteOffClient / client UI |
| 5 | `4e1440f` | Production registration and multi-event registry scenarios |
| 6 | No commit | Real multi-client validation only |
| 7 | This closeout; awaiting Opus review | Documentation reconciliation |

As-built files from `git diff --stat c4cbdd3 HEAD -- src` (12 files, 2012 insertions, 129 deletions):

- **New:** `src/server/Events/VoteOff.luau`, `src/client/VoteOffClient.luau`.
- **Modified:** `src/client/EventClientRouter.luau`, `src/client/SplitOrStealClient.luau`, `src/client/Ui/EventUi.luau`, `src/client/init.client.luau`, `src/server/Debug/StudioTestHarness.luau`, `src/server/Events/SplitOrSteal.luau`, `src/server/init.server.luau`, `src/shared/Config/GameConfig.luau`, `src/shared/Copy/EventCopy.luau`, `src/shared/Net/EventProtocol.luau`.

### Milestone 3 completion evidence (build spec §12)

- **G1 — Static checks: PASS.** Pass 6 recorded clean checks on the unchanged `4e1440f` source tree. Pass 7 reran the brief's §6 checks on 2026-09-26: `stylua --check src` exit 0; `selene src` exit 0 with 0 errors / 0 warnings / 0 parse errors; pinned `luau-lsp` 1.70.0 analysis exit 0 with only the watcher-registration warning (file-watcher registration unavailable in standalone mode); `git diff --check` exit 0. See the Pass 7 verification record below.
- **G2 — Harness: PASS.** Pass 5: **117 passed / 0 failed**, measured runtime **667.2270632 seconds**, run on the Pass 5 working tree over `62bcf29` and committed without further change as `4e1440f`. Prior Pass 4: **113 passed / 0 failed** in **659.369 seconds**. The harness was not rerun in Pass 6 or Pass 7 because no source changed.
- **G3 — Production registration: PASS.** Pass 5 registered both Split or Steal and Vote-Off; its harness-disabled boot was clean below minimum, with `DebugEvent` excluded. Pass 6 S0/S1 confirmed no `DebugEvent` activity.
- **G4 — Single-client validation: PASS.** S0 **OBSERVED** one real player, server held at the six-player minimum, no event or `DebugEvent` activity, zero event GUIs, and no project errors or warnings. Router construction is **INFERRED** from the error-free enabled bootstrap. S8 single-client fixtures are **OBSERVED**, as detailed below.
- **G5 — Five-client validation: PASS.** S1–S5 **OBSERVED** private ballots, a real runoff, two-event alternation, eligibility divergence and disconnect resolution; see the session record below.
- **G6 — Adversarial validation: PASS.** S6 **OBSERVED** no forged input having any trusted effect. Live spectator cases retain the limitations below.
- **G7 — Production config: PASS.** Read `src/shared/Config/GameConfig.luau` at Pass 7: `Config.Match.MinimumPlayers = 6`, `Config.Match.StageDelaySeconds = 0`, `Config.Debug.EnableStudioHarness = false`, `Config.Debug.Scenario = "All"`, `Config.Events.VoteOff.MinParticipants = 5`. The file is unchanged from `HEAD`; no temporary validation flag remains, and Vote-Off's entry minimum was never reduced.
- **G8 — Protected core: PASS.** Ran `git diff c4cbdd3 HEAD -- src/server/RoundManager.luau src/server/Events/EventRegistry.luau src/server/Services/EventNetService.luau src/server/Services/PlayerStateService.luau`: **EMPTY**, exit 0. These four modules have zero changes across all Milestone 3 implementation and validation; Pass 7's working-tree `src/` diff is also empty.
- **G9 — Limitations: PASS.** Every unverified or inferred claim remains explicitly classified in the known limitations below, without upgrading it to live observation.

### Pass 6 real-client record

**Topology:** Studio Local Server + five clients, explicitly mapped per instance as Player1 → UserId -1, Player2 → -2, Player3 → -3, Player4 → -4, Player5 → -5. `MinimumPlayers = 5` was temporary for five-client sessions only, restored to 6 and never committed. The Studio harness was not run in those sessions; the negative-UserId constraint stands.

- **S0 — OBSERVED:** single-client boot with one real player held below the minimum of six; no event or `DebugEvent` activity; zero event GUIs; no project errors or warnings. Router construction remains **INFERRED** from the error-free enabled bootstrap. This evidence is carried from the original run, not rerun after the Pass 6 restart.
- **S1 — OBSERVED:** Split → Vote → Split → Vote at `1:1:1`, `1:2:2`, `1:3:3`, `1:4:4`; a real Split UI click; abstention produced zero votes and no elimination. Plurality at `1:8:8` produced P1=2, P2=1, P3=1 and eliminated only P1 (P3/P4 real UI clicks, P5/P2 console inputs). Self-vote and second vote had no effect. Respawn kept one coherent UI and the later vote counted. At four alive, Split repeated and Vote-Off never appeared. Split/Split, Steal/Steal (`1:12:12`) and Split/Steal (`1:13:13`) were exercised; non-selected `Choose` was rejected. P5 won; reset led to match 2 `Started` on all clients (`2:1:14`).
- **S1 discarded first run:** a mistimed but valid client click meant for Split landed on the next round's Vote-Off ballot, casting Player1's vote for Player2. Player2 was eliminated. The server correctly attributed the vote to the clicking client; this was not a server defect. The run was discarded and S1 was rerun cleanly from a fresh session. All S1 evidence in this record comes from the rerun.
- **S2 — OBSERVED:** `1:4:4` initial 2–2 tie produced exactly one runoff for P1/P2, with fresh ballots; runoff self-vote was rejected. The 4–1 runoff eliminated only P1, resolved about 5.91 seconds before the runoff deadline, and continued.
- **S3 — OBSERVED:** S3 A repeat tie at `1:5:5` (2–2), and zero-vote runoff at `1:7:7` (0–0), each ended without elimination or a second runoff and continued.
- **S4 — OBSERVED:** `1:6:6` departed voter plus departed target; `AbsentUserIds = [-2,-4]`; P1=2; only P1 eliminated. The event completed below five connected.
- **S5 — OBSERVED:** `1:3:3` departed leader; a vote targeting departed P1 was rejected; `AbsentUserIds = [-1]`; recomputed P2=1; only P2 eliminated.
- **S6 — OBSERVED:** `1:14:14` malformed/non-table payloads, missing `InstanceId`, string/1.5/NaN/inf targets, `Action = "Bogus"`, stale completed instance, unrelated instance, forged target `999999999`, self-vote, Announce/Suspense/Reveal-window inputs, `Choose` against Vote-Off and a 12-input burst changed no locks or results. A post-cooldown vote was accepted; extra forged fields were ignored; duplicate ballot was rejected. Legitimate tally P1=2, P2=1, P3=1 eliminated only P1. `Vote` against Split at `1:13:13` produced no lock; the later valid `Choose` succeeded.
- **S7 — NOT OBSERVED:** optional six-client session. Six joined, but Studio client-identity queries became unresponsive; no inputs were sent, and the session was cleaned up.
- **S8 — OBSERVED:** fixture names `MidnightButterscotch` and 20×`W` fit at 639×479: headline `TextFits = true`, `TextBounds.Y = 32 ≤ 40`, first tally row at 212.11 below the headline band at 208.11, and five rows fit. Stale `Revealed` after `Ended` did not revive UI; the watchdog removed ballot controls after deadline + grace. The iPhone 16 Pro Max emulator measured 831×360, meeting the supported height of ≥360, with 24 rows at 52 px, contained scrolling and a readable final candidate. Emulator-generated touch sent `Action = "Vote", TargetUserId = 820024` (synthetic fixture target).
- **Agreement/privacy — OBSERVED:** identical candidate identities, aggregate results and absolute deadlines across clients. `Locked` carried only anonymous progress; no pre-reveal voter/target pairing or partial tally. Controlled sequence: `Started → Locked → Suspense → Revealed → Ended`; runoff added exactly one `Runoff` and a fresh lock sequence.
- **Output — OBSERVED:** no Dead Air project errors or warnings in validated runs. S4/S5 had expected Roblox kick messages. Roblox CorePackages startup timeouts on the first S8 desktop start were Roblox startup noise, not project errors; the fresh mobile run had zero.
- **Restoration — OBSERVED:** config restored, listeners disconnected, no validation objects or place saves, Device Emulator off, one `Dead Air.rbxl` Edit instance, Studio 9 untouched. This is the Pass 6 restoration record; Pass 7 did no Studio work.

### Known limitations — Pass 6 evidence boundaries

- **INFERRED:** exact internal reveal-before-elimination ordering, supported by harness `VoteOffRevealOrdering`. Live: `Revealed` preceded `Ended`, and the applied eliminations matched.
- **NOT OBSERVED live / INFERRED:** disconnect during Runoff and Suspense, supported by `VoteOffDisconnectDuringRunoff` and `VoteOffDisconnectDuringSuspense`.
- **NOT OBSERVED live / INFERRED:** Vote-Off spectator submission and spectator-as-target, supported by `VoteOffObserverSubmission` and `VoteOffIneligibleTarget`. Observer UI was seen in the S8 fixture and as a Split-or-Steal observer.
- **NOT OBSERVED:** physical-phone testing; emulator only. The final-candidate tap was emulator touch driven by the tool; the owner's own tap exercised the same path on Contestant1. Real-device testing belongs to the separate real-phone validation workstream.
- **NOT OBSERVED:** zero event UI continuously between every round; checked only at match end and fixture teardown. At most one event UI per client and non-duplicated lock sequences were **OBSERVED**. Connection lifecycle is **OBSERVED through behavioural evidence**; internal connection counts were not enumerated.
- S0 was carried forward from its original run, not rerun after the Pass 6 restart.
- Match-2 history reset was not proven by the live sequence: match 2 began with Vote-Off after match 1 ended on Split, which is valid with or without a reset. Automated support: `ProductionFallbackAndNewMatch`, `FullLoop`.
- Some captures began mid-round; claims rely only on fully captured rounds.
- **UX observation, not a defect:** a click can land on a Vote-Off ballot that has just replaced the Split UI, as in the discarded S1 run. An input arm-delay on `Started` is a candidate for future polish, not approved work.
- **UX observation, not a defect:** at 831×360, the ballot option area is 288×109, about two rows visible. It meets the frozen ≥44 px and containment rules. Candidate for future polish.
- S1-C receipt spread was 0.761 seconds versus ≤0.091 seconds elsewhere: delivery timing, not deadline disagreement.

### Carried items after Milestone 3

- **NEW-1 — DEFERRED:** production `StageDelaySeconds` remains 0; Vote-Off declares no presentation hold. Revisit accounting if production stage delay changes.
- **L-2 — resolved in Milestone 3:** `EventUi` accepts caller-supplied copy and generic option/reveal rows.
- **L-3 and L-4 — DEFERRED:** the theoretical `PlayerGui` boot race and Split-or-Steal forfeit rendering item remain outside this milestone.
- **Two-splitters final-two stall — documented, unfixed:** Milestone 3 narrows the pacing limitation above five alive; the final-two stall remains. No new pacing mechanic is approved.
- **Studio negative-UserId constraint:** never run the Studio harness inside a real multi-client session because the test identities collide with the harness's synthetic identity space.

### Pass 7 verification and session changelog (2026-09-26)

Baseline: branch `master`; `HEAD = origin/master = 4e1440ff6b1327a922748237994b5e248a4082f5`; tracked and staged diffs initially empty. The reconciled brief permits the untracked `.claude/settings.local.json` and the inaccessible-global-ignore warning. All Claude/local files remain untouched and outside this checkpoint.

Brief §6 checks: `git diff --name-only` names only `PROJECT_STATUS.md`, `AGENTS.md`, `docs/MILESTONE_3_PLAN.md` and `docs/MILESTONE_3_BUILD_SPEC.md`; `git diff --name-only -- src` is empty; protected-core comparison is empty (G8). Config was read directly (G7). StyLua passed, Selene reported 0/0/0, pinned Luau analysis exited 0 with only the watcher-registration warning, and `git diff --check` passed. Initial sandbox attempts could not access the tool home directory or download the pinned definitions; the required commands were retried outside the sandbox and passed. Build-spec §4 is byte-identical to `HEAD`; frozen §1–§10 and the §9 pass table are unchanged. Text checks preserve historical status labels, elimination terminology and synthetic test identities only. Untracked inventory and file hashes were checked against the starting snapshot; the staged diff remains empty.

Changed only these four documents: this status file records the as-built passes, nine completion gates, S0–S8 evidence and limitations; the build spec adds topology/matrix and closeout records; the plan records completion and points to the gates; `AGENTS.md` records completed Milestone 3 and the established Vote-Off rules. No source or Studio changes. Harness not rerun because source is unchanged; Pass 5's 117/0 at 667.2270632 seconds stands. Known limitations remain listed above. No staging, commit or push. Next step: Opus reviews this documentation diff, then Ian makes the checkpoint in GitHub Desktop after approval (suggested summary: `Milestone 3: close Vote-Off documentation`).

## Next recommended action — Milestone 4 planning handoff

After Opus review and Ian's Milestone 3 checkpoint, plan Milestone 4 from that checkpoint. Ian chooses the next event and scope; this closeout does not choose or authorize either. Carry the explicit limitations and deferred items into that planning handoff.
