--[[
    RivalsAimbot.lua  v2.0.0  (Delta Executor: Android / iOS / PC)
    Single-file Rivals aimbot + FOV circle + ESP with mobile-first UI.
    Entry: loadstring(game:HttpGet("<raw url>"))()
    Sections: SERVICES, CONFIG, STATE, UTILS, TARGETS, HUMANIZE, REMOTES, AIMBOT,
              ESP, UI, CONFIG IO, INIT.
    No external libraries. No error()/assert() at runtime. Every callback is guarded.
]]

local VERSION = "2.0.0"

--============================== SERVICES ==============================
-- Execution environment (never index an executor API without type check)
local genv = {}
do
    local ok, fn = pcall(function() return getgenv end)
    if ok and type(fn) == "function" then
        local ok2, g = pcall(fn)
        if ok2 and type(g) == "table" then genv = g end
    end
end

local function rawFetch(name)
    local ok, v = pcall(function() return genv[name] end)
    if ok and v ~= nil then return v end
    ok, v = pcall(function() return _G[name] end)
    if ok and v ~= nil then return v end
    ok, v = pcall(function() return getfenv()[name] end)
    if ok then return v end
    return nil
end

local API_NAMES = {
    "getgenv", "getrenv", "gethui", "protect_gui", "hookmetamethod", "hookfunction", "restorefunction",
    "newcclosure", "firesignal", "setthreadidentity", "getnamecallmethod", "cloneref", "writefile",
    "readfile", "isfile", "makefolder", "listfiles", "setclipboard", "mouse1click", "mouse1press", "mouse1release",
}
local API = {}
for _, name in ipairs(API_NAMES) do
    local v = rawFetch(name)
    if type(v) == "function" then API[name] = v end
end
do
    local synLib = rawFetch("syn")
    if type(synLib) == "table" then
        if not API.protect_gui then
            local ok, fn = pcall(function() return synLib.protect_gui end)
            if ok and type(fn) == "function" then API.protect_gui = fn end
        end
    end
end
do
    local d = rawFetch("Drawing")
    if type(d) == "table" then
        local ok, newFn = pcall(function() return d.new end)
        if ok and type(newFn) == "function" then API.Drawing = d end
    end
end

if API.setthreadidentity then pcall(API.setthreadidentity, 8) end

local function service(name)
    local ok, s = pcall(function() return game:GetService(name) end)
    if not ok or s == nil then return nil end
    if API.cloneref then
        local ok2, c = pcall(API.cloneref, s)
        if ok2 and c ~= nil then return c end
    end
    return s
end

local Players = service("Players")
local RunService = service("RunService")
local UserInputService = service("UserInputService")
local TweenService = service("TweenService")
local ReplicatedStorage = service("ReplicatedStorage")
local Stats = service("Stats")
local HttpService = service("HttpService")
local CoreGui = service("CoreGui")
local GuiService = service("GuiService")
local Workspace = service("Workspace") or workspace

local LocalPlayer = nil
if Players then
    local ok, plr = pcall(function() return Players.LocalPlayer end)
    if ok and plr ~= nil then LocalPlayer = plr end
end

-- Platform detection
local IS_MOBILE = false
local IS_TENFOOT = false
if UserInputService then
    local ok, t = pcall(function() return UserInputService.TouchEnabled end)
    if ok and t == true then IS_MOBILE = true end
end
if GuiService then
    local ok, r = pcall(function() return GuiService:IsTenFootInterface() end)
    if ok and r == true then IS_TENFOOT = true end
end

-- Safe font
local FONT = nil
do
    local probe = { "BuilderSans", "Gotham", "SourceSansBold", "SourceSans" }
    for _, name in ipairs(probe) do
        local ok, f = pcall(function() return Enum.Font[name] end)
        if ok and f ~= nil then FONT = f; break end
    end
    if FONT == nil then FONT = Enum.Font.SourceSans end
end

--============================== CONFIG ==============================
local CONFIG_FILE = "RivalsAimbotConfig.json"
local MAX_BOXES = 30
local MAX_HIGHLIGHTS = 20
local MAX_CANDIDATES = 50
local MAX_NPCS = 20

local DEFAULT_KEYS = {
    Toggle = "RightShift",
    UI = "RightControl",
    Mode = "RightAlt",
    Panic = "End",
}

local DEFAULT_FOV = IS_MOBILE and 140 or 120

local DEFAULT_CONFIG = {
    Enabled = true,
    SilentAim = true,
    AutoFire = true,
    VisibleCheck = true,
    TeamCheck = true,
    FOV = DEFAULT_FOV,
    HeadChance = 65,
    Smoothness = 5,
    ReactionMs = 60,
    MissChance = 3,
    FireDelay = 0.08,
    Priority = "Crosshair",
    -- FOV circle
    ShowFOV = true,
    FOVFollow = true,
    FOVRadius = DEFAULT_FOV,
    -- ESP
    ESP = true,
    ESPBoxes = true,
    ESPNames = true,
    ESPHealth = true,
    ESPSnaplines = false,
    ESPTargetHighlight = true,
    ESPVisibleCheck = false,
    ESPMaxDistance = 350,
    ESPHz = 10,
    EnemyColor = { 255, 70, 70 },
    AllyColor = { 70, 180, 255 },
    NpcColor = { 255, 190, 50 },
    -- Mobile input
    TouchFireZone = true,
    TouchZone = "Corner",
    -- Ballistics
    Hitscan = false,
    BulletSpeed = 900,
    -- Look
    Accent = { 170, 90, 255 },
    Keys = DEFAULT_KEYS,
}

-- min, max, step, precision
local RANGES = {
    FOV = { 10, 600, 1, 0 },
    FOVRadius = { 10, 600, 1, 0 },
    HeadChance = { 0, 100, 1, 0 },
    Smoothness = { 1, 10, 1, 0 },
    ReactionMs = { 0, 250, 5, 0 },
    MissChance = { 0, 20, 0.5, 1 },
    FireDelay = { 0.02, 0.5, 0.01, 2 },
    ESPMaxDistance = { 50, 1000, 10, 0 },
    ESPHz = { 5, 20, 1, 0 },
    BulletSpeed = { 200, 2000, 25, 0 },
}

local ACCENT_PRESETS = {
    { 170, 90, 255 },
    { 64, 156, 255 },
    { 40, 220, 210 },
    { 255, 80, 170 },
    { 255, 150, 60 },
    { 90, 235, 140 },
}
local ENEMY_COLOR_PRESETS = { { 255, 70, 70 }, { 255, 128, 40 }, { 235, 60, 160 }, { 200, 200, 210 }, { 170, 90, 255 } }
local ALLY_COLOR_PRESETS = { { 70, 180, 255 }, { 80, 230, 190 }, { 150, 200, 255 }, { 220, 220, 220 }, { 120, 255, 120 } }
local NPC_COLOR_PRESETS = { { 255, 190, 50 }, { 255, 230, 90 }, { 240, 130, 60 }, { 200, 200, 200 }, { 255, 120, 160 } }
local TOUCH_ZONES = { "Corner", "RightHalf", "BottomHalf" }

local CONFIG = {}

local INIT = {}

--============================== STATE ==============================
local STATE = {
    version = VERSION,
    unloaded = false,
    active = false,
    fatal = false,
    target = nil,
    targetUser = nil,
    candidateSince = 0,
    reactionPending = false,
    lastPoint = nil,
    lastFire = 0,
    lastShotAt = 0,
    lastInterceptAt = 0,
    camPoint = nil,
    camBase = nil,
    camMissYaw = 0,
    camMissPitch = 0,
    camPointDirty = true,
    camAngle = 180,
    lastModeSilent = nil,
    silentSupported = true,
    noAimCalls = 0,
    discovered = {},
    discoveredCount = 0,
    remoteUseLogged = {},
    hookInstalled = false,
    oldNamecall = nil,
    hookedNamecall = nil,
    hookedFns = {},
    -- connections
    connections = {},   -- global, created once in INIT
    uiConns = {},       -- UI-only, recreated with every UI build
    camConn = nil,      -- ViewportSize connection on current camera
    charConns = {},     -- connections on the local character
    -- viewport / insets (updated by UI.updateLayout)
    vpW = 1280,
    vpH = 720,
    centerX = 640,
    centerY = 360,
    insetL = 0,
    insetT = 0,
    insetR = 0,
    insetB = 0,
    -- timing
    now = 0,
    dt = 0,
    ping = 0,
    pingAt = 0,
    -- UI state
    uiBuilt = false,
    uiOpen = true,
    uiBusy = false,
    rebuilding = false,
    rebuildScheduled = false,
    rebuildReason = nil,
    lastRebuild = -100,
    drawMode = "frame",
    espRunning = false,
    listening = nil,
    -- mobile input
    touchAim = false,
    touchFire = true,
    zoneInputs = {},
    zoneCount = 0,
    -- tools / firing
    toolDirty = true,
    currentTool = nil,
    lastTool = nil,
    fireWarned = false,
    -- overlays
    fovDirty = true,
    espDirty = true,
}

local UI = {}
local CONFIG_IO = {}
local ESP = {}
--============================== UTILS ==============================
local Theme = {
    accent = Color3.fromRGB(170, 90, 255),
    accentLight = Color3.fromRGB(215, 190, 255),
    accentDim = Color3.fromRGB(70, 40, 110),
    enemy = Color3.fromRGB(255, 70, 70),
    ally = Color3.fromRGB(70, 180, 255),
    npc = Color3.fromRGB(255, 190, 50),
    panel = Color3.fromRGB(18, 18, 24),
}

local function clamp(v, lo, hi)
    if v < lo then return lo end
    if v > hi then return hi end
    return v
end

local function lerp(a, b, t)
    return a + (b - a) * t
end

local function randRange(a, b)
    return a + math.random() * (b - a)
end

local function mixColor(c1, c2, t)
    return Color3.new(lerp(c1.R, c2.R, t), lerp(c1.G, c2.G, t), lerp(c1.B, c2.B, t))
end

local function color3FromTable(t, fallback)
    if type(t) ~= "table" then return fallback end
    return Color3.fromRGB(clamp(math.floor(t[1] or 255), 0, 255), clamp(math.floor(t[2] or 255), 0, 255), clamp(math.floor(t[3] or 255), 0, 255))
end

local function refreshColors()
    local a = color3FromTable(CONFIG.Accent, Color3.fromRGB(170, 90, 255))
    Theme.accent = a
    Theme.accentLight = mixColor(a, Color3.new(1, 1, 1), 0.45)
    Theme.accentDim = mixColor(a, Color3.new(0, 0, 0), 0.55)
    Theme.enemy = color3FromTable(CONFIG.EnemyColor, Color3.fromRGB(255, 70, 70))
    Theme.ally = color3FromTable(CONFIG.AllyColor, Color3.fromRGB(70, 180, 255))
    Theme.npc = color3FromTable(CONFIG.NpcColor, Color3.fromRGB(255, 190, 50))
end

-- Health bar gradient: red at 0, yellow at 50, green at 100.
local function healthColor(pct)
    if pct >= 0.5 then
        local t = (pct - 0.5) * 2
        return Color3.fromRGB(math.floor(lerp(255, 70, t)), math.floor(lerp(205, 230, t)), math.floor(lerp(60, 110, t)))
    end
    local t = clamp(pct * 2, 0, 1)
    return Color3.fromRGB(255, math.floor(lerp(60, 205, t)), math.floor(lerp(60, 60, t)))
end

-- Rotate a direction vector by yaw around world Y and pitch (radians).
local function applyAngles(dir, yaw, pitch)
    local len = dir.Magnitude
    if len < 1e-6 then return dir end
    local d = dir / len
    local baseYaw = math.atan2(-d.X, -d.Z)
    local basePitch = math.asin(clamp(d.Y, -1, 1))
    local y = baseYaw + yaw
    local p = clamp(basePitch + pitch, -math.rad(89), math.rad(89))
    local h = math.cos(p)
    return Vector3.new(-math.sin(y) * h, math.sin(p), -math.cos(y) * h) * len
end

local function angleBetween(a, b)
    local dot = clamp(a.Unit:Dot(b.Unit), -1, 1)
    return math.deg(math.acos(dot))
end

local function getFullName(inst)
    local ok, name = pcall(function() return inst:GetFullName() end)
    if ok and type(name) == "string" then return name end
    local okN, n = pcall(function() return inst.Name end)
    return (okN and n) or "?"
end

local function readPing()
    if not Stats then return end
    local ok, v = pcall(function()
        local net = Stats:FindFirstChild("Network")
        local item = net and net:FindFirstChild("ServerStatsItem")
        local ping = item and item:FindFirstChild("Data Ping")
        if ping then return ping:GetValue() end
        return nil
    end)
    if ok and type(v) == "number" and v == v then STATE.ping = clamp(v / 1000, 0, 0.35) end
end

local function deepCopy(v)
    if type(v) ~= "table" then return v end
    local out = {}
    for k, val in pairs(v) do out[k] = deepCopy(val) end
    return out
end

