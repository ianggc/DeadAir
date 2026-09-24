--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Config = require(ReplicatedStorage.Shared.Config.GameConfig)
local Copy = require(ReplicatedStorage.Shared.Copy.EventCopy).SplitOrSteal
local Protocol = require(ReplicatedStorage.Shared.Net.EventProtocol)
local EventTypes = require(script.Parent.EventTypes)

type Context = EventTypes.EventContext
type Choice = Protocol.Choice
type Card = Protocol.ParticipantCard
type Outcome = Protocol.Outcome
type Phase = "Announce" | "Decision" | "Suspense" | "Reveal" | "End"
type Resolution = {
	Outcome: Outcome,
	Choices: { Protocol.ChoiceRecord }?,
	AbsentUserIds: { number },
	EliminatedUserIds: { number },
	EliminatedIds: { string },
	Reasons: { [string]: string },
}

local SplitOrSteal = {}
SplitOrSteal.__index = SplitOrSteal

export type Instance = typeof(setmetatable(
	{} :: {
		_selected: { string },
		_cards: { Card },
		_choices: { [string]: Choice },
		_phase: Phase,
		_announceUntil: number,
		_decisionDeadline: number,
		_cleaned: boolean,
	},
	SplitOrSteal
))

local function timing(context: Context)
	return if context.TestProfile then Config.Debug.SplitOrSteal else Config.Events.SplitOrSteal
end

local function isLive(context: Context, id: string): boolean
	for _, aliveId in context.GetAliveIds() do
		if aliveId == id then
			return true
		end
	end
	return false
end

function SplitOrSteal.new(): Instance
	return setmetatable({
		_selected = {} :: { string },
		_cards = {} :: { Card },
		_choices = {} :: { [string]: Choice },
		_phase = "End" :: Phase,
		_announceUntil = 0,
		_decisionDeadline = 0,
		_cleaned = false,
	}, SplitOrSteal)
end

-- The harness calls this on its own event instance for simulated contestants.
-- Production input still reaches it only through the registered network handler.
function SplitOrSteal._submit(self: Instance, context: Context, id: string, choice: Choice): boolean
	-- The acceptance window is the absolute [AnnounceUntil, DecisionDeadline) the client was
	-- given in Started, not the moment Run happens to flip _phase. RoundManager waits
	-- _stageSeconds between Start and Run, so a phase-only gate would reject valid input for
	-- that long after the client's announce countdown had visibly reached zero.
	local now = workspace:GetServerTimeNow()
	if
		self._cleaned
		or context.IsCancelled()
		or (self._phase ~= "Announce" and self._phase ~= "Decision")
		or now < self._announceUntil
		or now >= self._decisionDeadline
		or (id ~= self._selected[1] and id ~= self._selected[2])
		or not isLive(context, id)
		or self._choices[id] ~= nil
	then
		return false
	end
	self._choices[id] = choice
	local count = 0
	for _ in self._choices do
		count += 1
	end
	context.Net.Broadcast({ Kind = Protocol.Kind.Locked, LockedCount = count })
	return true
end

