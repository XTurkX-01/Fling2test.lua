-- ============================================================================
-- Life Together — Mobile Fling Menu
-- Target: Arceus X Executor
-- ============================================================================

local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")
local TweenService = game:GetService("TweenService")

local LP = Players.LocalPlayer
local Camera = Workspace.CurrentCamera

-- ============================================================================
-- CONFIG
-- ============================================================================

local Config = {
    FlingPower = 5000,
    WalkFling = false,
    WalkRange = 12,
    ClickFling = false,
    VehicleFling = false,
    LoopFling = false,
    ESPEnabled = false,
    ESPBoxes = true,
    ESPNames = true,
    ESPDistances = true,
    Target = nil,
}

-- ============================================================================
-- STATE
-- ============================================================================

local State = {
    Vehicle = nil,
    InVehicle = false,
    LoopThread = nil,
    OriginalPositions = {},
    ESPObjects = {},
    UI = {},
    FlingCooldowns = {},
}

-- ============================================================================
-- UTIL
-- ============================================================================

local function new(class, props, parent)
    local inst = Instance.new(class)
    for k, v in pairs(props or {}) do
        inst[k] = v
    end
    if parent then inst.Parent = parent end
    return inst
end

local function corner(parent, radius)
    local c = Instance.new("UICorner")
    c.CornerRadius = UDim.new(0, radius or 8)
    c.Parent = parent
    return c
end

local function stroke(parent, color, thickness)
    local s = Instance.new("UIStroke")
    s.Color = color or Color3.fromRGB(80, 80, 100)
    s.Thickness = thickness or 1
    s.Parent = parent
    return s
end

local function getChar(plr)
    return (plr and plr.Character) or nil
end

local function getHRP(char)
    return char and char:FindFirstChild("HumanoidRootPart") or nil
end

local function getHum(char)
    return char and char:FindFirstChildOfClass("Humanoid") or nil
end

-- ============================================================================
-- FLING CORE
-- ============================================================================

local function flingChar(char, power)
    if not char then return end
    local hrp = getHRP(char)
    if not hrp then return end
    local hum = getHum(char)
    if not hum or hum.Health <= 0 then return end

    pcall(function()
        hrp.AssemblyLinearVelocity = Vector3.new(power, power, power)
    end)

    pcall(function()
        local bv = Instance.new("BodyVelocity")
        bv.MaxForce = Vector3.new(1e6, 1e6, 1e6)
        bv.Velocity = Vector3.new(power, power, power)
        bv.P = 1e6
        bv.Parent = hrp
        task.delay(0.1, function()
            if bv and bv.Parent then bv:Destroy() end
        end)
    end)
end

local function flingCharUp(char, power)
    if not char then return end
    local hrp = getHRP(char)
    if not hrp then return end
    local hum = getHum(char)
    if not hum or hum.Health <= 0 then return end

    pcall(function()
        hrp.AssemblyLinearVelocity = Vector3.new(
            hrp.AssemblyLinearVelocity.X,
            power,
            hrp.AssemblyLinearVelocity.Z
        )
    end)
end

local function flingVehicle(vehicle, power)
    if not vehicle or not vehicle.Parent then return end
    local capped = math.clamp(power, 100, 600)

    for _, part in ipairs(vehicle:GetDescendants()) do
        if part:IsA("BasePart") then
            pcall(function()
                part.AssemblyLinearVelocity = Vector3.new(0, capped, 0)
            end)
        end
    end
end

-- ============================================================================
-- ESP
-- ============================================================================

local function espColorFor(plr)
    if plr == Config.Target then
        return Color3.fromRGB(255, 220, 60)
    end
    return Color3.fromRGB(255, 70, 70)
end

