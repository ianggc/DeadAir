# Studio 9 — WP3 Validation Log

**Branch:** `studio9-graybox` at `78dc5b8c29920ecc9bc68c13948f791b818fe504` (worktree `C:\Dev\DeadAir-studio9`). `master` at `cef1eb3fe8923fcc303e64f8e9b728a931ad90c3`.
**Brief:** `STUDIO9_WP3_EXECUTION_BRIEF.txt` (untracked architect handoff in the main checkout), amended by owner-approved A1 (contract-shot capture sequence).
**Evidence labels:** OBSERVED · INFERRED · NOT OBSERVED · FAILED · DEFERRED. No label is upgraded anywhere in this log.
**Identity rule:** the Play Solo test account is referred to only as "the Play Solo player". No account name or UserId is recorded.

Scope of this log: WP3-0 and WP3-1B (engine/avatar defaults and the ten contract-FOV shots). WP3-2 and WP3-3 have not started.

---

## A. WP3-0 — Reconciliation, backups and baseline (2026-09-27)

**Disclosed role deviation (WP3-0 only).** The frozen brief assigned WP3-0A/B to Codex and WP3-0C to local Claude. All three sub-steps were executed by the Opus/local-Claude session on direct owner instruction. Codex independently re-verified WP3-0A/B read-only. The deviation was reviewed and accepted at the WP3-0 gate; frozen roles apply from WP3-1 onward.

| Item | Result |
|---|---|
| Recovery tag | `studio9-wp2-c1` (annotated, object `88e1ed8`) → `17d1377`; local and origin. OBSERVED |
| Reconciliation | `--no-ff` merge of `master` into `studio9-graybox` → `78dc5b8`; parents `17d1377`, `cef1eb3`; 0 conflicts; pushed normally. OBSERVED |
| File scope | vs master: exactly the 7 WP2 world paths; vs `17d1377`: exactly the 7 master-side paths; `src/` and `default.project.json` identical to master. OBSERVED |
| Backups | `_place-backups\Studio9 Graybox_WP2C1_2026-09-26.rbxl` = `3f2835a2…fbd0`; `_place-backups\Dead Air_postM3_2026-09-27.rbxl` = `d5ceb48a…7471`; both match sources. OBSERVED |
| VerifyStudio9 source | SHA-256 `6ab86bd264e41ee283fe25fc7fee5d4788ab5d8e61e74ac12c408b2147abfe5a`, byte-identical to WP2 C1. OBSERVED |
| Verifier baseline | **PASS 4,363 / 0** (WP3-0C, graybox Edit, unmodified verifier). OBSERVED |
| Streaming | `Workspace.StreamingEnabled = true` OBSERVED; streaming radius/integrity properties NOT OBSERVED (unreadable in MCP context) → G-9, WP3-3 |

---

## B. Camera pass — contract-FOV shots (probe `b8785e50…2b73`)

Bound to probe SHA-256 `b8785e50590317202f76383013a8c22e926637c6cc4ca9ead5165e36533f2b73`. Edit mode, instance `3baf85f6-eb21-4eaa-8bda-299cf0270148`, graybox only.

**Method (A1).** For each shot: `ShotSet` → exactly one `screen_capture` → `ShotRestore`, with no other Studio call between. Every `ShotSet` returned `Ok = true`, `Execution = COMPLETED`, `FieldOfViewMode = Vertical`, contract FOV, viewport **1058 × 650**, aspect **1.628** (INFERRED ratio). Every `ShotRestore` returned `Ok = true` with both tolerance checks (1e-6) true. OBSERVED.

**Prior state (restored after every shot):** camera position (29.122, 30.969, −50.414), FOV 70. **Final equality check after shot 10:** max CFrame component difference **0**, FOV **70**, Vertical. OBSERVED.

