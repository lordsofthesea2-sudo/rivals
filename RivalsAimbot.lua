--[[
    RivalsAimbot.lua
    Single-file Rivals aimbot: silent aim via __namecall interception, camera-aim fallback,
    head/body shot mix, prediction, humanisation and a glassmorphism UI.
    Executors: Synapse / Solara / Wave / Xeno style (getgenv, hookmetamethod, hookfunction,
    firesignal, setthreadidentity, Drawing, writefile/readfile).
    Load: loadstring(game:HttpGet("<raw url>"))()
    Sections: SERVICES, CONFIG, STATE, UTILS, TARGETS, REMOTES, AIMBOT, HUMANIZE, UI, CONFIG IO, INIT
]]

--============================== SERVICES ==============================
local getgenvFn = (type(getgenv) == "function") and getgenv or nil
local genv = {}
if getgenvFn then
    local ok, g = pcall(getgenvFn)
    if ok and type(g) == "table" then genv = g end
end

local function grabGlobal(name)
    local ok, v = pcall(function() return genv[name] end)
    if ok and v ~= nil then return v end
    ok, v = pcall(function() return _G[name] end)
    if ok and v ~= nil then return v end
    ok, v = pcall(function() return getfenv()[name] end)
    if ok then return v end
    return nil
end

local clonerefFn = grabGlobal("cloneref") or grabGlobal("clonefunction")
local hookmetamethodFn = grabGlobal("hookmetamethod")
local hookfunctionFn = grabGlobal("hookfunction")
local restorefunctionFn = grabGlobal("restorefunction")
local firesignalFn = grabGlobal("firesignal")
local newcclosureFn = grabGlobal("newcclosure")
local setthreadidentityFn = grabGlobal("setthreadidentity")
local gethuiFn = grabGlobal("gethui")
local writefileFn = grabGlobal("writefile")
local readfileFn = grabGlobal("readfile")
local isfileFn = grabGlobal("isfile")
local mouse1clickFn = grabGlobal("mouse1click")
local DrawingLib = grabGlobal("Drawing")
if DrawingLib == nil then
    local ok, d = pcall(function() return Drawing end)
    if ok and type(d) == "table" then DrawingLib = d end
end

if type(setthreadidentityFn) == "function" then pcall(setthreadidentityFn, 8) end

local function rawService(name)
    local ok, s = pcall(function() return game:GetService(name) end)
    if ok then return s end
    return nil
end

local function service(name)
    local s = rawService(name)
    if s == nil then return nil end
    if type(clonerefFn) == "function" then
        local ok, c = pcall(clonerefFn, s)
        if ok and c ~= nil then return c end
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
local VirtualInputManager = service("VirtualInputManager")

local LocalPlayer = Players and Players.LocalPlayer

local FONT = Enum.Font.Gotham
do
    local ok, f = pcall(function() return Enum.Font.BuilderSans end)
    if ok and f ~= nil then FONT = f end
end

--============================== CONFIG ==============================
local CONFIG_FILE = "RivalsAimbotConfig.json"

local DEFAULT_KEYS = {
    Toggle = "RightShift",
    UI = "RightControl",
    Mode = "RightAlt",
    Panic = "End",
}

local DEFAULT_CONFIG = {
    Enabled = true,
    SilentAim = true,
    AutoFire = true,
    VisibleCheck = true,
    TeamCheck = true,
    FOV = 120,
    HeadChance = 65,
    Smoothness = 5,
    ReactionMs = 60,
    MissChance = 3,
    FireDelay = 0.08,
    Priority = "Crosshair",
    FOVCircle = true,
    TargetLine = true,
    TargetBox = false,
    HideVisualsWithUI = true,
    Hitscan = false,
    BulletSpeed = 900,
    Accent = { 170, 90, 255 },
    Keys = DEFAULT_KEYS,
}

