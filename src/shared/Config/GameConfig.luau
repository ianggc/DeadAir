--!strict

local GameConfig = {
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
