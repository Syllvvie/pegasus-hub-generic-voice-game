--==================================================
-- PEGASUS HUB v12.5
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
local monitorCompra = {dados = nil, lancesSemMordida = 0, precisaIsca = false, precisaZefa = false, zefaSeIscaOk = false, detectarSemMordida = false, fatorStall = 1, semMapa = {}, copiarVara = true}

--==================================================
-- CONTROLE DO MOUSE
--==================================================

-- Ponto da tela sem nenhuma interface por cima (o hub, menus do jogo etc).
-- Testa o centro primeiro e depois pontos ao redor. O "soltar" usa o mesmo ponto do "apertar".
local pontoMouse = nil
local function pontoLivre()
    local camera = workspace.CurrentCamera
    if not camera then return nil end
    local v = camera.ViewportSize
    local inset = GuiService:GetGuiInset()
    local candidatos = {{0.5, 0.5}, {0.5, 0.35}, {0.5, 0.65}, {0.3, 0.5}, {0.7, 0.5},
        {0.3, 0.3}, {0.7, 0.3}, {0.3, 0.7}, {0.7, 0.7}, {0.5, 0.2}, {0.5, 0.8}}
    for _, c in ipairs(candidatos) do
        local x, y = math.floor(v.X * c[1]), math.floor(v.Y * c[2])
        local livre = true
        for _, obj in ipairs(PlayerGui:GetGuiObjectsAtPosition(x - inset.X, y - inset.Y)) do
            if obj:IsA("GuiButton") or obj.Active or obj:IsA("TextBox") or obj:IsA("ScrollingFrame") then
                livre = false
                break
            end
        end
        if livre then return x, y end
    end
    return nil
end

local function mouse(down)
    if mousePressionado == down then
        return
    end
    if down and not lifecycle.active then return end

    local x, y
    if down then
        x, y = pontoLivre()
        if not x then
            -- nada livre (ex.: moldura do jogo cobrindo a tela): usa o centro, como na V12.1
            local camera = workspace.CurrentCamera
            if not camera then return end
            x, y = math.floor(camera.ViewportSize.X / 2), math.floor(camera.ViewportSize.Y / 2)
        end
        pontoMouse = Vector2.new(x, y)
    else
        if not pontoMouse then mousePressionado = false; return end
        x, y = pontoMouse.X, pontoMouse.Y
    end

    VirtualInputManager:SendMouseButtonEvent(x, y, 0, down, game, 0)

    mousePressionado = down
    if not down then pontoMouse = nil end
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
    monitorCompra.lancesSemMordida += 1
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

-- Camera do local de pesca: guardada relativa ao personagem quando salva o local.
-- Depois de cada teleporte para o local, a camera volta a olhar para o mesmo lado (a agua).
monitorCompra.fishingCamera = nil
monitorCompra.alinharCamera = function()
    task.spawn(function()
        for _ = 1, 20 do
            local camera = workspace.CurrentCamera
            local _, _, root = obterPersonagem()
            if not camera or not root then return end
            if monitorCompra.fishingCamera then
                camera.CFrame = root.CFrame * monitorCompra.fishingCamera
            else
                -- sem camera salva: atras do personagem, olhando para onde ele olha
                local frente = root.CFrame.LookVector
                local pos = root.Position - frente * 12 + Vector3.new(0, 5, 0)
                camera.CFrame = CFrame.lookAt(pos, root.Position + frente * 20)
            end
            RunService.RenderStepped:Wait()
        end
    end)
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
    monitorCompra.dados = dados
    monitorCompra.horaDados = os.clock()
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
        monitorCompra.alinharCamera()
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
-- AUTO BUY (iscas / anzois / boias)
-- Compra pelos menus do Juca (Iscas) e da Zefa (Anzois e boias)
--==================================================

local autoBuy = false
monitorCompra.compraManual = false
monitorCompra.compraPendente = false
monitorCompra.proximaCompra = 0
monitorCompra.intervaloBackup = 0 -- minutos; 0 = desligado (so compra quando acabar)
monitorCompra.proximoBackup = 0
monitorCompra.statusCompra = "Off"
monitorCompra.comprasFeitas = 0
monitorCompra.minimoIsca = 5
monitorCompra.pacoteIsca = 10
local escolhaIsca, escolhaAnzol, escolhaBoia = nil, nil, nil


