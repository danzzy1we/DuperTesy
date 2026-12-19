-- Selected Player Fling
local Players = game:GetService("Players")
local P = Players.LocalPlayer
local Cam = workspace.CurrentCamera
local RS = game:GetService("RunService")
local TS = game:GetService("TweenService")
local CG = game:GetService("CoreGui")

local old = CG:FindFirstChild("SelectedPlayerFling")
if old then old:Destroy() end

local S = {
    FlingDuration = 2.2,
    BackDistance = 4,
    TweenSpeed = 0.08,
    ViewTarget = true,
    LoopFling = false,
    IsFlinging = false,
    ManualStop = false,
    SafeCFrame = nil,
    OrigFPDH = workspace.FallenPartsDestroyHeight
}

local ActiveConns = {}
local StatusLabel

local function DisconnectFlingConns()
    for i = #ActiveConns, 1, -1 do
        local conn = ActiveConns[i]
        if conn then pcall(function() conn:Disconnect() end) end
        ActiveConns[i] = nil
    end
end

local function GetCharParts(plr)
    if not plr or not plr.Character then return nil, nil, nil end
    local char = plr.Character
    local hrp = char:FindFirstChild("HumanoidRootPart") or char:FindFirstChild("Torso") or char:FindFirstChild("UpperTorso")
    return char, hrp, char:FindFirstChildOfClass("Humanoid")
end

local function Notify(title, msg)
    if StatusLabel then StatusLabel.Text = msg or title end
end

local function WipeCharacterVelocity(char)
    if not char or not char.Parent then return end
    for _, part in ipairs(char:GetDescendants()) do
        if part:IsA("BasePart") then
            part.Anchored = false
            part.Velocity = Vector3.zero
            part.RotVelocity = Vector3.zero
            pcall(function()
                part.AssemblyLinearVelocity = Vector3.zero
                part.AssemblyAngularVelocity = Vector3.zero
            end)
            if part:FindFirstAncestorOfClass("Accessory") or part:FindFirstAncestorOfClass("Tool") then
                part.CanCollide = false
            end
        end
    end
end

-- Smooth, Non-Anchoring Stabilizer so repeat flings NEVER break or cancel network packets
local function StabilizeCharacter(targetCFrame)
    DisconnectFlingConns()

    local myChar, myHRP, myHum = GetCharParts(P)
    if not myChar or not myHRP then return end

    pcall(function()
        workspace.FallenPartsDestroyHeight = S.OrigFPDH
    end)

    if myHum then
        Cam.CameraSubject = myHum
        myHum.PlatformStand = false
        myHum.Sit = false
        myHum.AutoRotate = true
        pcall(function()
            myHum:SetStateEnabled(Enum.HumanoidStateType.FallingDown, true)
            myHum:SetStateEnabled(Enum.HumanoidStateType.Ragdoll, true)
            myHum:SetStateEnabled(Enum.HumanoidStateType.Seated, true)
        end)
        myHum:ChangeState(Enum.HumanoidStateType.GettingUp)
    end

    local safeCF = targetCFrame or S.SafeCFrame or myHRP.CFrame
    local _, yRot, _ = safeCF:ToEulerAnglesYXZ()
    local cleanCF = CFrame.new(safeCF.Position + Vector3.new(0, 0.4, 0)) * CFrame.Angles(0, yRot, 0)

    -- Stabilize across 8 frames without anchoring so physics engine stays awake for repeat flings
    for _ = 1, 8 do
        myChar, myHRP, myHum = GetCharParts(P)
        if not myHRP then break end
        myHRP.Anchored = false
        myHRP.CFrame = cleanCF
        WipeCharacterVelocity(myChar)
        if myHum then
            myHum:ChangeState(Enum.HumanoidStateType.GettingUp)
        end
        RS.Heartbeat:Wait()
    end

    if myHum and myHum.Parent then
        myHum:ChangeState(Enum.HumanoidStateType.Running)
    end
