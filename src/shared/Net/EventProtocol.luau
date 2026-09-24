--!strict

local Config = require(script.Parent.Parent.Config.GameConfig)

export type Kind = "Started" | "Locked" | "Suspense" | "Revealed" | "Runoff" | "Ended"
export type Choice = "Split" | "Steal"
export type Action = "Choose" | "Vote"
export type Role = "Participant" | "Observer"
export type Outcome = "Resolved" | "Forfeit" | "NoContest"

export type ParticipantCard = { UserId: number, DisplayName: string }
-- Identity travels in the record, never as a table key: Roblox coerces every key to a
-- string across a RemoteEvent, while numbers inside arrays survive intact.
export type ChoiceRecord = { UserId: number, Choice: Choice }
-- Aggregate totals name candidates, never voters or individual ballots.
export type VoteRecord = { UserId: number, Votes: number }
export type Header = {
	Kind: Kind,
	EventId: string,
	InstanceId: string,
	MatchId: number,
	Round: number,
}

-- All phase timestamps are absolute workspace:GetServerTimeNow() values.
export type StartedPayload = Header & {
	Kind: "Started",
	Role: Role,
	Participants: { ParticipantCard }, -- The event's candidate set, ordered by participant id.
	AnnounceUntil: number,
	DecisionDeadline: number,
	MartyLine: string,
}
export type LockedPayload = Header & {
	Kind: "Locked",
	LockedCount: number, -- Anonymous progress; never identifies a contestant or input.
}
export type SuspensePayload = Header & {
	Kind: "Suspense",
	SuspenseUntil: number,
}
export type RevealedPayload = Header & {
	Kind: "Revealed",
	Outcome: Outcome,
	Choices: { ChoiceRecord }?, -- Present only for Resolved; one record per selected contestant.
	Tally: { VoteRecord }?, -- Aggregate candidate totals only; never individual ballots.
	AbsentUserIds: { number },
	EliminatedUserIds: { number },
	DisplayUntil: number,
}
export type RunoffPayload = Header & {
	Kind: "Runoff",
	Candidates: { ParticipantCard },
	VoteDeadline: number,
}
export type EndedPayload = Header & { Kind: "Ended" }
export type StatePayload =
	StartedPayload
	| LockedPayload
	| SuspensePayload
	| RevealedPayload
	| RunoffPayload
	| EndedPayload

export type ChooseInput = {
	InstanceId: string,
	Action: "Choose",
	Choice: Choice,
}
export type VoteInput = {
	InstanceId: string,
	Action: "Vote",
	TargetUserId: number,
}
export type InputPayload = ChooseInput | VoteInput

local EventProtocol = {
	Kind = table.freeze({
		Started = "Started" :: "Started",
		Locked = "Locked" :: "Locked",
		Suspense = "Suspense" :: "Suspense",
		Revealed = "Revealed" :: "Revealed",
		Runoff = "Runoff" :: "Runoff",
		Ended = "Ended" :: "Ended",
	}),
}

function EventProtocol.ValidateInput(payload: unknown): InputPayload?
	if type(payload) ~= "table" then
		return nil
	end
	-- Read only wire fields, without traversal or invoking table metamethods.
	local fields = payload :: { [string]: unknown }
	local instanceId = rawget(fields, "InstanceId")
	local action = rawget(fields, "Action")
	if type(instanceId) ~= "string" or #instanceId < 1 or #instanceId > Config.Net.MaxInstanceIdLength then
		return nil
	end
	if action == "Choose" then
		local choice = rawget(fields, "Choice")
		if choice ~= "Split" and choice ~= "Steal" then
			return nil
		end
		return {
			InstanceId = instanceId,
			Action = "Choose",
			Choice = choice,
		}
	elseif action == "Vote" then
		local targetUserId = rawget(fields, "TargetUserId")
		if
			type(targetUserId) ~= "number"
			or targetUserId ~= targetUserId
			or targetUserId == math.huge
			or targetUserId == -math.huge
			or targetUserId % 1 ~= 0
		then
			return nil
		end
		return {
			InstanceId = instanceId,
			Action = "Vote",
			TargetUserId = targetUserId,
		}
	end
	return nil
end

return table.freeze(EventProtocol)
