--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Config = require(ReplicatedStorage.Shared.Config.GameConfig)
local Types = require(ReplicatedStorage.Shared.Types.GameTypes)
local EventProtocol = require(ReplicatedStorage.Shared.Net.EventProtocol)
local PlayerStateService = require(script.Parent.Services.PlayerStateService)
local MatchStateService = require(script.Parent.Services.MatchStateService)
local EventRegistry = require(script.Parent.Events.EventRegistry)
local EventTypes = require(script.Parent.Events.EventTypes)
local EventNetService = require(script.Parent.Services.EventNetService)
local State = Config.MatchState

local RoundManager = {}
RoundManager.__index = RoundManager

type EventToken = {
	InstanceId: string,
	HoldSeconds: number,
	Scope: EventNetService.Scope?,
	ScopeActive: boolean,
	Event: EventTypes.Event,
	Context: EventTypes.EventContext?,
	Worker: thread?,
	Cancelled: boolean,
	Error: string?,
}

export type Manager = typeof(setmetatable(
	{} :: {
		_players: PlayerStateService.Service,
		_match: MatchStateService.Service,
		_registry: EventRegistry.Registry,
		_net: EventNetService.Service,
		_nextInstanceId: number,
		_testProfile: boolean,
		_onTransition: ((Types.MatchSnapshot) -> ())?,
		_random: Random,
		_countdownSeconds: number,
		_stageSeconds: number,
		_running: boolean,
		_loopActive: boolean,
		_active: EventToken?,
		_previousEventId: string?,
		_stopReason: string?,
		_nextMatchId: number,
		_completedMatches: number,
		_lastResult: Types.MatchResult?,
		_pendingResult: Types.MatchResult?,
		_lastError: string?,
		_needsRecovery: boolean,
		_recoveries: number,
		_history: { string },
		_lastHistory: { string },
	},
	RoundManager
))

-- Factories, input callbacks, elimination notifications, and cleanup must not yield.
local function immediate(callback: () -> any): any
	local thread = coroutine.create(callback)
	local ok, result = coroutine.resume(thread)
	if not ok then
		error(debug.traceback(thread, tostring(result)), 0)
	end
	if coroutine.status(thread) ~= "dead" then
		task.cancel(thread)
		error("Event factory, input callbacks, Eliminate, and Cleanup must not yield", 0)
	end
	return result
end

function RoundManager.new(
	players: PlayerStateService.Service,
	match: MatchStateService.Service,
	registry: EventRegistry.Registry,
	net: EventNetService.Service,
	onTransition: ((Types.MatchSnapshot) -> ())?
): Manager
	assert(RunService:IsServer(), "RoundManager is server-only")
	assert(not onTransition or registry:IsStudioHarness(), "Transition test hook requires explicit harness")
	local testing = registry:IsStudioHarness()
	return setmetatable({
		_players = players,
		_match = match,
		_registry = registry,
		_net = net,
		_nextInstanceId = 0,
		_testProfile = testing,
		_onTransition = onTransition,
		_random = if testing then Random.new(Config.Debug.RandomSeed) else Random.new(),
		_countdownSeconds = if testing then Config.Debug.CountdownSeconds else Config.Match.CountdownSeconds,
		_stageSeconds = if testing then Config.Debug.StageDelaySeconds else Config.Match.StageDelaySeconds,
		_running = false,
		_loopActive = false,
		_active = nil :: EventToken?,
		_previousEventId = nil :: string?,
		_stopReason = nil :: string?,
		_nextMatchId = 0,
		_completedMatches = 0,
		_lastResult = nil :: Types.MatchResult?,
		_pendingResult = nil :: Types.MatchResult?,
		_lastError = nil :: string?,
		_needsRecovery = false,
		_recoveries = 0,
		_history = {} :: { string },
		_lastHistory = {} :: { string },
	}, RoundManager)
end

