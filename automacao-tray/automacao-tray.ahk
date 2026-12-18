#Requires AutoHotkey v2.0
#SingleInstance Force
#Include %A_ScriptDir%\OCR.ahk
; =====================================================================
;  AUTOMAÇÃO TRAY  -  notebook do caixa (laptop-pnv34uuv, tela 1366x768)
;
;  PARTE 1  A7Pharma: abre, entra, gera o relatório "Análise de Orçamento"
;           com o perfil "Automacao Tray" (Status Confirmado, Depósito
;           Central) e imprime na Epson.
;  PARTE 2  PDV: abre, entra, fecha os comunicados e confirma as vendas
;           TRAY uma a uma. Lê a tela (OCR do Windows) para só pegar
;           linhas com Forma Pgto = TRAY e confere "TRAY" no Fechamento
;           antes de confirmar. Outras formas de pagamento são ignoradas.
;
;  A ordem importa: depois de finalizada no PDV, a venda sai do status
;  Confirmado e some do relatório. Se o relatório falhar, o PDV não é
;  mexido (CONFIRMAR_PDV_SE_RELATORIO_FALHAR).
;
;  COMO USAR
;   1. Instale o AutoHotkey v2 (autohotkey.com).
;   2. Deixe este arquivo e o OCR.ahk juntos na mesma pasta.
;   3. Preencha a CONFIGURAÇÃO abaixo (usuários e senhas).
;   4. Primeira vez: MODO_PASSO_A_PASSO := true, olhando a tela.
;      Cada venda confirmada emite nota fiscal e NÃO dá para desfazer.
;   5. Agende (Prompt de Comando; ajuste horário e pasta):
;      schtasks /create /tn "Automacao Tray" /sc daily /st 06:30
;        /tr "\"C:\Program Files\AutoHotkey\v2\AutoHotkey64.exe\" \"C:\Users\drugs\Documents\Automacao Tray\automacao-tray.ahk\""
;   No horário: notebook ligado na tomada, sem suspender, sessão do
;   Windows aberta e desbloqueada, A7Pharma e PDV FECHADOS.
; =====================================================================

SetTitleMatchMode 2
SetKeyDelay 60, 40
SetDefaultMouseSpeed 0
CoordMode "Mouse", "Screen"
CoordMode "Pixel", "Screen"

; ============================ CONFIGURAÇÃO ===========================
A7_EXE      := "C:\Alpha7\A7Pharma\A7Pharma.exe"
A7_USUARIO  := "340"                 ; usuário do A7Pharma - troque aqui
A7_SENHA    := ""                    ; senha desse usuário
PERFIL      := "Automacao Tray"      ; perfil do relatório (Público)
IMPRESSORA  := "EPSON L3150 Series"  ; troque aqui se a impressora mudar

PDV_EXE     := "C:\Alpha7\A7Pharma-PDV\A7Pharma-PDV.exe"
PDV_USUARIO := "340"                 ; usuário do PDV - troque aqui
PDV_SENHA   := ""                    ; senha desse usuário

MODO_PASSO_A_PASSO := true                  ; true = pergunta antes de cada passo
CONFIRMAR_PDV_SE_RELATORIO_FALHAR := false  ; false = sem relatório, não mexe no PDV
MAX_VENDAS  := 60                           ; trava de segurança por execução
LOG_ARQ     := A_ScriptDir "\automacao-tray.log"
; =====================================================================

; ---------- medidas feitas no notebook (janelas maximizadas) ----------
; A7Pharma
P_MENU       := [17, 37]
P_BUSCA      := [473, 81]
P_PERFIS     := [114, 159]
P_CARREGAR   := [149, 183]
P_ATUALIZAR  := [1318, 246]
P_ICONE_IMPR := [38, 243]
FECHAR_X     := 1320          ; botão Fechar: 18 px acima do fim da área útil
R_PERFIL_FILTRO := [648, 44]  ; dentro da janela "Perfil de Filtros"
R_PERFIL_LINHA1 := [395, 83]
R_PERFIL_OK     := [696, 448]
R_LOGIN_USUARIO := [321, 68]  ; dentro da janela "Login - ..." do A7Pharma
R_LOGIN_SENHA   := [321, 96]
R_BLOQ_USUARIO  := [181, 116] ; dentro de "Bloqueio por Inatividade"
R_BLOQ_SENHA    := [181, 144]
R_IMPRIMIR_BTN  := [363, 354] ; dentro da janela "Imprimir"
; PDV
PDV_ICONE    := [509, 81]     ; ícone "?" roxo da tela inicial
COR_ROXO     := 0x652178
COR_FAIXA    := 0x284A8A      ; faixa azul "Abrir Orçamento"/"Comunicados"
LISTA_X1 := 11, LISTA_Y1 := 155, LISTA_X2 := 1226
COL_PGTO_X1 := 440, COL_PGTO_X2 := 612     ; coluna Forma Pgto
COL_IDENT_X1 := 120, COL_IDENT_X2 := 318   ; coluna Ident.
CLIQUE_LINHA_X := 740                      ; parte vazia da linha (Detalhe Pgto)

