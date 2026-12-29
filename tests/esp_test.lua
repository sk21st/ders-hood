-- Workspace root: lua DersHood/tests/esp_test.lua; project root: lua tests/esp_test.lua
local HubScriptPath = arg[1] or debug.getinfo(1,"S").source:sub(2):gsub("\\","/"):gsub("tests/esp_test%.lua$","DersHood.lua")
local function signal()
    local event = { listeners = {} }
    function event:Connect(callback)
        local connection = { Connected = true, callback = callback }
        function connection:Disconnect()
            self.Connected = false
        end
        table.insert(self.listeners, connection)
        return connection
    end
    function event:Fire(...)
        for _, connection in ipairs(self.listeners) do
            if connection.Connected then
                connection.callback(...)
            end
        end
    end
    return event
end

local Vector = {}
Vector.__index = function(value, key)
    if key == "Magnitude" then
        return math.sqrt(value.X ^ 2 + value.Y ^ 2 + value.Z ^ 2)
    end
    return Vector[key]
end
local function vector(x, y, z)
    return setmetatable({ X = x or 0, Y = y or 0, Z = z or 0 }, Vector)
end
Vector.__sub = function(a, b)
    return vector(a.X - b.X, a.Y - b.Y, a.Z - b.Z)
end
Vector.__add = function(a, b) return vector(a.X + b.X, a.Y + b.Y, a.Z + b.Z) end
Vector.__mul = function(a, b) return vector(a.X * b, a.Y * b, a.Z * b) end
Vector.__div = function(a, b) return vector(a.X / b, a.Y / b, a.Z / b) end
Vector.Unit = nil
local vectorIndex = Vector.__index
Vector.__index = function(value, key)
    if key == "Unit" then return value * (1 / value.Magnitude) end
    return vectorIndex(value, key)
end
local Frame = {}
Frame.__index = Frame
local function frame(x, y, z)
    if type(x) == "table" then x, y, z = x.X, x.Y, x.Z end
    return setmetatable({ Position = vector(x, y, z) }, Frame)
end
Frame.__mul = function(a, b)
    local result = frame(a.Position + a:VectorToWorldSpace(b.Position))
    if a.BackVector or b.BackVector then
        result.RightVector = a:VectorToWorldSpace(b.RightVector)
        result.UpVector = a:VectorToWorldSpace(b.UpVector)
        result.BackVector = a:VectorToWorldSpace(b.BackVector or vector(0,0,1))
        result.LookVector = result.BackVector * -1
    end
    result.AimedAt = a.AimedAt or b.AimedAt
    return result
end
Frame.LookVector = vector(0, 0, -1)
Frame.RightVector = vector(1, 0, 0)
Frame.UpVector = vector(0, 1, 0)
Frame.Rotation = frame(0, 0, 0)
function Frame:VectorToObjectSpace(direction)
    if not self.BackVector then return direction end
    local function dot(a,b) return a.X*b.X+a.Y*b.Y+a.Z*b.Z end
    return vector(dot(self.RightVector,direction),dot(self.UpVector,direction),dot(self.BackVector,direction))
end
function Frame:VectorToWorldSpace(direction)
    if not self.BackVector then return direction end
    return self.RightVector*direction.X+self.UpVector*direction.Y+self.BackVector*direction.Z
end
function Frame:Inverse()
    local result = frame(self:VectorToObjectSpace(self.Position * -1))
    if self.BackVector then
        result.RightVector = vector(self.RightVector.X,self.UpVector.X,self.BackVector.X)
        result.UpVector = vector(self.RightVector.Y,self.UpVector.Y,self.BackVector.Y)
        result.BackVector = vector(self.RightVector.Z,self.UpVector.Z,self.BackVector.Z)
        result.LookVector = result.BackVector * -1
    end
    return result
end
function Frame:PointToObjectSpace(point) return self:VectorToObjectSpace(point - self.Position) end

local function character(z)
    local model = { Parent = true, ChildAdded = signal(), ChildRemoved = signal() }
    local function part(y)
        return {
            Position = vector(0, y, z), CFrame = frame(0, y, z), Size = vector(2, 2, 1),
            Parent = model, Anchored = false, CanCollide = y > 0, AssemblyMass = 10,
            IsA = function(_, kind) return kind == "BasePart" end,
        }
    end
    model.Head = part(3)
    model.Head.Name = "Head"
    model.HumanoidRootPart = part(0)
    model.HumanoidRootPart.Name = "HumanoidRootPart"
    model.Humanoid = { Health = 100, Parent = model, AutoRotate = true, PlatformStand = false,
        WalkSpeed = 16, JumpPower = 50, JumpHeight = 7.2, UseJumpPower = true, MaxSlopeAngle = 89 }
    function model.Humanoid:ChangeState(state) self.state = state end
    function model.Humanoid:EquipTool(tool)
        self.equipCalls = (self.equipCalls or 0) + 1
        if tool.Parent and tool.Parent.tools then
            for index, item in ipairs(tool.Parent.tools) do
                if item == tool then table.remove(tool.Parent.tools, index); break end
            end
        end
        tool.Parent = self.Parent
        self.Parent.Gun = tool
    end
    function model:FindFirstChild(name) return self[name] end
    function model:FindFirstChildOfClass(name) return self[name] end
    function model:GetBoundingBox() return self.HumanoidRootPart.CFrame, vector(4, 6, 2) end
    function model:GetPivot() return self.HumanoidRootPart.CFrame end
    function model:Clone()
        local proxy = character(z)
        proxy.children = {}
        proxy.pivot = self:GetPivot()
        function proxy:GetPivot() return self.pivot end
        function proxy:PivotTo(value) self.pivot = value end
        function proxy:FindFirstChildOfClass(name) return self[name] end
        function proxy.Humanoid:Move(direction, relativeToCamera)
            self.MoveDirection = direction
            self.relativeToCamera = relativeToCamera
            -- Stand in for engine walking; physics/collision behavior needs Studio.
            proxy.pivot = frame(proxy.pivot.Position + direction * self.WalkSpeed / 60)
            proxy.HumanoidRootPart.Position = proxy.pivot.Position
        end
        for _, kind in ipairs({ "LuaSourceContainer", "Tool", "BasePart" }) do
            local object = kind == "BasePart" and proxy.HumanoidRootPart or { kind = kind }
            object.kind = kind
            function object:IsA(value) return self.kind == value end
            function object:Destroy() self.destroyed = true end
            table.insert(proxy.children, object)
        end
        table.insert(proxy.children, proxy.Head)
        function proxy:GetDescendants() return self.children end
        function proxy:Destroy() self.destroyed = true; self.Parent = nil end
        self.lastClone = proxy
        return proxy
    end
    function model:PivotTo(destination)
        self.HumanoidRootPart.CFrame = destination
        self.HumanoidRootPart.Position = destination.Position
    end
    function model:GetChildren()
        local children = { self.Head, self.HumanoidRootPart }
        if self.Gun then table.insert(children, self.Gun) end
        return children
    end
    return model
end

local Instances, Drawings = {}, {}
local DrawingWriteCount = 0
local Object = {}
Object.__index = Object
function Object:Destroy()
    if self.destroyed then return end
    self.destroyed = true
    self.Destroying:Fire()
end
local function instance(kind, parent)
    local object = setmetatable({
        ClassName = kind, Parent = parent, Visible = true,
        Activated = signal(), Destroying = signal(), InputBegan = signal(), InputEnded = signal(),
        MouseEnter = signal(), MouseLeave = signal(), FocusLost = signal(),
    }, Object)
    table.insert(Instances, object)
    return object
end

local playerGui = {}
local localPlayer = { Name = "Local", Character = character(20), CharacterRemoving = signal() }
local backpack = { tools = {} }
function backpack:GetChildren() return self.tools end
localPlayer.Backpack = backpack
function localPlayer:FindFirstChild(name) return self[name] end
function localPlayer:WaitForChild(name)
    assert(name == "PlayerGui")
    return playerGui
end
local remotePlayer = { Name = "Remote", Character = character(20) }
local players = { LocalPlayer = localPlayer, PlayerAdded = signal(), PlayerRemoving = signal() }
local roster = { localPlayer, remotePlayer }
function players:GetPlayers() return roster end
local runService = { Heartbeat = signal(), PreSimulation = signal(), PostSimulation = signal(), bindings = {} }
function runService:BindToRenderStep(name, priority, callback)
    assert(not self.bindings[name], "Duplicate render binding")
    self.bindings[name] = { priority = priority, callback = callback }
end
function runService:UnbindFromRenderStep(name)
    self.bindings[name] = nil
end
local inputService = {
    InputBegan = signal(), InputChanged = signal(), InputEnded = signal(),
    WindowFocusReleased = signal(), WindowFocused = signal(), TextBoxFocused = signal(),
    mouse = vector(100, 133),
    keys = {},
}
function inputService:GetMouseLocation() return self.mouse end
function inputService:GetFocusedTextBox() return self.focusedTextBox end
function inputService:IsKeyDown(key) return self.keys[key] or false end
local guiService = { MenuIsOpen = false, MenuOpened = signal(), MotionChanged = signal() }
function guiService:GetGuiInset() return vector(0, 36), vector(0, 0) end
function guiService:GetPropertyChangedSignal(name)
    assert(name == "ReducedMotionEnabled")
    return self.MotionChanged
end
local function camera()
    return {
        CFrame = frame(0, 0, 0),
        Focus = frame(0, 0, 20), CameraType = "Custom",
        ViewportSize = vector(800, 600),
        WorldToViewportPoint = function(self, point)
            if self.misaligned then return vector(0, 0, 20), true end
            if self.CFrame.BackVector then
                local p = self.CFrame:PointToObjectSpace(point)
                local depth = -p.Z
                local screen = vector(400+p.X*380/depth,300-p.Y*380/depth,depth)
                return screen, depth>0 and screen.X>=0 and screen.X<800 and screen.Y>=0 and screen.Y<600
            end
            if self.CFrame.AimedAt == point and not self.misaligned then
                local aim = self.aimPixel or (self.cursorAim and (inputService.mouse - vector(0, 36))) or vector(400, 300)
                return vector(aim.X, aim.Y, 20), true
            end
            return vector(100 + point.X, 100 - point.Y, point.Z), point.Z > 0
        end,
        ViewportPointToRay = function(self, x, y)
            self.aimPixel = vector(x, y)
            return { Direction = self.CFrame:VectorToWorldSpace(vector((x-400)/380,-(y-300)/380,-1).Unit) }
        end,
    }
end

-- Mock HttpService serialization with immutable payload snapshots. Roblox owns
-- the JSON parser; these tests exercise our file handling and schema validation.
local function copy(value)
    if type(value) ~= "table" then return value end
    local result = {}
    for key, item in pairs(value) do result[key] = copy(item) end
    return result
end
local Storage = { files = {}, payloads = {}, writes = 0, nextId = 0 }
local Warnings = {}
local httpService = {}
function httpService:JSONEncode(value)
    if Storage.failEncode then error("Encoding failed") end
    Storage.nextId = Storage.nextId + 1
    local token = "mock-json:" .. Storage.nextId
    Storage.payloads[token] = copy(value)
    return token
end
function httpService:JSONDecode(value)
    if not Storage.payloads[value] then error("Malformed JSON") end
    return copy(Storage.payloads[value])
end
local function readFile(path)
    if Storage.failRead then error("Read failed") end
    assert(Storage.files[path], "Missing file")
    return Storage.files[path]
end
local function writeFile(path, contents)
    if Storage.failWrite then error("Write failed") end
    Storage.files[path] = contents
    Storage.writes = Storage.writes + 1
end
local function isFile(path) return Storage.files[path] ~= nil end
local Clock = 0
local RayHit = nil
local replicatedStorage = {}
function replicatedStorage:FindFirstChild(name) return self[name] end

local tweenService = { created = {}, deferred = false }
function tweenService:Create(object, info, goals)
    local tween = { object = object, info = info, goals = goals, Completed = signal() }
    function tween:Complete()
        if self.cancelled or self.finished then return end
        self.finished = true
        for key, value in pairs(self.goals) do self.object[key] = value end
        self.Completed:Fire("Completed")
    end
    function tween:Play()
        if not tweenService.deferred then self:Complete() end
    end
    function tween:Cancel()
        self.cancelled = true
        self.Completed:Fire("Cancelled")
    end
    table.insert(self.created, tween)
    return tween
end

local environment = setmetatable({
    game = {
        PlaceId = 0,
        GetService = function(_, name)
            if name == "Players" then return players end
            if name == "RunService" then return runService end
            if name == "UserInputService" then return inputService end
            if name == "GuiService" then return guiService end
            if name == "HttpService" then return httpService end
            if name == "ReplicatedStorage" then return replicatedStorage end
            if name == "TweenService" then return tweenService end
            error("Unexpected service " .. name)
        end,
    },
    workspace = {
        CurrentCamera = camera(), Gravity = 196.2,
        FindFirstChild = function(self, name) return self[name] end,
        Raycast = function() return RayHit end,
    },
    shared = {},
    readfile = readFile, writefile = writeFile, isfile = isFile,
    Drawing = {
        new = function(kind)
            local values = { kind = kind, TextBounds = vector(40, 20) }
            local object = setmetatable({}, { __index=values, __newindex=function(_,key,value)
                DrawingWriteCount=DrawingWriteCount+1
                values[key]=value
            end })
            function object:Remove()
                assert(not self.removed, "Drawing removed twice")
                self.removed = true
            end
            table.insert(Drawings, object)
            return object
        end,
    },
    Instance = { new = instance },
    Vector2 = { new = vector },
    Vector3 = { new = vector, zero = vector(0, 0, 0) },
    RaycastParams = { new = function() return {} end },
    CFrame = {
        fromMatrix = function(position, right, up, back)
            local result = frame(position)
            result.RightVector, result.UpVector, result.BackVector = right, up, back
            result.LookVector = back * -1
            return result
        end,
        new = frame,
        lookAt = function(origin, target)
            local result = frame(origin.X, origin.Y, origin.Z)
            result.AimedAt = target
            return result
        end,
    },
    Color3 = { fromRGB = function(r, g, b) return { r, g, b } end },
    UDim = { new = function(...) return { ... } end },
    UDim2 = {
        new = function(xs, xo, ys, yo)
            return { X = { Scale = xs, Offset = xo }, Y = { Scale = ys, Offset = yo } }
        end,
        fromOffset = function(x, y)
            return { X = { Scale = 0, Offset = x }, Y = { Scale = 0, Offset = y } }
        end,
    },
    Enum = {
        EasingStyle = { Quart = "Quart" },
        EasingDirection = { Out = "Out" },
        PlaybackState = { Completed = "Completed" },
        ApplyStrokeMode = { Border = "Border" },
        ZIndexBehavior = { Sibling = "Sibling" },
        Font = { GothamSemibold = "GothamSemibold" },
        TextXAlignment = { Left = "Left" },
        UserInputType = {
            MouseButton1 = "MouseButton1", MouseButton2 = "MouseButton2", MouseButton3 = "MouseButton3",
            MouseMovement = "MouseMovement", Touch = "Touch",
        },
        RenderPriority = { Camera = { Value = 200 } },
        KeyCode = setmetatable({}, { __index = function(_, key) return key end }),
        HumanoidStateType = { Physics = "Physics", GettingUp = "GettingUp", Jumping = "Jumping",
            Freefall = "Freefall", Climbing = "Climbing", Swimming = "Swimming", Seated = "Seated" },
        AnimationPriority = { Idle = "Idle", Movement = "Movement", Action = "Action" },
        ActuatorRelativeTo = { World = "World" },
        VelocityConstraintMode = { Vector = "Vector" },
        OrientationAlignmentMode = { OneAttachment = "OneAttachment" },
        ForceLimitMode = { Magnitude = "Magnitude" },
        CameraType = { Scriptable = "Scriptable", Custom = "Custom" },
        MouseBehavior = { LockCenter = "LockCenter", Default = "Default" },
        RaycastFilterType = { Exclude = "Exclude" },
    },
    TweenInfo = { new = function(time, style, direction) return { Time = time, Style = style, Direction = direction } end },
    math = setmetatable({ atan2 = function(y,x) return math.atan(y,x) end,
        clamp = function(n, low, high) return math.max(low, math.min(n, high)) end }, { __index = math }),
    warn = function(message) table.insert(Warnings, message) end,
    print = function() end,
    typeof = function(value) return getmetatable(value) == Vector and "Vector3" or type(value) end,
    os = { clock = function() return Clock end },
}, { __index = _G })

local passed = 0
local function check(name, callback)
    callback()
    passed = passed + 1
    print("PASS " .. name)
end
local function run()
    assert(loadfile(HubScriptPath, "t", environment))()
end
local function find(name)
    for index = #Instances, 1, -1 do
        if Instances[index].Name == name and not Instances[index].destroyed then
            return Instances[index]
        end
    end
    error("Missing UI object " .. name)
end
local function tick() runService.Heartbeat:Fire() end
local function render()
    for _, binding in pairs(runService.bindings) do binding.callback() end
end
local function input(kind, x, y)
    return { UserInputType = kind, Position = vector(x or 0, y or 0) }
end
local rightMouse = input("MouseButton2")
local function pressRMB(processed) inputService.InputBegan:Fire(rightMouse, processed or false) end
local function releaseRMB() inputService.InputEnded:Fire(rightMouse) end
local function resetCamera() environment.workspace.CurrentCamera = camera() end
local function assertHidden(first, last)
    for index = first or 1, last or #Drawings do
        assert(not Drawings[index].Visible, "Drawing is visible: " .. index)
    end
end

