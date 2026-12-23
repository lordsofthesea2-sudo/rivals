--[[
    RivalsAimbot.lua  v3.0.0  (Delta Executor: Android / iOS / PC)
    Aimbot + Auto Fire only. Single self-contained Luau file, no external libraries.
    Entry: loadstring(game:HttpGet("https://raw.githubusercontent.com/lordsofthesea2-sudo/rivals/main/RivalsAimbot.lua"))()
    Sections: SERVICES, CONFIG, STATE, UTILS, TARGETS, REMOTES, AIMBOT, UI, CONFIG IO, INIT.
    No error()/assert() at runtime. Every callback, hook and loop is guarded.
]]

local VERSION = "3.0.0"

--============================== SERVICES ==============================
-- Resolve the execution environment without trusting any global to exist.
local genv = {}
do
    local okGetEnv, getgenvFn = pcall(function() return getgenv end)
    if okGetEnv and type(getgenvFn) == "function" then
        local okCall, g = pcall(getgenvFn)
        if okCall and type(g) == "table" then genv = g end
    end
end

local function rawFetch(name)
    if type(name) ~= "string" then return nil end
    local ok, v = pcall(function() return genv[name] end)
    if ok and v ~= nil then return v end
    ok, v = pcall(function() return _G[name] end)
    if ok and v ~= nil then return v end
    ok, v = pcall(function() return getfenv()[name] end)
    if ok and v ~= nil then return v end
    return nil
end

local API_NAMES = {
    "getgenv", "getrenv", "gethui", "protect_gui", "hookmetamethod", "hookfunction", "restorefunction",
    "newcclosure", "firesignal", "getnamecallmethod", "setthreadidentity", "cloneref", "writefile", "readfile",
    "isfile", "makefolder", "listfiles", "setclipboard", "mouse1click", "mouse1press", "mouse1release",
}
local API = {}
for _, name in ipairs(API_NAMES) do
    local fn = rawFetch(name)
    if type(fn) == "function" then API[name] = fn end
end
do
    local d = rawFetch("Drawing")
    if type(d) == "table" then
        local okNew, newFn = pcall(function() return d.new end)
        if okNew and type(newFn) == "function" then API.Drawing = d end
    end
end

local mainThreadIdentity = nil
if API.setthreadidentity then
    pcall(function() API.setthreadidentity(7) end)
    mainThreadIdentity = 7
end

local function service(name)
    local ok, s = pcall(function() return game:GetService(name) end)
    if ok then return s end
    return nil
end

local Players = service("Players")
local Workspace = service("Workspace") or rawFetch("workspace")
local RunService = service("RunService")
local TweenService = service("TweenService")
local UserInputService = service("UserInputService")
local GuiService = service("GuiService")
local CoreGui = rawFetch("CoreGui") or service("CoreGui")
local Stats = service("Stats")
local HttpService = service("HttpService")

local LocalPlayer = nil
do
    local ok, lp = pcall(function() return Players and Players.LocalPlayer end)
    if ok and lp ~= nil then LocalPlayer = lp end
end

local IS_MOBILE = false
do
    local ok, touch = pcall(function() return UserInputService and UserInputService.TouchEnabled end)
    if ok and touch == true then IS_MOBILE = true end
end

-- Safe font: probe in order, never index a missing Enum item without pcall.
local FONT = nil
do
    local probe = { "BuilderSans", "Gotham", "SourceSansBold", "SourceSans" }
    for _, name in ipairs(probe) do
        local ok, f = pcall(function() return Enum.Font[name] end)
        if ok and f ~= nil then FONT = f; break end
    end
    if FONT == nil then
        local ok, f = pcall(function() return Enum.Font.SourceSans end)
        FONT = ok and f or nil
    end
end

--============================== CONFIG ==============================
local CONFIG_FILE = "RivalsAimbotConfig.json"
local FOV_DEFAULT = IS_MOBILE and 220 or 160
local MAX_CANDIDATES = 50
local REMOTE_SCAN_DEPTH = 5
local REMOTE_SCAN_BUDGET = 400
local REBUILD_MIN_INTERVAL = 5
local WATCHDOG_INTERVAL = 2
local FIRE_ANGLE_LIMIT = 0.75

local DEFAULT_CONFIG = {
    Enabled = true,          -- master aimbot switch (PC AIM button / RightShift)
    AutoFire = true,         -- auto fire switch (FIRE button)
    SilentAim = true,        -- ON: silent aim through remote hook; OFF: camera aim
    VisibleCheck = false,    -- raycast filter; default OFF for compatibility
    TeamCheck = true,        -- filter teammates only when both teams are non-nil and equal
    FOV = FOV_DEFAULT,       -- pixels from screen center
    HeadChance = 65,         -- percent of shots aimed at Head
    Smoothness = 6,          -- camera follow speed 1..10
    ReactionMs = 40,         -- delay before acquiring a new target
    MissChance = 3,          -- percent angular miss
    FireDelay = 0.06,        -- minimum seconds between shots
    BulletSpeed = 900,       -- studs/s for projectile prediction
    Hitscan = false,         -- use ping/2 + 0.01 instead of distance/bullet speed
    Priority = "Crosshair",  -- Crosshair | Distance
    Keys = {
        ToggleAimbot = "RightShift",
        ToggleUI = "RightControl",
        Panic = "End",
    },
}

local RANGES = {
    FOV = { 20, 600, 1, 0 },
    HeadChance = { 0, 100, 1, 0 },
    Smoothness = { 1, 10, 1, 0 },
    ReactionMs = { 0, 250, 5, 0 },
    MissChance = { 0, 20, 0.5, 1 },
    FireDelay = { 0.02, 0.5, 0.01, 2 },
    BulletSpeed = { 200, 2000, 25, 0 },
}

local TOGGLE_KEYS = { "Enabled", "AutoFire", "SilentAim", "VisibleCheck", "TeamCheck", "Hitscan" }
local SLIDER_KEYS = { "FOV", "HeadChance", "Smoothness", "ReactionMs", "MissChance", "FireDelay", "BulletSpeed" }
local PRIORITIES = { "Crosshair", "Distance" }

local CONFIG = {}

--============================== STATE ==============================
local STATE = {
    unloaded = false,
    fatal = false,
    mainRunning = false,
    -- runtime mode
    active = false,
    touchAim = IS_MOBILE and true or false,
    touchFire = true,
    silentSupported = false,
    hookInstalled = false,
    hookedMethods = 0,
    lastModeSilent = nil,
    lastModeReason = nil,
    fireMethod = nil,
    fireMethodLabel = nil,
    fireMethodAt = 0,
    lastFireMethod = nil,
    fireWarned = false,
    fireRemoteName = nil,
    lastFire = 0,
    lastTargetAt = 0,
    camAngle = 180,
    shotIntercepted = 0,
    noAimCalls = 0,
    lastShotAt = 0,
    silentDead = false,
    syntheticPending = false,
    currentTool = nil,
    lastTool = nil,
    hookedByRemote = {},
    reloadTool = nil,
    reloadAt = -100,
    reloading = false,
    lastRebuild = -1000,
    rebuildScheduled = false,
    watchedCam = nil,
    lastWatchdog = 0,
    watchdogRunning = false,
    -- target
    target = nil,
    targetUser = nil,
    pendingUser = nil,
    pendingSince = 0,
    lastPoint = nil,
    -- inputs / config UI
    keysDown = {},
    listening = nil,
    -- connections
    connections = {},
    uiConns = {},
    camConns = {},
    charConns = {},
    hookedFns = {},
    oldNamecall = nil,
    hookedNamecall = nil,
    -- remotes
    discovered = {},
    discoveredCount = 0,
    remoteUseLogged = {},
    remoteFiringLogged = false,
    fireRemote = nil,
    fireRemoteDirty = true,
    nextRemoteScan = 0,
    nextRemoteRefresh = 0,
    scanBudget = 0,
    -- timing / ui
    vpW = 1280,
    vpH = 720,
    centerX = 640,
    centerY = 360,
    insetL = 0,
    insetT = 0,
    insetR = 0,
    insetB = 0,
    pingKnown = false,
    ping = 0,
    pingAt = -100,
    uiBuilt = false,
    uiOpen = true,
    uiBuiltAt = -1000,
    rebuilding = false,
    uiBusy = false,
    statusAt = -100,
    fps = 0,
    fpsAt = 0,
    fpsFrames = 0,
    tool = nil,
    toolDirty = true,
    toolLastSeen = nil,
    nextToolRefresh = 0,
    saveToken = 0,
    saveAt = -100,
    lastRenderAt = 0,
    camMode = false,
}

local ESTATE = {
    players = {},
    records = {},
    npcList = {},
    npcCount = 0,
    npcAt = -100,
    myChar = nil,
    myHum = nil,
    myTeam = nil,
    lastRefresh = -100,
    dirty = true,
    rayParams = nil,
    filterList = {},
    refreshAt = 0,
}

local UI = {}
local INIT = {}
local CONFIG_IO = {}

--============================== UTILS ==============================
local logOnceTags = {}
local function logOnce(tag, msg)
    if logOnceTags[tag] then return end
    logOnceTags[tag] = true
    print("[RivalsAimbot] " .. tostring(msg))
end

local function clamp(v, lo, hi)
    if v < lo then return lo elseif v > hi then return hi end
    return v
end

local function lerp(a, b, t) return a + (b - a) * t end

local function deepCopy(v)
    if type(v) ~= "table" then return v end
    local out = {}
    for k, val in pairs(v) do out[k] = deepCopy(val) end
    return out
end

local function sleepSeconds(sec)
    if task and type(task.wait) == "function" then
        pcall(task.wait, sec)
    elseif type(wait) == "function" then
        pcall(wait, sec)
    end
end

local function getLocalPlayer()
    local ok, lp = pcall(function() return Players and Players.LocalPlayer end)
    if ok and lp ~= nil then return lp end
    return LocalPlayer
end

local function connect(signal, fn)
    if signal == nil then return nil end
    local ok, c = pcall(function() return signal:Connect(fn) end)
    if ok and c ~= nil then return c end
    return nil
end

local function disconnectList(list)
    if type(list) ~= "table" then return end
    for i = 1, #list do
        local c = list[i]
        if c ~= nil then pcall(function() c:Disconnect() end) end
        list[i] = nil
    end
end

local function disconnectAll(list)
    if type(list) ~= "table" then return end
    for k, c in pairs(list) do
        if c ~= nil then pcall(function() c:Disconnect() end) end
        list[k] = nil
    end
end

local function getFullName(inst)
    if inst == nil then return "?" end
    local ok, name = pcall(function() return inst:GetFullName() end)
    if ok and type(name) == "string" then return name end
    local okN, n = pcall(function() return inst.Name end)
    return (okN and n) or "?"
end

local function safe(tag, fn)
    return function(...)
        local args = table.pack(...)
        local ok, err = xpcall(function() return fn(table.unpack(args, 1, args.n)) end, tostring)
        if not ok then logOnce("err:" .. tostring(tag), "error in " .. tostring(tag) .. ": " .. tostring(err)) end
    end
end

local function safe0(tag, fn)
    return function(...)
        local args = table.pack(...)
        local ok, err = xpcall(function() return fn(table.unpack(args, 1, args.n)) end, tostring)
        if not ok then logOnce("err:" .. tostring(tag), "error in " .. tostring(tag) .. ": " .. tostring(err)) end
    end
end

local function tween(obj, props, duration)
    if obj == nil or not TweenService then return end
    local ok = pcall(function()
        local info = TweenInfo.new(duration or 0.14, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
        TweenService:Create(obj, info, props):Play()
    end)
    if not ok then pcall(function() for k, v in pairs(props) do obj[k] = v end end) end
end

local function readPing(now)
    if now - STATE.pingAt < 1 then return end
    STATE.pingAt = now
    if not Stats then return end
    local ok, v = pcall(function()
        local net = Stats:FindFirstChild("Network")
        local item = net and net:FindFirstChild("ServerStatsItem")
        local ping = item and item:FindFirstChild("Data Ping")
        if ping then
            local okG, gv = pcall(function() return ping:GetValue() end)
            if okG and type(gv) == "number" then return gv end
            return ping.Value
        end
        return nil
    end)
    if ok and type(v) == "number" and v == v and v >= 0 then
        STATE.ping = clamp(v / 1000, 0, 0.5)
        STATE.pingKnown = true
    end
end

local function eventKey(input)
    if input == nil then return nil end
    local ok, k = pcall(function() return input.KeyCode end)
    if ok and k ~= nil then
        local okN, n = pcall(function() return k.Name end)
        if okN and type(n) == "string" then return n end
    end
    return nil
end

--============================== CONFIG IO (sanitize) ==============================
local function normalizeKeyName(name)
    if type(name) ~= "string" or #name == 0 then return nil end
    local ok, kc = pcall(function() return Enum.KeyCode[name] end)
    if ok and kc ~= nil then
        local okN, n = pcall(function() return kc.Name end)
        if okN and type(n) == "string" then return n end
    end
    local aliases = { RightControl = "RightCtrl", LeftControl = "LeftCtrl", Escape = "Escape" }
    local alias = aliases[name]
    if alias ~= nil then
        local ok2, kc2 = pcall(function() return Enum.KeyCode[alias] end)
        if ok2 and kc2 ~= nil then
            local okN2, n2 = pcall(function() return kc2.Name end)
            if okN2 and type(n2) == "string" then return n2 end
        end
    end
    return nil
end

local function sanitizeConfig(raw)
    local out = deepCopy(DEFAULT_CONFIG)
    if type(raw) ~= "table" then return out end
    for _, key in ipairs(TOGGLE_KEYS) do
        if type(raw[key]) == "boolean" then out[key] = raw[key] end
    end
    for _, key in ipairs(SLIDER_KEYS) do
        local v = raw[key]
        local r = RANGES[key]
        if type(v) == "number" and v == v and r ~= nil then
            v = clamp(v, r[1], r[2])
            local step = r[3]
            if step and step > 0 then v = math.floor(v / step + 0.5) * step end
            local prec = r[4] or 0
            if prec == 0 then v = math.floor(v + 0.5) end
            out[key] = v
        end
    end
    local prio = raw.Priority
    if type(prio) == "string" then
        for _, p in ipairs(PRIORITIES) do
            if prio == p then out.Priority = p; break end
        end
    end
    if type(raw.Keys) == "table" then
        for k, def in pairs(DEFAULT_CONFIG.Keys) do
            local n = normalizeKeyName(raw.Keys[k])
            if n ~= nil then out.Keys[k] = n elseif raw.Keys[k] == nil then out.Keys[k] = def end
        end
    end
    return out
end

local function applyConfig(raw)
    local clean = sanitizeConfig(raw)
    for k, v in pairs(clean) do CONFIG[k] = v end
    CONFIG.Keys = clean.Keys
end

local function readConfig()
    local raw = nil
    -- 1) file (Delta filesystem) if available and readable
    if API.isfile and API.readfile then
        local okE, exists = pcall(API.isfile, CONFIG_FILE)
        if okE and exists then
            local okR, txt = pcall(API.readfile, CONFIG_FILE)
            if okR and type(txt) == "string" and #txt > 0 then
                if HttpService then
                    local okD, decoded = pcall(function() return HttpService:JSONDecode(txt) end)
                    if okD and type(decoded) == "table" then raw = decoded
                    else logOnce("cfg-decode", "could not decode " .. CONFIG_FILE .. "; using defaults") end
                end
            else
                logOnce("cfg-read", "could not read " .. CONFIG_FILE .. "; using defaults")
            end
        end
    end
    -- 2) getgenv().RivalsAimbotConfig overrides/merges if present
    local okG, gcfg = pcall(function() return genv.RivalsAimbotConfig end)
    if okG and type(gcfg) == "table" then
        if raw == nil then raw = gcfg else
            for k, v in pairs(gcfg) do raw[k] = v end
        end
    end
    applyConfig(raw)
    -- default UI visibility & mobile state
    STATE.touchAim = IS_MOBILE and true or false
    STATE.touchFire = CONFIG.AutoFire == true
