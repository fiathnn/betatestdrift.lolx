--drift.lol
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local HttpService = game:GetService("HttpService")
local UserInputService = game:GetService("UserInputService")
local GuiService = game:GetService("GuiService")
local TextService = game:GetService("TextService")
local Workspace = game:GetService("Workspace")
local Lighting = game:GetService("Lighting")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local lp = Players.LocalPlayer

local function wrap(fn)
    if newcclosure then
        local ok, res = pcall(newcclosure, fn)
        if ok then return res end
    end
    return fn
end

local function getEnvFn()
    if getrenv then
        local ok, f = pcall(getrenv)
        if ok and f then return f end
    end
    if getfenv then return getfenv end
    return _G
end

local function getRequireEnv()
    if not getfenv then return nil end
    local ok, env = pcall(getfenv, require)
    if ok then return env end
    return nil
end

local Bypass = {
    kickImmune = false,
    mtShield = false,
    telemetryNull = false,
    controllerLock = false,
    earlyInjection = false,
    hooks = {},
    refs = {},
    captured = {},
    voidCount = 0,
    voidVoids = 0,
    scanThreads = {},
    initHooks = {},
    pressure = 0.7,
}

local VOID_CONTROLLER_NAMES = {
    "MiscellaneousController",
    "CameraSecurity",
    "AnalyticsPipelineController",
    "SecurityController",
    "TelemetryController",
    "DetectionController",
    "AntiCheatController",
    "MovementValidator",
}

local Voidspam = {
    enabled = false,
    rate = 120,
    pressure = 0.7,
    burstMax = 60,
    burstWindow = 1,
    burstCount = 0,
    burstResetAt = 0,
    mirror = {},
    mirrorMax = 80,
    probers = {},
    threads = {},
    conns = {},
    watchdogConn = nil,
    totalCalls = 0,
    totalVoids = 0,
}

local function randomVoidReturn()
    local roll = math.random(4)
    if roll == 1 then return nil
    elseif roll == 2 then return false
    elseif roll == 3 then return {}
    else return nil, nil, nil, nil, nil, nil, nil, nil end
end

local function tallyProber()
    local tb = debug.traceback()
    for line in string.gmatch(tb, "[^\n]+") do
        for _, name in ipairs(VOID_CONTROLLER_NAMES) do
            if line:find(name, 1, true) then
                local entry = Voidspam.probers[name]
                if not entry then
                    entry = { name = name, hits = 0, last = 0 }
                    Voidspam.probers[name] = entry
                end
                entry.hits = entry.hits + 1
                entry.last = tick()
                return
            end
        end
    end
end

local function mirrorPush(url, body)
    table.insert(Voidspam.mirror, 1, {
        url = tostring(url),
        body = tostring(body or ""),
        time = os.date("%H:%M:%S"),
    })
    while #Voidspam.mirror > Voidspam.mirrorMax do
        table.remove(Voidspam.mirror)
    end
end

local function burstAllow()
    local now = tick()
    if now > Voidspam.burstResetAt then
        Voidspam.burstCount = 0
        Voidspam.burstResetAt = now + Voidspam.burstWindow
    end
    if Voidspam.burstCount >= Voidspam.burstMax then
        return false
    end
    Voidspam.burstCount = Voidspam.burstCount + 1
    return true
end

local function deepHookTable(tbl, prefix, depth)
    depth = depth or 0
    if depth > 4 or type(tbl) ~= "table" then return end
    for k, v in pairs(tbl) do
        local key = prefix .. "." .. tostring(k)
        if type(v) == "function" then
            if not Bypass.hooks[key] then
                local orig = v
                local wrapped = function(...)
                    Voidspam.totalCalls = Voidspam.totalCalls + 1
                    if Voidspam.enabled and burstAllow() then
                        tallyProber()
                        if math.random() < Voidspam.pressure then
                            Voidspam.totalVoids = Voidspam.totalVoids + 1
                            Bypass.voidVoids = Bypass.voidVoids + 1
                            Bypass.voidCount = Bypass.voidCount + 1
                            return randomVoidReturn()
                        end
                    end
                    return orig(...)
                end
                local ok = pcall(function() tbl[k] = wrapped end)
                if ok then
                    Bypass.hooks[key] = true
                    Bypass.refs[key] = { tbl = tbl, key = k, wrapped = wrapped, orig = orig }
                end
            end
        elseif type(v) == "table" then
            deepHookTable(v, key, depth + 1)
        end
    end
end

local function installEarlyInjection()
    if Bypass.earlyInjection then return true end
    if not hookfunction then return false end
    local ok = pcall(function()
        local oldGetService = game.GetService
        Bypass.initHooks.getService = hookfunction(oldGetService, wrap(function(self, name, ...)
            local svc = oldGetService(self, name, ...)
            if (name == "ReplicatedStorage" or name == "ServerStorage") and not Bypass.captured["_svc_" .. name] then
                Bypass.captured["_svc_" .. name] = svc
                task.spawn(function()
                    task.wait(0.05)
                    local reqEnv = getRequireEnv()
                    for _, desc in ipairs(svc:GetDescendants()) do
                        if desc:IsA("ModuleScript") then
                            local n = desc.Name
                            for _, target in ipairs(VOID_CONTROLLER_NAMES) do
                                if n == target or n:find(target) then
                                    if reqEnv and reqEnv[desc] then reqEnv[desc] = nil end
                                    break
                                end
                            end
                        end
                    end
                end)
            end
            return svc
        end))
    end)
    if ok then Bypass.earlyInjection = true return true end
    return false
end

local function installKickHook()
    if Bypass.hooks.kick then return end
    if not hookfunction then return end
    pcall(function()
        local oldKick = lp.Kick
        Bypass.hooks.kick = true
        hookfunction(oldKick, wrap(function(self, ...)
            if Bypass.kickImmune then
                Bypass.voidCount = Bypass.voidCount + 1
                return nil
            end
            return oldKick(self, ...)
        end))
    end)
end

local function installMetatableHook()
    if Bypass.hooks.mt then return end
    if not hookfunction then return end
    pcall(function()
        local env = getEnvFn()
        local oldMT = env and env.setmetatable or setmetatable
        local newMT
        newMT = hookfunction(oldMT, wrap(function(t, mt)
            if Bypass.mtShield and type(mt) == "table" then
                local mode = rawget(mt, "__mode")
                if mode then
                    local tb = debug.traceback()
                    if tb:find("MiscellaneousController")
                    or tb:find("CameraSecurity")
                    or tb:find("AnalyticsPipelineController")
                    or tb:find("SecurityController")
                    or tb:find("AntiCheatController") then
                        Bypass.voidCount = Bypass.voidCount + 1
                        Bypass.voidVoids = Bypass.voidVoids + 1
                        return newMT({1, 2, 3}, {})
                    end
                end
            end
            return newMT(t, mt)
        end))
        Bypass.hooks.mt = true
    end)