-- Listas de itens da loja: lidas do Config / Vendedores do jogo ao iniciar o hub.
-- Se o jogo nao expuser, usa a lista padrao e aprende sozinho na primeira vez que abrir a loja.
local LISTA_LOJA = {pendente = false, fonte = "default", ids = {}}
do
    local PADRAO = {
        -- lista real da loja do Juca (lida pelo scan)
        isca = {"Minhoca", "Massa de Pão", "Grilo", "Camarão", "Limo", "Frutinha", "Lambari Vivo",
            "Isca de Fundo", "Pedaço de Carne", "Isca Artificial", "Ração Mista", "Isca Engorda", "Ração de Luxo"},
        anzol = {"Anzol Largo", "Anzol Afiado", "Anzol Farpado", "Anzol Dourado"},
        boia = {"Boia de Cortiça", "Boia Firme", "Boia Tesouro", "Boia Scanner", "Boia Leve"},
    }
    local ACENTOS = {["á"]="a",["à"]="a",["â"]="a",["ã"]="a",["é"]="e",["ê"]="e",["í"]="i",
        ["ó"]="o",["ô"]="o",["õ"]="o",["ú"]="u",["ç"]="c",["Á"]="a",["É"]="e",["Í"]="i",["Ó"]="o",["Ú"]="u",["Ç"]="c"}
    local function norm(t)
        t = tostring(t):lower()
        for de, para in pairs(ACENTOS) do t = t:gsub(de, para) end
        return (t:gsub("[^%w]", ""))
    end

    local nomesPeixes = {}
    for _, p in pairs(Config.PEIXES or {}) do
        if type(p) == "table" and type(p.nome) == "string" then nomesPeixes[norm(p.nome)] = true end
    end
    -- tabela de textos que sao (na maioria) nomes de peixe = lista "Atrai ..." de uma isca
    local function listaDePeixes(v)
        if type(v) ~= "table" then return false end
        local total, peixes = 0, 0
        for _, x in pairs(v) do
            if type(x) == "string" then
                total += 1
                if nomesPeixes[norm(x)] then peixes += 1 end
            end
        end
        return peixes >= 1 and peixes * 2 >= total
    end

    local achados = {isca = {}, anzol = {}, boia = {}}
    local jaTem = {}
    local function add(tipo, nome, ordem)
        if jaTem[tipo .. "|" .. nome] then return end
        jaTem[tipo .. "|" .. nome] = true
        table.insert(achados[tipo], {nome = nome, ordem = ordem or 999})
    end
    local function classificar(entrada, caminho, chave)
        local nome = rawget(entrada, "nome") or rawget(entrada, "Nome")
        if type(nome) ~= "string" or nomesPeixes[norm(nome)] then return end
        -- codigo interno do item (ex.: "Massa de Pão" -> "massa"), usado nos Dados do servidor
        local id = rawget(entrada, "id")
        if type(id) ~= "string" then id = type(chave) == "string" and chave or nil end
        if id and not LISTA_LOJA.ids[nome] then LISTA_LOJA.ids[nome] = id end
        local n = norm(nome)
        local ordem = tonumber(rawget(entrada, "ordem")) or tonumber(rawget(entrada, "preco"))
        if n:sub(1, 5) == "anzol" then return add("anzol", nome, ordem) end
        if n:sub(1, 4) == "boia" then return add("boia", nome, ordem) end
        if n:find("pocao") or n:find("vara") then return end
        if caminho:find("isca") then return add("isca", nome, ordem) end
        for k, v in pairs(entrada) do
            if type(k) == "string" and listaDePeixes(v) then return add("isca", nome, ordem) end
        end
    end
    local visitados = {}
    local function andar(t, caminho, nivel)
        if type(t) ~= "table" or nivel > 7 or visitados[t] then return end
        visitados[t] = true
        for k, v in pairs(t) do
            if type(v) == "table" then
                local cam = caminho .. "/" .. norm(k)
                classificar(v, cam, k)
                andar(v, cam, nivel + 1)
            end
        end
    end

    pcall(andar, Config, "", 0)
    local modVendedores = Pesca:FindFirstChild("Vendedores")
    if modVendedores and modVendedores:IsA("ModuleScript") then
        local ok, vendedores = pcall(require, modVendedores)
        if ok then pcall(andar, vendedores, "", 0) end
    end

    local fontes = {}
    for tipo, lista in pairs(achados) do
        if #lista > 0 then
            -- junta: ordem da loja primeiro, depois o que so o jogo conhece
            table.sort(lista, function(x, y) return x.ordem < y.ordem end)
            local nomes, tem = {}, {}
            for _, nome in ipairs(PADRAO[tipo]) do table.insert(nomes, nome); tem[norm(nome)] = true end
            for _, item in ipairs(lista) do
                if not tem[norm(item.nome)] then table.insert(nomes, item.nome); tem[norm(item.nome)] = true end
            end
            LISTA_LOJA[tipo] = nomes
            fontes[tipo] = "game"
        else
            LISTA_LOJA[tipo] = PADRAO[tipo]
            fontes[tipo] = "default"
        end
    end
    LISTA_LOJA.fontes = fontes
    print(string.format("[PEGASUS] Shop items: %d baits (%s), %d hooks (%s), %d floats (%s)",
        #LISTA_LOJA.isca, fontes.isca, #LISTA_LOJA.anzol, fontes.anzol, #LISTA_LOJA.boia, fontes.boia))
    print("[PEGASUS] Baits: " .. table.concat(LISTA_LOJA.isca, ", "))
end

local function textoCompleto(obj)
    local partes = {}
    if obj:IsA("TextButton") or obj:IsA("TextLabel") then table.insert(partes, obj.Text) end
    for _, d in ipairs(obj:GetDescendants()) do
        if (d:IsA("TextLabel") or d:IsA("TextButton")) and d.Visible then table.insert(partes, d.Text) end
    end
    return table.concat(partes, " ")
end

local cicloCompra
do
local function aguardarCompra(fn, segundos, erro)
    local limite = os.clock() + segundos
    repeat
        if not lifecycle.active or (not autoBuy and not monitorCompra.compraManual) then error("Purchase cancelled") end
        local resultado = fn()
        if resultado then return resultado end
        task.wait(0.15)
    until os.clock() >= limite
    error(erro)
end

-- Card da loja/inventario cujo titulo e exatamente "nome"
local function acharCard(nome)
    local tela = PlayerGui:FindFirstChild("PescaTelas")
    if not tela then return nil end
    for _, obj in ipairs(tela:GetDescendants()) do
        if obj:IsA("TextLabel") and obj.Text == nome and visivel(obj)
            and not obj:FindFirstAncestorWhichIsA("GuiButton") then
            local atual = obj.Parent
            while atual and atual ~= tela do
                if atual:IsA("GuiObject") and atual:FindFirstChildWhichIsA("GuiButton", true) then
                    return atual
                end
                atual = atual.Parent
            end
        end
    end
end

local function botoesDoCard(card)
    local lista = {}
    for _, d in ipairs(card:GetDescendants()) do
        if d:IsA("GuiButton") and visivel(d) and d.Interactable and d.AbsoluteSize.X > 0 then
            table.insert(lista, d)
        end
    end
    return lista
end

local function quantidadeNoCard(card)
    for _, d in ipairs(card:GetDescendants()) do
        if d:IsA("TextLabel") and d.Visible and not d:FindFirstAncestorWhichIsA("GuiButton") then
            local n = d.Text:match("^%s*x(%d+)%s*$")
            if n then return tonumber(n) end
        end
    end
end

local function cardJaComprado(card)
    return textoCompleto(card):find("Já é seu", 1, true) ~= nil
end

local function mostrarNoScroll(obj)
    local sf = obj:FindFirstAncestorWhichIsA("ScrollingFrame")
    if not sf then return end
    local cx = obj.AbsolutePosition.X + obj.AbsoluteSize.X / 2
    local cy = obj.AbsolutePosition.Y + obj.AbsoluteSize.Y / 2
    local ax = sf.AbsolutePosition.X + sf.AbsoluteSize.X / 2
    local ay = sf.AbsolutePosition.Y + sf.AbsoluteSize.Y / 2
    local maxX = math.max(0, sf.AbsoluteCanvasSize.X - sf.AbsoluteWindowSize.X)
    local maxY = math.max(0, sf.AbsoluteCanvasSize.Y - sf.AbsoluteWindowSize.Y)
    sf.CanvasPosition = Vector2.new(
        math.clamp(sf.CanvasPosition.X + cx - ax, 0, maxX),
        math.clamp(sf.CanvasPosition.Y + cy - ay, 0, maxY)
    )
    task.wait(0.3)
end

local function clicarGenerico(botao, descricaoBotao)
    if not lifecycle.active then error("Hub unloaded") end
    if not botao or not botao.Parent or not visivel(botao) then error("Button unavailable: " .. descricaoBotao) end
    mostrarNoScroll(botao)
    local pos = botao.AbsolutePosition + botao.AbsoluteSize / 2
    local x, y = math.floor(pos.X + 0.5), math.floor(pos.Y + 0.5)
    local primeiro
    for _, objeto in ipairs(PlayerGui:GetGuiObjectsAtPosition(x, y)) do
        if objeto:IsA("GuiButton") then primeiro = objeto; break end
        local pai = objeto:FindFirstAncestorWhichIsA("GuiButton")
        if pai then primeiro = pai; break end
    end
    if primeiro ~= botao then error("Click blocked or incorrect target: " .. descricaoBotao) end
    local inset = GuiService:GetGuiInset()
    local ix, iy = math.floor(x + inset.X + 0.5), math.floor(y + inset.Y + 0.5)
    VirtualInputManager:SendMouseMoveEvent(ix, iy, game)
    task.wait(0.15)
    VirtualInputManager:SendMouseButtonEvent(ix, iy, 0, true, game, 0)
    task.wait(0.12)
    VirtualInputManager:SendMouseButtonEvent(ix, iy, 0, false, game, 0)
end

-- Confirmacao: so clica se, DEPOIS da compra, surgir exatamente UM botao novo
-- "Confirmar"/"Comprar"/"Sim" que nao faz parte da lista de itens da loja.
local TEXTOS_CONFIRMAR = {Confirmar = true, Comprar = true, Sim = true}
local function botoesConfirmacao()
    local achados = {}
    local tela = PlayerGui:FindFirstChild("PescaTelas")
    if not tela then return achados end
    for _, obj in ipairs(tela:GetDescendants()) do
        if obj:IsA("TextButton") and visivel(obj) and obj.Interactable then
            local rotulo = obj:FindFirstChild("_Texto")
            local texto = (rotulo and rotulo:IsA("TextLabel")) and rotulo.Text or obj.Text
            if TEXTOS_CONFIRMAR[texto] then achados[obj] = texto end
        end
    end
    return achados
end
local function confirmarSePreciso(antes, card)
    task.wait(0.5)
    local lista = card and card:FindFirstAncestorWhichIsA("ScrollingFrame")
    local novos = {}
    for b, texto in pairs(botoesConfirmacao()) do
        if not antes[b] and not (lista and b:IsDescendantOf(lista)) and not (card and b:IsDescendantOf(card)) then
            table.insert(novos, {b, texto})
        end
    end
    if #novos == 1 then
        pcall(clicarGenerico, novos[1][1], novos[1][2])
        task.wait(0.4)
    elseif #novos > 1 then
        warn("[PEGASUS] Auto Buy: several confirm buttons appeared, not clicking any")
    end
end

-- Fecha o painel da loja. Prioridade: botao chamado fechar/close ou com texto X.
-- So se nao achar, usa o botao pequeno no canto superior direito DO PROPRIO painel.
local function fecharLoja(card)
    if not card or not card.Parent then return true end
    local sf = card:FindFirstAncestorWhichIsA("ScrollingFrame")
    local painel = (sf or card).Parent
    -- sobe ate o painel que contem um botao fora da lista (o X fica fora da lista de cards)
    while painel and painel:IsA("GuiObject") do
        local temFora = false
        for _, b in ipairs(painel:GetDescendants()) do
            if b:IsA("GuiButton") and visivel(b) and not (sf and b:IsDescendantOf(sf)) then temFora = true; break end
        end
        if temFora then break end
        painel = painel.Parent
    end
    if painel and painel:IsA("GuiObject") then
        local explicito, geometrico, pontos
        local px, py = painel.AbsolutePosition.X, painel.AbsolutePosition.Y
        local pw, ph = painel.AbsoluteSize.X, painel.AbsoluteSize.Y
        for _, b in ipairs(painel:GetDescendants()) do
            if b:IsA("GuiButton") and visivel(b) and not (sf and b:IsDescendantOf(sf)) and b.AbsoluteSize.X > 0 then
                local nome = b.Name:lower()
                local texto = b:IsA("TextButton") and b.Text or ""
                if nome:find("fechar") or nome:find("close") or texto == "X" or texto == "x" or texto == "×" or texto == "✕" then
                    explicito = b
                elseif b.AbsoluteSize.X <= 80 and b.AbsoluteSize.Y <= 80
                    and b.AbsolutePosition.X > px + pw * 0.75 and b.AbsolutePosition.Y < py + ph * 0.25 then
                    local p = b.AbsolutePosition.X - b.AbsolutePosition.Y
                    if not pontos or p > pontos then geometrico, pontos = b, p end
                end
            end
        end
        local botao = explicito or geometrico
        if botao then
            pcall(clicarGenerico, botao, "Close shop")
            task.wait(0.5)
        end
    end
    local tchau = botaoVendaVisivel("Tchau!")
    if tchau then pcall(clicarVenda, tchau, "Tchau!"); task.wait(0.3) end
    if card.Parent and visivel(card) then
        warn("[PEGASUS] Auto Buy: shop panel still open")
        return false
    end
    return true
end

local OFFSETS_VENDEDOR = {CFrame.new(0, 0, -4), CFrame.new(0, 0, 4), CFrame.new(4, 0, 0), CFrame.new(-4, 0, 0)}

local function abrirLoja(barracaNome, opcaoMenu, itemReferencia, char, humanoid, root)
    local barraca = workspace:FindFirstChild(barracaNome)
    local conversa = barraca and barraca:FindFirstChild("Conversa")
    local prompt = conversa and conversa:FindFirstChildOfClass("ProximityPrompt")
    if not prompt or not conversa:IsA("BasePart") then error(barracaNome .. ": prompt not found") end
    local ultimoErro
    for _, offset in ipairs(OFFSETS_VENDEDOR) do
        root.AssemblyLinearVelocity = Vector3.zero
        root.AssemblyAngularVelocity = Vector3.zero
        root.CFrame = conversa.CFrame * offset + Vector3.new(0, 2, 0)
        task.wait(1.2)
        local ok, resultado = pcall(function()
            aguardarCompra(function()
                return Player.Character == char and humanoid.Health > 0
                    and (root.Position - conversa.Position).Magnitude <= prompt.MaxActivationDistance
            end, 3, "Out of vendor range")
            if not botaoVendaVisivel(opcaoMenu) then
                aguardarCompra(function() return prompt.Enabled end, 3, "Prompt disabled")
                if not lifecycle.active then error("Hub unloaded") end
                VirtualInputManager:SendKeyEvent(true, prompt.KeyboardKeyCode, false, game)
                task.wait(math.max(0.2, prompt.HoldDuration + 0.15))
                VirtualInputManager:SendKeyEvent(false, prompt.KeyboardKeyCode, false, game)
            end
            local opcao = aguardarCompra(function() return botaoVendaVisivel(opcaoMenu) end, 5, "Vendor menu did not open")
            task.wait(0.25)
            clicarGenerico(opcao, opcaoMenu)
            return aguardarCompra(function() return acharCard(itemReferencia) end, 6, itemReferencia .. " not found in shop")
        end)
        if ok then return resultado end
        ultimoErro = resultado
        if tostring(resultado):find("cancelled") then break end
    end
    error(ultimoErro)
end

-- Tenta encaixar o item na vara (melhor esforco: depende do painel da vara estar acessivel)
local function tentarEncaixar(nome)
    task.wait(1)
    if monitorCompra.encaixadoNosDados and monitorCompra.encaixadoNosDados(nome) then
        print("[PEGASUS] Auto Buy: " .. nome .. " already on the rod")
        return true
    end
    local function procurar()
        local card = acharCard(nome)
        if not card then return nil end
        for _, b in ipairs(botoesDoCard(card)) do
            if textoCompleto(b):find("Encaixar", 1, true) then return b end
        end
    end
    local botao = procurar()
    if not botao then
        local tela = PlayerGui:FindFirstChild("PescaTelas")
        local lateral = tela and tela:FindFirstChild("Lateral")
        local botaoVaras = lateral and lateral:FindFirstChild("varas")
        if botaoVaras and botaoVaras:IsA("GuiButton") and visivel(botaoVaras) then
            pcall(clicarGenerico, botaoVaras, "Rods inventory")
            task.wait(0.8)
            botao = procurar()
        end
    end
    if not botao then
        -- tenta abrir o inventario pela HUD do jogo
        for _, nomeGui in ipairs({"PescaHUD", "PescaTelas"}) do
            local g = PlayerGui:FindFirstChild(nomeGui)
            if g and not botao then
                for _, b in ipairs(g:GetDescendants()) do
                    if b:IsA("GuiButton") and visivel(b) then
                        local t = (b.Name .. " " .. textoCompleto(b)):lower()
                        if t:find("mochila") or t:find("invent") or t:find("bolsa") then
                            pcall(clicarGenerico, b, "Inventory")
                            task.wait(0.8)
                            botao = procurar()
                            break
                        end
                    end
                end
            end
        end
    end
    if not botao then
        -- painel "Varas": abre o painel de acessorios da vara atual
        local nomeVara
        for _, lugar in ipairs({Player.Character, Player:FindFirstChildOfClass("Backpack")}) do
            if lugar then
                for _, item in ipairs(lugar:GetChildren()) do
                    if item:IsA("Tool") and item:GetAttribute("VaraId") ~= nil then nomeVara = item.Name end
                end
            end
        end
        local cardVara = nomeVara and acharCard(nomeVara)
        if cardVara then
            for _, b in ipairs(botoesDoCard(cardVara)) do
                local t = textoCompleto(b):lower()
                if t:find("anzol") or t:find("acess") or t:find("isca") or t:find("encaix") or t:find("boia") then
                    pcall(clicarGenerico, b, "Rod accessories")
                    task.wait(0.8)
                    botao = procurar()
                    break
                end
            end
        end
    end
    if not botao then return false end
    if not pcall(clicarGenerico, botao, "Encaixar " .. nome) then return false end
    -- confirma de verdade: o card do item tem que trocar "Encaixar" por "Tirar"
    local equipado = false
    local limite = os.clock() + 6
    repeat
        task.wait(0.2)
        if monitorCompra.encaixadoNosDados and monitorCompra.encaixadoNosDados(nome) then
            equipado = true
            break
        end
        local card = acharCard(nome)
        if card then
            local temTirar, temEncaixar = false, false
            for _, b in ipairs(botoesDoCard(card)) do
                local t = textoCompleto(b)
                if t:find("Tirar", 1, true) then temTirar = true end
                if t:find("Encaixar", 1, true) then temEncaixar = true end
            end
            equipado = temTirar and not temEncaixar
        end
    until equipado or os.clock() >= limite or not lifecycle.active
    local card = acharCard(nome)
    if card then pcall(fecharLoja, card) end
    if equipado then print("[PEGASUS] Auto Buy: " .. nome .. " equipped") end
    return equipado
end

-- Le o nome de todos os cards da loja aberta (titulo = texto mais alto que nao e "x37" nem "150/150")
local function tituloDoCard(card)
    local melhor, y
    for _, d in ipairs(card:GetDescendants()) do
        if d:IsA("TextLabel") and d.Visible and d.Text ~= "" and not d:FindFirstAncestorWhichIsA("GuiButton")
            and not d.Text:match("^%s*x%d+%s*$") and not d.Text:match("^%s*%d+%s*/%s*%d+%s*$") then
            if not y or d.AbsolutePosition.Y < y then melhor, y = d.Text, d.AbsolutePosition.Y end
        end
    end
    return melhor
end

local function lerCardsDaLoja(cardReferencia)
    local nomes = {}
    local container = cardReferencia.Parent
    local cards = {}
    for _, c in ipairs(container:GetChildren()) do
        if c:IsA("GuiObject") and c:FindFirstChildWhichIsA("GuiButton", true) then table.insert(cards, c) end
    end
    table.sort(cards, function(a, b)
        if a.LayoutOrder ~= b.LayoutOrder then return a.LayoutOrder < b.LayoutOrder end
        return a.AbsolutePosition.X < b.AbsolutePosition.X
    end)
    for _, c in ipairs(cards) do
        local t = tituloDoCard(c)
        if t and not table.find(nomes, t) then table.insert(nomes, t) end
    end
    return nomes
end

-- Quando uma loja e aberta de verdade, aprende a lista real (so se o jogo nao deu a lista ao iniciar)
local function aprenderLoja(ref, deJuca)
    local ok, nomes = pcall(lerCardsDaLoja, ref)
    if not ok or #nomes == 0 then return end
    local mudou = false
    local function igual(x, y)
        if #x ~= #y then return false end
        for i = 1, #x do if x[i] ~= y[i] then return false end end
        return true
    end
    if deJuca then
        if not igual(LISTA_LOJA.isca, nomes) then
            LISTA_LOJA.isca = nomes; LISTA_LOJA.fontes.isca = "shop"; mudou = true
        end
    else
        local anzois, boias = {}, {}
        for _, nome in ipairs(nomes) do
            if nome:lower():find("boia") then table.insert(boias, nome) else table.insert(anzois, nome) end
        end
        if #anzois > 0 and not igual(LISTA_LOJA.anzol, anzois) then
            LISTA_LOJA.anzol = anzois; LISTA_LOJA.fontes.anzol = "shop"; mudou = true
        end
        if #boias > 0 and not igual(LISTA_LOJA.boia, boias) then
            LISTA_LOJA.boia = boias; LISTA_LOJA.fontes.boia = "shop"; mudou = true
        end
    end
    if mudou then
        print("[PEGASUS] Learned shop list from " .. (deJuca and "Juca" or "Zefa"))
        if LISTA_LOJA.atualizar then LISTA_LOJA.atualizar() end
    end
end

local function comprarIsca()
    local _, humanoid, root = obterPersonagem()
    local char = Player.Character
    monitorCompra.statusCompra = "Going to Juca (bait)"
    local card = abrirLoja("BarracaDePesca", "Iscas", escolhaIsca, char, humanoid, root)
    aprenderLoja(card, true)
    mostrarNoScroll(card)
    local qtd = quantidadeNoCard(card)
    if not qtd then fecharLoja(card); error("Could not read bait amount") end
    -- usa a quantidade da loja pra descobrir o codigo do item nos Dados (ex.: x37 -> massa = 37)
    local dadosAgora = monitorCompra.dados
    if qtd > 0 and not LISTA_LOJA.ids[escolhaIsca] and dadosAgora and type(dadosAgora.iscas) == "table" then
        local usados = {}
        for _, id in pairs(LISTA_LOJA.ids) do usados[id] = true end
        local achado, quantos = nil, 0
        for k, v in pairs(dadosAgora.iscas) do
            if tonumber(v) == qtd and not usados[k] then achado, quantos = k, quantos + 1 end
        end
        if quantos == 1 then
            LISTA_LOJA.ids[escolhaIsca] = achado
            monitorCompra.semMapa[escolhaIsca] = nil
            print("[PEGASUS] Auto Buy: " .. escolhaIsca .. " = " .. achado)
        end
    end
    if qtd > monitorCompra.minimoIsca and not LISTA_LOJA.ids[escolhaIsca] then
        monitorCompra.semMapa[escolhaIsca] = true
        warn("[PEGASUS] Auto Buy: could not match " .. escolhaIsca .. " in server data; using other signals for it")
    end
    if qtd > monitorCompra.minimoIsca then
        monitorCompra.statusCompra = escolhaIsca .. ": x" .. qtd .. " (ok)"
        fecharLoja(card)
        return false
    end
    local alvo
    for _, b in ipairs(botoesDoCard(card)) do
        if textoCompleto(b):find("%f[%w]x" .. monitorCompra.pacoteIsca .. "%f[%W]") then alvo = b; break end
    end
    if not alvo then fecharLoja(card); error("Buy x" .. monitorCompra.pacoteIsca .. " button not found") end
    monitorCompra.statusCompra = "Buying " .. escolhaIsca .. " x" .. monitorCompra.pacoteIsca
    local antes = botoesConfirmacao()
    clicarGenerico(alvo, "x" .. monitorCompra.pacoteIsca)
    confirmarSePreciso(antes, card)
    local ok = pcall(aguardarCompra, function()
        local c = acharCard(escolhaIsca)
        local n = c and quantidadeNoCard(c)
        return n and n > qtd
    end, 6, "no change")
    fecharLoja(acharCard(escolhaIsca) or card)
    if not ok then error("Bait purchase not confirmed (enough coins?)") end
    monitorCompra.comprasFeitas += 1
    if qtd == 0 and not tentarEncaixar(escolhaIsca) then
        warn("[PEGASUS] Auto Buy: bought " .. escolhaIsca .. " but could not equip it automatically")
        return "equip"
    end
    return true
end

local function comprarAcessorios()
    local itens = {}
    if escolhaAnzol then table.insert(itens, escolhaAnzol) end
    if escolhaBoia then table.insert(itens, escolhaBoia) end
    if #itens == 0 then return false end
    local _, humanoid, root = obterPersonagem()
    local char = Player.Character
    monitorCompra.statusCompra = "Going to Zefa (hooks/floats)"
    local card = abrirLoja("BarracaDaZefa", "Anzóis e boias", itens[1], char, humanoid, root)
    aprenderLoja(card, false)
    local comprados, ultimoCard = {}, card
    for _, nome in ipairs(itens) do
        local c = acharCard(nome)
        if not c then
            warn("[PEGASUS] Auto Buy: " .. nome .. " not found in Zefa's shop")
        else
            ultimoCard = c
            mostrarNoScroll(c)
            if cardJaComprado(c) and not LISTA_LOJA.ids[nome] then
                monitorCompra.semMapa[nome] = true
                warn("[PEGASUS] Auto Buy: could not match " .. nome .. " in server data; using other signals for it")
            end
            if not cardJaComprado(c) then
                local alvo, maiorY
                for _, b in ipairs(botoesDoCard(c)) do
                    local t = textoCompleto(b)
                    if not t:find("Já é seu", 1, true) and (not maiorY or b.AbsolutePosition.Y > maiorY) then
                        alvo, maiorY = b, b.AbsolutePosition.Y
                    end
                end
                if alvo then
                    monitorCompra.statusCompra = "Buying " .. nome
                    local antes = botoesConfirmacao()
                    clicarGenerico(alvo, "Buy " .. nome)
                    confirmarSePreciso(antes, c)
                    local ok = pcall(aguardarCompra, function()
                        local c2 = acharCard(nome)
                        return c2 and cardJaComprado(c2)
                    end, 6, "no change")
                    if ok then
                        monitorCompra.comprasFeitas += 1
                        table.insert(comprados, nome)
                    else
                        warn("[PEGASUS] Auto Buy: purchase of " .. nome .. " not confirmed (enough coins?)")
                    end
                end
            end
        end
    end
    fecharLoja(ultimoCard)
    local faltouEncaixar = false
    for _, nome in ipairs(comprados) do
        if not tentarEncaixar(nome) then
            faltouEncaixar = true
            warn("[PEGASUS] Auto Buy: bought " .. nome .. " but could not equip it automatically")
        end
    end
    if faltouEncaixar then return "equip" end
    return #comprados > 0
end

local function escanearLojas()
    local _, humanoid, root = obterPersonagem()
    local char = Player.Character
    local resultado = {}
    monitorCompra.statusCompra = "Scanning Juca's bait shop"
    local okJ, erroJ = pcall(function()
        local ref = abrirLoja("BarracaDePesca", "Iscas", LISTA_LOJA.isca[1] or "Minhoca", char, humanoid, root)
        resultado.isca = lerCardsDaLoja(ref)
        fecharLoja(ref)
    end)
    if not okJ then warn("[PEGASUS] Scan Juca: " .. tostring(erroJ)) end
    monitorCompra.statusCompra = "Scanning Zefa's shop"
    local okZ, erroZ = pcall(function()
        local ref = abrirLoja("BarracaDaZefa", "Anzóis e boias", LISTA_LOJA.anzol[1] or "Anzol Largo", char, humanoid, root)
        local anzois, boias = {}, {}
        for _, nome in ipairs(lerCardsDaLoja(ref)) do
            if nome:lower():find("boia") then table.insert(boias, nome) else table.insert(anzois, nome) end
        end
        resultado.anzol, resultado.boia = anzois, boias
        fecharLoja(ref)
    end)
    if not okZ then warn("[PEGASUS] Scan Zefa: " .. tostring(erroZ)) end
    for tipo, lista in pairs(resultado) do
        if #lista > 0 then
            LISTA_LOJA[tipo] = lista
            LISTA_LOJA.fontes[tipo] = "shop"
            print("[PEGASUS] " .. tipo .. ": " .. table.concat(lista, ", "))
        end
    end
    if LISTA_LOJA.atualizar then LISTA_LOJA.atualizar() end
    local n = #(resultado.isca or {}) + #(resultado.anzol or {}) + #(resultado.boia or {})
    if n == 0 then error("Scan found nothing") end
    monitorCompra.statusCompra = string.format("Scan: %d baits, %d hooks, %d floats",
        #LISTA_LOJA.isca, #LISTA_LOJA.anzol, #LISTA_LOJA.boia)
end

cicloCompra = function(manual, modo)
    monitorCompra.compraManual = manual == true
    local char, humanoid, root = obterPersonagem()
    local origem, hub, hubOrdem, varaSalva
    local precisaEncaixar = false
    local ok, motivo = pcall(function()
        if modo ~= "scan" and not escolhaIsca and not escolhaAnzol and not escolhaBoia then
            monitorCompra.statusCompra = "Nothing selected"
            return
        end
        if not root or not humanoid or humanoid.Health <= 0 or flyAtivo then error("Character unavailable or Fly enabled") end
        origem = root.CFrame
        resetarControle()
        varaSalva = pegarVara()
        if varaSalva then
            monitorCompra.statusCompra = "Unequipping rod"
            humanoid:UnequipTools()
            aguardarCompra(function() return Player.Character == char and not pegarVara() end, 4, "Could not unequip rod")
            task.wait(0.4)
        end
        hub = PlayerGui:FindFirstChild("PEGASUS_HUB")
        if hub then hubOrdem = hub.DisplayOrder; hub.DisplayOrder = 11 end
        if modo == "scan" then escanearLojas(); return end
        -- automatico: so a loja que precisa; manual / backup: as duas
        local tudo = manual or (not monitorCompra.precisaIsca and not monitorCompra.precisaZefa)
        local irJuca = escolhaIsca and (tudo or monitorCompra.precisaIsca)
        local irZefa = (escolhaAnzol or escolhaBoia) and (tudo or monitorCompra.precisaZefa)
        local algo = false
        if irJuca then
            local r = comprarIsca()
            if r == "equip" then precisaEncaixar = true end
            algo = algo or r ~= false
            -- vara parou de morder mas a isca estava ok: o problema pode ser anzol/boia
            if r == false and monitorCompra.zefaSeIscaOk and (escolhaAnzol or escolhaBoia) and not monitorCompra.zefaPresente then
                irZefa = true
            end
        end
        if irZefa then
            local r = comprarAcessorios()
            if r == "equip" then precisaEncaixar = true end
            algo = algo or r ~= false
        end
        monitorCompra.statusCompra = precisaEncaixar and "Bought - equip it on the rod!"
            or (algo and "Purchase completed" or "Everything stocked")
        monitorCompra.ultimoResultado = algo
    end)
    if not ok then
        monitorCompra.statusCompra = "Error: " .. tostring(motivo)
        warn("[PEGASUS] Auto Buy: " .. tostring(motivo))
    end
    if hub and hub.Parent and hubOrdem then hub.DisplayOrder = hubOrdem end
    if origem and Player.Character == char and root.Parent and humanoid.Health > 0 then
        root.AssemblyLinearVelocity = Vector3.zero
        root.AssemblyAngularVelocity = Vector3.zero
        root.CFrame = origem
        monitorCompra.alinharCamera()
        task.wait(0.3)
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
        if not restaurou then warn("[PEGASUS] Failed to re-equip: " .. tostring(erroVara)) end
    end
    monitorCompra.compraPendente = false
    if monitorCompra.ultimoResultado then
        monitorCompra.fatorStall = 1
    elseif ok and monitorCompra.zefaSeIscaOk then
        monitorCompra.fatorStall = math.min(monitorCompra.fatorStall * 2, 8) -- alarme falso
    end
    monitorCompra.precisaIsca, monitorCompra.precisaZefa, monitorCompra.zefaSeIscaOk = false, false, false
    -- espera antes de poder ir de novo (evita ficar indo e voltando)
    monitorCompra.proximaCompra = os.clock() + (not ok and 60 or (monitorCompra.ultimoResultado and 20 or 120))
    monitorCompra.ultimoResultado = nil
    monitorCompra.lancesSemMordida = 0
    monitorCompra.semMordidaDesde = nil
    if monitorCompra.intervaloBackup > 0 then monitorCompra.proximoBackup = os.clock() + monitorCompra.intervaloBackup * 60 end
    ultimaPesca = os.clock() - TEMPO_ENTRE_PESCAS
    estado = "livre"
    monitorCompra.compraManual = false
    vendendo = false
end

end -- AUTO BUY helpers

do
-- Gatilhos: eventos desconhecidos do jogo ligados a isca/quebra
local eventosConhecidos = {Mordida = true, Luta = true, Pegou = true, Escapou = true, Parou = true, Dados = true, Voo = true}
local eventosVistos = {}
connect(Evento.OnClientEvent, function(acao, pacote)
    -- o servidor manda "Dados" quando algo muda: junta com a ultima copia (pode vir parcial)
    if acao == "Dados" and type(pacote) == "table" then
        local junto = {}
        if type(monitorCompra.dados) == "table" then
            for k, v in pairs(monitorCompra.dados) do junto[k] = v end
        end
        for k, v in pairs(pacote) do junto[k] = v end
        monitorCompra.dados = junto
        monitorCompra.horaDados = os.clock()
        return
    end
    if acao == "Mordida" or acao == "Luta" or acao == "Pegou" then
        monitorCompra.lancesSemMordida = 0
        monitorCompra.semMordidaDesde = nil
    end
    if type(acao) ~= "string" or eventosConhecidos[acao] then return end
    if not eventosVistos[acao] then
        eventosVistos[acao] = true
        print("[PEGASUS] Fishing event seen: " .. acao)
    end
    local a = acao:lower()
    if autoBuy and monitorCompra.avisar then
        if a:find("anzol") or a:find("boia") or a:find("quebr") then
            monitorCompra.avisar("game event " .. acao, "zefa")
        elseif a:find("isca") or a:find("acab") then
            monitorCompra.avisar("game event " .. acao, "isca")
        end
    end
end)

end

--==================================================
-- AUTO BUY: DETECTAR QUANDO ACABA
-- 1) Dados do servidor (mesma consulta do cesto, a cada 5s)
-- 2) Avisos do jogo na tela ("sem isca", "anzol quebrou"...)
-- 3) Atributos da vara que somem/zeram
-- 4) Vara lancando sem nenhum peixe morder (sinal de vara sem isca)
--==================================================
do
    local ACENTOS = {["á"]="a",["à"]="a",["â"]="a",["ã"]="a",["é"]="e",["ê"]="e",["í"]="i",
        ["ó"]="o",["ô"]="o",["õ"]="o",["ú"]="u",["ç"]="c",["Á"]="a",["É"]="e",["Í"]="i",["Ó"]="o",["Ú"]="u",["Ç"]="c"}
    local function normalizar(t)
        t = tostring(t):lower()
        for de, para in pairs(ACENTOS) do t = t:gsub(de, para) end
        return (t:gsub("[^%w]", ""))
    end
    -- Dados.iscas = {minhoca = 50, massa = 37, ...}        (quantidade)
    -- Dados.itens = {anzol_dourado = 172, boia_leve = 172}  (durabilidade restante)
    -- Quando a isca zera ou o anzol/boia quebra, a chave SOME da tabela.
    local function palavras(t)
        local lista = {}
        for w in tostring(t):gsub("_", " "):gmatch("%S+") do
            local n = normalizar(w)
            if n ~= "" then lista[n] = true end
        end
        return lista
    end
    -- Descobre o codigo interno do item; so aceita aproximacao se for inequivoca
    local function idDoItem(nome, tabela, tipo)
        local conhecido = LISTA_LOJA.ids[nome]
        if conhecido and tabela[conhecido] ~= nil then return conhecido end
        local alvo = normalizar(nome)
        for k in pairs(tabela) do
            if type(k) == "string" and normalizar(k) == alvo then
                LISTA_LOJA.ids[nome] = k
                return k
            end
        end
        -- ex.: "massa" -> "Massa de Pão": todas as palavras do codigo estao no nome,
        -- e nenhum outro item da loja tambem encaixa (senao nao arrisca)
        local candidatos = {}
        if tipo == "isca" then
            for _, n in ipairs(LISTA_LOJA.isca) do table.insert(candidatos, n) end
        else
            for _, n in ipairs(LISTA_LOJA.anzol) do table.insert(candidatos, n) end
            for _, n in ipairs(LISTA_LOJA.boia) do table.insert(candidatos, n) end
        end
        for k in pairs(tabela) do
            if type(k) == "string" then
                local pk = palavras(k)
                local donos = {}
                for _, n in ipairs(candidatos) do
                    local pn, todas = palavras(n), true
                    for w in pairs(pk) do if not pn[w] then todas = false; break end end
                    if todas then table.insert(donos, n) end
                end
                if #donos == 1 and donos[1] == nome then
                    LISTA_LOJA.ids[nome] = k
                    return k
                end
            end
        end
        return conhecido
    end
    -- quantidade/durabilidade (0 = acabou/quebrou) ou nil se nao da pra saber
    local function estadoDoItem(dados, tipo, nome)
        local tabela = tipo == "isca" and dados.iscas or dados.itens
        if type(tabela) ~= "table" then return nil end
        local id = idDoItem(nome, tabela, tipo)
        if id then
            local v = tabela[id]
            if v == nil or v == false then return 0 end
            return tonumber(v) or 1
        end
        -- nenhuma chave corresponde ao item: ele nao esta no inventario (0),
        -- a nao ser que a loja ja tenha mostrado que o mapeamento falha pra ele
        if monitorCompra.semMapa[nome] then return nil end
        return 0
    end
    monitorCompra.estadoDoItem = estadoDoItem

    -- codigo interno -> nome da loja (ex.: "racao_mista" -> "Ração Mista")
    local function nomeDoId(id, tipo)
        for nome, conhecido in pairs(LISTA_LOJA.ids) do
            if conhecido == id then return nome end
        end
        local lista = LISTA_LOJA[tipo] or {}
        local alvo = normalizar(id)
        for _, nome in ipairs(lista) do
            if normalizar(nome) == alvo then LISTA_LOJA.ids[nome] = id; return nome end
        end
        local pk, donos = palavras(id), {}
        for _, nome in ipairs(lista) do
            local pn, todas = palavras(nome), true
            for w in pairs(pk) do if not pn[w] then todas = false; break end end
            if todas then table.insert(donos, nome) end
        end
        if #donos == 1 then LISTA_LOJA.ids[donos[1]] = id; return donos[1] end
        return nil
    end

    -- Dados.equip[vara] = {isca = "racao_mista", acess = {"anzol_dourado", "boia_leve"}}
    local function equipDaVara(dados)
        if type(dados) ~= "table" or type(dados.equip) ~= "table" then return nil end
        local eq = dados.vara and dados.equip[dados.vara]
        return type(eq) == "table" and eq or nil
    end
    monitorCompra.equipDaVara = equipDaVara

    -- O item esta encaixado segundo o servidor?
    monitorCompra.encaixadoNosDados = function(nome)
        local eq = equipDaVara(monitorCompra.dados)
        local id = LISTA_LOJA.ids[nome]
        if not eq or not id then return false end
        if eq.isca == id then return true end
        if type(eq.acess) == "table" then
            for _, x in pairs(eq.acess) do if x == id then return true end end
        end
        return false
    end

    -- Copia o que esta na vara para os seletores. Slot vazio = mantem o ultimo (e o que vai recomprar)
    local function copiarDaVara(dados)
        local eq = equipDaVara(dados)
        if not eq then return end
        local mudou = false
        if type(eq.isca) == "string" and eq.isca ~= "" then
            local nome = nomeDoId(eq.isca, "isca")
            if nome and nome ~= escolhaIsca then escolhaIsca = nome; mudou = true end
        end
        if type(eq.acess) == "table" then
            for _, id in pairs(eq.acess) do
                if type(id) == "string" then
                    local l = id:lower()
                    local tipo = l:find("^anzol") and "anzol" or (l:find("^boia") and "boia" or nil)
                    local nome = tipo and nomeDoId(id, tipo)
                    if nome then
                        if tipo == "anzol" and nome ~= escolhaAnzol then escolhaAnzol = nome; mudou = true end
                        if tipo == "boia" and nome ~= escolhaBoia then escolhaBoia = nome; mudou = true end
                    end
                end
            end
        end
        if mudou then
            print(string.format("[PEGASUS] Auto Buy (from rod): bait %s | hook %s | float %s",
                tostring(escolhaIsca), tostring(escolhaAnzol), tostring(escolhaBoia)))
            if LISTA_LOJA.definir then LISTA_LOJA.definir() end
        end
    end

    -- tipo: "isca" (Juca) ou "zefa" (anzol/boia). confiavel = veio dos Dados do servidor
    local function avisar(motivo, tipo, confiavel)
        if not autoBuy then return end
        if tipo == "isca" and not escolhaIsca then return end
        if tipo == "zefa" and not escolhaAnzol and not escolhaBoia then return end
        if not confiavel then
            -- se os Dados ja mostram que esta tudo certo, ignora sinais genericos
            if tipo == "isca" and monitorCompra.qtdIsca and monitorCompra.qtdIsca > monitorCompra.minimoIsca then return end
            if tipo == "zefa" and monitorCompra.zefaPresente then return end
        end
        local campo = tipo == "isca" and "precisaIsca" or "precisaZefa"
        if not monitorCompra[campo] then
            monitorCompra[campo] = true
            monitorCompra.compraPendente = true
            print("[PEGASUS] Auto Buy triggered (" .. (tipo == "isca" and "Juca" or "Zefa") .. "): " .. motivo)
        end
    end
    monitorCompra.avisar = avisar

    -- 2) avisos na tela
    local PALAVRAS_ITEM = {"isca", "anzol", "boia"}
    local PALAVRAS_FIM = {"acab", "quebr", "sem ", "esgot", "gast", "perdeu", "nenhuma", "nao tem", "não tem"}
    local function checarTexto(obj)
        local hubGui = PlayerGui:FindFirstChild("PEGASUS_HUB")
        if not autoBuy or not obj.Parent or (hubGui and obj:IsDescendantOf(hubGui)) then return end
        local tela = PlayerGui:FindFirstChild("PescaTelas")
        if tela and obj:IsDescendantOf(tela) and vendendo then return end -- textos da propria loja
        local t = obj.Text:lower()
        local temItem, temFim = false, false
        for _, w in ipairs(PALAVRAS_ITEM) do if t:find(w, 1, true) then temItem = true end end
        for _, w in ipairs(PALAVRAS_FIM) do if t:find(w, 1, true) then temFim = true end end
        if temItem and temFim then
            if t:find("isca", 1, true) then avisar('notice "' .. obj.Text .. '"', "isca") end
            if t:find("anzol", 1, true) or t:find("boia", 1, true) then avisar('notice "' .. obj.Text .. '"', "zefa") end
        end
    end
    connect(PlayerGui.DescendantAdded, function(obj)
        if obj:IsA("TextLabel") then
            task.defer(checarTexto, obj)
            task.delay(0.2, function() if obj.Parent then checarTexto(obj) end end)
        end
    end)
    for _, obj in ipairs(PlayerGui:GetDescendants()) do
        local n = obj.Name:lower()
        if obj:IsA("TextLabel") and (n:find("aviso") or n:find("notif") or n:find("mensagem")) then
            connect(obj:GetPropertyChangedSignal("Text"), function() checarTexto(obj) end)
        end
    end

    task.spawn(function()
        local atributosAntes = {}
        local ultimosDados
        while lifecycle.active do
            task.wait(1)
            if not autoBuy and monitorCompra.copiarVara and monitorCompra.dados ~= ultimosDados then
                ultimosDados = monitorCompra.dados
                if ultimosDados then pcall(copiarDaVara, ultimosDados) end
            end
            if autoBuy and not vendendo then
                -- 1) Dados do servidor
                local dados = monitorCompra.dados
                if dados and dados ~= ultimosDados then
                    ultimosDados = dados
                    if monitorCompra.copiarVara then pcall(copiarDaVara, dados) end
                    local infoIsca
                    local zefaPresente = (escolhaAnzol or escolhaBoia) and true or nil
                    if escolhaIsca then
                        local ok, q = pcall(estadoDoItem, dados, "isca", escolhaIsca)
                        if ok and q then
                            infoIsca = q
                            if q <= monitorCompra.minimoIsca then
                                avisar(escolhaIsca .. (q == 0 and " ran out" or (" x" .. q)), "isca", true)
                            end
                        end
                    end
                    for _, item in ipairs({escolhaAnzol or false, escolhaBoia or false}) do
                        if item then
                            local ok, q = pcall(estadoDoItem, dados, "zefa", item)
                            if ok and q then
                                if q <= 0 then
                                    zefaPresente = nil
                                    avisar(item .. " broke / not owned", "zefa", true)
                                end
                            else
                                zefaPresente = nil -- nao da pra confirmar
                            end
                        end
                    end
                    monitorCompra.qtdIsca = infoIsca
                    monitorCompra.zefaPresente = zefaPresente
                    if not monitorCompra.compraPendente and monitorCompra.statusCompra ~= "Off" and not monitorCompra.statusCompra:find("^Error") then
                        local partes = {}
                        if infoIsca then table.insert(partes, escolhaIsca .. " x" .. infoIsca) end
                        for _, item in ipairs({escolhaAnzol or false, escolhaBoia or false}) do
                            if item then
                                local ok, q = pcall(estadoDoItem, dados, "zefa", item)
                                if ok and q then table.insert(partes, item .. " " .. q) end
                            end
                        end
                        monitorCompra.statusCompra = "Watching" .. (#partes > 0 and (" | " .. table.concat(partes, " | ")) or "")
                    end
                end

                -- 3) atributos da vara
                local vara = pegarVara()
                if vara then
                    local atual = {}
                    for k, v in pairs(vara:GetAttributes()) do
                        local kl = k:lower()
                        if kl:find("isca") or kl:find("anzol") or kl:find("boia") then atual[k] = v end
                    end
                    for k, v in pairs(atributosAntes) do
                        local novo = atual[k]
                        if v and v ~= "" and v ~= 0 and (novo == nil or novo == "" or novo == 0 or novo == false) then
                            avisar("rod attribute " .. k, k:lower():find("isca") and "isca" or "zefa")
                        end
                    end
                    atributosAntes = atual
                end

                -- 4) vara sem resposta: SO um palpite, por isso e opcional (desligado por padrao)
                -- e cada alarme falso dobra o tempo de espera (ate 8x)
                if ligado and monitorCompra.detectarSemMordida then
                    local fator = monitorCompra.fatorStall
                    if monitorCompra.lancesSemMordida >= 6 * fator then
                        monitorCompra.lancesSemMordida = 0
                        monitorCompra.zefaSeIscaOk = true
                        avisar((6 * fator) .. " casts without a bite (guess)", "isca")
                    end
                    if estado == "espera" then
                        monitorCompra.semMordidaDesde = monitorCompra.semMordidaDesde or os.clock()
                        if os.clock() - monitorCompra.semMordidaDesde > 120 * fator then
                            monitorCompra.semMordidaDesde = nil
                            monitorCompra.zefaSeIscaOk = true
                            avisar((2 * fator) .. " min without a bite (guess)", "isca")
                        end
                    else
                        monitorCompra.semMordidaDesde = nil
                    end
                end
            end
        end
    end)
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
principal.Position = UDim2.new(0, 12, 1, -402)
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

