-- FlingMenu v3.3 | LocalScript in StarterPlayerScripts (Executor + Mobile)
-- Toggle: tap the round "F" bubble (no keybind, mobile build). Close with X.

local ok, err = pcall(function()
    local Players          = game:GetService("Players")
    local UserInputService = game:GetService("UserInputService")
    local RunService       = game:GetService("RunService")
    local Workspace        = game:GetService("Workspace")

    local LP = Players.LocalPlayer
    if not LP then error("LocalPlayer nil") end
    local PlayerGui = LP:WaitForChild("PlayerGui", 20)
    if not PlayerGui then error("PlayerGui timeout") end

    -- re-run safe: Destroying fires the old instance's cleanup
    local old = PlayerGui:FindFirstChild("FlingMenu")
    if old then old:Destroy() end

    local Config = {
        FlingPower = 5000,
        ClickTime = 1.2,
        WalkFling = false,
        ClickFling = false,
        VehicleFling = false, VehicleSpin = false, VehicleSpinStrength = 500,
        VehicleNoclip = false, LoopFling = false,
        ESPEnabled = false, ESPBoxes = true, ESPNames = true, ESPDistances = true,
        Target = nil,
    }

    local State = {
        Vehicles = {}, SpinObjs = {}, NoclipState = {}, ESPObjects = {},
        UI = {}, Errors = {},
    }

    local conns, cleaned = {}, false
    local flingBusy = false
    local function bind(signal, fn)
        local c = signal:Connect(fn)
        conns[#conns + 1] = c
        return c
    end

    -- Drawing (executor) is the main ESP method; Billboard is the fallback
    local drawingOk = false
    pcall(function()
        local t = Drawing.new("Square")
        t:Remove()
        drawingOk = true
    end)

    local function new(class, props, parent)
        local inst = Instance.new(class)
        if props then for k, v in pairs(props) do inst[k] = v end end
        if parent then inst.Parent = parent end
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
    local function pad(parent, l, r, t, b)
        return new("UIPadding", {
            PaddingLeft = UDim.new(0, l), PaddingRight = UDim.new(0, r),
            PaddingTop = UDim.new(0, t), PaddingBottom = UDim.new(0, b),
        }, parent)
    end

    local function getChar(plr) return plr and plr.Character or nil end
    local function getHRP(char) return char and char:FindFirstChild("HumanoidRootPart") or nil end
    local function getHum(char) return char and char:FindFirstChildOfClass("Humanoid") or nil end

    local function addError(source, message)
        table.insert(State.Errors, 1, {
            time = os.date("%H:%M:%S"), source = tostring(source), message = tostring(message),
        })
        while #State.Errors > 30 do table.remove(State.Errors) end
        if State.UI.RefreshErrors then pcall(State.UI.RefreshErrors) end
    end

    ------------------------------------------------------------ TOUCH FLING (click / loop)
    -- Teleports MY character onto the target, spins at huge velocity so the
    -- collision throws them, then puts me back at my original position.
    local function touchFling(targetChar)
        if flingBusy or cleaned then return end
        local myChar = LP.Character
        local myHRP, myHum = getHRP(myChar), getHum(myChar)
        local tHRP, tHum = getHRP(targetChar), getHum(targetChar)
        if not myHRP or not myHum or myHum.Health <= 0 then return end
        if not tHRP or not tHum or tHum.Health <= 0 then return end

        flingBusy = true
        local origCF = myHRP.CFrame
        local power = Config.FlingPower
        local t0 = os.clock()

        while not cleaned and os.clock() - t0 < Config.ClickTime do
            RunService.Heartbeat:Wait()
            if LP.Character ~= myChar then break end
            myHRP = getHRP(myChar)
            tHRP = getHRP(targetChar)
            if not myHRP or not tHRP or not targetChar.Parent then break end
            local predicted = tHRP.Position + tHRP.AssemblyLinearVelocity * 0.08
            myHRP.CFrame = CFrame.new(predicted) * CFrame.Angles(0, math.rad((os.clock() * 3600) % 360), 0)
            myHRP.AssemblyLinearVelocity = Vector3.new(power, power, power)
            myHRP.AssemblyAngularVelocity = Vector3.new(power * 10, power * 10, power * 10)
        end

        local finalHRP = getHRP(LP.Character)
        if finalHRP and LP.Character == myChar then
            finalHRP.AssemblyLinearVelocity = Vector3.zero
            finalHRP.AssemblyAngularVelocity = Vector3.zero
            finalHRP.CFrame = origCF
        end
        flingBusy = false
    end

    ------------------------------------------------------------ WALK FLING
    -- Classic velocity spoof: huge velocity on Heartbeat (physics sees it and
    -- throws anyone I touch), real velocity restored on RenderStepped/Stepped.
    local wfLin, wfAng = nil, nil
    bind(RunService.Heartbeat, function()
        if not Config.WalkFling or flingBusy then wfLin, wfAng = nil, nil return end
        local hrp = getHRP(LP.Character)
        if not hrp then wfLin, wfAng = nil, nil return end
        local P = Config.FlingPower
        wfLin, wfAng = hrp.AssemblyLinearVelocity, hrp.AssemblyAngularVelocity
        hrp.AssemblyLinearVelocity = wfLin * P + Vector3.new(0, P, 0)
        hrp.AssemblyAngularVelocity = Vector3.new(0, P, 0)
    end)
    bind(RunService.RenderStepped, function()
        if wfLin then
            local hrp = getHRP(LP.Character)
            if hrp then
                hrp.AssemblyLinearVelocity = wfLin
                hrp.AssemblyAngularVelocity = wfAng
            end
        end
    end)
    bind(RunService.Stepped, function()
        if wfLin then
            local hrp = getHRP(LP.Character)
            if hrp then
                hrp.AssemblyLinearVelocity = wfLin + Vector3.new(0, 0.1, 0)
                hrp.AssemblyAngularVelocity = wfAng
            end
            wfLin, wfAng = nil, nil
        end
    end)
    bind(LP.CharacterAdded, function() wfLin, wfAng = nil, nil end)

    ------------------------------------------------------------ VEHICLES (persist after exit)
    local function topModel(inst)
        local m = inst:FindFirstAncestorOfClass("Model")
        while m and m.Parent and m.Parent:IsA("Model") do m = m.Parent end
        return m
    end

    local function vehicleRoot(vehicle)
        return vehicle.PrimaryPart or vehicle:FindFirstChildWhichIsA("BasePart", true)
    end

    local function stopVehicleSpin(vehicle)
        local obj = State.SpinObjs[vehicle]
        if obj then
            if obj.av then obj.av:Destroy() end
            if obj.att then obj.att:Destroy() end
            State.SpinObjs[vehicle] = nil
        end
    end

    local function applyVehicleSpin(vehicle, strength)
        local ang = math.clamp(strength, 10, 10000)
        local obj = State.SpinObjs[vehicle]
        if obj and obj.av and obj.av.Parent then
            obj.av.AngularVelocity = Vector3.new(0, ang, 0)
            return
        end
        stopVehicleSpin(vehicle)
        local root = vehicleRoot(vehicle)
        if not root then return end
        local att = Instance.new("Attachment")
        att.Name = "FlingMenuSpinAtt"
        att.Parent = root
        local av = Instance.new("AngularVelocity")
        av.Name = "FlingMenuSpin"
        av.Attachment0 = att
        av.RelativeTo = Enum.ActuatorRelativeTo.World
        av.MaxTorque = math.huge
        av.AngularVelocity = Vector3.new(0, ang, 0)
        av.Parent = root
        State.SpinObjs[vehicle] = { av = av, att = att }
    end

    local function setVehicleNoclip(vehicle, enabled)
        if enabled then
            local orig = State.NoclipState[vehicle] or {}
            for _, part in ipairs(vehicle:GetDescendants()) do
                if part:IsA("BasePart") and not part:IsA("Seat") and not part:IsA("VehicleSeat")
                    and orig[part] == nil then
                    orig[part] = part.CanCollide
                    pcall(function() part.CanCollide = false end)
                end
            end
            State.NoclipState[vehicle] = orig
        else
            local orig = State.NoclipState[vehicle]
            if orig then
                for part, st in pairs(orig) do
                    if part and part.Parent then
                        pcall(function() part.CanCollide = st end)
                    end
                end
                State.NoclipState[vehicle] = nil
            end
        end
    end

    local function dropVehicle(vehicle)
        stopVehicleSpin(vehicle)
        State.NoclipState[vehicle] = nil
        State.Vehicles[vehicle] = nil
    end

    local function releaseVehicle(vehicle)
        stopVehicleSpin(vehicle)
        setVehicleNoclip(vehicle, false)
    end

    local function flingVehicle(vehicle, power)
        local capped = math.clamp(power, 100, 600)
        for _, part in ipairs(vehicle:GetDescendants()) do
            if part:IsA("BasePart") then
                pcall(function() part.AssemblyLinearVelocity = Vector3.new(0, capped, 0) end)
            end
        end
    end

    local function detectVehicle()
        local hum = getHum(LP.Character)
        local seat = hum and hum.SeatPart
        if seat then
            local veh = topModel(seat)
            if veh and not State.Vehicles[veh] then State.Vehicles[veh] = true end
        end
    end

    ------------------------------------------------------------ ESP
    local function espColorFor(plr)
        if plr == Config.Target then return Color3.fromRGB(255, 220, 60) end
        return Color3.fromRGB(255, 70, 70)
    end

    local function destroyESPFor(plr)
        local obj = State.ESPObjects[plr]
        if not obj then return end
        if obj.drawing then
            for _, d in pairs(obj.drawing) do
                pcall(function() d:Remove() end)
            end
        end
        if obj.gui then
            for _, g in pairs(obj.gui) do pcall(function() g:Destroy() end) end
        end
        State.ESPObjects[plr] = nil
    end

    local function clearAllESP()
        for plr in pairs(State.ESPObjects) do destroyESPFor(plr) end
    end

    local function createESPFor(plr, hrp)
        local obj = { HRP = hrp }
        if drawingOk then
            local box = Drawing.new("Square")
            box.Thickness = 1
            box.Filled = false
            box.Visible = false
            local nameT = Drawing.new("Text")
            nameT.Size = 14
            nameT.Center = true
            nameT.Outline = true
            nameT.Visible = false
            local distT = Drawing.new("Text")
            distT.Size = 12
            distT.Center = true
            distT.Outline = true
            distT.Visible = false
            obj.drawing = { box = box, name = nameT, dist = distT }
        else
            local bbName = new("BillboardGui", {
                Name = "ESP_Name", Adornee = hrp, AlwaysOnTop = true,
                Size = UDim2.fromOffset(200, 24), StudsOffset = Vector3.new(0, 3, 0),
            }, hrp)
            local nameL = new("TextLabel", {
                Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1,
                Text = plr.DisplayName, TextSize = 14, Font = Enum.Font.GothamBold,
                TextStrokeTransparency = 0,
            }, bbName)
            local bbDist = new("BillboardGui", {
                Name = "ESP_Dist", Adornee = hrp, AlwaysOnTop = true,
                Size = UDim2.fromOffset(200, 20), StudsOffset = Vector3.new(0, 2, 0),
            }, hrp)
            local distL = new("TextLabel", {
                Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Text = "...",
                TextColor3 = Color3.fromRGB(210, 210, 220), TextSize = 12,
                Font = Enum.Font.Gotham, TextStrokeTransparency = 0,
            }, bbDist)
            local bbBox = new("BillboardGui", {
                Name = "ESP_Box", Adornee = hrp, AlwaysOnTop = true,
                Size = UDim2.fromOffset(60, 100),
            }, hrp)
            local frame = new("Frame", {
                Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, BorderSizePixel = 2,
            }, bbBox)
            obj.gui = { bbName, bbDist, bbBox }
            obj.nameL, obj.distL, obj.frame = nameL, distL, frame
            obj.bbName, obj.bbDist, obj.bbBox = bbName, bbDist, bbBox
        end
        State.ESPObjects[plr] = obj
        return obj
    end

    local function updateESP()
        if not Config.ESPEnabled then
            if next(State.ESPObjects) then clearAllESP() end
            return
        end
        local cam = Workspace.CurrentCamera
        if not cam then return end
        local localHRP = getHRP(LP.Character)

        for _, plr in ipairs(Players:GetPlayers()) do
            if plr ~= LP then
                local char = getChar(plr)
                local hrp, hum = getHRP(char), getHum(char)
                if hrp and hum and hum.Health > 0 then
                    local obj = State.ESPObjects[plr]
                    if obj and obj.HRP ~= hrp then
                        destroyESPFor(plr)
                        obj = nil
                    end
                    if not obj then obj = createESPFor(plr, hrp) end
                    local col = espColorFor(plr)
                    local dist = localHRP and math.floor((hrp.Position - localHRP.Position).Magnitude) or 0

                    if obj.drawing then
                        local pos, onScreen = cam:WorldToViewportPoint(hrp.Position)
                        local d = obj.drawing
                        if onScreen and pos.Z > 0 then
                            local top = cam:WorldToViewportPoint(hrp.Position + Vector3.new(0, 3, 0))
                            local bot = cam:WorldToViewportPoint(hrp.Position - Vector3.new(0, 3, 0))
                            local h = math.abs(bot.Y - top.Y)
                            local w = h * 0.6
                            d.box.Size = Vector2.new(w, h)
                            d.box.Position = Vector2.new(pos.X - w / 2, top.Y)
                            d.box.Color = col
                            d.box.Visible = Config.ESPBoxes
                            d.name.Text = plr.DisplayName
                            d.name.Color = col
                            d.name.Position = Vector2.new(pos.X, top.Y - 18)
                            d.name.Visible = Config.ESPNames
                            d.dist.Text = dist .. " studs"
                            d.dist.Color = Color3.fromRGB(210, 210, 220)
                            d.dist.Position = Vector2.new(pos.X, bot.Y + 2)
                            d.dist.Visible = Config.ESPDistances
                        else
                            d.box.Visible, d.name.Visible, d.dist.Visible = false, false, false
                        end
                    else
                        obj.bbName.Enabled = Config.ESPNames
                        obj.bbDist.Enabled = Config.ESPDistances
                        obj.bbBox.Enabled = Config.ESPBoxes
                        obj.nameL.TextColor3 = col
                        obj.frame.BorderColor3 = col
                        obj.distL.Text = dist .. " studs"
                    end
                elseif State.ESPObjects[plr] then
                    destroyESPFor(plr)
                end
            end
        end
        for plr in pairs(State.ESPObjects) do
            if not plr.Parent then destroyESPFor(plr) end
        end
    end

    bind(RunService.RenderStepped, function()
        local s, e = pcall(updateESP)
        if not s then addError("ESP", e) end
    end)

    ------------------------------------------------------------ MAIN TICK (loop fling + vehicles)
    local lastLoop, lastVeh, lastNoclip = 0, 0, 0
    local prevSpin, prevNoclip = false, false

    bind(RunService.Heartbeat, function()
        local s, e = pcall(function()
            local now = os.clock()

            -- loop fling (touch method on the selected target)
            if Config.LoopFling and not flingBusy and now - lastLoop >= 0.4 then
                local t = Config.Target
                local tc = t and t.Parent and getChar(t)
                if tc and getHRP(tc) then
                    lastLoop = now
                    task.spawn(function()
                        local ok2, e2 = pcall(touchFling, tc)
                        if not ok2 then
                            flingBusy = false
                            addError("LoopFling", e2)
                        end
                    end)
                end
            end

            -- vehicles: stay controlled whether or not I'm seated
            detectVehicle()

            if prevSpin and not Config.VehicleSpin then
                for veh in pairs(State.Vehicles) do stopVehicleSpin(veh) end
            end
            if prevNoclip and not Config.VehicleNoclip then
                for veh in pairs(State.Vehicles) do setVehicleNoclip(veh, false) end
            end
            prevSpin, prevNoclip = Config.VehicleSpin, Config.VehicleNoclip

            for veh in pairs(State.Vehicles) do
                if not veh.Parent then
                    dropVehicle(veh)
                else
                    if Config.VehicleSpin then
                        applyVehicleSpin(veh, Config.VehicleSpinStrength)
                    end
                    if Config.VehicleNoclip and now - lastNoclip > 0.5 then
                        setVehicleNoclip(veh, true)
                    end
                    if Config.VehicleFling and now - lastVeh > 0.3 then
                        flingVehicle(veh, Config.FlingPower)
                    end
                end
            end
            if now - lastNoclip > 0.5 then lastNoclip = now end
            if now - lastVeh > 0.3 then lastVeh = now end
        end)
        if not s then addError("Tick", e) end
    end)

    ------------------------------------------------------------ CLICK / TAP FLING
    local function handleClickFling(pos)
        if not Config.ClickFling or flingBusy then return end
        local cam = Workspace.CurrentCamera
        if not cam then return end
        local ray = cam:ViewportPointToRay(pos.X, pos.Y)
        local params = RaycastParams.new()
        params.FilterType = Enum.RaycastFilterType.Exclude
        local filter = {}
        if LP.Character then filter[#filter + 1] = LP.Character end
        params.FilterDescendantsInstances = filter
        local result = Workspace:Raycast(ray.Origin, ray.Direction * 2000, params)
        if not result then return end
        local model = result.Instance:FindFirstAncestorOfClass("Model")
        if not model then return end
        local plr = Players:GetPlayerFromCharacter(model)
        if plr and plr ~= LP then
            task.spawn(function()
                local ok2, e2 = pcall(touchFling, model)
                if not ok2 then
                    flingBusy = false
                    addError("ClickFling", e2)
                end
            end)
        end
    end

    local lastClickTime = 0
    bind(UserInputService.TouchTapInWorld, function(pos, processed)
        if processed then return end
        local now = os.clock()
        if now - lastClickTime < 0.15 then return end
        lastClickTime = now
        local s, e = pcall(handleClickFling, pos)
        if not s then addError("ClickFling", e) end
    end)

    ------------------------------------------------------------ TARGET LIST
    local function setTarget(plr)
        Config.Target = plr
        if State.UI.TargetList then
            local id = plr and plr.UserId or nil
            for _, btn in ipairs(State.UI.TargetList:GetChildren()) do
                if btn:IsA("TextButton") then
                    btn.BackgroundColor3 = (id and btn:GetAttribute("PlayerId") == id)
                        and Color3.fromRGB(80, 140, 220) or Color3.fromRGB(45, 45, 55)
                end
            end
        end
    end

    local function refreshTargetList()
        if cleaned or not State.UI.TargetList then return end
        for _, c in ipairs(State.UI.TargetList:GetChildren()) do
            if c:IsA("TextButton") then c:Destroy() end
        end
        for _, plr in ipairs(Players:GetPlayers()) do
            if plr ~= LP then
                local btn = new("TextButton", {
                    Size = UDim2.new(1, 0, 0, 48),
                    BackgroundColor3 = (Config.Target == plr) and Color3.fromRGB(80, 140, 220)
                        or Color3.fromRGB(45, 45, 55),
                    TextColor3 = Color3.fromRGB(255, 255, 255),
                    Text = plr.DisplayName .. " (@" .. plr.Name .. ")",
                    TextSize = 14, Font = Enum.Font.GothamMedium,
                    BorderSizePixel = 0, AutoButtonColor = false,
                }, State.UI.TargetList)
                corner(btn, 6)
                btn:SetAttribute("PlayerId", plr.UserId)
                btn.MouseButton1Click:Connect(function() setTarget(plr) end)
            end
        end
    end

    bind(Players.PlayerAdded, function()
        task.delay(0.5, function() pcall(refreshTargetList) end)
    end)

    bind(Players.PlayerRemoving, function(plr)
        if Config.Target == plr then
            Config.LoopFling = false
            Config.Target = nil
        end
        destroyESPFor(plr)
        task.delay(0.5, function() pcall(refreshTargetList) end)
    end)

    ------------------------------------------------------------ UI HELPERS
    local function makeToggle(parent, label, initial, callback)
        local frame = new("Frame", {
            Size = UDim2.new(1, 0, 0, 52),
            BackgroundColor3 = Color3.fromRGB(30, 30, 42), BorderSizePixel = 0,
        }, parent)
        corner(frame, 8)
        new("TextLabel", {
            Size = UDim2.new(1, -96, 1, 0), Position = UDim2.fromOffset(14, 0),
            BackgroundTransparency = 1, Text = label,
            TextColor3 = Color3.fromRGB(255, 255, 255), TextSize = 14,
            Font = Enum.Font.GothamMedium, TextXAlignment = Enum.TextXAlignment.Left,
        }, frame)
        local toggle = new("TextButton", {
            Size = UDim2.fromOffset(72, 36), Position = UDim2.new(1, -84, 0.5, -18),
            BackgroundColor3 = initial and Color3.fromRGB(60, 180, 100) or Color3.fromRGB(60, 60, 75),
            Text = initial and "ON" or "OFF", TextColor3 = Color3.fromRGB(255, 255, 255),
            TextSize = 13, Font = Enum.Font.GothamBold, BorderSizePixel = 0, AutoButtonColor = false,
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

    local function makeSlider(parent, label, min, max, initial, callback, display)
        local frame = new("Frame", {
            Size = UDim2.new(1, 0, 0, 72),
            BackgroundColor3 = Color3.fromRGB(30, 30, 42), BorderSizePixel = 0,
        }, parent)
        corner(frame, 8)
        new("TextLabel", {
            Size = UDim2.new(1, -90, 0, 26), Position = UDim2.fromOffset(14, 6),
            BackgroundTransparency = 1, Text = label,
            TextColor3 = Color3.fromRGB(255, 255, 255), TextSize = 14,
            Font = Enum.Font.GothamMedium, TextXAlignment = Enum.TextXAlignment.Left,
        }, frame)
        local function fmt(v) return display and display(v) or tostring(v) end
        local valueText = new("TextLabel", {
            Size = UDim2.fromOffset(80, 26), Position = UDim2.new(1, -90, 0, 6),
            BackgroundTransparency = 1, Text = fmt(initial),
            TextColor3 = Color3.fromRGB(100, 180, 255), TextSize = 14,
            Font = Enum.Font.GothamBold, TextXAlignment = Enum.TextXAlignment.Right,
        }, frame)
        local bar = new("Frame", {
            Size = UDim2.new(1, -28, 0, 14), Position = UDim2.fromOffset(14, 46),
            BackgroundColor3 = Color3.fromRGB(50, 50, 65), BorderSizePixel = 0,
        }, frame)
        corner(bar, 7)
        local rel0 = math.clamp((initial - min) / (max - min), 0, 1)
        local fill = new("Frame", {
            Size = UDim2.fromScale(rel0, 1),
            BackgroundColor3 = Color3.fromRGB(100, 180, 255), BorderSizePixel = 0,
        }, bar)
        corner(fill, 7)
        local knob = new("Frame", {
            Size = UDim2.fromOffset(20, 28), Position = UDim2.new(rel0, -10, 0.5, -14),
            BackgroundColor3 = Color3.fromRGB(255, 255, 255), BorderSizePixel = 0,
        }, bar)
        corner(knob, 10)

        local dragging = false
        local function update(x)
            local rel = math.clamp((x - bar.AbsolutePosition.X) / math.max(bar.AbsoluteSize.X, 1), 0, 1)
            local value = math.floor(min + rel * (max - min))
            fill.Size = UDim2.fromScale(rel, 1)
            knob.Position = UDim2.new(rel, -10, 0.5, -14)
            valueText.Text = fmt(value)
            if callback then
                local s, e = pcall(callback, value)
                if not s then addError("Slider:" .. label, e) end
            end
        end
        local function beginDrag(input)
            if input.UserInputType == Enum.UserInputType.Touch
                or input.UserInputType == Enum.UserInputType.MouseButton1 then
                dragging = true
                update(input.Position.X)
            end
        end
        bar.InputBegan:Connect(beginDrag)
        knob.InputBegan:Connect(beginDrag)
        bind(UserInputService.InputChanged, function(input)
            if dragging and (input.UserInputType == Enum.UserInputType.Touch
                or input.UserInputType == Enum.UserInputType.MouseMovement) then
                update(input.Position.X)
            end
        end)
        bind(UserInputService.InputEnded, function(input)
            if input.UserInputType == Enum.UserInputType.Touch
                or input.UserInputType == Enum.UserInputType.MouseButton1 then
                dragging = false
            end
        end)
        return frame
    end

    local function infoLabel(parent, h, text)
        local l = new("TextLabel", {
            Size = UDim2.new(1, 0, 0, h), BackgroundColor3 = Color3.fromRGB(30, 30, 42),
            Text = text, TextColor3 = Color3.fromRGB(180, 180, 200), TextSize = 12,
            Font = Enum.Font.Gotham, BorderSizePixel = 0, TextWrapped = true,
        }, parent)
        corner(l, 8)
        pad(l, 12, 12, 10, 10)
        return l
    end

    local function bigButton(parent, text, color, h)
        local b = new("TextButton", {
            Size = UDim2.new(1, 0, 0, h or 48), BackgroundColor3 = color,
            Text = text, TextColor3 = Color3.fromRGB(255, 255, 255), TextSize = 14,
            Font = Enum.Font.GothamBold, BorderSizePixel = 0, AutoButtonColor = false,
        }, parent)
        corner(b, 8)
        return b
    end

    ------------------------------------------------------------ UI
    local screen = new("ScreenGui", {
        Name = "FlingMenu", ResetOnSpawn = false, IgnoreGuiInset = true,
        DisplayOrder = 999, ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
    }, PlayerGui)
    State.UI.Screen = screen

    local main = new("Frame", {
        Name = "Main", Size = UDim2.fromOffset(340, 520),
        Position = UDim2.fromScale(0.5, 0.5), AnchorPoint = Vector2.new(0.5, 0.5),
        BackgroundColor3 = Color3.fromRGB(20, 20, 28), BorderSizePixel = 0, ClipsDescendants = true,
    }, screen)
    corner(main, 14)
    stroke(main, Color3.fromRGB(60, 60, 80), 1)

    local uiScale = new("UIScale", { Scale = 1 }, main)

    local titleBar = new("Frame", {
        Size = UDim2.new(1, 0, 0, 56), BackgroundColor3 = Color3.fromRGB(30, 30, 42), BorderSizePixel = 0,
    }, main)
    new("TextLabel", {
        Size = UDim2.new(1, -70, 1, 0), Position = UDim2.fromOffset(16, 0),
        BackgroundTransparency = 1, Text = "Fling Menu - Life Together",
        TextColor3 = Color3.fromRGB(255, 255, 255), TextSize = 16,
        Font = Enum.Font.GothamBold, TextXAlignment = Enum.TextXAlignment.Left,
    }, titleBar)
    local closeBtn = new("TextButton", {
        Size = UDim2.fromOffset(44, 44), Position = UDim2.new(1, -50, 0, 6),
        BackgroundColor3 = Color3.fromRGB(200, 60, 60), Text = "X",
        TextColor3 = Color3.fromRGB(255, 255, 255), TextSize = 18,
        Font = Enum.Font.GothamBold, BorderSizePixel = 0, AutoButtonColor = false,
    }, titleBar)
    corner(closeBtn, 8)

    local bubble = new("TextButton", {
        Name = "Bubble", Size = UDim2.fromOffset(60, 60), Position = UDim2.new(0, 20, 0.5, -30),
        BackgroundColor3 = Color3.fromRGB(60, 120, 220), Text = "F",
        TextColor3 = Color3.fromRGB(255, 255, 255), TextSize = 24, Font = Enum.Font.GothamBold,
        BorderSizePixel = 0, AutoButtonColor = false, Visible = false,
    }, screen)
    corner(bubble, 30)
    stroke(bubble, Color3.fromRGB(100, 160, 255), 2)

    closeBtn.MouseButton1Click:Connect(function() main.Visible = false; bubble.Visible = true end)
    bubble.MouseButton1Click:Connect(function() main.Visible = true; bubble.Visible = false end)

    -- drag (title bar)
    local dragging, dragStart, startPos = false, nil, nil
    titleBar.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.Touch
            or input.UserInputType == Enum.UserInputType.MouseButton1 then
            dragging = true
            dragStart = input.Position
            startPos = main.Position
            input.Changed:Connect(function()
                if input.UserInputState == Enum.UserInputState.End then dragging = false end
            end)
        end
    end)
    bind(UserInputService.InputChanged, function(input)
        if dragging and dragStart and (input.UserInputType == Enum.UserInputType.Touch
            or input.UserInputType == Enum.UserInputType.MouseMovement) then
            local d = input.Position - dragStart
            main.Position = UDim2.new(startPos.X.Scale, startPos.X.Offset + d.X,
                startPos.Y.Scale, startPos.Y.Offset + d.Y)
        end
    end)

    local tabBar = new("ScrollingFrame", {
        Size = UDim2.new(1, 0, 0, 50), Position = UDim2.fromOffset(0, 56),
        BackgroundColor3 = Color3.fromRGB(24, 24, 34), BorderSizePixel = 0,
        ScrollBarThickness = 0, CanvasSize = UDim2.fromOffset(0, 50),
        ScrollingDirection = Enum.ScrollingDirection.X,
    }, main)
    local tabLayout = new("UIListLayout", {
        FillDirection = Enum.FillDirection.Horizontal, SortOrder = Enum.SortOrder.LayoutOrder,
        Padding = UDim.new(0, 6), VerticalAlignment = Enum.VerticalAlignment.Center,
    }, tabBar)
    pad(tabBar, 6, 6, 0, 0)
    tabLayout:GetPropertyChangedSignal("AbsoluteContentSize"):Connect(function()
        tabBar.CanvasSize = UDim2.fromOffset(tabLayout.AbsoluteContentSize.X + 16, 50)
    end)

    local content = new("Frame", {
        Size = UDim2.new(1, 0, 1, -106), Position = UDim2.fromOffset(0, 106),
        BackgroundColor3 = Color3.fromRGB(20, 20, 28), BorderSizePixel = 0,
    }, main)

    local function refreshUIScale()
        local cam = Workspace.CurrentCamera
        if not cam then return end
        local vp = cam.ViewportSize
        uiScale.Scale = math.max(math.min(vp.X * 0.85 / 340, vp.Y * 0.72 / 520, 1.2), 0.65)
    end
    local vpConn
    local function hookCamera()
        if vpConn then vpConn:Disconnect() end
        local cam = Workspace.CurrentCamera
        if cam then
            vpConn = cam:GetPropertyChangedSignal("ViewportSize"):Connect(refreshUIScale)
            conns[#conns + 1] = vpConn
        end
        refreshUIScale()
    end
    hookCamera()
    bind(Workspace:GetPropertyChangedSignal("CurrentCamera"), hookCamera)

    local tabs, tabButtons = {}, {}
    local function makePage(name)
        local page = new("ScrollingFrame", {
            Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, BorderSizePixel = 0,
            ScrollBarThickness = 4, ScrollBarImageColor3 = Color3.fromRGB(80, 80, 100),
            CanvasSize = UDim2.fromOffset(0, 0), Visible = false,
        }, content)
        pad(page, 10, 10, 10, 10)
        local layout = new("UIListLayout", {
            SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 8),
        }, page)
        layout:GetPropertyChangedSignal("AbsoluteContentSize"):Connect(function()
            page.CanvasSize = UDim2.fromOffset(0, layout.AbsoluteContentSize.Y + 20)
        end)
        tabs[name] = page
        return page
    end

    local function makeTabBtn(name)
        local btn = new("TextButton", {
            Size = UDim2.fromOffset(94, 40), BackgroundColor3 = Color3.fromRGB(35, 35, 48),
            Text = name, TextColor3 = Color3.fromRGB(200, 200, 220), TextSize = 13,
            Font = Enum.Font.GothamMedium, BorderSizePixel = 0, AutoButtonColor = false,
        }, tabBar)
        corner(btn, 6)
        tabButtons[name] = btn
        btn.MouseButton1Click:Connect(function()
            for n, pg in pairs(tabs) do pg.Visible = (n == name) end
            for n, b in pairs(tabButtons) do
                local active = (n == name)
                b.BackgroundColor3 = active and Color3.fromRGB(60, 120, 220) or Color3.fromRGB(35, 35, 48)
                b.TextColor3 = active and Color3.fromRGB(255, 255, 255) or Color3.fromRGB(200, 200, 220)
            end
            if name == "Errors" and State.UI.RefreshErrors then pcall(State.UI.RefreshErrors) end
        end)
    end

    -- Home
    makeTabBtn("Home")
    local home = makePage("Home")
    local desc = new("TextLabel", {
        Size = UDim2.new(1, 0, 0, 130), BackgroundColor3 = Color3.fromRGB(30, 30, 42),
        Text = "Fling Menu v3.3 - Life Together\nExecutor + Mobile\n\nESP: " ..
            (drawingOk and "Drawing" or "Billboard fallback") ..
            "\nWalkFling: touch players to throw them.\nClickFling: tap a player, you go to them, fling, then return." ..
            "\nClose with X, reopen with the F bubble.",
        TextColor3 = Color3.fromRGB(200, 200, 220), TextSize = 13, Font = Enum.Font.Gotham,
        BorderSizePixel = 0, TextWrapped = true, TextXAlignment = Enum.TextXAlignment.Left,
    }, home)
    corner(desc, 8)
    pad(desc, 12, 12, 12, 12)

    -- Walk
    makeTabBtn("Walk")
    local walk = makePage("Walk")
    makeToggle(walk, "WalkFling", Config.WalkFling, function(v) Config.WalkFling = v end)
    infoLabel(walk, 80, "Walk into or touch any player to throw them.\nUses Fling Power from Settings.")

    -- Click
    makeTabBtn("Click")
    local click = makePage("Click")
    makeToggle(click, "ClickFling", Config.ClickFling, function(v) Config.ClickFling = v end)
    infoLabel(click, 100, "Tap a player: your character teleports onto them, flings them, then returns to your original spot.\nDuration and power are in Settings.")

    -- Vehicle
    makeTabBtn("Vehicle")
    local vehPage = makePage("Vehicle")
    makeToggle(vehPage, "Vehicle Fling", Config.VehicleFling, function(v) Config.VehicleFling = v end)
    makeToggle(vehPage, "Vehicle Spin", Config.VehicleSpin, function(v) Config.VehicleSpin = v end)
    makeSlider(vehPage, "Spin Strength (max 10K)", 10, 10000, Config.VehicleSpinStrength,
        function(v) Config.VehicleSpinStrength = v end)
    makeToggle(vehPage, "Vehicle Noclip", Config.VehicleNoclip, function(v) Config.VehicleNoclip = v end)
    infoLabel(vehPage, 100, "Sit in any vehicle once. Every vehicle you sat in stays controlled, even after you leave it, until you toggle off.\nNoclip skips seats.")

    -- Target
    makeTabBtn("Target")
    local targetPage = makePage("Target")
    local refresh = bigButton(targetPage, "Refresh Player List", Color3.fromRGB(60, 120, 220))
    local list = new("ScrollingFrame", {
        Size = UDim2.new(1, 0, 0, 200), BackgroundTransparency = 1, BorderSizePixel = 0,
        ScrollBarThickness = 4, CanvasSize = UDim2.fromOffset(0, 0),
    }, targetPage)
    local listLayout = new("UIListLayout", {
        SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 4),
    }, list)
    listLayout:GetPropertyChangedSignal("AbsoluteContentSize"):Connect(function()
        list.CanvasSize = UDim2.fromOffset(0, listLayout.AbsoluteContentSize.Y + 10)
    end)
    State.UI.TargetList = list
    refresh.MouseButton1Click:Connect(function() pcall(refreshTargetList) end)
    task.defer(function() pcall(refreshTargetList) end)
    makeToggle(targetPage, "Loop Fling (Target)", Config.LoopFling, function(v)
        if v and not Config.Target then return false end
        Config.LoopFling = v
        return true
    end)

    -- ESP
    makeTabBtn("ESP")
    local espPage = makePage("ESP")
    makeToggle(espPage, "ESP Enabled", Config.ESPEnabled, function(v)
        Config.ESPEnabled = v
        if not v then clearAllESP() end
    end)
    makeToggle(espPage, "ESP Boxes", Config.ESPBoxes, function(v) Config.ESPBoxes = v end)
    makeToggle(espPage, "ESP Names", Config.ESPNames, function(v) Config.ESPNames = v end)
    makeToggle(espPage, "ESP Distances", Config.ESPDistances, function(v) Config.ESPDistances = v end)

    -- Settings
    makeTabBtn("Settings")
    local settings = makePage("Settings")
    makeSlider(settings, "Fling Power", 100, 10000, Config.FlingPower, function(v) Config.FlingPower = v end)
    makeSlider(settings, "Click Fling Time", 3, 30, math.floor(Config.ClickTime * 10),
        function(v) Config.ClickTime = v / 10 end,
        function(v) return string.format("%.1fs", v / 10) end)

    -- Errors
    makeTabBtn("Errors")
    local errPage = makePage("Errors")
    local copyAll = bigButton(errPage, "Copy All Errors", Color3.fromRGB(60, 120, 220))
    copyAll.MouseButton1Click:Connect(function()
        local function flash(t)
            copyAll.Text = t
            task.delay(1.5, function()
                if copyAll.Parent then copyAll.Text = "Copy All Errors" end
            end)
        end
        if #State.Errors == 0 then flash("Nothing to copy") return end
        local buf = {}
        for _, e in ipairs(State.Errors) do
            buf[#buf + 1] = string.format("[%s] %s: %s", e.time, e.source, e.message)
        end
        local text = table.concat(buf, "\n")
        local copied = false
        pcall(function()
            if type(setclipboard) == "function" then
                setclipboard(text) copied = true
            elseif type(toclipboard) == "function" then
                toclipboard(text) copied = true
            elseif type(writefile) == "function" then
                writefile("flingmenu_errors.txt", text) copied = true
            end
        end)
        flash(copied and "Copied!" or "Copy failed")
    end)
    local clearBtn = bigButton(errPage, "Clear Errors", Color3.fromRGB(150, 60, 60), 44)
    clearBtn.MouseButton1Click:Connect(function()
        table.clear(State.Errors)
        if State.UI.RefreshErrors then pcall(State.UI.RefreshErrors) end
    end)
    local errList = new("ScrollingFrame", {
        Size = UDim2.new(1, 0, 0, 260), BackgroundColor3 = Color3.fromRGB(26, 26, 36),
        BorderSizePixel = 0, ScrollBarThickness = 4, CanvasSize = UDim2.fromOffset(0, 0),
    }, errPage)
    corner(errList, 8)
    local errLayout = new("UIListLayout", {
        SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 4),
    }, errList)
    pad(errList, 6, 6, 6, 6)
    errLayout:GetPropertyChangedSignal("AbsoluteContentSize"):Connect(function()
        errList.CanvasSize = UDim2.fromOffset(0, errLayout.AbsoluteContentSize.Y + 12)
    end)

    local function refreshErrors()
        if cleaned then return end
        for _, c in ipairs(errList:GetChildren()) do
            if c:IsA("GuiObject") then c:Destroy() end
        end
        if #State.Errors == 0 then
            new("TextLabel", {
                Size = UDim2.new(1, 0, 0, 40), BackgroundTransparency = 1, Text = "No errors logged.",
                TextColor3 = Color3.fromRGB(140, 140, 160), TextSize = 13, Font = Enum.Font.Gotham,
            }, errList)
            return
        end
        for i, e in ipairs(State.Errors) do
            local item = new("Frame", {
                Size = UDim2.new(1, 0, 0, 62), BackgroundColor3 = Color3.fromRGB(40, 32, 40),
                BorderSizePixel = 0, LayoutOrder = i,
            }, errList)
            corner(item, 6)
            new("TextLabel", {
                Size = UDim2.new(1, -16, 0, 20), Position = UDim2.fromOffset(8, 4),
                BackgroundTransparency = 1, Text = string.format("[%s] %s", e.time, e.source),
                TextColor3 = Color3.fromRGB(255, 180, 100), TextSize = 11,
                Font = Enum.Font.GothamBold, TextXAlignment = Enum.TextXAlignment.Left,
            }, item)
            new("TextLabel", {
                Size = UDim2.new(1, -16, 0, 34), Position = UDim2.fromOffset(8, 24),
                BackgroundTransparency = 1, Text = e.message,
                TextColor3 = Color3.fromRGB(220, 220, 220), TextSize = 11, Font = Enum.Font.Gotham,
                TextXAlignment = Enum.TextXAlignment.Left, TextWrapped = true,
            }, item)
        end
    end
    State.UI.RefreshErrors = refreshErrors
    refreshErrors()

    tabs["Home"].Visible = true
    tabButtons["Home"].BackgroundColor3 = Color3.fromRGB(60, 120, 220)
    tabButtons["Home"].TextColor3 = Color3.fromRGB(255, 255, 255)

    ------------------------------------------------------------ CLEANUP
    -- Runs when the GUI is destroyed (re-run or manual). Vehicle effects only
    -- persist while the menu exists; destroying the menu releases everything.
    local function cleanup()
        if cleaned then return end
        cleaned = true
        Config.WalkFling, Config.ClickFling, Config.LoopFling = false, false, false
        for _, c in ipairs(conns) do pcall(function() c:Disconnect() end) end
        table.clear(conns)
        clearAllESP()
        for veh in pairs(State.Vehicles) do
            pcall(releaseVehicle, veh)
        end
        table.clear(State.Vehicles)
        wfLin, wfAng = nil, nil
    end
    screen.Destroying:Connect(cleanup)

    print("[Fling Menu v3.3] Loaded (" .. (drawingOk and "Drawing" or "Billboard") .. " ESP)")
end)

if not ok then
    warn("[Fling Menu] FATAL: " .. tostring(err))
end