end

local function encodeConfig()
    local data = {}
    for _, key in ipairs(TOGGLE_KEYS) do data[key] = CONFIG[key] == true end
    for _, key in ipairs(SLIDER_KEYS) do data[key] = CONFIG[key] end
    data.Priority = CONFIG.Priority
    data.Keys = deepCopy(CONFIG.Keys)
    return data
end

function CONFIG_IO.save()
    local okPack, data = pcall(encodeConfig)
    if not okPack or type(data) ~= "table" then return end
    pcall(function() genv.RivalsAimbotConfig = deepCopy(data) end)
    if API.writefile and HttpService then
        local okE, txt = pcall(function() return HttpService:JSONEncode(data) end)
        if okE and type(txt) == "string" then
            local okW, err = pcall(API.writefile, CONFIG_FILE, txt)
            if not okW then logOnce("cfg-write", "writefile failed: " .. tostring(err)) end
        end
    end
end

local function requestSave()
    STATE.saveToken = (STATE.saveToken or 0) + 1
    local ok, err = pcall(CONFIG_IO.save)
    if not ok then logOnce("cfg-save", "config save error: " .. tostring(err)) end
end

--============================== TARGETS ==============================
local function initRayParams()
    if ESTATE.rayParams ~= nil then return end
    local ok, params = pcall(function() return RaycastParams.new() end)
    if not ok or params == nil then return end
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
end

local function refreshPlayerList()
    if not Players then return end
    local ok, list = pcall(function() return Players:GetPlayers() end)
    if not ok or type(list) ~= "table" then return end
    if #list > MAX_CANDIDATES then
        local trimmed = {}
        for i = 1, MAX_CANDIDATES do trimmed[i] = list[i] end
        list = trimmed
    end
    ESTATE.players = list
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
    rec.isNpc = false
    rec.player = plr
    if okV and valid then
        rec.char = char
        rec.hum = hum
        rec.root = root
        local okH, hv = pcall(function() return head ~= nil and head:IsA("BasePart") end)
        rec.head = (okH and hv) and head or nil
        local okT, tv = pcall(function() return torso ~= nil and torso:IsA("BasePart") end)
        rec.torso = (okT and tv) and torso or root
        rec.valid = true
    else
        rec.char = nil
        rec.valid = false
    end
end

local function refreshNpcs(now)
    if now - (ESTATE.npcAt or -100) < 0.5 then return end
    ESTATE.npcAt = now
    local n = 0
    if Workspace ~= nil then
        local okF, folder = pcall(function() return Workspace:FindFirstChild("Enemies") end)
        if okF and folder ~= nil then
            local okC, kids = pcall(function() return folder:GetChildren() end)
            if okC and type(kids) == "table" then
                local list = ESTATE.npcList
                for _, m in ipairs(kids) do
                    if n >= 20 then break end
                    local okM = pcall(function() return m:IsA("Model") end)
                    if okM then
                        local okB, char, hum, root, head, torso = pcall(function()
                            return m, m:FindFirstChildOfClass("Humanoid"), m:FindFirstChild("HumanoidRootPart"), m:FindFirstChild("Head"), m:FindFirstChild("UpperTorso") or m:FindFirstChild("Torso")
                        end)
                        if okB and char ~= nil and hum ~= nil and root ~= nil then
                            local okP, isPart = pcall(function() return root:IsA("BasePart") end)
                            if okP and isPart then
                                n += 1
                                local rec = list[n]
                                if rec == nil then rec = {}; list[n] = rec end
                                rec.isNpc = true
                                rec.player = nil
                                rec.char = char
                                rec.hum = hum
                                rec.root = root
                                local okH, hv = pcall(function() return head ~= nil and head:IsA("BasePart") end)
                                rec.head = (okH and hv) and head or nil
                                local okT, tv = pcall(function() return torso ~= nil and torso:IsA("BasePart") end)
                                rec.torso = (okT and tv) and torso or root
                                rec.valid = true
                            end
                        end
                    end
                end
            end
        end
    end
    ESTATE.npcCount = n
    for i = n + 1, #ESTATE.npcList do ESTATE.npcList[i] = nil end
end

local function refreshTool()
    local tool = nil
    local ch = ESTATE.myChar
    if ch ~= nil and ch.Parent ~= nil then
        local ok, t = pcall(function() return ch:FindFirstChildOfClass("Tool") end)
        if ok then tool = t end
    end
    if tool ~= STATE.tool then
        STATE.tool = tool
        STATE.fireRemote = nil
        STATE.fireRemoteDirty = true
        STATE.fireMethod = nil
        STATE.fireMethodLabel = nil
    end
    STATE.toolDirty = false
end

-- 0.5 s roster refresh; per-player records live in ESTATE.records keyed by Player.
local function refreshAll(now, force)
    if not force and now - (ESTATE.lastRefresh or -100) < 0.5 and not ESTATE.dirty then return end
    if force or now - (ESTATE.lastRefresh or -100) >= 0.5 then
        ESTATE.lastRefresh = now
        ESTATE.dirty = false
        refreshPlayerList()
        local lp = getLocalPlayer()
        LocalPlayer = lp
        local records = ESTATE.records
        for _, plr in ipairs(ESTATE.players) do
            local rec = records[plr]
            if rec == nil then rec = {}; records[plr] = rec end
            refreshRecord(plr, rec)
        end
        if lp ~= nil then
            local okC, ch = pcall(function() return lp.Character end)
            local myChar = (okC and ch) or nil
            if myChar ~= ESTATE.myChar then
                ESTATE.myChar = myChar
                ESTATE.toolDirty = true
                STATE.fireRemoteDirty = true
            end
            local hum = nil
            local team = nil
            if myChar ~= nil then
                local okH, h = pcall(function() return myChar:FindFirstChildOfClass("Humanoid") end)
                if okH then hum = h end
                local okT, t = pcall(function() return lp.Team end)
                if okT then team = t end
            end
            ESTATE.myHum = hum
            ESTATE.myTeam = team
        end
        refreshTool()
    else
        -- dirty only: refresh tool/character quickly without full roster walk
        refreshTool()
        ESTATE.dirty = false
    end
    refreshNpcs(now)
end

local function isLocalAlive()
    local hum = ESTATE.myHum
    if hum == nil then return false end
    local okP, parent = pcall(function() return hum.Parent end)
    if not okP or parent == nil then return false end
    local okH, hp = pcall(function() return hum.Health end)
    return okH and type(hp) == "number" and hp > 0
end

--============================== TARGETS / AIM MATH ==============================
local function randRange(a, b)
    return a + (b - a) * math.random()
end

local function rotateDirAroundPerp(dir, angle)
    local r = Vector3.new(math.random() * 2 - 1, math.random() * 2 - 1, math.random() * 2 - 1)
    local perp = r - dir * r:Dot(dir)
    if perp.Magnitude < 0.01 then perp = Vector3.new(0, 1, 0) - dir * dir.Y end
    if perp.Magnitude < 0.01 then perp = Vector3.new(1, 0, 0) - dir * dir.X end
    perp = perp.Unit
    return (dir * math.cos(angle) + perp * math.sin(angle)).Unit
end

local function isPointVisible(camera, rec, point)
    initRayParams()
    local params = ESTATE.rayParams
    if params == nil or camera == nil then return true end
    local origin = camera.CFrame.Position
    local delta = point - origin
    if delta.Magnitude < 0.05 then return true end
    local lpChar = ESTATE.myChar
    if lpChar ~= nil then
        local filter = ESTATE.filterList
        filter[1] = lpChar
        pcall(function() params.FilterDescendantsInstances = filter end)
    end
    local ok, result = pcall(function() return Workspace:Raycast(origin, delta, params) end)
    if not ok or result == nil then return true end
    local inst = result.Instance
    if inst == nil then return true end
    local ch = rec.char
    if ch ~= nil then
        local okD, desc = pcall(function() return inst:IsDescendantOf(ch) end)
        if okD and desc then return true end
    end
    local okT, trans = pcall(function()
        if inst.Transparency >= 0.9 and inst.CanCollide == false then return true end
        return false
    end)
    if okT and trans then return true end
    return false
end

-- Impact point: HeadChance rolls Head with +-0.12 stud offset, else UpperTorso/HumanoidRootPart.
-- Never the same point twice in a row.
local function chooseShotPoint(rec)
    local head = rec.head
    local torso = rec.torso or rec.root
    local root = rec.root
    local point
    local isHead = false
    if math.random() * 100 < CONFIG.HeadChance and head ~= nil and head.Parent ~= nil then
        isHead = true
        point = head.Position + Vector3.new(randRange(-0.12, 0.12), randRange(-0.12, 0.12), randRange(-0.12, 0.12))
    else
        local part = torso or root
        point = part.Position + Vector3.new(randRange(-0.22, 0.22), randRange(-0.18, 0.24), randRange(-0.22, 0.22))
    end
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
    return point, isHead
end

-- Prediction: projectile dist/BulletSpeed, or ping/2 + 0.01 for hitscan. point + velocity * t.
local function predictPoint(rec, point, origin)
    local t
    if CONFIG.Hitscan then
        local ping = STATE.pingKnown and STATE.ping or 0
        t = ping * 0.5 + 0.01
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

-- Returns { point, dir, dist, head, missed } or nil if geometry is invalid/blocked.
local function resolveAimPoint(rec, origin, camera)
    local ch = rec.char
    local root = rec.root
    if ch == nil or ch.Parent == nil or root == nil or root.Parent == nil then return nil end
    local point, isHead = chooseShotPoint(rec)
    local predicted = predictPoint(rec, point, origin)
    if CONFIG.VisibleCheck == true and camera ~= nil and not isPointVisible(camera, rec, predicted) then
        local altPoint, altHead = chooseShotPoint(rec)
        local altPred = predictPoint(rec, altPoint, origin)
        if isPointVisible(camera, rec, altPred) then
            predicted, isHead = altPred, altHead
        else
            return nil
        end
    end
    local delta = predicted - origin
    if delta.Magnitude < 0.05 then return nil end
    local dir = delta.Unit
    local missed = false
    if math.random() * 100 < CONFIG.MissChance then
        missed = true
        local angle = math.rad(randRange(2.0, 5.0))
        dir = rotateDirAroundPerp(dir, angle)
        predicted = origin + dir * delta.Magnitude
    end
    return { point = predicted, dir = dir, dist = delta.Magnitude, head = isHead, missed = missed }
end

local function targetTeamAllowed(plr)
    if CONFIG.TeamCheck ~= true then return true end
    local myTeam = ESTATE.myTeam
    if myTeam == nil or plr == nil then return true end
    local ok, team = pcall(function() return plr.Team end)
    if not ok or team == nil then return true end
    return team ~= myTeam
end