local function tween(obj, props, duration)
    if not obj or not TweenService then return end
    local ok = pcall(function()
        local info = TweenInfo.new(duration or 0.15, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
        TweenService:Create(obj, info, props):Play()
    end)
    if not ok then
        pcall(function() for k, v in pairs(props) do obj[k] = v end end)
    end
end

-- No callback may propagate an error: every entry point goes through safe().
local ERR_LOGGED = {}
local function safe(tag, fn)
    return function(...)
        local ok, err = xpcall(fn, tostring, ...)
        if not ok then
            if not ERR_LOGGED[tag] then
                ERR_LOGGED[tag] = true
                print("[RivalsAimbot] error in " .. tostring(tag) .. ": " .. tostring(err))
            end
        end
    end
end

local function logOnce(tag, line)
    if ERR_LOGGED["log:" .. tag] then return end
    ERR_LOGGED["log:" .. tag] = true
    print("[RivalsAimbot] " .. tostring(line))
end

local function connect(signal, fn)
    if signal == nil then return nil end
    local ok, conn = pcall(function() return signal:Connect(fn) end)
    if ok and conn ~= nil then return conn end
    return nil
end

local function addGlobalConn(signal, tag, fn)
    local c = connect(signal, safe(tag, fn))
    if c then table.insert(STATE.connections, c) end
    return c
end

local function disconnectList(list)
    for i = #list, 1, -1 do
        local c = list[i]
        pcall(function() c:Disconnect() end)
        list[i] = nil
    end
end

--============================== TARGETS ==============================
local ESTATE = {
    players = {},
    records = {},
    npcList = {},
    npcCount = 0,
    npcAt = -100,
    myChar = nil,
    myHum = nil,
    myTeam = nil,
    tool = nil,
    toolDirty = true,
    lastRefresh = -100,
    dirty = true,
    rayParams = nil,
    filterList = {},
}

-- Build RaycastParams once (reused every raycast; never allocated per frame).
local function initRayParams()
    if ESTATE.rayParams ~= nil then return end
    local ok, params = pcall(function() return RaycastParams.new() end)
    if not ok or params == nil then ESTATE.filterList = {}; return end
    local okEx = pcall(function()
        params.FilterType = Enum.RaycastFilterType.Exclude
        params.IgnoreWater = true
    end)
    if not okEx then
        pcall(function()
            params.FilterType = Enum.RaycastFilterType.Blacklist
            params.IgnoreWater = true
        end)
    end
    ESTATE.rayParams = params
    ESTATE.filterList = {}
    pcall(function() params.FilterDescendantsInstances = ESTATE.filterList end)
end

local function refreshPlayerList()
    if not Players then return end
    local ok, list = pcall(function() return Players:GetPlayers() end)
    if not ok or type(list) ~= "table" then return end
    ESTATE.players = list
    local cap = MAX_CANDIDATES + 10
    if #ESTATE.players > cap then
        local trimmed = {}
        for i = 1, cap do trimmed[i] = ESTATE.players[i] end
        ESTATE.players = trimmed
    end
end

local function refreshRecord(plr, rec)
    local ok, char, hum, root, head, torso = pcall(function()
        local c = plr.Character
        if c == nil or c.Parent == nil then return nil end
        return c, c:FindFirstChildOfClass("Humanoid"), c:FindFirstChild("HumanoidRootPart"), c:FindFirstChild("Head"), c:FindFirstChild("UpperTorso") or c:FindFirstChild("Torso")
    end)
    if not ok or char == nil then
        rec.valid = false
        rec.char = nil
        return
    end
    local okV, valid = pcall(function()
        return (hum ~= nil and root ~= nil and root:IsA("BasePart"))
    end)
    rec.char = char
    rec.hum = hum
    rec.root = root
    rec.head = (head ~= nil and head:IsA("BasePart")) and head or nil
    rec.torso = (torso ~= nil and torso:IsA("BasePart")) and torso or root
    rec.valid = okV and valid == true
end

local function refreshNpcs(now)
    ESTATE.npcAt = now
    local list = ESTATE.npcList
    for i = 1, ESTATE.npcCount do list[i] = nil end
    ESTATE.npcCount = 0
    local folder = nil
    local okF, f = pcall(function() return Workspace:FindFirstChild("Enemies") end)
    if okF then folder = f end
    if folder == nil then return end
    local okK, kids = pcall(function() return folder:GetChildren() end)
    if not okK or type(kids) ~= "table" then return end
    local n = 0
    for i = 1, #kids do
        if n >= MAX_NPCS then break end
        local m = kids[i]
        local okR, char, hum, root, head, torso = pcall(function()
            if not m:IsA("Model") then return nil end
            local h = m:FindFirstChildOfClass("Humanoid")
            if h == nil then return nil end
            return m, h, m:FindFirstChild("HumanoidRootPart") or m:FindFirstChild("Torso"), m:FindFirstChild("Head"), m:FindFirstChild("UpperTorso") or m:FindFirstChild("Torso")
        end)
        if okR and char ~= nil and root ~= nil then
            local okV, rootPart = pcall(function() return root:IsA("BasePart") end)
            if okV and rootPart then
                n += 1
                local rec = list[n]
                if rec == nil then rec = {}; list[n] = rec end
                rec.isNpc = true
                rec.player = nil
                rec.char = char
                rec.hum = hum
                rec.root = root
                local okH, headPart = pcall(function() return head ~= nil and head:IsA("BasePart") end)
                rec.head = (okH and headPart) and head or nil
                local okT, torsoPart = pcall(function() return torso ~= nil and torso:IsA("BasePart") end)
                rec.torso = (okT and torsoPart) and torso or root
                rec.valid = true
                rec.health = 0
                rec.maxHealth = 1
            end
        end
    end
    ESTATE.npcCount = n
end

local function refreshTool()
    ESTATE.toolDirty = false
    local tool = nil
    local ch = ESTATE.myChar
    if ch ~= nil and ch.Parent ~= nil then
        local ok, t = pcall(function() return ch:FindFirstChildOfClass("Tool") end)
        if ok then tool = t end
    end
    ESTATE.tool = tool
end

-- Cached refresh (2 Hz max, or when flagged dirty by CharacterAdded/ChildAdded events).
local function refreshAll(now, force)
    if not force and not ESTATE.dirty and (now - ESTATE.lastRefresh) < 0.5 then return end
    ESTATE.lastRefresh = now
    ESTATE.dirty = false
    local plrs = ESTATE.players
    local records = ESTATE.records
    for i = 1, #plrs do
        local plr = plrs[i]
        local rec = records[plr]
        if rec == nil then
            rec = { player = plr }
            records[plr] = rec
        end
        if plr.Parent == nil then
            rec.valid = false
            rec.char = nil
        else
            refreshRecord(plr, rec)
        end
    end
    local myChar, myHum, myTeam = nil, nil, nil
    if LocalPlayer ~= nil then
        local okC, c, h = pcall(function()
            local ch = LocalPlayer.Character
            if ch == nil then return nil end
            return ch, ch:FindFirstChildOfClass("Humanoid")
        end)
        if okC then myChar, myHum = c, h end
        local okT, team = pcall(function() return LocalPlayer.Team end)
        if okT then myTeam = team end
    end
    if myChar ~= ESTATE.myChar then
        ESTATE.myChar = myChar
        ESTATE.toolDirty = true
        ESTATE.filterList[1] = myChar
        if ESTATE.rayParams ~= nil then
            pcall(function() ESTATE.rayParams.FilterDescendantsInstances = ESTATE.filterList end)
        end
    end
    ESTATE.myHum = myHum
    ESTATE.myTeam = myTeam
    refreshTool()
    if now - ESTATE.npcAt > 1.0 then refreshNpcs(now) end
end

local function isLocalAlive()
    local hum = ESTATE.myHum
    if hum == nil or hum.Parent == nil then return false end
    local hp = hum.Health
    return type(hp) == "number" and hp > 0 and hp == hp
end

local function isPointVisible(camera, rec, point)
    local params = ESTATE.rayParams
    if params == nil then return true end
    local origin = camera.CFrame.Position
    local dir = point - origin
    if dir.Magnitude < 0.05 then return true end
    local result = Workspace:Raycast(origin, dir, params)
    if result == nil then return true end
    local inst = result.Instance
    if inst == nil then return true end
    local ch = rec.char
    if ch ~= nil and inst:IsDescendantOf(ch) then return true end
    if inst.CanCollide == false and inst.Transparency >= 0.9 then return true end
    return false
end

-- Pick this shot's impact point. forceHead: nil = roll HeadChance, true = head, false = body.
local function chooseShotPoint(rec, forceHead)
    local headRoll = forceHead
    if headRoll == nil then headRoll = (math.random() * 100) < CONFIG.HeadChance end
    local head = rec.head
    local torso = rec.torso or rec.root
    local root = rec.root
    local point = nil
    if headRoll then
        if math.random() < 0.14 then
            local part = torso
            point = part.Position + Vector3.new(randRange(-0.16, 0.16), part.Size.Y * 0.36, randRange(-0.16, 0.16))
        else
            if head ~= nil and head.Parent ~= nil then
                point = head.Position + Vector3.new(randRange(-0.12, 0.12), randRange(-0.12, 0.12), randRange(-0.12, 0.12))
            else
                point = torso.Position + Vector3.new(randRange(-0.28, 0.28), randRange(-0.12, 0.3), randRange(-0.28, 0.28))
            end
        end
    else
        if math.random() < 0.35 then
            point = root.Position + Vector3.new(randRange(-0.35, 0.35), randRange(-0.4, 0.35), randRange(-0.35, 0.35))
        else
            point = torso.Position + Vector3.new(randRange(-0.24, 0.24), randRange(-0.18, 0.24), randRange(-0.24, 0.24))
        end
    end
    -- never the same point twice in a row
    local tries = 0
    while STATE.lastPoint ~= nil and (point - STATE.lastPoint).Magnitude < 0.07 and tries < 6 do
        point = point + Vector3.new(randRange(-0.14, 0.14), randRange(-0.14, 0.14), randRange(-0.14, 0.14))
        tries += 1
    end
    if tries >= 6 and STATE.lastPoint ~= nil then
        local sx = (math.random() < 0.5) and -1 or 1
        point = point + Vector3.new(sx * randRange(0.09, 0.17), randRange(-0.1, 0.1), randRange(-0.1, 0.1))
    end
    STATE.lastPoint = point
    return point, headRoll
end

-- Prediction: projectile uses dist / BulletSpeed, hitscan uses ping/2 + 0.01.
local function predictPoint(rec, point, origin)
    local t
    if CONFIG.Hitscan then
        t = STATE.ping * 0.5 + 0.01
    else
        local speed = CONFIG.BulletSpeed
        if speed < 1 then speed = 1 end
        t = (point - origin).Magnitude / speed
    end
    t = clamp(t, 0, 0.75)
    local root = rec.root
    local vel = root.AssemblyLinearVelocity
    if typeof(vel) ~= "Vector3" then vel = Vector3.zero end
    return point + vel * t, t
end

-- Head/body mix + prediction + visibility retry + MissChance deviation.
local function resolveAimPoint(rec, origin, camera)
    local ch = rec.char
    local root = rec.root
    if ch == nil or ch.Parent == nil or root == nil or root.Parent == nil then return nil end
    local point, isHead = chooseShotPoint(rec)
    local predicted = predictPoint(rec, point, origin)
    if CONFIG.VisibleCheck and camera ~= nil and not isPointVisible(camera, rec, predicted) then
        local altPoint = chooseShotPoint(rec, not isHead)
        local altPred = predictPoint(rec, altPoint, origin)
        if isPointVisible(camera, rec, altPred) then
            predicted = altPred
        else
            return nil
        end
    end
    local base = predicted
    local delta = predicted - origin
    if delta.Magnitude < 0.05 then return nil end
    local dir = delta.Unit
    local missed, missYaw, missPitch = false, 0, 0
    if math.random() * 100 < CONFIG.MissChance then
        missed = true
        local ang = math.rad(randRange(3.0, 6.0))
        local theta = math.random() * math.pi * 2
        missYaw = math.cos(theta) * ang
        missPitch = math.sin(theta) * ang
        dir = applyAngles(dir, missYaw, missPitch).Unit
        predicted = origin + dir * delta.Magnitude
    end
    return {
        point = predicted, dir = dir, origin = origin, missed = missed, dist = delta.Magnitude,
        head = isHead, base = base, missYaw = missYaw, missPitch = missPitch,
    }
end

-- FOV selection: closest to crosshair (or closest to camera with Priority = "Distance").
-- Hot path: no RaycastParams, no Vector2, no table/string allocations; rays only when Visible Check is on.
local function findTarget(camera, now)
    local camPos = camera.CFrame.Position
    local cx, cy = STATE.centerX, STATE.centerY
    local fov = CONFIG.FOV
    if fov < 1 then fov = 1 end
    local byDistance = CONFIG.Priority == "Distance"
    local sticky = STATE.targetUser
    local best, bestScore = nil, math.huge
    local checked = 0
    local doVis = CONFIG.VisibleCheck == true
    local myTeam = ESTATE.myTeam
    local teamCheck = CONFIG.TeamCheck == true
    local plrs = ESTATE.players
    local records = ESTATE.records
    local n = #plrs
    if n > MAX_CANDIDATES then n = MAX_CANDIDATES end
    for i = 1, n do
        local plr = plrs[i]
        local rec = records[plr]
        if rec ~= nil and rec.valid and plr ~= LocalPlayer then
            local ch = rec.char
            local root = rec.root
            local hum = rec.hum
            if ch ~= nil and ch.Parent ~= nil and root ~= nil and root.Parent ~= nil and hum ~= nil and hum.Parent ~= nil and hum.Health > 0 then
                local okTeam = true
                if teamCheck and myTeam ~= nil then
                    if plr.Team == myTeam then okTeam = false end
                end
                if okTeam then
                    checked += 1
                    if checked > MAX_CANDIDATES then break end
                    local aimPart = rec.head or rec.torso or root
                    local sp = camera:WorldToViewportPoint(aimPart.Position)
                    if sp.Z > 0 then
                        local dx, dy = sp.X - cx, sp.Y - cy
                        local d2 = dx * dx + dy * dy
                        local allowed = fov
                        if sticky == plr then allowed = fov * 1.25 end
                        if d2 <= allowed * allowed then
                            local bodyPart = rec.torso or root
                            local visible = true
                            if doVis then visible = isPointVisible(camera, rec, bodyPart.Position) end
                            if visible then
                                local score
                                if byDistance then
                                    local p = bodyPart.Position
                                    local vx, vy, vz = p.X - camPos.X, p.Y - camPos.Y, p.Z - camPos.Z
                                    score = vx * vx + vy * vy + vz * vz
                                else
                                    score = d2
                                end
                                if sticky == plr then score = score * 0.72 end
                                if score < bestScore then
                                    bestScore = score
                                    best = rec
                                end
                            end
                        end
                    end
                end
            end
        end
    end
    -- NPCs from Workspace.Enemies (optional folder)
    local npcs = ESTATE.npcList
    local npcN = ESTATE.npcCount
    if npcN > 0 then
        for i = 1, npcN do
            if checked >= MAX_CANDIDATES then break end
            local rec = npcs[i]
            local ch = rec.char
            local root = rec.root
            local hum = rec.hum
            if ch ~= nil and ch.Parent ~= nil and root ~= nil and root.Parent ~= nil and hum ~= nil and hum.Parent ~= nil and hum.Health > 0 then
                checked += 1
                local aimPart = rec.head or rec.torso or root
                local sp = camera:WorldToViewportPoint(aimPart.Position)
                if sp.Z > 0 then
                    local dx, dy = sp.X - cx, sp.Y - cy
                    local d2 = dx * dx + dy * dy
                    if d2 <= fov * fov then
                        local bodyPart = rec.torso or root
                        local visible = true
                        if doVis then visible = isPointVisible(camera, rec, bodyPart.Position) end
                        if visible then
                            local score
                            if byDistance then
                                local p = bodyPart.Position
                                local vx, vy, vz = p.X - camPos.X, p.Y - camPos.Y, p.Z - camPos.Z
                                score = vx * vx + vy * vy + vz * vz
                            else
                                score = d2
                            end
                            if score < bestScore then
                                bestScore = score
                                best = rec
                            end
                        end
                    end
                end
            end
        end
    end
    return best
end

-- ReactionTime gate: a new player becomes the locked target only after ReactionMs on the same player.
local function updateTarget(camera, now)
    local rec = findTarget(camera, now)
    if rec == nil then
        STATE.target = nil
        STATE.targetUser = nil
        STATE.reactionPending = false
        STATE.camPoint = nil
        STATE.camBase = nil
        STATE.camPointDirty = true
        return nil
    end
    local key = rec.player or rec.char
    if STATE.targetUser ~= key then
        STATE.targetUser = key
        STATE.candidateSince = now
        STATE.camPoint = nil
        STATE.camBase = nil
        STATE.camPointDirty = true
    end
    local reaction = CONFIG.ReactionMs
    if reaction < 0 then reaction = 0 end
    if reaction > 0 and (now - STATE.candidateSince) < (reaction / 1000) then
        STATE.target = nil
        STATE.reactionPending = true
        return nil
    end
    STATE.reactionPending = false
    STATE.target = rec
    return rec
end

--============================== HUMANIZE ==============================
-- Smoothness 1 = snappy (~34/s), 10 = slow silky follow (~6/s), eased with smoothstep.
local function aimAlpha(dt)
    local s = CONFIG.Smoothness
    if s < 1 then s = 1 elseif s > 10 then s = 10 end
    local k = lerp(34, 6, (s - 1) / 9)
    local a = 1 - math.exp(-k * math.max(0, dt))
    a = clamp(a, 0, 1)
    return a * a * (3 - 2 * a)
end

-- Tiny hand tremor (degrees); never enough to break the 0.5 degree fire gate.
local function microJitter(now)
    local amp = math.rad(0.09)
    local yaw = amp * (math.sin(now * 7.3) * 0.65 + math.sin(now * 13.7 + 1.1) * 0.35)
    local pitch = amp * (math.cos(now * 6.1 + 0.4) * 0.65 + math.sin(now * 11.9 + 0.7) * 0.35)
    return yaw, pitch
end

--============================== REMOTES ==============================
local REMOTE_KEYWORDS = { "fire", "shoot", "shot", "bullet", "weapon", "attack", "trigger", "blast", "projectile", "gun" }
local REMOTE_BLOCK = { "reload", "equip", "unequip", "inspect", "holster", "ads", "zoom", "switch", "select", "pickup", "drop", "ammo", "reserve", "sound", "anim", "effect", "flash", "muzzle", "casing", "trail", "skin", "inventory", "shop", "screen", "capture", "photo", "camera", "emote", "chat" }

local function isRemoteInstance(obj)
    if typeof(obj) ~= "Instance" then return false end
    local ok, res = pcall(function()
        return obj:IsA("RemoteEvent") or obj:IsA("RemoteFunction") or obj:IsA("UnreliableRemoteEvent")
    end)
    return ok and res == true
end

local function looksLikeShootName(name)
    local n = string.lower(tostring(name))
    for _, bad in ipairs(REMOTE_BLOCK) do
        if string.find(n, bad, 1, true) then return false end
    end
    for _, kw in ipairs(REMOTE_KEYWORDS) do
        if string.find(n, kw, 1, true) then return true end
    end
    return false
end

local scanBudget = 0
local function scanForRemotes(container, depth, source)
    if container == nil or depth > 3 or scanBudget <= 0 then return end
    local ok, kids = pcall(function() return container:GetChildren() end)
    if not ok or type(kids) ~= "table" then return end
    for _, inst in ipairs(kids) do
        if scanBudget <= 0 then break end
        scanBudget -= 1
        if isRemoteInstance(inst) then
            if looksLikeShootName(inst.Name) then
                local isNew = STATE.discovered[inst] == nil
                STATE.discovered[inst] = source or "scan"
                if isNew and STATE.discoveredCount < 24 then
                    STATE.discoveredCount += 1
                    print("[RivalsAimbot] remote candidate: " .. getFullName(inst) .. " (" .. tostring(source or "scan") .. ")")
                end
            end
        else
            local okC, isContainer = pcall(function()
                return inst:IsA("Folder") or inst:IsA("Model") or inst:IsA("Tool") or inst:IsA("Configuration") or inst:IsA("Actor")
            end)
            if okC and isContainer then
                scanForRemotes(inst, depth + 1, source)
            end
        end
    end
end

local function isFireRemote(remote)
    if STATE.discovered[remote] ~= nil then return true end
    if looksLikeShootName(remote.Name) then return true end
    -- dynamic: any remote parented under the equipped Tool, unless its name is blocked
    local tool = ESTATE.tool
    if tool ~= nil then
        local okD, under = pcall(function() return remote:IsDescendantOf(tool) end)
        if okD and under then
            local ln = string.lower(tostring(remote.Name))
            for _, bad in ipairs(REMOTE_BLOCK) do
                if string.find(ln, bad, 1, true) then return false end
            end
            return true
        end
    end
    return false
end

local function detectOrigin(args, myChar, camera)
    local camPos = camera and camera.CFrame.Position or Vector3.zero
    local ref = camPos
    if myChar ~= nil then
        local ok, head = pcall(function() return myChar:FindFirstChild("Head") end)
        if ok and head ~= nil then
            local ok2, hp = pcall(function() return head.Position end)
            if ok2 and hp ~= nil then ref = hp end
        end
    end
    for i = 1, args.n do
        local v = args[i]
        if typeof(v) == "Vector3" then
            local mag = v.Magnitude
            if mag > 0.05 and math.abs(mag - 1) > 0.15 and (v - ref).Magnitude < 10 and (v - camPos).Magnitude < 16 then
                return v
            end
        end
    end
    for i = 1, args.n do
        local v = args[i]
        if typeof(v) == "CFrame" and (v.Position - ref).Magnitude < 10 then
            return v.Position
        end
    end
    return camPos
end

-- Rewrite aim-like arguments on a copy: unit direction, far impact point, aim CFrame.
local function rewriteAimArgs(args, origin, aimDir, aimPoint)
    local newArgs = table.pack(table.unpack(args, 1, args.n))
    local camera = Workspace.CurrentCamera
    local refPos = (camera and camera.CFrame.Position) or origin
    local vecCount = 0
    for i = 1, args.n do
        if typeof(args[i]) == "Vector3" then vecCount += 1 end
    end
    local changed = false
    local replacedDir, replacedPoint, replacedCF = false, false, false
    for i = 1, args.n do
        local v = args[i]
        local tv = typeof(v)
        if tv == "CFrame" and not replacedCF then
            local ok, nf = pcall(CFrame.lookAt, v.Position, v.Position + aimDir)
            if ok and nf ~= nil then
                newArgs[i] = nf
                replacedCF = true
                changed = true
            end
        elseif tv == "Vector3" then
            local mag = v.Magnitude
            local nearRef = (v - refPos).Magnitude < 8
            local isZero = mag < 0.05
            local isUnit = mag >= 0.85 and mag <= 1.15
            local isPoint = (not nearRef) and mag > 1.5
            if isZero then
                -- zero vector: leave untouched
            elseif isUnit and not replacedDir then
                newArgs[i] = aimDir * mag
                replacedDir = true
                changed = true
            elseif nearRef then
                -- muzzle or origin: leave
            elseif isPoint and not replacedPoint then
                newArgs[i] = aimPoint
                replacedPoint = true
                changed = true
            elseif mag < 0.85 and not replacedDir then
                newArgs[i] = aimDir * mag
                replacedDir = true
                changed = true
            elseif vecCount == 1 and not replacedDir then
                newArgs[i] = aimDir
                replacedDir = true
                changed = true
            end
        end
    end
    if not changed then return nil end
    return newArgs
end

local function getMethod()
    if API.getnamecallmethod then
        local ok, m = pcall(API.getnamecallmethod)
        if ok then return m end
    end
    return nil
end

-- Called from the namecall hook. Returns rewritten packed args, or nil to pass through unchanged.
local function processFire(remote, method, args)
    if not CONFIG.Enabled or STATE.unloaded then return nil end
    if not STATE.silentSupported then return nil end
    local rec = STATE.target
    if rec == nil then return nil end
    local ch = rec.char
    local hum = rec.hum
    local root = rec.root
    if ch == nil or ch.Parent == nil or root == nil or root.Parent == nil or hum == nil or hum.Parent == nil then return nil end
    local hp = hum.Health
    if type(hp) ~= "number" or hp <= 0 then return nil end

    local now = os.clock()
    STATE.lastInterceptAt = now
    local myChar = ESTATE.myChar

    if STATE.remoteUseLogged[remote] == nil then
        STATE.remoteUseLogged[remote] = true
        print("[RivalsAimbot] firing remote used: " .. getFullName(remote) .. " via " .. tostring(method))
    end
    STATE.lastShotAt = now

    local hasAim = false
    for i = 1, args.n do
        local tv = typeof(args[i])
        if tv == "Vector3" or tv == "CFrame" then hasAim = true; break end
    end
    if not hasAim then
        if STATE.discovered[remote] ~= nil or looksLikeShootName(remote.Name) then
            STATE.noAimCalls += 1
            if STATE.noAimCalls >= 2 and STATE.silentSupported then
                STATE.silentSupported = false
                print("[RivalsAimbot] " .. getFullName(remote) .. " carries no Vector3/CFrame aim arguments; falling back to camera aim")
            end
        end
        return nil
    end
    STATE.noAimCalls = 0

    local camera = Workspace.CurrentCamera
    local origin = detectOrigin(args, myChar, camera)
    local plan = resolveAimPoint(rec, origin, camera)
    if plan == nil then return nil end
    local newArgs = rewriteAimArgs(args, origin, plan.dir, plan.point)
    if newArgs == nil then
        if STATE.silentSupported then
            STATE.silentSupported = false
            print("[RivalsAimbot] " .. getFullName(remote) .. " arguments could not be rewritten; falling back to camera aim")
        end
        return nil
    end
    return newArgs
end

-- Hook body: never raises. Intercepts FireServer / InvokeServer on firing remotes.
local function interceptNamecall(self, args)
    local method = getMethod()
    if method ~= "FireServer" and method ~= "InvokeServer" then return nil end
    if not isRemoteInstance(self) then return nil end
    if not isFireRemote(self) then return nil end
    return processFire(self, method, args)
end

local function makeNamecallHook()
    local function namecallHook(self, ...)
        if STATE.unloaded or not STATE.active or STATE.target == nil then
            return STATE.oldNamecall(self, ...)
        end
        local args = table.pack(...)
        local ok, newArgs = pcall(interceptNamecall, self, args)
        if not ok then
            logOnce("hook", "namecall hook error: " .. tostring(newArgs))
            return STATE.oldNamecall(self, ...)
        end
        if newArgs ~= nil then
            local ok2, r1, r2 = pcall(STATE.oldNamecall, self, table.unpack(newArgs, 1, newArgs.n))
            if ok2 then return r1, r2 end
            logOnce("hook-call", "hooked call failed: " .. tostring(r1))
        end
        return STATE.oldNamecall(self, table.unpack(args, 1, args.n))
    end
    if API.newcclosure then
        local ok, wrapped = pcall(API.newcclosure, namecallHook)
        if ok and type(wrapped) == "function" then return wrapped end
    end
    return namecallHook
end

local function installNamecallHook()
    if STATE.hookInstalled then return true end
    if not API.hookmetamethod then return false end
    local hookFn = makeNamecallHook()
    local ok, old = pcall(API.hookmetamethod, game, "__namecall", hookFn)
    if ok and type(old) == "function" then
        STATE.oldNamecall = old
        STATE.hookedNamecall = hookFn
        STATE.hookInstalled = true
        return true
    end
    logOnce("hookmeta", "hookmetamethod(__namecall) failed; trying hookfunction (" .. tostring(old) .. ")")
    return false
end

local function functionHookBody(orig, self, ...)
    if not STATE.unloaded and STATE.active and STATE.target ~= nil then
        local args = table.pack(...)
        local ok, newArgs = pcall(interceptNamecall, self, args)
        if ok and newArgs ~= nil then
            return orig(self, table.unpack(newArgs, 1, newArgs.n))
        end
        if not ok then logOnce("hook-fn", "hookfunction error: " .. tostring(newArgs)) end
    end
    return orig(self, ...)
end

local function tryHookFunction(remote, method)
    if not API.hookfunction then return false end
    local okFn, orig = pcall(function() return remote[method] end)
    if not okFn or type(orig) ~= "function" then return false end
    local function wrapper(...)
        if not STATE.unloaded and STATE.active and STATE.target ~= nil then
            local args = table.pack(...)
            local ok, newArgs = pcall(interceptNamecall, remote, args)
            if ok and newArgs ~= nil then
                local ok2, r1, r2 = pcall(orig, remote, table.unpack(newArgs, 1, newArgs.n))
                if ok2 then return r1, r2 end
                logOnce("hook-call", "hooked call failed: " .. tostring(r1))
                return orig(remote, table.unpack(args, 1, args.n))
            end
            if not ok then logOnce("hook-fn", "hookfunction error: " .. tostring(newArgs)) end
        end
        return orig(...)
    end
    local wrapped = wrapper
    if API.newcclosure then
        local okW, w = pcall(API.newcclosure, wrapper)
        if okW and type(w) == "function" then wrapped = w end
    end
    local ok, res = pcall(API.hookfunction, orig, wrapped)
    if ok then
        table.insert(STATE.hookedFns, { orig = type(res) == "function" and res or orig, hooked = wrapped })
        return true
    end
    return false
end

local function installHooks()
    if installNamecallHook() then return true end
    if not API.hookfunction then
        STATE.silentSupported = false
        return false
    end
    local count = 0
    for remote in pairs(STATE.discovered) do
        if tryHookFunction(remote, "FireServer") then count += 1 end
        if tryHookFunction(remote, "InvokeServer") then count += 1 end
    end
    if count > 0 then
        STATE.hookInstalled = true
        print("[RivalsAimbot] hookfunction fallback installed on " .. tostring(count) .. " remote methods")
        return true
    end
    STATE.silentSupported = false
    return false
end

local function restoreHooks()
    if STATE.oldNamecall ~= nil then
        pcall(function() debug.setmetamethod(game, "__namecall", STATE.oldNamecall) end)
    end
    if API.restorefunction then
        for _, h in ipairs(STATE.hookedFns) do pcall(API.restorefunction, h.orig) end
    end
    STATE.hookedFns = {}
    STATE.hookInstalled = false
    STATE.oldNamecall = nil
    STATE.hookedNamecall = nil
end

-- True only when at least one silent aim hook (namecall or per-function) is installed.
local function hasSilentHook()
    if STATE.hookInstalled then return true end
    return next(STATE.hookedFns) ~= nil
end

-- Firing remote for the mobile auto-fire path: prefer one parented under the equipped Tool.
local function getFireRemote()
    local tool = ESTATE.tool
    if tool ~= nil then
        for remote in pairs(STATE.discovered) do
            if isRemoteInstance(remote) then
                local ok, under = pcall(function() return remote:IsDescendantOf(tool) end)
                if ok and under then return remote end
            end
        end
    end
    for remote in pairs(STATE.discovered) do
        if isRemoteInstance(remote) then return remote end
    end
    return nil
end

--============================== AIMBOT ==============================
local function readNumberProperty(obj, name)
    if obj == nil then return nil end
    local okA, v = pcall(function() return obj:GetAttribute(name) end)
    if okA and type(v) == "number" then return v end
    local okF, child = pcall(function() return obj:FindFirstChild(name, true) end)
    if okF and child ~= nil then
        local okV, cv = pcall(function()
            if child:IsA("NumberValue") or child:IsA("IntValue") then return child.Value end
            return nil
        end)
        if okV and type(cv) == "number" then return cv end
    end
    return nil
end

local function getToolFireDelay(tool)
    if tool == nil then return nil end
    local parents = { tool, tool.Parent }
    local names = { "FireDelay", "ShotDelay", "FireCooldown", "Cooldown", "FireRate", "FireInterval" }
    for _, obj in ipairs(parents) do
        if obj ~= nil then
            for _, name in ipairs(names) do
                local v = readNumberProperty(obj, name)
                if v ~= nil and v > 0 then
                    local n = string.lower(name)
                    local interval = v
                    if string.find(n, "rate", 1, true) and v > 1.5 then interval = 1 / v end
                    if interval >= 0.01 and interval <= 5 then return interval end
                end
            end
        end
    end
    return nil
end

local function isToolReloading(tool)
    if tool == nil or tool.Parent == nil then return false end
    local okE, enabled = pcall(function() return tool.Enabled end)
    if okE and enabled == false then return true end
    local myPlayer = LocalPlayer
    local targets = { tool, tool.Parent, myPlayer, ESTATE.myChar }
    for _, obj in ipairs(targets) do
        if obj ~= nil then
            for _, attr in ipairs({ "Reloading", "IsReloading", "Reload", "ReloadingActive" }) do
                local okA, v = pcall(function() return obj:GetAttribute(attr) end)
                if okA and v ~= nil and (v == true or (type(v) == "number" and v > 0)) then return true end
            end
            for _, attr in ipairs({ "Ammo", "CurrentAmmo", "MagAmmo", "AmmoInMag", "AmmoInMagazine" }) do
                local okA, v = pcall(function() return obj:GetAttribute(attr) end)
                if okA and type(v) == "number" and v <= 0 then return true end
            end
        end
    end
    local okK, kids = pcall(function() return tool:GetDescendants() end)
    if okK and type(kids) == "table" then
        for _, d in ipairs(kids) do
            local okN, dn = pcall(function() return d.Name end)
            if okN and type(dn) == "string" then
                local cn = string.lower(dn)
                if string.find(cn, "reload", 1, true) then
                    local okV, val = pcall(function()
                        if d:IsA("BoolValue") then return d.Value end
                        if d:IsA("NumberValue") or d:IsA("IntValue") then return d.Value > 0 end
                        return false
                    end)
                    if okV and val == true then return true end
                elseif string.find(cn, "ammo", 1, true) and not string.find(cn, "max", 1, true) and not string.find(cn, "reserve", 1, true) then
                    local okV, val = pcall(function()
                        if d:IsA("NumberValue") or d:IsA("IntValue") then return d.Value end
                        return nil
                    end)
                    if okV and type(val) == "number" and val <= 0 then return true end
                end
            end
        end
    end
    return false
end

-- PC firing: virtual mouse click at the left edge, then legacy mouse1click, firesignal, Tool:Activate.
local function fireInputPc(tool)
    local vim = rawFetch("VirtualInputManager")
    if type(vim) ~= "table" and type(vim) ~= "userdata" then
        local okS, s = pcall(function() return game:GetService("VirtualInputManager") end)
        if okS then vim = s end
    end
    if vim ~= nil then
        local cam = Workspace.CurrentCamera
        local vp = (cam and cam.ViewportSize) or Vector2.new(1280, 720)
        local x, y = 8, math.floor(vp.Y * 0.5)
        local okD = pcall(function() vim:SendMouseButtonEvent(x, y, 0, true, game, 0) end)
        local okU = pcall(function() vim:SendMouseButtonEvent(x, y, 0, false, game, 0) end)
        if okD and okU then return true end
    end
    if API.mouse1click then
        local ok = pcall(API.mouse1click)
        if ok then return true end
    end
    if API.firesignal and tool ~= nil then
        local ok = pcall(API.firesignal, tool.Activated)
        if ok then return true end
    end
    if tool ~= nil then
        local ok = pcall(function() tool:Activate() end)
        if ok then return true end
    end
    return false
end

-- Mobile firing: hooked firing remote (silent) -> firesignal(Tool.Activated). Nothing else is reliable on Delta.
local function fireInputMobile(tool)
    if hasSilentHook() and CONFIG.SilentAim == true and STATE.silentSupported then
        local remote = getFireRemote()
        if remote ~= nil and STATE.target ~= nil then
            local cam = Workspace.CurrentCamera
            local origin = (cam and cam.CFrame.Position) or Vector3.zero
            local look = (cam and cam.CFrame.LookVector) or Vector3.new(0, 0, -1)
            -- the hooked __namecall turns this synthetic (origin, direction) into the real predesigned shot
            local ok = pcall(function() remote:FireServer(origin, look) end)
            if ok then return true end
        end
    end
    if API.firesignal and tool ~= nil then
        local ok = pcall(API.firesignal, tool.Activated)
        if ok then return true end
    end
    return false
end

local function warnNoFire()
    if STATE.fireWarned then return end
    STATE.fireWarned = true
    if IS_MOBILE then
        logOnce("nofire", "no mobile fire method available (no hooked firing remote / firesignal); auto-fire disabled, camera assist only")
    else
        logOnce("nofire", "fire input failed on every path; auto-fire disabled")
    end
end

local function autoFireTick(now, tool)
    if tool == nil or tool.Parent == nil then return false end
    if STATE.fireWarned then return false end
    if isToolReloading(tool) then return false end
    local delay = CONFIG.FireDelay
    if delay < 0.01 then delay = 0.01 end
    local weaponDelay = getToolFireDelay(tool)
    if weaponDelay ~= nil and weaponDelay > delay then delay = weaponDelay end
    if now - STATE.lastFire < delay - 0.0001 then return false end
    STATE.lastFire = now
    local fired
    if IS_MOBILE then
        local ok, res = pcall(fireInputMobile, tool)
        fired = ok and res == true
        if not fired then
            warnNoFire()
            return false
        end
    else
        local ok, res = pcall(fireInputPc, tool)
        fired = ok and res == true
        if not fired then
            warnNoFire()
            return false
        end
    end
    return true
end

local function inFireZone(pos)
    if pos == nil then return false end
    local x, y = pos.X, pos.Y
    local w, h = STATE.vpW, STATE.vpH
    if x < 0 or y < 0 or x > w or y > h then return false end
    local zone = CONFIG.TouchZone
    if zone == "RightHalf" then return x >= w * 0.5 end
    if zone == "BottomHalf" then return y >= h * 0.5 end
    return x >= w * 0.55 and y >= h * 0.45
end

-- Per-frame aimbot work. No waits, no allocations of config/param objects, no yielding.
local function onRender(dt)
    if STATE.unloaded then return end
    local camera = Workspace.CurrentCamera
    if camera == nil then return end
    local now = os.clock()
    STATE.now = now
    STATE.dt = dt
    if now - STATE.pingAt > 0.25 then
        STATE.pingAt = now
        readPing()
    end

    if ESTATE.toolDirty or (now - ESTATE.lastRefresh) > 0.5 then refreshAll(now, false) end
    local tool = ESTATE.tool
    if tool ~= STATE.currentTool then
        STATE.currentTool = tool
        STATE.lastTool = tool
        STATE.silentSupported = hasSilentHook()
        STATE.noAimCalls = 0
        STATE.lastFire = 0
        STATE.fireWarned = false
        STATE.camPoint = nil
        STATE.camBase = nil
        STATE.camPointDirty = true
        STATE.camAngle = 180
    end

    local assistOn = CONFIG.Enabled == true
    if IS_MOBILE and STATE.touchAim ~= true then assistOn = false end
    if assistOn and not isLocalAlive() then assistOn = false end
    STATE.active = assistOn

    local rec = nil
    if STATE.active then
        rec = updateTarget(camera, now)
    else
        STATE.target = nil
        STATE.targetUser = nil
        STATE.camPoint = nil
        STATE.camBase = nil
        STATE.reactionPending = false
        STATE.camPointDirty = true
    end

    local wantFire = false
    if rec ~= nil and STATE.active then
        local useSilent = CONFIG.SilentAim == true and STATE.silentSupported == true and hasSilentHook()
        if STATE.lastModeSilent ~= useSilent then
            STATE.lastModeSilent = useSilent
            STATE.camPoint = nil
            STATE.camBase = nil
            STATE.camPointDirty = true
            STATE.camAngle = 180
            STATE.fireWarned = false
        end
        if useSilent then
            STATE.camPoint = nil
            STATE.camBase = nil
            STATE.camAngle = 0
        else
            local camPos = camera.CFrame.Position
            if STATE.camPointDirty or STATE.camBase == nil then
                local plan = resolveAimPoint(rec, camPos, camera)
                if plan ~= nil then
                    STATE.camBase = plan.base
                    STATE.camMissYaw = plan.missYaw or 0
                    STATE.camMissPitch = plan.missPitch or 0
                else
                    STATE.camBase = nil
                end
                STATE.camPointDirty = false
            end
            if STATE.camBase ~= nil then
                local predicted = predictPoint(rec, STATE.camBase, camPos)
                local delta = predicted - camPos
                if delta.Magnitude > 0.05 then
                    local dir = delta.Unit
                    if STATE.camMissYaw ~= 0 or STATE.camMissPitch ~= 0 then
                        dir = applyAngles(dir, STATE.camMissYaw, STATE.camMissPitch).Unit
                    end
                    local yawJ, pitchJ = microJitter(now)
                    local jDir = applyAngles(dir, yawJ, pitchJ)
                    local desiredCF = CFrame.lookAt(camPos, camPos + jDir)
                    camera.CFrame = camera.CFrame:Lerp(desiredCF, aimAlpha(dt))
                    STATE.camPoint = predicted
                    STATE.camAngle = angleBetween(camera.CFrame.LookVector, dir)
                else
                    STATE.camPoint = nil
                    STATE.camAngle = 180
                end
            else
                STATE.camPoint = nil
                STATE.camAngle = 180
            end
        end

        wantFire = CONFIG.AutoFire == true
        if IS_MOBILE then
            local zoneFire = CONFIG.TouchFireZone == true and STATE.zoneCount > 0
            wantFire = wantFire and (STATE.touchFire == true or zoneFire)
        end
        if wantFire and not STATE.uiBusy then
            local aligned = useSilent or (STATE.camPoint ~= nil and STATE.camAngle <= 0.5)
            if aligned then
                local fired = autoFireTick(now, tool)
                if fired and not useSilent then
                    -- camera mode re-rolls head/body + offset for the next shot
                    STATE.camPointDirty = true
                    STATE.camBase = nil
                end
            end
        end
    else
        STATE.camPoint = nil
        STATE.camBase = nil
        STATE.camAngle = 180
    end
end

--============================== ESP ==============================
-- 10 Hz ESP: box from the 8 corners of Model:GetBoundingBox(), name + distance, health bar, snapline.
-- Renderer is either Drawing (preferred) or a recycled Frame pool. Never mixed, never per-frame instances.
ESP.slots = {}
ESP.mode = nil
ESP.prevUsed = 0
ESP.used = 0
ESP.hlFolder = nil
ESP.hlPool = {}
ESP.hlCount = 0
ESP.hlUsed = 0
ESP.hlFailed = false
ESP.wasEnabled = false

local function espDrawingAvailable()
    return API.Drawing ~= nil
end

local function espMakeDrawingSlot()
    local d = API.Drawing
    local okAll, slot = pcall(function()
        local square = d.new("Square")
        local barBg = d.new("Square")
        local barFill = d.new("Square")
        local name = d.new("Text")
        local line = d.new("Line")
        if not (square and barBg and barFill and name and line) then return nil end
        local s = {
            mode = "drawing", square = square, barBg = barBg, barFill = barFill, name = name, line = line,
        }
        square.Thickness = 1.5
        square.Filled = false
        square.Transparency = 0.15
        square.Visible = false
        barBg.Filled = true
        barBg.Color = Color3.fromRGB(10, 10, 12)
        barBg.Transparency = 0.35
        barBg.Visible = false
        barFill.Filled = true
        barFill.Visible = false
        name.Size = 13
        name.Center = true
        name.Visible = false
        pcall(function() name.Outline = true end)
        pcall(function() name.OutlineColor = Color3.fromRGB(0, 0, 0) end)
        pcall(function() name.Font = 2 end)
        line.Thickness = 1.5
        line.Transparency = 0.45
        line.Visible = false
        return s
    end)
    return okAll and slot or nil
end

local function espRemoveSlot(slot)
    if slot == nil then return end
    if slot.mode == "drawing" then
        for _, key in ipairs({ "square", "barBg", "barFill", "name", "line" }) do
            local obj = slot[key]
            if obj ~= nil then pcall(function() obj.Visible = false end); pcall(function() obj:Remove() end) end
        end
    elseif slot.mode == "frame" then
        for _, key in ipairs({ "box", "nameLbl", "barBg", "barFill", "line" }) do
            local obj = slot[key]
            if obj ~= nil then pcall(function() obj:Destroy() end) end
        end
    end
end

local function espMakeFrameSlot(parent)
    local function mk(className, props)
        local ok, inst = pcall(Instance.new, className)
        if not ok or inst == nil then return nil end
        local target = parent
        if props ~= nil and props.Parent ~= nil then target = props.Parent end
        if props then
            for k, v in pairs(props) do
                if k ~= "Parent" then pcall(function() inst[k] = v end) end
            end
        end
        if target ~= nil then pcall(function() inst.Parent = target end) end
        return inst
    end
    local box = mk("Frame", {
        BackgroundTransparency = 1, BorderSizePixel = 0, Visible = false, Active = false, Size = UDim2.fromOffset(10, 10),
        ZIndex = 3,
    })
    if box == nil then return nil end
    local stroke = mk("UIStroke", { Parent = box, Color = Theme.enemy, Thickness = 1.5, Transparency = 0.1, ApplyStrokeMode = Enum.ApplyStrokeMode.Border })
    if stroke == nil then pcall(function() box:Destroy() end); return nil end
    local nameLbl = mk("TextLabel", {
        Parent = box, BackgroundTransparency = 1, Font = FONT, TextSize = 13, TextColor3 = Theme.enemy, Text = "",
        TextStrokeTransparency = 0.5, TextStrokeColor3 = Color3.fromRGB(0, 0, 0), Size = UDim2.fromOffset(160, 16),
        AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.new(0.5, 0, 0, -3), Visible = false, ZIndex = 4, Active = false,
        TextXAlignment = Enum.TextXAlignment.Center,
    })
    local barBg = mk("Frame", {
        Parent = box, BackgroundColor3 = Color3.fromRGB(10, 10, 12), BackgroundTransparency = 0.35, BorderSizePixel = 0,
        AnchorPoint = Vector2.new(1, 0), Position = UDim2.fromOffset(-6, 0), Size = UDim2.fromOffset(4, 10), Visible = false, ZIndex = 4, Active = false,
    })
    local barFill = mk("Frame", {
        Parent = barBg, BackgroundColor3 = Color3.fromRGB(96, 230, 110), BorderSizePixel = 0,
        AnchorPoint = Vector2.new(0, 1), Position = UDim2.new(0, 0, 1, 0), Size = UDim2.fromScale(1, 1), Visible = false, ZIndex = 5, Active = false,
    })
    local line = mk("Frame", {
        Parent = parent, BackgroundColor3 = Theme.enemy, BackgroundTransparency = 0.45, BorderSizePixel = 0,
        Visible = false, AnchorPoint = Vector2.new(0.5, 0.5), Size = UDim2.fromOffset(2, 10), ZIndex = 2, Active = false,
    })
    if nameLbl == nil or barBg == nil or barFill == nil or line == nil then
        for _, o in ipairs({ box, nameLbl, barBg, barFill, line }) do if o ~= nil then pcall(function() o:Destroy() end) end end
        return nil
    end
    return { mode = "frame", box = box, stroke = stroke, nameLbl = nameLbl, barBg = barBg, barFill = barFill, line = line }
end

-- Per-target renderer; returns true when something was drawn into the slot.
local function renderEspTarget(camera, rec, slot, vpW, vpH, now)
    local ch = rec.char
    local root = rec.root
    local hum = rec.hum
    if ch == nil or ch.Parent == nil or root == nil or root.Parent == nil or hum == nil or hum.Parent == nil then return false end
    local hp = hum.Health
    if type(hp) ~= "number" or hp ~= hp or hp <= 0 then return false end
    local maxHp = hum.MaxHealth
    if type(maxHp) ~= "number" or maxHp ~= maxHp or maxHp <= 0 then maxHp = 100 end

    local camPos = camera.CFrame.Position
    local rp = root.Position
    local dx, dy, dz = rp.X - camPos.X, rp.Y - camPos.Y, rp.Z - camPos.Z
    local dist = math.sqrt(dx * dx + dy * dy + dz * dz)
    if dist > CONFIG.ESPMaxDistance then return false end

    local rpScreen = camera:WorldToViewportPoint(rp)
    if rpScreen.Z <= 0 then return false end

    local cf, size = ch:GetBoundingBox()
    local hx = size.X * 0.5 + 0.2
    local hy = size.Y * 0.5 + 0.25
    local hz = size.Z * 0.5 + 0.2
    local minX, minY, maxX, maxY = math.huge, math.huge, -math.huge, -math.huge
    local front = 0
    for i = 1, 8 do
        local sx = ((i % 2) == 0) and hx or -hx
        local sy = ((i % 4) < 2) and hy or -hy
        local sz = ((i % 8) < 4) and hz or -hz
        local wp = cf:PointToWorldSpace(Vector3.new(sx, sy, sz))
        local p = camera:WorldToViewportPoint(wp)
        if p.Z > 0 then
            front += 1
            if p.X < minX then minX = p.X end
            if p.X > maxX then maxX = p.X end
            if p.Y < minY then minY = p.Y end
            if p.Y > maxY then maxY = p.Y end
        end
    end
    if front == 0 or minX == math.huge then return false end
    local w = maxX - minX
    local h = maxY - minY
    if w < 4 or h < 8 then return false end
    -- onScreen: the rectangle must intersect the viewport
    if maxX < 0 or minX > vpW or maxY < 0 or minY > vpH then return false end
    minX = clamp(minX, -200, vpW + 200)
    maxX = clamp(maxX, -200, vpW + 200)
    minY = clamp(minY, -200, vpH + 200)
    maxY = clamp(maxY, -200, vpH + 200)
    w = maxX - minX
    h = maxY - minY

    local visible = true
    if CONFIG.ESPVisibleCheck == true then
        visible = isPointVisible(camera, rec, Vector3.new(rp.X, rp.Y + 0.6, rp.Z))
    end

    -- Color: NPC yellow, same team blue, everyone else red. Target gets accent tint + thicker border.
    local baseCol
    if rec.isNpc then
        baseCol = Theme.npc
    elseif ESTATE.myTeam ~= nil and rec.player ~= nil and rec.player.Team == ESTATE.myTeam then
        baseCol = Theme.ally
    else
        baseCol = Theme.enemy
    end
    local isTarget = STATE.target ~= nil and STATE.target.char == ch and STATE.active == true
    local col = baseCol
    if isTarget then col = mixColor(baseCol, Theme.accent, 0.55) end

    local targetCenterX = (minX + maxX) * 0.5
    local baseY = maxY
    local boxOn = CONFIG.ESPBoxes == true
    local namesOn = CONFIG.ESPNames == true
    local healthOn = CONFIG.ESPHealth == true
    local snapOn = CONFIG.ESPSnaplines == true

    if slot.mode == "drawing" then
        local sq = slot.square
        if boxOn then
            sq.Visible = true
            sq.Color = col
            sq.Position = Vector2.new(minX, minY)
            sq.Size = Vector2.new(w, h)
            sq.Thickness = isTarget and 3 or 1.5
            sq.Transparency = visible and 0.1 or 0.6
        else
            sq.Visible = false
        end
        if namesOn then
            local t = slot.name
            local fs = math.floor(clamp(15 - dist * 0.022, 9, 15) + 0.5)
            local who = rec.isNpc and "NPC" or rec.player.Name
            t.Visible = true
            t.Color = col
            t.Size = fs
            t.Text = string.format("%s [%dm]", who, math.floor(dist + 0.5))
            t.Position = Vector2.new(targetCenterX, minY - fs - 3)
            t.Transparency = visible and 0 or 0.35
        else
            slot.name.Visible = false
        end
        if healthOn then
            local bg, fill = slot.barBg, slot.barFill
            local pct = clamp(hp / maxHp, 0, 1)
            local bx = minX - 8
            local barW = 4
            local fillH = math.max(0, h * pct)
            bg.Visible = true
            bg.Position = Vector2.new(bx, minY)
            bg.Size = Vector2.new(barW, h)
            bg.Transparency = visible and 0.35 or 0.65
            fill.Visible = pct > 0.01
            fill.Color = healthColor(pct)
            fill.Position = Vector2.new(bx, maxY - fillH)
            fill.Size = Vector2.new(barW, fillH)
            fill.Transparency = visible and 0.05 or 0.4
        else
            slot.barBg.Visible = false
            slot.barFill.Visible = false
        end
        if snapOn then
            local line = slot.line
            line.Visible = true
            line.Color = col
            line.From = Vector2.new(vpW * 0.5, vpH)
            line.To = Vector2.new(targetCenterX, baseY)
            line.Transparency = visible and 0.45 or 0.75
        else
            slot.line.Visible = false
        end
        slot.square.Visible = boxOn
        return true
    end

    -- Frame pool renderer
    local box = slot.box
    if boxOn then
        box.Visible = true
        box.Position = UDim2.fromOffset(math.floor(minX), math.floor(minY))
        box.Size = UDim2.fromOffset(math.max(1, math.floor(w)), math.max(1, math.floor(h)))
        slot.stroke.Color = col
        slot.stroke.Thickness = isTarget and 3 or 1.5
        slot.stroke.Transparency = visible and 0.1 or 0.6
    else
        box.Visible = false
    end
    local lbl = slot.nameLbl
    if namesOn then
        local fs = math.floor(clamp(15 - dist * 0.022, 9, 15) + 0.5)
        local who = rec.isNpc and "NPC" or rec.player.Name
        lbl.Visible = true
        lbl.TextColor3 = col
        lbl.TextSize = fs
        lbl.Text = string.format("%s [%dm]", who, math.floor(dist + 0.5))
        lbl.TextTransparency = visible and 0 or 0.35
        lbl.Position = UDim2.new(0.5, 0, 0, -3)
    else
        lbl.Visible = false
    end
    local barBg, barFill = slot.barBg, slot.barFill
    if healthOn then
        local pct = clamp(hp / maxHp, 0, 1)
        barBg.Visible = true
        barBg.BackgroundTransparency = visible and 0.35 or 0.65
        barBg.Position = UDim2.fromOffset(-6, 0)
        barBg.Size = UDim2.fromOffset(4, math.max(1, math.floor(h)))
        barFill.Visible = pct > 0.01
        barFill.BackgroundColor3 = healthColor(pct)
        barFill.Size = UDim2.fromScale(1, pct)
        barFill.BackgroundTransparency = visible and 0.05 or 0.4
    else
        barBg.Visible = false
        barFill.Visible = false
    end
    local line = slot.line
    if snapOn then
        local bx0 = vpW * 0.5
        local by0 = vpH
        local ddx = targetCenterX - bx0
        local ddy = baseY - by0
        local len = math.sqrt(ddx * ddx + ddy * ddy)
        line.Visible = len > 1
        -- centred on the midpoint between the bottom-centre of the viewport and the target box bottom
        line.Position = UDim2.fromOffset(math.floor((bx0 + targetCenterX) * 0.5), math.floor((by0 + baseY) * 0.5))
        line.Size = UDim2.fromOffset(2, math.max(1, math.floor(len + 0.5)))
        line.Rotation = math.deg(math.atan2(ddx, -ddy))
        line.BackgroundColor3 = col
        line.BackgroundTransparency = visible and 0.45 or 0.75
    else
        line.Visible = false
    end
    return true
end

local function espHideSlot(slot)
    if slot == nil then return end
    if slot.mode == "drawing" then
        if slot.square then slot.square.Visible = false end
        if slot.name then slot.name.Visible = false end
        if slot.barBg then slot.barBg.Visible = false end
        if slot.barFill then slot.barFill.Visible = false end
        if slot.line then slot.line.Visible = false end
    else
        if slot.box then slot.box.Visible = false end
        if slot.line then slot.line.Visible = false end
    end
end

function ESP.hideAll()
    for i = 1, #ESP.slots do espHideSlot(ESP.slots[i]) end
    ESP.prevUsed = 0
    ESP.used = 0
    if ESP.hlUsed > 0 then
        for i = 1, ESP.hlUsed do
            local h = ESP.hlPool[i]
            if h ~= nil then pcall(function() h.Adornee = nil end) end
        end
    end
    ESP.hlUsed = 0
end

-- (Re)build the slot pool for the current renderer. Frame slots die with the ScreenGui.
function ESP.buildPool(mode, overlayLayer)
    for i = 1, #ESP.slots do espRemoveSlot(ESP.slots[i]) end
    ESP.slots = {}
    ESP.prevUsed = 0
    ESP.used = 0
    ESP.mode = nil
    if mode == "drawing" and espDrawingAvailable() then
        local okAll = true
        for i = 1, MAX_BOXES do
            local s = espMakeDrawingSlot()
            if s == nil then okAll = false; break end
            ESP.slots[i] = s
        end
        if okAll then
            ESP.mode = "drawing"
            return true
        end
        for i = 1, #ESP.slots do espRemoveSlot(ESP.slots[i]) end
        ESP.slots = {}
        logOnce("draw-fallback", "Drawing ESP failed mid-setup; falling back to GUI frames")
    end
    if overlayLayer == nil then return false end
    for i = 1, MAX_BOXES do
        local s = espMakeFrameSlot(overlayLayer)
        if s == nil then
            logOnce("frame-esp", "GUI frame ESP pool setup failed")
            break
        end
        ESP.slots[i] = s
    end
    ESP.mode = (#ESP.slots > 0) and "frame" or nil
    return ESP.mode ~= nil
end

-- Highlight pool: optional, only for the current target (mobile-safe, pooled up to MAX_HIGHLIGHTS).
function ESP.initHighlights()
    if ESP.hlCount > 0 or ESP.hlFailed then return end
    if not CONFIG.ESPTargetHighlight or not Workspace then return end
    local okF, folder = pcall(function()
        local f = Workspace:FindFirstChild("RivalsAimbot_HL")
        if f == nil then
            f = Instance.new("Folder")
            f.Name = "RivalsAimbot_HL"
            f.Parent = Workspace
        end
        return f
    end)
    if not okF or folder == nil then ESP.hlFailed = true; return end
    ESP.hlFolder = folder
    local made = 0
    for i = 1, MAX_HIGHLIGHTS do
        local okH, h = pcall(Instance.new, "Highlight")
        if not okH or h == nil then ESP.hlFailed = true; break end
        pcall(function()
            h.Name = "RH" .. tostring(i)
            h.FillColor = Theme.accent
            h.FillTransparency = 0.72
            h.OutlineColor = Theme.accent
            h.OutlineTransparency = 0.1
            h.Adornee = nil
            h.Parent = folder
        end)
        made += 1
        ESP.hlPool[made] = h
    end
    ESP.hlCount = made
    if made == 0 then logOnce("highlight", "Highlight unavailable; ESP will use boxes only") end
end

function ESP.destroyHighlights()
    for i = 1, #ESP.hlPool do
        local h = ESP.hlPool[i]
        if h ~= nil then pcall(function() h.Adornee = nil end); pcall(function() h:Destroy() end) end
    end
    ESP.hlPool = {}
    ESP.hlCount = 0
    ESP.hlUsed = 0
    if ESP.hlFolder ~= nil then pcall(function() ESP.hlFolder:Destroy() end) end
    ESP.hlFolder = nil
end

-- One ESP tick (called by the 10 Hz loop). Per-target work is guarded; a destroyed character just skips.
function ESP.tick(now)
    if STATE.unloaded then return end
    local camera = Workspace.CurrentCamera
    local enabled = CONFIG.ESP == true and camera ~= nil and (not STATE.fatal)
    if not enabled then
        if ESP.wasEnabled then
            ESP.wasEnabled = false
            ESP.hideAll()
        end
        return
    end
    ESP.wasEnabled = true
    if ESP.mode == nil then return end
    local vpW, vpH = STATE.vpW, STATE.vpH
    local used = 0
    local cap = #ESP.slots
    if cap > MAX_BOXES then cap = MAX_BOXES end

    local plrs = ESTATE.players
    local records = ESTATE.records
    local n = #plrs
    if n > MAX_CANDIDATES then n = MAX_CANDIDATES end
    for i = 1, n do
        if used >= cap then break end
        local plr = plrs[i]
        if plr ~= LocalPlayer then
            local rec = records[plr]
            if rec ~= nil and rec.valid then
                used += 1
                local ok, drew = pcall(renderEspTarget, camera, rec, ESP.slots[used], vpW, vpH, now)
                if not ok or not drew then
                    espHideSlot(ESP.slots[used])
                    used -= 1
                end
            end
        end
    end
    local npcs = ESTATE.npcList
    local npcN = ESTATE.npcCount
    for i = 1, npcN do
        if used >= cap then break end
        local rec = npcs[i]
        used += 1
        local ok, drew = pcall(renderEspTarget, camera, rec, ESP.slots[used], vpW, vpH, now)
        if not ok or not drew then
            espHideSlot(ESP.slots[used])
            used -= 1
        end
    end
    for i = used + 1, ESP.prevUsed do
        if i <= #ESP.slots then espHideSlot(ESP.slots[i]) end
    end
    ESP.prevUsed = used
    ESP.used = used

    -- Target-only highlight from the pool (at most 1 adornee at 10 Hz; never creates instances per tick)
    if ESP.hlCount > 0 then
        local want = nil
        if CONFIG.ESPTargetHighlight and STATE.active and STATE.target ~= nil and STATE.target.char ~= nil then
            want = STATE.target.char
        end
        if want ~= nil then
            for i = 1, ESP.hlCount do
                local h = ESP.hlPool[i]
                if h ~= nil then pcall(function() h.Adornee = nil end) end
            end
            local h = ESP.hlPool[1]
            if h ~= nil then
                pcall(function()
                    h.FillColor = Theme.accent
                    h.OutlineColor = Theme.accent
                    h.Adornee = want
                end)
            end
        elseif ESP.hlUsed > 0 then
            for i = 1, ESP.hlUsed do
                local h = ESP.hlPool[i]
                if h ~= nil then pcall(function() h.Adornee = nil end) end
            end
        end
        ESP.hlUsed = want ~= nil and 1 or 0
    end
end

--============================== UI ==============================
UI.W, UI.H = 440, 700
UI.accentBindings = {}
UI.closePopups = {}
UI.controls = { toggles = {}, sliders = {}, dropdowns = {}, pickers = {} }
UI.swatches = {}

local COL = {
    card = Color3.fromRGB(26, 26, 36),
    cardHover = Color3.fromRGB(34, 34, 48),
    track = Color3.fromRGB(46, 46, 62),
    text = Color3.fromRGB(240, 240, 248),
    subtext = Color3.fromRGB(160, 160, 182),
    muted = Color3.fromRGB(104, 104, 128),
    white = Color3.fromRGB(255, 255, 255),
    black = Color3.fromRGB(0, 0, 0),
    danger = Color3.fromRGB(255, 84, 100),
}

local function uinew(className, props)
    local ok, inst = pcall(Instance.new, className)
    if not ok or inst == nil then return nil end
    if props then
        for k, v in pairs(props) do
            if k ~= "Parent" then pcall(function() inst[k] = v end) end
        end
    end
    if props and props.Parent ~= nil then pcall(function() inst.Parent = props.Parent end) end
    return inst
end

-- UI-only connection: stored in STATE.uiConns and disconnected on UI rebuild / panic.
local function bindU(signal, tag, fn)
    if signal == nil then return nil end
    local c = connect(signal, safe("ui:" .. tag, fn))
    if c then table.insert(STATE.uiConns, c) end
    return c
end

local function bindG(signal, tag, fn)
    if signal == nil then return nil end
    local c = connect(signal, safe("global:" .. tag, fn))
    if c then table.insert(STATE.connections, c) end
    return c
end

function UI.bindAccent(fn)
    table.insert(UI.accentBindings, fn)
    pcall(fn, Theme.accent, Theme.accentLight, Theme.accentDim)
end

function UI.applyAccent()
    refreshColors()
    for i = 1, #UI.accentBindings do pcall(UI.accentBindings[i], Theme.accent, Theme.accentLight, Theme.accentDim, Theme.enemy, Theme.ally, Theme.npc) end
    if UI.refreshStatus then pcall(UI.refreshStatus) end
    if UI.refreshSwatches then pcall(UI.refreshSwatches) end
    STATE.espDirty = true
    STATE.fovDirty = true
end

local function addHover(frame, baseBg, baseStroke, hoverStroke)
    bindU(frame.MouseEnter, "hover", function()
        tween(frame, { BackgroundColor3 = COL.cardHover, BackgroundTransparency = 0.02 }, 0.12)
        if baseStroke then tween(baseStroke, { Transparency = 0.55, Color = hoverStroke or Theme.accent }, 0.12) end
    end)
    bindU(frame.MouseLeave, "hover", function()
        tween(frame, { BackgroundColor3 = baseBg, BackgroundTransparency = 0.06 }, 0.12)
        if baseStroke then tween(baseStroke, { Transparency = 0.9, Color = COL.white }, 0.12) end
    end)
end

function UI.sectionLabel(parent, text)
    local lbl = uinew("TextLabel", {
        Parent = parent, BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 22), Font = FONT,
        Text = text, TextSize = 12, TextColor3 = COL.muted, TextXAlignment = Enum.TextXAlignment.Left, TextYAlignment = Enum.TextYAlignment.Bottom,
    })
    if lbl then
        uinew("UIPadding", { Parent = lbl, PaddingLeft = UDim.new(0, 2), PaddingBottom = UDim.new(0, 2) })
    end
    return lbl
end

-- Sliding switch. Returns { set(v), get(), card }.
function UI.makeToggle(parent, opts)
    local state = { value = opts.value == true }
    local card = uinew("Frame", {
        Parent = parent, Size = UDim2.new(1, 0, 0, 44), BackgroundColor3 = COL.card, BackgroundTransparency = 0.06,
        BorderSizePixel = 0, Active = true,
    })
    if card == nil then return { set = function() end, get = function() return state.value end } end
    uinew("UICorner", { Parent = card, CornerRadius = UDim.new(0, 10) })
    local stroke = uinew("UIStroke", { Parent = card, Color = COL.white, Transparency = 0.9, Thickness = 1 })
    uinew("TextLabel", {
        Parent = card, BackgroundTransparency = 1, Position = UDim2.fromOffset(14, 0), Size = UDim2.new(1, -76, 1, 0), Font = FONT,
        Text = opts.label or "Toggle", TextSize = 14, TextColor3 = COL.text, TextXAlignment = Enum.TextXAlignment.Left,
        TextTruncate = Enum.TextTruncate.AtEnd, Active = false,
    })
    local track = uinew("Frame", {
        Parent = card, AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -12, 0.5, 0), Size = UDim2.fromOffset(44, 24),
        BackgroundColor3 = COL.track, BorderSizePixel = 0, Active = false,
    })
    uinew("UICorner", { Parent = track, CornerRadius = UDim.new(1, 0) })
    local knob = uinew("Frame", {
        Parent = track, AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.new(0, 2, 0.5, 0), Size = UDim2.fromOffset(20, 20),
        BackgroundColor3 = COL.white, BorderSizePixel = 0, Active = false,
    })
    uinew("UICorner", { Parent = knob, CornerRadius = UDim.new(1, 0) })

    local onPos = UDim2.new(1, -22, 0.5, 0)
    local offPos = UDim2.new(0, 2, 0.5, 0)
    local function paint(animate)
        if animate then
            tween(knob, { Position = state.value and onPos or offPos }, 0.12)
            tween(track, { BackgroundColor3 = state.value and Theme.accent or COL.track }, 0.12)
        else
            knob.Position = state.value and onPos or offPos
            track.BackgroundColor3 = state.value and Theme.accent or COL.track
        end
    end
    local function set(v, fire)
        v = v == true
        local changed = v ~= state.value
        state.value = v
        paint(true)
        if changed and fire and opts.onChange then
            local ok, err = pcall(opts.onChange, v)
            if not ok then logOnce("toggle-" .. tostring(opts.label), "toggle error: " .. tostring(err)) end
        end
    end
    local function activate()
        set(not state.value, true)
    end
    bindU(card.InputBegan, "toggle", function(input)
        local tt = input.UserInputType
        if tt == Enum.UserInputType.MouseButton1 or tt == Enum.UserInputType.Touch then activate() end
    end)
    bindU(card.MouseEnter, "hover", function()
        tween(card, { BackgroundColor3 = COL.cardHover, BackgroundTransparency = 0.02 }, 0.12)
        tween(stroke, { Transparency = 0.7 }, 0.12)
    end)
    bindU(card.MouseLeave, "hover", function()
        tween(card, { BackgroundColor3 = COL.card, BackgroundTransparency = 0.06 }, 0.12)
        tween(stroke, { Transparency = 0.9 }, 0.12)
    end)
    UI.bindAccent(function(a, l)
        knob.BackgroundColor3 = l
        if state.value then track.BackgroundColor3 = a end
    end)
    paint(false)
    return { set = function(v) set(v, false) end, get = function() return state.value end, card = card }
