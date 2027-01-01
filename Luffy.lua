-- WindUI + guaranteed visible panel + FOV drag/lock + TeamCheck + Wall Check + ESP (no exploit/aimbot bypass logic)
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local CoreGui = game:GetService("CoreGui")

local LocalPlayer = Players.LocalPlayer

local FOV_PRESETS = {
	{ Name = "Cyan", Color = Color3.fromRGB(0, 225, 255) },
	{ Name = "Red", Color = Color3.fromRGB(255, 65, 65) },
	{ Name = "Green", Color = Color3.fromRGB(60, 255, 130) },
	{ Name = "Amber", Color = Color3.fromRGB(255, 195, 0) },
	{ Name = "Purple", Color = Color3.fromRGB(185, 95, 255) },
	{ Name = "White", Color = Color3.fromRGB(245, 248, 255) },
}

local Config = {
	AimbotEnabled = false,
	ShowFov = true,
	LockFov = true,
	TeamCheck = true,
	WallCheck = true,
	StickToTarget = true,
	FovRadius = 140,
	FovOffset = Vector2.zero,
	FovColor = Color3.fromRGB(0, 225, 255),
	FovPresetIndex = 1,
	Smoothing = 0.65,
	TargetPart = "Head",

	EspEnabled = false,
	EspBoxes = true,
	EspNames = true,
	EspTeamCheck = false,
	EspColor = Color3.fromRGB(255, 70, 70),
}

local lockedTargetPart = nil
local isDraggingFov = false
local dragHandle = nil
local fovRingGui = nil
local fovRingStroke = nil
local windWindow = nil
local fallbackFrame = nil

local espGui = nil
local espEntries = {}
local connections = {}

local function trackConnection(conn)
	table.insert(connections, conn)
	return conn
end

local function resolveGuiParent()
	local pg = LocalPlayer and (LocalPlayer:FindFirstChildOfClass("PlayerGui") or LocalPlayer:WaitForChild("PlayerGui", 5))
	local candidates = {
		function() return type(gethui) == "function" and gethui() or nil end,
		function() return CoreGui end,
		function() return pg end,
	}
	for _, fn in ipairs(candidates) do
		local ok, container = pcall(fn)
		if ok and typeof(container) == "Instance" then
			return container
		end
	end
	return nil
end

local function httpFetch(url)
	local attempts = {
		function() return game:HttpGet(url, true) end,
		function() return game:HttpGet(url) end,
		function()
			local req = (type(request) == "function" and request)
				or (http and type(http.request) == "function" and http.request)
				or (syn and syn.request)
			if not req then return nil end
			local res = req({ Url = url, Method = "GET" })
			return type(res) == "table" and res.Body or nil
		end,
	}
	for _, fn in ipairs(attempts) do
		local ok, body = pcall(fn)
		if ok and type(body) == "string" and #body > 256 then
			local head = body:match("^%s*(.-)%s*$"):sub(1, 32):lower()
			if not head:find("<!doctype", 1, true) and not head:find("<html", 1, true) then
				return body
			end
		end
	end
	return nil
end

local function loadWindUI()
	local urls = {
		"https://github.com/Footagesus/WindUI/releases/latest/download/main.lua",
		"https://raw.githubusercontent.com/Footagesus/WindUI/main/dist/main.lua",
		"https://raw.githubusercontent.com/Footagesus/WindUI/main/main.lua",
	}
	for _, url in ipairs(urls) do
		local code = httpFetch(url)
		if code then
			local chunk, err = loadstring(code, "WindUI")
			if chunk then
				local ok, lib = pcall(chunk)
				if ok and type(lib) == "table" and type(lib.CreateWindow) == "function" then
					return lib
				end
			end
		end
	end
	return nil
end

