--==================================================
-- NIGHTFALL HUB | Auto Slash (Shedletsky)
-- Pulsa el Slash solo cuando un killer entra a la distancia que tu pongas.
-- (Archivo aparte: no toca el Slash Aimlock.)
--==================================================

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local GuiService = game:GetService("GuiService")
local Workspace = game:GetService("Workspace")

local LocalPlayer = Players.LocalPlayer

--==================================================
-- AJUSTES
--==================================================

local Config = {
    Distance = 10,      -- el killer a esta distancia (studs) o menos = se pulsa el Slash
    PressGuard = 3,     -- minimo entre dos pulsaciones (segundos)
    Debug = false,
}

local State = {Enabled = false}

--==================================================
-- OBSIDIAN UI
--==================================================

local repo = "https://raw.githubusercontent.com/deividcomsono/Obsidian/refs/heads/main/"

local success, Library = pcall(function()
    return loadstring(game:HttpGet(repo .. "Library.lua"))()
end)

if not success or not Library then
    warn("NIGHTFALL HUB: No se pudo cargar Obsidian.")
    return
end

local Window = Library:CreateWindow({
    Title = "NIGHTFALL HUB",
    Footer = "Auto Slash | Forsaken",
    ToggleKeybind = Enum.KeyCode.RightControl,
    Center = true,
    AutoShow = true,
    NotifySide = "Right",
})

local Tab = Window:AddTab("Auto Slash", "sword")
local Main = Tab:AddLeftGroupbox("Auto Slash")

local function notify(text)
    Library:Notify({Title = "NIGHTFALL HUB", Description = tostring(text), Time = 4})
end

local function dbg(...)
    if Config.Debug then
        print("[NIGHTFALL AUTOSLASH]", ...)
    end
end

