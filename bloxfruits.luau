-- DA HOOD | Aimlock + Silent Aim + ESP
-- PlaceId: 2788229376
-- R6 characters, Tool-based weapons
-- Game data: standard R6 (Head, Torso, Left/Right Arm/Leg, HumanoidRootPart)
--            Tools for weapons, KO/knockdown system
-- NOTE: silent aim hooks — requires executor support for hookfunction or hookmetamethod
--       if your executor doesn't support them, silent aim won't work but aimlock + ESP still will

----------------------------------------------------------------
-- cleanup on re-execute
----------------------------------------------------------------
if getgenv().__DAHOOD_CLEANUP then
    pcall(getgenv().__DAHOOD_CLEANUP)
end

local running = true
local connections = {}
local drawings = {}

local function connect(signal, fn)
    local conn = signal:Connect(fn)
    table.insert(connections, conn)
    return conn
end

getgenv().__DAHOOD_CLEANUP = function()
    running = false
    for _, conn in ipairs(connections) do
        pcall(function() conn:Disconnect() end)
    end
    for _, tbl in pairs(drawings) do
        if type(tbl) == "table" then
            for k, d in pairs(tbl) do
                if k == "skeleton" then
                    for _, line in ipairs(d) do
                        pcall(function() line:Remove() end)
                    end
                else
                    pcall(function() d:Remove() end)
                end
            end
        end
    end
    if getgenv().__DAHOOD_RENDER then
        pcall(function()
            game:GetService("RunService"):UnbindFromRenderStep("DaHoodESP")
        end)
    end
    if getgenv().__DAHOOD_GUI then
        pcall(function() getgenv().__DAHOOD_GUI:Destroy() end)
    end
    -- unhook silent aim
    if getgenv().__DAHOOD_ORIG_NAMECALL then
        -- can't cleanly unhook namecall in most executors, it persists until re-inject
    end
    connections = {}
    drawings = {}
end

----------------------------------------------------------------
-- services
----------------------------------------------------------------
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")
local lp = Players.LocalPlayer
local cam = Workspace.CurrentCamera
local mouse = lp:GetMouse()

----------------------------------------------------------------
-- config
----------------------------------------------------------------
local Config = {
    -- ESP
    EspEnabled     = true,
    EspBoxes       = true,
    EspNames       = true,
    EspHealth      = true,
    EspTracers     = true,
    EspDistance     = true,
    EspSkeleton    = true,
    MaxEspDist     = 1000,

    -- Aimlock
    AimlockEnabled = false,
    AimlockKey     = Enum.KeyCode.Q, -- Q to lock, changeable in GUI
    AimlockBone    = "Head", -- R6: Head, Torso
    Smoothing      = 1.0, -- 1.0 = instant snap
    AimlockFOV     = 350,
    ShowFOV        = true,
    WallCheck      = false, -- OFF = lock through walls
    Prediction     = true, -- lead targets based on velocity

    -- Silent Aim
    SilentAimEnabled = false, -- redirects bullet ray to nearest target server-side
    SilentAimFOV   = 400,
    SilentAimBone  = "Head",

    -- Colors
    ColorEnemy     = Color3.fromRGB(255, 60, 60),    -- red
    ColorKO        = Color3.fromRGB(150, 150, 150),  -- gray for knocked players
}

----------------------------------------------------------------
-- helpers
----------------------------------------------------------------
local function screenCenter()
    local vp = cam.ViewportSize
    return Vector2.new(vp.X / 2, vp.Y / 2)
end

local function worldToScreen(pos)
    local sp, onScreen = cam:WorldToViewportPoint(pos)
    return Vector2.new(sp.X, sp.Y), onScreen, sp.Z
end

local function isAlive(character)
    if not character then return false end
    local hum = character:FindFirstChildOfClass("Humanoid")
    if not hum or hum.Health <= 0 then return false end
    return true
end

local function isKnocked(character)
    if not character then return false end
    -- Da Hood KO: the character has a "BodyEffects" folder with "KO" value or ragdolled state
    local bodyEffects = character:FindFirstChild("BodyEffects")
    if bodyEffects then
        local ko = bodyEffects:FindFirstChild("KO")
        if ko and ko:IsA("BoolValue") and ko.Value == true then
            return true
        end
        -- alternative: check for Ragdoll
        local ragdoll = bodyEffects:FindFirstChild("Ragdoll")
        if ragdoll and ragdoll:IsA("BoolValue") and ragdoll.Value == true then
            return true
        end
    end
    -- fallback: check if humanoid state is ragdoll/freefall for extended time
    return false
