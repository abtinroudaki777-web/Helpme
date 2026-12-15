-- =====================================================================
-- CLEANUP
-- =====================================================================
if _G.NullGui_Cleanup and type(_G.NullGui_Cleanup) == "function" then
    pcall(_G.NullGui_Cleanup)
end
local scriptConnections = {}
local scriptRunning = true
_G.NullGui_Cleanup = function()
    scriptRunning = false
    for _, conn in pairs(scriptConnections) do
        if conn and conn.Connected then conn:Disconnect() end
    end
    table.clear(scriptConnections)
end

-- =====================================================================
-- SERVICES
-- =====================================================================
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local LogService = game:GetService("LogService")
local MarketplaceService = game:GetService("MarketplaceService")

local PlaceId, JobId = game.PlaceId, game.JobId
local plr = Players.LocalPlayer
local gameName = "Roblox Experience"

-- =====================================================================
-- IMMUNITY HOOK
-- =====================================================================
local guardianImmunity = false
local voidboundGuardianImmunity = false
local visibleEnemyProbe = false
local kolonaTimelineStart = nil
local function logKolonaTimeline(kind, details)
    if not visibleEnemyProbe then return end
    local elapsed = kolonaTimelineStart and (os.clock() - kolonaTimelineStart) or 0
    print(string.format("[Kolona Timeline +%.3fs] %s | %s", elapsed, kind, tostring(details or "")))