end

-- Slider with fill + 28 dp round knob. Responds to mouse, touch, and touch drag.
function UI.makeSlider(parent, opts)
    local minV, maxV = opts.min, opts.max
    local step = opts.step or 1
    local prec = opts.precision or 0
    local value = opts.value or minV
    local row = uinew("Frame", { Parent = parent, Size = UDim2.new(1, 0, 0, 54), BackgroundTransparency = 1, Active = false })
    if row == nil then return { set = function() end, get = function() return value end } end
    uinew("TextLabel", {
        Parent = row, BackgroundTransparency = 1, Position = UDim2.fromOffset(2, 0), Size = UDim2.new(0.62, 0, 0, 22), Font = FONT,
        Text = opts.label or "Slider", TextSize = 14, TextColor3 = COL.text, TextXAlignment = Enum.TextXAlignment.Left, Active = false,
    })
    local valueLbl = uinew("TextLabel", {
        Parent = row, BackgroundTransparency = 1, Position = UDim2.new(0.5, 0, 0, 0), Size = UDim2.new(0.5, -4, 0, 22), Font = FONT,
        Text = "", TextSize = 14, TextColor3 = Theme.accentLight, TextXAlignment = Enum.TextXAlignment.Right, Active = false,
    })
    local hit = uinew("Frame", {
        Parent = row, Position = UDim2.fromOffset(0, 10), Size = UDim2.new(1, 0, 0, 44), BackgroundTransparency = 1, Active = true,
    })
    local track = uinew("Frame", {
        Parent = hit, AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.new(0, 0, 0.5, 0), Size = UDim2.new(1, 0, 0, 6),
        BackgroundColor3 = COL.track, BorderSizePixel = 0, Active = false,
    })
    uinew("UICorner", { Parent = track, CornerRadius = UDim.new(1, 0) })
    local fill = uinew("Frame", { Parent = track, Size = UDim2.new(0, 0, 1, 0), BackgroundColor3 = Theme.accent, BorderSizePixel = 0, Active = false })
    uinew("UICorner", { Parent = fill, CornerRadius = UDim.new(1, 0) })
    local knob = uinew("Frame", {
        Parent = hit, AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.new(0, 0, 0.5, 0), Size = UDim2.fromOffset(28, 28),
        BackgroundColor3 = COL.white, BorderSizePixel = 0, Active = false, ZIndex = 2,
    })
    uinew("UICorner", { Parent = knob, CornerRadius = UDim.new(1, 0) })
    local knobStroke = uinew("UIStroke", { Parent = knob, Color = Theme.accent, Thickness = 2, Transparency = 0.1 })

    local dragging = false
    local formatted = nil
    local function formatValue(v)
        if v == formatted then return nil end
        formatted = v
        local s
        if opts.format then s = opts.format(v) else s = string.format("%." .. tostring(prec) .. "f", v) end
        return s
    end
    local lastFill, lastKnob = -1, -1
    local function paint(force)
        local t = 0
        if maxV > minV then t = clamp((value - minV) / (maxV - minV), 0, 1) end
        local ti = math.floor(t * 1000 + 0.5)
        if force or ti ~= lastFill then
            lastFill = ti
            fill.Size = UDim2.new(t, 0, 1, 0)
            knob.Position = UDim2.new(t, 0, 0.5, 0)
        end
        if force or ti ~= lastKnob then
            lastKnob = ti
            local s = formatValue(value)
            if s ~= nil then valueLbl.Text = s end
        end
    end
    local function set(v, fire)
        local nv = tonumber(v) or minV
        nv = clamp(nv, minV, maxV)
        if step and step > 0 then nv = math.floor((nv - minV) / step + 0.5) * step + minV end
        nv = clamp(nv, minV, maxV)
        local mult = 10 ^ prec
        nv = math.floor(nv * mult + 0.5) / mult
        local changed = nv ~= value
        value = nv
        paint()
        if changed and fire and opts.onChange then
            local ok, err = pcall(opts.onChange, value)
            if not ok then logOnce("slider-" .. tostring(opts.label), "slider error: " .. tostring(err)) end
        end
    end
    local function fromX(x)
        local px = hit.AbsolutePosition.X
        local sw = hit.AbsoluteSize.X
        local t = clamp((x - px) / math.max(sw, 1), 0, 1)
        set(minV + (maxV - minV) * t, true)
    end
    local function beginDrag(input)
        dragging = true
        STATE.uiBusy = true
        fromX(input.Position.X)
    end
    local function endDrag()
        if dragging then
            dragging = false
            STATE.uiBusy = false
        end
    end
    bindU(hit.InputBegan, "slider", function(input)
        local tt = input.UserInputType
        if tt == Enum.UserInputType.MouseButton1 or tt == Enum.UserInputType.Touch then beginDrag(input) end
    end)
    -- Touch drag and mouse drag both arrive here.
    bindU(UserInputService and UserInputService.TouchMoved, "slider", function(input)
        if dragging then fromX(input.Position.X) end
    end)
    bindU(UserInputService and UserInputService.InputChanged, "slider", function(input)
        if not dragging then return end
        local tt = input.UserInputType
        if tt == Enum.UserInputType.MouseMovement or tt == Enum.UserInputType.Touch then fromX(input.Position.X) end
    end)
    bindU(UserInputService and UserInputService.InputEnded, "slider", function(input)
        local tt = input.UserInputType
        if tt == Enum.UserInputType.MouseButton1 or tt == Enum.UserInputType.Touch then endDrag() end
    end)
    UI.bindAccent(function(a, l)
        fill.BackgroundColor3 = a
        knob.BackgroundColor3 = l
        knobStroke.Color = a
        valueLbl.TextColor3 = l
    end)
    paint()
    return { set = function(v) set(v, false) end, get = function() return value end, row = row }
