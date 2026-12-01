
--==================================================
-- PEGASUS HUB V12.0
-- Generic Voice Game
--==================================================

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local VirtualInputManager = game:GetService("VirtualInputManager")
local VirtualUser = game:GetService("VirtualUser")
local GuiService = game:GetService("GuiService")
local RunService = game:GetService("RunService")

local Player = Players.LocalPlayer
local PlayerGui = Player:WaitForChild("PlayerGui")
local lifecycle = {active = true, connections = {}, started = os.clock()}
local function connect(signal, callback)
    local c = signal:Connect(function(...)
        if lifecycle.active then callback(...) end
    end)
    table.insert(lifecycle.connections, c)
    return c
end


local Pesca = assert(ReplicatedStorage:WaitForChild("Pesca", 10), "Pesca unavailable")
local Pedido = assert(Pesca:WaitForChild("Pedido", 10), "Pedido unavailable")
local Evento = assert(Pesca:WaitForChild("Evento", 10), "Evento unavailable")
local Config = require(assert(Pesca:WaitForChild("Config", 10), "Config unavailable"))

--==================================================
-- CONFIGURACOES
--==================================================

local TEMPO_CARGA = 1.05
local TEMPO_ENTRE_PESCAS = 2
local TEMPO_FISGADA = 0.12
local TEMPO_RESULTADO = 5

local ANTECIPACAO_PEIXE = 0.08
local ANTECIPACAO_BARRA = 0.25
local SUAVIZACAO = 8
local ZONA_MORTA = 6
local INTERVALO_CONTROLE = 0.05
local INTERVALO_MOUSE = 0.08

--==================================================
-- TELEPORT LOCATIONS
-- Adicione novos locais nesta tabela
--==================================================

local Locations = {
    {
        Nome = "Top of Spiral Staircase",
        Posicao = Vector3.new(170, 5100, 5)
    },
    { Nome = "Lake", Posicao = Vector3.new(85.7377472, 3.1899991, 52.333786), Orientacao = CFrame.new(85.7377472, 3.1899991, 52.333786, -0.996407866, -7.94384434e-08, 0.0846837088, -8.35050216e-08, 1, -4.44786821e-08, -0.0846837088, -5.13904261e-08, -0.996407866) },
}

--==================================================
-- ESTADOS
--==================================================

local fishingLocation = nil
local ligado = false
local estado = "livre"
local mousePressionado = false

local ultimaPesca = 0
local inicioCaptura = 0
local fimResultado = 0
local ultimoControle = 0
local ultimaMudancaMouse = 0

local ultimoPeixeY = nil
local ultimaBarraY = nil
local velocidadePeixe = 0
local velocidadeBarra = 0

local antiAFK = false
local flyAtivo = false
local speedAtivo = false

local flySpeed = 50
local walkSpeed = 32

local jogadorSelecionado = nil
local flyVelocity = nil
local flyGyro = nil
local velocidadeOriginal = nil

local autoSell = false
local vendendo = false
local vendaManual = false
local cestoAtual = nil
local vendas = 0
local totalVendido = 0
local statusVenda = "Waiting for inventory check"
local proximaConsulta = 0
local autoTreasure = false
local bauCompleto = false
local buscandoBau = false
local bausCapturados = 0
local ultimoAlvo = nil
local peixesCapturados = 0
local eventosAFK = 0

--==================================================
-- CONTROLE DO MOUSE
--==================================================

local function mouse(down)
    if mousePressionado == down then
        return
    end

    local camera = workspace.CurrentCamera
    if not camera then return end

    local viewport = camera.ViewportSize

    VirtualInputManager:SendMouseButtonEvent(
        viewport.X / 2,
        viewport.Y / 2,
        0,
        down,
        game,
        0
    )

    mousePressionado = down
    ultimaMudancaMouse = os.clock()
end

local function clique()
    if vendendo or not ligado then return end

    mouse(false)
    mouse(true)

    task.wait(TEMPO_FISGADA)

    if estado == "fisgando" then
        mouse(false)
    end
end

local function resetarControle()
    ultimoAlvo = nil
    buscandoBau = false
    ultimoPeixeY = nil
    ultimaBarraY = nil

    velocidadePeixe = 0
    velocidadeBarra = 0

    ultimoControle = 0

    mouse(false)
end

--==================================================
-- DETECTAR VARA
--==================================================

local function pegarVara()
    local character = Player.Character

    if not character then
        return nil
    end

    for _, objeto in ipairs(character:GetChildren()) do
        if objeto:IsA("Tool")
            and objeto:GetAttribute("VaraId") ~= nil then

            return objeto
        end
    end

    return nil
end

--==================================================
-- INTERFACE ORIGINAL DA PESCA
--==================================================

local function obterHUD()
    return PlayerGui:FindFirstChild("PescaHUD")
end

local function obterCaptura()
    local hud = obterHUD()

    if not hud then return nil end

    local captura = hud:FindFirstChild("Captura", true)

    if captura and captura:IsA("GuiObject") then
        if captura.Visible and hud.Enabled then
            return captura
        end
    end

    return nil
end

local function encontrarElementos()
    local captura = obterCaptura()
    if not captura then return end
    local peixe, bau, barra, progresso
    for _, obj in ipairs(captura:GetDescendants()) do
        if obj:IsA("ImageLabel") then
            if obj.Image == Config.ICONES.peixe and obj.Parent:IsA("GuiObject")
                and obj.Parent.Visible and obj.Parent.ZIndex == 4 then peixe = obj.Parent end
            if obj.Image == Config.ICONES.bau and obj.Parent:IsA("GuiObject")
                and obj.Parent.Visible then bau = obj.Parent end
        end
    end
    if not peixe then return end
    local campo = peixe.Parent
    for _, obj in ipairs(campo:GetChildren()) do
        if obj:IsA("Frame") and obj.ZIndex == 2 and obj.AnchorPoint.Y == 1
            and obj.Size.X.Scale == 1 and obj.Size.Y.Scale > 0 then
            barra = obj
            break
        end
    end
    for _, obj in ipairs(captura:GetDescendants()) do
        if obj:IsA("Frame") and obj.Size.X.Offset == 16 and obj.Size.Y.Offset == 324 then
            for _, filho in ipairs(obj:GetChildren()) do
                if filho:IsA("Frame") and filho.AnchorPoint.Y == 1 and filho.Size.X.Scale == 1 then
                    progresso = filho.Size.Y.Scale
                    break
                end
            end
        end
    end
    if bau and bau.Visible then
        local escala = bau:FindFirstChildOfClass("UIScale")
        if escala and escala.Scale < 0.98 and os.clock() - inicioCaptura > 0.7 then
            bauCompleto = true
        end
    else
        bau = nil
    end
    return peixe, barra, bau, progresso
end

--==================================================
-- CONTROLADOR DE CAPTURA V4
--==================================================

local function controlarLuta()
    local agora = os.clock()
    local dt = agora - ultimoControle

    if dt < INTERVALO_CONTROLE then
        return
    end

    ultimoControle = agora

    local peixe, barra, bau, progresso = encontrarElementos()

    if not peixe or not barra then
        resetarControle()
        ultimoControle = agora
        return
    end

    local peixeCentro = peixe.AbsolutePosition.Y + peixe.AbsoluteSize.Y / 2
    local alvo = peixe
    buscandoBau = false
    if autoTreasure and bau and not bauCompleto then
        local bauCentro = bau.AbsolutePosition.Y + bau.AbsoluteSize.Y / 2
        local juntos = math.abs(bauCentro - peixeCentro) < barra.AbsoluteSize.Y * 0.85
        if juntos or (progresso and progresso >= (ultimoAlvo == bau and 0.28 or 0.68)) then
            alvo = bau
            buscandoBau = true
        end
    end
    local peixeY = alvo.AbsolutePosition.Y + alvo.AbsoluteSize.Y / 2
    if buscandoBau and math.abs(peixeY - peixeCentro) < barra.AbsoluteSize.Y * 0.85 then
        peixeY = (peixeY + peixeCentro) / 2
    end
    if ultimoAlvo ~= alvo then
        ultimoAlvo = alvo
        ultimoPeixeY = nil
    end

    local barraY = barra.AbsolutePosition.Y
        + barra.AbsoluteSize.Y / 2

    if not ultimoPeixeY
        or not ultimaBarraY
        or dt > 0.5 then

        ultimoPeixeY = peixeY
        ultimaBarraY = barraY

        velocidadePeixe = 0
        velocidadeBarra = 0

        return
    end

    local alpha = math.clamp(
        dt * SUAVIZACAO,
        0,
        1
    )

    local novaVelPeixe =
        (peixeY - ultimoPeixeY) / dt

    local novaVelBarra =
        (barraY - ultimaBarraY) / dt

    velocidadePeixe = velocidadePeixe
        + (novaVelPeixe - velocidadePeixe) * alpha

    velocidadeBarra = velocidadeBarra
        + (novaVelBarra - velocidadeBarra) * alpha

    ultimoPeixeY = peixeY
    ultimaBarraY = barraY

    local peixePrevisto = peixeY + math.clamp(
        velocidadePeixe * ANTECIPACAO_PEIXE,
        -20,
        20
    )

    local barraPrevista = barraY + math.clamp(
        velocidadeBarra * ANTECIPACAO_BARRA,
        -65,
        65
    )

    local erro = peixePrevisto - barraPrevista

    if agora - ultimaMudancaMouse < INTERVALO_MOUSE then
        return
    end

    if erro < -ZONA_MORTA then

        mouse(true)

    elseif erro > ZONA_MORTA then

        mouse(false)

    else

        local velocidadeRelativa =
            velocidadeBarra - velocidadePeixe

        if velocidadeRelativa < -25 then
            mouse(false)

        elseif velocidadeRelativa > 25 then
            mouse(true)
        end
    end
