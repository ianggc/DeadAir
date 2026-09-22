# Dead Air — Master Game Planning Document

Last updated: 2026-09-21

## Status labels

- **Established** — Ian approved it.
- **Proposed** — suggestion only; not approved.
- **Undecided** — stop and ask before building the dependent system.

## Narrative authority

`docs/LORE_BIBLE.md` is authoritative for all narrative canon: the Signal, Studio 9's identity and nature, Marty, contestants, the audience, elimination and reset fiction, deterioration, and the protected BLACK BOX mysteries. It uses its own labels — **Established Canon**, **Working Direction**, **BLACK BOX**, and **TBD** — which are separate from the design labels above.

Where this document and the lore bible conflict on a narrative point, the lore bible wins and this document is corrected. This document remains authoritative for gameplay systems, economy, scope, and implementation order.

---

# 00. Introduction

**Game name — Established:** Dead Air.

**Public subtitle/name — Undecided:** keep `Dead Air` as the working visual identity. A more distinctive public-facing subtitle may be used after Roblox-name/trademark clearance.

**Description — Established:** Dead Air is a twisted TV game show where 16–24 contestants compete live on air. A charming, unnervingly composed host throws randomly chosen events at them each round: social betrayals, luck gambles, and reflex tests. Losers are eliminated in cartoony, over-the-top ways. Eliminated players spectate and may fight their way back through comeback mechanics. The last contestant standing wins the episode, earning Airtime and XP that feed cosmetics, power-ups, and levels.

**Game type — Established:** Round-based elimination / party survival (Lobby + Matches).

**Main player fantasy — Established:** Survive a rigged, deadly TV show by outsmarting, outlasting, and sometimes betraying the other contestants.

**Target audience — Established:** Roblox players who enjoy social, chaotic party games; mobile and PC receive equal priority.

**Main selling point — Established:** High-tension elimination gameplay presented as a bright, darkly funny TV production with social events at its core.

**Launch target — Established:** MVP around late December 2026, with a first-month goal of 50 CCU.

---

# 01. References

Reference games:
- Death Order: Simon Says
- Death in the Box
- Death Penalty

Use references for broad genre lessons only: event variety, host-driven presentation, social pressure, and update cadence. Do not copy prison settings, specific characters, exact event designs, or competitor branding.

---

# 02. Core Gameplay Loop

**Established flow:**

Waiting room → host intro → random event → elimination/survival → spectate/comeback chance → repeat rounds → final contestant → winner/rewards → return to waiting room.

**Match structure — Established:**
- Target contestants: 16–24.
- Minimum to start: 6.
- Countdown once minimum is reached: 30 seconds.
- Target match length: 10–15 minutes.
- Event selection: random.
- Do not repeat the previous event when another eligible event exists. If the previous event is the only currently eligible event, it may repeat as an emergency fallback rather than aborting the match or declaring multiple survivors winners.
- Last contestant standing wins.

**Eliminated players — Established:** spectate and may return through Marty's Mercy.

**Paid revive — Established:** not MVP. Update 1 at 250 Robux, once per round, blocked in final rounds.

---

# 03. Visual Direction

**Established:** bright, glossy TV studio with something creepy underneath.

Surface language:
- saturated show lights
- shiny stage floors
- applause signage
- LED displays
- clean broadcast graphics

Underlying unease:
- flickers/glitches
- subtly wrong timing
- Marty holding expressions too long
- increasingly unstable presentation as the episode progresses

**Eliminations — Established:** cartoony, exaggerated, never gory. Examples include trapdoors, slime, zaps, launches, and feedback blasts.

## Palette / visual system — Established direction

- Studio Cream
- Dead Air Ink
- Showbiz Red
- Marquee Gold
- Phosphor Green reserved primarily for warning/glitch moments

## Host — Established

**Marty Sterling** — veteran TV host. Smooth, relaxed, and seemingly bored by everything while the show holds together. As the broadcast deteriorates his practiced performance strains, abbreviates, and recedes, and what shows through is increasingly unsettling.

- Recorded voice lines + subtitles.
- Appears on large studio screens during rounds.
- Walks on stage physically for the finale.
- Original visual design; do not copy existing characters.

**Protected ambiguity — see `docs/LORE_BIBLE.md` §7 and §14.** Marty's nature, agency, and responsibility are deliberately unresolved. Do not classify him as human, ghost, copy, or entity; do not establish him as evil; do not settle whether he caused, enabled, resisted, or merely survived the original incident. His observable behaviour may become steadily more unrestrained as the presentation fails, but the cause of that change stays unexplained. His established traits are abnormal persistence, uncertain agency, and a deep fear of the broadcast truly ending.

---

# 04. AI Purpose and Workflow

**Established workflow:**
- AI plans before building.
- Default is read-only until Ian approves a batch.
- Scripts are edited in the filesystem under Rojo, not directly through Studio MCP.
- Studio MCP is used for world/instance work, runtime inspection, playtesting, and Output.
- Server authority is mandatory for event outcomes, eliminations, votes, Airtime, XP, purchases, revives, and saves.
- Agents may not invent new events, monetization, progression, currencies, rarities, or major systems without approval.

