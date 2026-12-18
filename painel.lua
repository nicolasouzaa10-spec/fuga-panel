--[[
    Fuga da Instalação — ESP Panel
    Toggle: RightControl | Mobile: ≡ button
]]

local Players         = game:GetService("Players")
local RunService      = game:GetService("RunService")
local UserInputService= game:GetService("UserInputService")
local TweenService    = game:GetService("TweenService")
local CoreGui         = game:GetService("CoreGui")
local Camera          = workspace.CurrentCamera

local LocalPlayer = Players.LocalPlayer

local ESP_FPS = 60

local COL_BG        = Color3.fromRGB(16, 17, 21)
local COL_HEADER    = Color3.fromRGB(24, 26, 32)
local COL_ROW       = Color3.fromRGB(28, 30, 37)
local COL_ROW_HOVER = Color3.fromRGB(36, 39, 48)
local COL_ACCENT    = Color3.fromRGB(72, 220, 130)
local COL_ACCENT_DK = Color3.fromRGB(28, 74, 48)
local COL_TEXT      = Color3.fromRGB(235, 238, 245)
local COL_TEXT_DIM  = Color3.fromRGB(130, 136, 150)
local COL_BORDER    = Color3.fromRGB(48, 52, 64)

local ESP_BOX_COLOR    = Color3.fromRGB(255, 70, 70)
local ESP_LINE_COLOR   = Color3.fromRGB(72, 220, 130)
local ESP_HEALTH_COLOR = Color3.fromRGB(70, 190, 255)
local ESP_BEAT_COLOR   = Color3.fromRGB(255, 150, 40)

local State = {
    EspLine    = false,
    EspBox     = false,
    EspHealth  = false,
    EspBoxBeat = false,
}

local Drawings = {}
local BeatBox  = nil

-- Helpers

local function newDrawing(class, props)
    local d = Drawing.new(class)
    for k, v in pairs(props) do d[k] = v end
    return d
end

local function destroyDrawings(player)
    local set = Drawings[player]
    if not set then return end
    for _, d in pairs(set) do pcall(function() d:Remove() end) end
    Drawings[player] = nil
end

local function hideAllESP()
    for _, set in pairs(Drawings) do
        set.Box.Visible, set.Line.Visible, set.Health.Visible = false, false, false
    end
end

local function hideESPField(field)
    for _, set in pairs(Drawings) do
        if set[field] then set[field].Visible = false end
    end
end

local function hideBeatBox()
    if BeatBox then BeatBox.Visible = false end
end

local function worldToScreen(pos)
    local sp, on = Camera:WorldToViewportPoint(pos)
    if not on or sp.Z <= 0 then return nil end
    return Vector2.new(sp.X, sp.Y)
end

local function getScreenBounds(model)
    local ok, cf, size = pcall(function()
        local c, s = model:GetBoundingBox()
        return c, s
    end)
    if not ok or not cf then return nil end

    local half = size / 2
    local minX, minY = math.huge, math.huge
    local maxX, maxY = -math.huge, -math.huge
    local any = false
    for sx = -1, 1, 2 do
        for sy = -1, 1, 2 do
            for sz = -1, 1, 2 do
                local p = (cf * CFrame.new(half.X * sx, half.Y * sy, half.Z * sz)).Position
                local sp = worldToScreen(p)
                if sp then
                    any = true
                    if sp.X < minX then minX = sp.X end
                    if sp.Y < minY then minY = sp.Y end
                    if sp.X > maxX then maxX = sp.X end
                    if sp.Y > maxY then maxY = sp.Y end
                end
            end
        end
    end
    if not any then return nil end
    return minX, minY, maxX, maxY
end

local function getAimPoint(char)
    local hrp = char:FindFirstChild("HumanoidRootPart")
    if hrp then return hrp.Position end
    local h = char:FindFirstChild("Head")
    return h and h.Position or nil
end