local function createESPFor(plr)
    if plr == LP then return end
    if State.ESPObjects[plr] then return end
    local char = getChar(plr)
    local hrp = getHRP(char)
    if not hrp then return end

    local obj = {}

    if Config.ESPNames then
        local bb = new("BillboardGui", {
            Name = "ESP_Name",
            Adornee = hrp,
            AlwaysOnTop = true,
            Size = UDim2.new(0, 200, 0, 24),
            StudsOffset = Vector3.new(0, 3, 0),
        }, hrp)
        new("TextLabel", {
            Size = UDim2.new(1, 0, 1, 0),
            BackgroundTransparency = 1,
            Text = plr.DisplayName,
            TextColor3 = espColorFor(plr),
            TextStrokeColor3 = Color3.fromRGB(0, 0, 0),
            TextStrokeTransparency = 0,
            TextSize = 14,
            Font = Enum.Font.GothamBold,
        }, bb)
        obj.Name = bb
    end

    if Config.ESPDistances then
        local bb = new("BillboardGui", {
            Name = "ESP_Dist",
            Adornee = hrp,
            AlwaysOnTop = true,
            Size = UDim2.new(0, 200, 0, 20),
            StudsOffset = Vector3.new(0, 2, 0),
        }, hrp)
        local label = new("TextLabel", {
            Size = UDim2.new(1, 0, 1, 0),
            BackgroundTransparency = 1,
            Text = "...",
            TextColor3 = Color3.fromRGB(210, 210, 220),
            TextStrokeColor3 = Color3.fromRGB(0, 0, 0),
            TextStrokeTransparency = 0,
            TextSize = 12,
            Font = Enum.Font.Gotham,
        }, bb)
        obj.Dist = { billboard = bb, label = label }
    end

    if Config.ESPBoxes then
        local bb = new("BillboardGui", {
            Name = "ESP_Box",
            Adornee = hrp,
            AlwaysOnTop = true,
            Size = UDim2.new(0, 60, 0, 100),
            StudsOffset = Vector3.new(0, 0, 0),
        }, hrp)
        local frame = new("Frame", {
            Size = UDim2.new(1, 0, 1, 0),
            BackgroundTransparency = 1,
            BorderColor3 = espColorFor(plr),
            BorderSizePixel = 2,
        }, bb)
        obj.Box = { billboard = bb, frame = frame }
    end

    State.ESPObjects[plr] = obj
end

local function destroyESPFor(plr)
    local obj = State.ESPObjects[plr]
    if not obj then return end
    for _, v in pairs(obj) do
        if type(v) == "table" and v.billboard then
            v.billboard:Destroy()
        elseif v and v.Destroy then
            v:Destroy()
        end
    end
    State.ESPObjects[plr] = nil
end

local function clearAllESP()
    for plr, _ in pairs(State.ESPObjects) do
        destroyESPFor(plr)
    end
end

local lastESP = 0
RunService.RenderStepped:Connect(function()
    local now = tick()
    if now - lastESP < 0.1 then return end
    lastESP = now

    if not Config.ESPEnabled then
        if next(State.ESPObjects) then
            clearAllESP()
        end
        return
    end

    local localChar = LP.Character
    local localHRP = getHRP(localChar)

    for _, plr in ipairs(Players:GetPlayers()) do
        if plr == LP then continue end
        local char = getChar(plr)
        local hrp = getHRP(char)

        if hrp then
            if not State.ESPObjects[plr] then
                createESPFor(plr)
            end
            local obj = State.ESPObjects[plr]
            if obj then
                if obj.Dist and localHRP then
                    local d = (hrp.Position - localHRP.Position).Magnitude
                    obj.Dist.label.Text = string.format("%d studs", math.floor(d))
                end
                if obj.Box then
                    obj.Box.frame.BorderColor3 = espColorFor(plr)
                end
                if obj.Name then
                    local nl = obj.Name:FindFirstChildOfClass("TextLabel")
                    if nl then nl.TextColor3 = espColorFor(plr) end
                end
            end
        elseif State.ESPObjects[plr] then
            destroyESPFor(plr)
        end
    end

    for plr, _ in pairs(State.ESPObjects) do
        if not Players:FindFirstChild(plr.Name) then
            destroyESPFor(plr)
        end
    end
end)

-- ============================================================================
-- LOOP FLING
-- ============================================================================