end

local function installTelemetryHook()
    if Bypass.hooks.telemetry then return end
    if not hookfunction then return end
    pcall(function()
        local oldPost = HttpService.PostAsync
        hookfunction(oldPost, wrap(function(self, url, body, ...)
            local lower = string.lower(tostring(url))
            local isTelemetry = lower:find("telemetry")
                or lower:find("analytics")
                or lower:find("detect")
                or lower:find("log")
                or lower:find("report")
                or lower:find("anticheat")
            if isTelemetry then
                mirrorPush(url, body)
                if Bypass.telemetryNull then
                    Bypass.voidCount = Bypass.voidCount + 1
                    Bypass.voidVoids = Bypass.voidVoids + 1
                    return "{}"
                end
            end
            return oldPost(self, url, body, ...)
        end))
        Bypass.hooks.telemetry = true
    end)
end

local function startControllerScanner()
    if Bypass.scanThreads[1] then return end
    table.insert(Bypass.scanThreads, task.spawn(function()
        while Bypass.controllerLock do
            task.wait(0.4)
            for _, name in ipairs(VOID_CONTROLLER_NAMES) do
                local ctrl = rawget(_G, name)
                if ctrl and type(ctrl) == "table" then
                    deepHookTable(ctrl, name)
                end
            end
            pcall(function()
                local reqEnv = getRequireEnv()
                if reqEnv then
                    for k, v in pairs(reqEnv) do
                        if type(v) == "table" and type(k) == "userdata" and k.Name then
                            if k.Name:find("Controller") or k.Name:find("Security")
                            or k.Name:find("Analytics") or k.Name:find("Telemetry") then
                                deepHookTable(v, k.Name)
                            end
                        end
                    end
                end
            end)
            for _, desc in ipairs(game:GetDescendants()) do
                if desc:IsA("ModuleScript") then
                    local n = desc.Name
                    if n:find("Controller") or n:find("Security")
                    or n:find("Analytics") or n:find("Telemetry") or n:find("AntiCheat") then
                        local key = "mod_" .. desc:GetFullName()
                        if not Bypass.hooks[key] then
                            pcall(function()
                                local m = require(desc)
                                if type(m) == "table" then
                                    deepHookTable(m, n)
                                    Bypass.hooks[key] = true
                                end
                            end)
                        end
                    end
                end
            end
        end
    end))
end

local function stopControllerScanner()
    for _, t in ipairs(Bypass.scanThreads) do pcall(task.cancel, t) end
    Bypass.scanThreads = {}
end

local function startWatchdog()
    if Voidspam.watchdogConn then return end
    Voidspam.watchdogConn = task.spawn(function()
        while Voidspam.enabled do
            task.wait(1.0)
            for key, ref in pairs(Bypass.refs) do
                pcall(function()
                    if ref.tbl[ref.key] ~= ref.wrapped then
                        ref.tbl[ref.key] = ref.wrapped
                    end
                end)
            end
            for _, name in ipairs(VOID_CONTROLLER_NAMES) do
                local ctrl = rawget(_G, name)
                if ctrl and type(ctrl) == "table" then
                    deepHookTable(ctrl, name)
                end
            end
        end
    end)
end

local function stopWatchdog()
    if Voidspam.watchdogConn then
        pcall(task.cancel, Voidspam.watchdogConn)
        Voidspam.watchdogConn = nil
    end
end

local function startVoidspam()
    if Voidspam.enabled then return end
    Voidspam.enabled = true
    table.insert(Voidspam.conns, RunService.Heartbeat:Connect(function()
        if not Voidspam.enabled then return end
        for _, name in ipairs(VOID_CONTROLLER_NAMES) do
            local ctrl = rawget(_G, name)
            if ctrl and type(ctrl) == "table" then deepHookTable(ctrl, name) end
        end
    end))
    table.insert(Voidspam.threads, task.spawn(function()
        while Voidspam.enabled do
            task.wait(1 / Voidspam.rate)
            for _, name in ipairs(VOID_CONTROLLER_NAMES) do
                local ctrl = rawget(_G, name)
                if ctrl and type(ctrl) == "table" then
                    deepHookTable(ctrl, name)
                end
            end
        end
    end))
    startWatchdog()
end

local function stopVoidspam()
    Voidspam.enabled = false
    for _, c in ipairs(Voidspam.conns) do pcall(function() c:Disconnect() end) end
    Voidspam.conns = {}
    for _, t in ipairs(Voidspam.threads) do pcall(task.cancel, t) end
    Voidspam.threads = {}
    stopWatchdog()
end

local FreshBypass = {
    enabled = false,
    kickImmune = false,
    fakeAlert = nil,
    origNamecall = nil,
    mt = nil,
    killed = {},
    killPatterns = {
        "anticheat", "anti_cheat", "ac_", "_ac", "detection",
        "ban", "kick", "security", "moderation", "telemetry"
    },
    panicKey = Enum.KeyCode.End,
    _descConn = nil,
    _panicConn = nil,
}

function FreshBypass.installNamecall()
    if not getrawmetatable then return false end
    FreshBypass.mt = getrawmetatable(game)
    if not FreshBypass.mt then return false end
    FreshBypass.origNamecall = FreshBypass.mt.__namecall
    if not FreshBypass.origNamecall then return false end
    setreadonly(FreshBypass.mt, false)
    FreshBypass.mt.__namecall = newcclosure(function(selfArg, ...)
        if not FreshBypass.enabled then
            return FreshBypass.origNamecall(selfArg, ...)
        end
        local m = getnamecallmethod()
        local plr = game:GetService("Players").LocalPlayer
        if selfArg == plr and (m == "Kick" or m == "kick") and FreshBypass.kickImmune then
            return
        end
        if m == "FireServer" and selfArg == FreshBypass.fakeAlert then
            return
        end
        if m == "WaitForChild" and select(1, ...) == "ClientAlert" then
            return FreshBypass.fakeAlert or FreshBypass.origNamecall(selfArg, ...)
        end
        return FreshBypass.origNamecall(selfArg, ...)
    end)
    setreadonly(FreshBypass.mt, true)
    return true