local abaGeneral = criarAba("General", 1)
local abaFishing = criarAba("Fishing", 2)
local abaPlayer = criarAba("Player", 3)
local abaLocations = criarAba("Teleport Locations", 4)
local abaPlayers = criarAba("Teleport Players", 5)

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
    local camera = workspace.CurrentCamera
    if camera then monitorCompra.fishingCamera = root.CFrame:ToObjectSpace(camera.CFrame) end
    labelLocalPesca.Text = "Fishing Location: Saved"
end)
local labelCesto = titulo(abaFishing, "Basket: --/" .. Config.MAXIMO_NO_CESTO)

local labelCompra
do
-- AUTO BUY UI
titulo(abaFishing, "Auto Buy")
local botaoAutoBuy = criarBotao(abaFishing, "Auto Buy: OFF")
atualizarBotao(botaoAutoBuy, "Auto Buy", autoBuy)
connect(botaoAutoBuy.MouseButton1Click, function()
    autoBuy = not autoBuy
    monitorCompra.compraPendente = false
    monitorCompra.precisaIsca, monitorCompra.precisaZefa = false, false
    monitorCompra.proximaCompra = 0
    if not autoBuy then monitorCompra.statusCompra = "Off" end
    atualizarBotao(botaoAutoBuy, "Auto Buy", autoBuy)
end)

