-- FlingMenu v5.1 | LocalScript in StarterPlayerScripts (Executor + Mobile)
-- Toggle: tap the round "F" bubble (always works, touch or mouse)
-- PC fallback toggle: RightShift (no-op on touch-only devices, harmless)

local ok, err = pcall(function()
    local Players          = game:GetService("Players")
    local UserInputService = game:GetService("UserInputService")
    local RunService       = game:GetService("RunService")
    local Workspace        = game:GetService("Workspace")

    local LP = Players.LocalPlayer
    if not LP then error("LocalPlayer nil") end
    local PlayerGui = LP:WaitForChild("PlayerGui", 20)
    if not PlayerGui then error("PlayerGui timeout") end

    -- re-run safe: destroying the old GUI fires its cleanup
    local old = PlayerGui:FindFirstChild("FlingMenu")
    if old then old:Destroy() end

    local Config = {
        FlingPower = 5000,
        FlingTime = 1.2,
        WalkFling = false,
        ClickFling = false,
        LoopFling = false,
        VehicleFling = false,
        VehicleSpin = false, VehicleSpinSpeed = 90, -- degrees/sec
        VehicleNoclip = false,
        VehicleFly = false, VehicleFlySpeed = 60,
        ESPEnabled = false, ESPBoxes = true, ESPNames = true, ESPDistances = true,
        Target = nil,
    }

    local State = {
        Vehicles = {},      -- [model] = last seat used
        NoclipState = {},   -- [model] = {[part] = original CanCollide}
        ESPObjects = {},    -- [player] = objects
        UI = {},
        Errors = {},
        FlyVehicle = nil, FlyRoot = nil, FlyAtt = nil, FlyLV = nil, FlyAO = nil,
        PanelInput = Vector3.zero,
    }

    local conns, walkConns = {}, {}
    local cleaned, flingBusy = false, false
    local lastErrKey = nil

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

    ------------------------------------------------------------ HELPERS
    local function new(class, props, parent)
        local inst = Instance.new(class)
        if props then for k, v in pairs(props) do inst[k] = v end end
        if parent then inst.Parent = parent end
        return inst
    end
    local function corner(parent, r)
        return new("UICorner", { CornerRadius = UDim.new(0, r or 10) }, parent)
    end
    local function stroke(parent, col, th)
        return new("UIStroke", { Color = col or Color3.fromRGB(70, 70, 95), Thickness = th or 1 }, parent)
    end
    local function pad(parent, l, r, t, b)
        return new("UIPadding", {
            PaddingLeft = UDim.new(0, l), PaddingRight = UDim.new(0, r),
            PaddingTop = UDim.new(0, t), PaddingBottom = UDim.new(0, b),
        }, parent)
    end
    local function nextOrder(parent)
        local n = (parent:GetAttribute("n") or 0) + 1
        parent:SetAttribute("n", n)
        return n
    end

    local C_BG      = Color3.fromRGB(16, 16, 24)
    local C_PANEL   = Color3.fromRGB(26, 26, 38)
    local C_PANEL2  = Color3.fromRGB(33, 33, 47)
    local C_ACCENT  = Color3.fromRGB(88, 135, 255)
    local C_ON      = Color3.fromRGB(70, 190, 110)
    local C_OFF     = Color3.fromRGB(65, 65, 82)
    local C_DANGER  = Color3.fromRGB(210, 70, 70)
    local C_TEXT    = Color3.fromRGB(235, 235, 245)
    local C_SUBTEXT = Color3.fromRGB(165, 165, 185)

    local function getChar(plr) return plr and plr.Character or nil end
    local function getHRP(char) return char and char:FindFirstChild("HumanoidRootPart") or nil end
    local function getHum(char) return char and char:FindFirstChildOfClass("Humanoid") or nil end

    local function addError(source, message)
        local key = tostring(source) .. tostring(message)
        if key == lastErrKey then return end
        lastErrKey = key
        table.insert(State.Errors, 1, {
            time = os.date("%H:%M:%S"), source = tostring(source), message = tostring(message),
        })
        while #State.Errors > 30 do table.remove(State.Errors) end
        warn("[FlingMenu] " .. tostring(source) .. ": " .. tostring(message))
        if State.UI.ErrTabOpen and State.UI.RefreshErrors then pcall(State.UI.RefreshErrors) end
    end

    local function guard(name, fn)
        return function(...)
            local s, e = pcall(fn, ...)
            if not s then addError(name, e) end
        end
    end

    local function topModel(inst)
        local m = inst and inst:FindFirstAncestorOfClass("Model")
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

    ------------------------------------------------------------ WALK FLING
    -- Velocity-oscillation method: a huge velocity is applied for one physics step
    -- (so anything touching me is launched), then my real velocity is restored
    -- before rendering, so my own movement is never affected.
    local function stopWalk()
        for _, c in ipairs(walkConns) do pcall(function() c:Disconnect() end) end
        table.clear(walkConns)
    end

    local function startWalk()
        stopWalk()
        local vel, sign = Vector3.zero, 0.1
        walkConns[#walkConns + 1] = RunService.Heartbeat:Connect(guard("WalkFling", function()
            if not Config.WalkFling then return end
            local hrp = getHRP(LP.Character)
            if not hrp then return end
            vel = hrp.AssemblyLinearVelocity
            hrp.AssemblyLinearVelocity = vel * Config.FlingPower + Vector3.new(0, Config.FlingPower, 0)
        end))
        walkConns[#walkConns + 1] = RunService.RenderStepped:Connect(guard("WalkFling", function()
            if not Config.WalkFling then return end
            local hrp = getHRP(LP.Character)
            if hrp then hrp.AssemblyLinearVelocity = vel end
        end))
        walkConns[#walkConns + 1] = RunService.Stepped:Connect(guard("WalkFling", function()
            if not Config.WalkFling then return end
            local hrp = getHRP(LP.Character)
            if hrp then
                hrp.AssemblyLinearVelocity = vel + Vector3.new(0, sign, 0)
                sign = -sign
            end
        end))
    end

    ------------------------------------------------------------ CLICK / LOOP FLING (teleport-touch)
    local function touchFling(targetChar)
        if flingBusy or cleaned then return end
        local myChar = LP.Character
        local myHRP, myHum = getHRP(myChar), getHum(myChar)
        local tHRP, tHum = getHRP(targetChar), getHum(targetChar)
        if not myHRP or not myHum or myHum.Health <= 0 then return end
        if not tHRP or not tHum or tHum.Health <= 0 then return end

        flingBusy = true
        local cam = Workspace.CurrentCamera
        local origCF = myHRP.CFrame
        local origSubject = cam and cam.CameraSubject
        if cam then cam.CameraSubject = tHum end

        local power = Config.FlingPower
        local t0, spin = os.clock(), 0
        local s, e = pcall(function()
            while not cleaned and os.clock() - t0 < Config.FlingTime do
                RunService.Heartbeat:Wait()
                if LP.Character ~= myChar then break end
                myHRP = getHRP(myChar)
                tHRP = getHRP(targetChar)
                if not myHRP or not tHRP or not targetChar.Parent then break end
                spin = (spin + 12) % 360
                local predicted = tHRP.Position + tHRP.AssemblyLinearVelocity * 0.05
                myHRP.CFrame = CFrame.new(predicted) * CFrame.Angles(0, math.rad(spin), 0)
                myHRP.AssemblyLinearVelocity = Vector3.new(power, power, power)
                myHRP.AssemblyAngularVelocity = Vector3.new(power, power, power)
            end
        end)

        -- restore everything that was changed
        local finalHRP = getHRP(LP.Character)
        if finalHRP and LP.Character == myChar then
            finalHRP.AssemblyLinearVelocity = Vector3.zero
            finalHRP.AssemblyAngularVelocity = Vector3.zero
            finalHRP.CFrame = origCF
        end
        local c2 = Workspace.CurrentCamera
        if c2 then
            if origSubject and origSubject.Parent and LP.Character == myChar then
                c2.CameraSubject = origSubject
            else
                c2.CameraSubject = getHum(LP.Character) or c2.CameraSubject
            end
        end
        flingBusy = false
        if not s then addError("TouchFling", e) end
    end

    local lastTap = 0
    local function handleClickFling(pos)
        if not Config.ClickFling or flingBusy then return end
        local cam = Workspace.CurrentCamera
        if not cam then return end
        local ray = cam:ViewportPointToRay(pos.X, pos.Y)
        local params = RaycastParams.new()
        params.FilterType = Enum.RaycastFilterType.Exclude
        params.FilterDescendantsInstances = LP.Character and { LP.Character } or {}
        local result = Workspace:Raycast(ray.Origin, ray.Direction * 2000, params)
        if not result then return end
        local plr, char = playerFromAnyAncestor(result.Instance)
        if plr and plr ~= LP and char then
            task.spawn(touchFling, char)
        end
    end
    local function onTap(pos)
        local now = os.clock()
        if now - lastTap < 0.15 then return end
        lastTap = now
        handleClickFling(pos)
    end
    bind(UserInputService.TouchTapInWorld, guard("ClickFling", function(pos, processed)
        if processed then return end
        onTap(pos)
    end))
    bind(UserInputService.InputBegan, guard("ClickFling", function(input, processed)
        if processed then return end
        if input.UserInputType == Enum.UserInputType.MouseButton1 then onTap(input.Position) end
    end))

    ------------------------------------------------------------ VEHICLES
    local function vehicleRoot(vehicle)
        local seat = State.Vehicles[vehicle]
        if seat and seat.Parent then return seat.AssemblyRootPart or seat end
        return vehicle.PrimaryPart or vehicle:FindFirstChildWhichIsA("BasePart", true)
    end

    local function setVehicleNoclip(vehicle, enabled)
        if enabled then
            local orig = State.NoclipState[vehicle] or {}
            for _, part in ipairs(vehicle:GetDescendants()) do
                if part:IsA("BasePart") and orig[part] == nil
                    and not part:IsA("Seat") and not part:IsA("VehicleSeat") then
                    orig[part] = part.CanCollide
                    part.CanCollide = false
                end
            end
            State.NoclipState[vehicle] = orig
        else
            local orig = State.NoclipState[vehicle]
            if orig then
                for part, st in pairs(orig) do
                    if part and part.Parent then part.CanCollide = st end
                end
                State.NoclipState[vehicle] = nil
            end
        end
    end

    -- Vehicle Fling: launches the vehicle upward with a violent spin (strength scales with Fling Power)
    local function flingVehicle(vehicle)
        local root = vehicleRoot(vehicle)
        if not root then return end
        local up = math.clamp(Config.FlingPower / 10, 100, 1000)
        root.AssemblyLinearVelocity = Vector3.new(math.random(-50, 50), up, math.random(-50, 50))
        root.AssemblyAngularVelocity = Vector3.new(
            math.random(-50, 50), math.random(-50, 50), math.random(-50, 50))
    end

    local function stopFlyVehicle()
        if State.FlyLV then pcall(function() State.FlyLV:Destroy() end) end
        if State.FlyAO then pcall(function() State.FlyAO:Destroy() end) end
        if State.FlyAtt then pcall(function() State.FlyAtt:Destroy() end) end
        State.FlyLV, State.FlyAO, State.FlyAtt = nil, nil, nil
        State.FlyVehicle, State.FlyRoot = nil, nil
        State.PanelInput = Vector3.zero
        if State.UI.FlyPanel then State.UI.FlyPanel.Visible = false end
    end

    local function startFlyVehicle(vehicle)
        if State.FlyVehicle == vehicle then return end
        stopFlyVehicle()
        local root = vehicleRoot(vehicle)
        if not root then return end
        local att = new("Attachment", { Name = "FlingMenuFlyAtt" }, root)
        local lv = new("LinearVelocity", {
            Attachment0 = att, VelocityConstraintMode = Enum.VelocityConstraintMode.Vector,
            MaxForce = math.huge, VectorVelocity = Vector3.zero,
        }, root)
        -- keeps the vehicle level (yaw preserved) so it doesn't tumble while flying
        local flat = Vector3.new(root.CFrame.LookVector.X, 0, root.CFrame.LookVector.Z)
        if flat.Magnitude < 0.05 then flat = Vector3.new(root.CFrame.RightVector.X, 0, root.CFrame.RightVector.Z) end
        if flat.Magnitude < 0.05 then flat = Vector3.zAxis end
        local ao = new("AlignOrientation", {
            Attachment0 = att, Mode = Enum.OrientationAlignmentMode.OneAttachment,
            MaxTorque = math.huge, Responsiveness = 40, RigidityEnabled = false,
            CFrame = CFrame.lookAt(Vector3.zero, flat.Unit),
        }, root)
        State.FlyAtt, State.FlyLV, State.FlyAO = att, lv, ao
        State.FlyVehicle, State.FlyRoot = vehicle, root
        if State.UI.FlyPanel then State.UI.FlyPanel.Visible = true end
    end

    local function detectVehicle()
        local hum = getHum(LP.Character)
        local seat = hum and hum.SeatPart
        local veh = seat and topModel(seat)
        if veh then State.Vehicles[veh] = seat end

        if Config.VehicleFly and veh then
            startFlyVehicle(veh)
        elseif State.FlyVehicle then
            stopFlyVehicle()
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
            for _, d in pairs(obj.drawing) do pcall(function() d:Remove() end) end
        end
        if obj.bb then pcall(function() obj.bb:Destroy() end) end
        State.ESPObjects[plr] = nil
    end

    local function clearAllESP()
        for plr in pairs(State.ESPObjects) do destroyESPFor(plr) end
    end

    local function createESPFor(plr, hrp)
        local obj = { HRP = hrp }
        if drawingOk then
            local box = Drawing.new("Square")
            box.Thickness, box.Filled, box.Visible = 2, false, false
            local nameT = Drawing.new("Text")
            nameT.Size, nameT.Center, nameT.Outline, nameT.Visible = 14, true, true, false
            local distT = Drawing.new("Text")
            distT.Size, distT.Center, distT.Outline, distT.Visible = 12, true, true, false
            obj.drawing = { box = box, name = nameT, dist = distT }
        else
            local bb = new("BillboardGui", {
                Name = "ESP_" .. plr.Name, Adornee = hrp, AlwaysOnTop = true,
                Size = UDim2.fromScale(4, 6), LightInfluence = 0, ResetOnSpawn = false,
            }, State.UI.ESPFolder)
            local frame = new("Frame", {
                Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, BorderSizePixel = 0,
            }, bb)
            obj.stroke = new("UIStroke", { Thickness = 2, Color = Color3.fromRGB(255, 70, 70) }, frame)
            obj.nameL = new("TextLabel", {
                Size = UDim2.new(1, 0, 0, 16), Position = UDim2.new(0, 0, 0, -18),
                BackgroundTransparency = 1, Text = plr.DisplayName, TextSize = 14,
                Font = Enum.Font.GothamBold, TextStrokeTransparency = 0,
            }, bb)
            obj.distL = new("TextLabel", {
                Size = UDim2.new(1, 0, 0, 14), Position = UDim2.new(0, 0, 1, 2),
                BackgroundTransparency = 1, Text = "", TextSize = 12,
                Font = Enum.Font.Gotham, TextColor3 = Color3.fromRGB(210, 210, 220),
                TextStrokeTransparency = 0,
            }, bb)
            obj.frame, obj.bb = frame, bb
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
        local originPos = localHRP and localHRP.Position or cam.CFrame.Position

        for _, plr in ipairs(Players:GetPlayers()) do
            if plr ~= LP then
                local char = getChar(plr)
                local hrp, hum = getHRP(char), getHum(char)
                if hrp and hum and hum.Health > 0 then
                    local obj = State.ESPObjects[plr]
                    if obj and obj.HRP ~= hrp then destroyESPFor(plr) obj = nil end
                    if not obj then obj = createESPFor(plr, hrp) end
                    local col = espColorFor(plr)
                    local label = plr.DisplayName .. (plr == Config.Target and " [TARGET]" or "")
                    local dist = math.floor((hrp.Position - originPos).Magnitude)

                    if obj.drawing then
                        local d = obj.drawing
                        local pos, onScreen = cam:WorldToViewportPoint(hrp.Position)
                        if onScreen and pos.Z > 0 then
                            local top = cam:WorldToViewportPoint(hrp.Position + Vector3.new(0, 3, 0))
                            local bot = cam:WorldToViewportPoint(hrp.Position - Vector3.new(0, 3, 0))
                            local h = math.abs(bot.Y - top.Y)
                            local w = h * 0.6
                            d.box.Size = Vector2.new(w, h)
                            d.box.Position = Vector2.new(pos.X - w / 2, top.Y)
                            d.box.Color = col
                            d.box.Visible = Config.ESPBoxes
                            d.name.Text = label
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
                        obj.stroke.Enabled = Config.ESPBoxes
                        obj.stroke.Color = col
                        obj.nameL.Visible = Config.ESPNames
                        obj.nameL.TextColor3 = col
                        obj.nameL.Text = label
                        obj.distL.Visible = Config.ESPDistances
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
    bind(RunService.RenderStepped, guard("ESP", updateESP))

    ------------------------------------------------------------ MAIN TICK
    local lastLoop, lastVehFling, lastNoclip = 0, 0, 0

    bind(RunService.Heartbeat, guard("Tick", function(dt)
        local now = os.clock()

        -- loop fling
        if Config.LoopFling and not flingBusy and now - lastLoop >= 0.4 then
            local t = Config.Target
            local tc = t and t.Parent and getChar(t)
            if tc and getHRP(tc) then
                lastLoop = now
                task.spawn(touchFling, tc)
            end
        end

        detectVehicle()

        local doNoclip = now - lastNoclip > 0.5
        local doFling = now - lastVehFling > 0.3
        for veh in pairs(State.Vehicles) do
            if not veh.Parent then
                State.Vehicles[veh] = nil
                State.NoclipState[veh] = nil
            else
                if Config.VehicleSpin then
                    local root = vehicleRoot(veh)
                    if root then
                        root.CFrame = root.CFrame * CFrame.Angles(0, math.rad(Config.VehicleSpinSpeed) * dt, 0)
                    end
                end
                if Config.VehicleNoclip and doNoclip then setVehicleNoclip(veh, true) end
                if Config.VehicleFling and doFling then flingVehicle(veh) end
            end
        end
        if doNoclip then lastNoclip = now end
        if doFling then lastVehFling = now end

        -- vehicle fly
        if State.FlyLV and State.FlyVehicle then
            if not State.FlyVehicle.Parent or not State.FlyLV.Parent then
                stopFlyVehicle()
            else
                if State.FlyAO then State.FlyAO.Enabled = not Config.VehicleSpin end
                local inp = State.PanelInput
                if not UserInputService:GetFocusedTextBox() then
                    local k = Vector3.zero
                    if UserInputService:IsKeyDown(Enum.KeyCode.W) then k += Vector3.zAxis end
                    if UserInputService:IsKeyDown(Enum.KeyCode.S) then k -= Vector3.zAxis end
                    if UserInputService:IsKeyDown(Enum.KeyCode.D) then k += Vector3.xAxis end
                    if UserInputService:IsKeyDown(Enum.KeyCode.A) then k -= Vector3.xAxis end
                    if UserInputService:IsKeyDown(Enum.KeyCode.Space) then k += Vector3.yAxis end
                    if UserInputService:IsKeyDown(Enum.KeyCode.LeftShift) then k -= Vector3.yAxis end
                    -- panel buttons (set directly) take priority over any held keys
                    if k.Magnitude > 0 then
                        inp = Vector3.new(math.clamp(k.X, -1, 1), math.clamp(k.Y, -1, 1), math.clamp(k.Z, -1, 1))
                    end
                end
                local cam = Workspace.CurrentCamera
                local dir = Vector3.zero
                if cam then
                    local look = Vector3.new(cam.CFrame.LookVector.X, 0, cam.CFrame.LookVector.Z)
                    local right = Vector3.new(cam.CFrame.RightVector.X, 0, cam.CFrame.RightVector.Z)
                    if look.Magnitude > 0.001 then dir += look.Unit * inp.Z end
                    if right.Magnitude > 0.001 then dir += right.Unit * inp.X end
                end
                dir += Vector3.new(0, inp.Y, 0)
                State.FlyLV.VectorVelocity = dir * Config.VehicleFlySpeed
            end
        end
    end))

    ------------------------------------------------------------ UI BUILDING BLOCKS
    local function sectionHeader(parent, text)
        return new("TextLabel", {
            Size = UDim2.new(1, 0, 0, 22), BackgroundTransparency = 1, Text = text,
            TextColor3 = C_SUBTEXT, TextSize = 12, Font = Enum.Font.GothamBold,
            TextXAlignment = Enum.TextXAlignment.Left, LayoutOrder = nextOrder(parent),
        }, parent)
    end

    local function infoLabel(parent, text)
        local l = new("TextLabel", {
            Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y,
            BackgroundColor3 = C_PANEL, Text = text, TextColor3 = C_SUBTEXT, TextSize = 13,
            Font = Enum.Font.Gotham, BorderSizePixel = 0, TextWrapped = true,
            TextXAlignment = Enum.TextXAlignment.Left, TextYAlignment = Enum.TextYAlignment.Top,
            LayoutOrder = nextOrder(parent),
        }, parent)
        corner(l, 10)
        pad(l, 12, 12, 10, 10)
        return l
    end

    local function bigButton(parent, text, color, h)
        local b = new("TextButton", {
            Size = UDim2.new(1, 0, 0, h or 46), BackgroundColor3 = color, Text = text,
            TextColor3 = C_TEXT, TextSize = 14, Font = Enum.Font.GothamBold,
            BorderSizePixel = 0, AutoButtonColor = false, LayoutOrder = nextOrder(parent),
        }, parent)
        corner(b, 10)
        return b
    end

    local function makeToggle(parent, label, initial, callback)
        local frame = new("Frame", {
            Size = UDim2.new(1, 0, 0, 48), BackgroundColor3 = C_PANEL, BorderSizePixel = 0,
            LayoutOrder = nextOrder(parent),
        }, parent)
        corner(frame, 10)
        new("TextLabel", {
            Size = UDim2.new(1, -96, 1, 0), Position = UDim2.fromOffset(12, 0),
            BackgroundTransparency = 1, Text = label, TextColor3 = C_TEXT, TextSize = 14,
            Font = Enum.Font.GothamMedium, TextXAlignment = Enum.TextXAlignment.Left,
            TextWrapped = true,
        }, frame)
        local btn = new("TextButton", {
            Size = UDim2.fromOffset(72, 34), AnchorPoint = Vector2.new(1, 0.5),
            Position = UDim2.new(1, -10, 0.5, 0), BackgroundColor3 = initial and C_ON or C_OFF,
            Text = initial and "ON" or "OFF", TextColor3 = C_TEXT, TextSize = 13,
            Font = Enum.Font.GothamBold, BorderSizePixel = 0, AutoButtonColor = false,
        }, frame)
        corner(btn, 17)
        local state = initial
        local handle = { Frame = frame }
        local function apply(v)
            state = v
            btn.BackgroundColor3 = v and C_ON or C_OFF
            btn.Text = v and "ON" or "OFF"
        end
        handle.Set = apply
        btn.Activated:Connect(function()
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
        return handle
    end

    local function makeSlider(parent, label, min, max, initial, callback, display)
        local frame = new("Frame", {
            Size = UDim2.new(1, 0, 0, 68), BackgroundColor3 = C_PANEL, BorderSizePixel = 0,
            LayoutOrder = nextOrder(parent),
        }, parent)
        corner(frame, 10)
        new("TextLabel", {
            Size = UDim2.new(1, -90, 0, 24), Position = UDim2.fromOffset(12, 6),
            BackgroundTransparency = 1, Text = label, TextColor3 = C_TEXT, TextSize = 14,
            Font = Enum.Font.GothamMedium, TextXAlignment = Enum.TextXAlignment.Left,
        }, frame)
        local function fmt(v) return display and display(v) or tostring(v) end
        local valueText = new("TextLabel", {
            Size = UDim2.fromOffset(76, 24), Position = UDim2.new(1, -88, 0, 6),
            BackgroundTransparency = 1, Text = fmt(initial), TextColor3 = C_ACCENT, TextSize = 14,
            Font = Enum.Font.GothamBold, TextXAlignment = Enum.TextXAlignment.Right,
        }, frame)
        -- tall invisible hit area so thumbs can grab it easily
        local hit = new("Frame", {
            Size = UDim2.new(1, -28, 0, 32), Position = UDim2.fromOffset(14, 32),
            BackgroundTransparency = 1, Active = true,
        }, frame)
        local track = new("Frame", {
            Size = UDim2.new(1, 0, 0, 8), AnchorPoint = Vector2.new(0, 0.5),
            Position = UDim2.fromScale(0, 0.5), BackgroundColor3 = Color3.fromRGB(45, 45, 60),
            BorderSizePixel = 0,
        }, hit)
        corner(track, 4)
        local rel0 = math.clamp((initial - min) / (max - min), 0, 1)
        local fill = new("Frame", {
            Size = UDim2.fromScale(rel0, 1), BackgroundColor3 = C_ACCENT, BorderSizePixel = 0,
        }, track)
        corner(fill, 4)
        local knob = new("Frame", {
            Size = UDim2.fromOffset(22, 22), AnchorPoint = Vector2.new(0.5, 0.5),
            Position = UDim2.new(rel0, 0, 0.5, 0), BackgroundColor3 = Color3.fromRGB(255, 255, 255),
            BorderSizePixel = 0,
        }, track)
        corner(knob, 11)

        local active = nil
        local function update(x)
            local rel = math.clamp((x - track.AbsolutePosition.X) / math.max(track.AbsoluteSize.X, 1), 0, 1)
            local value = math.floor(min + rel * (max - min) + 0.5)
            fill.Size = UDim2.fromScale(rel, 1)
            knob.Position = UDim2.new(rel, 0, 0.5, 0)
            valueText.Text = fmt(value)
            if callback then
                local s, e = pcall(callback, value)
                if not s then addError("Slider:" .. label, e) end
            end
        end
        hit.InputBegan:Connect(function(input)
            if input.UserInputType == Enum.UserInputType.Touch
                or input.UserInputType == Enum.UserInputType.MouseButton1 then
                active = input
                if parent:IsA("ScrollingFrame") then parent.ScrollingEnabled = false end
                update(input.Position.X)
            end
        end)
        bind(UserInputService.InputChanged, function(input)
            if not active then return end
            local isMove = (active.UserInputType == Enum.UserInputType.Touch and input == active)
                or (active.UserInputType == Enum.UserInputType.MouseButton1
                    and input.UserInputType == Enum.UserInputType.MouseMovement)
            if isMove then update(input.Position.X) end
        end)
        bind(UserInputService.InputEnded, function(input)
            if active and (input == active
                or (active.UserInputType == Enum.UserInputType.MouseButton1
                    and input.UserInputType == Enum.UserInputType.MouseButton1)) then
                active = nil
                if parent:IsA("ScrollingFrame") then parent.ScrollingEnabled = true end
            end
        end)
        return frame
    end

    ------------------------------------------------------------ MAIN GUI
    local screen = new("ScreenGui", {
        Name = "FlingMenu", ResetOnSpawn = false, IgnoreGuiInset = true,
        DisplayOrder = 999, ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
    }, PlayerGui)
    pcall(function() screen.ScreenInsets = Enum.ScreenInsets.DeviceSafeInsets end)
    State.UI.Screen = screen
    State.UI.ESPFolder = new("Folder", { Name = "ESP" }, screen)

    -- Panel size is relative to the screen (works on landscape phones, portrait phones, tablets, PC)
    local main = new("Frame", {
        Name = "Main", Size = UDim2.fromScale(0.92, 0.86),
        Position = UDim2.fromScale(0.5, 0.5), AnchorPoint = Vector2.new(0.5, 0.5),
        BackgroundColor3 = C_BG, BorderSizePixel = 0, ClipsDescendants = true,
    }, screen)
    corner(main, 14)
    stroke(main, Color3.fromRGB(55, 55, 75), 1)
    new("UISizeConstraint", { MinSize = Vector2.new(260, 220), MaxSize = Vector2.new(440, 420) }, main)

    local titleBar = new("Frame", {
        Size = UDim2.new(1, 0, 0, 40), BackgroundColor3 = C_PANEL, BorderSizePixel = 0,
    }, main)
    new("TextLabel", {
        Size = UDim2.new(1, -60, 1, 0), Position = UDim2.fromOffset(14, 0),
        BackgroundTransparency = 1, Text = "Fling Menu  (drag me)", TextColor3 = C_TEXT, TextSize = 15,
        Font = Enum.Font.GothamBold, TextXAlignment = Enum.TextXAlignment.Left,
    }, titleBar)
    local closeBtn = new("TextButton", {
        Size = UDim2.fromOffset(34, 30), AnchorPoint = Vector2.new(1, 0.5),
        Position = UDim2.new(1, -8, 0.5, 0), BackgroundColor3 = C_DANGER, Text = "X",
        TextColor3 = C_TEXT, TextSize = 15, Font = Enum.Font.GothamBold,
        BorderSizePixel = 0, AutoButtonColor = false,
    }, titleBar)
    corner(closeBtn, 8)

    local bubble = new("TextButton", {
        Name = "Bubble", Size = UDim2.fromOffset(56, 56), AnchorPoint = Vector2.new(0, 0.5),
        Position = UDim2.new(0, 12, 0.5, 0), BackgroundColor3 = C_ACCENT, Text = "F",
        TextColor3 = C_TEXT, TextSize = 24, Font = Enum.Font.GothamBold,
        BorderSizePixel = 0, AutoButtonColor = false, Visible = false,
    }, screen)
    corner(bubble, 28)
    stroke(bubble, Color3.fromRGB(140, 175, 255), 2)

    local function clampInto(target)
        local ss, sp = screen.AbsoluteSize, screen.AbsolutePosition
        local ts, tp = target.AbsoluteSize, target.AbsolutePosition
        local x = math.clamp(tp.X, sp.X, sp.X + math.max(ss.X - ts.X, 0))
        local y = math.clamp(tp.Y, sp.Y, sp.Y + math.max(ss.Y - ts.Y, 0))
        local a = target.AnchorPoint
        target.Position = UDim2.fromOffset(x - sp.X + a.X * ts.X, y - sp.Y + a.Y * ts.Y)
    end

    local function makeDraggable(handle, target, onTapFn)
        local active, startInput, startTL, moved = nil, nil, nil, false
        handle.InputBegan:Connect(function(input)
            if input.UserInputType == Enum.UserInputType.Touch
                or input.UserInputType == Enum.UserInputType.MouseButton1 then
                active = input
                startInput = input.Position
                startTL = target.AbsolutePosition
                moved = false
            end
        end)
        bind(UserInputService.InputChanged, function(input)
            if not active then return end
            local isMove = (active.UserInputType == Enum.UserInputType.Touch and input == active)
                or (active.UserInputType == Enum.UserInputType.MouseButton1
                    and input.UserInputType == Enum.UserInputType.MouseMovement)
            if not isMove then return end
            local d = input.Position - startInput
            if d.Magnitude > 8 then moved = true end
            if moved then
                local ss, sp = screen.AbsoluteSize, screen.AbsolutePosition
                local ts = target.AbsoluteSize
                local x = math.clamp(startTL.X + d.X, sp.X, sp.X + math.max(ss.X - ts.X, 0))
                local y = math.clamp(startTL.Y + d.Y, sp.Y, sp.Y + math.max(ss.Y - ts.Y, 0))
                local a = target.AnchorPoint
                target.Position = UDim2.fromOffset(x - sp.X + a.X * ts.X, y - sp.Y + a.Y * ts.Y)
            end
        end)
        bind(UserInputService.InputEnded, function(input)
            if active and (input == active
                or (active.UserInputType == Enum.UserInputType.MouseButton1
                    and input.UserInputType == Enum.UserInputType.MouseButton1)) then
                local wasMoved = moved
                active = nil
                if not wasMoved and onTapFn then onTapFn() end
            end
        end)
    end

    local function showMenu(v)
        main.Visible = v
        bubble.Visible = not v
    end
    closeBtn.Activated:Connect(function() showMenu(false) end)
    makeDraggable(titleBar, main, nil)
    makeDraggable(bubble, bubble, function() showMenu(true) end)

    -- Toggle: RightShift (PC fallback; your device is touch-only, use the bubble)
    bind(UserInputService.InputBegan, function(input, processed)
        if processed then return end
        if input.KeyCode == Enum.KeyCode.RightShift then showMenu(not main.Visible) end
    end)

    -- keep both panels on-screen after rotation / resize
    bind(screen:GetPropertyChangedSignal("AbsoluteSize"), function()
        task.defer(function()
            if cleaned then return end
            clampInto(main)
            clampInto(bubble)
        end)
    end)

    -- Tabs: 2 rows x 4 columns, always fits the panel width
    local tabBar = new("Frame", {
        Size = UDim2.new(1, -16, 0, 76), Position = UDim2.fromOffset(8, 46), BackgroundTransparency = 1,
    }, main)
    new("UIGridLayout", {
        CellSize = UDim2.new(0.25, -5, 0.5, -3), CellPadding = UDim2.fromOffset(6, 6),
        SortOrder = Enum.SortOrder.LayoutOrder, FillDirectionMaxCells = 4,
    }, tabBar)

    local content = new("Frame", {
        Size = UDim2.new(1, -16, 1, -130), Position = UDim2.fromOffset(8, 124),
        BackgroundColor3 = C_PANEL, BorderSizePixel = 0, ClipsDescendants = true,
    }, main)
    corner(content, 10)

    local tabs, tabButtons = {}, {}
    local function makePage(name)
        local page = new("ScrollingFrame", {
            Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, BorderSizePixel = 0,
            ScrollBarThickness = 4, ScrollBarImageColor3 = Color3.fromRGB(90, 90, 115),
            CanvasSize = UDim2.new(), AutomaticCanvasSize = Enum.AutomaticSize.Y,
            ScrollingDirection = Enum.ScrollingDirection.Y, Visible = false,
        }, content)
        pad(page, 8, 12, 8, 8)
        new("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 8) }, page)
        tabs[name] = page
        return page
    end

    local function makeTabBtn(name, order)
        local btn = new("TextButton", {
            BackgroundColor3 = C_PANEL2, Text = name, LayoutOrder = order, TextColor3 = C_SUBTEXT,
            TextScaled = true, Font = Enum.Font.GothamMedium, BorderSizePixel = 0, AutoButtonColor = false,
        }, tabBar)
        corner(btn, 8)
        new("UITextSizeConstraint", { MaxTextSize = 14, MinTextSize = 8 }, btn)
        pad(btn, 4, 4, 2, 2)
        tabButtons[name] = btn
        btn.Activated:Connect(function()
            for n, pg in pairs(tabs) do pg.Visible = (n == name) end
            for n, b in pairs(tabButtons) do
                local a = (n == name)
                b.BackgroundColor3 = a and C_ACCENT or C_PANEL2
                b.TextColor3 = a and C_TEXT or C_SUBTEXT
            end
            State.UI.ErrTabOpen = (name == "Errors")
            if name == "Errors" and State.UI.RefreshErrors then pcall(State.UI.RefreshErrors) end
        end)
    end

    local tabOrder = { "Home", "Walk", "Click", "Target", "Vehicle", "ESP", "Settings", "Errors" }
    for i, name in ipairs(tabOrder) do
        makeTabBtn(name, i)
        makePage(name)
    end

    -- Home
    infoLabel(tabs.Home,
        "Fling Menu v5.1\nESP renderer: " .. (drawingOk and "Drawing" or "Billboard fallback") .. "\n\n" ..
        "Walk: players touching you get launched, your movement is untouched.\n" ..
        "Click: tap a player, you snap onto them, fling, then return.\n" ..
        "Target: pick a player for Loop Fling and ESP highlight.\n" ..
        "Vehicle: fling / spin / noclip / fly any vehicle you sat in.\n" ..
        "Close with X, reopen with the F bubble. Both can be dragged.")

    -- Walk
    makeToggle(tabs.Walk, "WalkFling", Config.WalkFling, function(v)
        Config.WalkFling = v
        if v then startWalk() else stopWalk() end
    end)
    infoLabel(tabs.Walk, "Only launches players who physically bump into you. Power is set in Settings.")

    -- Click
    makeToggle(tabs.Click, "ClickFling", Config.ClickFling, function(v) Config.ClickFling = v end)
    infoLabel(tabs.Click, "Tap a player in the world: you snap onto them, fling them, then return to your spot. Duration and power are in Settings.")

    -- Target
    sectionHeader(tabs.Target, "SELECT TARGET")
    local refreshBtn = bigButton(tabs.Target, "Refresh Player List", C_ACCENT)
    State.UI.LoopToggle = makeToggle(tabs.Target, "Loop Fling (selected target)", Config.LoopFling, function(v)
        if v and not Config.Target then return false end
        Config.LoopFling = v
    end)

    local function setTarget(plr)
        Config.Target = plr
        for _, btn in ipairs(tabs.Target:GetChildren()) do
            if btn.Name == "PlayerBtn" then
                btn.BackgroundColor3 = (plr and btn:GetAttribute("PlayerId") == plr.UserId) and C_ACCENT or C_PANEL2
            end
        end
    end

    local function refreshTargetList()
        if cleaned then return end
        for _, c in ipairs(tabs.Target:GetChildren()) do
            if c.Name == "PlayerBtn" then c:Destroy() end
        end
        local i = 0
        for _, plr in ipairs(Players:GetPlayers()) do
            if plr ~= LP then
                i += 1
                local btn = new("TextButton", {
                    Name = "PlayerBtn", Size = UDim2.new(1, 0, 0, 44), LayoutOrder = 100 + i,
                    BackgroundColor3 = (Config.Target == plr) and C_ACCENT or C_PANEL2,
                    TextColor3 = C_TEXT, Text = plr.DisplayName .. " (@" .. plr.Name .. ")",
                    TextSize = 14, Font = Enum.Font.GothamMedium, BorderSizePixel = 0,
                    AutoButtonColor = false, TextTruncate = Enum.TextTruncate.AtEnd,
                }, tabs.Target)
                corner(btn, 8)
                pad(btn, 10, 10, 0, 0)
                btn:SetAttribute("PlayerId", plr.UserId)
                btn.Activated:Connect(function() setTarget(plr) end)
            end
        end
    end
    refreshBtn.Activated:Connect(function() pcall(refreshTargetList) end)
    task.defer(function() pcall(refreshTargetList) end)

    bind(Players.PlayerAdded, function()
        task.delay(0.5, function() pcall(refreshTargetList) end)
    end)
    bind(Players.PlayerRemoving, function(plr)
        if Config.Target == plr then
            Config.LoopFling = false
            Config.Target = nil
            if State.UI.LoopToggle then State.UI.LoopToggle.Set(false) end
        end
        destroyESPFor(plr)
        task.delay(0.5, function() pcall(refreshTargetList) end)
    end)

    -- Vehicle
    sectionHeader(tabs.Vehicle, "CONTROL")
    makeToggle(tabs.Vehicle, "Vehicle Fling", Config.VehicleFling, function(v) Config.VehicleFling = v end)
    makeToggle(tabs.Vehicle, "Vehicle Spin", Config.VehicleSpin, function(v) Config.VehicleSpin = v end)
    makeSlider(tabs.Vehicle, "Spin Speed (deg/s)", 10, 720, Config.VehicleSpinSpeed,
        function(v) Config.VehicleSpinSpeed = v end)
    makeToggle(tabs.Vehicle, "Vehicle Noclip", Config.VehicleNoclip, function(v)
        Config.VehicleNoclip = v
        if not v then
            for veh in pairs(State.Vehicles) do setVehicleNoclip(veh, false) end
        end
    end)
    sectionHeader(tabs.Vehicle, "FLIGHT")
    makeToggle(tabs.Vehicle, "Vehicle Fly", Config.VehicleFly, function(v)
        Config.VehicleFly = v
        if not v then stopFlyVehicle() end
    end)
    makeSlider(tabs.Vehicle, "Fly Speed", 10, 200, Config.VehicleFlySpeed,
        function(v) Config.VehicleFlySpeed = v end)
    infoLabel(tabs.Vehicle, "Sit in a vehicle once: fling/spin/noclip keep applying to it even after you get out, until you toggle them off.\nFly: enable it, sit in a seat, use the arrow panel on the right.")

    -- ESP
    makeToggle(tabs.ESP, "ESP Enabled", Config.ESPEnabled, function(v)
        Config.ESPEnabled = v
        if not v then clearAllESP() end
    end)
    makeToggle(tabs.ESP, "Boxes", Config.ESPBoxes, function(v) Config.ESPBoxes = v end)
    makeToggle(tabs.ESP, "Names", Config.ESPNames, function(v) Config.ESPNames = v end)
    makeToggle(tabs.ESP, "Distances", Config.ESPDistances, function(v) Config.ESPDistances = v end)
    infoLabel(tabs.ESP, "The selected Target is drawn yellow with a [TARGET] tag.")

    -- Settings
    makeSlider(tabs.Settings, "Fling Power", 100, 10000, Config.FlingPower,
        function(v) Config.FlingPower = v end)
    makeSlider(tabs.Settings, "Click/Loop Fling Time", 3, 30, math.floor(Config.FlingTime * 10 + 0.5),
        function(v) Config.FlingTime = v / 10 end,
        function(v) return string.format("%.1fs", v / 10) end)

    -- Errors
    local copyAll = bigButton(tabs.Errors, "Copy All Errors", C_ACCENT)
    local clearBtn = bigButton(tabs.Errors, "Clear Errors", C_DANGER, 40)

    local function refreshErrors()
        if cleaned then return end
        for _, c in ipairs(tabs.Errors:GetChildren()) do
            if c.Name == "ErrItem" then c:Destroy() end
        end
        if #State.Errors == 0 then
            new("TextLabel", {
                Name = "ErrItem", Size = UDim2.new(1, 0, 0, 36), BackgroundTransparency = 1,
                Text = "No errors logged.", TextColor3 = C_SUBTEXT, TextSize = 13,
                Font = Enum.Font.Gotham, LayoutOrder = 100,
            }, tabs.Errors)
            return
        end
        for i, e in ipairs(State.Errors) do
            local item = new("TextLabel", {
                Name = "ErrItem", Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y,
                BackgroundColor3 = Color3.fromRGB(44, 34, 42), BorderSizePixel = 0,
                Text = string.format("[%s] %s\n%s", e.time, e.source, e.message),
                TextColor3 = C_TEXT, TextSize = 12, Font = Enum.Font.Gotham, TextWrapped = true,
                TextXAlignment = Enum.TextXAlignment.Left, TextYAlignment = Enum.TextYAlignment.Top,
                LayoutOrder = 100 + i,
            }, tabs.Errors)
            corner(item, 8)
            pad(item, 8, 8, 6, 6)
        end
    end
    State.UI.RefreshErrors = refreshErrors
    refreshErrors()

    clearBtn.Activated:Connect(function()
        table.clear(State.Errors)
        lastErrKey = nil
        pcall(refreshErrors)
    end)
    copyAll.Activated:Connect(function()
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

    tabs.Home.Visible = true
    tabButtons.Home.BackgroundColor3 = C_ACCENT
    tabButtons.Home.TextColor3 = C_TEXT

    ------------------------------------------------------------ FLY PANEL (right-middle: clear of the jump button and thumbstick)
    local flyPanel = new("Frame", {
        Name = "FlyPanel", Size = UDim2.fromOffset(170, 170), AnchorPoint = Vector2.new(1, 0.5),
        Position = UDim2.new(1, -12, 0.5, 0), BackgroundColor3 = C_PANEL,
        BackgroundTransparency = 0.15, BorderSizePixel = 0, Visible = false,
    }, screen)
    corner(flyPanel, 14)
    stroke(flyPanel, Color3.fromRGB(70, 70, 95), 1)
    State.UI.FlyPanel = flyPanel

    local function holdButton(label, pos, size, axis, value)
        local b = new("TextButton", {
            Size = size, Position = pos, BackgroundColor3 = C_PANEL2, Text = label,
            TextColor3 = C_TEXT, TextSize = 16, Font = Enum.Font.GothamBold,
            BorderSizePixel = 0, AutoButtonColor = false,
        }, flyPanel)
        corner(b, 10)
        local active = nil
        local function set(v)
            local c = State.PanelInput
            if axis == "Z" then State.PanelInput = Vector3.new(c.X, c.Y, v)
            elseif axis == "X" then State.PanelInput = Vector3.new(v, c.Y, c.Z)
            else State.PanelInput = Vector3.new(c.X, v, c.Z) end
        end
        b.InputBegan:Connect(function(input)
            if input.UserInputType == Enum.UserInputType.Touch
                or input.UserInputType == Enum.UserInputType.MouseButton1 then
                active = input
                b.BackgroundColor3 = C_ACCENT
                set(value)
            end
        end)
        bind(UserInputService.InputEnded, function(input)
            if active and (input == active
                or (active.UserInputType == Enum.UserInputType.MouseButton1
                    and input.UserInputType == Enum.UserInputType.MouseButton1)) then
                active = nil
                b.BackgroundColor3 = C_PANEL2
                set(0)
            end
        end)
    end
    holdButton("^",    UDim2.fromOffset(60, 8),   UDim2.fromOffset(50, 46), "Z", 1)
    holdButton("v",    UDim2.fromOffset(60, 116), UDim2.fromOffset(50, 46), "Z", -1)
    holdButton("<",    UDim2.fromOffset(8, 62),   UDim2.fromOffset(46, 46), "X", -1)
    holdButton(">",    UDim2.fromOffset(116, 62), UDim2.fromOffset(46, 46), "X", 1)
    holdButton("UP",   UDim2.fromOffset(60, 62),  UDim2.fromOffset(50, 22), "Y", 1)
    holdButton("DOWN", UDim2.fromOffset(60, 86),  UDim2.fromOffset(50, 22), "Y", -1)

    ------------------------------------------------------------ RESPAWN + CLEANUP
    bind(LP.CharacterAdded, function()
        -- old per-character state is dropped, active toggles are re-applied
        stopWalk()
        if Config.WalkFling then startWalk() end
        stopFlyVehicle()
        State.PanelInput = Vector3.zero
    end)

    local function cleanup()
        if cleaned then return end
        cleaned = true
        Config.WalkFling, Config.ClickFling, Config.LoopFling = false, false, false
        for _, c in ipairs(conns) do pcall(function() c:Disconnect() end) end
        table.clear(conns)
        stopWalk()
        clearAllESP()
        stopFlyVehicle()
        for veh in pairs(State.Vehicles) do pcall(setVehicleNoclip, veh, false) end
        table.clear(State.Vehicles)
        table.clear(State.NoclipState)
    end
    screen.Destroying:Connect(cleanup)

    print("[Fling Menu v5.1] Loaded (" .. (drawingOk and "Drawing" or "Billboard") .. " ESP)")
end)

if not ok then
    warn("[Fling Menu] FATAL: " .. tostring(err))
end