end

function UI.makeDropdown(parent, opts)
    local options = opts.options or {}
    local value = opts.value or options[1]
    local row = uinew("Frame", { Parent = parent, Size = UDim2.new(1, 0, 0, 46), BackgroundTransparency = 1, Active = false })
    if row == nil then return { set = function() end, get = function() return value end } end
    uinew("TextLabel", {
        Parent = row, BackgroundTransparency = 1, Position = UDim2.fromOffset(2, 0), Size = UDim2.new(0.5, 0, 1, 0), Font = FONT,
        Text = opts.label or "Option", TextSize = 14, TextColor3 = COL.text, TextXAlignment = Enum.TextXAlignment.Left, Active = false,
    })
    local btn = uinew("TextButton", {
        Parent = row, AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -2, 0.5, 0), Size = UDim2.fromOffset(150, 44),
        BackgroundColor3 = COL.card, BackgroundTransparency = 0.06, AutoButtonColor = false, Text = "", BorderSizePixel = 0, Active = true,
    })
    uinew("UICorner", { Parent = btn, CornerRadius = UDim.new(0, 10) })
    local st = uinew("UIStroke", { Parent = btn, Color = Theme.accent, Transparency = 0.7, Thickness = 1 })
    local valLbl = uinew("TextLabel", {
        Parent = btn, BackgroundTransparency = 1, Position = UDim2.fromOffset(12, 0), Size = UDim2.new(1, -34, 1, 0), Font = FONT,
        Text = tostring(value), TextSize = 14, TextColor3 = Theme.accentLight, TextXAlignment = Enum.TextXAlignment.Left, Active = false,
    })
    local arrow = uinew("TextLabel", {
        Parent = btn, BackgroundTransparency = 1, AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -12, 0.5, 0), Size = UDim2.fromOffset(16, 16),
        Font = FONT, Text = "v", TextSize = 13, TextColor3 = COL.subtext, TextXAlignment = Enum.TextXAlignment.Center, Active = false,
    })
    local popup = uinew("Frame", {
        Parent = UI.root, Visible = false, Size = UDim2.fromOffset(150, #options * 44 + 8), BackgroundColor3 = COL.card, BackgroundTransparency = 0.03,
        BorderSizePixel = 0, Active = true, ZIndex = 60,
    })
    uinew("UICorner", { Parent = popup, CornerRadius = UDim.new(0, 10) })
    local popupStroke = uinew("UIStroke", { Parent = popup, Color = Theme.accent, Transparency = 0.5, Thickness = 1 })

    local function setOpen(open)
        if popup == nil or btn == nil or UI.root == nil then return end
        if open then
            local rp = UI.root.AbsolutePosition
            local bp = btn.AbsolutePosition
            local bs = btn.AbsoluteSize
            local scale = UI.lastScale or 1
            local px = math.floor((bp.X - rp.X) / scale)
            local py = math.floor((bp.Y - rp.Y + bs.Y + 4) / scale)
            popup.Position = UDim2.fromOffset(px, py)
            popup.Size = UDim2.fromOffset(math.max(150, math.floor(bs.X / scale)), #options * 44 + 8)
            popup.Visible = true
            arrow.Text = "^"
        else
            popup.Visible = false
            arrow.Text = "v"
        end
    end
    local function choose(opt)
        value = opt
        valLbl.Text = tostring(opt)
        setOpen(false)
        if opts.onChange then pcall(opts.onChange, opt) end
    end
    for i, opt in ipairs(options) do
        local ob = uinew("TextButton", {
            Parent = popup, Position = UDim2.fromOffset(4, 4 + (i - 1) * 44), Size = UDim2.new(1, -8, 0, 44), BackgroundColor3 = COL.card,
            BackgroundTransparency = 0.96, AutoButtonColor = false, Text = tostring(opt), Font = FONT, TextSize = 14, TextColor3 = COL.text,
            TextXAlignment = Enum.TextXAlignment.Left, BorderSizePixel = 0, Active = true,
        })
        if ob ~= nil then
            uinew("UIPadding", { Parent = ob, PaddingLeft = UDim.new(0, 12) })
            uinew("UICorner", { Parent = ob, CornerRadius = UDim.new(0, 8) })
            bindU(ob.MouseButton1Click, "dropdown", function() choose(opt) end)
            bindU(ob.MouseEnter, "hover", function() tween(ob, { BackgroundTransparency = 0.86, TextColor3 = Theme.accentLight }, 0.12) end)
            bindU(ob.MouseLeave, "hover", function() tween(ob, { BackgroundTransparency = 0.96, TextColor3 = COL.text }, 0.12) end)
        end
    end
    bindU(btn.MouseButton1Click, "dropdown", function() setOpen(not popup.Visible) end)
    bindU(btn.MouseEnter, "hover", function()
        tween(btn, { BackgroundColor3 = COL.cardHover, BackgroundTransparency = 0.02 }, 0.12)
        tween(st, { Transparency = 0.3 }, 0.12)
    end)
    bindU(btn.MouseLeave, "hover", function()
        tween(btn, { BackgroundColor3 = COL.card, BackgroundTransparency = 0.06 }, 0.12)
        tween(st, { Transparency = 0.7 }, 0.12)
    end)
    bindU(UserInputService and UserInputService.InputBegan, "dropdown-wrap", function(input)
        if popup == nil or not popup.Visible then return end
        local tt = input.UserInputType
        if tt ~= Enum.UserInputType.MouseButton1 and tt ~= Enum.UserInputType.Touch then return end
        local pos = input.Position
        if pos == nil then return end
        local function inside(g)
            if g == nil then return false end
            local p, s = g.AbsolutePosition, g.AbsoluteSize
            return pos.X >= p.X and pos.X <= p.X + s.X and pos.Y >= p.Y and pos.Y <= p.Y + s.Y
        end
        if not inside(popup) and not inside(btn) then setOpen(false) end
    end)
    table.insert(UI.closePopups, function() setOpen(false) end)
    UI.bindAccent(function(a, l)
        st.Color = a
        popupStroke.Color = a
        valLbl.TextColor3 = l
    end)
    return {
        set = function(v)
            for _, o in ipairs(options) do
                if o == v then value = v; valLbl.Text = tostring(v) end
            end
        end,
        get = function() return value end,
        close = function() setOpen(false) end,
        row = row,
    }
end

function UI.makeKeybind(parent, opts)
    local keyName = opts.value or "RightShift"
    local row = uinew("Frame", { Parent = parent, Size = UDim2.new(1, 0, 0, 46), BackgroundTransparency = 1, Active = false })
    if row == nil then return { set = function() end, get = function() return keyName end } end
    uinew("TextLabel", {
        Parent = row, BackgroundTransparency = 1, Position = UDim2.fromOffset(2, 0), Size = UDim2.new(0.5, 0, 1, 0), Font = FONT,
        Text = opts.label or "Keybind", TextSize = 14, TextColor3 = COL.text, TextXAlignment = Enum.TextXAlignment.Left, Active = false,
    })
    local btn = uinew("TextButton", {
        Parent = row, AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -2, 0.5, 0), Size = UDim2.fromOffset(150, 44),
        BackgroundColor3 = COL.card, BackgroundTransparency = 0.06, AutoButtonColor = false, Text = "", BorderSizePixel = 0, Active = true,
    })
    uinew("UICorner", { Parent = btn, CornerRadius = UDim.new(0, 10) })
    local st = uinew("UIStroke", { Parent = btn, Color = Theme.accent, Transparency = 0.7, Thickness = 1 })
    local txt = uinew("TextLabel", {
        Parent = btn, BackgroundTransparency = 1, Size = UDim2.new(1, 0, 1, 0), Font = FONT, Text = keyName, TextSize = 14,
        TextColor3 = Theme.accentLight, TextXAlignment = Enum.TextXAlignment.Center, Active = false,
    })
    local listening = false
    local function paint()
        if listening then
            txt.Text = "press a key..."
            tween(st, { Color = Theme.accentLight, Transparency = 0.1 }, 0.12)
            tween(btn, { BackgroundColor3 = Theme.accent, BackgroundTransparency = 0.72 }, 0.12)
        else
            txt.Text = keyName
            tween(st, { Color = Theme.accent, Transparency = 0.7 }, 0.12)
            tween(btn, { BackgroundColor3 = COL.card, BackgroundTransparency = 0.06 }, 0.12)
        end
    end
    bindU(btn.MouseButton1Click, "keybind", function()
        if STATE.listening and STATE.listening.cancel then pcall(STATE.listening.cancel) end
        listening = true
        STATE.listening = {
            cancel = function()
                listening = false
                STATE.listening = nil
                paint()
            end,
            apply = function(name)
                listening = false
                STATE.listening = nil
                keyName = name
                paint()
                if opts.onChange then pcall(opts.onChange, name) end
            end,
        }
        paint()
    end)
    UI.bindAccent(function(a, l)
        txt.TextColor3 = l
        if not listening then st.Color = a end
    end)
    paint()
    return { set = function(name) keyName = name; paint() end, get = function() return keyName end, row = row }
end

-- 44 dp tall rounded button; returns the TextButton and its stroke.
function UI.makeButton(parent, opts)
    local btn = uinew("TextButton", {
        Parent = parent, Size = opts.size or UDim2.fromOffset(124, 44), Position = opts.position or UDim2.fromOffset(0, 0),
        BackgroundColor3 = opts.bg or COL.card, BackgroundTransparency = 0.06, AutoButtonColor = false,
        Text = opts.text or "", Font = FONT, TextSize = opts.textSize or 14, TextColor3 = opts.color or COL.text,
        BorderSizePixel = 0, Active = true, AnchorPoint = opts.anchor or Vector2.new(0, 0),
    })
    if btn == nil then return nil, nil end
    uinew("UICorner", { Parent = btn, CornerRadius = UDim.new(0, 10) })
    local st = uinew("UIStroke", { Parent = btn, Color = opts.strokeColor or COL.white, Transparency = opts.strokeTransparency or 0.86, Thickness = 1 })
    bindU(btn.MouseEnter, "button", function()
        tween(btn, { BackgroundTransparency = 0.0, BackgroundColor3 = opts.hoverBg or Theme.accent, TextColor3 = COL.white }, 0.12)
        tween(st, { Transparency = 0.3, Color = opts.hoverStroke or Theme.accent }, 0.12)
    end)
    bindU(btn.MouseLeave, "button", function()
        tween(btn, { BackgroundTransparency = 0.06, BackgroundColor3 = opts.bg or COL.card, TextColor3 = opts.color or COL.text }, 0.12)
        tween(st, { Transparency = opts.strokeTransparency or 0.86, Color = opts.strokeColor or COL.white }, 0.12)
    end)
    bindU(btn.MouseButton1Click, "button", function()
        if opts.onClick then
            local ok, err = pcall(opts.onClick)
            if not ok then logOnce("button-" .. tostring(opts.text), "button error: " .. tostring(err)) end
        end
    end)
    return btn, st
end

-- Small 44x44 swatch button for color presets.
local function makeSwatch(parent, x, y, rgb, onClick, getCurrent, hasStroke)
    local sw = uinew("TextButton", {
        Parent = parent, Position = UDim2.fromOffset(x, y), Size = UDim2.fromOffset(44, 44), BackgroundColor3 = Color3.fromRGB(rgb[1], rgb[2], rgb[3]),
        AutoButtonColor = false, Text = "", BorderSizePixel = 0, Active = true,
    })
    if sw == nil then return nil end
    uinew("UICorner", { Parent = sw, CornerRadius = UDim.new(1, 0) })
    local st = nil
    if hasStroke then
        st = uinew("UIStroke", { Parent = sw, Color = COL.black, Transparency = 0.7, Thickness = 1 })
    end
    bindU(sw.MouseButton1Click, "swatch", function()
        pcall(onClick)
        UI.applyAccent()
    end)
    bindU(sw.MouseEnter, "swatch", function() tween(sw, { Size = UDim2.fromOffset(48, 48), Position = UDim2.fromOffset(x - 2, y - 2) }, 0.12) end)
    bindU(sw.MouseLeave, "swatch", function() tween(sw, { Size = UDim2.fromOffset(44, 44), Position = UDim2.fromOffset(x, y) }, 0.12) end)
    return { button = sw, stroke = st, rgb = rgb, getCurrent = getCurrent }
end

--============================== UI: BUILD ==============================
function UI.resolveParent()
    if API.gethui then
        local ok, h = pcall(API.gethui)
        if ok and typeof(h) == "Instance" then return h, "gethui" end
    end
    if CoreGui ~= nil then
        local ok, valid = pcall(function()
            local _ = CoreGui.ClassName
            return CoreGui:FindFirstChild("RivalsAimbotUI") ~= nil or CoreGui ~= nil
        end)
        if ok and valid then return CoreGui, "CoreGui" end
    end
    if LocalPlayer ~= nil then
        local ok, pg = pcall(function() return LocalPlayer:FindFirstChildOfClass("PlayerGui") end)
        if ok and pg ~= nil then return pg, "PlayerGui" end
    end
    return nil, "none"
end

function UI.refreshStatus()
    local on = CONFIG.Enabled == true and (not IS_MOBILE or STATE.touchAim == true)
    if UI.statusPill then
        tween(UI.statusPill, { BackgroundColor3 = on and Theme.accent or COL.track, BackgroundTransparency = on and 0.8 or 0.3 }, 0.12)
    end
    if UI.statusLabel then
        UI.statusLabel.Text = on and "ON" or "OFF"
        UI.statusLabel.TextColor3 = on and Theme.accentLight or COL.subtext
    end
    if UI.dockLabel then
        UI.dockLabel.Text = on and "ON" or "OFF"
        UI.dockLabel.TextColor3 = on and Theme.accentLight or COL.subtext
    end
    if UI.aimBtn then
        local a = STATE.touchAim == true
        tween(UI.aimBtn, { BackgroundColor3 = a and Theme.accent or COL.card, BackgroundTransparency = a and 0.12 or 0.1 }, 0.12)
        if UI.aimBtnLabel then
            UI.aimBtnLabel.Text = a and "AIM ON" or "AIM OFF"
            UI.aimBtnLabel.TextColor3 = a and COL.white or COL.text
        end
    end
    if UI.fireBtn then
        local f = STATE.touchFire == true
        tween(UI.fireBtn, { BackgroundColor3 = f and Theme.accent or COL.card, BackgroundTransparency = f and 0.12 or 0.1 }, 0.12)
        if UI.fireBtnLabel then
            UI.fireBtnLabel.Text = f and "FIRE ON" or "FIRE OFF"
            UI.fireBtnLabel.TextColor3 = f and COL.white or COL.text
        end
    end
end

function UI.refreshSwatches()
    if not UI.swatches then return end
    for _, group in ipairs(UI.swatches) do
        local cur = group.current()
        for _, sw in ipairs(group.items) do
            local same = type(cur) == "table" and sw.rgb[1] == cur[1] and sw.rgb[2] == cur[2] and sw.rgb[3] == cur[3]
            if sw.stroke ~= nil then
                tween(sw.stroke, { Color = same and COL.white or COL.black, Transparency = same and 0.0 or 0.7 }, 0.12)
            end
        end
    end
end

function UI.setStatus(text)
    if not UI.configStatus then return end
    UI.configStatus.Text = tostring(text)
    UI.configStatus.TextTransparency = 0.1
    UI.statusToken = (UI.statusToken or 0) + 1
    local token = UI.statusToken
    task.delay(3.5, safe("status-delay", function()
        if not STATE.unloaded and UI.statusToken == token and UI.configStatus ~= nil then
            tween(UI.configStatus, { TextTransparency = 0.35 }, 0.3)
        end
    end))
end

function UI.build()
    if STATE.rebuilding then return end
    STATE.rebuilding = true
    local ok, err = xpcall(UI._build, function(e) return tostring(e) .. "\n" .. debug.traceback() end)
    STATE.rebuilding = false
    if not ok then
        logOnce("uibuild", "UI build failed: " .. tostring(err))
        STATE.uiBuilt = false
        return false
    end
    return true
end

function UI._build()
    refreshColors()
    -- tear down old UI only (never the global connections)
    disconnectList(STATE.uiConns)
    UI.closePopups = {}
    UI.accentBindings = {}
    UI.controls = { toggles = {}, sliders = {}, dropdowns = {}, pickers = {} }
    UI.swatches = {}
    if STATE.listening and STATE.listening.cancel then pcall(STATE.listening.cancel) end
    STATE.listening = nil
    STATE.uiBusy = false
    local old = UI.gui
    UI.gui = nil
    UI.root = nil
    UI.overlayLayer = nil
    if UI.fovDraw ~= nil then
        local d = UI.fovDraw
        UI.fovDraw = nil
        pcall(function() d:Remove() end)
    end
    UI.fovFrame = nil
    UI.floatBtn = nil
    UI.aimBtn, UI.fireBtn, UI.panicBtn = nil, nil, nil
    if old ~= nil then pcall(function() old:Destroy() end) end
    ESP.buildPool("frame", nil) -- dummy parent nil: releases previous slots
    for i = 1, #ESP.slots do espRemoveSlot(ESP.slots[i]) end
    ESP.slots = {}
    ESP.mode = nil

    local parent, parentName = UI.resolveParent()
    if parent == nil then
        logOnce("uiparent", "no GUI parent (gethui/CoreGui/PlayerGui); UI skipped, aimbot keeps running")
        return false
    end

    local gui = uinew("ScreenGui", {
        Name = "RivalsAimbotUI", ResetOnSpawn = false, IgnoreGuiInset = true, DisplayOrder = 999, Enabled = true,
        ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
    })
    if gui == nil then logOnce("guinew", "ScreenGui creation failed"); return false end
    pcall(function() gui.Parent = parent end)
    if gui.Parent == nil and LocalPlayer ~= nil then
        local okP, pg = pcall(function() return LocalPlayer:FindFirstChildOfClass("PlayerGui") end)
        if okP and pg ~= nil then pcall(function() gui.Parent = pg end); parentName = "PlayerGui" end
    end
    if gui.Parent == nil then
        logOnce("guiparent", "could not parent ScreenGui")
        pcall(function() gui:Destroy() end)
        return false
    end
    if API.protect_gui and parentName ~= "PlayerGui" then
        local okP = pcall(API.protect_gui, gui)
        if not okP then logOnce("protectgui", "protect_gui failed; continuing unprotected") end
    end
    UI.gui = gui
    UI.parentName = parentName

    -- overlay layer (screen coordinates, below the window, never blocks input)
    local overlay = uinew("Frame", {
        Parent = gui, Name = "OverlayLayer", BackgroundTransparency = 1, BorderSizePixel = 0, Size = UDim2.fromScale(1, 1),
        Position = UDim2.fromOffset(0, 0), Active = false, ZIndex = 1,
    })
    pcall(function() overlay.Interactable = false end)
    UI.overlayLayer = overlay

    -- choose one renderer for overlays: Drawing (if it fully works) or GUI frames. Never mixed.
    local mode = "frame"
    if API.Drawing ~= nil then
        local okD = xpcall(function()
            UI.buildFovDrawing()
            ESP.buildPool("drawing", nil)
        end, function(e) logOnce("draw", "Drawing setup failed: " .. tostring(e)) end)
        if okD and UI.fovDraw ~= nil and ESP.mode == "drawing" then
            mode = "drawing"
        end
        if mode ~= "drawing" then
            -- discard everything Drawing and rebuild on frames
            if UI.fovDraw ~= nil then pcall(function() UI.fovDraw:Remove() end); UI.fovDraw = nil end
            for i = 1, #ESP.slots do espRemoveSlot(ESP.slots[i]) end
            ESP.slots = {}
            ESP.mode = nil
        end
    end
    UI.drawMode = mode
    STATE.drawMode = mode
    if mode == "frame" then
        UI.buildFovFrame(overlay)
        ESP.buildPool("frame", overlay)
    else
        UI.buildFovFrame(overlay) -- kept hidden as instant fallback if Drawing dies later
    end
    if CONFIG.ESPTargetHighlight then pcall(ESP.initHighlights) end

    -- main holder (unscaled screen position) + UIScale on the window
    local window = uinew("Frame", {
        Parent = gui, Name = "Holder", BackgroundTransparency = 1, Size = UDim2.fromOffset(UI.W, UI.H), Position = UDim2.fromOffset(0, 0),
        Active = false, ZIndex = 10,
    })
    if window == nil then logOnce("window", "window creation failed"); return false end
    local scaleObj = uinew("UIScale", { Parent = window, Scale = 1 })
    local shadow = uinew("Frame", {
        Parent = window, Name = "Shadow", BackgroundColor3 = COL.black, BackgroundTransparency = 0.6, BorderSizePixel = 0,
        Size = UDim2.new(1, 26, 1, 30), Position = UDim2.fromOffset(-13, 6), ZIndex = 9, Active = false,
    })
    if shadow ~= nil then uinew("UICorner", { Parent = shadow, CornerRadius = UDim.new(0, 26) }) end
    local panel = uinew("Frame", {
        Parent = window, Name = "Panel", BackgroundColor3 = Theme.panel, BackgroundTransparency = 0.06, BorderSizePixel = 0,
        Size = UDim2.new(1, 0, 1, 0), Position = UDim2.fromOffset(0, 0), Active = false, ZIndex = 10,
    })
    uinew("UICorner", { Parent = panel, CornerRadius = UDim.new(0, 14) })
    local panelStroke = uinew("UIStroke", { Parent = panel, Color = COL.white, Transparency = 0.78, Thickness = 1, ApplyStrokeMode = Enum.ApplyStrokeMode.Border })
    local panelGrad = uinew("UIGradient", {
        Parent = panelStroke, Rotation = 35,
        Color = ColorSequence.new({ ColorSequenceKeypoint.new(0, Theme.accentLight), ColorSequenceKeypoint.new(0.5, Color3.fromRGB(215, 215, 235)), ColorSequenceKeypoint.new(1, Theme.accentDim) }),
        Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.1), NumberSequenceKeypoint.new(0.5, 0.6), NumberSequenceKeypoint.new(1, 0.3) }),
    })
    UI.holder, UI.window, UI.panel, UI.scaleObj, UI.panelGrad = window, window, panel, scaleObj, panelGrad
    UI.root = window -- popups are parented here so they inherit the UIScale and hide with the holder

    --──────────── Top bar ────────────
    local topbar = uinew("Frame", { Parent = panel, Name = "TopBar", BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 62), Position = UDim2.fromOffset(0, 0), Active = true })
    UI.topbar = topbar
    local logoBar = uinew("Frame", { Parent = topbar, BackgroundColor3 = Theme.accent, BorderSizePixel = 0, Size = UDim2.fromOffset(4, 28), Position = UDim2.fromOffset(14, 17), Active = false })
    uinew("UICorner", { Parent = logoBar, CornerRadius = UDim.new(1, 0) })
    uinew("TextLabel", { Parent = topbar, BackgroundTransparency = 1, Position = UDim2.fromOffset(24, 8), Size = UDim2.fromOffset(150, 26), Font = FONT, Text = "RIVALS", TextSize = 20, TextColor3 = Color3.fromRGB(248, 248, 255), TextXAlignment = Enum.TextXAlignment.Left, Active = false })
    local subtitle = uinew("TextLabel", { Parent = topbar, BackgroundTransparency = 1, Position = UDim2.fromOffset(25, 33), Size = UDim2.fromOffset(120, 16), Font = FONT, Text = "AIMBOT 2.0", TextSize = 10, TextColor3 = Theme.accentLight, TextXAlignment = Enum.TextXAlignment.Left, Active = false })

    local pill = uinew("Frame", { Parent = topbar, AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -176, 0.5, 0), Size = UDim2.fromOffset(60, 28), BackgroundColor3 = Theme.accent, BackgroundTransparency = 0.8, BorderSizePixel = 0, Active = false })
    uinew("UICorner", { Parent = pill, CornerRadius = UDim.new(1, 0) })
    local pillStroke = uinew("UIStroke", { Parent = pill, Color = Theme.accent, Transparency = 0.2, Thickness = 1 })
    local statusDot = uinew("Frame", { Parent = pill, AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.new(0, 8, 0.5, 0), Size = UDim2.fromOffset(7, 7), BackgroundColor3 = Theme.accentLight, BorderSizePixel = 0, Active = false })
    uinew("UICorner", { Parent = statusDot, CornerRadius = UDim.new(1, 0) })
    local statusLabel = uinew("TextLabel", { Parent = pill, BackgroundTransparency = 1, Position = UDim2.fromOffset(19, 0), Size = UDim2.new(1, -22, 1, 0), Font = FONT, Text = "ON", TextSize = 12, TextColor3 = Theme.accentLight, TextXAlignment = Enum.TextXAlignment.Left, Active = false })
    UI.statusPill, UI.statusPillStroke, UI.statusDot, UI.statusLabel = pill, pillStroke, statusDot, statusLabel

    -- 44x44 top buttons; PANIC is always visible (mobile has no End key)
    local function topButton(text, rightOff, onClick, danger, w)
        local bw = w or 44
        local b = uinew("TextButton", {
            Parent = topbar, AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -rightOff, 0.5, 0), Size = UDim2.fromOffset(bw, 44),
            BackgroundColor3 = COL.card, BackgroundTransparency = 0.06, AutoButtonColor = false,
            Text = text, Font = FONT, TextSize = (w and 12) or 18, TextColor3 = danger and COL.danger or COL.text, BorderSizePixel = 0, Active = true,
        })
        if b == nil then return nil end
        uinew("UICorner", { Parent = b, CornerRadius = UDim.new(0, 10) })
        local st = uinew("UIStroke", { Parent = b, Color = COL.white, Transparency = 0.86, Thickness = 1 })
        bindU(b.MouseEnter, "topbtn", function()
            tween(b, { BackgroundColor3 = danger and COL.danger or Theme.accent, BackgroundTransparency = 0.0, TextColor3 = COL.white }, 0.12)
            tween(st, { Transparency = 0.3 }, 0.12)
        end)
        bindU(b.MouseLeave, "topbtn", function()
            tween(b, { BackgroundColor3 = COL.card, BackgroundTransparency = 0.06, TextColor3 = danger and COL.danger or COL.text }, 0.12)
            tween(st, { Transparency = 0.86 }, 0.12)
        end)
        bindU(b.MouseButton1Click, "topbtn", function() pcall(onClick) end)
        return b
    end
    local closeBtn = topButton("X", 8, function() UI.setOpen(false) end, true, nil)
    local minBtn = topButton("—", 56, function() UI.setMinimized(true) end, false, nil)
    local panicBtn = topButton("PANIC", 104, function() pcall(INIT.unload) end, true, 70)
    UI.panicTopBtn = panicBtn
    if closeBtn == nil or minBtn == nil or panicBtn == nil then logOnce("topbar", "top bar buttons incomplete") end

    UI.bindAccent(function(a, l, d)
        logoBar.BackgroundColor3 = a
        subtitle.TextColor3 = l
        statusDot.BackgroundColor3 = l
        pcall(function()
            panelGrad.Color = ColorSequence.new({ ColorSequenceKeypoint.new(0, l), ColorSequenceKeypoint.new(0.5, Color3.fromRGB(215, 215, 235)), ColorSequenceKeypoint.new(1, d) })
        end)
    end)

    -- drag with one finger or mouse; clamped inside the visible area
    local dragActive = false
    local dragStartX, dragStartY, dragBaseX, dragBaseY = 0, 0, 0, 0
    local function dragBegin(input)
        if input == nil or input.Position == nil then return end
        dragActive = true
        STATE.uiBusy = true
        dragStartX, dragStartY = input.Position.X, input.Position.Y
        dragBaseX, dragBaseY = UI.posX, UI.posY
    end
    bindU(topbar.InputBegan, "drag", function(input)
        local tt = input.UserInputType
        if tt == Enum.UserInputType.MouseButton1 or tt == Enum.UserInputType.Touch then dragBegin(input) end
    end)
    bindU(UserInputService and UserInputService.InputChanged, "drag", function(input)
        if not dragActive or input == nil or input.Position == nil then return end
        local tt = input.UserInputType
        if tt ~= Enum.UserInputType.MouseMovement and tt ~= Enum.UserInputType.Touch then return end
        UI.setWindowPos(dragBaseX + (input.Position.X - dragStartX), dragBaseY + (input.Position.Y - dragStartY))
    end)
    local function dragEnd()
        if dragActive then
            dragActive = false
            STATE.uiBusy = false
        end
    end
    bindU(UserInputService and UserInputService.InputEnded, "drag", function(input)
        if input == nil then return end
        local tt = input.UserInputType
        if tt == Enum.UserInputType.MouseButton1 or tt == Enum.UserInputType.Touch then dragEnd() end
    end)

    --──────────── Tabs ────────────
    local tabBar = uinew("Frame", { Parent = panel, BackgroundColor3 = COL.card, BackgroundTransparency = 0.05, BorderSizePixel = 0, Position = UDim2.fromOffset(14, 66), Size = UDim2.new(1, -28, 0, 52), Active = false })
    uinew("UICorner", { Parent = tabBar, CornerRadius = UDim.new(0, 12) })
    local content = uinew("Frame", { Parent = panel, BackgroundTransparency = 1, Position = UDim2.fromOffset(0, 124), Size = UDim2.new(1, 0, 1, -130), Active = false })
    UI.content = content

    local tabNames = { "Aimbot", "Visuals", "Config" }
    local tabButtons, pages = {}, {}
    local function makePage(i)
        local page = uinew("ScrollingFrame", {
            Parent = content, Name = "Page" .. tostring(i), BackgroundTransparency = 1, BorderSizePixel = 0, Position = UDim2.fromOffset(0, 0),
            Size = UDim2.new(1, 0, 1, 0), CanvasSize = UDim2.new(0, 0, 0, 0), AutomaticCanvasSize = Enum.AutomaticSize.Y,
            ScrollingDirection = Enum.ScrollingDirection.Y, ScrollBarThickness = 3, ScrollBarImageColor3 = Theme.accent, ScrollBarImageTransparency = 0.25,
            Visible = (i == 1), Active = true, ClipsDescendants = true,
        })
        if page == nil then return nil end
        uinew("UIPadding", { Parent = page, PaddingLeft = UDim.new(0, 14), PaddingRight = UDim.new(0, 12), PaddingTop = UDim.new(0, 2), PaddingBottom = UDim.new(0, 18) })
        uinew("UIListLayout", { Parent = page, FillDirection = Enum.FillDirection.Vertical, SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 8), HorizontalAlignment = Enum.HorizontalAlignment.Left })
        return page
    end
    local tabW = (UI.W - 28 - 8 - 8) / 3
    local function selectTab(i)
        for _, fn in ipairs(UI.closePopups) do pcall(fn) end
        for j = 1, #tabButtons do
            local tb, pg = tabButtons[j], pages[j]
            local sel = j == i
            if pg ~= nil then pg.Visible = sel end
            if tb ~= nil then
                tween(tb, {
                    BackgroundColor3 = sel and Theme.accent or COL.card,
                    BackgroundTransparency = sel and 0.78 or 1,
                    TextColor3 = sel and COL.white or COL.subtext,
                }, 0.12)
            end
        end
    end
    for i, name in ipairs(tabNames) do
        local tb = uinew("TextButton", {
            Parent = tabBar, Position = UDim2.fromOffset(4 + (i - 1) * (tabW + 4), 4), Size = UDim2.fromOffset(tabW, 44),
            BackgroundColor3 = COL.card, BackgroundTransparency = 1, AutoButtonColor = false, Text = name, Font = FONT,
            TextSize = 15, TextColor3 = COL.subtext, BorderSizePixel = 0, Active = true,
        })
        if tb ~= nil then
            uinew("UICorner", { Parent = tb, CornerRadius = UDim.new(0, 9) })
            tabButtons[i] = tb
            pages[i] = makePage(i)
            bindU(tb.MouseButton1Click, "tab", function() selectTab(i) end)
        end
    end
    UI.pages = pages
    UI.bindAccent(function(a, l)
        for j = 1, #tabButtons do
            local tb, pg = tabButtons[j], pages[j]
            if tb ~= nil and pg ~= nil and pg.Visible then
                tb.BackgroundColor3 = a
                tb.TextColor3 = COL.white
            end
        end
        for _, pg in ipairs(pages) do
            if pg ~= nil then pcall(function() pg.ScrollBarImageColor3 = a end) end
        end
    end)

    local orders = {}
    local function add(page, inst)
        if page == nil or inst == nil then return nil end
        orders[page] = (orders[page] or 0) + 1
        pcall(function() inst.LayoutOrder = orders[page] end)
        return inst
    end
    local function section(page, text) return add(page, UI.sectionLabel(page, text)) end
    local function grid(page, rows)
        local g = uinew("Frame", { Parent = page, Size = UDim2.new(1, 0, 0, rows * 44 + math.max(0, rows - 1) * 8), BackgroundTransparency = 1, Active = false })
        if g == nil then return nil end
        uinew("UIGridLayout", {
            Parent = g, CellSize = UDim2.new(0.5, -4, 0, 44), CellPadding = UDim2.fromOffset(8, 8),
            FillDirection = Enum.FillDirection.Horizontal, SortOrder = Enum.SortOrder.LayoutOrder, HorizontalAlignment = Enum.HorizontalAlignment.Left,
        })
        add(page, g)
        return g
    end
    local gorders = {}
    local function gorder(g, n)
        gorders[g] = (gorders[g] or 0) + 1
        return gorders[g]
    end
    local function addToggle(g, key, label, onChange)
        local w = UI.makeToggle(g, {
            label = label, value = CONFIG[key] == true,
            onChange = function(v) if onChange then onChange(v) else CONFIG[key] = v end end,
        })
        if w.card ~= nil then pcall(function() w.card.LayoutOrder = gorder(g) end) end
        UI.controls.toggles[key] = w
        return w
    end
    local function addSlider(page, key, label, format, onChange)
        local r = RANGES[key]
        local w = UI.makeSlider(page, {
            label = label, value = CONFIG[key], min = r[1], max = r[2], step = r[3], precision = r[4], format = format,
            onChange = function(v) if onChange then onChange(v) else CONFIG[key] = v end end,
        })
        UI.controls.sliders[key] = w
        add(page, w.row)
        return w
    end
    local function addDropdown(page, key, label, options, onChange)
        local w = UI.makeDropdown(page, { label = label, options = options, value = CONFIG[key], onChange = function(v) if onChange then onChange(v) else CONFIG[key] = v end end })
        UI.controls.dropdowns[key] = w
        add(page, w.row)
        return w
    end

    --──────────── Page 1: Aimbot ────────────
    local pageA = pages[1]
    if pageA ~= nil then
        section(pageA, "AIMBOT")
        local gA = grid(pageA, 3)
        if gA ~= nil then
            addToggle(gA, "Enabled", "Enabled", function(v)
                CONFIG.Enabled = v
                STATE.target = nil; STATE.targetUser = nil; STATE.lastFire = 0; STATE.camPointDirty = true; STATE.fireWarned = false
                UI.refreshStatus()
            end)
            addToggle(gA, "SilentAim", "Silent Aim", function(v)
                CONFIG.SilentAim = v
                STATE.camPoint = nil; STATE.camBase = nil; STATE.camPointDirty = true; STATE.camAngle = 180; STATE.lastFire = 0; STATE.fireWarned = false
            end)
            addToggle(gA, "AutoFire", "Auto Fire", function(v) CONFIG.AutoFire = v; STATE.lastFire = 0; STATE.fireWarned = false end)
            addToggle(gA, "VisibleCheck", "Visible Check", function(v) CONFIG.VisibleCheck = v; STATE.targetUser = nil; STATE.camPointDirty = true end)
            addToggle(gA, "TeamCheck", "Team Check", function(v) CONFIG.TeamCheck = v; STATE.targetUser = nil; STATE.camPointDirty = true; STATE.espDirty = true end)
        end
        section(pageA, "TARGETING")
        addSlider(pageA, "FOV", "FOV", function(v) return string.format("%d px", v) end, function(v) CONFIG.FOV = v; STATE.fovDirty = true; UI.updateFov() end)
        addSlider(pageA, "HeadChance", "Head Chance", function(v) return string.format("%d%%", v) end)
        addSlider(pageA, "Smoothness", "Smoothness", function(v) return string.format("%d / 10", v) end)
        addSlider(pageA, "ReactionMs", "Reaction", function(v) return string.format("%d ms", v) end)
        addSlider(pageA, "MissChance", "Miss Chance", function(v) return string.format("%.1f%%", v) end)
        addSlider(pageA, "FireDelay", "Fire Delay", function(v) return string.format("%.2f s", v) end)
        addDropdown(pageA, "Priority", "Priority", { "Crosshair", "Distance" }, function(v) CONFIG.Priority = v; STATE.targetUser = nil end)

        section(pageA, "FOV CIRCLE")
        local gF = grid(pageA, 1)
        if gF ~= nil then addToggle(gF, "ShowFOV", "Show FOV", function(v) CONFIG.ShowFOV = v; STATE.fovDirty = true; UI.updateFov() end) end
        local gF2 = grid(pageA, 1)
        if gF2 ~= nil then addToggle(gF2, "FOVFollow", "FOV follows aimbot", function(v) CONFIG.FOVFollow = v; STATE.fovDirty = true; UI.updateFov() end) end
        addSlider(pageA, "FOVRadius", "FOV Radius (manual)", function(v) return string.format("%d px", v) end, function(v) CONFIG.FOVRadius = v; STATE.fovDirty = true; UI.updateFov() end)

        if IS_MOBILE then
            section(pageA, "MOBILE INPUT")
            local gM = grid(pageA, 1)
            if gM ~= nil then
                addToggle(gM, "TouchFireZone", "Touch Zone Fire", function(v) CONFIG.TouchFireZone = v end)
            end
            addDropdown(pageA, "TouchZone", "Fire Zone", TOUCH_ZONES, function(v) CONFIG.TouchZone = v end)
        end
    end

    --──────────── Page 2: Visuals ────────────
    local pageV = pages[2]
    if pageV ~= nil then
        section(pageV, "ESP")
        local gV = grid(pageV, 4)
        if gV ~= nil then
            addToggle(gV, "ESP", "ESP", function(v) CONFIG.ESP = v; STATE.espDirty = true end)
            addToggle(gV, "ESPBoxes", "Boxes", function(v) CONFIG.ESPBoxes = v end)
            addToggle(gV, "ESPNames", "Names", function(v) CONFIG.ESPNames = v end)
            addToggle(gV, "ESPHealth", "Health Bar", function(v) CONFIG.ESPHealth = v end)
            addToggle(gV, "ESPSnaplines", "Snaplines", function(v) CONFIG.ESPSnaplines = v end)
            addToggle(gV, "ESPTargetHighlight", "Target Highlight", function(v)
                CONFIG.ESPTargetHighlight = v
                if v then pcall(ESP.initHighlights) else
                    if ESP.hlCount == 0 then pcall(ESP.initHighlights) end
                end
                if not v then
                    for i = 1, #ESP.hlPool do local h = ESP.hlPool[i]; if h ~= nil then pcall(function() h.Adornee = nil end) end end
                    ESP.hlUsed = 0
                end
            end)
            addToggle(gV, "ESPVisibleCheck", "Visible Check (dim)", function(v) CONFIG.ESPVisibleCheck = v end)
        end
        addSlider(pageV, "ESPMaxDistance", "Max Distance", function(v) return string.format("%d studs", v) end)
        addSlider(pageV, "ESPHz", "ESP Update", function(v) return string.format("%d Hz", v) end, function(v)
            CONFIG.ESPHz = v
            if ESP.loopAwake ~= nil then task.spawn(ESP.loopAwake) end
        end)

        section(pageV, "COLORS")
        local function swatchRow(cfgKey, presets)
            local row = uinew("Frame", { Parent = pageV, Size = UDim2.new(1, 0, 0, 44), BackgroundTransparency = 1, Active = false })
            if row == nil then return end
            local items = {}
            for i, rgb in ipairs(presets) do
                local sw = makeSwatch(row, (i - 1) * 50, 0, rgb, function() CONFIG[cfgKey] = { rgb[1], rgb[2], rgb[3] } end, nil, true)
                if sw ~= nil then table.insert(items, sw) end
            end
            table.insert(UI.swatches, { items = items, current = function() return CONFIG[cfgKey] end })
            add(pageV, row)
        end
        add(pageV, UI.sectionLabel(pageV, "Accent"))
        swatchRow("Accent", ACCENT_PRESETS)
        add(pageV, UI.sectionLabel(pageV, "Enemy"))
        swatchRow("EnemyColor", ENEMY_COLOR_PRESETS)
        add(pageV, UI.sectionLabel(pageV, "Ally"))
        swatchRow("AllyColor", ALLY_COLOR_PRESETS)
        add(pageV, UI.sectionLabel(pageV, "NPC"))
        swatchRow("NpcColor", NPC_COLOR_PRESETS)
    end

    --──────────── Page 3: Config ────────────
    local pageC = pages[3]
    if pageC ~= nil then
        section(pageC, "CONFIG")
        local btnRow = uinew("Frame", { Parent = pageC, Size = UDim2.new(1, 0, 0, 44), BackgroundTransparency = 1, Active = false })
        if btnRow ~= nil then
            local bw = (UI.W - 28 - 28 - 16) / 3
            UI.makeButton(btnRow, { text = "Save", size = UDim2.fromOffset(bw, 44), position = UDim2.fromOffset(0, 0), onClick = function() CONFIG_IO.save() end })
            UI.makeButton(btnRow, { text = "Load", size = UDim2.fromOffset(bw, 44), position = UDim2.fromOffset(bw + 8, 0), onClick = function() CONFIG_IO.load() end })
            UI.makeButton(btnRow, { text = "Reset", size = UDim2.fromOffset(bw, 44), position = UDim2.fromOffset((bw + 8) * 2, 0), onClick = function() CONFIG_IO.reset() end })
            add(pageC, btnRow)
        end
        local status = uinew("TextLabel", { Parent = pageC, BackgroundColor3 = COL.card, BackgroundTransparency = 0.06, Size = UDim2.new(1, 0, 0, 34), Font = FONT, Text = "config: ready", TextSize = 13, TextColor3 = Theme.subtext, TextXAlignment = Enum.TextXAlignment.Left, TextTransparency = 0.15, Active = false })
        if status ~= nil then
            uinew("UICorner", { Parent = status, CornerRadius = UDim.new(0, 9) })
            uinew("UIPadding", { Parent = status, PaddingLeft = UDim.new(0, 12) })
        end
        UI.configStatus = status
        add(pageC, status)

        section(pageC, "BALLISTICS")
        local gB = grid(pageC, 1)
        if gB ~= nil then
            addToggle(gB, "Hitscan", "Hitscan", function(v) CONFIG.Hitscan = v; STATE.camPointDirty = true end)
        end
        addSlider(pageC, "BulletSpeed", "Bullet Speed", function(v) return string.format("%d st/s", v) end, function(v) CONFIG.BulletSpeed = v; STATE.camPointDirty = true end)

        section(pageC, "KEYBINDS")
        local kbDefs = {
            { key = "Toggle", label = "Toggle Aimbot" },
            { key = "UI", label = "Toggle UI" },
            { key = "Mode", label = "Silent / Camera" },
            { key = "Panic", label = "Panic (unload)" },
        }
        if IS_MOBILE then
            local note = uinew("TextLabel", { Parent = pageC, BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 34), Font = FONT, Text = "Touch mode: use the AIM / FIRE / PANIC buttons on screen. PC keybinds stay stored for desktop sessions.", TextSize = 12, TextColor3 = COL.subtext, TextWrapped = true, TextXAlignment = Enum.TextXAlignment.Left, Active = false })
            add(pageC, note)
            for _, def in ipairs(kbDefs) do
                local row = uinew("Frame", { Parent = pageC, Size = UDim2.new(1, 0, 0, 44), BackgroundTransparency = 1, Active = false })
                if row ~= nil then
                    uinew("TextLabel", { Parent = row, BackgroundTransparency = 1, Size = UDim2.new(0.55, 0, 1, 0), Font = FONT, Text = def.label, TextSize = 14, TextColor3 = COL.text, TextXAlignment = Enum.TextXAlignment.Left, Active = false })
                    local pill = uinew("Frame", { Parent = row, AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -2, 0.5, 0), Size = UDim2.fromOffset(96, 36), BackgroundColor3 = COL.card, BackgroundTransparency = 0.06, Active = false })
                    if pill ~= nil then
                        uinew("UICorner", { Parent = pill, CornerRadius = UDim.new(0, 9) })
                        uinew("UIStroke", { Parent = pill, Color = Theme.accent, Transparency = 0.6, Thickness = 1 })
                        uinew("TextLabel", { Parent = pill, BackgroundTransparency = 1, Size = UDim2.new(1, 0, 1, 0), Font = FONT, Text = "Touch", TextSize = 14, TextColor3 = Theme.accentLight, TextXAlignment = Enum.TextXAlignment.Center, Active = false })
                    end
                    add(pageC, row)
                end
            end
        else
            for _, def in ipairs(kbDefs) do
                local w = UI.makeKeybind(pageC, {
                    label = def.label, value = CONFIG.Keys[def.key],
                    onChange = function(name) CONFIG.Keys[def.key] = name end,
                })
                UI.controls.pickers[def.key] = w
                add(pageC, w.row)
            end
        end
    end

    --──────────── Dock (minimized) ────────────
    local dock = uinew("Frame", {
        Parent = gui, Name = "Dock", Visible = false, BackgroundColor3 = Theme.panel, BackgroundTransparency = 0.06, BorderSizePixel = 0,
        Size = UDim2.fromOffset(212, 54), Position = UDim2.fromOffset(0, 0), ZIndex = 30, Active = true,
    })
    if dock ~= nil then
        uinew("UICorner", { Parent = dock, CornerRadius = UDim.new(0, 14) })
        local dockStroke = uinew("UIStroke", { Parent = dock, Color = Theme.accent, Transparency = 0.4, Thickness = 1 })
        local dockDot = uinew("Frame", { Parent = dock, AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.fromOffset(14, 27), Size = UDim2.fromOffset(9, 9), BackgroundColor3 = Theme.accentLight, BorderSizePixel = 0, Active = false })
        if dockDot ~= nil then uinew("UICorner", { Parent = dockDot, CornerRadius = UDim.new(1, 0) }) end
        uinew("TextLabel", { Parent = dock, BackgroundTransparency = 1, Position = UDim2.fromOffset(29, 0), Size = UDim2.fromOffset(96, 54), Font = FONT, Text = "AIMBOT", TextSize = 13, TextColor3 = COL.text, TextXAlignment = Enum.TextXAlignment.Left, Active = false })
        local dockLabel = uinew("TextLabel", { Parent = dock, BackgroundTransparency = 1, Position = UDim2.fromOffset(112, 0), Size = UDim2.fromOffset(34, 54), Font = FONT, Text = "ON", TextSize = 13, TextColor3 = Theme.accentLight, TextXAlignment = Enum.TextXAlignment.Left, Active = false })
        local dockOpen, dockOpenStroke = UI.makeButton(dock, {
            text = "OPEN", size = UDim2.fromOffset(56, 44), position = UDim2.fromOffset(150, 5), textSize = 12,
        })
        if dockOpen ~= nil then
            bindU(dockOpen.MouseButton1Click, "dock-open", function() UI.setMinimized(false) end)
        end
        UI.bindAccent(function(a, l)
            dockStroke.Color = a
            dockDot.BackgroundColor3 = l
            dockLabel.TextColor3 = l
            if dockOpenStroke ~= nil then dockOpenStroke.Color = a end
        end)
        bindU(dock.InputBegan, "dockdrag", function(input)
            local tt = input.UserInputType
            if tt == Enum.UserInputType.MouseButton1 or tt == Enum.UserInputType.Touch then dragBegin(input) end
        end)
        bindU(dock.MouseEnter, "dockhover", function() tween(dock, { BackgroundTransparency = 0.0 }, 0.12) end)
        bindU(dock.MouseLeave, "dockhover", function() tween(dock, { BackgroundTransparency = 0.06 }, 0.12) end)
        UI.dock, UI.dockStroke, UI.dockDot, UI.dockLabel = dock, dockStroke, dockDot, dockLabel
    end

    --──────────── Floating 56x56 button (open/close UI without keyboard) ────────────
    local fab = uinew("TextButton", {
        Parent = gui, Name = "FloatButton", Size = UDim2.fromOffset(56, 56), Position = UDim2.fromOffset(0, 0), BackgroundColor3 = Theme.accent,
        BackgroundTransparency = 0.1, AutoButtonColor = false, Text = "", BorderSizePixel = 0, ZIndex = 40, Active = true,
    })
    if fab ~= nil then
        uinew("UICorner", { Parent = fab, CornerRadius = UDim.new(1, 0) })
        local fabStroke = uinew("UIStroke", { Parent = fab, Color = Theme.accentLight, Transparency = 0.2, Thickness = 1.5 })
        uinew("TextLabel", { Parent = fab, BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), Font = FONT, Text = "R", TextSize = 22, TextColor3 = COL.white, TextXAlignment = Enum.TextXAlignment.Center, TextYAlignment = Enum.TextYAlignment.Center, Active = false, ZIndex = 41 })
        bindU(fab.MouseButton1Click, "fab", function() UI.toggleFloating() end)
        bindU(fab.MouseEnter, "fabhover", function() tween(fab, { BackgroundTransparency = 0.0, Size = UDim2.fromOffset(60, 60) }, 0.12) end)
        bindU(fab.MouseLeave, "fabhover", function() tween(fab, { BackgroundTransparency = 0.1, Size = UDim2.fromOffset(56, 56) }, 0.12) end)
        UI.bindAccent(function(a, l)
            fab.BackgroundColor3 = a
            fabStroke.Color = l
        end)
        UI.floatBtn = fab
    end

    --──────────── Mobile on-screen controls (AIM / FIRE / PANIC) ────────────
    if IS_MOBILE then
        local function ctrlButton(name, text, onClick, danger)
            local b = uinew("TextButton", {
                Parent = gui, Name = name, Size = UDim2.fromOffset(72, 56), Position = UDim2.fromOffset(0, 0), BackgroundColor3 = COL.card,
                BackgroundTransparency = 0.08, AutoButtonColor = false, Text = "", BorderSizePixel = 0, ZIndex = 45, Active = true,
            })
            if b == nil then return nil, nil end
            uinew("UICorner", { Parent = b, CornerRadius = UDim.new(0, 16) })
            local st = uinew("UIStroke", { Parent = b, Color = danger and COL.danger or Theme.accent, Transparency = 0.35, Thickness = 1.5 })
            local lbl = uinew("TextLabel", { Parent = b, BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), Font = FONT, Text = text, TextSize = 13, TextColor3 = COL.text, TextXAlignment = Enum.TextXAlignment.Center, TextYAlignment = Enum.TextYAlignment.Center, Active = false, ZIndex = 46 })
            bindU(b.MouseButton1Click, "ctrl", function()
                pcall(onClick)
                UI.refreshStatus()
            end)
            bindU(b.MouseEnter, "ctrlhover", function() tween(st, { Transparency = 0.0 }, 0.12) end)
            bindU(b.MouseLeave, "ctrlhover", function() tween(st, { Transparency = 0.35 }, 0.12) end)
            return b, lbl
        end
        UI.aimBtn, UI.aimBtnLabel = ctrlButton("AimButton", STATE.touchAim and "AIM ON" or "AIM OFF", function()
            STATE.touchAim = not STATE.touchAim
            STATE.target = nil; STATE.targetUser = nil; STATE.camPointDirty = true; STATE.lastFire = 0
        end, false)
        UI.fireBtn, UI.fireBtnLabel = ctrlButton("FireButton", STATE.touchFire and "FIRE ON" or "FIRE OFF", function()
            STATE.touchFire = not STATE.touchFire
        end, false)
        UI.panicBtn, UI.panicBtnLabel = ctrlButton("PanicButton", "PANIC", function() INIT.unload() end, true)
    end

    STATE.uiBuilt = true
    UI.visible = true
    UI.minimized = false
    UI.attachGuiHooks()
    selectTab(1)
    UI.applyAccent()
    UI.layout(true)
    UI.applyWindowVisibility()
    UI.refreshStatus()
    UI.refreshSwatches()
    return true