-- FOV selection: closest to screen center inside CONFIG.FOV, or closest in world space.
-- Evaluates at most MAX_CANDIDATES players and 20 NPCs; no per-frame allocations.
local function findTarget(camera, now)
    local camPos = camera.CFrame.Position
    local cx, cy = STATE.centerX, STATE.centerY
    local fov = CONFIG.FOV
    if fov < 1 then fov = 1 end
    local fov2 = fov * fov
    local byDistance = CONFIG.Priority == "Distance"
    local best, bestScore = nil, math.huge
    local bestKey = nil
    local checked = 0
    local doVis = CONFIG.VisibleCheck == true
    local lp = getLocalPlayer()
    local plrs = ESTATE.players
    local records = ESTATE.records
    local n = #plrs
    if n > MAX_CANDIDATES then n = MAX_CANDIDATES end
    for i = 1, n do
        if checked >= MAX_CANDIDATES then break end
        local plr = plrs[i]
        if plr ~= lp then
            local rec = records[plr]
            if rec ~= nil and rec.valid and rec.player ~= nil then
                local ch, hum, root = rec.char, rec.hum, rec.root
                if ch ~= nil and ch.Parent ~= nil and root ~= nil and root.Parent ~= nil and hum ~= nil and hum.Parent ~= nil then
                    local hp = hum.Health
                    if type(hp) == "number" and hp > 0 and targetTeamAllowed(plr) then
                        local bodyPart = rec.torso or root
                        local aimPart = rec.head or bodyPart
                        local sp = camera:WorldToViewportPoint(aimPart.Position)
                        if sp.Z > 0 then
                            local dx, dy = sp.X - cx, sp.Y - cy
                            local d2 = dx * dx + dy * dy
                            if d2 <= fov2 then
                                local visible = true
                                if doVis then visible = isPointVisible(camera, rec, bodyPart.Position) end
                                if visible then
                                    checked += 1
                                    local score = d2
                                    if byDistance then
                                        local p = root.Position
                                        local wx, wy, wz = p.X - camPos.X, p.Y - camPos.Y, p.Z - camPos.Z
                                        score = wx * wx + wy * wy + wz * wz
                                    end
                                    if score < bestScore then
                                        bestScore = score
                                        best = rec
                                        bestKey = plr
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end
    end
    local npcs = ESTATE.npcList
    local npcN = ESTATE.npcCount
    for i = 1, npcN do
        if checked >= MAX_CANDIDATES + 20 then break end
        local rec = npcs[i]
        local ch, hum, root = rec.char, rec.hum, rec.root
        if ch ~= nil and ch.Parent ~= nil and root ~= nil and root.Parent ~= nil and hum ~= nil and hum.Parent ~= nil then
            local hp = hum.Health
            if type(hp) == "number" and hp > 0 then
                local bodyPart = rec.torso or root
                local aimPart = rec.head or bodyPart
                local sp = camera:WorldToViewportPoint(aimPart.Position)
                if sp.Z > 0 then
                    local dx, dy = sp.X - cx, sp.Y - cy
                    local d2 = dx * dx + dy * dy
                    if d2 <= fov2 then
                        local visible = true
                        if doVis then visible = isPointVisible(camera, rec, bodyPart.Position) end
                        if visible then
                            checked += 1
                            local score = d2
                            if byDistance then
                                local p = root.Position
                                local wx, wy, wz = p.X - camPos.X, p.Y - camPos.Y, p.Z - camPos.Z
                                score = wx * wx + wy * wy + wz * wz
                            end
                            if score < bestScore then
                                bestScore = score
                                best = rec
                                bestKey = ch
                            end
                        end
                    end
                end
            end
        end
    end
    return best, bestKey
end

local function targetValid(rec)
    if rec == nil then return false end
    local ch, hum, root = rec.char, rec.hum, rec.root
    if ch == nil or ch.Parent == nil or root == nil or root.Parent == nil or hum == nil or hum.Parent == nil then return false end
    local hp = hum.Health
    return type(hp) == "number" and hp > 0
end

-- ReactionTime gate: a new target must stay selected for CONFIG.ReactionMs before locking.
local function updateTarget(camera, now)
    local cand, key = findTarget(camera, now)
    if cand == nil then
        STATE.target = nil
        STATE.targetUser = nil
        STATE.pendingUser = nil
        return
    end
    if STATE.targetUser == key and targetValid(STATE.target) then
        STATE.target = cand
        STATE.pendingUser = nil
        return
    end
    if STATE.pendingUser ~= key then
        STATE.pendingUser = key
        STATE.pendingSince = now
    end
    local reaction = clamp(CONFIG.ReactionMs or 0, 0, 250) / 1000
    if now - (STATE.pendingSince or now) >= reaction then
        STATE.target = cand
        STATE.targetUser = key
        STATE.pendingUser = nil
    else
        STATE.target = nil
    end
end

--============================== REMOTES ==============================
local REMOTE_KEYWORDS = { "fire", "shoot", "shot", "bullet", "attack", "trigger", "blast", "projectile", "gun" }
local REMOTE_BLOCK = {
    "reload", "equip", "unequip", "inspect", "holster", "ads", "zoom", "switch", "select", "pickup", "drop",
    "ammo", "reserve", "sound", "anim", "effect", "flash", "muzzle", "casing", "trail", "skin", "inventory",
    "shop", "screen", "capture", "photo", "camera", "emote", "chat",
}

local function isRemoteInstance(obj)
    if obj == nil then return false end
    local ok, res = pcall(function()
        return obj:IsA("RemoteEvent") or obj:IsA("RemoteFunction") or obj:IsA("UnreliableRemoteEvent")
    end)
    return ok and res == true
end

local function looksLikeShootName(name)
    local n = string.lower(tostring(name or ""))
    for _, bad in ipairs(REMOTE_BLOCK) do
        if string.find(n, bad, 1, true) then return false end
    end
    for _, kw in ipairs(REMOTE_KEYWORDS) do
        if string.find(n, kw, 1, true) then return true end
    end
    return false
end

local function isRemoteInsideTool(remote)
    local tool = STATE.tool
    if tool == nil then
        local lp = getLocalPlayer()
        local okC, ch = pcall(function() return lp and lp.Character end)
        if okC and ch ~= nil then
            local okT, t = pcall(function() return ch:FindFirstChildOfClass("Tool") end)
            if okT then tool = t end
        end
    end
    if tool == nil then return false end
    local okD, under = pcall(function() return remote:IsDescendantOf(tool) end)
    if not okD or not under then return false end
    local okN, n = pcall(function() return remote.Name end)
    local lower = string.lower(tostring(okN and n or ""))
    for _, bad in ipairs(REMOTE_BLOCK) do
        if string.find(lower, bad, 1, true) then return false end
    end
    return true
end

local function isFireRemote(remote)
    if remote == nil then return false end
    if STATE.discovered[remote] ~= nil then return true end
    return looksLikeShootName(remote.Name) or isRemoteInsideTool(remote)
end

local function addRemoteCandidate(inst, source)
    if STATE.discovered[inst] ~= nil then return end
    STATE.discovered[inst] = source or "scan"
    STATE.discoveredCount += 1
    STATE.fireRemoteDirty = true
    print("[RivalsAimbot] remote candidate: " .. getFullName(inst))
end

local function scanForRemotes(container, depth, source)
    if container == nil or depth >= REMOTE_SCAN_DEPTH or STATE.scanBudget <= 0 then return end
    local ok, kids = pcall(function() return container:GetChildren() end)
    if not ok or type(kids) ~= "table" then return end
    for _, inst in ipairs(kids) do
        if STATE.scanBudget <= 0 then break end
        STATE.scanBudget -= 1
        if isRemoteInstance(inst) then
            if looksLikeShootName(inst.Name) or isRemoteInsideTool(inst) then
                addRemoteCandidate(inst, source)
            end
        else
            local okC, isContainer = pcall(function()
                return inst:IsA("Folder") or inst:IsA("Model") or inst:IsA("Tool") or inst:IsA("Configuration")
                    or inst:IsA("Actor") or inst:IsA("Backpack") or inst:IsA("PlayerGui") or inst:IsA("ScreenGui")
            end)
            if okC and isContainer then
                scanForRemotes(inst, depth + 1, source)
            end
        end
    end
end

local function scanToolRemotes()
    local tool = STATE.tool
    if tool ~= nil then
        STATE.scanBudget = math.max(STATE.scanBudget, 120)
        scanForRemotes(tool, 0, "Tool")
    end
end

local function scanAllRemotes(now)
    if now < (STATE.nextRemoteScan or 0) then return end
    STATE.nextRemoteScan = now + 3.0
    STATE.scanBudget = REMOTE_SCAN_BUDGET
    local lp = getLocalPlayer()
    if STATE.tool ~= nil then scanForRemotes(STATE.tool, 0, "Tool") end
    if lp ~= nil then
        local okC, ch = pcall(function() return lp.Character end)
        if okC and ch ~= nil then scanForRemotes(ch, 0, "Character") end
        local okB, bag = pcall(function() return lp:FindFirstChild("Backpack") end)
        if okB and bag ~= nil then scanForRemotes(bag, 0, "Backpack") end
        local okP, pg = pcall(function() return lp:FindFirstChildOfClass("PlayerGui") end)
        if okP and pg ~= nil then scanForRemotes(pg, 0, "PlayerGui") end
    end
    if STATE.scanBudget > 0 then scanForRemotes(service("ReplicatedStorage"), 0, "ReplicatedStorage") end
    if STATE.scanBudget > 0 and Workspace ~= nil then scanForRemotes(Workspace, 0, "Workspace") end
    STATE.fireRemoteDirty = true
end

local function refreshFireRemote(now)
    if STATE.fireRemote ~= nil and not STATE.fireRemoteDirty then
        local okP, parent = pcall(function() return STATE.fireRemote.Parent end)
        if okP and parent ~= nil then
            if now < (STATE.nextRemoteRefresh or 0) then return STATE.fireRemote end
        else
            STATE.fireRemote = nil
            STATE.fireRemoteDirty = true
        end
    end
    STATE.nextRemoteRefresh = now + 0.5
    STATE.fireRemoteDirty = false
    local best, bestScore = nil, -1
    for remote, _ in pairs(STATE.discovered) do
        local okP, parent = pcall(function() return remote.Parent end)
        if okP and parent ~= nil and isRemoteInstance(remote) then
            local score
            if isRemoteInsideTool(remote) then score = 3
            elseif looksLikeShootName(remote.Name) then score = 2
            else score = 1 end
            if score > bestScore then best, bestScore = remote, score end
        end
    end
    STATE.fireRemote = best
    STATE.fireRemoteName = best ~= nil and getFullName(best) or nil
    if best ~= nil then STATE.remoteFiringLogged = true end
    return best
end

local function getFireRemote()
    return refreshFireRemote(os.clock())
end

-- Find the firing origin among call arguments (nearby far-range Vector3 or CFrame near player).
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

-- Rewrite aim-like args on a copy: unit/local direction -> aimDir, far/zero point -> aimPoint,
-- CFrame -> lookAt. Near-camera origin vectors are left alone so the shot still starts at the player.
local function rewriteAimArgs(args, origin, aimDir, aimPoint)
    local newArgs = table.pack(table.unpack(args, 1, args.n))
    local vecCount, firstVec = 0, nil
    for i = 1, args.n do
        if typeof(args[i]) == "Vector3" then
            vecCount += 1
            if firstVec == nil then firstVec = i end
        end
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
            local isUnit = math.abs(mag - 1) <= 0.05
            local isDirLike = isUnit or (mag > 0.05 and mag < 0.85)
            local keepFirstAsOrigin = vecCount >= 2 and i == firstVec and not isUnit and mag > 0.85
            if keepFirstAsOrigin then
                -- first non-unit vector with more vectors behind it: shot origin, keep byte-for-byte
            elseif isDirLike and not replacedDir then
                newArgs[i] = aimDir * ((vecCount >= 2) and mag or ((mag > 0.85) and 1 or mag))
                replacedDir = true
                changed = true
            elseif (not replacedPoint) and (mag >= 0.85 or mag <= 0.05) then
                newArgs[i] = aimPoint
                replacedPoint = true
                changed = true
            elseif isDirLike and not replacedPoint then
                newArgs[i] = aimPoint
                replacedPoint = true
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

-- Called from hook interception. Returns rewritten args or nil to pass through unchanged.
local function processFire(remote, method, args)
    if not CONFIG.Enabled or STATE.unloaded or not STATE.active then return nil end
    if not STATE.silentSupported then return nil end
    local rec = STATE.target
    if rec == nil then return nil end
    local ch, hum, root = rec.char, rec.hum, rec.root
    if ch == nil or ch.Parent == nil or root == nil or root.Parent == nil or hum == nil or hum.Parent == nil then return nil end
    local hp = hum.Health
    if type(hp) ~= "number" or hp <= 0 then return nil end

    if STATE.remoteUseLogged[remote] == nil then
        STATE.remoteUseLogged[remote] = true
        print("[RivalsAimbot] firing remote used: " .. getFullName(remote) .. " via " .. tostring(method))
    end

    local hasAim = false
    for i = 1, args.n do
        local tv = typeof(args[i])
        if tv == "Vector3" or tv == "CFrame" then hasAim = true; break end
    end
    if not hasAim then
        if STATE.discovered[remote] ~= nil or looksLikeShootName(remote.Name) then
            STATE.noAimCalls = (STATE.noAimCalls or 0) + 1
            if STATE.noAimCalls >= 2 and STATE.silentSupported then
                STATE.silentSupported = false
                STATE.silentDead = true
                logOnce("noaim", getFullName(remote) .. " carries no Vector3/CFrame aim arguments; falling back to camera aim")
            end
        end
        return nil
    end
    STATE.noAimCalls = 0

    local camera = Workspace and Workspace.CurrentCamera
    local origin = detectOrigin(args, ESTATE.myChar, camera)
    local plan = resolveAimPoint(rec, origin, camera)
    if plan == nil then
        STATE.syntheticBlocked = true -- target temporarily not shootable (visibility/geometry), not a broken hook
        return nil
    end
    local newArgs = rewriteAimArgs(args, origin, plan.dir, plan.point)
    if newArgs == nil then
        if STATE.silentSupported then
            STATE.silentSupported = false
            STATE.silentDead = true
            logOnce("norewrite", getFullName(remote) .. " arguments could not be rewritten; falling back to camera aim")
        end
        return nil
    end
    STATE.lastShotAt = os.clock()
    STATE.shotIntercepted = (STATE.shotIntercepted or 0) + 1
    return newArgs