-- Fuga da Instalação: detecção de mapa (lobby vs partida)

local FUGA_MAP_NAMES = { "fuga", "instala", "escape", "facility" }

local function isFugaMap()
    for _, inst in ipairs(workspace:GetChildren()) do
        local n = inst.Name:lower()
        for _, pat in ipairs(FUGA_MAP_NAMES) do
            if n:find(pat) then return true end
        end
    end
    for _, desc in ipairs(workspace:GetDescendants()) do
        if desc:IsA("BasePart") then
            local n = desc.Name:lower()
            if n:find("fuga") or n:find("instala") or n:find("exit") or n:find("escape") then
                return true
            end
        end
    end
    return false
end

local fugaCache = { value = false, stamp = 0 }
local function inFugaGame()
    local now = os.clock()
    if (now - fugaCache.stamp) > 2 then
        fugaCache.value = isFugaMap()
        fugaCache.stamp = now
    end
    return fugaCache.value
end

-- Caça da Besta

local BEAT_NAMES = { "beat", "beast", "besta", "monster", "entity", "stalker" }

local function isBeatName(name)
    local ln = name:lower()
    for _, pat in ipairs(BEAT_NAMES) do
        if ln:find(pat) then return true end
    end
    return false
end

local function findBeat()
    for _, inst in ipairs(workspace:GetChildren()) do
        if inst:IsA("Model") and isBeatName(inst.Name) and inst ~= LocalPlayer.Character then
            return inst
        end
    end
    for _, desc in ipairs(workspace:GetDescendants()) do
        if desc:IsA("Model") and isBeatName(desc.Name) then
            local hasRoot = desc:FindFirstChild("HumanoidRootPart") or desc:FindFirstChild("Head")
            if hasRoot then return desc end
        end
    end
    return nil
end

-- ESP

local espAccum = 0
local espInterval = 1 / ESP_FPS

RunService.Heartbeat:Connect(function(dt)
    espAccum += dt
    if espAccum < espInterval then return end
    espAccum = 0

    if not (State.EspLine or State.EspBox or State.EspHealth or State.EspBoxBeat) then
        hideAllESP()
        hideBeatBox()
        return
    end

    local ok, err = pcall(function()
        local vp = Camera.ViewportSize
        local origin = Vector2.new(vp.X / 2, vp.Y)
        local inMatch = inFugaGame()

        -- ESP players
        if State.EspLine or State.EspBox or State.EspHealth then
            for _, player in ipairs(Players:GetPlayers()) do
                if player == LocalPlayer then continue end
                local char = player.Character
                local hum = char and char:FindFirstChildOfClass("Humanoid")
                if not (char and hum and hum.Health > 0) then
                    destroyDrawings(player); continue
                end

                if not inMatch then
                    destroyDrawings(player); continue
                end

                local set = Drawings[player]
                if not set then
                    set = {
                        Box    = newDrawing("Square", { Thickness = 1.5, Color = ESP_BOX_COLOR, Filled = false, Visible = false }),
                        Line   = newDrawing("Line",   { Thickness = 1.5, Color = ESP_LINE_COLOR, Visible = false }),
                        Health = newDrawing("Square", { Thickness = 0, Color = ESP_HEALTH_COLOR, Filled = true, Visible = false }),
                    }
                    Drawings[player] = set
                end

                local minX, minY, maxX, maxY = getScreenBounds(char)
                local aimScreen = getAimPoint(char)
                aimScreen = aimScreen and worldToScreen(aimScreen)
                if not (minX and aimScreen) then
                    set.Box.Visible, set.Line.Visible, set.Health.Visible = false, false, false
                    continue
                end

                local w, h = maxX - minX, maxY - minY

                set.Box.Visible = State.EspBox
                if State.EspBox then
                    set.Box.Position = Vector2.new(minX, minY)
                    set.Box.Size = Vector2.new(w, h)
                end
                set.Line.Visible = State.EspLine
                if State.EspLine then
                    set.Line.From = origin
                    set.Line.To = aimScreen
                end
                set.Health.Visible = State.EspHealth
                if State.EspHealth then
                    local frac = math.clamp(hum.Health / hum.MaxHealth, 0, 1)
                    local hh = h * frac
                    set.Health.Position = Vector2.new(minX - 5, minY + (h - hh))
                    set.Health.Size = Vector2.new(3, hh)
                end
            end
        end

        -- ESP Besta
        if State.EspBoxBeat then
            if not BeatBox then
                BeatBox = newDrawing("Square", {
                    Thickness = 2,
                    Color = ESP_BEAT_COLOR,
                    Filled = false,
                    Visible = false,
                })
            end

            local beat = inMatch and findBeat() or nil
            if beat then
                local minX, minY, maxX, maxY = getScreenBounds(beat)
                if minX then
                    BeatBox.Visible = true
                    BeatBox.Position = Vector2.new(minX, minY)
                    BeatBox.Size = Vector2.new(maxX - minX, maxY - minY)
                else
                    BeatBox.Visible = false
                end
            else
                BeatBox.Visible = false
            end
        else
            hideBeatBox()
        end
    end)
    if not ok then warn("[FugaPanel] ESP error:", err) end
end)