end
local function ExecuteFlingOnPlayer(targetPlr, isPartOfFlingAll)
    if not targetPlr or targetPlr == P then return end

    local myChar, myHRP, myHum = GetCharParts(P)
    local tChar, tHRP, tHum = GetCharParts(targetPlr)

    if not myHRP or not myHum then
        if not isPartOfFlingAll then
            Notify("Error", "Your character is not loaded!", Color3.fromRGB(255, 60, 60))
        end
        return
    end
    if not tHRP or (tHum and tHum.Health <= 0) then
        if not isPartOfFlingAll then
            Notify("Error", targetPlr.Name .. " is not alive or has no RootPart!", Color3.fromRGB(255, 60, 60))
        end
        return
    end

    DisconnectFlingConns()
    S.IsFlinging = true

    if not isPartOfFlingAll then
        S.ManualStop = false
        -- Save current upright standing CFrame before teleporting
        myHRP.Anchored = false
        S.SafeCFrame = myHRP.CFrame
    end

    pcall(function()
        workspace.FallenPartsDestroyHeight = 0/0
    end)

    -- Prevent our own Humanoid from ragdolling, tripping, or sitting in seats during the fling
    myHum.AutoRotate = false
    pcall(function()
        myHum:SetStateEnabled(Enum.HumanoidStateType.FallingDown, false)
        myHum:SetStateEnabled(Enum.HumanoidStateType.Ragdoll, false)
        myHum:SetStateEnabled(Enum.HumanoidStateType.Seated, false)
    end)

    StatusLabel.Text = "Status: Flinging " .. targetPlr.Name .. "..."
    if not isPartOfFlingAll then
        Notify("Fling Started", "Teleporting behind " .. targetPlr.Name .. "!", Color3.fromRGB(255, 60, 90))
    end

    local flingStartTick = tick()
    local lastValidTargetCF = tHRP.CFrame
    local movel = 0.1

    -- Real-time Sine Tween Calculator: Smoothly tweens from +BackDistance (behind target's back) to -2.6 (through target's chest) and back!
    local function ComputeBackTweenCFrame()
        local _, curTHRP = GetCharParts(targetPlr)
        if curTHRP and curTHRP.Position.Y > -300 and curTHRP.Position.Magnitude < 20000 then
            local tVel = curTHRP.Velocity
            local leadOffset = Vector3.zero
            -- Lead moving/walking targets so our back-thrust always hits dead-center
            if tVel.Magnitude > 1 and tVel.Magnitude < 160 then
                leadOffset = Vector3.new(tVel.X * 0.14, math.clamp(tVel.Y * 0.08, -3, 5), tVel.Z * 0.14)
            end
            local _, tYRot, _ = curTHRP.CFrame:ToEulerAnglesYXZ()
            lastValidTargetCF = CFrame.new(curTHRP.Position + leadOffset) * CFrame.Angles(0, tYRot, 0)
        end

        local speed = math.max(S.TweenSpeed, 0.03)
        local cycle = ((tick() - flingStartTick) / speed) % 2
        local rawAlpha = (cycle <= 1) and cycle or (2 - cycle)
        local easedAlpha = TS:GetValue(rawAlpha, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut)

        -- Interpolate Z offset from +S.BackDistance (behind back) to -2.6 (inside/through target)
        local zOffset = S.BackDistance + ((-2.6 - S.BackDistance) * easedAlpha)
        return lastValidTargetCF * CFrame.new(0, 0, zOffset)
    end

    -- STAGE 1: RenderStepped (Runs BEFORE Camera & Humanoid Update)
    -- Zeroes velocity and sets upright back-tween CFrame so your character never glitches visually!
    table.insert(ActiveConns, RS.RenderStepped:Connect(function()
        if not S.IsFlinging or S.ManualStop then return end
        local _, curHRP = GetCharParts(P)
        if curHRP then
            curHRP.Anchored = false
            curHRP.Velocity = Vector3.zero
            curHRP.RotVelocity = Vector3.zero
            pcall(function()
                curHRP.AssemblyLinearVelocity = Vector3.zero
                curHRP.AssemblyAngularVelocity = Vector3.zero
            end)
            curHRP.CFrame = ComputeBackTweenCFrame()
        end
    end))

    -- STAGE 2: Stepped (Runs RIGHT BEFORE Roblox Local Physics Step)
    -- Disables local collision and applies +/-0.1 anti-sleep pulse so local physics never launches us, while keeping network replication awake!
    table.insert(ActiveConns, RS.Stepped:Connect(function()
        if not S.IsFlinging or S.ManualStop then return end
        local curChar, curHRP, curHum = GetCharParts(P)
        if not curChar or not curHRP then return end

        if curHum and curHum.Sit then
            curHum.Sit = false
        end

        for _, part in ipairs(curChar:GetDescendants()) do
            if part:IsA("BasePart") then
                part.CanCollide = false
            end
        end

        local wakeVel = Vector3.new(0, movel, 0)
        movel = -movel

        curHRP.Anchored = false
        curHRP.Velocity = wakeVel
        curHRP.RotVelocity = Vector3.zero
        pcall(function()
            curHRP.AssemblyLinearVelocity = wakeVel
            curHRP.AssemblyAngularVelocity = Vector3.zero
        end)
        curHRP.CFrame = ComputeBackTweenCFrame()
    end))

    -- STAGE 3: Heartbeat (Runs RIGHT AFTER Local Physics & RIGHT BEFORE Server Network Replication!)
    -- Injects massive velocity + rotational spin that gets sent directly to the Server to fling the target!
    table.insert(ActiveConns, RS.Heartbeat:Connect(function()
        if not S.IsFlinging or S.ManualStop then return end
        local _, curHRP = GetCharParts(P)
        if not curHRP then return end

        local targetCF = ComputeBackTweenCFrame()
        local sign = (movel > 0) and 1 or -1

        curHRP.Anchored = false
        curHRP.CFrame = targetCF

        local lookDir = targetCF.LookVector
        local flingVec = (lookDir * 250000) + Vector3.new(0, 250000 * sign, 0)
        local rotVec = Vector3.new(250000, 250000, 250000) * sign

        curHRP.Velocity = flingVec
        curHRP.RotVelocity = rotVec
        pcall(function()
            curHRP.AssemblyLinearVelocity = flingVec
            curHRP.AssemblyAngularVelocity = rotVec
        end)
    end))

    -- Run the Back-TP + In & Out Tween for the full configured FlingDuration!
    repeat
        local phaseStart = tick()
        while (tick() - phaseStart < S.FlingDuration) and not S.ManualStop do
            myChar, myHRP, myHum = GetCharParts(P)
            tChar, tHRP, tHum = GetCharParts(targetPlr)

            if not myHRP or not tHRP or not targetPlr.Parent or (tHum and tHum.Health <= 0) then
                break
            end

            -- If target has been launched completely off the map (> 800 studs away or into the void), finish cleanly after at least 0.6s
            if (tick() - phaseStart > 0.6) and not S.LoopFling then
                if tHRP.Position.Y < -200 or (tHRP.Position - S.SafeCFrame.Position).Magnitude > 1500 then
                    break
                end
            end

            if S.ViewTarget and tHum then
                Cam.CameraSubject = tHum
            end

            RS.Heartbeat:Wait()
        end

        if S.LoopFling and not S.ManualStop and not isPartOfFlingAll then
            task.wait(0.05)
        end
    until not S.LoopFling or isPartOfFlingAll or S.ManualStop or not targetPlr.Parent

    DisconnectFlingConns()

    if not isPartOfFlingAll then
        StabilizeCharacter(S.SafeCFrame)
        S.IsFlinging = false
        StatusLabel.Text = "Status: Idle - Ready to Fling"
        if not S.ManualStop then
            Notify("Fling Complete", "Target flung & returned to safe spot!", Color3.fromRGB(45, 225, 140))
        end
    end