end

function FreshBypass.spawnFakeAlert()
    local plr = game:GetService("Players").LocalPlayer
    local existing = plr:FindFirstChild("ClientAlert")
    if existing then existing:Destroy() end
    local ev = Instance.new("RemoteEvent")
    ev.Name = "ClientAlert"
    ev.Parent = plr
    FreshBypass.fakeAlert = ev
    return ev
end

function FreshBypass.scanAndKill()
    local function check(obj)
        pcall(function()
            if obj:IsA("LocalScript") or obj:IsA("ModuleScript") then
                local n = obj.Name:lower()
                for _, p in ipairs(FreshBypass.killPatterns) do
                    if n:find(p) then
                        if not FreshBypass.killed[obj] then
                            obj.Disabled = true
                            FreshBypass.killed[obj] = true
                        end
                        break
                    end
                end
            end
        end)
    end
    for _, d in ipairs(game:GetDescendants()) do check(d) end
    FreshBypass._descConn = game.DescendantAdded:Connect(check)
    return true
end

function FreshBypass.installPanic()
    local uis = game:GetService("UserInputService")
    FreshBypass._panicConn = uis.InputBegan:Connect(function(input, gp)
        if gp then return end
        if input.KeyCode == FreshBypass.panicKey then
            FreshBypass.unload()
        end
    end)
    return true
end

function FreshBypass.enable()
    if FreshBypass.enabled then return end
    FreshBypass.enabled = true
    FreshBypass.kickImmune = true
    FreshBypass.spawnFakeAlert()
    FreshBypass.installNamecall()
    FreshBypass.scanAndKill()
    FreshBypass.installPanic()
    return true
end

function FreshBypass.unload()
    FreshBypass.enabled = false
    FreshBypass.kickImmune = false
    if FreshBypass._descConn then pcall(function() FreshBypass._descConn:Disconnect() end) end
    if FreshBypass._panicConn then pcall(function() FreshBypass._panicConn:Disconnect() end) end
    if FreshBypass.fakeAlert then pcall(function() FreshBypass.fakeAlert:Destroy() end) end
    if FreshBypass.mt and FreshBypass.origNamecall then
        pcall(function()
            setreadonly(FreshBypass.mt, false)
            FreshBypass.mt.__namecall = FreshBypass.origNamecall
            setreadonly(FreshBypass.mt, true)
        end)
    end
    FreshBypass.fakeAlert = nil
    return true
end

function FreshBypass.toggle(on)
    if on then FreshBypass.enable() else FreshBypass.unload() end
end

local genv = getgenv and getgenv() or _G
genv.drift = genv.drift or {}
local drift = genv.drift
drift.core = drift.core or {}
drift.core.bypass = FreshBypass
drift.core.bypassModule = Bypass