local function startLoopFling()
    if State.LoopThread then return end

    local target = Config.Target
    if not target then
        warn("[Fling] No target selected")
        Config.LoopFling = false
        return
    end

    local char = getChar(target)
    local hrp = getHRP(char)
    if hrp then
        State.OriginalPositions[target] = hrp.CFrame
    end

    State.LoopThread = task.spawn(function()
        while Config.LoopFling do
            local t = Config.Target
            if not t then break end
            local c = getChar(t)
            local r = getHRP(c)
            if r then
                local h = getHum(c)
                if h and h.Health > 0 then
                    flingCharUp(c, Config.FlingPower)
                end
            else
                break
            end
            task.wait(0.1)
        end
    end)
end

local function stopLoopFling()
    Config.LoopFling = false
    State.LoopThread = nil

    local target = Config.Target
    if target then
        task.spawn(function()
            task.wait(1.5)
            if Config.LoopFling then return end
            local char = getChar(target)
            local hrp = getHRP(char)
            local orig = State.OriginalPositions[target]
            if hrp and orig then
                pcall(function()
                    hrp.CFrame = CFrame.new(orig.Position.X, hrp.Position.Y, orig.Position.Z)
                end)
            end
            State.OriginalPositions[target] = nil
        end)
    end
end

-- ============================================================================
-- WALK FLING
-- ============================================================================

local function canFlingPlayer(plr)
    local now = tick()
    local last = State.FlingCooldowns[plr] or 0
    if now - last > 0.5 then
        State.FlingCooldowns[plr] = now
        return true
    end
    return false
end

task.spawn(function()
    while true do
        task.wait(0.08)
        if Config.WalkFling then
            local char = LP.Character
            local hrp = getHRP(char)
            if hrp then
                local origin = hrp.Position
                for _, plr in ipairs(Players:GetPlayers()) do
                    if plr == LP then continue end
                    local pchar = getChar(plr)
                    local phrp = getHRP(pchar)
                    if phrp then
                        local dist = (phrp.Position - origin).Magnitude
                        if dist <= Config.WalkRange and canFlingPlayer(plr) then
                            flingChar(pchar, Config.FlingPower)
                        end
                    end
                end
            end
        end
    end
end)

-- ============================================================================
-- CLICK FLING
-- ============================================================================

local function handleClickFling(pos)
    if not Config.ClickFling then return end
    local cam = Workspace.CurrentCamera
    if not cam then return end
    local ray = cam:ViewportPointToRay(pos.X, pos.Y)
    local filter = { cam }
    if LP.Character then table.insert(filter, LP.Character) end
    local params = RaycastParams.new()
    params.FilterType = Enum.RaycastFilterType.Exclude
    params.FilterDescendantsInstances = filter
    local result = Workspace:Raycast(ray.Origin, ray.Direction * 2000, params)
    if not result then return end
    local hit = result.Instance
    local model = hit:FindFirstAncestorOfClass("Model")
    if not model then return end
    local plr = Players:GetPlayerFromCharacter(model)
    if plr and plr ~= LP then
        flingChar(model, Config.FlingPower)
    end
end

UserInputService.TouchTapInWorld:Connect(function(pos, processed)
    if processed then return end
    handleClickFling(pos)
end)

UserInputService.InputBegan:Connect(function(input, processed)
    if processed then return end
    if input.UserInputType == Enum.UserInputType.MouseButton1 then
        handleClickFling(input.Position)
    end
end)

-- ============================================================================
-- VEHICLE FLING
-- ============================================================================

local function detectVehicle()
    local char = LP.Character
    if not char then return end
    local hum = getHum(char)
    if not hum then return end
    local seat = hum.SeatPart
    if seat then
        local vehicle = seat:FindFirstAncestorOfClass("Model")
        if vehicle then
            State.Vehicle = vehicle
            State.InVehicle = true
            return
        end
    end
    State.InVehicle = false
end

local lastVehicleFling = 0
RunService.Heartbeat:Connect(function()
    detectVehicle()

    if State.Vehicle and not State.Vehicle.Parent then
        State.Vehicle = nil
    end

    if not Config.VehicleFling then return end
    if not State.Vehicle then return end

    if tick() - lastVehicleFling > 0.3 then
        lastVehicleFling = tick()
        flingVehicle(State.Vehicle, Config.FlingPower)
    end
end)

-- ============================================================================
-- TARGET MANAGEMENT
-- ============================================================================

