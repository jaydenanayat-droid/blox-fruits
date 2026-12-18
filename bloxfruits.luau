--// Blox Fruits — Auto Farm, Auto Quest, Fruit Sniper, Auto Stats, Teleports, ESP
--// Load via: loadstring(game:HttpGet("YOUR_RAW_URL"))()
--// GUI: ScreenGui parented to CoreGui, draggable, F1 toggle
--// All game-dependent data lives in GameData — verify on your build

---------------------------------------------------------------------------
-- CLEANUP PREVIOUS INSTANCE
---------------------------------------------------------------------------
if getgenv and getgenv().bloxfruits_cleanup then
    pcall(getgenv().bloxfruits_cleanup)
end

---------------------------------------------------------------------------
-- SERVICES
---------------------------------------------------------------------------
local Players           = game:GetService("Players")
local RunService        = game:GetService("RunService")
local UserInputService  = game:GetService("UserInputService")
local Workspace         = game:GetService("Workspace")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local VirtualInputManager = game:GetService("VirtualInputManager")
local TweenService      = game:GetService("TweenService")

local LocalPlayer = Players.LocalPlayer
local connections = {}
local espObjects  = {}
local running     = true

---------------------------------------------------------------------------
-- CONFIG
---------------------------------------------------------------------------
local Config = {
    ToggleKey = Enum.KeyCode.F1,

    -- Auto Farm
    AutoFarmEnabled  = false,
    FarmMode         = "Nearest",  -- "Nearest" | "Quest Mobs" | "Selected"
    FarmSpeed        = 60,         -- studs/sec teleport speed (0 = instant)
    AttackRange      = 15,         -- studs to start attacking
    BringMobs        = false,      -- teleport mobs to you instead

    -- Auto Quest
    AutoQuestEnabled = false,

    -- Fruit Sniper
    FruitSniperEnabled = false,
    FruitSniperRange   = math.huge, -- max distance to snipe fruits

    -- Auto Stats
    AutoStatsEnabled = false,
    StatPriority     = {"Melee", "Defense", "Sword", "Gun", "Blox Fruit"},
    -- Put your preferred stat first; points go into it until max

    -- Teleports
    -- (handled via GUI buttons, no toggle)

    -- ESP
    EspEnabled       = true,
    EspPlayers       = true,
    EspFruits        = true,
    EspChests        = false,
    EspNpcs          = false,
    EspMaxDistance    = 5000,
    EspTeamCheck     = false,
}