end
task.spawn(function()
    if not game:IsLoaded() then game.Loaded:Wait() end
    local eventsFolder = ReplicatedStorage:WaitForChild("Events", 5)
    local diedEvent = eventsFolder and eventsFolder:WaitForChild("Died", 5)
    if diedEvent and type(getrawmetatable) == "function" and type(setreadonly) == "function" and type(getnamecallmethod) == "function" then
        pcall(function()
            local wrapFn = (typeof(newcclosure) == "function" and newcclosure) or function(f) return f end
            local mt = getrawmetatable(game)
            if not mt or type(mt.__namecall) ~= "function" then return end
            local oldNamecall = mt.__namecall
            setreadonly(mt, false)
            local ok = pcall(function()
                mt.__namecall = wrapFn(function(self, ...)
                    local method = getnamecallmethod()
                    local eventName = ""
                    pcall(function() eventName = self:GetFullName() end)
                    local watched = eventName:match("Events%.(DiedServer?)$")
                        or eventName:match("Events%.FragileDamage$")
                        or eventName:match("Events%.ApplyStatus$")
                        or eventName:match("Events%.DeathEffect$")
                    if visibleEnemyProbe and watched and (method == "FireServer" or method == "InvokeServer") then
                        local args = table.pack(...)
                        local parts = {}
                        for i = 1, math.min(args.n, 5) do
                            local value = args[i]
                            local rendered = typeof(value) == "Instance" and value:GetFullName() or tostring(value)
                            parts[#parts + 1] = tostring(i) .. "=" .. rendered
                        end
                        print("[Visible Enemy Probe] OUTBOUND " .. eventName .. " | " .. method .. " | " .. table.concat(parts, " ; "))
                    end
                    if self == diedEvent and method == "FireServer" then
                        local cause = select(1, ...)
                        if visibleEnemyProbe then print("[Visible Enemy Probe] Events.Died FireServer | cause =", tostring(cause)) end
                        if guardianImmunity and cause == "Guardian" then return end
                        if voidboundGuardianImmunity and cause == "ShadowGuardian" then return end
                    end
                    return oldNamecall(self, ...)
                end)
            end)
            pcall(setreadonly, mt, true)
            if not ok then error("Guardian hook setup failed") end
        end)
    end
end)

-- =====================================================================
-- GAME REFERENCES
-- =====================================================================
local events = ReplicatedStorage:FindFirstChild("Events") or ReplicatedStorage:WaitForChild("Events", 2)
local Camera = workspace.CurrentCamera
local enemies = workspace:FindFirstChild("Enemies")
local enemiesFolder = ReplicatedStorage:FindFirstChild("EnemyFolder")
local dynamicItems = workspace:FindFirstChild("Item_Pools")
local bullets = dynamicItems and dynamicItems:FindFirstChild("Bullet")

-- =====================================================================
-- ENEMY / DEBUG STATE
-- =====================================================================
local disableAllEnemies = false
local deleteAllEnemies = false
local disableClientEnemies = false
local pb = false
local connections = {}
local loggedAttributes = {}
local currentObservedLevel = nil
local auto_disable = {Bell=false,Mart=false,Skinwalker=false,Springer=false,Baby=false,Flesh=false,nilEnemy=false,nilMirage=false,Telefragger=false,ShadowBaby=false,Cadence=false}
local auto_break = {Bell=false,Mart=false,Skinwalker=false,Springer=false,ICBM=false,Baby=false,Flesh=false,nilEnemy=false,nilMirage=false,Telefragger=false,ShadowBaby=false,Celestial=false,Cadence=false}
local auto_destroy = {Bell=false,Mart=false,Skinwalker=false,Springer=false,ICBM=false,Baby=false,Flesh=false,Operator=false,Kolona=false,nilEnemy=false,nilMirage=false,Telefragger=false,Sigil=false,ShadowBaby=false,Voidbreaker=false,Cadence=false,Scrapmaw=false,RealityBreak=false,Celestial=false,VoidboundICBM=false}

local protectionFolder = workspace:FindFirstChild("NullGui_ProtectionSpheres")
if not protectionFolder then
    protectionFolder = Instance.new("Folder")
    protectionFolder.Name = "NullGui_ProtectionSpheres"
    protectionFolder.Parent = workspace
end
local activeBulletProtections = {}

-- Diagnostic-only probe: records local health loss while target enemies remain untouched.
-- It deliberately does not claim to block damage; the game's authoritative damage path
-- must be identified from these observations before a reliable protection can be written.
local function attachVisibleEnemyProbe(character)
    if not visibleEnemyProbe or not character then return end
    local humanoid = character:FindFirstChildOfClass("Humanoid") or character:WaitForChild("Humanoid", 5)
    if not humanoid or not visibleEnemyProbe then return end
    local previousHealth = humanoid.Health
    local conn = humanoid.HealthChanged:Connect(function(newHealth)
        if not visibleEnemyProbe then previousHealth = newHealth; return end
        if newHealth < previousHealth then
            local loss = previousHealth - newHealth
            local nearby = {}
            local targetNames = {"Voidbreaker", "Kolona", "Scrapmaw", "VoidboundICBM", "Operator", "Sigil"}
            local containers = {workspace:FindFirstChild("Enemies"), workspace.CurrentCamera}
            for _, container in ipairs(containers) do
                if container then
                    for _, obj in ipairs(container:GetChildren()) do
                        for _, targetName in ipairs(targetNames) do
                            if obj.Name:lower() == targetName:lower() then
                                table.insert(nearby, obj.Name)
                                break
                            end
                        end
                    end
                end
            end
            local detail = string.format("Local health loss %.2f (%.2f -> %.2f); target enemies present: %s",
                loss, previousHealth, newHealth, #nearby > 0 and table.concat(nearby, ", ") or "none detected")
            print("[Visible Enemy Probe] " .. detail)
            logKolonaTimeline("HEALTH LOSS", detail)
        end
        previousHealth = newHealth
    end)
    table.insert(scriptConnections, conn)
end

if plr.Character then task.spawn(attachVisibleEnemyProbe, plr.Character) end
local characterAddedConn = plr.CharacterAdded:Connect(function(character)
    task.wait(0.5)
    attachVisibleEnemyProbe(character)
end)
table.insert(scriptConnections, characterAddedConn)


-- Read-only scanner for target enemy instances and candidate damage events.
local function dumpKolonaAndEvents()
    local function dumpTree(root, label, maxItems)
        if not root then print("[NullGui Scanner] " .. label .. ": NOT FOUND"); return end
        print("[NullGui Scanner] ===== " .. label .. " | " .. root:GetFullName() .. " =====")
        local count = 0
        for _, obj in ipairs(root:GetDescendants()) do
            count += 1
            if count > maxItems then print("[NullGui Scanner] ... truncated after " .. tostring(maxItems)); break end
            local extra = ""
            if obj:IsA("RemoteEvent") or obj:IsA("RemoteFunction") or obj:IsA("BindableEvent") or obj:IsA("BindableFunction") then extra = " [REMOTE/BINDABLE]"
            elseif obj:IsA("Script") or obj:IsA("LocalScript") or obj:IsA("ModuleScript") then extra = " [SCRIPT]" end
            print(string.format("[NullGui Scanner] %s | %s%s", obj:GetFullName(), obj.ClassName, extra))
        end
        print("[NullGui Scanner] ===== END " .. label .. " =====")
    end

    local found = {}
    local roots = {workspace, workspace.CurrentCamera, ReplicatedStorage:FindFirstChild("EnemyFolder")}
    for _, root in ipairs(roots) do
        if root then
            for _, obj in ipairs(root:GetDescendants()) do
                if obj.Name:lower():find("kolona", 1, true) then
                    found[obj] = true
                end
            end
        end
    end
    local count = 0
    for obj in pairs(found) do
        count += 1
        dumpTree(obj, "KOLONA MATCH " .. count, 180)
    end
    if count == 0 then print("[NullGui Scanner] No instance name containing 'kolona' found in Workspace, CurrentCamera, or ReplicatedStorage.EnemyFolder") end

    local eventRoot = ReplicatedStorage:FindFirstChild("Events")
    dumpTree(eventRoot, "REPLICATEDSTORAGE EVENTS", 250)

    -- Inspect Kolona's replicated template and active copy without changing them.
    local enemyRoot = ReplicatedStorage:FindFirstChild("EnemyFolder")
    local templateRoot = enemyRoot and enemyRoot:FindFirstChild("Enemies")
    local kolonaRoot = templateRoot and templateRoot:FindFirstChild("Kolona")
    local activeRoot = enemyRoot and enemyRoot:FindFirstChild("ActiveEnemies")
    local activeKolona = activeRoot and activeRoot:FindFirstChild("Kolona")
    local function printInterestingDetails(root, label)
        if not root then
            print("[NullGui Scanner] " .. label .. ": NOT FOUND")
            return
        end
        print("[NullGui Scanner] ===== DETAILS " .. label .. " | " .. root:GetFullName() .. " =====")
        local count = 0
        for _, obj in ipairs(root:GetDescendants()) do
            count += 1
            local lower = obj.Name:lower()
            local interesting = lower:find("damage", 1, true) or lower:find("hit", 1, true)
                or lower:find("attack", 1, true) or lower:find("ability", 1, true)
                or lower:find("health", 1, true) or lower:find("status", 1, true)
            if interesting or obj:IsA("BindableEvent") or obj:IsA("BindableFunction") then
                print("[NullGui Scanner] OBJECT " .. obj:GetFullName() .. " | " .. obj.ClassName)
            end
            if obj:IsA("ValueBase") then
                local ok, value = pcall(function() return obj.Value end)
                if ok then print("[NullGui Scanner] VALUE " .. obj:GetFullName() .. " = " .. tostring(value)) end
            end
            local ok, attrs = pcall(function() return obj:GetAttributes() end)
            if ok then
                for attrName, attrValue in pairs(attrs) do
                    print("[NullGui Scanner] ATTRIBUTE " .. obj:GetFullName() .. " | " .. tostring(attrName) .. " = " .. tostring(attrValue))
                end
            end
            if count >= 500 then
                print("[NullGui Scanner] DETAILS truncated after 500 descendants")
                break
            end
        end
        print("[NullGui Scanner] ===== END DETAILS " .. label .. " =====")
    end
    printInterestingDetails(kolonaRoot, "KOLONA TEMPLATE")
    printInterestingDetails(activeKolona, "ACTIVE KOLONA")

    -- Monitor BindableEvents on BOTH the replicated template and the live
    -- Workspace enemy. v10 only attached listeners to the replicated template.
    -- This version also watches for BindableEvents added after the scan.
    if not _G.NullGui_KolonaBindableListenersV12 then
        _G.NullGui_KolonaBindableListenersV12 = true
        local monitored, seenRoots, seenEvents = 0, {}, {}
        local function attachEvent(eventObject)
            if not eventObject or not eventObject:IsA("BindableEvent") or seenEvents[eventObject] then return end
            seenEvents[eventObject] = true
            monitored += 1
            local conn = eventObject.Event:Connect(function(...)
                if not scriptRunning then return end
                local args = table.pack(...)
                local out = {}
                for i = 1, math.min(args.n, 8) do
                    local value = args[i]
                    local rendered = typeof(value) == "Instance" and value:GetFullName() or tostring(value)
                    out[#out + 1] = tostring(i) .. "=" .. rendered
                end
                local detail = eventObject:GetFullName() .. " | " .. table.concat(out, " ; ")
                print("[NullGui Scanner] BINDABLE FIRED " .. detail)
                logKolonaTimeline("ABILITY EVENT", detail)
            end)
            table.insert(scriptConnections, conn)
            print("[NullGui Scanner] LISTENING " .. eventObject:GetFullName())
        end
        local function attachRoot(root)
            if not root or seenRoots[root] then return end
            seenRoots[root] = true
            if root:IsA("BindableEvent") then attachEvent(root) end
            for _, obj in ipairs(root:GetDescendants()) do attachEvent(obj) end
            local conn = root.DescendantAdded:Connect(function(obj)
                if obj:IsA("BindableEvent") then
                    task.defer(function() if scriptRunning then attachEvent(obj) end end)
                end
            end)
            table.insert(scriptConnections, conn)
            print("[NullGui Scanner] WATCHING ROOT " .. root:GetFullName())
        end

        local workspaceEnemies = workspace:FindFirstChild("Enemies")
        local liveKolona = workspaceEnemies and workspaceEnemies:FindFirstChild("Kolona")
        local rootsToWatch = {kolonaRoot, liveKolona}
        for _, root in ipairs(rootsToWatch) do attachRoot(root) end
        if workspaceEnemies then
            local conn = workspaceEnemies.ChildAdded:Connect(function(child)
                if child.Name:lower() == "kolona" then
                    task.defer(function() if scriptRunning then attachRoot(child) end end)
                end
            end)
            table.insert(scriptConnections, conn)
        end
        print("[NullGui Scanner] Monitoring " .. tostring(monitored) .. " Kolona BindableEvent(s) across template + live Workspace instance(s)")
        print("[NullGui Scanner] Enable Visible Enemy Damage Probe to correlate ability events with health changes.")
    end

    if eventRoot and not _G.NullGui_DamageEventListeners then
        _G.NullGui_DamageEventListeners = true
        for _, name in ipairs({"Died", "DiedServer", "FragileDamage", "ApplyStatus", "DeathEffect"}) do
            local remote = eventRoot:FindFirstChild(name)
            if remote and remote:IsA("RemoteEvent") then
                local conn = remote.OnClientEvent:Connect(function(...)
                    if visibleEnemyProbe then
                        local args = table.pack(...)
                        local out = {}
                        for i = 1, math.min(args.n, 5) do out[#out + 1] = tostring(i) .. "=" .. tostring(args[i]) end
                        print("[Visible Enemy Probe] INBOUND " .. remote:GetFullName() .. " | " .. table.concat(out, " ; "))
                    end
                end)
                table.insert(scriptConnections, conn)
            end
        end
    end
    Library:Notify("Kolona detail scan complete. Watch F9 for BINDABLE FIRED messages.", 6)
end

local function getToggle(name)
    return (Toggles and Toggles[name]) or (Options and Options[name])
end

local function logSelectAttributes()
    local selectFolder = workspace:FindFirstChild("Select"); if not selectFolder then return end
    local cat = {curses={},upgrades={},enemies={},other={}}; local found = false
    for _, n in ipairs({"1","2","3"}) do
        local p = selectFolder:FindFirstChild(n)
        if p then
            local cn, ct, ci = tostring(p:GetAttribute("ChoiceName") or "N/A"), tostring(p:GetAttribute("ChoiceType") or "N/A"), tostring(p:GetAttribute("itemIndex") or "N/A")
            local key = string.format("%s_%s_%s", cn, ct, ci)
            if not loggedAttributes[key] then
                loggedAttributes[key] = true; found = true
                local e = string.format('["%s", "%s", "%s"]', cn, ct, ci)
                local lt = ct:lower()
                if lt:find("curse") then table.insert(cat.curses, e)
                elseif lt:find("upgrade") then table.insert(cat.upgrades, e)
                elseif lt:find("enemi") then table.insert(cat.enemies, e)
                else table.insert(cat.other, e) end
            end
        end
    end
    if found then
        local out = {}
        if #cat.curses > 0 then table.insert(out, "Curses:\n" .. table.concat(cat.curses, "\n")) end
        if #cat.upgrades > 0 then table.insert(out, "Upgrades:\n" .. table.concat(cat.upgrades, "\n")) end
        if #cat.enemies > 0 then table.insert(out, "Enemies:\n" .. table.concat(cat.enemies, "\n")) end
        if #cat.other > 0 then table.insert(out, "Other:\n" .. table.concat(cat.other, "\n")) end
        if #out > 0 then
            local full = table.concat(out, "\n\n") .. "\n\n"
            print("[Debug Attributes]:\n" .. full)
            if writefile and appendfile then
                pcall(function()
                    if not isfile or not isfile("SelectAttributesLog.txt") then writefile("SelectAttributesLog.txt", full)
                    else appendfile("SelectAttributesLog.txt", full) end
                end)
            end
        end
    end
end

local function createProtectionSphere(target, radius, color)
    local sphere = Instance.new("Part")
    sphere.Name = "SafeProtectionSphere"
    sphere.Shape = Enum.PartType.Ball
    sphere.Size = Vector3.new(radius * 2, radius * 2, radius * 2)
    sphere.CFrame = target:IsA("BasePart") and target.CFrame or target:GetPivot()
    sphere.Anchored = true
    sphere.CanCollide = true
    sphere.CanTouch = true
    sphere.Material = Enum.Material.Plastic
    sphere.Color = color or Color3.fromRGB(255, 50, 50)
    sphere.Transparency = 0
    sphere.Parent = protectionFolder
    return sphere
end

local function protectBullet(bullet)
    if activeBulletProtections[bullet] or (bullet:IsA("BasePart") and bullet.Transparency == 1) then return end
    local size = bullet:IsA("BasePart") and bullet.Size.X or 4
    local radius = (size + 6) / 2
    local sphere = createProtectionSphere(bullet, radius, Color3.fromRGB(255, 50, 50))
    activeBulletProtections[bullet] = {sphere = sphere, radius = radius}
    local conn = bullet.Destroying:Connect(function()
        local data = activeBulletProtections[bullet]
        if data then
            if data.sphere then data.sphere:Destroy() end
            activeBulletProtections[bullet] = nil
        end
    end)
    table.insert(scriptConnections, conn)
end

local lastBulletScan = 0
local function processBulletProtections()
    if not scriptRunning then return end
    local now = os.clock()
    if now - lastBulletScan >= 0.5 then
        lastBulletScan = now
        if pb and bullets then
            for _, bullet in ipairs(bullets:GetChildren()) do
                protectBullet(bullet)
            end
        elseif next(activeBulletProtections) then
            for _, data in pairs(activeBulletProtections) do
                if data.sphere then data.sphere:Destroy() end
            end
            table.clear(activeBulletProtections)
        end
    end
    for bullet, data in pairs(activeBulletProtections) do
        if bullet and bullet.Parent and data.sphere then
            data.sphere.CFrame = bullet:IsA("BasePart") and bullet.CFrame or bullet:GetPivot()
        end
    end
end

connections["LevelLogListener"] = LogService.MessageOut:Connect(function(msg)
    local level = tonumber(string.match(msg, "Level%s*(%d+)"))
    if level then currentObservedLevel = level end
end)
table.insert(scriptConnections, connections["LevelLogListener"])

-- =====================================================================
-- ENEMY UTILS
-- =====================================================================
local function disableEnemyEntity(entity)
    if not entity or not (entity:IsA("Model") or entity:IsA("Folder") or entity:IsA("BasePart")) then return end
    local h = entity:FindFirstChildOfClass("Humanoid")
    if h then h:ChangeState(Enum.HumanoidStateType.Physics); h.WalkSpeed = 0; h.PlatformStand = true end
    for _, o in ipairs(entity:GetChildren()) do
        if o:IsA("Script") or o:IsA("LocalScript") then o.Disabled = true
        elseif o:IsA("BasePart") then o.CanCollide = false; o.Anchored = true end
    end
end
local function disableEnemy(name, destroy, brk, dis)
    local t = enemies and enemies:FindFirstChild(name); if not t then return false end
    if destroy then t:Destroy(); return true
    elseif brk or dis then disableEnemyEntity(t); return true end
    return false
end
local function processClientSideEnemies()
    local ct = {"nilEnemy","nilMirage"}
    local dt = {"Kolona","Operator","scrapmaw","skinwalker","sigil"}
    Camera = workspace.CurrentCamera
    for _, c in ipairs({Camera, enemies, enemiesFolder}) do
        if c then
            for _, ch in ipairs(c:GetChildren()) do
                local ln = ch.Name:lower()
                for _, t in ipairs(ct) do if ln == t:lower() then disableEnemyEntity(ch) end end
                for _, t in ipairs(dt) do if ln == t:lower() then ch:Destroy() end end
            end
        end
    end
end
local function handleEnemy(enemy)
    if not enemy then return end
    local n = enemy.Name
    if auto_destroy[n] then disableEnemy(n, true, false, false)
    elseif auto_break[n] then disableEnemy(n, false, true, false)
    elseif auto_disable[n] then disableEnemy(n, false, false, true) end
end
local function purgeExistingEnemies()
    local count = 0
    if enemies then for _, e in ipairs(enemies:GetChildren()) do if e.Name ~= "Guardian" then e:Destroy(); count += 1 end end end
    return count
end

connections["EnemyProtectionHeartbeat"] = RunService.Heartbeat:Connect(processBulletProtections)
table.insert(scriptConnections, connections["EnemyProtectionHeartbeat"])

-- =====================================================================
-- UI LIBRARY
-- =====================================================================
local libraryChunk
local fetchOk, librarySource = pcall(function()
    return game:HttpGet("https://raw.githubusercontent.com/deividcomsono/Obsidian/main/Library.lua")
end)
if not fetchOk or type(librarySource) ~= "string" or librarySource == "" or type(loadstring) ~= "function" then
    warn("[Null GUI] Could not retrieve the UI library. Check executor compatibility and network access.")
    return
end
local compileOk, compiledLibrary = pcall(loadstring, librarySource)
if not compileOk or type(compiledLibrary) ~= "function" then
    warn("[Null GUI] UI library could not be compiled.")
    return
end
local libraryOk, libraryResult = pcall(compiledLibrary)
if not libraryOk or type(libraryResult) ~= "table" then
    warn("[Null GUI] UI library failed to initialize.")
    return
end
Library = libraryResult

local Loading = Library:CreateLoading({Title = "Null GUI - Java.", Icon = "7476151111", TotalSteps = 4})
Loading:SetMessage("Initializing...")
Loading:SetDescription("Checking environment...")
Loading:SetCurrentStep(1)
Loading:ShowSidebarPage(true)
Loading.Sidebar:AddLabel("User: " .. plr.Name)
Loading.Sidebar:AddLabel("Version: Enemies + Debug v9 Diagnostic")
Loading:SetCurrentStep(2)
Loading:SetCurrentStep(3)
Loading:SetDescription("Script loaded successfully!")
Loading:SetCurrentStep(4)
Loading:Continue()

local Window = Library:CreateWindow({
    Title = "Java's Null Gui",
    Footer = string.format("%s | %d | %s | Enemies + Debug", gameName, PlaceId, JobId ~= "" and JobId or "Solo"),
    Icon = "cat",
    Center = true,
    AutoShow = true,
    UnlockMouseWhileOpen = false,
    ShowCustomCursor = false,
    ToggleKeybind = Enum.KeyCode.K,
})

local Tabs = {}
Tabs.Enemies = Window:AddTab("Enemies", "triangle-alert")
Tabs.Debug = Window:AddTab("Debug", "bug")

-- ENEMIES
local EG = Tabs.Enemies:AddLeftGroupbox("Enemy Controls")
EG:AddToggle("DisableAllEnemies", {Text = "Disable All Enemy AI", Default = false, Callback = function(V)
    disableAllEnemies = V
    if V then
        if enemies then
            for _, e in ipairs(enemies:GetChildren()) do disableEnemyEntity(e) end
            connections["DisableEnemies"] = enemies.ChildAdded:Connect(function(c) if disableAllEnemies then task.wait(0.1); disableEnemyEntity(c) end end)
            table.insert(scriptConnections, connections["DisableEnemies"])
        end
    else
        if connections["DisableEnemies"] then connections["DisableEnemies"]:Disconnect(); connections["DisableEnemies"] = nil end
    end
end})
EG:AddToggle("DisableClientEnemies", {Text = "Disable client sided enemies (removes some)", Default = false, Callback = function(V)
    disableClientEnemies = V
    if V then
        processClientSideEnemies()
        connections["DisableClientEnemies"] = RunService.Heartbeat:Connect(function() if disableClientEnemies then processClientSideEnemies() end end)
        table.insert(scriptConnections, connections["DisableClientEnemies"])
    else
        if connections["DisableClientEnemies"] then connections["DisableClientEnemies"]:Disconnect(); connections["DisableClientEnemies"] = nil end
    end
end})
EG:AddToggle("DeleteAllEnemies", {Text = "Delete All Enemies", Default = false, Callback = function(V)
    deleteAllEnemies = V
    if V then
        local g = getToggle("Guardian_Protection"); if g then g:SetValue(true) end
        if enemies then
            purgeExistingEnemies()
            connections["DeleteEnemies"] = enemies.ChildAdded:Connect(function(c)
                if deleteAllEnemies then task.defer(function() if c and c.Parent and c.Name ~= "Guardian" then c:Destroy() end end) end
            end)
            table.insert(scriptConnections, connections["DeleteEnemies"])
        end
    else
        if connections["DeleteEnemies"] then connections["DeleteEnemies"]:Disconnect(); connections["DeleteEnemies"] = nil end
    end
end})
EG:AddToggle("VisibleEnemyProbe", {Text = "Visible Enemy Damage Probe (TEST)", Default = false, Callback = function(V)
    visibleEnemyProbe = V
    if V then
        kolonaTimelineStart = os.clock()
        print("[Kolona Timeline] Started. Ability events and local health loss will share elapsed timestamps.")
        if plr.Character then task.spawn(attachVisibleEnemyProbe, plr.Character) end
    else
        logKolonaTimeline("PROBE STOPPED", "")
    end
    Library:Notify(V and "Probe ON: timeline enabled; enemies are not modified." or "Probe OFF", 4)
end})
EG:AddDivider("Actions")
EG:AddButton({Text = "Purge All Enemies", Func = function() local n = purgeExistingEnemies(); Library:Notify("Purged " .. n, 3) end})
EG:AddDivider("Active Enemies")
local activeLbl = EG:AddLabel("Scanning...")
task.spawn(function()
    while scriptRunning and task.wait(1.5) do
        if not enemies or #enemies:GetChildren() == 0 then activeLbl:SetText("<font color='#AAAAAA'>No active enemies</font>")
        else
            local lines = {}
            for _, e in ipairs(enemies:GetChildren()) do
                local h = e:FindFirstChildOfClass("Humanoid")
                local dis = false
                if h and h.PlatformStand then dis = true
                elseif e:FindFirstChildOfClass("Script") and e:FindFirstChildOfClass("Script").Disabled then dis = true end
                table.insert(lines, dis and string.format("<font color='#AAAAAA'>%s (Disabled)</font>", e.Name) or string.format("<font color='#00FF00'>%s (Active)</font>", e.Name))
            end
            activeLbl:SetText(table.concat(lines, "\n"))
        end
    end
end)

local DEG = Tabs.Enemies:AddRightGroupbox("Granular Enemy Options")
task.spawn(function() while scriptRunning and task.wait(1) do if enemies then for _, e in ipairs(enemies:GetChildren()) do handleEnemy(e) end end end end)
if enemies then
    connections["GranularChildAdded"] = enemies.ChildAdded:Connect(function(c) task.wait(0.1); handleEnemy(c) end)
    table.insert(scriptConnections, connections["GranularChildAdded"])
end
local function addEnemy(g, n)
    g:AddDivider(n)
    if auto_disable[n] ~= nil then g:AddToggle(n.."_Disable", {Text = "Auto Disable", Default = auto_disable[n], Callback = function(v) auto_disable[n] = v; if v then handleEnemy(enemies and enemies:FindFirstChild(n)) end end}) end
    if auto_break[n] ~= nil then g:AddToggle(n.."_Break", {Text = "Auto Break AI", Default = auto_break[n], Callback = function(v) auto_break[n] = v; if v then handleEnemy(enemies and enemies:FindFirstChild(n)) end end}) end
    if auto_destroy[n] ~= nil then g:AddToggle(n.."_Destroy", {Text = "Auto Destroy", Default = auto_destroy[n], Callback = function(v) auto_destroy[n] = v; if v then handleEnemy(enemies and enemies:FindFirstChild(n)) end end}) end
end
for _, n in ipairs({"Bell","Mart","Skinwalker","Springer","ICBM","Baby","Flesh"}) do addEnemy(DEG, n) end
DEG:AddDivider("Guardian Options")
DEG:AddToggle("Guardian_Immunity", {Text = "Guardian Death Immunity", Default = false, Callback = function(V) guardianImmunity = V; Library:Notify("Guardian Immunity " .. (V and "ON" or "OFF"), 2) end})
DEG:AddToggle("Shadow_Guardian_Immunity", {Text = "Shadow Guardian Death Immunity", Default = false, Callback = function(V) voidboundGuardianImmunity = V; Library:Notify("Shadow Guardian Immunity " .. (V and "ON" or "OFF"), 2) end})
DEG:AddToggle("Guardian_Protection", {Text = "Bullet Protection Sphere", Default = pb, Callback = function(V)
    pb = V
    if not V then for _, d in pairs(activeBulletProtections) do if d.sphere then d.sphere:Destroy() end end; table.clear(activeBulletProtections) end
end})
for _, n in ipairs({"Operator","Kolona","Telefragger","Sigil","Voidbreaker","Cadence","ShadowBaby","Scrapmaw","RealityBreak","Celestial","VoidboundICBM"}) do addEnemy(DEG, n) end


local guiVisible = true
local mouseIconBeforeFix = UserInputService.MouseIconEnabled

-- Keep the Roblox cursor visibility in sync with the game's mouse-lock state.
-- This does not change MouseBehavior; it only hides the icon while locked.
local mouseCursorSync = RunService.RenderStepped:Connect(function()
    local locked = UserInputService.MouseBehavior == Enum.MouseBehavior.LockCenter
    UserInputService.MouseIconEnabled = not locked
end)
table.insert(scriptConnections, mouseCursorSync)

local DBG = Tabs.Debug:AddLeftGroupbox("Debug Actions")
DBG:AddButton({Text = "Hide GUI", Func = function()
    Library:Toggle(false)
    guiVisible = false
end})
DBG:AddLabel("Press K to show or hide the GUI.")

-- Obsidian handles the K toggle through the Window ToggleKeybind setting above.

DBG:AddButton({Text = "Log Select Attributes", Func = function() logSelectAttributes(); Library:Notify("Logged attributes.", 3) end})
DBG:AddButton({Text = "Kolona Details + Live Ability Monitor", Func = function() dumpKolonaAndEvents() end})
DBG:AddButton({Text = "Unload GUI", Func = function()
    if _G.NullGui_Cleanup and type(_G.NullGui_Cleanup) == "function" then pcall(_G.NullGui_Cleanup) end
    if protectionFolder and protectionFolder.Parent then pcall(function() protectionFolder:Destroy() end) end
    if Library and type(Library.Unload) == "function" then pcall(function() Library:Unload() end) end
    pcall(function()
        UserInputService.MouseIconEnabled = mouseIconBeforeFix
    end)
end})
local DIB = Tabs.Debug:AddRightGroupbox("Session State")
local lvlLbl = DIB:AddLabel("Current Level: N/A")
local connLbl = DIB:AddLabel("Connections: " .. #scriptConnections)
task.spawn(function()
    while scriptRunning and task.wait(1) do
        if lvlLbl then lvlLbl:SetText("Current Level: " .. tostring(currentObservedLevel or "N/A")) end
        if connLbl then connLbl:SetText("Connections: " .. #scriptConnections) end
    end
end)

