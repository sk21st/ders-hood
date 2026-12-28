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
local MaxFlySpeed = 1000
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
    local character = Player.Character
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
        or Player.Character ~= Humanoid.Parent then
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
    if not camera or Input:GetFocusedTextBox() then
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