end

-- Never raises: decides whether this namecall is a firing remote call and rewrites it.
local function interceptNamecall(self, args, forcedMethod)
    local method = forcedMethod or getMethod()
    if method ~= "FireServer" and method ~= "InvokeServer" then return nil end
    if not isRemoteInstance(self) then return nil end
    if not isFireRemote(self) then return nil end
    return processFire(self, method, args)
end

local function tryHookFunction(remote, method)
    if not API.hookfunction then return false end
    local okFn, orig = pcall(function() return remote[method] end)
    if not okFn or type(orig) ~= "function" then return false end
    local function wrapper(self, ...)
        if not STATE.unloaded and STATE.active and STATE.target ~= nil then
            local args = table.pack(...)
            local ok, newArgs = pcall(interceptNamecall, remote, args, method)
            if ok and newArgs ~= nil then
                local ok2, r1, r2 = pcall(orig, self, table.unpack(newArgs, 1, newArgs.n))
                if ok2 then return r1, r2 end
                logOnce("hookcall", "hooked call failed: " .. tostring(r1))
                if STATE.syntheticPending then return nil end
                return orig(self, table.unpack(args, 1, args.n))
            end
            if not ok then logOnce("hookfn", "hookfunction error: " .. tostring(newArgs)) end
            if STATE.syntheticPending then return nil end
        elseif STATE.syntheticPending then
            return nil
        end
        return orig(self, ...)
    end
    local wrapped = wrapper
    if API.newcclosure then
        local okW, w = pcall(API.newcclosure, wrapper)
        if okW and type(w) == "function" then wrapped = w end
    end
    local ok, res = pcall(API.hookfunction, orig, wrapped)
    if ok then
        local prev = (type(res) == "function") and res or orig
        table.insert(STATE.hookedFns, { original = orig, backup = prev, hooked = wrapped, remote = remote, method = method })
        STATE.hookedByRemote = STATE.hookedByRemote or {}
        STATE.hookedByRemote[remote] = STATE.hookedByRemote[remote] or {}
        STATE.hookedByRemote[remote][method] = true
        return true
    end
    return false
end

local function installNamecallHook()
    if STATE.oldNamecall ~= nil then return true end
    if not API.hookmetamethod then return false end
    if not API.getnamecallmethod then
        logOnce("getmethod", "getnamecallmethod unavailable; cannot identify namecall method")
        return false
    end
    local function namecallHook(self, ...)
        if STATE.unloaded or not STATE.active or STATE.target == nil then
            if STATE.syntheticPending then return nil end
            return STATE.oldNamecall(self, ...)
        end
        local args = table.pack(...)
        local ok, newArgs = pcall(interceptNamecall, self, args, nil)
        if not ok then
            logOnce("hook", "namecall hook error: " .. tostring(newArgs))
            if STATE.syntheticPending then return nil end
            return STATE.oldNamecall(self, ...)
        end
        if newArgs ~= nil then
            local ok2, r1, r2 = pcall(STATE.oldNamecall, self, table.unpack(newArgs, 1, newArgs.n))
            if ok2 then return r1, r2 end
            logOnce("hookcall", "hooked call failed: " .. tostring(r1))
            if STATE.syntheticPending then return nil end
            return STATE.oldNamecall(self, table.unpack(args, 1, args.n))
        end
        if STATE.syntheticPending then return nil end
        return STATE.oldNamecall(self, ...)
    end
    local hookFn = namecallHook
    if API.newcclosure then
        local okW, w = pcall(API.newcclosure, namecallHook)
        if okW and type(w) == "function" then hookFn = w end
    end
    local ok, old = pcall(API.hookmetamethod, game, "__namecall", hookFn)
    if ok and type(old) == "function" then
        STATE.oldNamecall = old
        STATE.hookedNamecall = hookFn
        STATE.hookInstalled = true
        STATE.hookMode = "namecall"
        return true
    end
    logOnce("hookmeta", "hookmetamethod(__namecall) failed: " .. tostring(old))
    return false
end

local function hookFunctionOnDiscovered()
    if not API.hookfunction then return 0 end
    STATE.hookedByRemote = STATE.hookedByRemote or {}
    local count = 0
    for remote, _ in pairs(STATE.discovered) do
        local seen = STATE.hookedByRemote[remote] or {}
        STATE.hookedByRemote[remote] = seen
        if not seen.FireServer then
            if tryHookFunction(remote, "FireServer") then count += 1; seen.FireServer = true end
        end
        if not seen.InvokeServer then
            if tryHookFunction(remote, "InvokeServer") then count += 1; seen.InvokeServer = true end
        end
    end
    return count
end

local function installHooks()
    if STATE.hookInstalled then return true end
    if installNamecallHook() then return true end
    local count = hookFunctionOnDiscovered()
    if count > 0 then
        STATE.hookInstalled = true
        STATE.hookMode = "function"
        STATE.hookedMethods = count
        print("[RivalsAimbot] hookfunction fallback installed on " .. tostring(count) .. " remote methods")
        return true
    end
    return false
end

local function restoreHooks()
    if STATE.oldNamecall ~= nil then
        local restored = false
        if debug ~= nil and type(debug.setmetamethod) == "function" then
            restored = pcall(debug.setmetamethod, game, "__namecall", STATE.oldNamecall)
        end
        if not restored and API.hookmetamethod then
            pcall(API.hookmetamethod, game, "__namecall", STATE.oldNamecall)
        end
    end
    if API.restorefunction then
        for _, h in ipairs(STATE.hookedFns) do
            pcall(API.restorefunction, h.backup or h.original or h.orig)
        end
    end
    STATE.hookedFns = {}
    STATE.hookedByRemote = {}
    STATE.hookInstalled = false
    STATE.hookMode = nil
    STATE.oldNamecall = nil
    STATE.hookedNamecall = nil
    STATE.hookedMethods = 0
end

-- True when a live silent hook (namecall or per-function) is installed. No silentSupported check here.
local function hasSilentHook()
    if STATE.oldNamecall ~= nil then return true end
    return STATE.hookedFns ~= nil and #STATE.hookedFns > 0
end

-- Recompute whether silent aim is usable right now (hook + at least one remote + not dead).
local function refreshSilentSupport()
    STATE.silentSupported = (not STATE.unloaded) and (not STATE.silentDead)
        and ((STATE.discoveredCount or 0) > 0) and hasSilentHook()
    return STATE.silentSupported
end

-- Ensure discovered remotes get hooked when only hookfunction fallback is available.
local function ensureRemoteHooks()
    if STATE.hookInstalled and STATE.hookMode == "function" then
        local count = hookFunctionOnDiscovered()
        if count > 0 then
            STATE.hookedMethods = (STATE.hookedMethods or 0) + count
            print("[RivalsAimbot] hookfunction added on " .. tostring(count) .. " remote method(s)")
        end
    elseif (not STATE.hookInstalled) and (STATE.discoveredCount or 0) > 0 and API.hookfunction then
        local count = hookFunctionOnDiscovered()
        if count > 0 then
            STATE.hookInstalled = true
            STATE.hookMode = "function"
            STATE.hookedMethods = count
            print("[RivalsAimbot] hookfunction fallback installed on " .. tostring(count) .. " remote methods")
        end
    end
end

--============================== AIMBOT / AUTO FIRE ==============================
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
                if v ~= nil then
                    local n = string.lower(name)
                    if (string.find(n, "rate", 1, true)) and v > 1.5 then
                        local interval = 1 / v
                        if interval >= 0.01 and interval <= 5 then return interval end
                    elseif v > 0 and v <= 5 then
                        return v
                    end
                end
            end
        end
    end
    return nil
end

local function isToolReloading(tool, now)
    if tool == nil or tool.Parent == nil then return false end
    if now ~= nil and tool == STATE.reloadTool and now - (STATE.reloadAt or -100) < 0.12 then
        return STATE.reloading == true
    end
    local loading = false
    local okE, enabled = pcall(function() return tool.Enabled end)
    if okE and enabled == false then loading = true end
    local function finish(result)
        if now ~= nil then
            STATE.reloadTool = tool
            STATE.reloadAt = now
            STATE.reloading = result
        end
        return result
    end
    if loading then return finish(true) end
    local targets = { tool, tool.Parent, getLocalPlayer(), ESTATE.myChar }
    for _, obj in ipairs(targets) do
        if obj ~= nil then
            for _, attr in ipairs({ "Reloading", "IsReloading", "Reload", "ReloadingActive" }) do
                local okA, v = pcall(function() return obj:GetAttribute(attr) end)
                if okA and v ~= nil and (v == true or (type(v) == "number" and v > 0)) then return finish(true) end
            end
            for _, attr in ipairs({ "Ammo", "CurrentAmmo", "MagAmmo", "AmmoInMag", "AmmoInMagazine" }) do
                local okA, v = pcall(function() return obj:GetAttribute(attr) end)
                if okA and type(v) == "number" and v <= 0 then return finish(true) end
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
                        if d:IsA("BoolValue") then return d.Value == true end
                        if d:IsA("NumberValue") or d:IsA("IntValue") then return d.Value > 0 end
                        return false
                    end)
                    if okV and val == true then return finish(true) end
                elseif string.find(cn, "ammo", 1, true) and not string.find(cn, "max", 1, true) and not string.find(cn, "reserve", 1, true) then
                    local okV, val = pcall(function()
                        if d:IsA("NumberValue") or d:IsA("IntValue") then return d.Value end
                        return nil
                    end)
                    if okV and type(val) == "number" and val <= 0 then return finish(true) end
                end
            end
        end
    end
    return finish(false)
end

local function toolHasActivatedSignal(tool)
    if tool == nil then return false end
    local ok, sig = pcall(function() return tool.Activated end)
    return ok and sig ~= nil
end

local function getVim()
    local v = rawFetch("VirtualInputManager")
    if type(v) ~= "table" and type(v) ~= "userdata" then
        local okS, s = pcall(function() return game:GetService("VirtualInputManager") end)
        if okS then v = s end
    end
    return v
end

local function probeVimMethod(vim)
    if vim == nil then return nil end
    local ok, fn = pcall(function() return vim.SendMouseButtonEvent end)
    if ok and fn ~= nil then return "SendMouseButtonEvent" end
    ok, fn = pcall(function() return vim.SendMouseButtonEventAtInputPosition end)
    if ok and fn ~= nil then return "SendMouseButtonEventAtInputPosition" end
    return nil
end

-- Pick and log the active non-silent fire method ONCE per tool/method change.
local function resolvePhysicalMethod(tool, now)
    if STATE.fireMethod ~= nil and now - (STATE.fireMethodAt or 0) < 0.5 then return STATE.fireMethod end
    STATE.fireMethodAt = now
    local method = nil
    if API.firesignal and toolHasActivatedSignal(tool) then
        method = "firesignal"
    elseif tool ~= nil then
        local okA, act = pcall(function() return tool.Activate end)
        if okA and type(act) == "function" then method = "activate" end
    end
    if method == nil then
        local vim = getVim()
        local vimM = probeVimMethod(vim)
        if vimM ~= nil then method = vimM end
    end
    if method == nil and API.mouse1click then method = "mouse1click" end
    if method == nil and API.mouse1press and API.mouse1release then method = "mouse1press" end
    if method ~= STATE.fireMethod then
        STATE.fireMethod = method
        if method ~= nil then
            print("[RivalsAimbot] fire method: " .. tostring(method))
        end
    end
    return method
end

local function callPhysicalFire(tool, method)
    if method == nil then return false end
    if method == "firesignal" then
        if not (API.firesignal and tool ~= nil) then return false end
        local ok = pcall(function() return API.firesignal(tool.Activated) end)
        return ok
    elseif method == "activate" then
        if tool == nil then return false end
        local ok = pcall(function() tool:Activate() end)
        return ok
    elseif method == "SendMouseButtonEvent" then
        local vim = getVim()
        if vim == nil then return false end
        local cam = Workspace and Workspace.CurrentCamera
        local vp = (cam and cam.ViewportSize) or Vector2.new(1280, 720)
        local x, y = 8, math.floor((vp.Y or 720) * 0.5)
        local okD = pcall(function() vim:SendMouseButtonEvent(x, y, 0, true, game, 0) end)
        local okU = pcall(function() vim:SendMouseButtonEvent(x, y, 0, false, game, 0) end)
        return okD and okU
    elseif method == "SendMouseButtonEventAtInputPosition" then
        local vim = getVim()
        if vim == nil then return false end
        local cam = Workspace and Workspace.CurrentCamera
        local vp = (cam and cam.ViewportSize) or Vector2.new(1280, 720)
        local x, y = 8, math.floor((vp.Y or 720) * 0.5)
        local ok1 = pcall(function() vim:SendMouseButtonEventAtInputPosition(Vector2.new(x, y), 0, true, false) end)
        if ok1 then
            pcall(function() vim:SendMouseButtonEventAtInputPosition(Vector2.new(x, y), 0, false, false) end)
            return true
        end
        local okD = pcall(function() vim:SendMouseButtonEventAtInputPosition(x, y, 0, true, game, 0) end)
        if okD then pcall(function() vim:SendMouseButtonEventAtInputPosition(x, y, 0, false, game, 0) end) end
        return okD
    elseif method == "mouse1click" then
        if not API.mouse1click then return false end
        return pcall(API.mouse1click)
    elseif method == "mouse1press" then
        if not (API.mouse1press and API.mouse1release) then return false end
        local okP = pcall(API.mouse1press)
        local okR = pcall(API.mouse1release)
        return okP and okR
    end
    return false
end

local function warnNoFire()
    if STATE.fireWarned then return end
    STATE.fireWarned = true
    logOnce("nofire", "no fire method available (no hooked firing remote, firesignal, Activate, VirtualInputManager or mouse1click); auto-fire idle")