end

local function getTargetBone(character, boneName)
    local bone = character:FindFirstChild(boneName)
    if bone then return bone end
    -- R6 fallbacks
    bone = character:FindFirstChild("Head")
    if bone then return bone end
    bone = character:FindFirstChild("Torso")
    if bone then return bone end
    bone = character:FindFirstChild("HumanoidRootPart")
    return bone
end

local function isVisible(origin, target)
    if not Config.WallCheck then return true end
    local params = RaycastParams.new()
    params.FilterType = Enum.RaycastFilterType.Exclude
    params.FilterDescendantsInstances = {lp.Character, cam}
    local dir = (target - origin)
    local result = Workspace:Raycast(origin, dir, params)
    if not result then return true end
    return false
end

----------------------------------------------------------------
-- R6 skeleton connections
----------------------------------------------------------------
local SKELETON_BONES = {
    {"Head", "Torso"},
    {"Torso", "Left Arm"},
    {"Torso", "Right Arm"},
    {"Torso", "Left Leg"},
    {"Torso", "Right Leg"},
}
local NUM_BONES = #SKELETON_BONES

----------------------------------------------------------------
-- drawing factory
----------------------------------------------------------------
local function makeEspSet()
    local box = Drawing.new("Square")
    box.Thickness = 1
    box.Filled = false
    box.Visible = false

    local name = Drawing.new("Text")
    name.Size = 13
    name.Center = true
    name.Outline = true
    name.Visible = false

    local healthBar = Drawing.new("Line")
    healthBar.Thickness = 2
    healthBar.Visible = false

    local healthBarBg = Drawing.new("Line")
    healthBarBg.Thickness = 2
    healthBarBg.Color = Color3.fromRGB(40, 40, 40)
    healthBarBg.Visible = false

    local tracer = Drawing.new("Line")
    tracer.Thickness = 1
    tracer.Visible = false

    local distText = Drawing.new("Text")
    distText.Size = 11
    distText.Center = true
    distText.Outline = true
    distText.Visible = false

    -- skeleton lines
    local skeleton = {}
    for i = 1, NUM_BONES do
        local line = Drawing.new("Line")
        line.Thickness = 1
        line.Visible = false
        skeleton[i] = line
    end

    return {
        box = box,
        name = name,
        healthBar = healthBar,
        healthBarBg = healthBarBg,
        tracer = tracer,
        distText = distText,
        skeleton = skeleton,
    }
end

local function hideEspSet(esp)
    for k, d in pairs(esp) do
        if k == "skeleton" then
            for _, line in ipairs(d) do
                line.Visible = false
            end
        else
            d.Visible = false
        end
    end
end

----------------------------------------------------------------
-- player ESP storage
----------------------------------------------------------------
local playerEsp = {}

local function ensurePlayerEsp(player)
    if not playerEsp[player] then
        local esp = makeEspSet()
        playerEsp[player] = esp
        drawings["player_" .. player.UserId] = esp
    end
    return playerEsp[player]
end

local function cleanPlayerEsp(player)
    local esp = playerEsp[player]
    if esp then
        hideEspSet(esp)
        for k, d in pairs(esp) do
            if k == "skeleton" then
                for _, line in ipairs(d) do
                    pcall(function() line:Remove() end)
                end
            else
                pcall(function() d:Remove() end)
            end
        end
        playerEsp[player] = nil
        drawings["player_" .. player.UserId] = nil
    end
end

----------------------------------------------------------------
-- aimbot FOV circles
----------------------------------------------------------------
local fovCircle = Drawing.new("Circle")
fovCircle.Thickness = 1
fovCircle.Color = Color3.fromRGB(255, 255, 255)
fovCircle.Transparency = 0.4
fovCircle.Filled = false
fovCircle.NumSides = 60
fovCircle.Visible = false

local silentFovCircle = Drawing.new("Circle")
silentFovCircle.Thickness = 1
silentFovCircle.Color = Color3.fromRGB(255, 180, 50)
silentFovCircle.Transparency = 0.3
silentFovCircle.Filled = false
silentFovCircle.NumSides = 60
silentFovCircle.Visible = false

----------------------------------------------------------------
-- aimbot state
----------------------------------------------------------------
local aimTarget = nil
local aiming = false
local lastBonePos = {}

-- silent aim target (closest to crosshair)
getgenv().__DAHOOD_SILENT_TARGET = nil

