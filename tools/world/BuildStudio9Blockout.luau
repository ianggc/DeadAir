--!nocheck
-- BuildStudio9Blockout.luau — WP2 graybox seed geometry for Studio 9.
--
-- Run ONLY through Studio MCP `execute_luau`, in Edit mode, against the unsynced
-- "Studio9 Graybox.rbxl" place, after verifying it is the only open Studio instance.
-- Never Rojo-mapped. Creates no Script, LocalScript or ModuleScript instances.
--
-- Sources of truth: docs/world/STUDIO9_WORLD_ARCHITECTURE.md (frozen WP2 hypothesis)
-- and docs/world/STUDIO9_ANCHOR_CONTRACT.md (WP2-1). Anchors are NOT built here;
-- run BuildStudio9Anchors.luau afterwards, then VerifyStudio9.luau.
--
-- MODE "Blockout": builds Workspace.Studio9 (refuses if it already exists) and
--   ServerStorage.Studio9Kit. REBUILD = true (owner approval required) replaces Studio9.
-- MODE "ScaleTest": (re)creates Workspace.Studio9_ScaleTest block dummies on the anchors.
--   Validation-only; never exported.

local MODE = "Blockout" -- "Blockout" | "ScaleTest"
local REBUILD = false -- owner approval required before setting true
local CONTRACT_VERSION = "WP2-2"
local GENERATED_BY = "BuildStudio9Blockout"