-- GUI

local function corner(p, r)
    local c = Instance.new("UICorner"); c.CornerRadius = UDim.new(0, r or 8); c.Parent = p; return c
end
local function stroke(p, col, th)
    local s = Instance.new("UIStroke"); s.Color = col or COL_BORDER; s.Thickness = th or 1; s.Parent = p; s.ZIndex = 6; return s
end

local ScreenGui = Instance.new("ScreenGui")
ScreenGui.Name = "FugaPanel"
ScreenGui.ResetOnSpawn = false
ScreenGui.IgnoreGuiInset = true
ScreenGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
ScreenGui.DisplayOrder = 999
ScreenGui.Parent = CoreGui

local shadow = Instance.new("Frame")
shadow.Size = UDim2.new(0, 248, 0, 314)
shadow.Position = UDim2.new(0, 16, 0, 18)
shadow.BackgroundColor3 = Color3.fromRGB(0, 0, 0)
shadow.BackgroundTransparency = 0.55
shadow.BorderSizePixel = 0
shadow.ZIndex = 0
shadow.Parent = ScreenGui
corner(shadow, 14)

local Main = Instance.new("Frame")
Main.Size = UDim2.new(0, 244, 0, 310)
Main.Position = UDim2.new(0, 18, 0, 20)
Main.BackgroundColor3 = COL_BG
Main.BorderSizePixel = 0
Main.Active = true
Main.Parent = ScreenGui
Main.ZIndex = 1
corner(Main, 12)
stroke(Main, COL_BORDER, 1)

local topLine = Instance.new("Frame")
topLine.Size = UDim2.new(1, -32, 0, 1)
topLine.Position = UDim2.new(0, 16, 0, 0)
topLine.BackgroundColor3 = COL_ACCENT
topLine.BackgroundTransparency = 0.65
topLine.BorderSizePixel = 0
topLine.ZIndex = 2
topLine.Parent = Main

local Header = Instance.new("Frame")
Header.Size = UDim2.new(1, 0, 0, 46)
Header.BackgroundColor3 = COL_HEADER
Header.BorderSizePixel = 0
Header.Parent = Main
Header.ZIndex = 2
corner(Header, 12)

local headerPatch = Instance.new("Frame")
headerPatch.Size = UDim2.new(1, 0, 0, 14)
headerPatch.Position = UDim2.new(0, 0, 1, -14)
headerPatch.BackgroundColor3 = COL_HEADER
headerPatch.BorderSizePixel = 0
headerPatch.ZIndex = 2
headerPatch.Parent = Header

