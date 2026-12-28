-- Ders Hood. ESP, aimlock, flight, and generic equipped-Tool auto fire.
-- Reuses Soveresque.lua's Drawing.Line boxes and Drawing.Text name tags.
-- Requires the same client-side Drawing API as the original script.

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local GuiService = game:GetService("GuiService")
local HttpService = game:GetService("HttpService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local LocalPlayer = Players.LocalPlayer

assert(LocalPlayer, "Ders Hood ESP must run on the client")
assert(Drawing and type(Drawing.new) == "function", "Ders Hood ESP requires the Drawing API")

if shared.DersHood then
    shared.DersHood.Unload()
end

local MaxFlySpeed = 1000
local Settings = {
    Enabled = true,
    ShowName = true,
    MaxDistance = 25000,
    TextSize = 20,
    Aimlock = false,
    AimRadius = 200,
    Fly = false,
    FlySpeed = 50,
    AutoKill = false,
    AutoKillTarget = "",
    RapidFire = true,
    AutoReload = true,
    ReloadVoid = true,
    CombatMove = true,
    FireIntervalMs = 20,
    PerformanceMode = false,
}

local SettingsFile = "ders_hood_settings.json"
local PersistenceWarnings = {}
local CanPersist = type(readfile) == "function" and type(writefile) == "function"

local function warnPersistence(message)
    if not PersistenceWarnings[message] then
        PersistenceWarnings[message] = true
        warn("Ders Hood settings: " .. message)
    end
end

local function isFinite(value)
    return type(value) == "number" and value == value and math.abs(value) < math.huge
end

local function loadState()
    if not CanPersist then
        warnPersistence("file APIs are missing; changes will last for this run only")
        return {}
    end
    local ok, data = pcall(function()
        if type(isfile) == "function" and not isfile(SettingsFile) then
            return nil
        end
        local contents = readfile(SettingsFile)
        assert(type(contents) == "string" and #contents <= 16384)
        return HttpService:JSONDecode(contents)
    end)
    if not ok then
        warnPersistence("load failed; using defaults")
        return {}
    end
    if data == nil then
        return {}
    end
    if type(data) ~= "table" or data.Version ~= 1 then
        warnPersistence("unsupported save format; using defaults")
        return {}
    end
    return data
end

local SavedState = loadState()
local NumberLimits = {
    MaxDistance = {100, 25000},
    TextSize = {10, 24},
    AimRadius = {1, 2000},
    FlySpeed = {10, MaxFlySpeed},
    FireIntervalMs = {20, 200},
}
if type(SavedState.Settings) == "table" then
    for key, default in pairs(Settings) do
        local value = SavedState.Settings[key]
        if value ~= nil then
            local valid = type(value) == type(default)
            local limits = NumberLimits[key]
            if limits then
                valid = isFinite(value) and value >= limits[1] and value <= limits[2]
            elseif key == "AutoKillTarget" then
                valid = type(value) == "string" and #value <= 20
                    and (value == "" or value:match("^[%w_]+$") ~= nil)
            end
            if valid then
                Settings[key] = value
            else
                warnPersistence("invalid saved settings ignored")
            end
        end
    end
end

-- Movement and firing require a fresh explicit activation on each run.
Settings.Fly = false
Settings.AutoKill = false
-- Requested startup preset. No shot is sent until the player holds fire.
Settings.RapidFire = true
Settings.AutoReload = true
local function identifyRuntime()
    local getters = { [1] = identifyexecutor, [2] = getexecutorname }
    for index = 1, 2 do
        if type(getters[index]) == "function" then
            local ok, name = pcall(getters[index])
            if ok and type(name) == "string" and #name > 0 and #name <= 128 then return name end
        end
    end
    return "Unknown"
end
local ExecutorName = identifyRuntime()
local IsXeno = ExecutorName:lower():match("%f[%w]xeno%f[%W]") ~= nil
-- Executor defaults are selected per run; a saved XENO profile must not leak to another executor.
Settings.PerformanceMode = IsXeno

local Keybinds = {
    Enabled = "F1", ShowName = "F2", Aimlock = "F4", Fly = "F",
    AutoKill = "F3", Void = "T", ToggleUI = "RightControl", Unload = "End",
    AimHold = "MouseButton2",
    RapidFire = "F5", AutoReload = "F6",
    ReloadVoid = "F7",
    CombatMove = "F8",
    PerformanceMode = "F10",
}
local BindingOrder = { "Enabled", "ShowName", "Aimlock", "Fly", "AutoKill", "Void", "ToggleUI", "Unload", "AimHold", "RapidFire", "AutoReload", "ReloadVoid", "CombatMove", "PerformanceMode" }
local function validBinding(name)
    if name == "None" or name == "MouseButton2" or name == "MouseButton3" then return true end
    if type(name) ~= "string" or #name > 40 or name == "Unknown" or name == "Escape"
        or name == "Backspace" or name == "Delete" then return false end
    local ok, key = pcall(function() return Enum.KeyCode[name] end)
    return ok and key ~= nil
end
if type(SavedState.Keybinds) == "table" then
    for name in pairs(Keybinds) do
        if validBinding(SavedState.Keybinds[name]) then Keybinds[name] = SavedState.Keybinds[name] end
    end
end
local usedBindings = {}
for _, name in ipairs(BindingOrder) do
    local key = Keybinds[name]
    if key ~= "None" then
        if usedBindings[key] then Keybinds[name] = "None" else usedBindings[key] = true end
    end
end

local Theme = {
    Background = Color3.fromRGB(11, 11, 11),
    Surface = Color3.fromRGB(20, 20, 20),
    Hover = Color3.fromRGB(28, 28, 28),
    Border = Color3.fromRGB(56, 56, 56),
    Muted = Color3.fromRGB(165, 165, 165),
    Text = Color3.fromRGB(242, 242, 242),
}
local Color = Theme.Text
local Accent = Theme.Text
local Entries = {}
local Connections = {}
local Camera = workspace.CurrentCamera
local Unloaded = false
local Controller = {}
local Aiming = false
local AimTarget = nil
local DragInput = nil
local DragStart = nil
local PanelStart = nil
local AimStepName = "DersHood-Aimlock"
local Flight = nil
local FiringTool = nil
local NextShotAt = 0
local function firingInterval()
    return Settings.RapidFire and Settings.FireIntervalMs / 1000 or 0.1
end
local function nextShotDeadline(previous, now, interval)
    -- Keep the cadence across uneven frames, without replaying missed shots.
    if previous <= 0 or now - previous >= interval then return now + interval end
    return previous + interval
end
local ManualFire = { Held = false, NextShotAt = 0 }
local ApproachTarget = nil
local AutoTargetLock = nil
local NextApproachAt = 0
local ApproachPending = false
local ApproachCheckAt = 0
local ApproachPosition = nil
local CombatMovement = { Index = 0, NextAt = 0, ShotsSinceMove = 0, FiredOnce = false,
    Recover = false, RecoveryAttempts = 0, Interval = 0.1, LandingDelay = 0.05, Issue = "" }
local VoidCombat = { FeedbackWindow = 0.1, MaxExposure = 0.2, MinRetreat = 0.05 }
local AutoAimPart = nil
local AimPartHoldUntil = 0
local CombatProgress = {}
local AutoAimScreenReady = false
local RenderFrame = 0
local CameraAimCache = {}
local AimBindingCache = { Frame = -1, NextAt = 0, Ready = false }
local Perf = { DrawingWrites = 0, ESPUpdates = 0, BoundsBuilds = 0, BodyScans = 0,
    GeometryTransforms = 0, AimBindingReads = 0, CameraSolves = 0 }
local WeaponAimBindings = {}

local NextEquipAt = 0
local ReloadRequests = setmetatable({}, { __mode = "k" })
local ShotFeedback = setmetatable({}, { __mode = "k" })
local VoidState = nil
local ReloadRetreat = { Active = nil, Cancelled = setmetatable({}, { __mode = "k" }), Timeout = 15, LastIssue = "" }
local VoidWindowActive = true
local setVoid
local ToggleActions = {}
local BindingButtons = {}
local BindingPickActions = {}
local CapturingBinding = nil
local refreshVoidLabel
local RuntimeCounts = { AimReplies = 0, PositionReplies = 0, ShotAttempts = 0, ReloadAttempts = 0, EquipAttempts = 0, ApproachAttempts = 0,
    ManualShotAttempts = 0, ManualReloadRequests = 0, RepositionAttempts = 0,
    RetreatAttempts = 0, ShotFeedbackTimeouts = 0 }
local ToggleRefresh = {}

local function releaseGun()
    if FiringTool then
        local tool = FiringTool
        FiringTool = nil
        if tool.Parent then
            local ok, message = pcall(tool.Deactivate, tool)
            if not ok then
                warn("[Ders Hood] Weapon release failed: " .. tostring(message))
                return false
            end
        end
    end
    return true
end

local function connect(signal, callback)
    local connection = signal:Connect(callback)
    table.insert(Connections, connection)
    return connection
end

-- Website timings from app/globals.css. Quart.Out approximates its editorial curve.
local Motion = { Enter = 0.300, Exit = 0.155, Control = 0.180, PressScale = 0.975 }
local MotionTweens = {}
local function reducedMotion()
    local ok, enabled = pcall(function() return GuiService.ReducedMotionEnabled end)
    return ok and enabled == true
end
local function cancelMotion(object)
    local active = MotionTweens[object]
    if not active then return end
    MotionTweens[object] = nil
    active.connection:Disconnect()
    active.tween:Cancel()
end
local function animate(object, goals, duration, completed)
    cancelMotion(object)
    if Unloaded then return end
    if reducedMotion() then
        for property, value in pairs(goals) do object[property] = value end
        if completed then completed() end
        return
    end
    local tween = TweenService:Create(object,
        TweenInfo.new(duration, Enum.EasingStyle.Quart, Enum.EasingDirection.Out), goals)
    local active = { tween = tween, goals = goals, completed = completed }
    active.connection = tween.Completed:Connect(function(state)
        if MotionTweens[object] ~= active then return end
        MotionTweens[object] = nil
        active.connection:Disconnect()
        if state == Enum.PlaybackState.Completed and not Unloaded and completed then completed() end
    end)
    MotionTweens[object] = active
    tween:Play()
end
local ButtonMotion = {}
local function paintButton(button)
    local state = ButtonMotion[button]
    local background = state.background
    if state.hovered then
        background = background == Accent and Color3.fromRGB(255, 255, 255) or Theme.Hover
    end
    animate(button, { BackgroundColor3 = background, TextColor3 = state.text }, Motion.Control)
end
local function buttonColors(button, background, text)
    local state = ButtonMotion[button]
    state.background, state.text = background, text
    paintButton(button)
end
local function addButtonMotion(button)
    button.AutoButtonColor = false
    local scale = Instance.new("UIScale")
    scale.Name = "PressScale"
    scale.Scale = 1
    scale.Parent = button
    local state = { background = button.BackgroundColor3, text = button.TextColor3, scale = scale }
    ButtonMotion[button] = state
    local function release()
        animate(scale, { Scale = 1 }, Motion.Control)
    end
    connect(button.MouseEnter, function() state.hovered = true; paintButton(button) end)
    connect(button.MouseLeave, function() state.hovered = false; paintButton(button); release() end)
    connect(button.InputBegan, function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
            animate(scale, { Scale = reducedMotion() and 1 or Motion.PressScale }, Motion.Control)
        end
    end)
    connect(button.InputEnded, function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then release() end
    end)
    connect(UserInputService.WindowFocusReleased, function()
        state.hovered = false
        paintButton(button)
        release()
    end)
end

local function newDrawing(kind, properties)
    local object = Drawing.new(kind)
    for key, value in pairs(properties) do
        object[key] = value
    end
    return object
end

-- Same 12-edge box and front-of-camera checks as Soveresque's LineBox.
local EdgeMap = {
    {1, 2}, {2, 3}, {3, 4}, {4, 1},
    {5, 6}, {6, 7}, {7, 8}, {8, 5},
    {1, 5}, {2, 6}, {3, 7}, {4, 8},
}

local function createBox()
    local box = { Edges = {}, States = {}, Projected = {}, Hidden = true }
    for index = 1, 12 do
        box.Edges[index] = newDrawing("Line", {
            Transparency = 1,
            Thickness = 2,
            Color = Color,
            Visible = false,
        })
        box.States[index] = { Visible = false, Thickness = 2 }
    end

    function box:SetVisible(visible)
        if not visible and self.Hidden then return end
        for index, edge in ipairs(self.Edges) do
            local state = self.States[index]
            if state.Visible ~= visible then
                edge.Visible = visible
                state.Visible = visible
                Perf.DrawingWrites = Perf.DrawingWrites + 1
            end
        end
        self.Hidden = not visible
    end

    function box:Update(frame, size, distance)
        local x, y, z = size.X / 2, size.Y / 2, size.Z / 2
        if self.SizeX ~= size.X or self.SizeY ~= size.Y or self.SizeZ ~= size.Z then
        self.SizeX, self.SizeY, self.SizeZ = size.X, size.Y, size.Z
        self.Corners = {
            CFrame.new(-x, -y, -z), CFrame.new(x, -y, -z),
            CFrame.new(x, -y, z), CFrame.new(-x, -y, z),
            CFrame.new(-x, y, -z), CFrame.new(x, y, -z),
            CFrame.new(x, y, z), CFrame.new(-x, y, z),
        }
        end
        self.Hidden = false
        local projected = self.Projected
        for index, corner in ipairs(self.Corners) do
            projected[index] = Camera:WorldToViewportPoint((frame * corner).Position)
        end
        local thickness = math.clamp(2 + distance / 2000, 2, 4)
        for index, pair in ipairs(EdgeMap) do
            local first, second = projected[pair[1]], projected[pair[2]]
            local edge = self.Edges[index]
            local state = self.States[index]
            local x1, y1, x2, y2 = first.X, first.Y, second.X, second.Y
            if state.X1 ~= x1 or state.Y1 ~= y1 then
                edge.From = Vector2.new(x1, y1)
                state.X1, state.Y1 = x1, y1
                Perf.DrawingWrites = Perf.DrawingWrites + 1
            end
            if state.X2 ~= x2 or state.Y2 ~= y2 then
                edge.To = Vector2.new(x2, y2)
                state.X2, state.Y2 = x2, y2
                Perf.DrawingWrites = Perf.DrawingWrites + 1
            end
            if state.Thickness ~= thickness then
                edge.Thickness = thickness
                state.Thickness = thickness
                Perf.DrawingWrites = Perf.DrawingWrites + 1
            end
            local visible = first.Z > 0 and second.Z > 0
            if state.Visible ~= visible then
                edge.Visible = visible
                state.Visible = visible
                Perf.DrawingWrites = Perf.DrawingWrites + 1
            end
        end
    end

    function box:Remove()
        self:SetVisible(false)
        for _, edge in ipairs(self.Edges) do
            edge:Remove()
        end
    end

    return box
end

local function addPlayer(player)
    if player == LocalPlayer or Entries[player] then
        return
    end
    Entries[player] = {
        Box = createBox(),
        NameTag = newDrawing("Text", {
            Text = player.Name,
            Size = Settings.TextSize,
            Center = true,
            Outline = true,
            Color = Color,
            Transparency = 0.85,
            Visible = false,
        }),
        NameVisible = false,
    }
end

local function setNameVisible(entry, visible)
    if entry.NameVisible == visible then return end
    entry.NameTag.Visible = visible
    entry.NameVisible = visible
    Perf.DrawingWrites = Perf.DrawingWrites + 1
end
local function hideEntry(entry)
    entry.Box:SetVisible(false)
    setNameVisible(entry, false)
end
local function clearBodyCache(entry)
    if entry.BodyConnections then
        for _, connection in ipairs(entry.BodyConnections) do connection:Disconnect() end
    end
    entry.BodyConnections, entry.BodyCharacter, entry.BodyParts = nil, nil, nil
    entry.BodyDirty, entry.BodyEvents = nil, nil
end

local function removePlayer(player)
    local entry = Entries[player]
    if entry then
        clearBodyCache(entry)
        entry.Box:Remove()
        entry.NameTag:Remove()
        Entries[player] = nil
    end
end

local BodyPartNames = {
    Head = true, Torso = true, UpperTorso = true, LowerTorso = true,
    ["Left Arm"] = true, ["Right Arm"] = true, ["Left Leg"] = true, ["Right Leg"] = true,
    LeftUpperArm = true, LeftLowerArm = true, LeftHand = true,
    RightUpperArm = true, RightLowerArm = true, RightHand = true,
    LeftUpperLeg = true, LeftLowerLeg = true, LeftFoot = true,
    RightUpperLeg = true, RightLowerLeg = true, RightFoot = true,
}

local function bodyParts(character, entry)
    if not Settings.PerformanceMode then
        Perf.BodyScans = Perf.BodyScans + 1
        return character:GetChildren()
    end
    if entry.BodyCharacter ~= character then
        clearBodyCache(entry)
        entry.BodyCharacter, entry.BodyDirty = character, true
        if character.ChildAdded and character.ChildRemoved then
            local function changed(child)
                if child:IsA("BasePart") then entry.BodyDirty = true end
            end
            entry.BodyConnections = { character.ChildAdded:Connect(changed), character.ChildRemoved:Connect(changed) }
            entry.BodyEvents = true
        end
    end
    if not entry.BodyEvents then entry.BodyDirty = true end
    if entry.BodyDirty or not entry.BodyParts then
        local parts = {}
        Perf.BodyScans = Perf.BodyScans + 1
        for _, part in ipairs(character:GetChildren()) do
            if part:IsA("BasePart") then parts[#parts + 1] = part end
        end
        entry.BodyParts, entry.BodyDirty = parts, false
    end
    return entry.BodyParts
end
local function bodyBounds(character, root, entry)
    Perf.BoundsBuilds = Perf.BoundsBuilds + 1
    local minX, minY, minZ, maxX, maxY, maxZ = math.huge, math.huge, math.huge, -math.huge, -math.huge, -math.huge
    local inverse, count = root.CFrame:Inverse(), 0
    for _, part in ipairs(bodyParts(character, entry)) do
        if part.Parent == character and BodyPartNames[part.Name] and part:IsA("BasePart") then
            count = count + 1
            local half, relative = part.Size / 2, inverse * part.CFrame
            local point, right, up, look = relative.Position, relative.RightVector, relative.UpVector, relative.LookVector
            -- Exact oriented-box extents, without transforming eight corners per limb.
            local x = math.abs(right.X)*half.X + math.abs(up.X)*half.Y + math.abs(look.X)*half.Z
            local y = math.abs(right.Y)*half.X + math.abs(up.Y)*half.Y + math.abs(look.Y)*half.Z
            local z = math.abs(right.Z)*half.X + math.abs(up.Z)*half.Y + math.abs(look.Z)*half.Z
            minX, minY, minZ = math.min(minX,point.X-x), math.min(minY,point.Y-y), math.min(minZ,point.Z-z)
            maxX, maxY, maxZ = math.max(maxX,point.X+x), math.max(maxY,point.Y+y), math.max(maxZ,point.Z+z)
            Perf.GeometryTransforms = Perf.GeometryTransforms + 1
        end
    end
    if count == 0 then return Vector3.zero, Vector3.new(4, 6, 2) end
    return Vector3.new((minX+maxX)/2,(minY+maxY)/2,(minZ+maxZ)/2), Vector3.new(maxX-minX,maxY-minY,maxZ-minZ)
end

local function updatePlayer(player, entry)
    local character = player.Character
    if entry.BodyCharacter and (entry.BodyCharacter ~= character or not Settings.PerformanceMode) then clearBodyCache(entry) end
    if not Settings.Enabled or not Camera or not character or not character.Parent then
        hideEntry(entry)
        return
    end

    local head = character:FindFirstChild("Head")
    local root = character:FindFirstChild("HumanoidRootPart")
    local humanoid = character:FindFirstChildOfClass("Humanoid")
    if not head or not head:IsA("BasePart") or not root or not root:IsA("BasePart")
        or (humanoid and humanoid.Health <= 0) then
        hideEntry(entry)
        return
    end

    local distance = (Camera.CFrame.Position - head.Position).Magnitude
    if distance > Settings.MaxDistance then hideEntry(entry); return end
    local position, onScreen = Camera:WorldToViewportPoint(head.Position)
    if position.Z <= 0 or not onScreen then
        hideEntry(entry)
        return
    end

    local center, size = bodyBounds(character, root, entry)
    local frame = root.CFrame * CFrame.new(center)
    entry.Box:Update(frame, size, distance)
    setNameVisible(entry, Settings.ShowName)
    if Settings.ShowName then
        local upper = Camera:WorldToViewportPoint(
            (root.CFrame * CFrame.new(0, head.Size.Y + root.Size.Y, 0)).Position
        )
        if not entry.NameHeight then
            local height = entry.NameTag.TextBounds.Y
            if height > 0 then entry.NameHeight = height end
        end
        local x, y = upper.X, upper.Y - (entry.NameHeight or 0)
        if entry.NameX ~= x or entry.NameY ~= y then
            entry.NameTag.Position = Vector2.new(x, y)
            entry.NameX, entry.NameY = x, y
            Perf.DrawingWrites = Perf.DrawingWrites + 1
        end
    end
end

-- As in Soveresque's aimbot, keep a valid target until it leaves the screen.
local function getAimHead(player)
    if not player or not Entries[player] then
        return nil
    end
    local character = player.Character
    if not character or not character.Parent then
        return nil
    end
    local head = character:FindFirstChild("Head")
    local humanoid = character:FindFirstChildOfClass("Humanoid")
    if not head or not head:IsA("BasePart") or not humanoid or humanoid.Health <= 0 then
        return nil
    end
    local distance = (Camera.CFrame.Position - head.Position).Magnitude
    local position, onScreen = Camera:WorldToViewportPoint(head.Position)
    if distance <= 0.001 or distance > Settings.MaxDistance or position.Z <= 0 or not onScreen then
        return nil
    end
    return head, position
end

local function selectAimTarget()
    local inset = GuiService:GetGuiInset()
    local mouse = UserInputService:GetMouseLocation() - inset
    local closest = Settings.AimRadius
    local target = nil
    for player in pairs(Entries) do
        local head, position = getAimHead(player)
        if head then
            local distance = (Vector2.new(position.X, position.Y) - mouse).Magnitude
            if distance <= closest then
                closest = distance
                target = player
            end
        end
    end
    return target
end

-- Embedded flight core; the character provider also supports the local void avatar.
local function createFlyModule(disableHotkeys, getCharacter)
    -- Standalone Ders Hood flight test. Starts OFF. No Drawing API required.
    -- F: toggle | WASD: camera-relative move | Space/Ctrl: up/down
    -- PageUp/PageDown: speed +/-10 | End: unload
    -- Uses Soveresque.lua's LinearVelocity + AlignOrientation approach.
    
    local Players = game:GetService("Players")
    local RunService = game:GetService("RunService")
    local Input = game:GetService("UserInputService")
    local Player = Players.LocalPlayer
    assert(Player, "Ders Hood Fly must run on the client")
    
    if shared.DersHoodFly then shared.DersHoodFly.Unload() end
    
    local Speed = 50
    local Active = false
    local Unloaded = false
    local Humanoid, Root, Attachment, Velocity, Orientation
    local SavedAutoRotate, SavedPlatformStand
    local LastPosition = nil
    local Connections = {}
    local Controller = {}
    
    local function connect(event, callback)
        table.insert(Connections, event:Connect(callback))
    end
    
    local function stop()
        local wasActive = Active
        Active = false
        LastPosition = nil
        for _, object in pairs({ Velocity, Orientation, Attachment }) do
            object:Destroy()
        end
        Velocity, Orientation, Attachment = nil, nil, nil
        if Humanoid and Humanoid.Parent then
            Humanoid.AutoRotate = SavedAutoRotate
            Humanoid.PlatformStand = SavedPlatformStand
            if Humanoid.Health > 0 and not SavedPlatformStand then
                Humanoid:ChangeState(Enum.HumanoidStateType.GettingUp)
            end
        end
        if wasActive and Root and Root.Parent then
            Root.AssemblyLinearVelocity = Vector3.zero
            Root.AssemblyAngularVelocity = Vector3.zero
        end
        Humanoid, Root = nil, nil
        if wasActive then
            print("[Ders Hood Fly] OFF")
            if Controller.OnChanged then Controller.OnChanged(false, Speed) end
        end
    end
    
    local function start()
        local character = getCharacter and getCharacter() or Player.Character
        local humanoid = character and character:FindFirstChildOfClass("Humanoid")
        local root = character and character:FindFirstChild("HumanoidRootPart")
        if not humanoid or humanoid.Health <= 0 or not root or not root:IsA("BasePart") or root.Anchored then
            warn("[Ders Hood Fly] Character is not ready; try F again after spawning")
            return
        end
        if root.AssemblyMass <= 0 or root.AssemblyMass == math.huge then
            warn("[Ders Hood Fly] Character assembly is not movable")
            return
        end
    
        Humanoid, Root = humanoid, root
        SavedAutoRotate, SavedPlatformStand = humanoid.AutoRotate, humanoid.PlatformStand
        Attachment = Instance.new("Attachment")
        Attachment.Name = "DersHoodFlyAttachment"
        Attachment.Parent = root
    
        Velocity = Instance.new("LinearVelocity")
        Velocity.Name = "DersHoodFlyVelocity"
        Velocity.Attachment0 = Attachment
        Velocity.RelativeTo = Enum.ActuatorRelativeTo.World
        Velocity.VelocityConstraintMode = Enum.VelocityConstraintMode.Vector
        Velocity.ForceLimitsEnabled = true
        Velocity.ForceLimitMode = Enum.ForceLimitMode.Magnitude
        Velocity.MaxForce = root.AssemblyMass * (workspace.Gravity + 250)
        Velocity.VectorVelocity = Vector3.zero
        Velocity.Parent = root
    
        Orientation = Instance.new("AlignOrientation")
        Orientation.Name = "DersHoodFlyOrientation"
        Orientation.Attachment0 = Attachment
        Orientation.Mode = Enum.OrientationAlignmentMode.OneAttachment
        Orientation.RigidityEnabled = false
        Orientation.Responsiveness = 15
        Orientation.MaxTorque = root.AssemblyMass * 10000
        Orientation.MaxAngularVelocity = math.rad(180)
        Orientation.CFrame = root.CFrame.Rotation
        Orientation.Parent = root
    
        humanoid.AutoRotate = false
        humanoid.PlatformStand = true
        humanoid:ChangeState(Enum.HumanoidStateType.Physics)
        Active = true
        LastPosition = root.Position
        print("[Ders Hood Fly] ON | speed " .. Speed)
        if Controller.OnChanged then Controller.OnChanged(true, Speed) end
    end
    
    function Controller.SetEnabled(enabled)
        if Unloaded then return false end
        if enabled and not Active then start() elseif not enabled and Active then stop() end
        return Active
    end
    
    function Controller.SetSpeed(value)
        if Unloaded or type(value) ~= "number" or value ~= value or value < 10 or value > MaxFlySpeed then
            return false
        end
        Speed = value
        if Controller.OnChanged then Controller.OnChanged(Active, Speed) end
        return true
    end
    
    function Controller.Unload()
        if Unloaded then return end
        Unloaded = true
        stop()
        for _, connection in ipairs(Connections) do connection:Disconnect() end
        if shared.DersHoodFly == Controller then shared.DersHoodFly = nil end
        print("[Ders Hood Fly] Unloaded")
        if Controller.OnUnload then Controller.OnUnload() end
    end
    
    connect(Input.InputBegan, function(input, processed)
        if disableHotkeys then return end
        if input.KeyCode == Enum.KeyCode.End then
            Controller.Unload()
            return
        end
        if processed or Input:GetFocusedTextBox() then return end
        if input.KeyCode == Enum.KeyCode.F then
            Controller.SetEnabled(not Active)
        elseif input.KeyCode == Enum.KeyCode.PageUp or input.KeyCode == Enum.KeyCode.PageDown then
            Controller.SetSpeed(math.clamp(Speed + (input.KeyCode == Enum.KeyCode.PageUp and 10 or -10), 10, MaxFlySpeed))
            print("[Ders Hood Fly] Speed " .. Speed)
        end
    end)
    
    connect(RunService.PreSimulation, function()
        if not Active then return end
        if not Root.Parent or not Humanoid.Parent or Humanoid.Health <= 0
            or (getCharacter and getCharacter() or Player.Character) ~= Humanoid.Parent then
            stop()
            return
        end
        if Root.Anchored then
            stop()
            return
        end
        -- Recalculate when equipped tools or gravity change the required force.
        local mass = Root.AssemblyMass
        if mass <= 0 or mass == math.huge then
            stop()
            return
        end
        Velocity.MaxForce = mass * (workspace.Gravity + 250)
        Orientation.MaxTorque = mass * 10000
        local camera = workspace.CurrentCamera
        if not camera or Input:GetFocusedTextBox() or (Controller.CanMove and not Controller.CanMove()) then
            Velocity.VectorVelocity = Vector3.zero
            return
        end
        local function key(code) return Input:IsKeyDown(code) and 1 or 0 end
        local direction = camera.CFrame.LookVector * (key(Enum.KeyCode.W) - key(Enum.KeyCode.S))
            + camera.CFrame.RightVector * (key(Enum.KeyCode.D) - key(Enum.KeyCode.A))
            + Vector3.new(0, key(Enum.KeyCode.Space) - key(Enum.KeyCode.LeftControl), 0)
        if direction.Magnitude > 1 then direction = direction.Unit end
        Velocity.VectorVelocity = direction * Speed
        local look = camera.CFrame.LookVector
        local facing = Vector3.new(look.X, 0, look.Z)
        if facing.Magnitude > 0.001 then
            Orientation.CFrame = CFrame.lookAt(Vector3.zero, facing.Unit)
        end
    end)
    
    connect(RunService.PostSimulation, function(dt)
        if not Active or not Root.Parent then return end
        local position = Root.Position
        if LastPosition then
            local distance = (position - LastPosition).Magnitude
            -- Diagnostic heuristic, not a claim about the game's server limits.
            local expected = math.max(30, Speed * math.max(dt, 0) * 3 + 10)
            if distance > expected then
                warn(string.format(
                    "[Ders Hood Fly] Position jump %.1f studs in %.3fs at speed %.1f; possible correction/teleport. Flight stopped.",
                    distance, dt, Speed
                ))
                stop()
                return
            end
        end
        LastPosition = position
    end)
    
    connect(Player.CharacterRemoving, stop)
    connect(Input.WindowFocusReleased, stop)
    shared.DersHoodFly = Controller
    print("[Ders Hood Fly] Loaded | F toggle | WASD | Space/Ctrl | PgUp/PgDn speed | End unload")
    return Controller
end

-- These callbacks are confirmed by Ders Hood's supplied Framework source.
-- Reading an existing callback requires executor support; never overwrite an
-- unknown handler when that support is absent.
local function resolveAutoKillTarget()
    local query = Settings.AutoKillTarget:lower()
    if query == "" then return nil end
    if Settings.AutoKill and AutoTargetLock and AutoTargetLock.Query == query then
        if Entries[AutoTargetLock.Player] then return AutoTargetLock.Player end
        return nil, "Locked target left the server"
    end
    local match = nil
    local count = 0
    for player in pairs(Entries) do
        local name = player.Name:lower()
        if name == query then return player end
        if name:sub(1, #query) == query then
            match = player
            count = count + 1
        end
    end
    if count == 1 then return match end
    if count > 1 then return nil, "Name matches " .. count .. " players; type more" end
    return nil
end

local function characterFlag(character, name)
    local effects = character and character:FindFirstChild("BodyEffects")
    local value = effects and effects:FindFirstChild(name)
    return value and value.Value == true
end

local function targetUnavailable(character)
    return characterFlag(character, "K.O") or characterFlag(character, "Dead")
end

local function autoAimPosition(allowPending)
    if not Settings.AutoKill or (ApproachPending and not allowPending) or not AutoAimPart or not AutoAimPart.Parent then return nil end
    local target = AutoAimPart.Parent
    local selected = resolveAutoKillTarget()
    if not selected or selected.Character ~= target then return nil end
    local humanoid = target:FindFirstChildOfClass("Humanoid")
    local targetRoot = target:FindFirstChild("HumanoidRootPart")
    local ownCharacter = LocalPlayer.Character
    local ownHumanoid = ownCharacter and ownCharacter:FindFirstChildOfClass("Humanoid")
    local ownRoot = ownCharacter and ownCharacter:FindFirstChild("HumanoidRootPart")
    if target ~= ApproachTarget or targetUnavailable(target) or targetUnavailable(ownCharacter)
        or characterFlag(ownCharacter, "Cuff") or characterFlag(ownCharacter, "Attacking")
        or not humanoid or humanoid.Health <= 0
        or not ownHumanoid or ownHumanoid.Health <= 0 or not ownRoot or not targetRoot
        or (ownRoot.Position - targetRoot.Position).Magnitude > 12
        or target:FindFirstChildOfClass("ForceField")
        or UserInputService:GetFocusedTextBox() or GuiService.MenuIsOpen then return nil end
    return AutoAimPart.Position
end

local function lockAutoKillCamera(allowPending)
    AutoAimScreenReady = false
    local position = autoAimPosition(allowPending)
    local camera = workspace.CurrentCamera
    if not position or not camera then return false end
    local pointer = UserInputService:GetMouseLocation() - GuiService:GetGuiInset()
    local viewport = camera.ViewportSize
    if not isFinite(pointer.X) or not isFinite(pointer.Y)
        or pointer.X < 0 or pointer.Y < 0 or pointer.X >= viewport.X or pointer.Y >= viewport.Y then return false end
    if CameraAimCache.Frame == RenderFrame and CameraAimCache.Camera == camera
        and CameraAimCache.Position == position and CameraAimCache.X == pointer.X and CameraAimCache.Y == pointer.Y
        and CameraAimCache.Width == viewport.X and CameraAimCache.Height == viewport.Y
        and CameraAimCache.FOV == camera.FieldOfView and CameraAimCache.Output == camera.CFrame then
        AutoAimScreenReady = CameraAimCache.Ready
        return AutoAimScreenReady
    end
    local origin = camera.CFrame.Position
    if (position - origin).Magnitude < 0.001 then return false end
    -- Solve yaw and pitch for the cursor ray while keeping the horizon level.
    local ray = camera:ViewportPointToRay(pointer.X, pointer.Y)
    local localRay = camera.CFrame:VectorToObjectSpace(ray.Direction)
    if localRay.Magnitude < 0.001 then return false end
    localRay = localRay.Unit
    local direction = (position - origin).Unit
    local verticalReach = math.sqrt(localRay.Y * localRay.Y + localRay.Z * localRay.Z)
    if verticalReach < 0.001 or math.abs(direction.Y) > verticalReach then return false end
    local pitch = math.asin(math.clamp(direction.Y / verticalReach, -1, 1))
        - math.atan2(localRay.Y, -localRay.Z)
    local sinePitch, cosinePitch = math.sin(pitch), math.cos(pitch)
    if cosinePitch <= 0.001 then return false end -- Pause rather than flip the view upside down.
    Perf.CameraSolves = Perf.CameraSolves + 1
    local pitchedZ = localRay.Y * sinePitch + localRay.Z * cosinePitch
    local yaw = math.atan2(direction.Z, direction.X) - math.atan2(pitchedZ, localRay.X)
    local sineYaw, cosineYaw = math.sin(yaw), math.cos(yaw)
    local right = Vector3.new(cosineYaw, 0, sineYaw)
    local up = Vector3.new(-sineYaw * sinePitch, cosinePitch, cosineYaw * sinePitch)
    local back = Vector3.new(-sineYaw * cosinePitch, -sinePitch, cosineYaw * cosinePitch)
    camera.CFrame = CFrame.fromMatrix(origin, right, up, back)
    local projected, onScreen = camera:WorldToViewportPoint(position)
    AutoAimScreenReady = onScreen and projected.Z > 0
        and (Vector2.new(projected.X, projected.Y) - pointer).Magnitude <= 2
    CameraAimCache = { Frame = RenderFrame, Camera = camera, Position = position, X = pointer.X, Y = pointer.Y,
        Width = viewport.X, Height = viewport.Y, FOV = camera.FieldOfView, Output = camera.CFrame, Ready = AutoAimScreenReady }
    return AutoAimScreenReady
end

local function bindWeaponAim(remote, supportsDirection)
    if not remote or not remote:IsA("RemoteFunction") or type(getcallbackvalue) ~= "function" then return false end
    Perf.AimBindingReads = Perf.AimBindingReads + 1
    local ok, original = pcall(getcallbackvalue, remote, "OnClientInvoke")
    if not ok or type(original) ~= "function" then return false end
    local previous = WeaponAimBindings[remote]
    if previous and original == previous.wrapper then return true end
    local wrapper = function(action, ...)
        -- Delegate first to preserve the Framework's animations and other work.
        local results = table.pack(original(action, ...))
        local position = autoAimPosition()
        if position and action == "MOUSEPOS" then
            RuntimeCounts.PositionReplies = RuntimeCounts.PositionReplies + 1
            return position
        end
        if position and supportsDirection and action == "Aim" and typeof(results[1]) == "Vector3" then
            local origin = ...
            if typeof(origin) == "Vector3" and (position - origin).Magnitude > 0.001 then
                RuntimeCounts.AimReplies = RuntimeCounts.AimReplies + 1
                return (position - origin).Unit
            end
        end
        return table.unpack(results, 1, results.n)
    end
    remote.OnClientInvoke = wrapper
    WeaponAimBindings[remote] = { original = original, wrapper = wrapper }
    return true
end

local function installWeaponAim(force)
    local now = os.clock()
    if AimBindingCache.Frame == RenderFrame or (not force and now < AimBindingCache.NextAt) then
        return AimBindingCache.Ready, "callback aim"
    end
    local folder = ReplicatedStorage:FindFirstChild("RemoteFunction")
    local main = folder and folder:FindFirstChild("RemoteFunction")
    local remotes = ReplicatedStorage:FindFirstChild("MainRemotes")
    local position = remotes and remotes:FindFirstChild("InvokeServer")
    local directionBound = bindWeaponAim(main, true)
    bindWeaponAim(position, false)
    AimBindingCache.Frame = RenderFrame
    AimBindingCache.NextAt = now + (Settings.PerformanceMode and 0.25 or 0)
    AimBindingCache.Ready = directionBound

    return directionBound, "callback aim"
end

local function restoreWeaponAim()
    for remote, binding in pairs(WeaponAimBindings) do
        local ok, current = pcall(getcallbackvalue, remote, "OnClientInvoke")
        if ok and current == binding.wrapper then remote.OnClientInvoke = binding.original end
    end
    WeaponAimBindings = {}
    AutoAimPart = nil

end

local Gui = Instance.new("ScreenGui")
Gui.Name = "DersHood"
Gui.ResetOnSpawn = false
Gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
Gui.DisplayOrder = 100

local Panel = Instance.new("Frame")
Panel.Name = "DersHoodControls"
Panel.Size = UDim2.fromOffset(250, 246)
Panel.Position = UDim2.fromOffset(12, 54)
Panel.Visible = true
Panel.BackgroundColor3 = Theme.Background
Panel.BackgroundTransparency = 1
Panel.BorderSizePixel = 0
Panel.Parent = Gui
local PanelVisual = Instance.new("CanvasGroup")
PanelVisual.Name = "PanelVisual"
PanelVisual.Size = UDim2.new(1, 0, 1, 0)
PanelVisual.Position = UDim2.fromOffset(0, 0)
PanelVisual.BackgroundColor3 = Theme.Background
PanelVisual.BorderSizePixel = 0
PanelVisual.GroupTransparency = 0
PanelVisual.Parent = Panel
Instance.new("UICorner", PanelVisual).CornerRadius = UDim.new(0, 4)

local function outline(control)
    local stroke = Instance.new("UIStroke")
    stroke.Color = Theme.Border
    stroke.Thickness = 1
    stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
    stroke.Parent = control
end
outline(PanelVisual)

local Title = Instance.new("TextLabel")
Title.Name = "DragHandle"
Title.Active = true
Title.Size = UDim2.new(1, -24, 0, 32)
Title.Position = UDim2.fromOffset(12, 6)
Title.BackgroundTransparency = 1
Title.Text = ""
Title.TextColor3 = Color
Title.Font = Enum.Font.GothamSemibold
Title.TextSize = 16
Title.TextXAlignment = Enum.TextXAlignment.Left
Title.Parent = PanelVisual
-- Scanline spans from the website's public/soveresque-mark.svg (568-square viewBox).
-- Embedded geometry keeps the logo available without asset uploads or network requests.
local LogoSpans = { {10,0,7}, {10,1,8}, {11,2,7}, {12,3,7}, {14,4,5}, {15,5,5}, {3,5,11}, {24,5,1}, {15,6,5}, {2,6,11}, {24,6,2}, {16,7,5}, {2,7,11}, {23,7,3}, {16,8,6}, {1,8,11}, {23,8,4}, {17,9,5}, {1,9,4}, {23,9,4}, {0,10,4}, {23,10,5}, {5,10,2}, {22,11,5}, {5,11,2}, {22,12,5}, {4,12,4}, {21,13,5}, {3,13,5}, {20,14,6}, {3,14,5}, {20,15,5}, {2,15,5}, {20,16,4}, {2,16,5}, {21,17,3}, {1,17,5}, {21,18,2}, {1,18,4}, {24,18,4}, {1,19,4}, {23,19,4}, {6,19,5}, {1,20,4}, {16,20,11}, {6,20,6}, {2,21,3}, {15,21,11}, {7,21,5}, {3,22,1}, {14,22,11}, {8,22,5}, {3,23,1}, {14,23,10}, {8,23,6}, {9,24,5}, {9,25,8}, {10,26,7}, {11,27,7} }
local BrandMark = Instance.new("Frame")
BrandMark.Name = "BrandMark"
BrandMark.Size = UDim2.fromOffset(28, 28)
BrandMark.Position = UDim2.fromOffset(0, 2)
BrandMark.BackgroundTransparency = 1
BrandMark.Parent = Title
for _, span in ipairs(LogoSpans) do
    local strip = Instance.new("Frame")
    strip.Name = "LogoStrip"
    strip.Position = UDim2.fromOffset(span[1], span[2])
    strip.Size = UDim2.fromOffset(span[3], 1)
    strip.BackgroundColor3 = Theme.Text
    strip.BorderSizePixel = 0
    strip.Parent = BrandMark
end
local BrandName = Instance.new("TextLabel")
BrandName.Name = "BrandName"
BrandName.Size = UDim2.new(1, -38, 1, 0)
BrandName.Position = UDim2.fromOffset(38, 0)
BrandName.BackgroundTransparency = 1
BrandName.Text = "Soveresque"
BrandName.TextColor3 = Theme.Text
BrandName.Font = Enum.Font.GothamSemibold
BrandName.TextSize = 18
BrandName.TextXAlignment = Enum.TextXAlignment.Left
BrandName.Parent = Title

local HeaderRule = Instance.new("Frame")
HeaderRule.Name = "HeaderRule"
HeaderRule.Size = UDim2.new(1, -24, 0, 1)
HeaderRule.Position = UDim2.fromOffset(12, 37)
HeaderRule.BackgroundColor3 = Theme.Border
HeaderRule.BorderSizePixel = 0
HeaderRule.Parent = PanelVisual

local Content = Instance.new("ScrollingFrame")
Content.Name = "FeatureControls"
Content.Position = UDim2.fromOffset(0, 38)
Content.Size = UDim2.new(1, 0, 1, -38)
Content.CanvasSize = UDim2.fromOffset(0, 864)
Content.ScrollBarThickness = 4
Content.ScrollBarImageColor3 = Theme.Muted
Content.BackgroundTransparency = 1
Content.BorderSizePixel = 0
Content.Active = true
Content.Parent = PanelVisual

local VisibilityButton = Instance.new("TextButton")
VisibilityButton.Name = "ToggleUI"
VisibilityButton.Size = UDim2.fromOffset(118, 32)
VisibilityButton.Position = UDim2.fromOffset(12, 12)
VisibilityButton.BackgroundColor3 = Accent
VisibilityButton.BorderSizePixel = 0
VisibilityButton.Text = "Hide Ders Hood UI"
VisibilityButton.TextColor3 = Theme.Background
VisibilityButton.Font = Enum.Font.GothamSemibold
VisibilityButton.TextSize = 14
VisibilityButton.ZIndex = 10
VisibilityButton.Parent = Gui
Instance.new("UICorner", VisibilityButton).CornerRadius = UDim.new(0, 4)
addButtonMotion(VisibilityButton)

local function clampPanelPosition(position)
    local x, y = position.X.Offset, position.Y.Offset
    local camera = workspace.CurrentCamera
    if camera then
        local topLeft, bottomRight = GuiService:GetGuiInset()
        local viewport = camera.ViewportSize - topLeft - bottomRight
        x = math.clamp(x, 0, math.max(0, viewport.X - Panel.Size.X.Offset))
        y = math.clamp(y, 0, math.max(0, viewport.Y - Panel.Size.Y.Offset))
    end
    return UDim2.fromOffset(x, y)
end

local savedPosition = SavedState.PanelPosition
if type(savedPosition) == "table" and isFinite(savedPosition.X) and isFinite(savedPosition.Y)
    and savedPosition.X >= 0 and savedPosition.Y >= 0 then
    Panel.Position = clampPanelPosition(UDim2.fromOffset(savedPosition.X, savedPosition.Y))
end
local PositionNeedsClamp = workspace.CurrentCamera == nil
if type(SavedState.PanelVisible) == "boolean" then
    Panel.Visible = SavedState.PanelVisible
    VisibilityButton.Text = Panel.Visible and "Hide Ders Hood UI" or "Show Ders Hood UI"
end
local PanelShown = Panel.Visible
local function revealPanel()
    if not Panel.Visible then
        PanelVisual.GroupTransparency = 1
        PanelVisual.Position = UDim2.fromOffset(0, reducedMotion() and 0 or 7)
    end
    Panel.Visible = true
    animate(PanelVisual, { GroupTransparency = 0, Position = UDim2.fromOffset(0, 0) }, Motion.Enter)
end
local hasMotionSignal, motionSignal = pcall(function()
    return GuiService:GetPropertyChangedSignal("ReducedMotionEnabled")
end)
if hasMotionSignal then
    connect(motionSignal, function()
        if not reducedMotion() then return end
        local pending = {}
        for object, active in pairs(MotionTweens) do
            table.insert(pending, { object = object, active = active })
        end
        for _, item in ipairs(pending) do
            cancelMotion(item.object)
            for property, value in pairs(item.active.goals) do item.object[property] = value end
            if item.active.completed then item.active.completed() end
        end
        PanelVisual.Position = UDim2.fromOffset(0, 0)
        for _, state in pairs(ButtonMotion) do state.scale.Scale = 1 end
    end)
end

local function saveState()
    if not CanPersist then
        return
    end
    local snapshot = {}
    for key, value in pairs(Settings) do
        snapshot[key] = value
    end
    snapshot.Fly = false
    snapshot.AutoKill = false
    local ok = pcall(function()
        writefile(SettingsFile, HttpService:JSONEncode({
            Version = 1,
            Settings = snapshot,
            Keybinds = Keybinds,
            PanelPosition = { X = Panel.Position.X.Offset, Y = Panel.Position.Y.Offset },
            PanelVisible = PanelShown,
        }))
    end)
    if not ok then
        warnPersistence("save failed; changes remain active for this run")
    end
end

local function stopDrag()
    if DragInput then
        saveState()
    end
    DragInput = nil
    DragStart = nil
    PanelStart = nil
end

ToggleActions.ToggleUI = function()
    PanelShown = not PanelShown
    VisibilityButton.Text = PanelShown and "Hide Ders Hood UI" or "Show Ders Hood UI"
    if PanelShown then
        revealPanel()
    else
        animate(PanelVisual, {
            GroupTransparency = 1, Position = UDim2.fromOffset(0, reducedMotion() and 0 or -4),
        }, Motion.Exit, function() if not PanelShown then Panel.Visible = false end end)
    end
    stopDrag()
    saveState()
end
connect(VisibilityButton.Activated, ToggleActions.ToggleUI)

connect(Title.InputBegan, function(input)
    if not PanelShown or DragInput or (input.UserInputType ~= Enum.UserInputType.MouseButton1
        and input.UserInputType ~= Enum.UserInputType.Touch) then
        return
    end
    DragInput = input
    DragStart = Vector2.new(input.Position.X, input.Position.Y)
    PanelStart = Panel.Position
end)

connect(UserInputService.InputChanged, function(input)
    if not DragInput or not PanelShown then
        return
    end
    local mouseDrag = DragInput.UserInputType == Enum.UserInputType.MouseButton1
    if (mouseDrag and input.UserInputType ~= Enum.UserInputType.MouseMovement)
        or (not mouseDrag and input ~= DragInput) then
        return
    end
    local delta = Vector2.new(input.Position.X, input.Position.Y) - DragStart
    local x, y = PanelStart.X.Offset + delta.X, PanelStart.Y.Offset + delta.Y
    Panel.Position = clampPanelPosition(UDim2.fromOffset(x, y))
end)

local function createButton(name, text, y)
    local button = Instance.new("TextButton")
    button.Name = name
    button.Size = UDim2.new(1, -24, 0, 34)
    button.Position = UDim2.fromOffset(12, y - 38)
    button.BackgroundColor3 = Theme.Surface
    button.BorderSizePixel = 0
    button.Text = text
    button.TextColor3 = Color
    button.Font = Enum.Font.GothamSemibold
    button.TextSize = 14
    button.Parent = Content
    Instance.new("UICorner", button).CornerRadius = UDim.new(0, 4)
    outline(button)
    addButtonMotion(button)
    return button
end

local function bindingText(name)
    return ({ MouseButton2 = "RMB", MouseButton3 = "MMB", None = "None" })[Keybinds[name]] or Keybinds[name]
end
local function cancelBindingCapture()
    if CapturingBinding then
        BindingButtons[CapturingBinding].Text = bindingText(CapturingBinding)
        CapturingBinding = nil
    end
end
local function addBindingPicker(name, row, y)
    row.Size = UDim2.fromOffset(154, 34)
    row.TextSize = 12
    local button = createButton(name .. "Keybind", bindingText(name), y)
    button.Size = UDim2.fromOffset(64, 34)
    button.Position = UDim2.fromOffset(174, y - 38)
    button.TextSize = 11
    buttonColors(button, Theme.Background, Theme.Muted)
    BindingButtons[name] = button
    local function capture()
        cancelBindingCapture()
        CapturingBinding = name
        ManualFire.Held = false
        Aiming = false
        AimTarget = nil
        releaseGun()
        button.Text = "Press key"
    end
    BindingPickActions[name] = capture
    connect(button.Activated, capture)
end

local function createToggle(key, label, y)
    local button = createButton(key .. "Toggle", "", y)
    local function refresh()
        local text = key == "Fly" and ("Fly (" .. bindingText("Fly") .. ")") or label
        button.Text = text .. ": " .. (Settings[key] and "ON" or "OFF")
        buttonColors(button, Settings[key] and Accent or Theme.Surface,
            Settings[key] and Theme.Background or Theme.Text)
    end
    ToggleRefresh[key] = refresh
    local function toggle()
        Settings[key] = not Settings[key]
        refresh()
        if key == "Aimlock" then
            Aiming = false
            AimTarget = nil
        elseif key == "RapidFire" then
            ManualFire.Held = false
            ManualFire.NextShotAt = 0
            releaseGun()
        elseif key == "Fly" then
            Settings.Fly = Flight.SetEnabled(Settings.Fly)
            refresh()
        elseif key == "AutoKill" then
            if Settings.AutoKill then ShotFeedback = setmetatable({}, { __mode = "k" }) end
            if Settings.AutoKill then CombatProgress = {}; AimPartHoldUntil = 0 end
            CombatMovement.Index, CombatMovement.NextAt, CombatMovement.ShotsSinceMove = 0, 0, 0
            CombatMovement.FiredOnce = false
            CombatMovement.Recover, CombatMovement.RecoveryAttempts = false, 0
            CombatMovement.Issue = ""
            AutoTargetLock = nil
            AutoAimPart = nil
            releaseGun()
            NextShotAt = 0
            ApproachTarget = nil
            NextApproachAt = 0
            ApproachPending = false
            if Settings.AutoKill and not VoidState then Flight.SetEnabled(false) end
        end
        -- Apply OFF immediately, even when the game has paused frame updates.
        for _, entry in pairs(Entries) do
            if not Settings.Enabled then
                hideEntry(entry)
            elseif not Settings.ShowName then
                setNameVisible(entry, false)
            end
        end
        saveState()
    end
    ToggleActions[key] = toggle
    connect(button.Activated, toggle)
    refresh()
    addBindingPicker(key, button, y)
end

createToggle("Enabled", "Player ESP", 42)
createToggle("ShowName", "Show Names", 84)
createToggle("Aimlock", "Aimlock", 126)

local AimStatus = Instance.new("TextLabel")
AimStatus.Name = "AimStatus"
AimStatus.Size = UDim2.new(1, -24, 0, 22)
AimStatus.Position = UDim2.fromOffset(12, 128)
AimStatus.BackgroundTransparency = 1
AimStatus.Text = "Hold " .. bindingText("AimHold") .. " to aim | inactive"
AimStatus.TextColor3 = Theme.Muted
AimStatus.Font = Enum.Font.GothamSemibold
AimStatus.TextSize = 12
AimStatus.Parent = Content

createToggle("Fly", "Fly (F)", 198)
local SlowerButton = createButton("FlySlower", "-", 240)
SlowerButton.Size = UDim2.fromOffset(34, 34)
local FasterButton = createButton("FlyFaster", "+", 240)
FasterButton.Size = UDim2.fromOffset(34, 34)
FasterButton.Position = UDim2.fromOffset(204, 202)

local SpeedInput = Instance.new("TextBox")
SpeedInput.Name = "FlySpeedInput"
SpeedInput.Size = UDim2.fromOffset(138, 34)
SpeedInput.Position = UDim2.fromOffset(56, 202)
SpeedInput.BackgroundColor3 = Theme.Surface
SpeedInput.BorderSizePixel = 0
SpeedInput.PlaceholderColor3 = Theme.Muted
SpeedInput.TextColor3 = Color
SpeedInput.TextSize = 14
SpeedInput.Font = Enum.Font.GothamSemibold
SpeedInput.ClearTextOnFocus = false
SpeedInput.Text = tostring(Settings.FlySpeed)
SpeedInput.PlaceholderText = "Fly speed: 10-" .. MaxFlySpeed
SpeedInput.Parent = Content
Instance.new("UICorner", SpeedInput).CornerRadius = UDim.new(0, 4)
outline(SpeedInput)

local TargetInput = Instance.new("TextBox")
TargetInput.Name = "AutoKillTargetInput"
TargetInput.Size = UDim2.new(1, -24, 0, 34)
TargetInput.Position = UDim2.fromOffset(12, 244)
TargetInput.BackgroundColor3 = Theme.Surface
TargetInput.BorderSizePixel = 0
TargetInput.PlaceholderColor3 = Theme.Muted
TargetInput.TextColor3 = Color
TargetInput.TextSize = 14
TargetInput.Font = Enum.Font.GothamSemibold
TargetInput.ClearTextOnFocus = false
TargetInput.Text = Settings.AutoKillTarget
TargetInput.PlaceholderText = "Username or unique prefix"
TargetInput.Parent = Content
Instance.new("UICorner", TargetInput).CornerRadius = UDim.new(0, 4)
outline(TargetInput)

createToggle("AutoKill", "Auto Kill (test)", 324)
local AutoStatus = Instance.new("TextLabel")
AutoStatus.Name = "AutoKillStatus"
AutoStatus.Size = UDim2.new(1, -24, 0, 24)
AutoStatus.Position = UDim2.fromOffset(12, 326)
AutoStatus.BackgroundTransparency = 1
AutoStatus.Text = "Enter a target; guns equip automatically"
AutoStatus.TextColor3 = Theme.Muted
AutoStatus.Font = Enum.Font.GothamSemibold
AutoStatus.TextSize = 12
AutoStatus.TextWrapped = true
AutoStatus.Parent = Content

local VoidButton = createButton("VoidToggle", "Void (T): OFF", 398)
local UnloadButton = createButton("Unload", "Unload", 440)
addBindingPicker("Void", VoidButton, 398)
addBindingPicker("Unload", UnloadButton, 440)
local HideKeyRow = createButton("ToggleUIBindingRow", "Hide / Show UI", 482)
addBindingPicker("ToggleUI", HideKeyRow, 482)
connect(HideKeyRow.Activated, ToggleActions.ToggleUI)
local AimKeyRow = createButton("AimHoldBindingRow", "Hold to aim", 524)
addBindingPicker("AimHold", AimKeyRow, 524)
refreshVoidLabel = function()
    local phase = VoidState and (ReloadRetreat.Active and "RELOAD" or (VoidState.PendingShot and "SHOT"
        or (VoidState.CombatPosition and "COMBAT" or (VoidState.RetreatUntil and "RETREAT" or "ON")))) or "OFF"
    VoidButton.Text = "Void (" .. bindingText("Void") .. "): " .. phase
    buttonColors(VoidButton, VoidState and Accent or Theme.Surface, VoidState and Theme.Background or Theme.Text)
end
refreshVoidLabel()
ToggleActions.Unload = function() Controller.Unload() end
connect(AimKeyRow.Activated, BindingPickActions.AimHold)
createToggle("RapidFire", "Rapid Fire", 566)
createToggle("AutoReload", "Auto Reload", 608)
createToggle("ReloadVoid", "Reload Void", 650)
createToggle("CombatMove", "Combat Move", 692)
createToggle("PerformanceMode", "Performance", 734)
local FireIntervalLabel = Instance.new("TextLabel")
FireIntervalLabel.Name = "FireIntervalLabel"
FireIntervalLabel.Position = UDim2.fromOffset(12, 734)
FireIntervalLabel.Size = UDim2.new(1, -24, 0, 18)
FireIntervalLabel.BackgroundTransparency = 1
FireIntervalLabel.Text = "Fire interval (ms)"
FireIntervalLabel.TextColor3 = Theme.Muted
FireIntervalLabel.Font = Enum.Font.GothamSemibold
FireIntervalLabel.TextSize = 11
FireIntervalLabel.Parent = Content
local FireFaster = createButton("FireFaster", "-", 794)
FireFaster.Size = UDim2.fromOffset(34, 34)
local FireSlower = createButton("FireSlower", "+", 794)
FireSlower.Size = UDim2.fromOffset(34, 34)
FireSlower.Position = UDim2.fromOffset(204, 756)
local FireIntervalInput = Instance.new("TextBox")
FireIntervalInput.Name = "FireIntervalInput"
FireIntervalInput.Size = UDim2.fromOffset(138, 34)
FireIntervalInput.Position = UDim2.fromOffset(56, 756)
FireIntervalInput.BackgroundColor3 = Theme.Surface
FireIntervalInput.BorderSizePixel = 0
FireIntervalInput.TextColor3 = Theme.Text
FireIntervalInput.Font = Enum.Font.GothamSemibold
FireIntervalInput.TextSize = 14
FireIntervalInput.ClearTextOnFocus = false
FireIntervalInput.Text = tostring(Settings.FireIntervalMs)
FireIntervalInput.Parent = Content
Instance.new("UICorner", FireIntervalInput).CornerRadius = UDim.new(0, 4)
outline(FireIntervalInput)
local function setFireInterval(value)
    if isFinite(value) and value >= 20 and value <= 200 then
        Settings.FireIntervalMs = value
        ManualFire.NextShotAt, NextShotAt = 0, 0
        saveState()
    end
    FireIntervalInput.Text = tostring(Settings.FireIntervalMs)
end
connect(FireIntervalInput.FocusLost, function() setFireInterval(tonumber(FireIntervalInput.Text)) end)
connect(FireFaster.Activated, function() setFireInterval(math.max(20, Settings.FireIntervalMs - 10)) end)
connect(FireSlower.Activated, function() setFireInterval(math.min(200, Settings.FireIntervalMs + 10)) end)
local WeaponStatus = Instance.new("TextLabel")
WeaponStatus.Name = "WeaponStatus"
WeaponStatus.Position = UDim2.fromOffset(12, 796)
WeaponStatus.Size = UDim2.new(1, -24, 0, 42)
WeaponStatus.BackgroundTransparency = 1
WeaponStatus.Text = "Hold fire to repeat; reload timing is game-controlled"
WeaponStatus.TextColor3 = Theme.Muted
WeaponStatus.Font = Enum.Font.GothamSemibold
WeaponStatus.TextSize = 11
WeaponStatus.TextWrapped = true
WeaponStatus.Parent = Content

Flight = createFlyModule(true, function()
    return VoidState and VoidState.Proxy or LocalPlayer.Character
end)
Flight.CanMove = function()
    return VoidWindowActive and not CapturingBinding and not GuiService.MenuIsOpen
end
Flight.SetSpeed(Settings.FlySpeed)
Flight.OnChanged = function(active, speed)
    Settings.Fly = active
    Settings.FlySpeed = speed
    SpeedInput.Text = tostring(speed)
    ToggleRefresh.Fly()
    if not Unloaded then saveState() end
end
Flight.OnUnload = function() Controller.Unload() end

-- Owns the temporary avatar/constraints and validates the parked real character.
-- This module is embedded so the hub needs no third-party loader.
local VoidRuntime = { Offset = Vector3.new(10000, 1000, 10000), MaxDrift = 64, LastIssue = "" }
function VoidRuntime.Destroy(object)
    if not object then return end
    local ok, message = pcall(object.Destroy, object)
    if not ok then warn("[Ders Hood] Void cleanup: " .. tostring(message)) end
end
function VoidRuntime.Stop(state, returnCharacter)
    local returnPivot = state.LastProxyPivot or state.Pivot
    if state.Proxy and state.Proxy.Parent then
        local ok, pivot = pcall(state.Proxy.GetPivot, state.Proxy)
        if ok then returnPivot = pivot end
    end
    VoidRuntime.Destroy(state.Hover)
    VoidRuntime.Destroy(state.Attachment)
    VoidRuntime.Destroy(state.Proxy)
    if returnCharacter ~= false and LocalPlayer.Character == state.Character and state.Root.Parent
        and state.Character:FindFirstChild("HumanoidRootPart") == state.Root then
        local ok, message = pcall(function()
            state.Character:PivotTo(returnPivot)
            state.Root.AssemblyLinearVelocity = Vector3.zero
            state.Root.AssemblyAngularVelocity = Vector3.zero
        end)
        if not ok then warn("[Ders Hood] Void return failed: " .. tostring(message)) end
    end
    local camera = workspace.CurrentCamera
    if camera then
        camera.CameraType = state.CameraType
        local current = LocalPlayer.Character
        camera.CameraSubject = (current and current:FindFirstChildOfClass("Humanoid")) or state.CameraSubject
    end
end
function VoidRuntime.Check(state)
    if not state.Character.Parent or not state.Root.Parent
        or state.Character:FindFirstChild("HumanoidRootPart") ~= state.Root then
        return "Character root unavailable", false
    end
    if (state.Root.Position - (state.CombatPosition or state.ParkedPosition)).Magnitude > VoidRuntime.MaxDrift then
        return "Real character moved; void stopped", false
    end
    local proxyHumanoid = state.Proxy:FindFirstChildOfClass("Humanoid")
    if not state.Proxy.Parent or not proxyHumanoid or proxyHumanoid.Health <= 0
        or not state.ProxyRoot.Parent or state.Proxy:FindFirstChild("HumanoidRootPart") ~= state.ProxyRoot then
        return "Local avatar unavailable", true
    end
    if not state.Hover.Parent or not state.Attachment.Parent then
        return "Void hover unavailable", true
    end
end
function VoidRuntime.Park(state)
    state.PendingShot, state.CombatDeadline, state.RetreatUntil = nil, nil, nil
    if state.CombatStartedAt then
        state.LastExposureMs = math.max(0, os.clock() - state.CombatStartedAt) * 1000
        state.CombatStartedAt = nil
    end
    if not state.CombatPosition then return true end
    local ok, message = pcall(function()
        state.Character:PivotTo(CFrame.new(state.Pivot.Position + VoidRuntime.Offset) * state.Pivot.Rotation)
        state.Root.AssemblyLinearVelocity = Vector3.zero
        state.Root.AssemblyAngularVelocity = Vector3.zero
    end)
    if not ok then
        VoidRuntime.LastIssue = "Parking failed: " .. tostring(message)
        warn("[Ders Hood] Void: " .. VoidRuntime.LastIssue)
        return false
    end
    state.CombatPosition = nil
    AutoAimPart = nil
    ApproachTarget = nil
    ApproachPending = false
    refreshVoidLabel()
    return true
end

setVoid = function(enabled, returnCharacter)
    if not enabled then
        if not VoidState then return end
        local state = VoidState
        local resumeFlight = Settings.Fly and returnCharacter ~= false and not Unloaded
        Flight.SetEnabled(false)
        VoidState = nil
        if ReloadRetreat.Active and ReloadRetreat.Active.Void == state then
            ReloadRetreat.Cancelled[ReloadRetreat.Active.Gun] = true
            ReloadRetreat.Active = nil
        end
        VoidRuntime.Stop(state, returnCharacter)
        if resumeFlight then Flight.SetEnabled(true) end
        refreshVoidLabel()
        return
    end
    if VoidState then return end
    VoidRuntime.LastIssue = ""
    local character = LocalPlayer.Character
    local humanoid = character and character:FindFirstChildOfClass("Humanoid")
    local root = character and character:FindFirstChild("HumanoidRootPart")
    local camera = workspace.CurrentCamera
    if not camera or not humanoid or humanoid.Health <= 0 or not root or root.Anchored then
        warn("[Ders Hood] Void: character or camera is not ready")
        return
    end
    local archivable = character.Archivable
    character.Archivable = true
    local ok, proxy = pcall(character.Clone, character)
    character.Archivable = archivable
    if not ok or not proxy then
        warn("[Ders Hood] Void: local avatar copy failed")
        return
    end
    local pivot = character:GetPivot()
    local state = {
        Character = character, Root = root, Proxy = proxy,
        Pivot = pivot, LastProxyPivot = pivot, CameraType = camera.CameraType,
        CameraSubject = camera.CameraSubject, ParkedPosition = root.Position + VoidRuntime.Offset,
    }
    local resumeFlight = Settings.Fly
    local setupOK, setupError = pcall(function()
        local proxyHumanoid = assert(proxy:FindFirstChildOfClass("Humanoid"), "Local avatar has no Humanoid")
        state.ProxyRoot = assert(proxy:FindFirstChild("HumanoidRootPart"), "Local avatar has no root")
        for _, object in ipairs(proxy:GetDescendants()) do
            if object:IsA("LuaSourceContainer") or object:IsA("Tool")
                or object.Name == "DersHoodFlyAttachment" or object.Name == "DersHoodFlyVelocity"
                or object.Name == "DersHoodFlyOrientation" then object:Destroy() end
        end
        for _, object in ipairs(proxy:GetDescendants()) do
            if object:IsA("BasePart") then
                object.Anchored = false
                object.CanTouch = false
                object.CanQuery = false
            end
        end
        proxy.Name = "DersHoodLocalVoidAvatar"
        proxy.Parent = workspace
        Flight.SetEnabled(false)
        proxyHumanoid.PlatformStand = false
        proxyHumanoid.Sit = false
        proxyHumanoid.AutoRotate = true
        proxyHumanoid.EvaluateStateMachine = true
        proxyHumanoid:ChangeState(Enum.HumanoidStateType.GettingUp)
        state.ProxyRoot.AssemblyLinearVelocity = Vector3.zero
        state.ProxyRoot.AssemblyAngularVelocity = Vector3.zero
        releaseGun()
        Aiming = false
        AutoAimPart = nil
        ApproachTarget = nil
        ApproachPending = false
        NextApproachAt = 0
        saveState()
        local attachment = Instance.new("Attachment")
        state.Attachment = attachment
        attachment.Parent = root
        local hover = Instance.new("LinearVelocity")
        state.Hover = hover
        hover.Name = "DersHoodVoidHover"
        hover.Attachment0 = attachment
        hover.RelativeTo = Enum.ActuatorRelativeTo.World
        hover.VelocityConstraintMode = Enum.VelocityConstraintMode.Vector
        hover.ForceLimitsEnabled = true
        hover.ForceLimitMode = Enum.ForceLimitMode.Magnitude
        hover.MaxForce = root.AssemblyMass * (workspace.Gravity + 250)
        hover.VectorVelocity = Vector3.zero
        hover.Parent = root
        character:PivotTo(CFrame.new(pivot.Position + VoidRuntime.Offset) * pivot.Rotation)
        root.AssemblyLinearVelocity = Vector3.zero
        root.AssemblyAngularVelocity = Vector3.zero
        camera.CameraType = Enum.CameraType.Custom
        camera.CameraSubject = proxy:FindFirstChildOfClass("Humanoid")
    end)
    if not setupOK then
        VoidRuntime.Stop(state, true)
        if resumeFlight then Flight.SetEnabled(true) end
        VoidRuntime.LastIssue = "Setup failed: " .. tostring(setupError)
        warn("[Ders Hood] Void setup failed: " .. tostring(setupError))
        refreshVoidLabel()
        return
    end
    VoidState = state
    if resumeFlight then Flight.SetEnabled(true) end
    refreshVoidLabel()
end
ToggleActions.Void = function() setVoid(VoidState == nil) end
connect(VoidButton.Activated, ToggleActions.Void)
connect(LocalPlayer.CharacterRemoving, function()
    ManualFire.Held = false
    ManualFire.NextShotAt = 0
    releaseGun()
    setVoid(false, false)
end)

local function updateVoid()
    local state = VoidState
    local camera = workspace.CurrentCamera
    if not state or not camera then return end
    local proxyHumanoid = state.Proxy:FindFirstChildOfClass("Humanoid")
    camera.CameraType = Enum.CameraType.Custom
    camera.CameraSubject = proxyHumanoid
    local ownHumanoid = state.Character:FindFirstChildOfClass("Humanoid")
    state.LastProxyPivot = state.Proxy:GetPivot()
    if Settings.Fly then
        proxyHumanoid:Move(Vector3.zero, false)
        proxyHumanoid.Jump = false
        return
    end
    local move = Vector3.zero
    local controlsActive = VoidWindowActive and not CapturingBinding
        and not UserInputService:GetFocusedTextBox() and not GuiService.MenuIsOpen
    if controlsActive then
        local nativeMove = ownHumanoid and ownHumanoid.MoveDirection
        if nativeMove and nativeMove.Magnitude > 0.01 then
            move = Vector3.new(nativeMove.X, 0, nativeMove.Z)
        else
            local look, right = camera.CFrame.LookVector, camera.CFrame.RightVector
            local forward = Vector3.new(look.X, 0, look.Z)
            local side = Vector3.new(right.X, 0, right.Z)
            if forward.Magnitude > 0.001 then forward = forward.Unit end
            if side.Magnitude > 0.001 then side = side.Unit end
            local function key(code) return UserInputService:IsKeyDown(code) and 1 or 0 end
            move = forward * (key(Enum.KeyCode.W) - key(Enum.KeyCode.S))
                + side * (key(Enum.KeyCode.D) - key(Enum.KeyCode.A))
        end
    end
    if move.Magnitude > 1 then move = move.Unit end
    proxyHumanoid.WalkSpeed = ownHumanoid and ownHumanoid.WalkSpeed or 16
    if ownHumanoid then
        proxyHumanoid.UseJumpPower = ownHumanoid.UseJumpPower
        proxyHumanoid.JumpPower = ownHumanoid.JumpPower
        proxyHumanoid.JumpHeight = ownHumanoid.JumpHeight
        proxyHumanoid.MaxSlopeAngle = ownHumanoid.MaxSlopeAngle
    end
    proxyHumanoid:Move(move, false)
    proxyHumanoid.Jump = controlsActive and (UserInputService:IsKeyDown(Enum.KeyCode.Space)
        or (ownHumanoid and ownHumanoid.Jump == true)) or false
    local shiftLocked = controlsActive and UserInputService.MouseBehavior == Enum.MouseBehavior.LockCenter
    proxyHumanoid.AutoRotate = not shiftLocked
    if shiftLocked then
        local look = camera.CFrame.LookVector
        local facing = Vector3.new(look.X, 0, look.Z)
        if facing.Magnitude > 0.001 then
            local position = state.ProxyRoot.Position
            state.ProxyRoot.CFrame = CFrame.lookAt(position, position + facing.Unit)
        end
    end
    state.LastProxyPivot = state.Proxy:GetPivot()
end

connect(SlowerButton.Activated, function()
    Flight.SetSpeed(math.max(10, Settings.FlySpeed - 10))
end)
connect(FasterButton.Activated, function()
    Flight.SetSpeed(math.min(MaxFlySpeed, Settings.FlySpeed + 10))
end)
connect(SpeedInput.FocusLost, function()
    local value = tonumber(SpeedInput.Text)
    if not isFinite(value) or not Flight.SetSpeed(value) then
        SpeedInput.Text = tostring(Settings.FlySpeed)
    end
end)
connect(TargetInput.FocusLost, function()
    local value = TargetInput.Text:match("^%s*(.-)%s*$")
    if #value <= 20 and (value == "" or value:match("^[%w_]+$")) then
        Settings.AutoKillTarget = value
        ShotFeedback = setmetatable({}, { __mode = "k" })
        CombatProgress = {}
        AimPartHoldUntil = 0
        AutoTargetLock = nil
        CombatMovement.Index, CombatMovement.NextAt, CombatMovement.ShotsSinceMove = 0, 0, 0
        CombatMovement.FiredOnce = false
        CombatMovement.Recover, CombatMovement.RecoveryAttempts = false, 0
        AutoAimPart = nil
        NextShotAt = 0
        ApproachTarget = nil
        NextApproachAt = 0
        releaseGun()
        ApproachPending = false
        saveState()
    end
    TargetInput.Text = Settings.AutoKillTarget
end)

local function inputBinding(input)
    if input.UserInputType == Enum.UserInputType.MouseButton2 then return "MouseButton2" end
    if input.UserInputType == Enum.UserInputType.MouseButton3 then return "MouseButton3" end
    if input.KeyCode then return type(input.KeyCode) == "string" and input.KeyCode or input.KeyCode.Name end
end

connect(UserInputService.InputBegan, function(input, gameProcessed)
    local key = inputBinding(input)
    if CapturingBinding then
        if key == "Escape" then cancelBindingCapture(); return end
        if UserInputService:GetFocusedTextBox() or GuiService.MenuIsOpen then return end
        if key == "Backspace" or key == "Delete" then key = "None" end
        if not validBinding(key) then return end
        for name, binding in pairs(Keybinds) do
            if key ~= "None" and name ~= CapturingBinding and binding == key then
                BindingButtons[CapturingBinding].Text = "In use"
                return
            end
        end
        Keybinds[CapturingBinding] = key
        cancelBindingCapture()
        ToggleRefresh.Fly()
        refreshVoidLabel()
        saveState()
        return
    end
    if gameProcessed or UserInputService:GetFocusedTextBox() or GuiService.MenuIsOpen then
        return
    end
    if input.UserInputType == Enum.UserInputType.MouseButton1 then
        if not ManualFire.Held and not Settings.AutoKill then
            ManualFire.NextShotAt = 0
            ShotFeedback = setmetatable({}, { __mode = "k" })
        end
        ManualFire.Held = true
    end
    if key and key ~= "None" then
        for name, action in pairs(ToggleActions) do
            if Keybinds[name] == key then action(); return end
        end
        if key == "PageUp" then Flight.SetSpeed(math.min(MaxFlySpeed, Settings.FlySpeed + 10)); return end
        if key == "PageDown" then Flight.SetSpeed(math.max(10, Settings.FlySpeed - 10)); return end
    end
    if key and key == Keybinds.AimHold and Settings.Aimlock then
        Aiming = true
        AimTarget = nil
    end
end)

connect(UserInputService.InputEnded, function(input)
    if input.UserInputType == Enum.UserInputType.MouseButton1 then
        ManualFire.Held = false
        if not Settings.AutoKill then releaseGun() end
    end
    if inputBinding(input) == Keybinds.AimHold then
        Aiming = false
        AimTarget = nil
    end
    if DragInput and (input == DragInput or
        (DragInput.UserInputType == Enum.UserInputType.MouseButton1
            and input.UserInputType == Enum.UserInputType.MouseButton1)) then
        stopDrag()
    end
end)

local function releaseInput()
    ManualFire.Held = false
    cancelBindingCapture()
    stopDrag()
    Aiming = false
    AimTarget = nil
    releaseGun()
    if Settings.AutoKill then
        Settings.AutoKill = false
        ToggleRefresh.AutoKill()
        AutoStatus.Text = "Auto Kill stopped"
        saveState()
    end
end

connect(UserInputService.WindowFocusReleased, releaseInput)
connect(UserInputService.WindowFocusReleased, function() VoidWindowActive = false end)
connect(UserInputService.WindowFocused, function() VoidWindowActive = true end)
connect(UserInputService.TextBoxFocused, releaseInput)
connect(GuiService.MenuOpened, releaseInput)

local GunNames = {
    ["[SMG]"] = true, ["[Revolver]"] = true, ["[Flintlock]"] = true,
    ["[TacticalShotgun]"] = true, ["[Shotgun]"] = true, ["[Silencer]"] = true,
    ["[Double-Barrel SG]"] = true, ONI = true,
}

local function ammoValue(tool, name)
    local value = tool:FindFirstChild(name)
    if value and (value:IsA("IntValue") or value:IsA("NumberValue")) and isFinite(value.Value) then
        return value.Value
    end
    return nil
end

local function isGun(tool)
    return tool:IsA("Tool") and (GunNames[tool.Name]
        or (ammoValue(tool, "Ammo") ~= nil and ammoValue(tool, "MaxAmmo") ~= nil))
end
local function gunReady(tool)
    local handle = tool:FindFirstChild("Handle")
    return tool.Enabled and (not tool.RequiresHandle or (handle and handle:IsA("BasePart")))
end

local function findGun(character)
    local current = nil
    for _, tool in ipairs(character:GetChildren()) do
        if isGun(tool) then
            current = tool
            local ammo = ammoValue(tool, "Ammo")
            if characterFlag(character, "Reload") or characterFlag(character, "GunFiring")
                or character:FindFirstChild("BlockShot") or (ammo and ammo > 0 and gunReady(tool)) then return tool, true end
            break
        end
    end
    local backpack = LocalPlayer:FindFirstChild("Backpack")
    local emptyGun = nil
    if backpack then
        for _, tool in ipairs(backpack:GetChildren()) do
            if isGun(tool) then
                local ammo = ammoValue(tool, "Ammo")
                if ammo and ammo > 0 and gunReady(tool) then return tool, false end
                emptyGun = emptyGun or tool
            end
        end
    end
    if current then return current, true end
    return emptyGun, false
end

local ShotRayParams = RaycastParams.new()
ShotRayParams.FilterType = Enum.RaycastFilterType.Exclude
ShotRayParams.IgnoreWater = true

local function shotPathClear(character, target, aimPart, handle, root)
    local origin = handle and handle.Position or root.Position
    local muzzle = handle and handle:FindFirstChild("Muzzle")
    if muzzle and muzzle:IsA("Attachment") then origin = muzzle.WorldPosition end
    local ignore = { character }
    local ignored = workspace:FindFirstChild("Ignored")
    if ignored then table.insert(ignore, ignored) end
    if workspace.CurrentCamera then table.insert(ignore, workspace.CurrentCamera) end
    if VoidState then table.insert(ignore, VoidState.Proxy) end
    ShotRayParams.FilterDescendantsInstances = ignore
    local hit = workspace:Raycast(origin, aimPart.Position - origin, ShotRayParams)
    if hit and not hit.Instance:IsDescendantOf(target) then return false, "Shot blocked by geometry" end
    local camera = workspace.CurrentCamera
    if camera then
        local cameraHit = workspace:Raycast(camera.CFrame.Position, aimPart.Position - camera.CFrame.Position, ShotRayParams)
        if cameraHit and not cameraHit.Instance:IsDescendantOf(target) then return false, "Crosshair blocked by geometry" end
    end
    return true
end

local TargetAimParts = { "Head", "UpperTorso", "Torso", "LowerTorso" }
local function firstAimPart(target)
    if not target then return nil end
    for _, name in ipairs(TargetAimParts) do
        local part = target:FindFirstChild(name)
        if part and part:IsA("BasePart") and part.Parent == target then return part end
    end
end
local function selectShotPart(character, target, handle, root, now)
    local current = AutoAimPart
    if current and current.Parent == target and current.Name ~= "Head" and now < AimPartHoldUntil then
        if shotPathClear(character, target, current, handle, root) then return current end
    end
    local firstIssue
    for _, name in ipairs(TargetAimParts) do
        local part = target:FindFirstChild(name)
        if part and part:IsA("BasePart") and part.Parent == target then
            local clear, issue = shotPathClear(character, target, part, handle, root)
            if clear then
                AimPartHoldUntil = part.Name == "Head" and 0 or now + 0.2
                return part
            end
            firstIssue = firstIssue or issue
        end
    end
    return nil, firstIssue or "Target body unavailable"
end
local function observeTarget(character, humanoid)
    if not character or not humanoid or not isFinite(humanoid.Health) then return end
    if CombatProgress.Character ~= character then
        CombatProgress = { Character = character, Health = humanoid.Health, ObservedHealthLoss = 0,
            AmmoConsumed = 0, Ammo = setmetatable({}, { __mode = "k" }) }
    elseif humanoid.Health < CombatProgress.Health then
        CombatProgress.ObservedHealthLoss = CombatProgress.ObservedHealthLoss + CombatProgress.Health - humanoid.Health
    end
    CombatProgress.Health = humanoid.Health
    CombatProgress.Downed = humanoid.Health <= 0 or targetUnavailable(character)
end
local function observeCombatAmmo(gun, ammo)
    if ammo == nil or not CombatProgress.Ammo then return end
    local previous = CombatProgress.Ammo[gun]
    if previous and ammo < previous then CombatProgress.AmmoConsumed = CombatProgress.AmmoConsumed + previous - ammo end
    CombatProgress.Ammo[gun] = ammo
end

local function stopAutoKill(message, detail)
    ManualFire.Held = false
    Settings.AutoKill = false
    AutoAimPart = nil
    AutoAimScreenReady = false
    ApproachPending = false
    releaseGun()
    ToggleRefresh.AutoKill()
    AutoStatus.Text = message
    if detail then warn("[Ders Hood] " .. message .. ": " .. tostring(detail)) end
    saveState()
end

function ReloadRetreat.Begin(gun, now, manual)
    if not Settings.AutoKill or not Settings.ReloadVoid or ReloadRetreat.Cancelled[gun] or ReloadRetreat.Active then return true end
    local owned = VoidState == nil
    if owned then
        setVoid(true)
        if not VoidState then
            ReloadRetreat.Cancelled[gun] = true
            ReloadRetreat.LastIssue = "Void setup failed"
            return false, ReloadRetreat.LastIssue
        end
    elseif not VoidRuntime.Park(VoidState) then
        ReloadRetreat.Cancelled[gun] = true
        ReloadRetreat.LastIssue = "Void parking failed"
        return false, ReloadRetreat.LastIssue
    end
    releaseGun()
    AutoAimPart = nil
    AutoAimScreenReady = false
    ReloadRetreat.LastIssue = ""
    ReloadRetreat.Active = { Gun = gun, Character = LocalPlayer.Character,
        Void = VoidState, Owned = owned, StartedAt = now, Manual = manual }
    refreshVoidLabel()
    return true
end
function ReloadRetreat.Finish()
    local active = ReloadRetreat.Active
    if not active then return end
    ReloadRetreat.Active = nil
    if active.Owned and VoidState == active.Void then setVoid(false) end
    if not VoidState or not Settings.CombatMove then NextApproachAt = 0 end
    refreshVoidLabel()
end

local function requestWeaponReload(gun, now, manual)
    local remotes = ReplicatedStorage:FindFirstChild("MainRemotes")
    local remote = remotes and remotes:FindFirstChild("MainRemoteEvent")
    if not remote or not remote:IsA("RemoteEvent") then return false, "Reload remote unavailable" end
    local ready, issue = ReloadRetreat.Begin(gun, now, manual)
    if not ready then
        ReloadRetreat.LastIssue = issue
        ReloadRetreat.Cancelled[gun] = true
        Settings.AutoReload = false
        ToggleRefresh.AutoReload()
        saveState()
        return false, "Reload retreat failed; stopped", issue
    end
    if now < (ReloadRequests[gun] or 0) then return true, "Reloading " .. gun.Name end
    ReloadRequests[gun] = now + 3
    if manual then
        RuntimeCounts.ManualReloadRequests = RuntimeCounts.ManualReloadRequests + 1
    else
        RuntimeCounts.ReloadAttempts = RuntimeCounts.ReloadAttempts + 1
    end
    local ok, message = pcall(remote.FireServer, remote, "Reload", gun)
    if not ok then
        ReloadRetreat.LastIssue = "Reload request failed"
        ReloadRetreat.Finish()
        return false, "Reload request failed; stopped", message
    end
    return true, "Reloading " .. gun.Name
end

function ReloadRetreat.Update(character)
    local active = ReloadRetreat.Active
    if not active then return false end
    if character ~= active.Character or VoidState ~= active.Void then
        ReloadRetreat.Active = nil
        return false
    end
    if not Settings.AutoKill or not Settings.ReloadVoid or active.Gun.Parent ~= character then
        ReloadRetreat.Finish()
        return false
    end
    local ammo = ammoValue(active.Gun, "Ammo")
    local reloading = characterFlag(character, "Reload")
    if ammo and ammo > 0 and not reloading then
        ReloadRetreat.Cancelled[active.Gun] = nil
        ReloadRetreat.Finish()
        return false
    end
    local now = os.clock()
    if now - active.StartedAt >= ReloadRetreat.Timeout then
        ReloadRetreat.Cancelled[active.Gun] = true
        ReloadRetreat.LastIssue = "Reload timed out"
        Settings.AutoReload = false
        ManualFire.Held = false
        ToggleRefresh.AutoReload()
        if Settings.AutoKill then stopAutoKill("Reload timed out; stopped") end
        WeaponStatus.Text = "Reload timed out; auto reload stopped"
        saveState()
        ReloadRetreat.Finish()
        return false
    end
    if Settings.AutoReload and ammo and ammo <= 0 and not reloading and VoidWindowActive
        and not CapturingBinding and not UserInputService:GetFocusedTextBox() and not GuiService.MenuIsOpen then
        local ok, message, detail = requestWeaponReload(active.Gun, now, active.Manual)
        if not ok and detail then
            ReloadRetreat.LastIssue = message
            ReloadRetreat.Cancelled[active.Gun] = true
            Settings.AutoReload = false
            ToggleRefresh.AutoReload()
            ManualFire.Held = false
            if Settings.AutoKill then stopAutoKill(message, detail) end
            WeaponStatus.Text = message
            saveState()
            ReloadRetreat.Finish()
            return false
        end
    end
    WeaponStatus.Text = "Reload retreat; waiting for ammo and reload completion"
    return true
end

local function updateManualWeapon(character)
    if not VoidWindowActive or targetUnavailable(character) or characterFlag(character, "Cuff")
        or characterFlag(character, "Attacking") then return end
    local gun
    for _, tool in ipairs(character:GetChildren()) do
        if isGun(tool) then gun = tool; break end
    end
    if not gun then
        WeaponStatus.Text = "Equip a gun; hold fire to repeat"
        return
    end
    local ammo = ammoValue(gun, "Ammo")
    if ammo == nil then WeaponStatus.Text = "Waiting for gun ammo state"; return end
    if characterFlag(character, "Reload") then
        local ready = ReloadRetreat.Begin(gun, os.clock(), true)
        WeaponStatus.Text = ready and "Reload in progress" or "Reload in progress; retreat unavailable"
        return
    end
    if ammo > 0 then ReloadRetreat.Cancelled[gun] = nil end
    if characterFlag(character, "GunFiring") or character:FindFirstChild("BlockShot") then
        WeaponStatus.Text = "Waiting for weapon cooldown"
        return
    end
    local now = os.clock()
    if ammo <= 0 then
        if not Settings.AutoReload then WeaponStatus.Text = "Magazine empty"; return end
        local ok, message, detail = requestWeaponReload(gun, now, true)
        WeaponStatus.Text = message
        if not ok and detail then
            Settings.AutoReload = false
            ToggleRefresh.AutoReload()
            saveState()
            warn("[Ders Hood] " .. message .. ": " .. tostring(detail))
        end
        return
    end
    ReloadRequests[gun] = nil
    if not Settings.RapidFire or not ManualFire.Held then WeaponStatus.Text = "Ready; hold fire to repeat"; return end
    if not gunReady(gun) then WeaponStatus.Text = "Gun not ready"; return end
    local feedback = ShotFeedback[gun]
    if not feedback or feedback.Ammo ~= ammo then
        feedback = { Ammo = ammo, Attempts = 0, NextProbe = 0, WindowStart = now }
        ShotFeedback[gun] = feedback
    end
    if feedback.Attempts >= 8 and now < feedback.NextProbe then
        WeaponStatus.Text = "Waiting for shot confirmation"
        return
    end
    if now < ManualFire.NextShotAt then return end
    ManualFire.NextShotAt = nextShotDeadline(ManualFire.NextShotAt, now, firingInterval())
    feedback.Attempts = feedback.Attempts + 1
    if feedback.Attempts >= 8 and now - feedback.WindowStart >= 0.5 then feedback.NextProbe = now + 0.5 end
    RuntimeCounts.ManualShotAttempts = RuntimeCounts.ManualShotAttempts + 1
    FiringTool = gun
    local ok, message = pcall(gun.Activate, gun)
    if not ok then
        releaseGun()
        ManualFire.Held = false
        Settings.RapidFire = false
        ToggleRefresh.RapidFire()
        WeaponStatus.Text = "Rapid fire stopped: weapon error"
        saveState()
        warn("[Ders Hood] Manual weapon activation failed: " .. tostring(message))
        return
    end
    WeaponStatus.Text = "Repeating fire; weapon cooldown still applies"
end

local CombatOffsets = {
    Vector3.new(0,0,6), Vector3.new(6,0,0), Vector3.new(0,0,-6), Vector3.new(-6,0,0),
    Vector3.new(4.25,0,4.25), Vector3.new(-4.25,0,-4.25), Vector3.new(-4.25,0,4.25), Vector3.new(4.25,0,-4.25),
}
local MovementRayParams = RaycastParams.new()
MovementRayParams.FilterType = Enum.RaycastFilterType.Exclude
MovementRayParams.IgnoreWater = true
local function chooseCombatPosition(character, target, targetRoot, root)
    local ignore = { character, target }
    local ignored = workspace:FindFirstChild("Ignored")
    if ignored then table.insert(ignore, ignored) end
    if workspace.CurrentCamera then table.insert(ignore, workspace.CurrentCamera) end
    if VoidState then table.insert(ignore, VoidState.Proxy) end
    MovementRayParams.FilterDescendantsInstances = ignore
    for step = 1, #CombatOffsets do
        local index = (CombatMovement.Index + step - 1) % #CombatOffsets + 1
        local destination = targetRoot.CFrame * CFrame.new(CombatOffsets[index])
        if (destination.Position - root.Position).Magnitude >= 2 then
            local clear = true
            for _, height in ipairs({ -0.75, 0, 1.5 }) do
                local origin = targetRoot.Position + Vector3.new(0, height, 0)
                local ray = workspace:Raycast(origin, destination.Position + Vector3.new(0,height,0) - origin, MovementRayParams)
                if ray and not ray.Instance:IsDescendantOf(target) then clear = false; break end
            end
            if clear then
                CombatMovement.Index = index
                CombatMovement.Issue = ""
                return destination
            end
        end
    end
    CombatMovement.Issue = "No clear nearby position"
end

function VoidCombat.Retreat(state, now, message)
    RuntimeCounts.RetreatAttempts = RuntimeCounts.RetreatAttempts + 1
    if not VoidRuntime.Park(state) then
        stopAutoKill("Shot retreat failed; stopped", VoidRuntime.LastIssue)
        setVoid(false, false)
        return
    end
    NextApproachAt = math.max(NextApproachAt, NextShotAt, now + VoidCombat.MinRetreat)
    state.RetreatUntil = NextApproachAt
    AutoAimScreenReady = false
    AutoStatus.Text = message
    refreshVoidLabel()
end

function VoidCombat.Update(state, now)
    local pending = state.PendingShot
    if pending then
        local selected = resolveAutoKillTarget()
        local humanoid = pending.Target:FindFirstChildOfClass("Humanoid")
        local targetReady = selected and selected.Character == pending.Target and pending.Target.Parent
            and humanoid and humanoid.Health > 0 and not targetUnavailable(pending.Target)
            and not pending.Target:FindFirstChildOfClass("ForceField")
        local ammo = ammoValue(pending.Gun, "Ammo")
        observeCombatAmmo(pending.Gun, ammo)
        local reloading = (ammo ~= nil and ammo <= 0) or characterFlag(state.Character, "Reload")
        local controlsActive = VoidWindowActive and not CapturingBinding
            and not UserInputService:GetFocusedTextBox() and not GuiService.MenuIsOpen
        local keepWaiting = Settings.AutoKill and Settings.CombatMove and targetReady and controlsActive
            and pending.Gun.Parent == state.Character and not reloading
            and not targetUnavailable(state.Character) and not characterFlag(state.Character, "Cuff")
            and not characterFlag(state.Character, "Attacking")
        if keepWaiting and ammo == pending.Ammo and now < pending.Deadline then
            -- Delayed weapon callbacks still need the nearby, selected aim point.
            lockAutoKillCamera()
            if next(WeaponAimBindings) then installWeaponAim() end
            AutoStatus.Text = "Waiting for shot feedback before retreat"
            return true
        end
        if keepWaiting and ammo == pending.Ammo and now >= pending.Deadline then
            RuntimeCounts.ShotFeedbackTimeouts = RuntimeCounts.ShotFeedbackTimeouts + 1
        end
        VoidCombat.Retreat(state, now, "Shot window ended; retreating")
        return not reloading and targetReady and Settings.AutoKill
    end
    if state.CombatDeadline and not Settings.CombatMove then
        VoidCombat.Retreat(state, now, "Combat movement stopped; retreating")
        return true
    end
    if state.CombatDeadline and now >= state.CombatDeadline then
        CombatMovement.Recover = true
        CombatMovement.RecoveryAttempts = CombatMovement.RecoveryAttempts + 1
        local exhausted = CombatMovement.RecoveryAttempts >= #CombatOffsets
        local message = exhausted and "No clear firing angle; stopped" or "Firing window expired; retreating"
        if exhausted then stopAutoKill(message) end
        VoidCombat.Retreat(state, now, message)
        return true
    end
    return false
end

local function updateAutoKill(character)
    if targetUnavailable(character) or characterFlag(character, "Cuff") or characterFlag(character, "Attacking") then
        AutoStatus.Text = "Your character is blocked from combat"
        return
    end
    local target, matchMessage = resolveAutoKillTarget()
    if matchMessage then
        if AutoTargetLock then
            Settings.AutoKill = false
            AutoAimPart = nil
            ToggleRefresh.AutoKill()
            saveState()
        end
        AutoStatus.Text = matchMessage
        return
    end
    local targetCharacter = target and target.Character
    local primaryPart = firstAimPart(targetCharacter)
    local targetRoot = targetCharacter and targetCharacter:FindFirstChild("HumanoidRootPart")
    local targetHumanoid = targetCharacter and targetCharacter:FindFirstChildOfClass("Humanoid")
    if not AutoTargetLock or AutoTargetLock.Character == targetCharacter then observeTarget(targetCharacter, targetHumanoid) end
    if targetHumanoid and targetHumanoid.Health <= 0 then
        AutoAimPart = nil
        Settings.AutoKill = false
        ToggleRefresh.AutoKill()
        AutoStatus.Text = "Target unavailable"
        saveState()
        return
    end
    if not targetCharacter or not targetCharacter.Parent or not primaryPart
        or not targetRoot or not targetRoot:IsA("BasePart") or not targetHumanoid or targetHumanoid.Health <= 0 then
        AutoStatus.Text = "Target unavailable"
        return
    end
    if target.Character:FindFirstChildOfClass("ForceField") then
        AutoStatus.Text = "Target has spawn protection"
        return
    end
    if targetUnavailable(targetCharacter) then
        AutoAimPart = nil
        Settings.AutoKill = false
        ToggleRefresh.AutoKill()
        saveState()
        AutoStatus.Text = "Target is knocked or dead"
        return
    end
    if AutoTargetLock and AutoTargetLock.Character ~= targetCharacter then
        AutoAimPart = nil
        Settings.AutoKill = false
        ToggleRefresh.AutoKill()
        AutoStatus.Text = "Target respawned; stopped"
        saveState()
        return
    end
    AutoTargetLock = AutoTargetLock or { Player = target, Character = targetCharacter, Query = Settings.AutoKillTarget:lower() }
    if not AutoAimPart or AutoAimPart.Parent ~= targetCharacter then AutoAimPart = primaryPart end
    lockAutoKillCamera(ApproachPending)
    -- Keep established callback bindings current even while the weapon is busy.
    if next(WeaponAimBindings) then installWeaponAim() end
    local gun, equipped = findGun(character)
    if not gun then
        AutoStatus.Text = "No gun in character or backpack"
        return
    end
    local now = os.clock()
    if not equipped then
        AutoStatus.Text = "Equipping " .. gun.Name
        if now >= NextEquipAt then
            NextEquipAt = now + 0.75
            RuntimeCounts.EquipAttempts = RuntimeCounts.EquipAttempts + 1
            local ok, message = pcall(function() character:FindFirstChildOfClass("Humanoid"):EquipTool(gun) end)
            if not ok then stopAutoKill("Weapon equip failed; stopped", message) end
        end
        return
    end
    local effects = character:FindFirstChild("BodyEffects")
    local reloadState = effects and effects:FindFirstChild("Reload")
    local ammo = ammoValue(gun, "Ammo")
    observeCombatAmmo(gun, ammo)
    if ammo == nil then
        AutoStatus.Text = "Waiting for gun ammo state"
        return
    end
    if reloadState and reloadState.Value == true then
        local ready, issue = ReloadRetreat.Begin(gun, now, false)
        if not ready then stopAutoKill("Reload retreat failed; stopped", issue); return end
        AutoStatus.Text = "Reload in progress"
        return
    end
    if ammo <= 0 then
        if not Settings.AutoReload then AutoStatus.Text = "Magazine empty; auto reload off"; return end
        local ok, message, detail = requestWeaponReload(gun, now, false)
        AutoStatus.Text = message
        if not ok and detail then stopAutoKill(message, detail) end
        return
    end
    ReloadRequests[gun] = nil
    ReloadRetreat.Cancelled[gun] = nil
    local handle = gun:FindFirstChild("Handle")
    if gun.RequiresHandle and (not handle or not handle:IsA("BasePart")) then
        AutoStatus.Text = "Gun not ready"
        return
    end
    local weaponPause
    if characterFlag(character, "GunFiring") or character:FindFirstChild("BlockShot") then
        weaponPause = "Waiting for weapon cooldown"
    elseif not gun.Enabled then
        weaponPause = "Gun not ready"
    end
    if VoidState and Settings.CombatMove and not VoidState.CombatPosition then
        if weaponPause then AutoStatus.Text = weaponPause; return end
        local feedback = ShotFeedback[gun]
        local probeAt = feedback and feedback.Ammo == ammo and feedback.NextProbe or 0
        if now < math.max(NextApproachAt, NextShotAt, probeAt) then
            AutoStatus.Text = "Waiting in void for next firing window"
            return
        end
    end
    if weaponPause and not Settings.CombatMove then AutoStatus.Text = weaponPause; return end
    local root = character:FindFirstChild("HumanoidRootPart")
    if not root or not root:IsA("BasePart") or root.Anchored then
        AutoStatus.Text = "Your character cannot move"
        return
    end
    local distance = (root.CFrame.Position - targetRoot.Position).Magnitude
    if ApproachPending and ApproachTarget == targetCharacter then
        if now < ApproachCheckAt then
            AutoStatus.Text = "Confirming target approach"
            return
        end
        ApproachPending = false
        if not ApproachPosition or (root.Position - ApproachPosition).Magnitude > 4 then
            Settings.AutoKill = false
            ToggleRefresh.AutoKill()
            AutoStatus.Text = "Teleport did not hold; stopped"
            warn("[Ders Hood] Target approach was not confirmed; no shot sent")
            if VoidState then
                VoidRuntime.LastIssue = "Combat approach did not hold"
                setVoid(false, false)
            end
            saveState()
            return
        end
    end
    local needsApproach = ApproachTarget ~= targetCharacter or distance > 12
    local reposition = Settings.CombatMove and not needsApproach and (CombatMovement.FiredOnce or CombatMovement.Recover)
        and now >= CombatMovement.NextAt
    if needsApproach or reposition then
        if reposition and CombatMovement.Recover and CombatMovement.RecoveryAttempts >= #CombatOffsets then
            stopAutoKill("No clear firing angle; stopped")
            return
        end
        if now < NextApproachAt then
            AutoStatus.Text = "Waiting to approach target"
            return
        end
        if not VoidState then Flight.SetEnabled(false) end
        local destination
        if Settings.CombatMove then
            destination = chooseCombatPosition(character, targetCharacter, targetRoot, root)
        else
            destination = targetRoot.CFrame * CFrame.new(0, 0, 6)
        end
        if not destination then
            CombatMovement.NextAt = now + CombatMovement.Interval
            if needsApproach then
                NextApproachAt = now + CombatMovement.Interval
                AutoStatus.Text = "No clear position near target"
                return
            end
        else
            RuntimeCounts.ApproachAttempts = RuntimeCounts.ApproachAttempts + 1
            if reposition then RuntimeCounts.RepositionAttempts = RuntimeCounts.RepositionAttempts + 1 end
            if reposition and CombatMovement.Recover then CombatMovement.RecoveryAttempts = CombatMovement.RecoveryAttempts + 1 end
            local moved, moveError = pcall(function()
                character:PivotTo(destination * root.CFrame:Inverse() * character:GetPivot())
                root.AssemblyLinearVelocity = Vector3.zero
                root.AssemblyAngularVelocity = Vector3.zero
            end)
            if not moved then
                stopAutoKill("Target approach failed; stopped", moveError)
                if VoidState then setVoid(false, false) end
                return
            end
            ApproachPosition = destination.Position
            if VoidState then
                VoidState.CombatPosition = root.Position
                VoidState.RetreatUntil = nil
                if Settings.CombatMove and not VoidState.CombatStartedAt then
                    VoidState.CombatStartedAt = now
                    VoidState.CombatDeadline = now + VoidCombat.MaxExposure
                end
                refreshVoidLabel()
            end
            ApproachTarget = targetCharacter
            ApproachPending = true
            ApproachCheckAt = now + CombatMovement.LandingDelay
            NextApproachAt = now + (Settings.CombatMove and CombatMovement.Interval or 1)
            NextShotAt = math.max(NextShotAt, ApproachCheckAt)
            CombatMovement.NextAt = now + CombatMovement.Interval
            CombatMovement.ShotsSinceMove = 0
            lockAutoKillCamera(true)
            AutoStatus.Text = "Approached " .. target.Name .. "; aligning"
            return
        end
    end

    if weaponPause then AutoStatus.Text = weaponPause; return end
    local aimPart, pathIssue = selectShotPart(character, targetCharacter, handle, root, now)
    if not aimPart then
        CombatMovement.Recover = true
        AutoStatus.Text = pathIssue
        return
    end
    AutoAimPart = aimPart
    if not lockAutoKillCamera() then
        CombatMovement.Recover = true
        AutoStatus.Text = "Aligning crosshair with " .. target.Name
        return
    end
    local feedback = ShotFeedback[gun]
    if not feedback or feedback.Ammo ~= ammo then
        feedback = { Ammo = ammo, Attempts = 0, NextProbe = 0, WindowStart = now }
        ShotFeedback[gun] = feedback
    end
    if feedback.Attempts >= 8 and now < feedback.NextProbe then
        AutoStatus.Text = "Waiting for shot confirmation"
        return
    end
    local callbackAim, aimMode = installWeaponAim(now >= NextShotAt)
    aimMode = callbackAim and ("camera aimlock + " .. aimMode) or "camera aimlock"
    -- Normal Tool activation only. Weapon scripts determine actual damage.
    if now >= NextShotAt then
        NextShotAt = nextShotDeadline(NextShotAt, now, firingInterval())
        feedback.Attempts = feedback.Attempts + 1
        if feedback.Attempts >= 8 and now - feedback.WindowStart >= 0.5 then feedback.NextProbe = now + 0.5 end
        RuntimeCounts.ShotAttempts = RuntimeCounts.ShotAttempts + 1
        if CombatMovement.ShotsSinceMove == 0 then CombatMovement.NextAt = now + CombatMovement.Interval end
        CombatMovement.ShotsSinceMove = CombatMovement.ShotsSinceMove + 1
        CombatMovement.FiredOnce = true
        CombatMovement.Recover, CombatMovement.RecoveryAttempts = false, 0
        FiringTool = gun
        local ok, message = pcall(gun.Activate, gun)
        if not ok then
            stopAutoKill("Weapon activation failed; stopped", message)
            return
        end
        AutoStatus.Text = "Firing at " .. target.Name .. " (" .. aimMode .. ")"
        if VoidState and Settings.CombatMove then
            VoidState.PendingShot = { Gun = gun, Ammo = ammo, Target = targetCharacter,
                Deadline = math.min(now + VoidCombat.FeedbackWindow, VoidState.CombatDeadline or math.huge) }
            refreshVoidLabel()
        end
    end
end

RunService:BindToRenderStep(AimStepName, Enum.RenderPriority.Camera.Value + 1, function(dt)
    RenderFrame = RenderFrame + 1
    if not releaseGun() then
        if Settings.AutoKill then stopAutoKill("Weapon release failed; stopped") end
        ManualFire.Held = false
        Settings.RapidFire = false
        ToggleRefresh.RapidFire()
        WeaponStatus.Text = "Rapid fire stopped: release error"
        saveState()
    end
    AutoAimScreenReady = false
    if not Settings.AutoKill then AutoAimPart = nil end
    if CapturingBinding and not VoidState then return end
    Camera = workspace.CurrentCamera
    local character = LocalPlayer.Character
    local humanoid = character and character:FindFirstChildOfClass("Humanoid")
    if VoidState then
        if character ~= VoidState.Character or not humanoid or humanoid.Health <= 0 then
            setVoid(false, false)
        else
            local reason, returnCharacter = VoidRuntime.Check(VoidState)
            if reason then
                VoidRuntime.LastIssue = reason
                Settings.AutoKill = false
                AutoAimPart = nil
                ToggleRefresh.AutoKill()
                setVoid(false, returnCharacter)
                saveState()
                warn("[Ders Hood] Void: " .. reason)
                return
            end
            local waitingForRetreat = VoidCombat.Update(VoidState, os.clock())
            if not VoidState then return end
            local retreating = ReloadRetreat.Update(character)
            if not VoidState then return end
            if not Camera then return end
            updateVoid(dt)
            if retreating or waitingForRetreat then return end
            if Settings.AutoKill and not CapturingBinding and VoidWindowActive
                and not UserInputService:GetFocusedTextBox() and not GuiService.MenuIsOpen then
                updateAutoKill(character)
                AimStatus.Text = AutoAimPart and ("Target locked: " .. AutoTargetLock.Player.Name) or "Waiting for target aim"
            end
            if not Settings.AutoKill and VoidState and not VoidRuntime.Park(VoidState) then setVoid(false, false) end
            return
        end
    end
    if Unloaded or not Camera or not character or not character.Parent or not humanoid or humanoid.Health <= 0 then
        AimTarget = nil
        AimStatus.Text = "Hold " .. bindingText("AimHold") .. " to aim | inactive"
        AutoStatus.Text = "Waiting for a living character"
        return
    end
    if UserInputService:GetFocusedTextBox() or GuiService.MenuIsOpen then return end
    if Settings.AutoKill then
        updateAutoKill(character)
        AimStatus.Text = AutoAimPart and ("Target locked: " .. AutoTargetLock.Player.Name) or "Waiting for target aim"
        return
    end
    if not Settings.Aimlock or not Aiming then
        AimTarget = nil
        AimStatus.Text = "Hold " .. bindingText("AimHold") .. " to aim | inactive"
        updateManualWeapon(character)
        return
    end
    local head = getAimHead(AimTarget)
    if not head then
        AimTarget = selectAimTarget()
        head = getAimHead(AimTarget)
    end
    if head then
        Camera.CFrame = CFrame.lookAt(Camera.CFrame.Position, head.Position)
        AimStatus.Text = "Locked: " .. AimTarget.Name .. " | release " .. bindingText("AimHold")
    else
        AimStatus.Text = "Hold " .. bindingText("AimHold") .. " to aim | searching"
    end
    updateManualWeapon(character)
end)

-- Local diagnostics module: snapshots only; no remote calls or new bindings.
local RuntimeDiagnostics = {}
function RuntimeDiagnostics.Snapshot()
    local target, matchMessage = resolveAutoKillTarget()
    local character = LocalPlayer.Character
    local gun, equipped
    if character then gun, equipped = findGun(character) end
    local counters = {}
    for name, value in pairs(RuntimeCounts) do counters[name] = value end
    local activeCallbacks = 0
    if type(getcallbackvalue) == "function" then
        for remote, binding in pairs(WeaponAimBindings) do
            local ok, callback = pcall(getcallbackvalue, remote, "OnClientInvoke")
            if ok and callback == binding.wrapper then activeCallbacks = activeCallbacks + 1 end
        end
    end
    return {
        AutoKill = Settings.AutoKill,
        Status = AutoStatus.Text,
        TargetQuery = Settings.AutoKillTarget,
        ResolvedTarget = target and target.Name or "",
        TargetIssue = matchMessage or "",
        Gun = gun and gun.Name or "",
        Equipped = equipped == true,
        Ammo = gun and ammoValue(gun, "Ammo") or -1,
        CallbackReaderAvailable = type(getcallbackvalue) == "function",
        ActiveAimCallbacks = activeCallbacks,
        Fly = Settings.Fly,
        Void = VoidState ~= nil,
        VoidIssue = VoidRuntime.LastIssue,
        VoidPhase = VoidState and (ReloadRetreat.Active and "reload" or (VoidState.CombatPosition and "combat" or "parked")) or "off",
        LockedTarget = AutoTargetLock and AutoTargetLock.Player.Name or "",
        CrosshairAligned = AutoAimScreenReady,
        RapidFire = Settings.RapidFire,
        AutoReload = Settings.AutoReload,
        ReloadVoid = Settings.ReloadVoid,
        ReloadRetreatActive = ReloadRetreat.Active ~= nil,
        ReloadRetreatIssue = ReloadRetreat.LastIssue,
        CombatMove = Settings.CombatMove,
        CombatMoveIssue = CombatMovement.Issue,
        CombatPositionIndex = CombatMovement.Index,
        VoidShotPending = VoidState ~= nil and VoidState.PendingShot ~= nil,
        VoidExposureMs = VoidState and VoidState.CombatStartedAt
            and math.max(0, os.clock() - VoidState.CombatStartedAt) * 1000 or 0,
        LastVoidExposureMs = VoidState and VoidState.LastExposureMs or 0,
        RecoveringAim = Settings.AutoKill and Settings.CombatMove and CombatMovement.Recover,
        RecoveryAttempts = CombatMovement.RecoveryAttempts,
        FireIntervalMs = Settings.FireIntervalMs,
        AimPart = AutoAimPart and AutoAimPart.Name or "",
        ObservedTargetHealth = CombatProgress.Health or -1,
        ObservedHealthLoss = CombatProgress.ObservedHealthLoss or 0,
        ObservedAmmoConsumed = CombatProgress.AmmoConsumed or 0,
        ObservedTargetDowned = CombatProgress.Downed == true,
        Executor = ExecutorName,
        PerformanceMode = Settings.PerformanceMode,
        PerformanceProfile = Settings.PerformanceMode and "XENO-optimized" or "Normal",
        Performance = { DrawingWrites = Perf.DrawingWrites, ESPUpdates = Perf.ESPUpdates, BoundsBuilds = Perf.BoundsBuilds,
            BodyScans = Perf.BodyScans, GeometryTransforms = Perf.GeometryTransforms,
            AimBindingReads = Perf.AimBindingReads, CameraSolves = Perf.CameraSolves },
        WeaponStatus = WeaponStatus.Text,
        Unloaded = Unloaded,
        Counters = counters,
        ServerAcceptance = "unverified",
    }
end
Controller.GetDiagnostics = RuntimeDiagnostics.Snapshot

function Controller.Unload()
    if Unloaded then
        return
    end
    Unloaded = true
    for object in pairs(MotionTweens) do cancelMotion(object) end
    setVoid(false)
    Flight.OnUnload = nil
    Flight.OnChanged = nil
    Flight.Unload()
    Settings.Fly = false
    releaseInput()
    restoreWeaponAim()
    saveState()
    RunService:UnbindFromRenderStep(AimStepName)
    for _, connection in ipairs(Connections) do
        connection:Disconnect()
    end
    for player in pairs(Entries) do
        removePlayer(player)
    end
    Gui:Destroy()
    if shared.DersHood == Controller then
        shared.DersHood = nil
    end
end

connect(UnloadButton.Activated, Controller.Unload)
connect(Gui.Destroying, Controller.Unload)
shared.DersHood = Controller

connect(Players.PlayerAdded, addPlayer)
connect(Players.PlayerRemoving, removePlayer)
for _, player in ipairs(Players:GetPlayers()) do
    addPlayer(player)
end

-- Re-read each character and the active camera so respawns/replacements recover.
connect(RunService.Heartbeat, function(dt)
    Camera = workspace.CurrentCamera
    if PositionNeedsClamp and Camera then
        Panel.Position = clampPanelPosition(Panel.Position)
        PositionNeedsClamp = false
    end
    Perf.ESPUpdates = Perf.ESPUpdates + 1
    for player, entry in pairs(Entries) do
        updatePlayer(player, entry)
    end
end)

Gui.Parent = LocalPlayer:WaitForChild("PlayerGui")
if PanelShown then
    Panel.Visible = false
    revealPanel()
end