----------------------------------------------------------------
-- get closest player to crosshair for silent aim
----------------------------------------------------------------
local function getSilentAimTarget()
    if not Config.SilentAimEnabled then return nil end

    local center = screenCenter()
    local bestPlayer = nil
    local bestDist = Config.SilentAimFOV
    local myChar = lp.Character
    local myPos = myChar and myChar:FindFirstChild("HumanoidRootPart")
    myPos = myPos and myPos.Position
    if not myPos then return nil end

    for _, player in ipairs(Players:GetPlayers()) do
        if player == lp then continue end
        local character = player.Character
        if not isAlive(character) then continue end
        if isKnocked(character) then continue end

        local bone = getTargetBone(character, Config.SilentAimBone)
        if not bone then continue end

        local sp, onScreen = worldToScreen(bone.Position)
        if not onScreen then continue end

        local screenDist = (sp - center).Magnitude
        if screenDist > Config.SilentAimFOV then continue end

        if Config.WallCheck and not isVisible(cam.CFrame.Position, bone.Position) then
            continue
        end

        if screenDist < bestDist then
            bestDist = screenDist
            bestPlayer = player
        end
    end

    return bestPlayer
end

----------------------------------------------------------------
-- silent aim hook
-- hooks the remote fire to redirect hit position to target
----------------------------------------------------------------
local function setupSilentAim()
    -- try hookmetamethod first (most executors), then hookfunction
    if not hookmetamethod and not hookfunction then
        warn("[Da Hood] Silent aim unavailable — executor doesn't support hookmetamethod or hookfunction")
        return
    end

    if hookmetamethod then
        local oldNamecall
        oldNamecall = hookmetamethod(game, "__namecall", function(self, ...)
            local method = getnamecallmethod()

            if Config.SilentAimEnabled and method == "FireServer" then
                local args = {...}
                local remoteName = self.Name

                -- Da Hood weapon remotes typically pass a hit position or CFrame
                -- Common remote names: "ShootEvent", weapon fire events
                -- We redirect the mouse hit position to the target's bone
                local silentTarget = getgenv().__DAHOOD_SILENT_TARGET
                if silentTarget and silentTarget.Character then
                    local bone = getTargetBone(silentTarget.Character, Config.SilentAimBone)
                    if bone then
                        -- look for Vector3 or CFrame args that could be the aim position
                        for i, arg in ipairs(args) do
                            if typeof(arg) == "Vector3" then
                                args[i] = bone.Position
                            elseif typeof(arg) == "CFrame" then
                                args[i] = CFrame.new(bone.Position)
                            end
                        end
                        return oldNamecall(self, unpack(args))
                    end
                end
            end

            return oldNamecall(self, ...)
        end)
        getgenv().__DAHOOD_ORIG_NAMECALL = oldNamecall
    end
end

-- try to set up silent aim (won't error if executor doesn't support it)
pcall(setupSilentAim)