-- min, max, step, precision (indexed by config key, used by sliders and sanitising)
local RANGES = {
    FOV = { 10, 600, 1, 0 },
    HeadChance = { 0, 100, 1, 0 },
    Smoothness = { 1, 10, 1, 0 },
    ReactionMs = { 0, 250, 5, 0 },
    MissChance = { 0, 20, 0.5, 1 },
    FireDelay = { 0.02, 0.5, 0.01, 2 },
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

local CONFIG = {}

local function deepCopy(v)
    if type(v) ~= "table" then return v end
    local out = {}
    for k, val in pairs(v) do out[k] = deepCopy(val) end
    return out
end

--============================== STATE ==============================
local STATE = {
    version = "1.0.0",
    unloaded = false,
    active = false,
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
    connections = {},
    uiDrag = false,
    listening = nil,
    uiBuilt = false,
    uiVisible = true,
    minimized = false,
    currentTool = nil,
    lastTool = nil,
    drawingFallback = false,
    pulse = 0,
}

local UI = {}          -- filled by the UI section
local CONFIG_IO = {}   -- filled by the CONFIG IO section

--============================== UTILS ==============================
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

local function color3FromTable(t)
    if type(t) ~= "table" then return Color3.fromRGB(170, 90, 255) end
    return Color3.fromRGB(clamp(math.floor(t[1] or 170), 0, 255), clamp(math.floor(t[2] or 90), 0, 255), clamp(math.floor(t[3] or 255), 0, 255))
end

local function getPingSeconds()
    local ok, v = pcall(function()
        local net = Stats and Stats:FindFirstChild("Network")
        local item = net and net:FindFirstChild("ServerStatsItem")
        local ping = item and item:FindFirstChild("Data Ping")
        if ping then return ping:GetValue() end
        return 0
    end)
    if not ok or type(v) ~= "number" then return 0 end
    return clamp(v / 1000, 0, 0.35)
end

local function tween(obj, props, duration)
    if not obj then return end
    pcall(function()
        local info = TweenInfo.new(duration or 0.15, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
        TweenService:Create(obj, info, props):Play()
    end)
end

local function bind(signal, fn)
    if not signal then return nil end
    local ok, conn = pcall(function() return signal:Connect(fn) end)
    if ok and conn then
        table.insert(STATE.connections, conn)
        return conn
    end
    return nil
end

-- Rotate a direction vector by yaw (around world Y) and pitch. Angles in radians.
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

local function getFullName(inst)
    local ok, name = pcall(function() return inst:GetFullName() end)
    if ok and type(name) == "string" then return name end
    local okN, n = pcall(function() return inst.Name end)
    return (okN and n) or "?"
end

local function angleBetween(a, b)
    local dot = clamp(a.Unit:Dot(b.Unit), -1, 1)
    return math.deg(math.acos(dot))
end

local Theme = {
    accent = Color3.fromRGB(170, 90, 255),
    accentLight = Color3.fromRGB(255, 255, 255),
    accentDim = Color3.fromRGB(60, 30, 90),
    text = Color3.fromRGB(240, 240, 248),
    subtext = Color3.fromRGB(154, 154, 176),
    muted = Color3.fromRGB(96, 96, 118),
    panel = Color3.fromRGB(18, 18, 24),
    danger = Color3.fromRGB(255, 96, 112),
    ok = Color3.fromRGB(96, 240, 170),
}

local function refreshAccentColors()
    local c = color3FromTable(CONFIG.Accent)
    Theme.accent = c
    Theme.accentLight = mixColor(c, Color3.new(1, 1, 1), 0.42)
    Theme.accentDim = mixColor(c, Color3.new(0, 0, 0), 0.5)
end

--============================== TARGETS ==============================
local function getMyCharacter()
    local plr = LocalPlayer or (Players and Players.LocalPlayer)
    if not plr then return nil end
    return plr.Character
end

local function isEnemy(plr, myPlayer)
    if plr == nil or plr == myPlayer then return false end
    if not CONFIG.TeamCheck then return true end
    local myTeam = myPlayer and myPlayer.Team
    if myTeam == nil then return true end -- no Teams / no local team: everyone else is fair game
    local ok, theirTeam = pcall(function() return plr.Team end)
    if not ok or theirTeam == nil then return false end
    return theirTeam ~= myTeam
end

local function isAliveParts(plr)
    if not plr or plr.Parent == nil then return nil end
    local char = plr.Character
    if not char or char.Parent == nil then return nil end
    local hum = char:FindFirstChildOfClass("Humanoid")
    local root = char:FindFirstChild("HumanoidRootPart")
    if not hum or not root or not root:IsA("BasePart") then return nil end
    local okH, hp = pcall(function() return hum.Health end)
    if not okH or type(hp) ~= "number" or hp <= 0 then return nil end
    local okD, dead = pcall(function() return hum:GetState() == Enum.HumanoidStateType.Dead end)
    if okD and dead then return nil end
    return char, hum, root
end

local function buildTargetRecord(plr, char, hum, root)
    local head = char:FindFirstChild("Head")
    if head and not head:IsA("BasePart") then head = nil end
    local upper = char:FindFirstChild("UpperTorso")
    if upper and not upper:IsA("BasePart") then upper = nil end
    local torso = char:FindFirstChild("Torso")
    if torso and not torso:IsA("BasePart") then torso = nil end
    return {
        player = plr,
        character = char,
        humanoid = hum,
        root = root,
        head = head,
        upper = upper or torso,
        torso = upper or torso or root,
    }
end

local function isPointVisible(camera, target, point)
    if not camera then return false end
    local origin = camera.CFrame.Position
    local dir = point - origin
    if dir.Magnitude < 0.05 then return true end
    local params = RaycastParams.new()
    local okE = pcall(function() params.FilterType = Enum.RaycastFilterType.Exclude end)
    if not okE then pcall(function() params.FilterType = Enum.RaycastFilterType.Blacklist end) end
    pcall(function() params.IgnoreWater = true end)
    local myChar = getMyCharacter()
    local ignore = {}
    if myChar then table.insert(ignore, myChar) end
    pcall(function() params.FilterDescendantsInstances = ignore end)
    local ok, result = pcall(function() return workspace:Raycast(origin, dir, params) end)
    if not ok then return true end
    if not result then return true end
    local inst = result.Instance
    if not inst then return true end
    local okT, inTarget = pcall(function() return target.character ~= nil and inst:IsDescendantOf(target.character) end)
    if okT and inTarget then return true end
    local okM, inMine = pcall(function() return myChar ~= nil and inst:IsDescendantOf(myChar) end)
    if okM and inMine then return true end
    -- thin/transparent non-colliding effects (bullet tracers, particles) do not count as cover
    local okP, nc = pcall(function() return inst.CanCollide == false and inst.Transparency >= 0.9 end)
    if okP and nc then return true end
    return false
end

-- Pick this shot's impact point. forceHead: nil = roll HeadChance, true = head, false = body.
local function chooseShotPoint(rec, forceHead)
    local headRoll = forceHead
    if headRoll == nil then headRoll = (math.random() * 100) < CONFIG.HeadChance end
    local point
    if headRoll then
        if math.random() < 0.14 and rec.torso then
            -- occasionally neck / upper chest on a "head" roll
            local part = rec.torso
            point = part.Position + Vector3.new(randRange(-0.16, 0.16), part.Size.Y * 0.36, randRange(-0.16, 0.16))
        else
            local part = rec.head or rec.torso or rec.root
            if part == rec.head then
                point = part.Position + Vector3.new(randRange(-0.12, 0.12), randRange(-0.12, 0.12), randRange(-0.12, 0.12))
            else
                point = part.Position + Vector3.new(randRange(-0.28, 0.28), randRange(-0.12, 0.3), randRange(-0.28, 0.28))
            end
        end
    else
        if math.random() < 0.35 then
            local part = rec.root
            point = part.Position + Vector3.new(randRange(-0.35, 0.35), randRange(-0.4, 0.35), randRange(-0.35, 0.35))
        else
            local part = rec.torso or rec.root
            point = part.Position + Vector3.new(randRange(-0.24, 0.24), randRange(-0.18, 0.24), randRange(-0.24, 0.24))
        end
    end
    -- never the same point twice in a row
    local tries = 0
    while STATE.lastPoint and (point - STATE.lastPoint).Magnitude < 0.07 and tries < 6 do
        point = point + Vector3.new(randRange(-0.14, 0.14), randRange(-0.14, 0.14), randRange(-0.14, 0.14))
        tries += 1
    end
    if tries >= 6 and STATE.lastPoint then
        local sx = (math.random() < 0.5) and -1 or 1
        point = point + Vector3.new(sx * randRange(0.09, 0.17), randRange(-0.1, 0.1), randRange(-0.1, 0.1))
    end
    STATE.lastPoint = point
    return point, headRoll
end

-- Movement prediction. Projectile: dist / BulletSpeed. Hitscan: ping/2 + 0.01.
local function predictPoint(rec, point, origin)
    local t
    if CONFIG.Hitscan then
        t = getPingSeconds() * 0.5 + 0.01
    else
        local speed = math.max(1, CONFIG.BulletSpeed)
        t = (point - origin).Magnitude / speed
    end
    t = clamp(t, 0, 0.75)
    local root = rec.root
    local vel = nil
    pcall(function() vel = root.AssemblyLinearVelocity end)
    if typeof(vel) ~= "Vector3" then
        pcall(function() vel = root.Velocity end)
    end
    if typeof(vel) ~= "Vector3" then vel = Vector3.zero end
    return point + vel * t, t
end

-- Full shot plan: point mix + prediction + visibility retry + MissChance deviation.
local function resolveAimPoint(rec, origin, camera)
    if not rec or not rec.character or rec.character.Parent == nil then return nil end
    if not rec.root or rec.root.Parent == nil then return nil end
    local point, isHead = chooseShotPoint(rec)
    local predicted = predictPoint(rec, point, origin)
    if CONFIG.VisibleCheck and camera and not isPointVisible(camera, rec, predicted) then
        local altPoint = chooseShotPoint(rec, not isHead)
        local altPred = predictPoint(rec, altPoint, origin)
        if isPointVisible(camera, rec, altPred) then
            predicted = altPred
        else
            return nil
        end
    end
    local base = predicted -- pre-deviation point, used by camera mode to re-predict every frame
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

local function findTarget(camera, now)
    local myPlayer = LocalPlayer or Players.LocalPlayer
    if not myPlayer then return nil end
    local camPos = camera.CFrame.Position
    local center = camera.ViewportSize * 0.5
    local fov = math.max(1, CONFIG.FOV)
    local byDistance = CONFIG.Priority == "Distance"
    local stickyUser = STATE.targetUser
    local best, bestScore = nil, math.huge

    for _, plr in ipairs(Players:GetPlayers()) do
        if plr ~= myPlayer and isEnemy(plr, myPlayer) then
            local char, hum, root = isAliveParts(plr)
            if char then
                local rec = buildTargetRecord(plr, char, hum, root)
                local aimPart = rec.head or rec.torso or rec.root
                local bodyPart = rec.torso or rec.root
                local okP, sp = pcall(function() return camera:WorldToViewportPoint(aimPart.Position) end)
                if okP and typeof(sp) == "Vector3" and sp.Z > 0 then
                    local screenDist = (Vector2.new(sp.X, sp.Y) - center).Magnitude
                    local allowed = fov
                    if stickyUser == plr then allowed = fov * 1.25 end
                    if screenDist <= allowed then
                        local vis = true
                        if CONFIG.VisibleCheck then
                            vis = isPointVisible(camera, rec, bodyPart.Position)
                        end
                        if vis then
                            local score
                            if byDistance then
                                score = (bodyPart.Position - camPos).Magnitude
                            else
                                score = screenDist
                            end
                            if stickyUser == plr then score = score * 0.72 end
                            if score < bestScore then
                                bestScore = score
                                rec.screenPos = Vector2.new(sp.X, sp.Y)
                                rec.screenDist = screenDist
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

-- ReactionTime gate: a new target becomes locked only after ReactionMs on the same player.
local function updateTarget(camera, now)
    local rec = findTarget(camera, now)
    if not rec then
        STATE.target = nil
        STATE.targetUser = nil
        STATE.reactionPending = false
        STATE.camPoint = nil
        STATE.camBase = nil
        STATE.camPointDirty = true
        return nil
    end
    if STATE.targetUser ~= rec.player then
        STATE.targetUser = rec.player
        STATE.candidateSince = now
        STATE.camPoint = nil
        STATE.camBase = nil
        STATE.camPointDirty = true
    end
    local reaction = math.max(0, CONFIG.ReactionMs) / 1000
    if reaction > 0 and (now - STATE.candidateSince) < reaction then
        STATE.target = nil
        STATE.reactionPending = true
        return nil
    end
    STATE.reactionPending = false
    STATE.target = rec
    return rec
end

--============================== HUMANIZE ==============================
local function aimAlpha(dt)
    local s = clamp(CONFIG.Smoothness, 1, 10)
    local k = lerp(34, 6, (s - 1) / 9) -- 1 = snappy, 10 = slow silky follow
    local a = 1 - math.exp(-k * math.max(0, dt))
    a = clamp(a, 0, 1)
    return a * a * (3 - 2 * a) -- smoothstep easing
end

-- Small constant hand tremor for camera mode (degrees), never enough to break the 0.5 deg fire gate.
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
    if not container or depth > 3 or scanBudget <= 0 then return end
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
    if not isRemoteInstance(remote) then return false end
    if STATE.discovered[remote] then return true end
    if looksLikeShootName(remote.Name) then return true end
    -- dynamic: any remote living under the currently equipped Tool, unless its name says otherwise
    local myChar = getMyCharacter()
    local tool = myChar and myChar:FindFirstChildOfClass("Tool")
    if tool then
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
    if myChar then
        local head = myChar:FindFirstChild("Head")
        if head and head:IsA("BasePart") then ref = head.Position end
    end
    -- prefer an explicit origin Vector3 close to the player, but never a unit vector (that is a direction)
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

-- Rewrite aim-like arguments in place (on a copy).
-- Handles: direction Vector3 (unit or scaled small), point Vector3 (far hit position), aim CFrame.
local function rewriteAimArgs(args, origin, aimDir, aimPoint)
    local newArgs = table.pack(table.unpack(args, 1, args.n))
    local camera = workspace.CurrentCamera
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
            if ok and nf then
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
                -- origin marker (Vector3.zero) or unused vector: leave
            elseif isUnit and not replacedDir then
                newArgs[i] = aimDir * mag
                replacedDir = true
                changed = true
            elseif nearRef then
                -- weapon/muzzle origin: leave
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
    if not changed then return nil, false end
    return newArgs, true
end

local function interceptFire(remote, method, args)
    if not CONFIG.Enabled or STATE.unloaded then return nil end
    local rec = STATE.target
    if not rec or not rec.character or rec.character.Parent == nil then return nil end
    local okHp, hp = pcall(function() return rec.humanoid.Health end)
    if not okHp or type(hp) ~= "number" or hp <= 0 then return nil end

    local now = os.clock()
    STATE.lastInterceptAt = now
    local myChar = getMyCharacter()
    local tool = myChar and myChar:FindFirstChildOfClass("Tool")
    if tool ~= STATE.lastTool then
        STATE.lastTool = tool
        STATE.silentSupported = true
        STATE.noAimCalls = 0
        STATE.lastFire = 0
    end

    if not STATE.remoteUseLogged[remote] then
        STATE.remoteUseLogged[remote] = true
        print("[RivalsAimbot] firing remote used: " .. getFullName(remote) .. " via " .. tostring(method))
    end

    local hasAim = false
    for i = 1, args.n do
        local tv = typeof(args[i])
        if tv == "Vector3" or tv == "CFrame" then hasAim = true; break end
    end
    if not hasAim then
        -- only trusted fire names count against silent aim; unknown tool remotes are ignored quietly
        if STATE.discovered[remote] or looksLikeShootName(remote.Name) then
            STATE.noAimCalls += 1
            if STATE.noAimCalls >= 2 and STATE.silentSupported then
                STATE.silentSupported = false
                print("[RivalsAimbot] " .. getFullName(remote) .. " carries no Vector3/CFrame aim arguments; falling back to camera aim")
            end
        end
        return nil
    end
    STATE.noAimCalls = 0

    local camera = workspace.CurrentCamera
    local origin = detectOrigin(args, myChar, camera)
    local plan = resolveAimPoint(rec, origin, camera)
    if not plan then return nil end
    local newArgs, changed = rewriteAimArgs(args, origin, plan.dir, plan.point)
    if not changed then
        if STATE.silentSupported then
            STATE.silentSupported = false
            print("[RivalsAimbot] " .. getFullName(remote) .. " arguments could not be rewritten; falling back to camera aim")
        end
        return nil
    end
    STATE.lastShotAt = now
    return newArgs
end

local function installNamecallHook()
    if STATE.hookInstalled then return true end
    if type(hookmetamethodFn) ~= "function" then return false end
    if type(getnamecallmethod) ~= "function" then return false end

    local function handler(self, ...)
        if not STATE.unloaded and STATE.active and STATE.target and isRemoteInstance(self) then
            local method = getnamecallmethod()
            if method == "FireServer" or method == "InvokeServer" then
                local okFire, fire = pcall(isFireRemote, self)
                if okFire and fire then
                    local args = table.pack(...)
                    local okInt, newArgs = pcall(interceptFire, self, method, args)
                    if okInt and newArgs then
                        return STATE.oldNamecall(self, table.unpack(newArgs, 1, newArgs.n))
                    end
                end
            end
        end
        return STATE.oldNamecall(self, ...)
    end

    local wrapped = handler
    if type(newcclosureFn) == "function" then
        local okW, w = pcall(newcclosureFn, handler)
        if okW and type(w) == "function" then wrapped = w end
    end

    local ok, old = pcall(hookmetamethodFn, game, "__namecall", wrapped)
    if ok and type(old) == "function" then
        STATE.oldNamecall = old
        STATE.hookedNamecall = wrapped
        STATE.hookInstalled = true
        return true
    end
    print("[RivalsAimbot] hookmetamethod(__namecall) failed: " .. tostring(old))
    return false
end

local function tryHookFunction(remote, method)
    local okFn, orig = pcall(function() return remote[method] end)
    if not okFn or type(orig) ~= "function" then return false end
    local function wrapper(self, ...)
        if not STATE.unloaded and STATE.active and STATE.target then
            local args = table.pack(...)
            local okInt, newArgs = pcall(interceptFire, self, method, args)
            if okInt and newArgs then
                return orig(self, table.unpack(newArgs, 1, newArgs.n))
            end
        end
        return orig(self, ...)
    end
    local wrapped = wrapper
    if type(newcclosureFn) == "function" then
        local okW, w = pcall(newcclosureFn, wrapper)
        if okW and type(w) == "function" then wrapped = w end
    end
    local ok, origBack = pcall(hookfunctionFn, orig, wrapped)
    if ok then
        table.insert(STATE.hookedFns, { orig = type(origBack) == "function" and origBack or orig, hooked = wrapped })
        return true
    end
    return false
end

local function installHooks()
    if installNamecallHook() then return true end
    if type(hookfunctionFn) ~= "function" then
        print("[RivalsAimbot] no hookmetamethod/hookfunction available; silent aim disabled, camera aim only")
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
    print("[RivalsAimbot] hooking failed; silent aim disabled, camera aim only")
    STATE.silentSupported = false
    return false
end

--============================== AIMBOT ==============================
local function readNumberProperty(obj, name)
    if not obj then return nil end
    local okA, v = pcall(function() return obj:GetAttribute(name) end)
    if okA and type(v) == "number" then return v end
    local okF, child = pcall(function() return obj:FindFirstChild(name, true) end)
    if okF and child then
        local okV, cv = pcall(function()
            if child:IsA("NumberValue") or child:IsA("IntValue") then return child.Value end
            return nil
        end)
        if okV and type(cv) == "number" then return cv end
    end
    return nil
end

local function getToolFireDelay(tool)
    if not tool then return nil end
    local parents = { tool, tool.Parent }
    local names = { "FireDelay", "ShotDelay", "FireCooldown", "Cooldown", "FireRate", "FireInterval" }
    for _, obj in ipairs(parents) do
        if obj then
            for _, name in ipairs(names) do
                local v = readNumberProperty(obj, name)
                if v and v > 0 then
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
    if not tool or tool.Parent == nil then return false end
    local okE, enabled = pcall(function() return tool.Enabled end)
    if okE and enabled == false then return true end
    local myPlayer = LocalPlayer or Players.LocalPlayer
    local targets = { tool, tool.Parent, myPlayer, myPlayer and myPlayer.Character }
    for _, obj in ipairs(targets) do
        if obj then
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

local function fireInput(tool)
    -- 1) VirtualInputManager click at the left edge (clear of the centered window)
    local vim = VirtualInputManager
    if vim then
        local cam = workspace.CurrentCamera
        local vp = (cam and cam.ViewportSize) or Vector2.new(1280, 720)
        local x, y = 8, math.floor(vp.Y * 0.5)
        local okD = pcall(function() vim:SendMouseButtonEvent(x, y, 0, true, game, 0) end)
        local okU = pcall(function() vim:SendMouseButtonEvent(x, y, 0, false, game, 0) end)
        if okD and okU then return true end
    end
    -- 2) legacy executor click
    if type(mouse1clickFn) == "function" then
        local ok = pcall(mouse1clickFn)
        if ok then return true end
    end
    -- 3) fire the Tool.Activated signal handlers directly
    if type(firesignalFn) == "function" and tool then
        local ok = pcall(firesignalFn, tool.Activated)
        if ok then return true end
    end
    -- 4) Tool:Activate()
    if tool then
        local ok = pcall(function() tool:Activate() end)
        if ok then return true end
    end
    return false