local seletores = {}
local botaoCopiar
local function criarSeletor(pagina, rotulo, tipo, callback, getter)
    local botao = criarBotao(pagina, "", 34)
    local idx = 0
    local opcoes = LISTA_LOJA[tipo]
    local function render()
        botao.Text = rotulo .. ": " .. (opcoes[idx] or "None")
        botao.BackgroundColor3 = idx > 0 and CORES.roxo or CORES.botao
    end
    local function mudar(passo)
        idx = (idx + passo) % (#opcoes + 1)
        render()
        callback(opcoes[idx])
        if monitorCompra.copiarVara then
            monitorCompra.copiarVara = false
            if botaoCopiar then atualizarBotao(botaoCopiar, "Rebuy what's on the rod", false) end
        end
    end
    render()
    connect(botao.MouseButton1Click, function() mudar(1) end)
    connect(botao.MouseButton2Click, function() mudar(-1) end)
    table.insert(seletores, function(soLer)
        local atual = getter() or nil
        opcoes = LISTA_LOJA[tipo]
        idx = atual and (table.find(opcoes, atual) or 0) or 0
        if atual and idx == 0 and not soLer then callback(nil) end
        render()
    end)
    return botao
end
LISTA_LOJA.atualizar = function()
    for _, f in ipairs(seletores) do f() end
end
LISTA_LOJA.definir = function()
    for _, f in ipairs(seletores) do f(true) end
end

botaoCopiar = criarBotao(abaFishing, "Rebuy what's on the rod: ON", 34)
atualizarBotao(botaoCopiar, "Rebuy what's on the rod", monitorCompra.copiarVara)
connect(botaoCopiar.MouseButton1Click, function()
    monitorCompra.copiarVara = not monitorCompra.copiarVara
    atualizarBotao(botaoCopiar, "Rebuy what's on the rod", monitorCompra.copiarVara)
end)

descricao(abaFishing, "Rebuy ON: copies bait/hook/float from your rod. Clicking an item below switches to manual.")
criarSeletor(abaFishing, "Bait", "isca", function(v) escolhaIsca = v; if v then monitorCompra.semMapa[v] = nil end end, function() return escolhaIsca end)
criarSeletor(abaFishing, "Hook", "anzol", function(v) escolhaAnzol = v end, function() return escolhaAnzol end)
criarSeletor(abaFishing, "Float", "boia", function(v) escolhaBoia = v end, function() return escolhaBoia end)

local botaoPacote = criarBotao(abaFishing, "Bait Pack: x10", 34)
connect(botaoPacote.MouseButton1Click, function()
    monitorCompra.pacoteIsca = monitorCompra.pacoteIsca == 10 and 50 or 10
    botaoPacote.Text = "Bait Pack: x" .. monitorCompra.pacoteIsca
end)

labelCompra = descricao(abaFishing, "Auto Buy: Off")

local botaoDebugLoja = criarBotao(abaFishing, "Debug: Print Shop Info (F9)", 30)
connect(botaoDebugLoja.MouseButton1Click, function()
    print("========== PEGASUS SHOP DEBUG ==========")
    local vara = pegarVara()
    if vara then
        print("Rod:", vara.Name)
        for k, v in pairs(vara:GetAttributes()) do print("  attr", k, "=", tostring(v)) end
    else
        print("Rod: not equipped")
    end
    local ok, dados = pcall(function() return Pedido:InvokeServer("Dados") end)
    if ok and type(dados) == "table" then
        for k, v in pairs(dados) do
            if type(v) == "table" then
                local n, amostra = 0, {}
                for k2, v2 in pairs(v) do
                    n += 1
                    if n <= 6 then table.insert(amostra, tostring(k2) .. "=" .. (type(v2) == "table" and "{...}" or tostring(v2))) end
                end
                print("  Dados." .. tostring(k), "(" .. n .. ")", table.concat(amostra, ", "))
            else
                print("  Dados." .. tostring(k), "=", tostring(v))
            end
        end
    else
        print("  Dados unavailable:", tostring(dados))
    end
    if ok and type(dados) == "table" and type(dados.equip) == "table" then
        local function mostrar(t, recuo, nivel)
            for k, v in pairs(t) do
                if type(v) == "table" and nivel < 4 then
                    print(recuo .. tostring(k) .. ":")
                    mostrar(v, recuo .. "  ", nivel + 1)
                else
                    print(recuo .. tostring(k) .. " = " .. tostring(v))
                end
            end
        end
        print("  Dados.equip:")
        mostrar(dados.equip, "    ", 1)
    end
    if ok and type(dados) == "table" and monitorCompra.estadoDoItem then
        for _, par in ipairs({{"isca", escolhaIsca}, {"zefa", escolhaAnzol}, {"zefa", escolhaBoia}}) do
            if par[2] then
                local q = monitorCompra.estadoDoItem(dados, par[1], par[2])
                print("  Selected " .. par[2] .. " -> id " .. tostring(LISTA_LOJA.ids[par[2]]) .. " | value " .. tostring(q))
            end
        end
    end
    for _, nomeGui in ipairs({"PescaHUD", "PescaTelas"}) do
        local g = PlayerGui:FindFirstChild(nomeGui)
        if g then
            for _, b in ipairs(g:GetDescendants()) do
                if b:IsA("GuiButton") and visivel(b) then
                    print("  " .. nomeGui .. " button:", b:GetFullName(), "|", textoCompleto(b))
                end
            end
        end
    end
    print("=========================================")
end)
monitorCompra.atualizarUI = function()
    atualizarBotao(botaoAutoBuy, "Auto Buy", autoBuy)
    atualizarBotao(botaoCopiar, "Rebuy what's on the rod", monitorCompra.copiarVara)
    LISTA_LOJA.definir()
end
end -- AUTO BUY UI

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
            monitorCompra.alinharCamera()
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

connect(botaoPesca.MouseButton1Click, function()
    if monitorCompra.cancelarRetomada then monitorCompra.cancelarRetomada() end
    alternarPesca()
end)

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
    local pagina = abaFishing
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
rodape.Text = "PEGASUS HUB v12.5 | RightShift"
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
        labelCompra.Text = "Auto Buy: " .. monitorCompra.statusCompra .. " | Purchases: " .. monitorCompra.comprasFeitas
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
    if (monitorCompra.compraManual or LISTA_LOJA.pendente) and (not ligado or estado == "livre") then
        vendendo = true
        local modo = LISTA_LOJA.pendente and "scan" or nil
        LISTA_LOJA.pendente = false
        task.spawn(cicloCompra, true, modo)
        return
    end
    if not ligado then return end

    if not pegarVara() then

        resetarControle()
        estado = "livre"

        -- a vara saiu da mao (respawn, area sem itens...): tenta equipar de novo a cada 3s
        if os.clock() - (monitorCompra.ultimoReequipar or 0) > 3 then
            monitorCompra.ultimoReequipar = os.clock()
            local _, humanoid = obterPersonagem()
            local mochila = Player:FindFirstChildOfClass("Backpack")
            if humanoid and humanoid.Health > 0 and mochila then
                for _, item in ipairs(mochila:GetChildren()) do
                    if item:IsA("Tool") and item:GetAttribute("VaraId") ~= nil then
                        pcall(function() humanoid:EquipTool(item) end)
                        break
                    end
                end
            end
        end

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
            elseif autoBuy and agora >= monitorCompra.proximaCompra and (monitorCompra.compraPendente or (monitorCompra.intervaloBackup > 0 and agora >= monitorCompra.proximoBackup)) then
                vendendo = true
                task.spawn(cicloCompra)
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
    local settings = criarAba("Settings", 6)
    titulo(settings, "Interface Settings")
    local scale = Instance.new("UIScale", principal)
    criarInput(settings, "Interface Scale (%)", 100, function(value)
        value = math.clamp(value, 65, 150)
        scale.Scale = value / 100
        return value
    end)
    local unload = criarBotao(settings, "Unload Hub")
    connect(unload.Activated, function() gui:Destroy() end)
    gui.Destroying:Connect(function()
        lifecycle.active = false
        ligado, antiAFK, autoSell, vendaManual, autoTreasure = false, false, false, false, false
        autoBuy, monitorCompra.compraManual = false, false
        pcall(resetarControle)
        pcall(pararFly)
        speedAtivo = false
        pcall(aplicarSpeed)
        for _, c in ipairs(lifecycle.connections) do c:Disconnect() end
        table.clear(lifecycle.connections)
    end)

end
--==================================================
-- SALVAR CONFIGS + AUTO REJOIN
--==================================================
do
    local HttpService = game:GetService("HttpService")
    local TeleportService = game:GetService("TeleportService")
    local ARQUIVO = "PegasusHub_config.json"
    local SCRIPT = "PegasusHub.lua" -- salve o hub com esse nome na pasta workspace do executor
    local podeArquivo = type(writefile) == "function" and type(readfile) == "function" and type(isfile) == "function"
    local filaTeleporte = (type(queue_on_teleport) == "function" and queue_on_teleport)
        or (type(syn) == "table" and type(syn.queue_on_teleport) == "function" and syn.queue_on_teleport)
        or (type(fluxus) == "table" and type(fluxus.queue_on_teleport) == "function" and fluxus.queue_on_teleport)
    local autoRejoin = true
    local rejoinando = false
    local retomandoPesca = false -- true enquanto espera para religar o Auto Fishing salvo
    monitorCompra.cancelarRetomada = function() retomandoPesca = false end

    --------------------------------------------------
    -- APRENDER COMO O JOGO ENTREGA A VARA
    -- A vara vem do catalogo de itens (ItemDoCatalogo). Quando o jogador pega a vara
    -- no menu, gravamos o pedido que foi pro servidor e repetimos depois do rejoin.
    --------------------------------------------------
    local pedidoVara = nil -- {remote = "caminho", metodo = "FireServer", args = {...}}
    local REMOTES_VARA = {}
    for _, r in ipairs({ReplicatedStorage:FindFirstChild("ItensPedido"), Pesca:FindFirstChild("Acao"), Pedido}) do
        if r then REMOTES_VARA[r] = true end
    end
    local function temVara()
        if pegarVara() then return true end
        local mochila = Player:FindFirstChildOfClass("Backpack")
        if mochila then
            for _, item in ipairs(mochila:GetChildren()) do
                if item:IsA("Tool") and item:GetAttribute("VaraId") ~= nil then return true end
            end
        end
        return false
    end
    -- argumentos -> algo que cabe no JSON (Instance vira caminho)
    local function serializar(v, nivel)
        nivel = nivel or 0
        local t = typeof(v)
        if t == "string" or t == "number" or t == "boolean" then return v end
        if t == "Instance" then return {__inst = v:GetFullName()} end
        if t == "table" and nivel < 3 then
            local out = {}
            for k, x in pairs(v) do
                local sx = serializar(x, nivel + 1)
                if sx == nil then return nil end
                out[tostring(k)] = sx
            end
            return {__tab = out}
        end
        return nil
    end
    local function desserializar(v)
        if type(v) ~= "table" then return v end
        if v.__inst then
            local atual = game
            for parte in tostring(v.__inst):gmatch("[^%.]+") do
                if not (atual == game and parte == game.Name) then
                    atual = atual and atual:FindFirstChild(parte)
                end
            end
            return atual
        end
        if v.__tab then
            local out = {}
            for k, x in pairs(v.__tab) do out[tonumber(k) or k] = desserializar(x) end
            return out
        end
        return v
    end

    local ultimaChamada
    if type(hookmetamethod) == "function" and type(getnamecallmethod) == "function" then
        local original
        local function gancho(self, ...)
            if lifecycle.active and REMOTES_VARA[self] then
                local metodo = getnamecallmethod()
                if (metodo == "FireServer" or metodo == "InvokeServer")
                    and not (type(checkcaller) == "function" and checkcaller()) then
                    local args = table.pack(...)
                    -- ignora consultas de rotina (ex.: Pedido:InvokeServer("Dados"))
                    if args[1] == "Dados" then return original(self, ...) end
                    pcall(function()
                        ultimaChamada = {remote = self, metodo = metodo, args = args, t = os.clock(), tinhaVara = temVara()}
                    end)
                end
            end
            return original(self, ...)
        end
        pcall(function()
            original = hookmetamethod(game, "__namecall", type(newcclosure) == "function" and newcclosure(gancho) or gancho)
        end)
    end
    -- quando a vara aparece logo depois de um pedido (e antes nao tinha), grava esse pedido
    task.spawn(function()
        local tinha = temVara()
        while lifecycle.active do
            task.wait(0.4)
            local agora = temVara()
            if agora and not tinha and ultimaChamada and not ultimaChamada.tinhaVara
                and os.clock() - ultimaChamada.t < 4 then
                local args = {}
                local ok = true
                for i = 1, ultimaChamada.args.n do
                    local sx = serializar(ultimaChamada.args[i])
                    if sx == nil and ultimaChamada.args[i] ~= nil then ok = false; break end
                    args[i] = sx
                end
                if ok then
                    pedidoVara = {remote = ultimaChamada.remote:GetFullName(), metodo = ultimaChamada.metodo,
                        args = args, n = ultimaChamada.args.n}
                    print("[PEGASUS] Learned how to get the rod: " .. pedidoVara.remote .. ":" .. pedidoVara.metodo)
                    if monitorCompra.salvarAgora then monitorCompra.salvarAgora() end
                end
                ultimaChamada = nil
            end
            tinha = agora
        end
    end)
    -- repete o pedido gravado
    monitorCompra.pedirVara = function()
        if not pedidoVara then return false end
        local remote = desserializar({__inst = pedidoVara.remote})
        if not remote then return false end
        local args = {}
        for i = 1, pedidoVara.n or #pedidoVara.args do args[i] = desserializar(pedidoVara.args[i]) end
        return pcall(function()
            if pedidoVara.metodo == "InvokeServer" then
                remote:InvokeServer(table.unpack(args, 1, pedidoVara.n or #args))
            else
                remote:FireServer(table.unpack(args, 1, pedidoVara.n or #args))
            end
        end)
    end

    local function capturar()
        local loc
        if fishingLocation then loc = {fishingLocation:GetComponents()} end
        return {
            versao = 1,
            autoRejoin = autoRejoin,
            autoFishing = ligado or retomandoPesca,
            antiAFK = antiAFK,
            autoSell = autoSell,
            autoTreasure = autoTreasure,
            autoBuy = autoBuy,
            copiarVara = monitorCompra.copiarVara,
            isca = escolhaIsca, anzol = escolhaAnzol, boia = escolhaBoia,
            local_pesca = loc,
            camera_pesca = monitorCompra.fishingCamera and {monitorCompra.fishingCamera:GetComponents()} or nil,
            pedido_vara = pedidoVara,
            posicao_hub = {principal.Position.X.Offset, principal.Position.Y.Offset,
                principal.Position.X.Scale, principal.Position.Y.Scale},
        }
    end

    local ultimoSalvo
    local function salvar()
        if not podeArquivo then return end
        local ok, texto = pcall(function() return HttpService:JSONEncode(capturar()) end)
        if ok and texto ~= ultimoSalvo then
            if pcall(writefile, ARQUIVO, texto) then ultimoSalvo = texto end
        end
    end

    monitorCompra.salvarAgora = function() salvar() end

    local function carregar()
        if not podeArquivo then return nil end
        local ok, cfg = pcall(function()
            if not isfile(ARQUIVO) then return nil end
            return HttpService:JSONDecode(readfile(ARQUIVO))
        end)
        return ok and type(cfg) == "table" and cfg or nil
    end

    titulo(abaGeneral, "Auto Rejoin")
    local botaoRejoin = criarBotao(abaGeneral, "Auto Rejoin: ON")
    local infoRejoin = descricao(abaGeneral, "")
    infoRejoin.Size = UDim2.new(1, -8, 0, 52)
    local function atualizarInfo()
        atualizarBotao(botaoRejoin, "Auto Rejoin", autoRejoin)
        if not podeArquivo then
            infoRejoin.Text = "Your executor can't save files: settings won't be restored."
        elseif filaTeleporte then
            infoRejoin.Text = "Settings saved. Rejoins on disconnect and reloads the hub from " .. SCRIPT .. " (or your autoexec)."
        else
            infoRejoin.Text = "Settings saved. Put the hub in your executor's autoexec folder so it reloads after rejoin."
        end
    end
    atualizarInfo()
    connect(botaoRejoin.MouseButton1Click, function()
        autoRejoin = not autoRejoin
        atualizarInfo()
        salvar()
    end)

    -- reentra no jogo (servidor qualquer; o antigo pode ter caido)
    local function rejoin(motivo)
        if not autoRejoin or rejoinando or not lifecycle.active then return end
        -- nao briga com outro aparelho logado na mesma conta, nem com ban
        local m = tostring(motivo):lower()
        for _, palavra in ipairs({"device", "dispositivo", "another location", "outro local", "same account", "mesma conta", "banned", "banido", "ban "}) do
            if m:find(palavra, 1, true) then
                warn("[PEGASUS] Not rejoining: " .. tostring(motivo))
                return
            end
        end
        rejoinando = true
        salvar()
        warn("[PEGASUS] Disconnected (" .. tostring(motivo) .. "), rejoining...")
        if filaTeleporte then
            pcall(filaTeleporte, [[
                if not game:IsLoaded() then game.Loaded:Wait() end
                task.wait(5)
                if isfile and isfile("]] .. SCRIPT .. [[") and not game:GetService("Players").LocalPlayer:WaitForChild("PlayerGui"):FindFirstChild("PEGASUS_HUB") then
                    loadstring(readfile("]] .. SCRIPT .. [["))()
                end
            ]])
        end
        task.spawn(function()
            task.wait(3)
            while autoRejoin do
                pcall(function() TeleportService:Teleport(game.PlaceId, Player) end)
                task.wait(15)
            end
        end)
    end

    -- detecta a tela de "Desconectado" / kick do Roblox
    connect(GuiService.ErrorMessageChanged, function(mensagem)
        if mensagem and mensagem ~= "" then rejoin(mensagem) end
    end)
    pcall(function()
        local overlay = game:GetService("CoreGui"):WaitForChild("RobloxPromptGui", 5):WaitForChild("promptOverlay", 5)
        connect(overlay.ChildAdded, function(filho)
            if filho.Name == "ErrorPrompt" then rejoin("error prompt") end
        end)
    end)
    connect(Player.OnTeleport, function(estadoTp)
        if estadoTp == Enum.TeleportState.Failed and rejoinando then
            rejoinando = false
            task.delay(5, function() rejoin("teleport failed") end)
        end
    end)

    -- salva a cada 10s (so grava se algo mudou)
    task.spawn(function()
        while lifecycle.active do
            task.wait(10)
            if lifecycle.active then salvar() end
        end
    end)

    -- restaura as configs salvas
    local cfg = carregar()
    if cfg then
        if cfg.autoRejoin ~= nil then autoRejoin = cfg.autoRejoin == true end
        atualizarInfo()
        antiAFK = cfg.antiAFK == true
        if antiAFK then ultimoAFK = os.clock() - 60 end
        atualizarBotao(botaoAFK, "Anti-AFK", antiAFK)
        autoSell = cfg.autoSell == true
        atualizarBotao(botaoVenda, "Auto Sell", autoSell)
        autoTreasure = cfg.autoTreasure == true
        atualizarBotao(botaoBau, "Auto Treasure", autoTreasure)
        if cfg.copiarVara ~= nil then monitorCompra.copiarVara = cfg.copiarVara == true end
        escolhaIsca, escolhaAnzol, escolhaBoia = cfg.isca, cfg.anzol, cfg.boia
        autoBuy = cfg.autoBuy == true
        if monitorCompra.atualizarUI then pcall(monitorCompra.atualizarUI) end
        if type(cfg.posicao_hub) == "table" and #cfg.posicao_hub == 4 then
            local p = cfg.posicao_hub
            principal.Position = UDim2.new(tonumber(p[3]) or 0, tonumber(p[1]) or 12, tonumber(p[4]) or 1, tonumber(p[2]) or -402)
            task.delay(0.5, function()
                local tela, pos, tam = gui.AbsoluteSize, principal.AbsolutePosition, principal.AbsoluteSize
                if pos.X < 0 or pos.Y < 0 or pos.X + tam.X > tela.X + 1 or pos.Y + 70 > tela.Y then
                    principal.Position = UDim2.new(0, 12, 1, -402) -- fora da tela: volta pro canto
                end
            end)
        end
        if type(cfg.pedido_vara) == "table" and type(cfg.pedido_vara.remote) == "string" then
            pedidoVara = cfg.pedido_vara
        end
        if type(cfg.local_pesca) == "table" and #cfg.local_pesca == 12 then
            fishingLocation = CFrame.new(table.unpack(cfg.local_pesca))
            labelLocalPesca.Text = "Fishing Location: Saved"
            if type(cfg.camera_pesca) == "table" and #cfg.camera_pesca == 12 then
                monitorCompra.fishingCamera = CFrame.new(table.unpack(cfg.camera_pesca))
            end
        end
        print("[PEGASUS] Settings restored")
        -- liga o Auto Fishing quando o personagem e a vara estiverem prontos
        if cfg.autoFishing then
            retomandoPesca = true
            task.spawn(function()
                local inicio = os.clock()
                local ultimoAviso = 0
                local ultimoTeleporte = 0
                local ultimoPedidoVara = 0
                while lifecycle.active and retomandoPesca and not ligado do
                    local char, humanoid, root = obterPersonagem()
                    -- 1o: sai do spawn e vai pro local de pesca salvo (a vara pode so aparecer/equipar la)
                    if root and humanoid and humanoid.Health > 0 and fishingLocation
                        and os.clock() - ultimoTeleporte > 20
                        and (root.Position - fishingLocation.Position).Magnitude > 15 then
                        ultimoTeleporte = os.clock()
                        print("[PEGASUS] Resuming: going to the fishing spot")
                        root.AssemblyLinearVelocity = Vector3.zero
                        root.AssemblyAngularVelocity = Vector3.zero
                        root.CFrame = fishingLocation
                        monitorCompra.alinharCamera()
                        task.wait(3)
                    end
                    -- sem vara: pede ao servidor do mesmo jeito que o jogador pediu da ultima vez
                    if char and humanoid and humanoid.Health > 0 and not temVara()
                        and pedidoVara and os.clock() - ultimoPedidoVara > 8 then
                        ultimoPedidoVara = os.clock()
                        print("[PEGASUS] Resuming: asking the game for the rod")
                        monitorCompra.pedirVara()
                        task.wait(2)
                    end
                    local mochila = Player:FindFirstChildOfClass("Backpack")
                    local temVara = pegarVara()
                    if not temVara and mochila then
                        for _, item in ipairs(mochila:GetChildren()) do
                            if item:IsA("Tool") and item:GetAttribute("VaraId") ~= nil then temVara = item; break end
                        end
                    end
                    local motivo
                    if not char or not humanoid or not root then motivo = "waiting for character"
                    elseif humanoid.Health <= 0 then motivo = "character dead"
                    elseif not temVara then
                        if not pedidoVara then
                            motivo = "no rod yet - pick the rod in the game menu once so the hub learns how"
                        else
                            motivo = "no rod yet (asked the game, waiting)"
                        end
                        if not fishingLocation then motivo = motivo .. " | no fishing location saved" end
                    elseif flyAtivo then motivo = "Fly is on"
                    elseif vendendo then motivo = "busy (selling/buying)"
                    end
                    if not motivo and temVara.Parent ~= char then
                        pcall(function() humanoid:EquipTool(temVara) end)
                        local limiteEquip = os.clock() + 4
                        repeat task.wait(0.2) until temVara.Parent == char or os.clock() > limiteEquip
                        if temVara.Parent ~= char then motivo = "rod won't equip here" end
                    end
                    if not motivo then
                        task.wait(1)
                        if not ligado and lifecycle.active then alternarPesca() end
                        if ligado then
                            print("[PEGASUS] Auto Fishing resumed")
                        else
                            motivo = "toggle did not turn on"
                        end
                    end
                    if motivo and os.clock() - ultimoAviso > 10 then
                        ultimoAviso = os.clock()
                        print("[PEGASUS] Resuming Auto Fishing: " .. motivo)
                    end
                    if os.clock() - inicio > 300 then
                        warn("[PEGASUS] Could not resume Auto Fishing after 5 min (" .. tostring(motivo) .. ")")
                        break
                    end
                    task.wait(2)
                end
                retomandoPesca = false
                salvar()
            end)
        end
    end
    salvar()
end

selecionarAba("General")

print("======================================")
print("PEGASUS HUB v12.5")
print("Generic Voice Game")
print("Script carregado!")
print("K - Auto Fishing")
print("F - Fly")
print("RightShift - Interface")
print("======================================")
