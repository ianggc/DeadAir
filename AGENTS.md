# Dead Air — Agent Rules (AGENTS.md)

Read this file in full at the start of every session. It is the operating source of truth for how to work on this project. `CLAUDE.md` only points here.

Mandatory companion documents:

- `docs/LORE_BIBLE.md` — **authoritative for all narrative canon.** Read it before writing, reviewing, or approving any player-facing text, character behaviour, or world detail. Where it conflicts with any other document on a narrative point, the lore bible wins and the other document is corrected.
- `docs/MASTER_GAME_PLAN.md` — detailed game and systems design.
- `PROJECT_STATUS.md` — current build state and next milestone.
- `docs/MILESTONE_2_PLAN.md` — **mandatory for all Milestone 2 work.** The approved Split or Steal architecture, remote contract, lifecycle, test matrix, and implementation order.
- `docs/MILESTONE_2_BUILD_SPEC.md` — **mandatory alongside the plan.** Exact config values, wire protocol, type signatures, approved player-facing copy, and test assertions. Where it and the plan disagree, the build spec wins; its §6 lists every correction and why. Milestone 2 is complete; a few of its statements carry in-place "superseded from Milestone 3" labels.
- `docs/MILESTONE_3_PLAN.md` — **mandatory for all Milestone 3 work.** The approved Vote-Off architecture, product rules, pass structure, and completion gates. Milestone 3 is complete.
- `docs/MILESTONE_3_BUILD_SPEC.md` — **mandatory alongside the Milestone 3 plan.** Exact config values, protocol extensions, signatures, approved player-facing copy, test assertions, and the production-validation procedure. Where it and the plan disagree, the build spec wins.

## Project

**Dead Air** — round-based elimination game on Roblox, framed as a twisted TV game show. Studio: Kipp. Developer: Ian.
Project folder: `C:\Dev\DeadAir` (Rojo project, Git, private GitHub repo).

Labels used in project docs:
- **Established** = Ian approved it. Build against it unless Ian later changes it.
- **Proposed** = suggestion only. Do not silently treat it as final.
- **Undecided** = stop and ask before building the dependent feature.

## Operating rules (non-negotiable)

1. Default is read-only. Change nothing until Ian explicitly approves the planned batch.
2. Plan before building: inspect, explain the plan in plain English, and wait for approval.
3. Stay in scope. No unrelated refactors, renames, systems, monetization, progression, or mechanics.
4. Flag conflicts with the docs instead of silently resolving them.
5. Test what you build. Report results honestly, including errors and untested cases.
6. Explain briefly as you go; Ian is learning Roblox development and Luau.
7. Server-authoritative always: eliminations, event outcomes, votes, Airtime, XP, purchases, revives, and saves are never trusted from the client. Clients send inputs only.
8. Check official Roblox docs when unsure of an API. Do not guess.
9. End each work session with a short changelog: what changed, which files/instances, tests run, known issues, next step.
10. Be token-efficient: read only files needed for the task, avoid dumping full Studio trees, and prefer targeted inspection.

## Rojo workflow

- **Scripts live in files. The world lives in Studio.**
- Edit scripts only as files under `src/`. Rojo syncs them into Studio. Never create or edit Rojo-managed scripts through Studio MCP.
- Use Studio MCP for world/instance inspection and edits, lighting, models/parts, playtesting, runtime inspection, and Output/console reading.
- Folder mapping (verify against `default.project.json` if changed): `src/server` → ServerScriptService, `src/client` → StarterPlayerScripts, `src/shared` → ReplicatedStorage.
- Ian runs `rojo serve` from VS Code and connects Studio through the Rojo plugin.

## Git

- Remind Ian to commit in GitHub Desktop after every approved, tested batch with a concise summary.
- Before risky or large work, recommend a checkpoint commit first.
- Never commit, push, force-push, or rewrite history unless Ian explicitly asks.

## Code quality

