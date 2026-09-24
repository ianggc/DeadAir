--!strict

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Copy = require(ReplicatedStorage.Shared.Copy.EventCopy).SplitOrSteal
local Protocol = require(ReplicatedStorage.Shared.Net.EventProtocol)

type Choice = Protocol.Choice
type Card = Protocol.ParticipantCard
export type RevealChoice = { DisplayName: string, Choice: string }

local EventUi = {}
EventUi.__index = EventUi

export type Instance = typeof(setmetatable(
	{} :: {
		_gui: ScreenGui,
		_header: TextLabel,
		_cards: TextLabel,
		_subtitle: TextLabel,
		_status: TextLabel,
		_countdown: TextLabel,
		_reveal: TextLabel,
		_choices: Frame,
		_split: TextButton,
		_steal: TextButton,
		_splitConnection: RBXScriptConnection?,
		_stealConnection: RBXScriptConnection?,
		_countdownConnection: RBXScriptConnection?,
		_deadline: number?,
	},
	EventUi
))

local function label(name: string, parent: GuiObject | ScreenGui, y: number, height: number): TextLabel
	local item = Instance.new("TextLabel")
	item.Name = name
	item.BackgroundTransparency = 1
	item.Size = UDim2.new(1, -24, 0, height)
	item.Position = UDim2.fromOffset(12, y)
	item.TextColor3 = Color3.new(1, 1, 1)
	item.TextScaled = true
	item.TextWrapped = true
	item.Font = Enum.Font.GothamBold
	item.Text = ""
	item.Parent = parent
	return item
end

function EventUi.new(): Instance
	local gui = Instance.new("ScreenGui")
	gui.Name = "DeadAirEventUi"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = false
	gui.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")

	local panel = Instance.new("Frame")
	panel.Name = "EventPanel"
	panel.AnchorPoint = Vector2.new(0.5, 0)
	panel.Position = UDim2.fromScale(0.5, 0.09)
	panel.Size = UDim2.new(0.8, 0, 0, 186)
	panel.BackgroundColor3 = Color3.fromRGB(18, 20, 28)
	panel.BackgroundTransparency = 0.15
	panel.Parent = gui

	local choices = Instance.new("Frame")
	choices.Name = "Choices"
	choices.AnchorPoint = Vector2.new(0.5, 0)
	choices.Position = UDim2.new(0.5, 0, 0, 126)
	choices.Size = UDim2.new(1, -16, 0, 52)
	choices.BackgroundTransparency = 1
	choices.Visible = false
	choices.Parent = panel
	local choiceLimit = Instance.new("UISizeConstraint")
	choiceLimit.MaxSize = Vector2.new(288, 52)
	choiceLimit.Parent = choices
	local function button(name: string, textValue: string, right: boolean): TextButton
		local item = Instance.new("TextButton")
		item.Name = name
		item.Text = textValue
		item.Font = Enum.Font.GothamBold
		item.TextScaled = true
		item.TextColor3 = Color3.new(1, 1, 1)
		item.BackgroundColor3 = Color3.fromRGB(51, 69, 91)
		item.Size = UDim2.new(0.5, -4, 1, 0)
		item.Position = if right then UDim2.new(0.5, 4, 0, 0) else UDim2.fromOffset(0, 0)
		item.Parent = choices
		return item
	end
	local self = setmetatable({
		_gui = gui,
		_header = label("Header", panel, 4, 30),
		_cards = label("Participants", panel, 36, 28),
		_subtitle = label("MartySubtitle", gui, 0, 54),
		_status = label("Status", panel, 66, 28),
		_countdown = label("Countdown", panel, 96, 28),
		_reveal = label("Reveal", panel, 125, 55),
		_choices = choices,
		_split = button("Split", Copy.ChoiceSplit, false),
		_steal = button("Steal", Copy.ChoiceSteal, true),
		_splitConnection = nil :: RBXScriptConnection?,
		_stealConnection = nil :: RBXScriptConnection?,
		_countdownConnection = nil :: RBXScriptConnection?,
		_deadline = nil :: number?,
	}, EventUi)
	self._subtitle.AnchorPoint = Vector2.new(0, 1)
	self._subtitle.Position = UDim2.new(0, 12, 1, -18)
	self._reveal.Visible = false
	return self
end

function EventUi.SetParticipants(self: Instance, cards: { Card })
	local a, b = cards[1], cards[2]
	self._cards.Text = if a and b then self:Format(Copy.ObserverTitle, { a = a.DisplayName, b = b.DisplayName }) else ""
end

function EventUi.SetHeader(self: Instance, eventName: string)
	self._header.Text = eventName
end

function EventUi.SetSubtitle(self: Instance, value: string)
	self._subtitle.Text = value
end

function EventUi.SetStatus(self: Instance, value: string)
	self._status.Text = value
end

function EventUi.SetCountdown(self: Instance, deadline: number?)
	self._deadline = deadline
	if self._countdownConnection then
		self._countdownConnection:Disconnect()
		self._countdownConnection = nil
	end
	if deadline == nil then
		self._countdown.Text = ""
		return
	end
	local function render()
		self._countdown.Text = tostring(math.ceil(math.max(0, deadline - workspace:GetServerTimeNow())))
	end
	render()
	self._countdownConnection = RunService.RenderStepped:Connect(render)
end

function EventUi.SetChoices(self: Instance, handler: ((Choice) -> ())?)
	if self._splitConnection then
		self._splitConnection:Disconnect()
		self._splitConnection = nil
	end
	if self._stealConnection then
		self._stealConnection:Disconnect()
		self._stealConnection = nil
	end
	self._choices.Visible = handler ~= nil
	if handler then
		self._splitConnection = self._split.MouseButton1Click:Connect(function()
			handler("Split")
		end)
		self._stealConnection = self._steal.MouseButton1Click:Connect(function()
			handler("Steal")
		end)
	end
end

function EventUi.SetChoicesEnabled(self: Instance, enabled: boolean)
	for _, button in { self._split, self._steal } do
		button.Active = enabled
		button.Interactable = enabled
		button.AutoButtonColor = enabled
		button.BackgroundTransparency = if enabled then 0 else 0.55
	end
end

function EventUi.SetReveal(self: Instance, value: string?, choices: { RevealChoice }?)
	self._reveal.Visible = value ~= nil
	if value == nil then
		self._reveal.Text = ""
		return
	end
	local lines = { value }
	if choices then
		for _, item in choices do
			table.insert(lines, item.DisplayName .. ": " .. item.Choice)
		end
	end
	self._reveal.Text = table.concat(lines, "\n")
end

function EventUi.Format(_self: Instance, template: string, values: { [string]: string }): string
	return string.gsub(template, "{(%w+)}", function(key)
		return values[key] or "{" .. key .. "}"
	end)
end

function EventUi.Destroy(self: Instance)
	self:SetCountdown(nil)
	self:SetChoices(nil)
	self._gui:Destroy()
end

return EventUi