---------------------------------------------------------------------------
-- GAME DATA — VERIFY ALL OF THESE ON YOUR BUILD
-- Recipe for each: noted in comments
-- These are the paths/names to find in Roblox Explorer
---------------------------------------------------------------------------
local GameData = {
    ------------------------------------
    -- REMOTE PATHS
    -- How to find: open ReplicatedStorage in Explorer, look for Remotes folder
    -- Use remote spy to confirm which fires for each action
    ------------------------------------
    Remotes = {
        -- Remote for accepting/starting a quest
        -- Recipe: use remote spy, talk to quest NPC, see which remote fires
        AcceptQuest   = nil, -- e.g. ReplicatedStorage.Remotes.CommF_:InvokeServer("StartQuest", ...)
        -- Remote for claiming quest reward
        ClaimQuest    = nil,
        -- Remote for allocating stat points
        -- Recipe: open stats menu, add a point, watch remote spy
        AddPoint      = nil, -- e.g. ReplicatedStorage.Remotes.CommF_:InvokeServer("AddPoint", "Melee")
    },

    -- The main remote function name (many Blox Fruits actions go through one RemoteFunction)
    -- Recipe: remote spy any action, often named "CommF_" or similar
    MainRemote = nil, -- e.g. ReplicatedStorage:FindFirstChild("Remotes") and .CommF_

    ------------------------------------
    -- MOB / NPC DATA
    -- How to find: Workspace.Enemies or similar folder in Explorer
    -- Each entry: { Name, Position (approx), Level range }
    -- Recipe: walk to island, check Workspace children for NPC models
    ------------------------------------
    MobFolder = nil, -- e.g. Workspace:FindFirstChild("Enemies") or Workspace:FindFirstChild("NPCs")

    -- Quest NPC folder/path
    -- Recipe: look for NPCs with "Quest" or dialog prompts in Explorer
    QuestNPCFolder = nil,

    ------------------------------------
    -- FRUIT SPAWN
    -- Recipe: fruits spawn under a folder in Workspace, often random positions on islands
    -- Check Workspace children when a fruit spawns, or search for "Fruit" in Explorer
    ------------------------------------
    FruitFolder = nil, -- e.g. Workspace:FindFirstChild("Fruits") or similar

    ------------------------------------
    -- CHEST FOLDER
    -- Recipe: chests are usually in Workspace under a "Chests" or similar folder
    ------------------------------------
    ChestFolder = nil,

    ------------------------------------
    -- ISLANDS / TELEPORT LOCATIONS
    -- Recipe: teleport to each island, record HumanoidRootPart position
    -- These are approximate and may shift between updates
    ------------------------------------
    Islands = {
        -- First Sea
        { Name = "Starter Island",    Sea = 1, Position = nil }, -- CFrame or Vector3
        { Name = "Jungle",            Sea = 1, Position = nil },
        { Name = "Pirate Village",    Sea = 1, Position = nil },
        { Name = "Desert",            Sea = 1, Position = nil },
        { Name = "Frozen Village",    Sea = 1, Position = nil },
        { Name = "Marine Fortress",   Sea = 1, Position = nil },
        { Name = "Skylands",          Sea = 1, Position = nil },
        { Name = "Prison",            Sea = 1, Position = nil },
        { Name = "Colosseum",         Sea = 1, Position = nil },
        { Name = "Magma Village",     Sea = 1, Position = nil },
        { Name = "Underwater City",   Sea = 1, Position = nil },
        { Name = "Fountain City",     Sea = 1, Position = nil },
        -- Second Sea
        { Name = "Kingdom of Rose",   Sea = 2, Position = nil },
        { Name = "Green Zone",        Sea = 2, Position = nil },
        { Name = "Graveyard",         Sea = 2, Position = nil },
        { Name = "Snow Mountain",     Sea = 2, Position = nil },
        { Name = "Hot and Cold",      Sea = 2, Position = nil },
        { Name = "Cursed Ship",       Sea = 2, Position = nil },
        { Name = "Ice Castle",        Sea = 2, Position = nil },
        { Name = "Forgotten Island",  Sea = 2, Position = nil },
        -- Third Sea
        { Name = "Port Town",         Sea = 3, Position = nil },
        { Name = "Hydra Island",      Sea = 3, Position = nil },
        { Name = "Great Tree",        Sea = 3, Position = nil },
        { Name = "Floating Turtle",   Sea = 3, Position = nil },
        { Name = "Castle on the Sea", Sea = 3, Position = nil },
        { Name = "Haunted Castle",    Sea = 3, Position = nil },
        { Name = "Sea of Treats",     Sea = 3, Position = nil },
    },

    ------------------------------------
    -- STAT NAMES
    -- Recipe: open stats GUI, remote spy an AddPoint call, see exact string
    ------------------------------------
    StatNames = {
        Melee      = "Melee",      -- verify exact string
        Defense    = "Defense",
        Sword      = "Sword",
        Gun        = "Gun",
        BloxFruit  = "Blox Fruit",
    },
}

---------------------------------------------------------------------------
-- UTILITY
---------------------------------------------------------------------------
local function getCharacter()
    return LocalPlayer.Character or LocalPlayer.CharacterAdded:Wait()
end

local function getHRP()
    local char = getCharacter()
    return char and char:FindFirstChild("HumanoidRootPart")
end

local function getHumanoid()
    local char = getCharacter()
    return char and char:FindFirstChildOfClass("Humanoid")
end

local function distanceTo(pos)
    local hrp = getHRP()
    if not hrp then return math.huge end
    return (hrp.Position - pos).Magnitude
end

local function teleportTo(cf)
    local hrp = getHRP()
    if not hrp then return end
    if typeof(cf) == "Vector3" then
        cf = CFrame.new(cf)
    end
    hrp.CFrame = cf
