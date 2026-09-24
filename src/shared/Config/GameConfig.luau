--!strict

local splitOrSteal = {
	MinParticipants = 2,
	ParticipantCount = 2,
	AnnounceSeconds = 3,
	DecisionSeconds = 12,
	SuspenseSeconds = 2,
	RevealSeconds = 4,
	TimeoutBufferSeconds = 5,
}
splitOrSteal.TimeoutSeconds = splitOrSteal.AnnounceSeconds
	+ splitOrSteal.DecisionSeconds
	+ splitOrSteal.SuspenseSeconds
	+ splitOrSteal.RevealSeconds
	+ splitOrSteal.TimeoutBufferSeconds

local debugSplitOrSteal = {
	AnnounceSeconds = 0.25,
	DecisionSeconds = 2,
	SuspenseSeconds = 0.25,
	RevealSeconds = 0.25,
	TimeoutBufferSeconds = 2.25,
}
debugSplitOrSteal.TimeoutSeconds = debugSplitOrSteal.AnnounceSeconds
	+ debugSplitOrSteal.DecisionSeconds
	+ debugSplitOrSteal.SuspenseSeconds
	+ debugSplitOrSteal.RevealSeconds
	+ debugSplitOrSteal.TimeoutBufferSeconds

local voteOff = {
	MinParticipants = 5,
	AnnounceSeconds = 3,
	VoteSeconds = 15,
	RunoffSeconds = 10,
	SuspenseSeconds = 2,
	RevealSeconds = 5,
	TimeoutBufferSeconds = 5,
}
voteOff.TimeoutSeconds = voteOff.AnnounceSeconds
	+ voteOff.VoteSeconds
	+ voteOff.RunoffSeconds
	+ voteOff.SuspenseSeconds
	+ voteOff.RevealSeconds
	+ voteOff.TimeoutBufferSeconds

local debugVoteOff = {
	AnnounceSeconds = 0.25,
	VoteSeconds = 2,
	RunoffSeconds = 1.5,
	SuspenseSeconds = 0.25,
	RevealSeconds = 0.25,
	TimeoutBufferSeconds = 2.25,
}
debugVoteOff.TimeoutSeconds = debugVoteOff.AnnounceSeconds
	+ debugVoteOff.VoteSeconds
	+ debugVoteOff.RunoffSeconds
	+ debugVoteOff.SuspenseSeconds
	+ debugVoteOff.RevealSeconds
	+ debugVoteOff.TimeoutBufferSeconds

local GameConfig = {
	Net = table.freeze({
		MaxInputsPerSecond = 5,
		InputBurst = 5,
		MaxInstanceIdLength = 64,
		-- Slack past a phase deadline before the client drops to its neutral waiting state.
		-- Presentation only; it never resolves an outcome.
		ClientWatchdogSeconds = 2,
	}),
	Events = table.freeze({
		SplitOrSteal = table.freeze(splitOrSteal),
		VoteOff = table.freeze(voteOff),
	}),
	Match = table.freeze({
		MinimumPlayers = 6,
		CountdownSeconds = 30,
		-- Presentation timings are undecided; the foundation has no presentation pauses.
		StageDelaySeconds = 0,
		ActivePollSeconds = 0.05,
		IdlePollSeconds = 0.5,
		RecoveryRetrySeconds = 1,
	}),
	MatchState = table.freeze({
		WaitingForPlayers = "WaitingForPlayers" :: "WaitingForPlayers",
		Countdown = "Countdown" :: "Countdown",
		Intro = "Intro" :: "Intro",
		EventStarting = "EventStarting" :: "EventStarting",
		EventActive = "EventActive" :: "EventActive",
		EventEnding = "EventEnding" :: "EventEnding",
		CheckWinner = "CheckWinner" :: "CheckWinner",
		MatchEnding = "MatchEnding" :: "MatchEnding",
		Reset = "Reset" :: "Reset",
	}),
	PlayerState = table.freeze({
		Waiting = "Waiting" :: "Waiting",
		Alive = "Alive" :: "Alive",
		Eliminated = "Eliminated" :: "Eliminated",
		Spectating = "Spectating" :: "Spectating",
		Revived = "Revived" :: "Revived", -- Reserved; no revive mechanic in Milestone 1.
	}),
	Debug = table.freeze({
		SplitOrSteal = table.freeze(debugSplitOrSteal),
		VoteOff = table.freeze(debugVoteOff),
		EnableStudioHarness = false,
		Scenario = "All",
		CountdownSeconds = 3,
		StageDelaySeconds = 0.5,
		EventDurationSeconds = 1,
		EventMinimumParticipants = 2,
		EventTimeoutSeconds = 10, -- DebugEvent/test fixtures only.
		ScenarioTimeoutSeconds = 45,
		PlayerWaitTimeoutSeconds = 30,
		CompletedMatchCount = 2,
		RandomSeed = 1,
	}),
}

return table.freeze(GameConfig)