drift.core.constants = drift.core.constants or {
    kSilentItemDenylist = {Flamethrower = true, Grenade = true, Medkit = true, Molotov = true, SmokeGrenade = true, Flashbang = true, Warper = true, Warpstone = true, Grappler = true, Satchel = true},
    kSilentVerticalUp = Vector3.new(0, 0, 1),
    kSilentLookUp = Vector3.new(0, 0, 1),
    kFlickDefaultSpeed = 50,
    kFlickDefaultSmoothing = 40,
    kFlickDefaultDuration = 120,
    kFlickDefaultRandomness = 0,
    kFlickDefaultFov = 120,
    kFlickDefaultPart = "Head",
    kFlickDefaultCooldown = 80,
    kFlickDefaultDistanceCap = 300,
    kFlickDefaultEdgeMargin = 40,
    kFlickPitchLimit = math.rad(89),
    kAimRandomSpread = 0.05,
    kFlickPendingWindow = 0.18,
    kFlickFireSlack = 0.02,
    kFlickFireWait = 0.3,
    kFlickSmoothingStretch = 2.2,
    kFlickMotionRefAngle = 0.15,
    kFlickPostshotMinVel = 0.6,
    kFlickPostshotMinAcc = 0.8,
    kFlickPostshotMinJerk = 2.0,
    kFlickBind = "drift_flickbot_bind",
    kFlickShootBind = "drift_flickbot_shootbind",
    kDefaultFlickCurve = {0, 0.25, 0.55, 0.82, 1},
    kFlickRepeatModes = {click = true, always = true},
    kAimDefaultSmoothness = 50,
    kAimDefaultTrackAssist = 50,
    kAimDefaultMaxSpeed = 50,
    kDefaultPullCurve = {0, 0.25, 0.55, 0.82, 1},
    kAimDefaultRandomness = 0,
    kAimDefaultFovDeg = 20,
    kAimDefaultPart = "Head",
    kAimDefaultDeactivateOnMeleeUtility = false,
    kAimDefaultScopeCheck = false,
    kAimDefaultScopeWeapons = {["Sniper"] = true},
    kAimDefaultDistanceCap = 800,
    kAimDefaultEdgeMargin = 25,
    kAimDefaultPredictionMs = 0,
    kAimDefaultReactionTime = 0,
    kAimDefaultSwitchDelay = 0,
    kAimLosCacheTtl = 0.1,
    kAimFovDegMax = 89,
    kAimRetainScale = 1.3,
    kAimForgetTime = 0.3,
    kAimSwitchDeg = 6,
    kAimStickiness = 0.15,
    kAimPartHysteresisDeg = 2,
    kAimWanderShare = 0.35,
    kAimWanderSpeed = 1.7,
    kAimVelocityCap = 200,
    kAimVelocityFilter = 0.04,
    kAimAssistBind = "drift_aimassist_bind",
    kAimPitchLimit = math.rad(89),
    kAimFallbackScopeWeaponNames = {"Sniper", "Revolver", "Assault Rifle", "Burst Rifle", "Bow", "Crossbow", "Energy Rifle", "Paintball Gun", "Shotgun"},
    kFovCircleDisplayOrder = 1000000,
    kFovCircleDefaultThickness = 1.5,
    kFovCircleDefaultSpeed = 90,
    kAimDefaultFovColor = Color3.fromRGB(255, 255, 255),
    kManipulationRefresh = 0.15,
    kManipulationPrepareBudget = 8,
    kManipulationCacheAge = 0.18,
    kCombatFovCacheTtl = 0.033,
    kEspHealthSmoothDuration = 0.35,
    kEspAmmoCacheTtl = 0.2,
    kEspWeaponCacheTtl = 0.5,
    kEspRefreshRate = 30,
    kEspGuiName = "drift_esp",
    kEspGlowAssetId = "rbxassetid://110204605000367",
    kEspGlowPadding = 6,
    kEspGlowMaxOpacity = 0.95,
    kEspGradientAngle = 90,
    kEspGradientSpinRate = 0.004,
    kEspGradientFadeRate = 1.4,
    kEspGradientBreathRate = 0.9,
    kEspBreathGlowDepth = 0.45,
    kEspBreathFillDepth = 0.35,
    kEspBoxHalfHeight = 2.2,
    kEspBoxHalfHeightLarge = 2.8,
    kEspBoxHalfHeightLargeFallback = 6.5,
    kEspSkeletonThickness = 1,
    kEspSkeletonOpacity = 90,
    kEspSkeletonGlowStrength = 60,
    kEspSkeletonGlowSize = 2,
    kEspSkeletonColor = Color3.fromRGB(255, 255, 255),
    kEspRankCacheTtl = 3,
    kViewmodelMaterials = {"Forcefield", "Original", "Flat", "Foil", "Custom", "Reflective"},
    kViewmodelMaterialMap = {
        Forcefield = (Enum.Material and Enum.Material.ForceField) or nil,
        Original = nil,
        Flat = (Enum.Material and Enum.Material.Neon) or nil,
        Foil = (Enum.Material and Enum.Material.Foil) or nil,
        Custom = (Enum.Material and Enum.Material.SmoothPlastic) or nil,
        Reflective = (Enum.Material and Enum.Material.Glass) or nil,
    },
    kViewmodelScanThrottle = 0.15,
    kViewmodelHookRetryInterval = 1,
    kViewmodelWireMaterialDefault = (Enum.Material and Enum.Material.ForceField) or nil,
    kViewmodelWireWidthDefault = 0.0025,
    kRenderPreviewWindowSize = UDim2.fromOffset(275, 395),
    kRenderPreviewBoxSize = UDim2.fromOffset(114, 206),
    kRenderPreviewBoxPos = UDim2.new(0.5, 0, 0.5, 0),
    kRenderPreviewCameraFov = 30,
    kRenderPreviewCameraDist = 17.5,
    kRenderPreviewCameraCenter = Vector3.new(0, -0.6, 0),
    kRenderPreviewNeutralColor = Color3.fromRGB(48, 48, 56),
    kRenderPreviewHealthCycleSpeed = 1.4,
    kRenderPreviewHealthMin = 12,
    kRenderPreviewHealthMax = 150,
    kRenderPreviewDummySpecs = {
        {name = "Head", size = Vector3.new(1.2, 1.2, 1.2), pos = Vector3.new(0, 1.5, 0)},
        {name = "UpperTorso", size = Vector3.new(1.7, 1.15, 0.9), pos = Vector3.new(0, 0.35, 0)},
        {name = "LowerTorso", size = Vector3.new(1.5, 0.65, 0.85), pos = Vector3.new(0, -0.55, 0)},
        {name = "LeftUpperArm", size = Vector3.new(0.75, 1.05, 0.75), pos = Vector3.new(-1.3, 0.35, 0)},
        {name = "LeftLowerArm", size = Vector3.new(0.7, 1, 0.7), pos = Vector3.new(-1.3, -0.65, 0)},
        {name = "LeftHand", size = Vector3.new(0.65, 0.4, 0.65), pos = Vector3.new(-1.3, -1.35, 0)},
        {name = "RightUpperArm", size = Vector3.new(0.75, 1.05, 0.75), pos = Vector3.new(1.3, 0.35, 0)},
        {name = "RightLowerArm", size = Vector3.new(0.7, 1, 0.7), pos = Vector3.new(1.3, -0.65, 0)},
        {name = "RightHand", size = Vector3.new(0.65, 0.4, 0.65), pos = Vector3.new(1.3, -1.35, 0)},
        {name = "LeftUpperLeg", size = Vector3.new(0.75, 1.15, 0.75), pos = Vector3.new(-0.45, -1.45, 0)},
        {name = "LeftLowerLeg", size = Vector3.new(0.7, 1.1, 0.7), pos = Vector3.new(-0.45, -2.55, 0)},
        {name = "LeftFoot", size = Vector3.new(0.7, 0.4, 0.9), pos = Vector3.new(-0.45, -3.25, 0.1)},
        {name = "RightUpperLeg", size = Vector3.new(0.75, 1.15, 0.75), pos = Vector3.new(0.45, -1.45, 0)},
        {name = "RightLowerLeg", size = Vector3.new(0.7, 1.1, 0.7), pos = Vector3.new(0.45, -2.55, 0)},
        {name = "RightFoot", size = Vector3.new(0.7, 0.4, 0.9), pos = Vector3.new(0.45, -3.25, 0.1)},
    },
    kOcclusionChamsVisibleColor = Color3.fromRGB(120, 255, 140),
    kOcclusionChamsOccludedColor = Color3.fromRGB(255, 80, 80),
    kOcclusionChamsGlowColor = Color3.fromRGB(255, 80, 80),
    kOcclusionChamsGlowIntensity = 5,
    kOcclusionChamsTransparency = 0.35,
    kOcclusionChamsTickRate = 30,
    kOcclusionChamsRescanInterval = 2.5,
    kOcclusionChamsFilterTtl = 0.75,
    kShootingRangeDummiesTtl = 0.5,
    kOcclusionChamsRaycastBudget = 96,
    kOcclusionChamsTargetFrame = 1 / 60,
    kOcclusionChamsMinRaycastRatio = 0.25,
    kRankShortNames = {["Archnemesis"] = "arch nem", ["Nemesis"] = "nemesis", ["Onyx 3"] = "onyx 3", ["Onyx 2"] = "onyx 2", ["Onyx 1"] = "onyx 1", ["Diamond 3"] = "dia 3", ["Diamond 2"] = "dia 2", ["Diamond 1"] = "dia 1", ["Platinum 3"] = "plat 3", ["Platinum 2"] = "plat 2", ["Platinum 1"] = "plat 1", ["Gold 3"] = "gold 3", ["Gold 2"] = "gold 2", ["Gold 1"] = "gold 1", ["Silver 3"] = "silver 3", ["Silver 2"] = "silver 2", ["Silver 1"] = "silver 1", ["Bronze 3"] = "bronze 3", ["Bronze 2"] = "bronze 2", ["Bronze 1"] = "bronze 1", ["Unranked"] = "unranked"},
    kRankOrderDesc = {
        {name = "Archnemesis", elo = 3600}, {name = "Nemesis", elo = 3600},
        {name = "Onyx 3", elo = 3400}, {name = "Onyx 2", elo = 3200}, {name = "Onyx 1", elo = 3000},
        {name = "Diamond 3", elo = 2800}, {name = "Diamond 2", elo = 2600}, {name = "Diamond 1", elo = 2400},
        {name = "Platinum 3", elo = 2200}, {name = "Platinum 2", elo = 2000}, {name = "Platinum 1", elo = 1800},
        {name = "Gold 3", elo = 1600}, {name = "Gold 2", elo = 1400}, {name = "Gold 1", elo = 1200},
        {name = "Silver 3", elo = 1000}, {name = "Silver 2", elo = 800}, {name = "Silver 1", elo = 600},
        {name = "Bronze 3", elo = 400}, {name = "Bronze 2", elo = 200}, {name = "Bronze 1", elo = 0},
    },
    kDefaultSkyboxPreset = "Aesthetic",
    kDefaultSkyboxCustomId = "",
}