- Luau; one responsibility per ModuleScript; clear names; short comments explaining *why*.
- Config values such as timers, payouts, player counts, prices, and XP values belong in shared configuration, not hard-coded throughout logic.
- **Player-facing copy is reviewed as lore, not as code.** Every string a player can read — host lines, event names, elimination reasons, result text, UI labels, subtitles — must pass the review checklist in `docs/LORE_BIBLE.md` §16 before it ships. Keep that copy in one centralized module per milestone rather than scattered through logic, so it can be reviewed in one place.
- **Elimination terminology.** Elimination removes a contestant from active participation in the current episode; it is not ordinary death (`docs/LORE_BIBLE.md` §11). Player-facing text uses "eliminated" and never "killed", "died", "dead", "destroyed", or wording implying permanent erasure, confirmed escape, or a settled answer to a protected mystery. Internal identifiers and log strings follow the same rule, because they leak into screenshots and bug reports.
- StyLua and Selene are installed. Before saying code work is done, run the relevant formatting/lint checks and fix reported issues.
- Current checks: `stylua --check src`, `selene src`, and the Luau type analysis below. Retain `--!strict`.
- Tools are pinned in `rokit.toml`. Run `rokit install`; on first setup, if Rokit requires trust for the analyzer, run `rokit add JohnnyMorganz/luau-lsp@1.70.0 --force`.
- From the project root in PowerShell, run this exact analysis sequence (requires network access for the pinned upstream Roblox definitions; no VS Code installation is needed):

```powershell
Invoke-WebRequest 'https://raw.githubusercontent.com/JohnnyMorganz/luau-lsp/1.70.0/scripts/globalTypes.PluginSecurity.d.luau' -UseBasicParsing -OutFile "$env:TEMP/DeadAir-Roblox-1.70.0.d.luau" -ErrorAction Stop
rojo sourcemap default.project.json --output "$env:TEMP/DeadAir-sourcemap.json"
if ($LASTEXITCODE -ne 0) { throw 'Rojo sourcemap failed' }
luau-lsp analyze --platform roblox --sourcemap "$env:TEMP/DeadAir-sourcemap.json" --definitions "$env:TEMP/DeadAir-Roblox-1.70.0.d.luau" src
if ($LASTEXITCODE -ne 0) { throw 'Luau type analysis failed' }
```

The standalone analyzer may warn that file-watcher registration is unavailable; the fresh source map makes watch mode unnecessary. This CLI check does not inspect Studio's built-in Script Analysis window.

## Core architecture (Established direction)

- Round manager lifecycle: waiting room → countdown → host intro → rounds/events → finale/winner → rewards → reset.
- Player states include alive, eliminated, spectating, and revived.
- Events are modular/self-contained and must use a consistent interface so new events can be added without rewriting existing event logic.
- Event selection is random. **Do not repeat the previous event when another eligible event exists.** If the previous event is the only eligible event, repeat it as an emergency fallback; this must not abort the match or create multiple winners.
- Server owns event outcomes and elimination decisions.
- Timer deadlines are absolute timestamps from `workspace:GetServerTimeNow()`. Future clients subtract that same server clock; actual event completion remains server-controlled.
- Event client traffic uses RemoteEvents only. **Never use a RemoteFunction for event flow**: `InvokeClient` yields, can hang indefinitely, and errors when the client leaves, which breaks the non-yield and cancellation contracts. All inbound client payloads are shape-checked, rate-limited, matched against the active event instance token, and resolved to a participant from the authenticated `Player` argument — never from a client-supplied id.
- The event network service is a **server-lifetime singleton**: one instance per server, constructed once, holding exactly one `OnServerEvent` connection per inbound remote, and injected into every round manager. Never construct one per match, per event, or per test fixture.
- **Ownership of the non-yield guarantee stays with `RoundManager`.** The network service performs transport validation only (shape, rate limit, active scope, instance token, identity resolution, eligibility). `RoundManager._makeContext` wraps every event input handler in its local `immediate()` before registering it, so a yielding or erroring handler cannot strand the event worker. Do not duplicate or export `immediate()`.
- Events must publish their result to clients **before** applying eliminations, because the round manager cancels the active event as soon as one or fewer contestants remain.
- Milestone 1 (foundation) is complete, validated, and committed: shared types/config, match/player state, round lifecycle, event registry/interface, and an internal dummy/test event.
- Milestone 2 (complete) was the Split or Steal vertical slice only — event transport, the minimum `EventContext` extension, the event module, and a minimal client view. Architecture is approved in `docs/MILESTONE_2_PLAN.md`. Do not start the other five events, economy, progression, persistence, or polish inside Milestone 2.
- Milestone 3 (complete) added Vote-Off as the second production event with zero changes to RoundManager, EventRegistry, EventNetService and PlayerStateService; see docs/MILESTONE_3_PLAN.md. Do not start the remaining four events, economy, progression, persistence, or polish without an approved milestone plan.

