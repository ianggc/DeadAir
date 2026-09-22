--!strict

export type MatchState =
	"WaitingForPlayers"
	| "Countdown"
	| "Intro"
	| "EventStarting"
	| "EventActive"
	| "EventEnding"
	| "CheckWinner"
	| "MatchEnding"
	| "Reset"

export type PlayerState = "Waiting" | "Alive" | "Eliminated" | "Spectating" | "Revived"
export type ParticipantId = string
export type ParticipantSnapshot = {
	Id: ParticipantId,
	Name: string,
	UserId: number?,
	Simulated: boolean,
	State: PlayerState,
	InMatch: boolean,
	EliminationReason: string?,
}
export type MatchResult = {
	Kind: "Winner" | "NoWinner" | "Aborted",
	WinnerId: ParticipantId?,
	Reason: string?,
}
export type MatchSnapshot = {
	State: MatchState,
	MatchId: number,
	Round: number,
	EventId: string?,
	Deadline: number?, -- Absolute workspace:GetServerTimeNow() timestamp; never an os.clock() value.
	Result: MatchResult?,
}

export type MatchTransition = {
	Round: number?,
	EventId: string?,
	ClearEventId: boolean?, -- Explicit clearing; omitted EventId otherwise preserves the current event.
	Deadline: number?,
	Result: MatchResult?,
}

return table.freeze({})