end

--============================== UI: LAYOUT / OVERLAYS ==============================
function UI.readInsets()
    local l, t, r, b = 0, 0, 0, 0
    if GuiService then
        local ok, a, c = pcall(function() return GuiService:GetGuiInset() end)
        if ok then
            -- modern API: (topLeft Vector2, bottomRight Vector2); legacy: four numbers
            if typeof(a) == "Vector2" then
                l, t = a.X, a.Y
                if typeof(c) == "Vector2" then r, b = c.X, c.Y end
            elseif type(a) == "number" then
                l, t = a, (type(c) == "number" and c) or 0
            end
        end
    end
    STATE.insetL, STATE.insetT, STATE.insetR, STATE.insetB = l, t, r, b
end

function UI.computeScale()
    local vpW, vpH = STATE.vpW, STATE.vpH
    local s = vpW / 520
    local sy = vpH / 760
    if sy < s then s = sy end
    return clamp(s, 0.55, 1.0)
end

function UI.setWindowPos(x, y)
    local s = UI.scale or 1
    local w = UI.W * s
    local h = UI.H * s
    local top = STATE.insetT
    local maxX = STATE.vpW - w
    if maxX < 0 then maxX = 0 end
    local maxY = STATE.vpH - h
    if maxY < top then maxY = top end
    x = clamp(x, 0, maxX)
    y = clamp(y, top, maxY)
    UI.posX, UI.posY = x, y
    local target = UI.minimized and UI.dock or UI.window
    if target ~= nil then
        pcall(function() target.Position = UDim2.fromOffset(math.floor(x), math.floor(y)) end)
    end