end

-- One shot through the silent remote or the physical fallback. Returns method string or nil.
local function fireOneShot(tool, now)
    local wantSilent = CONFIG.SilentAim == true and STATE.silentSupported and hasSilentHook()
    if wantSilent then
        local remote = getFireRemote()
        if remote ~= nil then
            local cam = Workspace and Workspace.CurrentCamera
            local origin = (cam and cam.CFrame.Position) or Vector3.zero
            local look = (cam and cam.CFrame.LookVector) or Vector3.new(0, 0, -1)
            local before = STATE.shotIntercepted or 0
            STATE.syntheticBlocked = false
            STATE.syntheticPending = true
            local ok, callErr = pcall(function() remote:FireServer(origin, look) end)
            STATE.syntheticPending = false
            if ok and (STATE.shotIntercepted or 0) > before then
                return "silent"
            end
            if STATE.syntheticBlocked then return nil end
            -- The hook did not recognize/rewrite the synthetic shot: never leave a raw remote call through.
            if STATE.silentSupported then
                STATE.silentSupported = false
                STATE.silentDead = true
                logOnce("nohookint", "firing remote was not intercepted/rewritten (" .. tostring(callErr or "no rewrite") .. "); falling back to camera aim")
            end
            return nil
        end
    end
    local method = resolvePhysicalMethod(tool, now)
    if method == nil then
        warnNoFire()
        return nil
    end
    local ok = callPhysicalFire(tool, method)
    if not ok then
        warnNoFire()
        return nil
    end
    return method
end

local function autoFireTick(now, tool, useSilent)
    if tool == nil or tool.Parent == nil then return false end
    if STATE.fireWarned then return false end
    if isToolReloading(tool, now) then return false end
    local delay = CONFIG.FireDelay
    if delay < 0.01 then delay = 0.01 end
    local weaponDelay = getToolFireDelay(tool)
    if weaponDelay ~= nil and weaponDelay > delay then delay = weaponDelay end
    if now - STATE.lastFire < delay - 0.0001 then return false end
    local method = fireOneShot(tool, now)
    if method == nil then return false end
    STATE.lastFire = now
    STATE.lastFireMethod = method
    if useSilent and method ~= "silent" then
        -- remote hook did not take: fall through to camera aim next frame
        STATE.lastModeReason = "remote hook did not rewrite the shot"
    end
    return true
end

-- Per-frame aimbot work. No waits, no Task.wait, no allocations of RaycastParams/Vector2 objects.
local function onRender(dt)
    if STATE.unloaded then return end
    local camera = Workspace and Workspace.CurrentCamera
    if camera == nil then return end
    local now = os.clock()
    STATE.lastRenderAt = now
    STATE.fpsFrames = (STATE.fpsFrames or 0) + 1
    if now - (STATE.fpsAt or 0) >= 0.5 then
        local elapsed = now - (STATE.fpsAt or 0)
        if elapsed > 0 then STATE.fps = STATE.fpsFrames / elapsed end
        STATE.fpsAt = now
        STATE.fpsFrames = 0
    end
    readPing(now)
    if now - (ESTATE.lastRefresh or -100) >= 0.5 or ESTATE.toolDirty then
        refreshAll(now, false)
    end
    if now >= (STATE.nextRemoteScan or 0) then
        scanAllRemotes(now)
        ensureRemoteHooks()
        refreshSilentSupport()
        STATE.fireRemoteDirty = true
    end
    local tool = STATE.tool
    if tool ~= STATE.currentTool then
        STATE.currentTool = tool
        STATE.lastTool = tool
        STATE.fireMethod = nil
        STATE.fireMethodAt = 0
        STATE.fireWarned = false
        STATE.lastFire = 0
        STATE.lastFireMethod = nil
        STATE.lastModeSilent = nil
        STATE.noAimCalls = 0
        STATE.silentDead = false
        STATE.reloadTool = nil
        STATE.nextRemoteScan = 0
        scanAllRemotes(now)
        ensureRemoteHooks()
        refreshSilentSupport()
        resolvePhysicalMethod(tool, now)
    end
    if tool ~= nil and now >= (STATE.nextToolRefresh or 0) then
        STATE.nextToolRefresh = now + 0.5
        refreshTool()
    end

    local helperOk, err = pcall(function()
        local assistOn = CONFIG.Enabled == true
        if IS_MOBILE and STATE.touchAim ~= true then assistOn = false end
        if not isLocalAlive() then assistOn = false end
        STATE.active = assistOn

        if not assistOn then
            STATE.target = nil
            STATE.targetUser = nil
            STATE.pendingUser = nil
            STATE.camMode = false
        else
            updateTarget(camera, now)
        end

        local rec = STATE.target
        if rec == nil or not STATE.active then return end

        local remote = getFireRemote()
        local useSilent = CONFIG.SilentAim == true and STATE.silentSupported and hasSilentHook() and remote ~= nil
        if CONFIG.SilentAim == true and not useSilent then
            STATE.lastModeReason = (remote == nil) and "no firing remote detected" or "silent hook unavailable"
        end

        if useSilent then
            STATE.camMode = false
            STATE.camAngle = 0
            if STATE.lastModeSilent ~= true then
                STATE.lastModeSilent = true
                print("[RivalsAimbot] mode: Silent Aim via " .. getFullName(remote))
            end
            if CONFIG.AutoFire == true and not STATE.uiBusy then
                autoFireTick(now, tool, true)
            end
            return
        end

        -- Camera Aim fallback: smooth toward the computed impact point every frame.
        STATE.camMode = true
        if STATE.lastModeSilent ~= false then
            STATE.lastModeSilent = false
            print("[RivalsAimbot] mode: Camera Aim (" .. tostring(STATE.lastModeReason or "silent unavailable") .. ")")
        end
        local camCF = camera.CFrame
        local camPos = camCF.Position
        local plan = resolveAimPoint(rec, camPos, camera)
        if plan == nil then return end
        local desired = CFrame.lookAt(camPos, camPos + plan.dir)
        local smooth = clamp(CONFIG.Smoothness or 6, 1, 10)
        local alpha = 1 - math.exp(-smooth * 10 * dt)
        alpha = clamp(alpha, 0, 1)
        local okSet, newCF = pcall(function() return camCF:Lerp(desired, alpha) end)
        if okSet and newCF ~= nil then
            local okAssign = pcall(function() camera.CFrame = newCF end)
            if okAssign then camCF = newCF end
        end
        local look = camCF.LookVector
        local dot = clamp(look:Dot(plan.dir), -1, 1)
        local angle = math.deg(math.acos(dot))
        STATE.camAngle = angle
        if CONFIG.AutoFire == true and angle <= FIRE_ANGLE_LIMIT and not STATE.uiBusy then
            autoFireTick(now, tool, false)
        end
    end)
    if not helperOk then
        logOnce("onrender", "aimbot frame error: " .. tostring(err))
    end
    pcall(UI.refreshStatus, false)
end

local renderConn = nil
local renderBound = false
local function bindRender()
    if renderConn ~= nil or renderBound then return true end
    if RunService == nil then return false end
    local okB, bound = pcall(function()
        if type(RunService.BindToRenderStep) == "function" then
            RunService:BindToRenderStep("RivalsAimbotCam", Enum.RenderPriority.Camera.Value + 1, function(dt)
                local ok, err = pcall(function() onRender(dt) end)
                if not ok then logOnce("renderstep", "render error: " .. tostring(err)) end
            end)
            return true
        end
        return false
    end)
    if okB and bound then
        renderBound = true
        return true
    end
    local sig = RunService.RenderStepped
    if sig ~= nil then
        local c = connect(sig, function(dt)
            local ok, err = pcall(function() onRender(dt) end)
            if not ok then logOnce("render", "render error: " .. tostring(err)) end
        end)
        if c ~= nil then
            renderConn = c
            table.insert(STATE.connections, c)
            return true
        end
    end
    return false
end

local function unbindRender()
    if renderBound and RunService ~= nil then
        pcall(function() RunService:UnbindFromRenderStep("RivalsAimbotCam") end)
        renderBound = false
    end
    if renderConn ~= nil then
        pcall(function() renderConn:Disconnect() end)
        renderConn = nil
    end
end

--============================== UI ==============================
UI.W, UI.H = 300, 360
UI.accentBindings = {}
UI.closePopups = {}
UI.controls = { toggles = {}, sliders = {}, dropdowns = {} }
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

local Theme = {
    accent = Color3.fromRGB(170, 90, 255),
    accentLight = Color3.fromRGB(212, 175, 255),
    accentDim = Color3.fromRGB(88, 45, 130),
    panel = Color3.fromRGB(18, 18, 24),
    danger = Color3.fromRGB(255, 84, 100),
}

local function uinew(className, props)
    local ok, inst = pcall(Instance.new, className)
    if not ok or inst == nil then return nil end
    if props then
        for k, v in pairs(props) do
            if k ~= "Parent" then pcall(function() inst[k] = v end) end
        end
        if props.Parent ~= nil then pcall(function() inst.Parent = props.Parent end) end
    end
    return inst
end

local function bindU(signal, tag, fn)
    if signal == nil then return nil end
    local c = connect(signal, safe("ui:" .. tag, fn))
    if c ~= nil then table.insert(STATE.uiConns, c) end
    return c
end

function UI.bindAccent(fn)
    table.insert(UI.accentBindings, fn)
    pcall(fn, Theme.accent, Theme.accentLight, Theme.accentDim)
end

function UI.applyAccent()
    for _, fn in ipairs(UI.accentBindings) do
        pcall(fn, Theme.accent, Theme.accentLight, Theme.accentDim)
    end
end

function UI.sectionLabel(parent, text)
    local lbl = uinew("TextLabel", {
        Parent = parent, BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 22), Font = FONT,
        Text = text, TextSize = 12, TextColor3 = COL.muted, TextXAlignment = Enum.TextXAlignment.Left, TextYAlignment = Enum.TextYAlignment.Bottom,
        Active = false,
    })
    if lbl ~= nil then
        uinew("UIPadding", { Parent = lbl, PaddingLeft = UDim.new(0, 2), PaddingBottom = UDim.new(0, 2) })
    end
    return lbl
end

-- Sliding switch built from Frame + knob; whole card is tappable (44 dp tall).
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