function RoundManager._log(self: Manager, message: string)
	local snapshot = self._match:GetSnapshot()
	print(
		string.format(
			"[DeadAir][match=%d round=%d state=%s] %s",
			snapshot.MatchId,
			snapshot.Round,
			snapshot.State,
			message
		)
	)
end

function RoundManager._transition(self: Manager, state: Types.MatchState, details: Types.MatchTransition?)
	self._match:Transition(state, details)
	table.insert(self._history, state)
	self:_log("Transition")
	if self._onTransition then
		self._onTransition(self._match:GetSnapshot())
	end
end

function RoundManager._wait(self: Manager, seconds: number): boolean
	local deadline = workspace:GetServerTimeNow() + seconds
	while self._running and workspace:GetServerTimeNow() < deadline do
		task.wait(math.max(0, math.min(Config.Match.ActivePollSeconds, deadline - workspace:GetServerTimeNow())))
	end
	return self._running
end

function RoundManager._countdown(self: Manager): boolean
	self._history = { State.WaitingForPlayers }
	local shortageVersion = self._players:GetWaitingShortageVersion()
	local deadline = workspace:GetServerTimeNow() + self._countdownSeconds
	self:_transition(State.Countdown, { Deadline = deadline })
	while self._running do
		if
			#self._players:GetWaitingIds() < Config.Match.MinimumPlayers
			or self._players:GetWaitingShortageVersion() ~= shortageVersion
		then
			self:_log("Countdown cancelled: below minimum")
			self:_transition(State.WaitingForPlayers)
			return false
		end
		if workspace:GetServerTimeNow() >= deadline then
			return true
		end
		task.wait(Config.Match.ActivePollSeconds)
	end
	self:_transition(State.WaitingForPlayers)
	return false
end

function RoundManager._makeContext(self: Manager, token: EventToken): EventTypes.EventContext
	local snapshot = self._match:GetSnapshot()
	local function cancelled(): boolean
		return token.Cancelled or not self._running or self._active ~= token
	end
	local registered = false
	local eventEligibility: ((string) -> boolean)? = nil
	local scope: EventNetService.Scope = {
		InstanceId = token.InstanceId,
		IsCancelled = cancelled,
		IsActive = function()
			return token.ScopeActive
		end,
		ResolveParticipant = function(player)
			return self._players:GetIdForPlayer(player)
		end,
		IsEligible = function(id)
			local predicate = eventEligibility
			local record = self._players:GetSnapshot()[id]
			if
				not predicate
				or not record
				or not record.InMatch
				or (record.State ~= Config.PlayerState.Alive and record.State ~= Config.PlayerState.Revived)
			then
				return false
			end
			local ok, eligible = pcall(immediate, function()
				return predicate(id)
			end)
			return ok and eligible == true and not cancelled()
		end,
		-- A scope exists before Start, but cannot accept input before OnInput binds it.
		Handler = function() end,
	}
	token.Scope = scope
	local function stamp(payload: any): any
		local message = table.clone(payload)
		message.EventId = snapshot.EventId
		message.InstanceId = token.InstanceId
		message.MatchId = snapshot.MatchId
		message.Round = snapshot.Round
		return message
	end
	local context: EventTypes.EventContext = {
		MatchId = snapshot.MatchId,
		Round = snapshot.Round,
		Random = self._random,
		TestProfile = self._testProfile,
		GetInMatchIds = function()
			return if cancelled() then {} else self._players:GetInMatchIds()
		end,
		GetPlayer = function(id)
			return if cancelled() then nil else self._players:GetPlayer(id)
		end,
		GetCard = function(id)
			return if cancelled() then nil else self._players:GetCard(id)
		end,
		GetParticipantId = function(player)
			return if cancelled() then nil else self._players:GetIdForPlayer(player)
		end,
		HoldPresentation = function(seconds: number)
			assert(type(seconds) == "number" and seconds >= 0 and seconds < math.huge, "Invalid presentation hold")
			token.HoldSeconds = seconds
		end,
		Net = table.freeze({
			SendTo = function(id: string, payload: any)
				if not scope.IsActive() then
					return
				end
				local player = self._players:GetPlayer(id)
				if player then
					self._net:SendTo(player, stamp(payload))
				end
			end,
			Broadcast = function(payload: any)
				if not scope.IsActive() then
					return
				end
				local audience: { Player } = {}
				for _, id in self._players:GetInMatchIds() do
					local player = self._players:GetPlayer(id)
					if player then
						table.insert(audience, player)
					end
				end
				self._net:Broadcast(audience, stamp(payload))
			end,
			OnInput = function(handler: (string, EventProtocol.InputPayload) -> (), isEligible: (string) -> boolean)
				assert(not registered and not cancelled() and scope.IsActive(), "Invalid event input registration")
				registered = true
				eventEligibility = isEligible
				scope.Handler = function(id, payload)
					pcall(immediate, function()
						handler(id, payload)
						return nil
					end)
				end
			end,
		}),
		GetAliveIds = function()
			return if cancelled() then {} else self._players:GetAliveIds()
		end,
		IsCancelled = cancelled,
		Wait = function(seconds: number): boolean
			assert(seconds >= 0 and seconds < math.huge, "Invalid event wait")
			local deadline = workspace:GetServerTimeNow() + seconds
			while not cancelled() and workspace:GetServerTimeNow() < deadline do
				task.wait(
					math.max(0, math.min(Config.Match.ActivePollSeconds, deadline - workspace:GetServerTimeNow()))
				)
			end
			return not cancelled()
		end,
		Log = function(message: string)
			self:_log(message)
		end,
		Eliminate = function(id: string, reason: string): boolean
			if cancelled() or self._match:GetSnapshot().State ~= State.EventActive then
				return false
			end
			if type(reason) ~= "string" or not self._players:Eliminate(id, reason) then
				return false
			end
			self:_log("Eliminated " .. id .. ": " .. reason)
			local activeContext = token.Context
			assert(activeContext, "Missing active event context")
			local ok, err = pcall(immediate, function()
				token.Event:Eliminate(activeContext, id, reason)
				return nil
			end)
			if not ok then
				token.Error = tostring(err)
				token.Cancelled = true
			end
			return true
		end,
	}
	return table.freeze(context)
