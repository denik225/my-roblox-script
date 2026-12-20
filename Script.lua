-- Christmas Event Helper v2
-- F4 gifts | F5 arrows | F6 Process | F7 buttons | F8 X-RAY | F9 upgrades | F10 prestige | Insert hide

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local VirtualInputManager = game:GetService("VirtualInputManager")
local UserInputService = game:GetService("UserInputService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")

local ENV = (getgenv and getgenv()) or _G

local MY_EPOCH = (ENV.__LemonEpoch or 0) + 1
ENV.__LemonEpoch = MY_EPOCH

local function alive()
    return ENV.__LemonEpoch == MY_EPOCH
end

if ENV.LemonScriptCleanup then
    pcall(ENV.LemonScriptCleanup)
    task.wait(0.05)
end

pcall(function()
    for _, g in ipairs(playerGui:GetChildren()) do
        if g.Name == "LemonHelperGUI" or g.Name == "ArrowGameGUI" or g.Name == "XrayReconGUI" then
            g:Destroy()
        end
    end
end)

local function gf(n)
    local g = ENV
    if g and type(g[n]) == "function" then return g[n] end
    local ok, f = pcall(function() return _ENV[n] end)
    if ok and type(f) == "function" then return f end
    return nil
end

local firesignal = gf("firesignal")
local getconnections = gf("getconnections")
local fireproximityprompt = gf("fireproximityprompt")

local connections = {}
local running = true

local state = {
    autoSpace = false,
    autoCollect = false,
    autoYellow = false,
    autoFulfill = false,
    autoXray = false,
    autoArrows = false,
    autoBuyButtons = false,
    autoBuyUpgrades = false,
    autoPrestige = false,
    autoOpenGifts = false,
}

local CFG = {
    maxDistance = 6000,
    perTargetTime = 1.5,
    refillStayTime = 1.5,
    scanDelay = 0.25,
    cacheRefresh = 4.0,
    minYellowVolume = 200,
    fulfillThreads = 5,
    xrayScan = 0.05,
    xrayCooldown = 0.09,
    arrowStableTime = 0.05,
    arrowRetryTimeout = 0.18,
    arrowPostPress = 0.06,
    spaceLead = 0.010,
    spaceCooldown = 0.07,
    buyInterval = 0.08,
    upgradeInterval = 0.18,
}

local sentCount = 0

local fulfillRemote = nil
do
    pcall(function()
        local core = ReplicatedStorage:FindFirstChild("Core")
        local rr = core and core:FindFirstChild("RemoteRequest")
        if not rr then return end
        local mod = require(rr)
        fulfillRemote = mod.new("MinigameFulfillmentService.Fulfill")
    end)
end


local function isShown(obj)
    if not obj or not obj.Parent then return false end
    local n = obj
    while n do
        if n:IsA("SurfaceGui") or n:IsA("BillboardGui") or n:IsA("ScreenGui") then
            return n.Enabled ~= false
        end
        if n:IsA("GuiObject") and not n.Visible then return false end
        n = n.Parent
    end
    return false
end

local function norm(s)
    if type(s) ~= "string" then return "" end
    s = string.upper(s)
    s = string.gsub(s, "%s+", " ")
    s = string.gsub(s, "^%s*(.-)%s*$", "%1")
    return s
end

local function isAddr(s)
    local n = norm(s)
    if #n < 5 or #n > 40 then return false end
    return string.match(n, "^%d+%s+%w") ~= nil
end

local function getRoot()
    local ch = player.Character
    return ch and ch:FindFirstChild("HumanoidRootPart") or nil
end

local function partFromObj(obj)
    if not obj then return nil end
    if obj:IsA("BasePart") then return obj end
    return obj:FindFirstChildWhichIsA("BasePart", true)
end

local function getText(obj)
    if obj:IsA("TextButton") or obj:IsA("TextLabel") then
        if obj.Text ~= "" then return string.lower(obj.Text) end
    end
    for _, ch in ipairs(obj:GetChildren()) do
        if (ch:IsA("TextLabel") or ch:IsA("TextButton")) and ch.Visible and ch.Text ~= "" then
            return string.lower(ch.Text)
        end
    end
    return ""
end


local myTycoon = nil

local function findMyTycoon()
    if myTycoon and myTycoon.Parent then return myTycoon end
    for _, folder in ipairs(workspace:GetChildren()) do
        if string.match(folder.Name, "^Tycoon%d+$") then
            local owner = folder:FindFirstChild("Owner")
            if owner and (owner.Value == player or owner.Value == player.Name
                or owner.Value == player.UserId) then
                myTycoon = folder
                return folder
            end
            local attr = folder:GetAttribute("Owner")
            if attr == player.Name or attr == player.UserId or attr == player then
                myTycoon = folder
                return folder
            end
        end
    end
    return nil
end

local function getPurchasesFolder()
    local t = findMyTycoon()
    if not t then return nil end
    return t:FindFirstChild("Purchases")
end

local function findAscendRemote()
    local t = findMyTycoon()
    if not t then return nil end
    local remotes = t:FindFirstChild("Remotes")
    if not remotes then return nil end
    local a = remotes:FindFirstChild("Ascend")
    if a and (a:IsA("RemoteFunction") or a:IsA("RemoteEvent")) then return a end
    return nil
end

local function countUnboughtButtons()
    local purchases = getPurchasesFolder()
    if not purchases then return 0 end
    local n = 0
    for _, obj in ipairs(purchases:GetDescendants()) do
        if obj.Name == "Purchase" and (obj:IsA("RemoteFunction") or obj:IsA("RemoteEvent")) then
            local buttonModel = obj.Parent
            if buttonModel then
                local targetPart = buttonModel:FindFirstChild("Head")
                    or buttonModel:FindFirstChild("Pad")
                    or buttonModel:FindFirstChild("Button")
                    or buttonModel:FindFirstChildOfClass("BasePart")
                if targetPart and targetPart:IsA("BasePart") and targetPart.Transparency < 1 then
                    n = n + 1
                end
            end
        end
    end
    return n
end


local ordersRoot = nil
local ordersRootMissAt = 0

local function findRowFor(label)
    local node = label.Parent
    for _ = 1, 4 do
        if not node then break end
        if node:FindFirstChild("LocationText", true) and node:FindFirstChild("CheckMark", true) then
            return node
        end
        node = node.Parent
    end
    return label.Parent
end

local function rowDone(row)
    if not row then return false end
    local check = row:FindFirstChild("CheckMark", true)
    if check and check:IsA("ImageLabel") and check.Visible and check.Image ~= "" then
        return true
    end
    local strike = row:FindFirstChild("Strikethrough", true)
    if strike and strike:IsA("Frame") and strike.Visible and strike.BackgroundTransparency < 1 then
        local c = strike.BackgroundColor3
        local s = strike.Size
        local redish = c.R > 0.6 and c.G < 0.45 and c.B < 0.45
        local thin = s.Y.Offset > 0 and s.Y.Offset <= 10
        local long = s.X.Offset >= 40 or s.X.Scale >= 0.5
        if redish and thin and long then return true end
    end
    return false
end

local function locateOrdersRoot()
    local pg = player:FindFirstChild("PlayerGui")
    if not pg then return nil end
    for _, d in ipairs(pg:GetDescendants()) do
        if d:IsA("TextLabel") and d.Name == "LocationText" and isAddr(d.Text)
            and not d:GetFullName():find("MinigameFulfillment", 1, true) then
            local row = findRowFor(d)
            local container = row and row.Parent or d.Parent
            for _ = 1, 4 do
                if not container then break end
                if container.Parent and container.Parent ~= pg then
                    local count = 0
                    for _, x in ipairs(container.Parent:GetChildren()) do
                        if x:FindFirstChild("LocationText", true) then count = count + 1 end
                    end
                    if count >= 2 then return container.Parent end
                end
                container = container.Parent
            end
            return row and row.Parent or d.Parent
        end
    end
    return nil
end

