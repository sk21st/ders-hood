-- Workspace root: lua DersHood/tests/fly_test.lua; project root: lua tests/fly_test.lua
local FlyScriptPath = debug.getinfo(1,"S").source:sub(2):gsub("\\","/"):gsub("tests/fly_test%.lua$","Fly.lua")
local function signal()
    local event = { connections = {} }
    function event:Connect(callback)
        local connection = { Connected = true, callback = callback }
        function connection:Disconnect() self.Connected = false end
        table.insert(self.connections, connection)
        return connection
    end
    function event:Fire(...)
        for _, connection in ipairs(self.connections) do
            if connection.Connected then connection.callback(...) end
        end
    end
    return event
end

local Vector = {}
local function vector(x, y, z) return setmetatable({ X = x, Y = y, Z = z }, Vector) end
Vector.__add = function(a, b) return vector(a.X + b.X, a.Y + b.Y, a.Z + b.Z) end
Vector.__sub = function(a, b) return vector(a.X - b.X, a.Y - b.Y, a.Z - b.Z) end
Vector.__mul = function(a, b) return vector(a.X * b, a.Y * b, a.Z * b) end
Vector.__index = function(v, key)
    if key == "Magnitude" then return math.sqrt(v.X ^ 2 + v.Y ^ 2 + v.Z ^ 2) end
    if key == "Unit" then return v * (1 / v.Magnitude) end
    if key == "Lerp" then return function(a, b, alpha) return a + (b - a) * alpha end end
end

local instances = {}
local warnings = {}
local character = { Parent = true }
local humanoid = { Parent = character, Health = 100, AutoRotate = true, PlatformStand = false }
function humanoid:ChangeState(state) self.state = state end
local root = { Parent = character, CFrame = { Rotation = {} }, Anchored = false, AssemblyMass = 10, Position = vector(0, 0, 0) }
function root:IsA(kind) return kind == "BasePart" end
function character:FindFirstChildOfClass(kind) if kind == "Humanoid" then return humanoid end end
function character:FindFirstChild(name) if name == "HumanoidRootPart" then return root end end
local player = { Character = character, CharacterRemoving = signal() }
local runService = { PreSimulation = signal(), PostSimulation = signal() }
local input = { InputBegan = signal(), WindowFocusReleased = signal(), keys = {} }
function input:GetFocusedTextBox() return self.focused end
function input:IsKeyDown(key) return self.keys[key] or false end
local enum = { KeyCode = setmetatable({}, { __index = function(_, key) return key end }) }
for _, name in ipairs({ "HumanoidStateType", "ActuatorRelativeTo", "VelocityConstraintMode", "OrientationAlignmentMode", "ForceLimitMode" }) do
    enum[name] = setmetatable({}, { __index = function(_, key) return key end })
end
local env = setmetatable({
    game = { GetService = function(_, name)
        return ({ Players = { LocalPlayer = player }, RunService = runService, UserInputService = input })[name]
    end },
    shared = {}, Enum = enum,
    Vector3 = { zero = vector(0, 0, 0), new = vector },
    CFrame = { lookAt = function() return {} end },
    workspace = { Gravity = 196.2, CurrentCamera = { CFrame = { LookVector = vector(0, 0, -1), RightVector = vector(1, 0, 0) } } },
    Instance = { new = function(kind)
        local object = { ClassName = kind }
        function object:Destroy() self.destroyed = true end
        instances[kind] = object
        return object
    end },
    math = setmetatable({ clamp = function(n, a, b) return math.max(a, math.min(n, b)) end }, { __index = math }),
    print = function() end,
    warn = function(message) table.insert(warnings, message) end,
}, { __index = _G })
assert(loadfile(FlyScriptPath, "t", env))()
local passed = 0
local function check(name, callback)
    callback()
    passed = passed + 1
    print("PASS " .. name)
end
local function press(key, processed) input.InputBegan:Fire({ KeyCode = key }, processed or false) end
local function tick()
    runService.PreSimulation:Fire(1 / 60)
    runService.PostSimulation:Fire(1 / 60)
end
local function speed() return instances.LinearVelocity.VectorVelocity.Magnitude end
local function equal(actual, expected) assert(math.abs(actual - expected) < 0.0001, actual .. " ~= " .. expected) end