end

local function screenCenter()
    local cam = Workspace.CurrentCamera
    if not cam then return Vector2.new(0, 0) end
    return Vector2.new(cam.ViewportSize.X / 2, cam.ViewportSize.Y / 2)
end

---------------------------------------------------------------------------
-- FRUIT SNIPER
---------------------------------------------------------------------------
local function scanForFruits()
    if not Config.FruitSniperEnabled then return end
    if not GameData.FruitFolder then
        warn("[BloxFruits] FruitFolder not set — can't snipe fruits. Check GameData.")
        return
    end

    local folder = nil
    if typeof(GameData.FruitFolder) == "string" then
        folder = Workspace:FindFirstChild(GameData.FruitFolder)
    else
        folder = GameData.FruitFolder
    end
    if not folder then return end

    for _, obj in folder:GetChildren() do
        -- Fruits are usually Tool or Model with a Handle
        local handle = obj:FindFirstChild("Handle") or obj:FindFirstChildWhichIsA("BasePart")
        if handle then
            local dist = distanceTo(handle.Position)
            if dist <= Config.FruitSniperRange then
                -- Teleport to fruit and touch it
                teleportTo(handle.CFrame)
                task.wait(0.3)
                -- Try to interact
                if obj:IsA("Tool") then
                    pcall(function()
                        local hum = getHumanoid()
                        if hum then hum:EquipTool(obj) end
                    end)
                else
                    -- Some fruits need click/touch, the teleport should trigger that
                    fireproximityprompt(obj:FindFirstChildWhichIsA("ProximityPrompt"))
                end
            end
        end
    end
end

---------------------------------------------------------------------------
-- AUTO STATS
---------------------------------------------------------------------------
local function autoAllocateStats()
    if not Config.AutoStatsEnabled then return end
    if not GameData.MainRemote then
        warn("[BloxFruits] MainRemote not set — can't allocate stats. Check GameData.")
        return
    end

    local remote = nil
    if typeof(GameData.MainRemote) == "string" then
        remote = ReplicatedStorage:FindFirstChild("Remotes")
        if remote then
            remote = remote:FindFirstChild(GameData.MainRemote)
        end
    else
        remote = GameData.MainRemote
    end
    if not remote then return end

    -- Check if player has stat points available
    local stats = LocalPlayer:FindFirstChild("Data")
    if not stats then return end
    local points = stats:FindFirstChild("Points")
    if not points or points.Value <= 0 then return end

    -- Allocate to priority stat
    for _, statName in Config.StatPriority do
        local resolvedName = GameData.StatNames[statName] or statName
        pcall(function()
            remote:InvokeServer("AddPoint", resolvedName)
        end)
        break -- one point per cycle
    end
end

---------------------------------------------------------------------------
-- AUTO FARM — MOB FINDER
---------------------------------------------------------------------------
local function getNearestMob()
    local mobFolder = nil
    if GameData.MobFolder then
        if typeof(GameData.MobFolder) == "string" then
            mobFolder = Workspace:FindFirstChild(GameData.MobFolder)
        else
            mobFolder = GameData.MobFolder
        end
    end

    -- Fallback: scan Workspace for NPC-like models
    local searchIn = mobFolder and mobFolder:GetChildren() or Workspace:GetChildren()
    local bestDist = math.huge
    local bestMob  = nil

    for _, obj in searchIn do
        if not obj:IsA("Model") then continue end
        local hum = obj:FindFirstChildOfClass("Humanoid")
        if not hum or hum.Health <= 0 then continue end
        -- Skip players
        if Players:GetPlayerFromCharacter(obj) then continue end
        -- Must have HumanoidRootPart
        local hrp = obj:FindFirstChild("HumanoidRootPart")
        if not hrp then continue end

        local dist = distanceTo(hrp.Position)
        if dist < bestDist then
            bestDist = dist
            bestMob  = obj
        end
    end

    return bestMob, bestDist
end

