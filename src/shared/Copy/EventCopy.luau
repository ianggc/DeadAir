--!strict

-- Canonical Milestone 2 copy, transcribed from MILESTONE_2_BUILD_SPEC.md §4.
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
}

return table.freeze(EventCopy)