local dot = Instance.new("Frame")
dot.Size = UDim2.new(0, 8, 0, 8)
dot.Position = UDim2.new(0, 14, 0.5, -4)
dot.BackgroundColor3 = COL_ACCENT
dot.BorderSizePixel = 0
dot.ZIndex = 3
dot.Parent = Header
corner(dot, 4)

local Title = Instance.new("TextLabel")
Title.Size = UDim2.new(1, -80, 0, 18)
Title.Position = UDim2.new(0, 30, 0, 8)
Title.BackgroundTransparency = 1
Title.Text = "FUGA PANEL"
Title.TextColor3 = COL_TEXT
Title.Font = Enum.Font.GothamBold
Title.TextSize = 13
Title.TextXAlignment = Enum.TextXAlignment.Left
Title.ZIndex = 3
Title.Parent = Header

local Subtitle = Instance.new("TextLabel")
Subtitle.Size = UDim2.new(1, -80, 0, 14)
Subtitle.Position = UDim2.new(0, 30, 0, 24)
Subtitle.BackgroundTransparency = 1
Subtitle.Text = "fuga da instalação · esp"
Subtitle.TextColor3 = COL_TEXT_DIM
Subtitle.Font = Enum.Font.Gotham
Subtitle.TextSize = 10
Subtitle.TextXAlignment = Enum.TextXAlignment.Left
Subtitle.ZIndex = 3
Subtitle.Parent = Header

local Pill = Instance.new("Frame")
Pill.Size = UDim2.new(0, 74, 0, 22)
Pill.Position = UDim2.new(1, -84, 0.5, -11)
Pill.BackgroundColor3 = COL_ROW
Pill.BorderSizePixel = 0
Pill.ZIndex = 3
Pill.Parent = Header
corner(Pill, 11)
stroke(Pill, COL_BORDER, 1)

local PillDot = Instance.new("Frame")
PillDot.Size = UDim2.new(0, 6, 0, 6)
PillDot.Position = UDim2.new(0, 8, 0.5, -3)
PillDot.BackgroundColor3 = COL_ACCENT
PillDot.BorderSizePixel = 0
PillDot.ZIndex = 4
PillDot.Parent = Pill
corner(PillDot, 3)

local PillText = Instance.new("TextLabel")
PillText.Size = UDim2.new(1, -18, 1, 0)
PillText.Position = UDim2.new(0, 16, 0, 0)
PillText.BackgroundTransparency = 1
PillText.Text = "lobby"
PillText.TextColor3 = COL_TEXT
PillText.Font = Enum.Font.GothamMedium
PillText.TextSize = 10
PillText.TextXAlignment = Enum.TextXAlignment.Left
PillText.ZIndex = 4
PillText.Parent = Pill

local List = Instance.new("Frame")
List.Size = UDim2.new(1, -24, 1, -98)
List.Position = UDim2.new(0, 12, 0, 56)
List.BackgroundTransparency = 1
List.Parent = Main
List.ZIndex = 2

local ListLayout = Instance.new("UIListLayout")
ListLayout.Padding = UDim.new(0, 6)
ListLayout.SortOrder = Enum.SortOrder.LayoutOrder
ListLayout.Parent = List