A7_HWND := 0, PDV_HWND := 0
IMPRESSORA_ANTERIOR := ""
VENDAS := 0, CONFIRMADAS := []
INICIO := A_Now
OnExit((*) => RestaurarImpressora())

; ============================== GERAL ================================
Log(t) {
    FileAppend(FormatTime(, "yyyy-MM-dd HH:mm:ss") "  " t "`n", LOG_ARQ, "UTF-8")
}

Falha(t) {
    throw Error(t)
}

Confirma(t) {
    if MODO_PASSO_A_PASSO {
        r := MsgBox(t "`n`nOK = continuar   |   Cancelar = parar tudo", "Automação Tray (teste)", "OKCancel 4096")
        if r = "Cancel" {
            Log("Parado por você no modo passo a passo.")
            ExitApp
        }
    }
}

Espera(fn, segundos) {
    fim := A_TickCount + segundos * 1000
    while A_TickCount < fim {
        if fn()
            return true
        Sleep 500
    }
    return false
}

AreaUtilBaixo() {
    MonitorGetWorkArea(MonitorGetPrimary(), , , , &b)
    return b
}

CorPerto(cx, cy, cor, raio, variacao) {
    try
        return PixelSearch(&px, &py, cx - raio, cy - raio, cx + raio, cy + raio, cor, variacao)
    catch
        return false
}

Branco(x, y) {
    c := PixelGetColor(x, y)
    return ((c >> 16) & 0xFF) >= 250 && ((c >> 8) & 0xFF) >= 250 && (c & 0xFF) >= 250
}

LerTela(x, y, w, h, escala := 1) {
    try
        return OCR.FromRect(x, y, w, h, {scale: escala})
    catch as e
        Falha("Não consegui ler a tela (OCR do Windows): " e.Message)
}

; janela pelo título, só do programa certo (A7Pharma ou PDV, os dois usam javaw)
JanelaDe(titulo, prog) {
    marca := (prog = "PDV") ? "\A7Pharma-PDV\" : "\A7Pharma\"
    for hwnd in WinGetList(titulo " ahk_exe javaw.exe") {
        try {
            if InStr(WinGetProcessPath(hwnd), marca)
                return hwnd
        }
    }
    return 0
}

EsperarJanela(titulo, prog, segundos) {
    fim := A_TickCount + segundos * 1000
    loop {
        if (hwnd := JanelaDe(titulo, prog))
            return hwnd
        if A_TickCount > fim
            return 0
        Sleep 500
    }
}

VisivelPos(hwnd, &x, &y) {
    rect := Buffer(16, 0)
    if !DllCall("dwmapi\DwmGetWindowAttribute", "Ptr", hwnd, "UInt", 9, "Ptr", rect, "UInt", 16) {
        x := NumGet(rect, 0, "Int"), y := NumGet(rect, 4, "Int")
        return
    }
    WinGetPos(&x, &y, , , hwnd)
}

ClicarNaJanela(hwnd, rel) {
    VisivelPos(hwnd, &x, &y)
    Click x + rel[1], y + rel[2]
}

Maximizar(hwnd) {
    WinGetPos(&x, &y, , , hwnd)
    if WinGetMinMax(hwnd) != 1 || x < -20 || y < -20 || x > 100 || y > 100 {
        WinRestore(hwnd)
        Sleep 500
        WinMove(0, 0, , , hwnd)
        WinMaximize(hwnd)
        Sleep 1500
    }
}