----------------------------------------------------------------
-- render loop
----------------------------------------------------------------
local function renderStep()
    if not running then return end

    local myChar = lp.Character
    local myRoot = myChar and myChar:FindFirstChild("HumanoidRootPart")
    local myPos = myRoot and myRoot.Position
    local center = screenCenter()

    -- FOV circles
    fovCircle.Position = center
    fovCircle.Radius = Config.AimlockFOV
    fovCircle.Visible = Config.ShowFOV and Config.AimlockEnabled

    silentFovCircle.Position = center
    silentFovCircle.Radius = Config.SilentAimFOV
    silentFovCircle.Visible = Config.ShowFOV and Config.SilentAimEnabled

    -- update silent aim target
    getgenv().__DAHOOD_SILENT_TARGET = getSilentAimTarget()

    ----------------------------------------------------------------
    -- player ESP
    ----------------------------------------------------------------
    for _, player in ipairs(Players:GetPlayers()) do
        if player == lp then continue end

        local esp = ensurePlayerEsp(player)
        local character = player.Character

        if not Config.EspEnabled or not character or not myPos then
            hideEspSet(esp)
            continue
        end

        local hum = character:FindFirstChildOfClass("Humanoid")
        if not hum then
            hideEspSet(esp)
            continue
        end

        local root = character:FindFirstChild("HumanoidRootPart")
        local head = character:FindFirstChild("Head")
        if not root then
            hideEspSet(esp)
            continue
        end

        local dist = (root.Position - myPos).Magnitude
        if dist > Config.MaxEspDist then
            hideEspSet(esp)
            continue
        end

        local knocked = isKnocked(character)
        local dead = hum.Health <= 0

        if dead then
            hideEspSet(esp)
            continue
        end

        local rootScreen, rootOnScreen, rootZ = worldToScreen(root.Position)

        if not rootOnScreen and rootZ <= 0 then
            hideEspSet(esp)
            continue
        end

        local color = knocked and Config.ColorKO or Config.ColorEnemy
        local hp = hum.Health
        local maxHp = hum.MaxHealth

        -- box sizing from head to feet
        local headPos = head and head.Position + Vector3.new(0, 1, 0) or root.Position + Vector3.new(0, 2, 0)
        local feetPos = root.Position - Vector3.new(0, 3, 0)
        local headScreen = worldToScreen(headPos)
        local feetScreen = worldToScreen(feetPos)

        local boxH = math.abs(feetScreen.Y - headScreen.Y)
        local boxW = boxH * 0.55

        -- box
        if Config.EspBoxes and rootOnScreen then
            esp.box.Size = Vector2.new(boxW, boxH)
            esp.box.Position = Vector2.new(rootScreen.X - boxW / 2, headScreen.Y)
            esp.box.Color = color
            esp.box.Visible = true
        else
            esp.box.Visible = false
        end

        -- name
        local koTag = knocked and " [KO]" or ""
        if Config.EspNames then
            esp.name.Text = player.DisplayName .. koTag
            esp.name.Position = Vector2.new(rootScreen.X, headScreen.Y - 16)
            esp.name.Color = color
            esp.name.Visible = rootOnScreen
        else
            esp.name.Visible = false
        end

        -- health bar
        if Config.EspHealth and rootOnScreen then
            local barX = rootScreen.X - boxW / 2 - 4
            local barTop = headScreen.Y
            local barBot = headScreen.Y + boxH
            local hpFrac = math.clamp(hp / maxHp, 0, 1)
            local barFilled = barBot - (boxH * hpFrac)

            esp.healthBarBg.From = Vector2.new(barX, barTop)
            esp.healthBarBg.To = Vector2.new(barX, barBot)
            esp.healthBarBg.Visible = true

            local hpColor = Color3.fromRGB(255 * (1 - hpFrac), 255 * hpFrac, 0)
            esp.healthBar.From = Vector2.new(barX, barFilled)
            esp.healthBar.To = Vector2.new(barX, barBot)
            esp.healthBar.Color = hpColor
            esp.healthBar.Visible = true
        else
            esp.healthBar.Visible = false
            esp.healthBarBg.Visible = false
        end

        -- tracer
        if Config.EspTracers then
            esp.tracer.From = Vector2.new(center.X, cam.ViewportSize.Y)
            esp.tracer.To = rootScreen
            esp.tracer.Color = color
            esp.tracer.Visible = rootOnScreen
        else
            esp.tracer.Visible = false
        end

        -- distance
        if Config.EspDistance and rootOnScreen then
            esp.distText.Text = math.floor(dist) .. "m"
            esp.distText.Position = Vector2.new(rootScreen.X, headScreen.Y + boxH + 2)
            esp.distText.Color = color
            esp.distText.Visible = true
        else
            esp.distText.Visible = false
        end

        -- skeleton
        if Config.EspSkeleton and rootOnScreen then
            for i, bonePair in ipairs(SKELETON_BONES) do
                local partA = character:FindFirstChild(bonePair[1])
                local partB = character:FindFirstChild(bonePair[2])
                local line = esp.skeleton[i]
                if partA and partB then
                    local spA, onA = worldToScreen(partA.Position)
                    local spB, onB = worldToScreen(partB.Position)
                    if onA and onB then
                        line.From = spA
                        line.To = spB
                        line.Color = color
                        line.Visible = true
                    else
                        line.Visible = false
                    end
                else
                    line.Visible = false
                end
            end
        else
            for i = 1, NUM_BONES do
                esp.skeleton[i].Visible = false
            end
        end
    end

    ----------------------------------------------------------------
    -- aimlock
    ----------------------------------------------------------------
    if Config.AimlockEnabled and aiming and myPos then
        local bestPlayer = nil
        local bestDist = Config.AimlockFOV

        for _, player in ipairs(Players:GetPlayers()) do
            if player == lp then continue end
            local character = player.Character
            if not isAlive(character) then continue end
            if isKnocked(character) then continue end -- don't lock onto KO'd players

            local bone = getTargetBone(character, Config.AimlockBone)
            if not bone then continue end

            local sp, onScreen = worldToScreen(bone.Position)
            if not onScreen then continue end

            local screenDist = (sp - center).Magnitude
            if screenDist > Config.AimlockFOV then continue end

            if Config.WallCheck and not isVisible(cam.CFrame.Position, bone.Position) then
                continue
            end

            if screenDist < bestDist then
                bestDist = screenDist
                bestPlayer = player
            end
        end

        aimTarget = bestPlayer

        if aimTarget and aimTarget.Character then
            local bone = getTargetBone(aimTarget.Character, Config.AimlockBone)
            if bone then
                local bonePos = bone.Position

                -- velocity prediction
                local aimPos = bonePos
                if Config.Prediction then
                    local lastPos = lastBonePos[aimTarget]
                    if lastPos then
                        local velocity = bonePos - lastPos
                        aimPos = bonePos + velocity * 2
                    end
                    lastBonePos[aimTarget] = bonePos
                end

                local sp, onScreen = worldToScreen(aimPos)
                if onScreen then
                    local dx = sp.X - center.X
                    local dy = sp.Y - center.Y

                    local mx = (dx >= 0) and math.ceil(dx) or math.floor(dx)
                    local my = (dy >= 0) and math.ceil(dy) or math.floor(dy)
                    if mx ~= 0 or my ~= 0 then
                        mousemoverel(mx, my)
                    end
                end
            end
        else
            if aimTarget then lastBonePos[aimTarget] = nil end
        end
    end