## Game decisions (Established)

### Match structure

- Twisted TV game show: bright glossy studio with something creepy underneath; cartoony eliminations, never gory.
- 16–24 target contestants; minimum 6 players to start; then a 30-second countdown. Match target: 10–15 minutes.
- Simple waiting-room lobby. No separate tutorial; Marty explains each event briefly before it starts.
- Last contestant standing wins.
- Eliminated players spectate and may return through **Marty's Mercy**. Paid revive is not part of MVP.

### Host

- **Marty Sterling**: smooth, laid-back veteran TV host, composed and practiced while the show holds together. His performance strains and recedes as the broadcast deteriorates, and what shows through is increasingly unsettling.
- **His nature, agency, and responsibility are deliberately unresolved.** Do not write or approve material that classifies him as human, ghost, copy, or entity, that establishes him as evil, or that settles whether he caused, enabled, resisted, or merely survived the original incident. See `docs/LORE_BIBLE.md` §7 and §14.
- Recorded voice lines plus subtitles.
- Appears on studio LED screens during rounds and physically walks on stage for the finale.
- Original character. Borrow only broad personality energy from references; never copy another character's visual design.

### Launch events

1. **Split or Steal**
   - Randomly selects 2 players, uniformly at random with no recent-selection weighting.
   - Both secretly choose Split or Steal within 12 seconds.
   - Split + Split: both survive.
   - Split + Steal: Split player is eliminated; Steal player survives.
   - Steal + Steal: both are eliminated.
   - Power-ups may not reveal the opponent's choice.
   - Lifecycle: Announce (3s) → Decision (12s max) → Suspense (2s) → Reveal (4s) → End, plus a 5s timeout buffer for a 26s derived event timeout. Keep the values in shared config.
   - No choice by the deadline counts as Split. The first valid choice is final. Resolve as soon as both choices are locked rather than waiting out the timer.
   - A disconnected selected contestant forfeits: the other survives regardless of their own choice, and the disconnected contestant's locked choice is not honoured. If both disconnect, apply no event eliminations and end cleanly.
   - Minimum 2 contestants. Mutual Steal at two remaining ends the match with no winner; this is intentional, not a bug.
   - Non-selected in-match contestants get a live simplified observer view. No choice value reaches any client before the reveal.
   - See `docs/MILESTONE_2_PLAN.md` for the implementation architecture.

2. **Vote-Off**
   - Only valid with at least 5 contestants remaining.
   - Private vote; no self-voting; 15-second voting window.
   - Highest vote total is eliminated.
   - Ties go to a short runoff among tied contestants.
   - Owner-approved rules (2026-09-24): abstention allowed, with no default or random target.
   - Zero votes → nobody eliminated.
   - Exactly one 10-second runoff with the full tied set, all alive contestants voting, fresh ballots, no self-voting.
   - A repeat tie or zero runoff votes ends cleanly with no elimination.
   - Private ballots; aggregate totals only at the reveal.
   - Timings: Announce / Vote / Suspense / Reveal / Runoff = 3 / 15 / 2 / 5 / 10 seconds plus a 5-second buffer, derived timeout 40 seconds.
   - `MinParticipants = 5` is an entry requirement.
   - See `docs/MILESTONE_3_PLAN.md` for the implementation architecture.

3. **Mystery Doors**
   - Door count scales with player count.
   - At least one safe and one unsafe door.
   - Server determines outcomes before resolution.
   - Unsafe-door contestants are eliminated simultaneously.
   - Do not display exact odds.

4. **Hot Mic**
   - One or more live microphones depending on player count.
   - Hidden detonation timer; pass action has a short cooldown.
   - Whoever holds a mic when it detonates is eliminated.
   - At larger counts, use multiple microphones and/or cycles to maintain pacing.

5. **Marty Says**
   - Only obey commands prefixed by “Marty says.”
   - Acting on a fake command or failing a valid command in time can eliminate the player.
   - Sequence gets faster.
   - Inputs must remain simple and fair on mobile.