local function cycleFovColor()
	Config.FovPresetIndex = (Config.FovPresetIndex % #FOV_PRESETS) + 1
	Config.FovColor = FOV_PRESETS[Config.FovPresetIndex].Color
end

local function createFovOverlay(parent)
	if not parent then return end

	local old = parent:FindFirstChild("TommyHubFovOverlay")
	if old then old:Destroy() end

	local gui = Instance.new("ScreenGui")
	gui.Name = "TommyHubFovOverlay"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = true
	gui.DisplayOrder = 100
	gui.Parent = parent

	local ring = Instance.new("Frame")
	ring.Name = "FovCircle"
	ring.AnchorPoint = Vector2.new(0.5, 0.5)
	ring.BackgroundTransparency = 1
	ring.Visible = false
	ring.Parent = gui

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(1, 0)
	corner.Parent = ring

	local stroke = Instance.new("UIStroke")
	stroke.Thickness = 2
	stroke.Color = Config.FovColor
	stroke.Parent = ring

	local handle = Instance.new("TextButton")
	handle.Name = "DragHandle"
	handle.Size = UDim2.fromOffset(38, 38)
	handle.Position = UDim2.new(0.5, -19, 0, -19)
	handle.BackgroundColor3 = Config.FovColor
	handle.TextColor3 = Color3.fromRGB(10, 14, 20)
	handle.Text = "FOV"
	handle.Font = Enum.Font.GothamBold
	handle.TextSize = 10
	handle.Active = true
	handle.Parent = ring

	local hCorner = Instance.new("UICorner")
	hCorner.CornerRadius = UDim.new(1, 0)
	hCorner.Parent = handle

	trackConnection(handle.InputBegan:Connect(function(input)
		if Config.LockFov then return end
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			isDraggingFov = true
		end
	end))

	trackConnection(UserInputService.InputEnded:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			isDraggingFov = false
		end
	end))

	trackConnection(UserInputService.InputChanged:Connect(function(input)
		if not isDraggingFov or Config.LockFov then return end
		if input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch then
			local cam = workspace.CurrentCamera
			if not cam then return end
			local center = Vector2.new(cam.ViewportSize.X * 0.5, cam.ViewportSize.Y * 0.5)
			local pos = Vector2.new(input.Position.X, input.Position.Y)
			Config.FovOffset = pos - center
		end
	end))

	dragHandle = handle
	fovRingGui = ring
	fovRingStroke = stroke
end

local function createEspOverlay(parent)
	if not parent then return end

	local old = parent:FindFirstChild("TommyHubEspOverlay")
	if old then old:Destroy() end

	local gui = Instance.new("ScreenGui")
	gui.Name = "TommyHubEspOverlay"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = true
	gui.DisplayOrder = 90
	gui.Parent = parent
	espGui = gui
end

local function getOrCreateEspEntry(player)
	if espEntries[player] then return espEntries[player] end
	if not espGui then return nil end

	local box = Instance.new("Frame")
	box.Name = "EspBox_" .. player.Name
	box.BackgroundTransparency = 1
	box.Visible = false
	box.Parent = espGui

	local stroke = Instance.new("UIStroke")
	stroke.Thickness = 1.6
	stroke.Color = Config.EspColor
	stroke.Parent = box

	local label = Instance.new("TextLabel")
	label.Name = "EspName_" .. player.Name
	label.AnchorPoint = Vector2.new(0.5, 1)
	label.BackgroundTransparency = 1
	label.Text = player.DisplayName or player.Name
	label.TextColor3 = Config.EspColor
	label.TextStrokeTransparency = 0.25
	label.Font = Enum.Font.GothamBold
	label.TextSize = 12
	label.Visible = false
	label.Parent = espGui

	local entry = { Box = box, Stroke = stroke, Label = label }
	espEntries[player] = entry
	return entry
end

local function hideEspEntry(entry)
	if not entry then return end
	entry.Box.Visible = false
	entry.Label.Visible = false
end