-- Slider with fill + 28 dp round knob. Responds to mouse and touch drag.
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
        if opts.format then return opts.format(v) end
        return string.format("%." .. tostring(prec) .. "f", v)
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
        if type(x) ~= "number" then return end
        local px = hit.AbsolutePosition.X
        local sw = hit.AbsoluteSize.X
        local t = clamp((x - px) / math.max(sw, 1), 0, 1)
        set(minV + (maxV - minV) * t, true)
    end
    local function beginDrag(input)
        if input == nil or input.Position == nil then return end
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
    bindU(UserInputService and UserInputService.TouchMoved, "slider", function(input)
        if dragging and input ~= nil and input.Position ~= nil then fromX(input.Position.X) end
    end)
    bindU(UserInputService and UserInputService.InputChanged, "slider", function(input)
        if not dragging or input == nil or input.Position == nil then return end
        local tt = input.UserInputType
        if tt == Enum.UserInputType.MouseMovement or tt == Enum.UserInputType.Touch then fromX(input.Position.X) end
    end)
    bindU(UserInputService and UserInputService.InputEnded, "slider", function(input)
        local tt = input and input.UserInputType
        if tt == Enum.UserInputType.MouseButton1 or tt == Enum.UserInputType.Touch then endDrag() end
    end)
    UI.bindAccent(function(a, l)
        fill.BackgroundColor3 = a
        knob.BackgroundColor3 = l
        knobStroke.Color = a
        valueLbl.TextColor3 = l
    end)
    paint(true)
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
    if btn == nil then return { set = function() end, get = function() return value end } end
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
        Parent = UI.holder or UI.root, Visible = false, Size = UDim2.fromOffset(150, #options * 44 + 8), BackgroundColor3 = COL.card, BackgroundTransparency = 0.03,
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
        if opts.onChange then
            local ok, err = pcall(opts.onChange, opt)
            if not ok then logOnce("dropdown-choose", "dropdown error: " .. tostring(err)) end
        end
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
        if popup == nil or not popup.Visible or input == nil then return end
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
        if not opts.danger then tween(btn, { BackgroundTransparency = 0.0, BackgroundColor3 = opts.hoverBg or Theme.accent, TextColor3 = COL.white }, 0.12) end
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

function UI.resolveParent()
    if API.gethui then
        local ok, h = pcall(API.gethui)
        if ok and typeof(h) == "Instance" then return h, "gethui" end
    end
    if CoreGui ~= nil then
        local ok, valid = pcall(function()
            local _ = CoreGui.ClassName
            return CoreGui ~= nil
        end)
        if ok and valid then return CoreGui, "CoreGui" end
    end
    local lp = getLocalPlayer()
    if lp ~= nil then
        local ok, pg = pcall(function() return lp:FindFirstChildOfClass("PlayerGui") end)
        if ok and pg ~= nil then return pg, "PlayerGui" end
    end
    return nil, "none"
end

function UI.readInsets()
    local l, t, r, b = 0, 0, 0, 0
    if GuiService then
        local ok, a, c = pcall(function() return GuiService:GetGuiInset() end)
        if ok then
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
    local s = math.min(STATE.vpW / 360, STATE.vpH / 520)
    return clamp(s, 0.6, 1.0)
end

function UI.setWindowPos(x, y)
    local s = UI.lastScale or 1
    local w = UI.W * s
    local h = UI.H * s
    local top = STATE.insetT or 0
    local maxX = STATE.vpW - w
    if maxX < 0 then maxX = 0 end
    local maxY = STATE.vpH - h
    if maxY < top then maxY = top end
    x = clamp(x, 0, maxX)
    y = clamp(y, top, maxY)
    UI.posX, UI.posY = x, y
    if UI.window ~= nil then pcall(function() UI.window.Position = UDim2.fromOffset(math.floor(x), math.floor(y)) end) end
end

function UI.updateFloats()
    local w, h = STATE.vpW, STATE.vpH
    local top = STATE.insetT or 0
    local x = math.max(4, w - 68)
    local bottom = math.min(h - 8, h - (STATE.insetB or 0) - 4)
    local aim = UI.aimBtn
    local fire = UI.fireBtn
    local panic = UI.panicBtn
    if aim ~= nil then pcall(function() aim.Position = UDim2.fromOffset(x, math.max(top, bottom - 56)) end) end
    if fire ~= nil then pcall(function() fire.Position = UDim2.fromOffset(x, math.max(top, bottom - 56 - 62)) end) end
    if panic ~= nil then pcall(function() panic.Position = UDim2.fromOffset(x, math.max(top, bottom - 56 - 124)) end) end
    if UI.floatBtn ~= nil then pcall(function() UI.floatBtn.Position = UDim2.fromOffset(x, math.max(top, bottom - 56 - 186)) end) end
end

function UI.layout(initial)
    if STATE.unloaded then return end
    local cam = Workspace and Workspace.CurrentCamera
    local vp = (cam and cam.ViewportSize) or nil
    if vp ~= nil then
        if typeof(vp) == "Vector2" and vp.X > 0 and vp.Y > 0 then
            STATE.vpW, STATE.vpH = math.floor(vp.X), math.floor(vp.Y)
        end
    end
    -- on desktop the camera ViewportSize updates with the window; still recompute inset every call
    UI.readInsets()
    STATE.centerX = STATE.vpW * 0.5
    STATE.centerY = STATE.vpH * 0.5
    local s = UI.computeScale()
    UI.lastScale = s
    local insetT = STATE.insetT or 0
    if UI.holder ~= nil then
        pcall(function() UI.holder.Size = UDim2.fromOffset(UI.W, UI.H) end)
        if UI.scaleObj ~= nil then pcall(function() UI.scaleObj.Scale = s end) end
        pcall(function() UI.holder.Visible = UI.visible == true and UI.minimized ~= true end)
    end
    if initial or UI.posX == nil or UI.posY == nil then
        local x = (STATE.vpW - UI.W * s) * 0.5
        local y = insetT + math.max(8, (STATE.vpH - UI.H * s) * 0.5 - 40)
        -- left aligned on narrow portrait screens so the floating buttons stay clear
        if STATE.vpW < 500 then x = 8 end
        if y + UI.H * s > STATE.vpH - 8 then y = math.max(insetT, STATE.vpH - UI.H * s - 8) end
        UI.setWindowPos(x, y)
    else
        UI.setWindowPos(UI.posX, UI.posY)
    end
    UI.updateFloats()
end

local function applyWindowVisibility()
    local shown = UI.visible == true and UI.minimized ~= true and STATE.unloaded ~= true
    if UI.holder ~= nil then pcall(function() UI.holder.Visible = shown end) end
    if UI.window ~= nil then pcall(function() UI.window.Active = shown end) end
    if UI.floatBtn ~= nil then pcall(function() UI.floatBtn.Visible = not shown end) end
    -- mobile AIM/FIRE buttons stay visible (also on PC: harmless clickable toggles)
    if not shown then
        for _, fn in ipairs(UI.closePopups) do pcall(fn) end
        if STATE.listening and STATE.listening.cancel then pcall(STATE.listening.cancel) end
    end
end

function UI.setOpen(v)
    UI.visible = v == true
    if UI.visible then UI.minimized = false end
    applyWindowVisibility()
end

function UI.setMinimized(v)
    UI.minimized = v == true
    if UI.minimized then UI.visible = false end
    applyWindowVisibility()
end

-- Button labels/colors reflecting live state.
function UI.refreshButtons()
    local did = false
    if UI.aimBtn ~= nil then
        local on = CONFIG.Enabled == true and (not IS_MOBILE or STATE.touchAim == true)
        local txt = on and "AIM ON" or "AIM OFF"
        if UI._aimText ~= txt then UI._aimText = txt; pcall(function() UI.aimBtn.Text = txt end) end
        local col = on and Theme.accent or COL.card
        local tc = on and COL.white or COL.subtext
        if UI._aimCol ~= col then
            UI._aimCol = col
            pcall(function() UI.aimBtn.BackgroundColor3 = col; UI.aimBtn.TextColor3 = tc end)
        end
        did = true
    end
    if UI.fireBtn ~= nil then
        local txt = CONFIG.AutoFire and "FIRE ON" or "FIRE OFF"
        if UI._fireText ~= txt then UI._fireText = txt; pcall(function() UI.fireBtn.Text = txt end) end
        local col = CONFIG.AutoFire and Theme.accent or COL.card
        local tc = CONFIG.AutoFire and COL.white or COL.subtext
        if UI._fireCol ~= col then
            UI._fireCol = col
            pcall(function() UI.fireBtn.BackgroundColor3 = col; UI.fireBtn.TextColor3 = tc end)
        end
        did = true
    end
    -- Keep panel widgets in sync when config is changed through the floating buttons or the debug API.
    if UI.controls ~= nil then
        for key, w in pairs(UI.controls.toggles or {}) do
            local want = CONFIG[key] == true
            if w.get ~= nil and w.set ~= nil and w.get() ~= want then pcall(w.set, want) end
        end
        for key, w in pairs(UI.controls.sliders or {}) do
            local want = CONFIG[key]
            if w.get ~= nil and w.set ~= nil and want ~= nil and w.get() ~= want then pcall(w.set, want) end
        end
        for key, w in pairs(UI.controls.dropdowns or {}) do
            local want = CONFIG[key]
            if w.get ~= nil and w.set ~= nil and want ~= nil and w.get() ~= want then pcall(w.set, want) end
        end
    end
    return did
end

-- Text for the 2-line status footer; no allocations when unchanged.
function UI.computeStatus(now)
    local targetOk = STATE.active and STATE.target ~= nil and targetValid(STATE.target)
    local remote = getFireRemote()
    local silentPossible = STATE.active == true and CONFIG.SilentAim == true and STATE.silentSupported and hasSilentHook() and remote ~= nil
    local mode = silentPossible and "SILENT" or "CAMERA"
    local targetTxt = targetOk and "yes" or "no"
    local line1 = "MODE: " .. mode .. " | TARGET: " .. targetTxt .. " | remotes: " .. tostring(STATE.discoveredCount or 0)

    local fireTxt
    if not targetOk then
        fireTxt = "FIRE: NO TARGET"
    elseif silentPossible then
        local okN, nm = pcall(function() return remote.Name end)
        fireTxt = "FIRE: silent (" .. tostring(okN and nm or "remote") .. ")"
    else
        local method = STATE.lastFireMethod or STATE.fireMethod
        if method ~= nil and method ~= "silent" then
            fireTxt = "FIRE: OK (" .. tostring(method) .. ")"
        elseif STATE.fireWarned then
            fireTxt = "FIRE: NO METHOD"
        else
            fireTxt = "FIRE: NO METHOD"
        end
    end
    if CONFIG.AutoFire ~= true then
        fireTxt = fireTxt .. " [auto off]"
    end
    local line2 = fireTxt .. " | FPS " .. tostring(math.floor((STATE.fps or 0) + 0.5))
    return line1, line2
end

function UI.refreshStatus(force)
    if UI.status1 == nil or UI.status2 == nil then return end
    local now = os.clock()
    if not force and now - (STATE.statusAt or 0) < 0.2 then return end
    STATE.statusAt = now
    local ok, l1, l2 = pcall(UI.computeStatus, now)
    if not ok or l1 == nil then return end
    if force or UI._status1 ~= l1 then UI._status1 = l1; pcall(function() UI.status1.Text = l1 end) end
    if force or UI._status2 ~= l2 then UI._status2 = l2; pcall(function() UI.status2.Text = l2 end) end
    if force or UI._statusMode ~= l1 then
        UI._statusMode = l1
        local silent = string.find(l1, "MODE: SILENT", 1, true) ~= nil
        pcall(function() UI.status1.TextColor3 = silent and Theme.accentLight or COL.subtext end)
    end
end

local function attachGuiHooks()
    if UI.gui == nil then return end
    local guiRef = UI.gui
    bindU(guiRef.AncestryChanged, "ui-ancestry", function()
        if STATE.unloaded or UI.gui ~= guiRef then return end
        if guiRef.Parent == nil then UI.scheduleRebuild() end
    end)
    bindU(guiRef.Destroying, "ui-destroy", function()
        if STATE.unloaded then return end
        if UI.gui == guiRef then
            UI.gui = nil
            UI.scheduleRebuild()
        end
    end)
    bindU(UI.holder and UI.holder.AncestryChanged, "holder-ancestry", function()
        if STATE.unloaded then return end
        if UI.holder ~= nil and UI.holder.Parent == nil then UI.scheduleRebuild() end
    end)
end

function UI.destroyGuiOnly()
    disconnectList(STATE.uiConns)
    UI.closePopups = {}
    UI.accentBindings = {}
    UI.controls = { toggles = {}, sliders = {}, dropdowns = {} }
    if STATE.listening and STATE.listening.cancel then pcall(STATE.listening.cancel) end
    STATE.listening = nil
    STATE.uiBusy = false
    local old = UI.gui
    UI.gui = nil
    UI.root = nil
    UI.holder, UI.window, UI.content, UI.floatBtn = nil, nil, nil, nil
    UI.aimBtn, UI.fireBtn, UI.panicBtn, UI.minBtn, UI.closeBtn, UI.status1, UI.status2 = nil, nil, nil, nil, nil, nil, nil
    UI.visible = false
    UI.minimized = false
    UI.posX, UI.posY = nil, nil
    if old ~= nil then pcall(function() old:Destroy() end) end
end

function UI.destroy()
    UI.destroyGuiOnly()
    STATE.uiBuilt = false
    if API.setthreadidentity and mainThreadIdentity ~= nil then pcall(API.setthreadidentity, mainThreadIdentity) end
end

local function makeFloatingButton(text, bg, strokeColor)
    local b = uinew("TextButton", {
        Size = UDim2.fromOffset(56, 56), Position = UDim2.fromOffset(0, 0), BackgroundColor3 = bg, BackgroundTransparency = 0.02,
        AutoButtonColor = false, Text = text, Font = FONT, TextSize = 12, TextColor3 = COL.white, BorderSizePixel = 0,
        Active = true, ZIndex = 30,
    })
    if b == nil then return nil end
    uinew("UICorner", { Parent = b, CornerRadius = UDim.new(1, 0) })
    uinew("UIStroke", { Parent = b, Color = strokeColor or COL.white, Transparency = 0.55, Thickness = 1.5 })
    return b
end

function UI.build()
    if STATE.rebuilding then return false end
    STATE.rebuilding = true
    local ok, res = xpcall(function() return UI._build() end, function(e) return tostring(e) .. "\n" .. debug.traceback() end)
    STATE.rebuilding = false
    if not ok then
        logOnce("uibuild", "UI build failed: " .. tostring(res))
        STATE.uiBuilt = false
        return false
    end
    return res == true
end

function UI._build()
    UI.destroyGuiOnly()
    STATE.uiBuilt = false

    local parent, parentName = UI.resolveParent()
    if parent == nil then
        logOnce("uiparent", "no GUI parent available (gethui/CoreGui/PlayerGui); running without UI")
        return false
    end

    local gui = uinew("ScreenGui", {
        Name = "RivalsAimbotUI", ResetOnSpawn = false, IgnoreGuiInset = true, DisplayOrder = 999, Enabled = true,
        ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
    })
    if gui == nil then logOnce("guinew", "ScreenGui creation failed"); return false end
    pcall(function() gui.Parent = parent end)
    if gui.Parent == nil and CoreGui ~= nil and parentName ~= "CoreGui" then
        pcall(function() gui.Parent = CoreGui end)
        parentName = "CoreGui"
    end
    if gui.Parent == nil then logOnce("uiparent2", "ScreenGui refused by gethui/CoreGui/PlayerGui"); pcall(function() gui:Destroy() end); return false end
    if API.protect_gui then pcall(API.protect_gui, gui) end
    UI.gui = gui
    UI.parentName = parentName
    UI.parentRef = parent

    -- Floating AIM/FIRE/PANIC + reopen button (direct ScreenGui children; never scaled with the window).
    local aimBtn = makeFloatingButton("AIM OFF", COL.card, Theme.accent)
    local fireBtn = makeFloatingButton("FIRE ON", Theme.accent, Theme.accentLight)
    local panicBtn = makeFloatingButton("PANIC", Color3.fromRGB(150, 28, 44), Theme.danger)
    local floatBtn = makeFloatingButton("R", Theme.accent, Theme.accentLight)
    if floatBtn ~= nil then floatBtn.Text = "R"; floatBtn.TextSize = 20 end
    if aimBtn ~= nil then aimBtn.Name = "AimButton" end
    if fireBtn ~= nil then fireBtn.Name = "FireButton" end
    if panicBtn ~= nil then panicBtn.Name = "PanicButton" end
    if floatBtn ~= nil then floatBtn.Name = "FloatButton" end
    if aimBtn ~= nil then pcall(function() aimBtn.Parent = gui end) end
    if fireBtn ~= nil then pcall(function() fireBtn.Parent = gui end) end
    if panicBtn ~= nil then pcall(function() panicBtn.Parent = gui end) end
    if floatBtn ~= nil then pcall(function() floatBtn.Parent = gui end) end
    UI.aimBtn, UI.fireBtn, UI.panicBtn, UI.floatBtn = aimBtn, fireBtn, panicBtn, floatBtn

    if aimBtn ~= nil then
        bindU(aimBtn.MouseButton1Click, "fab-aim", function()
            INIT.toggleAim()
        end)
    end
    if fireBtn ~= nil then
        bindU(fireBtn.MouseButton1Click, "fab-fire", function()
            INIT.toggleFire()
        end)
    end
    if panicBtn ~= nil then
        bindU(panicBtn.MouseButton1Click, "fab-panic", function()
            INIT.panic()
        end)
    end
    if floatBtn ~= nil then
        bindU(floatBtn.MouseButton1Click, "fab-open", function()
            UI.setOpen(true)
        end)
    end

    -- Scaled window holder.
    local holder = uinew("Frame", {
        Parent = gui, Name = "Holder", BackgroundTransparency = 1, Size = UDim2.fromOffset(UI.W, UI.H), Position = UDim2.fromOffset(0, 0),
        ClipsDescendants = false, Active = false, ZIndex = 5,
    })
    if holder == nil then logOnce("holder", "holder creation failed"); return false end
    local scale = uinew("UIScale", { Parent = holder, Scale = 1 })
    local window = uinew("Frame", {
        Parent = holder, Name = "Window", BackgroundColor3 = Theme.panel, BackgroundTransparency = 0.04, BorderSizePixel = 0,
        Size = UDim2.new(1, 0, 1, 0), Position = UDim2.fromOffset(0, 0), Active = true, ClipsDescendants = true, ZIndex = 6,
    })
    if window == nil then logOnce("window", "window creation failed"); return false end
    uinew("UICorner", { Parent = window, CornerRadius = UDim.new(0, 12) })
    local windowStroke = uinew("UIStroke", { Parent = window, Color = COL.white, Transparency = 0.82, Thickness = 1 })
    pcall(function() windowStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border end)
    UI.holder, UI.window, UI.scaleObj = holder, window, scale
    UI.root = window

    -- Header.
    local header = uinew("Frame", {
        Parent = window, Name = "Header", BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 52), Position = UDim2.fromOffset(0, 0), Active = true, ZIndex = 8,
    })
    UI.header = header
    if header ~= nil then
        uinew("Frame", { Parent = window, BackgroundColor3 = COL.white, BackgroundTransparency = 0.86, BorderSizePixel = 0, Position = UDim2.fromOffset(0, 52), Size = UDim2.new(1, 0, 0, 1), Active = false, ZIndex = 9 })
        local title = uinew("TextLabel", {
            Parent = header, BackgroundTransparency = 1, Position = UDim2.fromOffset(12, 3), Size = UDim2.fromOffset(82, 24), Font = FONT,
            Text = "RIVALS", TextSize = 17, TextColor3 = COL.text, TextXAlignment = Enum.TextXAlignment.Left, Active = false, ZIndex = 9,
        })
        local badge = uinew("TextLabel", {
            Parent = header, BackgroundTransparency = 1, Position = UDim2.fromOffset(82, 6), Size = UDim2.fromOffset(46, 18), Font = FONT,
            Text = "v3.0", TextSize = 11, TextColor3 = Theme.accentLight, TextXAlignment = Enum.TextXAlignment.Left, Active = false, ZIndex = 9,
        })
        local sub = uinew("TextLabel", {
            Parent = header, BackgroundTransparency = 1, Position = UDim2.fromOffset(12, 25), Size = UDim2.fromOffset(150, 16), Font = FONT,
            Text = IS_MOBILE and "mobile touch" or "PC input", TextSize = 10, TextColor3 = COL.muted, TextXAlignment = Enum.TextXAlignment.Left, Active = false, ZIndex = 9,
        })
        local minBtn = uinew("TextButton", {
            Parent = header, Name = "MinButton", Position = UDim2.fromOffset(UI.W - 96, 4), Size = UDim2.fromOffset(44, 44), BackgroundColor3 = COL.card, BackgroundTransparency = 0.35,
            AutoButtonColor = false, Text = "-", Font = FONT, TextSize = 20, TextColor3 = COL.text, BorderSizePixel = 0, Active = true, ZIndex = 10,
        })
        local closeBtn = uinew("TextButton", {
            Parent = header, Name = "CloseButton", Position = UDim2.fromOffset(UI.W - 48, 4), Size = UDim2.fromOffset(44, 44), BackgroundColor3 = COL.card, BackgroundTransparency = 0.35,
            AutoButtonColor = false, Text = "X", Font = FONT, TextSize = 15, TextColor3 = COL.text, BorderSizePixel = 0, Active = true, ZIndex = 10,
        })
        if minBtn ~= nil then
            uinew("UICorner", { Parent = minBtn, CornerRadius = UDim.new(0, 9) })
            bindU(minBtn.MouseButton1Click, "min", function() UI.setMinimized(true) end)
        end
        if closeBtn ~= nil then
            uinew("UICorner", { Parent = closeBtn, CornerRadius = UDim.new(0, 9) })
            bindU(closeBtn.MouseButton1Click, "close", function() UI.setOpen(false) end)
        end
        UI.minBtn, UI.closeBtn = minBtn, closeBtn
        UI.title, UI.badge, UI.sub = title, badge, sub
        UI.bindAccent(function(a, l)
            if badge ~= nil then badge.TextColor3 = l end
            if floatBtn ~= nil then floatBtn.BackgroundColor3 = a end
            if windowStroke ~= nil then windowStroke.Color = l end
        end)
        -- Window drag from the header (mouse or touch, multi-touch safe via one drag id).
        local dragActive = false
        local dragId = nil
        local dragStartX, dragStartY, baseX, baseY = 0, 0, 0, 0
        local function dragEnd()
            dragActive = false
            dragId = nil
            STATE.uiBusy = false
        end
        bindU(header.InputBegan, "drag-start", function(input)
            if input == nil or UI.visible ~= true then return end
            local tt = input.UserInputType
            if tt ~= Enum.UserInputType.MouseButton1 and tt ~= Enum.UserInputType.Touch then return end
            -- do not start drag when the press is on minimize/close
            local pos = input.Position
            if pos == nil then return end
            if minBtn ~= nil then
                local p, s = minBtn.AbsolutePosition, minBtn.AbsoluteSize
                if p ~= nil and s ~= nil and pos.X >= p.X and pos.X <= p.X + s.X and pos.Y >= p.Y and pos.Y <= p.Y + s.Y then return end
            end
            if closeBtn ~= nil then
                local p, s = closeBtn.AbsolutePosition, closeBtn.AbsoluteSize
                if p ~= nil and s ~= nil and pos.X >= p.X and pos.X <= p.X + s.X and pos.Y >= p.Y and pos.Y <= p.Y + s.Y then return end
            end
            dragActive = true
            dragId = input.UserInputId or input
            dragStartX, dragStartY = pos.X, pos.Y
            baseX, baseY = UI.posX or 0, UI.posY or 0
            STATE.uiBusy = true
        end)
        bindU(UserInputService and UserInputService.InputChanged, "drag-move", function(input)
            if not dragActive or input == nil or input.Position == nil then return end
            if dragId ~= nil and input.UserInputId ~= nil and input.UserInputId ~= dragId then return end
            local tt = input.UserInputType
            if tt ~= Enum.UserInputType.MouseMovement and tt ~= Enum.UserInputType.Touch then return end
            local pos = input.Position
            local scale = UI.lastScale or 1
            if scale <= 0 then scale = 1 end
            local useX, useY = (pos.X - dragStartX) / scale, (pos.Y - dragStartY) / scale
            -- Pointer positions are screen px; window logical coordinates are scaled by UIScale.
            UI.setWindowPos(baseX + useX, baseY + useY)
        end)
        bindU(UserInputService and UserInputService.InputEnded, "drag-end", function(input)
            if not dragActive or input == nil then return end
            if dragId ~= nil and input.UserInputId ~= nil and input.UserInputId ~= dragId then return end
            local tt = input.UserInputType
            if tt == Enum.UserInputType.MouseButton1 or tt == Enum.UserInputType.Touch then dragEnd() end
        end)
        bindU(UserInputService and UserInputService.TouchEnded, "drag-touchend", function(input)
            if dragActive then dragEnd() end
        end)
        table.insert(UI.closePopups, function() dragEnd() end)
    end

    -- Scrolling page.
    local footerH = 60
    local page = uinew("ScrollingFrame", {
        Parent = window, Name = "Controls", BackgroundTransparency = 1, BorderSizePixel = 0, Position = UDim2.fromOffset(0, 53),
        Size = UDim2.new(1, 0, 1, -(53 + footerH)), CanvasSize = UDim2.new(0, 0, 0, 0), AutomaticCanvasSize = Enum.AutomaticSize.Y,
        ScrollBarThickness = 4, ScrollBarImageColor3 = Theme.accent, ScrollingDirection = Enum.ScrollingDirection.Y,
        Active = true, ZIndex = 8,
    })
    if page == nil then logOnce("page", "controls page creation failed"); return false end
    local pad = uinew("UIPadding", { Parent = page, PaddingLeft = UDim.new(0, 10), PaddingRight = UDim.new(0, 10), PaddingTop = UDim.new(0, 4), PaddingBottom = UDim.new(0, 8) })
    local layout = uinew("UIListLayout", { Parent = page, FillDirection = Enum.FillDirection.Vertical, SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 6) })
    UI.page, UI.pad, UI.layoutObj = page, pad, layout
    UI.content = page

    local order = 0
    local function addOrder(inst)
        if inst == nil then return nil end
        order += 1
        pcall(function() inst.LayoutOrder = order end)
        return inst
    end
    local function addSection(text)
        return addOrder(UI.sectionLabel(page, text))
    end
    local function addToggle(key, label, onChange)
        local w = UI.makeToggle(page, {
            label = label, value = CONFIG[key] == true,
            onChange = function(v)
                CONFIG[key] = v
                if onChange then onChange(v) end
                requestSave()
                UI.refreshButtons()
                UI.refreshStatus(true)
            end,
        })
        addOrder(w.card)
        UI.controls.toggles[key] = w
        return w
    end
    local function addSlider(key, label, fmt, onChange)
        local r = RANGES[key]
        local w = UI.makeSlider(page, {
            label = label, min = r[1], max = r[2], step = r[3], precision = r[4], value = CONFIG[key], format = fmt,
            onChange = function(v)
                CONFIG[key] = v
                if onChange then onChange(v) end
                requestSave()
            end,
        })
        addOrder(w.row)
        UI.controls.sliders[key] = w
        return w
    end

    addSection("AIMBOT")
    addToggle("Enabled", "Aimbot", function(v)
        if IS_MOBILE then STATE.touchAim = v else STATE.touchAim = v end
        STATE.target = nil; STATE.targetUser = nil; STATE.lastFire = 0; STATE.fireWarned = false
    end)
    addToggle("AutoFire", "Auto Fire", function(v)
        STATE.touchFire = v == true
        STATE.lastFire = 0; STATE.fireWarned = false; STATE.lastFireMethod = nil
    end)
    addToggle("SilentAim", "Silent Aim (off = Camera)", function(v)
        if v then
            STATE.silentDead = false
            STATE.noAimCalls = 0
        end
        refreshSilentSupport()
        STATE.target = nil; STATE.targetUser = nil; STATE.lastModeSilent = nil; STATE.camPoint = nil; STATE.camPointDirty = true; STATE.lastFire = 0
    end)
    addToggle("VisibleCheck", "Visible Check")
    addToggle("TeamCheck", "Team Check", function(v) STATE.target = nil; STATE.targetUser = nil end)
    addSlider("FOV", "FOV (px)", function(v) return string.format("%d px", math.floor(v + 0.5)) end)
    addSlider("HeadChance", "Head %", function(v) return string.format("%d%%", math.floor(v + 0.5)) end)
    addSlider("Smoothness", "Smoothness", function(v) return string.format("%.0f / 10", v) end)
    addSlider("ReactionMs", "Reaction", function(v) return string.format("%d ms", math.floor(v + 0.5)) end)
    addSlider("MissChance", "Miss Chance", function(v) return string.format("%.1f%%", v) end)
    addSlider("FireDelay", "Fire Delay", function(v) return string.format("%.2f s", v) end)
    addSlider("BulletSpeed", "Bullet Speed", function(v) return string.format("%d st/s", math.floor(v + 0.5)) end)
    addToggle("Hitscan", "Hitscan prediction (ping/2)")
    local dd = UI.makeDropdown(page, {
        label = "Priority", options = PRIORITIES, value = CONFIG.Priority,
        onChange = function(v) CONFIG.Priority = v; requestSave(); STATE.target = nil; STATE.targetUser = nil end,
    })
    addOrder(dd.row)
    UI.controls.dropdowns.Priority = dd

    -- Footer: 2-line live status.
    local footer = uinew("Frame", {
        Parent = window, Name = "Status", BackgroundColor3 = Theme.panel, BackgroundTransparency = 0.02, BorderSizePixel = 0,
        Position = UDim2.new(0, 0, 1, -footerH), Size = UDim2.new(1, 0, 0, footerH), Active = false, ZIndex = 9,
    })
    if footer ~= nil then
        uinew("Frame", { Parent = footer, BackgroundColor3 = COL.white, BackgroundTransparency = 0.86, BorderSizePixel = 0, Position = UDim2.fromOffset(0, 0), Size = UDim2.new(1, 0, 0, 1), Active = false })
        local s1 = uinew("TextLabel", {
            Parent = footer, BackgroundTransparency = 1, Position = UDim2.fromOffset(10, 6), Size = UDim2.new(1, -20, 0, 24), Font = FONT,
            Text = "MODE: CAMERA | TARGET: no | remotes: 0", TextSize = 11, TextColor3 = COL.subtext, TextXAlignment = Enum.TextXAlignment.Left,
            TextTruncate = Enum.TextTruncate.AtEnd, Active = false, ZIndex = 10,
        })
        local s2 = uinew("TextLabel", {
            Parent = footer, BackgroundTransparency = 1, Position = UDim2.fromOffset(10, 29), Size = UDim2.new(1, -20, 0, 24), Font = FONT,
            Text = "FIRE: NO TARGET | FPS 60", TextSize = 11, TextColor3 = COL.text, TextXAlignment = Enum.TextXAlignment.Left,
            TextTruncate = Enum.TextTruncate.AtEnd, Active = false, ZIndex = 10,
        })
        UI.status1, UI.status2, UI.footer = s1, s2, footer
    end

    UI.visible = true
    UI.minimized = false
    STATE.uiBuilt = true
    STATE.uiBuiltAt = os.clock()
    UI.layout(true)
    attachGuiHooks()
    UI.refreshButtons()
    UI.refreshStatus(true)
    applyWindowVisibility()
    if STATE.lastModeSilent == nil then UI.layout(false) end
    return true
