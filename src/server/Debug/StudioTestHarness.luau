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
local Types = require(ReplicatedStorage.Shared.Types.GameTypes)
local State = Config.MatchState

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
	value.Manager = RoundManager.new(value.Players, value.Match, value.Registry, function(snapshot)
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

local function releaseFixture()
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