; ============================ IMPRESSORA =============================
ImpressoraPadrao() {
    tam := 0
    DllCall("winspool.drv\GetDefaultPrinterW", "Ptr", 0, "UInt*", &tam)
    if !tam
        return ""
    buf := Buffer(tam * 2, 0)
    if !DllCall("winspool.drv\GetDefaultPrinterW", "Ptr", buf, "UInt*", &tam)
        return ""
    return StrGet(buf, "UTF-16")
}

DefinirImpressora(nome) {
    return DllCall("winspool.drv\SetDefaultPrinterW", "Str", nome)
}

RestaurarImpressora() {
    global IMPRESSORA_ANTERIOR
    if IMPRESSORA_ANTERIOR != "" && IMPRESSORA_ANTERIOR != IMPRESSORA {
        DefinirImpressora(IMPRESSORA_ANTERIOR)
        Log("Impressora padrão voltou para: " IMPRESSORA_ANTERIOR)
    }
    IMPRESSORA_ANTERIOR := ""
}

; ============================= A7PHARMA ==============================
MenuA7Aberto() {
    return CorPerto(175, 330, 0xFFFFFF, 3, 6) && CorPerto(200, 330, 0x0D2D76, 3, 30)
}

RelatorioPronto() {
    return !MenuA7Aberto() && CorPerto(300, 300, 0xFFFFFF, 8, 3)
}

PreencherLogin(hwnd, posUsuario, posSenha, usuario, senha) {
    WinActivate(hwnd)
    Sleep 700
    ClicarNaJanela(hwnd, posUsuario)
    Send "^a"
    Send "{Text}" usuario
    ClicarNaJanela(hwnd, posSenha)
    Send "^a"
    Send "{Text}" senha
    Send "{Enter}"
}

DesbloquearA7() {
    h := JanelaDe("Bloqueio por Inatividade", "A7")
    if !h
        return
    Log("A7Pharma bloqueado por inatividade; desbloqueando.")
    Confirma("O A7Pharma está bloqueado por inatividade. Vou digitar usuário e senha.")
    PreencherLogin(h, R_BLOQ_USUARIO, R_BLOQ_SENHA, A7_USUARIO, A7_SENHA)
    if !WinWaitClose(h, , 20)
        Falha("Não consegui desbloquear o A7Pharma (usuário/senha certos?).")
    Sleep 1500
}

FecharComunicadosA7() {
    Loop 5 {
        h := JanelaDe("Informação de Comunicado", "A7")
        if !h
            return
        WinClose(h)
        Sleep 800
    }
}

AtivarA7() {
    DesbloquearA7()
    FecharComunicadosA7()
    WinActivate(A7_HWND)
    WinWaitActive(A7_HWND, , 5)
}

ClicarA7(p) {
    AtivarA7()
    Click p[1], p[2]
}