end

local function autoFireTick(now, tool)
    if not tool or tool.Parent == nil then return false end
    if isToolReloading(tool) then return false end
    local delay = math.max(0.01, CONFIG.FireDelay)
    local weaponDelay = getToolFireDelay(tool)
    if weaponDelay and weaponDelay > delay then delay = weaponDelay end
    if now - STATE.lastFire < delay - 0.0001 then return false end
    STATE.lastFire = now
    local ok, fired = pcall(fireInput, tool)
    if not ok then
        print("[RivalsAimbot] fire input failed: " .. tostring(fired))
        return false
    end
    return fired == true
end

local function onRender(dt)
    if STATE.unloaded then return end
    local camera = workspace.CurrentCamera
    if not camera then return end
    local now = os.clock()
    local myChar = getMyCharacter()

    local tool = myChar and myChar:FindFirstChildOfClass("Tool")
    if tool ~= STATE.currentTool then
        STATE.currentTool = tool
        STATE.lastTool = tool
        STATE.silentSupported = true
        STATE.noAimCalls = 0
        STATE.lastFire = 0
        STATE.camPoint = nil
        STATE.camBase = nil
        STATE.camPointDirty = true
        STATE.camAngle = 180
    end

    STATE.active = CONFIG.Enabled == true and not STATE.unloaded
    local rec = nil
    if STATE.active and myChar then
        local localHum = myChar:FindFirstChildOfClass("Humanoid")
        local alive = true
        if localHum then
            local okH, hp = pcall(function() return localHum.Health end)
            alive = okH and type(hp) == "number" and hp > 0
        end
        if alive then
            rec = updateTarget(camera, now)
        else
            STATE.target = nil
            STATE.targetUser = nil
            STATE.camPoint = nil
            STATE.reactionPending = false
        end
    else
        STATE.target = nil
        if not STATE.active then STATE.targetUser = nil end
        STATE.reactionPending = false
        STATE.camPoint = nil
    end

    if rec and STATE.active then
        local useSilent = CONFIG.SilentAim == true and STATE.silentSupported == true
        if STATE.lastModeSilent ~= useSilent then
            STATE.lastModeSilent = useSilent
            STATE.camPoint = nil
            STATE.camBase = nil
            STATE.camPointDirty = true
            STATE.camAngle = 180
        end
        if useSilent then
            STATE.camPoint = nil
            STATE.camBase = nil
            STATE.camAngle = 0
        else
            local camPos = camera.CFrame.Position
            if STATE.camPointDirty or not STATE.camBase then
                local plan = resolveAimPoint(rec, camPos, camera)
                if plan then
                    STATE.camBase = plan.base
                    STATE.camMissYaw = plan.missYaw or 0
                    STATE.camMissPitch = plan.missPitch or 0
                else
                    STATE.camBase = nil
                end
                STATE.camPointDirty = false
            end
            if STATE.camBase then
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

        if CONFIG.AutoFire and not STATE.uiDrag then
            local aligned = useSilent or (STATE.camPoint ~= nil and STATE.camAngle <= 0.5)
            if aligned then
                local fired = autoFireTick(now, tool)
                -- camera mode re-rolls head/body + offset on the next frame after every shot
                if fired and not useSilent then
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

    if UI.updateFrame then UI.updateFrame(camera, rec, now, dt) end
end

--============================== UI ==============================
UI.accentBindings = {}
UI.closePopups = {}
UI.W, UI.H = 420, 520
UI.controls = { toggles = {}, sliders = {}, pickers = {}, dropdowns = {} }

local function new(className, props, children)
    local ok, inst = pcall(Instance.new, className)
    if not ok or not inst then return nil end
    if props then
        for k, v in pairs(props) do
            if k ~= "Parent" then pcall(function() inst[k] = v end) end
        end
    end
    if children then
        for _, c in ipairs(children) do
            if c then pcall(function() c.Parent = inst end) end
        end
    end
    if props and props.Parent then pcall(function() inst.Parent = props.Parent end) end
    return inst
end

function UI.bindAccent(fn)
    table.insert(UI.accentBindings, fn)
    pcall(fn, Theme.accent, Theme.accentLight, Theme.accentDim)
end

function UI.applyAccent()
    refreshAccentColors()
    for _, fn in ipairs(UI.accentBindings) do pcall(fn, Theme.accent, Theme.accentLight, Theme.accentDim) end
    if UI.refreshStatus then pcall(UI.refreshStatus) end
    if UI.refreshSwatches then pcall(UI.refreshSwatches) end
    if UI.refreshVisualColors then pcall(UI.refreshVisualColors) end
end

local function addHover(frame, enterProps, leaveProps)
    if not frame then return end
    bind(frame.MouseEnter, function() tween(frame, enterProps, 0.15) end)
    bind(frame.MouseLeave, function() tween(frame, leaveProps, 0.15) end)
end

function UI.sectionLabel(parent, text)
    local lbl = new("TextLabel", {
        Parent = parent, BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 16), Font = FONT,
        Text = text, TextSize = 10, TextColor3 = Theme.muted,
        TextXAlignment = Enum.TextXAlignment.Left, TextYAlignment = Enum.TextYAlignment.Bottom,
    })
    new("UIPadding", { Parent = lbl, PaddingLeft = UDim.new(0, 2) })
    return lbl
end

function UI.createButton(parent, opts)
    local baseTransparency = opts.transparency or 0.94
    local baseBg = opts.bg or Color3.fromRGB(255, 255, 255)
    local baseStroke = opts.strokeColor or Color3.fromRGB(255, 255, 255)
    local baseStrokeT = opts.strokeTransparency or 0.86
    local btn = new("TextButton", {
        Parent = parent, Size = opts.size or UDim2.new(1, 0, 0, 32), Position = opts.position or UDim2.new(0, 0, 0, 0),
        BackgroundColor3 = baseBg, BackgroundTransparency = baseTransparency, AutoButtonColor = false,
        Text = opts.text or "", Font = FONT, TextSize = opts.textSize or 12,
        TextColor3 = opts.color or Theme.text, BorderSizePixel = 0, Active = true, LayoutOrder = opts.order or 0,
    })
    new("UICorner", { Parent = btn, CornerRadius = UDim.new(0, opts.radius or 8) })
    local st = new("UIStroke", { Parent = btn, Color = baseStroke, Transparency = baseStrokeT, Thickness = 1 })
    bind(btn.MouseEnter, function()
        tween(btn, { BackgroundTransparency = 0.84, BackgroundColor3 = Theme.accent }, 0.15)
        tween(st, { Color = Theme.accent, Transparency = 0.25 }, 0.15)
    end)
    bind(btn.MouseLeave, function()
        tween(btn, { BackgroundTransparency = baseTransparency, BackgroundColor3 = baseBg }, 0.15)
        tween(st, { Color = baseStroke, Transparency = baseStrokeT }, 0.15)
    end)
    if opts.onClick then
        bind(btn.MouseButton1Click, function()
            local ok, err = pcall(opts.onClick)
            if not ok then print("[RivalsAimbot] button error: " .. tostring(err)) end
        end)
    end
    return btn
end

function UI.createGrid(parent, rows)
    local h = rows * 42 + math.max(0, rows - 1) * 8
    local grid = new("Frame", { Parent = parent, Size = UDim2.new(1, 0, 0, h), BackgroundTransparency = 1, Active = false })
    new("UIGridLayout", {
        Parent = grid, CellSize = UDim2.new(0.5, -4, 0, 42), CellPadding = UDim2.fromOffset(8, 8),
        FillDirection = Enum.FillDirection.Horizontal, SortOrder = Enum.SortOrder.LayoutOrder,
        HorizontalAlignment = Enum.HorizontalAlignment.Left,
    })
    return grid
end

-- Modern sliding switch on a clickable glass card. Returns { set(v), get(), card }.
function UI.createToggle(parent, opts)
    local card = new("Frame", {
        Parent = parent, Size = UDim2.new(1, 0, 0, 42), BackgroundColor3 = Color3.fromRGB(255, 255, 255),
        BackgroundTransparency = 0.955, BorderSizePixel = 0, Active = true, LayoutOrder = opts.order or 0,
    })
    new("UICorner", { Parent = card, CornerRadius = UDim.new(0, 9) })
    local st = new("UIStroke", { Parent = card, Color = Color3.fromRGB(255, 255, 255), Transparency = 0.9, Thickness = 1 })
    new("TextLabel", {
        Parent = card, BackgroundTransparency = 1, Position = UDim2.new(0, 12, 0, 0), Size = UDim2.new(1, -66, 1, 0),
        Font = FONT, Text = opts.label or "Toggle", TextSize = 13, TextColor3 = Theme.text,
        TextXAlignment = Enum.TextXAlignment.Left, TextTruncate = Enum.TextTruncate.AtEnd,
    })
    local track = new("Frame", {
        Parent = card, AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -12, 0.5, 0),
        Size = UDim2.fromOffset(36, 18), BackgroundColor3 = Color3.fromRGB(60, 60, 78), BorderSizePixel = 0,
    })
    new("UICorner", { Parent = track, CornerRadius = UDim.new(1, 0) })
    local knob = new("Frame", {
        Parent = track, AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.new(0, 2, 0.5, 0),
        Size = UDim2.fromOffset(14, 14), BackgroundColor3 = Theme.accentLight, BorderSizePixel = 0,
    })
    new("UICorner", { Parent = knob, CornerRadius = UDim.new(1, 0) })

    local state = { value = false }
    local offColor = Color3.fromRGB(60, 60, 78)
    local function paint(animate)
        local onPos = UDim2.new(0, 20, 0.5, 0)
        local offPos = UDim2.new(0, 2, 0.5, 0)
        local bg = state.value and Theme.accent or offColor
        if animate then
            tween(knob, { Position = state.value and onPos or offPos }, 0.15)
            tween(track, { BackgroundColor3 = bg }, 0.15)
        else
            knob.Position = state.value and onPos or offPos
            track.BackgroundColor3 = bg
        end
    end
    local function set(v, fire)
        v = v == true
        local changed = v ~= state.value
        state.value = v
        paint(true)
        if changed and fire and opts.onChange then
            local ok, err = pcall(opts.onChange, v)
            if not ok then print("[RivalsAimbot] toggle error: " .. tostring(err)) end
        end
    end
    local function activate() set(not state.value, true) end
    bind(card.InputBegan, function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 then activate() end
    end)
    bind(track.InputBegan, function(input)
        if input.UserInputType == Enum.UserInputType.Touch then activate() end
    end)
    bind(card.MouseEnter, function()
        tween(card, { BackgroundTransparency = 0.915 }, 0.15)
        tween(st, { Transparency = 0.78 }, 0.15)
    end)
    bind(card.MouseLeave, function()
        tween(card, { BackgroundTransparency = 0.955 }, 0.15)
        tween(st, { Transparency = 0.9 }, 0.15)
    end)
    UI.bindAccent(function(a, l, d)
        knob.BackgroundColor3 = l
        if state.value then track.BackgroundColor3 = a end
    end)
    set(opts.value == true, false)
    return { set = function(v) set(v, false) end, get = function() return state.value end, card = card }
