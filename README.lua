-- Life Together Fling Menu v3.1 — Arceus X minimal
-- No optional functions, no continue, pure PlayerGui

local ok, err = pcall(function()
    local Players = game:GetService("Players")
    local UserInputService = game:GetService("UserInputService")
    local RunService = game:GetService("RunService")
    local Workspace = game:GetService("Workspace")

    local LP = Players.LocalPlayer
    if not LP then
        error("LocalPlayer nil")
    end

    local PlayerGui = LP:WaitForChild("PlayerGui", 20)
    if not PlayerGui then
        error("PlayerGui timeout")
    end

    -- destroy old
    local old = PlayerGui:FindFirstChild("FlingMenu")
    if old then
        old:Destroy()
    end

    local Config = {
        FlingPower = 5000,
        WalkFling = false,
        WalkRange = 12,
        ClickFling = false,
        VehicleFling = false,
        VehicleSpin = false,
        VehicleSpinStrength = 500,
        VehicleNoclip = false,
        LoopFling = false,
        ESPEnabled = false,
        ESPBoxes = true,
        ESPNames = true,
        ESPDistances = true,
        Target = nil,
    }

    local State = {
        Vehicle = nil,
        LoopThread = nil,
        OriginalPositions = {},
        ESPObjects = {},
        UI = {},
        FlingCooldowns = {},
        Errors = {},
        NoclipState = {},
        SpinVehicle = nil,
        SpinApplied = false,
        NoclipApplied = false,
    }

    local function new(class, props, parent)
        local inst = Instance.new(class)
        if props then
            for k, v in pairs(props) do
                inst[k] = v
            end
        end
        if parent then
            inst.Parent = parent
        end
        return inst
    end

    local function corner(parent, r)
        local c = Instance.new("UICorner")
        c.CornerRadius = UDim.new(0, r or 8)
        c.Parent = parent
        return c
    end

    local function stroke(parent, col, th)
        local s = Instance.new("UIStroke")
        s.Color = col or Color3.fromRGB(80, 80, 100)
        s.Thickness = th or 1
        s.Parent = parent
        return s
    end

    local function getChar(plr)
        if plr then
            return plr.Character
        end
        return nil
    end

    local function getHRP(char)
        if char then
            return char:FindFirstChild("HumanoidRootPart")
        end
        return nil
    end

    local function getHum(char)
        if char then
            return char:FindFirstChildOfClass("Humanoid")
        end
        return nil
    end

    local function addError(source, message)
        table.insert(State.Errors, 1, {
            time = os.date("%H:%M:%S"),
            source = tostring(source),
            message = tostring(message),
        })
        while #State.Errors > 30 do
            table.remove(State.Errors)
        end
        if State.UI.RefreshErrors then
            pcall(State.UI.RefreshErrors)
        end
    end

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
            task.delay(0.12, function()
                if bv and bv.Parent then
                    bv:Destroy()
                end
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
            local v = hrp.AssemblyLinearVelocity
            hrp.AssemblyLinearVelocity = Vector3.new(v.X, power, v.Z)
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

    local function stopVehicleSpin(vehicle)
        if not vehicle then return end
        for _, d in ipairs(vehicle:GetDescendants()) do
            if d:IsA("BodyAngularVelocity") and d.Name == "FlingMenuSpin" then
                d:Destroy()
            end
        end
    end

    local function applyVehicleSpin(vehicle, strength)
        if not vehicle or not vehicle.Parent then return end
        stopVehicleSpin(vehicle)
        local root = vehicle.PrimaryPart or vehicle:FindFirstChildWhichIsA("BasePart")
        if not root then return end
        local ang = math.clamp(strength, 10, 10000)
        local bav = Instance.new("BodyAngularVelocity")
        bav.Name = "FlingMenuSpin"
        bav.AngularVelocity = Vector3.new(0, ang, 0)
        bav.MaxTorque = Vector3.new(1e8, 1e8, 1e8)
        bav.P = 1e7
        bav.Parent = root
    end

    local function setVehicleNoclip(vehicle, enabled)
        if not vehicle then return end
        if enabled then
            if State.NoclipState[vehicle] then return end
            local orig = {}
            for _, part in ipairs(vehicle:GetDescendants()) do
                if part:IsA("BasePart") and not part:IsA("VehicleSeat") and not part:IsA("Seat") then
                    orig[part] = part.CanCollide
                    pcall(function()
                        part.CanCollide = false
                    end)
                end
            end
            State.NoclipState[vehicle] = orig
        else
            local orig = State.NoclipState[vehicle]
            if orig then
                for part, state in pairs(orig) do
                    if part and part.Parent then
                        pcall(function()
                            part.CanCollide = state
                        end)
                    end
                end
                State.NoclipState[vehicle] = nil
            end
        end
    end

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
        obj.HRP = hrp
        State.ESPObjects[plr] = obj
    end

    local function destroyESPFor(plr)
        local obj = State.ESPObjects[plr]
        if not obj then return end
        for _, v in pairs(obj) do
            if type(v) == "table" and v.billboard then
                v.billboard:Destroy()
            elseif typeof(v) == "Instance" and v:IsA("BillboardGui") then
                v:Destroy()
            end
        end
        State.ESPObjects[plr] = nil
    end

    local function clearAllESP()
        for plr in pairs(State.ESPObjects) do
            destroyESPFor(plr)
        end
    end

    local lastESP = 0
    RunService.RenderStepped:Connect(function()
        local s, e = pcall(function()
            local now = tick()
            if now - lastESP < 0.12 then return end
            lastESP = now
            if not Config.ESPEnabled then
                if next(State.ESPObjects) then
                    clearAllESP()
                end
                return
            end
            local localHRP = getHRP(LP.Character)
            for _, plr in ipairs(Players:GetPlayers()) do
                if plr \~= LP then
                    local char = getChar(plr)
                    local hrp = getHRP(char)
                    if hrp then
                        local obj = State.ESPObjects[plr]
                        if obj and obj.HRP \~= hrp then
                            destroyESPFor(plr)
                            obj = nil
                        end
                        if not obj then
                            createESPFor(plr)
                            obj = State.ESPObjects[plr]
                        end
                        if obj then
                            if obj.Dist and localHRP then
                                local d = (hrp.Position - localHRP.Position).Magnitude
                                obj.Dist.label.Text = math.floor(d) .. " studs"
                            end
                            if obj.Box then
                                obj.Box.frame.BorderColor3 = espColorFor(plr)
                            end
                            if obj.Name then
                                local nl = obj.Name:FindFirstChildOfClass("TextLabel")
                                if nl then
                                    nl.TextColor3 = espColorFor(plr)
                                end
                            end
                        end
                    else
                        if State.ESPObjects[plr] then
                            destroyESPFor(plr)
                        end
                    end
                end
            end
            for plr in pairs(State.ESPObjects) do
                if not Players:FindFirstChild(plr.Name) then
                    destroyESPFor(plr)
                end
            end
        end)
        if not s then
            addError("ESP", e)
        end
    end)

    local function startLoopFling()
        if State.LoopThread then return end
        local target = Config.Target
        if not target then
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
            State.LoopThread = nil
        end)
    end

    local function stopLoopFling()
        Config.LoopFling = false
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
            local s, e = pcall(function()
                if Config.WalkFling then
                    local hrp = getHRP(LP.Character)
                    if hrp then
                        local origin = hrp.Position
                        for _, plr in ipairs(Players:GetPlayers()) do
                            if plr \~= LP then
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
            if not s then
                addError("WalkFling", e)
            end
        end
    end)

    local function handleClickFling(pos)
        if not Config.ClickFling then return end
        local cam = Workspace.CurrentCamera
        if not cam then return end
        local ray = cam:ViewportPointToRay(pos.X, pos.Y)
        local filter = { cam }
        if LP.Character then
            table.insert(filter, LP.Character)
        end
        local params = RaycastParams.new()
        params.FilterType = Enum.RaycastFilterType.Exclude
        params.FilterDescendantsInstances = filter
        local result = Workspace:Raycast(ray.Origin, ray.Direction * 2000, params)
        if not result then return end
        local model = result.Instance:FindFirstAncestorOfClass("Model")
        if not model then return end
        local plr = Players:GetPlayerFromCharacter(model)
        if plr and plr \~= LP then
            flingChar(model, Config.FlingPower)
        end
    end

    local lastClickTime = 0
    local function debouncedClick(pos)
        local now = tick()
        if now - lastClickTime < 0.15 then return end
        lastClickTime = now
        handleClickFling(pos)
    end

    UserInputService.TouchTapInWorld:Connect(function(pos, processed)
        if processed then return end
        local s, e = pcall(debouncedClick, pos)
        if not s then
            addError("ClickFling", e)
        end
    end)

    UserInputService.InputBegan:Connect(function(input, processed)
        if processed then return end
        if input.UserInputType == Enum.UserInputType.MouseButton1 then
            local s, e = pcall(debouncedClick, input.Position)
            if not s then
                addError("ClickFling", e)
            end
        end
    end)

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
            end
        end
    end

    local lastVehicleFling = 0
    RunService.Heartbeat:Connect(function()
        local s, e = pcall(function()
            detectVehicle()
            if State.Vehicle and not State.Vehicle.Parent then
                State.NoclipState[State.Vehicle] = nil
                State.Vehicle = nil
                State.SpinVehicle = nil
                State.SpinApplied = false
                State.NoclipApplied = false
            end
            if State.SpinVehicle \~= State.Vehicle then
                if State.SpinVehicle then
                    stopVehicleSpin(State.SpinVehicle)
                    setVehicleNoclip(State.SpinVehicle, false)
                end
                State.SpinVehicle = State.Vehicle
                State.SpinApplied = false
                State.NoclipApplied = false
            end
            if not State.Vehicle then return end
            if Config.VehicleSpin \~= State.SpinApplied then
                if Config.VehicleSpin then
                    applyVehicleSpin(State.Vehicle, Config.VehicleSpinStrength)
                else
                    stopVehicleSpin(State.Vehicle)
                end
                State.SpinApplied = Config.VehicleSpin
            end
            if Config.VehicleSpin and State.Vehicle then
                local root = State.Vehicle.PrimaryPart or State.Vehicle:FindFirstChildWhichIsA("BasePart")
                if root then
                    local bav = root:FindFirstChild("FlingMenuSpin")
                    if bav then
                        bav.AngularVelocity = Vector3.new(0, math.clamp(Config.VehicleSpinStrength, 10, 10000), 0)
                    end
                end
            end
            if Config.VehicleNoclip \~= State.NoclipApplied then
                setVehicleNoclip(State.Vehicle, Config.VehicleNoclip)
                State.NoclipApplied = Config.VehicleNoclip
            end
            if Config.VehicleFling then
                if tick() - lastVehicleFling > 0.3 then
                    lastVehicleFling = tick()
                    flingVehicle(State.Vehicle, Config.FlingPower)
                end
            end
        end)
        if not s then
            addError("Vehicle", e)
        end
    end)

    local function setTarget(plr)
        Config.Target = plr
        if State.UI.TargetList then
            local targetId = plr and plr.UserId or nil
            for _, btn in ipairs(State.UI.TargetList:GetChildren()) do
                if btn:IsA("TextButton") then
                    if targetId and btn:GetAttribute("PlayerId") == targetId then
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
            if c:IsA("TextButton") then
                c:Destroy()
            end
        end
        for _, plr in ipairs(Players:GetPlayers()) do
            if plr \~= LP then
                local btn = new("TextButton", {
                    Size = UDim2.new(1, 0, 0, 48),
                    BackgroundColor3 = (Config.Target == plr) and Color3.fromRGB(80, 140, 220) or Color3.fromRGB(45, 45, 55),
                    TextColor3 = Color3.fromRGB(255, 255, 255),
                    Text = plr.DisplayName .. " (@" .. plr.Name .. ")",
                    TextSize = 14,
                    Font = Enum.Font.GothamMedium,
                    BorderSizePixel = 0,
                    AutoButtonColor = false,
                }, State.UI.TargetList)
                corner(btn, 6)
                btn:SetAttribute("PlayerId", plr.UserId)
                btn.MouseButton1Click:Connect(function()
                    setTarget(plr)
                end)
            end
        end
    end

    Players.PlayerAdded:Connect(function()
        task.wait(0.5)
        pcall(refreshTargetList)
    end)

    Players.PlayerRemoving:Connect(function(plr)
        if Config.Target == plr then
            if Config.LoopFling then
                stopLoopFling()
            end
            Config.Target = nil
        end
        State.OriginalPositions[plr] = nil
        State.FlingCooldowns[plr] = nil
        destroyESPFor(plr)
        task.wait(0.5)
        pcall(refreshTargetList)
    end)

    local function makeToggle(parent, label, initial, callback)
        local frame = new("Frame", {
            Size = UDim2.new(1, 0, 0, 52),
            BackgroundColor3 = Color3.fromRGB(30, 30, 42),
            BorderSizePixel = 0,
        }, parent)
        corner(frame, 8)
        new("TextLabel", {
            Size = UDim2.new(1, -96, 1, 0),
            Position = UDim2.new(0, 14, 0, 0),
            BackgroundTransparency = 1,
            Text = label,
            TextColor3 = Color3.fromRGB(255, 255, 255),
            TextSize = 14,
            Font = Enum.Font.GothamMedium,
            TextXAlignment = Enum.TextXAlignment.Left,
        }, frame)
        local toggle = new("TextButton", {
            Size = UDim2.new(0, 72, 0, 36),
            Position = UDim2.new(1, -84, 0.5, -18),
            BackgroundColor3 = initial and Color3.fromRGB(60, 180, 100) or Color3.fromRGB(60, 60, 75),
            Text = initial and "ON" or "OFF",
            TextColor3 = Color3.fromRGB(255, 255, 255),
            TextSize = 13,
            Font = Enum.Font.GothamBold,
            BorderSizePixel = 0,
            AutoButtonColor = false,
        }, frame)
        corner(toggle, 18)
        local state = initial
        local function apply(ns)
            state = ns
            toggle.BackgroundColor3 = state and Color3.fromRGB(60, 180, 100) or Color3.fromRGB(60, 60, 75)
            toggle.Text = state and "ON" or "OFF"
        end
        toggle.MouseButton1Click:Connect(function()
            local nextState = not state
            apply(nextState)
            if callback then
                local s, res = pcall(callback, nextState)
                if not s then
                    addError("Toggle:" .. label, res)
                    apply(not nextState)
                elseif res == false then
                    apply(not nextState)
                end
            end
        end)
        return frame
    end

    local function makeSlider(parent, label, min, max, initial, callback)
        local frame = new("Frame", {
            Size = UDim2.new(1, 0, 0, 72),
            BackgroundColor3 = Color3.fromRGB(30, 30, 42),
            BorderSizePixel = 0,
        }, parent)
        corner(frame, 8)
        new("TextLabel", {
            Size = UDim2.new(1, -90, 0, 26),
            Position = UDim2.new(0, 14, 0, 6),
            BackgroundTransparency = 1,
            Text = label,
            TextColor3 = Color3.fromRGB(255, 255, 255),
            TextSize = 14,
            Font = Enum.Font.GothamMedium,
            TextXAlignment = Enum.TextXAlignment.Left,
        }, frame)
        local valueText = new("TextLabel", {
            Size = UDim2.new(0, 80, 0, 26),
            Position = UDim2.new(1, -90, 0, 6),
            BackgroundTransparency = 1,
            Text = tostring(initial),
            TextColor3 = Color3.fromRGB(100, 180, 255),
            TextSize = 14,
            Font = Enum.Font.GothamBold,
            TextXAlignment = Enum.TextXAlignment.Right,
        }, frame)
        local bar = new("Frame", {
            Size = UDim2.new(1, -28, 0, 14),
            Position = UDim2.new(0, 14, 0, 46),
            BackgroundColor3 = Color3.fromRGB(50, 50, 65),
            BorderSizePixel = 0,
        }, frame)
        corner(bar, 7)
        local fill = new("Frame", {
            Size = UDim2.new((initial - min) / (max - min), 0, 1, 0),
            BackgroundColor3 = Color3.fromRGB(100, 180, 255),
            BorderSizePixel = 0,
        }, bar)
        corner(fill, 7)
        local knob = new("Frame", {
            Size = UDim2.new(0, 20, 0, 28),
            Position = UDim2.new(fill.Size.X.Scale, -10, 0.5, -14),
            BackgroundColor3 = Color3.fromRGB(255, 255, 255),
            BorderSizePixel = 0,
        }, bar)
        corner(knob, 10)
        local dragging = false
        local function update(x)
            local rel = math.clamp((x - bar.AbsolutePosition.X) / bar.AbsoluteSize.X, 0, 1)
            local value = math.floor(min + rel * (max - min))
            fill.Size = UDim2.new(rel, 0, 1, 0)
            knob.Position = UDim2.new(rel, -10, 0.5, -14)
            valueText.Text = tostring(value)
            if callback then
                local s, e = pcall(callback, value)
                if not s then
                    addError("Slider:" .. label, e)
                end
            end
        end
        local function beginDrag(input)
            if input.UserInputType == Enum.UserInputType.Touch or input.UserInputType == Enum.UserInputType.MouseButton1 then
                dragging = true
                update(input.Position.X)
            end
        end
        bar.InputBegan:Connect(beginDrag)
        fill.InputBegan:Connect(beginDrag)
        knob.InputBegan:Connect(beginDrag)
        UserInputService.InputChanged:Connect(function(input)
            if dragging and (input.UserInputType == Enum.UserInputType.Touch or input.UserInputType == Enum.UserInputType.MouseMovement) then
                update(input.Position.X)
            end
        end)
        UserInputService.InputEnded:Connect(function(input)
            if input.UserInputType == Enum.UserInputType.Touch or input.UserInputType == Enum.UserInputType.MouseButton1 then
                dragging = false
            end
        end)
        return frame
    end

    -- UI
    local screen = new("ScreenGui", {
        Name = "FlingMenu",
        ResetOnSpawn = false,
        IgnoreGuiInset = true,
        DisplayOrder = 999,
        ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
    }, PlayerGui)

    State.UI.Screen = screen

    local main = new("Frame", {
        Name = "Main",
        Size = UDim2.new(0, 340, 0, 520),
        Position = UDim2.new(0.5, 0, 0.5, 0),
        AnchorPoint = Vector2.new(0.5, 0.5),
        BackgroundColor3 = Color3.fromRGB(20, 20, 28),
        BorderSizePixel = 0,
        ClipsDescendants = true,
    }, screen)
    corner(main, 14)
    stroke(main, Color3.fromRGB(60, 60, 80), 1)
    State.UI.Main = main

    local uiScale = Instance.new("UIScale")
    uiScale.Scale = 1
    uiScale.Parent = main
    State.UI.Scale = uiScale

    local titleBar = new("Frame", {
        Size = UDim2.new(1, 0, 0, 56),
        BackgroundColor3 = Color3.fromRGB(30, 30, 42),
        BorderSizePixel = 0,
    }, main)

    new("TextLabel", {
        Size = UDim2.new(1, -70, 1, 0),
        Position = UDim2.new(0, 16, 0, 0),
        BackgroundTransparency = 1,
        Text = "Fling Menu — Life Together",
        TextColor3 = Color3.fromRGB(255, 255, 255),
        TextSize = 16,
        Font = Enum.Font.GothamBold,
        TextXAlignment = Enum.TextXAlignment.Left,
    }, titleBar)

    local closeBtn = new("TextButton", {
        Size = UDim2.new(0, 44, 0, 44),
        Position = UDim2.new(1, -50, 0, 6),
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
        Size = UDim2.new(0, 60, 0, 60),
        Position = UDim2.new(0, 20, 0.5, -30),
        BackgroundColor3 = Color3.fromRGB(60, 120, 220),
        Text = "F",
        TextColor3 = Color3.fromRGB(255, 255, 255),
        TextSize = 24,
        Font = Enum.Font.GothamBold,
        BorderSizePixel = 0,
        AutoButtonColor = false,
        Visible = false,
    }, screen)
    corner(bubble, 30)
    stroke(bubble, Color3.fromRGB(100, 160, 255), 2)

    closeBtn.MouseButton1Click:Connect(function()
        main.Visible = false
        bubble.Visible = true
    end)
    bubble.MouseButton1Click:Connect(function()
        main.Visible = true
        bubble.Visible = false
    end)

    local dragging, dragStart, startPos
    titleBar.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.Touch or input.UserInputType == Enum.UserInputType.MouseButton1 then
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
        if dragging and (input.UserInputType == Enum.UserInputType.Touch or input.UserInputType == Enum.UserInputType.MouseMovement) then
            local delta = input.Position - dragStart
            main.Position = UDim2.new(
                startPos.X.Scale, startPos.X.Offset + delta.X,
                startPos.Y.Scale, startPos.Y.Offset + delta.Y
            )
        end
    end)

    local tabBar = new("ScrollingFrame", {
        Size = UDim2.new(1, 0, 0, 50),
        Position = UDim2.new(0, 0, 0, 56),
        BackgroundColor3 = Color3.fromRGB(24, 24, 34),
        BorderSizePixel = 0,
        ScrollBarThickness = 0,
        CanvasSize = UDim2.new(0, 0, 0, 50),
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
        Size = UDim2.new(1, 0, 1, -106),
        Position = UDim2.new(0, 0, 0, 106),
        BackgroundColor3 = Color3.fromRGB(20, 20, 28),
        BorderSizePixel = 0,
    }, main)

    local function refreshUIScale()
        if not State.UI.Main or not State.UI.Scale then return end
        local cam = Workspace.CurrentCamera
        if not cam then return end
        local vp = cam.ViewportSize
        local scale = math.min(vp.X * 0.85 / 340, vp.Y * 0.72 / 520, 1.2)
        scale = math.max(scale, 0.65)
        State.UI.Scale.Scale = scale
    end

    -- tabs
    local tabs = {}
    local tabButtons = {}

    local function makePage(name)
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
        local layout = new("UIListLayout", {
            SortOrder = Enum.SortOrder.LayoutOrder,
            Padding = UDim.new(0, 8),
        }, page)
        layout:GetPropertyChangedSignal("AbsoluteContentSize"):Connect(function()
            page.CanvasSize = UDim2.new(0, 0, 0, layout.AbsoluteContentSize.Y + 20)
        end)
        tabs[name] = page
        return page
    end

    local function makeTabBtn(name)
        local btn = new("TextButton", {
            Size = UDim2.new(0, 94, 0, 40),
            BackgroundColor3 = Color3.fromRGB(35, 35, 48),
            Text = name,
            TextColor3 = Color3.fromRGB(200, 200, 220),
            TextSize = 13,
            Font = Enum.Font.GothamMedium,
            BorderSizePixel = 0,
            AutoButtonColor = false,
        }, tabBar)
        corner(btn, 6)
        tabButtons[name] = btn
        btn.MouseButton1Click:Connect(function()
            for n, pg in pairs(tabs) do
                pg.Visible = (n == name)
            end
            for n, b in pairs(tabButtons) do
                local active = (n == name)
                b.BackgroundColor3 = active and Color3.fromRGB(60, 120, 220) or Color3.fromRGB(35, 35, 48)
                b.TextColor3 = active and Color3.fromRGB(255, 255, 255) or Color3.fromRGB(200, 200, 220)
            end
            if name == "Errors" and State.UI.RefreshErrors then
                pcall(State.UI.RefreshErrors)
            end
        end)
        return btn
    end

    -- Home
    makeTabBtn("Home")
    local home = makePage("Home")
    local desc = new("TextLabel", {
        Size = UDim2.new(1, 0, 0, 110),
        BackgroundColor3 = Color3.fromRGB(30, 30, 42),
        Text = "Fling Menu v3.1 — Life Together\nArceus X Mobile\n\nHorizontal tabs\nTouch targets\nErrors tab\nAuto scale",
        TextColor3 = Color3.fromRGB(200, 200, 220),
        TextSize = 13,
        Font = Enum.Font.Gotham,
        BorderSizePixel = 0,
        TextWrapped = true,
        TextXAlignment = Enum.TextXAlignment.Left,
    }, home)
    corner(desc, 8)
    new("UIPadding", {
        PaddingLeft = UDim.new(0, 12),
        PaddingRight = UDim.new(0, 12),
        PaddingTop = UDim.new(0, 12),
        PaddingBottom = UDim.new(0, 12),
    }, desc)

    -- Walk
    makeTabBtn("Walk")
    local walk = makePage("Walk")
    makeToggle(walk, "WalkFling", Config.WalkFling, function(v)
        Config.WalkFling = v
    end)
    makeSlider(walk, "Walk Range (studs)", 3, 50, Config.WalkRange, function(v)
        Config.WalkRange = v
    end)

    -- Click
    makeTabBtn("Click")
    local click = makePage("Click")
    makeToggle(click, "ClickFling", Config.ClickFling, function(v)
        Config.ClickFling = v
    end)
    local clickInfo = new("TextLabel", {
        Size = UDim2.new(1, 0, 0, 80),
        BackgroundColor3 = Color3.fromRGB(30, 30, 42),
        Text = "Tap any player on screen to fling.\nUses Fling Power from Settings.",
        TextColor3 = Color3.fromRGB(180, 180, 200),
        TextSize = 12,
        Font = Enum.Font.Gotham,
        BorderSizePixel = 0,
        TextWrapped = true,
    }, click)
    corner(clickInfo, 8)
    new("UIPadding", {
        PaddingLeft = UDim.new(0, 12),
        PaddingRight = UDim.new(0, 12),
        PaddingTop = UDim.new(0, 10),
        PaddingBottom = UDim.new(0, 10),
    }, clickInfo)

    -- Vehicle
    makeTabBtn("Vehicle")
    local vehicle = makePage("Vehicle")
    makeToggle(vehicle, "Vehicle Fling", Config.VehicleFling, function(v)
        Config.VehicleFling = v
    end)
    makeToggle(vehicle, "Vehicle Spin", Config.VehicleSpin, function(v)
        Config.VehicleSpin = v
    end)
    makeSlider(vehicle, "Spin Strength (max 10K)", 10, 10000, Config.VehicleSpinStrength, function(v)
        Config.VehicleSpinStrength = v
    end)
    makeToggle(vehicle, "Vehicle Noclip", Config.VehicleNoclip, function(v)
        Config.VehicleNoclip = v
    end)
    local vehInfo = new("TextLabel", {
        Size = UDim2.new(1, 0, 0, 90),
        BackgroundColor3 = Color3.fromRGB(30, 30, 42),
        Text = "Enter a vehicle once.\nFling: lift car.\nSpin: rotate.\nNoclip: no collision (skips seats).",
        TextColor3 = Color3.fromRGB(180, 180, 200),
        TextSize = 12,
        Font = Enum.Font.Gotham,
        BorderSizePixel = 0,
        TextWrapped = true,
    }, vehicle)
    corner(vehInfo, 8)
    new("UIPadding", {
        PaddingLeft = UDim.new(0, 12),
        PaddingRight = UDim.new(0, 12),
        PaddingTop = UDim.new(0, 10),
        PaddingBottom = UDim.new(0, 10),
    }, vehInfo)

    -- Target
    makeTabBtn("Target")
    local targetPage = makePage("Target")
    local refresh = new("TextButton", {
        Size = UDim2.new(1, 0, 0, 48),
        BackgroundColor3 = Color3.fromRGB(60, 120, 220),
        Text = "Refresh Player List",
        TextColor3 = Color3.fromRGB(255, 255, 255),
        TextSize = 14,
        Font = Enum.Font.GothamBold,
        BorderSizePixel = 0,
        AutoButtonColor = false,
    }, targetPage)
    corner(refresh, 8)
    local list = new("ScrollingFrame", {
        Size = UDim2.new(1, 0, 0, 200),
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        ScrollBarThickness = 4,
        CanvasSize = UDim2.new(0, 0, 0, 0),
    }, targetPage)
    local listLayout = new("UIListLayout", {
        SortOrder = Enum.SortOrder.LayoutOrder,
        Padding = UDim.new(0, 4),
    }, list)
    listLayout:GetPropertyChangedSignal("AbsoluteContentSize"):Connect(function()
        list.CanvasSize = UDim2.new(0, 0, 0, listLayout.AbsoluteContentSize.Y + 10)
    end)
    State.UI.TargetList = list
    refresh.MouseButton1Click:Connect(function()
        pcall(refreshTargetList)
    end)
    task.defer(function()
        pcall(refreshTargetList)
    end)
    makeToggle(targetPage, "Loop Fling (Target)", Config.LoopFling, function(v)
        if v then
            if not Config.Target then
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

    -- ESP
    makeTabBtn("ESP")
    local esp = makePage("ESP")
    makeToggle(esp, "ESP Enabled", Config.ESPEnabled, function(v)
        Config.ESPEnabled = v
        if not v then
            clearAllESP()
        end
    end)
    makeToggle(esp, "ESP Boxes", Config.ESPBoxes, function(v)
        Config.ESPBoxes = v
        clearAllESP()
    end)
    makeToggle(esp, "ESP Names", Config.ESPNames, function(v)
        Config.ESPNames = v
        clearAllESP()
    end)
    makeToggle(esp, "ESP Distances", Config.ESPDistances, function(v)
        Config.ESPDistances = v
        clearAllESP()
    end)

    -- Settings
    makeTabBtn("Settings")
    local settings = makePage("Settings")
    makeSlider(settings, "Fling Power", 100, 10000, Config.FlingPower, function(v)
        Config.FlingPower = v
    end)

    -- Errors
    makeTabBtn("Errors")
    local errPage = makePage("Errors")
    local copyAll = new("TextButton", {
        Size = UDim2.new(1, 0, 0, 48),
        BackgroundColor3 = Color3.fromRGB(60, 120, 220),
        Text = "Copy All Errors",
        TextColor3 = Color3.fromRGB(255, 255, 255),
        TextSize = 14,
        Font = Enum.Font.GothamBold,
        BorderSizePixel = 0,
        AutoButtonColor = false,
    }, errPage)
    corner(copyAll, 8)
    copyAll.MouseButton1Click:Connect(function()
        if #State.Errors == 0 then
            copyAll.Text = "Nothing to copy"
            task.delay(1.5, function()
                if copyAll.Parent then
                    copyAll.Text = "Copy All Errors"
                end
            end)
            return
        end
        local buf = {}
        for _, e in ipairs(State.Errors) do
            table.insert(buf, string.format("[%s] %s: %s", e.time, e.source, e.message))
        end
        local text = table.concat(buf, "\n")
        local copied = false
        pcall(function()
            if type(setclipboard) == "function" then
                setclipboard(text)
                copied = true
            elseif type(toclipboard) == "function" then
                toclipboard(text)
                copied = true
            elseif type(writefile) == "function" then
                writefile("flingmenu_errors.txt", text)
                copied = true
            end
        end)
        copyAll.Text = copied and "Copied!" or "Copy failed"
        task.delay(1.5, function()
            if copyAll.Parent then
                copyAll.Text = "Copy All Errors"
            end
        end)
    end)
    local clearBtn = new("TextButton", {
        Size = UDim2.new(1, 0, 0, 44),
        BackgroundColor3 = Color3.fromRGB(150, 60, 60),
        Text = "Clear Errors",
        TextColor3 = Color3.fromRGB(255, 255, 255),
        TextSize = 13,
        Font = Enum.Font.GothamBold,
        BorderSizePixel = 0,
        AutoButtonColor = false,
    }, errPage)
    corner(clearBtn, 8)
    clearBtn.MouseButton1Click:Connect(function()
        table.clear(State.Errors)
        if State.UI.RefreshErrors then
            pcall(State.UI.RefreshErrors)
        end
    end)
    local errList = new("ScrollingFrame", {
        Size = UDim2.new(1, 0, 0, 260),
        BackgroundColor3 = Color3.fromRGB(26, 26, 36),
        BorderSizePixel = 0,
        ScrollBarThickness = 4,
        CanvasSize = UDim2.new(0, 0, 0, 0),
    }, errPage)
    corner(errList, 8)
    local errLayout = new("UIListLayout", {
        SortOrder = Enum.SortOrder.LayoutOrder,
        Padding = UDim.new(0, 4),
    }, errList)
    new("UIPadding", {
        PaddingLeft = UDim.new(0, 6),
        PaddingRight = UDim.new(0, 6),
        PaddingTop = UDim.new(0, 6),
        PaddingBottom = UDim.new(0, 6),
    }, errList)
    errLayout:GetPropertyChangedSignal("AbsoluteContentSize"):Connect(function()
        errList.CanvasSize = UDim2.new(0, 0, 0, errLayout.AbsoluteContentSize.Y + 12)
    end)
    State.UI.ErrorList = errList
    local function refreshErrors()
        if not State.UI.ErrorList then return end
        for _, c in ipairs(State.UI.ErrorList:GetChildren()) do
            if c:IsA("Frame") or c:IsA("TextButton") or c:IsA("TextLabel") then
                c:Destroy()
            end
        end
        if #State.Errors == 0 then
            new("TextLabel", {
                Size = UDim2.new(1, 0, 0, 40),
                BackgroundTransparency = 1,
                Text = "No errors logged.",
                TextColor3 = Color3.fromRGB(140, 140, 160),
                TextSize = 13,
                Font = Enum.Font.Gotham,
            }, State.UI.ErrorList)
            return
        end
        for i, e in ipairs(State.Errors) do
            local item = new("Frame", {
                Size = UDim2.new(1, 0, 0, 62),
                BackgroundColor3 = Color3.fromRGB(40, 32, 40),
                BorderSizePixel = 0,
                LayoutOrder = i,
            }, State.UI.ErrorList)
            corner(item, 6)
            new("TextLabel", {
                Size = UDim2.new(1, -48, 0, 20),
                Position = UDim2.new(0, 8, 0, 4),
                BackgroundTransparency = 1,
                Text = string.format("[%s] %s", e.time, e.source),
                TextColor3 = Color3.fromRGB(255, 180, 100),
                TextSize = 11,
                Font = Enum.Font.GothamBold,
                TextXAlignment = Enum.TextXAlignment.Left,
            }, item)
            new("TextLabel", {
                Size = UDim2.new(1, -48, 0, 34),
                Position = UDim2.new(0, 8, 0, 24),
                BackgroundTransparency = 1,
                Text = e.message,
                TextColor3 = Color3.fromRGB(220, 220, 220),
                TextSize = 11,
                Font = Enum.Font.Gotham,
                TextXAlignment = Enum.TextXAlignment.Left,
                TextWrapped = true,
            }, item)
        end
    end
    State.UI.RefreshErrors = refreshErrors
    refreshErrors()

    tabLayout:GetPropertyChangedSignal("AbsoluteContentSize"):Connect(function()
        tabBar.CanvasSize = UDim2.new(0, tabLayout.AbsoluteContentSize.X + 16, 0, 50)
    end)

    tabs["Home"].Visible = true
    tabButtons["Home"].BackgroundColor3 = Color3.fromRGB(60, 120, 220)
    tabButtons["Home"].TextColor3 = Color3.fromRGB(255, 255, 255)

    refreshUIScale()
    local cam = Workspace.CurrentCamera
    if cam then
        cam:GetPropertyChangedSignal("ViewportSize"):Connect(refreshUIScale)
    end
    Workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(function()
        refreshUIScale()
        local c = Workspace.CurrentCamera
        if c then
            c:GetPropertyChangedSignal("ViewportSize"):Connect(refreshUIScale)
        end
    end)

    print("[Fling Menu v3.1] Loaded")
end)

if not ok then
    warn("[Fling Menu] FATAL: " .. tostring(err))
end