end

function RoundManager._cleanup(self: Manager): string?
	local token = self._active
	if not token then
		return nil
	end
	token.Cancelled = true
	self._active = nil
	local worker = token.Worker
	local cancellationError: string? = nil
	if worker and coroutine.status(worker) ~= "dead" then
		local ok, err = pcall(function(): string?
			task.cancel(worker)
			return nil
		end)
		if not ok then
			cancellationError = tostring(err)
		end
	end
	local context = token.Context
	assert(context, "Missing cleanup context")
	local ok, err = pcall(immediate, function()
		token.Event:Cleanup(context)
		return nil
	end)
	self._net:ReleaseScope(token.InstanceId)
	token.ScopeActive = false
	return if ok then cancellationError else tostring(err)
end

function RoundManager._runEvent(self: Manager)
	local count = #self._players:GetAliveIds()
	local definition = self._registry:Select(self._previousEventId, count, self._random)
	if count > 1 and not definition then
		error("No eligible event for the remaining contestants", 0)
	end
	local round = self._match:GetSnapshot().Round + 1
	self:_transition(State.EventStarting, {
		Round = round,
		EventId = if definition then definition.Id else nil,
		ClearEventId = definition == nil,
		Deadline = workspace:GetServerTimeNow() + self._stageSeconds,
	})
	-- Departures can settle a match during Intro or between events.
	if #self._players:GetAliveIds() <= 1 then
		self:_transition(State.EventActive)
		self:_transition(State.EventEnding)
		return
	end
	assert(definition, "Missing event definition")
	local event: EventTypes.Event = immediate(definition.Create)
	for _, method in { "Start", "Run", "Eliminate", "Cleanup" } do
		assert(type(event[method]) == "function", "Event missing method: " .. method)
	end
	self._nextInstanceId += 1
	local token: EventToken = {
		Event = event,
		Cancelled = false,
		ScopeActive = false,
		HoldSeconds = 0,
		InstanceId = string.format(
			"%d:%d:%d:%d",
			self._match:GetSnapshot().MatchId,
			round,
			self._nextInstanceId,
			self._random:NextInteger(100000, 999999)
		),
	}
	self._active = token
	local context = self:_makeContext(token)
	token.Context = context
	assert(token.Scope, "Missing event network scope")
	self._net:RegisterScope(token.Scope)
	token.ScopeActive = true
	self._previousEventId = definition.Id
	local done = false
	local deadline = if definition.TimeoutSeconds then workspace:GetServerTimeNow() + definition.TimeoutSeconds else nil
	token.Worker = task.spawn(function()
		local ok, err = xpcall(function(): string?
			event:Start(context)
			if not context.Wait(self._stageSeconds) then
				return nil
			end
			self:_transition(State.EventActive, { Deadline = deadline })
			event:Run(context)
			return nil
		end, debug.traceback)
		if not ok then
			-- Preserve the original callback failure if subsequent work also fails.
			token.Error = token.Error or tostring(err)
		end
		done = true
	end)
	local holdUntil: number? = nil
	while not done and self._running and not token.Error do
		if #self._players:GetAliveIds() <= 1 then
			if token.HoldSeconds <= 0 then
				break
			end
			holdUntil = holdUntil or math.min(workspace:GetServerTimeNow() + token.HoldSeconds, deadline or math.huge)
			if workspace:GetServerTimeNow() >= holdUntil then
				break
			end
		end
		if deadline and workspace:GetServerTimeNow() >= deadline then
			token.Error = "Event timed out: " .. definition.Id
			break
		end
		task.wait(Config.Match.ActivePollSeconds)
	end
	local cleanupError = self:_cleanup()
	local current = self._match:GetSnapshot().State
	if current == State.EventStarting then
		self:_transition(State.EventActive)
	end
	for id in self._players:GetSnapshot() do
		self._players:SetSpectating(id)
	end
	self:_transition(State.EventEnding, { Deadline = workspace:GetServerTimeNow() + self._stageSeconds })
	if token.Error or cleanupError then
		error(token.Error or cleanupError, 0)
	end
	self:_wait(self._stageSeconds)
