--!nocheck
-- ProbeStudio9: WP3-1A measurement only. Never Rojo-map or insert this as a script.
-- After Opus review, the operator embeds this source in a function in one MCP call:
--   local probe = (function() <this source> end)()
--   return probe.Run("Stats", { SampleSeconds = 0 })
-- Loading returns an API; it does not run a mode. Run returns JSON-safe data.
-- External gate remains mandatory: exactly the graybox Studio instance, identified
-- explicitly, stripped in Edit mode, no Rojo, unchanged place hashes, no saves.
-- This script cannot enumerate Studio windows or verify filesystem hashes.
-- Play inventories StarterPlayer scripts without contamination scanning; Edit scans strictly.
-- Play Solo server uses the structural graybox identity gate: its observed DataModel name is "Game".
--
-- Modes/options (no implied player selection on a server):
-- Defaults: Play; UserId required on server, local player on client.
-- ShotSet: Edit only; ShotName resolves a live frozen shot; Vertical FOV required.
--   Returns PriorCFrame/PriorFieldOfView for ShotRestore. Under approved A1 ONLY:
--   ShotSet -> exactly ONE screen capture -> ShotRestore, no other Studio operation.
--   Run the external gate before ShotSet, never between these three steps.
--   Successful ShotSet leaves ONLY CFrame/FOV changed; failed calls roll them back.
-- ShotRestore: Edit only; PriorCFrame (exactly 12 finite numbers), PriorFieldOfView.
--   Restores both properties and verifies each component/FOV within 1e-6.
--   Interrupted sequence or failed restoration: STOP. Never save.
--   The operator must enforce the external sequence; this API cannot audit captures.
-- ScreenProject: Play client; current camera, fixed 5x5 rays per screen.
-- Ingress: Play server; UserIds array (1..5), characters already at HoldingSpawn.
--   One bounded call moves all selected players along the seven live route anchors.
--   Only StageDoor/Boundary_EntryGap.CanCollide are temporarily disabled; restored
--   on every return/error. Movement is stopped, never teleported or speed-adjusted.
--   Avatars remain at their measured endpoint in the disposable Play session.
-- Capacity: Play server; fixed 4x5.4x2 proxies, >=1 stud horizontal clearance,
--   conservative rows with 6-stud cross aisles and a 6-stud aisle to StageDoorMark.
--   Temporary non-interacting proxies are removed before return, including errors.
-- Stats: Edit or Play; SampleSeconds 0 (default), or 10 in a Play client only.
--   Counts are local loaded instances, not GPU cost or physical-phone performance.
--
-- Envelope: SchemaVersion, Mode, Ok, Execution, Context, Data, CleanupErrors,
-- optional Error. Measurements use studs, seconds, degrees and viewport pixels.
-- CFrame = 12 numeric components; Vector2/3 = numeric arrays; enums = strings.
-- Unreadable properties: { Evidence = "NOT OBSERVED", Reason = ... }, never defaults.
-- Execution is COMPLETED or FAILED; Ok covers execution/cleanup, never evidence.
-- Field/layer Evidence is OBSERVED, INFERRED or NOT OBSERVED; nested labels override.
-- Derived scalar metrics use { Evidence = "INFERRED", Value = number }.
-- Capacity reports its empty-room GridCeiling, interior floor area and proxy footprint;
-- neither FitCount nor GridCeiling proves maximum capacity or 24-player concurrency.
-- No verifier result or prior observation is promoted here.
-- APIs: create.roblox.com/docs/reference/engine/classes/{Camera,Humanoid,WorldRoot,Workspace}

local RunService = game:GetService("RunService")
local Players = game:GetService("Players")
local StarterPlayer = game:GetService("StarterPlayer")
local HttpService = game:GetService("HttpService")
local VERSION = "WP2-2"
local V = Vector3.new
local GRID = 5
local ROUTE_TIMEOUT = 50
local LEG_TIMEOUT = 8
local ARRIVAL_RADIUS = 1.25
local PROXY_SIZE = V(4, 5.4, 2)
local CLEARANCE = 1
local AISLE = 6
local busy = false

local function vector(v)
	return { v.X, v.Y, v.Z }
end

local function frame(cf)
	return { cf:GetComponents() }
end

local function finite(n)
	return type(n) == "number" and n == n and math.abs(n) < math.huge
end

local function jsonSafe(value)
	if type(value) == "table" then
		for key, entry in value do
			assert(type(key) == "string" or (finite(key) and key >= 1 and key % 1 == 0), "Invalid JSON key")
			jsonSafe(entry)
		end
	else
		assert(type(value) == "string" or type(value) == "boolean" or finite(value), "Non-JSON/finite value")
	end
end