end

-- Slider with fill + round knob. opts: label, value, min, max, step, precision, format, onChange, order
function UI.createSlider(parent, opts)
    local minV, maxV = opts.min, opts.max
    local step = opts.step or 1
    local prec = opts.precision or 0
    local row = new("Frame", { Parent = parent, Size = UDim2.new(1, 0, 0, 42), BackgroundTransparency = 1, Active = false, LayoutOrder = opts.order or 0 })
    new("TextLabel", {
        Parent = row, BackgroundTransparency = 1, Position = UDim2.new(0, 2, 0, 2), Size = UDim2.new(0.66, 0, 0, 16),
        Font = FONT, Text = opts.label or "Slider", TextSize = 13, TextColor3 = Theme.text, TextXAlignment = Enum.TextXAlignment.Left,
    })
    local valueLbl = new("TextLabel", {
        Parent = row, BackgroundTransparency = 1, Position = UDim2.new(0.55, 0, 0, 2), Size = UDim2.new(0.45, -2, 0, 16),
        Font = FONT, Text = "", TextSize = 12, TextColor3 = Theme.accentLight, TextXAlignment = Enum.TextXAlignment.Right,
    })
    local hit = new("Frame", {
        Parent = row, Position = UDim2.new(0, 2, 0, 25), Size = UDim2.new(1, -4, 0, 17),
        BackgroundTransparency = 1, Active = true,
    })
    local track = new("Frame", {
        Parent = hit, AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.new(0, 0, 0.5, 0), Size = UDim2.new(1, 0, 0, 5),
        BackgroundColor3 = Color3.fromRGB(255, 255, 255), BackgroundTransparency = 0.86, BorderSizePixel = 0,
    })
    new("UICorner", { Parent = track, CornerRadius = UDim.new(1, 0) })
    local fill = new("Frame", { Parent = track, Size = UDim2.new(0, 0, 1, 0), BackgroundColor3 = Theme.accent, BorderSizePixel = 0 })
    new("UICorner", { Parent = fill, CornerRadius = UDim.new(1, 0) })
    local knob = new("Frame", {
        Parent = hit, AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.new(0, 0, 0.5, 0), Size = UDim2.fromOffset(12, 12),
        BackgroundColor3 = Theme.accentLight, BorderSizePixel = 0,
    })
    new("UICorner", { Parent = knob, CornerRadius = UDim.new(1, 0) })

    local value = minV
    local dragging = false
    local function formatValue(v)
        if opts.format then return opts.format(v) end
        return string.format("%." .. tostring(prec) .. "f", v) .. (opts.suffix or "")
    end
    local function paint()
        local t = (maxV > minV) and clamp((value - minV) / (maxV - minV), 0, 1) or 0
        fill.Size = UDim2.new(t, 0, 1, 0)
        knob.Position = UDim2.new(t, 0, 0.5, 0)
        valueLbl.Text = formatValue(value)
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
            if not ok then print("[RivalsAimbot] slider error: " .. tostring(err)) end
        end
    end
    local function fromX(x)
        local px = hit.AbsolutePosition.X
        local sw = hit.AbsoluteSize.X
        local t = clamp((x - px) / math.max(sw, 1), 0, 1)
        set(minV + (maxV - minV) * t, true)
    end
    bind(hit.InputBegan, function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
            dragging = true
            STATE.uiDrag = true
            fromX(input.Position.X)
        end
    end)
    bind(UserInputService.InputChanged, function(input)
        if dragging and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
            fromX(input.Position.X)
        end
    end)
    bind(UserInputService.InputEnded, function(input)
        if dragging and (input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch) then
            dragging = false
            STATE.uiDrag = false
        end
    end)
    bind(hit.MouseEnter, function() tween(track, { BackgroundTransparency = 0.76, BackgroundColor3 = Theme.accent }, 0.15) end)
    bind(hit.MouseLeave, function()
        if not dragging then tween(track, { BackgroundTransparency = 0.86, BackgroundColor3 = Color3.fromRGB(255, 255, 255) }, 0.15) end
    end)
    UI.bindAccent(function(a, l, d)
        fill.BackgroundColor3 = a
        knob.BackgroundColor3 = l
        valueLbl.TextColor3 = l
    end)
    set(opts.value ~= nil and opts.value or minV, false)
    return { set = function(v) set(v, false) end, get = function() return value end, row = row }
end