local function attackMob(mob)
    if not mob then return end
    local hrp = mob:FindFirstChild("HumanoidRootPart")
    if not hrp then return end
    local hum = mob:FindFirstChildOfClass("Humanoid")
    if not hum or hum.Health <= 0 then return end

    -- Teleport behind/above mob
    local attackCF = hrp.CFrame * CFrame.new(0, 0, -Config.AttackRange * 0.5)
    teleportTo(attackCF)

    -- Click to attack (simulate left click)
    pcall(function()
        VirtualInputManager:SendMouseButtonEvent(
            screenCenter().X, screenCenter().Y,
            0, true, game, 1  -- button 0 = left, true = down
        )
        task.wait(0.05)
        VirtualInputManager:SendMouseButtonEvent(
            screenCenter().X, screenCenter().Y,
            0, false, game, 1 -- release
        )
    end)
end

---------------------------------------------------------------------------
-- AUTO QUEST
---------------------------------------------------------------------------
local function getQuestForLevel()
    -- This needs GameData.MainRemote and quest NPC interaction
    -- Recipe: remote spy talking to quest giver NPC at your level
    if not GameData.MainRemote then
        warn("[BloxFruits] MainRemote not set — can't auto quest. Check GameData.")
        return false
    end
    return false -- placeholder until remote is configured
end

local function acceptQuest()
    if not Config.AutoQuestEnabled then return end
    -- Check if we already have an active quest
    local questUI = LocalPlayer.PlayerGui:FindFirstChild("Main")
    if questUI then
        local questFrame = questUI:FindFirstChild("Quest")
        if questFrame and questFrame.Visible then
            return true -- already have a quest
        end
    end
    return getQuestForLevel()
end

---------------------------------------------------------------------------
-- ESP
---------------------------------------------------------------------------
local function createEspForPlayer(player)
    if player == LocalPlayer then return end
    if espObjects[player] then return end

    local box   = Drawing.new("Square")
    box.Color       = Color3.fromRGB(255, 50, 100)
    box.Thickness   = 1
    box.Filled      = false
    box.Transparency = 1
    box.Visible     = false

    local name  = Drawing.new("Text")
    name.Color       = Color3.new(1, 1, 1)
    name.Size        = 14
    name.Center      = true
    name.Outline     = true
    name.OutlineColor = Color3.new(0, 0, 0)
    name.Visible     = false

    local hpBar = Drawing.new("Line")
    hpBar.Thickness  = 2
    hpBar.Visible    = false

    local tracer = Drawing.new("Line")
    tracer.Color     = Color3.fromRGB(255, 50, 100)
    tracer.Thickness = 1
    tracer.Visible   = false

    espObjects[player] = { Box = box, Name = name, HpBar = hpBar, Tracer = tracer }
end

local function clearEsp(player)
    local objs = espObjects[player]
    if not objs then return end
    for _, d in objs do
        pcall(function() d:Remove() end)
    end
    espObjects[player] = nil
end

local function clearAllEsp()
    for p in espObjects do
        clearEsp(p)
    end
end

local function createEspForObject(key, pos, label, color)
    if espObjects[key] then return end

    local name = Drawing.new("Text")
    name.Color       = color or Color3.fromRGB(100, 255, 100)
    name.Size        = 14
    name.Center      = true
    name.Outline     = true
    name.OutlineColor = Color3.new(0, 0, 0)
    name.Visible     = false

    local tracer = Drawing.new("Line")
    tracer.Color     = color or Color3.fromRGB(100, 255, 100)
    tracer.Thickness = 1
    tracer.Visible   = false

    espObjects[key] = { Name = name, Tracer = tracer, _worldPos = pos, _label = label }
end

