--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Config = require(ReplicatedStorage.Shared.Config.GameConfig)
local EventProtocol = require(ReplicatedStorage.Shared.Net.EventProtocol)
local Types = require(ReplicatedStorage.Shared.Types.GameTypes)
local State = Config.PlayerState

local PlayerStateService = {}
PlayerStateService.__index = PlayerStateService

export type Service = typeof(setmetatable(
	{} :: {
		_records: { [string]: Types.ParticipantSnapshot },
		_playerById: { [string]: Player },
		_simulatedUserIds: { [string]: number },
		_nextSimulatedUserId: number,
		_studioHarness: boolean,
		_waitingShortageVersion: number,
	},
	PlayerStateService
))

function PlayerStateService.new(studioHarness: boolean?): Service
	assert(RunService:IsServer(), "PlayerStateService is server-only")
	if studioHarness then
		assert(RunService:IsStudio() and Config.Debug.EnableStudioHarness, "Studio harness is disabled")
	end
	return setmetatable({
		_records = {} :: { [string]: Types.ParticipantSnapshot },
		_playerById = {} :: { [string]: Player },
		_simulatedUserIds = {} :: { [string]: number },
		_nextSimulatedUserId = -1,
		_studioHarness = studioHarness == true,
		-- Remembers even a brief drop below the minimum between manager updates.
		_waitingShortageVersion = 0,
	}, PlayerStateService)
end

function PlayerStateService.AddPlayer(self: Service, player: Player): string
	local id = "player:" .. player.UserId
	self._playerById[id] = player
	if not self._records[id] then
		self._records[id] = {
			Id = id,
			Name = player.Name,
			UserId = player.UserId,
			Simulated = false,
			State = State.Waiting,
			InMatch = false,
		}
	end
	return id
end

function PlayerStateService.AddSimulatedParticipant(self: Service, id: string): string
	assert(self._studioHarness and RunService:IsStudio() and Config.Debug.EnableStudioHarness, "Test-only")
	assert(string.sub(id, 1, 5) == "test:" and not self._records[id], "Invalid/duplicate test participant")
	local userId = self._simulatedUserIds[id]
	if not userId then
		userId = self._nextSimulatedUserId
		self._simulatedUserIds[id] = userId
		self._nextSimulatedUserId -= 1
	end
	self._records[id] =
		{ Id = id, Name = id, UserId = userId, Simulated = true, State = State.Waiting, InMatch = false }
	return id
end

function PlayerStateService.RemovePlayer(self: Service, player: Player)
	self:RemoveParticipant("player:" .. player.UserId)
end

function PlayerStateService.RemoveParticipant(self: Service, id: string)
	local record = self._records[id]
	self._records[id] = nil
	self._playerById[id] = nil
	if record and record.State == State.Waiting and #self:GetWaitingIds() < Config.Match.MinimumPlayers then
		self._waitingShortageVersion += 1
	end
end

function PlayerStateService.GetPlayer(self: Service, id: string): Player?
	return self._playerById[id]
end

function PlayerStateService.GetCard(self: Service, id: string): EventProtocol.ParticipantCard?
	local record = self._records[id]
	if not record or not record.UserId then
		return nil
	end
	local player = self._playerById[id]
	return { UserId = record.UserId, DisplayName = if player then player.DisplayName else record.Name }
end

function PlayerStateService.GetIdForPlayer(self: Service, player: Player): string?
	local id = "player:" .. player.UserId
	return if self._playerById[id] == player then id else nil
end

function PlayerStateService.GetInMatchIds(self: Service): { string }
	local ids = {}
	for id, record in self._records do
		if record.InMatch then
			table.insert(ids, id)
		end
	end
	table.sort(ids)
	return ids
end

function PlayerStateService.GetWaitingShortageVersion(self: Service): number
	return self._waitingShortageVersion
end

function PlayerStateService.GetSnapshot(self: Service): { [string]: Types.ParticipantSnapshot }
	local snapshot = {}
	for id, record in self._records do
		snapshot[id] = table.clone(record)
	end
	return snapshot
end

function PlayerStateService.GetWaitingIds(self: Service): { string }
	local ids = {}
	for id, record in self._records do
		if record.State == State.Waiting then
			table.insert(ids, id)
		end
	end
	table.sort(ids)
	return ids
end

function PlayerStateService.GetAliveIds(self: Service): { string }
	local ids = {}
	for id, record in self._records do
		if record.InMatch and (record.State == State.Alive or record.State == State.Revived) then
			table.insert(ids, id)
		end
	end
	table.sort(ids)
	return ids
end

function PlayerStateService.BeginMatch(self: Service, ids: { string })
	local seen = {}
	for _, id in ids do
		local record = self._records[id]
		assert(record and record.State == State.Waiting and not seen[id], "Invalid match roster")
		seen[id] = true
	end
	for _, id in ids do
		local record = self._records[id]
		record.InMatch = true
		record.State = State.Alive
		record.EliminationReason = nil
	end
end

function PlayerStateService.Eliminate(self: Service, id: string, reason: string): boolean
	local record = self._records[id]
	if not record or not record.InMatch or (record.State ~= State.Alive and record.State ~= State.Revived) then
		return false
	end
	record.State = State.Eliminated
	record.EliminationReason = reason
	return true
end

function PlayerStateService.SetSpectating(self: Service, id: string): boolean
	local record = self._records[id]
	if not record or record.State ~= State.Eliminated then
		return false
	end
	record.State = State.Spectating
	return true
end

function PlayerStateService.ResetMatch(self: Service)
	for _, record in self._records do
		record.State = State.Waiting
		record.InMatch = false
		record.EliminationReason = nil
	end
end

return PlayerStateService