local ok, err = pcall(function()

    --==================================================
    -- ESTADO: en partida y vivo
    --==================================================

    -- en partida = estas vivo, dentro de los survivors y hay un killer en el mapa
    local function inRound()
        local character = LocalPlayer.Character
        local humanoid = character and character:FindFirstChildOfClass("Humanoid")
        if not humanoid or humanoid.Health <= 0 then return false end

        local playersFolder = Workspace:FindFirstChild("Players")
        local survivors = playersFolder and playersFolder:FindFirstChild("Survivors")
        local killers = playersFolder and playersFolder:FindFirstChild("Killers")
        if not survivors or not killers then return false end

        if not character:IsDescendantOf(survivors) then return false end

        return #killers:GetChildren() > 0
    end

    -- el killer vivo mas cercano y su distancia
    local function nearestKiller(root)
        local playersFolder = Workspace:FindFirstChild("Players")
        local killers = playersFolder and playersFolder:FindFirstChild("Killers")
        if not killers then return nil end

        local best, bestDistance = nil, math.huge

        for _, killer in ipairs(killers:GetChildren()) do
            local killerRoot = killer:FindFirstChild("HumanoidRootPart")
            local humanoid = killer:FindFirstChildOfClass("Humanoid")

            if killerRoot and humanoid and humanoid.Health > 0 then
                local distance = (killerRoot.Position - root.Position).Magnitude
                if distance < bestDistance then
                    best, bestDistance = killer, distance
                end
            end
        end

        return best, bestDistance
    end

    --==================================================
    -- BOTON DE SLASH
    --==================================================

    local slashRaw, slashContainer = nil, nil
    local cooldownLabels = {}
    local lastFind, lastBuild = 0, 0
    local lastValue, lastChange = nil, 0

    -- palabras de OTRAS habilidades: para no subir hasta el panel de todas las habilidades
    local OTHER_ABILITIES = {"chicken", "punch", "block", "charge", "sprint", "tripmine", "clone"}

    local function matchesOther(item)
        local text = ""
        if item:IsA("TextLabel") or item:IsA("TextButton") then
            text = string.lower(item.Text)
        end
        local name = string.lower(item.Name)

        for _, word in ipairs(OTHER_ABILITIES) do
            if string.find(name, word, 1, true) or string.find(text, word, 1, true) then
                return true
            end
        end
        return false
    end

    local function mentionsOther(object)
        if matchesOther(object) then return true end

        for _, d in ipairs(object:GetDescendants()) do
            if matchesOther(d) then
                return true
            end
        end
        return false
    end

    local function findSlashButton()
        local playerGui = LocalPlayer:FindFirstChildOfClass("PlayerGui")
        if not playerGui then return nil end

        local found, bestScore = nil, 0

        for _, d in ipairs(playerGui:GetDescendants()) do
            if d:IsA("GuiObject") then
                local name = string.lower(d.Name)
                local text = ""
                if d:IsA("TextLabel") or d:IsA("TextButton") then
                    text = string.lower(d.Text)
                end

                local score = 0
                if name == "slash" then
                    score = d:IsA("GuiButton") and 4 or 3
                elseif text == "slash" then
                    score = 2
                end

                if score > bestScore then
                    found, bestScore = d, score
                end
            end
        end

        if not found then return nil end

        local container = found
        while container.Parent and container.Parent:IsA("GuiObject") do
            if mentionsOther(container.Parent) then break end
            container = container.Parent
        end

        return found, container
    end

    -- el objeto que realmente se puede pulsar
    local function pressTarget()
        if not slashRaw then return nil end
        if slashRaw:IsA("GuiButton") then return slashRaw end

        local inside = slashRaw:FindFirstChildWhichIsA("GuiButton", true)
        if inside then return inside end

        if slashContainer then
            if slashContainer:IsA("GuiButton") then return slashContainer end
            local near = slashContainer:FindFirstChildWhichIsA("GuiButton", true)
            if near then return near end
        end

        return slashRaw
    end

    -- textos dentro del boton (ahi sale el numero del cooldown)
    local function buildCooldownLabels()
        cooldownLabels = {}
        lastBuild = os.clock()

        if not slashContainer then return end

        local function add(item)
            if (item:IsA("TextLabel") or item:IsA("TextButton")) and string.lower(item.Text) ~= "slash" then
                cooldownLabels[#cooldownLabels + 1] = item
            end
        end

        add(slashContainer)
        for _, d in ipairs(slashContainer:GetDescendants()) do
            add(d)
        end

        dbg("textos dentro del Slash:", #cooldownLabels)
    end

    -- segundos de cooldown si hay uno visible (solo cuenta un numero, con "s" opcional)
    local function cooldownLeft()
        local now = os.clock()
        local value = nil

        for _, label in ipairs(cooldownLabels) do
            if label.Parent and label.Visible and label.TextTransparency < 1 then
                local text = string.lower((string.gsub(label.Text, "%s", "")))
                local n = tonumber(string.match(text, "^(%d+%.?%d*)s?$") or "")
                if n and n > 0 and n <= 120 then
                    value = n
                    break
                end
            end
        end

        if not value then
            lastValue = nil
            return nil
        end

        if value ~= lastValue then
            lastValue = value
            lastChange = now
        end

        -- un numero que no baja en 3 s no es un cooldown
        if now - lastChange > 3 then
            return nil
        end

        return value
    end

    local function refreshSlash()
        lastFind = os.clock()

        local raw, container = findSlashButton()
        if raw and container ~= slashContainer then
            slashRaw, slashContainer = raw, container
            lastValue = nil
            buildCooldownLabels()
            dbg("Slash:", raw:GetFullName(), "| contenedor:", container:GetFullName())
        end
    end

    --==================================================
    -- PULSAR EL BOTON (senales de UI locales)
    --==================================================

    local function fireSignal(button, name)
        local fired = 0
        pcall(function()
            local signal = button[name]
            if getconnections then
                for _, connection in ipairs(getconnections(signal)) do
                    pcall(connection.Fire, connection)
                    fired += 1
                end
            elseif firesignal then
                firesignal(signal)
                fired += 1
            end
        end)
        return fired
    end

    local function pressButton(button)
        if fireSignal(button, "Activated") > 0 then return end
        if fireSignal(button, "MouseButton1Click") > 0 then return end
        if fireSignal(button, "MouseButton1Down") > 0 then
            fireSignal(button, "MouseButton1Up")
            return
        end

        -- respaldo: toque/clic simulado
        pcall(function()
            local vim = game:GetService("VirtualInputManager")
            local inset = GuiService:GetGuiInset()
            local pos = button.AbsolutePosition + button.AbsoluteSize / 2
            local x, y = pos.X, pos.Y + inset.Y

            if UserInputService.TouchEnabled then
                vim:SendTouchEvent(1, 0, x, y)
                vim:SendTouchEvent(1, 2, x, y)
            else
                vim:SendMouseButtonEvent(x, y, 0, true, game, 0)
                vim:SendMouseButtonEvent(x, y, 0, false, game, 0)
            end
        end)
    end

    --==================================================
    -- AUTO SLASH
    --==================================================

    local pollConn = nil
    local lastPress = 0
    local wasPlaying, roundStart = false, 0
    local warnedMissing = false

    local function poll()
        local now = os.clock()

        -- cuando empieza una partida nueva, se reinicia el aviso
        local playing = inRound()
        if playing and not wasPlaying then
            roundStart = now
            warnedMissing = false
        end
        wasPlaying = playing

        if (not slashRaw or not slashRaw.Parent) and now - lastFind > 1.5 then
            slashRaw, slashContainer = nil, nil
            refreshSlash()
        end

        -- el aviso solo sale si ya estas en partida, vivo, y llevas unos segundos sin que aparezca el boton
        if playing and not slashRaw and not warnedMissing and now - roundStart > 6 then
            warnedMissing = true
            notify("No encontre el boton de Slash. ¿Estas jugando Shedletsky?")
        end

        if not playing or not slashRaw then return end

        if #cooldownLabels == 0 and now - lastBuild > 3 then
            buildCooldownLabels()
        end

        local character = LocalPlayer.Character
        local root = character and character:FindFirstChild("HumanoidRootPart")
        if not root then return end

        local killer, distance = nearestKiller(root)
        if not killer or distance > Config.Distance then return end

        if now - lastPress < Config.PressGuard then return end

        -- con el Slash en cooldown no se pulsa
        if cooldownLeft() then return end

        local target = pressTarget()
        if not target then return end

        lastPress = now
        dbg("AUTO SLASH ->", killer.Name, string.format("a %.1f studs", distance))

        task.spawn(function()
            pcall(pressButton, target)
        end)
    end

    local function setEnabled(value)
        State.Enabled = value

        if pollConn then
            pollConn:Disconnect()
            pollConn = nil
        end

        if value then
            warnedMissing = false
            wasPlaying = false
            slashRaw, slashContainer = nil, nil
            refreshSlash()

            pollConn = RunService.Heartbeat:Connect(function()
                pcall(poll)
            end)
        end
    end

    --==================================================
    -- UI
    --==================================================

    Main:AddToggle("AutoSlash", {
        Text = "Auto Slash",
        Tooltip = "Presses Slash automatically when a killer gets within the distance below.",
        Default = false,
        Callback = function(Value)
            setEnabled(Value)
        end,
    })

    Main:AddSlider("AutoSlashDistance", {
        Text = "Distance",
        Default = Config.Distance,
        Min = 3,
        Max = 30,
        Rounding = 1,
        Suffix = " studs",
        Callback = function(Value)
            Config.Distance = Value
        end,
    })

    Main:AddToggle("AutoSlashDebug", {
        Text = "Debug",
        Tooltip = "Prints when Auto Slash presses the button to the console.",
        Default = false,
        Callback = function(Value)
            Config.Debug = Value
        end,
    })

    pcall(function()
        Library:OnUnload(function()
            setEnabled(false)
        end)
    end)
end)

if not ok then
    warn("NIGHTFALL HUB: " .. tostring(err))
end