local function updateEsp()
    if not Config.EspEnabled then
        for _, objs in espObjects do
            for _, d in objs do
                if typeof(d) ~= "string" and typeof(d) ~= "Vector3" then
                    pcall(function() d.Visible = false end)
                end
            end
        end
        return
    end

    local cam = Workspace.CurrentCamera
    if not cam then return end
    local vpSize = cam.ViewportSize

    -- Player ESP
    if Config.EspPlayers then
        for _, player in Players:GetPlayers() do
            if player == LocalPlayer then continue end
            if Config.EspTeamCheck and player.Team == LocalPlayer.Team then continue end

            createEspForPlayer(player)
            local objs = espObjects[player]
            if not objs then continue end

            local char = player.Character
            if not char then
                for _, d in objs do pcall(function() d.Visible = false end) end
                continue
            end

            local hrp = char:FindFirstChild("HumanoidRootPart")
            local hum = char:FindFirstChildOfClass("Humanoid")
            local head = char:FindFirstChild("Head")
            if not hrp or not hum or hum.Health <= 0 then
                for _, d in objs do pcall(function() d.Visible = false end) end
                continue
            end

            local dist = distanceTo(hrp.Position)
            if dist > Config.EspMaxDistance then
                for _, d in objs do pcall(function() d.Visible = false end) end
                continue
            end

            local pos, onScreen = cam:WorldToViewportPoint(hrp.Position)
            if not onScreen then
                for _, d in objs do pcall(function() d.Visible = false end) end
                continue
            end

            -- Bounding box from head to foot
            local topPos = cam:WorldToViewportPoint((head or hrp).Position + Vector3.new(0, 1.5, 0))
            local botPos = cam:WorldToViewportPoint(hrp.Position - Vector3.new(0, 3, 0))
            local height = math.abs(botPos.Y - topPos.Y)
            local width  = height * 0.6

            objs.Box.Size     = Vector2.new(width, height)
            objs.Box.Position = Vector2.new(pos.X - width / 2, topPos.Y)
            objs.Box.Visible  = true

            objs.Name.Text     = string.format("%s [%dm]", player.DisplayName, math.floor(dist))
            objs.Name.Position = Vector2.new(pos.X, topPos.Y - 18)
            objs.Name.Visible  = true

            -- Health bar
            local hpPct = math.clamp(hum.Health / hum.MaxHealth, 0, 1)
            local r = math.floor((1 - hpPct) * 255)
            local g = math.floor(hpPct * 255)
            objs.HpBar.Color = Color3.fromRGB(r, g, 0)
            objs.HpBar.From  = Vector2.new(pos.X - width / 2 - 4, topPos.Y + height)
            objs.HpBar.To    = Vector2.new(pos.X - width / 2 - 4, topPos.Y + height * (1 - hpPct))
            objs.HpBar.Visible = true

            -- Tracer
            objs.Tracer.From    = Vector2.new(vpSize.X / 2, vpSize.Y)
            objs.Tracer.To      = Vector2.new(pos.X, botPos.Y)
            objs.Tracer.Visible = true
        end
    end

    -- Fruit ESP
    if Config.EspFruits and GameData.FruitFolder then
        local folder = typeof(GameData.FruitFolder) == "string"
            and Workspace:FindFirstChild(GameData.FruitFolder)
            or GameData.FruitFolder

        if folder then
            for _, obj in folder:GetChildren() do
                local handle = obj:FindFirstChild("Handle") or obj:FindFirstChildWhichIsA("BasePart")
                if handle then
                    local key = "fruit_" .. obj.Name
                    createEspForObject(key, handle.Position, obj.Name, Color3.fromRGB(255, 200, 50))
                    local objs = espObjects[key]
                    if objs then
                        local wPos, onScreen = cam:WorldToViewportPoint(handle.Position)
                        if onScreen then
                            local dist = distanceTo(handle.Position)
                            objs.Name.Text     = string.format("🍎 %s [%dm]", obj.Name, math.floor(dist))
                            objs.Name.Position = Vector2.new(wPos.X, wPos.Y - 10)
                            objs.Name.Visible  = true
                            objs.Tracer.From    = Vector2.new(vpSize.X / 2, vpSize.Y)
                            objs.Tracer.To      = Vector2.new(wPos.X, wPos.Y)
                            objs.Tracer.Visible = true
                        else
                            objs.Name.Visible   = false
                            objs.Tracer.Visible = false
                        end
                    end
                end
            end
        end
    end
end

---------------------------------------------------------------------------
-- GUI SETUP
---------------------------------------------------------------------------
local guiOpen = true

local gui = Instance.new("ScreenGui")
gui.Name = "BloxFruitsGUI_" .. tostring(math.random(100000, 999999))
gui.ResetOnSpawn = false
gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling

