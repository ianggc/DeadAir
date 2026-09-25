--!strict

local EventClientRouter = require(script.EventClientRouter)
local SplitOrStealClient = require(script.SplitOrStealClient)
local VoteOffClient = require(script.VoteOffClient)

local voteOff = VoteOffClient.new()
local voteOffModule: EventClientRouter.ClientModule = {
	Start = function(_, payload)
		voteOff:Start(payload)
	end,
	Update = function(_, payload)
		voteOff:Update(payload)
	end,
	NextDeadline = function(_)
		return voteOff:NextDeadline()
	end,
	EnterNeutral = function(_)
		voteOff:EnterNeutral()
	end,
	Teardown = function(_)
		voteOff:Teardown()
	end,
}

EventClientRouter.new({ SplitOrSteal = SplitOrStealClient.new() :: any, VoteOff = voteOffModule })
