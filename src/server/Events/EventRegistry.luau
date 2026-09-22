--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Config = require(ReplicatedStorage.Shared.Config.GameConfig)
local EventTypes = require(script.Parent.EventTypes)

local EventRegistry = {}
EventRegistry.__index = EventRegistry

export type Registry = typeof(setmetatable(
	{} :: {
		_definitions: { [string]: EventTypes.Definition },
		_studioHarness: boolean,
	},
	EventRegistry
))

function EventRegistry.new(studioHarness: boolean?): Registry
	assert(RunService:IsServer(), "EventRegistry is server-only")
	if studioHarness then
		assert(RunService:IsStudio() and Config.Debug.EnableStudioHarness, "Studio harness is disabled")
	end
	return setmetatable({
		_definitions = {} :: { [string]: EventTypes.Definition },
		_studioHarness = studioHarness == true,
	}, EventRegistry)
end

function EventRegistry.IsStudioHarness(self: Registry): boolean
	return self._studioHarness and RunService:IsStudio() and Config.Debug.EnableStudioHarness
end

function EventRegistry.Register(self: Registry, definition: EventTypes.Definition)
	assert(type(definition.Id) == "string" and definition.Id ~= "", "Event needs an ID")
	assert(not self._definitions[definition.Id], "Duplicate event ID")
	assert(type(definition.Create) == "function", "Event needs a factory")
	assert(definition.MinParticipants >= 1, "Invalid minimum participant count")
	local timeout = definition.TimeoutSeconds
	assert(definition.StudioOnly or timeout ~= nil, "Production events require TimeoutSeconds")
	assert(timeout == nil or (timeout > 0 and timeout < math.huge), "Event timeout must be finite and positive")
	assert(not definition.StudioOnly or self:IsStudioHarness(), "Studio-only event requires explicit harness")
	self._definitions[definition.Id] = table.freeze(table.clone(definition))
end

function EventRegistry.GetEligible(
	self: Registry,
	previousEventId: string?,
	participantCount: number
): { EventTypes.Definition }
	local eligible: { EventTypes.Definition } = {}
	local previous: EventTypes.Definition? = nil
	for _, definition in self._definitions do
		if participantCount >= definition.MinParticipants and (not definition.StudioOnly or self:IsStudioHarness()) then
			if definition.Id == previousEventId then
				previous = definition
			else
				table.insert(eligible, definition)
			end
		end
	end
	-- A repeat is a last resort only when no other eligible event can continue the match.
	if #eligible == 0 and previous then
		table.insert(eligible, previous)
	end
	table.sort(eligible, function(a, b)
		return a.Id < b.Id
	end)
	return eligible
end

function EventRegistry.Select(
	self: Registry,
	previousEventId: string?,
	participantCount: number,
	random: Random
): EventTypes.Definition?
	local eligible = self:GetEligible(previousEventId, participantCount)
	if #eligible == 0 then
		return nil
	end
	return eligible[random:NextInteger(1, #eligible)]
end

return EventRegistry