local function setTarget(plr)
    Config.Target = plr
    if State.UI.TargetList then
        for _, btn in ipairs(State.UI.TargetList:GetChildren()) do
            if btn:IsA("TextButton") then
                if btn:GetAttribute("Player") == plr then
                    btn.BackgroundColor3 = Color3.fromRGB(80, 140, 220)
                else
                    btn.BackgroundColor3 = Color3.fromRGB(45, 45, 55)
                end
            end
        end
    end
end

local function refreshTargetList()
    if not State.UI.TargetList then return end
    for _, c in ipairs(State.UI.TargetList:GetChildren()) do
        if c:IsA("TextButton") then c:Destroy() end
    end
    for _, plr in ipairs(Players:GetPlayers()) do
        if plr == LP then continue end
        local btn = new("TextButton", {
            Size = UDim2.new(1, 0, 0, 44),
            BackgroundColor3 = (Config.Target == plr)
                and Color3.fromRGB(80, 140, 220)
                or Color3.fromRGB(45, 45, 55),
            TextColor3 = Color3.fromRGB(255, 255, 255),
            Text = plr.DisplayName .. " (@" .. plr.Name .. ")",
            TextSize = 14,
            Font = Enum.Font.GothamMedium,
            BorderSizePixel = 0,
            AutoButtonColor = false,
        }, State.UI.TargetList)
        corner(btn, 6)
        btn:SetAttribute("Player", plr)
        btn.MouseButton1Click:Connect(function()
            setTarget(plr)
        end)
    end
end

Players.PlayerAdded:Connect(function()
    task.wait(0.5)
    refreshTargetList()
end)

Players.PlayerRemoving:Connect(function(plr)
    if Config.Target == plr then
        Config.Target = nil
        if Config.LoopFling then stopLoopFling() end
    end
    State.OriginalPositions[plr] = nil
    State.FlingCooldowns[plr] = nil
    task.wait(0.5)
    refreshTargetList()
end)

-- ============================================================================
-- UI HELPERS
-- ============================================================================

local function makeToggle(parent, label, initial, callback)
    local frame = new("Frame", {
        Size = UDim2.new(1, 0, 0, 44),
        BackgroundColor3 = Color3.fromRGB(30, 30, 42),
        BorderSizePixel = 0,
    }, parent)
    corner(frame, 8)

    new("TextLabel", {
        Size = UDim2.new(1, -80, 1, 0),
        Position = UDim2.new(0, 14, 0, 0),
        BackgroundTransparency = 1,
        Text = label,
        TextColor3 = Color3.fromRGB(255, 255, 255),
        TextSize = 14,
        Font = Enum.Font.GothamMedium,
        TextXAlignment = Enum.TextXAlignment.Left,
    }, frame)

    local toggle = new("TextButton", {
        Size = UDim2.new(0, 56, 0, 28),
        Position = UDim2.new(1, -70, 0.5, -14),
        BackgroundColor3 = initial
            and Color3.fromRGB(60, 180, 100)
            or Color3.fromRGB(60, 60, 75),
        Text = initial and "ON" or "OFF",
        TextColor3 = Color3.fromRGB(255, 255, 255),
        TextSize = 12,
        Font = Enum.Font.GothamBold,
        BorderSizePixel = 0,
        AutoButtonColor = false,
    }, frame)
    corner(toggle, 14)

    local state = initial
    local function apply(newState)
        state = newState
        toggle.BackgroundColor3 = state
            and Color3.fromRGB(60, 180, 100)
            or Color3.fromRGB(60, 60, 75)
        toggle.Text = state and "ON" or "OFF"
    end

    toggle.MouseButton1Click:Connect(function()
        local nextState = not state
        apply(nextState)
        if callback then
            local ok = callback(nextState)
            if ok == false then
                apply(not nextState)
            end
        end
    end)

    return frame, toggle
end

