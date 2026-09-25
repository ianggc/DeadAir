--!strict

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

export type Option = { Id: string, Label: string }

local ROW_HEIGHT = 52
local ROW_GAP = 4
local MAX_OPTIONS_HEIGHT = 220

local EventUi = {}
EventUi.__index = EventUi

export type Instance = typeof(setmetatable(
	{} :: {
		_gui: ScreenGui,
		_panel: Frame,
		_header: TextLabel,
		_headline: TextLabel,
		_subtitle: TextLabel,
		_status: TextLabel,
		_countdown: TextLabel,
		_reveal: TextLabel,
		_options: ScrollingFrame,
		_optionButtons: { TextButton },
		_optionConnections: { RBXScriptConnection },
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

	local options = Instance.new("ScrollingFrame")
	options.Name = "Options"
	options.AnchorPoint = Vector2.new(0.5, 0)
	options.Position = UDim2.new(0.5, 0, 0, 126)
	options.Size = UDim2.new(1, -16, 0, 0)
	options.CanvasSize = UDim2.fromOffset(0, 0)
	options.ScrollBarThickness = 6
	options.BackgroundTransparency = 1
	options.BorderSizePixel = 0
	options.Visible = false
	options.Parent = panel
	local optionLimit = Instance.new("UISizeConstraint")
	optionLimit.MaxSize = Vector2.new(288, MAX_OPTIONS_HEIGHT)
	optionLimit.Parent = options

	local self = setmetatable({
		_gui = gui,
		_panel = panel,
		_header = label("Header", panel, 4, 30),
		_headline = label("Headline", panel, 36, 28),
		_subtitle = label("MartySubtitle", gui, 0, 54),
		_status = label("Status", panel, 66, 28),
		_countdown = label("Countdown", panel, 96, 28),
		_reveal = label("Reveal", panel, 125, 55),
		_options = options,
		_optionButtons = {} :: { TextButton },
		_optionConnections = {} :: { RBXScriptConnection },
		_countdownConnection = nil :: RBXScriptConnection?,
		_deadline = nil :: number?,
	}, EventUi)
	self._subtitle.AnchorPoint = Vector2.new(0, 1)
	self._subtitle.Position = UDim2.new(0, 12, 1, -18)
	self._reveal.Visible = false
	return self
end

function EventUi.SetHeader(self: Instance, eventName: string)
	self._header.Text = eventName
end

function EventUi.SetHeadline(self: Instance, value: string)
	self._headline.Text = value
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

function EventUi.SetOptions(self: Instance, optionList: { Option }?, handler: ((id: string) -> ())?)
	for _, connection in self._optionConnections do
		connection:Disconnect()
	end
	for _, button in self._optionButtons do
		button:Destroy()
	end
	table.clear(self._optionConnections)
	table.clear(self._optionButtons)

	local count = if optionList then #optionList else 0
	local contentHeight = if count > 0 then count * ROW_HEIGHT + (count - 1) * ROW_GAP else 0
	local visibleHeight = math.min(contentHeight, MAX_OPTIONS_HEIGHT)
	self._options.Visible = count > 0
	self._options.Size = UDim2.new(1, -16, 0, visibleHeight)
	self._options.CanvasSize = UDim2.fromOffset(0, contentHeight)
	self._options.CanvasPosition = Vector2.zero
	self._panel.Size = UDim2.new(0.8, 0, 0, if count > 0 then 134 + visibleHeight else 186)
	if not optionList then
		return
	end

	for index, option in optionList do
		local button = Instance.new("TextButton")
		button.Name = "Option" .. tostring(index)
		button.Text = option.Label
		button.Font = Enum.Font.GothamBold
		button.TextScaled = true
		button.TextColor3 = Color3.new(1, 1, 1)
		button.BackgroundColor3 = Color3.fromRGB(51, 69, 91)
		button.Size = UDim2.new(1, -8, 0, ROW_HEIGHT)
		button.Position = UDim2.fromOffset(0, (index - 1) * (ROW_HEIGHT + ROW_GAP))
		button.Parent = self._options
		table.insert(self._optionButtons, button)
		if handler then
			local id = option.Id
			table.insert(
				self._optionConnections,
				button.MouseButton1Click:Connect(function()
					handler(id)
				end)
			)
		end
	end
	self:SetOptionsEnabled(handler ~= nil)
end

function EventUi.SetOptionsEnabled(self: Instance, enabled: boolean)
	for _, button in self._optionButtons do
		button.Active = enabled
		button.Interactable = enabled
		button.AutoButtonColor = enabled
		button.BackgroundTransparency = if enabled then 0 else 0.55
	end
end

function EventUi.SetReveal(self: Instance, value: string?, rows: { string }?)
	self._reveal.Visible = value ~= nil
	if value == nil then
		self._reveal.Text = ""
		return
	end
	local lines = { value }
	if rows then
		for _, row in rows do
			table.insert(lines, row)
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
	self:SetOptions(nil, nil)
	self._gui:Destroy()
end

return EventUi
