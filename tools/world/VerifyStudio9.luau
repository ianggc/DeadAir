--!nocheck
-- VerifyStudio9.luau — READ-ONLY validator for the Studio 9 graybox.
--
-- Run through Studio MCP `execute_luau` (Edit mode) against "Studio9 Graybox.rbxl", or in a
-- blank place after "Insert from File" of world/exports/Studio9.rbxm (the import test; set
-- EXPECT_GRAYBOX_PLACE = false there). Makes no changes of any kind.
--
-- Re-derives every value from docs/world/STUDIO9_ANCHOR_CONTRACT.md (WP2-1) independently
-- of the build scripts. Tolerances: 0.05 studs, 0.5 degrees.

local EXPECT_GRAYBOX_PLACE = true
local CONTRACT_VERSION = "WP2-2"
local POS_TOL = 0.05
local ANG_TOL = math.cos(math.rad(0.5))

local ServerScriptService = game:GetService("ServerScriptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local StarterPlayer = game:GetService("StarterPlayer")
local ServerStorage = game:GetService("ServerStorage")
local Lighting = game:GetService("Lighting")

local V = Vector3.new
local pass, fail = 0, 0
local out = {}
local function check(ok, what)
	if ok then
		pass += 1
	else
		fail += 1
		table.insert(out, "FAIL " .. what)
	end
end
local function note(text)
	table.insert(out, "NOTE " .. text)
end
local function pad(n)
	return string.format("%02d", n)
end
local function near(a, b)
	return (a - b).Magnitude <= POS_TOL
end
local function fmt(v)
	return string.format("(%.2f, %.2f, %.2f)", v.X, v.Y, v.Z)
end

-- Place identity (informational in the import test).
if EXPECT_GRAYBOX_PLACE then
	check(game.Name == "Studio9 Graybox.rbxl" or game.Name == "Studio9 Graybox", "place name is " .. game.Name)
	check(ServerScriptService:FindFirstChild("Server") == nil, "ServerScriptService.Server absent (stripped)")
	check(ReplicatedStorage:FindFirstChild("Shared") == nil, "ReplicatedStorage.Shared absent")
	check(ReplicatedStorage:FindFirstChild("DeadAirRemotes") == nil, "ReplicatedStorage.DeadAirRemotes absent")
	local sps = StarterPlayer:FindFirstChild("StarterPlayerScripts")
	check(sps == nil or sps:FindFirstChild("Client") == nil, "StarterPlayerScripts.Client absent")
	check(workspace:FindFirstChild("Baseplate") == nil, "Workspace.Baseplate absent in graybox")
end

local studio9 = workspace:FindFirstChild("Studio9")
if not studio9 then
	local msg = "RESULT: FAIL — Workspace.Studio9 missing"
	print(msg)
	return msg
end

-- Structure --------------------------------------------------------------
local origin = studio9:FindFirstChild("Studio9Origin")
check(studio9:IsA("Model"), "Studio9 is a Model")
check(origin ~= nil and studio9.PrimaryPart == origin, "PrimaryPart is Studio9Origin")
local O = if origin then origin.CFrame else CFrame.new()
check(
	near(O.Position, V(0, 0, 0)) and O.LookVector:Dot(V(0, 0, -1)) > ANG_TOL,
	"Studio9Origin at world origin, identity"
)
for _, name in
	{
		"Shell",
		"Stage",
		"House",
		"ControlBooth",
		"Backstage",
		"HoldingRoom",
		"Broadcast",
		"LightRig",
		"Boundaries",
		"Anchors",
		"EventDressing",
	}
do
	check(studio9:FindFirstChild(name) ~= nil, "Studio9." .. name .. " exists")
end
local evd = studio9:FindFirstChild("EventDressing")
check(evd ~= nil and #evd:GetChildren() == 0, "EventDressing is empty at rest")
check(studio9:GetAttribute("LayoutVersion") == CONTRACT_VERSION, "Studio9 LayoutVersion is " .. CONTRACT_VERSION)
local kit = ServerStorage:FindFirstChild("Studio9Kit")
if EXPECT_GRAYBOX_PLACE then
	check(kit ~= nil and kit:GetAttribute("ContractVersion") == CONTRACT_VERSION, "Studio9Kit ContractVersion")
end

-- Anchors (independent derivation) --------------------------------------
local expected = {} -- path -> { pos, look, up?, size, attrs }
local function exp(group, name, pos, look, size, attrs, up)
	attrs.ContractVersion = CONTRACT_VERSION
	attrs.GeneratedBy = "BuildStudio9Anchors"
	expected[group .. "." .. name] = { pos = pos, look = look, up = up, size = size or V(1, 1, 1), attrs = attrs }
end
local function toOrigin(p)
	return V(-p.X, 0, -p.Z).Unit
end
local fill = {}
for order, mark in { 6, 18, 7, 19, 5, 17, 8, 20, 4, 16, 9, 21, 3, 15, 10, 22, 2, 14, 11, 23, 1, 13, 12, 24 } do
	fill[mark] = order
end
for k = 1, 24 do
	local side = if k <= 12 then 1 else -1
	local idx = if k <= 12 then k else k - 12
	local deg = 35 + 10 * (idx - 1)
	local t = math.rad(deg)
	local p = V(side * 34 * math.sin(t), 0, -34 * math.cos(t))
	exp("Marks", "ContestantMark_" .. pad(k), p, toOrigin(p), nil, {
		AnchorType = "ContestantMark",
		Arc = if side == 1 then "SL" else "SR",
		ArcIndex = idx,
		BearingDeg = side * deg,
		FillOrder = fill[k],
	})
end
local PZ = V(0, 0, 1)
exp("Spots", "CenterSpot", V(0, 0, 0), PZ, nil, { AnchorType = "Spot" })
exp("Spots", "DuelSlot_A", V(-5, 0, 2), PZ, nil, { AnchorType = "DuelSlot" })
exp("Spots", "DuelSlot_B", V(5, 0, 2), PZ, nil, { AnchorType = "DuelSlot" })
exp("Spots", "FinaleMark_01", V(0, 0, 2), PZ, nil, { AnchorType = "FinaleMark" })
exp("Spots", "FinaleMark_02", V(-6, 0, 2), PZ, nil, { AnchorType = "FinaleMark" })
exp("Spots", "FinaleMark_03", V(6, 0, 2), PZ, nil, { AnchorType = "FinaleMark" })
exp("Spots", "HostMark", V(0, 1.5, -43), PZ, nil, { AnchorType = "HostMark" })
exp("Spots", "HostEntryMark", V(0, 0, -54), PZ, nil, { AnchorType = "HostMark" })
exp("Spots", "HostFinaleMark", V(0, 0, -10), PZ, nil, { AnchorType = "HostMark" })
for i = 1, 8 do
	exp("Slots", "UpstageSlot_" .. pad(i), V(-24.5 + 7 * (i - 1), 0, -34), PZ, nil, {
		AnchorType = "UpstageSlot",
		SlotIndex = i,
	})
end
local NZ = V(0, 0, -1)
local function reg(name, c, s, shape, extra)
	local a = { AnchorType = "Region", RegionShape = shape }
	for k, v in extra or {} do
		a[k] = v
	end
	exp("Regions", name, c, NZ, s, a)
end
reg("Region_Deck", V(0, 6, -3), V(88, 12, 94), "DeckD", { HalfWidth = 44, UpstageZ = -50, ApronRadius = 44 })
reg("Region_CenterSpot", V(0, 6, 0), V(28, 12, 28), "Cylinder", { Radius = 14 })
reg("Region_InnerFloor", V(0, 6, 0), V(62, 12, 62), "Annulus", { InnerRadius = 14, OuterRadius = 31 })
reg("Region_Ring", V(0, 6, 0), V(74, 12, 74), "Annulus", { InnerRadius = 31, OuterRadius = 37 })
reg("Region_UpstageBay", V(0, 6, -39), V(52, 12, 18), "Box")
reg("Region_Quadrant_USL", V(15.5, 6, -15.5), V(31, 12, 31), "Box", { ClipRadius = 31 })
reg("Region_Quadrant_USR", V(-15.5, 6, -15.5), V(31, 12, 31), "Box", { ClipRadius = 31 })
reg("Region_Quadrant_DSL", V(15.5, 6, 15.5), V(31, 12, 31), "Box", { ClipRadius = 31 })
reg("Region_Quadrant_DSR", V(-15.5, 6, 15.5), V(31, 12, 31), "Box", { ClipRadius = 31 })
reg("Region_HoldingRoom", V(-32, 7, -102), V(48, 14, 32), "Box")
exp("Lines", "Line_Upstage", V(0, 0, -38), PZ, V(88, 0.2, 0.2), { AnchorType = "Line", LengthStuds = 88 })
exp("Lines", "Line_Downstage", V(0, 0, 36), NZ, V(50.6, 0.2, 0.2), { AnchorType = "Line", LengthStuds = 50.6 })
exp("Lines", "Line_SL", V(42, 0, -18.5), V(-1, 0, 0), V(61, 0.2, 0.2), { AnchorType = "Line", LengthStuds = 61 })
exp("Lines", "Line_SR", V(-42, 0, -18.5), V(1, 0, 0), V(61, 0.2, 0.2), { AnchorType = "Line", LengthStuds = 61 })
local pts = {
	V(-32, 0, -108),
	V(-44, 0, -88),
	V(-44, 0, -76),
	V(-58, 0, -64),
	V(-58, 0, -25),
	V(-50, 0, -25),
	V(-40, 0, -25),
}
local names = {
	"HoldingSpawn",
	"StageDoorMark",
	"WalkOnPath_01",
	"WalkOnPath_02",
	"WalkOnPath_03",
	"WalkOnPath_04",
	"StageEntryMark",
}
for i = 1, 7 do
	local look = if i <= 2 then PZ elseif i == 7 then V(1, 0, 0) else (pts[i + 1] - pts[i]).Unit
	exp("Ingress", names[i], pts[i], look, nil, { AnchorType = "Ingress", RouteIndex = i - 1 })
end
local function shot(name, pos, target, fov, ref, physical, up)
	local p = if physical then pos + (target - pos).Unit * 2 else pos
	exp("Shots", name, p, (target - p).Unit, nil, { AnchorType = "Shot", FieldOfView = fov, CameraRef = ref }, up)
end
shot("Shot_MasterWide", V(0, 9, 50), V(0, 6, -30), 55, "BroadcastCamera_01", true)
shot("Shot_HostMedium", V(26, 2, 46), V(0, 6, -43), 14, "BroadcastCamera_02", true)
shot("Shot_HostClose", V(0, 6, -30), V(0, 6.5, -43), 35, "", false)
shot("Shot_ArcSL", V(-26, 2, 46), V(33, 3, 0), 45, "BroadcastCamera_03", true)
shot("Shot_ArcSR", V(26, 2, 46), V(-33, 3, 0), 45, "BroadcastCamera_02", true)
shot("Shot_AudienceReverse", V(30, 5, -53), V(0, 4, 66), 60, "BroadcastCamera_05", true)
shot("Shot_Overhead", V(0, 42.5, 0), V(0, 0, 0), 70, "BroadcastCamera_07", true, V(0, 0, -1))
shot("Shot_CenterDuel", V(0, 5, 22), V(0, 4, 2), 40, "", false)
shot("Shot_UpstageBay", V(0, 8, 10), V(0, 5, -38), 60, "", false)
shot("Shot_Finale", V(-42, 15, 31), V(0, 4, -4), 45, "BroadcastCamera_04", true)

local groupCounts = { Marks = 24, Spots = 9, Slots = 8, Regions = 10, Lines = 4, Ingress = 7, Shots = 10 }
local anchors = studio9:FindFirstChild("Anchors")
local seen, anchorTotal = {}, 0
if anchors then
	for _, g in anchors:GetChildren() do
		check(groupCounts[g.Name] ~= nil and g:IsA("Folder"), "Anchors child is a known group Folder: " .. g.Name)
		check(#g:GetChildren() == (groupCounts[g.Name] or -1), "Anchors." .. g.Name .. " count " .. #g:GetChildren())
		for _, a in g:GetChildren() do
			anchorTotal += 1
			local key = g.Name .. "." .. a.Name
			local e = expected[key]
			seen[key] = true
			check(e ~= nil, "no unexpected anchor " .. key)
			if e and a:IsA("Part") then
				local lcf = O:ToObjectSpace(a.CFrame)
				check(near(lcf.Position, e.pos), key .. " position " .. fmt(lcf.Position) .. " vs " .. fmt(e.pos))
				check(lcf.LookVector:Dot(e.look) >= ANG_TOL, key .. " facing")
				if e.up then
					check(lcf.UpVector:Dot(e.up) >= ANG_TOL, key .. " up vector")
				end
				check(near(a.Size, e.size), key .. " size " .. fmt(a.Size))
				check(
					a.Anchored and not a.CanCollide and not a.CanTouch and not a.CanQuery,
					key .. " anchored/non-colliding/non-query"
				)
				check(a.Transparency == 1 and not a.CastShadow, key .. " invisible, no shadow")
				check(#a:GetChildren() == 0, key .. " has no children")
				local n = 0
				for attr, value in a:GetAttributes() do
					n += 1
					local want = e.attrs[attr]
					local okAttr = if type(want) == "number" and type(value) == "number"
						then math.abs(want - value) < 1e-6
						else want == value
					check(okAttr, key .. " attribute " .. attr .. "=" .. tostring(value))
				end
				local wantN = 0
				for _ in e.attrs do
					wantN += 1
				end
				check(n == wantN, key .. " attribute count " .. n .. " vs " .. wantN)
			elseif e then
				check(false, key .. " is a Part")
			end
		end
	end
end
for key in expected do
	check(seen[key] == true, "anchor present " .. key)
end
check(anchorTotal == 72, "anchor total " .. anchorTotal .. " == 72")

-- Seat slots (contract section 11) -----------------------------------------
local seatTotal = 0
local banks = studio9:FindFirstChild("House") and studio9.House:FindFirstChild("SeatBanks")
check(banks ~= nil, "House.SeatBanks exists")
if banks then
	check(#banks:GetChildren() == 18, "18 seat banks")
	for row = 1, 6 do
		local r = 58 + 3 * (row - 1)
		local y = -3 + 2 * (row - 1)
		local a = math.deg(2 / r)
		local pitch = math.deg(2.5 / r)
		for _, s in { { "HL", -50, -17 - a }, { "C", -17 + a, 17 - a }, { "HR", 17 + a, 50 } } do
			local span = s[3] - s[2]
			local count = math.floor(r * math.rad(span) / 2.5)
			local bankName = "SeatBank_" .. s[1] .. "_Row" .. pad(row)
			local bank = banks:FindFirstChild(bankName)
			local strip = bank and bank:FindFirstChild("SeatStrip")
			check(strip ~= nil, bankName .. ".SeatStrip exists")
			if strip then
				check(bank:GetAttribute("SeatCount") == count, bankName .. " SeatCount " .. count)
				local slots = 0
				for _, att in strip:GetChildren() do
					if att:IsA("Attachment") then
						slots += 1
					end
				end
				check(slots == count, bankName .. " slot count " .. slots .. " vs " .. count)
				seatTotal += slots
				local start = s[2] + (span - count * pitch) / 2
				for k = 1, count do
					local att = strip:FindFirstChild("SeatSlot_" .. pad(k))
					local psi = math.rad(start + (k - 0.5) * pitch)
					local want = V(r * math.sin(psi), y, r * math.cos(psi))
					check(
						att ~= nil and near(O:PointToObjectSpace(att.WorldPosition), want),
						bankName .. ".SeatSlot_" .. pad(k) .. " position"
					)
				end
			end
		end
	end
end
check(seatTotal == 247, "seat total " .. seatTotal .. " == 247")

-- Named references (contract section 11) ---------------------------------
local screens = studio9:FindFirstChild("Broadcast") and studio9.Broadcast:FindFirstChild("Screens")
local screenSpec = {
	Screen_Main = { V(0, 24, -49.7), V(32, 18, 0.2), V(0, 0, 1) },
	Screen_FlankSL = { V(38, 16, -46), V(16, 9, 0.2), V(-38, 0, 46).Unit },
	Screen_FlankSR = { V(-38, 16, -46), V(16, 9, 0.2), V(38, 0, 46).Unit },
	Screen_Reverse = { V(0, 30, 77.7), V(32, 18, 0.2), V(0, 0, -1) },
}
check(screens ~= nil and #screens:GetChildren() == 4, "exactly 4 primary screens")
for name, s in screenSpec do
	local surface = screens and screens:FindFirstChild(name) and screens[name]:FindFirstChild("ScreenSurface")
	check(surface ~= nil, name .. ".ScreenSurface exists")
	if surface then
		check(near(O:PointToObjectSpace(surface.Position), s[1]), name .. " position")
		check(near(surface.Size, s[2]), name .. " size")
		check(surface.CFrame.LookVector:Dot(s[3]) >= ANG_TOL, name .. " faces viewers")
		check(surface:GetAttribute("ScreenId") == name, name .. " ScreenId")
		local gui = surface:FindFirstChildOfClass("SurfaceGui")
		check(gui ~= nil and gui.Face == Enum.NormalId.Front, name .. " SurfaceGui on Front")
	end
end
for _, path in
	{
		{ "Boundaries", "Boundary_EntryGap" },
		{ "HoldingRoom", "StageDoor" },
	}
do
	local p = studio9:FindFirstChild(path[1]) and studio9[path[1]]:FindFirstChild(path[2])
	check(p ~= nil and p:GetAttribute("Toggleable") == true, path[2] .. " toggle point")
end
local curtain = studio9:FindFirstChild("Stage")
	and studio9.Stage:FindFirstChild("SetWall")
	and studio9.Stage.SetWall:FindFirstChild("HostPortalCurtain")
check(curtain ~= nil and curtain:GetAttribute("Toggleable") == true, "HostPortalCurtain toggle point")

-- Key geometry (architecture section 4) ------------------------------------
local function geo(pathParts, center, size)
	local node = studio9
	for _, n in pathParts do
		node = node and node:FindFirstChild(n)
	end
	local label = table.concat(pathParts, ".")
	check(node ~= nil and node:IsA("BasePart"), label .. " exists")
	if node and node:IsA("BasePart") then
		check(near(O:PointToObjectSpace(node.Position), center), label .. " centre " .. fmt(node.Position))
		if size then
			check(near(node.Size, size), label .. " size " .. fmt(node.Size))
		end
	end
end
geo({ "Stage", "Deck", "DeckUpstage" }, V(0, -2, -25), V(88, 4, 50))
geo({ "Stage", "Deck", "DeckApron" }, V(0, -2, 0), V(4, 88, 88))
geo({ "Stage", "HostPlatform", "HostRiser" }, V(0, 0.75, -44), V(14, 1.5, 8))
geo({ "Shell", "HouseFloor" }, V(0, -5, 2), V(152, 2, 164))
geo({ "Shell", "WallSL" }, V(77, 25, 2))
geo({ "Shell", "WallSR" }, V(-77, 25, 2))
geo({ "Shell", "WallDownstage" }, V(0, 25, 85))
geo(
	{ "ControlBooth", "BoothGlass" },
	V(69 * math.sin(math.rad(62)), 23.5, 69 * math.cos(math.rad(62))),
	V(14, 4.5, 0.2)
)
geo({ "HoldingRoom", "HoldingFloor" }, V(-32, -0.5, -102))
-- WP2-2: the master-wide prop body sits at Y 9 so the lens clears the 2.5-high footlight trough.
geo({ "Broadcast", "Cameras", "BroadcastCamera_01", "Body" }, V(0, 9, 50), V(2, 2, 3))
-- The footlight trough is unchanged by WP2-2 (owner direction): segment 07 centre at psi 7.5°, r 43.5, 2.5 high.
geo(
	{ "Stage", "Deck", "FootlightTrough_07" },
	V(43.5 * math.sin(math.rad(7.5)), 1.25, 43.5 * math.cos(math.rad(7.5))),
	nil
)
do
	local trough = studio9:FindFirstChild("Stage") and studio9.Stage.Deck:FindFirstChild("FootlightTrough_07")
	check(trough ~= nil and math.abs(trough.Size.Y - 2.5) < 1e-3, "FootlightTrough height 2.5 (unchanged)")
end
local ring = studio9:FindFirstChild("Stage") and studio9.Stage:FindFirstChild("ContestantRing")
check(ring ~= nil and #ring:GetChildren() == 24, "24 mark discs")
local booth = studio9:FindFirstChild("ControlBooth")
if booth then
	local maxX = -math.huge
	for _, d in booth:GetDescendants() do
		if d:IsA("BasePart") then
			local cf, s = d.CFrame, d.Size / 2
			for _, sx in { -1, 1 } do
				for _, sz in { -1, 1 } do
					maxX = math.max(maxX, (cf * V(sx * s.X, 0, sz * s.Z)).X)
				end
			end
		end
	end
	check(maxX <= 76, string.format("control booth stays inside shell (max X %.2f <= 76)", maxX))
end

-- Global rules --------------------------------------------------------------
local FORBIDDEN = { Part = true, Model = true, Folder = true, Union = true, MeshPart = true }
local classes, partCount = {}, 0
local function sweep(root, label)
	if not root then
		return
	end
	for _, d in root:GetDescendants() do
		classes[d.ClassName] = (classes[d.ClassName] or 0) + 1
		check(not d:IsA("LuaSourceContainer"), label .. " contains no scripts: " .. d:GetFullName())
		check(not FORBIDDEN[d.Name], "forbidden name: " .. d:GetFullName())
		if d:IsA("BasePart") then
			partCount += 1
			check(d.Anchored, "anchored: " .. d:GetFullName())
		end
	end
end
sweep(studio9, "Studio9")
sweep(ServerStorage:FindFirstChild("Studio9Kit"), "Studio9Kit")
sweep(workspace:FindFirstChild("Studio9_ScaleTest"), "Studio9_ScaleTest")
local bounds = studio9:FindFirstChild("Boundaries")
if bounds then
	for _, b in bounds:GetChildren() do
		check(string.sub(b.Name, 1, 9) == "Boundary_", "boundary naming " .. b.Name)
		check(b:IsA("BasePart") and b.Transparency == 1 and b.CanCollide, b.Name .. " invisible and colliding")
		-- Every boundary top must sit at Y >= 14 (jump 7.2 + auto-step margin); lower tops became perches in WP2.
		if b:IsA("BasePart") then
			local top = O:PointToObjectSpace(b.Position).Y + b.Size.Y / 2
			check(top >= 14 - 1e-3, string.format("%s top Y %.2f >= 14", b.Name, top))
		end
	end
end

-- Report ----------------------------------------------------------------------
local top = {}
for _, c in workspace:GetChildren() do
	table.insert(top, c.Name .. ":" .. c.ClassName)
end
note("Workspace children: " .. table.concat(top, ", "))
-- Some Lighting properties need a capability the MCP context lacks; read each defensively.
local function readLighting(prop)
	local ok, value = pcall(function()
		return Lighting[prop]
	end)
	return if ok then tostring(value) else "<unreadable>"
end
note(
	string.format(
		"Lighting (read-only): Technology=%s Ambient=%s Brightness=%s",
		readLighting("Technology"),
		readLighting("Ambient"),
		readLighting("Brightness")
	)
)
local classList = {}
for className, n in classes do
	table.insert(classList, className .. "=" .. n)
end
table.sort(classList)
note("Studio9 BaseParts=" .. partCount .. "; classes: " .. table.concat(classList, ", "))

local result = string.format("RESULT: %s — %d passed, %d failed", if fail == 0 then "PASS" else "FAIL", pass, fail)
table.insert(out, 1, result)
local report = table.concat(out, "\n")
print(report)
return report
