--!strict

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Copy = require(ReplicatedStorage.Shared.Copy.EventCopy).VoteOff
local Protocol = require(ReplicatedStorage.Shared.Net.EventProtocol)
local EventUi = require(script.Parent.Ui.EventUi)

type Card = Protocol.ParticipantCard
type Started = Protocol.StartedPayload
type State = Protocol.StatePayload
type Phase = "Announce" | "Vote" | "Runoff" | "Suspense" | "Reveal" | "Waiting" | "End"

local input = ReplicatedStorage.DeadAirRemotes.EventInput :: RemoteEvent
local VoteOffClient = {}
VoteOffClient.__index = VoteOffClient

export type Instance = typeof(setmetatable(
	{} :: {
		_ui: EventUi.Instance?,
		_started: Started?,
		_phase: Phase,
		_candidates: { Card },
		_ballotCandidates: { Card },
		_cardByUserId: { [number]: Card },
		_optionTargets: { [string]: number },
		_ballotGeneration: number,
		_voted: boolean,
		_lockedCount: number,
		_totalVoters: number,
		_revealed: boolean,
		_voteDeadline: number,
		_nextDeadline: number?,
		_announceTask: thread?,
	},
	VoteOffClient
))

local function cancelTask(worker: thread?)
	if worker and coroutine.status(worker) ~= "dead" then
		task.cancel(worker)
	end
end

function VoteOffClient.new(): Instance
	return setmetatable({
		_ui = nil :: EventUi.Instance?,
		_started = nil :: Started?,
		_phase = "End" :: Phase,
		_candidates = {} :: { Card },
		_ballotCandidates = {} :: { Card },
		_cardByUserId = {} :: { [number]: Card },
		_optionTargets = {} :: { [string]: number },
		_ballotGeneration = 0,
		_voted = false,
		_lockedCount = 0,
		_totalVoters = 0,
		_revealed = false,
		_voteDeadline = 0,
		_nextDeadline = nil :: number?,
		_announceTask = nil :: thread?,
	}, VoteOffClient)
end

function VoteOffClient._progressText(self: Instance): string
	if self._lockedCount == 0 then
		return Copy.ObserverVoted0
	elseif self._lockedCount >= self._totalVoters then
		return Copy.ObserverVotedAll
	end
	local ui = self._ui
	if not ui then
		return ""
	end
	return ui:Format(Copy.ObserverVotedSome, {
		voted = tostring(self._lockedCount),
		total = tostring(self._totalVoters),
	})
end

function VoteOffClient._showProgress(self: Instance)
	local started, ui = self._started, self._ui
	if not started or not ui then
		return
	end
	if started.Role == "Observer" or (not self._voted and self._lockedCount > 0) then
		ui:SetStatus(self:_progressText())
	elseif self._voted then
		ui:SetStatus(if self._lockedCount >= self._totalVoters then Copy.Locked else Copy.WaitingOnVoters)
	else
		ui:SetStatus(if self._phase == "Runoff" then Copy.RunoffPrompt else Copy.Prompt)
	end
end

function VoteOffClient._submit(self: Instance, optionId: string, generation: number)
	local started, ui = self._started, self._ui
	if
		not started
		or not ui
		or started.Role ~= "Participant"
		or (self._phase ~= "Vote" and self._phase ~= "Runoff")
		or self._voted
		or generation ~= self._ballotGeneration
		or workspace:GetServerTimeNow() >= self._voteDeadline
	then
		return
	end
	local targetUserId = self._optionTargets[optionId]
	if targetUserId == nil or targetUserId == Players.LocalPlayer.UserId then
		return
	end
	self._voted = true
	ui:SetOptionsEnabled(false)
	ui:SetStatus(Copy.WaitingOnVoters)
	input:FireServer({ InstanceId = started.InstanceId, Action = "Vote", TargetUserId = targetUserId })
end

function VoteOffClient._showBallot(self: Instance)
	local started, ui = self._started, self._ui
	if not started or not ui then
		return
	end
	self._ballotGeneration += 1
	local generation = self._ballotGeneration
	local options: { EventUi.Option } = {}
	self._optionTargets = {}
	if started.Role == "Participant" and workspace:GetServerTimeNow() < self._voteDeadline then
		for _, card in self._ballotCandidates do
			if card.UserId ~= Players.LocalPlayer.UserId then
				local id = tostring(card.UserId)
				self._optionTargets[id] = card.UserId
				table.insert(options, { Id = id, Label = card.DisplayName })
			end
		end
	end
	if #options > 0 then
		ui:SetOptions(options, function(id)
			self:_submit(id, generation)
		end)
		ui:SetOptionsEnabled(not self._voted)
	else
		ui:SetOptions(nil, nil)
	end
	self:_showProgress()
end

function VoteOffClient._showVote(self: Instance)
	local started, ui = self._started, self._ui
	if not started or not ui or self._phase ~= "Announce" then
		return
	end
	self._phase = "Vote"
	ui:SetCountdown(self._voteDeadline)
	self:_showBallot()
end