local ChangeHistoryService = game:GetService("ChangeHistoryService")
local ServerStorage = game:GetService("ServerStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local StarterPlayer = game:GetService("StarterPlayer")

-- Safety guards: this must be the stripped graybox copy, never the main place.
assert(
	game.Name == "Studio9 Graybox.rbxl" or game.Name == "Studio9 Graybox",
	"[Studio9] Refusing to run: place is '" .. game.Name .. "', expected 'Studio9 Graybox.rbxl'"
)
assert(ServerScriptService:FindFirstChild("Server") == nil, "[Studio9] Refusing: gameplay code present (not stripped)")
assert(ReplicatedStorage:FindFirstChild("Shared") == nil, "[Studio9] Refusing: ReplicatedStorage.Shared present")
local starterScripts = StarterPlayer:FindFirstChild("StarterPlayerScripts")
assert(
	starterScripts == nil or starterScripts:FindFirstChild("Client") == nil,
	"[Studio9] Refusing: StarterPlayerScripts.Client present"
)

local V = Vector3.new
local function rgb(r, g, b)
	return Color3.fromRGB(r, g, b)
end

-- Graybox colour coding. Approved palette tokens where they carry meaning;
-- Phosphor Green is deliberately unused (reserved for signal abnormalities).
local C = {
	Ink = rgb(23, 19, 31),
	Cream = rgb(246, 238, 221),
	Red = rgb(200, 48, 43),
	Gold = rgb(233, 169, 42),
	HouseFloor = rgb(60, 58, 66),
	Deck = rgb(120, 118, 125),
	DiscField = rgb(140, 136, 145),
	Backstage = rgb(70, 68, 74),
	Tier = rgb(90, 86, 96),
	Seat = rgb(150, 40, 40),
	Timber = rgb(150, 120, 90),
	Equipment = rgb(40, 40, 45),
	Screen = rgb(10, 10, 12),
	Housing = rgb(30, 30, 34),
	HoldingFloor = rgb(110, 105, 100),
	HoldingWall = rgb(150, 145, 140),
	Figure = rgb(90, 90, 95),
	Dummy = rgb(200, 195, 185),
}

local INVISIBLE = { Transparency = 1, CanCollide = false, CanTouch = false, CanQuery = false, CastShadow = false }
local VISUAL = { CanCollide = false, CanTouch = false } -- visible, non-colliding

---------------------------------------------------------------------------
-- Helpers
---------------------------------------------------------------------------

local function new(className, parent, name, attributes)
	local inst = Instance.new(className)
	inst.Name = name
	if attributes then
		for key, value in attributes do
			inst:SetAttribute(key, value)
		end
	end
	inst.Parent = parent
	return inst
end

local function part(parent, name, size, cf, color, props)
	local p = Instance.new("Part")
	p.Name = name
	p.Anchored = true
	p.Size = size
	p.CFrame = cf
	p.Color = color
	p.Material = Enum.Material.SmoothPlastic
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	if props then
		-- CanQuery can only be false once CanCollide is false, so apply CanCollide first.
		if props.CanCollide ~= nil then
			p.CanCollide = props.CanCollide
		end
		for key, value in props do
			p[key] = value
		end
	end
	p.Parent = parent
	return p
end

-- Axis-aligned box from two opposite corners.
local function box(parent, name, a, b, color, props)
	local lo = V(math.min(a.X, b.X), math.min(a.Y, b.Y), math.min(a.Z, b.Z))
	local hi = V(math.max(a.X, b.X), math.max(a.Y, b.Y), math.max(a.Z, b.Z))
	return part(parent, name, hi - lo, CFrame.new((lo + hi) / 2), color, props)
end

-- Vertical-axis disc (Roblox cylinders run along local X, so roll 90 degrees).
local function disc(parent, name, x, z, diameter, bottomY, topY, color, props)
	local p = part(
		parent,
		name,
		V(topY - bottomY, diameter, diameter),
		CFrame.new(x, (bottomY + topY) / 2, z) * CFrame.Angles(0, 0, math.rad(90)),
		color,
		props
	)
	p.Shape = Enum.PartType.Cylinder
	return p
end

-- Stage bearing theta: from upstage (-Z) toward +X.
local function stagePoint(r, thetaDeg, y)
	local t = math.rad(thetaDeg)
	return V(r * math.sin(t), y, -r * math.cos(t))
end

-- House bearing psi: from downstage (+Z) toward +X.
local function housePoint(r, psiDeg, y)
	local p = math.rad(psiDeg)
	return V(r * math.sin(p), y, r * math.cos(p))
end

local function faceOrigin(pos)
	return CFrame.lookAt(pos, V(0, pos.Y, 0))
end

-- Radial wedge approximated by a box (house bearing), spanning r0..r1, psi0..psi1, y0..y1.
local function arcSegment(parent, name, r0, r1, psi0, psi1, y0, y1, color, props)
	local halfSpan = math.rad(psi1 - psi0) / 2
	local width = 2 * r1 * math.sin(halfSpan) + 0.05
	local pos = housePoint((r0 + r1) / 2, (psi0 + psi1) / 2, (y0 + y1) / 2)
	return part(parent, name, V(width, y1 - y0, r1 - r0), faceOrigin(pos), color, props)
end

-- Beam of square section between two points.
local function beam(parent, name, a, b, thickness, color, props)
	local length = (b - a).Magnitude
	-- A vertical beam is parallel to the default up vector; use +Z as up for those.
	local up = if math.abs((b - a).Unit.Y) > 0.99 then V(0, 0, 1) else V(0, 1, 0)
	return part(parent, name, V(thickness, thickness, length), CFrame.lookAt((a + b) / 2, b, up), color, props)
end

local function pad(n)
	return string.format("%02d", n)
end

local function label(surfacePart, face, text, textColor, background)
	local gui = Instance.new("SurfaceGui")
	gui.Name = "LabelGui"
	gui.Face = face
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = 20
	gui.LightInfluence = 0
	local text_ = Instance.new("TextLabel")
	text_.Name = "LabelText"
	text_.Size = UDim2.fromScale(1, 1)
	text_.BackgroundColor3 = background or C.Screen
	text_.BackgroundTransparency = if background then 0 else 1
	text_.TextColor3 = textColor
	text_.TextScaled = true
	text_.Font = Enum.Font.GothamBold
	text_.Text = text
	text_.Parent = gui
	gui.Parent = surfacePart
	return gui
end

---------------------------------------------------------------------------
-- Blockout
---------------------------------------------------------------------------

local function buildShell(root)
	local shell = new("Model", root, "Shell")
	box(shell, "HouseFloor", V(-76, -6, -80), V(76, -4, 84), C.HouseFloor)
	box(shell, "BackstageFloor", V(-76, -4, -80), V(76, 0, -50), C.Backstage)
	box(shell, "WingFloorSL", V(44, -4, -50), V(76, 0, 0), C.Backstage)
	box(shell, "WingFloorSR", V(-76, -4, -50), V(-44, 0, 0), C.Backstage)
	box(shell, "WallSL", V(76, -6, -82), V(78, 56, 86), C.Ink)
	box(shell, "WallSR", V(-78, -6, -82), V(-76, 56, 86), C.Ink)
	box(shell, "WallDownstage", V(-76, -6, 84), V(76, 56, 86), C.Ink)
	-- Upstage shell wall with the 6 x 10 stage-door opening at X -47..-41.
	box(shell, "WallUpstage_SR", V(-76, -6, -82), V(-47, 56, -80), C.Ink)
	box(shell, "WallUpstage_SL", V(-41, -6, -82), V(76, 56, -80), C.Ink)
	box(shell, "WallUpstage_DoorSill", V(-47, -6, -82), V(-41, 0, -80), C.Ink)
	box(shell, "WallUpstage_DoorHeader", V(-47, 10, -82), V(-41, 56, -80), C.Ink)
	box(shell, "Roof", V(-78, 56, -82), V(78, 58, 86), C.Ink)

	local grid = new("Model", shell, "Grid")
	for i, z in { -44, -28, -12, 4, 20, 36 } do
		box(grid, "GridBeamX_" .. pad(i), V(-44, 44, z - 0.5), V(44, 45, z + 0.5), C.Equipment)
	end
	for i, x in { -40, -24, -8, 8, 24, 40 } do
		box(grid, "GridBeamZ_" .. pad(i), V(x - 0.5, 44, -50), V(x + 0.5, 45, 44), C.Equipment)
	end
end

local function buildStage(root)
	local stage = new("Model", root, "Stage")

	local deck = new("Model", stage, "Deck")
	box(deck, "DeckUpstage", V(-44, -4, -50), V(44, 0, 0), C.Deck)
	disc(deck, "DeckApron", 0, 0, 88, -4, 0, C.Deck)
	disc(deck, "DiscTrim", 0, 0, 81, 0, 0.1, C.Gold, VISUAL)
	disc(deck, "DiscField", 0, 0, 79, 0.1, 0.12, C.DiscField, VISUAL)
	disc(deck, "Medallion", 0, 0, 28, 0.12, 0.14, C.Cream, VISUAL)
	local glyph = part(deck, "NineGlyph", V(16, 0.05, 16), CFrame.new(0, 0.165, 0), C.Gold, INVISIBLE)
	label(glyph, Enum.NormalId.Top, "9", C.Gold)
	for i = 1, 12 do
		arcSegment(deck, "FootlightTrough_" .. pad(i), 43, 44, -90 + (i - 1) * 15, -90 + i * 15, 0, 2.5, C.Gold)
	end

	local ring = new("Model", stage, "ContestantRing")
	for k = 1, 24 do
		local arcIndex = if k <= 12 then k else k - 12
		local theta = 35 + (arcIndex - 1) * 10
		if k > 12 then
			theta = -theta
		end
		local p = stagePoint(34, theta, 0)
		local mark = disc(ring, "MarkDisc_" .. pad(k), p.X, p.Z, 4, 0.14, 0.16, C.Cream, VISUAL)
		mark:SetAttribute("MarkIndex", k)
	end

	local host = new("Model", stage, "HostPlatform")
	box(host, "HostRiser", V(-7, 0, -48), V(7, 1.5, -40), C.Red)
	box(host, "HostStepFront", V(-7, 0, -40), V(7, 0.75, -38.5), C.Red)
	box(host, "HostStepRear", V(-3, 0, -49.5), V(3, 0.75, -48), C.Red)

	local wall = new("Model", stage, "SetWall")
	box(wall, "SetWallPanel_01", V(-44, 0, -52), V(-33, 40, -50), C.Cream)
	box(wall, "PortHeaderSR", V(-33, 10, -52), V(-27, 40, -50), C.Cream)
	box(wall, "SetWallPanel_02", V(-27, 0, -52), V(-3, 40, -50), C.Cream)
	box(wall, "PortalHeader", V(-3, 10, -52), V(3, 40, -50), C.Cream)
	box(wall, "SetWallPanel_03", V(3, 0, -52), V(27, 40, -50), C.Cream)
	box(wall, "PortHeaderSL", V(27, 10, -52), V(33, 40, -50), C.Cream)
	box(wall, "SetWallPanel_04", V(33, 0, -52), V(44, 40, -50), C.Cream)
	local curtain = box(wall, "HostPortalCurtain", V(-3, 0, -51.25), V(3, 10, -50.75), C.Red)
	curtain:SetAttribute("Toggleable", true)
	curtain:SetAttribute("DefaultEnabled", true)
	box(wall, "ArchLegSR", V(-20, 0, -50), V(-18, 38, -48.5), C.Gold)
	box(wall, "ArchLegSL", V(18, 0, -50), V(20, 38, -48.5), C.Gold)
	box(wall, "ArchHeader", V(-20, 36, -50), V(20, 38, -48.5), C.Gold)
	-- Camera-port niches behind the wall (the cameras never stand on the deck).
	for _, side in { { "SL", 1 }, { "SR", -1 } } do
		local s = side[2]
		box(wall, "PortNicheBack" .. side[1], V(s * 26.5, 0, -56.5), V(s * 33.5, 10, -56), C.Ink)
		box(wall, "PortNicheCheekA" .. side[1], V(s * 26.5, 0, -56), V(s * 27, 10, -52), C.Ink)
		box(wall, "PortNicheCheekB" .. side[1], V(s * 33, 0, -56), V(s * 33.5, 10, -52), C.Ink)
		box(wall, "PortNicheRoof" .. side[1], V(s * 26.5, 10, -56.5), V(s * 33.5, 10.5, -52), C.Ink)
	end
	-- The back of the set is built from the start so it can be revealed later.
	for i, x in { -36, -24, -12, 12, 24, 36 } do
		beam(wall, "FlatBrace_" .. pad(i), V(x, 0, -60), V(x, 30, -52), 0.8, C.Timber)
	end
end

local function buildHouse(root)
	local house = new("Model", root, "House")
	local bowl = new("Model", house, "Bowl")
	for i = 1, 10 do
		arcSegment(bowl, "HouseRail_" .. pad(i), 55.5, 56.5, -50 + (i - 1) * 10, -50 + i * 10, -4, -1, C.Ink)
	end
	for row = 1, 6 do
		local r = 58 + 3 * (row - 1)
		local y = -3 + 2 * (row - 1)
		for seg = 1, 20 do
			local name = "Tier_Row" .. pad(row) .. "_Seg" .. pad(seg)
			arcSegment(bowl, name, r - 1.5, r + 1.5, -50 + (seg - 1) * 5, -50 + seg * 5, -4, y, C.Tier)
		end
	end
	for seg = 1, 20 do
		local a, b = -50 + (seg - 1) * 5, -50 + seg * 5
		arcSegment(bowl, "RearAisle_Seg" .. pad(seg), 74.5, 78, a, b, -4, 9, C.Tier)
		arcSegment(bowl, "BackWall_Seg" .. pad(seg), 78, 80, a, b, -4, 24, C.Ink)
	end

	-- Seat banks: geometry plus SeatSlot attachments (presentation data; contract §11).
	local banks = new("Folder", house, "SeatBanks")
	for row = 1, 6 do
		local r = 58 + 3 * (row - 1)
		local y = -3 + 2 * (row - 1)
		local aisleHalf = math.deg(2 / r)
		local pitchDeg = math.deg(2.5 / r)
		local sections = {
			{ "HL", -50, -17 - aisleHalf },
			{ "C", -17 + aisleHalf, 17 - aisleHalf },
			{ "HR", 17 + aisleHalf, 50 },
		}
		for _, section in sections do
			local id, psi0, psi1 = section[1], section[2], section[3]
			local span = psi1 - psi0
			local count = math.floor(r * math.rad(span) / 2.5)
			local bank = new("Model", banks, "SeatBank_" .. id .. "_Row" .. pad(row), {
				Section = id,
				Row = row,
				SeatCount = count,
				RadiusStuds = r,
			})
			local blocks = math.ceil(span / 6)
			for b = 1, blocks do
				local a0 = psi0 + (b - 1) * span / blocks
				local a1 = psi0 + b * span / blocks
				arcSegment(bank, "SeatBlock_" .. pad(b), r - 0.25, r + 1.25, a0, a1, y, y + 2, C.Seat)
			end
			local strip =
				part(bank, "SeatStrip", V(1, 1, 1), faceOrigin(housePoint(r, (psi0 + psi1) / 2, y)), C.Ink, INVISIBLE)
			local start = psi0 + (span - count * pitchDeg) / 2
			for k = 1, count do
				local att = Instance.new("Attachment")
				att.Name = "SeatSlot_" .. pad(k)
				att.CFrame = strip.CFrame:ToObjectSpace(faceOrigin(housePoint(r, start + (k - 0.5) * pitchDeg, y)))
				att.Parent = strip
			end
		end
	end
end

local function buildControlBooth(root)
	local booth = new("Model", root, "ControlBooth")
	-- Local frame: centred on the booth interior, -Z local (LookVector) faces the stage.
	-- Window plane (front wall centre) at R 69 -> interior centre at R 69 + 0.5 + 5 = 74.5.
	local frame = faceOrigin(housePoint(74.5, 62, 20))
	local function lp(name, center, size, color, props)
		return part(booth, name, size, frame * CFrame.new(center), color, props)
	end
	lp("BoothFloor", V(0, -0.5, 0), V(18, 1, 12), C.Ink)
	lp("BoothRoof", V(0, 9.5, 0), V(18, 1, 12), C.Ink)
	lp("BoothWallBack", V(0, 4.5, 5.5), V(18, 9, 1), C.Ink)
	lp("BoothWallSideA", V(-8.5, 4.5, 0), V(1, 9, 10), C.Ink)
	lp("BoothWallSideB", V(8.5, 4.5, 0), V(1, 9, 10), C.Ink)
	lp("BoothFrontLower", V(0, 0.625, -5.5), V(18, 1.25, 1), C.Ink)
	lp("BoothFrontUpper", V(0, 7.375, -5.5), V(18, 3.25, 1), C.Ink)
	lp("BoothJambA", V(-8, 3.5, -5.5), V(2, 4.5, 1), C.Ink)
	lp("BoothJambB", V(8, 3.5, -5.5), V(2, 4.5, 1), C.Ink)
	lp("BoothGlass", V(0, 3.5, -5.5), V(14, 4.5, 0.2), C.Ink, { Transparency = 0.55, Reflectance = 0.25 })
	lp("BoothConsole", V(0, 1.5, -3.5), V(12, 3, 2), C.Equipment)
	-- One static, featureless placeholder figure (owner direction 4): no light, no eyes, no script.
	local figure = new("Model", booth, "OperatorFigure")
	part(figure, "FigureLegs", V(1.6, 2.8, 0.9), frame * CFrame.new(0, 1.4, -1.5), C.Figure)
	part(figure, "FigureTorso", V(2, 2.5, 1), frame * CFrame.new(0, 4.05, -1.5), C.Figure)
	part(figure, "FigureHead", V(1.2, 1.2, 1.2), frame * CFrame.new(0, 5.9, -1.5), C.Figure)
	part(booth, "BoothPylon", V(4, 23, 4), faceOrigin(housePoint(74.5, 62, 7.5)), C.Ink)
end

local function buildBackstage(root)
	local backstage = new("Model", root, "Backstage")

	local masking = new("Model", backstage, "Masking")
	local function leg(name, x, z0, z1)
		box(masking, name, V(x - 0.25, 0, z0), V(x + 0.25, 36, z1), C.Ink)
	end
	leg("Leg_SL_01", 46, -50, -34)
	leg("Leg_SL_02", 46, -32.5, -16.5)
	leg("Leg_SL_03", 46, -15, 0)
	leg("Leg_SL_04", 54, -12, 0)
	leg("Leg_SL_05", 62, -45, -33)
	leg("Leg_SR_01", -46, -50, -30) -- Stage Right entry gap: Z -30..-20
	leg("Leg_SR_02", -46, -20, -9)
	leg("Leg_SR_03", -46, -7.5, 0)
	leg("Leg_SR_04", -54, -12, 0)
	leg("Leg_SR_05", -62, -45, -33)
	box(masking, "Border_Main", V(-44, 38, -47.25), V(44, 44, -46.75), C.Ink)
	box(masking, "Traveller", V(-44, 0, -62.75), V(44, 36, -62.25), C.Ink)

	local vestibule = new("Model", backstage, "Vestibule")
	box(vestibule, "VestibuleFloor", V(-47, -1, -85), V(-41, 0, -82), C.Backstage)
	box(vestibule, "VestibuleWallSR", V(-48, 0, -85), V(-47, 10, -82), C.HoldingWall)
	box(vestibule, "VestibuleWallSL", V(-41, 0, -85), V(-40, 10, -82), C.HoldingWall)
	box(vestibule, "VestibuleRoof", V(-48, 10, -85), V(-40, 11, -82), C.HoldingWall)

	local rigging = new("Model", backstage, "Rigging")
	box(rigging, "FOHTruss", V(-40, 35.25, 47.25), V(40, 36.75, 48.75), C.Equipment)
	box(rigging, "AudienceTruss", V(-50, 39.25, 65.25), V(50, 40.75, 66.75), C.Equipment)
	box(rigging, "BoothCatwalk", V(71.5, 19.5, -50), V(74.5, 20, 36), C.Equipment)
end

local function buildHoldingRoom(root)
	local room = new("Model", root, "HoldingRoom")
	box(room, "HoldingFloor", V(-57, -1, -119), V(-7, 0, -85), C.HoldingFloor)
	box(room, "HoldingCeiling", V(-57, 14, -119), V(-7, 15, -85), C.HoldingWall)
	box(room, "HoldingWall_Upstage", V(-57, 0, -119), V(-7, 14, -118), C.HoldingWall)
	box(room, "HoldingWall_SR", V(-57, 0, -118), V(-56, 14, -86), C.HoldingWall)
	box(room, "HoldingWall_SL", V(-8, 0, -118), V(-7, 14, -86), C.HoldingWall)
	box(room, "HoldingWall_Downstage_A", V(-57, 0, -86), V(-47, 14, -85), C.HoldingWall)
	box(room, "HoldingWall_Downstage_B", V(-41, 0, -86), V(-7, 14, -85), C.HoldingWall)
	box(room, "HoldingDoorHeader", V(-47, 10, -86), V(-41, 14, -85), C.HoldingWall)
	local door = box(room, "StageDoor", V(-47, 0, -85.75), V(-41, 10, -85.25), C.Red)
	door:SetAttribute("Toggleable", true)
	door:SetAttribute("DefaultEnabled", true)
	local monitorPos = V(-22, 7, -86.15)
	local monitor = part(
		room,
		"Monitor_HoldingWall",
		V(20, 6, 0.3),
		CFrame.lookAt(monitorPos, monitorPos + V(0, 0, -1)),
		C.Screen,
		VISUAL
	)
	label(monitor, Enum.NormalId.Front, "MONITOR_HOLDINGWALL", C.Cream, C.Screen)

	-- Move the place's existing SpawnLocation into the holding room (graybox copy only).
	local spawnLocation = workspace:FindFirstChild("SpawnLocation")
	if spawnLocation and spawnLocation:IsA("SpawnLocation") then
		spawnLocation.Name = "HoldingSpawnLocation"
		spawnLocation.CFrame = CFrame.new(-32, 0.5, -108)
		spawnLocation.Anchored = true
		spawnLocation.Parent = room
	else
		local created = Instance.new("SpawnLocation")
		created.Name = "HoldingSpawnLocation"
		created.Anchored = true
		created.Size = V(12, 1, 12)
		created.CFrame = CFrame.new(-32, 0.5, -108)
		created.Parent = room
	end
end

local function buildScreen(folder, name, width, height, cf, strutTo)
	local screen = new("Model", folder, name)
	local surface = part(screen, "ScreenSurface", V(width, height, 0.2), cf, C.Screen, VISUAL)
	surface:SetAttribute("ScreenId", name)
	surface:SetAttribute("WidthStuds", width)
	surface:SetAttribute("HeightStuds", height)
	label(surface, Enum.NormalId.Front, string.upper(name) .. "\n" .. width .. " x " .. height, C.Cream, C.Screen)
	part(screen, "Housing", V(width + 1, height + 1, 0.4), cf * CFrame.new(0, 0, 0.3), C.Housing, VISUAL)
	if strutTo then
		beam(screen, "Strut", (cf * CFrame.new(0, 0, 0.5)).Position, strutTo, 0.6, C.Equipment, VISUAL)
	end
end

local function buildCamera(folder, index, kind, body, target, up, supportFrom)
	local cam = new("Model", folder, "BroadcastCamera_" .. pad(index), { CameraId = index, Kind = kind })
	local bodyPart = part(cam, "Body", V(2, 2, 3), CFrame.lookAt(body, target, up or V(0, 1, 0)), C.Equipment, VISUAL)
	part(cam, "Lens", V(1, 1, 1), bodyPart.CFrame * CFrame.new(0, 0, -2), C.Ink, VISUAL)
	local att = Instance.new("Attachment")
	att.Name = "Att_Lens"
	att.Position = V(0, 0, -2.5)
	att.Parent = bodyPart
	if supportFrom then
		beam(cam, "Support", supportFrom, body, 1.2, C.Equipment, VISUAL)
	end
end

local function buildBroadcast(root)
	local broadcast = new("Model", root, "Broadcast")
	local screens = new("Folder", broadcast, "Screens")
	buildScreen(screens, "Screen_Main", 32, 18, CFrame.lookAt(V(0, 24, -49.7), V(0, 24, 0)), nil)
	buildScreen(screens, "Screen_FlankSL", 16, 9, CFrame.lookAt(V(38, 16, -46), V(0, 16, 0)), V(38, 16, -50))
	buildScreen(screens, "Screen_FlankSR", 16, 9, CFrame.lookAt(V(-38, 16, -46), V(0, 16, 0)), V(-38, 16, -50))
	buildScreen(screens, "Screen_Reverse", 32, 18, CFrame.lookAt(V(0, 30, 77.7), V(0, 30, 0)), V(0, 30, 84))

	local cams = new("Folder", broadcast, "Cameras")
	buildCamera(cams, 1, "Pedestal", V(0, 9, 50), V(0, 6, -30), nil, V(0, -4, 50)) -- WP2-2: raised from Y 2 (trough occluded the master wide)
	buildCamera(cams, 2, "Pedestal", V(26, 2, 46), V(0, 6, -43), nil, V(26, -4, 46))
	buildCamera(cams, 3, "Pedestal", V(-26, 2, 46), V(33, 3, 0), nil, V(-26, -4, 46))
	buildCamera(cams, 4, "Jib", V(-42, 15, 31), V(0, 4, -4), nil, V(-52, 6, 30))
	box(cams.BroadcastCamera_04, "JibColumn", V(-53, -4, 29), V(-51, 6, 31), C.Equipment, VISUAL)
	buildCamera(cams, 5, "Port", V(30, 5, -53), V(0, 4, 66), nil, V(30, 0, -53))
	buildCamera(cams, 6, "Port", V(-30, 5, -53), V(0, 3, 20), nil, V(-30, 0, -53))
	buildCamera(cams, 7, "Overhead", V(0, 42.5, 0), V(0, 0, 0), V(0, 0, -1), V(0, 44, 0))
end

local function buildLightRig(root)
	local rig = new("Folder", root, "LightRig")
	for _, zone in
		{
			"StageKey",
			"StageWash",
			"HostSpecial",
			"CenterSpecial",
			"MarkPractical",
			"Marquee",
			"AudienceWash",
			"ScreenSpill",
			"Backstage",
			"Booth",
			"Tally",
			"Emergency",
		}
	do
		new("Model", rig, "LightZone_" .. zone, { Status = "Placeholder" })
	end

	-- Graybox visibility only. Not a lighting design; replaced in WP8. Lighting service untouched.
	local work = new("Folder", rig, "GrayboxWorkLights")
	local function surfaceLight(name, pos, size, range)
		local p = part(work, name, size, CFrame.new(pos), C.Ink, INVISIBLE)
		local light = Instance.new("SurfaceLight")
		light.Face = Enum.NormalId.Bottom
		light.Range = range
		light.Angle = 120
		light.Brightness = 1.5
		light.Shadows = false
		light.Parent = p
	end
	local function pointLight(name, pos, range)
		local p = part(work, name, V(1, 1, 1), CFrame.new(pos), C.Ink, INVISIBLE)
		local light = Instance.new("PointLight")
		light.Range = range
		light.Brightness = 1.5
		light.Shadows = false
		light.Parent = p
	end
	local i = 0
	for _, x in { -22, 22 } do
		for _, z in { -30, 0, 28 } do
			i += 1
			surfaceLight("WorkLight_Deck_" .. pad(i), V(x, 43, z), V(4, 0.2, 4), 60)
		end
	end
	surfaceLight("WorkLight_House_01", V(-30, 36, 66), V(4, 0.2, 4), 50)
	surfaceLight("WorkLight_House_02", V(30, 36, 66), V(4, 0.2, 4), 50)
	pointLight("WorkLight_Backstage_01", V(-58, 20, -64), 40)
	pointLight("WorkLight_Backstage_02", V(-58, 20, -30), 40)
	pointLight("WorkLight_Backstage_03", V(20, 20, -66), 40)
	pointLight("WorkLight_Holding_01", V(-44, 13, -102), 30)
	pointLight("WorkLight_Holding_02", V(-20, 13, -102), 30)
end

local function buildBoundaries(root)
	local bounds = new("Folder", root, "Boundaries")
	local BOUND = { Transparency = 1, CanCollide = true, CanTouch = false, CastShadow = false }
	local function b(name, a, c)
		return box(bounds, name, a, c, C.Ink, BOUND)
	end
	for i = 1, 12 do
		arcSegment(
			bounds,
			"Boundary_Apron_" .. pad(i),
			44,
			44.5,
			-90 + (i - 1) * 15,
			-90 + i * 15,
			-4,
			14,
			C.Ink,
			BOUND
		)
	end
	b("Boundary_WingSL", V(44, -4, -50), V(44.5, 14, 0))
	b("Boundary_WingSR_01", V(-44.5, -4, -50), V(-44, 14, -30))
	b("Boundary_WingSR_02", V(-44.5, -4, -20), V(-44, 14, 0))
	local gap = b("Boundary_EntryGap", V(-44.5, -4, -30), V(-44, 14, -20))
	gap:SetAttribute("Toggleable", true)
	gap:SetAttribute("DefaultEnabled", true)
	b("Boundary_WingFrontSL", V(44, -4, 0), V(76, 14, 0.5))
	b("Boundary_WingFrontSR", V(-76, -4, 0), V(-44, 14, 0.5))
	-- Port boundaries rise to Y 14 like every other boundary. At Y 10 (the port-header height) WP2
	-- validation showed a player could auto-step onto the 0.5-stud top edge and perch there.
	b("Boundary_PortSL", V(27, 0, -50), V(33, 14, -49.5))
	b("Boundary_PortSR", V(-33, 0, -50), V(-27, 14, -49.5))
	b("Boundary_IngressLimit", V(-36.5, 0, -80), V(-36, 14, -52))
end

local function ensureKit()
	local kit = ServerStorage:FindFirstChild("Studio9Kit")
	if not kit then
		kit = new("Folder", ServerStorage, "Studio9Kit", { ContractVersion = CONTRACT_VERSION })
	end
	for _, name in { "EventDressing", "Variants" } do
		if not kit:FindFirstChild(name) then
			new("Folder", kit, name)
		end
	end
end

local function buildBlockout()
	local existing = workspace:FindFirstChild("Studio9")
	if existing then
		assert(REBUILD, "[Studio9] Workspace.Studio9 already exists; REBUILD requires owner approval")
		existing:Destroy()
	end

	local root = Instance.new("Model")
	root.Name = "Studio9"
	root:SetAttribute("LayoutVersion", CONTRACT_VERSION)
	root:SetAttribute("Status", "Graybox")
	root:SetAttribute("GeneratedBy", GENERATED_BY)
	local origin = part(root, "Studio9Origin", V(1, 1, 1), CFrame.new(0, 0, 0), C.Ink, INVISIBLE)
	root.PrimaryPart = origin

	buildShell(root)
	buildStage(root)
	buildHouse(root)
	buildControlBooth(root)
	buildBackstage(root)
	buildHoldingRoom(root)
	buildBroadcast(root)
	buildLightRig(root)
	buildBoundaries(root)
	new("Folder", root, "Anchors")
	new("Folder", root, "EventDressing")
	root.Parent = workspace
	ensureKit()
	return root
end

---------------------------------------------------------------------------
-- Scale test (validation only; never exported)
---------------------------------------------------------------------------

-- Block dummy with default-R15 proportions (5.2 tall, 4 wide). No Humanoid, no scripts.
local function dummy(parent, name, feet)
	local m = new("Model", parent, name)
	local nc = { CanCollide = false, CanTouch = false }
	part(m, "DummyLegs", V(2, 2, 1), feet * CFrame.new(0, 1, 0), C.Dummy, nc)
	part(m, "DummyTorso", V(2, 2, 1), feet * CFrame.new(0, 3, 0), C.Dummy, nc)
	part(m, "DummyArms", V(4, 2, 1), feet * CFrame.new(0, 3, 0), C.Dummy, nc)
	part(m, "DummyHead", V(1.2, 1.2, 1.2), feet * CFrame.new(0, 4.6, 0), C.Dummy, nc)
	part(m, "DummyFacing", V(0.4, 0.4, 0.4), feet * CFrame.new(0, 4.6, -0.7), C.Red, nc) -- shows facing
	return m
end

local function buildScaleTest()
	local studio9 = workspace:FindFirstChild("Studio9")
	assert(studio9, "[Studio9] ScaleTest needs Workspace.Studio9")
	local anchors = studio9:FindFirstChild("Anchors")
	local marks = anchors and anchors:FindFirstChild("Marks")
	local spots = anchors and anchors:FindFirstChild("Spots")
	assert(marks and #marks:GetChildren() == 24, "[Studio9] ScaleTest needs the 24 contestant marks")
	local old = workspace:FindFirstChild("Studio9_ScaleTest")
	if old then
		old:Destroy()
	end
	local folder = Instance.new("Folder")
	folder.Name = "Studio9_ScaleTest"
	folder:SetAttribute("Purpose", "WP2 validation only; never exported")
	for k = 1, 24 do
		dummy(folder, "ScaleDummy_" .. pad(k), marks["ContestantMark_" .. pad(k)].CFrame)
	end
	dummy(folder, "ScaleDummy_Host", spots.HostMark.CFrame)
	local strip = studio9.House.SeatBanks.SeatBank_C_Row01.SeatStrip
	dummy(folder, "ScaleDummy_Audience_01", strip.SeatSlot_01.WorldCFrame)
	folder.Parent = workspace
	return folder
end

---------------------------------------------------------------------------
-- Run as one undoable step
---------------------------------------------------------------------------

local recording = ChangeHistoryService:TryBeginRecording("Studio9 " .. MODE)
local ok, result = pcall(function()
	if MODE == "Blockout" then
		return buildBlockout()
	elseif MODE == "ScaleTest" then
		return buildScaleTest()
	end
	error("[Studio9] Unknown MODE " .. tostring(MODE))
end)
if recording then
	ChangeHistoryService:FinishRecording(
		recording,
		if ok then Enum.FinishRecordingOperation.Commit else Enum.FinishRecordingOperation.Cancel
	)
end
if not ok then
	error(result)
end

local classes, parts = {}, 0
for _, d in result:GetDescendants() do
	classes[d.ClassName] = (classes[d.ClassName] or 0) + 1
	if d:IsA("BasePart") then
		parts += 1
	end
end
local lines = { "[Studio9] " .. MODE .. " complete: " .. result:GetFullName() .. ", BaseParts=" .. parts }
for className, n in classes do
	table.insert(lines, "  " .. className .. "=" .. n)
end
local summary = table.concat(lines, "\n")
print(summary)
return summary
