# Studio 9 — WP2 Graybox Log

**Branch:** `studio9-graybox` (worktree `C:\Dev\DeadAir-studio9`), started from `d7ae1a1b074ef96a4eeaefe5ece544c9bad05598`.
**Builder:** Claude (Opus), acting as architect and builder under the owner's WP2 authorization (2026-09-26). Self-audit loop: BUILD → VERIFY → INSPECT → REPORT.
**Rules:** owner-approved Pre-WP2 Execution Plan plus the WP2 authorization amendments.

---

## Stage 1 — Preparation (2026-09-26)

Scope was preparation only. **No Studio instance was modified, no blockout was executed, and `Workspace.Studio9` does not exist.**

### Preflight (read-only)

| Check | Expected | Observed |
|---|---|---|
| `C:\Dev\DeadAir` HEAD | `d7ae1a1b074ef96a4eeaefe5ece544c9bad05598` | match |
| `C:\Dev\DeadAir` branch | `master` | `master` |
| Tracked changes in main checkout | none | none; only the 14 untracked `docs/Claude outputs/` files |
| Worktrees | main only | `C:/Dev/DeadAir d7ae1a1 [master]` |
| `C:\Dev\DeadAir-studio9` | absent | absent |
| `C:\Dev\Studio9 Graybox.rbxl` | absent | absent |
| `C:\Dev\_place-backups` | absent | absent |
| Branch `studio9-graybox` | absent | absent |

### Branch and worktree

- Ran `git worktree add -b studio9-graybox C:/Dev/DeadAir-studio9 d7ae1a1b074ef96a4eeaefe5ece544c9bad05598`.
- Result: `C:/Dev/DeadAir-studio9 d7ae1a1 [studio9-graybox]`. The main checkout stayed on `master`.

### Main-place protection

| File | SHA-256 | Size | LastWriteTime |
|---|---|---|---|
| `C:\Dev\Dead Air.rbxl` (original) | `D0AB9F94DF45CECE49827D2CE2BAEF295577B0EAB15CD49D6AE54C9005E41716` | 138,270 | 2026-09-25 09:28:44 |
| `C:\Dev\_place-backups\Dead Air_preWP2_2026-09-26.rbxl` | `D0AB9F94DF45CECE49827D2CE2BAEF295577B0EAB15CD49D6AE54C9005E41716` | 138,270 | 2026-09-25 09:28:44 |

The original's LastWriteTime was unchanged by the copy.

**Caveat:** the main place was open in Studio during the copy. The backup is the file as last saved to disk (25 Sep 09:28). Any unsaved in-memory Studio edits are not in it.

### Graybox place

| File | SHA-256 | State |
|---|---|---|
| `C:\Dev\Studio9 Graybox.rbxl` | `D0AB9F94…41716` (identical to the main place) | Created as a file copy only. **Not yet opened, not stripped, not modified.** |

### Files created (worktree)

- `docs/world/STUDIO9_WORLD_ARCHITECTURE.md`
- `docs/world/STUDIO9_ANCHOR_CONTRACT.md` (WP2-1, awaiting owner review)
- `docs/world/WP2_GRAYBOX_LOG.md` (this file)
- `tools/world/BuildStudio9Blockout.luau`
- `tools/world/BuildStudio9Anchors.luau`
- `tools/world/VerifyStudio9.luau`

`world/exports/Studio9.rbxm` is produced at the first export checkpoint.

### Static checks

- `stylua --check tools/world` passed (StyLua 2.5.2).
- `selene tools/world` passed: 0 errors, 0 warnings, 0 parse errors (Selene 0.31.0).
- The scripts have not been executed anywhere.

### Self-audit findings fixed before any execution

1. **Degenerate `CFrame.lookAt` for vertical beams.** Camera supports are parallel to the default up vector. Fixed by using +Z as the up vector for vertical beams.
2. **Property order.** `CanQuery = false` must follow `CanCollide = false`. The helper now applies `CanCollide` first.
3. **Name shadowing.** A local named `spawn` shadowed the Roblox global. Renamed.
4. **Fit refinements, disclosed in the contract (§13):**
   - Control-booth window plane moved to R 69, because 1-stud walls would otherwise pierce the shell.
   - Holding room moved 2 studs upstage to make room for wall thickness.
   - Jib shot defined from the jib body, consistent with the other physical shots.

---

## Stage 2 — Construction and validation (2026-09-26)