end

--==================================================
-- LANCAMENTO AUTOMATICO
--==================================================

local function lancar()
    if vendendo or not ligado or estado ~= "livre" then
        return
    end

    if not pegarVara() then
        return
    end

    estado = "carregando"
    ultimaPesca = os.clock()

    mouse(true)

    task.wait(TEMPO_CARGA)

    if not ligado or not pegarVara() then
        mouse(false)
        estado = "livre"
        return
    end

    estado = "espera"

    mouse(false)
end

--==================================================
-- EVENTOS DA PESCA
--==================================================

connect(Evento.OnClientEvent, function(acao, dados)
    if not ligado then return end

    if acao == "Mordida" then

        if estado == "espera"
            or estado == "lancando" then

            estado = "fisgando"
            inicioCaptura = os.clock()

            task.spawn(clique)
        end

    elseif acao == "Luta" then

        bauCompleto = false

        resetarControle()

        estado = "luta"
        inicioCaptura = os.clock()

    elseif acao == "Pegou" then

        resetarControle()

        peixesCapturados += 1
        if bauCompleto then bausCapturados += 1 end
        bauCompleto = false

        estado = "mostrando"
        fimResultado = os.clock() + TEMPO_RESULTADO

    elseif acao == "Escapou" then
        bauCompleto = false

        resetarControle()
        estado = "espera"

    elseif acao == "Parou" then

        resetarControle()

        if estado ~= "mostrando" then
            estado = "livre"
            ultimaPesca = os.clock()
        end
    end
end)

--==================================================
-- ANTI AFK INDEPENDENTE
--==================================================

local ultimoAFK = 0
local statusAFK = "Waiting"
local function executarAFK()
    if not antiAFK or vendendo or mousePressionado or UserInputService:GetFocusedTextBox() then return end
    if os.clock() - ultimoAFK < 60 then return end
    ultimoAFK = os.clock()
    local ok, erro = pcall(function()
        VirtualUser:CaptureController()
        VirtualUser:ClickButton2(Vector2.new(0, 0))
    end)
    if not ok then
        ok, erro = pcall(function()
            local camera = workspace.CurrentCamera
            local pos = camera.ViewportSize / 2
            VirtualInputManager:SendMouseButtonEvent(pos.X, pos.Y, 1, true, game, 0)
            VirtualInputManager:SendMouseButtonEvent(pos.X, pos.Y, 1, false, game, 0)
        end)
    end
    if ok then
        eventosAFK += 1
        statusAFK = "Input sent"
    else
        statusAFK = "Failed (see console)"
        warn("[PEGASUS] Anti-AFK: " .. tostring(erro))
    end
end
connect(Player.Idled, executarAFK)
task.spawn(function()
    while lifecycle.active do
        task.wait(5)
        if lifecycle.active then executarAFK() end
    end
end)

--==================================================
-- PERSONAGEM
--==================================================

local function obterPersonagem()
    local char = Player.Character

    if not char then
        return nil, nil, nil
    end

    return char,
        char:FindFirstChildOfClass("Humanoid"),
        char:FindFirstChild("HumanoidRootPart")
end

-- AUTO SELL: consulta e venda pelo fluxo identificado em PescaTelas
local consultandoCesto = false
local function consultarCesto(tentativas)
    if consultandoCesto then error("Basket check already running") end
    consultandoCesto = true
    local ok, dados = pcall(function()
        for i = 1, tentativas or 1 do
            local sucesso, resposta = pcall(function() return Pedido:InvokeServer("Dados") end)
            if sucesso and type(resposta) == "table" and type(resposta.peixes) == "table" then
                return resposta
            end
            if i < (tentativas or 1) then task.wait(0.6) end
        end
        error("Basket data unavailable")
    end)
    consultandoCesto = false
    if not ok then error(dados) end
    cestoAtual = #dados.peixes
    return cestoAtual, dados
end

local function visivel(obj)
    while obj and obj ~= PlayerGui do
        if obj:IsA("GuiObject") and not obj.Visible then return false end
        if obj:IsA("ScreenGui") and not obj.Enabled then return false end
        obj = obj.Parent
    end
    return obj == PlayerGui