end

getgenv().__DAHOOD_RENDER = true
RunService:BindToRenderStep("DaHoodESP", Enum.RenderPriority.Camera.Value + 1, renderStep)

----------------------------------------------------------------
-- input
----------------------------------------------------------------
local waitingForKeybind = false

local function checkAimlockInput(input)
    local key = Config.AimlockKey
    if typeof(key) == "EnumItem" then
        if key.EnumType == Enum.KeyCode then
            return input.KeyCode == key
        elseif key.EnumType == Enum.UserInputType then
            return input.UserInputType == key
        end
    end
    return false
end

connect(UserInputService.InputBegan, function(input, gpe)
    -- keybind capture mode
    if waitingForKeybind then
        if input.UserInputType == Enum.UserInputType.Keyboard then
            Config.AimlockKey = input.KeyCode
            waitingForKeybind = false
            if getgenv().__DAHOOD_KEYBIND_LABEL then
                getgenv().__DAHOOD_KEYBIND_LABEL.Text = "Aimlock Key: " .. input.KeyCode.Name
            end
            if getgenv().__DAHOOD_KEYBIND_BTN then
                getgenv().__DAHOOD_KEYBIND_BTN.Text = input.KeyCode.Name
            end
        elseif input.UserInputType == Enum.UserInputType.MouseButton1
            or input.UserInputType == Enum.UserInputType.MouseButton2 then
            Config.AimlockKey = input.UserInputType
            waitingForKeybind = false
            local name = input.UserInputType == Enum.UserInputType.MouseButton1 and "LMB" or "RMB"
            if getgenv().__DAHOOD_KEYBIND_LABEL then
                getgenv().__DAHOOD_KEYBIND_LABEL.Text = "Aimlock Key: " .. name
            end
            if getgenv().__DAHOOD_KEYBIND_BTN then
                getgenv().__DAHOOD_KEYBIND_BTN.Text = name
            end
        end
        return
    end

    -- aimlock: ignore gpe so it works with weapon system
    if checkAimlockInput(input) then
        aiming = true
    end
    if input.KeyCode == Enum.KeyCode.F1 then
        if getgenv().__DAHOOD_GUI then
            getgenv().__DAHOOD_GUI.Enabled = not getgenv().__DAHOOD_GUI.Enabled
        end
    end
end)

connect(UserInputService.InputEnded, function(input)
    if checkAimlockInput(input) then
        aiming = false
        aimTarget = nil
    end
end)

connect(Players.PlayerRemoving, function(player)
    cleanPlayerEsp(player)
    lastBonePos[player] = nil
end)

----------------------------------------------------------------
-- GUI
----------------------------------------------------------------
local gui = Instance.new("ScreenGui")
gui.Name = "DaHoodCheat"
gui.ResetOnSpawn = false
gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
pcall(function() gui.Parent = game:GetService("CoreGui") end)
if not gui.Parent then gui.Parent = lp.PlayerGui end
getgenv().__DAHOOD_GUI = gui

local mainFrame = Instance.new("Frame")
mainFrame.Name = "Main"
mainFrame.Size = UDim2.new(0, 260, 0, 480)
mainFrame.Position = UDim2.new(0, 20, 0.5, -240)
mainFrame.BackgroundColor3 = Color3.fromRGB(18, 18, 22)
mainFrame.BorderSizePixel = 0
mainFrame.Parent = gui
Instance.new("UICorner", mainFrame).CornerRadius = UDim.new(0, 8)