end

-- Recompute viewport metrics, window scale and positions. Cheap; called on build and viewport changes.
function UI.layout(initial)
    local camera = Workspace.CurrentCamera
    local vpW, vpH = STATE.vpW, STATE.vpH
    if camera ~= nil then
        local ok, v = pcall(function() return camera.ViewportSize end)
        if ok and v ~= nil then vpW, vpH = v.X, v.Y end
    end
    if vpW == nil or vpW < 64 then vpW = 1280 end
    if vpH == nil or vpH < 64 then vpH = 720 end
    STATE.vpW, STATE.vpH = vpW, vpH
    STATE.centerX, STATE.centerY = vpW * 0.5, vpH * 0.5
    UI.readInsets()
    local s = UI.computeScale()
    UI.scale, UI.lastScale = s, s
    if UI.scaleObj ~= nil then pcall(function() UI.scaleObj.Scale = s end) end
    local w, h = UI.W * s, UI.H * s
    if initial or UI.posX == nil then
        UI.posX = clamp((vpW - w) * 0.5, 0, math.max(0, vpW - w))
        UI.posY = STATE.insetT + clamp(((vpH - STATE.insetT) - h) * 0.5, 0, math.max(0, (vpH - STATE.insetT) - h))
    end
    UI.setWindowPos(UI.posX, UI.posY)
    if UI.dock ~= nil then
        local d = UI.dock
        if not UI.minimized and UI.visible then
            pcall(function() d.Position = UDim2.fromOffset(math.floor(UI.posX), math.floor(UI.posY)) end)
        end
    end
    if UI.floatBtn ~= nil then
        local ok = pcall(function() UI.floatBtn.Position = UDim2.fromOffset(vpW - 56 - 12, STATE.insetT + 64) end)
        if not ok then logOnce("fabpos", "FAB position failed") end
    end
    if IS_MOBILE then
        local x = 12
        local bottom = vpH - 14
        if UI.fireBtn ~= nil then pcall(function() UI.fireBtn.Position = UDim2.fromOffset(x, bottom - 56) end) end
        if UI.aimBtn ~= nil then pcall(function() UI.aimBtn.Position = UDim2.fromOffset(x, bottom - 56 * 2 - 10) end) end
        if UI.panicBtn ~= nil then pcall(function() UI.panicBtn.Position = UDim2.fromOffset(x, bottom - 56 * 3 - 20) end) end
    end
    STATE.espDirty = true
    UI.updateFov()