end

-- Keep the 2-line footer, buttons and FPS fresh at 5 Hz from a detached driver.
function UI.watchdog(now)
    if STATE.unloaded then return end
    local gui = UI.gui
    if gui ~= nil then
        local okP, par = pcall(function() return gui.Parent end)
        if not okP or par == nil then
            if now - (STATE.lastRebuild or -100) >= REBUILD_MIN_INTERVAL then UI.scheduleRebuild() end
            return
        end
    elseif not STATE.rebuilding and not STATE.uiBusy and now - (STATE.lastRebuild or -100) >= REBUILD_MIN_INTERVAL then
        UI.scheduleRebuild()
        return
    end
    if UI.holder ~= nil then
        local okH, hp = pcall(function() return UI.holder.Parent end)
        if not okH or hp == nil then
            if now - (STATE.lastRebuild or -100) >= REBUILD_MIN_INTERVAL then UI.scheduleRebuild() end
            return
        end
    end
    UI.refreshButtons()
    UI.refreshStatus(false)
end

function UI.scheduleRebuild()
    if STATE.unloaded or STATE.rebuilding then return end
    if STATE.rebuildScheduled then return end
    local now = os.clock()
    if now - (STATE.lastRebuild or -100) < REBUILD_MIN_INTERVAL then return end
    STATE.rebuildScheduled = true
    task.spawn(safe0("ui-rebuild", function()
        sleepSeconds(0.5)
        STATE.rebuildScheduled = false
        if STATE.unloaded or STATE.rebuilding then return end
        local now2 = os.clock()
        if now2 - (STATE.lastRebuild or -100) < REBUILD_MIN_INTERVAL then return end
        if UI.build() then
            STATE.lastRebuild = os.clock()
            print("[RivalsAimbot] UI rebuilt (destroy/reparent recovery)")
        end
    end))