-- title bar
local titleBar = Instance.new("Frame")
titleBar.Name = "TitleBar"
titleBar.Size = UDim2.new(1, 0, 0, 36)
titleBar.BackgroundColor3 = Color3.fromRGB(200, 50, 50)
titleBar.BorderSizePixel = 0
titleBar.Parent = mainFrame
Instance.new("UICorner", titleBar).CornerRadius = UDim.new(0, 8)
local titleFix = Instance.new("Frame")
titleFix.Size = UDim2.new(1, 0, 0, 10)
titleFix.Position = UDim2.new(0, 0, 1, -10)
titleFix.BackgroundColor3 = Color3.fromRGB(200, 50, 50)
titleFix.BorderSizePixel = 0
titleFix.Parent = titleBar

local titleText = Instance.new("TextLabel")
titleText.Size = UDim2.new(1, -10, 1, 0)
titleText.Position = UDim2.new(0, 10, 0, 0)
titleText.BackgroundTransparency = 1
titleText.Text = "DA HOOD  |  F1 Toggle"
titleText.TextColor3 = Color3.new(1, 1, 1)
titleText.TextSize = 14
titleText.Font = Enum.Font.GothamBold
titleText.TextXAlignment = Enum.TextXAlignment.Left
titleText.Parent = titleBar

-- drag
local dragging, dragStart, startPos = false, nil, nil
connect(titleBar.InputBegan, function(input)
    if input.UserInputType == Enum.UserInputType.MouseButton1 then
        dragging = true
        dragStart = input.Position
        startPos = mainFrame.Position
    end
end)
connect(UserInputService.InputChanged, function(input)
    if dragging and input.UserInputType == Enum.UserInputType.MouseMovement then
        local delta = input.Position - dragStart
        mainFrame.Position = UDim2.new(
            startPos.X.Scale, startPos.X.Offset + delta.X,
            startPos.Y.Scale, startPos.Y.Offset + delta.Y
        )
    end
end)
connect(UserInputService.InputEnded, function(input)
    if input.UserInputType == Enum.UserInputType.MouseButton1 then
        dragging = false
    end
end)

-- scroll frame
local scrollFrame = Instance.new("ScrollingFrame")
scrollFrame.Name = "Controls"
scrollFrame.Size = UDim2.new(1, -10, 1, -42)
scrollFrame.Position = UDim2.new(0, 5, 0, 38)
scrollFrame.BackgroundTransparency = 1
scrollFrame.ScrollBarThickness = 3
scrollFrame.ScrollBarImageColor3 = Color3.fromRGB(200, 50, 50)
scrollFrame.CanvasSize = UDim2.new(0, 0, 0, 0)
scrollFrame.AutomaticCanvasSize = Enum.AutomaticSize.Y
scrollFrame.Parent = mainFrame

local listLayout = Instance.new("UIListLayout")
listLayout.SortOrder = Enum.SortOrder.LayoutOrder
listLayout.Padding = UDim.new(0, 4)
listLayout.Parent = scrollFrame

local layoutOrder = 0

local function addSection(text)
    layoutOrder = layoutOrder + 1
    local lbl = Instance.new("TextLabel")
    lbl.Size = UDim2.new(1, 0, 0, 24)
    lbl.BackgroundTransparency = 1
    lbl.Text = "— " .. text .. " —"
    lbl.TextColor3 = Color3.fromRGB(200, 50, 50)
    lbl.TextSize = 12
    lbl.Font = Enum.Font.GothamBold
    lbl.LayoutOrder = layoutOrder
    lbl.Parent = scrollFrame
end