function UI.createDropdown(parent, opts)
    local options = opts.options or {}
    local value = opts.value or options[1]
    local row = new("Frame", { Parent = parent, Size = UDim2.new(1, 0, 0, 38), BackgroundTransparency = 1, LayoutOrder = opts.order or 0 })
    new("TextLabel", {
        Parent = row, BackgroundTransparency = 1, Position = UDim2.new(0, 2, 0, 0), Size = UDim2.new(0.5, 0, 1, 0),
        Font = FONT, Text = opts.label or "Option", TextSize = 13, TextColor3 = Theme.text, TextXAlignment = Enum.TextXAlignment.Left,
    })
    local btn = new("TextButton", {
        Parent = row, AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -2, 0.5, 0), Size = UDim2.fromOffset(140, 27),
        BackgroundColor3 = Color3.fromRGB(255, 255, 255), BackgroundTransparency = 0.94, AutoButtonColor = false,
        Text = "", BorderSizePixel = 0, Active = true,
    })
    new("UICorner", { Parent = btn, CornerRadius = UDim.new(0, 8) })
    local st = new("UIStroke", { Parent = btn, Color = Theme.accent, Transparency = 0.7, Thickness = 1 })
    local valLbl = new("TextLabel", {
        Parent = btn, BackgroundTransparency = 1, Position = UDim2.new(0, 10, 0, 0), Size = UDim2.new(1, -30, 1, 0),
        Font = FONT, Text = tostring(value), TextSize = 12, TextColor3 = Theme.accentLight, TextXAlignment = Enum.TextXAlignment.Left,
    })
    local arrow = new("TextLabel", {
        Parent = btn, BackgroundTransparency = 1, AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -9, 0.5, 0),
        Size = UDim2.fromOffset(14, 14), Font = FONT, Text = "v", TextSize = 11, TextColor3 = Theme.subtext, TextXAlignment = Enum.TextXAlignment.Center,
    })
    local popup = new("Frame", {
        Parent = UI.root, Visible = false, Size = UDim2.fromOffset(140, #options * 28 + 8),
        BackgroundColor3 = Color3.fromRGB(27, 27, 36), BackgroundTransparency = 0.02, BorderSizePixel = 0, Active = true, ZIndex = 50,
    })
    new("UICorner", { Parent = popup, CornerRadius = UDim.new(0, 8) })
    local popupStroke = new("UIStroke", { Parent = popup, Color = Theme.accent, Transparency = 0.55, Thickness = 1 })

    local function setOpen(open)
        if open then
            local rp = UI.root.AbsolutePosition
            local bp = btn.AbsolutePosition
            local bs = btn.AbsoluteSize
            popup.Position = UDim2.fromOffset(math.floor(bp.X - rp.X), math.floor(bp.Y - rp.Y + bs.Y + 4))
            popup.Size = UDim2.fromOffset(math.max(100, math.floor(bs.X)), #options * 28 + 8)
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
            if not ok then print("[RivalsAimbot] dropdown error: " .. tostring(err)) end
        end
    end
    for i, opt in ipairs(options) do
        local ob = new("TextButton", {
            Parent = popup, Position = UDim2.fromOffset(4, 4 + (i - 1) * 28), Size = UDim2.new(1, -8, 0, 27),
            BackgroundTransparency = 1, AutoButtonColor = false, Text = tostring(opt), Font = FONT,
            TextSize = 12, TextColor3 = Theme.text, TextXAlignment = Enum.TextXAlignment.Left, Active = true,
        })
        new("UIPadding", { Parent = ob, PaddingLeft = UDim.new(0, 8) })
        new("UICorner", { Parent = ob, CornerRadius = UDim.new(0, 6) })
        bind(ob.MouseEnter, function() tween(ob, { BackgroundTransparency = 0.9, TextColor3 = Theme.accentLight }, 0.15) end)
        bind(ob.MouseLeave, function() tween(ob, { BackgroundTransparency = 0.97, TextColor3 = Theme.text }, 0.15) end)
        bind(ob.MouseButton1Click, function() choose(opt) end)
    end
    bind(btn.MouseButton1Click, function() setOpen(not popup.Visible) end)
    bind(btn.MouseEnter, function()
        tween(btn, { BackgroundTransparency = 0.9 }, 0.15)
        tween(st, { Transparency = 0.35 }, 0.15)
    end)
    bind(btn.MouseLeave, function()
        tween(btn, { BackgroundTransparency = 0.94 }, 0.15)
        tween(st, { Transparency = 0.7 }, 0.15)
    end)
    bind(UserInputService.InputBegan, function(input)
        if not popup.Visible then return end
        if input.UserInputType ~= Enum.UserInputType.MouseButton1 and input.UserInputType ~= Enum.UserInputType.Touch then return end
        local pos = Vector2.new(input.Position.X, input.Position.Y)
        local function inside(g)
            local p, s = g.AbsolutePosition, g.AbsoluteSize
            return pos.X >= p.X and pos.X <= p.X + s.X and pos.Y >= p.Y and pos.Y <= p.Y + s.Y
        end
        if not inside(popup) and not inside(btn) then setOpen(false) end
    end)
    table.insert(UI.closePopups, function() setOpen(false) end)
    UI.bindAccent(function(a, l, d)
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

function UI.createKeybind(parent, opts)
    local keyName = opts.value or "RightShift"
    local row = new("Frame", { Parent = parent, Size = UDim2.new(1, 0, 0, 34), BackgroundTransparency = 1, LayoutOrder = opts.order or 0 })
    new("TextLabel", {
        Parent = row, BackgroundTransparency = 1, Position = UDim2.new(0, 2, 0, 0), Size = UDim2.new(0.55, 0, 1, 0),
        Font = FONT, Text = opts.label or "Keybind", TextSize = 13, TextColor3 = Theme.text, TextXAlignment = Enum.TextXAlignment.Left,
    })
    local btn = new("TextButton", {
        Parent = row, AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -2, 0.5, 0), Size = UDim2.fromOffset(130, 25),
        BackgroundColor3 = Color3.fromRGB(255, 255, 255), BackgroundTransparency = 0.94, AutoButtonColor = false,
        Text = "", BorderSizePixel = 0, Active = true,
    })
    new("UICorner", { Parent = btn, CornerRadius = UDim.new(0, 7) })
    local st = new("UIStroke", { Parent = btn, Color = Theme.accent, Transparency = 0.7, Thickness = 1 })
    local txt = new("TextLabel", {
        Parent = btn, BackgroundTransparency = 1, Size = UDim2.new(1, 0, 1, 0), Font = FONT,
        Text = keyName, TextSize = 12, TextColor3 = Theme.accentLight, TextXAlignment = Enum.TextXAlignment.Center,
    })
    local listening = false
    local function paint()
        if listening then
            txt.Text = "press a key..."
            tween(st, { Color = Theme.accentLight, Transparency = 0.1 }, 0.15)
            tween(btn, { BackgroundColor3 = Theme.accent, BackgroundTransparency = 0.78 }, 0.15)
        else
            txt.Text = keyName
            tween(st, { Color = Theme.accent, Transparency = 0.7 }, 0.15)
            tween(btn, { BackgroundColor3 = Color3.fromRGB(255, 255, 255), BackgroundTransparency = 0.94 }, 0.15)
        end
    end
    bind(btn.MouseEnter, function() if not listening then tween(btn, { BackgroundTransparency = 0.88 }, 0.15) end end)
    bind(btn.MouseLeave, function() if not listening then tween(btn, { BackgroundTransparency = 0.94 }, 0.15) end end)
    bind(btn.MouseButton1Click, function()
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
                if opts.onChange then
                    local ok, err = pcall(opts.onChange, name)
                    if not ok then print("[RivalsAimbot] keybind error: " .. tostring(err)) end
                end
            end,
        }
        paint()
    end)
    UI.bindAccent(function(a, l, d)
        txt.TextColor3 = l
        if not listening then st.Color = a end
    end)
    paint()
    return { set = function(name) keyName = name; paint() end, get = function() return keyName end, row = row }
end

--============================== UI: VISUALS ==============================
function UI.initVisuals()
    UI.drawing = {}
    if type(DrawingLib) == "table" and type(DrawingLib.new) == "function" then
        local okAll = true
        local function make(kind)
            local ok, obj = pcall(function() return DrawingLib.new(kind) end)
            if not ok or not obj then okAll = false; return nil end
            table.insert(UI.drawing, obj)
            return obj
        end
        local circle = make("Circle")
        local line = make("Line")
        local box = make("Square")
        if okAll and circle and line and box then
            pcall(function()
                circle.Filled = false
                circle.Thickness = 1.5
                circle.Transparency = 0.82
                circle.NumSides = 64
                circle.Visible = false
                line.Thickness = 1.5
                line.Transparency = 0.72
                line.Visible = false
                box.Filled = false
                box.Thickness = 1.5
                box.Transparency = 0.85
                box.Visible = false
            end)
            UI.drawCircle, UI.drawLine, UI.drawBox = circle, line, box
            return
        end
        for _, obj in ipairs(UI.drawing) do pcall(function() obj:Remove() end) end
        UI.drawing = {}
    end
    STATE.drawingFallback = true
    local layer = new("Frame", { Parent = UI.gui, Name = "Overlays", Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Active = false })
    UI.overlayLayer = layer
    local ring = new("Frame", {
        Parent = layer, AnchorPoint = Vector2.new(0.5, 0.5), BackgroundTransparency = 1, BorderSizePixel = 0,
        Size = UDim2.fromOffset(240, 240), Visible = false, Active = false,
    })
    new("UICorner", { Parent = ring, CornerRadius = UDim.new(1, 0) })
    local ringStroke = new("UIStroke", { Parent = ring, Color = Theme.accent, Thickness = 1.5, Transparency = 0.18, ApplyStrokeMode = Enum.ApplyStrokeMode.Border })
    local line = new("Frame", {
        Parent = layer, AnchorPoint = Vector2.new(0.5, 0), BackgroundColor3 = Theme.accent, BackgroundTransparency = 0.3,
        BorderSizePixel = 0, Size = UDim2.fromOffset(2, 0), Visible = false, Active = false,
    })
    local box = new("Frame", { Parent = layer, BackgroundTransparency = 1, BorderSizePixel = 0, Size = UDim2.fromOffset(40, 60), Visible = false, Active = false })
    new("UICorner", { Parent = box, CornerRadius = UDim.new(0, 2) })
    local boxStroke = new("UIStroke", { Parent = box, Color = Theme.accent, Thickness = 1.5, Transparency = 0.15, ApplyStrokeMode = Enum.ApplyStrokeMode.Border })
    UI.frameCircle, UI.frameLine, UI.frameBox = ring, line, box
end

function UI.refreshVisualColors()
    if UI.drawCircle then
        pcall(function()
            UI.drawCircle.Color = Theme.accent
            UI.drawLine.Color = Theme.accent
            UI.drawBox.Color = Theme.accent
        end)
    end
    if UI.frameCircle then
        pcall(function()
            local s = UI.frameCircle:FindFirstChildOfClass("UIStroke")
            if s then s.Color = Theme.accent end
        end)
    end
    if UI.frameLine then pcall(function() UI.frameLine.BackgroundColor3 = Theme.accent end) end
    if UI.frameBox then
        pcall(function()
            local s = UI.frameBox:FindFirstChildOfClass("UIStroke")
            if s then s.Color = Theme.accent end
        end)
    end
end

function UI.updatePulse(now)
    local k = 0.5 + 0.5 * math.sin(now * 4.5)
    if UI.statusDot then
        pcall(function() UI.statusDot.BackgroundTransparency = CONFIG.Enabled and (0.05 + k * 0.45) or 0.7 end)
    end
    if UI.dockDot then
        pcall(function() UI.dockDot.BackgroundTransparency = CONFIG.Enabled and (0.05 + k * 0.45) or 0.7 end)
    end
end

-- Per-frame overlay + status refresh. Never yields.
function UI.updateFrame(camera, rec, now, dt)
    UI.updatePulse(now)
    if STATE.unloaded or not UI.gui then return end
    local vp = camera.ViewportSize
    local center = vp * 0.5
    local overlaysOn = (STATE.uiVisible and not STATE.minimized) or not CONFIG.HideVisualsWithUI
    local showFov = overlaysOn and CONFIG.FOVCircle and camera ~= nil
    local showLine = overlaysOn and CONFIG.TargetLine and rec ~= nil
    local showBox = overlaysOn and CONFIG.TargetBox and rec ~= nil

    if UI.drawCircle then
        pcall(function()
            UI.drawCircle.Visible = showFov
            if showFov then
                UI.drawCircle.Position = center
                UI.drawCircle.Radius = CONFIG.FOV
            end
        end)
    elseif UI.frameCircle then
        local ring = UI.frameCircle
        ring.Visible = showFov
        if showFov then
            ring.Position = UDim2.fromOffset(center.X, center.Y)
            ring.Size = UDim2.fromOffset(CONFIG.FOV * 2, CONFIG.FOV * 2)
        end
    end

    local sp = nil
    if rec and rec.character then
        local part = rec.head or rec.torso or rec.root
        if part then
            local ok, v = pcall(function() return camera:WorldToViewportPoint(part.Position) end)
            if ok and typeof(v) == "Vector3" and v.Z > 0 then
                sp = Vector2.new(v.X, v.Y)
            end
        end
    end

    if UI.drawLine then
        pcall(function()
            local vis = showLine and sp ~= nil
            UI.drawLine.Visible = vis
            if vis then
                UI.drawLine.From = center
                UI.drawLine.To = sp
            end
        end)
    elseif UI.frameLine then
        local line = UI.frameLine
        local vis = showLine and sp ~= nil
        line.Visible = vis
        if vis then
            local delta = sp - center
            local len = delta.Magnitude
            line.Position = UDim2.fromOffset(center.X, center.Y)
            line.Size = UDim2.fromOffset(2, math.max(1, len))
            line.Rotation = math.deg(math.atan2(delta.X, delta.Y))
        end
    end

    local boxRect = nil
    if rec and rec.character then
        local head = rec.head or rec.torso or rec.root
        local root = rec.root
        if head and root then
            local top = head.Position + Vector3.new(0, 1.15, 0)
            local bottom = root.Position - Vector3.new(0, 3.0, 0)
            local ok1, t = pcall(function() return camera:WorldToViewportPoint(top) end)
            local ok2, b = pcall(function() return camera:WorldToViewportPoint(bottom) end)
            if ok1 and ok2 and typeof(t) == "Vector3" and typeof(b) == "Vector3" and t.Z > 0 and b.Z > 0 then
                local h = math.max(18, math.abs(b.Y - t.Y))
                local w = h * 0.52
                local cx = (t.X + b.X) * 0.5
                boxRect = { x = cx - w * 0.5, y = math.min(t.Y, b.Y), w = w, h = h }
            end
        end
    end
    if UI.drawBox then
        pcall(function()
            local vis = showBox and boxRect ~= nil
            UI.drawBox.Visible = vis
            if vis then
                UI.drawBox.Position = Vector2.new(boxRect.x, boxRect.y)
                UI.drawBox.Size = Vector2.new(boxRect.w, boxRect.h)
            end
        end)
    elseif UI.frameBox then
        local box = UI.frameBox
        local vis = showBox and boxRect ~= nil
        box.Visible = vis
        if vis then
            box.Position = UDim2.fromOffset(boxRect.x, boxRect.y)
            box.Size = UDim2.fromOffset(boxRect.w, boxRect.h)
        end
    end
end

function UI.refreshStatus()
    local on = CONFIG.Enabled == true
    if UI.statusPill then
        if on then
            tween(UI.statusPill, { BackgroundColor3 = Theme.accent, BackgroundTransparency = 0.82 }, 0.15)
            tween(UI.statusPillStroke, { Color = Theme.accent, Transparency = 0.15 }, 0.15)
        else
            tween(UI.statusPill, { BackgroundColor3 = Color3.fromRGB(44, 44, 58), BackgroundTransparency = 0.35 }, 0.15)
            tween(UI.statusPillStroke, { Color = Color3.fromRGB(100, 100, 124), Transparency = 0.5 }, 0.15)
        end
    end
    if UI.statusLabel then
        UI.statusLabel.Text = on and "ON" or "OFF"
        UI.statusLabel.TextColor3 = on and Theme.accentLight or Theme.muted
    end
    if UI.dockLabel then
        UI.dockLabel.Text = on and "ON" or "OFF"
    end
end

function UI.setVisible(v)
    v = v ~= false and v ~= nil
    STATE.uiVisible = v
    if UI.gui then pcall(function() UI.gui.Enabled = v end) end
    if not v then
        for _, fn in ipairs(UI.closePopups) do pcall(fn) end
        if STATE.listening and STATE.listening.cancel then pcall(STATE.listening.cancel) end
    end
    STATE.camPointDirty = true
end

function UI.setMinimized(v)
    v = v == true
    STATE.minimized = v
    if UI.windowParts then
        for _, part in ipairs(UI.windowParts) do
            if part then pcall(function() part.Visible = not v end) end
        end
    end
    if UI.dock then pcall(function() UI.dock.Visible = v end) end
    if v then
        for _, fn in ipairs(UI.closePopups) do pcall(fn) end
    end
end

function UI.setConfigStatus(text)
    if not UI.configStatus then return end
    UI.configStatus.Text = tostring(text)
    UI.configStatus.TextTransparency = 0
    UI.statusToken = (UI.statusToken or 0) + 1
    local token = UI.statusToken
    task.delay(3.5, function()
        if not STATE.unloaded and UI.statusToken == token and UI.configStatus then
            tween(UI.configStatus, { TextTransparency = 0.3 }, 0.4)
        end
    end)
end

function UI.refreshSwatches()
    if not UI.swatches then return end
    local cur = CONFIG.Accent
    for _, sw in ipairs(UI.swatches) do
        local same = type(cur) == "table" and sw.rgb[1] == cur[1] and sw.rgb[2] == cur[2] and sw.rgb[3] == cur[3]
        if same then
            tween(sw.stroke, { Color = Color3.fromRGB(255, 255, 255), Transparency = 0.05 }, 0.15)
            pcall(function() sw.stroke.Thickness = 2 end)
        else
            tween(sw.stroke, { Color = Color3.fromRGB(0, 0, 0), Transparency = 0.7 }, 0.15)
            pcall(function() sw.stroke.Thickness = 1 end)
        end
    end
end

--============================== UI: BUILD ==============================
function UI.build()
    if STATE.uiBuilt then return end
    refreshAccentColors()

    local parent = nil
    if type(gethuiFn) == "function" then
        local ok, h = pcall(gethuiFn)
        if ok and typeof(h) == "Instance" then parent = h end
    end
    if not parent and CoreGui then
        local ok, cg = pcall(function() return CoreGui end)
        if ok then parent = cg end
    end
    if not parent and LocalPlayer then
        local ok, pg = pcall(function() return LocalPlayer:FindFirstChildOfClass("PlayerGui") or LocalPlayer:WaitForChild("PlayerGui", 3) end)
        if ok then parent = pg end
    end
    if not parent then
        print("[RivalsAimbot] no GUI parent available (CoreGui/PlayerGui missing)")
        return
    end

    pcall(function()
        local old = parent:FindFirstChild("RivalsAimbotUI")
        if old then old:Destroy() end
    end)

    local gui = new("ScreenGui", {
        Name = "RivalsAimbotUI", ResetOnSpawn = false, IgnoreGuiInset = true,
        ZIndexBehavior = Enum.ZIndexBehavior.Sibling, DisplayOrder = 999999, Enabled = true,
    })
    if not gui then
        print("[RivalsAimbot] failed to create ScreenGui")
        return
    end
    pcall(function() gui.Parent = parent end)
    if not gui.Parent and LocalPlayer then
        local pg = LocalPlayer:FindFirstChildOfClass("PlayerGui")
        if pg then pcall(function() gui.Parent = pg end) end
    end
    if not gui.Parent then
        print("[RivalsAimbot] failed to parent ScreenGui")
        pcall(function() gui:Destroy() end)
        return
    end
    UI.gui = gui
    UI.initVisuals()

    local cam0 = workspace.CurrentCamera
    local vp = (cam0 and cam0.ViewportSize) or Vector2.new(1280, 720)
    local startX = math.max(8, math.floor((vp.X - UI.W) * 0.5))
    local startY = math.max(8, math.floor((vp.Y - UI.H) * 0.5))

    local root = new("Frame", {
        Parent = gui, Name = "Root", BackgroundTransparency = 1, Size = UDim2.fromOffset(UI.W, UI.H),
        Position = UDim2.fromOffset(startX, startY), Active = false, ZIndex = 1,
    })
    UI.root = root

    local shadowFar = new("Frame", {
        Parent = root, BackgroundColor3 = Color3.fromRGB(0, 0, 0), BackgroundTransparency = 0.72, BorderSizePixel = 0,
        Size = UDim2.new(1, 20, 1, 26), Position = UDim2.fromOffset(-10, 4), ZIndex = 1, Active = false,
    })
    new("UICorner", { Parent = shadowFar, CornerRadius = UDim.new(0, 22) })
    local shadowNear = new("Frame", {
        Parent = root, BackgroundColor3 = Color3.fromRGB(0, 0, 0), BackgroundTransparency = 0.62, BorderSizePixel = 0,
        Size = UDim2.new(1, 8, 1, 12), Position = UDim2.fromOffset(-4, 4), ZIndex = 2, Active = false,
    })
    new("UICorner", { Parent = shadowNear, CornerRadius = UDim.new(0, 16) })
    local window = new("Frame", {
        Parent = root, Name = "Window", BackgroundColor3 = Theme.panel, BackgroundTransparency = 0.08, BorderSizePixel = 0,
        Size = UDim2.new(1, 0, 1, 0), Position = UDim2.fromOffset(0, 0), ZIndex = 3, Active = false,
    })
    new("UICorner", { Parent = window, CornerRadius = UDim.new(0, 12) })
    local winStroke = new("UIStroke", { Parent = window, Color = Color3.fromRGB(255, 255, 255), Transparency = 0.72, Thickness = 1, ApplyStrokeMode = Enum.ApplyStrokeMode.Border })
    local winGrad = new("UIGradient", {
        Parent = winStroke, Rotation = 35,
        Color = ColorSequence.new({
            ColorSequenceKeypoint.new(0, Theme.accentLight),
            ColorSequenceKeypoint.new(0.5, Color3.fromRGB(220, 220, 240)),
            ColorSequenceKeypoint.new(1, Theme.accentDim),
        }),
        Transparency = NumberSequence.new({
            NumberSequenceKeypoint.new(0, 0.1),
            NumberSequenceKeypoint.new(0.5, 0.6),
            NumberSequenceKeypoint.new(1, 0.3),
        }),
    })
    UI.windowParts = { shadowFar, shadowNear, window }
    UI.window = window
    UI.bindAccent(function(a, l, d)
        pcall(function()
            winGrad.Color = ColorSequence.new({
                ColorSequenceKeypoint.new(0, l),
                ColorSequenceKeypoint.new(0.5, Color3.fromRGB(220, 220, 240)),
                ColorSequenceKeypoint.new(1, d),
            })
        end)
    end)

    --──────────── Top bar ────────────
    local topbar = new("Frame", { Parent = window, BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 52), Position = UDim2.fromOffset(0, 0), Active = true })
    local logoBar = new("Frame", { Parent = topbar, BackgroundColor3 = Theme.accent, BorderSizePixel = 0, Size = UDim2.fromOffset(4, 26), Position = UDim2.fromOffset(16, 13) })
    new("UICorner", { Parent = logoBar, CornerRadius = UDim.new(1, 0) })
    new("TextLabel", { Parent = topbar, BackgroundTransparency = 1, Position = UDim2.fromOffset(28, 7), Size = UDim2.fromOffset(160, 24), Font = FONT, Text = "RIVALS", TextSize = 19, TextColor3 = Color3.fromRGB(248, 248, 255), TextXAlignment = Enum.TextXAlignment.Left })
    local subtitle = new("TextLabel", { Parent = topbar, BackgroundTransparency = 1, Position = UDim2.fromOffset(29, 29), Size = UDim2.fromOffset(140, 14), Font = FONT, Text = "AIMBOT", TextSize = 9, TextColor3 = Theme.accentLight, TextXAlignment = Enum.TextXAlignment.Left })

    local pill = new("Frame", { Parent = topbar, AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -144, 0.5, 0), Size = UDim2.fromOffset(72, 24), BackgroundColor3 = Theme.accent, BackgroundTransparency = 0.82, BorderSizePixel = 0 })
    new("UICorner", { Parent = pill, CornerRadius = UDim.new(1, 0) })
    local pillStroke = new("UIStroke", { Parent = pill, Color = Theme.accent, Transparency = 0.15, Thickness = 1 })
    local statusDot = new("Frame", { Parent = pill, AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.new(0, 10, 0.5, 0), Size = UDim2.fromOffset(7, 7), BackgroundColor3 = Theme.accentLight, BorderSizePixel = 0 })
    new("UICorner", { Parent = statusDot, CornerRadius = UDim.new(1, 0) })
    local statusLabel = new("TextLabel", { Parent = pill, BackgroundTransparency = 1, Position = UDim2.new(0, 22, 0, 0), Size = UDim2.new(1, -24, 1, 0), Font = FONT, Text = "ON", TextSize = 11, TextColor3 = Theme.accentLight, TextXAlignment = Enum.TextXAlignment.Left })
    UI.statusPill, UI.statusPillStroke, UI.statusDot, UI.statusLabel = pill, pillStroke, statusDot, statusLabel

    UI.bindAccent(function(a, l, d)
        logoBar.BackgroundColor3 = a
        subtitle.TextColor3 = l
        statusDot.BackgroundColor3 = l
    end)

    local function topButton(text, xOff, onClick, danger)
        local b = new("TextButton", {
            Parent = topbar, AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, xOff, 0.5, 0), Size = UDim2.fromOffset(26, 26),
            BackgroundColor3 = Color3.fromRGB(255, 255, 255), BackgroundTransparency = 0.95, AutoButtonColor = false,
            Text = text, Font = FONT, TextSize = 15, TextColor3 = Theme.subtext, BorderSizePixel = 0, Active = true,
        })
        new("UICorner", { Parent = b, CornerRadius = UDim.new(0, 8) })
        bind(b.MouseEnter, function()
            tween(b, { BackgroundTransparency = danger and 0.78 or 0.9, BackgroundColor3 = danger and Color3.fromRGB(255, 70, 90) or Theme.accent, TextColor3 = Color3.fromRGB(255, 255, 255) }, 0.15)
        end)
        bind(b.MouseLeave, function()
            tween(b, { BackgroundTransparency = 0.95, BackgroundColor3 = Color3.fromRGB(255, 255, 255), TextColor3 = Theme.subtext }, 0.15)
        end)
        bind(b.MouseButton1Click, function()
            local ok, err = pcall(onClick)
            if not ok then print("[RivalsAimbot] top button error: " .. tostring(err)) end
        end)
        return b
    end
    topButton("-", -42, function() UI.setMinimized(true) end, false)
    topButton("X", -12, function() UI.setVisible(false) end, true)

    local dragStart, startPos
    bind(topbar.InputBegan, function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
            dragStart = Vector2.new(input.Position.X, input.Position.Y)
            startPos = root.Position
            STATE.uiDrag = true
        end
    end)
    bind(UserInputService.InputChanged, function(input)
        if not dragStart then return end
        if input.UserInputType ~= Enum.UserInputType.MouseMovement and input.UserInputType ~= Enum.UserInputType.Touch then return end
        local cam = workspace.CurrentCamera
        local vp2 = (cam and cam.ViewportSize) or vp
        local dx = input.Position.X - dragStart.X
        local dy = input.Position.Y - dragStart.Y
        local nx = clamp(startPos.X.Offset + dx, 0, math.max(0, vp2.X - UI.W))
        local ny = clamp(startPos.Y.Offset + dy, 0, math.max(0, vp2.Y - UI.H))
        root.Position = UDim2.fromOffset(math.floor(nx), math.floor(ny))
    end)
    bind(UserInputService.InputEnded, function(input)
        if dragStart ~= nil and (input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch) then
            dragStart = nil
            STATE.uiDrag = false
        end
    end)

    --──────────── Tabs ────────────
    local tabBar = new("Frame", { Parent = window, BackgroundColor3 = Color3.fromRGB(255, 255, 255), BackgroundTransparency = 0.955, BorderSizePixel = 0, Position = UDim2.fromOffset(16, 54), Size = UDim2.new(1, -32, 0, 32), Active = false })
    new("UICorner", { Parent = tabBar, CornerRadius = UDim.new(0, 9) })
    local content = new("Frame", { Parent = window, BackgroundTransparency = 1, Position = UDim2.fromOffset(0, 94), Size = UDim2.new(1, 0, 1, -100), Active = false })

    local tabNames = { "Aimbot", "Visuals", "Config" }
    local tabButtons, pages, pageOrders = {}, {}, {}
    local function makePage(i)
        local page = new("ScrollingFrame", {
            Parent = content, Name = "Page" .. tostring(i), BackgroundTransparency = 1, BorderSizePixel = 0,
            Position = UDim2.fromOffset(0, 0), Size = UDim2.new(1, 0, 1, 0),
            CanvasSize = UDim2.new(0, 0, 0, 0), AutomaticCanvasSize = Enum.AutomaticSize.Y,
            ScrollingDirection = Enum.ScrollingDirection.Y, ScrollBarThickness = 2,
            ScrollBarImageColor3 = Theme.accent, ScrollBarImageTransparency = 0.25,
            Visible = (i == 1), Active = true, ClipsDescendants = true,
        })
        new("UIPadding", { Parent = page, PaddingLeft = UDim.new(0, 16), PaddingRight = UDim.new(0, 12), PaddingTop = UDim.new(0, 4), PaddingBottom = UDim.new(0, 16) })
        new("UIListLayout", { Parent = page, FillDirection = Enum.FillDirection.Vertical, SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 8), HorizontalAlignment = Enum.HorizontalAlignment.Left })
        return page
    end
    local function selectTab(i)
        for _, fn in ipairs(UI.closePopups) do pcall(fn) end
        for j, tb in ipairs(tabButtons) do
            local sel = j == i
            if pages[j] then pages[j].Visible = sel end
            tween(tb, {
                BackgroundColor3 = sel and Theme.accent or Color3.fromRGB(255, 255, 255),
                BackgroundTransparency = sel and 0.80 or 1,
                TextColor3 = sel and Theme.accentLight or Theme.subtext,
            }, 0.15)
        end
    end
    local tabX = { 4, 132, 260 }
    for i, name in ipairs(tabNames) do
        local tb = new("TextButton", {
            Parent = tabBar, Position = UDim2.fromOffset(tabX[i], 4), Size = UDim2.fromOffset(124, 24),
            BackgroundColor3 = Color3.fromRGB(255, 255, 255), BackgroundTransparency = 1, AutoButtonColor = false,
            Text = name, Font = FONT, TextSize = 12, TextColor3 = Theme.subtext, BorderSizePixel = 0, Active = true,
        })
        new("UICorner", { Parent = tb, CornerRadius = UDim.new(0, 7) })
        tabButtons[i] = tb
        pages[i] = makePage(i)
        bind(tb.MouseButton1Click, function() selectTab(i) end)
        bind(tb.MouseEnter, function()
            if not pages[i].Visible then tween(tb, { BackgroundTransparency = 0.92, TextColor3 = Theme.text }, 0.15) end
        end)
        bind(tb.MouseLeave, function()
            if not pages[i].Visible then tween(tb, { BackgroundTransparency = 1, TextColor3 = Theme.subtext }, 0.15) end
        end)
    end
    UI.pages = pages
    UI.bindAccent(function(a, l, d)
        for i, tb in ipairs(tabButtons) do
            if pages[i] and pages[i].Visible then
                tb.BackgroundColor3 = a
                tb.TextColor3 = l
            end
        end
        for _, pg in ipairs(pages) do
            if pg then pcall(function() pg.ScrollBarImageColor3 = a end) end
        end
    end)

    local function addItem(page, inst)
        pageOrders[page] = (pageOrders[page] or 0) + 1
        inst.LayoutOrder = pageOrders[page]
        return inst
    end
    local function section(page, text)
        local lbl = UI.sectionLabel(page, text)
        addItem(page, lbl)
        return lbl
    end
    local function addToggle(grid, key, label, order, onChange)
        local w = UI.createToggle(grid, {
            label = label, value = CONFIG[key] == true, order = order,
            onChange = function(v)
                if onChange then pcall(onChange, v) else CONFIG[key] = v end
            end,
        })
        UI.controls.toggles[key] = w
        return w
    end
    local function makeSlider(page, key, label, format, onChange)
        local r = RANGES[key]
        local w = UI.createSlider(page, {
            label = label, value = CONFIG[key], min = r[1], max = r[2], step = r[3], precision = r[4], format = format,
            onChange = function(v)
                if onChange then pcall(onChange, v) else CONFIG[key] = v end
            end,
        })
        UI.controls.sliders[key] = w
        addItem(page, w.row)
        return w
    end

    --──────────── Page 1: Aimbot ────────────
    local pageA = pages[1]
    section(pageA, "AIMBOT")
    local g1 = UI.createGrid(pageA, 3)
    addItem(pageA, g1)
    addToggle(g1, "Enabled", "Enabled", 1, function(v)
        CONFIG.Enabled = v
        STATE.target = nil; STATE.targetUser = nil; STATE.lastFire = 0; STATE.camPointDirty = true
        UI.refreshStatus()
    end)
    addToggle(g1, "SilentAim", "Silent Aim", 2, function(v)
        CONFIG.SilentAim = v
        STATE.camPoint = nil; STATE.camPointDirty = true; STATE.camAngle = 180; STATE.lastFire = 0
    end)
    addToggle(g1, "AutoFire", "Auto Fire", 3, function(v) CONFIG.AutoFire = v; STATE.lastFire = 0 end)
    addToggle(g1, "VisibleCheck", "Visible Check", 4, function(v) CONFIG.VisibleCheck = v; STATE.targetUser = nil; STATE.camPointDirty = true end)
    addToggle(g1, "TeamCheck", "Team Check", 5, function(v) CONFIG.TeamCheck = v; STATE.targetUser = nil; STATE.camPointDirty = true end)

    section(pageA, "TARGETING")
    makeSlider(pageA, "FOV", "FOV", function(v) return string.format("%d px", math.floor(v + 0.5)) end)
    makeSlider(pageA, "HeadChance", "Head Chance", function(v) return string.format("%d%%", math.floor(v + 0.5)) end)
    makeSlider(pageA, "Smoothness", "Smoothness", function(v) return string.format("%d / 10", math.floor(v + 0.5)) end)
    makeSlider(pageA, "ReactionMs", "Reaction", function(v) return string.format("%d ms", math.floor(v + 0.5)) end)
    makeSlider(pageA, "MissChance", "Miss Chance", function(v) return string.format("%.1f%%", v) end)
    makeSlider(pageA, "FireDelay", "Fire Delay", function(v) return string.format("%.2f s", v) end)
    local dd = UI.createDropdown(pageA, {
        label = "Priority", options = { "Crosshair", "Distance" }, value = CONFIG.Priority,
        onChange = function(v) CONFIG.Priority = v; STATE.targetUser = nil end,
    })
    UI.controls.dropdowns.Priority = dd
    addItem(pageA, dd.row)

    --──────────── Page 2: Visuals ────────────
    local pageV = pages[2]
    section(pageV, "OVERLAYS")
    local g2 = UI.createGrid(pageV, 2)
    addItem(pageV, g2)
    addToggle(g2, "FOVCircle", "FOV Circle", 1, function(v) CONFIG.FOVCircle = v end)
    addToggle(g2, "TargetLine", "Target Line", 2, function(v) CONFIG.TargetLine = v end)
    addToggle(g2, "TargetBox", "Target Box", 3, function(v) CONFIG.TargetBox = v end)
    addToggle(g2, "HideVisualsWithUI", "Hide with UI", 4, function(v) CONFIG.HideVisualsWithUI = v end)
    section(pageV, "INFO")
    local note = new("TextLabel", {
        Parent = pageV, BackgroundColor3 = Color3.fromRGB(255, 255, 255), BackgroundTransparency = 0.955, BorderSizePixel = 0,
        Size = UDim2.new(1, 0, 0, 64), Font = FONT,
        Text = "Overlays use Drawing when the executor exposes it, otherwise GUI frames. Hide with UI hides overlays while the menu is closed. The FOV circle follows the FOV slider live.",
        TextSize = 11, TextColor3 = Theme.subtext, TextWrapped = true, TextXAlignment = Enum.TextXAlignment.Left, TextYAlignment = Enum.TextYAlignment.Center,
    })
    new("UICorner", { Parent = note, CornerRadius = UDim.new(0, 9) })
    new("UIPadding", { Parent = note, PaddingLeft = UDim.new(0, 10), PaddingRight = UDim.new(0, 10), PaddingTop = UDim.new(0, 6), PaddingBottom = UDim.new(0, 6) })
    addItem(pageV, note)

    --──────────── Page 3: Config ────────────
    local pageC = pages[3]
    section(pageC, "CONFIG")
    local btnRow = new("Frame", { Parent = pageC, Size = UDim2.new(1, 0, 0, 32), BackgroundTransparency = 1, Active = false })
    UI.createButton(btnRow, { text = "Save", size = UDim2.fromOffset(124, 30), position = UDim2.fromOffset(0, 1), onClick = function() CONFIG_IO.save(true) end })
    UI.createButton(btnRow, { text = "Load", size = UDim2.fromOffset(124, 30), position = UDim2.fromOffset(132, 1), onClick = function() CONFIG_IO.load(true) end })
    UI.createButton(btnRow, { text = "Reset", size = UDim2.fromOffset(124, 30), position = UDim2.fromOffset(264, 1), onClick = function() CONFIG_IO.reset(true) end })
    addItem(pageC, btnRow)
    local cfgStatus = new("TextLabel", { Parent = pageC, BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 14), Font = FONT, Text = "config: ready", TextSize = 11, TextColor3 = Theme.subtext, TextXAlignment = Enum.TextXAlignment.Left, TextTransparency = 0.2 })
    new("UIPadding", { Parent = cfgStatus, PaddingLeft = UDim.new(0, 2) })
    UI.configStatus = cfgStatus
    addItem(pageC, cfgStatus)

    section(pageC, "ACCENT")
    local swRow = new("Frame", { Parent = pageC, Size = UDim2.new(1, 0, 0, 32), BackgroundTransparency = 1, Active = false })
    UI.swatches = {}
    for i, rgb in ipairs(ACCENT_PRESETS) do
        local sw = new("TextButton", {
            Parent = swRow, Position = UDim2.fromOffset((i - 1) * 40 + 2, 2), Size = UDim2.fromOffset(28, 28),
            BackgroundColor3 = Color3.fromRGB(rgb[1], rgb[2], rgb[3]), AutoButtonColor = false, Text = "", BorderSizePixel = 0, Active = true,
        })
        new("UICorner", { Parent = sw, CornerRadius = UDim.new(1, 0) })
        local swStroke = new("UIStroke", { Parent = sw, Color = Color3.fromRGB(0, 0, 0), Transparency = 0.7, Thickness = 1 })
        table.insert(UI.swatches, { rgb = rgb, stroke = swStroke, button = sw })
        bind(sw.MouseEnter, function()
            tween(sw, { Size = UDim2.fromOffset(32, 32), Position = UDim2.fromOffset((i - 1) * 40, 0) }, 0.15)
        end)
        bind(sw.MouseLeave, function()
            tween(sw, { Size = UDim2.fromOffset(28, 28), Position = UDim2.fromOffset((i - 1) * 40 + 2, 2) }, 0.15)
        end)
        bind(sw.MouseButton1Click, function()
            CONFIG.Accent = { rgb[1], rgb[2], rgb[3] }
            UI.applyAccent()
        end)
    end
    addItem(pageC, swRow)

    section(pageC, "BALLISTICS")
    local g3 = UI.createGrid(pageC, 1)
    addItem(pageC, g3)
    addToggle(g3, "Hitscan", "Hitscan", 1, function(v) CONFIG.Hitscan = v; STATE.camPointDirty = true end)
    makeSlider(pageC, "BulletSpeed", "Bullet Speed", function(v) return string.format("%d st/s", math.floor(v + 0.5)) end, function(v) CONFIG.BulletSpeed = v; STATE.camPointDirty = true end)

    section(pageC, "KEYBINDS")
    local kbNote = new("TextLabel", { Parent = pageC, BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 16), Font = FONT, Text = "Click a binding, then press the new key. Esc cancels.", TextSize = 11, TextColor3 = Theme.subtext, TextXAlignment = Enum.TextXAlignment.Left })
    new("UIPadding", { Parent = kbNote, PaddingLeft = UDim.new(0, 2) })
    addItem(pageC, kbNote)
    local kbDefs = {
        { key = "Toggle", label = "Toggle Aimbot" },
        { key = "UI", label = "Toggle UI" },
        { key = "Mode", label = "Silent / Camera" },
        { key = "Panic", label = "Panic (unload)" },
    }
    for _, def in ipairs(kbDefs) do
        local w = UI.createKeybind(pageC, {
            label = def.label, value = CONFIG.Keys[def.key],
            onChange = function(name) CONFIG.Keys[def.key] = name end,
        })
        UI.controls.pickers[def.key] = w
        addItem(pageC, w.row)
    end

    --──────────── Minimized dock ────────────
    local dock = new("Frame", {
        Parent = root, Name = "Dock", Visible = false, BackgroundColor3 = Theme.panel, BackgroundTransparency = 0.08, BorderSizePixel = 0,
        Size = UDim2.fromOffset(212, 38), Position = UDim2.fromOffset(0, 0), ZIndex = 5, Active = false,
    })
    new("UICorner", { Parent = dock, CornerRadius = UDim.new(0, 12) })
    local dockStroke = new("UIStroke", { Parent = dock, Color = Theme.accent, Transparency = 0.35, Thickness = 1 })
    local dockDot = new("Frame", { Parent = dock, AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.fromOffset(14, 19), Size = UDim2.fromOffset(8, 8), BackgroundColor3 = Theme.accentLight, BorderSizePixel = 0 })
    new("UICorner", { Parent = dockDot, CornerRadius = UDim.new(1, 0) })
    new("TextLabel", { Parent = dock, BackgroundTransparency = 1, Position = UDim2.fromOffset(28, 0), Size = UDim2.fromOffset(104, 38), Font = FONT, Text = "RIVALS AIMBOT", TextSize = 11, TextColor3 = Theme.text, TextXAlignment = Enum.TextXAlignment.Left })
    local dockLabel = new("TextLabel", { Parent = dock, BackgroundTransparency = 1, Position = UDim2.fromOffset(133, 0), Size = UDim2.fromOffset(30, 38), Font = FONT, Text = "ON", TextSize = 11, TextColor3 = Theme.accentLight, TextXAlignment = Enum.TextXAlignment.Left })
    local dockOpen = new("TextButton", {
        Parent = dock, Position = UDim2.fromOffset(168, 6), Size = UDim2.fromOffset(36, 26),
        BackgroundColor3 = Theme.accent, BackgroundTransparency = 0.78, AutoButtonColor = false, Text = "^",
        Font = FONT, TextSize = 14, TextColor3 = Theme.accentLight, BorderSizePixel = 0, Active = true,
    })
    new("UICorner", { Parent = dockOpen, CornerRadius = UDim.new(0, 8) })
    bind(dockOpen.MouseButton1Click, function() UI.setMinimized(false) end)
    bind(dockOpen.MouseEnter, function() tween(dockOpen, { BackgroundTransparency = 0.55 }, 0.15) end)
    bind(dockOpen.MouseLeave, function() tween(dockOpen, { BackgroundTransparency = 0.78 }, 0.15) end)
    UI.dock, UI.dockDot, UI.dockLabel, UI.dockOpen = dock, dockDot, dockLabel, dockOpen
    UI.bindAccent(function(a, l, d)
        dockStroke.Color = a
        dockDot.BackgroundColor3 = l
        dockLabel.TextColor3 = l
        dockOpen.BackgroundColor3 = a
        dockOpen.TextColor3 = l
    end)

    STATE.uiBuilt = true
    UI.refreshStatus()
    UI.refreshSwatches()
    selectTab(1)
    UI.setMinimized(false)
    UI.setVisible(true)
    print("[RivalsAimbot] UI ready (" .. (STATE.drawingFallback and "frame overlays" or "Drawing overlays") .. ")")