local function parseOrders()
    if not (ordersRoot and ordersRoot.Parent) then
        ordersRoot = nil
        local now = os.clock()
        if now - ordersRootMissAt < 0.5 then return {} end
        ordersRootMissAt = now
        ordersRoot = locateOrdersRoot()
    end
    local result = {}
    if not ordersRoot then return result end
    local seen = {}
    for _, d in ipairs(ordersRoot:GetDescendants()) do
        if d:IsA("TextLabel") and d.Name == "LocationText" and isAddr(d.Text) then
            local addr = norm(d.Text)
            if not seen[addr] then
                seen[addr] = true
                result[#result + 1] = { address = addr, done = rowDone(findRowFor(d)) }
            end
        end
    end
    return result
end

local function ordersVisible()
    local pg = player:FindFirstChild("PlayerGui")
    if not pg then return false end
    if not (ordersRoot and ordersRoot.Parent) then
        ordersRoot = nil
        local now = os.clock()
        if now - ordersRootMissAt < 0.5 then return false end
        ordersRootMissAt = now
        ordersRoot = locateOrdersRoot()
    end
    if not ordersRoot then return false end
    for _, d in ipairs(ordersRoot:GetDescendants()) do
        if d:IsA("TextLabel") and d.Name == "LocationText"
            and isAddr(d.Text) and isShown(d) then
            return true
        end
    end
    return false
end


local deliveryCache = {}
local yellowCache = {}
local cacheTime = 0

local function isYellowColor(c)
    return c.R >= 0.70 and c.G >= 0.60 and c.B <= 0.40
end

local function isDeliveryPart(d)
    local nm = string.lower(d.Name)
    local pn = d.Parent and string.lower(d.Parent.Name) or ""
    return nm:find("delivery", 1, true) ~= nil or pn:find("delivery", 1, true) ~= nil
end

local function refreshCache()
    local now = os.clock()
    if now - cacheTime < 0.5 then return end
    cacheTime = now
    deliveryCache = {}
    yellowCache = {}
    local char = player.Character
    local root = char and char:FindFirstChild("HumanoidRootPart")
    if not root then return end
    local origin = root.Position
    for _, d in ipairs(workspace:GetDescendants()) do
        if d:IsA("BasePart") and not (char and d:IsDescendantOf(char)) then
            local dist = (d.Position - origin).Magnitude
            if dist <= CFG.maxDistance then
                if isDeliveryPart(d) then
                    deliveryCache[#deliveryCache + 1] = {
                        part = d,
                        addrParent = norm(d.Parent and d.Parent.Name or ""),
                        nameNorm = norm(d.Name),
                    }
                elseif isYellowColor(d.Color) then
                    local s = d.Size
                    if s.X * s.Y * s.Z >= CFG.minYellowVolume then
                        yellowCache[#yellowCache + 1] = { part = d }
                    end
                end
            end
        end
    end
end

local function ensureCache()
    if os.clock() - cacheTime >= CFG.cacheRefresh then
        refreshCache()
    end
end

local function addressMatches(entry, pendingSet)
    if pendingSet[entry.addrParent] then return true end
    for addr in pairs(pendingSet) do
        if entry.addrParent:find(addr, 1, true) or entry.nameNorm:find(addr, 1, true) then
            return true
        end
    end
    return false
end

local function sortByDistance(list)
    local root = getRoot()
    local origin = root and root.Position or Vector3.new()
    table.sort(list, function(a, b)
        return (a.Position - origin).Magnitude < (b.Position - origin).Magnitude
    end)
    return list
end

local lastDirectScanAt = 0

local function scanDeliveryDirect()
    local now = os.clock()
    if now - lastDirectScanAt < 2.0 then return {} end
    lastDirectScanAt = now
    local out = {}
    local char = player.Character
    for _, d in ipairs(workspace:GetDescendants()) do
        if d:IsA("BasePart") and isDeliveryPart(d) and not (char and d:IsDescendantOf(char)) then
            out[#out + 1] = d
        end
    end
    return out
end

local function collectTargetsForPending(pendingSet, pendingCount)
    ensureCache()
    local out = {}
    local used = {}
    for _, e in ipairs(deliveryCache) do
        if e.part.Parent and addressMatches(e, pendingSet) then
            out[#out + 1] = e.part
            used[e.part] = true
        end
    end
    if #out < pendingCount then
        refreshCache()
        for _, e in ipairs(deliveryCache) do
            if e.part.Parent and addressMatches(e, pendingSet) and not used[e.part] then
                out[#out + 1] = e.part
                used[e.part] = true
            end
        end
    end
    if #out < pendingCount then
        for _, d in ipairs(scanDeliveryDirect()) do
            if not used[d] then
                out[#out + 1] = d
                used[d] = true
            end
        end
    end
    if #out < pendingCount then
        for _, e in ipairs(deliveryCache) do
            if e.part.Parent and not used[e.part] then
                out[#out + 1] = e.part
                used[e.part] = true
                if #out >= pendingCount then break end
            end
        end
    end
    return sortByDistance(out)
end

local function collectAllDelivery()
    ensureCache()
    local out = {}
    for _, e in ipairs(deliveryCache) do
        if e.part.Parent then out[#out + 1] = e.part end
    end
    return sortByDistance(out)
end

local function collectYellow()
    ensureCache()
    local out = {}
    for _, e in ipairs(yellowCache) do
        if e.part.Parent then out[#out + 1] = e.part end
    end
    return sortByDistance(out)
end

local refillCache = nil
local refillCacheTime = 0

local function findRefill()
    if refillCache and refillCache.Parent and (os.clock() - refillCacheTime) < 1.5 then
        return refillCache
    end
    local char = player.Character
    local root = char and char:FindFirstChild("HumanoidRootPart")
    if not root then return nil end
    local origin = root.Position
    local best, bestDist = nil, CFG.maxDistance
    for _, d in ipairs(workspace:GetDescendants()) do
        if d:IsA("BasePart") and not (char and d:IsDescendantOf(char)) then
            local nm = string.lower(d.Name)
            local pn = d.Parent and string.lower(d.Parent.Name) or ""
            if nm:find("refill", 1, true) or pn:find("refill", 1, true) then
                local dist = (d.Position - origin).Magnitude
                if dist <= bestDist then best, bestDist = d, dist end
            end
        end
    end
    refillCache = best
    refillCacheTime = os.clock()
    return best
end


local function getPlayerSleigh()
    local char = player.Character
    local hum = char and char:FindFirstChildOfClass("Humanoid")
    if hum and hum.SeatPart then
        local model = hum.SeatPart:FindFirstAncestorOfClass("Model")
        if model and model ~= workspace then
            return model
        end
    end
    return nil
end

local function leaveSeat()
    local char = player.Character
    local hum = char and char:FindFirstChildOfClass("Humanoid")
    local root = char and char:FindFirstChild("HumanoidRootPart")
    if not hum or not hum.SeatPart then return false end
    local seat = hum.SeatPart
    pcall(function() hum.Sit = false end)
    pcall(function() hum.Jump = true end)
    task.wait(0.05)
    if hum.SeatPart then
        pcall(function() hum:ChangeState(Enum.HumanoidStateType.Jumping) end)
        for _, holder in ipairs({seat, char}) do
            for _, d in ipairs(holder:GetDescendants()) do
                if (d:IsA("Weld") or d:IsA("WeldConstraint") or d:IsA("Motor6D"))
                    and (d.Part0 == root or d.Part1 == root or d.Part0 == seat or d.Part1 == seat) then
                    pcall(function() d:Destroy() end)
                end
            end
        end
        pcall(function() hum.Sit = false end)
        task.wait(0.05)
    end
    return true
end

local function teleportSleigh(sleigh, targetCF)
    sleigh:PivotTo(targetCF)
    for _, p in ipairs(sleigh:GetDescendants()) do
        if p:IsA("BasePart") then
            p.AssemblyLinearVelocity = Vector3.new(0, 0, 0)
            p.AssemblyAngularVelocity = Vector3.new(0, 0, 0)
        end
    end
end

local function teleportToCF(targetCF)
    local root = getRoot()
    if not root then return end
    if leaveSeat() then
        local char = player.Character
        local hum = char and char:FindFirstChildOfClass("Humanoid")
        if hum and hum.SeatPart then
            local sleigh = hum.SeatPart:FindFirstAncestorOfClass("Model")
            if sleigh and sleigh ~= workspace then
                teleportSleigh(sleigh, targetCF)
                return
            end
        end
        root = getRoot()
        if not root then return end
    end
    root.CFrame = targetCF
    root.AssemblyLinearVelocity = Vector3.new(0, 0, 0)
    root.AssemblyAngularVelocity = Vector3.new(0, 0, 0)
end


local guiParent = playerGui

local oldGui = guiParent:FindFirstChild("LemonHelperGUI")
if oldGui then oldGui:Destroy() end

local screenGui = Instance.new("ScreenGui")
screenGui.Name = "LemonHelperGUI"
screenGui.ResetOnSpawn = false
screenGui.Parent = guiParent

local frame = Instance.new("Frame")
frame.Size = UDim2.new(0, 290, 0, 618)
frame.Position = UDim2.new(0.05, 0, 0.08, 0)
frame.BackgroundColor3 = Color3.fromRGB(30, 30, 36)
frame.BorderSizePixel = 0
frame.Active = true
frame.Parent = screenGui
Instance.new("UICorner", frame).CornerRadius = UDim.new(0, 8)

local title = Instance.new("TextLabel")
title.Size = UDim2.new(1, -34, 0, 30)
title.Position = UDim2.new(0, 10, 0, 0)
title.BackgroundTransparency = 1
title.Text = "Christmas Event Helper"
title.TextColor3 = Color3.fromRGB(255, 220, 60)
title.Font = Enum.Font.GothamBold
title.TextSize = 14
title.TextXAlignment = Enum.TextXAlignment.Left
title.Parent = frame

local closeBtn = Instance.new("TextButton")
closeBtn.Size = UDim2.new(0, 24, 0, 24)
closeBtn.Position = UDim2.new(1, -28, 0, 3)
closeBtn.BackgroundColor3 = Color3.fromRGB(180, 50, 50)
closeBtn.Text = "X"
closeBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
closeBtn.Font = Enum.Font.GothamBold
closeBtn.TextSize = 12
closeBtn.Parent = frame
Instance.new("UICorner", closeBtn).CornerRadius = UDim.new(0, 6)

local function createToggle(text, posY, key)
    local btn = Instance.new("TextButton")
    btn.Size = UDim2.new(1, -20, 0, 34)
    btn.Position = UDim2.new(0, 10, 0, posY)
    btn.BackgroundColor3 = Color3.fromRGB(50, 50, 60)
    btn.Text = text .. ": OFF"
    btn.TextColor3 = Color3.fromRGB(220, 220, 220)
    btn.Font = Enum.Font.GothamSemibold
    btn.TextSize = 12
    btn.Parent = frame
    Instance.new("UICorner", btn).CornerRadius = UDim.new(0, 6)
    btn.MouseButton1Click:Connect(function()
        state[key] = not state[key]
        if state[key] then
            btn.Text = text .. ": ON"
            btn.BackgroundColor3 = Color3.fromRGB(45, 145, 75)
        else
            btn.Text = text .. ": OFF"
            btn.BackgroundColor3 = Color3.fromRGB(50, 50, 60)
        end
    end)
    return btn
end

createToggle("Gift Fulfillment (F6)", 36, "autoFulfill")
createToggle("Gift Wrapping (Space)", 74, "autoSpace")
createToggle("Gift Delivery (TP)", 112, "autoYellow")
createToggle("Collect Drops", 150, "autoCollect")
createToggle("Gift Importing X-Ray (F8)", 188, "autoXray")
createToggle("Arrow Minigame (F5)", 226, "autoArrows")
createToggle("Auto-Buy Buttons (F7)", 264, "autoBuyButtons")
createToggle("Auto-Buy Upgrades (F9)", 302, "autoBuyUpgrades")
createToggle("Auto-Prestige (F10)", 340, "autoPrestige")
createToggle("Auto-Open Gifts (F4)", 378, "autoOpenGifts")

local speedLabel = Instance.new("TextLabel")
speedLabel.Size = UDim2.new(0.45, 0, 0, 24)
speedLabel.Position = UDim2.new(0, 10, 0, 418)
speedLabel.BackgroundTransparency = 1
speedLabel.Text = "Process: " .. CFG.fulfillThreads .. "x"
speedLabel.TextColor3 = Color3.fromRGB(200, 205, 220)
speedLabel.TextXAlignment = Enum.TextXAlignment.Left
speedLabel.Font = Enum.Font.GothamSemibold
speedLabel.TextSize = 12
speedLabel.Parent = frame

local function mkSmall(text, xOff, color)
    local b = Instance.new("TextButton")
    b.Size = UDim2.new(0, 28, 0, 24)
    b.Position = UDim2.new(1, xOff, 0, 418)
    b.BackgroundColor3 = color
    b.Text = text
    b.TextColor3 = Color3.fromRGB(240, 240, 240)
    b.Font = Enum.Font.GothamBold
    b.TextSize = 14
    b.Parent = frame
    Instance.new("UICorner", b).CornerRadius = UDim.new(0, 5)
    return b
end

local minusBtn = mkSmall("-", -64, Color3.fromRGB(60, 60, 70))
local plusBtn = mkSmall("+", -32, Color3.fromRGB(60, 60, 70))

minusBtn.MouseButton1Click:Connect(function()
    CFG.fulfillThreads = math.max(1, CFG.fulfillThreads - 1)
    speedLabel.Text = "Process: " .. CFG.fulfillThreads .. "x"
end)
plusBtn.MouseButton1Click:Connect(function()
    CFG.fulfillThreads = math.min(50, CFG.fulfillThreads + 1)
    speedLabel.Text = "Process: " .. CFG.fulfillThreads .. "x"
end)

local function mkStatus(y, color)
    local l = Instance.new("TextLabel")
    l.Size = UDim2.new(1, -20, 0, 16)
    l.Position = UDim2.new(0, 10, 0, y)
    l.BackgroundTransparency = 1
    l.Text = ""
    l.TextColor3 = color
    l.TextXAlignment = Enum.TextXAlignment.Left
    l.Font = Enum.Font.Gotham
    l.TextSize = 11
    l.TextTruncate = Enum.TextTruncate.AtEnd
    l.Parent = frame
    return l
end

local counterLabel = mkStatus(446, Color3.fromRGB(140, 148, 168))
local xrayStatus = mkStatus(464, Color3.fromRGB(180, 210, 255))
local tpStatus = mkStatus(482, Color3.fromRGB(180, 200, 180))
local arrowStatus = mkStatus(500, Color3.fromRGB(210, 200, 150))
local spaceStatus = mkStatus(518, Color3.fromRGB(200, 220, 180))
local buyStatus = mkStatus(536, Color3.fromRGB(220, 200, 160))
local prestigeStatus = mkStatus(554, Color3.fromRGB(255, 200, 160))
local giftStatus = mkStatus(572, Color3.fromRGB(255, 214, 130))

local hint = Instance.new("TextLabel")
hint.Size = UDim2.new(1, -20, 0, 16)
hint.Position = UDim2.new(0, 10, 0, 596)
hint.BackgroundTransparency = 1
hint.Text = "Insert: hide/show"
hint.TextColor3 = Color3.fromRGB(150, 150, 160)
hint.Font = Enum.Font.Gotham
hint.TextSize = 9
hint.Parent = frame

local dragging, dragStart, startPos
title.InputBegan:Connect(function(input)
    if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
        dragging = true
        dragStart = input.Position
        startPos = frame.Position
    end
end)
title.InputEnded:Connect(function(input)
    if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
        dragging = false
    end
end)
table.insert(connections, UserInputService.InputChanged:Connect(function(input)
    if dragging and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
        local delta = input.Position - dragStart
        frame.Position = UDim2.new(startPos.X.Scale, startPos.X.Offset + delta.X, startPos.Y.Scale, startPos.Y.Offset + delta.Y)
    end
end))

table.insert(connections, UserInputService.InputBegan:Connect(function(input, gp)
    if gp then return end
    if input.KeyCode == Enum.KeyCode.Insert then
        frame.Visible = not frame.Visible
    elseif input.KeyCode == Enum.KeyCode.F5 then
        state.autoArrows = not state.autoArrows
    elseif input.KeyCode == Enum.KeyCode.F6 then
        state.autoFulfill = not state.autoFulfill
    elseif input.KeyCode == Enum.KeyCode.F7 then
        state.autoBuyButtons = not state.autoBuyButtons
    elseif input.KeyCode == Enum.KeyCode.F8 then
        state.autoXray = not state.autoXray
    elseif input.KeyCode == Enum.KeyCode.F9 then
        state.autoBuyUpgrades = not state.autoBuyUpgrades
    elseif input.KeyCode == Enum.KeyCode.F10 then
        state.autoPrestige = not state.autoPrestige
    elseif input.KeyCode == Enum.KeyCode.F4 then
        state.autoOpenGifts = not state.autoOpenGifts
    end
end))

local function cleanup()
    running = false
    for k in pairs(state) do state[k] = false end
    for _, conn in ipairs(connections) do
        if conn.Connected then conn:Disconnect() end
    end
    if screenGui then screenGui:Destroy() end
end
ENV.LemonScriptCleanup = cleanup
closeBtn.MouseButton1Click:Connect(cleanup)


local spCursor = nil
local spZone = nil
local spZoneObj = nil
local spPrevX = nil
local spPrevT = nil
local spLastPress = 0
local spWasInside = false

local function spFindTargets()
    local screens = {}
    local cm = playerGui:FindFirstChild("ChristmasMinigames")
    if cm then table.insert(screens, cm) end
    for _, g in ipairs(playerGui:GetChildren()) do
        if g ~= cm and g:IsA("ScreenGui") and g.Enabled and g.Name ~= "LemonHelperGUI" then
            screens[#screens + 1] = g
        end
    end
    for _, gui in ipairs(screens) do
        if gui:IsA("ScreenGui") and gui.Enabled and gui.Name ~= "LemonHelperGUI" then
            local zObj = nil
            local pool = {}
            for _, obj in ipairs(gui:GetDescendants()) do
                if obj:IsA("GuiObject") and isShown(obj) then
                    local sz = obj.AbsoluteSize
                    if sz.X >= 2 and sz.Y >= 8 and sz.X <= 40 and sz.Y <= 56 then
                        local bgOk = obj.BackgroundTransparency < 0.9
                        local imgOk = obj:IsA("ImageLabel") and obj.Image ~= ""
                        if bgOk or imgOk then pool[#pool + 1] = obj end
                    end
                    if not zObj and sz.X >= 36 and sz.Y >= 10 and sz.Y <= 160
                        and obj.BackgroundTransparency < 0.9 then
                        local c = obj.BackgroundColor3
                        if c.R > 0.7 and c.G > 0.6 and c.B < 0.5 then zObj = obj end
                    end
                end
            end
            if zObj then
                local zy = zObj.AbsolutePosition.Y + zObj.AbsoluteSize.Y * 0.5
                local best, bestScore = nil, nil
                for _, obj in ipairs(pool) do
                    if obj ~= zObj then
                        local oy = obj.AbsolutePosition.Y + obj.AbsoluteSize.Y * 0.5
                        local dy = math.abs(oy - zy)
                        if dy <= 50 then
                            local score = dy
                            local bc = obj.BackgroundColor3
                            local red = bc.R > 0.7 and bc.G < 0.5 and bc.B < 0.5
                            local warm = bc.R > 0.45 and bc.G > 0.2 and bc.B < 0.5
                                and bc.R > bc.G and bc.G >= bc.B
                            if red then score = dy - 100
                            elseif warm then score = dy - 50 end
                            if obj:IsA("ImageLabel") then score = score - 10 end
                            if not best or score < bestScore then
                                best = obj
                                bestScore = score
                            end
                        end
                    end
                end
                if best then return best, zObj end
            end
        end
    end
    return nil, nil
end

local function spPressSpace()
    pcall(function()
        VirtualInputManager:SendKeyEvent(true, Enum.KeyCode.Space, false, game)
    end)
    task.spawn(function()
        task.wait(0.02)
        pcall(function()
            VirtualInputManager:SendKeyEvent(false, Enum.KeyCode.Space, false, game)
        end)
    end)
end

local spNextScan = 0

table.insert(connections, RunService.RenderStepped:Connect(function()
    if not running or not alive() or not state.autoSpace then
        if spPrevX ~= nil or spPrevT ~= nil or spZoneObj ~= nil then
            spPrevX = nil
            spPrevT = nil
            spWasInside = false
            spZoneObj = nil
        end
        if spaceStatus.Text ~= "" then spaceStatus.Text = "" end
        return
    end

    if not spCursor or not spCursor.Parent or not isShown(spCursor)
        or not spZone or not spZone.Parent or not isShown(spZone) then
        local nowScan = os.clock()
        if nowScan < spNextScan then return end
        spNextScan = nowScan + 0.2
        spCursor, spZone = spFindTargets()
        spPrevX = nil
        spPrevT = nil
        spWasInside = false
        spZoneObj = nil
        if not spCursor or not spZone then
            if spaceStatus.Text ~= "auto-space: target not found" then
                spaceStatus.Text = "auto-space: target not found"
            end
            return
        end
    end

    if spZone ~= spZoneObj then
        spZoneObj = spZone
        spPrevX = nil
        spPrevT = nil
        spWasInside = false
    end

    local cx = spCursor.AbsolutePosition.X + spCursor.AbsoluteSize.X * 0.5
    local zx0 = spZone.AbsolutePosition.X
    local zx1 = zx0 + spZone.AbsoluteSize.X
    local now = os.clock()

    local prev = spPrevX
    local dt = spPrevT and (now - spPrevT) or 0
    local vel = 0
    if prev and dt > 0.0005 and dt < 0.25 then
        vel = (cx - prev) / dt
    end

    if prev and ((cx - prev) < -150 or math.abs(cx - prev) > 400) then
        spWasInside = false
        prev = nil
        vel = 0
    end

    local ahead = cx + vel * CFG.spaceLead
    local segMin = math.min(prev or cx, ahead)
    local segMax = math.max(prev or cx, ahead)
    local crossed = segMax >= zx0 and segMin <= zx1
    local inZone = cx >= zx0 and cx <= zx1

    if crossed or inZone then
        if (not spWasInside) or (now - spLastPress) > 0.45 then
            spWasInside = true
            if (now - spLastPress) > CFG.spaceCooldown then
                spLastPress = now
                spPressSpace()
                spaceStatus.Text = string.format("space: x=%.0f zone=%.0f..%.0f v=%.0f",
                    cx, zx0, zx1, vel)
            end
        end
    else
        if cx < zx0 - 2 or cx > zx1 + 2 then
            spWasInside = false
        end
    end

    spPrevX = cx
    spPrevT = now
end))


local collectRootAt = setmetatable({}, {__mode = "k"})

local function collectKeyword(name)
    local n = string.lower(name)
    return n:find("gift", 1, true) or n:find("present", 1, true) or n:find("reward", 1, true)
        or n:find("bonus", 1, true) or n:find("pickup", 1, true)
end

local function promptCollectable(p)
    local s = string.lower((p.ActionText or "") .. " " .. (p.ObjectText or "") .. " " .. p.Name)
    return s:find("open", 1, true) or s:find("collect", 1, true) or s:find("grab", 1, true)
        or s:find("take", 1, true) or s:find("claim", 1, true) or s:find("pick", 1, true)
        or s:find("receive", 1, true) or s:find("gift", 1, true) or s:find("present", 1, true)
        or s:find("reward", 1, true) or s:find("bonus", 1, true)
end

local function collectFromRoot(d, root)
    local parts, prompts, clicks = {}, {}, {}
    if d:IsA("BasePart") then
        parts[1] = d
        for _, p in ipairs(d:GetDescendants()) do
            if p:IsA("ProximityPrompt") and #prompts < 12 then
                prompts[#prompts + 1] = p
            elseif p:IsA("ClickDetector") and #clicks < 12 then
                clicks[#clicks + 1] = p
            end
        end
    else
        for _, p in ipairs(d:GetDescendants()) do
            if p:IsA("BasePart") and #parts < 60 then
                parts[#parts + 1] = p
            elseif p:IsA("ProximityPrompt") and #prompts < 12 then
                prompts[#prompts + 1] = p
            elseif p:IsA("ClickDetector") and #clicks < 12 then
                clicks[#clicks + 1] = p
            end
        end
    end
    if firetouchinterest then
        for _, p in ipairs(parts) do
            if p:FindFirstChildWhichIsA("TouchTransmitter", true) then
                pcall(function()
                    firetouchinterest(root, p, 0)
                    firetouchinterest(root, p, 1)
                end)
            end
        end
    end
    for _, p in ipairs(prompts) do
        if promptCollectable(p) then
            pcall(function()
                if fireproximityprompt then
                    fireproximityprompt(p)
                else
                    p.HoldDuration = 0
                    p:InputHoldBegin()
                    task.delay(0.05, function()
                        pcall(function() p:InputHoldEnd() end)
                    end)
                end
            end)
        end
    end
    for _, c in ipairs(clicks) do
        pcall(function()
            if fireclickdetector then fireclickdetector(c) end
        end)
    end
end

local collectScanAt = 0

task.spawn(function()
    while running and alive() do
        task.wait(0.4)
        if not alive() then break end
        if state.autoCollect then
            local root = getRoot()
            if root then
                local dropsFolder = workspace:FindFirstChild("Drops")
                if dropsFolder then
                    for _, obj in ipairs(dropsFolder:GetDescendants()) do
                        if not running or not alive() or not state.autoCollect then break end
                        if obj:IsA("TouchTransmitter") and obj.Parent and obj.Parent:IsA("BasePart") then
                            local part = obj.Parent
                            if firetouchinterest then
                                firetouchinterest(root, part, 0)
                                firetouchinterest(root, part, 1)
                            else
                                teleportToCF(part.CFrame + Vector3.new(0, 2, 0))
                                task.wait(0.1)
                            end
                        end
                    end
                end
                local now = os.clock()
                if now >= collectScanAt then
                    collectScanAt = now + 1.2
                    for _, d in ipairs(workspace:GetDescendants()) do
                        if not running or not alive() or not state.autoCollect then break end
                        if d:IsA("BasePart") or d:IsA("Model") then
                            local cand = collectKeyword(d.Name)
                            if not cand then
                                local par = d.Parent
                                if par and par:IsA("Folder") and collectKeyword(par.Name) then cand = true end
                            end
                            if cand then
                                local skip = false
                                local a = d.Parent
                                while a and a ~= workspace do
                                    if a:IsA("Model") and collectKeyword(a.Name) then
                                        skip = true
                                        break
                                    end
                                    a = a.Parent
                                end
                                if not skip and not (dropsFolder and d:IsDescendantOf(dropsFolder)) then
                                    local last = collectRootAt[d] or 0
                                    if now - last >= 0.8 then
                                        collectRootAt[d] = now
                                        pcall(collectFromRoot, d, root)
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end
    end
end)


local currentIndex = 1

task.spawn(function()
    while running and alive() do
        if state.autoYellow then
            if not ordersVisible() then
                currentIndex = 1
                tpStatus.Text = "TP: waiting delivery minigame"
                task.wait(0.15)
            else
            local orders = parseOrders()
            local boardFound = #orders > 0

            local pending = {}
            local pc = 0
            for _, o in ipairs(orders) do
                if not o.done then
                    pending[o.address] = true
                    pc = pc + 1
                end
            end

            local targets = {}
            local refillMode = false

            if boardFound then
                if pc > 0 then
                    targets = collectTargetsForPending(pending, pc)
                    if #targets == 0 then targets = collectAllDelivery() end
                    if #targets == 0 then targets = collectYellow() end
                else
                    local r = findRefill()
                    if r then
                        targets = { r }
                        refillMode = true
                    else
                        targets = collectYellow()
                    end
                end
            else
                targets = collectAllDelivery()
                if #targets == 0 then targets = collectYellow() end
            end

            tpStatus.Text = string.format("TP: pending=%d targets=%d%s", pc, #targets, refillMode and " REFILL" or "")

            if #targets > 0 then
                if currentIndex > #targets then currentIndex = 1 end
                local part = targets[currentIndex]
                if part and part.Parent then
                    local root = getRoot()
                    if root then
                        teleportToCF(CFrame.new(part.Position + Vector3.new(0, 3, 0)))
                        if firetouchinterest then
                            pcall(function()
                                firetouchinterest(root, part, 0)
                                firetouchinterest(root, part, 1)
                            end)
                        end
                    end
                end

                local waitTime = refillMode and CFG.refillStayTime or CFG.perTargetTime
                local t = 0
                while t < waitTime and running and alive() and state.autoYellow do
                    task.wait(0.05)
                    t = t + 0.05
                end

                currentIndex = currentIndex + 1
                if currentIndex > #targets then currentIndex = 1 end
            else
                task.wait(CFG.scanDelay)
            end
            end
        else
            currentIndex = 1
            tpStatus.Text = ""
            task.wait(CFG.scanDelay)
        end
        task.wait(0.05)
    end
end)


task.spawn(function()
    while running and alive() do
        task.wait()
        if state.autoFulfill and fulfillRemote then
            for i = 1, CFG.fulfillThreads do
                if not alive() then break end
                task.spawn(function()
                    if not alive() then return end
                    local ok = pcall(function()
                        fulfillRemote:InvokeServer()
                    end)
                    if ok then sentCount = sentCount + 1 end
                end)
            end
        end
    end
end)


local lastBuyClick = 0
local lastUpgradeClick = 0

local function tryBuyButton(purchase)
    if purchase:IsA("RemoteFunction") then
        return pcall(function() purchase:InvokeServer(false) end)
    elseif purchase:IsA("RemoteEvent") then
        return pcall(function() purchase:FireServer(false) end)
    end
    return false
end

local function tryUpgrade(upgrade)
    if upgrade:IsA("RemoteFunction") then
        return pcall(function() upgrade:InvokeServer(1) end)
    elseif upgrade:IsA("RemoteEvent") then
        return pcall(function() upgrade:FireServer(1) end)
    end
    return false
end

task.spawn(function()
    while running and alive() do
        task.wait(0.05)

        if state.autoBuyButtons then
            local purchases = getPurchasesFolder()
            if purchases then
                local now = os.clock()
                if now - lastBuyClick >= CFG.buyInterval then
                    lastBuyClick = now
                    local bought = 0
                    for _, obj in ipairs(purchases:GetDescendants()) do
                        if not running or not alive() or not state.autoBuyButtons then break end
                        if obj.Name == "Purchase" and (obj:IsA("RemoteFunction") or obj:IsA("RemoteEvent")) then
                            local buttonModel = obj.Parent
                            if buttonModel then
                                local targetPart = buttonModel:FindFirstChild("Head")
                                    or buttonModel:FindFirstChild("Pad")
                                    or buttonModel:FindFirstChild("Button")
                                    or buttonModel:FindFirstChildOfClass("BasePart")
                                if targetPart and targetPart:IsA("BasePart") and targetPart.Transparency < 1 then
                                    if tryBuyButton(obj) then bought = bought + 1 end
                                end
                            end
                        end
                    end
                    buyStatus.Text = string.format("buttons: bought %d", bought)
                end
            else
                buyStatus.Text = "buttons: tycoon not found"
            end
        end

        if state.autoBuyUpgrades then
            local purchases = getPurchasesFolder()
            if purchases then
                local now = os.clock()
                if now - lastUpgradeClick >= CFG.upgradeInterval then
                    lastUpgradeClick = now
                    local upgraded = 0
                    for _, obj in ipairs(purchases:GetDescendants()) do
                        if not running or not alive() or not state.autoBuyUpgrades then break end
                        if obj.Name == "Upgrade" and (obj:IsA("RemoteFunction") or obj:IsA("RemoteEvent")) then
                            if tryUpgrade(obj) then upgraded = upgraded + 1 end
                        end
                    end
                    if upgraded > 0 then
                        buyStatus.Text = string.format("upgrades: %d", upgraded)
                    end
                end
            end
        end
    end
end)


local scannerRootCache = nil
local scannerRootMissAt = 0

local function findScannerRoot()
    if scannerRootCache and scannerRootCache.Parent and scannerRootCache.Enabled then
        return scannerRootCache
    end
    scannerRootCache = nil
    local pg = player:FindFirstChild("PlayerGui")
    if pg then
        local d = pg:FindFirstChild("ImportDockSurface")
        if d then scannerRootCache = d; return d end
    end
    local now = os.clock()
    if now - scannerRootMissAt < 0.6 then return nil end
    scannerRootMissAt = now
    for _, root in ipairs(playerGui:GetDescendants()) do
        if root:IsA("SurfaceGui") and root.Enabled and root.Name ~= "LemonHelperGUI" then
            local hasA, hasR = false, false
            for _, d in ipairs(root:GetDescendants()) do
                if d:IsA("TextButton") and isShown(d) then
                    local t = getText(d)
                    if t == "accept" then hasA = true elseif t == "reject" then hasR = true end
                end
            end
            if hasA and hasR then scannerRootCache = root; return root end
        end
    end
    return nil
end

local function findScannerButton(root, word)
    if not root then return nil end
    for _, d in ipairs(root:GetDescendants()) do
        if d:IsA("GuiButton") and isShown(d) and getText(d) == word then
            return d
        end
    end
    return nil
end

local function callConnection(c)
    local fn = nil
    for _, key in ipairs({"Function", "func", "Callback"}) do
        local ok, f = pcall(function() return c[key] end)
        if ok and type(f) == "function" then
            fn = f
            break
        end
    end
    if fn then
        if pcall(fn) then return true end
        local synthetic = {
            UserInputType = Enum.UserInputType.MouseButton1,
            KeyCode = Enum.KeyCode.Unknown,
            Position = Vector3.new(0, 0, 0),
            Delta = Vector3.new(0, 0, 0),
        }
        if pcall(fn, synthetic, false) then return true end
        if pcall(fn, synthetic) then return true end
        return false
    end
    if c.Fire then
        return pcall(function() c:Fire() end)
    end
    return false
end

local function pressScannerButton(btn)
    if not btn then return false end
    local target = btn
    for _ = 1, 4 do
        if target:IsA("GuiButton") then break end
        target = target.Parent
        if not target then break end
    end
    if target and target:IsA("GuiButton") then btn = target end
    if getconnections then
        for _, sigName in ipairs({"Activated", "MouseButton1Click", "MouseButton1Down", "InputBegan"}) do
            local sig = btn[sigName]
            if sig then
                local ok, conns = pcall(getconnections, sig)
                if ok and type(conns) == "table" and #conns > 0 then
                    for _, c in ipairs(conns) do
                        if callConnection(c) then return true end
                    end
                end
            end
        end
    end
    if firesignal then
        for _, sigName in ipairs({"Activated", "MouseButton1Click", "MouseButton1Down"}) do
            local sig = btn[sigName]
            if sig then pcall(firesignal, sig) end
        end
    end
    return false
end

local function vfInfo(vf)
    local info = {
        modelNames = {},
        parts = {},
        meshIds = {},
        textureIds = {},
    }
    for _, d in ipairs(vf:GetDescendants()) do
        if d:IsA("Model") then
            info.modelNames[#info.modelNames + 1] = string.lower(d.Name)
        elseif d:IsA("BasePart") or d:IsA("MeshPart") then
            local meshId, texId = "", ""
            if d:IsA("MeshPart") then
                meshId = d.MeshId
                texId = d.TextureID
            else
                local sm = d:FindFirstChildOfClass("SpecialMesh")
                if sm then
                    meshId = sm.MeshId
                    texId = sm.TextureId
                end
            end
            info.parts[#info.parts + 1] = {
                name = string.lower(d.Name),
                color = { d.Color.R, d.Color.G, d.Color.B },
                size = { d.Size.X, d.Size.Y, d.Size.Z },
                meshId = meshId,
                textureId = texId,
            }
            if meshId ~= "" then info.meshIds[#info.meshIds + 1] = meshId end
            if texId ~= "" then info.textureIds[#info.textureIds + 1] = texId end
        elseif d:IsA("Decal") or d:IsA("Texture") then
            if d.Texture ~= "" then info.textureIds[#info.textureIds + 1] = d.Texture end
        end
    end
    return info
end

local function collectVFs(root)
    local list = {}
    for _, d in ipairs(root:GetDescendants()) do
        if d:IsA("ViewportFrame") and isShown(d) then
            list[#list + 1] = d
        end
    end
    return list
end

local function splitVFs(root, vfs)
    local rules, pkg = {}, {}
    local ruleFolder = root:FindFirstChild("RuleIcons", true)
    for _, vf in ipairs(vfs) do
        if ruleFolder and vf:IsDescendantOf(ruleFolder) then
            rules[#rules + 1] = vf
        else
            pkg[#pkg + 1] = vf
        end
    end
    return rules, pkg
end

local JUNK_NAMES = {
    item = true, part = true,
    cube = true, sphere = true, cylinder = true, ball = true,
    wedge = true, corner = true,
    candycane = true, christmashat = true, puzzlecube = true,
}

local function partFingerprint(p)
    return string.format("%.0f,%.0f,%.0f|%.2f,%.2f,%.2f",
        p.size[1], p.size[2], p.size[3],
        p.color[1], p.color[2], p.color[3])
end

local function mergeParts(infos)
    local seen, out = {}, {}
    for _, info in ipairs(infos) do
        for _, p in ipairs(info.parts) do
            local fp = partFingerprint(p)
            if not seen[fp] then
                seen[fp] = true
                out[#out + 1] = p
            end
        end
    end
    return out
end

local function mergeNames(infos, filterJunk)
    local seen, out = {}, {}
    for _, info in ipairs(infos) do
        for _, n in ipairs(info.modelNames) do
            if not seen[n] and (not filterJunk or not JUNK_NAMES[n]) then
                seen[n] = true
                out[#out + 1] = n
            end
        end
        for _, p in ipairs(info.parts) do
            local n = p.name
            if not seen[n] and (not filterJunk or not JUNK_NAMES[n]) then
                seen[n] = true
                out[#out + 1] = n
            end
        end
    end
    table.sort(out)
    return out
end

local function mergeIds(infos, field)
    local seen, out = {}, {}
    for _, info in ipairs(infos) do
        for _, id in ipairs(info[field]) do
            if id ~= "" and not seen[id] then
                seen[id] = true
                out[#out + 1] = id
            end
        end
    end
    return out
end

local function getPackageKey(root)
    local vfs = collectVFs(root)
    local rules, pkg = splitVFs(root, vfs)

    local pkgInfos = {}
    for _, vf in ipairs(pkg) do
        pkgInfos[#pkgInfos + 1] = vfInfo(vf)
    end

    local curParts = mergeParts(pkgInfos)
    local curNames = mergeNames(pkgInfos, true)
    local curRawNames = mergeNames(pkgInfos, false)
    local curMeshIds = mergeIds(pkgInfos, "meshIds")
    local curTextureIds = mergeIds(pkgInfos, "textureIds")

    local cur = {
        parts = curParts,
        names = curNames,
        rawNames = curRawNames,
        meshIds = curMeshIds,
        textureIds = curTextureIds,
        partCount = #curParts,
    }

    local ruleInfos = {}
    for _, rv in ipairs(rules) do
        local infos = { vfInfo(rv) }
        ruleInfos[#ruleInfos + 1] = {
            names = mergeNames(infos, true),
            rawNames = mergeNames(infos, false),
            parts = mergeParts(infos),
            meshIds = mergeIds(infos, "meshIds"),
            textureIds = mergeIds(infos, "textureIds"),
            partCount = #mergeParts(infos),
        }
    end

    local keyParts = { table.concat(curNames, ",") }
    keyParts[#keyParts + 1] = "pc=" .. tostring(cur.partCount)
    for _, p in ipairs(curParts) do keyParts[#keyParts + 1] = partFingerprint(p) end
    for _, m in ipairs(curMeshIds) do keyParts[#keyParts + 1] = m end
    for _, t in ipairs(curTextureIds) do keyParts[#keyParts + 1] = t end

    return table.concat(keyParts, "|"), cur, ruleInfos, #rules, #pkg
end

local function partsMatch(curParts, ruleParts)
    if #curParts ~= #ruleParts or #curParts == 0 then return false end
    local used = {}
    for _, cp in ipairs(curParts) do
        local found = false
        for i, rp in ipairs(ruleParts) do
            if not used[i] then
                local sizeOk = math.abs(cp.size[1] - rp.size[1]) <= 2
                    and math.abs(cp.size[2] - rp.size[2]) <= 2
                    and math.abs(cp.size[3] - rp.size[3]) <= 2
                local colorOk = math.abs(cp.color[1] - rp.color[1]) <= 0.12
                    and math.abs(cp.color[2] - rp.color[2]) <= 0.12
                    and math.abs(cp.color[3] - rp.color[3]) <= 0.12
                if sizeOk and colorOk then
                    used[i] = true
                    found = true
                    break
                end
            end
        end
        if not found then return false end
    end
    return true
end

local function itemIsBad(cur, ruleInfos)
    if not cur then return false end

    for _, rule in ipairs(ruleInfos) do
        for _, rm in ipairs(rule.names) do
            if rm and not JUNK_NAMES[rm] then
                for _, n in ipairs(cur.names) do
                    if n == rm or n:find(rm, 1, true) then return true end
                end
                for _, n in ipairs(cur.rawNames) do
                    if n == rm or n:find(rm, 1, true) then return true end
                end
            end
        end

        for _, mid in ipairs(cur.meshIds) do
            if mid ~= "" then
                for _, rmid in ipairs(rule.meshIds) do
                    if mid == rmid then return true end
                end
            end
        end
        for _, tid in ipairs(cur.textureIds) do
            if tid ~= "" then
                for _, rtid in ipairs(rule.textureIds) do
                    if tid == rtid then return true end
                end
            end
        end

        if partsMatch(cur.parts, rule.parts) then
            return true
        end
    end

    return false
end

local actionRemote = nil
pcall(function()
    local core = ReplicatedStorage:FindFirstChild("Core")
    local sig = core and core:FindFirstChild("RemoteSignal")
    local mi = sig and sig:FindFirstChild("MinigameImporting")
    actionRemote = mi and mi:FindFirstChild("Action")
end)
local lastActionId = 4498

local function fireAction(kind)
    if not actionRemote then return false end
    lastActionId = lastActionId + 1
    return pcall(function() actionRemote:FireServer(1, kind, lastActionId) end)
end

local xrayLastAction = 0
local xrayLastKey = ""
local xrayLastInfo = ""
local xrayUseDirect = false

task.spawn(function()
    while running and alive() do
        task.wait(CFG.xrayScan)
        if state.autoXray then
            local root = findScannerRoot()
            if root then
                local accept = findScannerButton(root, "accept")
                local reject = findScannerButton(root, "reject")
                local start = findScannerButton(root, "start")

                if start and not accept then
                    pressScannerButton(start)
                    xrayStatus.Text = "X-RAY: start..."
                    task.wait(0.12)
                elseif accept and reject then
                    local key, cur, ruleInfos, nr, np = getPackageKey(root)
                    if nr > 0 and cur.partCount > 0 then
                        local bad = itemIsBad(cur, ruleInfos)
                        if key ~= xrayLastKey then
                            xrayLastKey = key
                            xrayLastAction = 0
                            xrayUseDirect = false
                        end
                        local short = #cur.names > 0
                            and string.sub(table.concat(cur.names, ","), 1, 40)
                            or ("parts=" .. cur.partCount)
                        local info = string.format("X-RAY: %s → %s", short, bad and "REJECT" or "ACCEPT")
                        if info ~= xrayLastInfo then
                            xrayLastInfo = info
                            xrayStatus.Text = info
                        end
                        if os.clock() - xrayLastAction > CFG.xrayCooldown then
                            xrayLastAction = os.clock()
                            local target = bad and reject or accept
                            local kind = bad and "Reject" or "Stamp"
                            local ok = pressScannerButton(target)
                            if not ok or xrayUseDirect then
                                fireAction(kind)
                                xrayUseDirect = true
                            end
                        end
                    else
                        xrayStatus.Text = string.format("X-RAY: waiting item (rules=%d pkg=%d)", nr, np)
                    end
                else
                    xrayStatus.Text = "X-RAY: waiting ACCEPT/REJECT"
                end
            else
                xrayStatus.Text = "X-RAY: scanner not found"
            end
        else
            xrayStatus.Text = ""
            xrayLastKey = ""
            xrayLastInfo = ""
        end
    end
end)


local arrowSeqCache = nil
local arrowSeqMissAt = 0

local function findSequence()
    if arrowSeqCache and arrowSeqCache.Parent then return arrowSeqCache end
    arrowSeqCache = nil
    local now = os.clock()
    if now - arrowSeqMissAt < 0.3 then return nil end
    arrowSeqMissAt = now
    local pg = player:FindFirstChild("PlayerGui")
    if not pg then return nil end
    local mg = pg:FindFirstChild("ChristmasMinigames", true)
    if mg then
        local seq = mg:FindFirstChild("Sequence", true)
        if seq then arrowSeqCache = seq; return seq end
    end
    return nil
end

local cellImgCache = {}
local cellImgCacheSeq = nil

local function collectCells()
    local seq = findSequence()
    if not seq then return {} end
    if cellImgCacheSeq ~= seq then
        cellImgCacheSeq = seq
        cellImgCache = {}
    end
    local out = {}
    for i = 1, 6 do
        local cell = seq:FindFirstChild("Cell" .. i)
        if cell and isShown(cell) then
            local img = cellImgCache[i]
            if not (img and img.Parent and img.Image ~= "") then
                img = nil
                for _, d in ipairs(cell:GetDescendants()) do
                    if d:IsA("ImageLabel") and isShown(d) and d.Image ~= "" then
                        img = d
                        break
                    end
                end
                cellImgCache[i] = img
            end
            if img then
                local s = img.AbsoluteSize
                out[#out + 1] = {
                    index = i,
                    cell = cell,
                    img = img,
                    t = img.ImageTransparency,
                    rotation = img.Rotation,
                    area = s.X * s.Y,
                    size = s,
                }
            end
        end
    end
    table.sort(out, function(a, b)
        if a.area == b.area then return a.index < b.index end
        return a.area > b.area
    end)
    return out
end

local function pickActiveCell(cells)
    local top = cells[1]
    if not top then return nil end
    if top.t > 0.35 then return nil end
    local second = cells[2]
    if second and top.area < second.area * 1.08 then
        return nil
    end
    return top
end

local function arrowDirFromRotation(rot)
    local r = ((rot % 360) + 360) % 360
    if r < 45 or r >= 315 then return "up" end
    if r < 135 then return "right" end
    if r < 225 then return "down" end
    return "left"
end

local ARROW_OPPOSITE = { up = "down", down = "up", left = "right", right = "left" }

local ARROW_KEYS = {
    up = Enum.KeyCode.Up,
    down = Enum.KeyCode.Down,
    left = Enum.KeyCode.Left,
    right = Enum.KeyCode.Right,
}

local WASD_KEYS = {
    up = Enum.KeyCode.W,
    down = Enum.KeyCode.S,
    left = Enum.KeyCode.A,
    right = Enum.KeyCode.D,
}

local function sendKey(kc)
    pcall(function()
        VirtualInputManager:SendKeyEvent(true, kc, false, game)
    end)
    task.spawn(function()
        task.wait(0.02)
        pcall(function()
            VirtualInputManager:SendKeyEvent(false, kc, false, game)
        end)
    end)
end

local function pressArrowDir(dir, useWasd)
    local kc = useWasd and WASD_KEYS[dir] or ARROW_KEYS[dir]
    sendKey(kc)
end

local arrowCandKey = nil
local arrowCandSince = 0
local arrowPressedKey = nil
local arrowPressedAt = 0
local arrowRetryStage = 0

task.spawn(function()
    while running and alive() do
        task.wait(0.015)
        if state.autoArrows then
            local cells = collectCells()
            local active = pickActiveCell(cells)

            if active then
                local dir = arrowDirFromRotation(active.rotation)
                local key = active.index .. ":" .. active.rotation
                local now = os.clock()

                if key ~= arrowCandKey then
                    arrowCandKey = key
                    arrowCandSince = now
                end

                if now - arrowCandSince >= CFG.arrowStableTime then
                    if key ~= arrowPressedKey then
                        if now - arrowPressedAt >= CFG.arrowPostPress then
                            pressArrowDir(dir, false)
                            arrowPressedKey = key
                            arrowPressedAt = now
                            arrowRetryStage = 1
                            arrowStatus.Text = string.format("Cell%d rot=%.0f -> %s",
                                active.index, active.rotation, dir)
                        end
                    else
                        if now - arrowPressedAt >= CFG.arrowRetryTimeout then
                            if arrowRetryStage == 1 then
                                pressArrowDir(dir, true)
                                arrowRetryStage = 2
                                arrowPressedAt = now
                                arrowStatus.Text = string.format("retry WASD Cell%d %s", active.index, dir)
                            elseif arrowRetryStage == 2 then
                                local od = ARROW_OPPOSITE[dir]
                                pressArrowDir(od, false)
                                arrowRetryStage = 3
                                arrowPressedAt = now
                                arrowStatus.Text = string.format("fallback Cell%d %s", active.index, od)
                            else
                                arrowRetryStage = 1
                                arrowPressedAt = now
                            end
                        end
                    end
                end
            else
                arrowCandKey = nil
                if os.clock() - arrowPressedAt > 0.6 then
                    arrowPressedKey = nil
                    arrowRetryStage = 0
                end
                arrowStatus.Text = string.format("arrows: waiting leader (cells=%d)", #cells)
            end
        else
            arrowStatus.Text = ""
            arrowCandKey = nil
            arrowPressedKey = nil
            arrowRetryStage = 0
        end
    end
end)


local PRESTIGE = {
    approachOffset = Vector3.new(0, 3, 0),
    approachRadius = 9,
    promptScanCooldown = 0.7,
    popupScanCooldown = 0.5,
    bellPartCooldown = 1.5,
    pressRetry = 1.1,
    pressMax = 4,
    popupWait = 2.5,
    ipoCooldown = 0.7,
    ipoMaxTries = 8,
    cycleCooldown = 0.7,
    keyHold = 0.15,
    eKey = Enum.KeyCode.E,
    ipoWords = { "ipo", "sell your company", "company ipo" },
}

local ipoPromptCache = nil
local ipoPromptScanAt = 0
local ipoPopupCache = nil
local ipoPopupScanAt = 0

local function prestigeKeyword(s)
    if type(s) ~= "string" then return false end
    s = string.lower(s)
    return s:find("ipo", 1, true) ~= nil
        or s:find("prestige", 1, true) ~= nil
        or s:find("rebirth", 1, true) ~= nil
        or s:find("bell", 1, true) ~= nil
        or s:find("ring", 1, true) ~= nil
end

local function promptScore(prompt)
    local at = string.lower(prompt.ActionText or "")
    local ot = string.lower(prompt.ObjectText or "")
    local both = at .. " " .. ot
    if both:find("ipo", 1, true) then return 3 end
    if both:find("bell", 1, true) or both:find("prestige", 1, true)
        or both:find("rebirth", 1, true) then return 2 end
    if both:find("ring", 1, true) then return 1 end
    return 0
end

local function findIpoBellPrompt()
    local now = os.clock()
    if ipoPromptCache and ipoPromptCache.Parent then
        return ipoPromptCache
    end
    ipoPromptCache = nil
    if now - ipoPromptScanAt < PRESTIGE.promptScanCooldown then return nil end
    ipoPromptScanAt = now

    local root = getRoot()
    local origin = root and root.Position or nil
    local best, bestScore, bestDist = nil, -1, math.huge

    for _, d in ipairs(workspace:GetDescendants()) do
        if d:IsA("ProximityPrompt") then
            local score = promptScore(d)
            if score > 0 then
                local part = partFromObj(d.Parent)
                local dist = math.huge
                if part and origin then
                    dist = (part.Position - origin).Magnitude
                end
                if score > bestScore or (score == bestScore and dist < bestDist) then
                    best, bestScore, bestDist = d, score, dist
                end
            end
        end
    end

    ipoPromptCache = best
    return best
end

local function safeText(obj)
    if obj:IsA("TextLabel") or obj:IsA("TextButton") then
        return obj.Text or ""
    end
    local best = ""
    for _, ch in ipairs(obj:GetChildren()) do
        if (ch:IsA("TextLabel") or ch:IsA("TextButton")) and ch.Text and #ch.Text > #best then
            best = ch.Text
        end
    end
    return best
end

local function findIpoPopup()
    local now = os.clock()
    if ipoPopupCache and ipoPopupCache.button and ipoPopupCache.button.Parent
        and isShown(ipoPopupCache.button) then
        return ipoPopupCache
    end
    ipoPopupCache = nil
    if now - ipoPopupScanAt < PRESTIGE.popupScanCooldown then return nil end
    ipoPopupScanAt = now

    local pg = player:FindFirstChild("PlayerGui")
    if not pg then return nil end

    for _, root in ipairs(pg:GetChildren()) do
        if root:IsA("ScreenGui") and root.Enabled and root.Name ~= "LemonHelperGUI" then
            local titleLabel = nil
            for _, d in ipairs(root:GetDescendants()) do
                if (d:IsA("TextLabel") or d:IsA("ImageLabel")) and isShown(d) then
                    local t = string.lower(safeText(d))
                    if t:find("company ipo", 1, true) or t:find("sell your company", 1, true) then
                        titleLabel = d
                        break
                    end
                end
            end
            if titleLabel then
                local node = titleLabel
                for _ = 1, 6 do
                    node = node.Parent
                    if not node or node:IsA("ScreenGui") then break end
                    for _, d in ipairs(node:GetDescendants()) do
                        if d:IsA("GuiButton") and isShown(d) then
                            local txt = getText(d)
                            local nm = string.lower(d.Name)
                            local isIpo = txt == "ipo"
                                or nm == "ipo"
                                or nm:find("ipobutton", 1, true)
                                or nm:find("ipo_button", 1, true)
                            if isIpo then
                                ipoPopupCache = { popup = node, button = d }
                                return ipoPopupCache
                            end
                        end
                    end
                end
            end
        end
    end

    for _, root in ipairs(pg:GetChildren()) do
        if root:IsA("ScreenGui") and root.Enabled and root.Name ~= "LemonHelperGUI" then
            local contextOk = false
            for _, d in ipairs(root:GetDescendants()) do
                if d:IsA("TextLabel") and isShown(d) then
                    local t = string.lower(d.Text or "")
                    if t:find("ipos", 1, true) or t:find("ornament", 1, true)
                        or t:find("investors", 1, true) then
                        contextOk = true
                        break
                    end
                end
            end
            if contextOk then
                for _, d in ipairs(root:GetDescendants()) do
                    if d:IsA("GuiButton") and isShown(d) and getText(d) == "ipo" then
                        local sz = d.AbsoluteSize
                        if sz.X >= 80 and sz.Y >= 36 then
                            ipoPopupCache = { popup = root, button = d }
                            return ipoPopupCache
                        end
                    end
                end
            end
        end
    end

    return nil
end

local function holdKey(kc, holdTime)
    pcall(function()
        VirtualInputManager:SendKeyEvent(true, kc, false, game)
    end)
    task.spawn(function()
        task.wait(holdTime)
        pcall(function()
            VirtualInputManager:SendKeyEvent(false, kc, false, game)
        end)
    end)
end

local lastClickLog = ""

local function guiButtonRelatives(btn)
    local list, seen = {}, {}
    local function add(b)
        if b and not seen[b] and b:IsA("GuiButton") and isShown(b) then
            seen[b] = true
            list[#list + 1] = b
        end
    end
    add(btn)
    local node = btn.Parent
    for _ = 1, 3 do
        if not node or node:IsA("ScreenGui") then break end
        add(node)
        node = node.Parent
    end
    for _, d in ipairs(btn:GetDescendants()) do
        if d:IsA("GuiButton") then add(d) end
    end
    return list
end

local function tryDirectConnections(b)
    if not getconnections then return false, "no getconnections" end
    local found, fired, firedSig = 0, false, ""
    for _, sigName in ipairs({"Activated", "MouseButton1Click", "MouseButton1Down", "InputBegan", "InputEnded"}) do
        local sig = b[sigName]
        if sig then
            local ok, conns = pcall(getconnections, sig)
            if ok and type(conns) == "table" and #conns > 0 then
                found = found + #conns
                for _, c in ipairs(conns) do
                    if callConnection(c) then
                        fired = true
                        if firedSig == "" then firedSig = sigName end
                    end
                end
            end
        end
    end
    return fired, string.format("%s(%s) conns=%d sig=%s", b.Name, b.ClassName, found, firedSig)
end

local function pressGuiButtonMouse(btn)
    local center = btn.AbsolutePosition + btn.AbsoluteSize * 0.5
    local ok = pcall(function()
        VirtualInputManager:SendMouseMoveEvent(center.X, center.Y, game)
        task.wait(0.03)
        VirtualInputManager:SendMouseButtonEvent(center.X, center.Y, 0, true, game, 1)
        task.wait(0.05)
        VirtualInputManager:SendMouseButtonEvent(center.X, center.Y, 0, false, game, 1)
    end)
    lastClickLog = string.format("mouse %s.%s ok=%s at %.0f,%.0f",
        btn.Name, btn.ClassName, tostring(ok), center.X, center.Y)
    return ok
end

local function pressGuiButton(btn, mode)
    if not btn then return false end
    mode = mode or "auto"

    if mode ~= "mouse" and getconnections then
        for _, b in ipairs(guiButtonRelatives(btn)) do
            local fired, info = tryDirectConnections(b)
            if fired then
                lastClickLog = "direct " .. info
                return true
            end
        end
    end

    if mode ~= "mouse" and firesignal then
        for _, sigName in ipairs({"Activated", "MouseButton1Click", "MouseButton1Down"}) do
            local sig = btn[sigName]
            if sig then pcall(firesignal, sig) end
        end
        if mode == "firesignal" then
            lastClickLog = "firesignal " .. btn.Name
            return true
        end
    end

    if mode == "direct" then
        lastClickLog = "direct: no fired connection on " .. btn.Name
        return false
    end

    return pressGuiButtonMouse(btn)
end

local function buttonDeepText(obj)
    local t = getText(obj)
    if t ~= "" then return t end
    for _, ch in ipairs(obj:GetDescendants()) do
        if ch:IsA("TextLabel") or ch:IsA("TextButton") then
            local s = string.lower(ch.Text or "")
            if s ~= "" then return s end
        end
    end
    return ""
end

local function giftKindForButton(btn)
    local node = btn
    for _ = 1, 6 do
        if not node or node:IsA("ScreenGui") then break end
        local nm = string.lower(node.Name)
        if nm:find("large", 1, true) or nm:find("big", 1, true) or nm:find("huge", 1, true) then
            return "large"
        end
        if nm:find("normal", 1, true) or nm:find("mini", 1, true) or nm:find("small", 1, true) then
            return "mini"
        end
        node = node.Parent
    end
    local p = btn.Parent
    for _ = 1, 3 do
        if not p or p:IsA("ScreenGui") then break end
        for _, ch in ipairs(p:GetDescendants()) do
            if ch:IsA("TextLabel") and isShown(ch) then
                local s = string.lower(ch.Text or "")
                if s:find("large gift", 1, true) then return "large" end
                if s:find("mini gift", 1, true) then return "mini" end
            end
        end
        p = p.Parent
    end
    return "mini"
end

local function findGiftRemote(kind)
    local t = findMyTycoon()
    if not t then return nil end
    local remotes = t:FindFirstChild("Remotes")
    if not remotes then return nil end
    local exact = (kind == "large")
        and {"OpenLargeGift", "OpenBigGift", "OpenHugeGift", "OpenLargePresent"}
        or {"OpenMiniGift", "OpenSmallGift", "OpenNormalGift", "OpenGift"}
    for _, n in ipairs(exact) do
        local r = remotes:FindFirstChild(n)
        if r and (r:IsA("RemoteFunction") or r:IsA("RemoteEvent")) then return r end
    end
    local fallback = nil
    for _, r in ipairs(remotes:GetChildren()) do
        if r:IsA("RemoteFunction") or r:IsA("RemoteEvent") then
            local n = string.lower(r.Name)
            if n:find("open", 1, true) and (n:find("gift", 1, true) or n:find("present", 1, true)) then
                local isLarge = n:find("large", 1, true) or n:find("big", 1, true) or n:find("huge", 1, true)
                if kind == "large" then
                    if isLarge then return r end
                elseif not isLarge then
                    return r
                elseif not fallback then
                    fallback = r
                end
            end
        end
    end
    if kind == "mini" then return fallback end
    return nil
end

local giftAlertCache = nil
local giftAlertAt = 0

local function findGiftAlert()
    local now = os.clock()
    if now - giftAlertAt < 0.3 then return giftAlertCache end
    giftAlertAt = now
    giftAlertCache = nil
    local hasMsg = false
    local okByGui = {}
    local anyOk = nil
    for _, gui in ipairs(playerGui:GetChildren()) do
        if gui:IsA("ScreenGui") and gui.Enabled and gui.Name ~= "LemonHelperGUI" then
            local guiOk = nil
            for _, d in ipairs(gui:GetDescendants()) do
                if isShown(d) then
                    if d:IsA("TextLabel") and not hasMsg then
                        local s = string.lower(d.Text or "")
                        if s:find("can not open", 1, true) or s:find("cannot open", 1, true)
                            or s:find("can't open", 1, true) or s:find("couldn't open", 1, true)
                            or (s:find("gift", 1, true) and s:find("try again", 1, true)) then
                            hasMsg = true
                        end
                    elseif d:IsA("GuiButton") and not guiOk then
                        local s = buttonDeepText(d)
                        local nl = string.lower(d.Name)
                        if s == "okay" or s == "ok" or s == "close" or nl:find("okay", 1, true) then
                            guiOk = d
                            if not anyOk then anyOk = d end
                        end
                    end
                end
            end
            if guiOk then okByGui[gui] = guiOk end
        end
    end
    if not hasMsg then return nil end
    for gui, b in pairs(okByGui) do
        local ng = string.lower(gui.Name)
        if ng:find("important", 1, true) or ng:find("alert", 1, true) then
            giftAlertCache = b
            return b
        end
    end
    giftAlertCache = anyOk
    return anyOk
end

local function giftAncestorName(node)
    local n = node
    for _ = 1, 8 do
        if not n then break end
        local nm = string.lower(n.Name)
        if nm:find("gift", 1, true) or nm:find("present", 1, true) or nm:find("christmas", 1, true) then
            return nm
        end
        if n:IsA("ScreenGui") then break end
        n = n.Parent
    end
    return nil
end

local function isGiftCountBadge(obj)
    local cnt = 0
    for _, d in ipairs(obj:GetDescendants()) do
        cnt = cnt + 1
        if cnt > 40 then break end
        if d:IsA("TextLabel") and isShown(d) then
            local s = string.gsub(d.Text or "", "%s+", "")
            if string.match(s, "^%d+[xX]$") or string.match(s, "^[xX]%d+$")
                or s:find("\195\151", 1, true) or s:find("\226\156\149", 1, true) then
                return true
            end
        end
    end
    return false
end

local giftHudList = {}
local giftHudListAt = 0

local function findGiftHudButtons()
    local now = os.clock()
    if now - giftHudListAt >= 0.5 then
        giftHudListAt = now
        local best, strong, badge, seen = {}, {}, {}, {}
        for _, gui in ipairs(playerGui:GetChildren()) do
            if gui:IsA("ScreenGui") and gui.Enabled and gui.Name ~= "LemonHelperGUI" then
                for _, d in ipairs(gui:GetDescendants()) do
                    local clickable = d:IsA("GuiButton")
                    if not clickable and d:IsA("ImageLabel") then
                        local a = d.Parent
                        local insideBtn = false
                        local guard = 0
                        while a and not a:IsA("ScreenGui") and guard < 10 do
                            guard = guard + 1
                            if a:IsA("GuiButton") then
                                insideBtn = true
                                break
                            end
                            a = a.Parent
                        end
                        clickable = not insideBtn
                    end
                    if clickable and isShown(d) and not seen[d] then
                        local nl = string.lower(d.Name)
                        local t = d:IsA("GuiButton") and buttonDeepText(d) or ""
                        local ga = giftAncestorName(d)
                        local named = nl:find("gift", 1, true) or nl:find("present", 1, true)
                            or t == "gifts" or t == "gift" or t == "presents"
                            or t:find("gift", 1, true) or t:find("present", 1, true)
                            or ga ~= nil
                        local badged = isGiftCountBadge(d)
                        if named or badged then
                            seen[d] = true
                            if named and badged then
                                best[#best + 1] = d
                            elseif named then
                                strong[#strong + 1] = d
                            else
                                badge[#badge + 1] = d
                            end
                        end
                    end
                end
            end
        end
        local list = {}
        for _, group in ipairs({best, strong, badge}) do
            for _, d in ipairs(group) do list[#list + 1] = d end
        end
        giftHudList = list
    end
    local freshest = {}
    for _, d in ipairs(giftHudList) do
        if d and d.Parent and isShown(d) then freshest[#freshest + 1] = d end
    end
    return freshest
end

local function isGiftMenuOpen()
    local xmas = playerGui:FindFirstChild("Christmas")
    local gm = xmas and xmas:FindFirstChild("GiftMenu")
    if gm and isShown(gm) then return true end
    return false
end

local function giftHudDirect(btn)
    if not getconnections then return false end
    local fired = false
    for _, sigName in ipairs({"MouseButton1Down", "MouseButton1Click", "Activated"}) do
        local sig = btn[sigName]
        if sig then
            local ok, conns = pcall(getconnections, sig)
            if ok and type(conns) == "table" then
                for _, c in ipairs(conns) do
                    if callConnection(c) then fired = true end
                end
            end
        end
    end
    return fired
end

local function giftHudSignal(btn)
    if not firesignal then return false end
    local sent = false
    for _, sigName in ipairs({"MouseButton1Down", "MouseButton1Click", "Activated"}) do
        local sig = btn[sigName]
        if sig then
            pcall(firesignal, sig)
            sent = true
        end
    end
    return sent
end

local function tryGiftHudMethod(cand, m)
    if not cand:IsA("GuiButton") then
        if m == 1 then
            return pressGuiButtonMouse(cand)
        end
        return false
    end
    if m == 1 then
        return pressGuiButtonMouse(cand)
    elseif m == 2 then
        return giftHudDirect(cand)
    else
        return giftHudSignal(cand)
    end
end

local function scanGiftUi()
    local opens, openAll = {}, nil
    local panelOpen = false
    local hudBtn = nil
    for _, gui in ipairs(playerGui:GetChildren()) do
        if gui:IsA("ScreenGui") and gui.Enabled and gui.Name ~= "LemonHelperGUI" then
            local guiHasGiftText = false
            local guiHasRows = false
            local guiOpens, guiOpenAll = {}, nil
            for _, d in ipairs(gui:GetDescendants()) do
                if isShown(d) then
                    if d:IsA("GuiButton") then
                        local t = buttonDeepText(d)
                        local nl = string.lower(d.Name)
                        local isOpenAll = t == "open all" or nl == "openall" or nl == "open_all"
                        local isOpen = isOpenAll or t == "open" or t:sub(1, 5) == "open "
                            or nl == "open" or nl:sub(1, 5) == "open "
                        if isOpenAll then
                            guiOpenAll = d
                        elseif isOpen then
                            guiOpens[#guiOpens + 1] = d
                        end
                        local ga = giftAncestorName(d)
                        if isOpen and ga then
                            guiHasGiftText = true
                            guiHasRows = true
                        end
                        if ga and (ga:find("normal", 1, true) or ga:find("mini", 1, true)
                            or ga:find("large", 1, true) or ga:find("big", 1, true)) then
                            guiHasRows = true
                        end
                        if t:find("gift", 1, true) then guiHasGiftText = true end
                        if not hudBtn then
                            if t == "gifts" or t == "gift" or nl:find("gift", 1, true) then
                                hudBtn = d
                            end
                        end
                    elseif d:IsA("TextLabel") then
                        local t = getText(d)
                        if t:find("gift", 1, true) then guiHasGiftText = true end
                        if t:find("mini gift", 1, true) or t:find("large gift", 1, true) then
                            guiHasRows = true
                        end
                    end
                end
            end
            if guiHasRows then panelOpen = true end
            if guiHasGiftText and (guiOpenAll or #guiOpens > 0) then
                panelOpen = true
                if guiOpenAll then
                    openAll = guiOpenAll
                    opens = { guiOpenAll }
                    break
                end
                for _, b in ipairs(guiOpens) do opens[#opens + 1] = b end
            end
        end
    end
    if openAll then return { openAll }, panelOpen, hudBtn end
    return opens, panelOpen, hudBtn
end

local giftLastClick = 0
local giftLastHudClick = 0
local giftOpenCount = 0
local giftAlertClickAt = 0
local giftInterval = 0.2
local giftHudPending = nil
local giftHudPendingAt = 0
local giftHudMethod = 1

task.spawn(function()
    while running and alive() do
        task.wait(0.12)
        if not alive() then break end
        if not running or not alive() then break end
        if state.autoOpenGifts then
            local now = os.clock()
            local alertBtn = findGiftAlert()
            if alertBtn then
                giftHudPending = nil
                if now - giftAlertClickAt >= 0.3 then
                    giftAlertClickAt = now
                    pressGuiButton(alertBtn)
                    giftAlertAt = 0
                    giftInterval = math.min(1.5, giftInterval * 1.5)
                    giftStatus.Text = string.format("gifts: alert, step %.2fs", giftInterval)
                end
            else
                local opens, panelOpen, hudBtn = scanGiftUi()
                local menuOpen = panelOpen or isGiftMenuOpen()
                if menuOpen then
                    giftHudPending = nil
                    giftHudMethod = 1
                    if #opens > 0 then
                        if now - giftLastClick >= giftInterval then
                            giftLastClick = now
                            local btn, kind, fallback = nil, nil, nil
                            for _, b in ipairs(opens) do
                                local k = giftKindForButton(b)
                                if k == "mini" then
                                    btn = b
                                    kind = k
                                    break
                                end
                                if not fallback then fallback = b end
                            end
                            if not btn then
                                btn = fallback or opens[1]
                                kind = giftKindForButton(btn)
                            end
                            local remote = findGiftRemote(kind)
                            local resText = ""
                            if remote then
                                local ok, r = pcall(function()
                                    if remote:IsA("RemoteFunction") then
                                        return remote:InvokeServer()
                                    end
                                    remote:FireServer()
                                    return true
                                end)
                                resText = ok and tostring(r):sub(1, 14) or "err"
                                if ok and r ~= false then
                                    giftOpenCount = giftOpenCount + 1
                                    giftInterval = math.max(0.18, giftInterval * 0.97)
                                else
                                    giftInterval = math.min(1.5, giftInterval * 1.25)
                                end
                                lastClickLog = string.format("gift %s via %s ok=%s res=%s",
                                    kind, remote.Name, tostring(ok), tostring(r))
                            else
                                local ok = pressGuiButton(btn)
                                resText = ok and "btn" or "fail"
                                if ok then giftOpenCount = giftOpenCount + 1 end
                                lastClickLog = string.format("gift %s via button ok=%s", kind, tostring(ok))
                                if not ok then task.wait(0.3) end
                            end
                            giftStatus.Text = string.format("gifts: %d %s %s", giftOpenCount, kind, resText)
                        end
                    elseif giftStatus.Text ~= "gifts: menu open" then
                        giftStatus.Text = "gifts: menu open"
                    end
                elseif giftHudPending then
                    if now - giftHudPendingAt >= 0.7 then
                        giftHudPending = nil
                        giftHudMethod = (giftHudMethod % 3) + 1
                    end
                elseif now - giftLastHudClick >= 0.25 then
                    local huds = findGiftHudButtons()
                    local cand = huds[1] or hudBtn
                    if cand then
                        giftHudPending = cand
                        giftHudPendingAt = now
                        giftLastHudClick = now
                        local ok = tryGiftHudMethod(cand, giftHudMethod)
                        lastClickLog = string.format("gift hud m%d %s ok=%s",
                            giftHudMethod, cand.Name, tostring(ok))
                        giftStatus.Text = string.format("gifts: menu try %d %s",
                            giftHudMethod, ok and "sent" or "no")
                    else
                        giftLastHudClick = now
                        giftStatus.Text = "gifts: menu btn not found"
                    end
                end
            end
        elseif giftStatus.Text ~= "" then
            giftStatus.Text = ""
        end
    end
end)

local function moveToPrompt(prompt)
    local part = partFromObj(prompt.Parent)
    if not part then return false end
    local root = getRoot()
    if not root then return false end
    if (root.Position - part.Position).Magnitude > PRESTIGE.approachRadius then
        teleportToCF(CFrame.new(part.Position + PRESTIGE.approachOffset))
        return true
    end
    return false
end

local function pressPrompt(prompt)
    if fireproximityprompt then
        local ok = pcall(fireproximityprompt, prompt)
        if ok then return true end
    end
    local ok2 = pcall(function()
        prompt:InputHoldBegin()
        task.wait((prompt.HoldDuration or 0) + 0.05)
        prompt:InputHoldEnd()
    end)
    if ok2 then return true end
    holdKey(PRESTIGE.eKey, PRESTIGE.keyHold)
    return true
end

local prestigeStage = "idle"
local prestigeStageAt = 0
local pressCount = 0
local ipoTries = 0
local unboughtCheckedAt = 0
local unboughtCache = 0
local lastPrestigeStatus = ""

local function setPrestigeStatus(text)
    if text ~= lastPrestigeStatus then
        lastPrestigeStatus = text
        prestigeStatus.Text = text
    end
end

local bellPartCache = nil
local bellPartScanAt = 0

local function findBellPartFallback()
    if bellPartCache and bellPartCache.Parent then return bellPartCache end
    bellPartCache = nil
    local now = os.clock()
    if now - bellPartScanAt < PRESTIGE.bellPartCooldown then return nil end
    bellPartScanAt = now
    local char = player.Character
    local root = getRoot()
    local origin = root and root.Position or nil
    local best, bestDist = nil, math.huge
    for _, d in ipairs(workspace:GetDescendants()) do
        if d:IsA("BasePart") and not (char and d:IsDescendantOf(char)) then
            local nm = string.lower(d.Name)
            local pn = d.Parent and string.lower(d.Parent.Name) or ""
            local hit = nm:find("bell", 1, true) or nm:find("ipo", 1, true)
                or pn:find("bell", 1, true) or pn:find("ipo", 1, true)
            if hit then
                local dist = origin and (d.Position - origin).Magnitude or 0
                if dist < bestDist then best, bestDist = d, dist end
            end
        end
    end
    bellPartCache = best
    return best
end

task.spawn(function()
    while running and alive() do
        task.wait(0.1)
        local ok, err = pcall(function()
        if not state.autoPrestige then
            prestigeStage = "idle"
            pressCount = 0
            ipoTries = 0
            unboughtCheckedAt = 0
            setPrestigeStatus("")
        else
        local now = os.clock()
        if now - unboughtCheckedAt >= 0.3 then
            unboughtCheckedAt = now
            unboughtCache = countUnboughtButtons()
        end
        local unbought = unboughtCache
        if unbought > 0 then
            prestigeStage = "idle"
            pressCount = 0
            ipoTries = 0
            setPrestigeStatus(string.format("prestige: waiting buttons (%d)", unbought))
        elseif prestigeStage == "done" then
            if os.clock() - prestigeStageAt >= PRESTIGE.cycleCooldown then
                prestigeStage = "idle"
                pressCount = 0
                ipoTries = 0
            end
        elseif prestigeStage == "idle" then
            local popup = findIpoPopup()
            if popup then
                prestigeStage = "click_ipo"
                prestigeStageAt = os.clock()
                ipoTries = 0
                warn(string.format("[prestige] popup btn=%s cls=%s text=%q",
                    popup.button.Name, popup.button.ClassName, getText(popup.button)))
                setPrestigeStatus("prestige: popup open")
            else
                local prompt = findIpoBellPrompt()
                if prompt then
                    if prompt.Enabled then
                        prestigeStage = "approach"
                        prestigeStageAt = os.clock()
                        pressCount = 0
                        setPrestigeStatus("prestige: bell found")
                    else
                        setPrestigeStatus("prestige: bell disabled (not enough cash?)")
                    end
                else
                    local bp = findBellPartFallback()
                    local root = getRoot()
                    if bp and root and (root.Position - bp.Position).Magnitude > 12 then
                        teleportToCF(CFrame.new(bp.Position + PRESTIGE.approachOffset))
                        setPrestigeStatus("prestige: moved to bell part")
                    else
                        setPrestigeStatus("prestige: bell not found")
                    end
                end
            end
        elseif prestigeStage == "approach" then
            local prompt = findIpoBellPrompt()
            if not prompt then
                prestigeStage = "idle"
            else
                moveToPrompt(prompt)
                task.wait(0.12)
                pressPrompt(prompt)
                pressCount = 1
                prestigeStage = "press"
                prestigeStageAt = os.clock()
                setPrestigeStatus("prestige: pressed E")
            end
        elseif prestigeStage == "press" then
            local popup = findIpoPopup()
            if popup then
                prestigeStage = "click_ipo"
                prestigeStageAt = os.clock()
                ipoTries = 0
                setPrestigeStatus("prestige: popup open")
            elseif os.clock() - prestigeStageAt >= PRESTIGE.pressRetry then
                local prompt = findIpoBellPrompt()
                if prompt and pressCount < PRESTIGE.pressMax then
                    moveToPrompt(prompt)
                    pressPrompt(prompt)
                    pressCount = pressCount + 1
                    prestigeStageAt = os.clock()
                    setPrestigeStatus(string.format("prestige: retry E %d/%d",
                        pressCount, PRESTIGE.pressMax))
                else
                    prestigeStage = "done"
                    prestigeStageAt = os.clock()
                    setPrestigeStatus("prestige: E accepted (no popup)")
                end
            end
        elseif prestigeStage == "click_ipo" then
            local popup = findIpoPopup()
            if not popup then
                prestigeStage = "idle"
                ipoTries = 0
                setPrestigeStatus("prestige: popup closed")
            elseif os.clock() - prestigeStageAt >= PRESTIGE.ipoCooldown then
                if ipoTries >= PRESTIGE.ipoMaxTries then
                    prestigeStage = "done"
                    prestigeStageAt = os.clock()
                    setPrestigeStatus("prestige: IPO not responding")
                else
                    ipoTries = ipoTries + 1
                    prestigeStageAt = os.clock()
                    local ascend = findAscendRemote()
                    local okAscend, res = false, nil
                    if ascend then
                        okAscend, res = pcall(function()
                            if ascend:IsA("RemoteFunction") then
                                return ascend:InvokeServer()
                            end
                            ascend:FireServer()
                            return true
                        end)
                    end
                    if ascend and okAscend and res ~= false then
                        lastClickLog = string.format("Ascend res=%s", tostring(res))
                        warn(string.format("[prestige] #%d %s", ipoTries, lastClickLog))
                        prestigeStage = "done"
                        prestigeStageAt = os.clock()
                        setPrestigeStatus(string.format("prestige: IPO %d/%d %s",
                            ipoTries, PRESTIGE.ipoMaxTries, lastClickLog))
                    else
                        local mode = (ipoTries % 2 == 1) and "direct" or "mouse"
                        pressGuiButton(popup.button, mode)
                        warn(string.format("[prestige] #%d fallback %s (ascend=%s ok=%s res=%s)",
                            ipoTries, lastClickLog, tostring(ascend ~= nil),
                            tostring(okAscend), tostring(res)))
                        setPrestigeStatus(string.format("prestige: IPO %d/%d %s",
                            ipoTries, PRESTIGE.ipoMaxTries, lastClickLog))
                    end
                end
            end
        end
        end
        end)
        if not ok then
            prestigeStage = "idle"
            setPrestigeStatus("prestige: err " .. tostring(err):sub(1, 56))
            task.wait(0.4)
        end
    end
end)


task.spawn(function()
    while running and alive() and screenGui.Parent do
        counterLabel.Text = "Requests sent: " .. sentCount
        task.wait(0.2)
    end
    if not alive() and screenGui then
        pcall(function() screenGui:Destroy() end)
    end
end)

