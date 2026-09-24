--!strict

local EventClientRouter = require(script.EventClientRouter)
local SplitOrStealClient = require(script.SplitOrStealClient)

EventClientRouter.new({ SplitOrSteal = SplitOrStealClient.new() :: any })