local function makeToggle(order, label, desc, key)
    local row = Instance.new("Frame")
    row.Size = UDim2.new(1, 0, 0, 50)
    row.BackgroundColor3 = COL_ROW
    row.BorderSizePixel = 0
    row.LayoutOrder = order
    row.ZIndex = 2
    row.Parent = List
    corner(row, 8)
    stroke(row, COL_BORDER, 1)

    local bar = Instance.new("Frame")
    bar.Size = UDim2.new(0, 3, 0, 26)
    bar.Position = UDim2.new(0, 6, 0.5, -13)
    bar.BackgroundColor3 = COL_TEXT_DIM
    bar.BorderSizePixel = 0
    bar.ZIndex = 3
    bar.Parent = row
    corner(bar, 2)

    local lbl = Instance.new("TextLabel")
    lbl.Size = UDim2.new(1, -80, 0, 16)
    lbl.Position = UDim2.new(0, 18, 0, 8)
    lbl.BackgroundTransparency = 1
    lbl.Text = label
    lbl.TextColor3 = COL_TEXT
    lbl.Font = Enum.Font.GothamMedium
    lbl.TextSize = 12
    lbl.TextXAlignment = Enum.TextXAlignment.Left
    lbl.ZIndex = 3
    lbl.Parent = row

    local dsc = Instance.new("TextLabel")
    dsc.Size = UDim2.new(1, -80, 0, 14)
    dsc.Position = UDim2.new(0, 18, 0, 26)
    dsc.BackgroundTransparency = 1
    dsc.Text = desc
    dsc.TextColor3 = COL_TEXT_DIM
    dsc.Font = Enum.Font.Gotham
    dsc.TextSize = 10
    dsc.TextXAlignment = Enum.TextXAlignment.Left
    dsc.ZIndex = 3
    dsc.Parent = row

    local track = Instance.new("Frame")
    track.Size = UDim2.new(0, 38, 0, 20)
    track.Position = UDim2.new(1, -48, 0.5, -10)
    track.BackgroundColor3 = Color3.fromRGB(42, 45, 55)
    track.BorderSizePixel = 0
    track.ZIndex = 3
    track.Parent = row
    corner(track, 10)
    local ts = stroke(track, COL_BORDER, 1)

    local knob = Instance.new("Frame")
    knob.Size = UDim2.new(0, 14, 0, 14)
    knob.Position = UDim2.new(0, 3, 0.5, -7)
    knob.BackgroundColor3 = COL_TEXT
    knob.BorderSizePixel = 0
    knob.ZIndex = 4
    knob.Parent = track
    corner(knob, 7)

    local btn = Instance.new("TextButton")
    btn.Size = UDim2.new(1, 0, 1, 0)
    btn.BackgroundTransparency = 1
    btn.Text = ""
    btn.ZIndex = 5
    btn.Parent = row

    local function render()
        local on = State[key]
        if on then
            bar.BackgroundColor3 = COL_ACCENT
            track.BackgroundColor3 = COL_ACCENT_DK
            ts.Color = COL_ACCENT
            knob.BackgroundColor3 = COL_ACCENT
            TweenService:Create(knob, TweenInfo.new(0.14), { Position = UDim2.new(1, -17, 0.5, -7) }):Play()
            TweenService:Create(row, TweenInfo.new(0.14), { BackgroundColor3 = Color3.fromRGB(30, 42, 36) }):Play()
        else
            bar.BackgroundColor3 = COL_TEXT_DIM
            track.BackgroundColor3 = Color3.fromRGB(42, 45, 55)
            ts.Color = COL_BORDER
            knob.BackgroundColor3 = COL_TEXT
            TweenService:Create(knob, TweenInfo.new(0.14), { Position = UDim2.new(0, 3, 0.5, -7) }):Play()
            TweenService:Create(row, TweenInfo.new(0.14), { BackgroundColor3 = COL_ROW }):Play()
        end
    end

    btn.MouseEnter:Connect(function()
        if not State[key] then TweenService:Create(row, TweenInfo.new(0.1), { BackgroundColor3 = COL_ROW_HOVER }):Play() end
    end)
    btn.MouseLeave:Connect(function()
        if not State[key] then TweenService:Create(row, TweenInfo.new(0.1), { BackgroundColor3 = COL_ROW }):Play() end
    end)

    btn.MouseButton1Click:Connect(function()
        State[key] = not State[key]
        render()

        if not State[key] then
            if key == "EspBox" then hideESPField("Box")
            elseif key == "EspLine" then hideESPField("Line")
            elseif key == "EspHealth" then hideESPField("Health")
            elseif key == "EspBoxBeat" then hideBeatBox() end
            if not (State.EspLine or State.EspBox or State.EspHealth or State.EspBoxBeat) then
                hideAllESP()
                hideBeatBox()
            end
        end
    end)

    render()
    return render