end
local function mensagemVenda(prefixo)
    local tela = PlayerGui:FindFirstChild("PescaTelas")
    if not tela then return nil end
    for _, obj in ipairs(tela:GetDescendants()) do
        if obj:IsA("TextLabel") and visivel(obj) and obj.Text:sub(1, #prefixo) == prefixo then
            return obj.Text
        end
    end
end
local function botaoVendaVisivel(texto)
    local tela = PlayerGui:FindFirstChild("PescaTelas")
    if not tela then return nil end
    local ordem = texto == "Vender o inventário de peixes" and 2 or (texto == "Vender tudo" and 1 or nil)
    for _, obj in ipairs(tela:GetDescendants()) do
        if obj:IsA("TextButton") and visivel(obj) and obj.Interactable and obj.AbsoluteSize.X > 0 and (not ordem or obj.LayoutOrder == ordem) then
            local rotulo = obj:FindFirstChild("_Texto")
            if obj.Text == texto or (rotulo and rotulo:IsA("TextLabel") and rotulo.Text == texto) then return obj end
        end
    end
end
local function aguardarVenda(fn, segundos, erro)
    local limite = os.clock() + segundos
    repeat
        if not vendaManual and not autoSell then error("Sale cancelled") end
        local resultado = fn()
        if resultado then return resultado end
        task.wait(0.15)
    until os.clock() >= limite
    error(erro)
end
local function clicarVenda(botao, esperado)
    if not botao or botaoVendaVisivel(esperado) ~= botao then error("Incorrect button: " .. esperado) end
    local pos = botao.AbsolutePosition + botao.AbsoluteSize / 2
    -- Hit testing uses GUI coordinates; input may use the inset-adjusted origin.
    local x, y = math.floor(pos.X + 0.5), math.floor(pos.Y + 0.5)
    local objetos = PlayerGui:GetGuiObjectsAtPosition(x, y)
    local primeiro
    for _, objeto in ipairs(objetos) do
        if objeto:IsA("GuiButton") then primeiro = objeto; break end
        local pai = objeto:FindFirstAncestorWhichIsA("GuiButton")
        if pai then primeiro = pai; break end
    end
    if primeiro ~= botao then error("Click blocked or incorrect target: " .. esperado) end
    local inset = GuiService:GetGuiInset()
    local ix = math.floor(x + inset.X + 0.5)
    local iy = math.floor(y + inset.Y + 0.5)
    print(string.format("[PEGASUS] %s | GUI %d,%d | inset %s | entrada %d,%d", esperado, x, y, tostring(inset), ix, iy))
    VirtualInputManager:SendMouseMoveEvent(ix, iy, game)
    task.wait(0.15)
    if botaoVendaVisivel(esperado) ~= botao then error("Menu changed before click") end
    VirtualInputManager:SendMouseButtonEvent(ix, iy, 0, true, game, 0)
    task.wait(0.12)
    VirtualInputManager:SendMouseButtonEvent(ix, iy, 0, false, game, 0)
end
local function cicloVenda(manual)
    vendaManual = manual == true
    local char, humanoid, root = obterPersonagem()
    local origem, hub, hubOrdem, varaSalva
    local ok, motivo = pcall(function()
        statusVenda = "Checking basket"
        aguardarVenda(function() return not consultandoCesto end, 8, "Previous check still running")
        local quantidade = consultarCesto(10)
        if quantidade == 0 then statusVenda = "Empty basket"; return end
        if not manual and quantidade < Config.MAXIMO_NO_CESTO then
            statusVenda = "Waiting for full basket"
            return
        end
        if not manual and not autoSell then return end
        if not root or not humanoid or humanoid.Health <= 0 or flyAtivo then error("Character unavailable or Fly enabled") end
        local barraca = workspace:FindFirstChild("BarracaDePesca")
        local conversa = barraca and barraca:FindFirstChild("Conversa")
        local prompt = conversa and conversa:FindFirstChildOfClass("ProximityPrompt")
        if not prompt or not conversa:IsA("BasePart") then error("Juca prompt not found") end
        origem = root.CFrame
        resetarControle()
        varaSalva = pegarVara()
        if varaSalva then
            statusVenda = "Unequipping rod"
            humanoid:UnequipTools()
            aguardarVenda(function()
                return Player.Character == char and not pegarVara()
            end, 4, "Could not unequip rod")
            task.wait(0.5)
        end
        statusVenda = "Going to Juca"
        root.AssemblyLinearVelocity = Vector3.zero
        root.AssemblyAngularVelocity = Vector3.zero
        root.CFrame = conversa.CFrame * CFrame.new(0, 0, -4) + Vector3.new(0, 2, 0)
        task.wait(1.5)
        aguardarVenda(function()
            return Player.Character == char and humanoid.Health > 0 and (root.Position-conversa.Position).Magnitude <= prompt.MaxActivationDistance
        end, 4, "Out of Juca range")
        statusVenda = "Starting conversation"
        if not botaoVendaVisivel("Vender o inventário de peixes") then
            aguardarVenda(function() return prompt.Enabled end, 3, "Prompt disabled")
            VirtualInputManager:SendKeyEvent(true, prompt.KeyboardKeyCode, false, game)
            task.wait(math.max(0.2, prompt.HoldDuration + 0.15))
            VirtualInputManager:SendKeyEvent(false, prompt.KeyboardKeyCode, false, game)
        end
        local opcao = aguardarVenda(function() return botaoVendaVisivel("Vender o inventário de peixes") end, 8, "Juca menu did not open")
        hub = PlayerGui:FindFirstChild("PEGASUS_HUB")
        if hub then hubOrdem = hub.DisplayOrder; hub.DisplayOrder = 11 end
        task.wait(0.25)
        statusVenda = "Requesting offer"
        clicarVenda(opcao, "Vender o inventário de peixes")
        local confirmar = aguardarVenda(function()
            local b = botaoVendaVisivel("Vender tudo")
            if b and botaoVendaVisivel("Agora não") and not botaoVendaVisivel("Vender o inventário de peixes") then
                return b
            end
        end, 8, "Offer did not appear")
        statusVenda = "Waiting for confirmation"
        task.wait(0.8)
        if botaoVendaVisivel("Vender tudo") ~= confirmar or not botaoVendaVisivel("Agora não") then
            error("Confirmation menu changed")
        end
        statusVenda = "Confirming sale"
        clicarVenda(confirmar, "Vender tudo")
        statusVenda = "Checking balance and basket"
        local mensagem = aguardarVenda(function()
            return mensagemVenda("Negócio fechado!")
        end, 15, "Sale not confirmed by Juca")
        local valor = mensagem:match("Aqui estão ([%d%.]+) moedas")
        vendas += 1
        if valor then totalVendido += tonumber((valor:gsub("%.", ""))) or 0 end
        cestoAtual = nil
        local confirmado, restante = pcall(consultarCesto, 5)
        if not confirmado then
            warn("[PEGASUS] Sale confirmed; waiting for basket update")
        elseif restante ~= 0 then
            warn("[PEGASUS] Sale confirmed; basket still reports " .. tostring(restante))
        end
        local fechar = botaoVendaVisivel("Tchau!")
        if fechar then
            local fechou, erroFechar = pcall(clicarVenda, fechar, "Tchau!")
            if not fechou then warn("[PEGASUS] Sale completed; failed to close: " .. tostring(erroFechar)) end
        end
        statusVenda = "Sale completed"
    end)
    if not ok then
        statusVenda = "Error: " .. tostring(motivo)
        warn("[PEGASUS] " .. statusVenda)
        task.wait(5)
    end
    if hub and hub.Parent and hubOrdem then hub.DisplayOrder = hubOrdem end
    if origem and Player.Character == char and root.Parent and humanoid.Health > 0 then
        root.AssemblyLinearVelocity = Vector3.zero
        root.AssemblyAngularVelocity = Vector3.zero
        root.CFrame = origem
    end
    if varaSalva and Player.Character == char and humanoid and humanoid.Health > 0 then
        local restaurou, erroVara = pcall(function()
            local mochila = Player:FindFirstChildOfClass("Backpack")
            if varaSalva.Parent == char then return end
            if not mochila or varaSalva.Parent ~= mochila then error("Original rod unavailable") end
            humanoid:EquipTool(varaSalva)
            task.wait(0.5)
            if varaSalva.Parent ~= char then error("Rod not re-equipped") end
        end)
        if not restaurou then
            warn("[PEGASUS] Failed to re-equip: " .. tostring(erroVara))
            if ok then statusVenda = statusVenda .. " | Re-equip the rod" end
        end
    end
    if not ok then
        statusVenda = "Error: " .. tostring(motivo)
        warn("[PEGASUS] " .. statusVenda)
    end
    proximaConsulta = os.clock() + (ok and 2 or 30)
    ultimaPesca = os.clock() - TEMPO_ENTRE_PESCAS
    estado = "livre"
    vendaManual = false
    vendendo = false
end

--==================================================
-- TELEPORTAR ATE PLAYER
--==================================================

local function teleportarPlayer()
    if not jogadorSelecionado then
        return
    end

    if jogadorSelecionado.Parent ~= Players then
        jogadorSelecionado = nil
        return
    end

    local _, _, root = obterPersonagem()
    local alvo = jogadorSelecionado.Character

    if not root or not alvo then
        return
    end

    local alvoRoot = alvo:FindFirstChild(
        "HumanoidRootPart"
    )

    if alvoRoot then

        root.AssemblyLinearVelocity = Vector3.zero
        root.AssemblyAngularVelocity = Vector3.zero

        root.CFrame = alvoRoot.CFrame
            * CFrame.new(0, 0, 4)
    end
end

--==================================================
-- TELEPORTAR ATE LOCAL
--==================================================

local function teleportarLocation(posicao, orientacao)
    local _, _, root = obterPersonagem()

    if not root then
        return
    end

    root.AssemblyLinearVelocity = Vector3.zero
    root.AssemblyAngularVelocity = Vector3.zero

    root.CFrame = orientacao or CFrame.new(posicao)
end

--==================================================
-- FLY
--==================================================

local function pararFly()
    flyAtivo = false

    if flyVelocity then
        flyVelocity:Destroy()
        flyVelocity = nil
    end

    if flyGyro then
        flyGyro:Destroy()
        flyGyro = nil
    end

    local _, humanoid = obterPersonagem()

    if humanoid then
        humanoid.PlatformStand = false
        humanoid.AutoRotate = true
    end
end

local function iniciarFly()
    local _, humanoid, root = obterPersonagem()

    if not humanoid or not root then
        return
    end

    pararFly()

    flyAtivo = true

    humanoid.PlatformStand = true
    humanoid.AutoRotate = false

    flyVelocity = Instance.new("BodyVelocity")
    flyVelocity.MaxForce = Vector3.new(1e6, 1e6, 1e6)
    flyVelocity.Velocity = Vector3.zero
    flyVelocity.Parent = root

    flyGyro = Instance.new("BodyGyro")
    flyGyro.MaxTorque = Vector3.new(1e6, 1e6, 1e6)
    flyGyro.P = 10000
    flyGyro.CFrame = root.CFrame
    flyGyro.Parent = root
end

connect(RunService.RenderStepped, function()
    if not flyAtivo then
        return
    end

    if not flyVelocity or not flyVelocity.Parent then
        pararFly()
        return
    end

    local camera = workspace.CurrentCamera

    if not camera then return end

    local direcao = Vector3.zero

    if not UserInputService:GetFocusedTextBox() then

        if UserInputService:IsKeyDown(Enum.KeyCode.W) then
            direcao += camera.CFrame.LookVector
        end

        if UserInputService:IsKeyDown(Enum.KeyCode.S) then
            direcao -= camera.CFrame.LookVector
        end

        if UserInputService:IsKeyDown(Enum.KeyCode.D) then
            direcao += camera.CFrame.RightVector
        end

        if UserInputService:IsKeyDown(Enum.KeyCode.A) then
            direcao -= camera.CFrame.RightVector
        end

        if UserInputService:IsKeyDown(Enum.KeyCode.Space) then
            direcao += Vector3.new(0, 1, 0)
        end

        if UserInputService:IsKeyDown(
            Enum.KeyCode.LeftControl
        ) then

            direcao -= Vector3.new(0, 1, 0)
        end
    end

    if direcao.Magnitude > 0 then
        direcao = direcao.Unit
    end

    flyVelocity.Velocity = direcao * flySpeed
    flyGyro.CFrame = camera.CFrame
end)

--==================================================
-- WALK SPEED
--==================================================

local function aplicarSpeed()
    local _, humanoid = obterPersonagem()

    if not humanoid then
        return
    end

    if speedAtivo then

        if velocidadeOriginal == nil then
            velocidadeOriginal = humanoid.WalkSpeed
        end

        humanoid.WalkSpeed = walkSpeed

    elseif velocidadeOriginal ~= nil then

        humanoid.WalkSpeed = velocidadeOriginal
        velocidadeOriginal = nil
    end
end

--==================================================
-- RESPAWN
--==================================================

connect(Player.CharacterAdded, function()
    pararFly()
    resetarControle()

    estado = "livre"
    velocidadeOriginal = nil

    task.wait(1)

    aplicarSpeed()
end)

--==================================================
-- TEMA DA INTERFACE
--==================================================

local CORES = {
    fundo = Color3.fromRGB(17, 15, 26),
    painel = Color3.fromRGB(27, 23, 40),
    botao = Color3.fromRGB(39, 33, 57),
    roxo = Color3.fromRGB(139, 92, 246),
    claro = Color3.fromRGB(196, 170, 255),
    texto = Color3.fromRGB(245, 242, 255),
    cinza = Color3.fromRGB(155, 148, 175),
    verde = Color3.fromRGB(35, 135, 85),
    vermelho = Color3.fromRGB(120, 45, 65)
}

--==================================================
-- REMOVER INTERFACES ANTIGAS
--==================================================

for _, nome in ipairs({
    "PEGASUS_HUB",
    "BLUE_HUB",
    "AFK_PESCA_V4"
}) do

    local antigo = PlayerGui:FindFirstChild(nome)

    if antigo then
        antigo:Destroy()
    end
end

--==================================================
-- INTERFACE PRINCIPAL
--==================================================

local gui = Instance.new("ScreenGui")
gui.Name = "PEGASUS_HUB"
gui.ResetOnSpawn = false
gui.DisplayOrder = 100
gui.Parent = PlayerGui

local function arredondar(objeto, tamanho)
    local corner = Instance.new("UICorner")
    corner.CornerRadius = UDim.new(0, tamanho or 8)
    corner.Parent = objeto
end

local principal = Instance.new("Frame")
principal.Size = UDim2.fromOffset(540, 390)
principal.Position = UDim2.new(0.5, -270, 0.5, -195)
principal.BackgroundColor3 = CORES.fundo
principal.BorderSizePixel = 0
principal.Active = true
principal.ClipsDescendants = true
principal.Parent = gui

arredondar(principal, 12)

local borda = Instance.new("UIStroke")
borda.Color = CORES.roxo
borda.Thickness = 1
borda.Transparency = 0.3
borda.Parent = principal

--==================================================
-- CABECALHO
--==================================================

local cabecalho = Instance.new("Frame")
cabecalho.Size = UDim2.new(1, 0, 0, 70)
cabecalho.BackgroundColor3 = CORES.painel
cabecalho.BorderSizePixel = 0
cabecalho.Active = true
cabecalho.Parent = principal

local nomeHub = Instance.new("TextLabel")
nomeHub.Size = UDim2.new(1, -70, 0, 32)
nomeHub.Position = UDim2.fromOffset(16, 5)
nomeHub.BackgroundTransparency = 1
nomeHub.Text = "PEGASUS HUB"
nomeHub.TextColor3 = CORES.claro
nomeHub.Font = Enum.Font.GothamBold
nomeHub.TextSize = 23
nomeHub.TextXAlignment = Enum.TextXAlignment.Left
nomeHub.Parent = cabecalho

local subtitulo = Instance.new("TextLabel")
subtitulo.Size = UDim2.new(1, -70, 0, 22)
subtitulo.Position = UDim2.fromOffset(17, 36)
subtitulo.BackgroundTransparency = 1
subtitulo.Text = "Generic Voice Game"
subtitulo.TextColor3 = CORES.cinza
subtitulo.Font = Enum.Font.Gotham
subtitulo.TextSize = 13
subtitulo.TextXAlignment = Enum.TextXAlignment.Left
subtitulo.Parent = cabecalho

local linha = Instance.new("Frame")
linha.Size = UDim2.new(1, 0, 0, 2)
linha.Position = UDim2.new(0, 0, 1, -2)
linha.BackgroundColor3 = CORES.roxo
linha.BorderSizePixel = 0
linha.Parent = cabecalho

--==================================================
-- MENU LATERAL
--==================================================

local menu = Instance.new("ScrollingFrame")
menu.AutomaticCanvasSize = Enum.AutomaticSize.Y
menu.CanvasSize = UDim2.new()
menu.ScrollBarThickness = 3
menu.Position = UDim2.fromOffset(0, 70)
menu.Size = UDim2.new(0, 155, 1, -100)
menu.BackgroundColor3 = CORES.painel
menu.BorderSizePixel = 0
menu.Parent = principal

local menuPadding = Instance.new("UIPadding")
menuPadding.PaddingTop = UDim.new(0, 12)
menuPadding.PaddingLeft = UDim.new(0, 8)
menuPadding.PaddingRight = UDim.new(0, 8)
menuPadding.Parent = menu

local menuLayout = Instance.new("UIListLayout")
menuLayout.Padding = UDim.new(0, 7)
menuLayout.SortOrder = Enum.SortOrder.LayoutOrder
menuLayout.Parent = menu

--==================================================
-- AREA DAS PAGINAS
--==================================================

local area = Instance.new("Frame")
area.Position = UDim2.fromOffset(165, 80)
area.Size = UDim2.new(1, -177, 1, -120)
area.BackgroundTransparency = 1
area.Parent = principal

local paginas = {}
local botoesAbas = {}

local function selecionarAba(nome)
    for id, pagina in pairs(paginas) do
        pagina.Visible = id == nome
    end

    for id, botao in pairs(botoesAbas) do
        botao.BackgroundColor3 = id == nome
            and CORES.roxo
            or CORES.botao
    end
end

local function criarAba(nome, ordem)
    local botao = Instance.new("TextButton")
    botao.Size = UDim2.new(1, 0, 0, 38)
    botao.BackgroundColor3 = CORES.botao
    botao.TextColor3 = CORES.texto
    botao.Text = nome
    botao.Font = Enum.Font.GothamBold
    botao.TextSize = 12
    botao.LayoutOrder = ordem
    botao.Parent = menu

    arredondar(botao, 7)

    local pagina = Instance.new("ScrollingFrame")
    pagina.Size = UDim2.fromScale(1, 1)
    pagina.BackgroundTransparency = 1
    pagina.BorderSizePixel = 0
    pagina.ScrollBarThickness = 3
    pagina.ScrollBarImageColor3 = CORES.roxo
    pagina.AutomaticCanvasSize = Enum.AutomaticSize.Y
    pagina.CanvasSize = UDim2.new()
    pagina.Visible = false
    pagina.Parent = area

    local layout = Instance.new("UIListLayout")
    layout.Padding = UDim.new(0, 8)
    layout.SortOrder = Enum.SortOrder.LayoutOrder
    layout.Parent = pagina

    paginas[nome] = pagina
    botoesAbas[nome] = botao

    connect(botao.MouseButton1Click, function()
        selecionarAba(nome)
    end)

    return pagina
end

local abaGeneral = criarAba("General", 2)
local abaFishing = criarAba("Fishing", 3)
local abaPlayer = criarAba("Player", 5)
local abaLocations = criarAba("Teleport Locations", 6)
local abaPlayers = criarAba("Teleport Players", 7)

--==================================================
-- COMPONENTES DA INTERFACE
--==================================================

local ordem = 0

local function organizar(objeto, pagina)
    ordem += 1
    objeto.LayoutOrder = ordem
    objeto.Parent = pagina
end

local function titulo(pagina, texto)
    local label = Instance.new("TextLabel")
    label.Size = UDim2.new(1, -5, 0, 26)
    label.BackgroundTransparency = 1
    label.Text = texto
    label.TextColor3 = CORES.claro
    label.TextXAlignment = Enum.TextXAlignment.Left
    label.Font = Enum.Font.GothamBold
    label.TextSize = 15

    organizar(label, pagina)

    return label
end

local function descricao(pagina, texto)
    local label = Instance.new("TextLabel")
    label.Size = UDim2.new(1, -8, 0, 38)
    label.BackgroundTransparency = 1
    label.Text = texto
    label.TextWrapped = true
    label.TextColor3 = CORES.cinza
    label.TextXAlignment = Enum.TextXAlignment.Left
    label.Font = Enum.Font.Gotham
    label.TextSize = 12

    organizar(label, pagina)

    return label
end

local function criarBotao(pagina, texto, altura)
    local botao = Instance.new("TextButton")
    botao.Size = UDim2.new(1, -5, 0, altura or 38)
    botao.BackgroundColor3 = CORES.botao
    botao.TextColor3 = CORES.texto
    botao.Font = Enum.Font.GothamBold
    botao.TextSize = 13
    botao.Text = texto

    arredondar(botao, 7)
    organizar(botao, pagina)

    return botao
end

local function atualizarBotao(botao, nome, ativo)
    botao.Text = nome .. (ativo and ": ON" or ": OFF")

    botao.BackgroundColor3 = ativo
        and CORES.verde
        or CORES.vermelho
end

local function criarInput(pagina, texto, valor, callback)
    titulo(pagina, texto)

    local caixa = Instance.new("TextBox")
    caixa.Size = UDim2.new(1, -5, 0, 34)
    caixa.BackgroundColor3 = CORES.painel
    caixa.TextColor3 = CORES.texto
    caixa.Font = Enum.Font.Gotham
    caixa.TextSize = 14
    caixa.Text = tostring(valor)
    caixa.ClearTextOnFocus = false

    arredondar(caixa, 7)
    organizar(caixa, pagina)

    connect(caixa.FocusLost, function()
        local numero = tonumber(caixa.Text)

        if numero then
            valor = callback(numero)
        end

        caixa.Text = tostring(valor)
    end)

    return caixa
end

--==================================================
-- ABA GENERAL
--==================================================

titulo(abaGeneral, "General")

local botaoAFK = criarBotao(
    abaGeneral,
    "Anti-AFK: OFF"
)


connect(botaoAFK.MouseButton1Click, function()
    antiAFK = not antiAFK
    if antiAFK then ultimoAFK = os.clock() - 60 end

    atualizarBotao(
        botaoAFK,
        "Anti-AFK",
        antiAFK
    )
end)

atualizarBotao(botaoAFK, "Anti-AFK", antiAFK)

--==================================================
-- ABA FISHING
--==================================================

titulo(abaFishing, "Auto Fishing")

local botaoPesca = criarBotao(
    abaFishing,
    "Auto Fishing [K]: OFF"
)

local botaoBau = criarBotao(abaFishing, "Auto Treasure: OFF")
atualizarBotao(botaoBau, "Auto Treasure", autoTreasure)
connect(botaoBau.MouseButton1Click, function()
    autoTreasure = not autoTreasure
    if not autoTreasure then
        buscandoBau = false
        ultimoAlvo = nil
        ultimoPeixeY = nil
    end
    atualizarBotao(botaoBau, "Auto Treasure", autoTreasure)
end)
local botaoVenda = criarBotao(abaFishing, "Auto Sell: OFF")
atualizarBotao(botaoVenda, "Auto Sell", autoSell)
connect(botaoVenda.MouseButton1Click, function()
    autoSell = not autoSell
    proximaConsulta = 0
    atualizarBotao(botaoVenda, "Auto Sell", autoSell)
end)
local botaoSell = criarBotao(abaFishing, "Sell Inventory")
connect(botaoSell.MouseButton1Click, function()
    if vendendo then return end
    if ligado and estado ~= "livre" then
        vendaManual = true
        statusVenda = "Manual sale queued"
        return
    end
    vendendo = true
    task.spawn(cicloVenda, true)
end)
local botaoSalvarPesca = criarBotao(abaFishing, "Save Fishing Location")
local labelLocalPesca = titulo(abaFishing, "Fishing Location: Not Saved")
connect(botaoSalvarPesca.MouseButton1Click, function()
    if vendendo then return end
    local _, _, root = obterPersonagem()
    if not root then return end
    fishingLocation = root.CFrame
    labelLocalPesca.Text = "Fishing Location: Saved"
end)
local labelCesto = titulo(abaFishing, "Basket: --/" .. Config.MAXIMO_NO_CESTO)
local function alternarPesca()
    if vendendo then return end
    if not ligado then
        local char, humanoid, root = obterPersonagem()
        if not char or not humanoid or not root or humanoid.Health <= 0 or flyAtivo then return end
        local vara = pegarVara()
        if not vara then
            local mochila = Player:FindFirstChildOfClass("Backpack")
            if mochila then
                for _, item in ipairs(mochila:GetChildren()) do
                    if item:IsA("Tool") and item:GetAttribute("VaraId") ~= nil then vara = item; break end
                end
            end
        end
        if not vara then warn("[PEGASUS] No fishing rod found"); return end
        if fishingLocation then
            root.AssemblyLinearVelocity = Vector3.zero
            root.AssemblyAngularVelocity = Vector3.zero
            root.CFrame = fishingLocation
        end
        if vara.Parent ~= char then humanoid:EquipTool(vara) end
    end
    ligado = not ligado
    bauCompleto = false

    resetarControle()

    if ligado then

        if obterCaptura() then
            estado = "luta"
        else
            estado = "livre"
        end

        ultimaPesca = 0

    else

        estado = "livre"
    end

    atualizarBotao(
        botaoPesca,
        "Auto Fishing [K]",
        ligado
    )
end

connect(botaoPesca.MouseButton1Click, alternarPesca)

atualizarBotao(
    botaoPesca,
    "Auto Fishing [K]",
    ligado
)

local nomesEstados = {
    livre = "Preparing to fish",
    carregando = "Charging rod",
    espera = "Waiting for fish",
    fisgando = "Hooking fish",
    luta = "Catching fish",
    mostrando = "Fish caught"
}

--==================================================
-- ABA PLAYER
--==================================================

titulo(abaPlayer, "Player Utilities")

local botaoFly = criarBotao(
    abaPlayer,
    "Fly [F]: OFF"
)

local botaoSpeed = criarBotao(
    abaPlayer,
    "Walk Speed: OFF"
)

local function alternarFly()
    if flyAtivo then
        pararFly()
    else
        iniciarFly()
    end

    atualizarBotao(botaoFly, "Fly [F]", flyAtivo)
end

connect(botaoFly.MouseButton1Click, alternarFly)

connect(botaoSpeed.MouseButton1Click, function()
    speedAtivo = not speedAtivo

    aplicarSpeed()

    atualizarBotao(
        botaoSpeed,
        "Walk Speed",
        speedAtivo
    )
end)

atualizarBotao(botaoFly, "Fly [F]", false)
atualizarBotao(botaoSpeed, "Walk Speed", false)

criarInput(
    abaPlayer,
    "Fly Speed",
    flySpeed,
    function(valor)

        flySpeed = math.clamp(valor, 5, 200)
        return flySpeed
    end
)

criarInput(
    abaPlayer,
    "Walk Speed",
    walkSpeed,
    function(valor)

        walkSpeed = math.clamp(valor, 5, 100)
        aplicarSpeed()

        return walkSpeed
    end
)

-- ABA FISH VIEWER (visualizacao local)
do
    local pagina = criarAba("Fish Index", 4)
    titulo(pagina, "Fish Viewer")
    local busca = Instance.new("TextBox")
    busca.Size = UDim2.new(1,-5,0,32)
    busca.BackgroundColor3 = CORES.painel
    busca.TextColor3 = CORES.texto
    busca.PlaceholderText = "Search fish..."
    busca.Text = ""
    busca.ClearTextOnFocus = false
    busca.Font = Enum.Font.Gotham
    busca.TextSize = 13
    arredondar(busca,7)
    organizar(busca,pagina)
    local raridades = {"Todas","Comum","Incomum","Raro","Épico","Lendário","Mítico"}
    local rarityEnglish = {Todas="All", Comum="Common", Incomum="Uncommon", Raro="Rare", ["Épico"]="Epic", ["Lendário"]="Legendary", ["Mítico"]="Mythic"}
    local filtro = 1
    local filtroBotao = criarBotao(pagina,"Rarity: All",30)
    local viewerFrame = Instance.new("Frame")
    viewerFrame.Size = UDim2.new(1,-12,0,170)
    viewerFrame.BackgroundTransparency = 1
    viewerFrame.ClipsDescendants = true
    organizar(viewerFrame,pagina)
    local viewport = Instance.new("ViewportFrame")
    viewport.Size = UDim2.new(1,-12,1,-8)
    viewport.Position = UDim2.fromOffset(6,4)
    viewport.BorderSizePixel = 0
    viewport.Parent = viewerFrame
    viewport.BackgroundColor3 = CORES.painel
    viewport.Ambient = Color3.fromRGB(170,170,170)
    viewport.LightColor = Color3.new(1,1,1)
    viewport.LightDirection = Vector3.new(-1,-1,-1)
    arredondar(viewport,8)
    local controls = descricao(pagina,"Click to interact")
    controls.Size = UDim2.new(1,-8,0,52)
    local mundo = Instance.new("WorldModel",viewport)
    local camera = Instance.new("Camera",viewport)
    camera.FieldOfView = 40
    viewport.CurrentCamera = camera
    local nome = titulo(pagina,"Select a fish")
    local info = descricao(pagina,"")
    info.Size = UDim2.new(1,-8,0,76)
    local function viewerButton(symbol, position, anchor)
        local button = Instance.new("TextButton")
        button.Size = UDim2.fromOffset(30,30)
        button.Position = position
        button.AnchorPoint = anchor
        button.BackgroundColor3 = CORES.botao
        button.BackgroundTransparency = 0.15
        button.TextColor3 = CORES.texto
        button.Font = Enum.Font.GothamBold
        button.TextSize = 21
        button.Text = symbol
        button.ZIndex = viewport.ZIndex + 2
        button.Parent = viewerFrame
        button.Active = true
        arredondar(button,7)
        return button
    end
    local anterior = viewerButton("‹", UDim2.new(0,16,0.5,0), Vector2.new(0,0.5))
    local proximo = viewerButton("›", UDim2.new(1,-16,0.5,0), Vector2.new(1,0.5))
    local rotacao = true
    local girar = viewerButton("↻", UDim2.new(1,-16,0,12), Vector2.new(1,0))
    local function updateRotateIcon()
        girar.BackgroundColor3 = rotacao and CORES.roxo or CORES.botao
        girar.TextColor3 = rotacao and CORES.texto or CORES.cinza
    end
    updateRotateIcon()
    viewport.Active = true
    local pasta = Pesca:FindFirstChild("Modelos")
    local englishFish = {
        ["Tilápia"] = {"Tilapia", "Calm until it feels the hook."},
        ["Carpa"] = {"Carp", "Roots around the bottom all day."},
        ["Traíra"] = {"Wolf Fish", "Waits quietly and strikes suddenly."},
        ["Bagre-africano"] = {"African Catfish", "Also called catfish because of its whiskers."},
        ["Piranha"] = {"Piranha", "Watch your fingers."},
        ["Truta-arco-íris"] = {"Rainbow Trout", "Jumps as if the water were hot."},
        ["Peixe-dourado"] = {"Goldfish", "Someone released it from an aquarium."},
        ["Tucunaré"] = {"Peacock Bass", "The feistiest fish in the lake."},
        ["Pintado"] = {"Spotted Catfish", "Marked like a map of the river."},
        ["Pirarucu"] = {"Arapaima", "The giant of freshwater."},
        ["Lambari"] = {"Lambari", "Small, fast and always hungry."},
        ["Piaba"] = {"Piaba", "Swims in schools near the shore."},
        ["Cará"] = {"Cichlid", "Protects its young inside its mouth."},
        ["Mandi"] = {"Mandi Catfish", "Its fin spines hurt!"},
        ["Cascudo"] = {"Pleco", "Clings to rocks with its sucker mouth."},
        ["Bota Velha"] = {"Old Boot", "Someone lost a foot... or rather, a boot."},
        ["Curimbatá"] = {"Curimbata", "Swims upriver in huge schools."},
        ["Piau"] = {"Piau", "Three black spots on each side."},
        ["Jundiá"] = {"Silver Catfish", "Long whiskers and nocturnal habits."},
        ["Muçum"] = {"Swamp Eel", "Breathes air and hides in mud."},
        ["Pacu"] = {"Pacu", "Has teeth like ours."},
        ["Tigre-d'água"] = {"Water Turtle", "Basks on rocks and dives quickly."},
        ["Dourado"] = {"Golden Dorado", "King of the river: jumps and fights hard."},
        ["Matrinxã"] = {"Matrinxa", "Eats fruit that falls into the water."},
        ["Pirapitinga"] = {"Pirapitinga", "A relative of the pacu with a red chest."},
        ["Arraia"] = {"Freshwater Stingray", "Hides in sand. Watch out for the stinger!"},
        ["Sucuri"] = {"Anaconda", "Still a baby... for now."},
        ["Jaú"] = {"Jau Catfish", "Giant catfish living in deep pools."},
        ["Poraquê"] = {"Electric Eel", "It shocks! Hold tight."},
        ["Jacaré-de-papo-amarelo"] = {"Broad-snouted Caiman", "Yellow throat and plenty of patience."},
        ["Aruanã"] = {"Arowana", "Leaps out of the water to catch insects."},
        ["Piraíba"] = {"Piraiba Catfish", "The largest catfish in the river. Pulls like a boat."},
        ["Boto-cor-de-rosa"] = {"Pink River Dolphin", "They say it turns human on festive nights."},
        ["Jacaré-açu Ancião"] = {"Ancient Black Caiman", "Old, enormous and covered in scars."},
        ["Rainha do Lago"] = {"Queen of the Lake", "Carries the hook of an old story in the corner of its mouth."},
        ["Serpente da Lagoa"] = {"Lagoon Serpent", "Nobody knows where it came from. Its eyes glow in the dark."},
    }
    local catalogo, filtrados = {}, {}
    local indice, angulo, zoom, distancia = 1,0,1,5
    local elevacao = math.atan(0.18)
    local centro = Vector3.zero
    local modelo
    for _, peixe in pairs(Config.PEIXES or {}) do
        if type(peixe)=="table" and peixe.modelo then table.insert(catalogo,peixe) end
    end
    table.sort(catalogo,function(a,b) return (a.ordem or 999)<(b.ordem or 999) end)
    local function atualizarCamera()
        local raio = distancia*zoom
        local offset = Vector3.new(math.sin(angulo)*math.cos(elevacao),math.sin(elevacao),math.cos(angulo)*math.cos(elevacao))*raio
        camera.CFrame = CFrame.lookAt(centro+offset,centro)
    end
    local function resetCamera()
        angulo, elevacao, zoom, centro = math.pi/4, math.atan(0.18), 1, Vector3.zero
        atualizarCamera()
    end
    local function mostrar()
        mundo:ClearAllChildren()
        modelo = nil
        local peixe = filtrados[indice]
        if not peixe then nome.Text="No fish found"; info.Text=""; return end
        local translated = englishFish[peixe.nome]
        nome.Text = string.format("%s (%d/%d)",translated and translated[1] or peixe.nome,indice,#filtrados)
        local rar = Config.RARIDADE and Config.RARIDADE[peixe.raridade]
        nome.TextColor3 = rar and rar.cor or CORES.claro
        info.Text = string.format("%s | %s–%s cm | %s coins/kg\nEstimated max weight: %.1f kg\n%s",rarityEnglish[peixe.raridade] or peixe.raridade,tostring(peixe.min),tostring(peixe.max),tostring(peixe.precoKg),(peixe.max or 0)*(peixe.gramasPorCm or 0)/1000,translated and translated[2] or peixe.descricao or "")
        local original = pasta and pasta:FindFirstChild(peixe.modelo)
        if not original then info.Text ..= "\nModel unavailable"; return end
        local ok, erro = pcall(function()
            local copia = original:Clone()
            if not copia then error("Model cannot be cloned") end
            modelo = Instance.new("Model",mundo)
            copia.Parent = modelo
            for _, obj in ipairs(modelo:GetDescendants()) do
                if obj:IsA("LuaSourceContainer") then obj:Destroy()
                elseif obj:IsA("BasePart") then obj.Anchored=true; obj.CanCollide=false end
            end
            local cf, size = modelo:GetBoundingBox()
            modelo:PivotTo(CFrame.new(-cf.Position)*modelo:GetPivot())
            distancia = math.max(size.Magnitude,0.1)/(2*math.tan(math.rad(20)))*1.25
            resetCamera()
        end)
        if not ok then mundo:ClearAllChildren(); modelo=nil; info.Text ..= "\nPreview failed"; warn(erro) end
    end
    local function filtrar()
        filtrados={}
        local termo=busca.Text:lower()
        for _, peixe in ipairs(catalogo) do
            if (filtro==1 or peixe.raridade==raridades[filtro]) and (peixe.nome:lower():find(termo,1,true) or peixe.modelo:lower():find(termo,1,true) or (englishFish[peixe.nome] and englishFish[peixe.nome][1]:lower():find(termo,1,true))) then table.insert(filtrados,peixe) end
        end
        indice=1; mostrar()
    end
    connect(busca:GetPropertyChangedSignal("Text"), filtrar)
    connect(filtroBotao.MouseButton1Click, function() filtro=filtro%#raridades+1; filtroBotao.Text="Rarity: "..rarityEnglish[raridades[filtro]]; filtrar() end)
    connect(anterior.MouseButton1Click, function() if #filtrados>0 then indice=(indice-2)%#filtrados+1; mostrar() end end)
    connect(proximo.MouseButton1Click, function() if #filtrados>0 then indice=indice%#filtrados+1; mostrar() end end)
    connect(girar.MouseButton1Click, function() rotacao=not rotacao; updateRotateIcon() end)
    local hover, drag, lastClick, lastPosition = false, nil, 0, nil
    local focused = false
    local focusStroke = Instance.new("UIStroke", viewport)
    focusStroke.Color = CORES.roxo
    focusStroke.Thickness = 2
    focusStroke.Enabled = false
    controls.Text = "Click to interact"
    controls.Size = UDim2.new(1,-8,0,52)
    local previousScrolling = true
    local locked = false
    local connections = {}
    local function visible()
        return gui.Parent and gui.Enabled and pagina.Visible and area.Visible and principal.Visible
    end
    local function lockScroll()
        if not locked then
            previousScrolling = pagina.ScrollingEnabled
            pagina.ScrollingEnabled = false
            locked = true
        end
    end
    local function unlockScroll()
        if locked then pagina.ScrollingEnabled = previousScrolling; locked = false end
    end
    local function setFocus(value)
        focused = value
        focusStroke.Enabled = value
        controls.Text = value and "Left drag: Rotate | Right drag: Pan\nScroll: Zoom | Double-click: Reset\nClick outside or press ESC to exit" or "Click to interact"
        if value then lockScroll() else
            drag = nil; lastClick = 0; lastPosition = nil; unlockScroll()
        end
    end
    connect(viewport.MouseEnter, function() hover = true end)
    connect(viewport.MouseLeave, function() hover = false end)
    local dragPosition
    table.insert(connections, connect(UserInputService.InputBegan, function(input)
        if input.KeyCode == Enum.KeyCode.Escape then setFocus(false); return end
        if not visible() then setFocus(false); return end
        local kind = input.UserInputType
        if kind ~= Enum.UserInputType.MouseButton1 and kind ~= Enum.UserInputType.MouseButton2 then return end
        -- Use the GUI hit-test coordinate space, not a manually shifted cursor.
        local pointer = UserInputService:GetMouseLocation()
        local inset = GuiService:GetGuiInset()
        local hit = PlayerGui:GetGuiObjectsAtPosition(pointer.X-inset.X, pointer.Y-inset.Y)
        local onViewport = false
        for _, obj in ipairs(hit) do
            if obj == anterior or obj == proximo or obj == girar then
                drag = nil
                return
            end
            if obj == viewport then onViewport = true; break end
            if obj:IsA("GuiButton") then break end
        end
        if not onViewport or not modelo then setFocus(false); return end
        if not focused then
            if kind == Enum.UserInputType.MouseButton1 then setFocus(true) end
            return
        end
        if kind == Enum.UserInputType.MouseButton1 then
            local now = os.clock()
            if lastPosition and now-lastClick < 0.32 and (input.Position-lastPosition).Magnitude < 8 then
                resetCamera(); lastClick = 0; lastPosition = nil; return
            end
            lastClick, lastPosition = now, input.Position
        end
        drag = kind
        dragPosition = UserInputService:GetMouseLocation()
        lockScroll()
    end))
    table.insert(connections, connect(UserInputService.InputChanged, function(input)
        if not visible() or not modelo or not focused then return end
        if input.UserInputType == Enum.UserInputType.MouseWheel and hover then
            zoom = math.clamp(zoom*math.exp(-input.Position.Z*0.18),0.35,4)
            atualizarCamera()
        end
    end))
    table.insert(connections, connect(UserInputService.InputEnded, function(input)
        if input.UserInputType == drag then
            drag = nil
        end
    end))
    table.insert(connections, connect(UserInputService.WindowFocusReleased, function()
        hover = false; setFocus(false)
    end))
    table.insert(connections, connect(RunService.RenderStepped, function(dt)
        if not visible() then
            hover = false; setFocus(false); return
        end
        if drag then
            if not UserInputService:IsMouseButtonPressed(drag) then
                drag = nil; dragPosition = nil
            else
                local position = UserInputService:GetMouseLocation()
                local delta = position - (dragPosition or position)
                dragPosition = position
                if modelo and delta.Magnitude > 0 then
                    if drag == Enum.UserInputType.MouseButton1 then
                        angulo = (angulo-delta.X*0.009)%(2*math.pi)
                        elevacao = math.clamp(elevacao+delta.Y*0.009,-1.48,1.48)
                    else
                        local scale = 2*distancia*zoom*math.tan(math.rad(camera.FieldOfView/2))/math.max(viewport.AbsoluteSize.Y,1)
                        centro = centro + (-camera.CFrame.RightVector*delta.X+camera.CFrame.UpVector*delta.Y)*scale
                        if centro.Magnitude > distancia*3 then centro = centro.Unit*distancia*3 end
                    end
                    atualizarCamera()
                end
            end
        end
        if modelo and rotacao and not drag and not focused then
            angulo=(angulo+dt*0.65)%(2*math.pi); atualizarCamera()
        end
    end))
    gui.Destroying:Connect(function()
        setFocus(false)
        for _, connection in ipairs(connections) do connection:Disconnect() end
    end)
    filtrar()
end

--==================================================
-- ABA TELEPORT LOCATIONS
--==================================================

titulo(abaLocations, "Teleport Locations")

descricao(
    abaLocations,
    "Select a location to teleport to."
)

for _, location in ipairs(Locations) do

    local botaoLocation = criarBotao(
        abaLocations,
        location.Nome,
        42
    )

    botaoLocation.BackgroundColor3 = CORES.roxo

    connect(botaoLocation.MouseButton1Click, function()
        teleportarLocation(location.Posicao, location.Orientacao)
    end)

    descricao(
        abaLocations,
        string.format(
            "X: %g | Y: %g | Z: %g",
            location.Posicao.X,
            location.Posicao.Y,
            location.Posicao.Z
        )
    )
end

--==================================================
-- ABA TELEPORT PLAYERS
--==================================================

local tituloPlayers = titulo(
    abaPlayers,
    "Teleport Players"
)

local atualizarLista = criarBotao(
    abaPlayers,
    "Refresh Players"
)

local selecionado = descricao(
    abaPlayers,
    "No player selected"
)

local lista = Instance.new("ScrollingFrame")
lista.Size = UDim2.new(1, -5, 0, 125)
lista.BackgroundColor3 = CORES.painel
lista.BorderSizePixel = 0
lista.ScrollBarThickness = 3
lista.ScrollBarImageColor3 = CORES.roxo
lista.AutomaticCanvasSize = Enum.AutomaticSize.Y
lista.CanvasSize = UDim2.new()

arredondar(lista, 7)
organizar(lista, abaPlayers)

local listaLayout = Instance.new("UIListLayout")
listaLayout.Padding = UDim.new(0, 4)
listaLayout.Parent = lista

local function carregarPlayers()
    for _, objeto in ipairs(lista:GetChildren()) do
        if objeto:IsA("TextButton") then
            objeto:Destroy()
        end
    end

    local jogadores = Players:GetPlayers()

    table.sort(jogadores, function(a, b)
        return a.Name:lower() < b.Name:lower()
    end)

    tituloPlayers.Text =
        "Teleport Players (" .. (#jogadores - 1) .. ")"

    if jogadorSelecionado
        and jogadorSelecionado.Parent ~= Players then

        jogadorSelecionado = nil
        selecionado.Text = "No player selected"
    end

    for _, jogador in ipairs(jogadores) do
        if jogador ~= Player then

            local item = Instance.new("TextButton")
            item.Size = UDim2.new(1, -5, 0, 32)

            item.BackgroundColor3 =
                jogador == jogadorSelecionado
                and CORES.roxo
                or CORES.botao

            item.TextColor3 = CORES.texto
            item.Font = Enum.Font.Gotham
            item.TextSize = 12
            item.TextTruncate = Enum.TextTruncate.AtEnd

            item.Text = jogador.DisplayName
                .. " (@" .. jogador.Name .. ")"

            item.Parent = lista

            arredondar(item, 5)

            connect(item.MouseButton1Click, function()
                jogadorSelecionado = jogador

                selecionado.Text =
                    "Target: " .. jogador.Name

                for _, outro in ipairs(lista:GetChildren()) do
                    if outro:IsA("TextButton") then
                        outro.BackgroundColor3 = CORES.botao
                    end
                end

                item.BackgroundColor3 = CORES.roxo
            end)
        end
    end
end

local botaoTP = criarBotao(
    abaPlayers,
    "Teleport to Player"
)

botaoTP.BackgroundColor3 = CORES.roxo

connect(botaoTP.MouseButton1Click, teleportarPlayer)
connect(atualizarLista.MouseButton1Click, carregarPlayers)

connect(Players.PlayerAdded, function()
    task.defer(carregarPlayers)
end)

connect(Players.PlayerRemoving, function(jogador)
    if jogadorSelecionado == jogador then

        jogadorSelecionado = nil

        selecionado.Text =
            "No player selected"
    end

    task.delay(0.2, carregarPlayers)
end)

carregarPlayers()

--==================================================
-- RODAPE
--==================================================

local rodape = Instance.new("TextLabel")
rodape.Size = UDim2.new(1, 0, 0, 30)
rodape.Position = UDim2.new(0, 0, 1, -30)
rodape.BackgroundColor3 = CORES.painel
rodape.BorderSizePixel = 0
rodape.Text = "PEGASUS HUB V12.0 | RightShift"
rodape.TextColor3 = CORES.cinza
rodape.Font = Enum.Font.Gotham
rodape.TextSize = 11
rodape.Parent = principal

--==================================================
-- MINIMIZAR INTERFACE
--==================================================

local minimizado = false

local minimizar = Instance.new("TextButton")
minimizar.Size = UDim2.fromOffset(35, 35)
minimizar.Position = UDim2.new(1, -42, 0, 7)
minimizar.BackgroundTransparency = 1
minimizar.TextColor3 = CORES.claro
minimizar.TextSize = 24
minimizar.Text = "-"
minimizar.Parent = cabecalho

connect(minimizar.MouseButton1Click, function()
    minimizado = not minimizado

    menu.Visible = not minimizado
    area.Visible = not minimizado
    rodape.Visible = not minimizado

    principal.Size = minimizado
        and UDim2.fromOffset(540, 70)
        or UDim2.fromOffset(540, 390)

    minimizar.Text = minimizado and "+" or "-"
end)

--==================================================
-- ARRASTAR INTERFACE
--==================================================

local arrastando = false
local inicioMouse
local inicioPosicao

connect(cabecalho.InputBegan, function(input)
    if input.UserInputType == Enum.UserInputType.MouseButton1 then

        arrastando = true
        inicioMouse = input.Position
        inicioPosicao = principal.Position
    end
end)

connect(UserInputService.InputEnded, function(input)
    if input.UserInputType == Enum.UserInputType.MouseButton1 then
        arrastando = false
    end
end)

connect(UserInputService.InputChanged, function(input)
    if arrastando
        and input.UserInputType == Enum.UserInputType.MouseMovement then

        local delta = input.Position - inicioMouse

        local bounds = gui.AbsoluteSize
        local x = inicioPosicao.X.Scale*bounds.X + inicioPosicao.X.Offset + delta.X
        local y = inicioPosicao.Y.Scale*bounds.Y + inicioPosicao.Y.Offset + delta.Y
        principal.Position = UDim2.fromOffset(math.clamp(x,0,math.max(0,bounds.X-principal.AbsoluteSize.X)), math.clamp(y,0,math.max(0,bounds.Y-principal.AbsoluteSize.Y)))
    end
end)

--==================================================
-- ATALHOS
--==================================================

connect(UserInputService.InputBegan, function(input, processado)
    if processado then return end
    if UserInputService:GetFocusedTextBox() then return end

    if input.KeyCode == Enum.KeyCode.K then

        alternarPesca()

    elseif input.KeyCode == Enum.KeyCode.F then

        alternarFly()

    elseif input.KeyCode == Enum.KeyCode.RightShift then

        principal.Visible = not principal.Visible
    end
end)

--==================================================
-- ATUALIZAR INTERFACE
--==================================================

task.spawn(function()
    while gui.Parent do



        labelCesto.Text = "Basket: " .. (cestoAtual or "--") .. "/" .. Config.MAXIMO_NO_CESTO
        atualizarBotao(
            botaoFly,
            "Fly [F]",
            flyAtivo
        )

        task.wait(0.2)
    end
end)

--==================================================
-- LOOP PRINCIPAL DA PESCA
--==================================================

connect(RunService.Heartbeat, function()
    if vendendo then return end
    if vendaManual and (not ligado or estado == "livre") then
        vendendo = true
        task.spawn(cicloVenda, true)
        return
    end
    if not ligado then return end

    if not pegarVara() then

        resetarControle()
        estado = "livre"

        return
    end

    local agora = os.clock()

    if estado == "luta" then

        if not obterCaptura() and agora - inicioCaptura > 3 then
            resetarControle()
            estado = "mostrando"
            fimResultado = agora + TEMPO_RESULTADO
        else
            controlarLuta()
        end

    elseif estado == "livre" then

        if agora - ultimaPesca >= TEMPO_ENTRE_PESCAS then
            if autoSell and agora >= proximaConsulta and (cestoAtual == nil or cestoAtual >= Config.MAXIMO_NO_CESTO) then
                vendendo = true
                task.spawn(cicloVenda)
            else
                task.spawn(lancar)
            end
        end

    elseif estado == "fisgando" then

        if agora - inicioCaptura > 2 then
            mouse(false)
            estado = "espera"
        end

    elseif estado == "mostrando" then

        if agora >= fimResultado then
            estado = "livre"
            ultimaPesca = agora
        end
    end
end)

--==================================================
-- INICIALIZACAO
--==================================================

-- Atualiza o cesto independentemente do Auto Sell.
task.spawn(function()
    while gui.Parent do
        if not vendendo and not consultandoCesto then
            local ok, motivo = pcall(consultarCesto)
            if not ok then
                cestoAtual = nil
                warn("[PEGASUS] Basket check: " .. tostring(motivo))
            end
        end
        task.wait(5)
    end
end)

do
    local dashboard = criarAba("Dashboard", 1)
    titulo(dashboard, "Session Overview")
    local summary = descricao(dashboard, "")
    summary.Size = UDim2.new(1,-8,0,120)
    local settings = criarAba("Settings", 8)
    titulo(settings, "Interface Settings")
    local scale = Instance.new("UIScale", principal)
    criarInput(settings, "Interface Scale (%)", 100, function(value)
        value = math.clamp(value, 65, 150)
        scale.Scale = value / 100
        return value
    end)
    local diagnostics = criarAba("Diagnostics", 9)
    titulo(diagnostics, "Runtime Diagnostics")
    local report = descricao(diagnostics, "")
    report.Size = UDim2.new(1,-8,0,110)
    local unload = criarBotao(settings, "Unload Hub")
    connect(unload.Activated, function() gui:Destroy() end)
    gui.Destroying:Connect(function()
        lifecycle.active = false
        ligado, antiAFK, autoSell, vendaManual, autoTreasure = false, false, false, false, false
        pcall(resetarControle)
        pcall(pararFly)
        speedAtivo = false
        pcall(aplicarSpeed)
        for _, c in ipairs(lifecycle.connections) do c:Disconnect() end
        table.clear(lifecycle.connections)
    end)
    task.spawn(function()
        while lifecycle.active and gui.Parent do
            local elapsed = math.floor(os.clock()-lifecycle.started)
            summary.Text = string.format("Session: %02d:%02d:%02d\nFish caught: %d\nTreasures: %d\nSales: %d | Coins: %d\nPlace ID: %s", math.floor(elapsed/3600), math.floor(elapsed/60)%60, elapsed%60, peixesCapturados, bausCapturados, vendas, totalVendido, tostring(game.PlaceId))
            local count = 0
            for _, c in ipairs(lifecycle.connections) do if c.Connected then count += 1 end end
            report.Text = string.format("Tracked connections: %d\nFishing dependencies: loaded\nSale status: %s\nAFK status: %s", count, statusVenda, statusAFK)
            task.wait(1)
        end
    end)
end
selecionarAba("Dashboard")

print("======================================")
print("PEGASUS HUB V12.0")
print("Generic Voice Game")
print("Script carregado!")
print("K - Auto Fishing")
print("F - Fly")
print("RightShift - Interface")
print("======================================")