ParteRelatorio() {
    global A7_HWND, IMPRESSORA_ANTERIOR
    if A7_SENHA = ""
        Falha("Preencha A7_SENHA na configuração.")

    ; 1) abrir / entrar
    A7_HWND := JanelaDe("A7 Pharma - ", "A7")
    if !A7_HWND && !JanelaDe("Bloqueio por Inatividade", "A7") {
        if !JanelaDe("Login - ", "A7") {
            Log("Abrindo o A7Pharma.")
            SplitPath(A7_EXE, , &pasta)
            Run(A7_EXE, pasta)
        }
        h := EsperarJanela("Login - ", "A7", 180)
        if !h
            Falha("A tela de login do A7Pharma não apareceu em 3 minutos.")
        Sleep 1500
        Confirma("Vou preencher usuário e senha no login do A7Pharma.")
        PreencherLogin(h, R_LOGIN_USUARIO, R_LOGIN_SENHA, A7_USUARIO, A7_SENHA)
    }
    A7_HWND := EsperarJanela("A7 Pharma - ", "A7", 180)
    if !A7_HWND
        Falha("A janela principal do A7Pharma não abriu (senha certa?).")
    Sleep 4000
    AtivarA7()
    Maximizar(A7_HWND)
    AtivarA7()

    ; 2) Relatório > Venda > Orçamento pela busca do menu
    Confirma("Vou abrir o menu, buscar 'rel ven orc' e abrir Relatório > Venda > Orçamento.")
    if !MenuA7Aberto() {
        ClicarA7(P_MENU)
        if !Espera(MenuA7Aberto, 6)
            Falha("O menu do A7Pharma não abriu.")
    }
    ClicarA7(P_BUSCA)
    Send "^a"
    Send "{Text}rel ven orc"
    Sleep 2000
    Loop 3 {
        Send "{Enter}"
        if Espera(() => !MenuA7Aberto(), 4)
            break
    }
    if MenuA7Aberto()
        Falha("O relatório não abriu pela busca do menu.")
    Sleep 4000

    ; 3) carregar o perfil
    Confirma("Vou carregar o perfil '" PERFIL "' (Perfis > Carregar).")
    ClicarA7(P_PERFIS)
    Sleep 800
    ClicarA7(P_CARREGAR)
    h := EsperarJanela("Perfil de Filtros", "A7", 10)
    if !h
        Falha("A janela 'Perfil de Filtros' não abriu.")
    WinActivate(h)
    Sleep 800
    ClicarNaJanela(h, R_PERFIL_FILTRO)
    Send "^a"
    Send "{Text}" PERFIL
    Sleep 1500
    ClicarNaJanela(h, R_PERFIL_LINHA1)
    Sleep 500
    ClicarNaJanela(h, R_PERFIL_OK)
    if !WinWaitClose(h, , 10)
        Falha("Não consegui carregar o perfil '" PERFIL "'.")
    Sleep 1500
    AtivarA7()
    if !InStr(LerTela(95, 150, 260, 20, 2).Text, "Automacao")
        Falha("O perfil '" PERFIL "' não aparece como carregado. Parei antes de gerar.")

    ; 4) gerar e conferir que é um relatório novo
    Confirma("Perfil carregado. Vou clicar em Atualizar para gerar o relatório.")
    ClicarA7(P_ATUALIZAR)
    Sleep 5000
    if !Espera(RelatorioPronto, 90)
        Falha("O relatório não apareceu em 90 s. Nada foi impresso.")
    Sleep 1500
    t := LerTela(980, 402, 370, 26, 2).Text
    if !RegExMatch(t, "(\d{2})/(\d{2})/(\d{4})\s*(\d{2}):(\d{2})", &m)
        Falha("Não consegui ler a hora de impressão do relatório. Nada foi impresso.")
    gerado := m[3] m[2] m[1] m[4] m[5] "00"
    if DateDiff(A_Now, gerado, "Minutes") > 10 || DateDiff(gerado, INICIO, "Minutes") < -1
        Falha("O relatório na tela não é desta execução (" m[0] "). Nada foi impresso.")
    Log("Relatório gerado: " m[0])

    ; 5) imprimir na impressora escolhida
    IMPRESSORA_ANTERIOR := ImpressoraPadrao()
    if IMPRESSORA_ANTERIOR != IMPRESSORA {
        if !DefinirImpressora(IMPRESSORA) || ImpressoraPadrao() != IMPRESSORA {
            RestaurarImpressora()
            Falha("Não achei a impressora '" IMPRESSORA "'. Confira o nome na configuração.")
        }
    }
    ClicarA7(P_ICONE_IMPR)
    h := EsperarJanela("Imprimir", "A7", 20)
    if !h {
        RestaurarImpressora()
        Falha("A janela de impressão não abriu.")
    }
    WinActivate(h)
    Sleep 1000
    Confirma("Janela de impressão aberta. Confira se a impressora marcada é " IMPRESSORA ". OK = imprimir.")
    WinActivate(h)
    Send "{Enter}"
    if !WinWaitClose(h, , 10) {
        ClicarNaJanela(h, R_IMPRIMIR_BTN)
        if !WinWaitClose(h, , 10) {
            RestaurarImpressora()
            Falha("Não consegui confirmar a impressão.")
        }
    }
    Sleep 6000
    RestaurarImpressora()
    Log("Relatório enviado para " IMPRESSORA ".")

    ; 6) fechar só a aba do relatório
    ClicarA7([FECHAR_X, AreaUtilBaixo() - 18])
    Sleep 1000
}

; =============================== PDV =================================
FocoPDV() {
    if PDV_HWND && WinExist(PDV_HWND) {
        WinActivate(PDV_HWND)
        WinWaitActive(PDV_HWND, , 5)
    }
}

NoMenuPDV() {
    return CorPerto(PDV_ICONE[1], PDV_ICONE[2], COR_ROXO, 10, 35)
}

LogadoPDV() {
    b := AreaUtilBaixo()
    try
        return PixelSearch(&px, &py, 398, b - 15, 430, b - 3, 0x000000, 90)
    catch
        return false
}