end

makeToggle(1, "Esp Line", "linha da base até o alvo", "EspLine")
makeToggle(2, "Esp Box", "caixa no jogador (sem nome)", "EspBox")
makeToggle(3, "Esp Health", "barra de vida na lateral", "EspHealth")
makeToggle(4, "Esp Box Beat", "caixa na besta do mapa", "EspBoxBeat")

local Footer = Instance.new("TextLabel")
Footer.Size = UDim2.new(1, -24, 0, 16)
Footer.Position = UDim2.new(0, 12, 1, -22)
Footer.BackgroundTransparency = 1
Footer.Text = "RCTRL · arraste pelo topo"
Footer.TextColor3 = COL_TEXT_DIM
Footer.Font = Enum.Font.Gotham
Footer.TextSize = 10
Footer.ZIndex = 3
Footer.Parent = Main

-- Drag

local dragging, dragStart, startPos = false, nil, nil

Header.InputBegan:Connect(function(input)
    if input.UserInputType == Enum.UserInputType.MouseButton1
        or input.UserInputType == Enum.UserInputType.Touch then
        dragging = true
        dragStart = input.Position
        startPos = Main.Position
        input.Changed:Connect(function()
            if input.UserInputState == Enum.UserInputState.End then dragging = false end
        end)
    end
end)

UserInputService.InputChanged:Connect(function(input)
    if dragging and (input.UserInputType == Enum.UserInputType.MouseMovement
        or input.UserInputType == Enum.UserInputType.Touch) then
        local delta = input.Position - dragStart
        Main.Position = UDim2.new(startPos.X.Scale, startPos.X.Offset + delta.X, startPos.Y.Scale, startPos.Y.Offset + delta.Y)
        shadow.Position = UDim2.new(Main.Position.X.Scale, Main.Position.X.Offset - 2, Main.Position.Y.Scale, Main.Position.Y.Offset - 2)
    end
end)

-- Panel toggle

local panelVisible = true
local function setVisible(v)
    panelVisible = v
    Main.Visible = v
    shadow.Visible = v
end

UserInputService.InputBegan:Connect(function(input, processed)
    if processed then return end
    if input.KeyCode == Enum.KeyCode.RightControl then setVisible(not panelVisible) end
    if input.KeyCode == Enum.KeyCode.R then
        Main.Position = UDim2.new(0, 18, 0, 20)
        shadow.Position = UDim2.new(0, 16, 0, 18)
    end
end)

local fab = Instance.new("TextButton")
fab.Size = UDim2.new(0, 42, 0, 42)
fab.Position = UDim2.new(0, 18, 0, 340)
fab.BackgroundColor3 = COL_HEADER
fab.BorderSizePixel = 0
fab.Text = "≡"
fab.TextColor3 = COL_ACCENT
fab.Font = Enum.Font.GothamBold
fab.TextSize = 20
fab.AutoButtonColor = false
fab.ZIndex = 10
fab.Parent = ScreenGui
corner(fab, 21)
stroke(fab, COL_BORDER, 1)

fab.MouseButton1Click:Connect(function() setVisible(not panelVisible) end)

-- Pill: lobby / partida

task.spawn(function()
    while task.wait(0.5) do
        local n = 0
        for _, p in ipairs(Players:GetPlayers()) do
            if p ~= LocalPlayer then
                local c = p.Character
                local h = c and c:FindFirstChildOfClass("Humanoid")
                if h and h.Health > 0 then n += 1 end
            end
        end
        if inFugaGame() then
            PillText.Text = n .. " vivos"
        else
            PillText.Text = "lobby"
        end
    end
end)

Players.PlayerRemoving:Connect(function(player)
    destroyDrawings(player)
end)
