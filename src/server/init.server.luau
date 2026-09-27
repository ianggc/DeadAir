--!strict

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Config = require(ReplicatedStorage:WaitForChild("Shared").Config.GameConfig)

if RunService:IsStudio() and Config.Debug.EnableStudioHarness then
	local Harness = require(script.Debug.StudioTestHarness)
	task.spawn(Harness.RunScenario, Config.Debug.Scenario)
else
	local PlayerStateService = require(script.Services.PlayerStateService)
	local MatchStateService = require(script.Services.MatchStateService)
	local EventNetService = require(script.Services.EventNetService)
	local EventRegistry = require(script.Events.EventRegistry)
	local SplitOrSteal = require(script.Events.SplitOrSteal)
	local VoteOff = require(script.Events.VoteOff)
	local RoundManager = require(script.RoundManager)
	local playerState = PlayerStateService.new()
	local matchState = MatchStateService.new()
	local registry = EventRegistry.new()
	registry:Register(SplitOrSteal)
	registry:Register(VoteOff)
	local net = EventNetService.new()
	local manager = RoundManager.new(playerState, matchState, registry, net)

	Players.PlayerAdded:Connect(function(player)
		playerState:AddPlayer(player)
	end)
	Players.PlayerRemoving:Connect(function(player)
		playerState:RemovePlayer(player)
	end)
	for _, player in Players:GetPlayers() do
		playerState:AddPlayer(player)
	end
	manager:Start()
	game:BindToClose(function()
		manager:Stop("Server closing")
	end)
end