local function makeSlider(parent, label, min, max, initial, callback)
    local frame = new("Frame", {
        Size = UDim2.new(1, 0, 0, 64),
        BackgroundColor3 = Color3.fromRGB(30, 30, 42),
        BorderSizePixel = 0,
    }, parent)
    corner(frame, 8)

    new("TextLabel", {
        Size = UDim2.new(1, -80, 0, 24),
        Position = UDim2.new(0, 14, 0, 6),
        BackgroundTransparency = 1,
        Text = label,
        TextColor3 = Color3.fromRGB(255, 255, 255),
        TextSize = 14,
        Font = Enum.Font.GothamMedium,
        TextXAlignment = Enum.TextXAlignment.Left,
    }, frame)

    local valueText = new("TextLabel", {
        Size = UDim2.new(0, 70, 0, 24),
        Position = UDim2.new(1, -80, 0, 6),
        BackgroundTransparency = 1,
        Text = tostring(initial),
        TextColor3 = Color3.fromRGB(100, 180, 255),
        TextSize = 14,
        Font = Enum.Font.GothamBold,
        TextXAlignment = Enum.TextXAlignment.Right,
    }, frame)

    local bar = new("Frame", {
        Size = UDim2.new(1, -28, 0, 12),
        Position = UDim2.new(0, 14, 0, 40),
        BackgroundColor3 = Color3.fromRGB(50, 50, 65),
        BorderSizePixel = 0,
    }, frame)
    corner(bar, 6)

    local fill = new("Frame", {
        Size = UDim2.new((initial - min) / (max - min), 0, 1, 0),
        BackgroundColor3 = Color3.fromRGB(100, 180, 255),
        BorderSizePixel = 0,
    }, bar)
    corner(fill, 6)

    local knob = new("Frame", {
        Size = UDim2.new(0, 16, 0, 24),
        Position = UDim2.new(fill.Size.X.Scale, -8, 0.5, -12),
        BackgroundColor3 = Color3.fromRGB(255, 255, 255),
        BorderSizePixel = 0,
    }, bar)
    corner(knob, 8)

    local value = initial
    local dragging = false

    local function update(x)
        local rel = math.clamp((x - bar.AbsolutePosition.X) / bar.AbsoluteSize.X, 0, 1)
        value = math.floor(min + rel * (max - min))
        fill.Size = UDim2.new(rel, 0, 1, 0)
        knob.Position = UDim2.new(rel, -8, 0.5, -12)
        valueText.Text = tostring(value)
        if callback then callback(value) end
    end

    local function beginDrag(input)
        if input.UserInputType == Enum.UserInputType.Touch
        or input.UserInputType == Enum.UserInputType.MouseButton1 then
            dragging = true
            update(input.Position.X)
        end
    end
    bar.InputBegan:Connect(beginDrag)
    fill.InputBegan:Connect(beginDrag)
    knob.InputBegan:Connect(beginDrag)
    UserInputService.InputChanged:Connect(function(input)
        if dragging and (input.UserInputType == Enum.UserInputType.Touch
        or input.UserInputType == Enum.UserInputType.MouseMovement) then
            update(input.Position.X)
        end
    end)
    UserInputService.InputEnded:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.Touch
        or input.UserInputType == Enum.UserInputType.MouseButton1 then
            dragging = false
        end
    end)

    return frame
end

-- ============================================================================
-- TAB BUILDERS
-- ============================================================================

local function buildHomeTab(parent)
    local desc = new("TextLabel", {
        Size = UDim2.new(1, 0, 0, 90),
        BackgroundColor3 = Color3.fromRGB(30, 30, 42),
        Text = "Fling Menu for Life Together\nArceus X Mobile Executor\n\nSelect a tab above to configure features.",
        TextColor3 = Color3.fromRGB(200, 200, 220),
        TextSize = 13,
        Font = Enum.Font.Gotham,
        BorderSizePixel = 0,
        TextWrapped = true,
    }, parent)
    corner(desc, 8)
    local pad = new("UIPadding", {
        PaddingLeft = UDim.new(0, 12),
        PaddingRight = UDim.new(0, 12),
        PaddingTop = UDim.new(0, 10),
        PaddingBottom = UDim.new(0, 10),
    }, desc)
end

local function buildWalkTab(parent)
    makeToggle(parent, "WalkFling", Config.WalkFling, function(v)
        Config.WalkFling = v
    end)
    makeSlider(parent, "Walk Range (studs)", 3, 50, Config.WalkRange, function(v)
        Config.WalkRange = v
    end)