local function addToggle(text, default, callback)
    layoutOrder = layoutOrder + 1
    local frame = Instance.new("Frame")
    frame.Size = UDim2.new(1, 0, 0, 28)
    frame.BackgroundColor3 = Color3.fromRGB(28, 28, 34)
    frame.BorderSizePixel = 0
    frame.LayoutOrder = layoutOrder
    frame.Parent = scrollFrame
    Instance.new("UICorner", frame).CornerRadius = UDim.new(0, 6)

    local label = Instance.new("TextLabel")
    label.Size = UDim2.new(1, -50, 1, 0)
    label.Position = UDim2.new(0, 8, 0, 0)
    label.BackgroundTransparency = 1
    label.Text = text
    label.TextColor3 = Color3.fromRGB(200, 200, 200)
    label.TextSize = 12
    label.Font = Enum.Font.Gotham
    label.TextXAlignment = Enum.TextXAlignment.Left
    label.Parent = frame

    local toggleBg = Instance.new("Frame")
    toggleBg.Size = UDim2.new(0, 36, 0, 18)
    toggleBg.Position = UDim2.new(1, -44, 0.5, -9)
    toggleBg.BorderSizePixel = 0
    toggleBg.Parent = frame
    Instance.new("UICorner", toggleBg).CornerRadius = UDim.new(1, 0)

    local toggleDot = Instance.new("Frame")
    toggleDot.Size = UDim2.new(0, 14, 0, 14)
    toggleDot.BorderSizePixel = 0
    toggleDot.BackgroundColor3 = Color3.new(1, 1, 1)
    toggleDot.Parent = toggleBg
    Instance.new("UICorner", toggleDot).CornerRadius = UDim.new(1, 0)

    local state = default
    local function update()
        if state then
            toggleBg.BackgroundColor3 = Color3.fromRGB(200, 50, 50)
            toggleDot.Position = UDim2.new(1, -16, 0.5, -7)
        else
            toggleBg.BackgroundColor3 = Color3.fromRGB(60, 60, 70)
            toggleDot.Position = UDim2.new(0, 2, 0.5, -7)
        end
    end
    update()

    local btn = Instance.new("TextButton")
    btn.Size = UDim2.new(1, 0, 1, 0)
    btn.BackgroundTransparency = 1
    btn.Text = ""
    btn.Parent = frame
    connect(btn.MouseButton1Click, function()
        state = not state
        update()
        callback(state)
    end)

    return frame
end

local function addSlider(text, min, max, default, callback)
    layoutOrder = layoutOrder + 1
    local frame = Instance.new("Frame")
    frame.Size = UDim2.new(1, 0, 0, 40)
    frame.BackgroundColor3 = Color3.fromRGB(28, 28, 34)
    frame.BorderSizePixel = 0
    frame.LayoutOrder = layoutOrder
    frame.Parent = scrollFrame
    Instance.new("UICorner", frame).CornerRadius = UDim.new(0, 6)

    local valLabel = Instance.new("TextLabel")
    valLabel.Size = UDim2.new(1, -10, 0, 16)
    valLabel.Position = UDim2.new(0, 8, 0, 2)
    valLabel.BackgroundTransparency = 1
    valLabel.TextColor3 = Color3.fromRGB(200, 200, 200)
    valLabel.TextSize = 11
    valLabel.Font = Enum.Font.Gotham
    valLabel.TextXAlignment = Enum.TextXAlignment.Left
    valLabel.Parent = frame

    local sliderBg = Instance.new("Frame")
    sliderBg.Size = UDim2.new(1, -16, 0, 6)
    sliderBg.Position = UDim2.new(0, 8, 0, 26)
    sliderBg.BackgroundColor3 = Color3.fromRGB(50, 50, 60)
    sliderBg.BorderSizePixel = 0
    sliderBg.Parent = frame
    Instance.new("UICorner", sliderBg).CornerRadius = UDim.new(1, 0)

    local sliderFill = Instance.new("Frame")
    sliderFill.BackgroundColor3 = Color3.fromRGB(200, 50, 50)
    sliderFill.BorderSizePixel = 0
    sliderFill.Parent = sliderBg
    Instance.new("UICorner", sliderFill).CornerRadius = UDim.new(1, 0)

    local function setValue(val)
        val = math.clamp(val, min, max)
        local frac = (val - min) / (max - min)
        sliderFill.Size = UDim2.new(frac, 0, 1, 0)
        valLabel.Text = text .. ": " .. string.format("%.2f", val)
        callback(val)
    end
    setValue(default)

    local slideDragging = false
    local sliderBtn = Instance.new("TextButton")
    sliderBtn.Size = UDim2.new(1, 0, 1, 0)
    sliderBtn.BackgroundTransparency = 1
    sliderBtn.Text = ""
    sliderBtn.Parent = sliderBg

    connect(sliderBtn.InputBegan, function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 then
            slideDragging = true
        end
    end)
    connect(UserInputService.InputEnded, function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 then
            slideDragging = false
        end
    end)
    connect(UserInputService.InputChanged, function(input)
        if slideDragging and input.UserInputType == Enum.UserInputType.MouseMovement then
            local absPos = sliderBg.AbsolutePosition.X
            local absSize = sliderBg.AbsoluteSize.X
            local mouseX = input.Position.X
            local frac = math.clamp((mouseX - absPos) / absSize, 0, 1)
            local val = min + (max - min) * frac
            setValue(val)
        end
    end)

    return frame
end