The owner approved contract WP2-1 with these decisions:
- **R-1:** `Line_Upstage` moves to Z −38. Contract, generator and verifier were updated together; no geometry moved.
- **R-2:** keep `FillOrder`.
- **R-3:** the seven named references are promoted into the contract.

The owner authorized stripping the copy and construction.

### Target verification

- Studio MCP listed exactly one instance: `Studio9 Graybox.rbxl` (id `6d189b3d-…`).
- One `RobloxStudioBeta` process, window title `C:\Dev\Studio9 Graybox.rbxl`. Only the graybox `.lock` file was present.
- In-place `game.Name` was `Studio9 Graybox.rbxl`.
- The main place hash had changed from `D0AB9F94…` to `FF3760DAE969A1E04085700B8F0F038323E60801CDCCEAB39C12F57B9BD86E49`, written 2026-09-26 13:19:50. This was the owner saving before closing, which was anticipated. It is the new main-place baseline and did not change afterwards.

### Strip (graybox copy only, one undo step)

| Removed | Class | Descendants |
|---|---|---|
| `ServerScriptService.Server` | Script | 13 |
| `StarterPlayer.StarterPlayerScripts.Client` | LocalScript | 5 |
| `ReplicatedStorage.Shared` | Folder | 9 |
| `ReplicatedStorage.DeadAirRemotes` | Folder | 2 |
| `Workspace.Script` | Script | 0 |
| `Workspace.Baseplate` | Part | 1 |

Verified afterwards:
- 0 scripts remain in the place.
- Workspace contains only Camera, Terrain and SpawnLocation.
- ReplicatedStorage, ServerScriptService and StarterPlayerScripts are all empty.

Before the strip, all 22 scripts in the place were inside these six targets. `Workspace.StreamingEnabled = true` was observed and is relevant to G-9.

### Build

| Step | Result |
|---|---|
| Blockout | `Workspace.Studio9` built as one undo step: 502 Parts + 1 SpawnLocation (moved from Workspace and renamed `HoldingSpawnLocation`), 254 Attachments (247 seat slots + 7 lens attachments), 58 Models, 8 Folders, 6 SurfaceGuis, 8 SurfaceLights, 5 PointLights. Also created `ServerStorage.Studio9Kit` with `EventDressing` and `Variants`. |
| Anchors, first run | expected 72, created 72, updated 0, unchanged 0, removed 0 |
| Verifier, first run | Aborted on `Lighting.Technology`, which the MCP context cannot read. Fixed in the tool with a guarded read. Tool defect only. |
| Verifier | **PASS: 3,892 passed, 0 failed** |
| Anchors, second run (idempotence) | expected 72, created 0, updated 0, **unchanged 72**, removed 0 |
| Scale test | 26 block dummies (24 on marks, 1 host, 1 audience seat); maximum mark offset 0.0000 |

### Final Studio9 counts

**928 descendants:**

| Class | Count |
|---|---|
| Part | 574 (502 geometry + 72 anchors) |
| Attachment | 254 |
| Model | 58 |
| Folder | 15 |
| PointLight | 5 |
| SurfaceLight | 8 |
| SurfaceGui | 6 |
| TextLabel | 6 |
| SpawnLocation | 1 |
| Decal | 1 |

Per top-level child: Anchors 79, Backstage 22, Boundaries 21, Broadcast 61, ControlBooth 16, EventDressing 0, HoldingRoom 14, House 563, LightRig 39, Shell 25, Stage 76.

Correction to the preparation report: it said 22 boundaries. The actual count is 21: 12 apron + 9 others.

`Studio9_ScaleTest` has 156 descendants (26 Models, 130 Parts); it is validation-only and never exported.

### Captures (edit-time `screen_capture`, Studio default FOV — not the contract FOV)

- **Shot_MasterWide** (lens at Y 2): **obstructed.** The gold footlight trough (Y 0 → 2.5 at R 43 → 44) fills the lower half of the frame, because the approved camera lens height is below the trough top. **Architecture finding, not changed; owner decision required.** An informational capture from Y 9 reads cleanly: ring, all dummies, host riser, Screen_Main, flank screens.
- **Shot_Overhead:** full ring, dummies all face centre, even spacing. The graybox "9" label renders small and rotated 90°. That is a cosmetic label-orientation detail, deferred to WP5.
- **Shot_AudienceReverse:** contestant ring, raked seat banks, `SCREEN_REVERSE`, dark house. The booth reads as a distant dark element.
- **Player views** (third-person proxy, 10 behind the mark, 7 up):
  - Mark 01 (upstage) sees SCREEN_REVERSE, the bowl and the far arc.
  - Mark 06 sees SCREEN_MAIN, SCREEN_REVERSE, the opposite flank screen, the audience and the opposite arc.
  - Mark 12 (downstage) sees SCREEN_MAIN with the host proxy, both flanks and the jib.
  - All screen labels legible.