See `AGENTS.md` for the operational rules.

---

# 05. First Player Experience

**Established:**
1. Spawn in the waiting room with a countdown and a short Marty welcome line.
2. No separate tutorial. Marty explains each event briefly before it starts.
3. First completed episode ends with rewards showing Airtime, XP, and progression/unlock information.

---

# 06. World, Content, and Player Interaction

**World type — Established:** Lobby + Matches.

**World structure — Established direction:** one main studio stage that reconfigures for each event rather than six separate full maps.

**Starting area — Established:** simple backstage waiting/holding room.

**Narrative identity of the studio:** the setting is **Studio 9**, and `docs/LORE_BIBLE.md` §5 is authoritative for what Studio 9 is, what it must not be labelled, and how its presentation deteriorates. This document continues to own the *implementation* scope above — one reconfiguring stage plus a backstage holding room. Adopting the lore bible's narrative identity does not expand the Milestone 3 environment scope, does not approve an audience implementation, and does not authorize deterioration systems; those remain unscheduled and require separate approval.

## Launch events — Established

### 1. Split or Steal
- Type: Social.
- Randomly selects 2 contestants, uniformly at random with no recent-selection weighting.
- Both secretly choose Split or Steal within 12 seconds.
- Split + Split: both survive.
- Split + Steal: Split player eliminated; Steal player survives.
- Steal + Steal: both eliminated.
- Power-ups cannot reveal the opponent's choice.

**Resolved behaviour — Established (2026-09-21):**
- Presentation lifecycle: Announce → Decision → Suspense → Reveal → End. The server determines the result before the reveal, but no choice or result information reaches any client until the reveal payload.
- Phase timings: Announce 3s, Decision 12s maximum, Suspense 2s, Reveal 4s, timeout safety buffer 5s. Derived worst-case event timeout: 26s. Keep these centralized and configurable.
- No choice by the deadline counts as Split.
- The first valid choice is final; contestants cannot change it after locking.
- Resolve as soon as both valid choices are locked. Do not wait out the remaining decision timer.
- A selected contestant who disconnects forfeits: the remaining selected contestant survives regardless of their own choice, and the disconnected contestant's locked choice is not honoured.
- If both selected contestants disconnect, apply no additional event eliminations and end the event cleanly.
- Minimum contestants: 2. At exactly two contestants remaining the event is allowed, and mutual Steal eliminates both, legitimately ending the match with no winner. Mutual greed resulting in nobody winning is intentional Dead Air gameplay.
- Non-selected in-match contestants receive a live simplified observer view: selected contestants, shared countdown, anonymous locked count, suspense, then the simultaneous reveal.
- Marty's pre-event explanation is text subtitle only until the voice system exists.

See `docs/MILESTONE_2_PLAN.md` for the implementation architecture.

### 2. Vote-Off
- Type: Social.
- Only runs with at least 5 contestants remaining.
- Private voting.
- No self-voting.
- 15-second voting window.
- Highest vote total is eliminated.
- Ties produce a short runoff among tied contestants.

### 3. Mystery Doors
- Type: Luck.
- Door count scales with player count.
- At least one safe and one unsafe door.
- Server decides outcomes before resolution.
- Unsafe-door players are eliminated simultaneously.
- Exact odds are not shown.

### 4. Hot Mic
- Type: Luck / Reflex.
- One or more live microphones depending on contestant count.
- Hidden detonation timer.
- Pass action has a short cooldown.
- Whoever holds a mic when it detonates is eliminated.
- Larger groups may use multiple microphones and/or cycles to preserve pacing.

### 5. Marty Says
- Type: Reflex.
- Only obey commands prefixed by “Marty says.”
- Acting on a fake command or failing a valid command within the reaction window can eliminate the player.
- Sequence accelerates over time.
- Inputs must remain simple and fair on mobile.

### 6. Red Light, Green Light
- Type: Reflex.
- Move toward the finish on green.
- Movement on red eliminates the player.
- Crossing the finish means survival.
- Anyone who does not finish before the event timer expires is eliminated.
- The last successful finisher is not arbitrarily eliminated.

---

# 07. Progression, Economy, and Rewards

## Airtime — Established

Single launch currency.

Rewards:
- Participation: 10 Airtime.
- Each round survived: 12 Airtime.
- Reach final 3: +25 Airtime.
- Win: +100 Airtime.

Airtime is spent on cosmetics and approved small-edge/defensive power-ups.

## XP / Levels — Established

Rewards:
- Participation: 25 XP.
- Each round survived: 20 XP.
- Reach final 3: +50 XP.
- Win: +150 XP.

Launch max level: 25.

XP needed for the next level:

`100 + ((Level - 1) * 25)`

Total XP from Level 1 to Level 25: 9,300.

Levels unlock categories such as cosmetics, titles/nameplates, power-up access, and Airtime bonuses.

**Exact per-level unlock schedule — Undecided.**

## Launch power-ups — Established

Power-ups are functional and do not use rarity tiers.

