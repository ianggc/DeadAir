--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Config = require(ReplicatedStorage.Shared.Config.GameConfig)
local Copy = require(ReplicatedStorage.Shared.Copy.EventCopy).VoteOff
local Protocol = require(ReplicatedStorage.Shared.Net.EventProtocol)
local EventTypes = require(script.Parent.EventTypes)

type Context = EventTypes.EventContext
type Card = Protocol.ParticipantCard
type Phase = "Announce" | "Vote" | "Runoff" | "Suspense" | "Reveal" | "End"
type Tally = {
	Records: { Protocol.VoteRecord },
	AbsentUserIds: { number },
	Leaders: { string },
	Highest: number,
}

local VoteOff = {}
VoteOff.__index = VoteOff

export type Instance = typeof(setmetatable(
	{} :: {
		_candidates: { string },
		_cards: { Card },
		_userIdToId: { [number]: string },
		_ballots: { [string]: string },
		_runoffCandidates: { string }?,
		_phase: Phase,
		_announceUntil: number,
		_voteDeadline: number,
		_runoffDeadline: number,
		_cleaned: boolean,
	},
	VoteOff
))

local function timing(context: Context)
	return if context.TestProfile then Config.Debug.VoteOff else Config.Events.VoteOff
end

local function contains(ids: { string }, target: string): boolean
	for _, id in ids do
		if id == target then
			return true
		end
	end
	return false
end

local function liveSet(context: Context): { [string]: boolean }
	local live = {}
	for _, id in context.GetAliveIds() do
		live[id] = true
	end
	return live
end

local function cardFor(self: Instance, id: string): Card?
	for index, candidateId in self._candidates do
		if candidateId == id then
			return self._cards[index]
		end
	end
	return nil
end

function VoteOff.new(): Instance
	return setmetatable({
		_candidates = {} :: { string },
		_cards = {} :: { Card },
		_userIdToId = {} :: { [number]: string },
		_ballots = {} :: { [string]: string },
		_runoffCandidates = nil :: { string }?,
		_phase = "End" :: Phase,
		_announceUntil = 0,
		_voteDeadline = 0,
		_runoffDeadline = 0,
		_cleaned = false,
	}, VoteOff)
end

-- The harness submits simulated contestants here; production reaches this only through Net.OnInput.
function VoteOff._submit(self: Instance, context: Context, voterId: string, targetUserId: number): boolean
	local now = workspace:GetServerTimeNow()
	local inFirstWindow = (self._phase == "Announce" or self._phase == "Vote")
		and now >= self._announceUntil
		and now < self._voteDeadline
	local inRunoffWindow = self._phase == "Runoff" and now < self._runoffDeadline
	if
		self._cleaned
		or context.IsCancelled()
		or not (inFirstWindow or inRunoffWindow)
		or not contains(self._candidates, voterId)
		or self._ballots[voterId] ~= nil
	then
		return false
	end
	local targetId = self._userIdToId[targetUserId]
	local ballotCandidates = self._runoffCandidates or self._candidates
	if not targetId or targetId == voterId or not contains(ballotCandidates, targetId) then
		return false
	end
	local live = liveSet(context)
	if not live[voterId] or not live[targetId] then
		return false
	end
	self._ballots[voterId] = targetId
	local count = 0
	for _ in self._ballots do
		count += 1
	end
	context.Net.Broadcast({ Kind = Protocol.Kind.Locked, LockedCount = count })
	return true
end

function VoteOff.Start(self: Instance, context: Context)
	local candidates = context.GetAliveIds()
	if #candidates < Config.Events.VoteOff.MinParticipants then
		return
	end
	self._candidates = candidates
	for _, id in candidates do
		local card = context.GetCard(id)
		assert(card, "Vote-Off candidate card missing")
		table.insert(self._cards, card)
		self._userIdToId[card.UserId] = id
	end
	local profile = timing(context)
	self._announceUntil = workspace:GetServerTimeNow() + profile.AnnounceSeconds
	self._voteDeadline = self._announceUntil + profile.VoteSeconds
	self._phase = "Announce"
	context.Net.OnInput(function(id, payload)
		if payload.Action ~= "Vote" then
			return
		end
		self:_submit(context, id, payload.TargetUserId)
	end, function(id)
		return contains(self._candidates, id)
	end)
	for _, id in context.GetInMatchIds() do
		if context.GetPlayer(id) then
			context.Net.SendTo(id, {
				Kind = Protocol.Kind.Started,
				Role = if contains(self._candidates, id) then "Participant" else "Observer",
				Participants = self._cards,
				AnnounceUntil = self._announceUntil,
				DecisionDeadline = self._voteDeadline,
				MartyLine = Copy.MartyLine,
			})
		end
	end
end

function VoteOff._allLiveVotersLocked(self: Instance, context: Context): boolean
	local live = liveSet(context)
	for _, id in self._candidates do
		if live[id] and self._ballots[id] == nil then
			return false
		end
	end
	return true
end

function VoteOff._liveCandidateCount(self: Instance, context: Context): number
	local live = liveSet(context)
	local count = 0
	for _, id in self._candidates do
		if live[id] then
			count += 1
		end
	end
	return count