pcall(function() gui.Parent = game:GetService("CoreGui") end)
if not gui.Parent then gui.Parent = LocalPlayer.PlayerGui end

-- Colors
local HEADER_COLOR   = Color3.fromRGB(50, 150, 255) -- blue theme for Blox Fruits
local BG_COLOR       = Color3.fromRGB(25, 25, 35)
local SECTION_COLOR  = Color3.fromRGB(30, 30, 42)
local TEXT_COLOR     = Color3.new(1, 1, 1)
local ACCENT_ON      = Color3.fromRGB(50, 200, 100)
local ACCENT_OFF     = Color3.fromRGB(80, 80, 100)

-- Main frame
local mainFrame = Instance.new("Frame")
mainFrame.Size            = UDim2.new(0, 280, 0, 520)
mainFrame.Position        = UDim2.new(0, 20, 0.5, -260)
mainFrame.BackgroundColor3 = BG_COLOR
mainFrame.BorderSizePixel  = 0
mainFrame.Parent           = gui

local corner = Instance.new("UICorner")
corner.CornerRadius = UDim.new(0, 8)
corner.Parent       = mainFrame

-- Header
local header = Instance.new("Frame")
header.Size             = UDim2.new(1, 0, 0, 36)
header.BackgroundColor3 = HEADER_COLOR
header.BorderSizePixel  = 0
header.Parent           = mainFrame

local hCorner = Instance.new("UICorner")
hCorner.CornerRadius = UDim.new(0, 8)
hCorner.Parent       = header

local title = Instance.new("TextLabel")
title.Size             = UDim2.new(1, 0, 1, 0)
title.BackgroundTransparency = 1
title.Text             = "Blox Fruits"
title.TextColor3       = TEXT_COLOR
title.TextSize         = 16
title.Font             = Enum.Font.GothamBold
title.Parent           = header

-- Dragging
local dragging, dragStart, startPos
header.InputBegan:Connect(function(input)
    if input.UserInputType == Enum.UserInputType.MouseButton1 then
        dragging = true
        dragStart = input.Position
        startPos  = mainFrame.Position
    end
end)
header.InputEnded:Connect(function(input)
    if input.UserInputType == Enum.UserInputType.MouseButton1 then dragging = false end
end)
UserInputService.InputChanged:Connect(function(input)
    if dragging and input.UserInputType == Enum.UserInputType.MouseMovement then
        local delta = input.Position - dragStart
        mainFrame.Position = UDim2.new(
            startPos.X.Scale, startPos.X.Offset + delta.X,
            startPos.Y.Scale, startPos.Y.Offset + delta.Y
        )
    end
end)

-- Content scroll
local scroll = Instance.new("ScrollingFrame")
scroll.Size                  = UDim2.new(1, -8, 1, -44)
scroll.Position              = UDim2.new(0, 4, 0, 40)
scroll.BackgroundTransparency = 1
scroll.ScrollBarThickness    = 3
scroll.BorderSizePixel       = 0
scroll.CanvasSize            = UDim2.new(0, 0, 0, 0)
scroll.AutomaticCanvasSize   = Enum.AutomaticSize.Y
scroll.Parent                = mainFrame

local layout = Instance.new("UIListLayout")
layout.Padding     = UDim.new(0, 4)
layout.SortOrder   = Enum.SortOrder.LayoutOrder
layout.Parent      = scroll

local layoutOrder = 0
local function nextOrder()
    layoutOrder += 1
    return layoutOrder
end

-- GUI helpers
local function addSectionHeader(text)
    local f = Instance.new("Frame")
    f.Size             = UDim2.new(1, -8, 0, 24)
    f.BackgroundColor3 = SECTION_COLOR
    f.BorderSizePixel  = 0
    f.LayoutOrder      = nextOrder()
    f.Parent           = scroll
    Instance.new("UICorner", f).CornerRadius = UDim.new(0, 4)

    local t = Instance.new("TextLabel")
    t.Size                  = UDim2.new(1, -8, 1, 0)
    t.Position              = UDim2.new(0, 8, 0, 0)
    t.BackgroundTransparency = 1
    t.Text                  = text
    t.TextColor3            = HEADER_COLOR
    t.TextSize              = 13
    t.Font                  = Enum.Font.GothamBold
    t.TextXAlignment        = Enum.TextXAlignment.Left
    t.Parent                = f