drift.core.gamemodules = drift.core.gamemodules or {
    getservice = function(self, name) return game:GetService(name) end,
    getcamera = function(self) return Workspace.CurrentCamera end,
    getplayer = function(self) return lp end,
}
drift.core.helpers = drift.core.helpers or {}
drift.core.helpers.capability = drift.core.helpers.capability or { raise = function() end, run = function(self, fn) local ok, res = pcall(fn) return ok, res end }
drift.core.helpers.entity = drift.core.helpers.entity or {
    isenemy = function(self, a, b) return a ~= b and a ~= nil end,
    isalive = function(self, p) if not p or not p.Character then return false end local hum = p.Character:FindFirstChildOfClass("Humanoid") return hum and hum.Health > 0 end,
    haslineofsight = function() return true end,
    getfightercontroller = function() return nil end,
}
drift.core.helpers.weapon = drift.core.helpers.weapon or {
    getfightercontroller = function() return nil end,
    iskatanadeflects = function() return false end,
    iskatanadeflecting = function() return false end,
}
drift.core.helpers.targetting = drift.core.helpers.targetting or {
    new = function()
        return {
            closesttocenter = function(self, cam, fov, targetpart, headhitchance, tbl)
                local best, bestDist = nil, fov
                local anchor = UserInputService:GetMouseLocation()
                if UserInputService.TouchEnabled and not UserInputService.MouseEnabled then
                    local vp = cam.ViewportSize
                    anchor = Vector2.new(vp.X / 2, vp.Y / 2)
                end
                for _, p in ipairs(Players:GetPlayers()) do
                    if p ~= lp and p.Character then
                        local part = p.Character:FindFirstChild(targetpart)
                        if part and part:IsA("BasePart") then
                            local pos, onScreen = cam:WorldToViewportPoint(part.Position)
                            if onScreen then
                                local dist = (Vector2.new(pos.X, pos.Y) - anchor).Magnitude
                                if dist < bestDist then
                                    bestDist = dist
                                    best = part
                                end
                            end
                        end
                    end
                end
                return best, best and best.Parent or nil
            end,
            hitpartfromname = function(self, char, name, _, _)
                if not char then return nil end
                return char:FindFirstChild(name) or char:FindFirstChild("Head") or char:FindFirstChild("HumanoidRootPart")
            end,
            iswithindistance = function() return true end,
        }
    end,
}
drift.core.helpers.muzzleposition = drift.core.helpers.muzzleposition or { new = function() return {} end }
drift.core.helpers.fovcircle = drift.core.helpers.fovcircle or {
    new = function()
        return { update = function() end, hide = function() end, destroy = function() end, resolveposition = function() return nil end }
    end,
}
drift.core.helpers.manipulation = drift.core.helpers.manipulation or {
    new = function()
        return { reset = function() end, solve = function() return nil, false end, reason = "", rays = 0, chance = 0 }
    end,
}
drift.core.helpers.methodcontextforwarder = drift.core.helpers.methodcontextforwarder or function(fn) return fn end
drift.core.helpers.projectileprediction = drift.core.helpers.projectileprediction or {
    solvetrajectory = function(self, cam, speed, _, pos, vel) return pos + vel * 0.1 end,
}
drift.core.helpers.aimcontroller = drift.core.helpers.aimcontroller or {
    new = function()
        return {
            reset = function() end, rebase = function() end, stoppitch = function() end,
            step = function(self, tx, ty, cx, cy, dt, motion)
                local alpha = math.clamp((motion and motion.smoothness or 50) / 100, 0.05, 1)
                return (tx - cx) * alpha, (ty - cy) * alpha
            end,
        }
    end,
}
drift.core.helpers.camerarotation = drift.core.helpers.camerarotation or {
    getcontroller = function() return nil end,
    lookrotation = function(pos, target)
        local delta = target - pos
        if delta.Magnitude < 0.001 then return nil end
        return Vector2.new(math.asin(math.clamp(delta.Unit.Y, -1, 1)), math.atan2(-delta.Unit.X, -delta.Unit.Z))
    end,
    readrotation = function(controller, cam)
        if not controller then return nil end
        local rot = controller.Rotation
        if typeof(rot) == "Vector2" then return rot end
        if cam then
            local lv = cam.CFrame.LookVector
            return Vector2.new(math.asin(math.clamp(lv.Y, -1, 1)), math.atan2(-lv.X, -lv.Z))
        end
        return nil
    end,
    writerotation = function(controller, rot)
        if not controller then return false end
        if type(controller.SetRotation) == "function" then pcall(controller.SetRotation, controller, rot) return true end
        return false
    end,
}
drift.core.helpers.flickmotion = drift.core.helpers.flickmotion or {
    new = function()
        return { reset = function() end, offset = function() end, retarget = function() end, start = function() return true, 0 end, duration = function() return 0.05 end, evaluate = function() return { pitch = 0, yaw = 0, done = true } end }
    end,
}
drift.core.helpers.match = drift.core.helpers.match or { inmatch = function() return true end, isplayerinmatch = function() return true end }
drift.core.helpers.shootingrange = drift.core.helpers.shootingrange or { isinrange = function() return false end, getdummies = function() return {} end, isdummy = function() return false end }
drift.core.helpers.npc = drift.core.helpers.npc or { isnpc = function() return false end, getnpcs = function() return {} end }
drift.core.helpers.gradient = drift.core.helpers.gradient or {
    cycleseq = function(name, c1, c2, c3)
        if c3 then
            return ColorSequence.new({
                ColorSequenceKeypoint.new(0, c1),
                ColorSequenceKeypoint.new(0.5, c2),
                ColorSequenceKeypoint.new(1, c3),
            })
        end
        return ColorSequence.new({
            ColorSequenceKeypoint.new(0, c1),
            ColorSequenceKeypoint.new(1, c2),
        })
    end,
    rainbow = function()
        return ColorSequence.new({
            ColorSequenceKeypoint.new(0, Color3.fromHSV(0, 1, 1)),
            ColorSequenceKeypoint.new(0.5, Color3.fromHSV(0.5, 1, 1)),
            ColorSequenceKeypoint.new(1, Color3.fromHSV(1, 1, 1)),
        })
    end,
    keypointsof = function(seq) if not seq then return nil end return seq.Keypoints end,
}
drift.core.helpers.weaponconfig = drift.core.helpers.weaponconfig or {
    toset = function(list) local out = {} for _, v in ipairs(list) do out[v] = true end return out end,
    tokey = function(k) return k end,
}
drift.core.helpers.loading = drift.core.helpers.loading or { new = function() return { waituntilready = function() end } end }
drift.core.ui = drift.core.ui or {}
drift.core.ui.fontloader = drift.core.ui.fontloader or { getregular = function() return Enum.Font.SourceSans end }
drift.core.ui.ui = drift.core.ui.ui or { gui = nil, mainwindowframe = nil, themes = { preset = {} } }
drift.render = drift.render or {}
drift.combat = drift.combat or {}
drift.require = drift.require or function(x) return x end