local function unavailable(reason)
	return { Evidence = "NOT OBSERVED", Reason = reason }
end

local function inferred(value)
	return { Evidence = "INFERRED", Value = value }
end

local function property(object, name)
	local ok, value = pcall(function()
		return object[name]
	end)
	if not ok then
		return unavailable(tostring(value))
	end
	if typeof(value) == "EnumItem" then
		value = tostring(value)
	end
	assert(type(value) == "boolean" or type(value) == "string" or finite(value), "Unsupported property: " .. name)
	return { Evidence = "OBSERVED", Value = value }
end

local function properties(object, names)
	local result = {}
	for _, name in names do
		result[name] = property(object, name)
	end
	return result
end

local function child(parent, name, class)
	local object = parent:FindFirstChild(name)
	assert(object and object:IsA(class), "Missing/wrong class: " .. parent:GetFullName() .. "." .. name)
	return object
end

local function noScripts(root)
	for _, object in root:GetDescendants() do
		assert(not object:IsA("LuaSourceContainer"), "Unexpected script: " .. object:GetFullName())
	end
end

local function guard()
	assert(RunService:IsStudio(), "Studio only")
	local identity
	if RunService:IsRunning() and not RunService:IsClient() and game.Name == "Game" then
		local kit = game:GetService("ServerStorage"):FindFirstChild("Studio9Kit")
		assert(kit and kit:GetAttribute("ContractVersion") == VERSION, "Server identity: Studio9Kit WP2-2 missing")
		assert(not workspace:FindFirstChild("Baseplate"), "Server identity: Baseplate present")
		identity = {
			Evidence = "OBSERVED",
			Rule = "PlaySoloServerStructural",
			GameName = game.Name,
			Note = "Server DataModel name is Game; identity from Studio9Kit WP2-2, no Baseplate, and all existing guard checks; external Edit gate and file hash precede Play",
		}
	else
		assert(game.Name == "Studio9 Graybox.rbxl" or game.Name == "Studio9 Graybox", "Wrong place: " .. game.Name)
		identity = {
			Evidence = "OBSERVED",
			Rule = "StrictPlaceName",
			GameName = game.Name,
		}
	end
	local serverScripts = game:GetService("ServerScriptService")
	local replicated = game:GetService("ReplicatedStorage")
	assert(not serverScripts:FindFirstChild("Server"), "Gameplay Server present")
	assert(not replicated:FindFirstChild("Shared"), "Gameplay Shared present")
	assert(not replicated:FindFirstChild("DeadAirRemotes"), "Gameplay remotes present")
	local starterScripts = StarterPlayer:FindFirstChild("StarterPlayerScripts")
	assert(not starterScripts or not starterScripts:FindFirstChild("Client"), "Gameplay Client present")
	local runtimeStarterPlayerScripts = {
		Evidence = "NOT OBSERVED",
		Reason = "Not running: StarterPlayer scanned strictly",
	}
	for _, root in
		{
			serverScripts,
			replicated,
			StarterPlayer,
			game:GetService("ServerStorage"),
			game:GetService("StarterGui"),
			game:GetService("ReplicatedFirst"),
		}
	do
		if root == StarterPlayer and RunService:IsRunning() then
			local items = {}
			for _, object in StarterPlayer:GetDescendants() do
				if object:IsA("LuaSourceContainer") then
					table.insert(items, { FullName = object:GetFullName(), ClassName = object.ClassName })
				end
			end
			table.sort(items, function(a, b)
				if a.FullName == b.FullName then
					return a.ClassName < b.ClassName
				end
				return a.FullName < b.FullName
			end)
			runtimeStarterPlayerScripts = {
				Evidence = "OBSERVED",
				Items = items,
				Note = "Play-time engine-populated content; not scanned as project contamination; Edit-mode zero-script gate is authoritative",
			}
		else
			noScripts(root)
		end
	end
	-- Runtime character/control scripts are engine-created in Play. The external
	-- Edit-mode zero-script gate is still required; this does not attest their origin.
	if not RunService:IsRunning() then
		noScripts(workspace)
	end
	local world = child(workspace, "Studio9", "Model")
	noScripts(world)
	local scale = workspace:FindFirstChild("Studio9_ScaleTest")
	if scale then
		noScripts(scale)
	end
	assert(world:GetAttribute("LayoutVersion") == VERSION, "Wrong layout version")
	local anchors = child(world, "Anchors", "Folder")
	local count = 0
	for _, object in anchors:GetDescendants() do
		if object:IsA("BasePart") then
			count += 1
			assert(object:GetAttribute("ContractVersion") == VERSION, "Wrong anchor version")
		end
	end
	assert(count == 72, "Expected exactly 72 loaded anchors; do not request streaming or repair them")
	return world, anchors, runtimeStarterPlayerScripts, identity