end
local function FlingTarget(targetPlr)
    if S.IsFlinging then
        Notify("Busy", "Sedang fling. Tunggu sampai selesai.")
        return
    end
    task.spawn(function()
        local ok, err = pcall(function()
            ExecuteFlingOnPlayer(targetPlr, false)
        end)
        if not ok then
            DisconnectFlingConns()
            StabilizeCharacter(S.SafeCFrame)
            S.IsFlinging = false
            Notify("Idle - pilih player")
            warn("Fling Error: " .. tostring(err))
        end
    end)
end

-- Anti-fling protection: aktif otomatis saat script dijalankan.
-- Melindungi karakter lokal dan menetralkan velocity ekstrem pada karakter pemain lain.
local AntiFlingEnabled = true
local LastSafeCFrame = nil
local AntiFlingConnections = {}
local warnedPlayers = {}

local function AntiFlingMessage(message, color)
    pcall(function()
        game:GetService("StarterGui"):SetCore("ChatMakeSystemMessage", {
            Text = message,
            Color = color or Color3.fromRGB(255, 200, 0)
        })
    end)
end

local function NeutralizeCharacter(character, root)
    if not character or not character.Parent then return end
    for _, part in ipairs(character:GetDescendants()) do
        if part:IsA("BasePart") then
            part.CanCollide = false
            part.AssemblyAngularVelocity = Vector3.zero
            part.AssemblyLinearVelocity = Vector3.zero
            pcall(function()
                part.CustomPhysicalProperties = PhysicalProperties.new(0, 0, 0)
            end)
        end
    end
    if root and root.Parent then
        root.CanCollide = false
        root.AssemblyAngularVelocity = Vector3.zero
        root.AssemblyLinearVelocity = Vector3.zero
        pcall(function()
            root.CustomPhysicalProperties = PhysicalProperties.new(0, 0, 0)
        end)
    end