**Captures.** The capture tool returns images only; the harness stored them outside both checkouts under `~\.claude\projects\C--Dev-DeadAir\e301a5dd-60d6-4c9c-b74a-fb21dfefced8\tool-results\`. `C:\Dev\_wp3-captures\` was not created. Not committed.

| # | Shot | FOV | Lens position (OBSERVED) | Capture file | Assessment (operator observation) |
|---|---|---|---|---|---|
| 1 | Shot_MasterWide | 55 | (0, 8.925, 48.001) | `mcp-Roblox_Studio-blob-1790512389101-v7png1.jpg` | Composition works: marquee arch → Screen_Main → centre disc → both arcs, host, both flanks. Host small; ~35% empty foreground floor. "9" small. |
| 2 | Shot_HostMedium | 14 | (25.44, 2.09, 44.08) | `mcp-Roblox_Studio-blob-1790512591297-uomg5k.jpg` | **FINDING — obstructed.** Gold footlight trough and scale-test dummies fill the frame; host not readable. Lens below the 2.5-stud trough top. |
| 3 | Shot_HostClose | 35 | (0, 6, −30) | `mcp-Roblox_Studio-blob-1790512790691-c4d9y7.jpg` | Clean. Host centred against portal on the riser. |
| 4 | Shot_ArcSL | 45 | (−24.42, 2.03, 44.77) | `mcp-Roblox_Studio-blob-1790512991002-bfehka.jpg` | **FINDING — obstructed.** Trough fills about half the frame; Stage Left arc hidden. |
| 5 | Shot_ArcSR | 45 | (24.42, 2.03, 44.77) | `mcp-Roblox_Studio-blob-1790513191212-n66elh.jpg` | **FINDING — obstructed** (mirror of ArcSL); jib prop at left edge. |
| 6 | Shot_AudienceReverse | 60 | (29.51, 4.98, −51.06) | `mcp-Roblox_Studio-blob-1790513397439-2vf2zx.jpg` | Coherent. SCREEN_REVERSE legible; first bowl rows visible; dark house. Booth not identifiable (NOT OBSERVED). |
| 7 | Shot_Overhead | 70 | (0, 40.5, 0) | `mcp-Roblox_Studio-blob-1790513603349-su7ln6.jpg` | Full ring width, all dummies face centre; upstage/downstage extent cropped. "9" appears rotated. |
| 8 | Shot_CenterDuel | 40 | (0, 5, 22) | `mcp-Roblox_Studio-blob-1790513805926-ixab1r.jpg` | Clean duel framing; host and flanks behind; top of Screen_Main clipped. |
| 9 | Shot_UpstageBay | 60 | (0, 8, 10) | `mcp-Roblox_Studio-blob-1790514004273-ok1si7.jpg` | Clean. Riser, portal, the three upstage screens and camera-port niches. |
| 10 | Shot_Finale | 45 | (−40.49, 14.61, 29.74) | `mcp-Roblox_Studio-blob-1790514202679-0gl9a8.jpg` | Readable. Near dummy heads intrude along the bottom edge. |

These are **findings only**, pending owner disposition at WP3-5. No anchor, geometry, trough, dummy, screen or contract change was made or authorized. The HostMedium/ArcSL/ArcSR pattern matches the defect WP2-2 fixed for MasterWide (lens below the trough).

Post-camera integrity: the camera pass closed with the exact equality check above. No verifier ran between shot 10 and the first Play session. The next VerifyStudio9 run is the post-stop run recorded in section C (PASS 4,363 / 0), and place hashes and timestamps were unchanged throughout. Nothing was saved.

---

## C. Blocker 1 — StarterPlayer runtime injection (probe `b8785e50…`)

- The first Play-mode Client Defaults call failed closed: **`Unexpected script: StarterPlayer.PlayerModule`**. OBSERVED.
- In Edit, StarterPlayer contained only its two empty default containers and the place held 0 scripts. OBSERVED.
- Play was stopped immediately; no retry; no guard loosened; no Defaults data collected. Post-stop: 0 scripts, 928 Studio9 descendants, VerifyStudio9 **4,363 / 0**, hashes unchanged. OBSERVED.

**G1 correction** (Codex; Opus-approved) → probe `c4a2eefbc4b41b28186126be3444969b853726983c2f54443d546682a2abe6f1`:

- Edit: StarterPlayer and all other roots remain strictly zero-script scanned; workspace scan unchanged.
- Play: StarterPlayer is not scanned as contamination; every LuaSourceContainer under it is inventoried (FullName, ClassName, sorted) as `RuntimeStarterPlayerScripts` (OBSERVED). All other roots (ServerScriptService, ReplicatedStorage, ServerStorage, StarterGui, ReplicatedFirst) remain strictly scanned; named gameplay-object rejections unchanged.
- Also C2b: `Evidence = "OBSERVED"` on each Ingress player result (label only; Ingress not run).
- **Reversal proof (Opus, independent):** undoing exactly the authorized edits reproduced `b8785e50…2b73` byte-for-byte, so the camera path was untouched and the camera evidence remains valid.

---

## D. Client Defaults (probe `c4a2eefb…`)

Pre-Play Edit gate: 0 LuaSourceContainers; StarterPlayer = `StarterPlayerScripts` (0), `StarterCharacterScripts` (0). OBSERVED. Client Defaults ran as the first probe call after spawn, before any input.

| Field | Value | Label |
|---|---|---|
| RigType | R15 | OBSERVED |
| Height / width / depth (body-part bounds, accessories excluded) | 5.038 / 3.570 / 1.748 | INFERRED |
| WalkSpeed | 16 | OBSERVED |
| JumpHeight / UseJumpPower / JumpPower | 7.2 / false / 50 | OBSERVED |
| HipHeight | 2.0075 | OBSERVED |
| NameDisplayDistance / HealthDisplayDistance | 100 / 100 | OBSERVED |
| AutoRotate | true | OBSERVED |
| Camera min / max zoom, mode (StarterPlayer and player agree) | 0.5 / 128, Classic | OBSERVED (current values, not proven defaults) |
| Camera distance to focus / to root | 12.50 / 12.97 | INFERRED |
| Play viewport | 1342 × 650 (aspect 2.065, INFERRED) | OBSERVED |
| SpawnDefault | — | NOT OBSERVED |

**RuntimeStarterPlayerScripts (client): 50 LuaSourceContainers** — `StarterPlayer.PlayerModule` with its CameraModule, CommonUtils, ControlModule and ServerAuthority trees (including `InputSetup`, `PlayerScriptsLoader`, `ServerAuthorityClient`, `ServerAuthorityServer`), plus `StarterPlayer.StarterPlayerScripts.RbxCharacterSounds` and `.AtomicBinding`. Presence, names and classes: **OBSERVED**. Attribution as Roblox/engine-authored: **INFERRED** from the clean pre-Play Edit gate.

**>15% scale gate:** height 5.04 ∈ [4.25, 6.33]; width 3.57 ∈ [3.4, 4.6] (≈11% under the assumed 4); WalkSpeed 16 ∈ [13.6, 18.4]; JumpHeight 7.2 ∈ [6.12, 8.28]. **All PASS.** Camera zoom (≈12.5 vs assumed 12–13; max 128) and nameplate distance (100) match the architecture §4 assumptions.

---

## E. Blocker 2 — Play-server DataModel name (probe `c4a2eefb…`)

Observed topology (OBSERVED):

| Context | `game.Name` |
|---|---|
| Edit | `Studio9 Graybox.rbxl` |
| Play client | `Studio9 Graybox.rbxl` |
| Play server | `Game` |

- Server Defaults failed closed: **`Wrong place: Game`**. OBSERVED.
- Play was stopped; no retry; no guard loosened; no server data collected. Post-stop: 0 scripts, StarterPlayer back to 2 empty containers, 928 descendants, VerifyStudio9 **4,363 / 0**, hashes unchanged. OBSERVED.

**S1 correction** (Codex; Opus-approved) → probe `694a932c1e1ca7cab328e6ec5cddc48f1feac1ec86b33884e5268345fcf9cfff`:

- Edit and Play client keep the original strict place-name assertion verbatim. The source labels this rule **`StrictPlaceName`** (the resume brief referred to it as "StrictPlaceFileName"; the source label is used here unchanged).
- Only when running, not client, **and** `game.Name == "Game"`: identity additionally requires `ServerStorage.Studio9Kit` with `ContractVersion == "WP2-2"` **and** no `Workspace.Baseplate`; every existing guard check still runs afterwards. `"Game"` alone never establishes identity. Rule label `PlaySoloServerStructural`.
- `Context.Identity` added; `Context.PlaceName` unchanged; schema `WP3-1A-4`.
- **Reversal proof (Opus, independent):** undoing exactly the six S1 edits reproduced `c4a2eefb…abe6f1` byte-for-byte, so client Defaults and the camera path were untouched and their evidence remains valid.

---

## F. Server Defaults (probe `694a932c…`)

Preflight: all five protected hashes, both timestamps, Git state and single-instance identity matched. Pre-Play Edit gate: 0 scripts; StarterPlayer = 2 empty containers. OBSERVED. Players on server: 1 (the Play Solo player). OBSERVED.

| Context field | Value | Label |
|---|---|---|
| Identity.Rule | `PlaySoloServerStructural` | OBSERVED |
| Identity.GameName / PlaceName | `Game` / `Game` | OBSERVED |
| Side | Server | OBSERVED |
| RuntimeStarterPlayerScripts | 50 items, same list as the client | presence OBSERVED; engine authorship INFERRED |

| Field | Server | Client | Difference |
|---|---|---|---|
| RigType | R15 | R15 | none |
| Height (INFERRED) | 5.028 | 5.038 | −0.010 |
| Width (INFERRED) | 3.554 | 3.570 | −0.016 |
| Depth (INFERRED) | 1.771 | 1.748 | +0.023 |
| WalkSpeed | 16 | 16 | none |
| JumpHeight / UseJumpPower / JumpPower | 7.2 / false / 50 | same | none |
| HipHeight | 2.0075 | 2.0075 | none |
| Name / Health display distance | 100 / 100 | same | none |
| AutoRotate | true | true | none |
| Camera min / max zoom, mode | 0.5 / 128, Classic | same | none |
| Camera | NOT OBSERVED (server has no client camera) | measured | n/a |

**Finding:** body-bounds differ by ≤ 0.023 studs (≤ 1.3%) between client and server. Both are INFERRED current-pose bounds sampled at different moments; the cause (animation pose or replication timing) is INFERRED. All OBSERVED humanoid and camera settings are identical.

**>15% scale gate (server):** height 5.03, width 3.55, WalkSpeed 16, JumpHeight 7.2 — **all PASS.**

---

## G. Edit-camera session-state observations

- The camera pass closed with exact restoration (difference 0, FOV 70). OBSERVED.
- After the later Play session (blocker 2), the unsaved Edit camera was at (17.354, 30.789, −41.100). OBSERVED.
- Before the server-Defaults Play session: position (17.354, 30.789, −41.100), FOV 70, rotation identical to the camera-pass prior state. OBSERVED.
- After that session's Stop: **identical** to the before-Play reading (all 12 components, FOV 70). OBSERVED.
- The earlier shift is therefore a pure translation, and Play start/stop did not move the camera in this session. Cause INFERRED (probably viewport interaction between sessions). No camera correction was authorized or performed. This does not affect the camera-pass evidence; the camera is unsaved session state.

---

## H. Post-run checks (after server Defaults)

| Check | Result |
|---|---|
| Studio mode | Edit; only Edit DataModel. OBSERVED |
| Scripts in place | 0; StarterPlayer = 2 empty containers. OBSERVED |
| Studio9 descendants / scratch objects | 928 / none. OBSERVED |
| VerifyStudio9 (unmodified) | **PASS 4,363 / 0**. OBSERVED |
| ProbeStudio9.luau | `694a932c…cfff`. OBSERVED |
| VerifyStudio9.luau | `6ab86bd2…abfe5a`. OBSERVED |
| Studio9 Graybox.rbxl | `3f2835a2…fbd0`, 2026-09-26 14:18:23. OBSERVED |
| Dead Air.rbxl | `d5ceb48a…7471`, 2026-09-27 00:13:41; never opened. OBSERVED |
| Studio9.rbxm | `c15e4e4e…b9f5`. OBSERVED |
| Saves | none. OBSERVED |
| Git | branch = origin = `78dc5b8`; master `cef1eb3`; no tracked or staged changes; untracked = `tools/world/ProbeStudio9.luau` and this log. OBSERVED |
| Geometry / anchors / contract / build tools | unchanged / unchanged / WP2-2 unchanged / not run. OBSERVED |
| Staging / commit / push | none. OBSERVED |

---

## I. Open items

- **G-9 (WP3-3):** `StreamingEnabled` OBSERVED true; streaming radius and integrity properties NOT OBSERVED. Open.
- **Camera findings (WP3-5):** HostMedium, ArcSL and ArcSR trough obstruction; MasterWide empty foreground; AudienceReverse booth not identifiable; Overhead crop and "9" orientation; CenterDuel Screen_Main clip; Finale foreground dummies. Pending owner disposition. Open.
- **Server-side DataModel name:** future server-side probe modes (Ingress, Capacity) will use the S1 structural identity rule.