local function updateEsp(cam)
	if not espGui then return end
	for player, entry in pairs(espEntries) do
		if not player.Parent then
			entry.Box:Destroy()
			entry.Label:Destroy()
			espEntries[player] = nil
		end
	end
	if not Config.EspEnabled then
		for _, entry in pairs(espEntries) do hideEspEntry(entry) end
		return
	end
	for _, player in ipairs(Players:GetPlayers()) do
		if player == LocalPlayer then hideEspEntry(espEntries[player]); continue end
		local sameTeam = Config.EspTeamCheck and LocalPlayer.Team and player.Team == LocalPlayer.Team
		local char = player.Character
		local root = char and char:FindFirstChild("HumanoidRootPart")
		local hum = char and char:FindFirstChildOfClass("Humanoid")
		if sameTeam or not root or not hum or hum.Health <= 0 then
			hideEspEntry(espEntries[player]); continue
		end
		local entry = getOrCreateEspEntry(player)
		if not entry then continue end
		local topPos, topVis = cam:WorldToViewportPoint(root.Position + Vector3.new(0, 3.1, 0))
		local botPos, botVis = cam:WorldToViewportPoint(root.Position - Vector3.new(0, 3.5, 0))
		if not (topVis or botVis) or topPos.Z <= 0 then
			hideEspEntry(entry); continue
		end
		local height = math.clamp(math.abs(botPos.Y - topPos.Y), 18, 500)
		local width = math.clamp(height * 0.58, 12, 320)
		local cx = topPos.X
		local cy = (topPos.Y + botPos.Y) * 0.5
		entry.Box.Visible = Config.EspBoxes
		entry.Box.Size = UDim2.fromOffset(width, height)
		entry.Box.Position = UDim2.fromOffset(cx - width * 0.5, cy - height * 0.5)
		entry.Stroke.Color = Config.EspColor
		entry.Label.Visible = Config.EspNames
		entry.Label.Size = UDim2.fromOffset(math.max(width + 40, 90), 18)
		entry.Label.Position = UDim2.fromOffset(cx, cy - height * 0.5 - 3)
		entry.Label.TextColor3 = Config.EspColor
	end
end

local function isSameTeam(player)
	if not Config.TeamCheck then return false end
	if LocalPlayer.Team and player.Team then return LocalPlayer.Team == player.Team end
	return false
end

local function hasLineOfSight(cam, targetPart, targetChar)
	if not Config.WallCheck then return true end
	local origin = cam.CFrame.Position
	local direction = targetPart.Position - origin
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.IgnoreWater = true
	if LocalPlayer.Character then params.FilterDescendantsInstances = { LocalPlayer.Character } end
	local result = workspace:Raycast(origin, direction, params)
	return not result or result.Instance:IsDescendantOf(targetChar)
end

local function isValidTarget(player, cam)
	if player == LocalPlayer or isSameTeam(player) then return false end
	local char = player.Character
	local humanoid = char and char:FindFirstChildOfClass("Humanoid")
	local part = char and (char:FindFirstChild(Config.TargetPart) or char:FindFirstChild("HumanoidRootPart"))
	if not (humanoid and humanoid.Health > 0 and part and part:IsA("BasePart")) then return false end
	return hasLineOfSight(cam, part, char)
end

local function getFovCenter(cam)
	local base = Vector2.new(cam.ViewportSize.X * 0.5, cam.ViewportSize.Y * 0.5)
	return base + Config.FovOffset
end

local function findClosestInFov(cam)
	local center = getFovCenter(cam)
	local bestPart, bestDist = nil, Config.FovRadius
	for _, player in ipairs(Players:GetPlayers()) do
		if isValidTarget(player, cam) then
			local char = player.Character
			local part = char:FindFirstChild(Config.TargetPart) or char:FindFirstChild("HumanoidRootPart")
			local screenPos, onScreen = cam:WorldToViewportPoint(part.Position)
			if onScreen and screenPos.Z > 0 then
				local dist = (Vector2.new(screenPos.X, screenPos.Y) - center).Magnitude
				if dist <= bestDist then bestDist = dist; bestPart = part end
			end
		end
	end
	return bestPart
end