end

--============================== CONFIG IO ==============================
local function sanitizeConfig(cfg)
    local out = deepCopy(DEFAULT_CONFIG)
    if type(cfg) ~= "table" then return out end
    local bools = { "Enabled", "SilentAim", "AutoFire", "VisibleCheck", "TeamCheck", "FOVCircle", "TargetLine", "TargetBox", "HideVisualsWithUI", "Hitscan" }
    for _, k in ipairs(bools) do
        if type(cfg[k]) == "boolean" then out[k] = cfg[k] end
    end
    for k, r in pairs(RANGES) do
        local v = cfg[k]
        if type(v) == "number" and v == v then out[k] = clamp(v, r[1], r[2]) end
    end
    if cfg.Priority == "Crosshair" or cfg.Priority == "Distance" then out.Priority = cfg.Priority end
    if type(cfg.Accent) == "table" then
        local acc, okA = {}, true
        for i = 1, 3 do
            local v = cfg.Accent[i]
            if type(v) == "number" and v == v then acc[i] = clamp(math.floor(v), 0, 255) else okA = false end
        end
        if okA and acc[1] and acc[2] and acc[3] then out.Accent = acc end
    end
    if type(cfg.Keys) == "table" then
        for k, _ in pairs(DEFAULT_KEYS) do
            if type(cfg.Keys[k]) == "string" and #cfg.Keys[k] > 0 then out.Keys[k] = cfg.Keys[k] end
        end
    end
    return out
