--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")
local Copy = require(ReplicatedStorage.Shared.Copy.EventCopy).SplitOrSteal
local Protocol = require(ReplicatedStorage.Shared.Net.EventProtocol)
local EventUi = require(script.Parent.Ui.EventUi)

type Choice = Protocol.Choice
type Started = Protocol.StartedPayload
type State = Protocol.StatePayload
type Phase = "Announce" | "Decision" | "Suspense" | "Reveal" | "Waiting" | "End"

local input = ReplicatedStorage.DeadAirRemotes.EventInput :: RemoteEvent
local SplitOrStealClient = {}
SplitOrStealClient.__index = SplitOrStealClient

export type Instance = typeof(setmetatable(
	{} :: {
		_ui: EventUi.Instance?,
		_started: Started?,
		_phase: Phase,
		_submitted: boolean,
		_revealed: boolean,
		_lockedCount: number,
		_nextDeadline: number?,
		_announceTask: thread?,
	},
	SplitOrStealClient
))

local function cancelTask(worker: thread?)
	if worker and coroutine.status(worker) ~= "dead" then
		task.cancel(worker)
	end
end

local function isDeciding(self: Instance): boolean
	return self._phase == "Decision"
end

local function observerLockText(count: number): string
	if count == 2 then
		return Copy.ObserverLocked2
	elseif count == 1 then
		return Copy.ObserverLocked1
	end
	return Copy.ObserverLocked0
end

function SplitOrStealClient.new(): Instance
	return setmetatable({
		_ui = nil :: EventUi.Instance?,
		_started = nil :: Started?,
		_phase = "End" :: Phase,
		_submitted = false,
		_revealed = false,
		_lockedCount = 0,
		_nextDeadline = nil :: number?,
		_announceTask = nil :: thread?,
	}, SplitOrStealClient)
end

function SplitOrStealClient._showDecision(self: Instance)
	local started, ui = self._started, self._ui
	if not started or not ui or self._phase ~= "Announce" then
		return
	end
	self._phase = "Decision"
	ui:SetCountdown(started.DecisionDeadline)
	if started.Role == "Participant" then
		local opponent: Protocol.ParticipantCard? = nil
		for _, card in started.Participants do
			if card.UserId ~= Players.LocalPlayer.UserId then
				opponent = card
				break
			end
		end
		ui:SetStatus(if self._lockedCount == 2 then Copy.Locked else Copy.Prompt)
		ui:SetOptions({
			{ Id = "Split", Label = Copy.ChoiceSplit },
			{ Id = "Steal", Label = Copy.ChoiceSteal },
		}, function(id: string)
			if id ~= "Split" and id ~= "Steal" then
				return
			end
			local expired = workspace:GetServerTimeNow() >= started.DecisionDeadline
			if not isDeciding(self) or self._submitted or expired then
				return
			end
			self._submitted = true
			ui:SetOptionsEnabled(false)
			if opponent then
				ui:SetStatus(ui:Format(Copy.WaitingOnOpponent, { opponent = opponent.DisplayName }))
			end
			input:FireServer({ InstanceId = started.InstanceId, Action = "Choose", Choice = id })
		end)
		ui:SetOptionsEnabled(not self._submitted and workspace:GetServerTimeNow() < started.DecisionDeadline)
	else
		ui:SetOptions(nil, nil)
		ui:SetStatus(observerLockText(self._lockedCount))
	end
end