local function mountFallbackPanel(parent)
	if not parent then return end
	local old = parent:FindFirstChild("TommyHubFallbackGui")
	if old then old:Destroy() end

	local gui = Instance.new("ScreenGui")
	gui.Name = "TommyHubFallbackGui"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = true
	gui.DisplayOrder = 999999
	gui.Parent = parent

	local toggleOpen = Instance.new("TextButton")
	toggleOpen.Size = UDim2.fromOffset(108, 32)
	toggleOpen.Position = UDim2.new(1, -120, 0, 14)
	toggleOpen.BackgroundColor3 = Color3.fromRGB(0, 180, 220)
	toggleOpen.TextColor3 = Color3.fromRGB(10, 14, 20)
	toggleOpen.Font = Enum.Font.GothamBold
	toggleOpen.TextSize = 12
	toggleOpen.Text = "TOMMY HUB"
	toggleOpen.Parent = gui

	local frame = Instance.new("Frame")
	frame.Size = UDim2.fromOffset(296, 336)
	frame.Position = UDim2.new(0.5, -148, 0.14, 0)
	frame.BackgroundColor3 = Color3.fromRGB(18, 20, 26)
	frame.BorderSizePixel = 0
	frame.Visible = true
	frame.Parent = gui
	fallbackFrame = frame

	trackConnection(toggleOpen.MouseButton1Click:Connect(function()
		frame.Visible = not frame.Visible
	end))

	local function makeBtn(text, y, fn)
		local b = Instance.new("TextButton")
		b.Size = UDim2.new(1, -20, 0, 34)
		b.Position = UDim2.fromOffset(10, y)
		b.BackgroundColor3 = Color3.fromRGB(32, 37, 48)
		b.TextColor3 = Color3.fromRGB(240, 245, 255)
		b.Font = Enum.Font.GothamBold
		b.TextSize = 12
		b.Text = text
		b.Parent = frame
		trackConnection(b.MouseButton1Click:Connect(function() fn(b) end))
	end

	makeBtn("Aimbot: OFF", 10, function(b)
		Config.AimbotEnabled = not Config.AimbotEnabled
		b.Text = "Aimbot: " .. (Config.AimbotEnabled and "ON" or "OFF")
	end)
	makeBtn("Team Check: ON", 50, function(b)
		Config.TeamCheck = not Config.TeamCheck
		lockedTargetPart = nil
		b.Text = "Team Check: " .. (Config.TeamCheck and "ON" or "OFF")
	end)
	makeBtn("Wall Check: ON", 90, function(b)
		Config.WallCheck = not Config.WallCheck
		lockedTargetPart = nil
		b.Text = "Wall Check: " .. (Config.WallCheck and "ON" or "OFF")
	end)
	makeBtn("ESP: OFF", 130, function(b)
		Config.EspEnabled = not Config.EspEnabled
		b.Text = "ESP: " .. (Config.EspEnabled and "ON" or "OFF")
	end)
	makeBtn("Show FOV: ON", 170, function(b)
		Config.ShowFov = not Config.ShowFov
		b.Text = "Show FOV: " .. (Config.ShowFov and "ON" or "OFF")
	end)
	makeBtn("Change Color", 210, function(b)
		cycleFovColor()
		b.Text = "Change Color (" .. FOV_PRESETS[Config.FovPresetIndex].Name .. ")"
	end)
	makeBtn("FOV Lock: LOCKED", 250, function(b)
		Config.LockFov = not Config.LockFov
		b.Text = "FOV Lock: " .. (Config.LockFov and "LOCKED" or "UNLOCKED")
	end)
	makeBtn("Reset FOV Center", 290, function()
		Config.FovOffset = Vector2.zero
	end)
end

