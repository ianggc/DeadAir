# Dead Air — Project Status

Last updated: 2026-09-21

This file is the fast session-context document. Read `AGENTS.md` for operating rules and `docs/MASTER_GAME_PLAN.md` for detailed design.

## Current phase

**Pre-production / technical foundation.**

Tooling and project workflow are set up. Real gameplay implementation has not begun yet.

## Tooling status

- Rojo 7.7.0 installed and connected to Roblox Studio.
- Git/GitHub repo active.
- VS Code project root: `C:\Dev\DeadAir`.
- StyLua 2.5.2 installed.
- Selene 0.31.0 installed.
- `selene src` currently passes with 0 errors / warnings / parse errors.
- `stylua --check src` currently passes.
- `AGENTS.md` and `CLAUDE.md` are active agent instructions.
- Codex CLI is installed; Studio MCP is believed connected.
- Claude ↔ Codex MCP bridge is not confirmed working yet; Claude usage limits interrupted troubleshooting. Do not depend on that bridge for development.

## Approved game foundation

- Name/working brand: **Dead Air**.
- Genre: round-based elimination / party survival TV game show.
- Target contestant count: 16–24; minimum 6 to start.
- Lobby countdown: 30 seconds.
- Target match length: 10–15 minutes.
- Host: **Marty Sterling**.
- Launch events: Split or Steal, Vote-Off, Mystery Doors, Hot Mic, Marty Says, Red Light Green Light.
- Same event cannot run twice consecutively.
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

Planned milestone:
1. Shared config/types.
2. Match state machine.
3. Player state service.
4. Round lifecycle / round manager skeleton.
5. Event registry + consistent base event interface.
6. Internal dummy/test event to validate lifecycle.
7. Studio playtest of the full lobby → event → elimination/test state → reset loop.
8. Run StyLua and Selene.
9. Ian reviews and approves before real event implementation.

## Still unresolved / approval gates

- Final public-facing subtitle/name and trademark/search clearance.
- Exact cosmetic catalog.
- Exact per-level unlock schedule beyond approved categories.
- Exact timers/cooldowns not already established.
- Exact Marty's Mercy trigger/eligibility math where not explicitly defined.
- Save-system implementation details.
- Any new event, power-up, rarity, currency, monetization mechanic, progression track, or major system.

## Next recommended action

Prepare a technical implementation roadmap for the first foundation milestone, then have Ian approve it before any code changes.