end

local function buildClickTab(parent)
    makeToggle(parent, "ClickFling", Config.ClickFling, function(v)
        Config.ClickFling = v
    end)
end

local function buildVehicleTab(parent)
    makeToggle(parent, "Vehicle Fling", Config.VehicleFling, function(v)
        Config.VehicleFling = v
    end)

    local info = new("TextLabel", {
        Size = UDim2.new(1, 0, 0, 70),
        BackgroundColor3 = Color3.fromRGB(30, 30, 42),
        Text = "Enter a vehicle once to remember it.\nFling works both inside and after exit.\nPower is capped to keep the car on the map.",
        TextColor3 = Color3.fromRGB(180, 180, 200),
        TextSize = 12,
        Font = Enum.Font.Gotham,
        BorderSizePixel = 0,
        TextWrapped = true,
    }, parent)
    corner(info, 8)
    local pad = new("UIPadding", {
        PaddingLeft = UDim.new(0, 10),
        PaddingRight = UDim.new(0, 10),
        PaddingTop = UDim.new(0, 8),
        PaddingBottom = UDim.new(0, 8),
    }, info)
end

local function buildTargetTab(parent)
    local refresh = new("TextButton", {
        Size = UDim2.new(1, 0, 0, 40),
        BackgroundColor3 = Color3.fromRGB(60, 120, 220),
        Text = "Refresh Player List",
        TextColor3 = Color3.fromRGB(255, 255, 255),
        TextSize = 14,
        Font = Enum.Font.GothamBold,
        BorderSizePixel = 0,
        AutoButtonColor = false,
    }, parent)
    corner(refresh, 8)

    local list = new("ScrollingFrame", {
        Size = UDim2.new(1, 0, 0, 190),
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        ScrollBarThickness = 4,
        CanvasSize = UDim2.new(0, 0, 0, 0),
    }, parent)
    local listLayout = new("UIListLayout", {
        SortOrder = Enum.SortOrder.LayoutOrder,
        Padding = UDim.new(0, 4),
    }, list)

    listLayout:GetPropertyChangedSignal("AbsoluteContentSize"):Connect(function()
        list.CanvasSize = UDim2.new(0, 0, 0, listLayout.AbsoluteContentSize.Y + 10)
    end)

    State.UI.TargetList = list

    refresh.MouseButton1Click:Connect(function()
        refreshTargetList()
    end)

    task.defer(function()
        refreshTargetList()
    end)

    makeToggle(parent, "Loop Fling (Target)", Config.LoopFling, function(v)
        if v then
            if not Config.Target then
                warn("[Fling] Select a target first")
                Config.LoopFling = false
                return false
            end
            startLoopFling()
            return true
        else
            stopLoopFling()
            return true
        end
    end)
end

local function buildESPTab(parent)
    makeToggle(parent, "ESP Enabled", Config.ESPEnabled, function(v)
        Config.ESPEnabled = v
        if not v then clearAllESP() end
    end)
    makeToggle(parent, "ESP Boxes", Config.ESPBoxes, function(v)
        Config.ESPBoxes = v
        clearAllESP()
    end)
    makeToggle(parent, "ESP Names", Config.ESPNames, function(v)
        Config.ESPNames = v
        clearAllESP()
    end)
    makeToggle(parent, "ESP Distances", Config.ESPDistances, function(v)
        Config.ESPDistances = v
        clearAllESP()
    end)
end

local function buildSettingsTab(parent)
    makeSlider(parent, "Fling Power", 100, 10000, Config.FlingPower, function(v)
        Config.FlingPower = v
    end)
end

-- ============================================================================
-- UI MAIN BUILD
-- ============================================================================