end

local function pullSaved()
    if type(isfileFn) == "function" and type(readfileFn) == "function" then
        local okE, exists = pcall(isfileFn, CONFIG_FILE)
        if okE and exists then
            local okR, raw = pcall(readfileFn, CONFIG_FILE)
            if okR and type(raw) == "string" and #raw > 0 then
                local okD, d = pcall(function() return HttpService:JSONDecode(raw) end)
                if okD and type(d) == "table" then return d end
            end
        end
    end
    if type(genv.RivalsAimbotConfig) == "table" then return genv.RivalsAimbotConfig end
    return nil
end

function CONFIG_IO.apply(cfg, pushWidgets)
    local clean = sanitizeConfig(cfg)
    local keys = clean.Keys
    for k, v in pairs(clean) do CONFIG[k] = v end
    CONFIG.Keys = keys
    refreshAccentColors()
    STATE.target = nil
    STATE.targetUser = nil
    STATE.camPoint = nil
    STATE.camBase = nil
    STATE.camPointDirty = true
    STATE.lastFire = 0
    STATE.lastPoint = nil
    if pushWidgets and STATE.uiBuilt then
        local ctl = UI.controls
        if ctl then
            for k, w in pairs(ctl.toggles) do
                if type(clean[k]) == "boolean" then pcall(w.set, clean[k]) end
            end
            for k, w in pairs(ctl.sliders) do
                if type(clean[k]) == "number" then pcall(w.set, clean[k]) end
            end
            for k, w in pairs(ctl.dropdowns) do
                if clean[k] ~= nil then pcall(w.set, clean[k]) end
            end
            for k, w in pairs(ctl.pickers) do
                if clean.Keys and clean.Keys[k] then pcall(w.set, clean.Keys[k]) end
            end
        end
    end
    if UI.applyAccent then pcall(UI.applyAccent) end
    if UI.refreshStatus then pcall(UI.refreshStatus) end