----------------------------------------------------------------
-- build GUI
----------------------------------------------------------------
addSection("ESP")
addToggle("ESP Enabled", Config.EspEnabled, function(v) Config.EspEnabled = v end)
addToggle("Boxes", Config.EspBoxes, function(v) Config.EspBoxes = v end)
addToggle("Names", Config.EspNames, function(v) Config.EspNames = v end)
addToggle("Health Bars", Config.EspHealth, function(v) Config.EspHealth = v end)
addToggle("Tracers", Config.EspTracers, function(v) Config.EspTracers = v end)
addToggle("Distance", Config.EspDistance, function(v) Config.EspDistance = v end)
addToggle("Skeleton", Config.EspSkeleton, function(v) Config.EspSkeleton = v end)
addSlider("Max ESP Distance", 100, 2000, Config.MaxEspDist, function(v) Config.MaxEspDist = v end)

addSection("AIMLOCK")
addToggle("Aimlock", Config.AimlockEnabled, function(v) Config.AimlockEnabled = v end)

-- keybind changer
do
    layoutOrder = layoutOrder + 1
    local frame = Instance.new("Frame")
    frame.Size = UDim2.new(1, 0, 0, 28)
    frame.BackgroundColor3 = Color3.fromRGB(28, 28, 34)
    frame.BorderSizePixel = 0
    frame.LayoutOrder = layoutOrder
    frame.Parent = scrollFrame
    Instance.new("UICorner", frame).CornerRadius = UDim.new(0, 6)

    local label = Instance.new("TextLabel")
    label.Size = UDim2.new(1, -70, 1, 0)
    label.Position = UDim2.new(0, 8, 0, 0)
    label.BackgroundTransparency = 1
    label.Text = "Aimlock Key: Q"
    label.TextColor3 = Color3.fromRGB(200, 200, 200)
    label.TextSize = 12
    label.Font = Enum.Font.Gotham
    label.TextXAlignment = Enum.TextXAlignment.Left
    label.Parent = frame
    getgenv().__DAHOOD_KEYBIND_LABEL = label

    local btn = Instance.new("TextButton")
    btn.Size = UDim2.new(0, 54, 0, 20)
    btn.Position = UDim2.new(1, -62, 0.5, -10)
    btn.BackgroundColor3 = Color3.fromRGB(200, 50, 50)
    btn.BorderSizePixel = 0
    btn.Text = "Q"
    btn.TextColor3 = Color3.new(1, 1, 1)
    btn.TextSize = 11
    btn.Font = Enum.Font.GothamBold
    btn.Parent = frame
    Instance.new("UICorner", btn).CornerRadius = UDim.new(0, 4)
    getgenv().__DAHOOD_KEYBIND_BTN = btn

    connect(btn.MouseButton1Click, function()
        waitingForKeybind = true
        btn.Text = "..."
        label.Text = "Press any key..."
    end)
end
addToggle("Show FOV Circle", Config.ShowFOV, function(v) Config.ShowFOV = v end)
addToggle("Wall Check", Config.WallCheck, function(v) Config.WallCheck = v end)
addToggle("Prediction", Config.Prediction, function(v) Config.Prediction = v end)
addSlider("FOV Radius", 50, 600, Config.AimlockFOV, function(v) Config.AimlockFOV = v end)

addSection("SILENT AIM")
addToggle("Silent Aim", Config.SilentAimEnabled, function(v) Config.SilentAimEnabled = v end)
addSlider("Silent FOV", 50, 800, Config.SilentAimFOV, function(v) Config.SilentAimFOV = v end)

addSection("INFO")
local infoLabel = Instance.new("TextLabel")
infoLabel.Size = UDim2.new(1, 0, 0, 60)
infoLabel.BackgroundTransparency = 1
infoLabel.Text = "Red = Alive  |  Gray = KO'd\nAimlock: Q to lock (rebindable)\nSilent Aim: hooks weapon fire\n(needs hookmetamethod support)"
infoLabel.TextColor3 = Color3.fromRGB(140, 140, 140)
infoLabel.TextSize = 10
infoLabel.Font = Enum.Font.Gotham
infoLabel.TextWrapped = true
infoLabel.LayoutOrder = 999
infoLabel.Parent = scrollFrame

-- check if silent aim hooked successfully
if getgenv().__DAHOOD_ORIG_NAMECALL then
    print("[Da Hood] Loaded~ ESP + Aimlock + Silent Aim all active! F1 to toggle GUI :3")
else
    print("[Da Hood] Loaded~ ESP + Aimlock active! Silent Aim unavailable (no hookmetamethod). F1 to toggle GUI :3")
end