end

local function play(side)
	assert(RunService:IsRunning(), "Play required")
	if side == "Client" then
		assert(RunService:IsClient() and Players.LocalPlayer, "Play client required")
	elseif side == "Server" then
		assert(RunService:IsServer(), "Play server required")
	end
end

local function anchor(anchors, group, name)
	return child(child(anchors, group, "Folder"), name, "BasePart")
end

local function camera()
	local cam = workspace.CurrentCamera
	assert(cam and cam:IsA("Camera"), "CurrentCamera unavailable")
	assert(cam.ViewportSize.X > 0 and cam.ViewportSize.Y > 0, "Camera viewport unavailable")
	return cam
end

local function cameraData(cam)
	return {
		Evidence = "OBSERVED",
		CFrame = frame(cam.CFrame),
		FieldOfView = cam.FieldOfView,
		FieldOfViewMode = tostring(cam.FieldOfViewMode),
		ViewportPixels = { cam.ViewportSize.X, cam.ViewportSize.Y },
		Aspect = inferred(cam.ViewportSize.X / cam.ViewportSize.Y),
	}
end

local function cameraState(parts, fov)
	assert(type(parts) == "table" and getmetatable(parts) == nil, "PriorCFrame must be a plain array")
	local count = 0
	for key, value in parts do
		assert(finite(key) and key % 1 == 0 and key >= 1 and key <= 12, "CFrame keys must be 1..12")
		assert(finite(value), "CFrame components must be finite")
		count += 1
	end
	assert(count == 12, "CFrame must contain exactly 12 finite numbers")
	assert(finite(fov) and fov >= 1 and fov <= 120, "FieldOfView must be finite and within 1..120")
	return CFrame.new(table.unpack(parts, 1, 12))
end

local function verifyCameraState(cam, parts, fov)
	local actual = frame(cam.CFrame)
	for index = 1, 12 do
		assert(
			finite(actual[index]) and math.abs(actual[index] - parts[index]) <= 1e-6,
			"Camera CFrame verification failed"
		)
	end
	assert(finite(cam.FieldOfView) and math.abs(cam.FieldOfView - fov) <= 1e-6, "Camera FOV verification failed")
	assert(workspace.CurrentCamera == cam, "CurrentCamera changed; STOP")
end

local function restoreCamera(cam, parts, fov)
	local cf = cameraState(parts, fov)
	-- Attempt both restores even if the first property assignment fails.
	local frameOk, frameError = pcall(function()
		cam.CFrame = cf
	end)
	local fovOk, fovError = pcall(function()
		cam.FieldOfView = fov
	end)
	assert(frameOk and fovOk, "Camera restoration failed; STOP: " .. tostring(frameError) .. "; " .. tostring(fovError))
	verifyCameraState(cam, parts, fov)
end

local function character(player)
	assert(player and player.Parent == Players, "Player unavailable; select an explicit test identity")
	local model = player.Character
	assert(model and model.Parent, "Character not ready; no waiting or spawning")
	local human = child(model, "Humanoid", "Humanoid")
	local root = child(model, "HumanoidRootPart", "BasePart")
	assert(human.Health > 0 and not human.Sit and not root.Anchored, "Character must be active and standing")
	return model, human, root
end

local function bodyBounds(model, root)
	local low, high = V(math.huge, math.huge, math.huge), V(-math.huge, -math.huge, -math.huge)
	local parts = 0
	for _, part in model:GetChildren() do
		if part:IsA("BasePart") then
			parts += 1
			for _, x in { -1, 1 } do
				for _, y in { -1, 1 } do
					for _, z in { -1, 1 } do
						local p =
							root.CFrame:PointToObjectSpace(part.CFrame:PointToWorldSpace(part.Size * V(x, y, z) / 2))
						low = V(math.min(low.X, p.X), math.min(low.Y, p.Y), math.min(low.Z, p.Z))
						high = V(math.max(high.X, p.X), math.max(high.Y, p.Y), math.max(high.Z, p.Z))
					end
				end
			end
		end
	end
	assert(parts > 0, "No body parts")
	return {
		Evidence = "INFERRED",
		Size = vector(high - low),
		BodyParts = parts,
		Method = "Root-oriented body-part bounds; accessories/tools excluded; current pose",
	}
end

local modes = {}