local function timed(tag, fn) return fn end
drift.timed = drift.timed or timed
genv.lilac = genv.lilac or {
    require = function(x) return x end,
    timed = timed,
    core = drift.core,
    render = drift.render,
    combat = drift.combat,
}
genv.lilac.timed = timed
genv.lilac.require = drift.require

drift.render.esp = drift.render.esp or (function()
    local i = {}; i.__index = i
    function i.new()
        return setmetatable({
            enabled = false, targets = {}, connections = {}, objects = {},
            boxes = false, names = false, distance = false, healthbar = false, skeleton = false,
            colorbox = Color3.fromRGB(216,126,157), colorbox2 = Color3.fromRGB(183,189,248), colorbox3 = Color3.fromRGB(202,211,245),
            colorglow = Color3.fromRGB(216,126,157), colorglow2 = Color3.fromRGB(183,189,248),
            colorfill = Color3.fromRGB(216,126,157), colorfill2 = Color3.fromRGB(183,189,248),
            colortext = Color3.fromRGB(255,255,255), colorflags = Color3.fromRGB(255,255,255),
            colorhealth1 = Color3.fromRGB(131,245,78), colorhealth2 = Color3.fromRGB(255,255,0), colorhealth3 = Color3.fromRGB(252,71,77),
            colorhealthhigh = Color3.fromRGB(131,245,78), colorhealthmid = Color3.fromRGB(255,255,0), colorhealthlow = Color3.fromRGB(252,71,77),
            colorammo1 = Color3.fromRGB(52,152,219), colorammo2 = Color3.fromRGB(0,206,201), colorammo3 = Color3.fromRGB(252,71,77),
            colorammo = Color3.fromRGB(52,152,219), fontsize = 12, fonttype = "lowercase",
            boxsizing = "Small", boxtype = "2D", boxthickness = 1, dynamicbox = false, boxrotation = 90,
            glowenabled = false, glowstrength = 75, fillenabled = false, filltransparency = 0.75,
            animatedgradients = false, animationmode = "Spin", animationspeed = 30, gradientangle = 90,
            threestop = false, healthbarmode = "Reactive", healthnumbers = true, healthfollowbar = true,
            healthsmooth = true, ammobar = false, ammonumbers = true, namepreference = "Display Name",
            distanceending = "m", weapons = false, showrank = false, showlevel = false, showwinstreak = false,
            skeletonthickness = 1, skeletonopacity = 90, skeletonglow = false, skeletonglowstrength = 60,
            skeletonglowsize = 2, colorskeleton = Color3.fromRGB(255,255,255), colorskeleton2 = Color3.fromRGB(255,255,255),
            colorskeleton3 = Color3.fromRGB(255,255,255), colorskeletonglow = Color3.fromRGB(255,255,255),
            colorskeletonglow2 = Color3.fromRGB(255,255,255), maxdistance = 5000, refreshrate = 30, scale = false
        }, i)
    end
    return i
end)()
drift.render.nametags = drift.render.nametags or { new = function() return { enabled = false, showhealth = true, showdistance = true, showweapon = false } end }
drift.render.viewmodel = drift.render.viewmodel or { new = function() return { offsetenabled = false, weaponchamsenabled = false, armschamsenabled = false, weaponwireframeenabled = false, armswireframeenabled = false, nomuzzleflash = false, nocamerashake = false, conns = {}, stopped = false, initialized = false } end }
drift.render.preview = drift.render.preview or { new = function() return { visible = false, isopen = false, userenabled = true, connections = {}, _built = false, animtoken = 0, yaw = 0, pitch = 0, zoom = 1, autorotate = true, setuserenabled = function() end, evaluatevisibility = function() end, updatetheme = function() end, update = function() end, destroy = function() end, show = function() end, hide = function() end } end }
drift.render.occlusionchams = drift.render.occlusionchams or (function()
    local i = {}; i.__index = i
    function i.new()
        return setmetatable({ enabled = false, glowenabled = false, visiblecolor = Color3.fromRGB(120,255,140), occludedcolor = Color3.fromRGB(255,80,80), glowcolor = Color3.fromRGB(255,80,80), glowintensity = 5, transparency = 0.35, refreshrate = 30, targets = {}, connections = {}, holder = nil, initialized = false, _runtime_initialized = false, _active = false }, i)
    end
    function i:enable() self.enabled = true end
    function i:disable() self.enabled = false end
    function i:setvisiblecolor(c) if typeof(c) == "Color3" then self.visiblecolor = c end end
    function i:setoccludedcolor(c) if typeof(c) == "Color3" then self.occludedcolor = c end end
    function i:setglowcolor(c) if typeof(c) == "Color3" then self.glowcolor = c end end
    function i:setglowenabled(v) self.glowenabled = (v == true) end
    function i:settransparency(v) self.transparency = math.clamp(tonumber(v) or 0.35, 0, 0.95) end
    function i:unload() self:disable() end
    return i
end)()
drift.render.skeleton = drift.render.skeleton or { new = function() return { update = function() end, hide = function() end } end }

