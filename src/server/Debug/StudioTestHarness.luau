--!strict

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Config = require(ReplicatedStorage.Shared.Config.GameConfig)
local Server = script.Parent.Parent
local PlayerStateService = require(Server.Services.PlayerStateService)
local MatchStateService = require(Server.Services.MatchStateService)
local EventRegistry = require(Server.Events.EventRegistry)
local DebugEvent = require(Server.Events.DebugEvent)
local RoundManager = require(Server.RoundManager)
local EventTypes = require(Server.Events.EventTypes)
local EventNetService = require(Server.Services.EventNetService)
local EventProtocol = require(ReplicatedStorage.Shared.Net.EventProtocol)
local EventCopy = require(ReplicatedStorage.Shared.Copy.EventCopy).SplitOrSteal
local VoteCopy = require(ReplicatedStorage.Shared.Copy.EventCopy).VoteOff
local SplitOrSteal = require(Server.Events.SplitOrSteal)
local VoteOff = require(Server.Events.VoteOff)
local Types = require(ReplicatedStorage.Shared.Types.GameTypes)
local State = Config.MatchState

-- One transport for every fixture; no per-match or per-event connections.
local net = EventNetService.new()

type Fixture = {
	Players: PlayerStateService.Service,
	Match: MatchStateService.Service,
	Registry: EventRegistry.Registry,
	RealId: string,
	CleanupCount: number,
	EliminationCount: number,
	Context: EventTypes.EventContext?,
	Manager: RoundManager.Manager?,
	Connections: { RBXScriptConnection },
}
type Behavior = {
	Start: ((EventTypes.EventContext) -> ())?,
	Run: ((EventTypes.EventContext) -> ())?,
	Eliminate: ((EventTypes.EventContext, string, string) -> ())?,
	Cleanup: ((EventTypes.EventContext) -> ())?,
}
type TestResult = { Name: string, Passed: boolean, Error: string? }

local Harness = {}
local running = false
local results: { TestResult } = {}
local currentFixture: Fixture? = nil
local currentScenario: string? = nil

local function manager(value: Fixture): RoundManager.Manager
	assert(value.Manager, "Fixture manager has not started")
	return value.Manager
end

local function requireEnabled()
	assert(
		RunService:IsServer() and RunService:IsStudio() and Config.Debug.EnableStudioHarness,
		"Studio harness is disabled"
	)
end

local function awaitCondition(predicate: () -> boolean, timeout: number?)
	local deadline = os.clock() + (timeout or Config.Debug.ScenarioTimeoutSeconds)
	repeat
		if predicate() then
			return
		end
		assert(running, "Harness stopped")
		assert(os.clock() < deadline, "Scenario timed out: " .. tostring(currentScenario))
		task.wait(Config.Match.ActivePollSeconds)
	until false
end