run()
check("standalone startup excludes the local player", function()
    assert(#Drawings == 13)
    assert(find("DersHood").Parent == playerGui)
    assert(find("EnabledToggle").Text == "Player ESP: ON")
    assert(find("ShowNameToggle").Text == "Show Names: ON")
end)
check("draws twelve edges and a username", function()
    tick()
    for index = 1, 12 do assert(Drawings[index].Visible) end
    assert(Drawings[13].Visible and Drawings[13].Text == "Remote")
end)
check("names toggle leaves boxes visible", function()
    find("ShowNameToggle").Activated:Fire()
    assert(not Drawings[13].Visible)
    tick()
    assert(Drawings[1].Visible and not Drawings[13].Visible)
    find("ShowNameToggle").Activated:Fire()
    tick()
    assert(Drawings[13].Visible)
end)
check("master toggle hides immediately and retains names preference", function()
    find("EnabledToggle").Activated:Fire()
    assertHidden()
    find("ShowNameToggle").Activated:Fire()
    tick()
    assertHidden()
    find("EnabledToggle").Activated:Fire()
    tick()
    assert(Drawings[1].Visible and not Drawings[13].Visible)
    find("ShowNameToggle").Activated:Fire()
end)
check("missing character hides all drawings", function()
    remotePlayer.Character = nil
    tick()
    assertHidden()
end)
check("respawn restores drawings", function()
    remotePlayer.Character = character(25)
    tick()
    assert(Drawings[1].Visible and Drawings[13].Visible)
end)
check("incomplete streamed character hides and recovers", function()
    local head = remotePlayer.Character.Head
    remotePlayer.Character.Head = nil
    tick()
    assertHidden()
    remotePlayer.Character.Head = head
    tick()
    assert(Drawings[1].Visible)
end)
check("dead characters hide", function()
    remotePlayer.Character.Humanoid.Health = 0
    tick()
    assertHidden()
    remotePlayer.Character.Humanoid.Health = 100
end)
check("characters beyond maximum distance hide", function()
    remotePlayer.Character = character(26000)
    tick()
    assertHidden()
end)
check("characters behind the camera hide", function()
    remotePlayer.Character = character(-20)
    tick()
    assertHidden()
    remotePlayer.Character = character(20)
end)
check("offscreen characters hide", function()
    environment.workspace.CurrentCamera.WorldToViewportPoint = function(_, point)
        return vector(10000, 10000, point.Z), false
    end
    tick()
    assertHidden()
end)
check("camera loss and replacement recover", function()
    environment.workspace.CurrentCamera = nil
    tick()
    assertHidden()
    environment.workspace.CurrentCamera = camera()
    tick()
    assert(Drawings[1].Visible and Drawings[13].Visible)
end)
check("player join creates one drawing set", function()
    local newcomer = { Name = "New", Character = character(30) }
    players.PlayerAdded:Fire(newcomer)
    players.PlayerAdded:Fire(newcomer)
    assert(#Drawings == 26)
    tick()
    assert(Drawings[26].Text == "New" and Drawings[26].Visible)
    players.PlayerRemoving:Fire(newcomer)
    for index = 14, 26 do assert(Drawings[index].removed) end
end)
check("player departure removes drawings", function()
    players.PlayerRemoving:Fire(remotePlayer)
    for index = 1, 13 do assert(Drawings[index].removed) end
    players.PlayerAdded:Fire(remotePlayer)
    tick()
end)
check("hide/show keeps its button and ESP active", function()
    local panel = find("DersHoodControls")
    local button = find("ToggleUI")
    button.Activated:Fire()
    assert(not panel.Visible and button.Visible and button.Text == "Show Ders Hood UI")
    tick()
    assert(Drawings[#Drawings].Visible)
    button.Activated:Fire()
    assert(panel.Visible and button.Text == "Hide Ders Hood UI")
end)
check("mouse drag moves the panel from its title", function()
    local panel = find("DersHoodControls")
    local start = panel.Position
    find("DragHandle").InputBegan:Fire(input("MouseButton1", 20, 60))
    inputService.InputChanged:Fire(input("MouseMovement", 80, 120))
    assert(panel.Position.X.Offset == start.X.Offset + 60)
    assert(panel.Position.Y.Offset == start.Y.Offset + 60)
    inputService.InputEnded:Fire(input("MouseButton1"))
    local position = panel.Position
    inputService.InputChanged:Fire(input("MouseMovement", 120, 160))
    assert(panel.Position == position)
end)
check("drag clamps the full panel inside the viewport", function()
    local panel = find("DersHoodControls")
    find("DragHandle").InputBegan:Fire(input("MouseButton1", 0, 0))
    inputService.InputChanged:Fire(input("MouseMovement", 10000, 10000))
    assert(panel.Position.X.Offset == 550 and panel.Position.Y.Offset == 564 - panel.Size.Y.Offset)
    inputService.InputChanged:Fire(input("MouseMovement", -10000, -10000))
    assert(panel.Position.X.Offset == 0 and panel.Position.Y.Offset == 0)
    inputService.InputEnded:Fire(input("MouseButton1"))
end)
check("touch drag ignores other fingers and ends on release", function()
    local panel = find("DersHoodControls")
    local touch = input("Touch", 20, 20)
    local other = input("Touch", 90, 90)
    find("DragHandle").InputBegan:Fire(touch)
    local position = panel.Position
    find("DragHandle").InputBegan:Fire(other)
    inputService.InputChanged:Fire(other)
    assert(panel.Position == position)
    touch.Position = vector(70, 80)
    inputService.InputChanged:Fire(touch)
    assert(panel.Position.X.Offset == 50 and panel.Position.Y.Offset == 60)
    inputService.InputEnded:Fire(other)
    touch.Position = vector(80, 90)
    inputService.InputChanged:Fire(touch)
    assert(panel.Position.X.Offset == 60 and panel.Position.Y.Offset == 70)
    inputService.InputEnded:Fire(touch)
    position = panel.Position
    touch.Position = vector(100, 100)
    inputService.InputChanged:Fire(touch)
    assert(panel.Position == position)
end)
check("hiding during a drag cancels that drag", function()
    local panel = find("DersHoodControls")
    find("DragHandle").InputBegan:Fire(input("MouseButton1", 20, 20))
    find("ToggleUI").Activated:Fire()
    find("ToggleUI").Activated:Fire()
    local position = panel.Position
    inputService.InputChanged:Fire(input("MouseMovement", 200, 200))
    assert(panel.Position == position)
end)
check("aimlock starts disabled and RMB alone does nothing", function()
    assert(find("AimlockToggle").Text == "Aimlock: OFF")
    resetCamera()
    local before = environment.workspace.CurrentCamera.CFrame
    pressRMB()
    render()
    assert(environment.workspace.CurrentCamera.CFrame == before)
    releaseRMB()
end)
check("enabled aimlock waits for RMB", function()
    find("AimlockToggle").Activated:Fire()
    assert(find("AimlockToggle").Text == "Aimlock: ON")
    local before = environment.workspace.CurrentCamera.CFrame
    render()
    assert(environment.workspace.CurrentCamera.CFrame == before)
    assert(runService.bindings["DersHood-Aimlock"].priority == 201)
end)
check("holding RMB aims at the remote player's head", function()
    pressRMB()
    render()
    assert(environment.workspace.CurrentCamera.CFrame.AimedAt == remotePlayer.Character.Head.Position)
    assert(find("AimStatus").Text:find("Locked: Remote", 1, true))
    assert(environment.workspace.CurrentCamera.CFrame.Position.Magnitude == 0)
end)
check("releasing RMB stops immediately", function()
    releaseRMB()
    resetCamera()
    local before = environment.workspace.CurrentCamera.CFrame
    render()
    assert(environment.workspace.CurrentCamera.CFrame == before)
    assert(find("AimStatus").Text == "Hold RMB to aim | inactive")
end)
check("processed input and text entry do not start aimlock", function()
    pressRMB(true)
    render()
    assert(not environment.workspace.CurrentCamera.CFrame.AimedAt)
    inputService.focusedTextBox = {}
    pressRMB()
    render()
    assert(not environment.workspace.CurrentCamera.CFrame.AimedAt)
    inputService.focusedTextBox = nil
    releaseRMB()
end)
check("target acquisition honors the cursor radius", function()
    inputService.mouse = vector(1000, 1000)
    pressRMB()
    render()
    assert(not environment.workspace.CurrentCamera.CFrame.AimedAt)
    assert(find("AimStatus").Text:find("searching", 1, true))
    releaseRMB()
    inputService.mouse = vector(100, 133)
end)
check("a nearer player does not steal an existing lock", function()
    local newcomer = { Name = "Nearer", Character = character(30) }
    newcomer.Character.Head.Position = vector(49, 3, 30)
    pressRMB()
    render()
    players.PlayerAdded:Fire(newcomer)
    inputService.mouse = vector(149, 133)
    render()
    assert(environment.workspace.CurrentCamera.CFrame.AimedAt == remotePlayer.Character.Head.Position)
    releaseRMB()
    pressRMB()
    render()
    assert(environment.workspace.CurrentCamera.CFrame.AimedAt == newcomer.Character.Head.Position)
    players.PlayerRemoving:Fire(newcomer)
    render()
    assert(environment.workspace.CurrentCamera.CFrame.AimedAt == remotePlayer.Character.Head.Position)
    releaseRMB()
    inputService.mouse = vector(100, 133)
end)
check("aimlock works with ESP disabled and UI hidden", function()
    find("EnabledToggle").Activated:Fire()
    find("ToggleUI").Activated:Fire()
    resetCamera()
    pressRMB()
    render()
    assert(environment.workspace.CurrentCamera.CFrame.AimedAt == remotePlayer.Character.Head.Position)
    find("ToggleUI").Activated:Fire()
    find("EnabledToggle").Activated:Fire()
    releaseRMB()
end)
check("dead and missing targets do not move the camera", function()
    pressRMB()
    remotePlayer.Character.Humanoid.Health = 0
    resetCamera()
    render()
    assert(not environment.workspace.CurrentCamera.CFrame.AimedAt)
    local saved = remotePlayer.Character
    remotePlayer.Character = nil
    render()
    assert(not environment.workspace.CurrentCamera.CFrame.AimedAt)
    remotePlayer.Character = character(20)
    render()
    assert(environment.workspace.CurrentCamera.CFrame.AimedAt == remotePlayer.Character.Head.Position)
    assert(saved ~= remotePlayer.Character)
    releaseRMB()
end)
check("aimlock handles camera replacement while held", function()
    pressRMB()
    environment.workspace.CurrentCamera = nil
    render()
    resetCamera()
    render()
    assert(environment.workspace.CurrentCamera.CFrame.AimedAt == remotePlayer.Character.Head.Position)
    releaseRMB()
end)
check("local death suspends aimlock", function()
    localPlayer.Character.Humanoid.Health = 0
    resetCamera()
    pressRMB()
    render()
    assert(not environment.workspace.CurrentCamera.CFrame.AimedAt)
    localPlayer.Character.Humanoid.Health = 100
    releaseRMB()
end)
check("focus loss cancels aiming and dragging", function()
    pressRMB()
    render()
    find("DragHandle").InputBegan:Fire(input("MouseButton1", 20, 20))
    inputService.WindowFocusReleased:Fire()
    resetCamera()
    local position = find("DersHoodControls").Position
    inputService.InputChanged:Fire(input("MouseMovement", 400, 400))
    render()
    assert(find("DersHoodControls").Position == position)
    assert(not environment.workspace.CurrentCamera.CFrame.AimedAt)
end)
check("opening chat or the game menu releases aimlock", function()
    for _, event in ipairs({ inputService.TextBoxFocused, guiService.MenuOpened }) do
        pressRMB()
        render()
        event:Fire()
        resetCamera()
        render()
        assert(not environment.workspace.CurrentCamera.CFrame.AimedAt)
    end
    guiService.MenuIsOpen = true
    pressRMB()
    render()
    assert(not environment.workspace.CurrentCamera.CFrame.AimedAt)
    guiService.MenuIsOpen = false
end)
check("disabling aimlock releases it until a fresh RMB press", function()
    pressRMB()
    render()
    find("AimlockToggle").Activated:Fire()
    resetCamera()
    render()
    assert(not environment.workspace.CurrentCamera.CFrame.AimedAt)
    find("AimlockToggle").Activated:Fire()
    render()
    assert(not environment.workspace.CurrentCamera.CFrame.AimedAt)
    releaseRMB()
end)
check("rerun unloads the prior instance", function()
    local previous = environment.shared.DersHood
    local oldGui = find("DersHood")
    local oldCount = #Drawings
    run()
    assert(previous ~= environment.shared.DersHood)
    assert(oldGui.destroyed)
    for index = 1, oldCount do assert(Drawings[index].removed) end
    assert(#Drawings == oldCount + 13)
    tick()
    assert(Drawings[#Drawings].Visible)
end)
check("unload removes drawings and disconnects callbacks", function()
    local controller = environment.shared.DersHood
    find("Unload").Activated:Fire()
    assert(environment.shared.DersHood == nil)
    for _, drawing in ipairs(Drawings) do assert(drawing.removed) end
    assert(next(runService.bindings) == nil)
    for _, event in ipairs({
        runService.Heartbeat, runService.PreSimulation, runService.PostSimulation,
        localPlayer.CharacterRemoving, players.PlayerAdded, players.PlayerRemoving,
        inputService.InputBegan, inputService.InputChanged, inputService.InputEnded,
        inputService.WindowFocusReleased, inputService.TextBoxFocused, guiService.MenuOpened,
    }) do
        for _, connection in ipairs(event.listeners) do assert(not connection.Connected) end
    end
    controller.Unload()
    local count = #Drawings
    players.PlayerAdded:Fire({ Name = "AfterUnload" })
    pressRMB()
    tick()
    render()
    assert(#Drawings == count)
end)
check("external GUI destruction also cleans up", function()
    run()
    find("DersHood"):Destroy()
    assert(environment.shared.DersHood == nil)
    assert(next(runService.bindings) == nil)
    for _, drawing in ipairs(Drawings) do assert(drawing.removed) end
end)
check("missing Drawing API reports a clear failure", function()
    local drawingAPI = environment.Drawing
    environment.Drawing = false
    local ok, message = pcall(run)
    assert(not ok and tostring(message):find("requires the Drawing API", 1, true))
    environment.Drawing = drawingAPI
end)

assert(#Warnings == 0, "Unexpected warning in existing behavior checks")

local function saved()
    return httpService:JSONDecode(assert(Storage.files["ders_hood_settings.json"]))
end
local function unload()
    if environment.shared.DersHood then environment.shared.DersHood.Unload() end
end
local function fresh(payload)
    unload()
    Storage.files = {}
    if payload ~= nil then
        Storage.files["ders_hood_settings.json"] = httpService:JSONEncode(payload)
    end
    environment.shared = {}
    Warnings = {}
    resetCamera()
    run()
end

check("missing settings file uses defaults without creating a file", function()
    fresh()
    assert(find("EnabledToggle").Text == "Player ESP: ON")
    assert(find("ShowNameToggle").Text == "Show Names: ON")
    assert(find("AimlockToggle").Text == "Aimlock: OFF")
    assert(find("DersHoodControls").Position.X.Offset == 12)
    assert(find("DersHoodControls").Position.Y.Offset == 54)
    assert(Storage.files["ders_hood_settings.json"] == nil and #Warnings == 0)
end)
check("each feature toggle saves its current value", function()
    find("EnabledToggle").Activated:Fire()
    assert(saved().Version == 1 and saved().Settings.Enabled == false)
    find("ShowNameToggle").Activated:Fire()
    assert(saved().Settings.ShowName == false)
    find("AimlockToggle").Activated:Fire()
    local state = saved()
    assert(state.Settings.Aimlock == true)
    assert(state.Settings.MaxDistance == 25000 and state.Settings.TextSize == 20)
    assert(state.Settings.AimRadius == 200)
    assert(state.Aiming == nil and state.AimTarget == nil)
end)
check("panel position saves on release rather than every drag update", function()
    local before = Storage.writes
    find("DragHandle").InputBegan:Fire(input("MouseButton1", 20, 60))
    inputService.InputChanged:Fire(input("MouseMovement", 80, 120))
    inputService.InputChanged:Fire(input("MouseMovement", 100, 140))
    assert(Storage.writes == before)
    inputService.InputEnded:Fire(input("MouseButton1"))
    assert(Storage.writes == before + 1)
    assert(saved().PanelPosition.X == 92 and saved().PanelPosition.Y == 134)
end)
check("visibility saves and restores with settings across a new session", function()
    find("ToggleUI").Activated:Fire()
    assert(saved().PanelVisible == false)
    unload()
    environment.shared = {}
    run()
    assert(find("EnabledToggle").Text == "Player ESP: OFF")
    assert(find("ShowNameToggle").Text == "Show Names: OFF")
    assert(find("AimlockToggle").Text == "Aimlock: ON")
    assert(not find("DersHoodControls").Visible)
    assert(find("ToggleUI").Visible and find("ToggleUI").Text == "Show Ders Hood UI")
    assert(find("DersHoodControls").Position.X.Offset == 92)
    assert(find("DersHoodControls").Position.Y.Offset == 134)
    resetCamera()
    render()
    assert(not environment.workspace.CurrentCamera.CFrame.AimedAt)
end)
check("saved numeric settings reach ESP rendering", function()
    fresh({ Version = 1, Settings = { TextSize = 14, MaxDistance = 100, AimRadius = 50 } })
    assert(Drawings[#Drawings].Size == 14)
    remotePlayer.Character = character(150)
    tick()
    assert(not Drawings[#Drawings].Visible)
    remotePlayer.Character = character(20)
    tick()
    assert(Drawings[#Drawings].Visible)
    find("ShowNameToggle").Activated:Fire()
    assert(saved().Settings.AimRadius == 50)
end)
check("restore clamps position for a smaller viewport", function()
    fresh({ Version = 1, PanelPosition = { X = 2000, Y = 2000 } })
    assert(find("DersHoodControls").Position.X.Offset == 550)
    assert(find("DersHoodControls").Position.Y.Offset == 564 - find("DersHoodControls").Size.Y.Offset)
end)
check("position restored before a camera exists clamps when one appears", function()
    unload()
    Storage.files["ders_hood_settings.json"] = httpService:JSONEncode({
        Version = 1, PanelPosition = { X = 2000, Y = 2000 },
    })
    environment.workspace.CurrentCamera = nil
    run()
    assert(find("DersHoodControls").Position.X.Offset == 2000)
    resetCamera()
    tick()
    assert(find("DersHoodControls").Position.X.Offset == 550)
    assert(find("DersHoodControls").Position.Y.Offset == 564 - find("DersHoodControls").Size.Y.Offset)
end)
check("invalid setting types and nonfinite numbers fall back to defaults", function()
    fresh({ Version = 1, Settings = {
        Enabled = "false", ShowName = 0, Aimlock = {},
        MaxDistance = math.huge, TextSize = 0 / 0, AimRadius = -10,
        Unexpected = true,
    } })
    assert(find("EnabledToggle").Text == "Player ESP: ON")
    assert(find("ShowNameToggle").Text == "Show Names: ON")
    assert(find("AimlockToggle").Text == "Aimlock: OFF")
    assert(Drawings[#Drawings].Size == 20 and #Warnings == 1)
    find("ShowNameToggle").Activated:Fire()
    local state = saved().Settings
    assert(state.MaxDistance == 25000 and state.TextSize == 20 and state.AimRadius == 200)
    assert(state.Unexpected == nil)
end)
check("out-of-range numeric settings fall back to defaults", function()
    fresh({ Version = 1, Settings = { MaxDistance = 0, TextSize = 100, AimRadius = 10000 } })
    find("EnabledToggle").Activated:Fire()
    local state = saved().Settings
    assert(state.MaxDistance == 25000 and state.TextSize == 20 and state.AimRadius == 200)
end)
check("invalid position and visibility retain UI defaults", function()
    for _, position in ipairs({
        { X = "12", Y = 50 }, { X = -1, Y = 50 },
        { X = math.huge, Y = 50 }, { X = 0 / 0, Y = 50 },
    }) do
        fresh({ Version = 1, PanelPosition = position, PanelVisible = "false" })
        assert(find("DersHoodControls").Position.X.Offset == 12)
        assert(find("DersHoodControls").Position.Y.Offset == 54)
        assert(find("DersHoodControls").Visible)
    end
end)
check("unknown save versions and non-table payloads retain defaults", function()
    for _, payload in ipairs({ { Version = 99, Settings = { Enabled = false } }, "text", false }) do
        fresh(payload)
        assert(find("EnabledToggle").Text == "Player ESP: ON")
        assert(#Warnings == 1)
    end
end)
check("corrupt and oversized files do not prevent startup", function()
    for _, contents in ipairs({ "", "{broken", string.rep("x", 16385) }) do
        unload()
        Storage.files["ders_hood_settings.json"] = contents
        Warnings = {}
        run()
        assert(find("EnabledToggle").Text == "Player ESP: ON")
        assert(#Warnings == 1 and Warnings[1]:find("load failed", 1, true))
    end
end)
check("read failures leave controls working", function()
    unload()
    Storage.failRead = true
    Warnings = {}
    run()
    assert(find("ShowNameToggle").Text == "Show Names: ON")
    assert(#Warnings == 1 and Warnings[1]:find("load failed", 1, true))
    Storage.failRead = false
end)
check("write failures retain active settings and warn once", function()
    fresh()
    Storage.failWrite = true
    find("EnabledToggle").Activated:Fire()
    find("ShowNameToggle").Activated:Fire()
    assert(find("EnabledToggle").Text == "Player ESP: OFF")
    assert(find("ShowNameToggle").Text == "Show Names: OFF")
    assert(#Warnings == 1 and Warnings[1]:find("save failed", 1, true))
    Storage.failWrite = false
    find("AimlockToggle").Activated:Fire()
    assert(saved().Settings.Enabled == false)
end)
check("encoding failures preserve the previously saved file", function()
    fresh()
    find("EnabledToggle").Activated:Fire()
    local previous = Storage.files["ders_hood_settings.json"]
    Storage.failEncode = true
    find("ShowNameToggle").Activated:Fire()
    assert(Storage.files["ders_hood_settings.json"] == previous)
    assert(find("ShowNameToggle").Text == "Show Names: OFF")
    assert(#Warnings == 1)
    Storage.failEncode = false
end)
check("missing file APIs retain functional controls and cleanup", function()
    unload()
    environment.readfile, environment.writefile, environment.isfile = false, false, false
    Warnings = {}
    run()
    find("ShowNameToggle").Activated:Fire()
    find("ToggleUI").Activated:Fire()
    assert(find("ShowNameToggle").Text == "Show Names: OFF")
    assert(not find("DersHoodControls").Visible)
    assert(#Warnings == 1 and Warnings[1]:find("file APIs are missing", 1, true))
    unload()
    assert(environment.shared.DersHood == nil)
    environment.readfile, environment.writefile, environment.isfile = readFile, writeFile, isFile
end)
check("existing saves load without the optional isfile API", function()
    Storage.files["ders_hood_settings.json"] = httpService:JSONEncode({ Version = 1, Settings = { ShowName = false } })
    environment.isfile = false
    Warnings = {}
    run()
    assert(find("ShowNameToggle").Text == "Show Names: OFF" and #Warnings == 0)
    environment.isfile = isFile
end)
check("focus loss and unload save the final dragged position", function()
    fresh()
    find("DragHandle").InputBegan:Fire(input("MouseButton1", 20, 60))
    inputService.InputChanged:Fire(input("MouseMovement", 120, 160))
    inputService.WindowFocusReleased:Fire()
    assert(saved().PanelPosition.X == 112 and saved().PanelPosition.Y == 154)
    find("DragHandle").InputBegan:Fire(input("MouseButton1", 20, 60))
    inputService.InputChanged:Fire(input("MouseMovement", 40, 80))
    unload()
    assert(saved().PanelPosition.X == 132 and saved().PanelPosition.Y == 174)
    assert(environment.shared.DersHood == nil and next(runService.bindings) == nil)
end)

local function physics()
    runService.PreSimulation:Fire(1 / 60)
    runService.PostSimulation:Fire(1 / 60)
end
local function makeTool()
    local tool = {
        Name = "Test Weapon", Enabled = true, RequiresHandle = true,
        Parent = localPlayer.Character, activations = 0, deactivations = 0,
        Handle = { Position = vector(0, 0, 20), IsA = function(_, kind) return kind == "BasePart" end },
        Ammo = { Value = 6, IsA = function(_, kind) return kind == "IntValue" end },
        MaxAmmo = { Value = 6, IsA = function(_, kind) return kind == "IntValue" end },
    }
    function tool:IsA(kind) return kind == "Tool" end
    function tool:FindFirstChild(name) return self[name] end
    function tool.Handle:FindFirstChild(name) return self[name] end
    function tool:Activate() self.activations = self.activations + 1; self.held = true end
    function tool:Deactivate() self.deactivations = self.deactivations + 1; self.held = false end
    localPlayer.Character.Gun = tool
    return tool
end
local function enterTarget(value)
    find("AutoKillTargetInput").Text = value
    find("AutoKillTargetInput").FocusLost:Fire()
end
local function assertAutoCrosshairAligned()
    local cam = environment.workspace.CurrentCamera
    local point, visible = cam:WorldToViewportPoint(remotePlayer.Character.Head.Position)
    local pointer = inputService.mouse - vector(0,36)
    assert(visible and (vector(point.X,point.Y)-pointer).Magnitude <= 2)
    assert(math.abs(cam.CFrame.RightVector.Y) < 0.000001 and cam.CFrame.UpVector.Y > 0)
end

check("saved speed loads but flight and auto fire start off", function()
    fresh({ Version = 1, Settings = { FlySpeed = 80, Fly = true, AutoKill = true, AutoKillTarget = "Remote" } })
    assert(find("FlySpeedInput").Text == "80")
    assert(find("FlyToggle").Text == "Fly (F): OFF")
    assert(find("AutoKillToggle").Text == "Auto Kill (test): OFF")
    assert(find("AutoKillTargetInput").Text == "Remote")
    assert(environment.shared.DersHoodFly ~= nil)
end)
check("speed buttons and text entry save the shared flight speed", function()
    find("FlyFaster").Activated:Fire()
    assert(find("FlySpeedInput").Text == "90" and saved().Settings.FlySpeed == 90)
    find("FlySlower").Activated:Fire()
    assert(find("FlySpeedInput").Text == "80")
    find("FlySpeedInput").Text = "65"
    find("FlySpeedInput").FocusLost:Fire()
    assert(saved().Settings.FlySpeed == 65)
    for _, invalid in ipairs({ "bad", "1001", "-1", "nan" }) do
        find("FlySpeedInput").Text = invalid
        find("FlySpeedInput").FocusLost:Fire()
        assert(find("FlySpeedInput").Text == "65")
    end
end)
check("integrated flight uses the updated finite-force constraints", function()
    find("FlyToggle").Activated:Fire()
    assert(find("FlyToggle").Text == "Fly (F): ON")
    inputService.keys.W = true
    physics()
    local velocity = find("DersHoodFlyVelocity")
    assert(velocity.ForceLimitsEnabled)
    assert(velocity.VectorVelocity.Magnitude == 65)
    assert(saved().Settings.Fly == false)
    inputService.keys = {}
    inputService.InputBegan:Fire({ KeyCode = "F" }, false)
    assert(find("FlyToggle").Text == "Fly (F): OFF" and velocity.destroyed)
end)
check("flight key speed changes update the panel and save", function()
    inputService.InputBegan:Fire({ KeyCode = "PageUp" }, false)
    assert(find("FlySpeedInput").Text == "75" and saved().Settings.FlySpeed == 75)
    inputService.InputBegan:Fire({ KeyCode = "PageDown" }, false)
    assert(find("FlySpeedInput").Text == "65")
end)
check("flight position-jump detection updates its UI toggle", function()
    find("FlyToggle").Activated:Fire()
    localPlayer.Character.HumanoidRootPart.Position = vector(500, 0, 20)
    runService.PostSimulation:Fire(1 / 60)
    assert(find("FlyToggle").Text == "Fly (F): OFF")
    assert(#Warnings == 1 and Warnings[1]:find("possible correction/teleport", 1, true))
    localPlayer.Character.HumanoidRootPart.Position = vector(0, 0, 20)
end)

local function readCallback(remote, member) return remote[member] end
local initialAimRemote = {
    OnClientInvoke = function(action)
        if action == "Aim" then return vector(0, 0, -1) end
        if action == "MOUSEPOS" then return vector(0, 0, 20) end
    end,
    IsA = function(_, kind) return kind == "RemoteFunction" end,
}
replicatedStorage.RemoteFunction = {
    FindFirstChild = function(_, name) if name == "RemoteFunction" then return initialAimRemote end end,
}
environment.getcallbackvalue = readCallback
check("auto fire requires a target and an owned gun before teleporting", function()
    fresh()
    find("CombatMoveToggle").Activated:Fire()
    find("FireIntervalInput").Text="50"
    find("FireIntervalInput").FocusLost:Fire()
    Clock = 0
    find("AutoKillToggle").Activated:Fire()
    render()
    assert(find("AutoKillStatus").Text == "Target unavailable")
    enterTarget("Remote")
    local before = localPlayer.Character.HumanoidRootPart.CFrame
    render()
    assert(find("AutoKillStatus").Text == "No gun in character or backpack")
    assert(localPlayer.Character.HumanoidRootPart.CFrame == before)
end)
local tool
check("auto kill teleports six studs behind the target before firing", function()
    tool = makeTool()
    local originalCamera = environment.workspace.CurrentCamera.CFrame
    assert(tool.Ammo.Value == 6 and tool.Range == nil and tool.ShootingCooldown == nil)
    render()
    local root = localPlayer.Character.HumanoidRootPart
    assert(root.CFrame.Position.Z == remotePlayer.Character.HumanoidRootPart.Position.Z + 6)
    assert(tool.activations == 0)
    assert(root.AssemblyLinearVelocity.Magnitude == 0)
    assert(environment.workspace.CurrentCamera.CFrame ~= originalCamera)
    assertAutoCrosshairAligned()
    Clock = Clock + 0.4
    environment.workspace.CurrentCamera.CFrame.AimedAt = remotePlayer.Character.Head.Position
    render()
    assert(tool.activations == 1 and tool.held)
    render()
    assert(tool.activations == 1 and not tool.held)
    assert(saved().Settings.AutoKill == false)
end)
check("automatic firing uses aligned crosshair and faster throttled Tool taps", function()
    local camera = environment.workspace.CurrentCamera
    assertAutoCrosshairAligned()
    render()
    assert(not tool.held and tool.activations == 1)
    Clock = Clock + 0.049
    render()
    assert(tool.activations == 1)
    Clock = Clock + 0.2
    render()
    assert(tool.activations == 2 and tool.held)
end)
check("Auto Kill pauses firing when the crosshair cannot align", function()
    local before = tool.activations
    environment.workspace.CurrentCamera.misaligned = true
    Clock = Clock + 1
    render(); render()
    assert(tool.activations == before)
    assert(find("AutoKillStatus").Text == "Aligning crosshair with Remote")
    assert(math.abs(environment.workspace.CurrentCamera.CFrame.RightVector.Y) < 0.000001)
    environment.workspace.CurrentCamera.misaligned = false
end)
check("removed crosshair control is absent and leaves no layout gap", function()
    for _, object in ipairs(Instances) do
        assert(object.Name ~= "CrosshairAtCursorToggle")
    end
    assert(saved().Settings.CrosshairAtCursor == nil)
    assert(find("VoidToggle").Position.Y.Offset == 360)
    assert(find("Unload").Position.Y.Offset == 402)
end)
check("invalid usernames and disabled Tools do not activate", function()
    enterTarget("  rEmOtE  ")
    assert(saved().Settings.AutoKillTarget == "rEmOtE")
    enterTarget("bad username")
    assert(find("AutoKillTargetInput").Text == "rEmOtE")
    local before = tool.activations
    tool.Enabled = false
    Clock = Clock + 1
    render()
    assert(tool.activations == before and find("AutoKillStatus").Text == "Gun not ready")
    tool.Enabled = true
    local handle = tool.Handle
    tool.Handle = nil
    render()
    assert(tool.activations == before)
    tool.Handle = handle
end)
check("dead, missing, protected and departed targets cannot trigger a teleport or shot", function()
    local before = tool.activations
    local rootFrame = localPlayer.Character.HumanoidRootPart.CFrame
    remotePlayer.Character.Humanoid.Health = 0
    render()
    assert(tool.activations == before)
    remotePlayer.Character.Humanoid.Health = 100
    assert(find("AutoKillToggle").Text == "Auto Kill (test): OFF")
    find("AutoKillToggle").Activated:Fire()
    local target = remotePlayer.Character
    remotePlayer.Character = nil
    render()
    remotePlayer.Character = target
    target.ForceField = {}
    render()
    assert(find("AutoKillStatus").Text == "Target has spawn protection")
    target.ForceField = nil
    players.PlayerRemoving:Fire(remotePlayer)
    render()
    assert(tool.activations == before and localPlayer.Character.HumanoidRootPart.CFrame == rootFrame)
    players.PlayerAdded:Fire(remotePlayer)
end)
check("auto kill stops on respawn and approaches the offscreen target after explicit restart", function()
    render()
    local before = tool.activations
    remotePlayer.Character = character(-100)
    Clock = Clock + 2
    render()
    assert(find("AutoKillToggle").Text == "Auto Kill (test): OFF")
    assert(find("AutoKillStatus").Text == "Target respawned; stopped")
    find("AutoKillToggle").Activated:Fire()
    render()
    assert(localPlayer.Character.HumanoidRootPart.CFrame.Position.Z == -94)
    assert(tool.activations == before)
    Clock = Clock + 0.4
    environment.workspace.CurrentCamera.CFrame.AimedAt = remotePlayer.Character.Head.Position
    render(); render()
    assert(tool.activations == before + 1)
end)
check("moving targets are followed without teleporting every frame", function()
    local targetRoot = remotePlayer.Character.HumanoidRootPart
    targetRoot.Position = vector(0, 0, -130)
    targetRoot.CFrame = frame(0, 0, -130)
    local root = localPlayer.Character.HumanoidRootPart
    render()
    assert(root.CFrame.Position.Z == -94)
    Clock = Clock + 1
    render()
    assert(root.CFrame.Position.Z == -124)
end)
check("anchored local characters cannot teleport or fire", function()
    local before = tool.activations
    localPlayer.Character.HumanoidRootPart.Anchored = true
    Clock = Clock + 1
    render()
    assert(tool.activations == before)
    localPlayer.Character.HumanoidRootPart.Anchored = false
end)
check("death, typing and focus loss stop weapon activation", function()
    local before = tool.activations
    localPlayer.Character.Humanoid.Health = 0
    render()
    localPlayer.Character.Humanoid.Health = 100
    inputService.focusedTextBox = {}
    render()
    inputService.focusedTextBox = nil
    assert(tool.activations == before)
    inputService.WindowFocusReleased:Fire()
    assert(not tool.held and find("AutoKillToggle").Text == "Auto Kill (test): OFF")
end)
check("auto kill disables flight and unload releases everything", function()
    find("FlyToggle").Activated:Fire()
    local velocity = find("DersHoodFlyVelocity")
    find("AutoKillToggle").Activated:Fire()
    assert(velocity.destroyed and find("FlyToggle").Text == "Fly (F): OFF")
    render()
    Clock = Clock + 0.4
    render(); render()
    unload()
    assert(not tool.held and environment.shared.DersHood == nil and environment.shared.DersHoodFly == nil)
    assert(next(runService.bindings) == nil)
    localPlayer.Character.Gun = nil
end)
check("unconfirmed teleport disables auto fire without moving the camera", function()
    fresh()
    tool = makeTool()
    enterTarget("Remote")
    local model = localPlayer.Character
    local oldPivot = model.PivotTo
    model.HumanoidRootPart.Position = vector(500, 0, 0)
    model.HumanoidRootPart.CFrame = frame(500, 0, 0)
    model.PivotTo = function() end
    local cameraFrame = environment.workspace.CurrentCamera.CFrame
    find("AutoKillToggle").Activated:Fire()
    render()
    Clock = Clock + 0.4
    render()
    assert(tool.activations == 0)
    assert(find("AutoKillToggle").Text == "Auto Kill (test): OFF")
    assert(find("AutoKillStatus").Text == "Teleport did not hold; stopped")
    assert(environment.workspace.CurrentCamera.CFrame == cameraFrame)
    model.PivotTo = oldPivot
    model.Gun = nil
    unload()
end)
check("ESP bounds ignore giant weapons and non-body effects", function()
    fresh()
    remotePlayer.Character = character(20)
    local model = remotePlayer.Character
    model.GetBoundingBox = function() error("Full model bounds must not be used") end
    local originalChildren = model.GetChildren
    local effect = {
        Name = "WeaponEffect", Size = vector(1000, 1000, 1000),
        CFrame = frame(1000, 1000, 20), IsA = function() return true end,
    }
    tick()
    local firstLine = Drawings[#Drawings - 12]
    local beforeFrom, beforeTo = firstLine.From, firstLine.To
    function model:GetChildren()
        local children = originalChildren(self)
        table.insert(children, effect)
        return children
    end
    tick()
    assert(firstLine.From.X == beforeFrom.X and firstLine.From.Y == beforeFrom.Y)
    assert(firstLine.To.X == beforeTo.X and firstLine.To.Y == beforeTo.Y)
    assert(math.abs(firstLine.To.X - firstLine.From.X) <= 2.01)
    unload()
end)

local aimCalls = 0
local baselinePosition = vector(900, 0, 900)
local baselineDirection = vector(1, 0, 0)
local function originalAim(action)
    aimCalls = aimCalls + 1
    if action == "Aim" then return baselineDirection end
    if action == "MOUSEPOS" then return baselinePosition end
    return nil, "original", 3
end
local function originalPosition(action)
    if action == "MOUSEPOS" then return baselinePosition end
    return "untouched"
end
local aimRemote = { OnClientInvoke = originalAim }
local positionRemote = { OnClientInvoke = originalPosition }
function aimRemote:IsA(kind) return kind == "RemoteFunction" end
positionRemote.IsA = aimRemote.IsA
local remoteFolder = { RemoteFunction = aimRemote }
local mainRemotes = { InvokeServer = positionRemote }
function remoteFolder:FindFirstChild(name) return self[name] end
mainRemotes.FindFirstChild = remoteFolder.FindFirstChild
replicatedStorage.RemoteFunction = remoteFolder
replicatedStorage.MainRemotes = mainRemotes
environment.getcallbackvalue = function(remote, member)
    assert(member == "OnClientInvoke")
    return remote.OnClientInvoke
end

check("camera aimlock and confirmed Framework callbacks align the same target", function()
    localPlayer.Character = character(20)
    remotePlayer.Character = character(20)
    fresh()
    tool = makeTool()
    enterTarget("Remote")
    local cameraFrame = environment.workspace.CurrentCamera.CFrame
    find("AutoKillToggle").Activated:Fire()
    render()
    assert(aimRemote.OnClientInvoke == originalAim and tool.activations == 0)
    Clock = Clock + 0.4
    render(); render()
    assert(tool.activations == 1)
    assert(environment.workspace.CurrentCamera.CFrame ~= cameraFrame)
    assertAutoCrosshairAligned()
    assert(aimRemote.OnClientInvoke ~= originalAim)
end)
check("Aim returns a direction to the selected target and preserves handler work", function()
    local count = aimCalls
    local origin = vector(0, 0, 26)
    local result = aimRemote.OnClientInvoke("Aim", origin)
    local expected = (remotePlayer.Character.Head.Position - origin).Unit
    assert(math.abs(result.X - expected.X) < 0.0001)
    assert(math.abs(result.Y - expected.Y) < 0.0001)
    assert(math.abs(result.Z - expected.Z) < 0.0001)
    assert(aimCalls == count + 1)
end)
check("both confirmed MOUSEPOS callbacks return the target world position", function()
    assert(aimRemote.OnClientInvoke("MOUSEPOS") == remotePlayer.Character.Head.Position)
    assert(positionRemote.OnClientInvoke("MOUSEPOS") == remotePlayer.Character.Head.Position)
end)
check("unrelated callback actions retain all original results", function()
    local a, b, c = aimRemote.OnClientInvoke("Other")
    assert(a == nil and b == "original" and c == 3)
    assert(positionRemote.OnClientInvoke("MOUSETARGET") == "untouched")
end)
check("invalid or coincident Aim origin retains the original result", function()
    assert(aimRemote.OnClientInvoke("Aim", "bad") == baselineDirection)
    assert(aimRemote.OnClientInvoke("Aim", remotePlayer.Character.Head.Position) == baselineDirection)
end)
check("target death and unexpected separation cancel aim substitution", function()
    remotePlayer.Character.Humanoid.Health = 0
    assert(aimRemote.OnClientInvoke("MOUSEPOS") == baselinePosition)
    remotePlayer.Character.Humanoid.Health = 100
    local root = localPlayer.Character.HumanoidRootPart
    local previous = root.Position
    root.Position = vector(500, 0, 500)
    assert(aimRemote.OnClientInvoke("MOUSEPOS") == baselinePosition)
    root.Position = previous
end)
check("disabling auto kill immediately delegates normal aiming", function()
    find("AutoKillToggle").Activated:Fire()
    assert(aimRemote.OnClientInvoke("MOUSEPOS") == baselinePosition)
    assert(positionRemote.OnClientInvoke("MOUSEPOS") == baselinePosition)
end)
check("unload restores original Framework callbacks", function()
    unload()
    assert(aimRemote.OnClientInvoke == originalAim)
    assert(positionRemote.OnClientInvoke == originalPosition)
end)
check("a missing callback reader preserves handlers and uses camera aimlock", function()
    environment.getcallbackvalue = false
    fresh()
    tool = makeTool()
    enterTarget("Remote")
    find("AutoKillToggle").Activated:Fire()
    render()
    Clock = Clock + 0.4
    render(); render()
    assert(aimRemote.OnClientInvoke == originalAim and tool.activations == 1)
    unload()
    localPlayer.Character.Gun = nil
end)

local reloadRemote = { requests = {} }
function reloadRemote:IsA(kind) return kind == "RemoteEvent" end
function reloadRemote:FireServer(action, gun)
    assert(action == "Reload")
    table.insert(self.requests, { gun = gun, time = Clock })
end
mainRemotes.MainRemoteEvent = reloadRemote
local function setupWeapons()
    unload()
    localPlayer.Character = character(20)
    remotePlayer.Character = character(20)
    backpack.tools = {}
    fresh()
    -- Isolate ordinary weapon checks; retreat integration has separate coverage.
    find("ReloadVoidToggle").Activated:Fire()
    find("CombatMoveToggle").Activated:Fire()
    find("FireIntervalInput").Text="50"
    find("FireIntervalInput").FocusLost:Fire()
    environment.getcallbackvalue = readCallback
    Clock = Clock + 5
    enterTarget("Remote")
    find("AutoKillToggle").Activated:Fire()
    reloadRemote.requests = {}
end
local function storeTool(ammo)
    local gun = makeTool()
    gun.Ammo.Value = ammo
    gun.Parent = backpack
    localPlayer.Character.Gun = nil
    table.insert(backpack.tools, gun)
    return gun
end
check("auto equip selects a loaded backpack gun and skips non-guns", function()
    setupWeapons()
    local empty = storeTool(0)
    local loaded = storeTool(6)
    table.insert(backpack.tools, 1, {
        Name = "[Knife]", IsA = function(_, kind) return kind == "Tool" end,
        FindFirstChild = function() return nil end,
    })
    render()
    assert(localPlayer.Character.Gun == loaded and loaded.Parent == localPlayer.Character)
    assert(loaded.activations == 0 and empty.Parent == backpack)
    assert(localPlayer.Character.Humanoid.equipCalls == 1)
    render()
    assert(localPlayer.Character.Humanoid.equipCalls == 1)
end)
check("already equipped guns remain selected", function()
    setupWeapons()
    local stored = storeTool(6)
    local equipped = makeTool()
    render()
    assert(localPlayer.Character.Gun == equipped and stored.Parent == backpack)
    assert(not localPlayer.Character.Humanoid.equipCalls)
end)
check("empty equipped guns request the verified Reload action without firing", function()
    setupWeapons()
    tool = makeTool()
    tool.Ammo.Value = 0
    render()
    assert(#reloadRemote.requests == 1 and reloadRemote.requests[1].gun == tool)
    assert(tool.activations == 0)
    for _ = 1, 5 do render() end
    assert(#reloadRemote.requests == 1)
    Clock = Clock + 2.9
    render()
    assert(#reloadRemote.requests == 1)
    Clock = Clock + 0.2
    render()
    assert(#reloadRemote.requests == 2)
end)
check("server reload state prevents duplicate requests and firing", function()
    local state = { Reload = { Value = true } }
    function state:FindFirstChild(name) return self[name] end
    localPlayer.Character.BodyEffects = state
    Clock = Clock + 5
    render()
    assert(#reloadRemote.requests == 2 and tool.activations == 0)
    tool.Ammo.Value = 6
    render()
    assert(tool.activations == 0 and find("AutoKillStatus").Text == "Reload in progress")
    state.Reload.Value = false
    render()
    Clock = Clock + 0.4
    environment.workspace.CurrentCamera.CFrame.AimedAt = remotePlayer.Character.Head.Position
    render(); render()
    assert(tool.activations == 1)
    localPlayer.Character.BodyEffects = nil
end)
check("a refill resets retry timing for the next empty magazine", function()
    tool.Ammo.Value = 0
    render()
    assert(#reloadRemote.requests == 3)
    assert(not tool.held)
end)
check("an empty inventory gun is equipped before reload is requested", function()
    setupWeapons()
    tool = storeTool(0)
    render()
    assert(localPlayer.Character.Gun == tool and #reloadRemote.requests == 0)
    render()
    assert(#reloadRemote.requests == 1 and reloadRemote.requests[1].gun == tool)
end)
check("missing reload remote reports unavailable and never fires empty", function()
    setupWeapons()
    tool = makeTool()
    tool.Ammo.Value = 0
    mainRemotes.MainRemoteEvent = nil
    render()
    assert(tool.activations == 0 and find("AutoKillStatus").Text == "Reload remote unavailable")
    mainRemotes.MainRemoteEvent = reloadRemote
end)
check("known guns wait for valid replicated ammo values", function()
    setupWeapons()
    tool = makeTool()
    tool.Name = "[Revolver]"
    tool.Ammo = nil
    render()
    assert(tool.activations == 0 and find("AutoKillStatus").Text == "Waiting for gun ammo state")
    assert(#reloadRemote.requests == 0)
end)
check("disabling auto kill stops further equip and reload attempts", function()
    setupWeapons()
    tool = makeTool()
    tool.Ammo.Value = 0
    render()
    assert(#reloadRemote.requests == 1)
    find("AutoReloadToggle").Activated:Fire()
    find("AutoKillToggle").Activated:Fire()
    Clock = Clock + 10
    render()
    assert(#reloadRemote.requests == 1)
    unload()
    Clock = Clock + 10
    render()
    assert(#reloadRemote.requests == 1)
    localPlayer.Character.Gun = nil
    backpack.tools = {}
end)

local prefixPlayer = { Name = "lvuqegyr4", Character = character(100) }
local otherPrefixPlayer = { Name = "lvother", Character = character(200) }
local exactPrefixPlayer = { Name = "lv", Character = character(300) }
check("unique case-insensitive username prefixes select the intended player", function()
    setupWeapons()
    tool = makeTool()
    players.PlayerAdded:Fire(prefixPlayer)
    enterTarget("  LV  ")
    render()
    assert(localPlayer.Character.HumanoidRootPart.Position.Z == 106)
    assert(find("AutoKillStatus").Text:find("lvuqegyr4", 1, true))
    assert(saved().Settings.AutoKillTarget == "LV")
end)
check("a new prefix match does not steal an acquired target lock", function()
    players.PlayerAdded:Fire(otherPrefixPlayer)
    render()
    assert(environment.shared.DersHood.GetDiagnostics().LockedTarget == "lvuqegyr4")
    assert(environment.shared.DersHood.GetDiagnostics().ResolvedTarget == "lvuqegyr4")
end)
check("ambiguous prefixes pause movement and firing before acquiring a lock", function()
    enterTarget("lv")
    local position = localPlayer.Character.HumanoidRootPart.CFrame
    local shots = tool.activations
    Clock = Clock + 2
    render(); render()
    assert(find("AutoKillStatus").Text == "Name matches 2 players; type more")
    assert(localPlayer.Character.HumanoidRootPart.CFrame == position)
    assert(tool.activations == shots and not tool.held)
end)
check("an exact username wins over other prefix matches", function()
    players.PlayerAdded:Fire(exactPrefixPlayer)
    render()
    assert(localPlayer.Character.HumanoidRootPart.Position.Z == 306)
    assert(find("AutoKillStatus").Text == "Approached lv; aligning")
end)
check("typing more characters resolves an ambiguous prefix", function()
    enterTarget("lvu")
    render()
    assert(localPlayer.Character.HumanoidRootPart.Position.Z == 106)
end)
check("no match and an empty prefix never pick arbitrary players", function()
    for _, query in ipairs({ "missing", "" }) do
        enterTarget(query)
        local position = localPlayer.Character.HumanoidRootPart.CFrame
        local shots = tool.activations
        render()
        assert(find("AutoKillStatus").Text == "Target unavailable")
        assert(localPlayer.Character.HumanoidRootPart.CFrame == position and tool.activations == shots)
    end
end)
check("prefixes do not match username middles or display names", function()
    prefixPlayer.DisplayName = "Friendly"
    for _, query in ipairs({ "qeg", "Friendly", "Local" }) do
        enterTarget(query)
        render()
        assert(find("AutoKillStatus").Text == "Target unavailable")
    end
end)
check("prefix matching updates when competing players leave", function()
    enterTarget("lv")
    players.PlayerRemoving:Fire(exactPrefixPlayer)
    render()
    assert(find("AutoKillStatus").Text == "Name matches 2 players; type more")
    players.PlayerRemoving:Fire(otherPrefixPlayer)
    Clock = Clock + 2
    render()
    assert(find("AutoKillStatus").Text:find("lvuqegyr4", 1, true))
    players.PlayerRemoving:Fire(prefixPlayer)
    render()
    assert(find("AutoKillStatus").Text == "Locked target left the server")
    unload()
    localPlayer.Character.Gun = nil
end)

environment.hookmetamethod = function() error("Native index interception must never be used") end
environment.hookfunction = function() error("Function interception must never be used") end
environment.newcclosure = function() error("Native interception wrapper must never be used") end
check("callback aiming operates without installing a mouse hook", function()
    setupWeapons()
    tool = makeTool()
    local cameraFrame = environment.workspace.CurrentCamera.CFrame
    render()
    Clock = Clock + 0.2
    render(); render()
    assert(tool.activations == 1)
    assert(environment.workspace.CurrentCamera.CFrame ~= cameraFrame)
    assertAutoCrosshairAligned()
    assert(find("AutoKillStatus").Text:find("callback aim", 1, true))
end)
check("missing callback access permits firing only after camera aimlock aligns", function()
    setupWeapons()
    environment.getcallbackvalue = false
    tool = makeTool()
    render()
    Clock = Clock + 0.2
    environment.workspace.CurrentCamera.CFrame.AimedAt = remotePlayer.Character.Head.Position
    render(); render()
    assert(tool.activations == 1)
    assert(find("AutoKillStatus").Text == "Firing at Remote (camera aimlock)")
    unload()
    localPlayer.Character.Gun = nil
    environment.getcallbackvalue = readCallback
end)
local function pressT() inputService.InputBegan:Fire({ KeyCode = "T" }, false) end
check("T moves the character away and keeps a local avatar with the original view", function()
    localPlayer.Character = character(20)
    localPlayer.Character.Archivable = false
    fresh()
    local originalCamera = environment.workspace.CurrentCamera.CFrame
    pressT()
    local model = localPlayer.Character
    assert(model.HumanoidRootPart.Position.X == 10000 and model.HumanoidRootPart.Position.Z == 10020)
    assert(model.Archivable == false)
    assert(model.lastClone.Parent == environment.workspace)
    assert(model.lastClone.children[1].destroyed and model.lastClone.children[2].destroyed)
    assert(not model.lastClone.children[3].Anchored)
    assert(model.lastClone.Head.CanCollide and not model.lastClone.HumanoidRootPart.CanCollide)
    assert(model.lastClone.Humanoid.PlatformStand == false)
    assert(environment.workspace.CurrentCamera.CFrame == originalCamera)
    assert(environment.workspace.CurrentCamera.CameraType == "Custom")
    assert(environment.workspace.CurrentCamera.CameraSubject == model.lastClone.Humanoid)
    assert(find("VoidToggle").Text == "Void (T): ON")
    render()
    assert(environment.workspace.CurrentCamera.CFrame == originalCamera)
end)
check("T again returns the real character and cleans up the local proxy", function()
    local proxy = localPlayer.Character.lastClone
    pressT()
    assert(localPlayer.Character.HumanoidRootPart.Position.X == 0)
    assert(localPlayer.Character.HumanoidRootPart.Position.Z == 20)
    assert(proxy.destroyed)
    assert(environment.workspace.CurrentCamera.CameraType == "Custom")
    assert(find("VoidToggle").Text == "Void (T): OFF")
end)
check("T is ignored while typing", function()
    inputService.focusedTextBox = {}
    pressT()
    assert(find("VoidToggle").Text == "Void (T): OFF")
    inputService.focusedTextBox = nil
end)
check("void disables flight while retaining the requested Auto Kill state", function()
    find("FlyToggle").Activated:Fire()
    find("AutoKillToggle").Activated:Fire()
    pressT()
    assert(find("FlyToggle").Text == "Fly (F): OFF")
    assert(find("AutoKillToggle").Text == "Auto Kill (test): ON")
    pressT()
    find("AutoKillToggle").Activated:Fire()
end)
check("character removal cancels void without moving the departing character back", function()
    pressT()
    local model = localPlayer.Character
    local position = model.HumanoidRootPart.Position
    localPlayer.CharacterRemoving:Fire(model)
    assert(find("VoidToggle").Text == "Void (T): OFF")
    assert(model.HumanoidRootPart.Position == position and model.lastClone.destroyed)
    localPlayer.Character = character(20)
end)
check("unload while voided restores position and removes the proxy", function()
    pressT()
    local proxy = localPlayer.Character.lastClone
    unload()
    assert(proxy.destroyed and localPlayer.Character.HumanoidRootPart.Position.Z == 20)
    assert(environment.workspace.CurrentCamera.CameraType == "Custom")
end)
check("clone failures restore Archivable and leave void off", function()
    fresh()
    local model = localPlayer.Character
    model.Archivable = false
    local clone = model.Clone
    model.Clone = function() error("Test clone failure") end
    pressT()
    assert(model.Archivable == false and find("VoidToggle").Text == "Void (T): OFF")
    model.Clone = clone
    unload()
end)

local function effects(values)
    local result = {}
    for name, value in pairs(values) do result[name] = { Value = value } end
    function result:FindFirstChild(name) return self[name] end
    return result
end
check("empty equipped gun switches to a loaded backup before reloading", function()
    setupWeapons()
    local loaded = storeTool(6)
    local empty = makeTool()
    empty.Ammo.Value = 0
    render()
    assert(localPlayer.Character.Gun == loaded)
    assert(#reloadRemote.requests == 0 and loaded.activations == 0)
end)
check("active reload keeps the current gun even if a backup is available", function()
    setupWeapons()
    local loaded = storeTool(6)
    local empty = makeTool()
    empty.Ammo.Value = 0
    localPlayer.Character.BodyEffects = effects({ Reload = true })
    render()
    assert(localPlayer.Character.Gun == empty and loaded.Parent == backpack)
    assert(#reloadRemote.requests == 0)
end)
check("blocked local character states prevent movement and firing", function()
    setupWeapons()
    tool = makeTool()
    for _, flag in ipairs({ "K.O", "Dead", "Cuff", "Attacking" }) do
        localPlayer.Character.BodyEffects = effects({ [flag] = true })
        local before = localPlayer.Character.HumanoidRootPart.CFrame
        render()
        assert(localPlayer.Character.HumanoidRootPart.CFrame == before and tool.activations == 0)
        assert(find("AutoKillStatus").Text == "Your character is blocked from combat")
    end
    localPlayer.Character.BodyEffects = nil
end)
check("knocked and dead target flags prevent approach and shooting", function()
    for _, flag in ipairs({ "K.O", "Dead" }) do
        if find("AutoKillToggle").Text == "Auto Kill (test): OFF" then find("AutoKillToggle").Activated:Fire() end
        remotePlayer.Character.BodyEffects = effects({ [flag] = true })
        local before = localPlayer.Character.HumanoidRootPart.CFrame
        render()
        assert(localPlayer.Character.HumanoidRootPart.CFrame == before and tool.activations == 0)
        assert(find("AutoKillStatus").Text == "Target is knocked or dead")
        assert(find("AutoKillToggle").Text == "Auto Kill (test): OFF")
    end
    remotePlayer.Character.BodyEffects = nil
    find("AutoKillToggle").Activated:Fire()
end)
check("weapon firing state and BlockShot pause shooting", function()
    localPlayer.Character.BodyEffects = effects({ GunFiring = true })
    render()
    assert(tool.activations == 0 and find("AutoKillStatus").Text == "Waiting for weapon cooldown")
    localPlayer.Character.BodyEffects = nil
    localPlayer.Character.BlockShot = {}
    render()
    assert(tool.activations == 0)
    localPlayer.Character.BlockShot = nil
end)
check("line-of-sight check blocks walls but permits hits on the target", function()
    render()
    Clock = Clock + 0.2
    RayHit = { Instance = { IsDescendantOf = function() return false end } }
    render()
    assert(tool.activations == 0 and find("AutoKillStatus").Text == "Shot blocked by geometry")
    RayHit = { Instance = { IsDescendantOf = function(_, target) return target == remotePlayer.Character end } }
    render(); render()
    assert(tool.activations == 1)
    RayHit = nil
end)
check("visibility ray uses the muzzle and excludes own character and Ignored", function()
    local oldRaycast = environment.workspace.Raycast
    local origins, params = {}, nil
    environment.workspace.Ignored = {}
    tool.Handle.Muzzle = { WorldPosition = vector(3, 4, 5), IsA = function(_, kind) return kind == "Attachment" end }
    environment.workspace.Raycast = function(_, start, _, filter)
        table.insert(origins,start)
        params = filter
        return nil
    end
    render()
    assert(origins[1] == tool.Handle.Muzzle.WorldPosition)
    assert((origins[2] - environment.workspace.CurrentCamera.CFrame.Position).Magnitude < 0.0001)
    assert(params.FilterDescendantsInstances[1] == localPlayer.Character)
    assert(params.FilterDescendantsInstances[2] == environment.workspace.Ignored)
    assert(params.FilterType == "Exclude" and params.IgnoreWater)
    environment.workspace.Raycast = oldRaycast
    environment.workspace.Ignored = nil
    tool.Handle.Muzzle = nil
end)
check("missing shot acknowledgements reduce repeated activation attempts", function()
    setupWeapons()
    tool = makeTool()
    render()
    Clock = Clock + 0.2
    render()
    render()
    for _ = 1, 7 do Clock = Clock + 0.101; render() end
    assert(tool.activations == 8)
    Clock = Clock + 0.11
    render()
    assert(tool.activations == 8 and find("AutoKillStatus").Text == "Waiting for shot confirmation")
    Clock = Clock + 0.5
    render()
    assert(tool.activations == 9)
end)
check("replicated ammo changes restore the normal attempt interval", function()
    tool.Ammo.Value = 5
    Clock = Clock + 0.101
    render()
    assert(tool.activations == 10)
    Clock = Clock + 0.101
    render()
    assert(tool.activations == 11)
    unload()
    localPlayer.Character.Gun = nil
    backpack.tools = {}
end)

check("void WASD moves the local avatar while the real character remains distant", function()
    localPlayer.Character = character(20)
    fresh()
    pressT()
    local model = localPlayer.Character
    local parked = model.HumanoidRootPart.Position
    local before = model.lastClone:GetPivot().Position
    inputService.keys.W = true
    render()
    inputService.keys = {}
    assert(model.lastClone:GetPivot().Position.Z < before.Z)
    assert(model.HumanoidRootPart.Position == parked)
    assert(environment.workspace.CurrentCamera.CameraSubject == model.lastClone.Humanoid)
end)
check("void camera rotations remain under normal camera control", function()
    local view = frame(5, 6, 7)
    environment.workspace.CurrentCamera.CFrame = view
    inputService.MouseBehavior = "LockCenter"
    render()
    assert(environment.workspace.CurrentCamera.CFrame == view)
    assert(inputService.MouseBehavior == "LockCenter")
    inputService.MouseBehavior = "Default"
end)
check("typing pauses void movement and diagonal movement is normalized", function()
    local proxy = localPlayer.Character.lastClone
    inputService.focusedTextBox = {}
    inputService.keys = { W = true, D = true }
    local before = proxy:GetPivot().Position
    render()
    assert((proxy:GetPivot().Position - before).Magnitude < 0.0001)
    inputService.focusedTextBox = nil
    render()
    assert(math.abs((proxy:GetPivot().Position - before).Magnitude - 16 / 60) < 0.0001)
    inputService.keys = {}
end)
check("void jumping affects only the local copy", function()
    local model = localPlayer.Character
    local parked = model.HumanoidRootPart.Position
    inputService.keys.Space = true
    render()
    assert(model.lastClone.Humanoid.Jump == true)
    assert(model.HumanoidRootPart.Position == parked)
    inputService.keys = {}
end)
check("leaving void returns to the local copy position and restores the real camera subject", function()
    local model = localPlayer.Character
    local location = model.lastClone:GetPivot().Position
    pressT()
    assert((model.HumanoidRootPart.Position - location).Magnitude < 0.0001)
    assert(environment.workspace.CurrentCamera.CameraSubject == model.Humanoid)
    unload()
end)

local recordedShots = {}
check("activated weapon receives target direction through the real Framework callback shape", function()
    setupWeapons()
    tool = makeTool()
    tool.Handle.Muzzle = {
        WorldPosition = vector(1, 2, 26),
        IsA = function(_, kind) return kind == "Attachment" end,
    }
    local activate = tool.Activate
    function tool:Activate()
        local origin = self.Handle.Muzzle.WorldPosition
        table.insert(recordedShots, {
            origin = origin,
            direction = aimRemote.OnClientInvoke("Aim", origin, false),
            position = positionRemote.OnClientInvoke("MOUSEPOS"),
        })
        activate(self)
    end
    render()
    Clock = Clock + 0.2
    render(); render()
    assert(tool.activations == 1 and #recordedShots == 1)
    local shot = recordedShots[1]
    local expected = (remotePlayer.Character.Head.Position - shot.origin).Unit
    assert((shot.direction - expected).Magnitude < 0.0001)
    assert(shot.position == remotePlayer.Character.Head.Position)
end)
check("moving target updates camera aimlock and the next shot without moving the cursor", function()
    local cameraFrame = environment.workspace.CurrentCamera.CFrame
    local oldCursor = inputService.mouse
    inputService.mouse = vector(600, 400)
    remotePlayer.Character.Head.Position = vector(4, 3, 20)
    Clock = Clock + 0.101
    render()
    assert(#recordedShots == 2)
    local shot = recordedShots[2]
    assert((shot.direction - (shot.position - shot.origin).Unit).Magnitude < 0.0001)
    assert((shot.direction - recordedShots[1].direction).Magnitude > 0.01)
    assert(shot.position == remotePlayer.Character.Head.Position)
    assert(environment.workspace.CurrentCamera.CFrame ~= cameraFrame)
    assertAutoCrosshairAligned()
    assert(inputService.mouse.X == 600 and inputService.mouse.Y == 400)
    inputService.mouse = oldCursor
end)
local replacementHandler
check("Framework callback replacement is rebound and still aims each weapon activation", function()
    replacementHandler = function(action)
        if action == "Aim" then return vector(0, 1, 0) end
        return "replacement"
    end
    aimRemote.OnClientInvoke = replacementHandler
    Clock = Clock + 0.101
    render()
    assert(#recordedShots == 3)
    local shot = recordedShots[3]
    assert((shot.direction - (shot.position - shot.origin).Unit).Magnitude < 0.0001)
    assert(aimRemote.OnClientInvoke("Other") == "replacement")
end)
check("unload restores the latest handler and prevents additional weapon activation", function()
    unload()
    assert(aimRemote.OnClientInvoke == replacementHandler)
    Clock = Clock + 1
    render()
    assert(tool.activations == 3)
    aimRemote.OnClientInvoke = originalAim
    localPlayer.Character.Gun = nil
end)

check("diagnostics report state without equipping, firing, or requesting reload", function()
    setupWeapons()
    tool = storeTool(6)
    local requests = #reloadRemote.requests
    local controller = environment.shared.DersHood
    local snapshot = controller.GetDiagnostics()
    assert(snapshot.TargetQuery == "Remote" and snapshot.ResolvedTarget == "Remote")
    assert(snapshot.Gun == tool.Name and snapshot.Ammo == 6 and not snapshot.Equipped)
    assert(snapshot.ServerAcceptance == "unverified")
    assert(snapshot.Counters.ShotAttempts == 0 and snapshot.Counters.EquipAttempts == 0)
    assert(tool.Parent == backpack and tool.activations == 0 and #reloadRemote.requests == requests)
    snapshot.Counters.ShotAttempts = 1000
    assert(controller.GetDiagnostics().Counters.ShotAttempts == 0)
end)
check("diagnostics distinguish attempted shots from target aim replies", function()
    render()
    render()
    Clock = Clock + 0.2
    render(); render()
    local controller = environment.shared.DersHood
    local before = controller.GetDiagnostics()
    assert(before.Equipped and before.ActiveAimCallbacks >= 1)
    assert(before.Counters.EquipAttempts == 1 and before.Counters.ApproachAttempts == 1)
    assert(before.Counters.ShotAttempts == tool.activations and tool.activations > 0)
    aimRemote.OnClientInvoke("Aim", vector(0, 0, 26))
    positionRemote.OnClientInvoke("MOUSEPOS")
    local after = controller.GetDiagnostics()
    assert(after.Counters.AimReplies == before.Counters.AimReplies + 1)
    assert(after.Counters.PositionReplies == before.Counters.PositionReplies + 1)
    assert(after.Counters.ShotAttempts == before.Counters.ShotAttempts)
end)
check("diagnostics report reload attempts and remain readable after unload", function()
    tool.Ammo.Value = 0
    render()
    local controller = environment.shared.DersHood
    local snapshot = controller.GetDiagnostics()
    assert(snapshot.Ammo == 0 and snapshot.Counters.ReloadAttempts == 1)
    assert(snapshot.Status:find("Reloading", 1, true))
    unload()
    assert(controller.GetDiagnostics().Unloaded)
    assert(controller.GetDiagnostics().ActiveAimCallbacks == 0)
    localPlayer.Character.Gun = nil
    backpack.tools = {}
end)

local function pressKey(name, processed)
    inputService.InputBegan:Fire({ KeyCode = name }, processed or false)
end
local function bindKey(action, key)
    find(action .. "Keybind").Activated:Fire()
    pressKey(key)
end
check("each feature has a selectable binding control", function()
    localPlayer.Character = character(20)
    fresh()
    for _, name in ipairs({ "Enabled", "ShowName", "Aimlock", "Fly", "AutoKill", "Void", "ToggleUI", "Unload", "AimHold" }) do
        assert(find(name .. "Keybind").Text ~= "")
    end
end)
check("assigning a feature key does not activate it and replaces its old key", function()
    bindKey("Enabled", "G")
    assert(find("EnabledToggle").Text == "Player ESP: ON")
    assert(saved().Keybinds.Enabled == "G")
    pressKey("G")
    assert(find("EnabledToggle").Text == "Player ESP: OFF")
    pressKey("F1")
    assert(find("EnabledToggle").Text == "Player ESP: OFF")
end)
check("fly rebind disables the old F key and keeps its UI synchronized", function()
    bindKey("Fly", "H")
    pressKey("F")
    assert(find("FlyToggle").Text == "Fly (H): OFF")
    pressKey("H")
    assert(find("FlyToggle").Text == "Fly (H): ON")
    pressKey("H")
    assert(find("FlyToggle").Text == "Fly (H): OFF")
end)
check("void rebind replaces T and updates its label", function()
    bindKey("Void", "V")
    pressT()
    assert(find("VoidToggle").Text == "Void (V): OFF")
    pressKey("V")
    assert(find("VoidToggle").Text == "Void (V): ON")
    pressKey("V")
    assert(find("VoidToggle").Text == "Void (V): OFF")
end)
check("aim enable and hold activation have independent bindings", function()
    bindKey("AimHold", "J")
    pressKey("F4")
    assert(find("AimlockToggle").Text == "Aimlock: ON")
    resetCamera()
    pressRMB()
    render()
    assert(not environment.workspace.CurrentCamera.CFrame.AimedAt)
    inputService.mouse = vector(100, 133)
    pressKey("J")
    render()
    assert(environment.workspace.CurrentCamera.CFrame.AimedAt == remotePlayer.Character.Head.Position)
    inputService.InputEnded:Fire({ KeyCode = "J" })
    resetCamera(); render()
    assert(not environment.workspace.CurrentCamera.CFrame.AimedAt)
    assert(find("AimStatus").Text == "Hold J to aim | inactive")
end)
check("conflicting bindings require a different key without triggering actions", function()
    find("AutoKillKeybind").Activated:Fire()
    pressKey("H")
    assert(find("AutoKillKeybind").Text == "In use")
    assert(find("AutoKillToggle").Text == "Auto Kill (test): OFF")
    pressKey("K")
    assert(saved().Keybinds.AutoKill == "K")
    pressKey("K")
    assert(find("AutoKillToggle").Text == "Auto Kill (test): ON")
    pressKey("K")
end)
check("Escape cancels and Backspace clears a binding", function()
    find("AutoKillKeybind").Activated:Fire()
    pressKey("Escape")
    assert(find("AutoKillKeybind").Text == "K")
    bindKey("ShowName", "Backspace")
    assert(saved().Keybinds.ShowName == "None")
    pressKey("F2")
    assert(find("ShowNameToggle").Text == "Show Names: ON")
end)
check("feature bindings accept middle mouse", function()
    find("ShowNameKeybind").Activated:Fire()
    inputService.InputBegan:Fire(input("MouseButton3"), false)
    assert(find("ShowNameKeybind").Text == "MMB")
    inputService.InputBegan:Fire(input("MouseButton3"), false)
    assert(find("ShowNameToggle").Text == "Show Names: OFF")
end)
check("typing and processed input do not activate bindings", function()
    local before = find("EnabledToggle").Text
    inputService.focusedTextBox = {}
    pressKey("G")
    assert(find("EnabledToggle").Text == before)
    inputService.focusedTextBox = nil
    pressKey("G", true)
    assert(find("EnabledToggle").Text == before)
    find("EnabledKeybind").Activated:Fire()
    inputService.TextBoxFocused:Fire()
    assert(find("EnabledKeybind").Text == "G")
end)
check("UI visibility binding works while the panel is hidden", function()
    bindKey("ToggleUI", "U")
    pressKey("U")
    assert(not find("DersHoodControls").Visible)
    pressKey("U")
    assert(find("DersHoodControls").Visible)
end)
check("bindings persist across rerun and retain their controls", function()
    unload()
    run()
    assert(find("FlyKeybind").Text == "H")
    assert(find("VoidKeybind").Text == "V")
    assert(find("AimHoldKeybind").Text == "J")
    assert(find("ToggleUIKeybind").Text == "U")
    assert(find("ShowNameKeybind").Text == "MMB")
end)
check("custom unload binding replaces End", function()
    bindKey("Unload", "X")
    pressKey("End")
    assert(environment.shared.DersHood ~= nil)
    pressKey("X")
    assert(environment.shared.DersHood == nil and environment.shared.DersHoodFly == nil)
end)
check("duplicate or invalid saved bindings do not activate multiple features", function()
    fresh({ Version = 1, Keybinds = { Enabled = "G", Fly = "G", Void = {}, AimHold = "Unknown" } })
    assert(find("EnabledKeybind").Text == "G")
    assert(find("FlyKeybind").Text == "None")
    assert(find("VoidKeybind").Text == "T")
    assert(find("AimHoldKeybind").Text == "RMB")
    pressKey("G")
    assert(find("EnabledToggle").Text == "Player ESP: OFF")
    assert(find("FlyToggle").Text == "Fly (None): OFF")
    unload()
end)

check("void rolls back when the initial relocation fails", function()
    localPlayer.Character = character(20)
    fresh()
    local model = localPlayer.Character
    local pivotTo = model.PivotTo
    model.PivotTo = function() error("Relocation rejected") end
    local ok = pcall(pressT)
    model.PivotTo = pivotTo
    assert(ok, "Void leaked its relocation exception")
    assert(find("VoidToggle").Text == "Void (T): OFF")
    assert(model.lastClone.destroyed)
    assert(environment.workspace.CurrentCamera.CameraSubject ~= model.lastClone.Humanoid)
    unload()
end)
check("void stops when its root disappears even without a camera", function()
    localPlayer.Character = character(20)
    fresh()
    pressT()
    local model = localPlayer.Character
    model.HumanoidRootPart.Parent = nil
    environment.workspace.CurrentCamera = nil
    render()
    assert(find("VoidToggle").Text == "Void (T): OFF")
    assert(model.lastClone.destroyed)
    resetCamera()
    unload()
end)
check("void exits on a position correction without overriding the corrected position", function()
    localPlayer.Character = character(20)
    fresh()
    pressT()
    local model = localPlayer.Character
    model:PivotTo(frame(3, 0, 20))
    render()
    assert(find("VoidToggle").Text == "Void (T): OFF")
    assert(model.HumanoidRootPart.Position.X == 3 and model.lastClone.destroyed)
    assert(environment.workspace.CurrentCamera.CameraSubject == model.Humanoid)
    assert(environment.shared.DersHood.GetDiagnostics().VoidIssue == "Real character moved; void stopped")
    unload()
end)
check("removing the local proxy restores the real camera and exits void", function()
    localPlayer.Character = character(20)
    fresh()
    pressT()
    local model = localPlayer.Character
    model.lastClone.Parent = nil
    render()
    assert(find("VoidToggle").Text == "Void (T): OFF")
    assert(model.HumanoidRootPart.Position.Z == 20)
    assert(environment.workspace.CurrentCamera.CameraSubject == model.Humanoid)
    unload()
end)

check("void movement pauses outside the window and resumes on focus", function()
    localPlayer.Character = character(20)
    fresh()
    pressT()
    local proxy = localPlayer.Character.lastClone
    local before = proxy:GetPivot().Position
    inputService.keys.W = true
    inputService.WindowFocusReleased:Fire()
    render()
    assert((proxy:GetPivot().Position - before).Magnitude == 0)
    inputService.WindowFocused:Fire()
    render()
    assert(proxy:GetPivot().Position.Z < before.Z)
    inputService.keys = {}
    unload()
end)
check("void refuses a clone missing its camera Humanoid", function()
    localPlayer.Character = character(20)
    fresh()
    local model = localPlayer.Character
    local clone = model.Clone
    model.Clone = function(self)
        local proxy = clone(self)
        proxy.Humanoid = nil
        return proxy
    end
    pressT()
    assert(find("VoidToggle").Text == "Void (T): OFF" and model.lastClone.destroyed)
    assert(model.HumanoidRootPart.Position.Z == 20)
    model.Clone = clone
    unload()
end)
check("void cleanup completes even if returning the character fails", function()
    localPlayer.Character = character(20)
    fresh()
    pressT()
    local model = localPlayer.Character
    local pivotTo = model.PivotTo
    model.PivotTo = function() error("Return rejected") end
    local hover = find("DersHoodVoidHover")
    assert(pcall(pressT))
    assert(find("VoidToggle").Text == "Void (T): OFF" and model.lastClone.destroyed)
    assert(environment.workspace.CurrentCamera.CameraSubject == model.Humanoid)
    assert(hover.destroyed)
    model.PivotTo = pivotTo
    unload()
end)

check("void still validates its resources during keybind capture", function()
    localPlayer.Character = character(20)
    fresh()
    pressT()
    find("VoidKeybind").Activated:Fire()
    localPlayer.Character.HumanoidRootPart.Parent = nil
    render()
    assert(find("VoidToggle").Text == "Void (T): OFF")
    assert(localPlayer.Character.lastClone.destroyed)
    pressKey("Escape")
    unload()
end)
check("losing the void hover restores the local avatar position and camera", function()
    localPlayer.Character = character(20)
    fresh()
    pressT()
    find("DersHoodVoidHover").Parent = nil
    render()
    assert(find("VoidToggle").Text == "Void (T): OFF")
    assert(localPlayer.Character.HumanoidRootPart.Position.Z == 20)
    assert(environment.workspace.CurrentCamera.CameraSubject == localPlayer.Character.Humanoid)
    assert(environment.shared.DersHood.GetDiagnostics().VoidIssue == "Void hover unavailable")
    unload()
end)

check("delayed weapon callbacks retain the selected head during cooldown", function()
    setupWeapons()
    tool = makeTool()
    render()
    Clock = Clock + 0.2
    render(); render()
    localPlayer.Character.BodyEffects = effects({ GunFiring = true })
    render()
    local origin = vector(1, 2, 26)
    local expected = (remotePlayer.Character.Head.Position - origin).Unit
    assert((aimRemote.OnClientInvoke("Aim", origin, false) - expected).Magnitude < 0.0001)
    assert(positionRemote.OnClientInvoke("MOUSEPOS") == remotePlayer.Character.Head.Position)
    localPlayer.Character.BodyEffects = nil
    unload()
end)
check("void combat keeps the local camera while the real character approaches and aims", function()
    setupWeapons()
    tool = makeTool()
    pressT()
    local model = localPlayer.Character
    local proxy = model.lastClone
    assert(find("AutoKillToggle").Text == "Auto Kill (test): ON")
    render()
    assert((model.HumanoidRootPart.Position - remotePlayer.Character.HumanoidRootPart.Position).Magnitude <= 12)
    Clock = Clock + 0.2
    render(); render()
    assert(tool.activations == 1 and find("VoidToggle").Text == "Void (T): COMBAT")
    assert(environment.workspace.CurrentCamera.CameraSubject == proxy.Humanoid and not proxy.destroyed)
    local origin = model.HumanoidRootPart.Position
    local expected = (remotePlayer.Character.Head.Position - origin).Unit
    assert((aimRemote.OnClientInvoke("Aim", origin, false) - expected).Magnitude < 0.0001)
    remotePlayer.Character.BodyEffects = effects({ ["K.O"] = true })
    render()
    assert(find("AutoKillToggle").Text == "Auto Kill (test): OFF")
    assert(find("VoidToggle").Text == "Void (T): ON")
    assert(model.HumanoidRootPart.Position.X == 10000 and not proxy.destroyed)
    assert(environment.shared.DersHood.GetDiagnostics().VoidPhase == "parked")
    unload()
end)

check("Auto Kill can start inside void and manual stop parks without destroying its avatar", function()
    setupWeapons()
    tool = makeTool()
    find("AutoKillToggle").Activated:Fire()
    pressT()
    local proxy = localPlayer.Character.lastClone
    find("AutoKillToggle").Activated:Fire()
    assert(not proxy.destroyed and find("VoidToggle").Text == "Void (T): ON")
    render()
    Clock = Clock + 0.2
    render(); render()
    assert(tool.activations == 1 and find("VoidToggle").Text == "Void (T): COMBAT")
    find("AutoKillToggle").Activated:Fire()
    render()
    assert(localPlayer.Character.HumanoidRootPart.Position.X == 10000)
    assert(not proxy.destroyed and environment.workspace.CurrentCamera.CameraSubject == proxy.Humanoid)
    assert(aimRemote.OnClientInvoke("MOUSEPOS") == baselinePosition)
    unload()
end)
check("a rejected void combat approach stops both features without undoing the correction", function()
    setupWeapons()
    tool = makeTool()
    pressT()
    render()
    localPlayer.Character:PivotTo(frame(0, 0, 50))
    Clock = Clock + 0.2
    render()
    assert(tool.activations == 0 and localPlayer.Character.HumanoidRootPart.Position.Z == 50)
    assert(find("AutoKillToggle").Text == "Auto Kill (test): OFF")
    assert(find("VoidToggle").Text == "Void (T): OFF")
    assert(environment.workspace.CurrentCamera.CameraSubject == localPlayer.Character.Humanoid)
    unload()
end)
check("a downed target stays stopped after standing up until Auto Kill is enabled again", function()
    setupWeapons()
    tool = makeTool()
    render()
    Clock = Clock + 0.2
    render(); render()
    local before = tool.activations
    remotePlayer.Character.BodyEffects = effects({ ["K.O"] = true })
    render()
    assert(find("AutoKillToggle").Text == "Auto Kill (test): OFF")
    assert(aimRemote.OnClientInvoke("MOUSEPOS") == baselinePosition)
    remotePlayer.Character.BodyEffects = nil
    Clock = Clock + 2
    render(); render()
    assert(tool.activations == before)
    unload()
end)

check("camera aimlock fires a crosshair-only weapon without executor callbacks", function()
    setupWeapons()
    tool = makeTool()
    environment.getcallbackvalue = nil
    local activate = tool.Activate
    local aimedAtShot = false
    function tool:Activate()
        assertAutoCrosshairAligned()
        aimedAtShot = true
        activate(self)
    end
    render()
    Clock = Clock + 0.2
    render(); render()
    assert(tool.activations == 1 and aimedAtShot, "Crosshair weapon did not aim at its target before firing")
    unload()
    environment.getcallbackvalue = readCallback
end)

check("off-center camera aiming aligns the real perspective ray before each shot", function()
    local function cross(a, b)
        return vector(a.Y*b.Z-a.Z*b.Y, a.Z*b.X-a.X*b.Z, a.X*b.Y-a.Y*b.X)
    end
    local function dot(a, b) return a.X*b.X+a.Y*b.Y+a.Z*b.Z end
    local Matrix = {}
    Matrix.__index = Matrix
    local function matrix(position, right, up, back)
        return setmetatable({ Position=position, right=right, up=up, back=back }, Matrix)
    end
    function Matrix:VectorToWorldSpace(v) return self.right*v.X+self.up*v.Y+self.back*v.Z end
    function Matrix:VectorToObjectSpace(v) return vector(dot(self.right,v),dot(self.up,v),dot(self.back,v)) end
    function Matrix:PointToObjectSpace(v) return self:VectorToObjectSpace(v-self.Position) end
    function Matrix:Inverse()
        return matrix(self:VectorToObjectSpace(self.Position)*-1,
            vector(self.right.X,self.up.X,self.back.X), vector(self.right.Y,self.up.Y,self.back.Y),
            vector(self.right.Z,self.up.Z,self.back.Z))
    end
    Matrix.__mul = function(a,b)
        return matrix(a.Position+a:VectorToWorldSpace(b.Position), a:VectorToWorldSpace(b.right),
            a:VectorToWorldSpace(b.up),a:VectorToWorldSpace(b.back))
    end
    local originalLookAt = environment.CFrame.lookAt
    local originalFromMatrix = environment.CFrame.fromMatrix
    local function lookAt(origin, target)
        local forward = (target-origin).Unit
        local right = cross(forward,vector(0,1,0)).Unit
        return matrix(origin,right,cross(right,forward),forward*-1)
    end
    setupWeapons()
    tool = makeTool()
    environment.CFrame.lookAt = lookAt
    environment.CFrame.fromMatrix = matrix
    local cam = environment.workspace.CurrentCamera
    cam.CFrame = lookAt(vector(0,5,32),vector(0,5,12))
    local focal = 380
    cam.ViewportPointToRay = function(self,x,y)
        return { Direction=self.CFrame:VectorToWorldSpace(vector((x-400)/focal,-(y-300)/focal,-1).Unit) }
    end
    cam.WorldToViewportPoint = function(self, point)
        local localPoint = self.CFrame:PointToObjectSpace(point)
        local depth = -localPoint.Z
        return vector(400+localPoint.X*focal/depth,300-localPoint.Y*focal/depth,depth), depth>0
    end
    local oldCursor = inputService.mouse
    inputService.mouse = vector(650,410)
    local activate = tool.Activate
    function tool:Activate()
        local point, visible = cam:WorldToViewportPoint(remotePlayer.Character.Head.Position)
        local pointer = inputService.mouse-vector(0,36)
        assert(visible and (vector(point.X,point.Y)-pointer).Magnitude < 0.001)
        assert(math.abs(cam.CFrame.right.Y) < 0.000001 and cam.CFrame.up.Y > 0,
            "Off-center aiming rolled the camera horizon")
        activate(self)
    end
    render()
    Clock=Clock+0.2
    render(); render()
    assert(tool.activations == 1)
    inputService.mouse = vector(230,180)
    remotePlayer.Character.Head.Position = vector(2,4,20)
    Clock=Clock+0.2
    render()
    assert(tool.activations == 2)
    local angle = 0.22
    cam.CFrame = matrix(vector(0,5,32),vector(math.cos(angle),math.sin(angle),0),
        vector(-math.sin(angle),math.cos(angle),0),vector(0,0,1))
    for index, cursor in ipairs({ vector(160,150),vector(640,150),vector(160,510),vector(640,510) }) do
        inputService.mouse = cursor
        remotePlayer.Character.Head.Position = vector(index-2,2+index,20)
        local previousShots = tool.activations
        Clock=Clock+0.051
        render()
        assert(tool.activations == previousShots+1)
    end
    local project = cam.WorldToViewportPoint
    cam.WorldToViewportPoint = function(self, point)
        local screen, visible = project(self, point)
        return screen+vector(3,0,0), visible
    end
    local beforeError = tool.activations
    Clock=Clock+0.051
    render()
    assert(tool.activations == beforeError, "Three-pixel aiming error must pause firing")
    cam.WorldToViewportPoint = project
    local before = tool.activations
    inputService.mouse = vector(900,700)
    Clock=Clock+0.2
    render()
    assert(tool.activations == before and find("AutoKillStatus").Text == "Aligning crosshair with Remote")
    inputService.mouse = vector(650,336)
    remotePlayer.Character.Head.Position = vector(0,1000,31.99)
    local levelFrame = cam.CFrame
    Clock=Clock+0.051
    render()
    assert(tool.activations == before and cam.CFrame == levelFrame,
        "An unreachable upright aim must pause instead of flipping the view")
    inputService.mouse = oldCursor
    unload()
    environment.CFrame.lookAt = originalLookAt
    environment.CFrame.fromMatrix = originalFromMatrix
    resetCamera()
end)

check("acknowledged shots can retry after 50 ms without an early extra shot", function()
    setupWeapons()
    tool = makeTool()
    local activate = tool.Activate
    function tool:Activate()
        activate(self)
        self.Ammo.Value = self.Ammo.Value - 1
    end
    render()
    Clock = Clock + 0.2
    render(); render()
    assert(tool.activations == 1)
    Clock = Clock + 0.049
    render()
    assert(tool.activations == 1)
    Clock = Clock + 0.002
    render()
    assert(tool.activations == 2)
    unload()
end)

check("a moving target is not mistaken for a rejected approach", function()
    setupWeapons()
    tool = makeTool()
    render()
    remotePlayer.Character.HumanoidRootPart.Position = vector(0,0,50)
    remotePlayer.Character.HumanoidRootPart.CFrame = frame(0,0,50)
    remotePlayer.Character.Head.Position = vector(0,3,50)
    Clock=Clock+0.2
    render()
    assert(find("AutoKillToggle").Text == "Auto Kill (test): ON")
    assert(find("AutoKillStatus").Text == "Waiting to approach target" and tool.activations == 0)
    Clock=Clock+1
    render()
    assert(localPlayer.Character.HumanoidRootPart.Position.Z == 56)
    Clock=Clock+0.2
    render(); render()
    assert(tool.activations == 1)
    unload()
end)
check("a ready loaded backup replaces a disabled equipped gun", function()
    setupWeapons()
    local disabled = makeTool()
    disabled.Enabled = false
    local backup = storeTool(6)
    localPlayer.Character.Gun = disabled
    render()
    assert(localPlayer.Character.Gun == backup and backup.Parent == localPlayer.Character)
    assert(disabled.activations == 0)
    unload()
    backpack.tools = {}
end)
check("camera obstruction blocks crosshair shots even when the muzzle path is clear", function()
    setupWeapons()
    tool = makeTool()
    local raycast = environment.workspace.Raycast
    environment.workspace.Raycast = function(_, origin)
        if origin == environment.workspace.CurrentCamera.CFrame.Position then
            return { Instance = { IsDescendantOf = function() return false end } }
        end
    end
    render()
    Clock=Clock+0.2
    render(); render()
    assert(tool.activations == 0 and find("AutoKillStatus").Text == "Crosshair blocked by geometry")
    environment.workspace.Raycast = raycast
    unload()
end)
check("weapon activation errors stop the run without breaking the render loop", function()
    setupWeapons()
    tool = makeTool()
    tool.Activate = function() error("Weapon unavailable") end
    render()
    Clock=Clock+0.2
    assert(pcall(render))
    assert(pcall(render))
    assert(find("AutoKillToggle").Text == "Auto Kill (test): OFF")
    assert(find("AutoKillStatus").Text == "Weapon activation failed; stopped")
    assert(not tool.held)
    unload()
end)

check("failed equip stops cleanly without requesting reload or firing", function()
    setupWeapons()
    local backup = storeTool(6)
    local equip = localPlayer.Character.Humanoid.EquipTool
    localPlayer.Character.Humanoid.EquipTool = function() error("Equip rejected") end
    assert(pcall(render))
    assert(find("AutoKillToggle").Text == "Auto Kill (test): OFF")
    assert(find("AutoKillStatus").Text == "Weapon equip failed; stopped")
    assert(backup.activations == 0 and #reloadRemote.requests == 0)
    localPlayer.Character.Humanoid.EquipTool = equip
    unload()
    backpack.tools = {}
end)
check("failed reload stops cleanly without firing an empty weapon", function()
    setupWeapons()
    tool = makeTool()
    tool.Ammo.Value = 0
    local reload = reloadRemote.FireServer
    reloadRemote.FireServer = function() error("Reload unavailable") end
    assert(pcall(render))
    assert(find("AutoKillToggle").Text == "Auto Kill (test): OFF")
    assert(find("AutoKillStatus").Text == "Reload request failed; stopped" and tool.activations == 0)
    reloadRemote.FireServer = reload
    unload()
end)
check("approach errors stop before aiming or firing", function()
    setupWeapons()
    tool = makeTool()
    local model = localPlayer.Character
    local pivotTo = model.PivotTo
    model.PivotTo = function() error("Character not movable") end
    assert(pcall(render))
    assert(find("AutoKillToggle").Text == "Auto Kill (test): OFF")
    assert(find("AutoKillStatus").Text == "Target approach failed; stopped" and tool.activations == 0)
    model.PivotTo = pivotTo
    unload()
end)
check("failed weapon release prevents further activation attempts", function()
    setupWeapons()
    tool = makeTool()
    render()
    Clock=Clock+0.2
    render()
    assert(tool.activations == 1)
    local deactivate = tool.Deactivate
    tool.Deactivate = function() error("Release unavailable") end
    Clock=Clock+0.2
    assert(pcall(render))
    assert(find("AutoKillToggle").Text == "Auto Kill (test): OFF")
    assert(find("AutoKillStatus").Text == "Weapon release failed; stopped" and tool.activations == 1)
    tool.Deactivate = deactivate
    tool:Deactivate()
    unload()
end)

local function manualWeapon()
    setupWeapons()
    find("AutoKillToggle").Activated:Fire()
    return makeTool()
end
local function holdFire(processed)
    inputService.InputBegan:Fire(input("MouseButton1"), processed or false)
end
local function releaseFire()
    inputService.InputEnded:Fire(input("MouseButton1"))
end
check("rapid fire and auto reload start enabled with configurable keys on every run", function()
    fresh({ Version=1, Settings={ RapidFire=false, AutoReload=false }, Keybinds={ RapidFire="G", AutoReload="H" } })
    assert(find("RapidFireToggle").Text == "Rapid Fire: ON")
    assert(find("AutoReloadToggle").Text == "Auto Reload: ON")
    assert(find("RapidFireKeybind").Text == "G" and find("AutoReloadKeybind").Text == "H")
    pressKey("G")
    assert(find("RapidFireToggle").Text == "Rapid Fire: OFF")
    unload()
    run()
    assert(find("RapidFireToggle").Text == "Rapid Fire: ON")
    unload()
end)
check("manual rapid fire requires held input and stops immediately on release", function()
    local gun = manualWeapon()
    render()
    assert(gun.activations == 0)
    local view = environment.workspace.CurrentCamera.CFrame
    holdFire()
    render()
    assert(gun.activations == 1)
    Clock=Clock+0.049
    render()
    assert(gun.activations == 1)
    Clock=Clock+0.002
    render()
    assert(gun.activations == 2)
    releaseFire()
    assert(not gun.held)
    Clock=Clock+1
    render()
    assert(gun.activations == 2 and environment.workspace.CurrentCamera.CFrame == view)
    unload()
end)
check("UI input and keybind capture do not start manual firing", function()
    local gun = manualWeapon()
    holdFire(true)
    render()
    assert(gun.activations == 0)
    releaseFire()
    find("RapidFireKeybind").Activated:Fire()
    holdFire()
    pressKey("Escape")
    render()
    assert(gun.activations == 0)
    unload()
end)
check("auto reload requests immediately on an empty equipped magazine without changing ammo", function()
    local gun = manualWeapon()
    gun.Ammo.Value=0
    render()
    assert(#reloadRemote.requests == 1 and gun.Ammo.Value == 0)
    render(); render()
    assert(#reloadRemote.requests == 1)
    localPlayer.Character.BodyEffects=effects({ Reload=true })
    Clock=Clock+4
    render()
    assert(#reloadRemote.requests == 1 and gun.activations == 0)
    localPlayer.Character.BodyEffects=nil
    gun.Ammo.Value=6
    render()
    gun.Ammo.Value=0
    render()
    assert(#reloadRemote.requests == 2 and gun.Ammo.Value == 0)
    unload()
end)
check("manual repeat never forces weapon readiness or edits its cooldown", function()
    local gun = manualWeapon()
    gun.Enabled=false
    gun.ShootingCooldown=0.4
    holdFire()
    Clock=Clock+1
    render(); render()
    assert(gun.activations == 0 and gun.Enabled == false and gun.ShootingCooldown == 0.4)
    gun.Enabled=true
    render()
    assert(gun.activations == 1 and gun.Ammo.Value == 6)
    releaseFire()
    unload()
end)
check("Auto Kill and manual fire share reload throttling without duplicate shots", function()
    setupWeapons()
    local gun=makeTool()
    holdFire()
    render()
    Clock=Clock+0.2
    render(); render()
    local snapshot=environment.shared.DersHood.GetDiagnostics()
    assert(gun.activations == 1 and snapshot.Counters.ManualShotAttempts == 0)
    gun.Ammo.Value=0
    render()
    assert(#reloadRemote.requests == 1)
    find("AutoKillToggle").Activated:Fire()
    Clock=Clock+0.1
    render()
    assert(#reloadRemote.requests == 1)
    releaseFire()
    unload()
end)
check("manual fire pauses on focus loss and errors disable only its feature", function()
    local gun=manualWeapon()
    holdFire()
    render()
    inputService.WindowFocusReleased:Fire()
    Clock=Clock+1
    render()
    assert(gun.activations == 1 and not gun.held)
    inputService.WindowFocused:Fire()
    gun.Activate=function() error("Manual fire unavailable") end
    holdFire()
    assert(pcall(render))
    assert(find("RapidFireToggle").Text == "Rapid Fire: OFF")
    assert(find("AutoReloadToggle").Text == "Auto Reload: ON")
    releaseFire()
    unload()
end)
check("turning off auto reload prevents both manual and Auto Kill requests", function()
    setupWeapons()
    local gun=makeTool()
    gun.Ammo.Value=0
    find("AutoReloadToggle").Activated:Fire()
    render()
    assert(#reloadRemote.requests == 0)
    assert(find("AutoKillStatus").Text == "Magazine empty; auto reload off")
    find("AutoKillToggle").Activated:Fire()
    render()
    assert(#reloadRemote.requests == 0)
    unload()
end)

check("respawn clears held fire before a replacement character receives a gun", function()
    local gun=manualWeapon()
    holdFire()
    render()
    assert(gun.activations == 1)
    localPlayer.CharacterRemoving:Fire(localPlayer.Character)
    assert(not gun.held)
    localPlayer.Character=character(20)
    local replacement=makeTool()
    Clock=Clock+1
    render()
    assert(replacement.activations == 0)
    unload()
end)

local function autoKillReloadWeapon()
    setupWeapons()
    return makeTool()
end
local function enableReloadRetreat()
    if find("ReloadVoidToggle").Text == "Reload Void: OFF" then find("ReloadVoidToggle").Activated:Fire() end
end
check("reload retreat starts enabled and has a selectable F7 binding", function()
    fresh()
    assert(find("ReloadVoidToggle").Text == "Reload Void: ON")
    assert(find("ReloadVoidKeybind").Text == "F7")
    unload()
end)
check("Auto Kill retreats before reload and resumes only after completion", function()
    local gun=autoKillReloadWeapon()
    enableReloadRetreat()
    render()
    Clock=Clock+0.2
    render(); render()
    assert(gun.activations == 1)
    gun.Ammo.Value=0
    render()
    local model=localPlayer.Character
    local proxy=model.lastClone
    assert(model.HumanoidRootPart.Position.X == 10000)
    assert(find("VoidToggle").Text == "Void (T): RELOAD" and #reloadRemote.requests == 1)
    assert(environment.shared.DersHood.GetDiagnostics().ReloadRetreatActive)
    assert(environment.workspace.CurrentCamera.CameraSubject == proxy.Humanoid)
    gun.Ammo.Value=6
    model.BodyEffects=effects({ Reload=true })
    Clock=Clock+0.2
    render()
    assert(gun.activations == 1 and not proxy.destroyed)
    model.BodyEffects=nil
    render()
    assert(proxy.destroyed and find("VoidToggle").Text == "Void (T): OFF")
    assert(model.HumanoidRootPart.Position.X == 0)
    render()
    Clock=Clock+0.2
    render(); render()
    assert(gun.activations == 2)
    releaseFire()
    unload()
end)
check("user-enabled void stays enabled across Auto Kill reload retreats", function()
    setupWeapons()
    enableReloadRetreat()
    tool=makeTool()
    pressT()
    local model=localPlayer.Character
    local proxy=model.lastClone
    render()
    Clock=Clock+0.2
    render(); render()
    assert(tool.activations == 1)
    tool.Ammo.Value=0
    render()
    assert(model.HumanoidRootPart.Position.X == 10000)
    assert(find("VoidToggle").Text == "Void (T): RELOAD")
    assert(environment.shared.DersHood.GetDiagnostics().VoidPhase == "reload")
    tool.Ammo.Value=6
    Clock=Clock+0.2
    render()
    assert(not proxy.destroyed and find("VoidToggle").Text == "Void (T): COMBAT")
    Clock=Clock+0.2
    render(); render()
    assert(tool.activations == 2)
    unload()
end)
check("native reload state retreats even when automatic reload requests are disabled", function()
    local gun=autoKillReloadWeapon()
    enableReloadRetreat()
    find("AutoReloadToggle").Activated:Fire()
    localPlayer.Character.BodyEffects=effects({ Reload=true })
    render()
    assert(find("VoidToggle").Text == "Void (T): RELOAD" and #reloadRemote.requests == 0)
    localPlayer.Character.BodyEffects=nil
    render()
    assert(find("VoidToggle").Text == "Void (T): OFF" and gun.Ammo.Value == 6)
    unload()
end)
check("manual void cancellation is respected until the magazine refills", function()
    local gun=autoKillReloadWeapon()
    enableReloadRetreat()
    gun.Ammo.Value=0
    render()
    pressT()
    Clock=Clock+0.2
    render()
    assert(find("VoidToggle").Text == "Void (T): OFF")
    assert(not environment.shared.DersHood.GetDiagnostics().ReloadRetreatActive)
    gun.Ammo.Value=6
    render()
    gun.Ammo.Value=0
    render()
    assert(find("VoidToggle").Text == "Void (T): RELOAD")
    unload()
end)
check("a reload timeout returns the avatar and stops automatic reload retries", function()
    local gun=autoKillReloadWeapon()
    enableReloadRetreat()
    gun.Ammo.Value=0
    render()
    local proxy=localPlayer.Character.lastClone
    Clock=Clock+15.1
    render()
    assert(proxy.destroyed and find("VoidToggle").Text == "Void (T): OFF")
    assert(find("AutoReloadToggle").Text == "Auto Reload: OFF")
    assert(environment.shared.DersHood.GetDiagnostics().ReloadRetreatIssue == "Reload timed out")
    local requests=#reloadRemote.requests
    Clock=Clock+4
    render()
    assert(#reloadRemote.requests == requests and gun.Ammo.Value == 0)
    unload()
end)
check("unequipping during a reload retreat restores normal camera control", function()
    local gun=autoKillReloadWeapon()
    enableReloadRetreat()
    gun.Ammo.Value=0
    render()
    local model=localPlayer.Character
    gun.Parent=backpack
    model.Gun=nil
    render()
    assert(find("VoidToggle").Text == "Void (T): OFF")
    assert(environment.workspace.CurrentCamera.CameraSubject == model.Humanoid)
    unload()
end)
check("position corrections during reload retreat are preserved", function()
    local gun=autoKillReloadWeapon()
    enableReloadRetreat()
    gun.Ammo.Value=0
    render()
    localPlayer.Character:PivotTo(frame(3,0,20))
    render()
    assert(localPlayer.Character.HumanoidRootPart.Position.X == 3)
    assert(find("VoidToggle").Text == "Void (T): OFF")
    assert(not environment.shared.DersHood.GetDiagnostics().ReloadRetreatActive)
    unload()
end)
check("reload errors unwind an automatically created retreat", function()
    local gun=autoKillReloadWeapon()
    enableReloadRetreat()
    gun.Ammo.Value=0
    local reload=reloadRemote.FireServer
    reloadRemote.FireServer=function() error("Reload rejected") end
    render()
    assert(find("VoidToggle").Text == "Void (T): OFF")
    assert(localPlayer.Character.lastClone.destroyed)
    assert(find("AutoKillToggle").Text == "Auto Kill (test): OFF")
    reloadRemote.FireServer=reload
    unload()
end)
check("unload removes an active reload retreat and returns the real character", function()
    local gun=autoKillReloadWeapon()
    enableReloadRetreat()
    gun.Ammo.Value=0
    render()
    local model=localPlayer.Character
    local proxy=model.lastClone
    unload()
    assert(proxy.destroyed and model.HumanoidRootPart.Position.X == 0)
    assert(environment.workspace.CurrentCamera.CameraSubject == model.Humanoid)
end)

check("failed reload retreat setup stops requests without repeated clone attempts", function()
    local gun=autoKillReloadWeapon()
    enableReloadRetreat()
    gun.Ammo.Value=0
    local model=localPlayer.Character
    local clone=model.Clone
    local attempts=0
    model.Clone=function() attempts=attempts+1; error("Clone unavailable") end
    render(); render()
    assert(attempts == 1 and #reloadRemote.requests == 0)
    assert(find("AutoReloadToggle").Text == "Auto Reload: OFF")
    assert(find("VoidToggle").Text == "Void (T): OFF")
    model.Clone=clone
    unload()
end)
check("respawn during reload retreat cleans up without moving the departing character", function()
    local gun=autoKillReloadWeapon()
    enableReloadRetreat()
    gun.Ammo.Value=0
    render()
    local model=localPlayer.Character
    local parked=model.HumanoidRootPart.Position
    local proxy=model.lastClone
    localPlayer.CharacterRemoving:Fire(model)
    assert(proxy.destroyed and model.HumanoidRootPart.Position == parked)
    assert(not environment.shared.DersHood.GetDiagnostics().ReloadRetreatActive)
    localPlayer.Character=character(20)
    render()
    assert(find("VoidToggle").Text == "Void (T): OFF")
    unload()
end)
check("disabling reload void ends only its automatically created retreat", function()
    local gun=autoKillReloadWeapon()
    enableReloadRetreat()
    gun.Ammo.Value=0
    render()
    find("ReloadVoidToggle").Activated:Fire()
    render()
    assert(find("VoidToggle").Text == "Void (T): OFF")
    assert(find("AutoReloadToggle").Text == "Auto Reload: ON")
    assert(gun.Ammo.Value == 0 and #reloadRemote.requests == 1)
    unload()
end)

local function enableCombatMove()
    if find("CombatMoveToggle").Text == "Combat Move: OFF" then find("CombatMoveToggle").Activated:Fire() end
end
check("combat movement defaults on and has a configurable F8 binding", function()
    fresh()
    assert(find("CombatMoveToggle").Text == "Combat Move: ON")
    assert(find("CombatMoveKeybind").Text == "F8")
    unload()
end)
check("crosshair aligns on teleport and firing starts on the first confirmed landing frame", function()
    setupWeapons()
    enableCombatMove()
    tool=makeTool()
    render()
    assert(tool.activations == 0)
    assertAutoCrosshairAligned()
    Clock=Clock+0.049
    render()
    assert(tool.activations == 0)
    Clock=Clock+0.002
    render()
    assert(tool.activations == 1)
    unload()
end)
check("combat movement changes nearby positions without teleporting every render", function()
    setupWeapons()
    enableCombatMove()
    tool=makeTool()
    render()
    Clock=Clock+0.051
    render()
    local previous=localPlayer.Character.HumanoidRootPart.Position
    for step=1,3 do
        local counters=environment.shared.DersHood.GetDiagnostics().Counters
        for _=1,10 do render() end
        assert(environment.shared.DersHood.GetDiagnostics().Counters.RepositionAttempts == counters.RepositionAttempts)
        Clock=Clock+0.251
        render()
        local position=localPlayer.Character.HumanoidRootPart.Position
        assert((position-previous).Magnitude > 2)
        assert((position-remotePlayer.Character.HumanoidRootPart.Position).Magnitude < 7)
        local shots=tool.activations
        assertAutoCrosshairAligned()
        Clock=Clock+0.051
        render()
        assert(tool.activations == shots+1)
        previous=position
    end
    assert(environment.shared.DersHood.GetDiagnostics().Counters.RepositionAttempts == 3)
    unload()
end)
check("blocked combat positions are skipped before teleporting", function()
    setupWeapons()
    enableCombatMove()
    tool=makeTool()
    local raycast=environment.workspace.Raycast
    environment.workspace.Raycast=function(_, origin, direction)
        local destination=origin+direction
        if math.abs(destination.Z-26)<0.001 then
            return { Instance={ IsDescendantOf=function() return false end } }
        end
    end
    render()
    assert(localPlayer.Character.HumanoidRootPart.Position.X == 6)
    assert(environment.shared.DersHood.GetDiagnostics().CombatPositionIndex == 2)
    assert(tool.activations == 0)
    environment.workspace.Raycast=raycast
    unload()
end)
check("fully blocked movement pauses with bounded position-search retries", function()
    setupWeapons()
    enableCombatMove()
    tool=makeTool()
    local raycast=environment.workspace.Raycast
    local checks=0
    environment.workspace.Raycast=function()
        checks=checks+1
        return { Instance={ IsDescendantOf=function() return false end } }
    end
    local original=localPlayer.Character.HumanoidRootPart.Position
    render()
    assert(find("AutoKillStatus").Text == "No clear position near target")
    assert(localPlayer.Character.HumanoidRootPart.Position == original and tool.activations == 0)
    local firstChecks=checks
    render(); render()
    assert(checks == firstChecks)
    environment.workspace.Raycast=raycast
    unload()
end)
check("combat movement stops on a rejected landing without overriding the corrected position", function()
    setupWeapons()
    enableCombatMove()
    tool=makeTool()
    render()
    Clock=Clock+0.051
    render()
    local previous=localPlayer.Character.HumanoidRootPart.CFrame
    Clock=Clock+0.251
    render()
    localPlayer.Character:PivotTo(previous)
    Clock=Clock+0.051
    local before=tool.activations
    render()
    assert(find("AutoKillToggle").Text == "Auto Kill (test): OFF")
    assert(localPlayer.Character.HumanoidRootPart.CFrame == previous and tool.activations == before)
    unload()
end)
check("combat movement pauses during reload retreat and resumes afterward", function()
    setupWeapons()
    enableCombatMove()
    enableReloadRetreat()
    tool=makeTool()
    render()
    Clock=Clock+0.051
    render()
    tool.Ammo.Value=0
    render()
    assert(find("VoidToggle").Text == "Void (T): RELOAD")
    local moves=environment.shared.DersHood.GetDiagnostics().Counters.RepositionAttempts
    Clock=Clock+1
    render()
    assert(environment.shared.DersHood.GetDiagnostics().Counters.RepositionAttempts == moves)
    assert(localPlayer.Character.HumanoidRootPart.Position.X >= 10000)
    tool.Ammo.Value=6
    render()
    render()
    Clock=Clock+0.051
    render()
    assert(tool.activations == 2 and find("VoidToggle").Text == "Void (T): OFF")
    unload()
end)
check("combat movement can be disabled without losing target aim", function()
    setupWeapons()
    enableCombatMove()
    tool=makeTool()
    render()
    Clock=Clock+0.051
    render()
    pressKey("F8")
    local position=localPlayer.Character.HumanoidRootPart.Position
    Clock=Clock+1
    render()
    assert(localPlayer.Character.HumanoidRootPart.Position == position)
    assertAutoCrosshairAligned()
    assert(environment.shared.DersHood.GetDiagnostics().CombatMove == false)
    unload()
end)

check("combat movement continues during weapon cooldown without sending extra shots", function()
    setupWeapons()
    enableCombatMove()
    tool=makeTool()
    render()
    Clock=Clock+0.051
    render()
    assert(tool.activations == 1)
    localPlayer.Character.BodyEffects=effects({ GunFiring=true })
    for _=1,2 do
        local previous=localPlayer.Character.HumanoidRootPart.Position
        Clock=Clock+0.251
        render()
        assert((localPlayer.Character.HumanoidRootPart.Position-previous).Magnitude > 2)
        Clock=Clock+0.051
        render()
        assert(tool.activations == 1)
        assert(find("AutoKillStatus").Text == "Waiting for weapon cooldown")
    end
    localPlayer.Character.BodyEffects=nil
    render()
    assert(tool.activations == 2)
    unload()
end)

local function setInterval(ms)
    find("FireIntervalInput").Text=tostring(ms)
    find("FireIntervalInput").FocusLost:Fire()
end
check("rapid trigger defaults to 20 ms and validates saved timing controls", function()
    fresh()
    assert(find("FireIntervalInput").Text == "20")
    find("FireSlower").Activated:Fire()
    assert(find("FireIntervalInput").Text == "30")
    find("FireFaster").Activated:Fire()
    assert(find("FireIntervalInput").Text == "20")
    setInterval(40)
    assert(saved().Settings.FireIntervalMs == 40)
    for _, invalid in ipairs({ "0", "-1", "201", "nan", "bad" }) do
        setInterval(invalid)
        assert(find("FireIntervalInput").Text == "40")
    end
    unload()
    run()
    assert(find("FireIntervalInput").Text == "40")
    unload()
end)
check("20 ms trigger cadence avoids frame rounding and sends no catch-up burst", function()
    local gun=manualWeapon()
    setInterval(20)
    gun.Ammo.Value=100
    gun.MaxAmmo.Value=100
    local activate=gun.Activate
    function gun:Activate() activate(self); self.Ammo.Value=self.Ammo.Value-1 end
    local view=environment.workspace.CurrentCamera.CFrame
    holdFire()
    render()
    for _=1,15 do
        local previous=gun.activations
        Clock=Clock+1/60
        render()
        assert(gun.activations-previous <= 1)
    end
    assert(gun.activations >= 12 and gun.activations <= 13)
    assert(environment.workspace.CurrentCamera.CFrame == view)
    local previous=gun.activations
    Clock=Clock+2
    render()
    assert(gun.activations == previous+1)
    releaseFire()
    unload()
end)
check("rapid trigger allows delayed ammo updates before applying backoff", function()
    local gun=manualWeapon()
    setInterval(20)
    holdFire()
    render()
    for _=1,12 do Clock=Clock+0.021; render() end
    assert(gun.activations == 13)
    Clock=Clock+0.3
    render()
    local attempts=gun.activations
    Clock=Clock+0.021
    render()
    assert(gun.activations == attempts and find("WeaponStatus").Text == "Waiting for shot confirmation")
    gun.Ammo.Value=5
    Clock=Clock+0.021
    render()
    assert(gun.activations == attempts+1)
    releaseFire()
    unload()
end)
check("a fresh trigger press starts a new repeat window without aiming", function()
    local gun=manualWeapon()
    setInterval(20)
    local view=environment.workspace.CurrentCamera.CFrame
    holdFire()
    render()
    releaseFire()
    Clock=Clock+0.001
    holdFire()
    render()
    assert(gun.activations == 2 and environment.workspace.CurrentCamera.CFrame == view)
    releaseFire()
    unload()
end)
check("Auto Kill recovers a blocked first shot by trying another nearby angle", function()
    setupWeapons()
    enableCombatMove()
    tool=makeTool()
    local raycast=environment.workspace.Raycast
    environment.workspace.Raycast=function(_, origin)
        local root=localPlayer.Character.HumanoidRootPart
        if origin == environment.workspace.CurrentCamera.CFrame.Position and math.abs(root.Position.Z-26)<0.001 then
            return { Instance={ IsDescendantOf=function() return false end } }
        end
    end
    render()
    Clock=Clock+0.051
    render()
    assert(tool.activations == 0 and environment.shared.DersHood.GetDiagnostics().RecoveringAim)
    Clock=Clock+0.251
    render()
    assert(localPlayer.Character.HumanoidRootPart.Position.X == 6)
    Clock=Clock+0.051
    render()
    assert(tool.activations == 1 and not environment.shared.DersHood.GetDiagnostics().RecoveringAim)
    environment.workspace.Raycast=raycast
    unload()
end)
check("unreachable firing angles stop after a bounded recovery cycle", function()
    setupWeapons()
    enableCombatMove()
    tool=makeTool()
    local raycast=environment.workspace.Raycast
    environment.workspace.Raycast=function(_, origin)
        if origin == environment.workspace.CurrentCamera.CFrame.Position then
            return { Instance={ IsDescendantOf=function() return false end } }
        end
    end
    render()
    Clock=Clock+0.051
    render()
    for _=1,8 do
        Clock=Clock+0.251
        render()
        Clock=Clock+0.051
        render()
    end
    Clock=Clock+0.251
    render()
    assert(tool.activations == 0 and find("AutoKillToggle").Text == "Auto Kill (test): OFF")
    assert(find("AutoKillStatus").Text == "No clear firing angle; stopped")
    assert(environment.shared.DersHood.GetDiagnostics().RecoveryAttempts == 8)
    environment.workspace.Raycast=raycast
    unload()
end)

local function finishTweens()
    for _, tween in ipairs(tweenService.created) do tween:Complete() end
end
local function childNamed(parent, name)
    for _, object in ipairs(Instances) do
        if object.Parent == parent and object.Name == name then return object end
    end
    error("Missing child " .. name)
end
check("entrance moves only the visual layer and preserves the saved drag position", function()
    tweenService.deferred = true
    fresh({ Version = 1, PanelPosition = { X = 80, Y = 90 } })
    local panel, visual = find("DersHoodControls"), find("PanelVisual")
    assert(panel.Visible and panel.Position.X.Offset == 80 and panel.Position.Y.Offset == 90)
    assert(visual.GroupTransparency == 1 and visual.Position.Y.Offset == 7)
    local entrance = tweenService.created[#tweenService.created]
    assert(entrance.info.Time == 0.300)
    finishTweens()
    assert(visual.GroupTransparency == 0 and visual.Position.Y.Offset == 0)
end)
check("hide persists immediately and rapid reopening cancels its stale completion", function()
    find("ToggleUI").Activated:Fire()
    local exit = tweenService.created[#tweenService.created]
    assert(exit.info.Time == 0.155)
    assert(saved().PanelVisible == false and find("DersHoodControls").Visible)
    find("ToggleUI").Activated:Fire()
    assert(exit.cancelled and saved().PanelVisible == true)
    exit.Completed:Fire("Completed")
    finishTweens()
    assert(find("DersHoodControls").Visible and find("PanelVisual").GroupTransparency == 0)
end)
check("completed exit hides the panel without changing its stored position", function()
    find("ToggleUI").Activated:Fire()
    finishTweens()
    assert(not find("DersHoodControls").Visible)
    assert(saved().PanelPosition.X == 80 and saved().PanelPosition.Y == 90)
    find("ToggleUI").Activated:Fire()
    finishTweens()
end)
check("leaving a hovered button cancels its pending highlight and restores its state", function()
    local button = find("AimlockToggle")
    button.MouseEnter:Fire()
    local hover = tweenService.created[#tweenService.created]
    button.MouseLeave:Fire()
    assert(hover.cancelled)
    finishTweens()
    assert(button.BackgroundColor3[1] == 20 and button.TextColor3[1] == 242)
    button.Activated:Fire()
    button.MouseEnter:Fire()
    button.MouseLeave:Fire()
    finishTweens()
    assert(button.BackgroundColor3[1] == 242 and button.TextColor3[1] == 11)
end)
check("press feedback releases on mouse up and window focus loss", function()
    local button = find("ShowNameToggle")
    local scale = childNamed(button, "PressScale")
    button.InputBegan:Fire(input("MouseButton1"))
    finishTweens()
    assert(scale.Scale == 0.975)
    button.InputEnded:Fire(input("MouseButton1"))
    finishTweens()
    assert(scale.Scale == 1)
    button.InputBegan:Fire(input("Touch"))
    finishTweens()
    inputService.WindowFocusReleased:Fire()
    finishTweens()
    assert(scale.Scale == 1)
end)
check("reduced motion settles an in-progress hide and removes press scaling", function()
    find("ToggleUI").Activated:Fire()
    local exit = tweenService.created[#tweenService.created]
    guiService.ReducedMotionEnabled = true
    guiService.MotionChanged:Fire()
    assert(exit.cancelled and not find("DersHoodControls").Visible)
    assert(find("PanelVisual").Position.Y.Offset == 0)
    local count = #tweenService.created
    find("ToggleUI").Activated:Fire()
    find("ShowNameToggle").InputBegan:Fire(input("MouseButton1"))
    assert(find("DersHoodControls").Visible and find("PanelVisual").GroupTransparency == 0)
    assert(childNamed(find("ShowNameToggle"), "PressScale").Scale == 1)
    assert(#tweenService.created == count)
    guiService.ReducedMotionEnabled = false
end)
check("unload cancels pending transitions and their completion listeners", function()
    find("ToggleUI").Activated:Fire()
    local exit = tweenService.created[#tweenService.created]
    unload()
    assert(exit.cancelled and environment.shared.DersHood == nil)
    for _, listener in ipairs(exit.Completed.listeners) do assert(not listener.Connected) end
    exit.Completed:Fire("Completed")
    tweenService.deferred = false
end)

check("combat movement retries after 100 ms and still confirms each landing", function()
    setupWeapons()
    enableCombatMove()
    tool=makeTool()
    render()
    Clock=Clock+0.051
    render()
    local position=localPlayer.Character.HumanoidRootPart.Position
    Clock=Clock+0.099
    render()
    assert(localPlayer.Character.HumanoidRootPart.Position == position)
    Clock=Clock+0.002
    render()
    assert((localPlayer.Character.HumanoidRootPart.Position-position).Magnitude > 2)
    local shots=tool.activations
    Clock=Clock+0.049
    render()
    assert(tool.activations == shots)
    Clock=Clock+0.002
    render()
    assert(tool.activations == shots+1)
    unload()
end)

local function partialCoverTarget(partName)
    setupWeapons()
    tool=makeTool()
    local target=remotePlayer.Character
    local torso={ Name=partName or "UpperTorso", Position=vector(0,1.5,20), Parent=target,
        IsA=function(_,kind) return kind == "BasePart" end }
    target[torso.Name]=torso
    local head=target.Head
    local flags={ HeadBlocked=true, BodyBlocked=false }
    local raycast=environment.workspace.Raycast
    environment.workspace.Raycast=function(_,origin,direction)
        local destination=origin+direction
        if ((destination-head.Position).Magnitude<0.001 and flags.HeadBlocked)
            or ((destination-torso.Position).Magnitude<0.001 and flags.BodyBlocked) then
            return { Instance={ IsDescendantOf=function() return false end } }
        end
    end
    return target,torso,flags,raycast
end
check("Auto Kill shoots an exposed torso when the head is blocked", function()
    local target,torso,_,raycast=partialCoverTarget()
    render()
    Clock=Clock+0.051
    render()
    assert(tool.activations == 1)
    assert(positionRemote.OnClientInvoke("MOUSEPOS") == torso.Position)
    assert(environment.shared.DersHood.GetDiagnostics().AimPart == "UpperTorso")
    environment.workspace.Raycast=raycast
    unload()
end)

check("body aim stays stable briefly before returning to a visible head", function()
    local _,torso,flags,raycast=partialCoverTarget()
    render()
    Clock=Clock+0.051
    render()
    flags.HeadBlocked=false
    Clock=Clock+0.051
    render()
    assert(environment.shared.DersHood.GetDiagnostics().AimPart == "UpperTorso")
    assert(positionRemote.OnClientInvoke("MOUSEPOS") == torso.Position)
    Clock=Clock+0.201
    render()
    assert(environment.shared.DersHood.GetDiagnostics().AimPart == "Head")
    environment.workspace.Raycast=raycast
    unload()
end)
check("a newly obstructed torso is abandoned immediately for a clear head", function()
    local target,_,flags,raycast=partialCoverTarget()
    render()
    Clock=Clock+0.051
    render()
    flags.HeadBlocked=false
    flags.BodyBlocked=true
    Clock=Clock+0.051
    render()
    assert(environment.shared.DersHood.GetDiagnostics().AimPart == "Head")
    assert(positionRemote.OnClientInvoke("MOUSEPOS") == target.Head.Position)
    environment.workspace.Raycast=raycast
    unload()
end)
check("R6 torso fallback works without R15 parts", function()
    local _,torso,_,raycast=partialCoverTarget("Torso")
    render()
    Clock=Clock+0.051
    render()
    assert(tool.activations == 1 and positionRemote.OnClientInvoke("MOUSEPOS") == torso.Position)
    assert(environment.shared.DersHood.GetDiagnostics().AimPart == "Torso")
    environment.workspace.Raycast=raycast
    unload()
end)
check("temporarily missing head does not prevent a clear torso shot", function()
    local target,torso,_,raycast=partialCoverTarget()
    target.Head.Parent=nil
    target.Head=nil
    render()
    Clock=Clock+0.051
    render()
    assert(tool.activations == 1 and positionRemote.OnClientInvoke("MOUSEPOS") == torso.Position)
    environment.workspace.Raycast=raycast
    unload()
end)
check("fully obstructed target parts prevent firing", function()
    local _,_,flags,raycast=partialCoverTarget()
    flags.BodyBlocked=true
    render()
    Clock=Clock+0.051
    render()
    assert(tool.activations == 0 and find("AutoKillStatus").Text == "Shot blocked by geometry")
    environment.workspace.Raycast=raycast
    unload()
end)
check("destroyed torso references do not survive into weapon aiming", function()
    local target,torso,flags,raycast=partialCoverTarget()
    render()
    Clock=Clock+0.051
    render()
    torso.Parent=nil
    target.UpperTorso=nil
    flags.HeadBlocked=false
    Clock=Clock+0.051
    render()
    assert(positionRemote.OnClientInvoke("MOUSEPOS") == target.Head.Position)
    assert(environment.shared.DersHood.GetDiagnostics().AimPart == "Head")
    environment.workspace.Raycast=raycast
    unload()
end)
check("target health observations record decreases without claiming attribution", function()
    setupWeapons()
    tool=makeTool()
    render()
    remotePlayer.Character.Humanoid.Health=80
    Clock=Clock+0.051
    render()
    local snapshot=environment.shared.DersHood.GetDiagnostics()
    assert(snapshot.ObservedTargetHealth == 80 and snapshot.ObservedHealthLoss == 20)
    remotePlayer.Character.Humanoid.Health=95
    render()
    remotePlayer.Character.Humanoid.Health=70
    render()
    remotePlayer.Character.BodyEffects=effects({ ["K.O"]=true })
    render()
    snapshot=environment.shared.DersHood.GetDiagnostics()
    assert(snapshot.ObservedHealthLoss == 45 and snapshot.ObservedTargetDowned)
    assert(find("AutoKillToggle").Text == "Auto Kill (test): OFF")
    unload()
end)
check("ammo observations separate consumption from refills and weapon switches", function()
    setupWeapons()
    tool=makeTool()
    render()
    tool.Ammo.Value=5
    Clock=Clock+0.051
    render()
    assert(environment.shared.DersHood.GetDiagnostics().ObservedAmmoConsumed == 1)
    tool.Ammo.Value=6
    render()
    tool.Ammo.Value=3
    render()
    assert(environment.shared.DersHood.GetDiagnostics().ObservedAmmoConsumed == 4)
    tool=makeTool()
    render()
    assert(environment.shared.DersHood.GetDiagnostics().ObservedAmmoConsumed == 4)
    unload()
end)

check("1000 flight speed loads, moves, clamps, and persists across runs", function()
    localPlayer.Character=character(20)
    fresh({ Version=1, Settings={ FlySpeed=1000 } })
    assert(find("FlySpeedInput").Text == "1000")
    find("FlyToggle").Activated:Fire()
    inputService.keys.W=true
    physics()
    assert(math.abs(find("DersHoodFlyVelocity").VectorVelocity.Magnitude-1000) < 0.0001)
    find("FlyFaster").Activated:Fire()
    pressKey("PageUp")
    assert(find("FlySpeedInput").Text == "1000" and saved().Settings.FlySpeed == 1000)
    find("FlySpeedInput").Text="1000.1"
    find("FlySpeedInput").FocusLost:Fire()
    assert(find("FlySpeedInput").Text == "1000")
    inputService.keys={}
    unload()
    run()
    assert(find("FlySpeedInput").Text == "1000" and find("FlyToggle").Text == "Fly (F): OFF")
    unload()
end)

local function benchmarkESP(executorName)
    environment.identifyexecutor = function() return executorName end
    localPlayer.Character=character(20)
    remotePlayer.Character=character(20)
    fresh()
    local avatars={ remotePlayer.Character }
    local added={}
    for index=1,19 do
        local player={ Name="Perf"..index, Character=character(20) }
        table.insert(added,player)
        table.insert(avatars,player.Character)
        players.PlayerAdded:Fire(player)
    end
    local childReads,projections=0,0
    local bones={ "UpperTorso","LowerTorso","LeftUpperArm","LeftLowerArm","LeftHand",
        "RightUpperArm","RightLowerArm","RightHand","LeftUpperLeg","LeftLowerLeg","LeftFoot",
        "RightUpperLeg","RightLowerLeg","RightFoot" }
    for _,model in ipairs(avatars) do
        local parts={ model.Head, model.HumanoidRootPart }
        for index,name in ipairs(bones) do
            table.insert(parts,{ Name=name, Parent=model, Position=vector(0,index%4,20),
                CFrame=frame(0,index%4,20), Size=vector(2,2,1), IsA=function(_,kind) return kind=="BasePart" end })
        end
        model.GetChildren=function() childReads=childReads+1; return parts end
        model.benchmarkParts=parts
    end
    local cam=environment.workspace.CurrentCamera
    local project=cam.WorldToViewportPoint
    cam.WorldToViewportPoint=function(self,point) projections=projections+1; return project(self,point) end
    local function frames(count,moving)
        for _=1,count do
            if moving then
                for _,model in ipairs(avatars) do
                    for _,part in ipairs(model.benchmarkParts) do
                        part.Position=part.Position+vector(1,0,0)
                        part.CFrame=frame(part.Position)
                    end
                end
            end
            Clock=Clock+1/60
            runService.Heartbeat:Fire(1/60)
        end
    end
    frames(15,false)
    local writes0,reads0,proj0=DrawingWriteCount,childReads,projections
    frames(60,false)
    local stationary={writes=DrawingWriteCount-writes0,bounds=childReads-reads0,projections=projections-proj0}
    writes0,reads0,proj0=DrawingWriteCount,childReads,projections
    frames(60,true)
    local moving={writes=DrawingWriteCount-writes0,bounds=childReads-reads0,projections=projections-proj0}
    print(string.format("ESP_BENCH %s stationary writes=%d scans=%d projections=%d; moving writes=%d scans=%d projections=%d",
        executorName,stationary.writes,stationary.bounds,stationary.projections,moving.writes,moving.bounds,moving.projections))
    cam.WorldToViewportPoint=project
    for _,player in ipairs(added) do players.PlayerRemoving:Fire(player) end
    unload()
    environment.identifyexecutor = nil
    assert(stationary.writes == 0)
    assert(moving.writes <= 44400)
    assert(stationary.projections == 12000 and moving.projections == 12000, "full-rate ESP preserved")
    local scans = executorName == "Xeno" and 0 or 1200
    assert(stationary.bounds == scans and moving.bounds == scans)
end
check("normal ESP preserves full-rate geometry with fewer native writes", function()
    benchmarkESP("NormalTest")
end)
check("XENO ESP caches membership while preserving full-rate geometry", function()
    benchmarkESP("Xeno")
end)

check("executor profiles detect XENO without leaking saved mode to other executors", function()
    for _,name in ipairs({ "Xeno", "XENO v1.2", "xeno", "NormalTest", "Xenon" }) do
        environment.identifyexecutor = function() return name end
        fresh({Version=1,Settings={PerformanceMode=true}})
        local snapshot=environment.shared.DersHood.GetDiagnostics()
        assert(snapshot.Executor == name)
        assert(snapshot.PerformanceMode == (name ~= "NormalTest" and name ~= "Xenon"))
        unload()
    end
    environment.identifyexecutor=nil
end)
check("missing and failing executor identity APIs retain working defaults", function()
    environment.identifyexecutor=function() error("unavailable") end
    environment.getexecutorname=function() return "Xeno" end
    fresh()
    assert(environment.shared.DersHood.GetDiagnostics().PerformanceMode)
    environment.getexecutorname=function() return {} end
    fresh()
    assert(environment.shared.DersHood.GetDiagnostics().Executor == "Unknown")
    assert(not environment.shared.DersHood.GetDiagnostics().PerformanceMode)
    environment.identifyexecutor,environment.getexecutorname=nil,nil
    fresh()
    assert(environment.shared.DersHood.GetDiagnostics().Executor == "Unknown")
    unload()
end)
check("performance binding overrides this run and autodetection resets it next run", function()
    environment.identifyexecutor=function() return "Xeno" end
    fresh()
    assert(find("PerformanceModeKeybind").Text == "F10")
    pressKey("F10")
    assert(not environment.shared.DersHood.GetDiagnostics().PerformanceMode)
    local payload=saved()
    fresh(payload)
    assert(environment.shared.DersHood.GetDiagnostics().PerformanceMode)
    environment.identifyexecutor=nil
    unload()
end)
check("XENO membership invalidates on added removed and renamed body parts", function()
    environment.identifyexecutor=function() return "Xeno" end
    remotePlayer.Character=character(20)
    fresh()
    local model=remotePlayer.Character
    local parts={model.Head,model.HumanoidRootPart}
    model.GetChildren=function() return parts end
    tick()
    local before=environment.shared.DersHood.GetDiagnostics().Performance.BodyScans
    local limb={Name="Effect",Parent=model,CFrame=frame(8,0,20),Position=vector(8,0,20),Size=vector(2,2,1),
        IsA=function(_,kind) return kind=="BasePart" end}
    parts[#parts+1]=limb
    model.ChildAdded:Fire(limb)
    tick()
    local x=Drawings[#Drawings-12].To.X
    limb.Name="RightHand"
    tick()
    assert(Drawings[#Drawings-12].To.X > x)
    local wide=Drawings[#Drawings-12].To.X
    limb.Size=vector(4,2,1)
    tick()
    assert(Drawings[#Drawings-12].To.X > wide, "size changes apply immediately")
    limb.Parent=nil
    table.remove(parts)
    model.ChildRemoved:Fire(limb)
    tick()
    assert(Drawings[#Drawings-12].To.X == x)
    assert(environment.shared.DersHood.GetDiagnostics().Performance.BodyScans == before+2)
    environment.identifyexecutor=nil
    unload()
end)
check("XENO character listeners disconnect on respawn profile change departure and unload", function()
    environment.identifyexecutor=function() return "Xeno" end
    remotePlayer.Character=character(20)
    fresh()
    tick()
    local old=remotePlayer.Character
    local function disconnected(model)
        for _,event in ipairs({model.ChildAdded,model.ChildRemoved}) do
            for _,connection in ipairs(event.listeners) do assert(not connection.Connected) end
        end
    end
    remotePlayer.Character=character(30)
    tick()
    disconnected(old)
    pressKey("F10"); tick()
    disconnected(remotePlayer.Character)
    pressKey("F10"); tick()
    players.PlayerRemoving:Fire(remotePlayer)
    disconnected(remotePlayer.Character)
    players.PlayerAdded:Fire(remotePlayer); tick()
    unload()
    disconnected(remotePlayer.Character)
    environment.identifyexecutor=nil
end)
check("analytical bounds match corner geometry for rotated root and limbs in both profiles", function()
    for _,name in ipairs({"NormalTest","Xeno"}) do
        environment.identifyexecutor=function() return name end
        remotePlayer.Character=character(20)
        fresh()
        local model=remotePlayer.Character
        local function yaw(position,angle)
            local result=frame(position)
            local c,s=math.cos(angle),math.sin(angle)
            result.RightVector,result.UpVector,result.BackVector=vector(c,0,-s),vector(0,1,0),vector(s,0,c)
            result.LookVector=result.BackVector*-1
            return result
        end
        model.HumanoidRootPart.CFrame=yaw(vector(0,0,20),0.4)
        model.Head.CFrame=yaw(vector(1.25,3,20),1.1)
        model.Head.Position=model.Head.CFrame.Position
        local low,high=vector(math.huge,math.huge,math.huge),vector(-math.huge,-math.huge,-math.huge)
        for _,part in ipairs({model.Head}) do
            for _,x in ipairs({-1,1}) do for _,y in ipairs({-1,1}) do for _,z in ipairs({-1,1}) do
                local half=part.Size/2
                local point=model.HumanoidRootPart.CFrame:PointToObjectSpace((part.CFrame*frame(x*half.X,y*half.Y,z*half.Z)).Position)
                low=vector(math.min(low.X,point.X),math.min(low.Y,point.Y),math.min(low.Z,point.Z))
                high=vector(math.max(high.X,point.X),math.max(high.Y,point.Y),math.max(high.Z,point.Z))
            end end end
        end
        tick()
        local expected=model.HumanoidRootPart.CFrame*frame(low)
        local projected=environment.workspace.CurrentCamera:WorldToViewportPoint(expected.Position)
        assert(math.abs(Drawings[#Drawings-12].From.X-projected.X)<0.000001)
        assert(math.abs(Drawings[#Drawings-12].From.Y-projected.Y)<0.000001)
        local counts=environment.shared.DersHood.GetDiagnostics().Performance
        assert(counts.BoundsBuilds==1 and counts.GeometryTransforms==1)
        unload()
    end
    environment.identifyexecutor=nil
end)
check("XENO callback polling skips idle rereads and rebinds before a due shot", function()
    environment.identifyexecutor=function() return "Xeno" end
    setupWeapons()
    tool=makeTool()
    render()
    Clock=Clock+0.2
    render(); render()
    assert(tool.activations==1)
    local before=environment.shared.DersHood.GetDiagnostics().Performance
    for _=1,5 do Clock=Clock+0.001; render() end
    local idle=environment.shared.DersHood.GetDiagnostics().Performance
    assert(idle.AimBindingReads==before.AimBindingReads)
    local replacement=function() return "new handler" end
    aimRemote.OnClientInvoke=replacement
    Clock=Clock+0.051
    render()
    local after=environment.shared.DersHood.GetDiagnostics().Performance
    assert(after.AimBindingReads==idle.AimBindingReads+2)
    assert(tool.activations==2 and aimRemote.OnClientInvoke~=replacement)
    assert(after.CameraSolves-idle.CameraSolves==1, "duplicate camera solves are skipped within the frame")
    assert(aimRemote.OnClientInvoke("Other")=="new handler")
    unload()
    aimRemote.OnClientInvoke=originalAim
    environment.identifyexecutor=nil
end)
check("normal auto reload and native reload never start automatic void", function()
    local gun=manualWeapon()
    enableReloadRetreat()
    local model=localPlayer.Character
    local start=model.HumanoidRootPart.Position
    local view=environment.workspace.CurrentCamera.CameraSubject
    gun.Ammo.Value=0
    render()
    assert(#reloadRemote.requests==1 and model.lastClone==nil)
    assert(model.HumanoidRootPart.Position==start and environment.workspace.CurrentCamera.CameraSubject==view)
    assert(not environment.shared.DersHood.GetDiagnostics().ReloadRetreatActive)
    model.BodyEffects=effects({Reload=true})
    render()
    assert(model.lastClone==nil and find("VoidToggle").Text=="Void (T): OFF")
    unload()
end)
check("disabling Auto Kill ends its reload retreat without waiting for ammo", function()
    local gun=autoKillReloadWeapon()
    enableReloadRetreat()
    gun.Ammo.Value=0
    render()
    local proxy=localPlayer.Character.lastClone
    assert(environment.shared.DersHood.GetDiagnostics().ReloadRetreatActive)
    find("AutoKillToggle").Activated:Fire()
    render()
    assert(proxy.destroyed and not environment.shared.DersHood.GetDiagnostics().ReloadRetreatActive)
    assert(find("VoidToggle").Text=="Void (T): OFF")
    unload()
end)

check("flight can start inside void without returning the real character", function()
    localPlayer.Character = character(20)
    fresh()
    pressT()
    local model = localPlayer.Character
    local proxy = model.lastClone
    local parked = model.HumanoidRootPart.Position
    pressKey("F")
    assert(find("VoidToggle").Text == "Void (T): ON", "Flight switched void off")
    assert(find("FlyToggle").Text == "Fly (F): ON")
    assert(find("DersHoodFlyVelocity").Parent == proxy.HumanoidRootPart)
    assert(model.HumanoidRootPart.Position == parked and not proxy.destroyed)
    assert(environment.workspace.CurrentCamera.CameraSubject == proxy.Humanoid)
    inputService.keys = { W = true, D = true, Space = true }
    physics()
    local velocity = find("DersHoodFlyVelocity")
    assert(math.abs(velocity.VectorVelocity.Magnitude - 50) < 0.0001)
    assert(velocity.VectorVelocity.Y > 0 and velocity.VectorVelocity.Z < 0)
    inputService.keys = { LeftControl = true }
    physics()
    assert(velocity.VectorVelocity.Y == -50)
    pressKey("F")
    assert(velocity.destroyed and find("VoidToggle").Text == "Void (T): ON")
    assert(not proxy.Humanoid.PlatformStand and proxy.Humanoid.AutoRotate)
    inputService.keys = { W = true }
    render()
    assert(proxy.Humanoid.MoveDirection.Z < 0 and model.HumanoidRootPart.Position == parked)
    inputService.keys = {}
    unload()
end)

check("entering and leaving void transfers active flight to the current avatar", function()
    localPlayer.Character = character(20)
    fresh()
    pressKey("F")
    local oldVelocity = find("DersHoodFlyVelocity")
    pressT()
    local model = localPlayer.Character
    local proxy = model.lastClone
    assert(oldVelocity.destroyed and find("FlyToggle").Text == "Fly (F): ON")
    assert(find("DersHoodFlyVelocity").Parent == proxy.HumanoidRootPart)
    assert(not model.Humanoid.PlatformStand and not proxy.HumanoidRootPart.Anchored)
    proxy:PivotTo(frame(4, 12, 30))
    pressT()
    assert(proxy.destroyed and find("FlyToggle").Text == "Fly (F): ON")
    assert(find("DersHoodFlyVelocity").Parent == model.HumanoidRootPart)
    assert(model.HumanoidRootPart.Position.Y == 12)
    assert(environment.workspace.CurrentCamera.CameraSubject == model.Humanoid)
    unload()
    assert(not model.Humanoid.PlatformStand and model.Humanoid.AutoRotate)
end)

check("void walking follows native speed and jump settings without a fixed floor", function()
    localPlayer.Character = character(20)
    fresh()
    pressT()
    local model = localPlayer.Character
    local humanoid = model.Humanoid
    local proxy = model.lastClone
    humanoid.WalkSpeed, humanoid.UseJumpPower = 24, false
    humanoid.JumpHeight, humanoid.JumpPower, humanoid.MaxSlopeAngle = 9, 60, 45
    humanoid.MoveDirection, humanoid.Jump = vector(0.25, 0, 0), true
    proxy:PivotTo(frame(0, -12, 20))
    render()
    assert(proxy.Humanoid.WalkSpeed == 24 and proxy.Humanoid.UseJumpPower == false)
    assert(proxy.Humanoid.JumpHeight == 9 and proxy.Humanoid.JumpPower == 60)
    assert(proxy.Humanoid.MaxSlopeAngle == 45 and proxy.Humanoid.Jump)
    assert(proxy.Humanoid.MoveDirection.X == 0.25 and not proxy.Humanoid.relativeToCamera)
    assert(proxy:GetPivot().Position.Y == -12, "Movement clamped to the old artificial floor")
    inputService.focusedTextBox = {}
    render()
    assert(proxy.Humanoid.MoveDirection.Magnitude == 0 and not proxy.Humanoid.Jump)
    inputService.focusedTextBox = nil
    unload()
end)

check("void shift lock faces the camera and ordinary walking restores auto rotation", function()
    localPlayer.Character = character(20)
    fresh()
    pressT()
    local proxy = localPlayer.Character.lastClone
    inputService.MouseBehavior = "LockCenter"
    local view = environment.workspace.CurrentCamera.CFrame
    render()
    assert(not proxy.Humanoid.AutoRotate)
    assert(proxy.HumanoidRootPart.CFrame.AimedAt ~= nil)
    assert(environment.workspace.CurrentCamera.CFrame == view)
    inputService.MouseBehavior = "Default"
    render()
    assert(proxy.Humanoid.AutoRotate)
    unload()
end)

check("void flight pauses for menus and binding capture and stops on focus loss", function()
    localPlayer.Character = character(20)
    fresh()
    pressT()
    pressKey("F")
    local proxy = localPlayer.Character.lastClone
    inputService.keys = { W = true }
    guiService.MenuIsOpen = true
    physics()
    assert(find("DersHoodFlyVelocity").VectorVelocity.Magnitude == 0)
    guiService.MenuIsOpen = false
    find("VoidKeybind").Activated:Fire()
    physics()
    assert(find("DersHoodFlyVelocity").VectorVelocity.Magnitude == 0)
    pressKey("Escape")
    physics()
    assert(find("DersHoodFlyVelocity").VectorVelocity.Magnitude == 50)
    inputService.WindowFocusReleased:Fire()
    assert(find("FlyToggle").Text == "Fly (F): OFF" and not proxy.destroyed)
    inputService.keys = {}
    inputService.WindowFocused:Fire()
    unload()
end)

check("a void position correction stops proxy flight without moving the real character", function()
    localPlayer.Character = character(20)
    fresh()
    pressT()
    pressKey("F")
    local model = localPlayer.Character
    local velocity = find("DersHoodFlyVelocity")
    model:PivotTo(frame(3, 0, 20))
    render()
    assert(velocity.destroyed and model.lastClone.destroyed)
    assert(find("FlyToggle").Text == "Fly (F): OFF")
    assert(find("VoidToggle").Text == "Void (T): OFF")
    assert(model.HumanoidRootPart.Position.X == 3 and not model.Humanoid.PlatformStand)
    unload()
end)

check("void ends cleanly when the proxy root disappears or its Humanoid dies", function()
    for _, failure in ipairs({ "root", "health" }) do
        localPlayer.Character = character(20)
        fresh()
        pressT()
        pressKey("F")
        local proxy = localPlayer.Character.lastClone
        if failure == "root" then proxy.HumanoidRootPart.Parent = nil else proxy.Humanoid.Health = 0 end
        render()
        assert(proxy.destroyed and find("VoidToggle").Text == "Void (T): OFF")
        assert(find("DersHoodFlyVelocity").Parent == localPlayer.Character.HumanoidRootPart)
        unload()
    end
end)

check("void proxy flight survives real-character combat approaches", function()
    setupWeapons()
    tool = makeTool()
    pressT()
    pressKey("F")
    local proxy = localPlayer.Character.lastClone
    render()
    assert(find("VoidToggle").Text == "Void (T): COMBAT")
    assert(find("FlyToggle").Text == "Fly (F): ON")
    assert(find("DersHoodFlyVelocity").Parent == proxy.HumanoidRootPart)
    physics()
    unload()
end)

local function animatedVoidCharacter()
    manualWeapon()
    local model = localPlayer.Character
    local configuration = {}
    for _, name in ipairs({ "idle", "walk", "run", "jump", "fall", "climb", "swim", "swimidle", "sit" }) do
        local animation = { AnimationId = "fixture:" .. name, IsA = function(_, kind) return kind == "Animation" end }
        local candidates = { animation }
        if name == "idle" then table.insert(candidates, {
            AnimationId = "https://www.roblox.com/asset/?id=24680", IsA = animation.IsA }) end
        configuration[name] = { GetDescendants = function() return candidates end,
            IsA = function() return false end }
    end
    model.Animate = { FindFirstChild = function(_, name) return configuration[name] end }
    local sourceAnimator = { AnimationPlayed = signal(), playing = {} }
    function sourceAnimator:GetPlayingAnimationTracks() return self.playing end
    function model.Humanoid:FindFirstChildOfClass(name) return self[name] end
    model.Humanoid.Animator = sourceAnimator
    local animator = { Parent = true, tracks = {}, loads = 0 }
    function animator:GetPlayingAnimationTracks() return {} end
    function animator:LoadAnimation(animation)
        self.loads = self.loads + 1
        if self.reject == animation.AnimationId then error("Animation load rejected") end
        local track = { Animation = animation, IsPlaying = false, plays = 0, stops = 0,
            Length = self.length or 10, TimePosition = 0 }
        function track:Play(_, weight, speed)
            self.IsPlaying = true; self.Speed = speed; self.WeightTarget = weight; self.plays = self.plays + 1
        end
        function track:Stop() self.IsPlaying = false; self.stops = self.stops + 1 end
        function track:AdjustSpeed(speed) self.Speed = speed end
        function track:AdjustWeight(weight) self.WeightTarget = weight end
        function track:Destroy() self.destroyed = true end
        self.tracks[animation.AnimationId] = track
        return track
    end
    local clone = model.Clone
    model.Clone = function(self)
        local proxy = clone(self)
        proxy.Humanoid.Animator = animator
        function proxy.Humanoid:FindFirstChildOfClass(name) return self[name] end
        function proxy.Humanoid:GetState() return self.state end
        return proxy
    end
    pressT()
    return model, model.lastClone, animator
end

check("void plays configured idle walking and running animations without restarting each frame", function()
    local model, proxy, animator = animatedVoidCharacter()
    render()
    local idle = animator.tracks["fixture:idle"]
    assert(idle and idle.IsPlaying and idle.Looped and idle.Priority == "Idle", "Void has no idle animation controller")
    render(); render()
    assert(idle.plays == 1 and animator.loads == 1)
    model.Humanoid.MoveDirection = vector(1, 0, 0)
    render()
    local walk = animator.tracks["fixture:walk"]
    assert(walk and walk.IsPlaying and not idle.IsPlaying and walk.Priority == "Movement")
    model.Humanoid.WalkSpeed = 32
    render()
    local run = animator.tracks["fixture:run"]
    assert(run and run.IsPlaying and run.Speed == 2 and not walk.IsPlaying)
    model.Humanoid.MoveDirection = vector(0, 0, 0)
    render()
    assert(idle.IsPlaying and not run.IsPlaying and not proxy.destroyed)
    unload()
    for _, track in pairs(animator.tracks) do
        assert(track.destroyed and not track.IsPlaying and track.Animation.destroyed)
    end
end)

check("void animations follow proxy jump fall climb swim and seated states", function()
    local model, proxy, animator = animatedVoidCharacter()
    render()
    proxy.Humanoid.state = "Jumping"
    render()
    local jump = animator.tracks["fixture:jump"]
    assert(jump and jump.IsPlaying and not jump.Looped)
    jump.IsPlaying = false
    render(); render()
    assert(jump.plays == 1, "A completed jump animation restarted in the same state")
    proxy.Humanoid.state = "Freefall"
    render()
    assert(animator.tracks["fixture:fall"].IsPlaying)
    proxy.Humanoid.state = "Climbing"
    proxy.HumanoidRootPart.AssemblyLinearVelocity = vector(0, 6, 0)
    render()
    assert(animator.tracks["fixture:climb"].IsPlaying and animator.tracks["fixture:climb"].Speed == 0.5)
    proxy.Humanoid.state = "Swimming"
    render()
    assert(animator.tracks["fixture:swimidle"].IsPlaying)
    model.Humanoid.MoveDirection = vector(1, 0, 0)
    render()
    assert(animator.tracks["fixture:swim"].IsPlaying)
    proxy.Humanoid.state = "Seated"
    render()
    assert(animator.tracks["fixture:sit"].IsPlaying)
    proxy.Humanoid.state = "Jumping"
    render()
    assert(jump.IsPlaying and jump.plays == 2)
    unload()
end)

check("void flight and moving parking retain the proxy animation controller", function()
    local model, proxy, animator = animatedVoidCharacter()
    model.Humanoid.MoveDirection = vector(1, 0, 0)
    render()
    assert(animator.tracks["fixture:walk"].IsPlaying)
    pressKey("F")
    render()
    assert(animator.tracks["fixture:idle"].IsPlaying and not animator.tracks["fixture:walk"].IsPlaying)
    Clock = Clock + 1.001
    render()
    assert(environment.shared.DersHood.GetDiagnostics().VoidParkStep == 1)
    assert(animator.tracks["fixture:idle"].IsPlaying and not proxy.destroyed)
    pressKey("F")
    render()
    assert(animator.tracks["fixture:walk"].IsPlaying)
    unload()
end)

check("failed void animation loads report once and preserve movement and idle", function()
    local model, proxy, animator = animatedVoidCharacter()
    render()
    animator.reject = "fixture:walk"
    model.Humanoid.MoveDirection = vector(1, 0, 0)
    local position = proxy.HumanoidRootPart.Position
    render(); render()
    assert(animator.loads == 2 and animator.tracks["fixture:idle"].IsPlaying)
    assert((proxy.HumanoidRootPart.Position - position).Magnitude > 0)
    local diagnostics = environment.shared.DersHood.GetDiagnostics()
    assert(diagnostics.Void and diagnostics.VoidAnimationIssue:find("Animation load rejected", 1, true))
    unload()
end)

check("void animation update errors clean up tracks without breaking the render loop", function()
    local _, proxy, animator = animatedVoidCharacter()
    render()
    local idle = animator.tracks["fixture:idle"]
    idle.IsPlaying = false
    idle.Play = function() error("Animation playback rejected") end
    assert(pcall(render))
    local diagnostics = environment.shared.DersHood.GetDiagnostics()
    assert(diagnostics.Void and diagnostics.VoidAnimationIssue:find("Animation playback rejected", 1, true))
    assert(idle.destroyed and idle.Animation.destroyed and not proxy.destroyed)
    assert(pcall(render))
    unload()
end)

check("leaving void and respawning destroy proxy tracks without touching the real character", function()
    for _, mode in ipairs({ "toggle", "respawn" }) do
        local model, proxy, animator = animatedVoidCharacter()
        render()
        local parked = model.HumanoidRootPart.Position
        if mode == "toggle" then pressT() else localPlayer.CharacterRemoving:Fire(model) end
        assert(proxy.destroyed and not environment.shared.DersHood.GetDiagnostics().Void)
        for _, track in pairs(animator.tracks) do
            assert(track.destroyed and not track.IsPlaying and track.Animation.destroyed)
        end
        if mode == "respawn" then assert(model.HumanoidRootPart.Position == parked) end
        assert(model.Animate and not model.Animate.destroyed)
        unload()
    end
end)

local function playVoidEmote(model, id, looped)
    local source = { Animation = { AnimationId = id }, IsPlaying = true,
        Looped = looped == true, Speed = 1.25, TimePosition = 2, WeightTarget = 0.8 }
    function source:Stop() self.IsPlaying = false end
    function source:Destroy() self.destroyed = true end
    local animator = model.Humanoid.Animator
    animator.playing = { source }
    animator.AnimationPlayed:Fire(source)
    return source
end

check("void mirrors emotes with their speed loop weight and playback position", function()
    local model, _, animator = animatedVoidCharacter()
    render()
    local source = playVoidEmote(model, "fixture:emote", true)
    render()
    local mirror = animator.tracks["fixture:emote"]
    assert(mirror and mirror.IsPlaying, "Void did not mirror the emote")
    assert(mirror.Looped and mirror.Speed == 1.25 and mirror.TimePosition == 2)
    assert(mirror.Priority == "Action" and mirror.WeightTarget == 0.8)
    assert(not animator.tracks["fixture:idle"].IsPlaying)
    render(); render()
    assert(mirror.plays == 1)
    source.Speed, source.TimePosition, source.WeightTarget = 0.5, 4, 0.6
    render()
    assert(mirror.Speed == 0.5 and mirror.TimePosition == 4 and mirror.WeightTarget == 0.6)
    Clock = Clock + 1.001
    render()
    assert(mirror.IsPlaying and mirror.plays == 1)
    local diagnostics = environment.shared.DersHood.GetDiagnostics()
    assert(diagnostics.VoidParkStep == 1 and diagnostics.VoidEmote == "fixture:emote")
    pressKey("F"); render()
    assert(mirror.IsPlaying and mirror.plays == 1)
    pressKey("F"); render()
    assert(mirror.IsPlaying and mirror.plays == 1)
    source.IsPlaying = false
    render()
    assert(not mirror.IsPlaying and animator.tracks["fixture:idle"].IsPlaying)
    unload()
    assert(mirror.destroyed and mirror.Animation.destroyed)
    assert(not model.Humanoid.Animator.AnimationPlayed.listeners[1].Connected)
end)

check("Auto Kill preserves a void emote through firing source cancellation and repeated retreats", function()
    local model, proxy, animator = animatedVoidCharacter()
    enableCombatMove()
    render()
    local source = playVoidEmote(model, "fixture:combat-dance", true)
    render()
    local mirror = animator.tracks["fixture:combat-dance"]
    local gun = model.Gun
    local activate = gun.Activate
    gun.Activate = function(self)
        activate(self)
        source:Stop()
        source.WeightTarget, source.TimePosition = 0, 0
        playVoidEmote(model, "fixture:weapon-fire", false)
    end
    find("AutoKillToggle").Activated:Fire()
    render()
    Clock = Clock + 0.051
    render()
    assert(gun.activations == 1)
    for shot = 1, 3 do
        mirror.TimePosition = 2 + shot * 0.25
        Clock = Clock + 0.04
        render()
        assert(mirror.IsPlaying and mirror.plays == 1, "Combat interrupted the emote")
        assert(not animator.tracks["fixture:weapon-fire"], "A weapon track replaced the emote")
        assert(mirror.TimePosition == 2 + shot * 0.25 and mirror.WeightTarget == 0.8)
        gun.Ammo.Value = 6 - shot
        Clock = Clock + 0.061
        render()
        assert(model.HumanoidRootPart.Position.X == 10000 and gun.activations == shot)
        local diagnostics = environment.shared.DersHood.GetDiagnostics()
        assert(diagnostics.VoidParkStep == shot and diagnostics.VoidEmote == "fixture:combat-dance")
        assert(diagnostics.VoidEmoteHeld)
        assert(mirror.IsPlaying and mirror.plays == 1 and not proxy.destroyed)
        if shot < 3 then
            Clock = Clock + 0.051
            render()
            Clock = Clock + 0.051
            render()
            assert(gun.activations == shot + 1)
        end
    end
    enableReloadRetreat()
    gun.Ammo.Value = 0
    render()
    playVoidEmote(model, "fixture:weapon-reload", false)
    model.BodyEffects = effects({ Reload = true })
    Clock = Clock + 1.001
    render()
    assert(environment.shared.DersHood.GetDiagnostics().ReloadRetreatActive)
    assert(mirror.IsPlaying and mirror.plays == 1 and gun.activations == 3)
    assert(not animator.tracks["fixture:weapon-reload"])
    unload()
end)

check("manual movement still cancels an emote held during Auto Kill", function()
    for _, mode in ipairs({ "walk", "jump" }) do
        local model, proxy, animator = animatedVoidCharacter()
        render()
        local source = playVoidEmote(model, "fixture:held-emote", true)
        render()
        find("AutoKillToggle").Activated:Fire()
        source:Stop()
        render()
        local mirror = animator.tracks["fixture:held-emote"]
        assert(mirror.IsPlaying and environment.shared.DersHood.GetDiagnostics().VoidEmoteHeld)
        if mode == "walk" then model.Humanoid.MoveDirection = vector(1, 0, 0)
        else proxy.Humanoid.state = "Jumping" end
        render()
        assert(not mirror.IsPlaying and not environment.shared.DersHood.GetDiagnostics().VoidEmoteHeld)
        assert(animator.tracks[mode == "walk" and "fixture:walk" or "fixture:jump"].IsPlaying)
        unload()
    end
end)

check("held emotes finish naturally and release when Auto Kill stops", function()
    for _, mode in ipairs({ "finish", "disable" }) do
        local model, _, animator = animatedVoidCharacter()
        render()
        local source = playVoidEmote(model, "fixture:one-shot", false)
        render()
        find("AutoKillToggle").Activated:Fire()
        source:Stop()
        render()
        local mirror = animator.tracks["fixture:one-shot"]
        assert(mirror.IsPlaying and not mirror.Looped)
        if mode == "finish" then mirror.IsPlaying = false
        else find("AutoKillToggle").Activated:Fire() end
        render(); render()
        local diagnostics = environment.shared.DersHood.GetDiagnostics()
        assert(not mirror.IsPlaying and mirror.plays == 1 and diagnostics.VoidEmote == "")
        assert(not diagnostics.VoidEmoteHeld)
        unload()
    end
end)

check("walking cancels a void emote until it is explicitly replayed", function()
    local model, _, animator = animatedVoidCharacter()
    render()
    local source = playVoidEmote(model, "fixture:dance", true)
    render()
    local mirror = animator.tracks["fixture:dance"]
    model.Humanoid.MoveDirection = vector(1, 0, 0)
    render()
    assert(not mirror.IsPlaying and animator.tracks["fixture:walk"].IsPlaying)
    assert(source.IsPlaying, "Cancelling the copy altered the original track")
    model.Humanoid.MoveDirection = vector(0, 0, 0)
    render()
    assert(not mirror.IsPlaying and animator.tracks["fixture:idle"].IsPlaying)
    source.TimePosition = 0
    model.Humanoid.Animator.AnimationPlayed:Fire(source)
    render()
    assert(mirror.IsPlaying and mirror.plays == 2 and animator.loads == 3)
    unload()
end)

check("jumping cancels a void emote and resumes the proxy air animations", function()
    local model, proxy, animator = animatedVoidCharacter()
    render()
    playVoidEmote(model, "fixture:dance", true)
    render()
    proxy.Humanoid.state = "Jumping"
    render()
    assert(not animator.tracks["fixture:dance"].IsPlaying and animator.tracks["fixture:jump"].IsPlaying)
    proxy.Humanoid.state = "Freefall"
    render()
    assert(animator.tracks["fixture:fall"].IsPlaying)
    proxy.Humanoid.state = "GettingUp"
    render()
    assert(not animator.tracks["fixture:dance"].IsPlaying and animator.tracks["fixture:idle"].IsPlaying)
    unload()
end)

check("void switches emotes and waits for asset length before synchronizing playback", function()
    local model, _, animator = animatedVoidCharacter()
    render()
    local first = playVoidEmote(model, "fixture:first", true)
    render()
    animator.length = 0
    local second = playVoidEmote(model, "fixture:second", false)
    first.WeightTarget = 0
    model.Humanoid.Animator.playing = { first, second }
    render()
    local mirror = animator.tracks["fixture:second"]
    assert(mirror.IsPlaying and not mirror.Looped and mirror.TimePosition == 0)
    assert(not animator.tracks["fixture:first"].IsPlaying)
    mirror.Length = 10
    render()
    assert(mirror.TimePosition == second.TimePosition)
    second.IsPlaying = false
    render()
    assert(not mirror.IsPlaying and not animator.tracks["fixture:first"].IsPlaying)
    assert(animator.tracks["fixture:idle"].IsPlaying)
    unload()
end)

check("existing emotes are mirrored on entry while alternate locomotion assets are ignored", function()
    local model, _, animator = animatedVoidCharacter()
    local source = playVoidEmote(model, "rbxassetid://24680", true)
    render()
    assert(not animator.tracks["rbxassetid://24680"] and animator.tracks["fixture:idle"].IsPlaying)
    source.Animation.AnimationId = "fixture:already-playing-emote"
    render()
    assert(animator.tracks["fixture:already-playing-emote"].IsPlaying)
    unload()
end)

check("failed emote loads retain idle and do not retry every frame", function()
    local model, _, animator = animatedVoidCharacter()
    render()
    animator.reject = "fixture:unavailable-emote"
    playVoidEmote(model, "fixture:unavailable-emote", true)
    render(); render(); render()
    assert(animator.loads == 2 and animator.tracks["fixture:idle"].IsPlaying)
    local diagnostics = environment.shared.DersHood.GetDiagnostics()
    assert(diagnostics.Void and diagnostics.VoidAnimationIssue:find("Could not load emote", 1, true))
    unload()
end)

check("leaving void disconnects emote mirroring and preserves original playback", function()
    for _, mode in ipairs({ "toggle", "respawn", "unload" }) do
        local model, proxy, animator = animatedVoidCharacter()
        render()
        local source = playVoidEmote(model, "fixture:cleanup-emote", true)
        render()
        local event = model.Humanoid.Animator.AnimationPlayed
        local loads = animator.loads
        if mode == "toggle" then pressT()
        elseif mode == "respawn" then localPlayer.CharacterRemoving:Fire(model)
        else unload() end
        local mirror = animator.tracks["fixture:cleanup-emote"]
        assert(proxy.destroyed and mirror.destroyed and mirror.Animation.destroyed)
        assert(source.IsPlaying and not source.destroyed and not event.listeners[1].Connected)
        event:Fire(source)
        assert(animator.loads == loads)
        if mode ~= "unload" then unload() end
    end
end)

check("failed void setup preserves existing flight and removes cloned flight resources", function()
    localPlayer.Character = character(20)
    fresh()
    pressKey("F")
    local model = localPlayer.Character
    local clone = model.Clone
    model.Clone = function(self)
        local proxy = clone(self)
        proxy.HumanoidRootPart = nil
        return proxy
    end
    pressT()
    assert(model.lastClone.destroyed and find("VoidToggle").Text == "Void (T): OFF")
    assert(find("FlyToggle").Text == "Fly (F): ON")
    assert(find("DersHoodFlyVelocity").Parent == model.HumanoidRootPart)
    model.Clone = function(self)
        local proxy = clone(self)
        for _, name in ipairs({ "DersHoodFlyAttachment", "DersHoodFlyVelocity", "DersHoodFlyOrientation" }) do
            local object = { Name = name, IsA = function() return false end }
            function object:Destroy() self.destroyed = true end
            table.insert(proxy.children, object)
        end
        return proxy
    end
    pressT()
    for index = 5, 7 do assert(model.lastClone.children[index].destroyed) end
    assert(find("FlyToggle").Text == "Fly (F): ON")
    unload()
end)

check("void combat holds the full shot window after feedback before taking another angle", function()
    setupWeapons()
    enableCombatMove()
    tool = makeTool()
    pressT()
    local model = localPlayer.Character
    local proxy = model.lastClone
    render()
    local first = model.HumanoidRootPart.Position
    Clock = Clock + 0.051
    render()
    assert(tool.activations == 1)
    tool.Ammo.Value = 5
    Clock = Clock + 0.016
    render()
    assert(model.HumanoidRootPart.Position == first, "Ammo feedback retired the shot before its callback window ended")
    assert(positionRemote.OnClientInvoke("MOUSEPOS") == remotePlayer.Character.Head.Position)
    assert(tool.activations == 1)
    Clock = Clock + 0.085
    render()
    assert(model.HumanoidRootPart.Position.X == 10000, "Character stayed exposed after the shot window")
    assert(tool.activations == 1 and not tool.held and not proxy.destroyed)
    assert(environment.workspace.CurrentCamera.CameraSubject == proxy.Humanoid)
    local parked = model.HumanoidRootPart.Position
    render()
    assert(model.HumanoidRootPart.Position == parked and tool.activations == 1)
    Clock = Clock + 0.051
    render()
    assert((model.HumanoidRootPart.Position - first).Magnitude > 2)
    assert((model.HumanoidRootPart.Position - remotePlayer.Character.HumanoidRootPart.Position).Magnitude <= 12)
    assert(tool.activations == 1)
    Clock = Clock + 0.051
    render()
    assert(tool.activations == 2)
    unload()
end)

local function beginVoidShot()
    setupWeapons()
    enableCombatMove()
    local gun = makeTool()
    pressT()
    render()
    Clock = Clock + 0.051
    render()
    assert(gun.activations == 1)
    return gun, localPlayer.Character
end

check("void shot feedback keeps delayed aim valid without another firing attempt", function()
    local gun, model = beginVoidShot()
    local position = model.HumanoidRootPart.Position
    remotePlayer.Character.Head.Position = vector(1, 3, 21)
    Clock = Clock + 0.04
    render(); render()
    assert(gun.activations == 1 and model.HumanoidRootPart.Position == position)
    assert(environment.shared.DersHood.GetDiagnostics().VoidShotPending)
    assert(find("VoidToggle").Text == "Void (T): SHOT")
    assert(positionRemote.OnClientInvoke("MOUSEPOS") == remotePlayer.Character.Head.Position)
    Clock = Clock + 0.061
    render()
    local diagnostics = environment.shared.DersHood.GetDiagnostics()
    assert(not diagnostics.VoidShotPending and diagnostics.Counters.ShotFeedbackTimeouts == 1)
    assert(model.HumanoidRootPart.Position.X == 10000 and gun.activations == 1)
    assert(diagnostics.LastVoidExposureMs >= 150 and diagnostics.LastVoidExposureMs < 160)
    assert(positionRemote.OnClientInvoke("MOUSEPOS") == baselinePosition)
    unload()
end)

check("ammo consumption and native reload retain delayed aim until the shot deadline", function()
    local gun, model = beginVoidShot()
    local position = model.HumanoidRootPart.Position
    gun.Ammo.Value = 0
    model.BodyEffects = effects({ Reload = true })
    Clock = Clock + 0.06
    render()
    remotePlayer.Character.Head.Position = vector(1, 3, 21)
    assert(model.HumanoidRootPart.Position == position and gun.activations == 1)
    assert(#reloadRemote.requests == 0)
    local origin = gun.Handle.Position
    local direction = (remotePlayer.Character.Head.Position - origin).Unit
    assert((aimRemote.OnClientInvoke("Aim", origin) - direction).Magnitude < 0.0001)
    assert(positionRemote.OnClientInvoke("MOUSEPOS") == remotePlayer.Character.Head.Position)
    Clock = Clock + 0.041
    render()
    local diagnostics = environment.shared.DersHood.GetDiagnostics()
    assert(model.HumanoidRootPart.Position.X == 10000 and gun.activations == 1)
    assert(not diagnostics.VoidShotPending and diagnostics.Counters.ShotFeedbackTimeouts == 0)
    unload()
end)

check("a late firing attempt retains its full shot window across the exposure deadline", function()
    setupWeapons()
    enableCombatMove()
    local gun = makeTool()
    pressT()
    render()
    Clock = Clock + 0.19
    render()
    assert(gun.activations == 1)
    local model = localPlayer.Character
    local position = model.HumanoidRootPart.Position
    gun.Ammo.Value = 5
    Clock = Clock + 0.05
    render()
    assert(model.HumanoidRootPart.Position == position and gun.activations == 1)
    assert(positionRemote.OnClientInvoke("MOUSEPOS") == remotePlayer.Character.Head.Position)
    Clock = Clock + 0.051
    render()
    local diagnostics = environment.shared.DersHood.GetDiagnostics()
    assert(model.HumanoidRootPart.Position.X == 10000 and gun.activations == 1)
    assert(not diagnostics.VoidShotPending and diagnostics.Counters.ShotFeedbackTimeouts == 0)
    unload()
end)

check("void cooldown waits remain parked and do not send catch-up shots", function()
    local gun, model = beginVoidShot()
    gun.Ammo.Value = 5
    Clock = Clock + 0.101
    render()
    local parked = model.HumanoidRootPart.Position
    model.BodyEffects = effects({ GunFiring = true })
    Clock = Clock + 2
    render(); render()
    assert((model.HumanoidRootPart.Position - parked).Magnitude > 1 and gun.activations == 1)
    assert((model.HumanoidRootPart.Position - environment.shared.DersHood.GetDiagnostics().VoidParkedPosition).Magnitude < 0.001)
    model.BodyEffects = nil
    render()
    assert(model.HumanoidRootPart.Position.X ~= 10000 and gun.activations == 1)
    Clock = Clock + 0.051
    render()
    assert(gun.activations == 2)
    unload()
end)

check("an empty shot hands off directly to reload retreat with the same avatar", function()
    local gun, model = beginVoidShot()
    enableReloadRetreat()
    local proxy = model.lastClone
    gun.Ammo.Value = 0
    render()
    assert(#reloadRemote.requests == 0 and model.HumanoidRootPart.Position.X ~= 10000)
    assert(positionRemote.OnClientInvoke("MOUSEPOS") == remotePlayer.Character.Head.Position)
    Clock = Clock + 0.101
    render()
    assert(#reloadRemote.requests == 1 and gun.activations == 1)
    assert(model.HumanoidRootPart.Position.X == 10000 and not proxy.destroyed)
    assert(find("VoidToggle").Text == "Void (T): RELOAD")
    assert(not environment.shared.DersHood.GetDiagnostics().VoidShotPending)
    unload()
end)

check("camera loss still lets an outstanding shot retreat on its deadline", function()
    local gun, model = beginVoidShot()
    environment.workspace.CurrentCamera = nil
    Clock = Clock + 0.101
    render()
    assert(model.HumanoidRootPart.Position.X == 10000 and gun.activations == 1)
    assert(not environment.shared.DersHood.GetDiagnostics().VoidShotPending)
    resetCamera()
    unload()
end)

check("opening a menu retires an outstanding shot before input processing pauses", function()
    local gun, model = beginVoidShot()
    guiService.MenuIsOpen = true
    render()
    assert(model.HumanoidRootPart.Position.X == 10000 and gun.activations == 1)
    assert(not environment.shared.DersHood.GetDiagnostics().VoidShotPending)
    guiService.MenuIsOpen = false
    unload()
end)

check("a downed target cancels its outstanding shot and leaves the character parked", function()
    local gun, model = beginVoidShot()
    remotePlayer.Character.BodyEffects = effects({ ["K.O"] = true })
    render()
    assert(model.HumanoidRootPart.Position.X == 10000 and gun.activations == 1)
    assert(find("AutoKillToggle").Text == "Auto Kill (test): OFF")
    assert(not environment.shared.DersHood.GetDiagnostics().VoidShotPending)
    unload()
end)

check("blocked void firing windows retreat and exhaust a bounded recovery budget", function()
    setupWeapons()
    enableCombatMove()
    local gun = makeTool()
    pressT()
    environment.workspace.CurrentCamera.misaligned = true
    for _ = 1, 10 do
        render()
        Clock = Clock + 0.201
        render()
        if find("AutoKillToggle").Text == "Auto Kill (test): OFF" then break end
        assert(localPlayer.Character.HumanoidRootPart.Position.X == 10000)
        Clock = Clock + 0.051
    end
    assert(gun.activations == 0 and find("AutoKillToggle").Text == "Auto Kill (test): OFF")
    assert(environment.shared.DersHood.GetDiagnostics().Counters.RetreatAttempts == 8)
    assert(find("AutoKillStatus").Text == "No clear firing angle; stopped")
    unload()
end)

check("shot retreat failure stops further actions and preserves the current position", function()
    local gun, model = beginVoidShot()
    local position = model.HumanoidRootPart.Position
    local pivotTo = model.PivotTo
    model.PivotTo = function() error("Retreat rejected") end
    gun.Ammo.Value = 5
    Clock = Clock + 0.101
    assert(pcall(render))
    assert(find("AutoKillToggle").Text == "Auto Kill (test): OFF")
    assert(find("VoidToggle").Text == "Void (T): OFF")
    assert(model.HumanoidRootPart.Position == position and model.lastClone.destroyed)
    Clock = Clock + 1
    render()
    assert(gun.activations == 1 and not gun.held)
    model.PivotTo = pivotTo
    unload()
end)

check("void burst landing rejection does not fight the corrected position", function()
    setupWeapons()
    enableCombatMove()
    local gun = makeTool()
    pressT()
    render()
    local corrected = localPlayer.Character.HumanoidRootPart.Position + vector(0, 0, 8)
    localPlayer.Character:PivotTo(frame(corrected))
    Clock = Clock + 0.051
    render()
    assert(gun.activations == 0 and find("AutoKillToggle").Text == "Auto Kill (test): OFF")
    assert((localPlayer.Character.HumanoidRootPart.Position - corrected).Magnitude < 0.0001)
    assert(find("VoidToggle").Text == "Void (T): OFF")
    unload()
end)

check("repeated unacknowledged void shots back off while distant and recover on ammo feedback", function()
    local gun, model = beginVoidShot()
    for shot = 1, 8 do
        assert(gun.activations == shot)
        Clock = Clock + 0.101
        render()
        assert(model.HumanoidRootPart.Position.X == 10000)
        if shot < 8 then
            Clock = Clock + 0.051
            render()
            Clock = Clock + 0.051
            render()
        end
    end
    Clock = Clock + 0.051
    render()
    assert(model.HumanoidRootPart.Position.X == 10000 and gun.activations == 8)
    gun.Ammo.Value = 5
    render()
    assert(model.HumanoidRootPart.Position.X ~= 10000 and gun.activations == 8)
    Clock = Clock + 0.051
    render()
    assert(gun.activations == 9)
    unload()
end)

check("nearby recovery moves do not extend the same void exposure window", function()
    setupWeapons()
    enableCombatMove()
    local gun = makeTool()
    pressT()
    render()
    environment.workspace.CurrentCamera.misaligned = true
    Clock = Clock + 0.051
    render()
    Clock = Clock + 0.051
    render()
    assert(environment.shared.DersHood.GetDiagnostics().Counters.RepositionAttempts == 1)
    Clock = Clock + 0.099
    render()
    assert(localPlayer.Character.HumanoidRootPart.Position.X == 10000 and gun.activations == 0)
    assert(environment.shared.DersHood.GetDiagnostics().LastVoidExposureMs >= 200)
    unload()
end)

check("outstanding shot corrections stop the cycle without a return teleport", function()
    local gun, model = beginVoidShot()
    local corrected = model.HumanoidRootPart.Position + vector(100, 0, 0)
    model:PivotTo(frame(corrected))
    render()
    assert((model.HumanoidRootPart.Position - corrected).Magnitude < 0.0001)
    assert(find("AutoKillToggle").Text == "Auto Kill (test): OFF")
    assert(find("VoidToggle").Text == "Void (T): OFF")
    assert(gun.activations == 1 and not gun.held and model.lastClone.destroyed)
    assert(environment.shared.DersHood.GetDiagnostics().Counters.RetreatAttempts == 0)
    unload()
end)

check("proxy flight stays independent throughout repeated void shot retreats", function()
    local gun, model = beginVoidShot()
    pressKey("F")
    local proxy = model.lastClone
    local velocity = find("DersHoodFlyVelocity")
    gun.Ammo.Value = 5
    Clock = Clock + 0.101
    render()
    assert(velocity.Parent == proxy.HumanoidRootPart and not velocity.destroyed)
    assert(find("FlyToggle").Text == "Fly (F): ON")
    Clock = Clock + 0.051
    render()
    Clock = Clock + 0.051
    render()
    assert(gun.activations == 2 and not proxy.destroyed)
    assert(find("FlyToggle").Text == "Fly (F): ON")
    unload()
    assert(velocity.destroyed)
end)

check("an immediate reload completion cannot erase the shot retreat gap", function()
    local gun, model = beginVoidShot()
    enableReloadRetreat()
    gun.Ammo.Value = 0
    Clock = Clock + 0.101
    render()
    gun.Ammo.Value = 6
    Clock = Clock + 0.002
    render()
    assert(model.HumanoidRootPart.Position.X == 10000 and gun.activations == 1)
    Clock = Clock + 0.051
    render()
    assert(model.HumanoidRootPart.Position.X ~= 10000 and gun.activations == 1)
    Clock = Clock + 0.051
    render()
    assert(gun.activations == 2)
    unload()
end)

check("successive combat retreats advance to deeper parking positions", function()
    local gun, model = beginVoidShot()
    local firstPark
    for shot = 1, 2 do
        gun.Ammo.Value = 6 - shot
        Clock = Clock + 0.101
        render()
        local position = model.HumanoidRootPart.Position
        local diagnostics = environment.shared.DersHood.GetDiagnostics()
        assert(diagnostics.VoidParkStep == shot and not diagnostics.VoidShotPending)
        assert(position.X == 10000 and gun.activations == shot)
        if firstPark then
            assert(position.Y == firstPark.Y - 64 and position.Z == firstPark.Z + 128)
        else
            firstPark = position
            Clock = Clock + 0.051
            render()
            Clock = Clock + 0.051
            render()
            assert(gun.activations == 2)
        end
    end
    assert(not model.lastClone.destroyed)
    unload()
end)

check("idle void repeatedly descends through bounded parking positions without moving its proxy", function()
    manualWeapon()
    environment.workspace.FallenPartsDestroyHeight = -1000
    pressT()
    local model = localPlayer.Character
    local proxy = model.lastClone
    local proxyPosition = proxy.HumanoidRootPart.Position
    local initial = model.HumanoidRootPart.Position
    local previous = initial
    for step = 1, 16 do
        Clock = Clock + 1.001
        render()
        local position = model.HumanoidRootPart.Position
        local diagnostics = environment.shared.DersHood.GetDiagnostics()
        assert((position - previous).Magnitude > 1 and position.Y > -1000 + 128)
        if step % 4 ~= 0 then assert(position.Y == previous.Y - 64) end
        assert(diagnostics.Void and diagnostics.VoidParkStep == step % 8)
        assert((position - diagnostics.VoidParkedPosition).Magnitude < 0.001)
        assert((proxy.HumanoidRootPart.Position - proxyPosition).Magnitude < 0.001 and not proxy.destroyed)
        assert(environment.workspace.CurrentCamera.CameraSubject == proxy.Humanoid)
        render()
        assert(model.HumanoidRootPart.Position == position, "Parking moved more than once per interval")
        previous = position
    end
    assert((model.HumanoidRootPart.Position - initial).Magnitude < 0.001)
    Clock = Clock + 30
    render()
    assert(environment.shared.DersHood.GetDiagnostics().VoidParkStep == 1, "A frame stall caused catch-up moves")
    pressT()
    assert((model.HumanoidRootPart.Position - proxyPosition).Magnitude < 0.001 and proxy.destroyed)
    environment.workspace.FallenPartsDestroyHeight = nil
    unload()
end)

check("void parking respects raised destruction heights and restarts its cycle on reenable", function()
    manualWeapon()
    environment.workspace.FallenPartsDestroyHeight = 500
    pressT()
    local model = localPlayer.Character
    for _ = 1, 4 do
        assert(model.HumanoidRootPart.Position.Y > 500 + 128)
        Clock = Clock + 1.001
        render()
    end
    pressT(); pressT()
    assert(environment.shared.DersHood.GetDiagnostics().VoidParkStep == 0)
    assert(model.HumanoidRootPart.Position.Y > 500 + 128)
    environment.workspace.FallenPartsDestroyHeight = nil
    unload()
end)

check("idle parking failures stop void and Auto Kill without moving the real character", function()
    manualWeapon()
    pressT()
    local model = localPlayer.Character
    local position = model.HumanoidRootPart.Position
    local pivotTo = model.PivotTo
    model.PivotTo = function() error("Idle parking rejected") end
    find("AutoKillToggle").Activated:Fire()
    Clock = Clock + 1.001
    assert(pcall(render))
    local diagnostics = environment.shared.DersHood.GetDiagnostics()
    assert(not diagnostics.Void and not diagnostics.AutoKill)
    assert(diagnostics.VoidIssue:find("Idle parking rejected", 1, true))
    assert(model.HumanoidRootPart.Position == position and model.lastClone.destroyed)
    model.PivotTo = pivotTo
    unload()
end)

local function trainedReloadGun(duration)
    local gun = manualWeapon()
    gun.Ammo.Value = 0
    render()
    Clock = Clock + duration
    gun.Ammo.Value = 6
    render()
    return gun
end

local function parkedAfterMeasuredShot(gun, interval)
    enableCombatMove()
    enableReloadRetreat()
    find("FireIntervalInput").Text = tostring(interval)
    find("FireIntervalInput").FocusLost:Fire()
    pressT()
    find("AutoKillToggle").Activated:Fire()
    gun.Ammo.Value = 5
    -- A full shot window leaves less than 100 ms in the 200 ms cadence.
    -- Use the real confirmation backoff to exercise a longer known idle window.
    gun.windowShots = interval == 200 and 8 or 1
    for shot = 1, gun.windowShots do
        render()
        Clock = Clock + 0.051
        render()
        assert(gun.activations == shot)
        Clock = Clock + 0.101
        render()
        assert(localPlayer.Character.HumanoidRootPart.Position.X == 10000)
        if shot < gun.windowShots then Clock = Clock + 0.101 end
    end
end

check("a measured reload fits inside a long cooldown without resuming on partial ammo", function()
    local gun = trainedReloadGun(0.1)
    parkedAfterMeasuredShot(gun, 200)
    render()
    assert(#reloadRemote.requests == 2, "A reload that fits the cooldown was skipped")
    assert(environment.shared.DersHood.GetDiagnostics().CooldownReloadActive)
    Clock = Clock + 0.04
    render()
    assert(environment.shared.DersHood.GetDiagnostics().CooldownReloadActive)
    assert(gun.activations == gun.windowShots and localPlayer.Character.HumanoidRootPart.Position.X == 10000)
    Clock = Clock + 0.06
    gun.Ammo.Value = 6
    localPlayer.Character.BodyEffects = effects({ Reload = true })
    render()
    assert(environment.shared.DersHood.GetDiagnostics().CooldownReloadActive)
    localPlayer.Character.BodyEffects = nil
    render()
    assert(not environment.shared.DersHood.GetDiagnostics().CooldownReloadActive)
    assert(gun.activations == gun.windowShots)
    Clock = Clock + 0.1
    render()
    Clock = Clock + 0.051
    render()
    assert(gun.activations == gun.windowShots + 1)
    unload()
end)

check("short cooldowns skip a measured reload and continue the firing cycle", function()
    local gun = trainedReloadGun(0.1)
    parkedAfterMeasuredShot(gun, 20)
    render()
    assert(#reloadRemote.requests == 1)
    assert(environment.shared.DersHood.GetDiagnostics().CooldownReloadDecision == "Cooldown too short; continuing")
    Clock = Clock + 0.051
    render()
    Clock = Clock + 0.051
    render()
    assert(gun.activations == gun.windowShots + 1)
    unload()
end)

check("unknown reload duration is never guessed from a long cooldown", function()
    local gun = manualWeapon()
    parkedAfterMeasuredShot(gun, 200)
    render()
    assert(#reloadRemote.requests == 0)
    assert(environment.shared.DersHood.GetDiagnostics().MeasuredReloadSeconds == 0)
    assert(environment.shared.DersHood.GetDiagnostics().CooldownReloadDecision == "No measured reload for this gun")
    unload()
end)

check("reload measurements are isolated to the actual gun instance", function()
    local trained = trainedReloadGun(0.1)
    trained.Parent = backpack
    table.insert(backpack.tools, trained)
    local gun = makeTool()
    parkedAfterMeasuredShot(gun, 200)
    render()
    assert(#reloadRemote.requests == 1)
    assert(environment.shared.DersHood.GetDiagnostics().MeasuredReloadSeconds == 0)
    unload()
end)

check("the slowest completed reload controls future cooldown decisions", function()
    local gun = trainedReloadGun(0.1)
    gun.Ammo.Value = 0
    render()
    Clock = Clock + 0.4
    gun.Ammo.Value = 6
    render()
    local diagnostics = environment.shared.DersHood.GetDiagnostics()
    assert(diagnostics.ReloadTimingSamples == 2 and diagnostics.MeasuredReloadSeconds >= 0.39)
    parkedAfterMeasuredShot(gun, 200)
    render()
    assert(#reloadRemote.requests == 2 and not environment.shared.DersHood.GetDiagnostics().CooldownReloadActive)
    unload()
end)

check("Auto Reload off prevents optional cooldown reload requests", function()
    local gun = trainedReloadGun(0.1)
    find("AutoReloadToggle").Activated:Fire()
    parkedAfterMeasuredShot(gun, 200)
    render()
    assert(#reloadRemote.requests == 1 and not environment.shared.DersHood.GetDiagnostics().CooldownReloadActive)
    unload()
end)

check("an unknown weapon firing cooldown does not authorize a reload", function()
    local gun = trainedReloadGun(0.1)
    parkedAfterMeasuredShot(gun, 200)
    localPlayer.Character.BodyEffects = effects({ GunFiring = true })
    render()
    assert(#reloadRemote.requests == 1)
    localPlayer.Character.BodyEffects = nil
    unload()
end)

check("cooldown reload still waits for refill with Reload Void switched off", function()
    local gun = trainedReloadGun(0.1)
    parkedAfterMeasuredShot(gun, 200)
    find("ReloadVoidToggle").Activated:Fire()
    render()
    assert(#reloadRemote.requests == 2 and not environment.shared.DersHood.GetDiagnostics().ReloadRetreatActive)
    Clock = Clock + 0.3
    render()
    assert(gun.activations == gun.windowShots and environment.shared.DersHood.GetDiagnostics().CooldownReloadActive)
    gun.Ammo.Value = 6
    render()
    assert(not environment.shared.DersHood.GetDiagnostics().CooldownReloadActive)
    Clock = Clock + 0.051
    render()
    assert(gun.activations == gun.windowShots + 1)
    unload()
end)

check("an unacknowledged cooldown reload times out without shooting partial ammo", function()
    local gun = trainedReloadGun(0.1)
    parkedAfterMeasuredShot(gun, 200)
    render()
    Clock = Clock + 15.01
    render()
    assert(gun.activations == gun.windowShots and #reloadRemote.requests == 2)
    assert(find("AutoKillToggle").Text == "Auto Kill (test): OFF")
    assert(find("AutoReloadToggle").Text == "Auto Reload: OFF")
    assert(not environment.shared.DersHood.GetDiagnostics().CooldownReloadActive)
    unload()
end)

check("a failed cooldown reload request clears the pending reload and stops Auto Kill", function()
    local gun = trainedReloadGun(0.1)
    parkedAfterMeasuredShot(gun, 200)
    local fireServer = reloadRemote.FireServer
    reloadRemote.FireServer = function() error("Reload rejected") end
    assert(pcall(render))
    assert(not environment.shared.DersHood.GetDiagnostics().CooldownReloadActive)
    assert(find("AutoKillToggle").Text == "Auto Kill (test): OFF" and gun.activations == gun.windowShots)
    reloadRemote.FireServer = fireServer
    unload()
end)

check("stable combat status avoids native text writes and changes still appear immediately", function()
    setupWeapons()
    tool=makeTool()
    render(); Clock=Clock+0.2; render(); render()
    tool.Enabled=false
    render()
    local writes=0
    for _,name in ipairs({"AimStatus","AutoKillStatus","WeaponStatus"}) do
        local label=find(name)
        local text=label.Text
        rawset(label,"Text",nil)
        setmetatable(label,{
            __index=function(_,key) if key=="Text" then return text end; return Object[key] end,
            __newindex=function(object,key,value)
                if key=="Text" then writes=writes+1; text=value else rawset(object,key,value) end
            end,
        })
    end
    local before=environment.shared.DersHood.GetDiagnostics()
    for _=1,60 do Clock=Clock+1/60; render() end
    assert(writes==0 and find("AutoKillStatus").Text=="Gun not ready")
    assert(environment.shared.DersHood.GetDiagnostics().Counters.ShotAttempts==before.Counters.ShotAttempts)
    tool.Enabled=true
    Clock=Clock+0.051
    render()
    assert(writes>0 and find("AutoKillStatus").Text:find("Firing at Remote",1,true))
    unload()
end)

print(string.format("%d tests passed", passed))
if arg[2]=="--benchmark" then
    setupWeapons()
    tool=makeTool()
    render(); Clock=Clock+0.2; render(); render()
    local started=os.clock()
    for _=1,3000 do Clock=Clock+1/60; render() end
    local elapsed=os.clock()-started
    local d=environment.shared.DersHood.GetDiagnostics()
    print(string.format("COMBAT_BENCH cpu_s=%.4f frames=3000 shots=%d moves=%d camera=%d status_writes=%s",
        elapsed,d.Counters.ShotAttempts,d.Counters.RepositionAttempts,d.Performance.CameraSolves,tostring(d.Performance.StatusWrites)))
    unload()
end
