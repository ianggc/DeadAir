--!strict

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Config = require(ReplicatedStorage.Shared.Config.GameConfig)
local EventProtocol = require(ReplicatedStorage.Shared.Net.EventProtocol)

export type Scope = {
	InstanceId: string,
	IsCancelled: () -> boolean,
	IsActive: () -> boolean,
	ResolveParticipant: (player: Player) -> string?,
	IsEligible: (participantId: string) -> boolean,
	Handler: (participantId: string, payload: EventProtocol.InputPayload) -> (),
}

type Bucket = { Tokens: number, UpdatedAt: number }
local EventNetService = {}
EventNetService.__index = EventNetService

export type Service = typeof(setmetatable(
	{} :: {
		_scope: Scope?,
		_buckets: { [Player]: Bucket },
		_eventState: RemoteEvent,
		_inputConnection: RBXScriptConnection?,
		_removingConnection: RBXScriptConnection?,
	},
	EventNetService
))

local constructed = false

function EventNetService.new(): Service
	assert(RunService:IsServer(), "EventNetService is server-only")
	assert(not constructed, "EventNetService must be constructed once per server")
	local remotes = ReplicatedStorage:FindFirstChild("DeadAirRemotes")
	assert(remotes, "Missing DeadAirRemotes")
	local input = remotes:FindFirstChild("EventInput")
	local state = remotes:FindFirstChild("EventState")
	assert(input and input:IsA("RemoteEvent") and state and state:IsA("RemoteEvent"), "Missing event remotes")
	local self: Service = setmetatable({
		_scope = nil :: Scope?,
		_buckets = {} :: { [Player]: Bucket },
		_eventState = state,
		_inputConnection = nil :: RBXScriptConnection?,
		_removingConnection = nil :: RBXScriptConnection?,
	}, EventNetService)
	constructed = true
	self._inputConnection = input.OnServerEvent:Connect(function(player: Player, payload: unknown)
		self:_receive(player, payload)
	end)
	self._removingConnection = Players.PlayerRemoving:Connect(function(player)
		self._buckets[player] = nil
	end)
	return self
end

function EventNetService._receive(self: Service, player: Player, payload: unknown)
	local input = EventProtocol.ValidateInput(payload)
	if not input then
		return
	end
	local now = os.clock()
	local bucket = self._buckets[player]
	if not bucket then
		bucket = { Tokens = Config.Net.InputBurst, UpdatedAt = now }
		self._buckets[player] = bucket
	end
	bucket.Tokens =
		math.min(Config.Net.InputBurst, bucket.Tokens + (now - bucket.UpdatedAt) * Config.Net.MaxInputsPerSecond)
	bucket.UpdatedAt = now
	if bucket.Tokens < 1 then
		return
	end
	bucket.Tokens -= 1
	local scope = self._scope
	if not scope or scope.IsCancelled() then
		return
	end
	if input.InstanceId ~= scope.InstanceId then
		return
	end
	local id = scope.ResolveParticipant(player)
	if not id or not scope.IsEligible(id) then
		return
	end
	-- RoundManager supplies the already-guarded, non-yielding handler.
	scope.Handler(id, input)
end

function EventNetService.RegisterScope(self: Service, scope: Scope)
	assert(self._scope == nil, "An event network scope is already registered")
	self._scope = scope
end

function EventNetService.ReleaseScope(self: Service, instanceId: string)
	if not self._scope or self._scope.InstanceId ~= instanceId then
		return
	end
	self._scope = nil
	table.clear(self._buckets)
end

function EventNetService.SendTo(self: Service, player: Player, payload: any)
	local scope = self._scope
	if not scope or not scope.IsActive() or payload.InstanceId ~= scope.InstanceId or player.Parent ~= Players then
		return
	end
	self._eventState:FireClient(player, payload)
end

function EventNetService.Broadcast(self: Service, players: { Player }, payload: any)
	for _, player in players do
		self:SendTo(player, payload)
	end
end

return EventNetService