function SplitOrSteal.Start(self: Instance, context: Context)
	local alive = context.GetAliveIds()
	if #alive < Config.Events.SplitOrSteal.MinParticipants then
		return
	end
	local firstIndex = context.Random:NextInteger(1, #alive)
	local first = table.remove(alive, firstIndex)
	local second = alive[context.Random:NextInteger(1, #alive)]
	assert(first and second, "Split or Steal selection failed")
	self._selected = { first, second }
	table.sort(self._selected)
	local cardA = context.GetCard(self._selected[1])
	local cardB = context.GetCard(self._selected[2])
	assert(cardA and cardB, "Selected contestant card missing")
	self._cards = { cardA, cardB }
	local profile = timing(context)
	context.HoldPresentation(profile.AnnounceSeconds + profile.SuspenseSeconds + profile.RevealSeconds)
	self._announceUntil = workspace:GetServerTimeNow() + profile.AnnounceSeconds
	self._decisionDeadline = self._announceUntil + profile.DecisionSeconds
	self._phase = "Announce"
	context.Net.OnInput(function(id, payload)
		if payload.Action ~= "Choose" then
			return
		end

		self:_submit(context, id, payload.Choice)
	end, function(id)
		return id == self._selected[1] or id == self._selected[2]
	end)
	for _, id in context.GetInMatchIds() do
		if context.GetPlayer(id) then
			context.Net.SendTo(id, {
				Kind = Protocol.Kind.Started,
				Role = if id == self._selected[1] or id == self._selected[2] then "Participant" else "Observer",
				Participants = self._cards,
				AnnounceUntil = self._announceUntil,
				DecisionDeadline = self._decisionDeadline,
				MartyLine = Copy.MartyLine,
			})
		end
	end
end

function SplitOrSteal._resolve(self: Instance, context: Context): Resolution
	local a, b = self._selected[1], self._selected[2]
	local cardA, cardB = self._cards[1], self._cards[2]
	assert(a and b and cardA and cardB, "Split or Steal selection missing")
	local liveA, liveB = isLive(context, a), isLive(context, b)
	local resolution: Resolution = {
		Outcome = "Resolved",
		Choices = nil,
		AbsentUserIds = {},
		EliminatedUserIds = {},
		EliminatedIds = {},
		Reasons = {},
	}
	if not liveA then
		table.insert(resolution.AbsentUserIds, cardA.UserId)
	end
	if not liveB then
		table.insert(resolution.AbsentUserIds, cardB.UserId)
	end
	if not liveA or not liveB then
		resolution.Outcome = if liveA or liveB then "Forfeit" else "NoContest"
		return resolution
	end
	local choiceA: Choice = self._choices[a] or "Split"
	local choiceB: Choice = self._choices[b] or "Split"
	resolution.Choices = {
		{ UserId = cardA.UserId, Choice = choiceA },
		{ UserId = cardB.UserId, Choice = choiceB },
	}
	local function eliminate(id: string, card: Card, reason: string)
		table.insert(resolution.EliminatedIds, id)
		table.insert(resolution.EliminatedUserIds, card.UserId)
		resolution.Reasons[id] = reason
	end
	if choiceA == "Steal" then
		if choiceB == "Steal" then
			eliminate(a, cardA, Copy.EliminationReasons.MutualSteal)
			eliminate(b, cardB, Copy.EliminationReasons.MutualSteal)
		else
			eliminate(b, cardB, Copy.EliminationReasons.SplitAgainstSteal)
		end
	elseif choiceB == "Steal" then
		eliminate(a, cardA, Copy.EliminationReasons.SplitAgainstSteal)
	end
	return resolution
end

function SplitOrSteal.Run(self: Instance, context: Context)
	if #self._selected ~= Config.Events.SplitOrSteal.ParticipantCount then
		return
	end
	local profile = timing(context)
	-- Wait to the absolute AnnounceUntil rather than re-waiting the duration, so the phase
	-- boundary the server keeps matches the one the client was told about.
	if not context.Wait(math.max(0, self._announceUntil - workspace:GetServerTimeNow())) then
		return
	end
	self._phase = "Decision"
	while workspace:GetServerTimeNow() < self._decisionDeadline do
		if self._choices[self._selected[1]] and self._choices[self._selected[2]] then
			break
		end
		if not isLive(context, self._selected[1]) or not isLive(context, self._selected[2]) then
			break
		end
		if
			not context.Wait(
				math.min(Config.Match.ActivePollSeconds, self._decisionDeadline - workspace:GetServerTimeNow())
			)
		then
			return
		end
	end
	self._phase = "Suspense"
	local resolution = self:_resolve(context)
	local suspenseUntil = workspace:GetServerTimeNow() + profile.SuspenseSeconds
	context.Net.Broadcast({ Kind = Protocol.Kind.Suspense, SuspenseUntil = suspenseUntil })
	if not context.Wait(profile.SuspenseSeconds) then
		return
	end
	resolution = self:_resolve(context)
	self._phase = "Reveal"
	context.Net.Broadcast({
		Kind = Protocol.Kind.Revealed,
		Outcome = resolution.Outcome,
		Choices = resolution.Choices,
		AbsentUserIds = resolution.AbsentUserIds,
		EliminatedUserIds = resolution.EliminatedUserIds,
		DisplayUntil = workspace:GetServerTimeNow() + profile.RevealSeconds,
	})
	for _, id in resolution.EliminatedIds do
		context.Eliminate(id, resolution.Reasons[id])
	end
	context.Wait(profile.RevealSeconds)
	self._phase = "End"
end

function SplitOrSteal.Eliminate(_self: Instance, _context: Context, _id: string, _reason: string)
	-- The manager already applied the authoritative elimination.
end

function SplitOrSteal.Cleanup(self: Instance, context: Context)
	if self._cleaned then
		return
	end
	self._cleaned = true
	self._phase = "End"
	table.clear(self._choices)
	context.Net.Broadcast({ Kind = Protocol.Kind.Ended })
end

local definition: EventTypes.Definition = {
	Id = "SplitOrSteal",
	MinParticipants = Config.Events.SplitOrSteal.MinParticipants,
	TimeoutSeconds = Config.Events.SplitOrSteal.TimeoutSeconds,
	Create = function(): EventTypes.Event
		return SplitOrSteal.new() :: any
	end,
}

return table.freeze(definition)
