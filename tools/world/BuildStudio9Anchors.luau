--!nocheck
-- BuildStudio9Anchors.luau — idempotent generator for Studio 9 semantic anchors.
--
-- Run ONLY through Studio MCP `execute_luau`, in Edit mode, against the unsynced
-- "Studio9 Graybox.rbxl" place, after BuildStudio9Blockout.luau.
-- Never Rojo-mapped. Creates no Script, LocalScript or ModuleScript instances.
--
-- Every value comes from docs/world/STUDIO9_ANCHOR_CONTRACT.md (WP2-1). Changing a
-- value here without changing the contract (and its version) is a contract breach.
--
-- Behaviour: find-or-create each anchor by name; set CFrame, Size, properties and
-- attributes exactly; remove stale anchors ONLY if they carry GeneratedBy =
-- "BuildStudio9Anchors"; refuse (error) on any foreign object inside Anchors.
-- Touches nothing outside Workspace.Studio9.Anchors. One undoable ChangeHistory step.

local CONTRACT_VERSION = "WP2-2"
local GENERATED_BY = "BuildStudio9Anchors"

local ChangeHistoryService = game:GetService("ChangeHistoryService")
local ServerScriptService = game:GetService("ServerScriptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

assert(
	game.Name == "Studio9 Graybox.rbxl" or game.Name == "Studio9 Graybox",
	"[Studio9] Refusing to run: place is '" .. game.Name .. "', expected 'Studio9 Graybox.rbxl'"
)
assert(ServerScriptService:FindFirstChild("Server") == nil, "[Studio9] Refusing: gameplay code present (not stripped)")
assert(ReplicatedStorage:FindFirstChild("Shared") == nil, "[Studio9] Refusing: ReplicatedStorage.Shared present")

local studio9 = workspace:FindFirstChild("Studio9")
assert(studio9 and studio9:IsA("Model"), "[Studio9] Workspace.Studio9 missing; run the blockout first")
local origin = studio9:FindFirstChild("Studio9Origin")
assert(origin and origin:IsA("BasePart"), "[Studio9] Studio9Origin missing")
local O = origin.CFrame

local V = Vector3.new
local POINT = V(1, 1, 1)

local function pad(n)
	return string.format("%02d", n)
end

local function stagePoint(r, thetaDeg, y)
	local t = math.rad(thetaDeg)
	return V(r * math.sin(t), y, -r * math.cos(t))
end

local function faceOrigin(pos)
	return CFrame.lookAt(pos, V(0, pos.Y, 0))
end

local function facing(pos, direction)
	return CFrame.lookAt(pos, pos + direction)
end

---------------------------------------------------------------------------
-- Specification (local space; contract section numbers in brackets)
---------------------------------------------------------------------------

local spec = {} -- { group, name, cf, size, attrs }
local function add(group, name, cf, size, attrs)
	table.insert(spec, { group = group, name = name, cf = cf, size = size or POINT, attrs = attrs })
end

-- [4] Marks
local FILL_ORDER = { 6, 18, 7, 19, 5, 17, 8, 20, 4, 16, 9, 21, 3, 15, 10, 22, 2, 14, 11, 23, 1, 13, 12, 24 }
local fillOf = {}
for order, mark in FILL_ORDER do
	fillOf[mark] = order
end
for k = 1, 24 do
	local arcIndex = if k <= 12 then k else k - 12
	local theta = 35 + (arcIndex - 1) * 10
	if k > 12 then
		theta = -theta
	end
	add("Marks", "ContestantMark_" .. pad(k), faceOrigin(stagePoint(34, theta, 0)), nil, {
		AnchorType = "ContestantMark",
		Arc = if k <= 12 then "SL" else "SR",
		ArcIndex = arcIndex,
		BearingDeg = theta,
		FillOrder = fillOf[k],
	})
end

-- [5] Spots
local PZ = V(0, 0, 1)
add("Spots", "CenterSpot", facing(V(0, 0, 0), PZ), nil, { AnchorType = "Spot" })
add("Spots", "DuelSlot_A", facing(V(-5, 0, 2), PZ), nil, { AnchorType = "DuelSlot" })
add("Spots", "DuelSlot_B", facing(V(5, 0, 2), PZ), nil, { AnchorType = "DuelSlot" })
add("Spots", "FinaleMark_01", facing(V(0, 0, 2), PZ), nil, { AnchorType = "FinaleMark" })
add("Spots", "FinaleMark_02", facing(V(-6, 0, 2), PZ), nil, { AnchorType = "FinaleMark" })
add("Spots", "FinaleMark_03", facing(V(6, 0, 2), PZ), nil, { AnchorType = "FinaleMark" })
add("Spots", "HostMark", facing(V(0, 1.5, -43), PZ), nil, { AnchorType = "HostMark" })
add("Spots", "HostEntryMark", facing(V(0, 0, -54), PZ), nil, { AnchorType = "HostMark" })
add("Spots", "HostFinaleMark", facing(V(0, 0, -10), PZ), nil, { AnchorType = "HostMark" })

-- [6] Slots
for i = 1, 8 do
	add(
		"Slots",
		"UpstageSlot_" .. pad(i),
		facing(V(-24.5 + 7 * (i - 1), 0, -34), PZ),
		nil,
		{ AnchorType = "UpstageSlot", SlotIndex = i }
	)
end

-- [7] Regions
local function region(name, center, size, shape, extra)
	local attrs = { AnchorType = "Region", RegionShape = shape }
	for key, value in extra or {} do
		attrs[key] = value
	end
	add("Regions", name, CFrame.new(center), size, attrs)
end
region("Region_Deck", V(0, 6, -3), V(88, 12, 94), "DeckD", { HalfWidth = 44, UpstageZ = -50, ApronRadius = 44 })
region("Region_CenterSpot", V(0, 6, 0), V(28, 12, 28), "Cylinder", { Radius = 14 })
region("Region_InnerFloor", V(0, 6, 0), V(62, 12, 62), "Annulus", { InnerRadius = 14, OuterRadius = 31 })
region("Region_Ring", V(0, 6, 0), V(74, 12, 74), "Annulus", { InnerRadius = 31, OuterRadius = 37 })
region("Region_UpstageBay", V(0, 6, -39), V(52, 12, 18), "Box")
region("Region_Quadrant_USL", V(15.5, 6, -15.5), V(31, 12, 31), "Box", { ClipRadius = 31 })
region("Region_Quadrant_USR", V(-15.5, 6, -15.5), V(31, 12, 31), "Box", { ClipRadius = 31 })
region("Region_Quadrant_DSL", V(15.5, 6, 15.5), V(31, 12, 31), "Box", { ClipRadius = 31 })
region("Region_Quadrant_DSR", V(-15.5, 6, 15.5), V(31, 12, 31), "Box", { ClipRadius = 31 })
region("Region_HoldingRoom", V(-32, 7, -102), V(48, 14, 32), "Box")

-- [8] Lines (local X runs along the line; LookVector is the forward side)
local function line(name, mid, length, forward)
	add("Lines", name, facing(mid, forward), V(length, 0.2, 0.2), { AnchorType = "Line", LengthStuds = length })
end
line("Line_Upstage", V(0, 0, -38), 88, V(0, 0, 1))
line("Line_Downstage", V(0, 0, 36), 50.6, V(0, 0, -1))
line("Line_SL", V(42, 0, -18.5), 61, V(-1, 0, 0))
line("Line_SR", V(-42, 0, -18.5), 61, V(1, 0, 0))

-- [9] Ingress (waypoints face the next point)
local route = {
	{ "HoldingSpawn", V(-32, 0, -108) },
	{ "StageDoorMark", V(-44, 0, -88) },
	{ "WalkOnPath_01", V(-44, 0, -76) },
	{ "WalkOnPath_02", V(-58, 0, -64) },
	{ "WalkOnPath_03", V(-58, 0, -25) },
	{ "WalkOnPath_04", V(-50, 0, -25) },
	{ "StageEntryMark", V(-40, 0, -25) },
}
for i, step in route do
	local cf
	if step[1] == "HoldingSpawn" or step[1] == "StageDoorMark" then
		cf = facing(step[2], PZ)
	elseif step[1] == "StageEntryMark" then
		cf = facing(step[2], V(1, 0, 0))
	else
		cf = CFrame.lookAt(step[2], route[i + 1][2])
	end
	add("Ingress", step[1], cf, nil, { AnchorType = "Ingress", RouteIndex = i - 1 })
end

-- [10] Shots
local function physicalShot(name, body, target, fov, cameraRef, up)
	local pos = body + (target - body).Unit * 2
	add(
		"Shots",
		name,
		CFrame.lookAt(pos, target, up or V(0, 1, 0)),
		nil,
		{ AnchorType = "Shot", FieldOfView = fov, CameraRef = cameraRef }
	)
end
local function virtualShot(name, pos, target, fov)
	add("Shots", name, CFrame.lookAt(pos, target), nil, { AnchorType = "Shot", FieldOfView = fov, CameraRef = "" })
end
physicalShot("Shot_MasterWide", V(0, 9, 50), V(0, 6, -30), 55, "BroadcastCamera_01")
physicalShot("Shot_HostMedium", V(26, 2, 46), V(0, 6, -43), 14, "BroadcastCamera_02")
virtualShot("Shot_HostClose", V(0, 6, -30), V(0, 6.5, -43), 35)
physicalShot("Shot_ArcSL", V(-26, 2, 46), V(33, 3, 0), 45, "BroadcastCamera_03")
physicalShot("Shot_ArcSR", V(26, 2, 46), V(-33, 3, 0), 45, "BroadcastCamera_02")
physicalShot("Shot_AudienceReverse", V(30, 5, -53), V(0, 4, 66), 60, "BroadcastCamera_05")
physicalShot("Shot_Overhead", V(0, 42.5, 0), V(0, 0, 0), 70, "BroadcastCamera_07", V(0, 0, -1))
virtualShot("Shot_CenterDuel", V(0, 5, 22), V(0, 4, 2), 40)
virtualShot("Shot_UpstageBay", V(0, 8, 10), V(0, 5, -38), 60)
physicalShot("Shot_Finale", V(-42, 15, 31), V(0, 4, -4), 45, "BroadcastCamera_04")

local GROUPS = { "Marks", "Spots", "Slots", "Regions", "Lines", "Ingress", "Shots" }

---------------------------------------------------------------------------
-- Apply
---------------------------------------------------------------------------

local function sameCFrame(a, b)
	return (a.Position - b.Position).Magnitude < 1e-4
		and a.LookVector:Dot(b.LookVector) > 1 - 1e-6
		and a.UpVector:Dot(b.UpVector) > 1 - 1e-6
end

local function applyAnchor(folder, entry, stats)
	local p = folder:FindFirstChild(entry.name)
	if p and not p:IsA("Part") then
		error("[Studio9] " .. p:GetFullName() .. " is a " .. p.ClassName .. ", expected Part; STOP")
	end
	local created = p == nil
	if created then
		p = Instance.new("Part")
		p.Name = entry.name
	end
	local target = O * entry.cf
	local attrs = {
		ContractVersion = CONTRACT_VERSION,
		GeneratedBy = GENERATED_BY,
	}
	for key, value in entry.attrs do
		attrs[key] = value
	end

	local changed = created
		or not sameCFrame(p.CFrame, target)
		or (p.Size - entry.size).Magnitude > 1e-4
		or p.Anchored ~= true
		or p.CanCollide ~= false
		or p.CanTouch ~= false
		or p.CanQuery ~= false
		or p.Transparency ~= 1
		or p.CastShadow ~= false
		or #p:GetChildren() > 0
	for key, value in attrs do
		if p:GetAttribute(key) ~= value then
			changed = true
		end
	end
	for key in p:GetAttributes() do
		if attrs[key] == nil then
			changed = true
		end
	end

	if not changed then
		stats.unchanged += 1
		return
	end
	if #p:GetChildren() > 0 then
		error("[Studio9] Anchor " .. p:GetFullName() .. " has children; anchors must be empty; STOP")
	end
	p.Anchored = true
	p.CanCollide = false
	p.CanTouch = false
	p.CanQuery = false
	p.Transparency = 1
	p.CastShadow = false
	p.Size = entry.size
	p.CFrame = target
	for key in p:GetAttributes() do
		p:SetAttribute(key, nil)
	end
	for key, value in attrs do
		p:SetAttribute(key, value)
	end
	p.Parent = folder
	if created then
		stats.created += 1
	else
		stats.updated += 1
	end
end

local function run()
	local stats = { created = 0, updated = 0, unchanged = 0, removed = 0 }
	local anchors = studio9:FindFirstChild("Anchors")
	if not anchors then
		anchors = Instance.new("Folder")
		anchors.Name = "Anchors"
		anchors.Parent = studio9
	end
	assert(anchors:IsA("Folder"), "[Studio9] Studio9.Anchors must be a Folder")

	local expectedGroups = {}
	for _, g in GROUPS do
		expectedGroups[g] = true
	end
	for _, child in anchors:GetChildren() do
		if not expectedGroups[child.Name] or not child:IsA("Folder") then
			error("[Studio9] Foreign object in Anchors: " .. child:GetFullName() .. "; STOP")
		end
	end

	local byGroup = {}
	for _, entry in spec do
		byGroup[entry.group] = byGroup[entry.group] or {}
		byGroup[entry.group][entry.name] = entry
	end

	for _, g in GROUPS do
		local folder = anchors:FindFirstChild(g)
		if not folder then
			folder = Instance.new("Folder")
			folder.Name = g
			folder.Parent = anchors
		end
		for _, child in folder:GetChildren() do
			if not byGroup[g][child.Name] then
				if child:GetAttribute("GeneratedBy") == GENERATED_BY then
					child:Destroy()
					stats.removed += 1
				else
					error("[Studio9] Foreign object in Anchors." .. g .. ": " .. child.Name .. "; STOP")
				end
			end
		end
		for _, entry in spec do
			if entry.group == g then
				applyAnchor(folder, entry, stats)
			end
		end
	end
	return stats
end

local recording = ChangeHistoryService:TryBeginRecording("Studio9 Anchors " .. CONTRACT_VERSION)
local ok, result = pcall(run)
if recording then
	ChangeHistoryService:FinishRecording(
		recording,
		if ok then Enum.FinishRecordingOperation.Commit else Enum.FinishRecordingOperation.Cancel
	)
end
if not ok then
	error(result)
end

local summary = string.format(
	"[Studio9] Anchors %s: expected=%d created=%d updated=%d unchanged=%d removed=%d",
	CONTRACT_VERSION,
	#spec,
	result.created,
	result.updated,
	result.unchanged,
	result.removed
)
print(summary)
return summary