function modes.Defaults(_, _, options)
	play()
	local player = Players.LocalPlayer
	if not player then
		assert(finite(options.UserId) and options.UserId % 1 == 0, "Server Defaults requires UserId")
		player = Players:GetPlayerByUserId(options.UserId)
	elseif options.UserId ~= nil then
		assert(options.UserId == player.UserId, "Client Defaults measures local player only")
	end
	local model, human, root = character(player)
	local result = {
		UserId = player.UserId,
		BodyBounds = bodyBounds(model, root),
		Humanoid = properties(human, {
			"RigType",
			"HipHeight",
			"WalkSpeed",
			"JumpHeight",
			"JumpPower",
			"UseJumpPower",
			"NameDisplayDistance",
			"HealthDisplayDistance",
			"AutoRotate",
		}),
		StarterPlayer = properties(StarterPlayer, { "CameraMinZoomDistance", "CameraMaxZoomDistance", "CameraMode" }),
		PlayerCameraSettings = properties(player, { "CameraMinZoomDistance", "CameraMaxZoomDistance", "CameraMode" }),
		Camera = unavailable("Camera measurement requires Play client"),
	}
	if RunService:IsClient() then
		local cam = camera()
		result.Camera = cameraData(cam)
		result.Camera.RootDistanceStuds = inferred((cam.CFrame.Position - root.Position).Magnitude)
		result.Camera.FocusDistanceStuds = inferred((cam.CFrame.Position - cam.Focus.Position).Magnitude)
		result.Camera.SpawnDefault = unavailable("Current distances only; caller must establish untouched spawn camera")
	end
	return result
end

function modes.ShotSet(_, anchors, options, defer, transaction)
	assert(RunService:IsEdit(), "ShotSet is Edit-only")
	assert(type(options.ShotName) == "string" and string.sub(options.ShotName, 1, 5) == "Shot_", "ShotName required")
	local shot = anchor(anchors, "Shots", options.ShotName)
	assert(shot:GetAttribute("AnchorType") == "Shot", "Not a Shot anchor")
	local fov = shot:GetAttribute("FieldOfView")
	local target = frame(shot.CFrame)
	local shotFrame = cameraState(target, fov)
	local cam = camera()
	assert(cam.FieldOfViewMode == Enum.FieldOfViewMode.Vertical, "ShotSet requires Vertical FieldOfViewMode")
	local prior = cameraData(cam)
	cameraState(prior.CFrame, prior.FieldOfView)
	jsonSafe(prior)
	-- Registered before any mutation. Commit happens only after full output validation.
	defer(function()
		if not transaction.Committed then
			restoreCamera(cam, prior.CFrame, prior.FieldOfView)
		end
	end)
	cam.CFrame = shotFrame
	cam.FieldOfView = fov
	verifyCameraState(cam, target, fov)
	return {
		ShotName = shot.Name,
		PriorCFrame = prior.CFrame,
		PriorFieldOfView = prior.FieldOfView,
		PriorState = prior,
		ShotState = cameraData(cam),
		RestorationRequired = true,
		Sequence = "ShotSet -> exactly ONE screen capture -> ShotRestore",
		SafetyInstruction = "A1: no other Studio operation between these steps; if interrupted or restoration fails, STOP; never save",
		ImageAssessment = unavailable("Capture has not occurred; operator must inspect the one subsequent capture"),
	}
end

function modes.ShotRestore(_, _, options)
	assert(RunService:IsEdit(), "ShotRestore is Edit-only")
	cameraState(options.PriorCFrame, options.PriorFieldOfView)
	local cam = camera()
	restoreCamera(cam, options.PriorCFrame, options.PriorFieldOfView)
	return {
		RestoredState = cameraData(cam),
		Verification = {
			Evidence = "OBSERVED",
			Tolerance = 1e-6,
			CFrameComponentsWithinTolerance = true,
			FieldOfViewWithinTolerance = true,
		},
		RestorationRequired = false,
	}
end

local function occluded(start, target, surface, exclusions)
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.RespectCanCollide = false
	local ignored = table.clone(exclusions)
	local direction = target - start
	for _ = 1, 32 do
		params.FilterDescendantsInstances = ignored
		local hit = workspace:Raycast(start, direction + direction.Unit * 0.05, params)
		if not hit or hit.Instance == surface then
			return false
		end
		local object = hit.Instance
		if object:IsA("BasePart") and (object.Transparency >= 1 or object.LocalTransparencyModifier >= 1) then
			table.insert(ignored, object)
		else
			return true
		end
	end
	return nil -- Do not turn an exhausted traversal into a clear sightline.
end