local function fixture(): Fixture
	local realPlayers = Players:GetPlayers()
	assert(#realPlayers == 1, "Run this harness with exactly one real Studio player")
	local players = PlayerStateService.new(true)
	local realId = players:AddPlayer(realPlayers[1])
	for index = 1, Config.Match.MinimumPlayers - 1 do
		players:AddSimulatedParticipant(string.format("test:%02d", index))
	end
	local value: Fixture = {
		Players = players,
		Match = MatchStateService.new(),
		Registry = EventRegistry.new(true),
		RealId = realId,
		CleanupCount = 0,
		EliminationCount = 0,
		Context = nil,
		Manager = nil,
		Connections = {},
	}
	table.insert(
		value.Connections,
		Players.PlayerAdded:Connect(function(player)
			players:AddPlayer(player)
		end)
	)
	table.insert(
		value.Connections,
		Players.PlayerRemoving:Connect(function(player)
			players:RemovePlayer(player)
		end)
	)
	currentFixture = value
	return value
end

-- Test fixtures exercise failure paths; they are never registered in the normal bootstrap.
local function definition(value: Fixture, behavior: Behavior): EventTypes.Definition
	return {
		Id = "HarnessFixture",
		MinParticipants = Config.Debug.EventMinimumParticipants,
		StudioOnly = true,
		TimeoutSeconds = Config.Debug.EventTimeoutSeconds,
		Create = function()
			local cleaned = false
			return {
				Start = function(_, context)
					value.Context = context
					if behavior.Start then
						behavior.Start(context)
					end
				end,
				Run = function(_, context)
					if behavior.Run then
						behavior.Run(context)
					end
				end,
				Eliminate = function(_, context, id, reason)
					value.EliminationCount += 1
					if behavior.Eliminate then
						behavior.Eliminate(context, id, reason)
					end
				end,
				Cleanup = function(_, context)
					if cleaned then
						return
					end
					cleaned = true
					value.CleanupCount += 1
					assert(context.IsCancelled(), "Cleanup must invalidate event context first")
					if behavior.Cleanup then
						behavior.Cleanup(context)
					end
				end,
			}
		end,
	}
end

local function start(value: Fixture, onTransition: ((Types.MatchSnapshot) -> ())?, matchCount: number?)
	value.Manager = RoundManager.new(value.Players, value.Match, value.Registry, net, function(snapshot)
		if onTransition then
			onTransition(snapshot)
		end
		if snapshot.State == State.WaitingForPlayers and snapshot.MatchId >= (matchCount or 1) then
			manager(value):Stop("Scenario complete")
		end
	end)
	assert(manager(value):Start(), "Manager failed to start")
	assert(not manager(value):Start(), "Duplicate manager loop was accepted")
end

local function finished(value: Fixture, kind: string)
	awaitCondition(function()
		return not manager(value):GetDebugSnapshot().LoopActive
	end)
	local snapshot = manager(value):GetDebugSnapshot()
	assert(
		snapshot.LastResult and snapshot.LastResult.Kind == kind,
		"Unexpected match result: " .. tostring(snapshot.LastError)
	)
	assert(snapshot.Match.State == State.WaitingForPlayers, "Match did not reset")
	assert(
		snapshot.Match.Round == 0 and snapshot.Match.EventId == nil and snapshot.Match.Result == nil,
		"Stale match state"
	)
	for _, record in snapshot.Players do
		assert(
			record.State == Config.PlayerState.Waiting and not record.InMatch and not record.EliminationReason,
			"Stale player state"
		)
	end
	if kind == "Winner" then
		assert(snapshot.LastResult.WinnerId == value.RealId, "Wrong winner")
	else
		assert(snapshot.LastResult.WinnerId == nil, "Non-winning result contains a winner")
	end
	return snapshot :: typeof(snapshot) & { LastResult: Types.MatchResult }
end

local function eliminateSimulated(value: Fixture, context: EventTypes.EventContext)
	for _, id in context.GetAliveIds() do
		if id ~= value.RealId then
			assert(context.Eliminate(id, "Harness resolution"))
		end
	end
end

local scenarios: { [string]: () -> () } = {}

local function inputFor(instanceId: string): EventProtocol.InputPayload
	return { InstanceId = instanceId, Action = "Choose", Choice = "Split" }
end

-- Exercise the exact receive path used by OnServerEvent, without a second connection.
local function withNetScope(callback: (Fixture, Player, EventNetService.Scope) -> ())
	local value = fixture()
	local player = Players:GetPlayers()[1]
	value.Players:BeginMatch(value.Players:GetWaitingIds())
	local scope: EventNetService.Scope = {
		InstanceId = "harness:transport",
		IsCancelled = function()
			return false
		end,
		IsActive = function()
			return true
		end,
		ResolveParticipant = function(sender)
			return value.Players:GetIdForPlayer(sender)
		end,
		IsEligible = function(id)
			return id == value.RealId
		end,
		Handler = function() end,
	}
	net:RegisterScope(scope)
	local ok, err = xpcall(function()
		callback(value, player, scope)
	end, debug.traceback)
	net:ReleaseScope(scope.InstanceId)
	assert(ok, tostring(err))
end

type SentState = { Player: Player, Payload: any, At: number }
local function withCapturedState(callback: ({ SentState }) -> ())
	local sent: { SentState } = {}
	local remote = net._eventState
	-- Capture the final engine send; all scope/audience/stamping guards still run.
	rawset(net :: any, "_eventState", {
		FireClient = function(_, player: Player, payload: any)
			table.insert(sent, { Player = player, Payload = payload, At = workspace:GetServerTimeNow() })
			-- Keep assertions on captured payloads while exercising the real Studio client.
			remote:FireClient(player, payload)
		end,
	})
	local ok, err = xpcall(function()
		callback(sent)
	end, debug.traceback)
	net._eventState = remote
	assert(ok, tostring(err))
end

function scenarios.EventNetValidation()
	withNetScope(function(value, player, scope)
		local received: { EventProtocol.InputPayload } = {}
		scope.Handler = function(id, payload)
			assert(id == value.RealId, "Client extras changed authenticated identity")
			table.insert(received, payload)
		end
		local function reject(payload: unknown)
			assert(EventProtocol.ValidateInput(payload) == nil, "Malformed known fields accepted")
			net:_receive(player, payload)
			assert(#received == 0, "Malformed input reached handler")
		end
		reject(nil)
		for _, payload in { "garbage", 17, {}, { InstanceId = scope.InstanceId, Action = "Choose" } } :: { unknown } do
			reject(payload)
		end
		for _, choice in { "split", 1, player } :: { unknown } do
			reject({ InstanceId = scope.InstanceId, Action = "Choose", Choice = choice })
		end
		for _, id in { "", string.rep("x", Config.Net.MaxInstanceIdLength + 1), player } :: { unknown } do
			reject({ InstanceId = id, Action = "Choose", Choice = "Split" })
		end
		reject({ InstanceId = scope.InstanceId, Action = "Other", Choice = "Split" })
		assert(net._buckets[player] == nil, "Malformed input consumed rate-limit state")
		for _, extra in
			{ { Target = "test:01", UserId = 123 }, { Outcome = "Win" }, { Evil = player } } :: { { [string]: unknown } }
		do
			local payload: any = inputFor(scope.InstanceId)
			for key, field in extra do
				payload[key] = field
			end
			net:_receive(player, payload)
			local sanitized = received[#received]
			assert(sanitized and sanitized ~= payload, "Input was not copied")
			assert(sanitized.Action == "Choose", "Sanitized input changed action")
			local fields = 0
			for key in sanitized do
				assert(key == "InstanceId" or key == "Action" or key == "Choice", "Unknown field reached handler")
				fields += 1
			end
			assert(fields == 3 and sanitized.Choice == "Split", "Sanitized input lost known fields")
		end
		net:_receive(player, inputFor(scope.InstanceId))
		assert(#received == 4, "Ordinary input failed after malformed and extra-field submissions")
	end)
end

function scenarios.EventNetRateLimit()
	withNetScope(function(_, player, scope)
		local count = 0
		scope.Handler = function()
			count += 1
		end
		for _ = 1, Config.Net.InputBurst * 3 do
			net:_receive(player, inputFor(scope.InstanceId))
		end
		assert(count == Config.Net.InputBurst, "Burst limit did not drop excess")
		task.wait(1 / Config.Net.MaxInputsPerSecond + Config.Match.ActivePollSeconds)
		net:_receive(player, inputFor(scope.InstanceId))
		assert(count == Config.Net.InputBurst + 1, "Bucket did not refill")
		assert(net._inputConnection and net._inputConnection.Connected, "Input connection did not survive spam")
		net:ReleaseScope("stale")
		assert(net._scope == scope and net._buckets[player] ~= nil, "Stale release changed active scope")
		net:ReleaseScope(scope.InstanceId)
		assert(next(net._buckets) == nil, "Scope release retained rate limits")
		net:RegisterScope(scope)
		net:_receive(player, inputFor(scope.InstanceId))
		assert(count == Config.Net.InputBurst + 2, "New scope inherited an exhausted bucket")
	end)
end

function scenarios.EventNetValidationOrder()
	for _, gate in { "Cancelled", "Stale", "Identity", "Eligibility", "Valid" } do
		withNetScope(function(value, player, scope)
			local visited = {}
			scope.IsCancelled = function()
				table.insert(visited, "scope")
				return gate == "Cancelled"
			end
			scope.ResolveParticipant = function(sender)
				table.insert(visited, "identity")
				return if gate == "Identity" then nil else value.Players:GetIdForPlayer(sender)
			end
			scope.IsEligible = function()
				table.insert(visited, "eligibility")
				return gate ~= "Eligibility"
			end
			scope.Handler = function()
				table.insert(visited, "dispatch")
			end
			-- Inbound must not consult the outbound predicate.
			scope.IsActive = function()
				error("Inbound consulted IsActive")
			end
			net:_receive(player, inputFor(if gate == "Stale" then "old" else scope.InstanceId))
			local expected = if gate == "Cancelled" or gate == "Stale"
				then "scope"
				elseif gate == "Identity" then "scope,identity"
				elseif gate == "Eligibility" then "scope,identity,eligibility"
				else "scope,identity,eligibility,dispatch"
			assert(table.concat(visited, ",") == expected, "Validation ladder order changed: " .. gate)
			assert(net._buckets[player] ~= nil, "Scope checks ran before rate accounting")
			net:ReleaseScope(scope.InstanceId)
			table.clear(visited)
			net:_receive(player, inputFor(scope.InstanceId))
			assert(#visited == 0, "Input reached a released scope")
		end)
	end
end

function scenarios.EventNetInputHandlers()
	local value = fixture()
	local player = Players:GetPlayers()[1]
	local handled, continued = 0, false
	local mode = "Error"
	value.Registry:Register(definition(value, {
		Start = function(context)
			context.Net.OnInput(function()
				if mode == "Error" then
					error("EXPECTED input failure")
				end
				if mode == "Yield" then
					task.wait()
					continued = true
				end
				handled += 1
			end, function(id)
				return id == value.RealId
			end)
			assert(not pcall(context.Net.OnInput, function() end, function()
				return true
			end), "Duplicate input registration accepted")
		end,
		Run = function(context)
			local scope = net._scope
			assert(scope, "Missing input scope")
			for _, nextMode in { "Error", "Yield", "Valid" } do
				mode = nextMode
				net:_receive(player, inputFor(scope.InstanceId))
			end
			context.Wait(Config.Match.ActivePollSeconds)
			assert(handled == 1 and not continued, "Input error/yield escaped guard or broke later input")
			eliminateSimulated(value, context)
		end,
	}))
	start(value)
	finished(value, "Winner")
end

function scenarios.EventNetEligibility()
	local value = fixture()
	local player = Players:GetPlayers()[1]
	local handled, continued = 0, false
	local mode = "Unselected"
	value.Registry:Register(definition(value, {
		Start = function(context)
			local scope = net._scope
			assert(scope, "Missing scope before Start")
			net:_receive(player, inputFor(scope.InstanceId))
			assert(not scope.IsEligible(value.RealId), "Input eligible before OnInput")
			context.Net.OnInput(function()
				handled += 1
			end, function(id)
				if mode == "Error" then
					error("EXPECTED eligibility failure")
				end
				if mode == "Yield" then
					task.wait()
					continued = true
				end
				return mode == "Valid" and id == value.RealId
			end)
		end,
		Run = function(context)
			local scope = net._scope
			assert(scope, "Missing eligibility scope")
			for _, nextMode in { "Unselected", "Error", "Yield", "Valid" } do
				mode = nextMode
				net:_receive(player, inputFor(scope.InstanceId))
			end
			context.Wait(Config.Match.ActivePollSeconds)
			assert(handled == 1 and not continued, "Eligibility failed open or yielded")
			value.Players:AddSimulatedParticipant("test:late")
			assert(not scope.IsEligible("test:late"), "Waiting participant eligible")
			assert(value.Players:Eliminate(value.RealId, "Harness eligibility"))
			assert(not scope.IsEligible(value.RealId), "Eliminated participant eligible")
			assert(value.Players:SetSpectating(value.RealId))
			assert(not scope.IsEligible(value.RealId), "Spectating participant eligible")
			value.Players:RemovePlayer(player)
			assert(
				scope.ResolveParticipant(player) == nil and not scope.IsEligible(value.RealId),
				"Removed player eligible"
			)
			manager(value):Stop("Eligibility verified")
		end,
	}))
	start(value)
	finished(value, "Aborted")
end

function scenarios.EventNetCleanupLifecycle()
	withCapturedState(function(sent)
		local value = fixture()
		local player = Players:GetPlayers()[1]
		local handled = 0
		local capturedScope: EventNetService.Scope? = nil
		local worker: thread? = nil
		value.Registry:Register(definition(value, {
			Start = function(context)
				capturedScope = net._scope
				context.Net.OnInput(function()
					handled += 1
				end, function()
					return true
				end)
			end,
			Run = function(_context)
				worker = coroutine.running()
				manager(value):Stop("EXPECTED network cancellation")
				task.wait(Config.Debug.EventTimeoutSeconds)
			end,
			Cleanup = function(context)
				local scope = capturedScope
				assert(scope and scope.IsCancelled() and scope.IsActive(), "Cleanup scope predicates collapsed")
				assert(worker and coroutine.status(worker) == "dead", "Cleanup ran before worker cancellation")
				net:_receive(player, inputFor(scope.InstanceId))
				assert(handled == 0, "Cancelled input dispatched")
				context.Net.Broadcast({ Kind = EventProtocol.Kind.Ended })
				assert(#sent == 1 and sent[1].Payload.Kind == EventProtocol.Kind.Ended, "Cleanup could not send Ended")
			end,
		}))
		start(value)
		finished(value, "Aborted")
		assert(value.CleanupCount == 1 and value.EliminationCount == 0, "Cancellation changed event outcomes")
		local context, scope = value.Context, capturedScope
		assert(context and scope and not scope.IsActive() and net._scope == nil, "Cleanup did not release scope")
		context.Net.Broadcast({ Kind = EventProtocol.Kind.Ended })
		context.Net.SendTo(value.RealId, { Kind = EventProtocol.Kind.Ended })
		assert(#sent == 1, "Released context sent state")
		assert(
			context.GetPlayer(value.RealId) == nil and context.GetParticipantId(player) == nil,
			"Expired identity lookup"
		)
		assert(not pcall(context.Net.OnInput, function() end, function()
			return true
		end), "Expired registration accepted")
	end)
end

function scenarios.EventNetScopeIsolation()
	withCapturedState(function(sent)
		local connection = net._inputConnection
		assert(connection and connection.Connected, "Missing shared input connection")
		assert(not pcall(EventNetService.new), "Duplicate network service constructed")
		local oldId: string? = nil
		local oldContext: EventTypes.EventContext? = nil
		for index = 1, 2 do
			local value = fixture()
			local player = Players:GetPlayers()[1]
			local received = 0
			value.Registry:Register(definition(value, {
				Start = function(context)
					received = 0
					local scope = net._scope
					assert(scope, "Fixture did not register scope")
					assert(not pcall(net.RegisterScope, net, scope), "Duplicate scope accepted")
					context.Net.OnInput(function(id)
						assert(id == value.RealId, "Resolved against another fixture")
						received += 1
					end, function(id)
						return id == value.RealId
					end)
					if index == 2 then
						assert(oldId and oldContext, "First fixture did not capture its scope")
						net:_receive(player, inputFor(oldId))
						assert(
							received == 0,
							"Cross-fixture replay dispatched: " .. oldId .. " -> " .. scope.InstanceId
						)
						assert(oldId ~= scope.InstanceId, "Fresh fixture reused an InstanceId")
						local before = #sent
						oldContext.Net.SendTo(value.RealId, { Kind = EventProtocol.Kind.Ended })
						oldContext.Net.Broadcast({ Kind = EventProtocol.Kind.Ended })
						net:ReleaseScope(oldId)
						assert(#sent == before and net._scope == scope, "Stale context affected newer scope")
					end
					net:_receive(player, inputFor(scope.InstanceId))
					assert(received == 1, "Fresh input was lost or dispatched twice")
					oldId, oldContext = scope.InstanceId, context
				end,
				Run = function(context)
					eliminateSimulated(value, context)
				end,
			}))
			-- Two matches give fixture 1 a MatchId=2 id, so the stale replay stays distinct.
			start(value, nil, if index == 1 then Config.Debug.CompletedMatchCount else nil)
			finished(value, "Winner")
			assert(net._scope == nil and next(net._buckets) == nil, "Fixture left network state")
			assert(net._inputConnection == connection and connection.Connected, "Fixture replaced input connection")
			for _, item in value.Connections do
				item:Disconnect()
			end
		end
	end)
end

function scenarios.EventNetOutboundState()
	withCapturedState(function(sent)
		local value = fixture()
		local player = Players:GetPlayers()[1]
		value.Registry:Register(definition(value, {
			Start = function(context)
				assert(context.TestProfile, "Harness lost its timing profile")
				assert(
					context.GetPlayer(value.RealId) == player and context.GetParticipantId(player) == value.RealId,
					"Context identity lookup failed"
				)
				local payload = {
					Kind = EventProtocol.Kind.Locked,
					LockedCount = 0,
					InstanceId = "wrong",
					MatchId = -1,
					Round = -1,
					EventId = "wrong",
				}
				context.Net.SendTo(value.RealId, payload)
				context.Net.SendTo("test:01", payload)
				context.Net.SendTo("missing", payload)
				assert(#sent == 1, "SendTo did not ignore simulated/unknown ids")
				local message = sent[1].Payload
				local scope = net._scope
				assert(
					scope
						and message.InstanceId == scope.InstanceId
						and message.EventId == "HarnessFixture"
						and message.MatchId == context.MatchId
						and message.Round == context.Round,
					"Scope metadata not stamped"
				)
				assert(
					message.Kind == EventProtocol.Kind.Locked and message.LockedCount == 0 and message ~= payload,
					"Payload body lost"
				)
				assert(payload.InstanceId == "wrong" and payload.MatchId == -1, "Stamp mutated event payload")
				context.Net.Broadcast({ Kind = EventProtocol.Kind.Locked, LockedCount = 0 })
				assert(#sent == 2, "Broadcast omitted alive player")
			end,
			Run = function(context)
				assert(value.Players:Eliminate(value.RealId, "Harness audience"))
				context.Net.Broadcast({ Kind = EventProtocol.Kind.Locked, LockedCount = 0 })
				assert(#sent == 3, "Broadcast omitted eliminated player")
				assert(value.Players:SetSpectating(value.RealId))
				context.Net.Broadcast({ Kind = EventProtocol.Kind.Locked, LockedCount = 0 })
				assert(#sent == 4, "Broadcast omitted spectating player")
				value.Players:RemovePlayer(player)
				context.Net.Broadcast({ Kind = EventProtocol.Kind.Ended })
				value.Players:AddPlayer(player)
				context.Net.Broadcast({ Kind = EventProtocol.Kind.Ended })
				assert(#sent == 4, "Broadcast included removed/lobby player")
				for _, item in sent do
					assert(item.Player == player, "Wrong outbound recipient")
				end
				manager(value):Stop("Outbound state verified")
			end,
		}))
		start(value)
		finished(value, "Aborted")
	end)
end

function scenarios.PlayerMappingLifecycle()
	local value = fixture()
	local players = value.Players
	local player = Players:GetPlayers()[1]
	local id = value.RealId
	assert(players:GetPlayer(id) == player, "Registered player lookup failed")
	assert(players:GetIdForPlayer(player) == id, "Registered player reverse lookup failed")
	assert(players:GetPlayer("missing") == nil, "Unknown participant resolved to a player")
	assert(players:GetPlayer("test:01") == nil, "Simulated participant resolved to a player")
	assert(PlayerStateService.new():GetIdForPlayer(player) == nil, "Unregistered player resolved to an id")

	players:BeginMatch(players:GetWaitingIds())
	assert(players:Eliminate(id, "Harness mapping lifecycle"))
	assert(players:AddPlayer(player) == id, "Duplicate registration changed the id")
	assert(players:GetSnapshot()[id].State == Config.PlayerState.Eliminated, "Duplicate registration reset state")
	assert(players:SetSpectating(id))
	assert(players:GetPlayer(id) == player and players:GetIdForPlayer(player) == id, "Spectating lost the mapping")
	for _, record in players:GetSnapshot() do
		for _, field in record do
			assert(typeof(field) ~= "Instance", "Participant snapshot contains an Instance")
		end
	end
	players:ResetMatch()
	assert(players:GetPlayer(id) == player and players:GetIdForPlayer(player) == id, "Reset lost the mapping")

	players:RemoveParticipant(id)
	assert(players:GetPlayer(id) == nil and players:GetIdForPlayer(player) == nil, "Removal retained the mapping")
	assert(players:GetSnapshot()[id] == nil, "Removal retained the participant")
	players:RemoveParticipant(id)
	assert(players:AddPlayer(player) == id, "Re-registration changed the id")
	assert(players:GetPlayer(id) == player and players:GetIdForPlayer(player) == id, "Re-registration lost mapping")
	players:RemovePlayer(player)
	assert(players:GetPlayer(id) == nil and players:GetIdForPlayer(player) == nil, "RemovePlayer retained mapping")
	assert(players:GetSnapshot()[id] == nil, "RemovePlayer retained the participant")
end

function scenarios.InMatchAudience()
	local value = fixture()
	local players = value.Players
	assert(#players:GetInMatchIds() == 0, "Waiting contestants included in match audience")
	players:BeginMatch({ "test:03", value.RealId, "test:02", "test:01" })
	local expected = { value.RealId, "test:01", "test:02", "test:03" }
	assert(table.concat(players:GetInMatchIds(), ",") == table.concat(expected, ","), "Audience is not sorted")
	players:AddSimulatedParticipant("test:late")
	assert(players:Eliminate("test:01", "Harness audience membership"))
	assert(players:Eliminate("test:02", "Harness audience membership"))
	assert(players:SetSpectating("test:02"))
	assert(
		table.concat(players:GetInMatchIds(), ",") == table.concat(expected, ","),
		"Audience excluded eliminated/spectating contestants or included waiting contestants"
	)
	local copy = players:GetInMatchIds()
	table.clear(copy)
	assert(table.concat(players:GetInMatchIds(), ",") == table.concat(expected, ","), "Audience query mutated service")
	players:RemoveParticipant("test:01")
	assert(
		table.concat(players:GetInMatchIds(), ",") == table.concat({ value.RealId, "test:02", "test:03" }, ","),
		"Removed contestant remains in audience"
	)
	players:ResetMatch()
	assert(#players:GetInMatchIds() == 0, "Reset retained a match audience")
	players:BeginMatch({ "test:late", value.RealId })
	assert(
		table.concat(players:GetInMatchIds(), ",") == table.concat({ value.RealId, "test:late" }, ","),
		"Next match audience retained stale membership"
	)
end

function scenarios.ServicesAndRegistry()
	local value = fixture()
	assert(not pcall(function()
		value.Match:Transition(State.EventActive)
	end), "Invalid state transition was accepted")
	local copy = value.Players:GetSnapshot()
	copy[value.RealId].State = Config.PlayerState.Eliminated
	assert(value.Players:GetSnapshot()[value.RealId].State == Config.PlayerState.Waiting, "Snapshot mutated service")
	local production = EventRegistry.new()
	assert(not pcall(function()
		production:Register(DebugEvent)
	end), "Normal registry accepted DebugEvent")
	for _, id in { "FixtureA", "FixtureB" } do
		local event = definition(value, {})
		event.Id = id
		event.MinParticipants = Config.Match.MinimumPlayers
		event.StudioOnly = false
		production:Register(event)
	end
	local random = Random.new(Config.Debug.RandomSeed)
	local selected = production:Select("FixtureA", Config.Match.MinimumPlayers, random)
	assert(selected and selected.Id == "FixtureB", "Production repeat rule failed")
	assert(production:Select(nil, Config.Match.MinimumPlayers - 1, random) == nil, "Eligibility minimum ignored")
	local single = EventRegistry.new()
	local onlyEvent = definition(value, {})
	onlyEvent.Id = "OnlyEvent"
	onlyEvent.StudioOnly = false
	single:Register(onlyEvent)
	local fallback = single:Select("OnlyEvent", Config.Match.MinimumPlayers, random)
	assert(fallback and fallback.Id == "OnlyEvent", "Only eligible production event did not repeat")
	assert(fallback.TimeoutSeconds == onlyEvent.TimeoutSeconds, "Registry changed the event-specific timeout")
	value.Registry:Register(DebugEvent)
	local debugSelection = value.Registry:Select("DebugEvent", Config.Match.MinimumPlayers, random)
	assert(debugSelection and debugSelection.Id == "DebugEvent", "Single DebugEvent fallback failed")
	value.Registry:Register(definition(value, {}))
	local eligible = value.Registry:GetEligible("HarnessFixture", Config.Match.MinimumPlayers)
	assert(#eligible == 1 and eligible[1].Id == "DebugEvent", "Previous event repeated despite an alternative")
	local event = DebugEvent.Create()
	local cleanupCalls = 0
	local context: EventTypes.EventContext = {
		MatchId = 0,
		Round = 0,
		Random = Random.new(Config.Debug.RandomSeed),
		TestProfile = true,
		GetInMatchIds = function()
			return {}
		end,
		GetCard = function()
			return nil
		end,
		GetPlayer = function()
			return nil
		end,
		GetParticipantId = function()
			return nil
		end,
		HoldPresentation = function() end,
		Net = { SendTo = function() end, Broadcast = function() end, OnInput = function() end },
		GetAliveIds = function()
			return {}
		end,
		Eliminate = function()
			return false
		end,
		IsCancelled = function()
			return true
		end,
		Wait = function()
			return false
		end,
		Log = function()
			cleanupCalls += 1
		end,
	}
	event:Cleanup(context)
	event:Cleanup(context)
	assert(cleanupCalls == 1, "DebugEvent cleanup is not idempotent")
end

function scenarios.FullLoop()
	local value = fixture()
	value.Registry:Register(DebugEvent)
	start(value, nil, Config.Debug.CompletedMatchCount)
	local snapshot = finished(value, "Winner")
	assert(snapshot.CompletedMatches == Config.Debug.CompletedMatchCount, "Second match did not complete")
	local expected: { string } = { State.WaitingForPlayers, State.Countdown, State.Intro }
	local eventStates: { string } = { State.EventStarting, State.EventActive, State.EventEnding, State.CheckWinner }
	local endingStates: { string } = { State.MatchEnding, State.Reset, State.WaitingForPlayers }
	for _ = 1, Config.Match.MinimumPlayers - 1 do
		for _, state in eventStates do
			table.insert(expected, state)
		end
	end
	for _, state in endingStates do
		table.insert(expected, state)
	end
	assert(table.concat(snapshot.LastHistory, ",") == table.concat(expected, ","), "Unexpected full lifecycle sequence")
end

function scenarios.CountdownDrop()
	local value = fixture()
	value.Registry:Register(DebugEvent)
	start(value, function(snapshot)
		if snapshot.State == State.Countdown then
			value.Players:RemoveParticipant("test:01")
			value.Players:AddSimulatedParticipant("test:01")
		elseif snapshot.State == State.WaitingForPlayers then
			manager(value):Stop("Countdown cancellation verified")
		end
	end)
	awaitCondition(function()
		return not manager(value):GetDebugSnapshot().LoopActive
	end)
	assert(manager(value):GetDebugSnapshot().CompletedMatches == 0, "Countdown drop started a match")
	assert(value.Match:GetSnapshot().State == State.WaitingForPlayers, "Countdown did not return to waiting")
end

function scenarios.BelowMinimum()
	local value = fixture()
	value.Players:RemoveParticipant("test:01")
	value.Registry:Register(DebugEvent)
	start(value)
	task.wait(Config.Debug.StageDelaySeconds)
	assert(value.Match:GetSnapshot().State == State.WaitingForPlayers, "Started below minimum")
	manager(value):Stop("Minimum verified")
	awaitCondition(function()
		return not manager(value):GetDebugSnapshot().LoopActive
	end)
end

function scenarios.EliminationAndLateJoin()
	local value = fixture()
	value.Registry:Register(definition(value, {
		Start = function(context)
			assert(not context.Eliminate(value.RealId, "Too early"), "Elimination allowed before EventActive")
		end,
		Run = function(context)
			assert(not context.Eliminate("test:late", "Not in roster"), "Late join entered match")
			assert(not context.Eliminate("missing", "Unknown contestant"), "Unknown participant was eliminated")
			assert(context.Eliminate("test:01", "First elimination"), "Valid elimination was rejected")
			assert(
				value.Players:GetSnapshot()["test:01"].State == Config.PlayerState.Eliminated,
				"Elimination was delayed"
			)
			assert(not context.Eliminate("test:01", "Duplicate"), "Duplicate elimination accepted")
			eliminateSimulated(value, context)
		end,
	}))
	start(value, function(snapshot)
		if snapshot.State == State.Intro then
			value.Players:AddSimulatedParticipant("test:late")
		elseif snapshot.State == State.EventEnding then
			assert(
				value.Players:GetSnapshot()["test:01"].State == Config.PlayerState.Spectating,
				"Missing spectating transition"
			)
			assert(
				value.Players:GetSnapshot()["test:late"].State == Config.PlayerState.Waiting,
				"Late join left waiting"
			)
		end
	end)
	finished(value, "Winner")
	assert(
		value.CleanupCount == 1 and value.EliminationCount == Config.Match.MinimumPlayers - 1,
		"Wrong lifecycle callback counts"
	)
	value.Players:BeginMatch(value.Players:GetWaitingIds())
	local oldContext = value.Context
	assert(oldContext, "Event context was not captured")
	assert(not oldContext.Eliminate(value.RealId, "Stale callback in next match"), "Stale event could eliminate")
	assert(
		value.Players:GetSnapshot()[value.RealId].State == Config.PlayerState.Alive,
		"Stale callback changed the new roster"
	)
	value.Players:ResetMatch()
end

function scenarios.ActiveDepartures()
	local value = fixture()
	value.Registry:Register(definition(value, {
		Run = function(context)
			for _, id in context.GetAliveIds() do
				if id ~= value.RealId then
					value.Players:RemoveParticipant(id)
				end
			end
			context.Wait(Config.Debug.EventTimeoutSeconds)
		end,
	}))
	start(value)
	finished(value, "Winner")
	assert(value.CleanupCount == 1, "Departure did not clean up active event")
end

function scenarios.StaleCallbackNextEvent()
	local value = fixture()
	local oldContext: EventTypes.EventContext? = nil
	local rounds = 0
	local behavior: Behavior = {
		Run = function(context)
			rounds += 1
			if rounds == 1 then
				oldContext = context
				assert(context.Eliminate("test:01", "First event"), "First event elimination rejected")
			else
				assert(oldContext, "First event did not provide a context")
				assert(
					not oldContext.Eliminate(value.RealId, "Expired event"),
					"Expired event affected an active new event"
				)
				eliminateSimulated(value, context)
			end
		end,
	}
	for _, id in { "StaleFixtureA", "StaleFixtureB" } do
		local event = definition(value, behavior)
		event.Id = id
		value.Registry:Register(event)
	end
	start(value)
	finished(value, "Winner")
	assert(rounds == 2 and value.CleanupCount == 2, "Expected two independent event lifecycles")
end

function scenarios.ZeroSurvivors()
	local value = fixture()
	value.Registry:Register(definition(value, {
		Run = function(context)
			for _, id in context.GetAliveIds() do
				assert(context.Eliminate(id, "Simultaneous elimination"))
			end
		end,
	}))
	start(value)
	finished(value, "NoWinner")
end

for _, phase in { "Start", "Run", "Eliminate", "Cleanup" } do
	scenarios[phase .. "Failure"] = function()
		local value = fixture()
		local behavior: Behavior = {
			Run = function(context)
				eliminateSimulated(value, context)
			end,
		}
		local function fail()
			error("EXPECTED harness " .. phase .. " failure", 0)
		end
		if phase == "Start" then
			behavior.Start = fail
		elseif phase == "Run" then
			behavior.Run = fail
		elseif phase == "Eliminate" then
			behavior.Eliminate = fail
		else
			behavior.Cleanup = fail
		end
		value.Registry:Register(definition(value, behavior))
		start(value)
		local snapshot = finished(value, "Aborted")
		assert(
			string.find(snapshot.LastResult.Reason or "", "EXPECTED harness " .. phase .. " failure", 1, true),
			"Wrong failure"
		)
		assert(value.CleanupCount == 1, "Failure skipped cleanup")
	end
end

function scenarios.Timeout()
	local value = fixture()
	local continued = false
	value.Registry:Register(definition(value, {
		Run = function()
			task.wait(Config.Debug.EventTimeoutSeconds + Config.Debug.StageDelaySeconds)
			continued = true
		end,
	}))
	start(value)
	local snapshot = finished(value, "Aborted")
	assert(string.find(snapshot.LastResult.Reason or "", "Event timed out", 1, true), "Missing timeout diagnosis")
	assert(value.CleanupCount == 1 and not continued, "Timed-out worker survived cleanup")
end

function scenarios.NoEligibleEvent()
	local value = fixture()
	local event = definition(value, {
		Run = function(context)
			assert(context.Eliminate("test:01", "Leave multiple survivors"))
		end,
	})
	-- Actual minimum-player ineligibility still aborts safely; repetition alone no longer does.
	event.MinParticipants = Config.Match.MinimumPlayers
	value.Registry:Register(event)
	start(value)
	local snapshot = finished(value, "Aborted")
	assert(string.find(snapshot.LastResult.Reason or "", "No eligible event", 1, true), "Missing eligibility diagnosis")
	assert(value.CleanupCount == 1, "Selection failure repeated or skipped cleanup")
end

function scenarios.StopDuringEvent()
	local value = fixture()
	value.Registry:Register(definition(value, {
		Run = function(context)
			manager(value):Stop("EXPECTED harness stop")
			context.Wait(Config.Debug.EventTimeoutSeconds)
		end,
	}))
	start(value)
	finished(value, "Aborted")
	assert(value.CleanupCount == 1, "Stopping the manager repeated or skipped cleanup")
end

function scenarios.ProductionTimeoutValidation()
	local value = fixture()
	local production = EventRegistry.new()
	local event = definition(value, {})
	event.StudioOnly = false
	event.TimeoutSeconds = nil
	assert(not pcall(function()
		production:Register(event)
	end), "Production event without timeout accepted")
	for _, timeout in { 0, -1, math.huge, 0 / 0 } do
		event.TimeoutSeconds = timeout
		assert(not pcall(function()
			production:Register(event)
		end), "Invalid timeout accepted")
	end
	event.TimeoutSeconds = Config.Debug.EventTimeoutSeconds
	production:Register(event)
	assert(#production:GetEligible(nil, Config.Match.MinimumPlayers) == 1, "Valid production definition rejected")
	local studioEvent = definition(value, {})
	studioEvent.TimeoutSeconds = nil
	value.Registry:Register(studioEvent)
	assert(
		#value.Registry:GetEligible(nil, Config.Match.MinimumPlayers) == 1,
		"Optional Studio fixture timeout rejected"
	)
end

function scenarios.ProductionFallbackAndNewMatch()
	local value = fixture()
	local event = definition(value, {
		Run = function(context)
			local ids = context.GetAliveIds()
			assert(context.Eliminate(ids[#ids], "Production fallback proof"), "Fallback elimination rejected")
		end,
	})
	event.StudioOnly = false
	value.Registry:Register(event)
	start(value, nil, Config.Debug.CompletedMatchCount)
	local snapshot = finished(value, "Winner")
	assert(snapshot.CompletedMatches == Config.Debug.CompletedMatchCount, "Previous event stalled the next match")
	assert(
		value.CleanupCount == (Config.Match.MinimumPlayers - 1) * Config.Debug.CompletedMatchCount,
		"Fallback skipped an event"
	)
end

function scenarios.EligibilityChanges()
	local value = fixture()
	local production = EventRegistry.new()
	local first = definition(value, {})
	first.Id = "LowMinimum"
	first.StudioOnly = false
	local other = definition(value, {})
	other.Id = "HighMinimum"
	other.MinParticipants = Config.Match.MinimumPlayers
	other.StudioOnly = false
	production:Register(first)
	production:Register(other)
	local random = Random.new(Config.Debug.RandomSeed)
	local alternate = production:Select(first.Id, Config.Match.MinimumPlayers, random)
	assert(alternate and alternate.Id == other.Id, "Ignored eligible alternative")
	local fallback = production:Select(first.Id, Config.Match.MinimumPlayers - 1, random)
	assert(fallback and fallback.Id == first.Id, "Ineligible alternative blocked fallback")
end

function scenarios.ClearEventAndRecoverState()
	local value = fixture()
	value.Match:Transition(State.Countdown)
	value.Match:BeginMatch(1)
	value.Players:BeginMatch(value.Players:GetWaitingIds())
	value.Match:Transition(State.Intro)
	value.Match:Transition(State.EventStarting, { EventId = "OldEvent", Round = 1 })
	value.Match:Transition(State.EventActive)
	assert(value.Match:GetSnapshot().EventId == "OldEvent", "Omitted EventId should preserve it")
	value.Match:Transition(State.EventEnding, { ClearEventId = true })
	assert(value.Match:GetSnapshot().EventId == nil, "Explicit EventId clearing failed")
	value.Players:Eliminate(value.RealId, "Recovery fixture")
	value.Match:Recover()
	value.Players:ResetMatch()
	local snapshot = value.Match:GetSnapshot()
	assert(
		snapshot.State == State.WaitingForPlayers
			and snapshot.Round == 0
			and not snapshot.EventId
			and not snapshot.Deadline
			and not snapshot.Result,
		"Incomplete recovery reset"
	)
	assert(#value.Players:GetWaitingIds() == Config.Match.MinimumPlayers, "Players were not recovered")
end

function scenarios.ServerDeadlines()
	local value = fixture()
	value.Registry:Register(definition(value, {
		Run = function(context)
			eliminateSimulated(value, context)
		end,
	}))
	local checked = 0
	start(value, function(snapshot)
		local deadline = snapshot.Deadline
		if deadline then
			local remaining = deadline - workspace:GetServerTimeNow()
			assert(
				remaining >= -Config.Match.ActivePollSeconds and remaining <= Config.Debug.EventTimeoutSeconds,
				"Deadline is not server absolute time"
			)
			checked += 1
		end
	end)
	finished(value, "Winner")
	assert(checked >= 6, "Expected countdown, intro, active event, ending, and reset deadlines")
end

for _, kind in { "Winner", "NoWinner" } do
	scenarios["ShutdownPreserves" .. kind] = function()
		local value = fixture()
		value.Registry:Register(definition(value, {
			Run = function(context)
				if kind == "Winner" then
					eliminateSimulated(value, context)
				else
					for _, id in context.GetAliveIds() do
						context.Eliminate(id, "No-winner shutdown fixture")
					end
				end
			end,
		}))
		start(value, function(snapshot)
			if snapshot.State == State.CheckWinner then
				manager(value):Stop("Shutdown at completed outcome")
			end
		end)
		finished(value, kind)
	end
end

function scenarios.StopDuringFinalElimination()
	local value = fixture()
	local stopped = false
	value.Registry:Register(definition(value, {
		Run = function(context)
			eliminateSimulated(value, context)
		end,
		Eliminate = function()
			if #value.Players:GetAliveIds() == 1 then
				assert(value.Match:GetSnapshot().State == State.EventActive, "Missed elimination window")
				stopped = true
				manager(value):Stop("Shutdown during final elimination")
			end
		end,
	}))
	start(value)
	finished(value, "Winner")
	assert(stopped and value.CleanupCount == 1, "Final event did not stop and clean up exactly once")
end

function scenarios.UnexpectedRecovery()
	local value = fixture()
	value.Registry:Register(definition(value, {
		Run = function(context)
			eliminateSimulated(value, context)
		end,
	}))
	local failed = false
	start(value, function(snapshot)
		if snapshot.State == State.MatchEnding and not failed then
			failed = true
			error("EXPECTED unexpected match-ending failure", 0)
		end
	end, Config.Debug.CompletedMatchCount)
	local snapshot = finished(value, "Winner")
	assert(failed and snapshot.Recoveries == 1 and not snapshot.NeedsRecovery, "Unexpected error did not recover")
	assert(snapshot.CompletedMatches == Config.Debug.CompletedMatchCount, "Loop did not complete the following match")
end

function scenarios.RecoveryRetriesBothServices()
	local value = fixture()
	value.Registry:Register(definition(value, {
		Run = function(context)
			eliminateSimulated(value, context)
		end,
	}))
	local playerResets, matchResets = 0, 0
	local resetPlayers = value.Players.ResetMatch
	local recoverMatch = value.Match.Recover
	-- Deliberate fault injection bypasses sealed class layout only in these test instances.
	rawset(value.Players :: any, "ResetMatch", function(self: PlayerStateService.Service)
		playerResets += 1
		if playerResets <= 2 then
			error("EXPECTED player reset failure", 0)
		end
		resetPlayers(self)
	end)
	rawset(value.Match :: any, "Recover", function(self: MatchStateService.Service)
		matchResets += 1
		recoverMatch(self)
	end)
	start(value, nil, Config.Debug.CompletedMatchCount)
	local snapshot = finished(value, "Winner")
	assert(playerResets >= 4 and matchResets == 2, "Recovery did not retry both services")
	assert(
		snapshot.Recoveries == 1 and snapshot.CompletedMatches == Config.Debug.CompletedMatchCount,
		"Recovery loop stalled"
	)
end

function scenarios.StartGateRecovery()
	local value = fixture()
	value.Registry:Register(definition(value, {
		Run = function(context)
			eliminateSimulated(value, context)
		end,
	}))
	local getEligible = value.Registry.GetEligible
	local failed = false
	rawset(
		value.Registry :: any,
		"GetEligible",
		function(self: EventRegistry.Registry, previous: string?, count: number)
			if not failed then
				failed = true
				error("EXPECTED start-gate failure", 0)
			end
			return getEligible(self, previous, count)
		end
	)
	start(value)
	local snapshot = finished(value, "Winner")
	assert(snapshot.Recoveries == 1, "Start-gate error permanently stopped the loop")
end

type SplitResult = {
	Value: Fixture,
	Event: any,
	Context: EventTypes.EventContext,
	Sent: { SentState },
	EndingPlayers: { [string]: Types.ParticipantSnapshot },
}
local releaseFixture: () -> ()

local function stateMessage(sent: { SentState }, kind: string): any?
	for _, item in sent do
		if item.Payload.Kind == kind then
			return item.Payload
		end
	end
	return nil
end

-- Choices is an array of { UserId, Choice } records, so identity is read from the record
-- rather than a table key: RemoteEvent coerces every key to a string.
local function choiceFor(reveal: any, userId: number): string?
	for _, record in reveal.Choices do
		if record.UserId == userId then
			return record.Choice
		end
	end
	return nil
end

local function splitObserver(value: Fixture)
	assert(value.Players:Eliminate(value.RealId, "Harness observer"))
	assert(value.Players:SetSpectating(value.RealId))
end

local function splitDecision(event: any)
	awaitCondition(function()
		return event._phase == "Decision"
	end)
end

local function splitSubmit(
	event: any,
	context: EventTypes.EventContext,
	id: string,
	choice: EventProtocol.Choice
): boolean
	return event:_submit(context, id, choice)
end

local function splitRound(
	setup: ((Fixture) -> ())?,
	act: ((Fixture, any, EventTypes.EventContext, { SentState }) -> ())?
): SplitResult
	local result: SplitResult? = nil
	withCapturedState(function(sent)
		local value = fixture()
		local event: any = nil
		local context: EventTypes.EventContext? = nil
		local endingPlayers: { [string]: Types.ParticipantSnapshot }? = nil
		local actionDone = false
		local actionError: string? = nil
		local wrapped: EventTypes.Definition = {
			Id = SplitOrSteal.Id,
			MinParticipants = SplitOrSteal.MinParticipants,
			TimeoutSeconds = Config.Debug.SplitOrSteal.TimeoutSeconds,
			Create = function(): EventTypes.Event
				event = SplitOrSteal.Create()
				local originalStart = event.Start
				rawset(event, "Start", function(self: any, eventContext: EventTypes.EventContext)
					if setup then
						setup(value)
					end
					local aliveAtSelection: { [string]: boolean } = {}
					for _, id in eventContext.GetAliveIds() do
						aliveAtSelection[id] = true
					end
					originalStart(self, eventContext)
					for _, id in self._selected do
						assert(aliveAtSelection[id], "Selection included an ineligible contestant")
					end
					context = eventContext
					if act then
						task.spawn(function()
							local ok, err = xpcall(function()
								act(value, self, eventContext, sent)
							end, debug.traceback)
							if not ok then
								actionError = tostring(err)
							end
							actionDone = true
						end)
					else
						actionDone = true
					end
				end)
				return event
			end,
		}
		value.Registry:Register(wrapped)
		start(value, function(snapshot)
			if snapshot.State == State.EventEnding then
				endingPlayers = value.Players:GetSnapshot()
				manager(value):Stop("One Split or Steal round complete")
			end
		end)
		finished(value, "Aborted")
		awaitCondition(function()
			return actionDone
		end)
		assert(actionError == nil, tostring(actionError))
		assert(event and context and endingPlayers, "Split or Steal round was not observed")
		result = {
			Value = value,
			Event = event,
			Context = context,
			Sent = sent,
			EndingPlayers = endingPlayers,
		}
	end)
	releaseFixture()
	return result :: SplitResult
end

local function resolvedRound(choiceA: EventProtocol.Choice?, choiceB: EventProtocol.Choice?): SplitResult
	return splitRound(splitObserver, function(_, event, context)
		splitDecision(event)
		if choiceA then
			assert(splitSubmit(event, context, event._selected[1], choiceA))
		end
		if choiceB then
			assert(splitSubmit(event, context, event._selected[2], choiceB))
		end
	end)
end

function scenarios.HarnessSyntheticIdentity()
	local value = fixture()
	local before = value.Players:GetSnapshot()
	local real = Players:GetPlayers()[1]
	assert(before[value.RealId].UserId == real.UserId, "Real player identity changed")
	local seen: { [number]: boolean } = {}
	for index = 1, Config.Match.MinimumPlayers - 1 do
		local id = string.format("test:%02d", index)
		local userId = before[id].UserId
		assert(userId and userId == -index and not seen[userId] and userId ~= real.UserId, "Synthetic ids overlap")
		seen[userId] = true
		local card = value.Players:GetCard(id)
		assert(card and card.UserId == userId and card.DisplayName == id, "Simulated card invalid")
	end
	local realCard = value.Players:GetCard(value.RealId)
	assert(
		realCard and realCard.UserId == real.UserId and realCard.DisplayName == real.DisplayName,
		"Real card invalid"
	)
	assert(value.Players:GetCard("unknown") == nil, "Unknown card resolved")
	value.Players:RemoveParticipant("test:01")
	value.Players:AddSimulatedParticipant("test:01")
	local restored = value.Players:GetCard("test:01")
	assert(restored and restored.UserId == -1, "Synthetic id was not sticky")
end

function scenarios.SplitOrStealSelection()
	local first = splitRound(splitObserver)
	local second = splitRound(splitObserver)
	local selected = first.Event._selected
	assert(#selected == 2 and selected[1] ~= selected[2], "Selection did not pick two distinct ids")
	assert(table.concat(selected, ",") == table.concat(second.Event._selected, ","), "Seeded selection drifted")
	for _, id in selected do
		assert(first.Value.Players:GetCard(id), "Selected contestant was absent at selection")
	end
end

function scenarios.SplitOrStealSplitSplit()
	local round = resolvedRound("Split", "Split")
	local reveal = stateMessage(round.Sent, "Revealed")
	assert(reveal and reveal.Outcome == "Resolved" and #reveal.EliminatedUserIds == 0, "Split/Split outcome wrong")
	for _, id in round.Event._selected do
		assert(round.EndingPlayers[id].State == Config.PlayerState.Alive, "Splitter was eliminated")
	end
end

function scenarios.SplitOrStealSplitSteal()
	local round = resolvedRound("Split", "Steal")
	local reveal = stateMessage(round.Sent, "Revealed")
	local a, b = round.Event._selected[1], round.Event._selected[2]
	assert(reveal and reveal.EliminatedUserIds[1] == round.Event._cards[1].UserId, "Wrong splitter eliminated")
	assert(round.EndingPlayers[a].EliminationReason == EventCopy.EliminationReasons.SplitAgainstSteal, "Wrong reason")
	assert(round.EndingPlayers[b].State == Config.PlayerState.Alive, "Stealer was eliminated")
end

function scenarios.SplitOrStealStealSplit()
	local round = resolvedRound("Steal", "Split")
	local reveal = stateMessage(round.Sent, "Revealed")
	local a, b = round.Event._selected[1], round.Event._selected[2]
	assert(reveal and reveal.EliminatedUserIds[1] == round.Event._cards[2].UserId, "Wrong splitter eliminated")
	assert(round.EndingPlayers[b].EliminationReason == EventCopy.EliminationReasons.SplitAgainstSteal, "Wrong reason")
	assert(round.EndingPlayers[a].State == Config.PlayerState.Alive, "Stealer was eliminated")
end

function scenarios.SplitOrStealStealSteal()
	local round = resolvedRound("Steal", "Steal")
	local reveal = stateMessage(round.Sent, "Revealed")
	assert(reveal and #reveal.EliminatedUserIds == 2, "Mutual Steal did not eliminate both")
	for _, id in round.Event._selected do
		assert(round.EndingPlayers[id].EliminationReason == EventCopy.EliminationReasons.MutualSteal, "Wrong reason")
	end
end

function scenarios.SplitOrStealTimeout()
	local round = resolvedRound(nil, nil)
	local reveal = stateMessage(round.Sent, "Revealed")
	assert(
		reveal and reveal.Outcome == "Resolved" and #reveal.EliminatedUserIds == 0,
		"Timeout did not default to Split"
	)
	for _, card in round.Event._cards do
		assert(choiceFor(reveal, card.UserId) == "Split", "Missing default choice")
	end
end

function scenarios.SplitOrStealOneSilent()
	local round = resolvedRound("Steal", nil)
	local reveal = stateMessage(round.Sent, "Revealed")
	assert(reveal and reveal.EliminatedUserIds[1] == round.Event._cards[2].UserId, "Silent player did not default")
end

function scenarios.SplitOrStealEarlyResolve()
	local round = resolvedRound("Split", "Split")
	local suspense = stateMessage(round.Sent, "Suspense")
	assert(suspense and suspense.SuspenseUntil < round.Event._decisionDeadline, "Both locks did not end decision early")
end

function scenarios.SplitOrStealDisconnect()
	local round = splitRound(splitObserver, function(value, event, context)
		splitDecision(event)
		assert(splitSubmit(event, context, event._selected[1], "Steal"))
		value.Players:RemoveParticipant(event._selected[2])
	end)
	local reveal = stateMessage(round.Sent, "Revealed")
	assert(reveal and reveal.Outcome == "Forfeit" and #reveal.EliminatedUserIds == 0, "Forfeit outcome wrong")
	assert(reveal.AbsentUserIds[1] == round.Event._cards[2].UserId, "Cached absent id lost")
	assert(round.EndingPlayers[round.Event._selected[1]].State == Config.PlayerState.Alive, "Survivor was eliminated")
end

function scenarios.SplitOrStealDisconnectHonoursNothing()
	local round = splitRound(splitObserver, function(value, event, context)
		splitDecision(event)
		assert(splitSubmit(event, context, event._selected[1], "Split"))
		assert(splitSubmit(event, context, event._selected[2], "Steal"))
		value.Players:RemoveParticipant(event._selected[2])
	end)
	local reveal = stateMessage(round.Sent, "Revealed")
	assert(reveal and reveal.Outcome == "Forfeit" and reveal.Choices == nil, "Absent locked choice leaked")
	assert(round.EndingPlayers[round.Event._selected[1]].State == Config.PlayerState.Alive, "Splitter did not survive")
end

function scenarios.SplitOrStealDisconnectDuringSuspense()
	local round = splitRound(splitObserver, function(value, event, context)
		splitDecision(event)
		assert(splitSubmit(event, context, event._selected[1], "Split"))
		assert(splitSubmit(event, context, event._selected[2], "Steal"))
		awaitCondition(function()
			return event._phase == "Suspense"
		end)
		value.Players:RemoveParticipant(event._selected[2])
	end)
	local reveal = stateMessage(round.Sent, "Revealed")
	assert(reveal and reveal.Outcome == "Forfeit" and #reveal.EliminatedUserIds == 0, "Suspense forfeit not applied")
end

function scenarios.SplitOrStealBothDisconnect()
	local round = splitRound(splitObserver, function(value, event)
		splitDecision(event)
		for _, id in event._selected do
			value.Players:RemoveParticipant(id)
		end
	end)
	local reveal = stateMessage(round.Sent, "Revealed")
	assert(reveal and reveal.Outcome == "NoContest" and #reveal.AbsentUserIds == 2, "Double disconnect was not clean")
	assert(#reveal.EliminatedUserIds == 0, "NoContest applied eliminations")
end

function scenarios.SplitOrStealSimulatedPairIdentity()
	local split = resolvedRound("Split", "Steal")
	local first = stateMessage(split.Sent, "Started")
	local reveal = stateMessage(split.Sent, "Revealed")
	assert(
		first and first.Participants[1].UserId < 0 and first.Participants[1].UserId ~= first.Participants[2].UserId,
		"Started ids overlap"
	)
	assert(
		reveal
			and #reveal.Choices == 2
			and typeof(reveal.Choices[1].UserId) == "number"
			and reveal.Choices[1].UserId ~= reveal.Choices[2].UserId
			and choiceFor(reveal, split.Event._cards[1].UserId) == "Split"
			and choiceFor(reveal, split.Event._cards[2].UserId) == "Steal",
		"Choice records overlap"
	)
	assert(
		#reveal.EliminatedUserIds == 1 and reveal.EliminatedUserIds[1] == split.Event._cards[1].UserId,
		"Synthetic splitter id wrong"
	)
	local mutual = resolvedRound("Steal", "Steal")
	local mutualReveal = stateMessage(mutual.Sent, "Revealed")
	assert(
		mutualReveal
			and #mutualReveal.EliminatedUserIds == 2
			and mutualReveal.EliminatedUserIds[1] ~= mutualReveal.EliminatedUserIds[2],
		"Mutual synthetic ids overlap"
	)
	local absent = splitRound(splitObserver, function(value, event)
		splitDecision(event)
		for _, id in event._selected do
			value.Players:RemoveParticipant(id)
		end
	end)
	local absentReveal = stateMessage(absent.Sent, "Revealed")
	assert(
		absentReveal
			and #absentReveal.AbsentUserIds == 2
			and absentReveal.AbsentUserIds[1] ~= absentReveal.AbsentUserIds[2],
		"Cached absent ids overlap"
	)
end

function scenarios.SplitOrStealRevealOrdering()
	local observedSent: { SentState }? = nil
	local round = splitRound(function(value)
		splitObserver(value)
		local original = value.Players.Eliminate
		rawset(value.Players :: any, "Eliminate", function(self: PlayerStateService.Service, id: string, reason: string)
			assert(observedSent and stateMessage(observedSent, "Revealed"), "Elimination preceded reveal")
			return original(self, id, reason)
		end)
	end, function(_, event, context, sent)
		observedSent = sent
		splitDecision(event)
		assert(splitSubmit(event, context, event._selected[1], "Steal"))
		assert(splitSubmit(event, context, event._selected[2], "Steal"))
	end)
	assert(stateMessage(round.Sent, "Revealed"), "Reveal missing")
end

function scenarios.SplitOrStealDuplicate()
	local round = splitRound(splitObserver, function(_, event, context)
		splitDecision(event)
		local id = event._selected[1]
		assert(splitSubmit(event, context, id, "Split"), "First choice rejected")
		assert(not splitSubmit(event, context, id, "Steal"), "Duplicate choice accepted")
		assert(event._choices[id] == "Split", "Duplicate changed locked choice")
		assert(splitSubmit(event, context, event._selected[2], "Split"))
	end)
	assert(stateMessage(round.Sent, "Revealed"), "Duplicate scenario did not resolve")
end

function scenarios.SplitOrStealIneligible()
	local round = splitRound(splitObserver, function(value, event, context)
		splitDecision(event)
		local nonselected: string? = nil
		for _, id in context.GetAliveIds() do
			if id ~= event._selected[1] and id ~= event._selected[2] then
				nonselected = id
				break
			end
		end
		assert(nonselected and not splitSubmit(event, context, nonselected, "Steal"), "Nonselected choice accepted")
		assert(not splitSubmit(event, context, value.RealId, "Steal"), "Eliminated choice accepted")
		value.Players:AddSimulatedParticipant("test:late")
		assert(not splitSubmit(event, context, "test:late", "Steal"), "Lobby choice accepted")
		assert(next(event._choices) == nil, "Ineligible input changed choices")
		assert(splitSubmit(event, context, event._selected[1], "Split"))
		assert(splitSubmit(event, context, event._selected[2], "Split"))
	end)
	assert(stateMessage(round.Sent, "Revealed"), "Ineligible scenario did not resolve")
end

function scenarios.SplitOrStealWindowGuards()
	local round = splitRound(splitObserver, function(_, event, context)
		local id = event._selected[1]
		assert(not splitSubmit(event, context, id, "Steal"), "Announce input accepted")
		splitDecision(event)
		assert(splitSubmit(event, context, id, "Split"))
		assert(splitSubmit(event, context, event._selected[2], "Split"))
		awaitCondition(function()
			return event._phase == "Suspense"
		end)
		assert(not splitSubmit(event, context, id, "Steal"), "Suspense input accepted")
		awaitCondition(function()
			return event._phase == "Reveal"
		end)
		assert(not splitSubmit(event, context, id, "Steal"), "Reveal input accepted")
	end)
	assert(stateMessage(round.Sent, "Revealed"), "Window scenario did not resolve")
end

function scenarios.SplitOrStealCancellation()
	local round = splitRound(splitObserver, function(value, event, context, sent)
		splitDecision(event)
		manager(value):Stop("Cancel decision")
		assert(not splitSubmit(event, context, event._selected[1], "Steal"), "Cancelled input accepted")
		awaitCondition(function()
			return stateMessage(sent, "Ended") ~= nil
		end)
	end)
	assert(round.Event._cleaned and net._scope == nil, "Cancellation leaked scope")
	assert(not stateMessage(round.Sent, "Revealed") and stateMessage(round.Sent, "Ended"), "Cancellation state wrong")
	for _, id in round.Event._selected do
		assert(round.EndingPlayers[id].EliminationReason == nil, "Cancellation eliminated a contestant")
	end
end

function scenarios.SplitOrStealCleanupIdempotent()
	local event = SplitOrSteal.Create()
	local broadcasts = 0
	local context = { Net = {
		Broadcast = function()
			broadcasts += 1
		end,
	} }
	event:Cleanup(context :: any)
	event:Cleanup(context :: any)
	assert(broadcasts == 1, "Cleanup broadcast more than once")
end

function scenarios.SplitOrStealTimeoutBudget()
	local function check(profile: {
		AnnounceSeconds: number,
		DecisionSeconds: number,
		SuspenseSeconds: number,
		RevealSeconds: number,
		TimeoutBufferSeconds: number,
		TimeoutSeconds: number,
	})
		local phases = profile.AnnounceSeconds
			+ profile.DecisionSeconds
			+ profile.SuspenseSeconds
			+ profile.RevealSeconds
		assert(profile.TimeoutSeconds == phases + profile.TimeoutBufferSeconds, "Timeout is not derived from phases")
		assert(profile.TimeoutSeconds > phases, "Timeout has no buffer")
	end
	check(Config.Events.SplitOrSteal)
	check(Config.Debug.SplitOrSteal)
end

function scenarios.SplitOrStealProfileIsolation()
	local registry = EventRegistry.new()
	assert(not registry:IsStudioHarness(), "Production registry entered test profile")
	local event: any = SplitOrSteal.Create()
	local cards = {
		["test:01"] = { UserId = -1, DisplayName = "test:01" },
		["test:02"] = { UserId = -2, DisplayName = "test:02" },
	}
	local context: EventTypes.EventContext = {
		MatchId = 1,
		Round = 1,
		Random = Random.new(Config.Debug.RandomSeed),
		TestProfile = registry:IsStudioHarness(),
		GetAliveIds = function()
			return { "test:01", "test:02" }
		end,
		GetInMatchIds = function()
			return {}
		end,
		GetCard = function(id)
			return cards[id]
		end,
		GetPlayer = function()
			return nil
		end,
		GetParticipantId = function()
			return nil
		end,
		HoldPresentation = function() end,
		Eliminate = function()
			return false
		end,
		IsCancelled = function()
			return false
		end,
		Wait = function()
			return true
		end,
		Log = function() end,
		Net = { SendTo = function() end, Broadcast = function() end, OnInput = function() end },
	}
	local now = workspace:GetServerTimeNow()
	event:Start(context)
	assert(
		math.abs((event._announceUntil - now) - Config.Events.SplitOrSteal.AnnounceSeconds)
			< Config.Match.ActivePollSeconds,
		"Production announce timing lost"
	)
	assert(
		event._decisionDeadline - event._announceUntil == Config.Events.SplitOrSteal.DecisionSeconds,
		"Debug decision timing leaked"
	)
	assert(SplitOrSteal.TimeoutSeconds == Config.Events.SplitOrSteal.TimeoutSeconds, "Production timeout changed")
	event:Cleanup(context)
end

function scenarios.SplitOrStealStartedAudience()
	local participant = splitRound(function(value)
		for index = 2, Config.Match.MinimumPlayers - 1 do
			assert(value.Players:Eliminate(string.format("test:%02d", index), "Harness selection"))
		end
	end, function(_, event, context)
		splitDecision(event)
		assert(splitSubmit(event, context, event._selected[1], "Split"))
		assert(splitSubmit(event, context, event._selected[2], "Split"))
	end)
	local count = 0
	for _, item in participant.Sent do
		if item.Payload.Kind == "Started" then
			count += 1
			assert(item.Payload.Role == "Participant", "Selected player received observer role")
		end
	end
	assert(count == 1, "Selected player did not receive exactly one Started")
	local observer = resolvedRound("Split", "Split")
	count = 0
	for _, item in observer.Sent do
		if item.Payload.Kind == "Started" then
			count += 1
			assert(item.Payload.Role == "Observer", "Spectator did not receive observer role")
		end
	end
	assert(count == 1, "Spectator did not receive exactly one Started")
end

function scenarios.SplitOrStealMutualGreedNoWinner()
	local value = fixture()
	local event: any = nil
	local actionError: string? = nil
	value.Registry:Register({
		Id = SplitOrSteal.Id,
		MinParticipants = SplitOrSteal.MinParticipants,
		TimeoutSeconds = Config.Debug.SplitOrSteal.TimeoutSeconds,
		Create = function(): EventTypes.Event
			event = SplitOrSteal.Create()
			local originalStart = event.Start
			rawset(event, "Start", function(self: any, context: EventTypes.EventContext)
				for index = 2, Config.Match.MinimumPlayers - 1 do
					assert(value.Players:Eliminate(string.format("test:%02d", index), "Harness finale"))
				end
				originalStart(self, context)
				task.spawn(function()
					local ok, err = xpcall(function()
						splitDecision(self)
						assert(splitSubmit(self, context, self._selected[1], "Steal"))
						assert(splitSubmit(self, context, self._selected[2], "Steal"))
					end, debug.traceback)
					if not ok then
						actionError = tostring(err)
					end
				end)
			end)
			return event
		end,
	})
	start(value)
	local snapshot = finished(value, "NoWinner")
	assert(actionError == nil, tostring(actionError))
	assert(event and snapshot.LastResult.WinnerId == nil, "Mutual Steal produced a winner")
end

function scenarios.SplitOrStealStaleInstance()
	local value = fixture()
	local oldInstanceId: string? = nil
	local roundsEnded = 0
	local actionsDone = 0
	local actionError: string? = nil
	value.Registry:Register({
		Id = SplitOrSteal.Id,
		MinParticipants = SplitOrSteal.MinParticipants,
		TimeoutSeconds = Config.Debug.SplitOrSteal.TimeoutSeconds,
		Create = function(): EventTypes.Event
			local event: any = SplitOrSteal.Create()
			local originalStart = event.Start
			rawset(event, "Start", function(self: any, context: EventTypes.EventContext)
				if oldInstanceId == nil then
					splitObserver(value)
				end
				originalStart(self, context)
				local scope = net._scope
				assert(scope, "Missing scope")
				local currentInstanceId = scope.InstanceId
				task.spawn(function()
					local ok, err = xpcall(function()
						splitDecision(self)
						if oldInstanceId then
							assert(currentInstanceId ~= oldInstanceId, "Round reused InstanceId")
							net:_receive(Players:GetPlayers()[1], inputFor(oldInstanceId))
							assert(next(self._choices) == nil, "Stale input changed current round")
							assert(splitSubmit(self, context, self._selected[1], "Split"))
							assert(splitSubmit(self, context, self._selected[2], "Split"))
						else
							oldInstanceId = currentInstanceId
							assert(splitSubmit(self, context, self._selected[1], "Steal"))
							assert(splitSubmit(self, context, self._selected[2], "Steal"))
						end
					end, debug.traceback)
					if not ok then
						actionError = tostring(err)
					end
					actionsDone += 1
				end)
			end)
			return event
		end,
	})
	start(value, function(snapshot)
		if snapshot.State == State.EventEnding then
			roundsEnded += 1
			if roundsEnded == 2 then
				manager(value):Stop("Stale instance verified")
			end
		end
	end)
	finished(value, "Aborted")
	assert(roundsEnded == 2 and actionsDone == 2 and actionError == nil, tostring(actionError))
end

local function assertRevealBeforeEnded(sent: { SentState }, minimumGap: number): any
	local reveal, revealAt, revealIndex = nil, nil, nil
	local endedAt, endedIndex = nil, nil
	for index, item in sent do
		if item.Payload.Kind == EventProtocol.Kind.Revealed then
			reveal, revealAt, revealIndex = item.Payload, item.At, index
		elseif item.Payload.Kind == EventProtocol.Kind.Ended then
			endedAt, endedIndex = item.At, index
		end
	end
	assert(reveal and revealAt and revealIndex and endedAt and endedIndex, "Missing Revealed or Ended")
	assert(revealIndex < endedIndex, "Ended preceded Revealed")
	assert(endedAt - revealAt >= minimumGap, "Ended truncated the reveal window")
	return reveal
end

local function finalTwoScenario(
	kind: string,
	act: (Fixture, any, EventTypes.EventContext) -> (),
	verify: (Fixture, any, { SentState }, Types.MatchResult) -> ()
)
	withCapturedState(function(sent)
		local value = fixture()
		local event: any = nil
		local actionDone = false
		local actionError: string? = nil
		value.Registry:Register({
			Id = SplitOrSteal.Id,
			MinParticipants = SplitOrSteal.MinParticipants,
			TimeoutSeconds = Config.Debug.SplitOrSteal.TimeoutSeconds,
			Create = function(): EventTypes.Event
				event = SplitOrSteal.Create()
				local originalStart = event.Start
				rawset(event, "Start", function(self: any, context: EventTypes.EventContext)
					for index = 2, Config.Match.MinimumPlayers - 1 do
						assert(value.Players:Eliminate(string.format("test:%02d", index), "Harness finale"))
					end
					originalStart(self, context)
					task.spawn(function()
						local ok, err = xpcall(function()
							act(value, self, context)
						end, debug.traceback)
						if not ok then
							actionError = tostring(err)
						end
						actionDone = true
					end)
				end)
				return event
			end,
		})
		start(value)
		local snapshot = finished(value, kind)
		awaitCondition(function()
			return actionDone
		end)
		assert(actionError == nil and event, tostring(actionError))
		verify(value, event, sent, snapshot.LastResult)
	end)
end

function scenarios.EventHoldNotRequested()
	local value = fixture()
	local eliminatedAt, cleanupAt = 0, 0
	local runReturned = false
	value.Registry:Register(definition(value, {
		Run = function(context)
			eliminateSimulated(value, context)
			eliminatedAt = workspace:GetServerTimeNow()
			context.Wait(Config.Debug.EventTimeoutSeconds)
			runReturned = true
		end,
		Cleanup = function()
			cleanupAt = workspace:GetServerTimeNow()
		end,
	}))
	start(value)
	finished(value, "Winner")
	assert(value.CleanupCount == 1 and not runReturned, "No-hold event did not exit early")
	assert(eliminatedAt > 0 and cleanupAt - eliminatedAt < 0.5, "No-hold early exit was delayed")
end

function scenarios.SplitOrStealFinalRevealHold()
	finalTwoScenario("Winner", function(value, event, context)
		splitDecision(event)
		for _, id in event._selected do
			assert(splitSubmit(event, context, id, if id == value.RealId then "Steal" else "Split"))
		end
	end, function(value, _, sent, result)
		local reveal = assertRevealBeforeEnded(sent, Config.Debug.SplitOrSteal.RevealSeconds)
		assert(reveal.Outcome == "Resolved" and #reveal.EliminatedUserIds == 1, "Final Split/Steal changed")
		assert(result.WinnerId == value.RealId, "Stealer did not win")
	end)
end

function scenarios.SplitOrStealFinalForfeitReveal()
	local absentUserId: number? = nil
	finalTwoScenario("Winner", function(value, event)
		splitDecision(event)
		local absentId = if event._selected[1] == value.RealId then event._selected[2] else event._selected[1]
		local card = value.Players:GetCard(absentId)
		assert(card, "Missing selected contestant card")
		absentUserId = card.UserId
		value.Players:RemoveParticipant(absentId)
	end, function(value, _, sent, result)
		local reveal = assertRevealBeforeEnded(sent, Config.Debug.SplitOrSteal.RevealSeconds)
		assert(reveal.Outcome == "Forfeit", "Final disconnect did not reveal Forfeit")
		assert(#reveal.EliminatedUserIds == 0, "Forfeit added an elimination")
		assert(#reveal.AbsentUserIds == 1 and reveal.AbsentUserIds[1] == absentUserId, "Absent card id lost")
		assert(result.WinnerId == value.RealId, "Survivor did not win")
	end)
end

function scenarios.SplitOrStealAnnounceDisconnectHold()
	local absentUserId: number? = nil
	finalTwoScenario("Winner", function(value, event, context)
		-- The harness stage delay keeps the event in Announce after the advertised
		-- announce deadline; removing here exercises a hold latched before Run.
		assert(context.Wait(Config.Debug.SplitOrSteal.AnnounceSeconds + Config.Match.ActivePollSeconds))
		assert(event._phase == "Announce", "Removal did not occur during Announce")
		local absentId: string = if event._selected[1] == value.RealId then event._selected[2] else event._selected[1]
		for index, id in event._selected do
			if id == absentId then
				absentUserId = event._cards[index].UserId
			end
		end
		assert(absentUserId, "Selection did not cache absent card")
		value.Players:RemoveParticipant(absentId)
		assert(value.Players:GetCard(absentId) == nil, "Absent card remained in player service")
	end, function(value, event, sent, result)
		local reveal = assertRevealBeforeEnded(sent, Config.Debug.SplitOrSteal.RevealSeconds)
		assert(reveal.Outcome == "Forfeit" and reveal.Choices == nil, "Announce loss did not reveal Forfeit")
		assert(#reveal.EliminatedUserIds == 0, "Announce forfeit added an elimination")
		assert(#reveal.AbsentUserIds == 1 and reveal.AbsentUserIds[1] == absentUserId, "Cached absent id lost")
		assert(result.Kind == "Winner" and result.WinnerId == value.RealId, "Survivor did not win")
		local endedCount = 0
		for _, item in sent do
			if item.Payload.Kind == EventProtocol.Kind.Ended then
				endedCount += 1
			end
		end
		assert(endedCount == 1 and event._cleaned and net._scope == nil, "Cleanup or scope release changed")
	end)
end

function scenarios.SplitOrStealFinalNoWinnerHold()
	finalTwoScenario("NoWinner", function(_, event, context)
		splitDecision(event)
		for _, id in event._selected do
			assert(splitSubmit(event, context, id, "Steal"))
		end
	end, function(_, _, sent, result)
		local reveal = assertRevealBeforeEnded(sent, Config.Debug.SplitOrSteal.RevealSeconds)
		assert(reveal.Outcome == "Resolved" and #reveal.EliminatedUserIds == 2, "Final mutual Steal changed")
		assert(result.Kind == "NoWinner" and result.WinnerId == nil, "Mutual Steal produced a winner")
	end)
end

function scenarios.EventHoldRespectsTimeout()
	local value = fixture()
	local timeout = Config.Debug.StageDelaySeconds * 2
	local startedAt, cleanupAt = 0, 0
	local runReturned = false
	local held = definition(value, {
		Start = function(context)
			startedAt = workspace:GetServerTimeNow()
			context.HoldPresentation(Config.Debug.EventTimeoutSeconds + timeout)
		end,
		Run = function(context)
			eliminateSimulated(value, context)
			context.Wait(Config.Debug.EventTimeoutSeconds)
			runReturned = true
		end,
		Cleanup = function()
			cleanupAt = workspace:GetServerTimeNow()
		end,
	})
	held.TimeoutSeconds = timeout
	value.Registry:Register(held)
	start(value)
	finished(value, "Winner")
	assert(value.CleanupCount == 1 and not runReturned, "Deadline did not pre-empt held worker")
	assert(
		startedAt > 0 and cleanupAt - startedAt <= timeout + Config.Match.ActivePollSeconds * 4,
		"Hold exceeded event deadline"
	)
end

function scenarios.EventHoldRespectsStop()
	withCapturedState(function(sent)
		local value = fixture()
		local stoppedAt, cleanupAt = 0, 0
		value.Registry:Register(definition(value, {
			Start = function(context)
				context.HoldPresentation(Config.Debug.EventTimeoutSeconds)
			end,
			Run = function(context)
				eliminateSimulated(value, context)
				context.Wait(Config.Match.ActivePollSeconds * 2)
				stoppedAt = workspace:GetServerTimeNow()
				manager(value):Stop("Hold stop test")
				context.Wait(Config.Debug.EventTimeoutSeconds)
			end,
			Cleanup = function(context)
				cleanupAt = workspace:GetServerTimeNow()
				local scope = net._scope
				assert(scope and scope.IsCancelled() and scope.IsActive(), "Stop changed cleanup scope order")
				context.Net.Broadcast({ Kind = EventProtocol.Kind.Ended })
			end,
		}))
		start(value)
		finished(value, "Winner")
		assert(value.CleanupCount == 1 and stoppedAt > 0, "Stop skipped held cleanup")
		assert(cleanupAt - stoppedAt < 0.5, "Presentation hold deferred Stop")
		assert(stateMessage(sent, EventProtocol.Kind.Ended), "Stop cleanup did not send Ended")
		assert(net._scope == nil, "Stop cleanup did not release scope")
	end)
end

function scenarios.ProductionRegistrationContract()
	local production = EventRegistry.new()
	production:Register(SplitOrSteal)
	assert(SplitOrSteal.Id == "SplitOrSteal" and SplitOrSteal.MinParticipants == 2, "Production identity changed")
	assert(SplitOrSteal.StudioOnly == nil, "Split or Steal became Studio-only")
	local profile = Config.Events.SplitOrSteal
	assert(SplitOrSteal.TimeoutSeconds == profile.TimeoutSeconds, "Production timeout changed")
	assert(
		profile.TimeoutSeconds
			== profile.AnnounceSeconds
				+ profile.DecisionSeconds
				+ profile.SuspenseSeconds
				+ profile.RevealSeconds
				+ profile.TimeoutBufferSeconds,
		"Production timeout lost its component sum"
	)
	assert(not pcall(production.Register, production, DebugEvent), "DebugEvent entered production registry")
	local eligible = production:GetEligible(nil, 2)
	assert(#eligible == 1 and eligible[1].Id == SplitOrSteal.Id, "Final-two event not eligible")
	assert(#production:GetEligible(nil, 1) == 0, "Event selected below minimum")
	assert(#production:GetEligible(SplitOrSteal.Id, 2) == 1, "Sole eligible event could not repeat")
	assert(SplitOrSteal.Create() ~= SplitOrSteal.Create(), "Factory reused an event instance")
end

type VoteResult = {
	Value: Fixture,
	Event: any,
	Context: EventTypes.EventContext,
	Sent: { SentState },
	EndingPlayers: { [string]: Types.ParticipantSnapshot },
}

local function voteRound(
	setup: ((Fixture) -> ())?,
	act: ((Fixture, any, EventTypes.EventContext, { SentState }) -> ())?
): VoteResult
	local result: VoteResult? = nil
	withCapturedState(function(sent)
		local value = fixture()
		local event: any = nil
		local context: EventTypes.EventContext? = nil
		local endingPlayers: { [string]: Types.ParticipantSnapshot }? = nil
		local actionDone = false
		local actionError: string? = nil
		value.Registry:Register({
			Id = VoteOff.Id,
			MinParticipants = VoteOff.MinParticipants,
			TimeoutSeconds = Config.Debug.VoteOff.TimeoutSeconds,
			Create = function(): EventTypes.Event
				event = VoteOff.Create()
				local originalStart = event.Start
				rawset(event, "Start", function(self: any, eventContext: EventTypes.EventContext)
					if setup then
						setup(value)
					end
					originalStart(self, eventContext)
					context = eventContext
					if act then
						task.spawn(function()
							local ok, err = xpcall(function()
								act(value, self, eventContext, sent)
							end, debug.traceback)
							if not ok then
								actionError = tostring(err)
							end
							actionDone = true
						end)
					else
						actionDone = true
					end
				end)
				return event
			end,
		})
		start(value, function(snapshot)
			if snapshot.State == State.EventEnding then
				endingPlayers = value.Players:GetSnapshot()
				manager(value):Stop("One Vote-Off round complete")
			end
		end)
		finished(value, "Aborted")
		awaitCondition(function()
			return actionDone
		end)
		assert(actionError == nil, tostring(actionError))
		assert(event and context and endingPlayers, "Vote-Off round was not observed")
		result = {
			Value = value,
			Event = event,
			Context = context,
			Sent = sent,
			EndingPlayers = endingPlayers,
		}
	end)
	releaseFixture()
	return result :: VoteResult
end

local function voteWindow(event: any)
	awaitCondition(function()
		return event._phase == "Vote"
	end)
end

local function runoffWindow(event: any)
	awaitCondition(function()
		return event._phase == "Runoff"
	end)
end

local function voteFor(event: any, context: EventTypes.EventContext, voter: string, target: string): boolean
	local card = context.GetCard(target)
	assert(card, "Target card missing")
	return event:_submit(context, voter, card.UserId)
end

local function voteCount(sent: { SentState }, kind: string): number
	local count = 0
	for _, item in sent do
		if item.Payload.Kind == kind then
			count += 1
		end
	end
	return count
end

local function voteTally(reveal: any, userId: number): number?
	for _, record in reveal.Tally do
		if record.UserId == userId then
			return record.Votes
		end
	end
	return nil
end

local function twoWayTie(event: any, context: EventTypes.EventContext)
	local ids = event._candidates
	assert(#ids >= 5, "Tie fixture needs five candidates")
	-- Four ballots create a 2:2 tie without any self-vote.
	assert(voteFor(event, context, ids[3], ids[1]))
	assert(voteFor(event, context, ids[4], ids[1]))
	assert(voteFor(event, context, ids[1], ids[2]))
	assert(voteFor(event, context, ids[5], ids[2]))
end

function scenarios.VoteOffCandidateSet()
	local participant = voteRound(nil, function(_, event, context)
		assert(#event._candidates == Config.Match.MinimumPlayers, "Candidate set omitted an alive voter")
		assert(
			table.concat(event._candidates, ",") == table.concat(context.GetAliveIds(), ","),
			"Candidate order changed"
		)
		for index, id in event._candidates do
			local card = context.GetCard(id)
			assert(card and event._cards[index].UserId == card.UserId, "Candidate card was not cached in order")
		end
	end)
	local started = stateMessage(participant.Sent, "Started")
	assert(started and started.Role == "Participant" and #started.Participants == 6, "Participant Started wrong")
	assert(voteCount(participant.Sent, "Started") == 1, "Participant received duplicate Started")
	local observer = voteRound(function(value)
		assert(value.Players:Eliminate(value.RealId, "Harness observer"))
		assert(value.Players:SetSpectating(value.RealId))
	end, nil)
	started = stateMessage(observer.Sent, "Started")
	assert(started and started.Role == "Observer" and #started.Participants == 5, "Observer Started wrong")
	assert(voteCount(observer.Sent, "Started") == 1, "Observer received duplicate Started")
	local belowEntry = voteRound(function(value)
		assert(value.Players:Eliminate("test:01", "Harness entry gate"))
		assert(value.Players:Eliminate("test:02", "Harness entry gate"))
	end, nil)
	assert(
		#belowEntry.Event._candidates == 0 and not stateMessage(belowEntry.Sent, "Started"),
		"Entry gate armed below five"
	)
end

function scenarios.VoteOffSelfVoteRejected()
	local round = voteRound(nil, function(_, event, context, sent)
		voteWindow(event)
		local ids = event._candidates
		assert(not voteFor(event, context, ids[1], ids[1]), "First-round self-vote accepted")
		assert(voteCount(sent, "Locked") == 0, "Self-vote broadcast a lock")
		twoWayTie(event, context)
		runoffWindow(event)
		local before = voteCount(sent, "Locked")
		assert(not voteFor(event, context, ids[1], ids[1]), "Runoff self-vote accepted")
		assert(voteCount(sent, "Locked") == before, "Runoff self-vote broadcast a lock")
	end)
	assert(stateMessage(round.Sent, "Runoff"), "Self-vote fixture missed runoff")
end

function scenarios.VoteOffValidVote()
	local round = voteRound(nil, function(_, event, context, sent)
		voteWindow(event)
		assert(voteFor(event, context, event._candidates[2], event._candidates[1]), "Valid ballot rejected")
		local locked = stateMessage(sent, "Locked")
		assert(locked and locked.LockedCount == 1, "Valid ballot did not broadcast count one")
	end)
	assert(stateMessage(round.Sent, "Revealed"), "Valid ballot did not resolve")
end

function scenarios.VoteOffFirstVoteFinal()
	local round = voteRound(nil, function(_, event, context, sent)
		voteWindow(event)
		local ids = event._candidates
		assert(voteFor(event, context, ids[2], ids[1]))
		assert(not voteFor(event, context, ids[2], ids[3]), "Duplicate ballot accepted")
		assert(event._ballots[ids[2]] == ids[1], "Duplicate replaced the first ballot")
		assert(voteCount(sent, "Locked") == 1, "Duplicate ballot broadcast another lock")
	end)
	local reveal = stateMessage(round.Sent, "Revealed")
	assert(reveal and voteTally(reveal, round.Event._cards[1].UserId) == 1, "First ballot did not stand")
end

function scenarios.VoteOffAbstention()
	local round = voteRound(nil, function(_, event, context)
		voteWindow(event)
		assert(voteFor(event, context, event._candidates[2], event._candidates[1]))
	end)
	local reveal = stateMessage(round.Sent, "Revealed")
	assert(reveal and voteTally(reveal, round.Event._cards[1].UserId) == 1, "Abstention assigned a default ballot")
	local total = 0
	for _, record in reveal.Tally do
		total += record.Votes
	end
	assert(total == 1, "Silent voters received ballots")
end

function scenarios.VoteOffZeroVotes()
	local round = voteRound(nil, nil)
	local reveal = stateMessage(round.Sent, "Revealed")
	assert(reveal and reveal.Outcome == "NoContest" and #reveal.EliminatedUserIds == 0, "Zero votes eliminated")
	assert(#reveal.Tally == 6 and voteCount(round.Sent, "Runoff") == 0, "Zero votes triggered runoff")
	for _, record in reveal.Tally do
		assert(record.Votes == 0, "Zero-vote tally contains a ballot")
	end
	assert(stateMessage(round.Sent, "Ended"), "Zero-vote event did not end")
end

function scenarios.VoteOffAllVotedEarlyResolve()
	local round = voteRound(nil, function(_, event, context)
		voteWindow(event)
		local ids = event._candidates
		for index = 2, #ids do
			assert(voteFor(event, context, ids[index], ids[1]))
		end
		assert(voteFor(event, context, ids[1], ids[2]))
	end)
	local suspense = stateMessage(round.Sent, "Suspense")
	assert(suspense and suspense.SuspenseUntil < round.Event._voteDeadline, "All-voted round waited out deadline")
end

function scenarios.VoteOffClearPlurality()
	local round = voteRound(nil, function(_, event, context)
		voteWindow(event)
		local ids = event._candidates
		for index = 3, 5 do
			assert(voteFor(event, context, ids[index], ids[1]))
		end
		assert(voteFor(event, context, ids[1], ids[2]))
	end)
	local reveal = stateMessage(round.Sent, "Revealed")
	local ids = round.Event._candidates
	assert(reveal and reveal.Outcome == "Resolved", "Plurality did not resolve")
	assert(voteTally(reveal, round.Event._cards[1].UserId) == 3, "Leading total wrong")
	assert(voteTally(reveal, round.Event._cards[2].UserId) == 1, "Second total wrong")
	assert(round.EndingPlayers[ids[1]].EliminationReason == VoteCopy.EliminationReasons.VotedOut, "Wrong reason")
end

function scenarios.VoteOffUnanimous()
	local round = voteRound(nil, function(_, event, context)
		voteWindow(event)
		local ids = event._candidates
		-- The target abstains because self-voting is forbidden; every cast ballot agrees.
		for index = 2, #ids do
			assert(voteFor(event, context, ids[index], ids[1]))
		end
	end)
	local reveal = stateMessage(round.Sent, "Revealed")
	assert(reveal and voteTally(reveal, round.Event._cards[1].UserId) == 5, "Unanimous ballots not counted")
	assert(#reveal.EliminatedUserIds == 1, "Unanimous result did not eliminate target")
end

function scenarios.VoteOffTwoWayTie()
	local round = voteRound(nil, function(_, event, context)
		voteWindow(event)
		twoWayTie(event, context)
	end)
	local runoff = stateMessage(round.Sent, "Runoff")
	assert(runoff and #runoff.Candidates == 2 and voteCount(round.Sent, "Runoff") == 1, "Two-way runoff wrong")
	assert(runoff.Candidates[1].UserId == round.Event._cards[1].UserId, "First tied identity wrong")
	assert(runoff.Candidates[2].UserId == round.Event._cards[2].UserId, "Second tied identity wrong")
end

function scenarios.VoteOffLargeTie()
	for _, tieSize in { 4, 5 } do
		local round = voteRound(function(value)
			assert(value.Players:Eliminate("test:05", "Harness five-candidate tie"))
		end, function(_, event, context)
			voteWindow(event)
			local ids = event._candidates
			assert(#ids == 5, "Large tie fixture has wrong size")
			for index = 1, tieSize do
				local targetIndex = if index == tieSize then 1 else index + 1
				assert(voteFor(event, context, ids[index], ids[targetIndex]))
			end
		end)
		local runoff = stateMessage(round.Sent, "Runoff")
		assert(runoff and #runoff.Candidates == tieSize, "Large tie was capped")
	end
end

function scenarios.VoteOffRunoffResolves()
	local round = voteRound(nil, function(_, event, context, sent)
		voteWindow(event)
		twoWayTie(event, context)
		runoffWindow(event)
		assert(next(event._ballots) == nil, "First-round ballots carried into runoff")
		assert(voteFor(event, context, event._candidates[3], event._candidates[1]))
		local runoff = stateMessage(sent, "Runoff")
		assert(runoff and runoff.VoteDeadline == event._runoffDeadline, "Runoff deadline wrong")
	end)
	local reveal = stateMessage(round.Sent, "Revealed")
	assert(reveal and reveal.Outcome == "Resolved" and #reveal.Tally == 2, "Runoff did not resolve")
	assert(voteTally(reveal, round.Event._cards[1].UserId) == 1, "Runoff tally carried first ballots")
	assert(
		round.EndingPlayers[round.Event._candidates[1]].EliminationReason == VoteCopy.EliminationReasons.VotedOut,
		"Runoff loser wrong"
	)
end

function scenarios.VoteOffRunoffRepeatTie()
	local round = voteRound(nil, function(_, event, context)
		voteWindow(event)
		twoWayTie(event, context)
		runoffWindow(event)
		local ids = event._candidates
		assert(voteFor(event, context, ids[3], ids[1]))
		assert(voteFor(event, context, ids[4], ids[2]))
	end)
	local reveal = stateMessage(round.Sent, "Revealed")
	assert(reveal and reveal.Outcome == "NoContest" and #reveal.EliminatedUserIds == 0, "Repeat tie eliminated")
	assert(voteCount(round.Sent, "Runoff") == 1 and stateMessage(round.Sent, "Ended"), "Second runoff or missing Ended")
end

function scenarios.VoteOffRunoffZeroVotes()
	local round = voteRound(nil, function(_, event, context)
		voteWindow(event)
		twoWayTie(event, context)
	end)
	local reveal = stateMessage(round.Sent, "Revealed")
	assert(reveal and reveal.Outcome == "NoContest" and #reveal.EliminatedUserIds == 0, "Empty runoff eliminated")
	assert(voteCount(round.Sent, "Runoff") == 1, "Empty runoff retried")
	for _, record in reveal.Tally do
		assert(record.Votes == 0, "First-round ballot carried into empty runoff")
	end
end

function scenarios.VoteOffTiedCandidateVotes()
	local round = voteRound(nil, function(_, event, context, sent)
		voteWindow(event)
		twoWayTie(event, context)
		runoffWindow(event)
		local ids = event._candidates
		local before = voteCount(sent, "Locked")
		assert(voteFor(event, context, ids[1], ids[2]), "Tied candidate could not vote for the other")
		assert(voteFor(event, context, ids[2], ids[1]), "Other tied candidate could not vote")
		assert(voteCount(sent, "Locked") == before + 2, "Runoff candidate votes did not lock")
	end)
	assert(stateMessage(round.Sent, "Revealed"), "Tied-candidate runoff did not reveal")
end

function scenarios.VoteOffRunoffAllVotedEarly()
	local round = voteRound(nil, function(_, event, context)
		voteWindow(event)
		twoWayTie(event, context)
		runoffWindow(event)
		local ids = event._candidates
		assert(voteFor(event, context, ids[1], ids[2]))
		for index = 2, #ids do
			assert(voteFor(event, context, ids[index], ids[1]))
		end
	end)
	local suspense = stateMessage(round.Sent, "Suspense")
	assert(suspense and suspense.SuspenseUntil < round.Event._runoffDeadline, "All-voted runoff waited out deadline")
end

function scenarios.VoteOffBelowMinimumAfterEntry()
	local round = voteRound(nil, function(value, event, context)
		voteWindow(event)
		local ids = event._candidates
		value.Players:RemoveParticipant(ids[5])
		value.Players:RemoveParticipant(ids[6])
		assert(#context.GetAliveIds() == 4, "Post-entry roster did not fall below five")
		assert(voteFor(event, context, ids[3], ids[2]), "Post-entry vote was rejected")
	end)
	local reveal = stateMessage(round.Sent, "Revealed")
	assert(reveal and reveal.Outcome == "Resolved", "Post-entry roster drop aborted Vote-Off")
	assert(
		#reveal.AbsentUserIds == 2 and reveal.EliminatedUserIds[1] == round.Event._cards[2].UserId,
		"Post-entry result wrong"
	)
end

function scenarios.VoteOffCandidateGoneBeforeVote()
	local round = voteRound(nil, function(value, event, context, sent)
		voteWindow(event)
		local ids = event._candidates
		local targetUserId = event._cards[2].UserId
		value.Players:RemoveParticipant(ids[2])
		assert(not event:_submit(context, ids[3], targetUserId), "Departed candidate accepted a new ballot")
		assert(voteCount(sent, "Locked") == 0, "Departed target produced a lock")
	end)
	local reveal = stateMessage(round.Sent, "Revealed")
	assert(
		reveal and reveal.Outcome == "NoContest" and reveal.AbsentUserIds[1] == round.Event._cards[2].UserId,
		"Pre-vote candidate departure wrong"
	)
end

function scenarios.VoteOffVoterDisconnectBeforeVote()
	local round = voteRound(nil, function(value, event, context)
		voteWindow(event)
		local ids = event._candidates
		value.Players:RemoveParticipant(ids[6])
		assert(voteFor(event, context, ids[3], ids[2]))
	end)
	local reveal = stateMessage(round.Sent, "Revealed")
	assert(reveal and reveal.Outcome == "Resolved", "Pre-vote departure aborted the event")
	assert(reveal.AbsentUserIds[1] == round.Event._cards[6].UserId, "Pre-vote absent identity lost")
	assert(voteTally(reveal, round.Event._cards[2].UserId) == 1, "Departure created a ballot")
end

function scenarios.VoteOffVoterDisconnectAfterVote()
	local round = voteRound(nil, function(value, event, context)
		voteWindow(event)
		local ids = event._candidates
		assert(voteFor(event, context, ids[3], ids[2]))
		assert(voteFor(event, context, ids[4], ids[5]))
		value.Players:RemoveParticipant(ids[3])
	end)
	local reveal = stateMessage(round.Sent, "Revealed")
	assert(reveal and voteTally(reveal, round.Event._cards[2].UserId) == 0, "Departed ballot was counted")
	assert(voteTally(reveal, round.Event._cards[5].UserId) == 1, "Remaining ballot was lost")
	assert(
		round.EndingPlayers[round.Event._candidates[5]].EliminationReason == VoteCopy.EliminationReasons.VotedOut,
		"Recomputed loser wrong"
	)
end

function scenarios.VoteOffCandidateDisconnect()
	local round = voteRound(nil, function(value, event, context)
		voteWindow(event)
		local ids = event._candidates
		assert(voteFor(event, context, ids[3], ids[2]))
		value.Players:RemoveParticipant(ids[2])
	end)
	local reveal = stateMessage(round.Sent, "Revealed")
	assert(reveal and reveal.Outcome == "NoContest", "Departed target retained votes")
	assert(reveal.AbsentUserIds[1] == round.Event._cards[2].UserId, "Departed target identity lost")
	assert(
		voteTally(reveal, round.Event._cards[2].UserId) == nil and #reveal.EliminatedUserIds == 0,
		"Departed target eliminated"
	)
end

function scenarios.VoteOffLeadingCandidateDisconnect()
	local round = voteRound(nil, function(value, event, context)
		voteWindow(event)
		local ids = event._candidates
		assert(voteFor(event, context, ids[3], ids[2]))
		assert(voteFor(event, context, ids[4], ids[2]))
		assert(voteFor(event, context, ids[6], ids[5]))
		value.Players:RemoveParticipant(ids[2])
	end)
	local reveal = stateMessage(round.Sent, "Revealed")
	assert(reveal and reveal.Outcome == "Resolved", "Leading departure aborted tally")
	assert(reveal.EliminatedUserIds[1] == round.Event._cards[5].UserId, "Leading departure did not recompute")
end

function scenarios.VoteOffTiedCandidateDisconnect()
	local round = voteRound(nil, function(value, event, context)
		voteWindow(event)
		local ids = event._candidates
		twoWayTie(event, context)
		value.Players:RemoveParticipant(ids[2])
	end)
	local reveal = stateMessage(round.Sent, "Revealed")
	assert(reveal and reveal.EliminatedUserIds[1] == round.Event._cards[1].UserId, "Tie departure not recomputed")
	assert(voteCount(round.Sent, "Runoff") == 0, "Departed tied candidate entered runoff")
end

function scenarios.VoteOffDisconnectDuringRunoff()
	local round = voteRound(nil, function(value, event, context)
		voteWindow(event)
		twoWayTie(event, context)
		runoffWindow(event)
		local ids = event._candidates
		assert(voteFor(event, context, ids[3], ids[1]))
		assert(voteFor(event, context, ids[4], ids[2]))
		value.Players:RemoveParticipant(ids[3])
	end)
	local reveal = stateMessage(round.Sent, "Revealed")
	assert(
		reveal and reveal.Outcome == "Resolved" and reveal.EliminatedUserIds[1] == round.Event._cards[2].UserId,
		"Runoff departure not discarded"
	)
	assert(voteTally(reveal, round.Event._cards[1].UserId) == 0, "Departed runoff ballot counted")
end

function scenarios.VoteOffDisconnectDuringSuspense()
	local round = voteRound(nil, function(value, event, context)
		voteWindow(event)
		local ids = event._candidates
		assert(voteFor(event, context, ids[3], ids[2]))
		awaitCondition(function()
			return event._phase == "Suspense"
		end)
		value.Players:RemoveParticipant(ids[2])
	end)
	local reveal = stateMessage(round.Sent, "Revealed")
	assert(
		reveal and reveal.Outcome == "NoContest" and #reveal.EliminatedUserIds == 0,
		"Suspense departure not applied"
	)
	assert(reveal.AbsentUserIds[1] == round.Event._cards[2].UserId, "Suspense absent identity lost")
end

function scenarios.VoteOffRevealOrdering()
	local observedSent: { SentState }? = nil
	local round = voteRound(function(value)
		local original = value.Players.Eliminate
		rawset(value.Players :: any, "Eliminate", function(self: PlayerStateService.Service, id: string, reason: string)
			assert(observedSent and stateMessage(observedSent, "Revealed"), "Elimination preceded Vote-Off reveal")
			return original(self, id, reason)
		end)
	end, function(_, event, context, sent)
		observedSent = sent
		voteWindow(event)
		assert(voteFor(event, context, event._candidates[3], event._candidates[2]))
	end)
	assert(stateMessage(round.Sent, "Revealed"), "Vote-Off reveal missing")
end

function scenarios.VoteOffCancellation()
	local round = voteRound(nil, function(value, event, context, sent)
		voteWindow(event)
		local targetUserId = event._cards[2].UserId
		manager(value):Stop("Cancel Vote-Off")
		assert(not event:_submit(context, event._candidates[3], targetUserId), "Cancelled vote accepted")
		awaitCondition(function()
			return stateMessage(sent, "Ended") ~= nil
		end)
	end)
	assert(round.Event._cleaned and net._scope == nil, "Cancellation leaked scope")
	assert(
		voteCount(round.Sent, "Ended") == 1 and not stateMessage(round.Sent, "Revealed"),
		"Cancellation traffic wrong"
	)
	for _, record in round.EndingPlayers do
		assert(record.EliminationReason == nil, "Cancellation eliminated contestant")
	end
end

function scenarios.VoteOffCleanupIdempotent()
	local event = VoteOff.Create()
	local broadcasts = 0
	local context = { Net = {
		Broadcast = function()
			broadcasts += 1
		end,
	} }
	event:Cleanup(context :: any)
	event:Cleanup(context :: any)
	assert(broadcasts == 1, "Vote-Off Cleanup broadcast twice")
end

function scenarios.VoteOffTimeoutBudget()
	local function check(profile: {
		AnnounceSeconds: number,
		VoteSeconds: number,
		RunoffSeconds: number,
		SuspenseSeconds: number,
		RevealSeconds: number,
		TimeoutBufferSeconds: number,
		TimeoutSeconds: number,
	})
		local phases = profile.AnnounceSeconds
			+ profile.VoteSeconds
			+ profile.RunoffSeconds
			+ profile.SuspenseSeconds
			+ profile.RevealSeconds
		assert(profile.TimeoutSeconds == phases + profile.TimeoutBufferSeconds, "Vote-Off timeout is not derived")
		assert(profile.TimeoutSeconds > phases, "Vote-Off timeout has no buffer")
	end
	check(Config.Events.VoteOff)
	check(Config.Debug.VoteOff)
end

function scenarios.VoteOffProfileIsolation()
	local registry = EventRegistry.new()
	assert(not registry:IsStudioHarness(), "Production registry entered test profile")
	local event: any = VoteOff.Create()
	local ids = { "test:01", "test:02", "test:03", "test:04", "test:05" }
	local cards: { [string]: EventProtocol.ParticipantCard } = {}
	for index, id in ids do
		cards[id] = { UserId = -index, DisplayName = id }
	end
	local context: EventTypes.EventContext = {
		MatchId = 1,
		Round = 1,
		Random = Random.new(Config.Debug.RandomSeed),
		TestProfile = registry:IsStudioHarness(),
		GetAliveIds = function()
			return table.clone(ids)
		end,
		GetInMatchIds = function()
			return {}
		end,
		GetCard = function(id)
			return cards[id]
		end,
		GetPlayer = function()
			return nil
		end,
		GetParticipantId = function()
			return nil
		end,
		HoldPresentation = function()
			error("Vote-Off requested a presentation hold")
		end,
		Eliminate = function()
			return false
		end,
		IsCancelled = function()
			return false
		end,
		Wait = function()
			return true
		end,
		Log = function() end,
		Net = { SendTo = function() end, Broadcast = function() end, OnInput = function() end },
	}
	local now = workspace:GetServerTimeNow()
	event:Start(context)
	assert(
		math.abs((event._announceUntil - now) - Config.Events.VoteOff.AnnounceSeconds) < Config.Match.ActivePollSeconds,
		"Production announce timing lost"
	)
	assert(event._voteDeadline - event._announceUntil == Config.Events.VoteOff.VoteSeconds, "Debug vote timing leaked")
	assert(VoteOff.TimeoutSeconds == Config.Events.VoteOff.TimeoutSeconds, "Production timeout changed")
	event:Cleanup(context)
end

function scenarios.VoteOffNoHold()
	local round = voteRound(nil, function(value)
		local token = manager(value)._active
		assert(token and token.HoldSeconds == 0, "Vote-Off declared presentation hold")
	end)
	assert(stateMessage(round.Sent, "Revealed"), "No-hold round did not resolve")
end

function scenarios.VoteOffBallotPrivacy()
	local round = voteRound(nil, function(_, event, context)
		voteWindow(event)
		assert(voteFor(event, context, event._candidates[3], event._candidates[2]))
	end)
	local sawLock = false
	for _, item in round.Sent do
		local payload = item.Payload
		if payload.Kind == "Revealed" then
			break
		end
		assert(
			payload.TargetUserId == nil and payload.Tally == nil and payload.Choices == nil,
			"Pre-reveal ballot leaked"
		)
		if payload.Kind == "Locked" then
			sawLock = true
			for key in payload do
				assert(
					key == "Kind"
						or key == "EventId"
						or key == "InstanceId"
						or key == "MatchId"
						or key == "Round"
						or key == "LockedCount",
					"Locked carried private data"
				)
			end
		end
	end
	assert(sawLock, "Privacy scenario did not receive a lock")
end

function scenarios.VoteOffAggregateTallyOnly()
	local round = voteRound(nil, function(_, event, context)
		voteWindow(event)
		assert(voteFor(event, context, event._candidates[3], event._candidates[2]))
	end)
	local reveal = stateMessage(round.Sent, "Revealed")
	assert(reveal and #reveal.Tally == 6 and reveal.Choices == nil, "Aggregate tally missing or ballot-like")
	for index, record in reveal.Tally do
		assert(record.UserId == round.Event._cards[index].UserId, "Tally order changed")
		local fields = 0
		for key in record do
			assert(key == "UserId" or key == "Votes", "Tally record leaked a ballot field")
			fields += 1
		end
		assert(fields == 2 and typeof(record.Votes) == "number", "Tally record shape changed")
	end
	assert(
		reveal.TargetUserId == nil and reveal.VoterId == nil and reveal.Ballots == nil,
		"Reveal leaked voter mapping"
	)
end

function scenarios.VoteOffTargetForgery()
	local round = voteRound(nil, function(value, event, context, sent)
		voteWindow(event)
		local ids = event._candidates
		assert(not event:_submit(context, ids[3], 123456789), "Fabricated target accepted")
		local late = value.Players:AddSimulatedParticipant("test:late")
		local lateCard = value.Players:GetCard(late)
		assert(lateCard and not event:_submit(context, ids[3], lateCard.UserId), "Non-candidate target accepted")
		assert(voteCount(sent, "Locked") == 0, "Forged target changed progress")
		twoWayTie(event, context)
		runoffWindow(event)
		assert(not voteFor(event, context, ids[4], ids[3]), "Non-runoff candidate accepted")
	end)
	assert(stateMessage(round.Sent, "Runoff"), "Forgery fixture missed runoff")
end

function scenarios.VoteOffStaleTarget()
	local round = voteRound(nil, function(_, event, context)
		voteWindow(event)
		local ids = event._candidates
		assert(voteFor(event, context, ids[6], ids[3]), "First-round target rejected")
		twoWayTie(event, context)
		runoffWindow(event)
		assert(not voteFor(event, context, ids[6], ids[3]), "Previous-round target accepted in runoff")
	end)
	assert(stateMessage(round.Sent, "Runoff"), "Stale-target fixture missed runoff")
end

function scenarios.VoteOffIneligibleTarget()
	local round = voteRound(nil, function(value, event, context)
		voteWindow(event)
		local ids = event._candidates
		assert(value.Players:Eliminate(ids[2], "Harness ineligible target"))
		assert(not voteFor(event, context, ids[4], ids[2]), "Eliminated target accepted")
		assert(value.Players:SetSpectating(ids[2]))
		assert(not voteFor(event, context, ids[4], ids[2]), "Spectating target accepted")
	end)
	assert(stateMessage(round.Sent, "Revealed"), "Ineligible-target round did not finish")
end

function scenarios.VoteOffMalformedTarget()
	local id = "harness:malformed"
	for _, target in { "test:01", 1.25, math.huge, -math.huge, 0 / 0, Players:GetPlayers()[1] } :: { unknown } do
		assert(
			EventProtocol.ValidateInput({ InstanceId = id, Action = "Vote", TargetUserId = target }) == nil,
			"Malformed vote target accepted"
		)
	end
	assert(EventProtocol.ValidateInput({ InstanceId = id, Action = "Vote" }) == nil, "Missing vote target accepted")
end

function scenarios.VoteOffUnknownExtras()
	local round = voteRound(nil, function(value, event, context, sent)
		voteWindow(event)
		local player = Players:GetPlayers()[1]
		local card = context.GetCard(event._candidates[2])
		assert(card and net._scope, "Vote scope missing")
		local raw = {
			InstanceId = net._scope.InstanceId,
			Action = "Vote",
			TargetUserId = card.UserId,
			Target = event._candidates[3],
			Outcome = "Resolved",
			Timer = 999,
			Evil = player,
		}
		local sanitized = EventProtocol.ValidateInput(raw)
		assert(sanitized and sanitized ~= raw and sanitized.Action == "Vote", "Vote was not sanitized")
		local fields = 0
		for key in sanitized do
			assert(key == "InstanceId" or key == "Action" or key == "TargetUserId", "Extra vote field survived")
			fields += 1
		end
		assert(fields == 3 and sanitized.TargetUserId == card.UserId, "Known vote field lost")
		net:_receive(player, raw)
		assert(event._ballots[value.RealId] == event._candidates[2], "Extra changed the authenticated ballot")
		assert(voteCount(sent, "Locked") == 1, "Valid vote with extras was not accepted once")
	end)
	assert(stateMessage(round.Sent, "Revealed"), "Extras scenario did not resolve")
end

function scenarios.VoteOffStaleInstance()
	local round = voteRound(nil, function(value, event, context, sent)
		voteWindow(event)
		local card = context.GetCard(event._candidates[2])
		assert(card, "Target card missing")
		net:_receive(
			Players:GetPlayers()[1],
			{ InstanceId = "previous:round", Action = "Vote", TargetUserId = card.UserId }
		)
		assert(event._ballots[value.RealId] == nil and voteCount(sent, "Locked") == 0, "Stale instance voted")
	end)
	assert(stateMessage(round.Sent, "Revealed"), "Stale-instance round did not finish")
end

function scenarios.VoteOffWrongScope()
	withNetScope(function(_, player, scope)
		local dispatched = 0
		scope.Handler = function()
			dispatched += 1
		end
		local vote = { InstanceId = "wrong:scope", Action = "Vote", TargetUserId = -1 }
		net:_receive(player, vote)
		assert(dispatched == 0, "Wrong scope dispatched Vote")
		net:ReleaseScope(scope.InstanceId)
		vote.InstanceId = scope.InstanceId
		net:_receive(player, vote)
		assert(dispatched == 0, "Released scope dispatched Vote")
	end)
end

function scenarios.VoteOffObserverSubmission()
	local round = voteRound(function(value)
		assert(value.Players:Eliminate(value.RealId, "Harness observer"))
		assert(value.Players:SetSpectating(value.RealId))
	end, function(value, event, context, sent)
		voteWindow(event)
		local target = context.GetCard(event._candidates[1])
		assert(target and net._scope, "Observer test target missing")
		net:_receive(
			Players:GetPlayers()[1],
			{ InstanceId = net._scope.InstanceId, Action = "Vote", TargetUserId = target.UserId }
		)
		assert(not event:_submit(context, value.RealId, target.UserId), "Spectator voted directly")
		local lobby = value.Players:AddSimulatedParticipant("test:late")
		assert(not event:_submit(context, lobby, target.UserId), "Lobby participant voted")
		assert(next(event._ballots) == nil and voteCount(sent, "Locked") == 0, "Observer changed ballots")
	end)
	local started = stateMessage(round.Sent, "Started")
	assert(started and started.Role == "Observer", "Observer role lost")
end

function scenarios.VoteOffWindowGuards()
	local round = voteRound(nil, function(_, event, context)
		local ids = event._candidates
		assert(not voteFor(event, context, ids[3], ids[2]), "Announce vote accepted")
		voteWindow(event)
		event._voteDeadline = workspace:GetServerTimeNow()
		assert(not voteFor(event, context, ids[3], ids[2]), "Expired vote accepted")
		awaitCondition(function()
			return event._phase == "Suspense"
		end)
		assert(not voteFor(event, context, ids[3], ids[2]), "Suspense vote accepted")
		awaitCondition(function()
			return event._phase == "Reveal"
		end)
		assert(not voteFor(event, context, ids[3], ids[2]), "Reveal vote accepted")
	end)
	assert(stateMessage(round.Sent, "Revealed"), "Window guard round did not reveal")
end

function scenarios.VoteOffRateLimit()
	local round = voteRound(nil, function(value, event, context, sent)
		voteWindow(event)
		local player = Players:GetPlayers()[1]
		local card = context.GetCard(event._candidates[2])
		assert(card and net._scope, "Rate-limit scope missing")
		for _ = 1, Config.Net.InputBurst * 3 do
			net:_receive(player, { InstanceId = "stale:rate", Action = "Vote", TargetUserId = card.UserId })
		end
		local valid = { InstanceId = net._scope.InstanceId, Action = "Vote", TargetUserId = card.UserId }
		net:_receive(player, valid)
		assert(event._ballots[value.RealId] == nil, "Rate-limited ballot was accepted")
		task.wait(1 / Config.Net.MaxInputsPerSecond + Config.Match.ActivePollSeconds)
		net:_receive(player, valid)
		assert(event._ballots[value.RealId] == event._candidates[2], "Refilled bucket rejected valid Vote")
		assert(
			voteCount(sent, "Locked") == 1 and net._inputConnection and net._inputConnection.Connected,
			"Rate-limit recovery failed"
		)
	end)
	assert(stateMessage(round.Sent, "Revealed"), "Rate-limit round did not resolve")
end

function scenarios.EventCrossActionIsolation()
	local vote = voteRound(nil, function(value, event, context, sent)
		voteWindow(event)
		assert(net._scope, "Vote scope missing")
		net._scope.Handler(value.RealId, { InstanceId = net._scope.InstanceId, Action = "Choose", Choice = "Split" })
		assert(next(event._ballots) == nil and voteCount(sent, "Locked") == 0, "Choose reached Vote-Off ballots")
		assert(voteFor(event, context, event._candidates[3], event._candidates[2]))
	end)
	assert(stateMessage(vote.Sent, "Revealed"), "Cross-action Vote-Off round did not finish")
	local split = splitRound(splitObserver, function(_, event, context, sent)
		splitDecision(event)
		assert(net._scope, "Split scope missing")
		net._scope.Handler(
			event._selected[1],
			{ InstanceId = net._scope.InstanceId, Action = "Vote", TargetUserId = -1 }
		)
		assert(next(event._choices) == nil and voteCount(sent, "Locked") == 0, "Vote reached Split choices")
		assert(splitSubmit(event, context, event._selected[1], "Split"))
		assert(splitSubmit(event, context, event._selected[2], "Split"))
	end)
	assert(stateMessage(split.Sent, "Revealed"), "Cross-action Split round did not finish")
end

local function productionRegistry(): EventRegistry.Registry
	local registry = EventRegistry.new()
	registry:Register(SplitOrSteal)
	registry:Register(VoteOff)
	return registry
end

local function assertEventIds(eligible: { EventTypes.Definition }, expected: { string })
	assert(#eligible == #expected, "Unexpected eligible event count")
	for index, id in expected do
		assert(eligible[index].Id == id, "Unexpected eligible event or Id order")
	end
end

function scenarios.TwoEventAlternation()
	local registry = productionRegistry()
	for _, count in { 5, 6 } do
		assertEventIds(registry:GetEligible(nil, count), { "SplitOrSteal", "VoteOff" })
		assertEventIds(registry:GetEligible("SplitOrSteal", count), { "VoteOff" })
		assertEventIds(registry:GetEligible("VoteOff", count), { "SplitOrSteal" })
	end
	local random = Random.new(Config.Debug.RandomSeed)
	local previous: string? = nil
	local seen: { [string]: boolean } = {}
	for _ = 1, 20 do
		local selected = registry:Select(previous, 6, random)
		assert(selected, "Two-event selection returned nil")
		assert(selected.Id == "SplitOrSteal" or selected.Id == "VoteOff", "Unexpected production event")
		assert(selected.Id ~= previous, "Two-event selection repeated its predecessor")
		seen[selected.Id] = true
		previous = selected.Id
	end
	assert(seen.SplitOrSteal and seen.VoteOff, "Selection did not alternate through both events")

	local value = fixture()
	value.Registry:Register(SplitOrSteal)
	value.Registry:Register(VoteOff)
	local sequence: { string } = {}
	local aliveSnapshots: { { string } } = {}
	start(value, function(snapshot)
		if snapshot.State == State.EventStarting then
			assert(snapshot.EventId, "EventStarting has no EventId")
			local alive = value.Players:GetAliveIds()
			table.insert(sequence, snapshot.EventId)
			table.insert(aliveSnapshots, table.clone(alive))
			assert(#alive == 6, "No-input alternation unexpectedly lost a contestant")
			if #sequence == 4 then
				manager(value):Stop("Alternation proven")
			end
		end
	end)
	awaitCondition(function()
		return not manager(value):GetDebugSnapshot().LoopActive
	end)
	assert(#sequence == 4, "Expected exactly four EventStarting transitions")
	table.clear(seen)
	for index, id in sequence do
		assert(id == "SplitOrSteal" or id == "VoteOff", "Unexpected round event")
		assert(#aliveSnapshots[index] == 6, "Alternation changed the alive count")
		if index > 1 then
			assert(id ~= sequence[index - 1], "Consecutive rounds did not strictly alternate")
		end
		seen[id] = true
	end
	assert(seen.SplitOrSteal and seen.VoteOff, "Rounds did not alternate through both events")
end

function scenarios.EligibilityDivergenceByAliveCount()
	local registry = productionRegistry()
	for _, count in { 4, 3, 2 } do
		assertEventIds(registry:GetEligible(nil, count), { "SplitOrSteal" })
	end
	assertEventIds(registry:GetEligible(nil, 1), {})
	assertEventIds(registry:GetEligible("VoteOff", 4), { "SplitOrSteal" })
	assertEventIds(registry:GetEligible(nil, 5), { "SplitOrSteal", "VoteOff" })

	local random = Random.new(Config.Debug.RandomSeed)
	for _, count in { 2, 3, 4 } do
		for _ = 1, 50 do
			local selected = registry:Select(nil, count, random)
			assert(selected and selected.Id == "SplitOrSteal", "Selection below five was not SplitOrSteal")
			local repeated = registry:Select("SplitOrSteal", count, random)
			assert(repeated and repeated.Id == "SplitOrSteal", "Fallback below five was not SplitOrSteal")
		end
	end
end

function scenarios.SoleEligibleFallbackWithTwoRegistered()
	local registry = productionRegistry()
	for _, count in { 4, 3, 2 } do
		assertEventIds(registry:GetEligible("SplitOrSteal", count), { "SplitOrSteal" })
	end
	local random = Random.new(Config.Debug.RandomSeed)
	for _ = 1, 20 do
		local selected = registry:Select("SplitOrSteal", 4, random)
		assert(selected and selected.Id == "SplitOrSteal", "Sole eligible production event did not repeat")
	end
	assertEventIds(registry:GetEligible("SplitOrSteal", 5), { "VoteOff" })
end

function scenarios.ProductionRegistrationContractVoteOff()
	local registry = productionRegistry()
	assert(VoteOff.Id == "VoteOff", "Vote-Off production Id changed")
	assert(VoteOff.MinParticipants == 5, "Vote-Off production minimum changed")
	local profile = Config.Events.VoteOff
	assert(VoteOff.MinParticipants == profile.MinParticipants, "Vote-Off minimum differs from config")
	assert(VoteOff.StudioOnly == nil, "Vote-Off became Studio-only")
	assert(VoteOff.TimeoutSeconds == profile.TimeoutSeconds, "Vote-Off timeout differs from config")
	assert(
		profile.TimeoutSeconds
			== profile.AnnounceSeconds
				+ profile.VoteSeconds
				+ profile.RunoffSeconds
				+ profile.SuspenseSeconds
				+ profile.RevealSeconds
				+ profile.TimeoutBufferSeconds,
		"Vote-Off timeout lost its component sum"
	)
	assert(profile.TimeoutSeconds == 40, "Vote-Off production timeout changed")
	local duplicateOk, duplicateError = pcall(function()
		registry:Register(VoteOff)
	end)
	assert(not duplicateOk, "Duplicate Vote-Off registration succeeded")
	assert(string.find(tostring(duplicateError), "Duplicate event ID", 1, true), "Unexpected duplicate rejection")
	local debugOk, debugError = pcall(function()
		registry:Register(DebugEvent)
	end)
	assert(not debugOk, "DebugEvent entered production registry")
	assert(
		string.find(tostring(debugError), "Studio-only event requires explicit harness", 1, true),
		"Unexpected DebugEvent rejection"
	)
	assertEventIds(registry:GetEligible(nil, 5), { "SplitOrSteal", "VoteOff" })
	assertEventIds(registry:GetEligible(nil, 4), { "SplitOrSteal" })
	for _, count in { 1, 2, 3, 4, 5, 6 } do
		for _, event in registry:GetEligible(nil, count) do
			assert(event.Id ~= DebugEvent.Id, "DebugEvent was production-eligible")
			assert(not event.StudioOnly, "Studio-only event was production-eligible")
		end
	end
	assert(VoteOff.Create() ~= VoteOff.Create(), "Vote-Off factory reused an event instance")
end

releaseFixture = function()
	if not currentFixture then
		return
	end
	if currentFixture.Manager then
		currentFixture.Manager:Stop("Harness fixture cleanup")
		-- Wait for its cleanup before the next scenario creates a manager.
		local deadline = os.clock() + Config.Debug.EventTimeoutSeconds
		while currentFixture.Manager:GetDebugSnapshot().LoopActive and os.clock() < deadline do
			task.wait(Config.Match.ActivePollSeconds)
		end
		assert(not currentFixture.Manager:GetDebugSnapshot().LoopActive, "Fixture manager did not stop")
		assert(net._scope == nil, "Fixture manager leaked its network scope")
	end
	for _, connection in currentFixture.Connections do
		connection:Disconnect()
	end
	currentFixture = nil
end

function Harness.RunScenario(name: string)
	requireEnabled()
	assert(not running and not script:GetAttribute("Running"), "Harness already running")
	assert(name == "All" or scenarios[name], "Unknown scenario")
	running = true
	local startedAt = os.clock()
	-- Attributes are inspectable across Studio MCP's separate module-require environment.
	script:SetAttribute("Running", true)
	script:SetAttribute("Passed", 0)
	script:SetAttribute("Failed", 0)
	results = {}
	local names = {}
	if name == "All" then
		for scenarioName in scenarios do
			table.insert(names, scenarioName)
		end
		table.sort(names)
	else
		table.insert(names, name)
	end
	local ok, err = xpcall(function(): string?
		awaitCondition(function()
			return #Players:GetPlayers() > 0
		end, Config.Debug.PlayerWaitTimeoutSeconds)
		for _, scenarioName in names do
			if not running then
				break
			end
			currentScenario = scenarioName
			script:SetAttribute("CurrentScenario", scenarioName)
			print("[DeadAir Harness] RUN " .. scenarioName)
			local success, failure = xpcall(function(): string?
				scenarios[scenarioName]()
				return nil
			end, debug.traceback)
			table.insert(
				results,
				{ Name = scenarioName, Passed = success, Error = if success then nil else tostring(failure) }
			)
			if success then
				print("[DeadAir Harness] PASS " .. scenarioName)
			else
				warn("[DeadAir Harness] FAIL " .. scenarioName .. ": " .. tostring(failure))
			end
			releaseFixture()
		end
		return nil
	end, debug.traceback)
	if not ok then
		table.insert(results, { Name = "Harness", Passed = false, Error = tostring(err) })
		warn("[DeadAir Harness] " .. tostring(err))
		pcall(releaseFixture)
	end
	running = false
	currentScenario = nil
	local snapshot = Harness.GetSnapshot()
	script:SetAttribute("Running", false)
	script:SetAttribute("CurrentScenario", nil)
	script:SetAttribute("Passed", snapshot.Passed)
	script:SetAttribute("Failed", snapshot.Failed)
	script:SetAttribute("ElapsedSeconds", os.clock() - startedAt)
	print(string.format("[DeadAir Harness] COMPLETE: %d passed, %d failed", snapshot.Passed, snapshot.Failed))
	return snapshot
end

function Harness.Stop()
	requireEnabled()
	running = false
	if currentFixture and currentFixture.Manager then
		currentFixture.Manager:Stop("Harness stopped")
	end
end

function Harness.GetSnapshot()
	local copies = {}
	local passed, failed = 0, 0
	for _, result in results do
		table.insert(copies, table.clone(result))
		if result.Passed then
			passed += 1
		else
			failed += 1
		end
	end
	return {
		Running = running,
		CurrentScenario = currentScenario,
		Passed = passed,
		Failed = failed,
		Results = copies,
		Manager = if currentFixture and currentFixture.Manager then currentFixture.Manager:GetDebugSnapshot() else nil,
	}
end

return Harness
