--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Config = require(ReplicatedStorage.Shared.Config.GameConfig)
local EventTypes = require(script.Parent.EventTypes)

local definition: EventTypes.Definition = {
	Id = "DebugEvent",
	MinParticipants = Config.Debug.EventMinimumParticipants,
	StudioOnly = true,
	TimeoutSeconds = Config.Debug.EventTimeoutSeconds,
	Create = function(): EventTypes.Event
		assert(RunService:IsServer() and RunService:IsStudio() and Config.Debug.EnableStudioHarness, "Test-only")
		local cleaned = false
		return {
			Start = function(_, context)
				context.Log("DebugEvent.Start")
			end,
			Run = function(_, context)
				if not context.Wait(Config.Debug.EventDurationSeconds) then
					return
				end
				local ids = context.GetAliveIds()
				-- Sorted test: IDs follow player: IDs, leaving the real player for last.
				local target = ids[#ids]
				if target then
					context.Eliminate(target, "DebugEvent deterministic elimination")
				end
			end,
			Eliminate = function(_, context, participantId, _reason)
				context.Log("DebugEvent.Eliminate " .. participantId)
			end,
			Cleanup = function(_, context)
				if cleaned then
					return
				end
				cleaned = true
				context.Log("DebugEvent.Cleanup")
			end,
		}
	end,
}

return table.freeze(definition)
