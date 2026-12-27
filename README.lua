-- FlingMenu v4.0 | LocalScript in StarterPlayerScripts (Executor + Mobile)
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
        VehicleFling = false,
        VehicleSpin = false, VehicleSpinSpeed = 90, -- degrees/sec
        VehicleNoclip = false,
        VehicleFly = false, VehicleFlySpeed = 60,
        LoopFling = false,
        ESPEnabled = false, ESPBoxes = true, ESPNames = true, ESPDistances = true,
        Target = nil,
    }

    local State = {
        Vehicles = {},        -- [model] = true, every vehicle ever sat in
        VehSpinAngle = {},    -- [model] = current yaw radians
        NoclipState = {},     -- [model] = {[part] = origCanCollide}
        ESPObjects = {},
        UI = {},
        Errors = {},
        TouchedConns = {},    -- [BasePart] = RBXScriptConnection (WalkFling)
        FlingCooldowns = {},  -- [player] = last fling time (WalkFling debounce)
        FlyVehicle = nil,     -- model currently being flown
        FlyAtt = nil, FlyLV = nil,
        FlyInput = Vector3.zero,
    }

    local conns, cleaned = {}, false
    local clickBusy, loopBusy = false, false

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

    ------------------------------------------------------------ UI PRIMITIVES
    local function new(class, props, parent)
        local inst = Instance.new(class)
        if props then for k, v in pairs(props) do inst[k] = v end end
        if parent then inst.Parent = parent end
        return inst
    end
    local function corner(parent, r)
        local c = Instance.new("UICorner")
        c.CornerRadius = UDim.new(0, r or 10)
        c.Parent = parent
        return c
    end
    local function stroke(parent, col, th)
        local s = Instance.new("UIStroke")
        s.Color = col or Color3.fromRGB(70, 70, 95)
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

    -- Palette
    local C_BG      = Color3.fromRGB(16, 16, 24)
    local C_PANEL   = Color3.fromRGB(26, 26, 38)
    local C_PANEL2  = Color3.fromRGB(33, 33, 47)
    local C_ACCENT  = Color3.fromRGB(88, 135, 255)
    local C_ACCENT2 = Color3.fromRGB(255, 170, 60)
    local C_ON      = Color3.fromRGB(70, 190, 110)
    local C_OFF     = Color3.fromRGB(65, 65, 82)
    local C_DANGER  = Color3.fromRGB(210, 70, 70)
    local C_TEXT    = Color3.fromRGB(235, 235, 245)
    local C_SUBTEXT = Color3.fromRGB(165, 165, 185)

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

    local function topModel(inst)
        local m = inst:FindFirstAncestorOfClass("Model")
        while m and m.Parent and m.Parent:IsA("Model") do m = m.Parent end
        return m
    end

    local function playerFromAnyAncestor(inst)
        local cur = inst
        while cur do
            if cur:IsA("Model") then
                local plr = Players:GetPlayerFromCharacter(cur)
                if plr then return plr, cur end
            end
            cur = cur.Parent
        end
        return nil
    end

    ------------------------------------------------------------ WALK FLING (Touched only, never affects me)
    -- Hooks Touched on every BasePart of MY character. Fires only when the
    -- OTHER thing touching is another player's character part.
    local function throwPlayer(targetChar, power)
        local hrp = getHRP(targetChar)
        local hum = getHum(targetChar)
        if not hrp or not hum or hum.Health <= 0 then return end
        pcall(function()
            hrp.AssemblyLinearVelocity = Vector3.new(power, power, power)
            hrp.AssemblyAngularVelocity = Vector3.new(power, power, power)
        end)
    end

    local function onWalkTouch(otherPart)
        if not Config.WalkFling then return end
        local plr = Players:GetPlayerFromCharacter(topModel(otherPart) or otherPart)
        if not plr or plr == LP then return end
        local now = os.clock()
        if now - (State.FlingCooldowns[plr] or 0) < 0.4 then return end
        State.FlingCooldowns[plr] = now
        throwPlayer(getChar(plr), Config.FlingPower)
    end

    local function hookWalkPart(part)
        if State.TouchedConns[part] then return end
        local c = part.Touched:Connect(function(other)
            local s, e = pcall(onWalkTouch, other)
            if not s then addError("WalkFling", e) end
        end)
        State.TouchedConns[part] = c
    end

    local function unhookAllWalkParts()
        for part, c in pairs(State.TouchedConns) do
            pcall(function() c:Disconnect() end)
        end
        table.clear(State.TouchedConns)
    end

    local function hookWalkCharacter(char)
        unhookAllWalkParts()
        if not char then return end
        for _, part in ipairs(char:GetDescendants()) do
            if part:IsA("BasePart") then hookWalkPart(part) end
        end
        char.DescendantAdded:Connect(function(d)
            if d:IsA("BasePart") then hookWalkPart(d) end
        end)
    end

    hookWalkCharacter(LP.Character)
    bind(LP.CharacterAdded, function(c)
        hookWalkCharacter(c)
    end)

    ------------------------------------------------------------ CLICK / LOOP FLING (teleport-touch method)
    -- Moves MY character onto the target briefly to force a physics collision,
    -- then returns me to where I was. Guarded with its own busy flag per-mode
    -- so Click and Loop never fight each other, and always resets on error.
    local function doTouchFling(targetChar, busyRef)
        local myChar = LP.Character
        local myHRP, myHum = getHRP(myChar), getHum(myChar)
        local tHRP, tHum = getHRP(targetChar), getHum(targetChar)
        if not myHRP or not myHum or myHum.Health <= 0 then return end
        if not tHRP or not tHum or tHum.Health <= 0 then return end

        local origCF = myHRP.CFrame
        local power = Config.FlingPower
        local t0 = os.clock()
        local spin = 0

        while not cleaned and os.clock() - t0 < Config.ClickTime do
            RunService.Heartbeat:Wait()
            if LP.Character ~= myChar then break end
            myHRP = getHRP(myChar)
            tHRP = getHRP(targetChar)
            if not myHRP or not tHRP or not targetChar.Parent then break end
            spin = (spin + 10) % 360
            myHRP.CFrame = CFrame.new(tHRP.Position) * CFrame.Angles(0, math.rad(spin), 0)
            myHRP.AssemblyLinearVelocity = Vector3.new(power, power, power)
            myHRP.AssemblyAngularVelocity = Vector3.new(power, power, power)
        end

        local finalHRP = getHRP(LP.Character)
        if finalHRP and LP.Character == myChar then
            finalHRP.AssemblyLinearVelocity = Vector3.zero
            finalHRP.AssemblyAngularVelocity = Vector3.zero
            finalHRP.CFrame = origCF
        end
    end

    local function runTouchFling(targetChar, busyFlagName)
        if State[busyFlagName] then return end
        State[busyFlagName] = true
        local s, e = pcall(doTouchFling, targetChar, busyFlagName)
        State[busyFlagName] = false
        if not s then addError(busyFlagName, e) end
    end

    ------------------------------------------------------------ CLICK FLING INPUT
    local function handleClickFling(pos)
        if not Config.ClickFling or clickBusy then return end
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
        local plr, char = playerFromAnyAncestor(result.Instance)
        if plr and plr ~= LP and char then
            task.spawn(function()
                clickBusy = true
                local s2, e2 = pcall(doTouchFling, char, "ClickBusy")
                clickBusy = false
                if not s2 then addError("ClickFling", e2) end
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
    bind(UserInputService.InputBegan, function(input, processed)
        if processed then return end
        if input.UserInputType == Enum.UserInputType.MouseButton1 then
            local now = os.clock()
            if now - lastClickTime < 0.15 then return end
            lastClickTime = now
            local s, e = pcall(handleClickFling, input.Position)
            if not s then addError("ClickFling", e) end
        end
    end)

    ------------------------------------------------------------ VEHICLES
    local function vehicleRoot(vehicle)
        return vehicle.PrimaryPart or vehicle:FindFirstChildWhichIsA("BasePart", true)
    end

    -- Direct-CFrame spin: reliable regardless of constraint setup, since it
    -- forcefully overwrites the root's rotation every frame. Only spins
    -- parts that are rigidly welded to the root (standard for vehicle kits).
    local function tickVehicleSpin(vehicle, dt)
        local root = vehicleRoot(vehicle)
        if not root then return end
        local speed = math.rad(Config.VehicleSpinSpeed)
        local angle = (State.VehSpinAngle[vehicle] or 0) + speed * dt
        State.VehSpinAngle[vehicle] = angle
        local pos = root.Position
        pcall(function()
            root.CFrame = CFrame.new(pos) * CFrame.Angles(0, angle, 0)
        end)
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

    local function flingVehicle(vehicle, power)
        local capped = math.clamp(power, 100, 600)
        for _, part in ipairs(vehicle:GetDescendants()) do
            if part:IsA("BasePart") then
                pcall(function() part.AssemblyLinearVelocity = Vector3.new(0, capped, 0) end)
            end
        end
    end

    local function stopFlyVehicle()
        if State.FlyLV then pcall(function() State.FlyLV:Destroy() end) end
        if State.FlyAtt then pcall(function() State.FlyAtt:Destroy() end) end
        State.FlyLV, State.FlyAtt, State.FlyVehicle = nil, nil, nil
        State.FlyInput = Vector3.zero
        if State.UI.FlyPanel then State.UI.FlyPanel.Visible = false end
    end

    local function startFlyVehicle(vehicle)
        if State.FlyVehicle == vehicle then return end
        stopFlyVehicle()
        local root = vehicleRoot(vehicle)
        if not root then return end
        local att = Instance.new("Attachment")
        att.Name = "FlingMenuFlyAtt"
        att.Parent = root
        local lv = Instance.new("LinearVelocity")
        lv.Attachment0 = att
        lv.VelocityConstraintMode = Enum.VelocityConstraintMode.Vector
        lv.MaxForce = math.huge
        lv.VectorVelocity = Vector3.zero
        lv.Parent = root
        State.FlyAtt, State.FlyLV, State.FlyVehicle = att, lv, vehicle
        if State.UI.FlyPanel then State.UI.FlyPanel.Visible = true end
    end

    local function detectVehicle()
        local hum = getHum(LP.Character)
        local seat = hum and hum.SeatPart
        local veh = seat and topModel(seat)
        if veh and not State.Vehicles[veh] then State.Vehicles[veh] = true end

        if Config.VehicleFly then
            if veh then
                startFlyVehicle(veh)
            elseif State.FlyVehicle then
                stopFlyVehicle()
            end
        elseif State.FlyVehicle then
            stopFlyVehicle()
        end
        return veh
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
            for _, d in pairs(obj.drawing) do pcall(function() d:Remove() end) end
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
            box.Thickness = 2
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
                            d.name.Text = plr.DisplayName .. (plr == Config.Target and " [TARGET]" or "")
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
                        obj.nameL.Text = plr.DisplayName .. (plr == Config.Target and " [TARGET]" or "")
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

    ------------------------------------------------------------ MAIN TICK
    local lastLoop, lastVeh, lastNoclip = 0, 0, 0

    bind(RunService.Heartbeat, function(dt)
        local s, e = pcall(function()
            local now = os.clock()

            -- loop fling (touch method on the selected target)
            if Config.LoopFling and not loopBusy and now - lastLoop >= 0.5 then
                local t = Config.Target
                local tc = t and t.Parent and getChar(t)
                if tc and getHRP(tc) then
                    lastLoop = now
                    task.spawn(function()
                        loopBusy = true
                        local s2, e2 = pcall(doTouchFling, tc, "LoopBusy")
                        loopBusy = false
                        if not s2 then addError("LoopFling", e2) end
                    end)
                end
            end

            -- vehicles: stay controlled whether or not I'm seated
            local seatedVeh = detectVehicle()

            for veh in pairs(State.Vehicles) do
                if not veh.Parent then
                    State.Vehicles[veh] = nil
                    State.NoclipState[veh] = nil
                    State.VehSpinAngle[veh] = nil
                else
                    if Config.VehicleSpin then
                        tickVehicleSpin(veh, dt)
                    end
                    if Config.VehicleNoclip and now - lastNoclip > 0.5 then
                        setVehicleNoclip(veh, true)
                    elseif not Config.VehicleNoclip and State.NoclipState[veh] then
                        setVehicleNoclip(veh, false)
                    end
                    if Config.VehicleFling and now - lastVeh > 0.3 then
                        flingVehicle(veh, Config.FlingPower)
                    end
                end
            end
            if now - lastNoclip > 0.5 then lastNoclip = now end
            if now - lastVeh > 0.3 then lastVeh = now end

            -- fly vehicle movement
            if State.FlyLV and State.FlyVehicle and State.FlyVehicle.Parent then
                local cam = Workspace.CurrentCamera
                local dir = Vector3.zero
                local inp = State.FlyInput
                if cam and (inp.X ~= 0 or inp.Z ~= 0) then
                    local flatLook = Vector3.new(cam.CFrame.LookVector.X, 0, cam.CFrame.LookVector.Z)
                    if flatLook.Magnitude > 0.001 then flatLook = flatLook.Unit end
                    local flatRight = Vector3.new(cam.CFrame.RightVector.X, 0, cam.CFrame.RightVector.Z)
                    if flatRight.Magnitude > 0.001 then flatRight = flatRight.Unit end
                    dir += flatLook * inp.Z + flatRight * inp.X
                end
                dir += Vector3.new(0, inp.Y, 0)
                State.FlyLV.VectorVelocity = dir * Config.VehicleFlySpeed
            end
        end)
        if not s then addError("Tick", e) end
    end)

    ------------------------------------------------------------ TARGET LIST
    local function setTarget(plr)
        Config.Target = plr
        if State.UI.TargetList then
            local id = plr and plr.UserId or nil
            for _, btn in ipairs(State.UI.TargetList:GetChildren()) do
                if btn:IsA("TextButton") then
                    btn.BackgroundColor3 = (id and btn:GetAttribute("PlayerId") == id)
                        and C_ACCENT or C_PANEL2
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
                    Size = UDim2.new(1, 0, 0, 50),
                    BackgroundColor3 = (Config.Target == plr) and C_ACCENT or C_PANEL2,
                    TextColor3 = C_TEXT,
                    Text = plr.DisplayName .. " (@" .. plr.Name .. ")",
                    TextSize = 15, Font = Enum.Font.GothamMedium,
                    BorderSizePixel = 0, AutoButtonColor = false,
                }, State.UI.TargetList)
                corner(btn, 8)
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
        State.FlingCooldowns[plr] = nil
        destroyESPFor(plr)
        task.delay(0.5, function() pcall(refreshTargetList) end)
    end)

    ------------------------------------------------------------ UI BUILDING BLOCKS
    local function sectionHeader(parent, text)
        new("TextLabel", {
            Size = UDim2.new(1, 0, 0, 26),
            BackgroundTransparency = 1, Text = text,
            TextColor3 = C_SUBTEXT, TextSize = 13, Font = Enum.Font.GothamBold,
            TextXAlignment = Enum.TextXAlignment.Left,
        }, parent)
    end

    local function makeToggle(parent, label, initial, callback)
        local frame = new("Frame", {
            Size = UDim2.new(1, 0, 0, 56),
            BackgroundColor3 = C_PANEL, BorderSizePixel = 0,
        }, parent)
        corner(frame, 10)
        new("TextLabel", {
            Size = UDim2.new(1, -108, 1, 0), Position = UDim2.fromOffset(16, 0),
            BackgroundTransparency = 1, Text = label,
            TextColor3 = C_TEXT, TextSize = 15,
            Font = Enum.Font.GothamMedium, TextXAlignment = Enum.TextXAlignment.Left,
        }, frame)
        local toggle = new("TextButton", {
            Size = UDim2.fromOffset(80, 40), Position = UDim2.new(1, -92, 0.5, -20),
            BackgroundColor3 = initial and C_ON or C_OFF,
            Text = initial and "ON" or "OFF", TextColor3 = C_TEXT,
            TextSize = 14, Font = Enum.Font.GothamBold, BorderSizePixel = 0, AutoButtonColor = false,
        }, frame)
        corner(toggle, 20)
        local state = initial
        local function apply(ns)
            state = ns
            toggle.BackgroundColor3 = state and C_ON or C_OFF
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
            Size = UDim2.new(1, 0, 0, 80),
            BackgroundColor3 = C_PANEL, BorderSizePixel = 0,
        }, parent)
        corner(frame, 10)
        new("TextLabel", {
            Size = UDim2.new(1, -96, 0, 28), Position = UDim2.fromOffset(16, 8),
            BackgroundTransparency = 1, Text = label,
            TextColor3 = C_TEXT, TextSize = 15,
            Font = Enum.Font.GothamMedium, TextXAlignment = Enum.TextXAlignment.Left,
        }, frame)
        local function fmt(v) return display and display(v) or tostring(v) end
        local valueText = new("TextLabel", {
            Size = UDim2.fromOffset(84, 28), Position = UDim2.new(1, -96, 0, 8),
            BackgroundTransparency = 1, Text = fmt(initial),
            TextColor3 = C_ACCENT, TextSize = 15,
            Font = Enum.Font.GothamBold, TextXAlignment = Enum.TextXAlignment.Right,
        }, frame)
        local bar = new("Frame", {
            Size = UDim2.new(1, -32, 0, 16), Position = UDim2.fromOffset(16, 50),
            BackgroundColor3 = Color3.fromRGB(45, 45, 60), BorderSizePixel = 0,
        }, frame)
        corner(bar, 8)
        local rel0 = math.clamp((initial - min) / (max - min), 0, 1)
        local fill = new("Frame", {
            Size = UDim2.fromScale(rel0, 1),
            BackgroundColor3 = C_ACCENT, BorderSizePixel = 0,
        }, bar)
        corner(fill, 8)
        local knob = new("Frame", {
            Size = UDim2.fromOffset(24, 32), Position = UDim2.new(rel0, -12, 0.5, -16),
            BackgroundColor3 = Color3.fromRGB(255, 255, 255), BorderSizePixel = 0,
        }, bar)
        corner(knob, 12)

        local dragging = false
        local function update(x)
            local rel = math.clamp((x - bar.AbsolutePosition.X) / math.max(bar.AbsoluteSize.X, 1), 0, 1)
            local value = math.floor(min + rel * (max - min))
            fill.Size = UDim2.fromScale(rel, 1)
            knob.Position = UDim2.new(rel, -12, 0.5, -16)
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
            Size = UDim2.new(1, 0, 0, h), BackgroundColor3 = C_PANEL,
            Text = text, TextColor3 = C_SUBTEXT, TextSize = 13,
            Font = Enum.Font.Gotham, BorderSizePixel = 0, TextWrapped = true,
            TextXAlignment = Enum.TextXAlignment.Left, TextYAlignment = Enum.TextYAlignment.Top,
        }, parent)
        corner(l, 10)
        pad(l, 14, 14, 12, 12)
        return l
    end

    local function bigButton(parent, text, color, h)
        local b = new("TextButton", {
            Size = UDim2.new(1, 0, 0, h or 50), BackgroundColor3 = color,
            Text = text, TextColor3 = C_TEXT, TextSize = 15,
            Font = Enum.Font.GothamBold, BorderSizePixel = 0, AutoButtonColor = false,
        }, parent)
        corner(b, 10)
        return b
    end

    ------------------------------------------------------------ MAIN GUI
    local screen = new("ScreenGui", {
        Name = "FlingMenu", ResetOnSpawn = false, IgnoreGuiInset = true,
        DisplayOrder = 999, ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
    }, PlayerGui)
    State.UI.Screen = screen

    local main = new("Frame", {
        Name = "Main", Size = UDim2.fromOffset(380, 560),
        Position = UDim2.fromScale(0.5, 0.5), AnchorPoint = Vector2.new(0.5, 0.5),
        BackgroundColor3 = C_BG, BorderSizePixel = 0, ClipsDescendants = true,
    }, screen)
    corner(main, 16)
    stroke(main, Color3.fromRGB(55, 55, 75), 1)

    local uiScale = new("UIScale", { Scale = 1 }, main)

    local titleBar = new("Frame", {
        Size = UDim2.new(1, 0, 0, 60), BackgroundColor3 = C_PANEL, BorderSizePixel = 0,
    }, main)
    corner(titleBar, 16)
    new("Frame", { -- mask bottom corners of the title bar square
        Size = UDim2.new(1, 0, 0, 16), Position = UDim2.new(0, 0, 1, -16),
        BackgroundColor3 = C_PANEL, BorderSizePixel = 0, ZIndex = 0,
    }, titleBar)
    new("TextLabel", {
        Size = UDim2.new(1, -74, 1, 0), Position = UDim2.fromOffset(18, 0),
        BackgroundTransparency = 1, Text = "Fling Menu",
        TextColor3 = C_TEXT, TextSize = 18,
        Font = Enum.Font.GothamBold, TextXAlignment = Enum.TextXAlignment.Left,
    }, titleBar)
    local closeBtn = new("TextButton", {
        Size = UDim2.fromOffset(44, 44), Position = UDim2.new(1, -54, 0, 8),
        BackgroundColor3 = C_DANGER, Text = "X",
        TextColor3 = C_TEXT, TextSize = 18,
        Font = Enum.Font.GothamBold, BorderSizePixel = 0, AutoButtonColor = false,
    }, titleBar)
    corner(closeBtn, 10)

    local bubble = new("TextButton", {
        Name = "Bubble", Size = UDim2.fromOffset(64, 64), Position = UDim2.new(0, 20, 0.5, -32),
        BackgroundColor3 = C_ACCENT, Text = "F",
        TextColor3 = C_TEXT, TextSize = 26, Font = Enum.Font.GothamBold,
        BorderSizePixel = 0, AutoButtonColor = false, Visible = false,
    }, screen)
    corner(bubble, 32)
    stroke(bubble, Color3.fromRGB(140, 175, 255), 2)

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

    -- Tab bar: fixed 2-row grid (no horizontal scrolling to lose track of)
    local tabBar = new("Frame", {
        Size = UDim2.new(1, -20, 0, 96), Position = UDim2.fromOffset(10, 68),
        BackgroundTransparency = 1,
    }, main)
    local tabGrid = new("UIGridLayout", {
        CellSize = UDim2.fromOffset(86, 42),
        CellPadding = UDim2.fromOffset(6, 6),
        SortOrder = Enum.SortOrder.LayoutOrder,
        FillDirectionMaxCells = 4,
    }, tabBar)

    local content = new("Frame", {
        Size = UDim2.new(1, -20, 1, -176), Position = UDim2.fromOffset(10, 172),
        BackgroundColor3 = C_PANEL, BorderSizePixel = 0,
    }, main)
    corner(content, 12)

    local function refreshUIScale()
        local cam = Workspace.CurrentCamera
        if not cam then return end
        local vp = cam.ViewportSize
        uiScale.Scale = math.clamp(math.min(vp.X * 0.92 / 380, vp.Y * 0.82 / 560), 0.55, 1.15)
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
            ScrollBarThickness = 5, ScrollBarImageColor3 = Color3.fromRGB(90, 90, 115),
            CanvasSize = UDim2.fromOffset(0, 0), Visible = false,
        }, content)
        pad(page, 12, 12, 12, 12)
        local layout = new("UIListLayout", {
            SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 10),
        }, page)
        layout:GetPropertyChangedSignal("AbsoluteContentSize"):Connect(function()
            page.CanvasSize = UDim2.fromOffset(0, layout.AbsoluteContentSize.Y + 20)
        end)
        tabs[name] = page
        return page
    end

    local function makeTabBtn(name, order)
        local btn = new("TextButton", {
            BackgroundColor3 = C_PANEL2, Text = name, LayoutOrder = order,
            TextColor3 = C_SUBTEXT, TextSize = 13,
            Font = Enum.Font.GothamMedium, BorderSizePixel = 0, AutoButtonColor = false,
        }, tabBar)
        corner(btn, 8)
        tabButtons[name] = btn
        btn.MouseButton1Click:Connect(function()
            for n, pg in pairs(tabs) do pg.Visible = (n == name) end
            for n, b in pairs(tabButtons) do
                local active = (n == name)
                b.BackgroundColor3 = active and C_ACCENT or C_PANEL2
                b.TextColor3 = active and C_TEXT or C_SUBTEXT
            end
            if name == "Errors" and State.UI.RefreshErrors then pcall(State.UI.RefreshErrors) end
        end)
    end

    local tabOrder = { "Home", "Walk", "Click", "Target", "Vehicle", "ESP", "Settings", "Errors" }
    for i, name in ipairs(tabOrder) do
        makeTabBtn(name, i)
        makePage(name)
    end

    -- Home
    infoLabel(tabs.Home, 150,
        "Fling Menu v4.0 - Life Together\nExecutor + Mobile\n\n" ..
        "ESP renderer: " .. (drawingOk and "Drawing" or "Billboard fallback") .. "\n" ..
        "WalkFling: touches only, never moves you.\n" ..
        "ClickFling: tap a player, you snap to them, fling, then return.\n" ..
        "Vehicle Fly: sit in a car, enable Fly, use the on-screen panel.\n" ..
        "Close with X, reopen with the F bubble.")

    -- Walk
    makeToggle(tabs.Walk, "WalkFling", Config.WalkFling, function(v) Config.WalkFling = v end)
    infoLabel(tabs.Walk, 70, "Only triggers when a PLAYER's body touches yours. Your own movement and velocity are never changed.")

    -- Click
    makeToggle(tabs.Click, "ClickFling", Config.ClickFling, function(v) Config.ClickFling = v end)
    infoLabel(tabs.Click, 90, "Tap a player: your character snaps onto them, flings them, then returns to your original spot. Duration and power are in Settings.")

    -- Target
    sectionHeader(tabs.Target, "SELECT TARGET")
    local refresh = bigButton(tabs.Target, "Refresh Player List", C_ACCENT)
    local list = new("ScrollingFrame", {
        Size = UDim2.new(1, 0, 0, 220), BackgroundTransparency = 1, BorderSizePixel = 0,
        ScrollBarThickness = 5, CanvasSize = UDim2.fromOffset(0, 0),
    }, tabs.Target)
    local listLayout = new("UIListLayout", {
        SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 6),
    }, list)
    listLayout:GetPropertyChangedSignal("AbsoluteContentSize"):Connect(function()
        list.CanvasSize = UDim2.fromOffset(0, listLayout.AbsoluteContentSize.Y + 10)
    end)
    State.UI.TargetList = list
    refresh.MouseButton1Click:Connect(function() pcall(refreshTargetList) end)
    task.defer(function() pcall(refreshTargetList) end)
    makeToggle(tabs.Target, "Loop Fling (selected target)", Config.LoopFling, function(v)
        if v and not Config.Target then return false end
        Config.LoopFling = v
        return true
    end)

    -- Vehicle
    sectionHeader(tabs.Vehicle, "CONTROL")
    makeToggle(tabs.Vehicle, "Vehicle Fling", Config.VehicleFling, function(v) Config.VehicleFling = v end)
    makeToggle(tabs.Vehicle, "Vehicle Spin", Config.VehicleSpin, function(v)
        Config.VehicleSpin = v
        if not v then table.clear(State.VehSpinAngle) end
    end)
    makeSlider(tabs.Vehicle, "Spin Speed (deg/sec)", 10, 720, Config.VehicleSpinSpeed,
        function(v) Config.VehicleSpinSpeed = v end)
    makeToggle(tabs.Vehicle, "Vehicle Noclip", Config.VehicleNoclip, function(v) Config.VehicleNoclip = v end)
    sectionHeader(tabs.Vehicle, "FLIGHT")
    makeToggle(tabs.Vehicle, "Vehicle Fly", Config.VehicleFly, function(v)
        Config.VehicleFly = v
        if not v then stopFlyVehicle() end
    end)
    makeSlider(tabs.Vehicle, "Fly Speed", 10, 200, Config.VehicleFlySpeed,
        function(v) Config.VehicleFlySpeed = v end)
    infoLabel(tabs.Vehicle, 110,
        "Sit in any vehicle once; spin/fling/noclip stay applied to it even after you get out, until you toggle off.\n" ..
        "Fly: enable, then sit in a seat - a direction panel appears bottom-right.")

    -- ESP
    makeToggle(tabs.ESP, "ESP Enabled", Config.ESPEnabled, function(v)
        Config.ESPEnabled = v
        if not v then clearAllESP() end
    end)
    makeToggle(tabs.ESP, "ESP Boxes", Config.ESPBoxes, function(v) Config.ESPBoxes = v end)
    makeToggle(tabs.ESP, "ESP Names", Config.ESPNames, function(v) Config.ESPNames = v end)
    makeToggle(tabs.ESP, "ESP Distances", Config.ESPDistances, function(v) Config.ESPDistances = v end)
    infoLabel(tabs.ESP, 54, "The selected Target (Target tab) is highlighted yellow and tagged.")

    -- Settings
    makeSlider(tabs.Settings, "Fling Power", 100, 10000, Config.FlingPower, function(v) Config.FlingPower = v end)
    makeSlider(tabs.Settings, "Click/Loop Fling Time", 3, 30, math.floor(Config.ClickTime * 10),
        function(v) Config.ClickTime = v / 10 end,
        function(v) return string.format("%.1fs", v / 10) end)

    -- Errors
    local copyAll = bigButton(tabs.Errors, "Copy All Errors", C_ACCENT)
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
    local clearBtn = bigButton(tabs.Errors, "Clear Errors", C_DANGER, 44)
    clearBtn.MouseButton1Click:Connect(function()
        table.clear(State.Errors)
        if State.UI.RefreshErrors then pcall(State.UI.RefreshErrors) end
    end)
    local errList = new("ScrollingFrame", {
        Size = UDim2.new(1, 0, 0, 280), BackgroundColor3 = C_PANEL2,
        BorderSizePixel = 0, ScrollBarThickness = 5, CanvasSize = UDim2.fromOffset(0, 0),
    }, tabs.Errors)
    corner(errList, 10)
    local errLayout = new("UIListLayout", {
        SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 6),
    }, errList)
    pad(errList, 8, 8, 8, 8)
    errLayout:GetPropertyChangedSignal("AbsoluteContentSize"):Connect(function()
        errList.CanvasSize = UDim2.fromOffset(0, errLayout.AbsoluteContentSize.Y + 16)
    end)

    local function refreshErrors()
        if cleaned then return end
        for _, c in ipairs(errList:GetChildren()) do
            if c:IsA("GuiObject") then c:Destroy() end
        end
        if #State.Errors == 0 then
            new("TextLabel", {
                Size = UDim2.new(1, 0, 0, 40), BackgroundTransparency = 1, Text = "No errors logged.",
                TextColor3 = C_SUBTEXT, TextSize = 13, Font = Enum.Font.Gotham,
            }, errList)
            return
        end
        for i, e in ipairs(State.Errors) do
            local item = new("Frame", {
                Size = UDim2.new(1, 0, 0, 64), BackgroundColor3 = Color3.fromRGB(44, 34, 42),
                BorderSizePixel = 0, LayoutOrder = i,
            }, errList)
            corner(item, 8)
            new("TextLabel", {
                Size = UDim2.new(1, -16, 0, 20), Position = UDim2.fromOffset(8, 4),
                BackgroundTransparency = 1, Text = string.format("[%s] %s", e.time, e.source),
                TextColor3 = C_ACCENT2, TextSize = 11,
                Font = Enum.Font.GothamBold, TextXAlignment = Enum.TextXAlignment.Left,
            }, item)
            new("TextLabel", {
                Size = UDim2.new(1, -16, 0, 36), Position = UDim2.fromOffset(8, 24),
                BackgroundTransparency = 1, Text = e.message,
                TextColor3 = C_TEXT, TextSize = 11, Font = Enum.Font.Gotham,
                TextXAlignment = Enum.TextXAlignment.Left, TextWrapped = true,
            }, item)
        end
    end
    State.UI.RefreshErrors = refreshErrors
    refreshErrors()

    tabs.Home.Visible = true
    tabButtons.Home.BackgroundColor3 = C_ACCENT
    tabButtons.Home.TextColor3 = C_TEXT

    ------------------------------------------------------------ FLY VEHICLE MINI PANEL
    local flyPanel = new("Frame", {
        Name = "FlyPanel", Size = UDim2.fromOffset(170, 170),
        Position = UDim2.new(1, -190, 1, -190), BackgroundColor3 = C_PANEL,
        BackgroundTransparency = 0.1, BorderSizePixel = 0, Visible = false,
    }, screen)
    corner(flyPanel, 16)
    stroke(flyPanel, Color3.fromRGB(70, 70, 95), 1)
    State.UI.FlyPanel = flyPanel

    local function flyButton(pos, label, axis, value)
        local b = new("TextButton", {
            Size = UDim2.fromOffset(50, 50), Position = pos,
            BackgroundColor3 = C_PANEL2, Text = label, TextColor3 = C_TEXT,
            TextSize = 20, Font = Enum.Font.GothamBold, BorderSizePixel = 0, AutoButtonColor = false,
        }, flyPanel)
        corner(b, 12)
        local pressed = false
        local function recompute()
            local v = pressed and value or 0
            local cur = State.FlyInput
            if axis == "Z" then State.FlyInput = Vector3.new(cur.X, cur.Y, v)
            elseif axis == "X" then State.FlyInput = Vector3.new(v, cur.Y, cur.Z)
            else State.FlyInput = Vector3.new(cur.X, v, cur.Z) end
        end
        b.InputBegan:Connect(function(input)
            if input.UserInputType == Enum.UserInputType.Touch
                or input.UserInputType == Enum.UserInputType.MouseButton1 then
                pressed = true
                b.BackgroundColor3 = C_ACCENT
                recompute()
            end
        end)
        b.InputEnded:Connect(function(input)
            if input.UserInputType == Enum.UserInputType.Touch
                or input.UserInputType == Enum.UserInputType.MouseButton1 then
                pressed = false
                b.BackgroundColor3 = C_PANEL2
                recompute()
            end
        end)
        return b
    end

    flyButton(UDim2.fromOffset(60, 10), "^", "Z", 1)    -- forward
    flyButton(UDim2.fromOffset(60, 110), "v", "Z", -1)  -- backward
    flyButton(UDim2.fromOffset(10, 60), "<", "X", -1)   -- left
    flyButton(UDim2.fromOffset(110, 60), ">", "X", 1)   -- right
    flyButton(UDim2.fromOffset(60, 60), "UP", "Y", 1)   -- up (hold)
    local downBtn = new("TextButton", {
        Size = UDim2.fromOffset(50, 20), Position = UDim2.fromOffset(60, 140),
        BackgroundColor3 = C_PANEL2, Text = "DOWN", TextColor3 = C_TEXT,
        TextSize = 11, Font = Enum.Font.GothamBold, BorderSizePixel = 0, AutoButtonColor = false,
    }, flyPanel)
    corner(downBtn, 8)
    do
        local pressed = false
        local function recompute()
            local cur = State.FlyInput
            State.FlyInput = Vector3.new(cur.X, pressed and -1 or 0, cur.Z)
        end
        downBtn.InputBegan:Connect(function(input)
            if input.UserInputType == Enum.UserInputType.Touch
                or input.UserInputType == Enum.UserInputType.MouseButton1 then
                pressed = true; downBtn.BackgroundColor3 = C_ACCENT; recompute()
            end
        end)
        downBtn.InputEnded:Connect(function(input)
            if input.UserInputType == Enum.UserInputType.Touch
                or input.UserInputType == Enum.UserInputType.MouseButton1 then
                pressed = false; downBtn.BackgroundColor3 = C_PANEL2; recompute()
            end
        end)
    end

    ------------------------------------------------------------ CLEANUP
    local function cleanup()
        if cleaned then return end
        cleaned = true
        Config.WalkFling, Config.ClickFling, Config.LoopFling = false, false, false
        for _, c in ipairs(conns) do pcall(function() c:Disconnect() end) end
        table.clear(conns)
        unhookAllWalkParts()
        clearAllESP()
        stopFlyVehicle()
        for veh in pairs(State.Vehicles) do
            pcall(setVehicleNoclip, veh, false)
        end
        table.clear(State.Vehicles)
        table.clear(State.VehSpinAngle)
    end
    screen.Destroying:Connect(cleanup)

    print("[Fling Menu v4.0] Loaded (" .. (drawingOk and "Drawing" or "Billboard") .. " ESP)")
end)

if not ok then
    warn("[Fling Menu] FATAL: " .. tostring(err))
end