function modes.ScreenProject(world)
	play("Client")
	local cam = camera()
	local screens = child(child(world, "Broadcast", "Model"), "Screens", "Folder")
	local exclusions = {}
	if Players.LocalPlayer.Character then
		table.insert(exclusions, Players.LocalPlayer.Character)
	end
	local results = {}
	for _, name in { "Screen_Main", "Screen_FlankSL", "Screen_FlankSR", "Screen_Reverse" } do
		local surface = child(child(screens, name, "Model"), "ScreenSurface", "BasePart")
		local w, h = surface:GetAttribute("WidthStuds"), surface:GetAttribute("HeightStuds")
		assert(finite(w) and finite(h) and w > 0 and h > 0, "Invalid screen dimensions")
		local function point(x, y)
			return surface.CFrame:PointToWorldSpace(V(x * w, y * h, -surface.Size.Z / 2))
		end
		local minX, minY, maxX, maxY = math.huge, math.huge, -math.huge, -math.huge
		local front = true
		local corners = {}
		for _, xy in { { -0.5, -0.5 }, { 0.5, -0.5 }, { 0.5, 0.5 }, { -0.5, 0.5 } } do
			local p = cam:WorldToViewportPoint(point(xy[1], xy[2]))
			if finite(p.X) and finite(p.Y) and finite(p.Z) then
				front = front and p.Z > 0.01
				table.insert(corners, vector(p))
				minX, maxX = math.min(minX, p.X), math.max(maxX, p.X)
				minY, maxY = math.min(minY, p.Y), math.max(maxY, p.Y)
			else
				front = false
				table.insert(corners, unavailable("Non-finite projection at camera plane"))
			end
		end
		local facing = surface.CFrame.LookVector:Dot(cam.CFrame.Position - surface.Position) > 0
		local result = {
			Evidence = "INFERRED",
			Screen = name,
			FrontFacing = facing,
			CornersViewportXYZ = corners,
			Rect = unavailable("Surface crosses/is behind camera plane"),
			Occlusion = unavailable("Surface is back-facing or behind camera plane"),
		}
		if front then
			local left, right = math.clamp(minX, 0, cam.ViewportSize.X), math.clamp(maxX, 0, cam.ViewportSize.X)
			local top, bottom = math.clamp(minY, 0, cam.ViewportSize.Y), math.clamp(maxY, 0, cam.ViewportSize.Y)
			result.Rect = {
				Evidence = "INFERRED",
				Min = { minX, minY },
				Max = { maxX, maxY },
				WidthPixels = maxX - minX,
				HeightPixels = maxY - minY,
				ClippedMin = { left, top },
				ClippedMax = { right, bottom },
				IntersectsViewport = right > left and bottom > top,
			}
		end
		if front and facing then
			local blocked, unknown, onScreen = 0, 0, 0
			for row = 1, GRID do
				for col = 1, GRID do
					local target = point((col - 0.5) / GRID - 0.5, (row - 0.5) / GRID - 0.5)
					local _, visible = cam:WorldToViewportPoint(target)
					if visible then
						onScreen += 1
					end
					local hit = occluded(cam.CFrame.Position, target, surface, exclusions)
					if hit == nil then
						unknown += 1
					elseif hit then
						blocked += 1
					end
				end
			end
			result.Occlusion = {
				Evidence = if unknown == 0 then "INFERRED" else "NOT OBSERVED",
				Samples = GRID * GRID,
				Blocked = blocked,
				Unknown = unknown,
				OnScreen = onScreen,
			}
			if unknown == 0 then
				result.Occlusion.Ratio = blocked / (GRID * GRID)
			end
		end
		table.insert(results, result)
	end
	return {
		Camera = cameraData(cam),
		Screens = results,
		Method = "Front-face AABB and 5x5 cell-centre rays over whole surface; translucent geometry counts as blocked; invisible/query-disabled geometry and local avatar excluded; not a rendered-pixel measurement",
	}
end

local function horizontal(a, b)
	return (V(a.X, 0, a.Z) - V(b.X, 0, b.Z)).Magnitude
end