local function buildUI()
    local parent = (gethui and gethui()) or LP:WaitForChild("PlayerGui")
    local old = parent:FindFirstChild("FlingMenu")
    if old then old:Destroy() end

    local screen = new("ScreenGui", {
        Name = "FlingMenu",
        ResetOnSpawn = false,
        IgnoreGuiInset = true,
        DisplayOrder = 999,
    }, parent)
    if syn and syn.protect_gui then
        pcall(function() syn.protect_gui(screen) end)
    elseif protect_gui then
        pcall(function() protect_gui(screen) end)
    end
    State.UI.Screen = screen

    local main = new("Frame", {
        Name = "Main",
        Size = UDim2.new(0, 340, 0, 520),
        Position = UDim2.new(0.5, -170, 0.5, -260),
        BackgroundColor3 = Color3.fromRGB(20, 20, 28),
        BorderSizePixel = 0,
        ClipsDescendants = true,
    }, screen)
    corner(main, 14)
    stroke(main, Color3.fromRGB(60, 60, 80), 1)
    State.UI.Main = main

    local titleBar = new("Frame", {
        Size = UDim2.new(1, 0, 0, 48),
        BackgroundColor3 = Color3.fromRGB(30, 30, 42),
        BorderSizePixel = 0,
    }, main)

    new("TextLabel", {
        Size = UDim2.new(1, -60, 1, 0),
        Position = UDim2.new(0, 16, 0, 0),
        BackgroundTransparency = 1,
        Text = "Fling Menu — Life Together",
        TextColor3 = Color3.fromRGB(255, 255, 255),
        TextSize = 16,
        Font = Enum.Font.GothamBold,
        TextXAlignment = Enum.TextXAlignment.Left,
    }, titleBar)

    local closeBtn = new("TextButton", {
        Size = UDim2.new(0, 40, 0, 40),
        Position = UDim2.new(1, -44, 0, 4),
        BackgroundColor3 = Color3.fromRGB(200, 60, 60),
        Text = "X",
        TextColor3 = Color3.fromRGB(255, 255, 255),
        TextSize = 18,
        Font = Enum.Font.GothamBold,
        BorderSizePixel = 0,
        AutoButtonColor = false,
    }, titleBar)
    corner(closeBtn, 8)

    local bubble = new("TextButton", {
        Name = "Bubble",
        Size = UDim2.new(0, 56, 0, 56),
        Position = UDim2.new(0, 20, 0.5, -28),
        BackgroundColor3 = Color3.fromRGB(60, 120, 220),
        Text = "F",
        TextColor3 = Color3.fromRGB(255, 255, 255),
        TextSize = 24,
        Font = Enum.Font.GothamBold,
        BorderSizePixel = 0,
        AutoButtonColor = false,
        Visible = false,
    }, screen)
    corner(bubble, 28)
    stroke(bubble, Color3.fromRGB(100, 160, 255), 2)
    State.UI.Bubble = bubble

    closeBtn.MouseButton1Click:Connect(function()
        main.Visible = false
        bubble.Visible = true
    end)
    bubble.MouseButton1Click:Connect(function()
        main.Visible = true
        bubble.Visible = false
    end)

    -- drag
    local dragging, dragStart, startPos
    titleBar.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.Touch
        or input.UserInputType == Enum.UserInputType.MouseButton1 then
            dragging = true
            dragStart = input.Position
            startPos = main.Position
            input.Changed:Connect(function()
                if input.UserInputState == Enum.UserInputState.End then
                    dragging = false
                end
            end)
        end
    end)
    UserInputService.InputChanged:Connect(function(input)
        if dragging and (input.UserInputType == Enum.UserInputType.Touch
        or input.UserInputType == Enum.UserInputType.MouseMovement) then
            local delta = input.Position - dragStart
            main.Position = UDim2.new(
                startPos.X.Scale, startPos.X.Offset + delta.X,
                startPos.Y.Scale, startPos.Y.Offset + delta.Y
            )
        end
    end)

    local tabBar = new("ScrollingFrame", {
        Size = UDim2.new(1, 0, 0, 44),
        Position = UDim2.new(0, 0, 0, 48),
        BackgroundColor3 = Color3.fromRGB(24, 24, 34),
        BorderSizePixel = 0,
        ScrollBarThickness = 0,
        CanvasSize = UDim2.new(0, 0, 0, 44),
        ScrollingDirection = Enum.ScrollingDirection.X,
    }, main)

    local tabLayout = new("UIListLayout", {
        FillDirection = Enum.FillDirection.Horizontal,
        SortOrder = Enum.SortOrder.LayoutOrder,
        Padding = UDim.new(0, 6),
        VerticalAlignment = Enum.VerticalAlignment.Center,
    }, tabBar)
    new("UIPadding", {
        PaddingLeft = UDim.new(0, 6),
        PaddingRight = UDim.new(0, 6),
    }, tabBar)

    local content = new("Frame", {
        Size = UDim2.new(1, 0, 1, -96),
        Position = UDim2.new(0, 0, 0, 96),
        BackgroundColor3 = Color3.fromRGB(20, 20, 28),
        BorderSizePixel = 0,
    }, main)
    State.UI.Content = content

    local tabDefs = {
        { name = "Home", builder = buildHomeTab },
        { name = "Walk", builder = buildWalkTab },
        { name = "Click", builder = buildClickTab },
        { name = "Vehicle", builder = buildVehicleTab },
        { name = "Target", builder = buildTargetTab },
        { name = "ESP", builder = buildESPTab },
        { name = "Settings", builder = buildSettingsTab },
    }

    State.UI.Tabs = {}
    State.UI.TabButtons = {}

    for _, tab in ipairs(tabDefs) do
        local tabBtn = new("TextButton", {
            Size = UDim2.new(0, 84, 0, 34),
            BackgroundColor3 = Color3.fromRGB(35, 35, 48),
            Text = tab.name,
            TextColor3 = Color3.fromRGB(200, 200, 220),
            TextSize = 13,
            Font = Enum.Font.GothamMedium,
            BorderSizePixel = 0,
            AutoButtonColor = false,
        }, tabBar)
        corner(tabBtn, 6)
        State.UI.TabButtons[tab.name] = tabBtn

        local page = new("ScrollingFrame", {
            Size = UDim2.new(1, 0, 1, 0),
            BackgroundTransparency = 1,
            BorderSizePixel = 0,
            ScrollBarThickness = 4,
            ScrollBarImageColor3 = Color3.fromRGB(80, 80, 100),
            CanvasSize = UDim2.new(0, 0, 0, 0),
            Visible = false,
        }, content)

        new("UIPadding", {
            PaddingLeft = UDim.new(0, 10),
            PaddingRight = UDim.new(0, 10),
            PaddingTop = UDim.new(0, 10),
            PaddingBottom = UDim.new(0, 10),
        }, page)

        local pageLayout = new("UIListLayout", {
            SortOrder = Enum.SortOrder.LayoutOrder,
            Padding = UDim.new(0, 8),
        }, page)

        State.UI.Tabs[tab.name] = page
        tab.builder(page)

        pageLayout:GetPropertyChangedSignal("AbsoluteContentSize"):Connect(function()
            page.CanvasSize = UDim2.new(0, 0, 0, pageLayout.AbsoluteContentSize.Y + 20)
        end)

        tabBtn.MouseButton1Click:Connect(function()
            for name, pg in pairs(State.UI.Tabs) do
                pg.Visible = (name == tab.name)
            end
            for name, btn in pairs(State.UI.TabButtons) do
                local active = (name == tab.name)
                btn.BackgroundColor3 = active
                    and Color3.fromRGB(60, 120, 220)
                    or Color3.fromRGB(35, 35, 48)
                btn.TextColor3 = active
                    and Color3.fromRGB(255, 255, 255)
                    or Color3.fromRGB(200, 200, 220)
            end
        end)
    end

    tabLayout:GetPropertyChangedSignal("AbsoluteContentSize"):Connect(function()
        tabBar.CanvasSize = UDim2.new(0, tabLayout.AbsoluteContentSize.X + 16, 0, 44)
    end)

    State.UI.Tabs["Home"].Visible = true
    State.UI.TabButtons["Home"].BackgroundColor3 = Color3.fromRGB(60, 120, 220)
    State.UI.TabButtons["Home"].TextColor3 = Color3.fromRGB(255, 255, 255)
end

-- ============================================================================
-- BOOT
-- ============================================================================

buildUI()
print("[Fling Menu] Loaded — Life Together / Arceus X")