end

function UI.recreateNow()
    if STATE.unloaded or STATE.rebuilding then return false end
    if os.clock() - (STATE.lastRebuild or -100) < REBUILD_MIN_INTERVAL then return false end
    local ok = UI.build()
    if ok then STATE.lastRebuild = os.clock() end
    return ok
end

--============================== INIT ==============================
local apiRef = nil

local function resetTargetState()
    STATE.target = nil
    STATE.targetUser = nil
    STATE.pendingUser = nil
    STATE.lastFire = 0
    STATE.fireWarned = false
    STATE.lastFireMethod = nil
    STATE.camMode = false
end

local function addConn(list, signal, tag, fn)
    local c = connect(signal, safe0(tag, fn))
    if c ~= nil then table.insert(list, c) end
    return c
end

local function onViewportMaybeChanged()
    if STATE.unloaded then return end
    local cam = Workspace and Workspace.CurrentCamera
    local vp = cam and cam.ViewportSize
    if typeof(vp) == "Vector2" and vp.X > 0 and vp.Y > 0 then
        local nw, nh = math.floor(vp.X), math.floor(vp.Y)
        if nw ~= STATE.vpW or nh ~= STATE.vpH then
            STATE.vpW, STATE.vpH = nw, nh
            STATE.centerX, STATE.centerY = nw * 0.5, nh * 0.5
        end
    end
    pcall(UI.layout, false)
    pcall(UI.refreshStatus, true)
end

local function watchCamera()
    if STATE.unloaded then return end
    local cam = Workspace and Workspace.CurrentCamera
    if cam == nil or cam == STATE.watchedCam then return end
    disconnectList(STATE.camConns)
    STATE.watchedCam = cam
    local okS, sig = pcall(function() return cam:GetPropertyChangedSignal("ViewportSize") end)
    if okS and sig ~= nil then
        addConn(STATE.camConns, sig, "viewport", onViewportMaybeChanged)
    end
end

local function onLocalCharacter()
    ESTATE.dirty = true
    ESTATE.toolDirty = true
    STATE.toolDirty = true
    STATE.fireRemoteDirty = true
    STATE.silentDead = false
    STATE.noAimCalls = 0
    STATE.nextRemoteScan = 0
    STATE.fireMethod = nil
    STATE.fireMethodAt = 0
    STATE.reloadTool = nil
    STATE.lastModeSilent = nil
    resetTargetState()
end

local function handleHotkey(input, gameProcessed)
    if STATE.unloaded or input == nil then return end
    if gameProcessed == true then return end
    local key = eventKey(input)
    if key == nil then return end
    local keys = CONFIG.Keys or DEFAULT_CONFIG.Keys
    if key == keys.ToggleAimbot then
        INIT.toggleAim()
    elseif key == keys.ToggleUI then
        if UI.visible == true then UI.setOpen(false) else UI.setOpen(true) end
    elseif key == keys.Panic then
        INIT.unload()
    end
end

local function bindEvents()
    if Players ~= nil then
        local okA, sigA = pcall(function() return Players.PlayerAdded end)
        if okA and sigA ~= nil then
            addConn(STATE.connections, sigA, "player-added", function() ESTATE.dirty = true end)
        end
        local okR, sigR = pcall(function() return Players.PlayerRemoving end)
        if okR and sigR ~= nil then
            addConn(STATE.connections, sigR, "player-removing", function(plr)
                ESTATE.dirty = true
                if STATE.target ~= nil and STATE.target.player == plr then resetTargetState() end
                if plr ~= nil then ESTATE.records[plr] = nil end
            end)
        end
    end
    local lp = getLocalPlayer()
    if lp ~= nil then
        local okCA, sigCA = pcall(function() return lp.CharacterAdded end)
        if okCA and sigCA ~= nil then
            addConn(STATE.charConns, sigCA, "char-added", onLocalCharacter)
        end
        local okCR, sigCR = pcall(function() return lp.CharacterRemoving end)
        if okCR and sigCR ~= nil then
            addConn(STATE.charConns, sigCR, "char-removing", onLocalCharacter)
        end
    end
    if UserInputService ~= nil then
        local okIB, sigIB = pcall(function() return UserInputService.InputBegan end)
        if okIB and sigIB ~= nil then
            addConn(STATE.connections, sigIB, "hotkey", handleHotkey)
        end
    end
    if Workspace ~= nil then
        local okW, sigW = pcall(function() return Workspace:GetPropertyChangedSignal("CurrentCamera") end)
        if okW and sigW ~= nil then
            addConn(STATE.connections, sigW, "camera-changed", function()
                watchCamera()
                onViewportMaybeChanged()
            end)
        end
    end
    watchCamera()
    onViewportMaybeChanged()
end

local function startWatchdog()
    if STATE.watchdogRunning then return end
    STATE.watchdogRunning = true
    local spawned = pcall(function()
        task.spawn(safe0("watchdog", function()
            while not STATE.unloaded do
                sleepSeconds(0.2)
                if STATE.unloaded then break end
                local now = os.clock()
                if now - (STATE.lastWatchdog or 0) >= WATCHDOG_INTERVAL then
                    STATE.lastWatchdog = now
                    pcall(watchCamera)
                    pcall(UI.layout, false)
                    pcall(UI.watchdog, now)
                end
            end
            STATE.watchdogRunning = false
        end))
    end)
    if not spawned then logOnce("watchdog-spawn", "task.spawn unavailable; watchdog not started") end
end

local function exportApi()
    local api = {
        Version = VERSION,
        Config = CONFIG,
        State = STATE,
        Enable = function(v)
            local on = v == true
            CONFIG.Enabled = on
            if IS_MOBILE then STATE.touchAim = on end
            STATE.active = on and (not IS_MOBILE or STATE.touchAim == true)
            resetTargetState()
            requestSave()
            pcall(UI.refreshButtons)
            pcall(UI.refreshStatus, true)
        end,
        SetSilent = function(v)
            local on = v == true
            CONFIG.SilentAim = on
            if on then
                STATE.silentDead = false
                STATE.noAimCalls = 0
            end
            STATE.lastModeSilent = nil
            refreshSilentSupport()
            requestSave()
            pcall(UI.refreshButtons)
            pcall(UI.refreshStatus, true)
        end,
        SetAutoFire = function(v)
            CONFIG.AutoFire = v == true
            STATE.touchFire = CONFIG.AutoFire == true
            STATE.lastFire = 0
            STATE.fireWarned = false
            STATE.lastFireMethod = nil
            requestSave()
            pcall(UI.refreshButtons)
            pcall(UI.refreshStatus, true)
        end,
        Unload = function() INIT.unload() end,
    }
    apiRef = api
    local ok = pcall(function() genv.RivalsAimbot = api end)
    if not ok then logOnce("api-export", "could not write getgenv().RivalsAimbot") end
    return api
end

function INIT.toggleAim()
    if IS_MOBILE then
        STATE.touchAim = not STATE.touchAim
    else
        CONFIG.Enabled = not CONFIG.Enabled
    end
    STATE.active = CONFIG.Enabled == true and (not IS_MOBILE or STATE.touchAim == true)
    resetTargetState()
    requestSave()
    pcall(UI.refreshButtons)
    pcall(UI.refreshStatus, true)
end

function INIT.toggleFire()
    CONFIG.AutoFire = not CONFIG.AutoFire
    STATE.touchFire = CONFIG.AutoFire == true
    STATE.lastFire = 0
    STATE.fireWarned = false
    STATE.lastFireMethod = nil
    requestSave()
    pcall(UI.refreshButtons)
    pcall(UI.refreshStatus, true)
end

function INIT.unload()
    if STATE.unloaded then return end
    STATE.unloaded = true
    STATE.active = false
    STATE.silentSupported = false
    STATE.target = nil
    STATE.targetUser = nil
    STATE.pendingUser = nil
    disconnectAll(STATE.connections)
    disconnectList(STATE.charConns)
    disconnectList(STATE.camConns)
    unbindRender()
    restoreHooks()
    pcall(UI.destroy)
    pcall(function()
        if apiRef ~= nil and genv.RivalsAimbot == apiRef then genv.RivalsAimbot = nil end
    end)
    print("[RivalsAimbot] unloaded")
end

function INIT.panic()
    INIT.unload()
end

function INIT.main()
    local mode = IS_MOBILE and "mobile" or "PC"
    print("[RivalsAimbot] v" .. VERSION .. " starting (" .. mode .. ")")

    local missing = {}
    for _, name in ipairs({ "hookmetamethod", "hookfunction", "getnamecallmethod", "gethui", "protect_gui", "firesignal", "writefile" }) do
        if API[name] == nil then table.insert(missing, name) end
    end
    if #missing > 0 then
        logOnce("missing-api", "executor APIs unavailable: " .. table.concat(missing, ", ") .. " (continuing with fallbacks)")
    end

    readConfig()
    initRayParams()
    local now = os.clock()
    refreshAll(now, true)
    STATE.scanBudget = REMOTE_SCAN_BUDGET
    scanAllRemotes(now)
    installHooks()
    if STATE.hookInstalled then
        print("[RivalsAimbot] hook installed: " .. tostring(STATE.hookMode or "namecall") .. " (remotes=" .. tostring(STATE.discoveredCount) .. ")")
    end
    refreshSilentSupport()
    resolvePhysicalMethod(STATE.tool, now)
    STATE.active = CONFIG.Enabled == true and (not IS_MOBILE or STATE.touchAim == true)
    STATE.lastModeSilent = nil

    bindRender()
    bindEvents()

    local built = false
    local okB, resB = pcall(UI.build)
    if okB and resB == true then built = true end
    STATE.lastRebuild = built and os.clock() or (os.clock() - REBUILD_MIN_INTERVAL + 2)
    STATE.statusAt = -100
    pcall(UI.refreshStatus, true)

    startWatchdog()
    exportApi()

    print("[RivalsAimbot] ready: active=" .. tostring(STATE.active == true)
        .. " silent=" .. tostring(STATE.silentSupported == true)
        .. " remotes=" .. tostring(STATE.discoveredCount or 0)
        .. " hook=" .. tostring(STATE.hookMode or "none")
        .. " viewport=" .. tostring(STATE.vpW) .. "x" .. tostring(STATE.vpH))
end

-- Entry: unload any previous instance, then start under xpcall. No runtime error()/assert().
do
    local okP, prev = pcall(function() return genv.RivalsAimbot end)
    if okP and type(prev) == "table" and type(prev.Unload) == "function" then
        pcall(prev.Unload)
        print("[RivalsAimbot] previous instance unloaded")
    end
end

local okMain, mainErr = xpcall(INIT.main, function(e)
    local okT, tb = pcall(debug.traceback)
    return tostring(e) .. ((okT and type(tb) == "string") and ("\n" .. tb) or "")
end)
if not okMain then
    print("[RivalsAimbot] fatal startup error: " .. tostring(mainErr))
    pcall(INIT.unload)
end

