--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Config = require(ReplicatedStorage.Shared.Config.GameConfig)

export type ClientModule = {
	Start: (self: any, payload: any) -> (),
	Update: (self: any, payload: any) -> (),
	EnterNeutral: (self: any) -> (),
	Teardown: (self: any) -> (),
}

local EventClientRouter = {}
EventClientRouter.__index = EventClientRouter

export type Instance = typeof(setmetatable(
	{} :: {
		_registry: { [string]: ClientModule },
		_activeInstanceId: string?,
		_activeModule: ClientModule?,
		_watchdogDeadline: number?,
		_watchdogTask: thread?,
		_connection: RBXScriptConnection?,
	},
	EventClientRouter
))

local function cancelTask(worker: thread?)
	if worker and coroutine.status(worker) ~= "dead" then
		task.cancel(worker)
	end
end

function EventClientRouter.new(registry: { [string]: ClientModule }): Instance
	local self = setmetatable({
		_registry = registry,
		_activeInstanceId = nil :: string?,
		_activeModule = nil :: ClientModule?,
		_watchdogDeadline = nil :: number?,
		_watchdogTask = nil :: thread?,
		_connection = nil :: RBXScriptConnection?,
	}, EventClientRouter)
	self._connection = (ReplicatedStorage.DeadAirRemotes.EventState :: RemoteEvent).OnClientEvent:Connect(
		function(payload)
			self:_receive(payload)
		end
	)
	return self
end

function EventClientRouter._cancelWatchdog(self: Instance)
	cancelTask(self._watchdogTask)
	self._watchdogTask = nil
end

function EventClientRouter._armWatchdog(self: Instance, deadline: number?)
	self:_cancelWatchdog()
	self._watchdogDeadline = deadline
	if deadline == nil then
		return
	end
	local instanceId = self._activeInstanceId
	self._watchdogTask = task.delay(
		math.max(0, deadline + Config.Net.ClientWatchdogSeconds - workspace:GetServerTimeNow()),
		function()
			self._watchdogTask = nil
			if self._activeInstanceId == instanceId and self._activeModule then
				self._activeModule:EnterNeutral()
			end
		end
	)
end

function EventClientRouter._clear(self: Instance)
	self:_cancelWatchdog()
	self._watchdogDeadline = nil
	if self._activeModule then
		self._activeModule:Teardown()
	end
	self._activeModule = nil
	self._activeInstanceId = nil
end

function EventClientRouter._receive(self: Instance, rawPayload: unknown)
	if type(rawPayload) ~= "table" then
		return
	end
	local payload = rawPayload :: { [string]: any }
	if type(payload.Kind) ~= "string" or type(payload.InstanceId) ~= "string" or type(payload.EventId) ~= "string" then
		return
	end
	if payload.Kind == "Started" then
		local module = self._registry[payload.EventId]
		if not module then
			return
		end
		self:_clear()
		self._activeInstanceId = payload.InstanceId
		self._activeModule = module
		module:Start(payload)
		self:_armWatchdog(if type(payload.DecisionDeadline) == "number" then payload.DecisionDeadline else nil)
		return
	end
	if payload.InstanceId ~= self._activeInstanceId or not self._activeModule then
		return
	end
	if
		payload.Kind ~= "Locked"
		and payload.Kind ~= "Suspense"
		and payload.Kind ~= "Revealed"
		and payload.Kind ~= "Ended"
	then
		return
	end
	if payload.Kind == "Ended" then
		self:_clear()
		return
	end
	local deadline = self._watchdogDeadline
	if payload.Kind == "Suspense" and type(payload.SuspenseUntil) == "number" then
		deadline = payload.SuspenseUntil
	elseif payload.Kind == "Revealed" and type(payload.DisplayUntil) == "number" then
		deadline = payload.DisplayUntil
	end
	self:_cancelWatchdog()
	self._activeModule:Update(payload)
	self:_armWatchdog(deadline)
end

function EventClientRouter.Teardown(self: Instance)
	self:_clear()
	if self._connection then
		self._connection:Disconnect()
		self._connection = nil
	end
end

return EventClientRouter