function modes.Ingress(world, anchors, options, defer)
	play("Server")
	assert(
		type(options.UserIds) == "table" and #options.UserIds >= 1 and #options.UserIds <= 5,
		"UserIds must select 1..5 mapped players"
	)
	local route = {}
	for index, name in
		{
			"HoldingSpawn",
			"StageDoorMark",
			"WalkOnPath_01",
			"WalkOnPath_02",
			"WalkOnPath_03",
			"WalkOnPath_04",
			"StageEntryMark",
		}
	do
		local mark = anchor(anchors, "Ingress", name)
		assert(mark:GetAttribute("RouteIndex") == index - 1, "Ingress route order mismatch")
		table.insert(route, mark)
	end
	local selected, seen = {}, {}
	for key in options.UserIds do
		assert(finite(key) and key % 1 == 0 and key >= 1 and key <= #options.UserIds, "UserIds must be a dense array")
	end
	for _, id in options.UserIds do
		assert(finite(id) and id % 1 == 0 and not seen[id], "Invalid/duplicate UserId")
		seen[id] = true
		local player = Players:GetPlayerByUserId(id)
		local model, human, root = character(player)
		assert(horizontal(root.Position, route[1].Position) <= 6, "Position each selected avatar at HoldingSpawn first")
		assert(math.abs(root.Position.Y - route[1].Position.Y) <= 6, "Avatar is outside the spawn height band")
		assert(human.MoveDirection.Magnitude < 0.01, "Avatar must be stationary before probe")
		table.insert(selected, {
			Player = player,
			Model = model,
			Human = human,
			Root = root,
			Index = 2,
			Result = {
				Evidence = "OBSERVED",
				UserId = id,
				Legs = {},
				StartPosition = vector(root.Position),
				HoldingSpawnOffsetStuds = inferred(horizontal(root.Position, route[1].Position)),
				WalkSpeed = human.WalkSpeed,
				Completed = false,
			},
		})
	end
	local door = child(child(world, "HoldingRoom", "Model"), "StageDoor", "BasePart")
	local gap = child(child(world, "Boundaries", "Folder"), "Boundary_EntryGap", "BasePart")
	for _, part in { door, gap } do
		assert(part:GetAttribute("Toggleable") == true, "Non-toggleable ingress barrier")
		local prior = part.CanCollide
		defer(function()
			part.CanCollide = prior
			assert(part.CanCollide == prior, "Barrier restoration failed")
		end)
		part.CanCollide = false
	end
	local started = os.clock()
	for _, state in selected do
		defer(function()
			if state.Human.Parent then
				state.Human:Move(Vector3.zero, false)
			end
		end)
		state.LegStarted = os.clock()
		state.Human:MoveTo(route[2].Position)
	end
	while true do
		assert(RunService:IsRunning(), "Play stopped during ingress")
		local now, pending = os.clock(), false
		for _, state in selected do
			if not state.Done then
				local valid = state.Player.Parent == Players
					and state.Player.Character == state.Model
					and state.Root.Parent
					and state.Human.Health > 0
				local arrived = valid
					and horizontal(state.Root.Position, route[state.Index].Position) <= ARRIVAL_RADIUS
					and math.abs(state.Root.Position.Y - route[state.Index].Position.Y) <= 6
				if arrived then
					table.insert(
						state.Result.Legs,
						{ Anchor = route[state.Index].Name, Seconds = now - state.LegStarted }
					)
					state.Index += 1
					if state.Index > #route then
						state.Done = true
						state.Result.Completed = true
					else
						state.LegStarted = now
						state.Human:MoveTo(route[state.Index].Position)
					end
				elseif not valid or now - state.LegStarted >= LEG_TIMEOUT or now - started >= ROUTE_TIMEOUT then
					state.Done = true
					state.Result.StoppedAt = route[state.Index].Name
					state.Result.Reason = if not valid
						then "Character unavailable/respawned"
						else "Bounded movement timeout; inspect snag or client input"
				end
				if state.Done then
					state.Result.Seconds = now - started
					state.Result.EndPosition = vector(state.Root.Position)
					if state.Human.Parent then
						state.Human:Move(Vector3.zero, false)
					end
				else
					pending = true
				end
			end
		end
		if not pending then
			break
		end
		task.wait(0.05)
	end
	local results, distance = {}, 0
	for i = 2, #route do
		distance += (route[i].Position - route[i - 1].Position).Magnitude
	end
	for _, state in selected do
		table.insert(results, state.Result)
	end
	return {
		Players = results,
		NominalRouteStuds = { Evidence = "INFERRED", Value = distance },
		ArrivalRadiusStuds = ARRIVAL_RADIUS,
		PollSeconds = 0.05,
		Note = "No input suppression or network-ownership changes; endpoints remain in Play; incomplete movement is not a gate verdict",
	}
end

function modes.Capacity(_world, anchors, _, defer)
	play("Server")
	local region = anchor(anchors, "Regions", "Region_HoldingRoom")
	assert(region:GetAttribute("RegionShape") == "Box", "Holding region must be Box")
	assert(region.CFrame.UpVector:Dot(V(0, 1, 0)) > 0.999, "Holding region must be upright")
	local door = anchor(anchors, "Ingress", "StageDoorMark")
	local doorLocal = region.CFrame:PointToObjectSpace(door.Position)
	local half = region.Size / 2
	assert(region.Size.Y >= PROXY_SIZE.Y, "Region too short")
	local aisleX = doorLocal.X
	assert(math.abs(aisleX) + AISLE / 2 <= half.X - CLEARANCE, "Door aisle outside room")
	local params = OverlapParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.RespectCanCollide = true
	local scratch = Instance.new("Folder")
	defer(function()
		scratch:Destroy()
	end)
	scratch.Name = "Studio9_ProbeCapacityScratch"
	scratch.Parent = workspace
	params.FilterDescendantsInstances = { scratch }
	local function blockers(x, z, width, depth)
		local cf = region.CFrame * CFrame.new(x, -half.Y + PROXY_SIZE.Y / 2 + 0.05, z)
		local hits = workspace:GetPartBoundsInBox(cf, V(width, PROXY_SIZE.Y, depth), params)
		local names = {}
		for _, hit in hits do
			if hit.CanCollide then
				table.insert(names, hit:GetFullName())
			end
		end
		table.sort(names)
		return names
	end
	local minX, maxX = -half.X + CLEARANCE + PROXY_SIZE.X / 2, half.X - CLEARANCE - PROXY_SIZE.X / 2
	local minZ, maxZ = -half.Z + CLEARANCE + PROXY_SIZE.Z / 2, half.Z - CLEARANCE - PROXY_SIZE.Z / 2 - AISLE
	local columnStep, rowStep = PROXY_SIZE.X + CLEARANCE, PROXY_SIZE.Z + AISLE
	local gridCeiling = 0
	-- Same grid/aisles as placement, without obstacle tests: an empty-room ceiling.
	for _z = minZ, maxZ, rowStep do
		for x = minX, maxX, columnStep do
			if math.abs(x - aisleX) >= AISLE / 2 + PROXY_SIZE.X / 2 + CLEARANCE then
				gridCeiling += 1
			end
		end
	end
	local aisleHits = blockers(aisleX, 0, AISLE, region.Size.Z - 2 * CLEARANCE)
	local result = {
		Evidence = "INFERRED",
		FitCount = 0,
		GridCeiling = gridCeiling,
		InteriorFloorAreaStuds2 = region.Size.X * region.Size.Z,
		FootprintWidthStuds = PROXY_SIZE.X,
		FootprintDepthStuds = PROXY_SIZE.Z,
		Actual24PlayerConcurrency = unavailable("Scratch proxy counts cannot prove actual 24-player concurrency"),
		MaximumRoomCapacity = unavailable("Conservative chosen grid only; no maximum-capacity search"),
		ProxySize = vector(PROXY_SIZE),
		ClearanceStuds = CLEARANCE,
		AisleWidthStuds = AISLE,
		AisleLocalX = aisleX,
		MainAisleBlockers = aisleHits,
		Placements = {},
		RejectedRows = {},
		Method = "INFERRED conservative single-layer grid; GridCeiling ignores obstacles but reserves the same aisles/clearance; footprint is the physical proxy width/depth; interior area is the live region X*Z before deductions; bounding-box collision checks and open cross aisles to the door; neither count proves maximum capacity or actual 24-player concurrency",
	}
	if #aisleHits > 0 then
		return result
	end
	local floorY = -half.Y + PROXY_SIZE.Y / 2
	for z = minZ, maxZ, rowStep do
		local rowHits = blockers(0, z + PROXY_SIZE.Z / 2 + AISLE / 2, region.Size.X - 2 * CLEARANCE, AISLE)
		if #rowHits > 0 then
			table.insert(result.RejectedRows, { LocalZ = z, Blockers = rowHits })
		else
			for x = minX, maxX, columnStep do
				if
					math.abs(x - aisleX) >= AISLE / 2 + PROXY_SIZE.X / 2 + CLEARANCE
					and #blockers(x, z, PROXY_SIZE.X + 2 * CLEARANCE, PROXY_SIZE.Z + 2 * CLEARANCE) == 0
				then
					local proxy = Instance.new("Part")
					-- Register before parenting/configuration so partial construction is cleaned.
					defer(function()
						proxy:Destroy()
					end)
					proxy.Name = "ProbeProxy"
					proxy.Anchored = true
					proxy.CanCollide = false
					proxy.CanTouch = false
					proxy.CanQuery = false
					proxy.CastShadow = false
					proxy.Transparency = 1
					proxy.Size = PROXY_SIZE
					proxy.CFrame = region.CFrame * CFrame.new(x, floorY, z)
					proxy.Parent = scratch
					result.FitCount += 1
					table.insert(result.Placements, frame(proxy.CFrame))
				end
			end
		end
	end
	return result
end

local function counts(root)
	local result = {
		Evidence = "OBSERVED",
		Instances = 0,
		Parts = 0,
		TransparentParts = 0,
		Lights = 0,
		EnabledLights = 0,
		ShadowCastingParts = 0,
		ShadowEnabledLights = 0,
		Classes = {},
	}
	for _, object in root:GetDescendants() do
		result.Instances += 1
		result.Classes[object.ClassName] = (result.Classes[object.ClassName] or 0) + 1
		if object:IsA("BasePart") then
			result.Parts += 1
			if object.Transparency > 0 then
				result.TransparentParts += 1
			end
			if object.CastShadow then
				result.ShadowCastingParts += 1
			end
		elseif object:IsA("Light") then
			result.Lights += 1
			if object.Enabled then
				result.EnabledLights += 1
			end
			if object.Shadows then
				result.ShadowEnabledLights += 1
			end
		end
	end
	return result
end

function modes.Stats(world, _, options, defer)
	local seconds = options.SampleSeconds or 0
	assert(seconds == 0 or seconds == 10, "SampleSeconds must be 0 or 10")
	local result = {
		Studio9 = counts(world),
		Workspace = counts(workspace),
		Streaming = properties(workspace, {
			"StreamingEnabled",
			"StreamingMinRadius",
			"StreamingTargetRadius",
			"StreamingIntegrityMode",
			"StreamOutBehavior",
		}),
		Frames = unavailable("No frame sample requested"),
		PhonePerformance = unavailable("Device Emulator does not emulate phone GPU/CPU"),
		Scope = "Descendants only; current context's loaded instances; no streaming requests or policy changes",
	}
	if seconds == 10 then
		play("Client")
		result.Camera = cameraData(camera())
		local samples, sum = {}, 0
		local started = os.clock()
		local connection = RunService.RenderStepped:Connect(function(dt)
			if os.clock() - started <= seconds and finite(dt) and dt > 0 then
				table.insert(samples, dt)
				sum += dt
			end
		end)
		defer(function()
			connection:Disconnect()
		end)
		while os.clock() - started < seconds do
			assert(RunService:IsRunning(), "Play stopped during frame sample")
			task.wait(0.05)
		end
		connection:Disconnect()
		if #samples > 0 then
			local sorted = table.clone(samples)
			table.sort(sorted)
			result.Frames = {
				Evidence = "OBSERVED",
				RequestedSeconds = seconds,
				ElapsedSeconds = os.clock() - started,
				Count = #samples,
				DeltaSeconds = samples,
				MeanSeconds = inferred(sum / #samples),
				P95Seconds = inferred(sorted[math.ceil(#sorted * 0.95)]),
				MaxSeconds = inferred(sorted[#sorted]),
			}
		else
			result.Frames = unavailable("No rendered frames in the 10-second window")
		end
	end
	return result
end

local function run(mode, options)
	local result = {
		SchemaVersion = "WP3-1A-4",
		Mode = tostring(mode),
		Ok = false,
		Execution = "FAILED",
		Context = {},
		Data = {},
		CleanupErrors = {},
	}
	if busy then
		result.Error = "Reentrant probe call rejected"
		return result
	end
	busy = true
	local cleanup = {}
	local transaction = { Committed = false }
	local function defer(fn)
		table.insert(cleanup, fn)
	end
	local ok, failure = xpcall(function()
		assert(type(mode) == "string" and modes[mode], "Unknown probe mode")
		assert(options == nil or type(options) == "table", "Options must be a table")
		local world, anchors, runtimeStarterPlayerScripts, identity = guard()
		result.Context = {
			PlaceName = game.Name,
			Running = RunService:IsRunning(),
			Side = if RunService:IsRunning() then (if RunService:IsClient() then "Client" else "Server") else "Edit",
			ContractVersion = VERSION,
			RuntimeStarterPlayerScripts = runtimeStarterPlayerScripts,
			Identity = identity,
		}
		result.Data = modes[mode](world, anchors, options or {}, defer, transaction)
		result.Ok = true
		result.Execution = "COMPLETED"
		-- Validate the entire successful output before permitting an A1 camera hold.
		jsonSafe(result)
		HttpService:JSONEncode(result)
	end, function(err)
		return tostring(err)
	end)
	transaction.Committed = ok
	for index = #cleanup, 1, -1 do
		local cleaned, reason = pcall(cleanup[index])
		if not cleaned then
			table.insert(result.CleanupErrors, tostring(reason))
		end
	end
	busy = false
	result.Ok = ok and #result.CleanupErrors == 0
	result.Execution = if result.Ok then "COMPLETED" else "FAILED"
	if not ok then
		result.Error = failure
		result.Data = {} -- Discard partial data that may have failed serialization.
	end
	if #result.CleanupErrors > 0 then
		result.Error = "Cleanup failed; STOP and report; never save the session. " .. (result.Error or "")
	elseif not ok and (mode == "ShotSet" or mode == "ShotRestore") then
		result.Error = "Shot sequence failed; STOP; never save. " .. result.Error
	end
	return result
end

return table.freeze({ Run = run })