end

local function addToggle(label, default, callback)
    local f = Instance.new("Frame")
    f.Size             = UDim2.new(1, -8, 0, 28)
    f.BackgroundColor3 = SECTION_COLOR
    f.BorderSizePixel  = 0
    f.LayoutOrder      = nextOrder()
    f.Parent           = scroll
    Instance.new("UICorner", f).CornerRadius = UDim.new(0, 4)

    local t = Instance.new("TextLabel")
    t.Size                  = UDim2.new(1, -50, 1, 0)
    t.Position              = UDim2.new(0, 8, 0, 0)
    t.BackgroundTransparency = 1
    t.Text                  = label
    t.TextColor3            = TEXT_COLOR
    t.TextSize              = 13
    t.Font                  = Enum.Font.Gotham
    t.TextXAlignment        = Enum.TextXAlignment.Left
    t.Parent                = f

    local togBg = Instance.new("Frame")
    togBg.Size             = UDim2.new(0, 36, 0, 18)
    togBg.Position         = UDim2.new(1, -44, 0.5, -9)
    togBg.BackgroundColor3 = default and ACCENT_ON or ACCENT_OFF
    togBg.BorderSizePixel  = 0
    togBg.Parent           = f
    Instance.new("UICorner", togBg).CornerRadius = UDim.new(1, 0)

    local knob = Instance.new("Frame")
    knob.Size             = UDim2.new(0, 14, 0, 14)
    knob.Position         = default and UDim2.new(1, -16, 0.5, -7) or UDim2.new(0, 2, 0.5, -7)
    knob.BackgroundColor3 = Color3.new(1, 1, 1)
    knob.BorderSizePixel  = 0
    knob.Parent           = togBg
    Instance.new("UICorner", knob).CornerRadius = UDim.new(1, 0)

    local state = default
    local btn = Instance.new("TextButton")
    btn.Size                  = UDim2.new(1, 0, 1, 0)
    btn.BackgroundTransparency = 1
    btn.Text                  = ""
    btn.Parent                = f

    btn.MouseButton1Click:Connect(function()
        state = not state
        togBg.BackgroundColor3 = state and ACCENT_ON or ACCENT_OFF
        TweenService:Create(knob, TweenInfo.new(0.15), {
            Position = state and UDim2.new(1, -16, 0.5, -7) or UDim2.new(0, 2, 0.5, -7)
        }):Play()
        callback(state)
    end)
end

local function addButton(label, callback)
    local btn = Instance.new("TextButton")
    btn.Size             = UDim2.new(1, -8, 0, 28)
    btn.BackgroundColor3 = SECTION_COLOR
    btn.BorderSizePixel  = 0
    btn.TextColor3       = TEXT_COLOR
    btn.TextSize         = 13
    btn.Font             = Enum.Font.Gotham
    btn.Text             = label
    btn.LayoutOrder      = nextOrder()
    btn.Parent           = scroll
    Instance.new("UICorner", btn).CornerRadius = UDim.new(0, 4)
    btn.MouseButton1Click:Connect(callback)
end

local function addSpacer(h)
    local s = Instance.new("Frame")
    s.Size                  = UDim2.new(1, 0, 0, h or 4)
    s.BackgroundTransparency = 1
    s.LayoutOrder           = nextOrder()
    s.Parent                = scroll
end

---------------------------------------------------------------------------
-- BUILD GUI
---------------------------------------------------------------------------
addSectionHeader("⚔️ AUTO FARM")
addToggle("Auto Farm", Config.AutoFarmEnabled, function(v) Config.AutoFarmEnabled = v end)
addToggle("Bring Mobs", Config.BringMobs, function(v) Config.BringMobs = v end)

addSpacer()
addSectionHeader("📜 AUTO QUEST")
addToggle("Auto Quest", Config.AutoQuestEnabled, function(v) Config.AutoQuestEnabled = v end)