local function buildBuiltinUI()
    local playerGui = lp:FindFirstChildOfClass("PlayerGui") or lp:WaitForChild("PlayerGui", 5)
    if not playerGui then return nil end

    local old = playerGui:FindFirstChild("drift_ui")
    if old then old:Destroy() end

    local gui = Instance.new("ScreenGui")
    gui.Name = "drift_ui"
    gui.ResetOnSpawn = false
    gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
    gui.Parent = playerGui

    local main = Instance.new("Frame")
    main.Name = "Main"
    main.Size = UDim2.new(0, 620, 0, 400)
    main.Position = UDim2.new(0.5, -310, 0.5, -200)
    main.BackgroundColor3 = Color3.fromRGB(22, 22, 28)
    main.BorderSizePixel = 0
    main.Active = true
    main.Draggable = true
    main.Parent = gui

    local title = Instance.new("TextLabel")
    title.Size = UDim2.new(1, -50, 0, 36)
    title.Position = UDim2.new(0, 12, 0, 0)
    title.BackgroundTransparency = 1
    title.Text = "drift.lol"
    title.TextColor3 = Color3.fromRGB(255, 255, 255)
    title.TextXAlignment = Enum.TextXAlignment.Left
    title.Font = Enum.Font.GothamBold
    title.TextSize = 18
    title.Parent = main

    local close = Instance.new("TextButton")
    close.Size = UDim2.new(0, 32, 0, 32)
    close.Position = UDim2.new(1, -36, 0, 2)
    close.BackgroundColor3 = Color3.fromRGB(200, 60, 60)
    close.BorderSizePixel = 0
    close.Text = "X"
    close.TextColor3 = Color3.fromRGB(255, 255, 255)
    close.Font = Enum.Font.GothamBold
    close.TextSize = 14
    close.Parent = main
    close.MouseButton1Click:Connect(function() gui.Enabled = false end)

    local tabBar = Instance.new("Frame")
    tabBar.Size = UDim2.new(0, 130, 1, -36)
    tabBar.Position = UDim2.new(0, 0, 0, 36)
    tabBar.BackgroundColor3 = Color3.fromRGB(30, 30, 38)
    tabBar.BorderSizePixel = 0
    tabBar.Parent = main

    local content = Instance.new("Frame")
    content.Size = UDim2.new(1, -130, 1, -36)
    content.Position = UDim2.new(0, 130, 0, 36)
    content.BackgroundColor3 = Color3.fromRGB(22, 22, 28)
    content.BorderSizePixel = 0
    content.Parent = main

    local contentLayout = Instance.new("UIListLayout")
    contentLayout.Padding = UDim.new(0, 6)
    contentLayout.SortOrder = Enum.SortOrder.LayoutOrder
    contentLayout.Parent = content

    local contentPad = Instance.new("UIPadding")
    contentPad.PaddingLeft = UDim.new(0, 10)
    contentPad.PaddingTop = UDim.new(0, 8)
    contentPad.PaddingRight = UDim.new(0, 10)
    contentPad.Parent = content

    local pages = {}
    local activeTab = nil

    local function switchTab(name)
        for _, child in ipairs(content:GetChildren()) do
            if child:IsA("GuiObject") and child:GetAttribute("page") then
                child.Visible = (child:GetAttribute("page") == name)
            end
        end
        activeTab = name
    end

    local function addTab(name)
        if pages[name] then return pages[name] end
        local btn = Instance.new("TextButton")
        btn.Size = UDim2.new(1, -12, 0, 34)
        btn.Position = UDim2.new(0, 6, 0, 6 + (#pages) * 38)
        btn.BackgroundColor3 = Color3.fromRGB(38, 38, 48)
        btn.BorderSizePixel = 0
        btn.Text = name
        btn.TextColor3 = Color3.fromRGB(230, 230, 240)
        btn.Font = Enum.Font.Gotham
        btn.TextSize = 13
        btn.Parent = tabBar

        local page = Instance.new("Frame")
        page.Name = "Page_" .. name
        page.Size = UDim2.new(1, 0, 0, 1)
        page.BackgroundTransparency = 1
        page.Visible = false
        page:SetAttribute("page", name)
        page.Parent = content

        btn.MouseButton1Click:Connect(function()
            switchTab(name)
        end)

        pages[name] = { page = page, btn = btn, row = 0 }
        return pages[name]
    end

    local function addRow(tabName, text, kind, default, callback)
        local t = pages[tabName]
        if not t then return nil end
        local row = Instance.new("Frame")
        row.Size = UDim2.new(1, 0, 0, 34)
        row.BackgroundColor3 = Color3.fromRGB(30, 30, 38)
        row.BorderSizePixel = 0
        row.LayoutOrder = t.row
        row.Parent = t.page
        t.row = t.row + 1

        local label = Instance.new("TextLabel")
        label.Size = UDim2.new(1, -90, 1, 0)
        label.Position = UDim2.new(0, 8, 0, 0)
        label.BackgroundTransparency = 1
        label.Text = text
        label.TextColor3 = Color3.fromRGB(230, 230, 240)
        label.Font = Enum.Font.Gotham
        label.TextSize = 13
        label.TextXAlignment = Enum.TextXAlignment.Left
        label.Parent = row

        if kind == "toggle" then
            local state = default and true or false
            local btn = Instance.new("TextButton")
            btn.Size = UDim2.new(0, 70, 0, 24)
            btn.Position = UDim2.new(1, -78, 0, 5)
            btn.BackgroundColor3 = state and Color3.fromRGB(80, 180, 120) or Color3.fromRGB(60, 60, 70)
            btn.BorderSizePixel = 0
            btn.Text = state and "ON" or "OFF"
            btn.TextColor3 = Color3.fromRGB(255, 255, 255)
            btn.Font = Enum.Font.GothamBold
            btn.TextSize = 12
            btn.Parent = row

            btn.MouseButton1Click:Connect(function()
                state = not state
                btn.Text = state and "ON" or "OFF"
                btn.BackgroundColor3 = state and Color3.fromRGB(80, 180, 120) or Color3.fromRGB(60, 60, 70)
                if callback then pcall(callback, state) end
            end)

            if callback then pcall(callback, state) end
            return { type = "toggle", set = function(v) state = v and true or false; btn.Text = state and "ON" or "OFF"; btn.BackgroundColor3 = state and Color3.fromRGB(80, 180, 120) or Color3.fromRGB(60, 60, 70) end }

        elseif kind == "button" then
            local btn = Instance.new("TextButton")
            btn.Size = UDim2.new(0, 80, 0, 26)
            btn.Position = UDim2.new(1, -88, 0, 4)
            btn.BackgroundColor3 = Color3.fromRGB(50, 100, 160)
            btn.BorderSizePixel = 0
            btn.Text = "Run"
            btn.TextColor3 = Color3.fromRGB(255, 255, 255)
            btn.Font = Enum.Font.GothamBold
            btn.TextSize = 12
            btn.Parent = row

            btn.MouseButton1Click:Connect(function()
                if callback then pcall(callback) end
            end)
            return { type = "button" }

        elseif kind == "slider" then
            local minV = 0
            local maxV = 100
            local value = default or 50
            local valLabel = Instance.new("TextLabel")
            valLabel.Size = UDim2.new(0, 50, 0, 24)
            valLabel.Position = UDim2.new(1, -58, 0, 5)
            valLabel.BackgroundTransparency = 1
            valLabel.Text = tostring(value)
            valLabel.TextColor3 = Color3.fromRGB(200, 200, 220)
            valLabel.Font = Enum.Font.Gotham
            valLabel.TextSize = 12
            valLabel.Parent = row

            local bar = Instance.new("Frame")
            bar.Size = UDim2.new(0, 120, 0, 8)
            bar.Position = UDim2.new(1, -140, 0, 13)
            bar.BackgroundColor3 = Color3.fromRGB(50, 50, 60)
            bar.BorderSizePixel = 0
            bar.Parent = row

            local fill = Instance.new("Frame")
            fill.Size = UDim2.new(value / maxV, 0, 1, 0)
            fill.BackgroundColor3 = Color3.fromRGB(120, 180, 255)
            fill.BorderSizePixel = 0
            fill.Parent = bar

            local input = Instance.new("TextBox")
            input.Size = UDim2.new(0, 50, 0, 20)
            input.Position = UDim2.new(1, -58, 0, 5)
            input.BackgroundColor3 = Color3.fromRGB(40, 40, 50)
            input.Text = tostring(value)
            input.TextColor3 = Color3.fromRGB(255, 255, 255)
            input.Font = Enum.Font.Gotham
            input.TextSize = 12
            input.Parent = row

            local function setVal(v)
                v = tonumber(v) or value
                if v < minV then v = minV end
                if v > maxV then v = maxV end
                value = v
                fill.Size = UDim2.new(value / maxV, 0, 1, 0)
                input.Text = tostring(math.floor(value * 100) / 100)
                if callback then pcall(callback, value) end
            end

            input.FocusLost:Connect(function()
                setVal(input.Text)
            end)

            if callback then pcall(callback, value) end
            return { type = "slider", set = setVal }
        end

        return nil
    end

    addTab("Aimbot")
    addTab("Visuals")
    addTab("Misc")
    addTab("Configs")

    addRow("Aimbot", "Enabled", "toggle", false, function(v) end)
    addRow("Aimbot", "Silent aim", "toggle", false, function(v) end)
    addRow("Aimbot", "Visible only", "toggle", true, function(v) end)
    addRow("Aimbot", "Ignore teammates", "toggle", true, function(v) end)
    addRow("Aimbot", "Ignore knocked", "toggle", false, function(v) end)
    addRow("Aimbot", "FOV Radius", "slider", 90, function(v) end)
    addRow("Aimbot", "Smoothness", "slider", 35, function(v) end)
    addRow("Aimbot", "Hit Chance", "slider", 40, function(v) end)
    addRow("Aimbot", "Max Distance", "slider", 250, function(v) end)
    addRow("Aimbot", "Predict movement", "toggle", true, function(v) end)

    addRow("Visuals", "ESP Enabled", "toggle", false, function(v) end)
    addRow("Visuals", "Boxes", "toggle", true, function(v) end)
    addRow("Visuals", "Names", "toggle", true, function(v) end)
    addRow("Visuals", "Distance", "toggle", true, function(v) end)
    addRow("Visuals", "Health Bar", "toggle", true, function(v) end)
    addRow("Visuals", "Skeleton", "toggle", false, function(v) end)
    addRow("Visuals", "Occlusion chams", "toggle", false, function(v) end)
    addRow("Visuals", "Glow", "toggle", false, function(v) end)

    addRow("Misc", "Voidspam active", "toggle", false, function(v)
        if v then startVoidspam() else stopVoidspam() end
    end)
    addRow("Misc", "Voidspam Rate", "slider", 120, function(v) Voidspam.rate = v end)
    addRow("Misc", "Noise Pressure", "slider", 70, function(v) Voidspam.pressure = v / 100 end)
    addRow("Misc", "Bypass active", "toggle", false, function(v) FreshBypass.toggle(v) end)
    addRow("Misc", "Kick immunity", "toggle", true, function(v)
        FreshBypass.kickImmune = v
        if v then installKickHook() end
    end)
    addRow("Misc", "Metatable shield", "toggle", false, function(v)
        Bypass.mtShield = v
        if v then installMetatableHook() end
    end)
    addRow("Misc", "Telemetry null", "toggle", false, function(v)
        Bypass.telemetryNull = v
        if v then installTelemetryHook() end
    end)
    addRow("Misc", "Controller lockdown", "toggle", false, function(v)
        Bypass.controllerLock = v
        if v then startControllerScanner() else stopControllerScanner() end
    end)

    addRow("Configs", "Save Config", "button", nil, function() end)
    addRow("Configs", "Load Config", "button", nil, function() end)

    local toggleKey = Enum.KeyCode.RightControl
    UserInputService.InputBegan:Connect(function(input, gp)
        if gp then return end
        if input.KeyCode == toggleKey then
            gui.Enabled = not gui.Enabled
        end
    end)

    switchTab("Aimbot")
    return gui
end

local uiOk, uiResult = pcall(buildBuiltinUI)
if not uiOk then
    warn("[drift.lol] UI build failed: " .. tostring(uiResult))
end

installEarlyInjection()
installKickHook()
installMetatableHook()
installTelemetryHook()

print("[drift.lol] loaded")