end

local function WatchPlayer(player)
    if player == P then return end
    local character, root
    local detected = false

    local function OnCharacterAdded(newCharacter)
        character = newCharacter
        root = newCharacter:WaitForChild("HumanoidRootPart", 10)
        detected = false
    end

    if player.Character then
        task.spawn(OnCharacterAdded, player.Character)
    end
    table.insert(AntiFlingConnections, player.CharacterAdded:Connect(OnCharacterAdded))
    table.insert(AntiFlingConnections, RS.Heartbeat:Connect(function()
        if not AntiFlingEnabled or not character or not character:IsDescendantOf(workspace) then return end
        if not root or not root:IsDescendantOf(character) then
            root = character:FindFirstChild("HumanoidRootPart")
            return
        end
        local linear = root.AssemblyLinearVelocity.Magnitude
        local angular = root.AssemblyAngularVelocity.Magnitude
        if linear > 100 or angular > 50 then
            if not detected then
                detected = true
                AntiFlingMessage("Fling detected: " .. player.Name .. " — neutralizing.")
            end
            NeutralizeCharacter(character, root)
        elseif linear < 50 and angular < 25 then
            detected = false
        end
    end))
end

for _, player in ipairs(Players:GetPlayers()) do
    WatchPlayer(player)
end
Players.PlayerAdded:Connect(WatchPlayer)

-- Local-player safeguard. Pauses during our own fling so it won't cancel the fling action.
table.insert(AntiFlingConnections, RS.Heartbeat:Connect(function()
    if not AntiFlingEnabled or S.IsFlinging then return end
    local _, root = GetCharParts(P)
    if not root then return end
    local linear = root.AssemblyLinearVelocity.Magnitude
    local angular = root.AssemblyAngularVelocity.Magnitude
    if linear > 250 or angular > 250 then
        root.AssemblyAngularVelocity = Vector3.zero
        root.AssemblyLinearVelocity = Vector3.zero
        if LastSafeCFrame then
            root.CFrame = LastSafeCFrame
        end
        AntiFlingMessage("You were flung. Velocity neutralized.", Color3.fromRGB(255, 90, 90))
    elseif linear < 50 and angular < 50 then
        LastSafeCFrame = root.CFrame
    end
end))

-- Minimal UI: tap nama player untuk langsung fling.
local Gui = Instance.new("ScreenGui")
Gui.Name = "SelectedPlayerFling"
Gui.ResetOnSpawn = false
local ok, hui = pcall(function() return gethui() end)
Gui.Parent = (ok and hui) or CG

local Main = Instance.new("Frame")
Main.Size = UDim2.fromOffset(270, 330)
Main.Position = UDim2.new(0.5, -135, 0.18, 0)
Main.BackgroundColor3 = Color3.fromRGB(24, 26, 34)
Main.BorderSizePixel = 0
Main.Active = true
Main.Parent = Gui
Instance.new("UICorner", Main).CornerRadius = UDim.new(0, 10)

local TitleBar = Instance.new("Frame")
TitleBar.Size = UDim2.new(1, 0, 0, 38)
TitleBar.BackgroundTransparency = 1
TitleBar.Active = true
TitleBar.Parent = Main

local Title = Instance.new("TextLabel")
Title.Size = UDim2.new(1, -48, 1, 0)
Title.Position = UDim2.fromOffset(10, 0)
Title.BackgroundTransparency = 1
Title.Text = "FLING PLAYER"
Title.TextColor3 = Color3.fromRGB(245, 245, 250)
Title.Font = Enum.Font.GothamBold
Title.TextSize = 16
Title.TextXAlignment = Enum.TextXAlignment.Left
Title.Parent = TitleBar

local MinimizeButton = Instance.new("TextButton")
MinimizeButton.Size = UDim2.fromOffset(28, 26)
MinimizeButton.Position = UDim2.new(1, -36, 0, 6)
MinimizeButton.BackgroundColor3 = Color3.fromRGB(48, 51, 64)
MinimizeButton.BorderSizePixel = 0
MinimizeButton.Text = "—"
MinimizeButton.TextColor3 = Color3.fromRGB(245, 245, 250)
MinimizeButton.Font = Enum.Font.GothamBold
MinimizeButton.TextSize = 16
MinimizeButton.Parent = TitleBar
Instance.new("UICorner", MinimizeButton).CornerRadius = UDim.new(0, 6)