### Play Solo tests

The graybox has no scripts. Toggles changed inside Play are discarded on Stop, and the edit state was confirmed intact after Stop.

- **Avatar:** R15, 5.40 tall, WalkSpeed 16, JumpHeight 7.2, HipHeight 2.01. Spawned in the holding room at (−31.4, 4.0, −111.1).
- **Ingress:**
  - With StageDoor closed: pathfinding finds no route out of the holding room.
  - With door and entry gap opened in-session: StageDoorMark → WalkOnPath_01 → 02 → 03 → 04 → StageEntryMark reached at (−42.9, 3.0, −25.0), then ContestantMark_13 reached (2.28 horizontal offset, feet at Y 0.01).
  - 15.9 s elapsed including about 7 tool round-trips. Pure walking time was not isolated.
- **Pathfinding reachability from the deck (entry gap closed):** no route to the camera alley, the Stage Right wing, the Stage Left wing, the bowl, or backstage.
- **Physical jump-and-walk escape attempts:** 4–6 s of continuous MoveTo plus jump each. All contained:
  - apron from the deck
  - apron launched from the trough top
  - apron diagonal
  - Stage Left wing
  - Stage Right wing (upstage and entry)
  - port SL
  - host portal
- **Defect found and fixed:**
  - At both camera ports the character auto-stepped onto the 0.5-stud top edge of `Boundary_PortSL`/`SR` (top Y 10), then jumped from there (root-part peak 21.8, versus 12.0 at a plain wall).
  - Fix: raised both port boundaries to Y 14, matching every other boundary. Applied in the blockout file and in Studio as one undo step. The verifier now enforces boundary top ≥ 14.
  - Re-test: ports SL/SR peak 12.1/12.2, the same as the plain-wall control; contained, no perch.
- **Camera versus invisible boundaries:**
  - Forced zoom 20, player at (−38, 0, −10). The head-to-camera line crossed the invisible, colliding `Boundary_EntryGap` at z −22.1, y 7.2.
  - The camera held 20.00 across 3 samples, so Popper does not pull the camera in at invisible boundaries.
  - The apron itself was not directly observed: the default camera controller overrode scripted and keyboard camera rotation. The apron boundaries are the same class of part, so apron behaviour is inferred.
  - Default `StarterPlayer` zoom is 0.5 / 128.

### Final verification

- **VerifyStudio9 re-run after the fix: PASS, 4,355 passed, 0 failed.** This includes the scale-test sweep and the new boundary-height check.
- `stylua --check tools/world` and `selene tools/world` pass (0 / 0 / 0).

### Not completed

- **Export `world/exports/Studio9.rbxm` and the import test.** Save to File is a Studio UI action with no MCP equivalent.
- **Saving the graybox place.** The on-disk `Studio9 Graybox.rbxl` is still the unmodified copy (`D0AB9F94…`). All WP2 work currently exists only in the open Studio session.

### Isolation

- World branch: only untracked files under `docs/world/` and `tools/world/`; no tracked diff against `d7ae1a1`; no commits.
- Byte-identical to `d7ae1a1` in both checkouts: `src/client/VoteOffClient.luau`, `src/client/init.client.luau`, `src/client/Ui/EventUi.luau`, `docs/MILESTONE_3_BUILD_SPEC.md`, `default.project.json`, `PROJECT_STATUS.md`, `AGENTS.md`. `src/` has no diff.
- Main checkout: `master` at `d7ae1a1`, status identical to the preflight snapshot, `origin/master` unchanged.
- The Lighting service was not modified (5 children, Ambient 0,0,0, Brightness 2).

## Stage 3 — WP2-2 owner decisions and C1 preparation (2026-09-26)

### Owner decisions

- **Master wide:** raised to the validated Y 9 composition. The contract moves WP2-1 → WP2-2. Playable geometry and the footlight trough are unchanged.
- **Port-boundary fix:** approved as a WP2 validation defect fix.
- **Boundary count:** corrected to 21. No 22nd boundary is created.
- **The "9" label:** deferred to WP5.