function SplitOrStealClient.Start(self: Instance, payload: Started)
	self:Teardown()
	self._started = payload
	self._phase = "Announce"
	-- Announce advances locally; the server decision deadline is the next watchdog boundary.
	self._nextDeadline = payload.DecisionDeadline
	local ui = EventUi.new()
	self._ui = ui
	ui:SetHeader(Copy.Name)
	local a, b = payload.Participants[1], payload.Participants[2]
	ui:SetHeadline(if a and b then ui:Format(Copy.ObserverTitle, { a = a.DisplayName, b = b.DisplayName }) else "")
	ui:SetSubtitle(payload.MartyLine)
	ui:SetStatus("")
	ui:SetReveal(nil, nil)
	ui:SetCountdown(payload.AnnounceUntil)
	if workspace:GetServerTimeNow() >= payload.AnnounceUntil then
		self:_showDecision()
	else
		self._announceTask = task.delay(payload.AnnounceUntil - workspace:GetServerTimeNow(), function()
			self._announceTask = nil
			self:_showDecision()
		end)
	end
end

local function choiceFor(records: { Protocol.ChoiceRecord }?, userId: number): Choice?
	if records then
		for _, record in records do
			if record.UserId == userId then
				return record.Choice
			end
		end
	end
	return nil
end

function SplitOrStealClient._showReveal(self: Instance, payload: Protocol.RevealedPayload)
	local started, ui = self._started, self._ui
	if not started or not ui then
		return
	end
	local a, b = started.Participants[1], started.Participants[2]
	if not a or not b then
		return
	end
	local textValue: string
	local rows: { string }? = nil
	if payload.Outcome == "NoContest" then
		textValue = Copy.Reveal.NoContest
	elseif payload.Outcome == "Forfeit" then
		local absentId = payload.AbsentUserIds[1]
		local absent = if a.UserId == absentId then a else b
		local survivor = if absent == a then b else a
		textValue = ui:Format(Copy.Reveal.Forfeit, {
			absent = absent.DisplayName,
			survivor = survivor.DisplayName,
		})
	else
		local choiceA = choiceFor(payload.Choices, a.UserId)
		local choiceB = choiceFor(payload.Choices, b.UserId)
		if not choiceA or not choiceB then
			return
		end
		rows = {
			a.DisplayName .. ": " .. (if choiceA == "Split" then Copy.ChoiceSplit else Copy.ChoiceSteal),
			b.DisplayName .. ": " .. (if choiceB == "Split" then Copy.ChoiceSplit else Copy.ChoiceSteal),
		}
		if choiceA == "Split" and choiceB == "Split" then
			textValue = Copy.Reveal.SplitSplit
		elseif choiceA == "Steal" and choiceB == "Steal" then
			textValue = Copy.Reveal.StealSteal
		else
			local stealer = if choiceA == "Steal" then a else b
			local splitter = if stealer == a then b else a
			textValue = ui:Format(Copy.Reveal.SplitSteal, {
				stealer = stealer.DisplayName,
				splitter = splitter.DisplayName,
			})
		end
	end
	self._phase = "Reveal"
	self._revealed = true
	self._nextDeadline = payload.DisplayUntil
	ui:SetOptions(nil, nil)
	ui:SetStatus("")
	ui:SetReveal(textValue, rows)
	ui:SetCountdown(payload.DisplayUntil)
end

function SplitOrStealClient.Update(self: Instance, payload: State)
	local started, ui = self._started, self._ui
	if not started or not ui then
		return
	end
	if payload.Kind == "Locked" then
		self._lockedCount = payload.LockedCount
		if self._phase == "Decision" then
			if started.Role == "Observer" then
				ui:SetStatus(observerLockText(payload.LockedCount))
			elseif payload.LockedCount == 2 then
				ui:SetStatus(Copy.Locked)
			end
		end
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

function SplitOrStealClient.EnterNeutral(self: Instance)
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

function SplitOrStealClient.NextDeadline(self: Instance): number?
	return self._nextDeadline
end

function SplitOrStealClient.Teardown(self: Instance)
	cancelTask(self._announceTask)
	self._announceTask = nil
	if self._ui then
		self._ui:Destroy()
		self._ui = nil
	end
	self._started = nil
	self._phase = "End"
	self._submitted = false
	self._revealed = false
	self._lockedCount = 0
	self._nextDeadline = nil
end

return SplitOrStealClient