check("flight starts off", function() assert(instances.LinearVelocity == nil) end)
press("F")
check("movement immediately uses the configured speed", function()
    input.keys.W = true
    tick()
    equal(speed(), 50)
end)
check("Shift does not boost flight", function()
    input.keys.LeftShift = true
    tick()
    equal(speed(), 50)
    input.keys.LeftShift = false
end)
check("PageUp changes the single flight speed", function() press("PageUp"); tick(); equal(speed(), 60) end)
check("PageDown lowers flight speed", function() press("PageDown"); tick(); equal(speed(), 50) end)
check("diagonal movement is not faster", function() input.keys.D = true; tick(); equal(speed(), 50) end)
check("vertical movement uses the same speed", function()
    input.keys = { Space = true }
    tick()
    equal(speed(), 50)
    equal(instances.LinearVelocity.VectorVelocity.Y, 50)
end)
check("release stops movement and hovers", function() input.keys = {}; tick(); equal(speed(), 0) end)
check("speed remains within 10 to 1000", function()
    input.keys.W = true
    for _ = 1, 120 do press("PageUp") end
    tick(); equal(speed(), 1000)
    for _ = 1, 120 do press("PageDown") end
    tick(); equal(speed(), 10)
end)
check("typing does not change speed or move the character", function()
    input.focused = true
    press("PageUp"); tick(); equal(speed(), 0)
    input.focused = nil
    tick(); equal(speed(), 10)
end)
check("constraints use finite force and torque limits", function()
    assert(instances.LinearVelocity.ForceLimitsEnabled)
    assert(instances.LinearVelocity.ForceLimitMode == "Magnitude")
    equal(instances.LinearVelocity.MaxForce, 10 * (196.2 + 250))
    equal(instances.AlignOrientation.MaxTorque, 100000)
    equal(instances.AlignOrientation.MaxAngularVelocity, math.pi)
    assert(instances.AlignOrientation.RigidityEnabled == false)
end)
check("force limits adapt to changed assembly mass and gravity", function()
    root.AssemblyMass = 12
    env.workspace.Gravity = 100
    tick()
    equal(instances.LinearVelocity.MaxForce, 12 * 350)
    equal(instances.AlignOrientation.MaxTorque, 120000)
    root.AssemblyMass = 10
    env.workspace.Gravity = 196.2
end)
check("normal motion and long simulation steps do not trigger jump detection", function()
    root.Position = vector(0, 0, -1)
    runService.PostSimulation:Fire(1 / 60)
    root.Position = vector(0, 0, -21)
    runService.PostSimulation:Fire(1)
    assert(#warnings == 0 and not instances.LinearVelocity.destroyed)
end)
check("large position jumps stop flight without restoring an old position", function()
    local originalFrame = root.CFrame
    root.Position = vector(0, 0, 100)
    runService.PostSimulation:Fire(1 / 60)
    assert(#warnings == 1 and warnings[1]:find("possible correction/teleport", 1, true))
    assert(instances.LinearVelocity.destroyed)
    assert(humanoid.AutoRotate and not humanoid.PlatformStand)
    assert(root.CFrame == originalFrame and root.Position.Z == 100)
    runService.PostSimulation:Fire(1 / 60)
    assert(#warnings == 1)
end)
check("flight can be enabled again after a position jump", function()
    press("F")
    assert(not instances.LinearVelocity.destroyed)
    tick()
    equal(speed(), 10)
    assert(#warnings == 1)
end)
check("flight API supports decimal speeds and rejects invalid values", function()
    assert(env.shared.DersHoodFly.SetSpeed(1000))
    tick()
    equal(speed(),1000)
    assert(env.shared.DersHoodFly.SetSpeed(65.5))
    tick()
    equal(speed(), 65.5)
    for _, value in ipairs({ -1, 1001, 1000.1, math.huge, 0 / 0, "80" }) do
        assert(not env.shared.DersHoodFly.SetSpeed(value))
    end
    root.Position = vector(0, 0, 500)
    runService.PostSimulation:Fire(1 / 60)
    assert(warnings[#warnings]:find("65.5", 1, true))
    assert(env.shared.DersHoodFly.SetEnabled(true))
end)
check("disabling restores the Humanoid and removes constraints", function()
    press("F")
    assert(humanoid.AutoRotate and not humanoid.PlatformStand)
    for _, object in pairs(instances) do assert(object.destroyed) end
end)
check("unload disconnects input and simulation", function()
    press("End")
    assert(env.shared.DersHoodFly == nil)
    for _, event in ipairs({ input.InputBegan, input.WindowFocusReleased, runService.PreSimulation, runService.PostSimulation, player.CharacterRemoving }) do
        for _, connection in ipairs(event.connections) do assert(not connection.Connected) end
    end
end)
print(passed .. " tests passed")