### Save-state discrepancy

The owner reported saving with Ctrl+S, but `C:\Dev\Studio9 Graybox.rbxl` was still byte-identical to the original copy (`D0AB9F94…`, 2026-09-25 09:28). The only recent place file was Studio's auto-recovery copy: `%LOCALAPPDATA%\Roblox\RobloxStudio\AutoSaves\Studio9 Graybox_AutoRecovery_0.rbxl`, 96,799 bytes, 13:40.

The live session held all WP2 work (928 descendants), so the WP2-2 edits went ahead in the live session. **Saving the place is still outstanding and must be confirmed by a hash change before export.**

### Identity before writes

- One MCP instance, `Studio9 Graybox.rbxl`; one Studio process with that window title; only the graybox `.lock` file present.
- Main place still `FF3760DA…6E49` (13:19:50).

### Changes

| Target | Change |
|---|---|
| `tools/world/BuildStudio9Anchors.luau` | `CONTRACT_VERSION` = WP2-2; `Shot_MasterWide` body (0, 9, 50), target (0, 6, −30), FOV 55 |
| `tools/world/VerifyStudio9.luau` | Same version and shot. New checks: `Studio9.LayoutVersion`; `Studio9Kit.ContractVersion`; `BroadcastCamera_01.Body` at (0, 9, 50); `FootlightTrough_07` unchanged (centre and 2.5 height) |
| `tools/world/BuildStudio9Blockout.luau` | Version stamp WP2-2; `BroadcastCamera_01` body (0, 9, 50), target (0, 6, −30), support column from Y −4 to Y 9 |
| `docs/world/STUDIO9_ANCHOR_CONTRACT.md` | Version WP2-2; §10 row; new §15 version history recording the port fix and the 21 boundaries |
| `docs/world/STUDIO9_WORLD_ARCHITECTURE.md` | §10 notes the WP2-2 camera; §15 records 21 boundaries and the Y ≥ 14 rule |
| Live Studio (one undo step, identity-guarded) | `BroadcastCamera_01` Body, Lens and Support moved to match the updated blockout; `Studio9.LayoutVersion` and `Studio9Kit.ContractVersion` set to WP2-2 |

### Results

| Check | Result |
|---|---|
| Anchors, WP2-2 run | expected 72, created 0, **updated 72**, unchanged 0, removed 0 (every anchor carries the version) |
| `Shot_MasterWide` | (0.000, 8.925, 48.001), FOV 55, `CameraRef` BroadcastCamera_01, `ContractVersion` WP2-2 |
| Idempotence re-run | created 0, updated 0, **unchanged 72**, removed 0 |
| **VerifyStudio9** | **PASS: 4,363 passed, 0 failed** |
| Master-wide capture from the anchor position | **Obstruction resolved.** Full ring, 24 dummies, host proxy, SCREEN_MAIN and both flanks clear; the trough shows only as the lower-edge rim. |
| Targeted re-check, centre stage toward the audience | The raised prop shows as a thin centre-aisle silhouette. SCREEN_REVERSE and the three seat sections stay clear. Non-colliding, so no movement effect. |
| Port boundaries | Enforced by the verifier (top Y ≥ 14 for all 21 boundaries); physically re-tested in Stage 2. |
| `stylua --check tools/world`, `selene tools/world` | Pass (0 / 0 / 0) |

### Remaining for C1

1. Owner saves the graybox place, confirmed by its hash changing from `D0AB9F94…`.
2. Owner manually exports `Workspace.Studio9` to `world/exports/Studio9.rbxm`.
3. Blank-place import test with the verifier (`EXPECT_GRAYBOX_PLACE = false`).

## Stage 4 — Save, export and blank-place import test (2026-09-26)

### Owner actions

- The owner saved the graybox with File → Save and exported `Workspace.Studio9` to `world/exports/Studio9.rbxm`.
- The owner confirmed that the 13:51 edits in the main checkout (`docs/MILESTONE_3_BUILD_SPEC.md`, `src/client/Ui/EventUi.luau`) are the parallel Codex Milestone 3 Pass 4 track. They are expected, not a WP2 violation, and were not inspected, modified, reverted or merged by the world track.

### Files