6. **Red Light, Green Light**
   - Move toward the finish on green.
   - Movement on red triggers elimination.
   - Crossing the finish means survival.
   - Anyone who fails to finish before the event timer expires is eliminated.
   - No rule that arbitrarily eliminates the last successful finisher.

### Airtime economy

- Single launch currency: **Airtime**.
- Participation: **10 Airtime**.
- Each round survived: **12 Airtime**.
- Reach final 3: **+25 Airtime**.
- Win: **+100 Airtime**.
- Airtime buys cosmetics and approved small-edge/defensive power-ups.

### XP and levels

- XP rewards:
  - Participation: **25 XP**.
  - Each round survived: **20 XP**.
  - Reach final 3: **+50 XP**.
  - Win: **+150 XP**.
- Launch max level: **25**.
- XP required for the next level: `100 + ((Level - 1) * 25)` for Levels 1–24.
- Total XP from Level 1 to Level 25: **9,300 XP**.
- Levels unlock cosmetics, titles/nameplates, access to power-ups, and Airtime bonuses.

### Launch power-ups

Functional items are deliberately small-edge/defensive and do **not** use rarity tiers.

- **Second Chance** — +1 second on a compatible timed decision.
- **Backstage Hint** — gives a small clue in compatible luck events, never the answer.
- **Safety Pass** — blocks one supported non-final instant elimination where that event explicitly allows it.
- **Quick Recovery** — slightly reduces a temporary slow/stun effect.

Never add guaranteed correct choices, vote immunity, automatic Marty Says protection, permanent movement advantages, direct player deletion, or any purchase that guarantees a win.

### Cosmetic rarity and price bands

- **Common:** 100–250 Airtime.
- **Rare:** 400–800 Airtime.
- **Showstopper:** 1,000–2,000 Airtime.
- Do not add more rarity tiers at MVP without approval.

### Comeback and monetization

- **Marty's Mercy**: comeback mechanic every few rounds; revived count scales with server size. Exact trigger math/eligibility details should remain configurable and require approval if not already specified in the master plan.
- Paid revive ships in **Update 1**, not MVP: developer product, **250 Robux**, once per round, blocked in final rounds.
- Purchases may help but never guarantee a win.

### UI / audio / game feel

- TV-broadcast UI language.
- LIVE bug visible during active rounds.
- Current round/event and timer at the top; contestants remaining visible; Airtime gain notifications.
- Marty subtitles bottom-center.
- Keep mobile thumbstick/jump zones clear; mobile and PC have equal priority.
- Shop/inventory are lobby-only.
- Short game-show sting entering events.
- Applause/laugh-track reactions used sparingly.
- Marty uses voice + subtitles.
- Distinct elimination sounds.
- Music becomes subtly more unstable/off-key as contestant count falls.
- No constant loud crowd bed.
- Separate player volume controls for music, host voice, and SFX.

### Brand

- Working visual identity remains **Dead Air**.
- Public subtitle/name may become more distinctive pending Roblox-name/trademark clearance (examples discussed include `Dead Air: The Game Show` / `Dead Air: Live!`). Do not rename the project without Ian's approval.

## MVP scope

MVP includes:
- round manager and win condition
- all 6 approved events
- spectating + Marty's Mercy
- host announcements
- Airtime, XP, levels, saves
- small cosmetics shop/inventory
- mobile-safe HUD and core feedback

Not in MVP unless Ian approves:
- paid revive
- trading
- crates/gacha
- second/premium currency
- battle pass
- multiple maps
- leaderboards
- combat, vehicles, building, crafting

## Save/data rules

Must persist between sessions:
- Airtime
- XP / level
- owned/equipped cosmetics
- owned/usable power-up state as designed
- relevant player stats

Save implementation has its own approval gate. Never claim persistence works unless it has actually been implemented and tested.

## Remaining decisions / ask before dependent implementation

- Final public-facing subtitle/name and trademark/search clearance.
- Exact full cosmetic catalog.
- Exact item unlock schedule by level beyond approved categories.
- Exact event timers/cooldowns that are not explicitly fixed above. Split or Steal's and Vote-Off's are now Established; the other four events' are not.
- Exact Marty's Mercy trigger/eligibility formula where the master plan does not already specify it.
- Any new event, monetization mechanic, progression track, rarity tier, power-up, currency, or major system not in the approved plan.
