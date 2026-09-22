--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Config = require(ReplicatedStorage.Shared.Config.GameConfig)
local Types = require(ReplicatedStorage.Shared.Types.GameTypes)
local State = Config.MatchState

local transitions: { [string]: { [string]: boolean } } = {
	WaitingForPlayers = { Countdown = true },
	Countdown = { WaitingForPlayers = true, Intro = true },
	Intro = { EventStarting = true },
	EventStarting = { EventActive = true },
	EventActive = { EventEnding = true },
	EventEnding = { CheckWinner = true },
	CheckWinner = { EventStarting = true, MatchEnding = true },
	MatchEnding = { Reset = true },
	Reset = { WaitingForPlayers = true },
}

local MatchStateService = {}
MatchStateService.__index = MatchStateService

export type Service = typeof(setmetatable({} :: { _snapshot: Types.MatchSnapshot }, MatchStateService))

function MatchStateService.new(): Service
	assert(RunService:IsServer(), "MatchStateService is server-only")
	return setmetatable({
		_snapshot = { State = State.WaitingForPlayers, MatchId = 0, Round = 0 } :: Types.MatchSnapshot,
	}, MatchStateService)
end

function MatchStateService.BeginMatch(self: Service, matchId: number)
	assert(self._snapshot.State == State.Countdown, "Match must begin after countdown")
	self._snapshot.MatchId = matchId
	self._snapshot.Round = 0
	self._snapshot.Result = nil
end

function MatchStateService.Transition(self: Service, nextState: Types.MatchState, details: Types.MatchTransition?)
	local current = self._snapshot.State
	local aborting = nextState == State.MatchEnding and details and details.Result and details.Result.Kind == "Aborted"
	assert(transitions[current][nextState] or (aborting and current ~= State.Reset), "Invalid match transition")
	assert(not details or not (details.ClearEventId and details.EventId), "Cannot set and clear EventId together")
	self._snapshot.State = nextState
	self._snapshot.Deadline = if details then details.Deadline else nil
	if details then
		if details.Round then
			self._snapshot.Round = details.Round
		end
		if details.ClearEventId then
			self._snapshot.EventId = nil
		elseif details.EventId then
			self._snapshot.EventId = details.EventId
		end
		if details.Result then
			self._snapshot.Result = table.clone(details.Result)
		end
	end
end

function MatchStateService.GetSnapshot(self: Service): Types.MatchSnapshot
	local snapshot = table.clone(self._snapshot)
	if snapshot.Result then
		snapshot.Result = table.clone(snapshot.Result)
	end
	return snapshot
end

function MatchStateService.Reset(self: Service)
	assert(self._snapshot.State == State.Reset, "Reset requires the Reset state")
	self._snapshot.Round = 0
	self._snapshot.EventId = nil
	self._snapshot.Deadline = nil
	self._snapshot.Result = nil
end

-- Emergency recovery bypasses the normal transition graph and any failed transition hooks.
function MatchStateService.Recover(self: Service)
	self._snapshot = { State = State.WaitingForPlayers, MatchId = self._snapshot.MatchId, Round = 0 }
end

return MatchStateService
