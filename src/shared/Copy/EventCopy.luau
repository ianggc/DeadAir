--!strict

-- Canonical event copy, transcribed from the approved milestone build specs.
local EventCopy = {
	SplitOrSteal = table.freeze({
		Name = "Split or Steal",
		MartyLine = "Two contestants, one very simple choice. Split together and you both stay. Steal from a splitter and they're out. Steal from a stealer and you're both out. Twelve seconds — do try to look like you're enjoying it.",

		ChoiceSplit = "SPLIT",
		ChoiceSteal = "STEAL",
		Prompt = "Your choice stays hidden until the reveal.",
		Locked = "Locked in.",
		WaitingOnOpponent = "Waiting on {opponent}…",

		ObserverTitle = "{a} vs {b}",
		ObserverLocked0 = "Nobody has committed yet.",
		ObserverLocked1 = "1 of 2 locked in.",
		ObserverLocked2 = "Both locked in.",

		Suspense = "Let's see what you're made of.",
		Reveal = table.freeze({
			SplitSplit = "Split and split. Everyone stays. Isn't that lovely.",
			SplitSteal = "{stealer} steals. {splitter} is eliminated.",
			StealSteal = "Both of you. Greedy. Both of you are eliminated.",
			Forfeit = "{absent} has dropped out. {survivor} stays in the game.",
			NoContest = "Well. That's awkward. Nobody left to play — we'll move on.",
		}),
		EliminationReasons = table.freeze({
			SplitAgainstSteal = "Split or Steal — split against a steal",
			MutualSteal = "Split or Steal — mutual steal",
		}),
	}),
	VoteOff = table.freeze({
		Name = "Vote-Off",
		MartyLine = "Everyone gets one name. Not your own, and no one sees your ballot. Whoever collects the most votes is eliminated. Fifteen seconds. Choose carefully.",
		MartyRunoffLine = "A tie. How democratic. Tied names only, ten seconds, same rules — and still not your own.",

		Prompt = "Your ballot stays hidden until the reveal.",
		WaitingOnVoters = "Waiting on the other ballots…",
		Locked = "Every ballot is in.",
		RunoffPrompt = "Runoff. Choose one of the tied names.",

		Headline = "{count} on the ballot",
		ObserverVoted0 = "No ballots yet.",
		ObserverVotedSome = "{voted} of {total} have voted.",
		ObserverVotedAll = "Every ballot is in.",
		TallyRow = "{name} — {votes}",

		Suspense = "Let's see whose name came up.",
		Reveal = table.freeze({
			VotedOut = "The votes are in, and they are not kind. {eliminated} is eliminated.",
			ZeroVotes = "Not a single ballot. Nobody is eliminated — we'll move on.",
			RunoffTie = "Still tied. No decision, so nobody is eliminated — we'll move on.",
		}),
		EliminationReasons = table.freeze({
			VotedOut = "Vote-Off — voted out",
		}),
	}),
}

return table.freeze(EventCopy)