| File | SHA-256 | Size | Written |
|---|---|---|---|
| `C:\Dev\Studio9 Graybox.rbxl` | `3F2835A24BC6E734CB2E166A38B0374364FE24169167DD8CDD427876BAB9FBD0` (was `D0AB9F94…`) | 96,809 | 2026-09-26 14:01:13 |
| `world/exports/Studio9.rbxm` | `C15E4E4E84DD376BE2D0F6EB6B52AFA07A01A77A3457C0A3726B0F60C93FB9F5` | 39,224 | 14:02:51 |
| `C:\Dev\Dead Air.rbxl` | `FF3760DAE969A1E04085700B8F0F038323E60801CDCCEAB39C12F57B9BD86E49` | — | Unchanged since the owner's 13:19:50 save |

The export is a binary `<roblox!` model file and is not gitignored.

### Blank-place import test

**Method.** Insert from File is a UI action MCP cannot perform. Instead, a throwaway place containing *only* `Workspace.Studio9` was built from the export with the pinned Rojo 7.7.0: `rojo build` of a scratch project that maps `Workspace.Studio9` to a copy of `Studio9.rbxm` whose hash matched the export. Both the scratch project and the place live in the session scratchpad; nothing was written to the repo. The resulting file, `Studio9 ImportTest.rbxl` (39,182 bytes), was opened in a separate Studio window. Only read-only MCP calls targeted that instance, by id. The window was then closed without saving.

**Other Studio windows.** Other windows were open at the time: `Dead Air.rbxl` from 13:50 (the parallel track), `Place1` from 14:04, and a start page from 13:56. None was targeted or touched. The graybox window was not written to during this stage.

**Results:**

| Check | Result |
|---|---|
| VerifyStudio9 (`EXPECT_GRAYBOX_PLACE = false`) | **PASS: 3,910 passed, 0 failed.** Fewer checks than in the graybox only because the kit and the scale test are, by design, not part of the export. |
| Descendants | 928, the same class counts as the live graybox `Studio9` (Part 574, Attachment 254, Model 58, Folder 15, SurfaceLight 8, SurfaceGui 6, TextLabel 6, PointLight 5, SpawnLocation 1, Decal 1) |
| Scripts in the whole place | 0 |
| Anchors | 72, all at ContractVersion WP2-2; LayoutVersion WP2-2; PrimaryPart `Studio9Origin` |
| `Shot_MasterWide` | (0.000, 8.925, 48.001), look (0, −0.0375, −0.9993), FOV 55, `CameraRef` BroadcastCamera_01 |
| Boundaries | 21; `Boundary_PortSL`/`SR` 6 × 14 × 0.5, top Y 14.00, colliding, invisible |
| Toggle points | `Boundary_EntryGap`, `StageDoor` and `HostPortalCurtain` all have Toggleable = true, DefaultEnabled = true, and CanCollide = true |
| Screens | 4, with their labels (SCREEN_MAIN 32 × 18, SCREEN_FLANKSL/SR 16 × 9, SCREEN_REVERSE 32 × 18) |
| Seat slots | 247 |
| Property spot-checks | BoothGlass Transparency 0.55 / Reflectance 0.25; mark discs are non-colliding cylinders; DeckApron is a cylinder; HoldingSpawnLocation is a SpawnLocation; 13 work lights; NineGlyph SurfaceGui on Top |

### Recovery conclusion

`world/exports/Studio9.rbxm` restores the complete `Workspace.Studio9` (geometry, 72 anchors, seat slots, boundaries, screens, lights, attributes). It passes the independent verifier with no failures when loaded into a place that contains nothing else.

Not included in the export, by design:
- `ServerStorage.Studio9Kit` (two empty folders, recreated by the blockout's kit step);
- `Workspace.Studio9_ScaleTest` (validation only);
- the stripped-place state.

The tooling route (blockout + anchors, then verify) reproduces the same design. A full end-to-end tooling rebuild was not run, because REBUILD requires owner approval.

### Final checks

- `stylua --check tools/world` and `selene tools/world` pass (0 / 0 / 0).
- World worktree: only the seven untracked files under `docs/world/`, `tools/world/` and `world/exports/`; no tracked diff against `d7ae1a1`; no commits. The world copies of `VoteOffClient.luau`, `init.client.luau`, `Ui/EventUi.luau`, `MILESTONE_3_BUILD_SPEC.md`, `default.project.json`, `PROJECT_STATUS.md` and `AGENTS.md` all equal `d7ae1a1`.
- Main checkout: `master` at `d7ae1a1`, `origin/master` unchanged. The status differs from preflight only by the two expected parallel Pass 4 files. The world track made no writes to the main checkout.