LoginPDVAberto() {
    return Branco(862, 268) && Branco(884, 268) && Branco(872, 288)
}

; lê a tela do PDV e diz em que tela ele está
EstadoPDV(&texto := "") {
    if NoMenuPDV() && !LoginPDVAberto()
        return "MENU"
    texto := LerTela(0, 0, A_ScreenWidth, AreaUtilBaixo()).Text
    if InStr(texto, "Finalizada")
        return "FINALIZADA"
    if InStr(texto, "processando")
        return "PROCESSANDO"
    if InStr(texto, "Fechamento da Venda")
        return "FECHAMENTO"
    if InStr(texto, "Consumidor")
        return "CONSUMIDOR"
    if InStr(texto, "Remetente")
        return "COMUNICADOS"
    if InStr(texto, "Pgto") && InStr(texto, "Identifica")
        return "LISTA"
    if InStr(texto, "Finalizar Venda")
        return "VENDA"
    return "OUTRO"
}

LinhaCiano(y) {
    c := PixelGetColor(CLIQUE_LINHA_X, y)
    r := (c >> 16) & 0xFF, g := (c >> 8) & 0xFF, b := c & 0xFF
    return r >= 160 && r <= 210 && g >= 228 && b >= 210
}

; acha a primeira linha da lista com Forma Pgto = TRAY (lendo o texto)
AcharLinhaTray(&y, &ident) {
    res := LerTela(LISTA_X1, LISTA_Y1, LISTA_X2 - LISTA_X1, AreaUtilBaixo() - 100 - LISTA_Y1, 1.5)
    y := 0
    for w in res.Words {
        if StrUpper(Trim(w.Text, " .,:;")) = "TRAY" && w.x >= COL_PGTO_X1 && w.x < COL_PGTO_X2 {
            cy := w.y + w.h // 2
            if LinhaCiano(cy) && (!y || cy < y)
                y := cy
        }
    }
    if !y
        return false
    ident := "?"
    for w in res.Words
        if Abs(w.y + w.h // 2 - y) <= 8 && w.x >= COL_IDENT_X1 && w.x < COL_IDENT_X2
            ident := w.Text
    return true
}

LoginPDV() {
    if PDV_SENHA = ""
        Falha("Preencha PDV_SENHA na configuração.")
    FocoPDV()
    if !LoginPDVAberto() {
        Send "^l"
        if !Espera(LoginPDVAberto, 10)
            Falha("A tela de login do PDV não abriu.")
    }
    Confirma("Vou fazer login no PDV com o usuário " PDV_USUARIO ".")
    FocoPDV()
    Sleep 500
    Send "^a"
    Send "{Text}" PDV_USUARIO
    Send "{Tab}"
    Send "{Text}" PDV_SENHA
    Send "{Enter}"
    if !Espera(() => LogadoPDV() && !LoginPDVAberto(), 30)
        Falha("Não consegui entrar no PDV (usuário/senha certos?).")
    Log("Login no PDV feito.")
    Sleep 3000
}

ChegarNoMenuPDV() {
    Loop 8 {
        FocoPDV()
        st := EstadoPDV()
        if st = "MENU" && LogadoPDV()
            return
        if LoginPDVAberto() || (st = "MENU" && !LogadoPDV()) {
            LoginPDV()
            continue
        }
        if st = "COMUNICADOS" || st = "LISTA" {
            Log("Fechando a tela " st " do PDV com ESC.")
            Send "{Esc}"
            Sleep 2000
            continue
        }
        Sleep 3000
    }
    Falha("Não consegui chegar na tela inicial do PDV (a das teclas F1, F2...).")
}

; depois de abrir o orçamento: F1 / ENT conforme a tela, até voltar ao menu
FinalizarVenda(ident) {
    inicio := A_TickCount, ultimaTecla := 0, ultimoEstado := "", vezesLista := 0
    loop {
        if A_TickCount - inicio > 180000
            Falha("A venda " ident " passou de 3 minutos sem terminar. Parei para você conferir.")
        FocoPDV()
        st := EstadoPDV(&texto)
        if st = "MENU"
            return
        mudou := (st != ultimoEstado)
        ultimoEstado := st
        espera := A_TickCount - ultimaTecla
        switch st {
            case "VENDA", "CONSUMIDOR":
                if mudou || espera > 6000 {
                    Confirma("Tela " st " do pedido " ident ". Vou apertar F1.")
                    FocoPDV()
                    Send "{F1}"
                    ultimaTecla := A_TickCount
                }
            case "FECHAMENTO":
                if !InStr(texto, "TRAY")
                    Falha("O pagamento do pedido " ident " não aparece como TRAY. Parei sem confirmar.")
                if mudou || espera > 10000 {
                    Confirma("Fechamento da Venda do pedido " ident " (TRAY). Vou apertar ENT para confirmar e emitir a nota.")
                    FocoPDV()
                    Send "{Enter}"
                    ultimaTecla := A_TickCount
                }
            case "FINALIZADA":
                if mudou || espera > 5000 {
                    FocoPDV()
                    Send "{Enter}"
                    ultimaTecla := A_TickCount
                }
            case "LISTA":
                vezesLista += 1
                if vezesLista > 3
                    Falha("O pedido " ident " não abriu a partir da lista.")
                FocoPDV()
                Send "{Enter}"
                ultimaTecla := A_TickCount
            case "COMUNICADOS":
                Falha("Apareceu a tela de Comunicados no meio da venda " ident ". Parei.")
        }
        Sleep 1200
    }
}

PartePDV() {
    global PDV_HWND, VENDAS
    PDV_HWND := JanelaDe("PDV - NF-e", "PDV")
    if !PDV_HWND {
        Log("Abrindo o PDV.")
        SplitPath(PDV_EXE, , &pasta)
        Run(PDV_EXE, pasta)
        PDV_HWND := EsperarJanela("PDV - NF-e", "PDV", 240)
        if !PDV_HWND
            Falha("O PDV não abriu em 4 minutos.")
        Sleep 5000
    }
    FocoPDV()
    Maximizar(PDV_HWND)
    if !Espera(() => NoMenuPDV() || LoginPDVAberto(), 90)
        Falha("Não encontrei a tela inicial do PDV.")
    ChegarNoMenuPDV()

    Loop MAX_VENDAS {
        ChegarNoMenuPDV()
        Confirma("Vou apertar F2 (Abrir Orçamento).")
        FocoPDV()
        Send "{F2}"
        if !Espera(() => CorPerto(468, 51, COR_FAIXA, 6, 15), 10)
            Falha("A lista de orçamentos não abriu.")
        Sleep 1500

        if !AcharLinhaTray(&y, &ident) {
            Log("Nenhuma venda TRAY restante na lista.")
            FocoPDV()
            Send "{Esc}"
            Sleep 2000
            break
        }
        Confirma("Achei o pedido TRAY " ident ". Vou selecionar e apertar ENT para abrir.")
        FocoPDV()
        Click CLIQUE_LINHA_X, y
        Sleep 600
        Send "{Enter}"
        Sleep 2000
        FinalizarVenda(ident)
        VENDAS += 1
        CONFIRMADAS.Push(ident)
        Log("Venda TRAY confirmada: " ident " (total nesta execução: " VENDAS ")")
    }
}

; ============================== INÍCIO ===============================
Rodar(fn, nome) {
    try {
        fn()
        return true
    } catch as e {
        Log(nome ": PAROU - " e.Message)
        if MODO_PASSO_A_PASSO
            MsgBox(nome ": parou.`n`n" e.Message, "Automação Tray", "4096")
        return false
    }
}

Log("==== início ====")
if A_ScreenDPI != 96 || A_ScreenWidth != 1366 || A_ScreenHeight != 768 {
    Log("Tela " A_ScreenWidth "x" A_ScreenHeight " a " A_ScreenDPI " dpi; as posições foram medidas em 1366x768 a 100%. Parei.")
    ExitApp
}

okRelatorio := Rodar(ParteRelatorio, "Relatório")
if okRelatorio || CONFIRMAR_PDV_SE_RELATORIO_FALHAR
    Rodar(PartePDV, "PDV")
else
    Log("PDV não foi mexido porque o relatório falhou.")

lista := ""
for i, id in CONFIRMADAS
    lista .= (i > 1 ? ", " : "") id
fimMsg := "Fim. Relatório: " (okRelatorio ? "ok" : "falhou") " | Vendas TRAY confirmadas: " VENDAS (VENDAS ? " (" lista ")" : "")
Log(fimMsg)
if MODO_PASSO_A_PASSO
    MsgBox(fimMsg, "Automação Tray", "4096")
ExitApp