local RestoreButton = Instance.new("TextButton")
RestoreButton.Size = UDim2.fromOffset(42, 34)
RestoreButton.Position = UDim2.new(0.5, -21, 0, 8)
RestoreButton.BackgroundColor3 = Color3.fromRGB(220, 55, 80)
RestoreButton.BorderSizePixel = 0
RestoreButton.Text = "F"
RestoreButton.TextColor3 = Color3.new(1, 1, 1)
RestoreButton.Font = Enum.Font.GothamBold
RestoreButton.TextSize = 16
RestoreButton.Visible = false
RestoreButton.Parent = Gui
Instance.new("UICorner", RestoreButton).CornerRadius = UDim.new(0, 9)

StatusLabel = Instance.new("TextLabel")
StatusLabel.Size = UDim2.new(1, -20, 0, 22)
StatusLabel.Position = UDim2.fromOffset(10, 39)
StatusLabel.BackgroundTransparency = 1
StatusLabel.Text = "Tap nama player untuk fling"
StatusLabel.TextColor3 = Color3.fromRGB(170, 175, 190)
StatusLabel.Font = Enum.Font.Gotham
StatusLabel.TextSize = 11
StatusLabel.Parent = Main

local List = Instance.new("ScrollingFrame")
List.Size = UDim2.new(1, -16, 1, -70)
List.Position = UDim2.fromOffset(8, 64)
List.BackgroundColor3 = Color3.fromRGB(17, 19, 26)
List.BorderSizePixel = 0
List.ScrollBarThickness = 3
List.CanvasSize = UDim2.new()
List.Parent = Main
Instance.new("UICorner", List).CornerRadius = UDim.new(0, 8)

local Layout = Instance.new("UIListLayout")
Layout.Padding = UDim.new(0, 5)
Layout.Parent = List
Layout:GetPropertyChangedSignal("AbsoluteContentSize"):Connect(function()
    List.CanvasSize = UDim2.new(0, 0, 0, Layout.AbsoluteContentSize.Y + 8)
end)

local function RefreshList()
    for _, child in ipairs(List:GetChildren()) do
        if child:IsA("TextButton") then child:Destroy() end
    end
    for _, plr in ipairs(Players:GetPlayers()) do
        if plr ~= P then
            local item = Instance.new("TextButton")
            item.Size = UDim2.new(1, -8, 0, 38)
            item.BackgroundColor3 = Color3.fromRGB(35, 38, 49)
            item.BorderSizePixel = 0
            item.Text = plr.DisplayName .. "  (@" .. plr.Name .. ")"
            item.TextColor3 = Color3.fromRGB(245, 245, 250)
            item.Font = Enum.Font.GothamMedium
            item.TextSize = 12
            item.Parent = List
            Instance.new("UICorner", item).CornerRadius = UDim.new(0, 7)
            item.MouseButton1Click:Connect(function()
                if plr.Parent then
                    Notify("Fling: " .. plr.Name)
                    FlingTarget(plr)
                end
            end)
        end
    end
end

MinimizeButton.MouseButton1Click:Connect(function()
    Main.Visible = false
    RestoreButton.Visible = true
end)
RestoreButton.MouseButton1Click:Connect(function()
    Main.Visible = true
    RestoreButton.Visible = false
end)

-- Drag window with mouse or touch.
local UIS = game:GetService("UserInputService")
local dragging, dragStart, startPos, dragInput
TitleBar.InputBegan:Connect(function(input)
    if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
        dragging, dragStart, startPos = true, input.Position, Main.Position
        input.Changed:Connect(function()
            if input.UserInputState == Enum.UserInputState.End then dragging = false end
        end)
    end
end)
TitleBar.InputChanged:Connect(function(input)
    if input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch then
        dragInput = input
    end
end)
UIS.InputChanged:Connect(function(input)
    if dragging and input == dragInput then
        local delta = input.Position - dragStart
        Main.Position = UDim2.new(startPos.X.Scale, startPos.X.Offset + delta.X, startPos.Y.Scale, startPos.Y.Offset + delta.Y)
    end
end)

Players.PlayerAdded:Connect(RefreshList)
Players.PlayerRemoving:Connect(function()
    task.defer(RefreshList)
end)
RefreshList()