end

function CONFIG_IO.save()
    local data = deepCopy(CONFIG)
    genv.RivalsAimbotConfig = deepCopy(data)
    if type(writefileFn) == "function" then
        local okEnc, encoded = pcall(function() return HttpService:JSONEncode(data) end)
        if okEnc and type(encoded) == "string" then
            local okW, err = pcall(writefileFn, CONFIG_FILE, encoded)
            if okW then
                if UI.setConfigStatus then UI.setConfigStatus("saved to getgenv() and " .. CONFIG_FILE) end
                return true
            end
            print("[RivalsAimbot] writefile failed: " .. tostring(err))
            if UI.setConfigStatus then UI.setConfigStatus("saved to getgenv() only (writefile failed)") end
            return true
        end
    end
    if UI.setConfigStatus then UI.setConfigStatus("saved to getgenv().RivalsAimbotConfig (no writefile)") end
    return true
end

function CONFIG_IO.load()
    local data = nil
    if type(isfileFn) == "function" and type(readfileFn) == "function" then
        local okE, exists = pcall(isfileFn, CONFIG_FILE)
        if okE and exists then
            local okR, raw = pcall(readfileFn, CONFIG_FILE)
            if okR and type(raw) == "string" and #raw > 0 then
                local okD, decoded = pcall(function() return HttpService:JSONDecode(raw) end)
                if okD and type(decoded) == "table" then
                    data = decoded
                else
                    print("[RivalsAimbot] " .. CONFIG_FILE .. " is not valid JSON; ignoring file")
                end
            end
        end
    end
    if data == nil and type(genv.RivalsAimbotConfig) == "table" then data = genv.RivalsAimbotConfig end
    if data == nil then
        if UI.setConfigStatus then UI.setConfigStatus("no saved config found") end
        return false
    end
    CONFIG_IO.apply(data, true)
    if UI.setConfigStatus then UI.setConfigStatus("config loaded") end
    return true
end

function CONFIG_IO.reset()
    CONFIG_IO.apply(deepCopy(DEFAULT_CONFIG), true)
    if UI.setConfigStatus then UI.setConfigStatus("config reset to defaults") end
    return true
end

--============================== INIT ==============================
local INIT = {}

local KEY_ALIASES = {
    RightShift = "RightShift", LeftShift = "LeftShift", RightControl = "RightCtrl", LeftControl = "LeftCtrl",
    RightAlt = "RightAlt", LeftAlt = "LeftAlt", Escape = "Escape", Return = "Return", Backspace = "Backspace",
    Space = "Space", Tab = "Tab", Delete = "Delete", End = "End", Home = "Home", Insert = "Insert",
    PageUp = "PageUp", PageDown = "PageDown", Up = "Up", Down = "Down", Left = "Left", Right = "Right",
}

local function normalizeKeyName(name)
    if type(name) ~= "string" then return nil end
    local ok, kc = pcall(function() return Enum.KeyCode[name] end)
    if ok and kc then return kc.Name end
    local alias = KEY_ALIASES[name]
    if alias then
        local ok2, kc2 = pcall(function() return Enum.KeyCode[alias] end)
        if ok2 and kc2 then return kc2.Name end
    end
    return nil
end

local function setEnabled(v)
    CONFIG.Enabled = v == true
    STATE.target = nil
    STATE.targetUser = nil
    STATE.lastFire = 0
    STATE.camPoint = nil
    STATE.camBase = nil
    STATE.camPointDirty = true
    if UI.controls and UI.controls.toggles.Enabled then pcall(UI.controls.toggles.Enabled.set, CONFIG.Enabled) end
    if UI.refreshStatus then pcall(UI.refreshStatus) end
end

local function setSilent(v)
    CONFIG.SilentAim = v == true
    STATE.camPoint = nil
    STATE.camBase = nil
    STATE.camPointDirty = true
    STATE.camAngle = 180
    STATE.lastFire = 0
    if UI.controls and UI.controls.toggles.SilentAim then pcall(UI.controls.toggles.SilentAim.set, CONFIG.SilentAim) end
end

function INIT.bindInput()
    bind(UserInputService.InputBegan, function(input, processed)
        if STATE.unloaded then return end
        if processed and not STATE.listening then return end
        local kc = input.KeyCode
        if STATE.listening then
            if input.UserInputType ~= Enum.UserInputType.Keyboard or kc == Enum.KeyCode.Unknown then return end
            local listener = STATE.listening
            STATE.listening = nil
            if kc == Enum.KeyCode.Escape then
                if listener.cancel then pcall(listener.cancel) end
                return
            end
            if listener.apply then pcall(listener.apply, kc.Name) end
            return
        end
        if input.UserInputType ~= Enum.UserInputType.Keyboard or kc == Enum.KeyCode.Unknown then return end
        local name = kc.Name
        local keys = CONFIG.Keys
        if name == keys.Toggle then
            setEnabled(not CONFIG.Enabled)
        elseif name == keys.UI then
            if UI.gui then UI.setVisible(not STATE.uiVisible) end
        elseif name == keys.Mode then
            setSilent(not CONFIG.SilentAim)
        elseif name == keys.Panic then
            INIT.unload()
        end
    end)
end

function INIT.unload()
    if STATE.unloaded then return end
    STATE.unloaded = true
    STATE.active = false
    STATE.uiDrag = false
    if STATE.hookInstalled then
        if STATE.hookedNamecall and STATE.oldNamecall then
            pcall(function() debug.setmetamethod(game, "__namecall", STATE.oldNamecall) end)
        end
        if type(restorefunctionFn) == "function" then
            for _, h in ipairs(STATE.hookedFns) do pcall(restorefunctionFn, h.orig) end
        end
        STATE.hookInstalled = false
        STATE.hookedFns = {}
    end
    for _, c in ipairs(STATE.connections) do pcall(function() c:Disconnect() end) end
    STATE.connections = {}
    if UI.drawing then
        for _, obj in ipairs(UI.drawing) do pcall(function() obj:Remove() end) end
    end
    UI.drawing = {}
    if UI.gui then pcall(function() UI.gui:Destroy() end) end
    UI.gui = nil
    STATE.uiBuilt = false
    pcall(function()
        if type(genv.RivalsAimbot) == "table" and genv.RivalsAimbot.__instance == INIT then genv.RivalsAimbot = nil end
        if genv.RivalsAimbotLoaded == INIT then genv.RivalsAimbotLoaded = nil end
    end)
    print("[RivalsAimbot] unloaded, hooks restored, UI destroyed")
end

function INIT.start()
    LocalPlayer = LocalPlayer or (Players and Players.LocalPlayer)
    local saved = pullSaved()
    local initial = sanitizeConfig(saved or deepCopy(DEFAULT_CONFIG))
    local initialKeys = initial.Keys
    for k, v in pairs(initial) do CONFIG[k] = v end
    CONFIG.Keys = initialKeys
    refreshAccentColors()

    scanBudget = 600
    pcall(function() scanForRemotes(ReplicatedStorage, 0, "ReplicatedStorage") end)
    scanBudget = 200
    pcall(function() scanForRemotes(workspace, 0, "Workspace") end)

    local hooked = false
    local okH, hres = pcall(installHooks)
    if okH then hooked = hres == true end
    STATE.hookInstalled = hooked

    local okUI, uiErr = pcall(UI.build)
    if not okUI then print("[RivalsAimbot] UI build failed: " .. tostring(uiErr)) end

    INIT.bindInput()

    local renderErrLogged = false
    bind(RunService.RenderStepped, function(dt)
        local ok, err = pcall(onRender, dt)
        if not ok and not renderErrLogged then
            renderErrLogged = true
            print("[RivalsAimbot] render loop error: " .. tostring(err))
        end
    end)

    genv.RivalsAimbot = {
        __instance = INIT,
        version = STATE.version,
        Unload = INIT.unload,
        SaveConfig = CONFIG_IO.save,
        LoadConfig = CONFIG_IO.load,
        ResetConfig = CONFIG_IO.reset,
        Config = CONFIG,
        State = STATE,
        SetEnabled = setEnabled,
        SetSilent = setSilent,
    }
    genv.RivalsAimbotLoaded = INIT

    print(string.format(
        "[RivalsAimbot] loaded v%s | hooks=%s | silent=%s | remote candidates=%d | UI=%s",
        STATE.version, tostring(hooked), tostring(STATE.silentSupported == true),
        STATE.discoveredCount, tostring(STATE.uiBuilt == true)
    ))
end

--============================== ENTRY ==============================
do
    local prev = genv.RivalsAimbotLoaded
    if type(prev) == "table" and type(prev.unload) == "function" then
        pcall(prev.unload)
    end
    INIT.start()
end