- **Second Chance** — +1 second on a compatible timed decision.
- **Backstage Hint** — gives a small clue in compatible luck events, never the answer.
- **Safety Pass** — blocks one supported non-final instant elimination where that event explicitly allows it.
- **Quick Recovery** — slightly reduces a temporary slow/stun effect.

Forbidden power-up directions without explicit approval:
- guaranteed correct choices
- vote immunity
- automatic Marty Says protection
- permanent speed advantage
- direct player deletion
- guaranteed wins

## Cosmetic rarities — Established

- Common: 100–250 Airtime.
- Rare: 400–800 Airtime.
- Showstopper: 1,000–2,000 Airtime.

Do not add more launch rarity tiers without approval.

---

# 08. Core Systems and Functionality

Required MVP systems:
- Round manager.
- Modular event system.
- Player state management.
- Spectating.
- Marty's Mercy comeback system.
- Shop/inventory.
- Airtime + XP + levels.
- Host announcement system.
- Persistence/saves.

**Server-controlled — Established:**
- eliminations
- event outcomes
- votes
- Airtime / XP awards
- purchases
- revives
- persistence validation

Clients send only inputs such as votes, choices, movement/action input, and button presses.

**Timer contract — Established:** the server supplies an absolute deadline based on `workspace:GetServerTimeNow()`. Future clients calculate `remaining = deadline - workspace:GetServerTimeNow()`. Actual event completion remains server-authoritative.

**Performance target — Established:** smooth experience for up to 24 contestants on mobile and PC.

## Marty's Mercy

**Established:** earned comeback mechanic that may occur every few rounds, with revived count scaling by server size.

**Undecided:** exact trigger cadence, exact eligibility formula, exact revived-player count formula, and any final-round cutoff not already explicitly approved elsewhere.

---

# 09. UI, Audio, Feedback, and Game Feel

## UI — Established

- TV-broadcast graphics.
- LIVE bug during active rounds.
- Current round/event and timer at the top.
- Contestants remaining visible.
- Airtime gain notifications.
- Marty subtitles bottom-center.
- Large touch-friendly interaction controls.
- Keep mobile thumbstick/jump zones clear.
- Shop/inventory accessible in the waiting room only.

## Audio — Established

- Short game-show sting entering events.
- Applause/laugh-track reactions used sparingly.
- Marty uses voice + subtitles.
- Distinct elimination sounds.
- No constant loud crowd bed.
- Music becomes subtly more unstable/off-key as contestants are eliminated.
- Separate volume controls for Music, Host Voice, and SFX.

## Feedback — Established direction

- Bright, punchy, cartoony VFX.
- Eliminations transition cleanly into spectating.
- Winner moment uses spotlight/confetti/host acknowledgment.

---

# 10. Scope, Monetization, Risks, and Limitations

## MVP — Established scope

Must include:
1. Round manager and win condition.
2. All 6 approved events.
3. Spectating + Marty's Mercy.
4. Host announcements.
5. Airtime, XP, levels, saves.
6. Small cosmetics shop/inventory.
7. Mobile-safe HUD and core feedback.

Not in MVP unless Ian explicitly approves:
- paid revive
- trading
- crates/gacha
- second/premium currency
- battle pass
- multiple maps
- leaderboards
- combat
- vehicles
- building
- crafting

## Monetization — Established

Paid revive ships in Update 1:
- developer product
- 250 Robux
- once per round
- blocked in final rounds

Purchases may help but never guarantee a win.

## Risks

- Content treadmill: modular event architecture should make updates easier.
- Social events must still function when chat is unavailable.
- Match pacing must eliminate enough players to reach one winner in 10–15 minutes.
- Mobile UI must be tested from the first functional build.
- Revive/power-up systems must avoid pay-to-win perception.

---

# 11. Technical Implementation Order

## First milestone — Established development approach

Foundation only. Do not implement the six real events yet.

1. Shared config/types.
2. Match state machine.
3. Player state service.
4. Round lifecycle / round-manager skeleton.
5. Event registry + base/consistent event interface.
6. Internal dummy/test event.
7. Studio playtest of lobby → event → result/state → reset.
8. Run StyLua + Selene.
9. Ian reviews and approves architecture.
10. Only then begin implementing the six real launch events.

## Second milestone — Established development approach

One real event end to end in multiplayer: **Split or Steal**. Introduce only the minimum reusable systems that event genuinely requires — a validated client/server event transport, the smallest necessary `EventContext` extension, and a minimal client event view. The other five events, economy, progression, persistence, and polish stay out.

The full architecture, lifecycle, remote contract, test matrix, and implementation order live in `docs/MILESTONE_2_PLAN.md`.

---

# 12. Open Decisions

These remain unresolved and must be approved before dependent implementation:

- Final public-facing subtitle/name and Roblox/trademark clearance.
- Exact cosmetic catalog.
- Exact level-by-level unlock schedule.
- Exact timers/cooldowns not explicitly established above. Split or Steal's timings are now Established; the other five events' are not.
- Exact Marty's Mercy trigger/eligibility/revive-count formula.
- Save-system implementation details.
- Any new event, monetization mechanic, power-up, rarity tier, currency, progression track, or major system not documented here.