end

function UI.updateFov()
    STATE.fovDirty = false
    local r = CONFIG.FOV
    if CONFIG.FOVFollow == false then r = CONFIG.FOVRadius end
    r = clamp(r, 10, 600)
    STATE.fovRadius = r
    local show = CONFIG.ShowFOV == true and not STATE.unloaded and not STATE.fatal
    local drawing = UI.drawMode == "drawing"
    if UI.fovDraw ~= nil then
        local ok = pcall(function()
            UI.fovDraw.Position = Vector2.new(STATE.centerX, STATE.centerY)
            UI.fovDraw.Radius = r
            UI.fovDraw.Color = Theme.accent
            UI.fovDraw.Transparency = 0.35
            UI.fovDraw.Visible = show and drawing
        end)
        if not ok and drawing then
            logOnce("fovdraw", "Drawing circle failed at runtime; switching FOV + ESP to GUI frames")
            pcall(function() UI.fovDraw:Remove() end)
            UI.fovDraw = nil
            UI.drawMode = "frame"
            STATE.drawMode = "frame"
            UI.drawMode = "frame"
            for i = 1, #ESP.slots do espRemoveSlot(ESP.slots[i]) end
            ESP.slots = {}
            ESP.mode = nil
            local okP = pcall(function() ESP.buildPool("frame", UI.overlayLayer) end)
            if not okP then logOnce("espframes", "frame ESP pool unavailable") end
            drawing = false
        end
    end
    if UI.fovFrame ~= nil then
        pcall(function()
            UI.fovFrame.Position = UDim2.fromOffset(STATE.centerX, STATE.centerY)
            UI.fovFrame.Size = UDim2.fromOffset(r * 2, r * 2)
            UI.fovFrame.Visible = show and not drawing
            if UI.fovStroke ~= nil then
                UI.fovStroke.Color = Theme.accent
                UI.fovStroke.Thickness = 1.5
                UI.fovStroke.Transparency = 0.55
            end
        end)
    end
end

function UI.buildFovDrawing()
    if API.Drawing == nil then return false end
    local ok, c = pcall(function() return API.Drawing.new("Circle") end)
    if not ok or c == nil then return false end
    local ok2 = pcall(function()
        c.Thickness = 1.5
        c.Filled = false
        c.NumSides = 48
        c.Color = Theme.accent
        c.Transparency = 0.35
        c.Visible = false
        c.Position = Vector2.new(STATE.centerX, STATE.centerY)
        c.Radius = CONFIG.FOV
    end)
    if not ok2 then pcall(function() c:Remove() end); return false end
    UI.fovDraw = c
    return true
end

function UI.buildFovFrame(overlay)
    if overlay == nil then return nil end
    local f = uinew("Frame", {
        Parent = overlay, Name = "FovCircle", BackgroundTransparency = 1, BorderSizePixel = 0, AnchorPoint = Vector2.new(0.5, 0.5),
        Position = UDim2.fromOffset(STATE.centerX, STATE.centerY), Size = UDim2.fromOffset(240, 240), Visible = false, Active = false, ZIndex = 2,
    })
    if f == nil then return nil end
    uinew("UICorner", { Parent = f, CornerRadius = UDim.new(1, 0) })
    local st = uinew("UIStroke", { Parent = f, Color = Theme.accent, Thickness = 1.5, Transparency = 0.55, ApplyStrokeMode = Enum.ApplyStrokeMode.Border })
    pcall(function() f.Interactable = false end)
    UI.fovFrame, UI.fovStroke = f, st
    return f
end

function UI.applyWindowVisibility()
    local open = UI.visible == true and STATE.uiBuilt == true and UI.gui ~= nil and UI.gui.Parent ~= nil
    local shown = open and not UI.minimized
    if UI.window ~= nil then pcall(function() UI.window.Visible = shown end) end
    if UI.dock ~= nil then pcall(function() UI.dock.Visible = open and UI.minimized == true end) end
    local target = UI.minimized and UI.dock or UI.window
    if target ~= nil and UI.posX ~= nil then
        pcall(function() target.Position = UDim2.fromOffset(math.floor(UI.posX), math.floor(UI.posY)) end)
    end
    if not shown then
        for _, fn in ipairs(UI.closePopups) do pcall(fn) end
        if STATE.listening and STATE.listening.cancel then pcall(STATE.listening.cancel) end
    end
end

function UI.setOpen(v)
    UI.visible = v == true
    if UI.visible then UI.minimized = false end
    UI.applyWindowVisibility()
end

function UI.setMinimized(v)
    UI.minimized = v == true
    if UI.minimized then UI.visible = true end
    UI.applyWindowVisibility()
end

function UI.toggleFloating()
    if STATE.uiBuilt ~= true or UI.gui == nil then
        UI.recreateNow()
        return
    end
    local shown = UI.visible == true and UI.minimized ~= true
    if shown then
        UI.setMinimized(true)
    else
        UI.setOpen(true)
    end
end

function UI.updatePulse(now)
    local k = 0.5 + 0.5 * math.sin(now * 4.5)
    local tr = 0.08 + k * 0.5
    if UI.statusDot ~= nil then UI.statusDot.BackgroundTransparency = tr end
    if UI.dockDot ~= nil then UI.dockDot.BackgroundTransparency = tr end
end

--============================== UI: REBUILD ON RESPAWN/DESTROY ==============================
function UI.attachGuiHooks()
    local gui = UI.gui
    if gui == nil then return end
    bindU(gui.Destroying, "gui-destroying", function()
        if UI.gui == gui then
            logOnce("gui-destroy", "UI destroyed by the game; scheduling rebuild")
            UI.scheduleRebuild()
        end
    end)
    bindU(gui.AncestryChanged, "gui-ancestry", function(_, parent)
        if UI.gui ~= gui then return end
        if parent == nil then
            logOnce("gui-unparent", "UI unparented/destroyed; scheduling rebuild")
            UI.scheduleRebuild()
        end
    end)
end

function UI.recreateNow()
    if STATE.unloaded or STATE.rebuilding then return false end
    STATE.rebuilding = true
    STATE.rebuildScheduled = false
    local ok, res = xpcall(UI._build, function(e) return tostring(e) end)
    STATE.rebuilding = false
    if not ok then logOnce("rebuild", "UI rebuild failed: " .. tostring(res)); return false end
    if res == false then return false end
    STATE.lastRebuild = os.clock()
    print("[RivalsAimbot] UI rebuilt (respawn/destroy recovery)")
    return true
end

function UI.scheduleRebuild()
    if STATE.unloaded or STATE.rebuilding then return end
    if STATE.rebuildScheduled then return end
    STATE.rebuildScheduled = true
    local wait = 0.6
    local since = os.clock() - (STATE.lastRebuild or -100)
    if since < 5 then wait = 5 - since end
    task.delay(wait, safe("rebuild-delay", function()
        STATE.rebuildScheduled = false
        if STATE.unloaded or STATE.rebuilding then return end
        UI.recreateNow()
    end))
end