end

function VoteOff._tally(self: Instance, context: Context, ballotCandidates: { string }): Tally
	local live = liveSet(context)
	local totals: { [string]: number } = {}
	for _, id in ballotCandidates do
		if live[id] then
			totals[id] = 0
		end
	end
	for voterId, targetId in self._ballots do
		if live[voterId] and totals[targetId] ~= nil then
			totals[targetId] += 1
		end
	end
	local records: { Protocol.VoteRecord } = {}
	local leaders: { string } = {}
	local highest = 0
	for _, id in ballotCandidates do
		local votes = totals[id]
		if votes ~= nil then
			local card = cardFor(self, id)
			assert(card, "Vote-Off cached card missing")
			table.insert(records, { UserId = card.UserId, Votes = votes })
			if votes > highest then
				highest = votes
				leaders = { id }
			elseif votes == highest and highest > 0 then
				table.insert(leaders, id)
			end
		end
	end
	local absentUserIds: { number } = {}
	for index, id in self._candidates do
		if not live[id] then
			table.insert(absentUserIds, self._cards[index].UserId)
		end
	end
	return { Records = records, AbsentUserIds = absentUserIds, Leaders = leaders, Highest = highest }
end

function VoteOff._voteWindow(self: Instance, context: Context, deadline: number): boolean
	while workspace:GetServerTimeNow() < deadline do
		if self:_liveCandidateCount(context) < 2 or self:_allLiveVotersLocked(context) then
			break
		end
		if not context.Wait(math.min(Config.Match.ActivePollSeconds, deadline - workspace:GetServerTimeNow())) then
			return false
		end
	end
	return not context.IsCancelled()
end

function VoteOff.Run(self: Instance, context: Context)
	if #self._candidates < Config.Events.VoteOff.MinParticipants then
		return
	end
	if not context.Wait(math.max(0, self._announceUntil - workspace:GetServerTimeNow())) then
		return
	end
	self._phase = "Vote"
	if not self:_voteWindow(context, self._voteDeadline) then
		return
	end
	local ballotCandidates = self._candidates
	local firstTally = self:_tally(context, ballotCandidates)
	if firstTally.Highest > 0 and #firstTally.Leaders > 1 then
		self._runoffCandidates = firstTally.Leaders
		ballotCandidates = firstTally.Leaders
		table.clear(self._ballots)
		local profile = timing(context)
		self._runoffDeadline = workspace:GetServerTimeNow() + profile.RunoffSeconds
		local cards: { Card } = {}
		for _, id in ballotCandidates do
			local card = cardFor(self, id)
			assert(card, "Vote-Off runoff card missing")
			table.insert(cards, card)
		end
		context.Net.Broadcast({ Kind = Protocol.Kind.Runoff, Candidates = cards, VoteDeadline = self._runoffDeadline })
		self._phase = "Runoff"
		if not self:_voteWindow(context, self._runoffDeadline) then
			return
		end
	end
	self._phase = "Suspense"
	local profile = timing(context)
	local suspenseUntil = workspace:GetServerTimeNow() + profile.SuspenseSeconds
	context.Net.Broadcast({ Kind = Protocol.Kind.Suspense, SuspenseUntil = suspenseUntil })
	if not context.Wait(math.max(0, suspenseUntil - workspace:GetServerTimeNow())) then
		return
	end
	-- Departures during suspense can invalidate both voters and targets.
	local result = self:_tally(context, ballotCandidates)
	local loserId = if result.Highest > 0 and #result.Leaders == 1 then result.Leaders[1] else nil
	local loserCard = if loserId then cardFor(self, loserId) else nil
	local eliminatedUserIds: { number } = {}
	if loserCard then
		table.insert(eliminatedUserIds, loserCard.UserId)
	end
	self._phase = "Reveal"
	context.Net.Broadcast({
		Kind = Protocol.Kind.Revealed,
		Outcome = if loserId then "Resolved" else "NoContest",
		Tally = result.Records,
		AbsentUserIds = result.AbsentUserIds,
		EliminatedUserIds = eliminatedUserIds,
		DisplayUntil = workspace:GetServerTimeNow() + profile.RevealSeconds,
	})
	if loserId then
		context.Eliminate(loserId, Copy.EliminationReasons.VotedOut)
	end
	context.Wait(profile.RevealSeconds)
	self._phase = "End"
end

function VoteOff.Eliminate(_self: Instance, _context: Context, _id: string, _reason: string)
	-- The manager already applied the authoritative elimination.
end

function VoteOff.Cleanup(self: Instance, context: Context)
	if self._cleaned then
		return
	end
	self._cleaned = true
	self._phase = "End"
	table.clear(self._ballots)
	context.Net.Broadcast({ Kind = Protocol.Kind.Ended })
end

local definition: EventTypes.Definition = {
	Id = "VoteOff",
	MinParticipants = Config.Events.VoteOff.MinParticipants,
	TimeoutSeconds = Config.Events.VoteOff.TimeoutSeconds,
	Create = function(): EventTypes.Event
		return VoteOff.new() :: any
	end,
}

return table.freeze(definition)