local function mountWindUI(windUI, parent)
	local isMobile = UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled
	local okWin, window = pcall(function()
		return windUI:CreateWindow({
			Title = "Tommy Hub",
			Icon = "sliders",
			Folder = "TommyHubConfig",
			Size = isMobile and UDim2.fromOffset(400, 310) or UDim2.fromOffset(520, 380),
		})
	end)
	if not okWin or not window then
		mountFallbackPanel(parent)
		return
	end

	windWindow = window

	local function makeTab(title, icon)
		local okTab, tab = pcall(function()
			if type(window.Tab) == "function" then return window:Tab({ Title = title, Icon = icon })
			elseif type(window.AddTab) == "function" then return window:AddTab({ Title = title }) end
			return nil
		end)
		return okTab and tab or nil
	end

	local aimTab = makeTab("Aimbot", "crosshair")
	local espTab = makeTab("ESP", "eye")
	if not aimTab then
		mountFallbackPanel(parent)
		return
	end

	if type(aimTab.Toggle) == "function" then
		pcall(function()
			aimTab:Toggle({ Title = "Aimbot", Value = Config.AimbotEnabled, Callback = function(v) Config.AimbotEnabled = not not v; lockedTargetPart = nil end })
			aimTab:Toggle({ Title = "Team Check", Value = Config.TeamCheck, Callback = function(v) Config.TeamCheck = not not v; lockedTargetPart = nil end })
			aimTab:Toggle({ Title = "Wall Check", Value = Config.WallCheck, Callback = function(v) Config.WallCheck = not not v; lockedTargetPart = nil end })
			aimTab:Toggle({ Title = "Show FOV", Value = Config.ShowFov, Callback = function(v) Config.ShowFov = not not v end })
			aimTab:Toggle({ Title = "Lock FOV Position", Value = Config.LockFov, Callback = function(v) Config.LockFov = not not v end })
		end)
	end

	if type(aimTab.Button) == "function" then
		pcall(function()
			aimTab:Button({ Title = "Change Color", Callback = function() cycleFovColor() end })
			aimTab:Button({ Title = "Reset FOV to Center", Callback = function() Config.FovOffset = Vector2.zero end })
		end)
	end

	if type(aimTab.Slider) == "function" then
		pcall(function()
			aimTab:Slider({ Title = "FOV Radius", Value = { Min = 30, Max = 450, Default = Config.FovRadius }, Step = 1, Callback = function(v) Config.FovRadius = tonumber(v) or Config.FovRadius end })
			aimTab:Slider({ Title = "Aim Lock Strength", Value = { Min = 0.05, Max = 1.0, Default = Config.Smoothing }, Step = 0.01, Callback = function(v) Config.Smoothing = tonumber(v) or Config.Smoothing end })
		end)
	end

	if espTab and type(espTab.Toggle) == "function" then
		pcall(function()
			espTab:Toggle({ Title = "ESP", Value = Config.EspEnabled, Callback = function(v) Config.EspEnabled = not not v end })
			espTab:Toggle({ Title = "ESP Boxes", Value = Config.EspBoxes, Callback = function(v) Config.EspBoxes = not not v end })
			espTab:Toggle({ Title = "ESP Names", Value = Config.EspNames, Callback = function(v) Config.EspNames = not not v end })
			espTab:Toggle({ Title = "ESP Team Check", Value = Config.EspTeamCheck, Callback = function(v) Config.EspTeamCheck = not not v end })
		end)
	end
end

local function updateOverlay(cam)
	if not fovRingGui then return end
	local center = getFovCenter(cam)
	fovRingGui.Visible = Config.ShowFov
	fovRingGui.Size = UDim2.fromOffset(Config.FovRadius * 2, Config.FovRadius * 2)
	fovRingGui.Position = UDim2.fromOffset(center.X, center.Y)
	if dragHandle then
		dragHandle.Visible = not Config.LockFov
		dragHandle.BackgroundColor3 = Config.FovColor
	end
	if fovRingStroke then
		fovRingStroke.Color = Config.LockFov and Config.FovColor or Color3.fromRGB(255, 195, 0)
	end
end

pcall(function() RunService:UnbindFromRenderStep("TommyHubCameraAssist") end)
pcall(function() RunService:UnbindFromRenderStep("AxiomCameraAssist") end)

RunService:BindToRenderStep("TommyHubCameraAssist", Enum.RenderPriority.Camera.Value + 2, function()
	local cam = workspace.CurrentCamera
	if not cam then return end
	updateOverlay(cam)
	updateEsp(cam)
	if not Config.AimbotEnabled then lockedTargetPart = nil; return end

	local targetPart = nil
	if Config.StickToTarget and lockedTargetPart and lockedTargetPart.Parent then
		local char = lockedTargetPart.Parent
		local hum = char:FindFirstChildOfClass("Humanoid")
		local owner = Players:GetPlayerFromCharacter(char)
		if hum and hum.Health > 0 and (not owner or not isSameTeam(owner)) and hasLineOfSight(cam, lockedTargetPart, char) then
			targetPart = lockedTargetPart
		end
	end
	if not targetPart then
		targetPart = findClosestInFov(cam)
		lockedTargetPart = targetPart
	end
	if targetPart then
		local desired = CFrame.lookAt(cam.CFrame.Position, targetPart.Position)
		local alpha = math.clamp(Config.Smoothing, 0.05, 1)
		cam.CFrame = cam.CFrame:Lerp(desired, alpha)
	end
end)

task.spawn(function()
	local parent = resolveGuiParent()
	createFovOverlay(parent)
	createEspOverlay(parent)
	mountFallbackPanel(parent)
	local windUI = loadWindUI()
	if windUI then
		mountWindUI(windUI, parent)
		if fallbackFrame then fallbackFrame.Visible = false end
	end
end)