function VoteOffClient.Start(self: Instance, payload: Started)
	self:Teardown()
	self._started = payload
	self._phase = "Announce"
	self._candidates = payload.Participants
	self._ballotCandidates = payload.Participants
	self._totalVoters = #payload.Participants
	self._voteDeadline = payload.DecisionDeadline
	self._nextDeadline = payload.DecisionDeadline
	for _, card in payload.Participants do
		self._cardByUserId[card.UserId] = card
	end
	local ui = EventUi.new()
	self._ui = ui
	ui:SetHeader(Copy.Name)
	ui:SetHeadline(ui:Format(Copy.Headline, { count = tostring(#payload.Participants) }))
	ui:SetSubtitle(payload.MartyLine)
	ui:SetStatus(if payload.Role == "Observer" then Copy.ObserverVoted0 else Copy.Prompt)
	ui:SetReveal(nil, nil)
	ui:SetCountdown(payload.AnnounceUntil)
	if workspace:GetServerTimeNow() >= payload.AnnounceUntil then
		self:_showVote()
	else
		self._announceTask = task.delay(payload.AnnounceUntil - workspace:GetServerTimeNow(), function()
			self._announceTask = nil
			self:_showVote()
		end)
	end
end

function VoteOffClient._showReveal(self: Instance, payload: Protocol.RevealedPayload)
	local ui = self._ui
	if not ui then
		return
	end
	local votesByUserId: { [number]: number } = {}
	local totalVotes = 0
	local tally = payload.Tally
	if tally then
		for _, record in tally do
			votesByUserId[record.UserId] = record.Votes
			totalVotes += record.Votes
		end
	end
	local rows: { string } = {}
	for _, card in self._ballotCandidates do
		local votes = votesByUserId[card.UserId]
		if votes ~= nil then
			local row = ui:Format(Copy.TallyRow, { name = card.DisplayName, votes = tostring(votes) })
			table.insert(rows, row)
		end
	end
	local textValue: string
	local eliminatedUserId = payload.EliminatedUserIds[1]
	local eliminatedCard = if eliminatedUserId then self._cardByUserId[eliminatedUserId] else nil
	if payload.Outcome == "Resolved" and eliminatedCard then
		textValue = ui:Format(Copy.Reveal.VotedOut, { eliminated = eliminatedCard.DisplayName })
	elseif totalVotes == 0 then
		textValue = Copy.Reveal.ZeroVotes
	else
		textValue = Copy.Reveal.RunoffTie
	end
	self._phase = "Reveal"
	self._revealed = true
	self._nextDeadline = payload.DisplayUntil
	ui:SetOptions(nil, nil)
	ui:SetStatus("")
	ui:SetReveal(textValue, rows)
	ui:SetCountdown(payload.DisplayUntil)
end

function VoteOffClient.Update(self: Instance, payload: State)
	local ui = self._ui
	if not self._started or not ui then
		return
	end
	if payload.Kind == "Locked" then
		self._lockedCount = payload.LockedCount
		if self._phase == "Vote" or self._phase == "Runoff" then
			self:_showProgress()
		end
	elseif payload.Kind == "Runoff" then
		cancelTask(self._announceTask)
		self._announceTask = nil
		self._phase = "Runoff"
		self._voted = false
		self._lockedCount = 0
		self._ballotCandidates = payload.Candidates
		self._voteDeadline = payload.VoteDeadline
		self._nextDeadline = payload.VoteDeadline
		ui:SetHeadline(ui:Format(Copy.Headline, { count = tostring(#payload.Candidates) }))
		ui:SetSubtitle(Copy.MartyRunoffLine)
		ui:SetCountdown(payload.VoteDeadline)
		self:_showBallot()
	elseif payload.Kind == "Suspense" then
		cancelTask(self._announceTask)
		self._announceTask = nil
		self._phase = "Suspense"
		self._nextDeadline = payload.SuspenseUntil
		ui:SetOptions(nil, nil)
		ui:SetStatus(Copy.Suspense)
		ui:SetCountdown(payload.SuspenseUntil)
	elseif payload.Kind == "Revealed" then
		cancelTask(self._announceTask)
		self._announceTask = nil
		self:_showReveal(payload)
	end
end

function VoteOffClient.NextDeadline(self: Instance): number?
	return self._nextDeadline
end

function VoteOffClient.EnterNeutral(self: Instance)
	local ui = self._ui
	if not ui then
		return
	end
	cancelTask(self._announceTask)
	self._announceTask = nil
	self._phase = "Waiting"
	self._nextDeadline = nil
	ui:SetOptions(nil, nil)
	if not self._revealed then
		ui:SetStatus("")
	end
	ui:SetCountdown(workspace:GetServerTimeNow())
end

function VoteOffClient.Teardown(self: Instance)
	cancelTask(self._announceTask)
	self._announceTask = nil
	if self._ui then
		self._ui:Destroy()
		self._ui = nil
	end
	self._started = nil
	self._phase = "End"
	self._candidates = {}
	self._ballotCandidates = {}
	self._cardByUserId = {}
	self._optionTargets = {}
	self._ballotGeneration += 1
	self._voted = false
	self._lockedCount = 0
	self._totalVoters = 0
	self._revealed = false
	self._voteDeadline = 0
	self._nextDeadline = nil
end

return VoteOffClient