end

function RoundManager._runMatch(self: Manager): Types.MatchResult?
	-- Event history belongs to this match, not the next lobby countdown.
	self._previousEventId = nil
	if not self:_countdown() then
		return nil
	end
	self._nextMatchId += 1
	self._match:BeginMatch(self._nextMatchId)
	self._players:BeginMatch(self._players:GetWaitingIds())
	self:_transition(State.Intro, { ClearEventId = true, Deadline = workspace:GetServerTimeNow() + self._stageSeconds })
	self:_wait(self._stageSeconds)
	while self._running do
		self:_runEvent()
		-- Stop may arrive during final elimination or cleanup; resolve successful outcomes first.
		self:_transition(State.CheckWinner)
		local alive = self._players:GetAliveIds()
		if #alive <= 1 then
			return { Kind = if #alive == 1 then "Winner" else "NoWinner", WinnerId = alive[1] }
		end
	end
	return { Kind = "Aborted", Reason = self._stopReason or "Stopped" }
end

function RoundManager._finish(self: Manager, result: Types.MatchResult)
	local cleanupError = self:_cleanup()
	if cleanupError then
		result = { Kind = "Aborted", Reason = cleanupError }
	end
	-- A completed result survives shutdown or a later presentation/reset failure.
	self._pendingResult = table.clone(result)
	self._lastResult = table.clone(result)
	self:_transition(
		State.MatchEnding,
		{ Result = result, Deadline = workspace:GetServerTimeNow() + self._stageSeconds }
	)
	self:_log("Result " .. result.Kind .. (if result.WinnerId then ": " .. result.WinnerId else ""))
	self:_wait(self._stageSeconds)
	self:_transition(State.Reset, { Deadline = workspace:GetServerTimeNow() + self._stageSeconds })
	self._players:ResetMatch()
	self._match:Reset()
	self:_wait(self._stageSeconds)
	self._previousEventId = nil
	self:_transition(State.WaitingForPlayers, { ClearEventId = true })
	self._completedMatches += 1
	self._lastHistory = table.clone(self._history)
	self._pendingResult = nil
end

function RoundManager._recover(self: Manager, reason: string)
	self._needsRecovery = true
	self._lastError = reason
	warn("[DeadAir] Recovering match manager: " .. reason)
	-- Attempt both resets even if cleanup or one service fails. Retry before starting anything else.
	local cleaned, cleanupError = pcall(function()
		return self:_cleanup()
	end)
	if not cleaned or cleanupError then
		warn("[DeadAir] Recovery cleanup: " .. tostring(cleanupError))
	end
	local playersReset, playerError = pcall(function()
		self._players:ResetMatch()
		return nil
	end)
	local matchReset, matchError = pcall(function()
		self._match:Recover()
		return nil
	end)
	if not playersReset or not matchReset then
		warn("[DeadAir] Recovery will retry: " .. tostring(playerError) .. " / " .. tostring(matchError))
		return
	end
	self._previousEventId = nil
	if self._pendingResult then
		self._lastResult = table.clone(self._pendingResult)
		self._completedMatches += 1
	else
		self._lastResult = { Kind = "Aborted", Reason = reason }
	end
	self._pendingResult = nil
	self._history = { State.WaitingForPlayers }
	self._lastHistory = table.clone(self._history)
	self._needsRecovery = false
	self._recoveries += 1
end

function RoundManager.Start(self: Manager): boolean
	if self._loopActive then
		return false
	end
	self._running = true
	self._loopActive = true
	self._stopReason = nil
	-- Reserve the loop before scheduling it, so even an immediate stop cannot race Start's caller.
	task.defer(function()
		local reportedEmptyRegistry = false
		while self._running do
			local ok, err = xpcall(function(): string?
				if self._needsRecovery then
					self:_recover(self._lastError or "Retrying recovery")
					return nil
				end
				local count = #self._players:GetWaitingIds()
				local eligible = self._registry:GetEligible(nil, count)
				if count >= Config.Match.MinimumPlayers and #eligible > 0 then
					local success, result = xpcall(function()
						return self:_runMatch()
					end, debug.traceback)
					if not success then
						self._lastError = tostring(result)
						warn("[DeadAir] Match aborted: " .. tostring(result))
						result = { Kind = "Aborted", Reason = tostring(result) }
					end
					if result then
						self:_finish(result)
					end
				elseif count >= Config.Match.MinimumPlayers and #eligible == 0 and not reportedEmptyRegistry then
					reportedEmptyRegistry = true
					self:_log("Waiting: no eligible events. Milestone 1 test mode is opt-in.")
				end
				return nil
			end, debug.traceback)
			if not ok then
				self:_recover(tostring(err))
			end
			if self._running then
				task.wait(
					if self._needsRecovery then Config.Match.RecoveryRetrySeconds else Config.Match.IdlePollSeconds
				)
			end
		end
		self._running = false
		self._loopActive = false
	end)
	return true
end

function RoundManager.Stop(self: Manager, reason: string?)
	self._stopReason = reason or "Stopped"
	self._running = false
end

function RoundManager.GetDebugSnapshot(self: Manager)
	return {
		Match = self._match:GetSnapshot(),
		Players = self._players:GetSnapshot(),
		Running = self._running,
		LoopActive = self._loopActive,
		CompletedMatches = self._completedMatches,
		LastResult = if self._lastResult then table.clone(self._lastResult) else nil,
		LastError = self._lastError,
		Recoveries = self._recoveries,
		NeedsRecovery = self._needsRecovery,
		LastHistory = table.clone(self._lastHistory),
	}
end

return RoundManager
