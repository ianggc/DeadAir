# Dead Air — Agent Rules (AGENTS.md)

Read this file in full at the start of every session. It is the single source of truth for how to work on this project. CLAUDE.md only points here.

## Project

**Dead Air** — round-based elimination game on Roblox, framed as a twisted TV game show. Studio: Kipp. Developer: Ian (beginner in Roblox dev and Luau; explain briefly as you go).
Project folder: `C:\Dev\DeadAir` (Rojo project, Git, private GitHub repo).
Full design lives in the Master Game Planning Doc (a Claude Doc). If you need design details not in this file, ask Ian to paste the relevant section. Do not guess.

Labels used in the design: **Established** = Ian decided. **Proposed** = a suggestion, not approved. **Undecided** = stop and ask.

## Operating rules (non-negotiable)

1. Default is read-only. Change nothing until Ian says "approved."
2. Plan before building: inspect, explain the plan in plain English, wait for approval.
3. Stay in scope. No refactors, renames, or "improvements" Ian didn't ask for.
4. Flag conflicts with this file instead of silently resolving them.
5. Test what you build. Report results honestly, including errors and untested cases.
6. Explain briefly. Ian is learning.
7. Server-authoritative always: eliminations, votes, Airtime, XP, purchases, revives, and saves are never trusted from the client.
8. Check official Roblox docs (create.roblox.com/docs) when unsure of an API. Don't guess.
9. End every session with a short changelog: what changed, which files/instances, known issues, next step.
10. Be token-efficient: read only the files you need, don't dump whole Studio trees, keep replies short.

## Rojo workflow (important)

- **Scripts live in files. The world lives in Studio.**
- Edit scripts only as files under `src/`. Rojo syncs them into Studio. Never create or edit scripts through Studio MCP; Rojo will overwrite those changes.
- Use Studio MCP for: building/editing parts, models, lighting, UI layout if built in Studio, playtesting, and reading console output.
- Folder mapping (confirm in `default.project.json`): `src/server` → ServerScriptService, `src/client` → StarterPlayerScripts, `src/shared` → ReplicatedStorage.
- Ian runs `rojo serve` from the VS Code terminal and connects in Studio. If changes aren't appearing, tell him to check the connection before debugging code.

## Git

- Remind Ian to commit in GitHub Desktop after every approved, tested batch, with a one-line summary.
- Before any risky or large change, tell Ian to commit first so there's a rollback point.
- Never commit, push, or rewrite Git history yourself unless Ian asks.

## Code conventions

- Luau, one responsibility per ModuleScript, clear names, short comments explaining *why*.
- Config values (timers, payouts, player counts) in one shared Config module, never hard-coded in logic.
- Once StyLua and Selene are installed: run `stylua` and `selene` on changed files before saying a task is done, and fix what they report.

## Architecture (Established)

- **Round manager** is the foundation: lobby → countdown → rounds → finale → rewards → back to lobby.
- **Modular events:** each event is a self-contained module with the same interface (start / run / eliminate / cleanup). Adding an event must not require editing other events.
- Random event each round (Proposed: no back-to-back repeats).

## Game decisions (Established)

- Twisted TV game show: bright glossy studio, creepy underneath. Cartoony eliminations, never gory.
- 16–24 players per round; minimum 6 to start, then 30-second countdown. Match length 10–15 min.
- Host: **Marty Sterling**, smooth laid-back veteran host who is secretly unhinged; the mask slips at the worst moments. Recorded voice lines + subtitles, on LED screens during rounds, walks on stage for the finale. Original character; never copy an existing character's look.
- Launch events: Split or Steal, Vote-Off, Mystery Doors, Hot Mic, Marty Says, Red Light Green Light.
- Comeback: "Marty's Mercy," random revives every few rounds, count scales with server size.
- Currency: **Airtime**, paid per round survived + winner bonus (Proposed amounts: 10/round, 100 winner, 10 for joining). Rewards are Airtime + XP only.
- Levels max 25 at launch; milestones unlock cosmetics, titles/nameplates, power-ups, Airtime bonuses.
- Power-ups: small edge / defensive only. Purchases can help, never guarantee a win.
- Paid revive: update 1, 250 Robux, once per round, blocked in final rounds.
- Mobile and PC equal priority. Keep HUD clear of thumbstick and jump zones; touch buttons large enough to tap.
- Simple waiting-room lobby. No separate tutorial; host explains each event in one sentence.
- MVP target: late December 2026.

## Guardrails

- Not in MVP unless Ian approves: trading, crates/gacha, multiple currencies, offline earnings, streaks, paid purchases of any kind.
- Monetization (game passes = ownership checks; developer products = idempotent `ProcessReceipt`) waits for its own approval gate.
- Saves (planned: ProfileStore) wait for their own approval gate. Never claim progress is saved when it isn't.
- Undecided items stay undecided until Ian resolves them.