function UI.destroy()
    disconnectList(STATE.uiConns)
    if UI.gui ~= nil then
        local g = UI.gui
        UI.gui = nil
        pcall(function() g:Destroy() end)
    end
    if UI.fovDraw ~= nil then
        local d = UI.fovDraw
        UI.fovDraw = nil
        pcall(function() d:Remove() end)
    end
    for i = 1, #ESP.slots do espRemoveSlot(ESP.slots[i]) end
    ESP.slots = {}
    ESP.mode = nil
    ESP.destroyHighlights()
    UI.root, UI.window, UI.dock, UI.floatBtn, UI.overlayLayer, UI.fovFrame = nil, nil, nil, nil, nil, nil
    UI.aimBtn, UI.fireBtn, UI.panicBtn = nil, nil, nil
    UI.minimized = false
    STATE.uiBuilt = false
end

--============================== ESP LOOP (separate 5-20 Hz) ==============================
function ESP.loopAwake()
    if STATE.unloaded or STATE.espRunning then return end
    STATE.espRunning = true
    task.spawn(safe("esp-loop", function()
        while not STATE.unloaded do
            local hz = clamp(CONFIG.ESPHz or 10, 5, 20)
            local ok = pcall(ESP.tick, os.clock())
            if not ok then logOnce("esp-tick", "ESP tick error skipped") end
            task.wait(1 / hz)
        end
        STATE.espRunning = false
        ESP.hideAll()
    end))
end

--============================== CONFIG IO ==============================
local BOOL_KEYS = { "Enabled", "SilentAim", "AutoFire", "VisibleCheck", "TeamCheck", "ShowFOV", "FOVFollow", "ESP", "ESPBoxes", "ESPNames", "ESPHealth", "ESPSnaplines", "ESPTargetHighlight", "ESPVisibleCheck", "TouchFireZone", "Hitscan" }
local COLOR_KEYS = { "Accent", "EnemyColor", "AllyColor", "NpcColor" }

local function normalizeKeyName(name)
    if type(name) ~= "string" then return nil end
    local ok, kc = pcall(function() return Enum.KeyCode[name] end)
    if ok and kc ~= nil then return kc.Name end
    local aliases = { RightControl = "RightCtrl", LeftControl = "LeftCtrl", Escape = "Escape" }
    local alias = aliases[name]
    if alias ~= nil then
        local ok2, kc2 = pcall(function() return Enum.KeyCode[alias] end)
        if ok2 and kc2 ~= nil then return kc2.Name end
    end
    return nil
end

local function sanitizeColor(t, fallback)
    if type(t) ~= "table" then return { fallback[1], fallback[2], fallback[3] } end
    local out = {}
    for i = 1, 3 do
        local v = t[i]
        if type(v) ~= "number" or v ~= v then return { fallback[1], fallback[2], fallback[3] } end
        out[i] = clamp(math.floor(v), 0, 255)
    end
    return out
end

local function sanitizeConfig(cfg)
    local out = deepCopy(DEFAULT_CONFIG)
    if type(cfg) ~= "table" then return out end
    for _, k in ipairs(BOOL_KEYS) do
        if type(cfg[k]) == "boolean" then out[k] = cfg[k] end
    end
    for k, r in pairs(RANGES) do
        local v = cfg[k]
        if type(v) == "number" and v == v then out[k] = clamp(v, r[1], r[2]) end
    end
    if cfg.Priority == "Crosshair" or cfg.Priority == "Distance" then out.Priority = cfg.Priority end
    if cfg.TouchZone == "Corner" or cfg.TouchZone == "RightHalf" or cfg.TouchZone == "BottomHalf" then out.TouchZone = cfg.TouchZone end
    for _, k in ipairs(COLOR_KEYS) do out[k] = sanitizeColor(cfg[k], DEFAULT_CONFIG[k]) end
    if type(cfg.Keys) == "table" then
        for k, _ in pairs(DEFAULT_KEYS) do
            local v = cfg.Keys[k]
            if type(v) == "string" and #v > 0 and #v <= 24 then
                out.Keys[k] = normalizeKeyName(v) or v
            end
        end
    end
    return out
end

function CONFIG_IO.syncWidgets()
    if not STATE.uiBuilt then return end
    local ctl = UI.controls
    if ctl == nil then return end
    for k, w in pairs(ctl.toggles) do
        if type(CONFIG[k]) == "boolean" then pcall(w.set, CONFIG[k]) end
    end
    for k, w in pairs(ctl.sliders) do
        if type(CONFIG[k]) == "number" then pcall(w.set, CONFIG[k]) end
    end
    for k, w in pairs(ctl.dropdowns) do
        if CONFIG[k] ~= nil then pcall(w.set, CONFIG[k]) end
    end
    for k, w in pairs(ctl.pickers) do
        if CONFIG.Keys[k] ~= nil then pcall(w.set, CONFIG.Keys[k]) end
    end
end

function CONFIG_IO.apply(cfg, pushWidgets)
    local clean = sanitizeConfig(cfg)
    local keys = clean.Keys
    for k, v in pairs(clean) do CONFIG[k] = v end
    CONFIG.Keys = keys
    refreshColors()
    STATE.target = nil
    STATE.targetUser = nil
    STATE.camPoint = nil
    STATE.camBase = nil
    STATE.camPointDirty = true
    STATE.camAngle = 180
    STATE.lastFire = 0
    STATE.lastPoint = nil
    STATE.fireWarned = false
    STATE.fovDirty = true
    STATE.espDirty = true
    if pushWidgets and STATE.uiBuilt then CONFIG_IO.syncWidgets() end
    if STATE.uiBuilt then
        UI.applyAccent()
        UI.refreshStatus()
    end
end

local function pullSaved()
    if API.isfile and API.readfile then
        local okE, exists = pcall(API.isfile, CONFIG_FILE)
        if okE and exists then
            local okR, raw = pcall(API.readfile, CONFIG_FILE)
            if okR and type(raw) == "string" and #raw > 0 then
                local okD, d = pcall(function() return HttpService:JSONDecode(raw) end)
                if okD and type(d) == "table" then return d end
                logOnce("cfg-json", CONFIG_FILE .. " is not valid JSON; ignoring file")
            end
        end
    end
    if type(genv.RivalsAimbotConfig) == "table" then return genv.RivalsAimbotConfig end
    return nil
end

function CONFIG_IO.save()
    local data = deepCopy(CONFIG)
    genv.RivalsAimbotConfig = deepCopy(data)
    if API.writefile and HttpService ~= nil then
        local okEnc, encoded = pcall(function() return HttpService:JSONEncode(data) end)
        if okEnc and type(encoded) == "string" then
            local okW, err = pcall(API.writefile, CONFIG_FILE, encoded)
            if okW then
                UI.setStatus("saved to getgenv() and " .. CONFIG_FILE)
                return true
            end
            logOnce("cfg-write", "writefile failed: " .. tostring(err))
            UI.setStatus("saved to getgenv() only (writefile failed)")
            return true
        end
    end
    UI.setStatus("saved to getgenv() only (" .. (API.writefile and "encode failed" or "no writefile") .. ")")
    return true
end

function CONFIG_IO.load()
    local data = nil
    if API.isfile and API.readfile then
        local okE, exists = pcall(API.isfile, CONFIG_FILE)
        if okE and exists then
            local okR, raw = pcall(API.readfile, CONFIG_FILE)
            if okR and type(raw) == "string" and #raw > 0 then
                local okD, decoded = pcall(function() return HttpService:JSONDecode(raw) end)
                if okD and type(decoded) == "table" then
                    data = decoded
                else
                    logOnce("cfg-loadjson", CONFIG_FILE .. " is not valid JSON; ignoring file")
                end
            end
        end
    end
    if data == nil and type(genv.RivalsAimbotConfig) == "table" then data = genv.RivalsAimbotConfig end
    if data == nil then
        UI.setStatus("no saved config found")
        return false
    end
    CONFIG_IO.apply(data, true)
    UI.setStatus("config loaded")
    return true
end

function CONFIG_IO.reset()
    CONFIG_IO.apply(deepCopy(DEFAULT_CONFIG), true)
    UI.setStatus("config reset to defaults")
    return true
end

--============================== INIT ==============================
local function setEnabled(v, fromUser)
    CONFIG.Enabled = v == true
    STATE.target = nil
    STATE.targetUser = nil
    STATE.lastFire = 0
    STATE.camPoint = nil
    STATE.camBase = nil
    STATE.camPointDirty = true
    STATE.fireWarned = false
    if fromUser and UI.controls ~= nil and UI.controls.toggles.Enabled ~= nil then pcall(UI.controls.toggles.Enabled.set, CONFIG.Enabled) end
    if STATE.uiBuilt then UI.refreshStatus() end
end

local function setSilent(v, fromUser)
    CONFIG.SilentAim = v == true
    STATE.camPoint = nil
    STATE.camBase = nil
    STATE.camPointDirty = true
    STATE.camAngle = 180
    STATE.lastFire = 0
    if fromUser and UI.controls ~= nil and UI.controls.toggles.SilentAim ~= nil then pcall(UI.controls.toggles.SilentAim.set, CONFIG.SilentAim) end
end

function INIT.bindInput()
    if not UserInputService then return end
    addGlobalConn(UserInputService.InputBegan, "keyinput", function(input, processed)
        if STATE.unloaded or input == nil then return end
        if STATE.listening ~= nil then
            if input.UserInputType ~= Enum.UserInputType.Keyboard or input.KeyCode == Enum.KeyCode.Unknown then return end
            local kc = input.KeyCode
            local listener = STATE.listening
            STATE.listening = nil
            if kc == Enum.KeyCode.Escape then
                if listener.cancel then pcall(listener.cancel) end
                return
            end
            if listener.apply then pcall(listener.apply, normalizeKeyName(kc.Name) or kc.Name) end
            return
        end
        if processed then return end
        if input.UserInputType ~= Enum.UserInputType.Keyboard or input.KeyCode == Enum.KeyCode.Unknown then return end
        local name = input.KeyCode.Name
        local keys = CONFIG.Keys
        if name == keys.Toggle then
            setEnabled(not CONFIG.Enabled, true)
        elseif name == keys.UI then
            if UI.gui ~= nil then
                if UI.visible and not UI.minimized then UI.setOpen(false) else UI.setOpen(true) end
            end
        elseif name == keys.Mode then
            setSilent(not CONFIG.SilentAim, true)
            print("[RivalsAimbot] mode: " .. (CONFIG.SilentAim and "Silent Aim" or "Camera Aim"))
        elseif name == keys.Panic then
            pcall(INIT.unload)
        end
    end)
end

function INIT.bindTouchKeys()
    -- touch fire zone input tracking (works with or without Auto Fire)
    if not IS_MOBILE or not UserInputService then return end
    local function touchId(input)
        -- Roblox distinguishes concurrent touches by UserInputId; UserInputNumber is only a fallback
        local id = input.UserInputId
        if type(id) == "string" and #id > 0 then return id end
        local num = input.UserInputNumber
        if type(num) == "number" then return "n" .. tostring(num) end
        return "touch"
    end
    local function isFireTouch(input)
        if input == nil or input.Position == nil then return false end
        if input.UserInputType ~= Enum.UserInputType.Touch then return false end
        if CONFIG.TouchFireZone ~= true then return false end
        return inFireZone(input.Position)
    end
    addGlobalConn(UserInputService.TouchStarted, "touch-start", function(input)
        if STATE.unloaded or not isFireTouch(input) then return end
        local id = touchId(input)
        for i = 1, STATE.zoneCount do
            if STATE.zoneInputs[i] == id then return end
        end
        if STATE.zoneCount < 8 then
            STATE.zoneCount += 1
            STATE.zoneInputs[STATE.zoneCount] = id
        end
    end)
    addGlobalConn(UserInputService.TouchEnded, "touch-end", function(input)
        if input == nil then return end
        local id = touchId(input)
        for i = 1, STATE.zoneCount do
            if STATE.zoneInputs[i] == id then
                STATE.zoneInputs[i] = STATE.zoneInputs[STATE.zoneCount]
                STATE.zoneInputs[STATE.zoneCount] = nil
                STATE.zoneCount -= 1
                break
            end
        end
    end)
end

function INIT.bindCamera()
    local function attach(cam)
        if STATE.camConn ~= nil then pcall(function() STATE.camConn:Disconnect() end); STATE.camConn = nil end
        if cam == nil then return end
        local ok, sig = pcall(function() return cam:GetPropertyChangedSignal("ViewportSize") end)
        if ok and sig ~= nil then
            local c = connect(sig, safe("viewport", function() UI.layout(false) end))
            if c then
                STATE.camConn = c
                table.insert(STATE.connections, c)
            end
        end
        UI.layout(false)
    end
    attach(Workspace.CurrentCamera)
    addGlobalConn(Workspace:GetPropertyChangedSignal("CurrentCamera"), "camera-changed", function()
        local cam = Workspace.CurrentCamera
        if cam ~= nil then attach(cam) end
    end)
end

function INIT.bindRoster()
    if not Players then return end
    addGlobalConn(Players.PlayerAdded, "player-added", function()
        ESTATE.dirty = true
        refreshPlayerList()
    end)
    addGlobalConn(Players.PlayerRemoving, "player-removed", function(plr)
        ESTATE.dirty = true
        if STATE.targetUser == plr then STATE.targetUser = nil; STATE.target = nil end
        refreshPlayerList()
    end)
end

function INIT.bindCharTracking()
    if LocalPlayer == nil then return end
    local function watch(char)
        if char == nil then return end
        ESTATE.dirty = true
        ESTATE.toolDirty = true
        local c = connect(char.ChildAdded, safe("char-child", function()
            ESTATE.dirty = true
            ESTATE.toolDirty = true
        end))
        if c then table.insert(STATE.charConns, c) end
        local ok, sig = pcall(function() return char:GetPropertyChangedSignal("Parent") end)
        if ok and sig ~= nil then
            local c2 = connect(sig, safe("char-parent", function()
                ESTATE.dirty = true
                ESTATE.toolDirty = true
            end))
            if c2 then table.insert(STATE.charConns, c2) end
        end
    end
    local function onNewChar(char)
        disconnectList(STATE.charConns)
        ESTATE.dirty = true
        ESTATE.toolDirty = true
        ESTATE.myChar = nil
        STATE.target = nil
        STATE.targetUser = nil
        STATE.camPoint = nil
        STATE.camBase = nil
        STATE.camPointDirty = true
        STATE.currentTool = nil
        STATE.lastFire = 0
        watch(char)
    end
    watch(LocalPlayer.Character)
    addGlobalConn(LocalPlayer.CharacterAdded, "char-added", function(char)
        onNewChar(char)
        -- the UI survives respawn (ResetOnSpawn=false) but the game may destroy it; re-hook if it was recreated
        if STATE.uiBuilt then UI.attachGuiHooks() end
    end)
    addGlobalConn(LocalPlayer.CharacterRemoving, "char-removing", function()
        ESTATE.dirty = true
        STATE.target = nil
        STATE.targetUser = nil
    end)
end

function INIT.unload()
    if STATE.unloaded then return end
    STATE.unloaded = true
    STATE.active = false
    STATE.touchAim = false
    if STATE.listening and STATE.listening.cancel then pcall(STATE.listening.cancel) end
    STATE.listening = nil
    pcall(restoreHooks)
    disconnectList(STATE.charConns)
    disconnectList(STATE.uiConns)
    disconnectList(STATE.connections)
    STATE.camConn = nil
    ESP.hideAll()
    ESP.destroyHighlights()
    for i = 1, #ESP.slots do espRemoveSlot(ESP.slots[i]) end
    ESP.slots = {}
    ESP.mode = nil
    if UI.fovDraw ~= nil then
        local d = UI.fovDraw
        UI.fovDraw = nil
        pcall(function() d:Remove() end)
    end
    if UI.gui ~= nil then
        local g = UI.gui
        UI.gui = nil
        pcall(function() g:Destroy() end)
    end
    STATE.uiBuilt = false
    pcall(function()
        if type(genv.RivalsAimbot) == "table" and genv.RivalsAimbot.__instance == INIT then genv.RivalsAimbot = nil end
        if genv.RivalsAimbotLoaded == INIT then genv.RivalsAimbotLoaded = nil end
    end)
    print("[RivalsAimbot] unloaded: hooks restored, UI destroyed, connections closed")
end

function INIT.main()
    if STATE.fatal then return end
    -- If a previous instance is still around (even mid-load), unload it first and claim the slot.
    local okPrev, prev = pcall(function() return genv.RivalsAimbotLoaded end)
    if okPrev and type(prev) == "table" and prev ~= INIT and type(prev.unload) == "function" then pcall(prev.unload) end
    genv.RivalsAimbotLoaded = INIT
    -- wait for the camera and LocalPlayer (never assume they exist on mobile at load time)
    local cam = Workspace.CurrentCamera
    local t0 = os.clock()
    while (cam == nil or (LocalPlayer == nil and Players ~= nil)) and (os.clock() - t0) < 8 and not STATE.unloaded do
        task.wait(0.1)
        if LocalPlayer == nil and Players ~= nil then LocalPlayer = Players.LocalPlayer end
        cam = Workspace.CurrentCamera
    end
    if STATE.unloaded then return end
    if cam == nil then
        STATE.fatal = true
        print("[RivalsAimbot] fatal: CurrentCamera still nil after 8s; script aborted")
        pcall(function() if genv.RivalsAimbotLoaded == INIT then genv.RivalsAimbotLoaded = nil end end)
        return
    end
    if LocalPlayer == nil and Players ~= nil then LocalPlayer = Players.LocalPlayer end

    initRayParams()
    refreshPlayerList()
    refreshAll(os.clock(), true)
    local okC, cv = pcall(function() return cam.ViewportSize end)
    if okC and cv ~= nil then STATE.vpW, STATE.vpH = cv.X, cv.Y; STATE.centerX, STATE.centerY = cv.X * 0.5, cv.Y * 0.5 end

    if IS_MOBILE then
        print("[RivalsAimbot] mobile mode: touch AIM button, auto-fire toggle")
        STATE.touchAim = true
        STATE.touchFire = true
    end

    local saved = pullSaved()
    CONFIG_IO.apply(saved ~= nil and saved or deepCopy(DEFAULT_CONFIG), false)

    if ReplicatedStorage ~= nil then
        scanBudget = 600
        pcall(scanForRemotes, ReplicatedStorage, 0, "ReplicatedStorage")
    end
    scanBudget = 200
    pcall(scanForRemotes, Workspace, 0, "Workspace")

    local hooked = false
    if API.hookmetamethod or API.hookfunction then
        local ok, res = pcall(installHooks)
        hooked = ok and res == true
    else
        logOnce("nohooks", "no hookmetamethod/hookfunction on this executor; silent aim disabled, camera aim only")
    end
    if not hooked then
        STATE.silentSupported = false
        logOnce("hookfail", "hooks unavailable; running in camera aim mode")
    end
    print("[RivalsAimbot] hooks=" .. (hooked and "on" or "off") .. " silent=" .. (STATE.silentSupported and "on" or "off") .. " input=" .. (IS_MOBILE and "touch" or "pc"))

    local okUI, uiRes = xpcall(UI.build, function(e) return tostring(e) end)
    if not okUI then logOnce("uibuild-outer", "UI build error: " .. tostring(uiRes)) end

    ESP.loopAwake()
    INIT.bindCamera()
    INIT.bindRoster()
    INIT.bindCharTracking()
    INIT.bindTouchKeys()
    INIT.bindInput() -- PC hotkeys; on mobile they only fire if a physical keyboard is attached (End = panic)

    addGlobalConn(RunService.RenderStepped, "render", function(dt)
        if STATE.unloaded then return end
        onRender(dt)
        UI.updatePulse(os.clock())
        if STATE.fovDirty then
            STATE.fovDirty = false
            UI.updateFov()
        end
    end)

    -- UI watchdog: if the game destroys/unparents the UI without firing Destroying, rebuild it (max once per 5 s).
    task.spawn(safe("ui-watchdog", function()
        while not STATE.unloaded do
            task.wait(2)
            if STATE.unloaded then break end
            local gui = UI.gui
            local bad = false
            if not STATE.uiBuilt or gui == nil then
                bad = true
            else
                local okP, parent = pcall(function() return gui.Parent end)
                if not okP or parent == nil then bad = true end
            end
            if bad then UI.scheduleRebuild() end
        end
    end))

    genv.RivalsAimbot = {
        __instance = INIT,
        version = VERSION,
        Unload = INIT.unload,
        SaveConfig = CONFIG_IO.save,
        LoadConfig = CONFIG_IO.load,
        ResetConfig = CONFIG_IO.reset,
        Config = CONFIG,
        State = STATE,
        SetEnabled = function(v) setEnabled(v, true) end,
        SetSilent = function(v) setSilent(v, true) end,
        RebuildUI = function() return UI.recreateNow() end,
    }
    genv.RivalsAimbotLoaded = INIT
    print(string.format("[RivalsAimbot] loaded v%s | ui=%s (%s) | overlays=%s | drawing=%s | remotes=%d",
        VERSION, tostring(STATE.uiBuilt), tostring(UI.parentName), tostring(UI.drawMode), tostring(API.Drawing ~= nil), STATE.discoveredCount))
end

--============================== ENTRY ==============================
do
    local okPrev, prev = pcall(function() return genv.RivalsAimbotLoaded end)
    if okPrev and type(prev) == "table" and type(prev.unload) == "function" then pcall(prev.unload) end
end
xpcall(INIT.main, function(err)
    STATE.fatal = true
    pcall(function() if genv.RivalsAimbotLoaded == INIT then genv.RivalsAimbotLoaded = nil end end)
    print("[RivalsAimbot] fatal: " .. tostring(err))
end)