addSpacer()
addSectionHeader("🍎 FRUIT SNIPER")
addToggle("Fruit Sniper", Config.FruitSniperEnabled, function(v) Config.FruitSniperEnabled = v end)

addSpacer()
addSectionHeader("📊 AUTO STATS")
addToggle("Auto Stats", Config.AutoStatsEnabled, function(v) Config.AutoStatsEnabled = v end)

addSpacer()
addSectionHeader("🌍 TELEPORTS")
for _, island in GameData.Islands do
    if island.Position then
        addButton("→ " .. island.Name, function()
            teleportTo(island.Position)
        end)
    end
end
-- If no islands have positions yet, show a note
local anyIslandSet = false
for _, island in GameData.Islands do
    if island.Position then anyIslandSet = true; break end
end
if not anyIslandSet then
    addButton("⚠ No island positions set", function() end)
end

addSpacer()
addSectionHeader("👁️ ESP")
addToggle("ESP Players", Config.EspPlayers, function(v) Config.EspPlayers = v end)
addToggle("ESP Fruits", Config.EspFruits, function(v) Config.EspFruits = v end)
addToggle("ESP Chests", Config.EspChests, function(v) Config.EspChests = v end)
addToggle("Team Check", Config.EspTeamCheck, function(v) Config.EspTeamCheck = v end)

---------------------------------------------------------------------------
-- INPUT (toggle GUI)
---------------------------------------------------------------------------
table.insert(connections, UserInputService.InputBegan:Connect(function(input, gp)
    if gp then return end
    if input.KeyCode == Config.ToggleKey then
        guiOpen = not guiOpen
        mainFrame.Visible = guiOpen
    end
end))

---------------------------------------------------------------------------
-- MAIN LOOP
---------------------------------------------------------------------------
local BINDNAME = "BloxFruitsLoop_" .. tostring(math.random(100000, 999999))

RunService:BindToRenderStep(BINDNAME, Enum.RenderPriority.Camera.Value + 1, function()
    if not running then return end

    -- ESP
    updateEsp()

    -- Fruit sniper
    scanForFruits()

    -- Auto stats
    autoAllocateStats()
end)

-- Auto farm loop (separate coroutine since it involves waits)
local farmThread = task.spawn(function()
    while running do
        if Config.AutoFarmEnabled then
            local mob, dist = getNearestMob()
            if mob then
                attackMob(mob)
            end
        end
        task.wait(0.1) -- farm tick rate
    end
end)

-- Auto quest loop
local questThread = task.spawn(function()
    while running do
        if Config.AutoQuestEnabled then
            acceptQuest()
        end
        task.wait(1) -- quest check rate
    end
end)

---------------------------------------------------------------------------
-- CLEANUP
---------------------------------------------------------------------------
local function cleanup()
    running = false

    pcall(function() RunService:UnbindFromRenderStep(BINDNAME) end)

    for _, conn in connections do
        pcall(function() conn:Disconnect() end)
    end
    connections = {}

    clearAllEsp()

    if gui then
        pcall(function() gui:Destroy() end)
    end
end

-- Player ESP cleanup
table.insert(connections, Players.PlayerRemoving:Connect(function(player)
    clearEsp(player)
end))

if getgenv then
    getgenv().bloxfruits_cleanup = cleanup
end

print("[BloxFruits] Loaded! Press F1 to toggle GUI")
print("[BloxFruits] ⚠ GameData needs verification — check warn() messages")

-- Warn about missing data
if not GameData.MainRemote then
    warn("[BloxFruits] MainRemote is nil — Auto Quest, Auto Stats won't work")
    warn("  Recipe: open remote spy, do any action, find the main RemoteFunction name")
end
if not GameData.MobFolder then
    warn("[BloxFruits] MobFolder is nil — Auto Farm will scan all of Workspace (slower)")
    warn("  Recipe: check Workspace in Explorer for an Enemies/NPCs folder")
end
if not GameData.FruitFolder then
    warn("[BloxFruits] FruitFolder is nil — Fruit Sniper won't work")
    warn("  Recipe: when a fruit spawns, check Workspace for new folder/children")
end
