#Requires AutoHotkey v2.0
#SingleInstance Ignore
#Warn All, OutputDebug
#Include %A_ScriptDir%\OCR.ahk
; =====================================================================
;  AUTOMAÇÃO TRAY  -  notebook do caixa (laptop-pnv34uuv, tela 1366x768)
;  Versão 3.9, de 28/12/2026
;
;  PARTE 1  A7Pharma: abre, entra, gera o relatório "Análise de Orçamento"
;           com o perfil "Automacao Tray" (Status Confirmado, Depósito
;           Central, Mês Atual), salva a lista de pedidos dele num
;           arquivo CSV e imprime na Epson. Logo depois imprime a lista
;           de itens: quanto saiu de cada produto, somando todos os
;           pedidos do relatório.
;  PARTE 2  PDV: abre, entra, fecha os comunicados e fecha as vendas TRAY
;           uma a uma, SÓ as dos pedidos que saíram no relatório (pelo
;           número, lido do CSV). Não compara preço. Cada venda é fechada UMA vez só,
;           e a prova de que fechou certo é o pedido sair da lista:
;            1. marca a linha do pedido e confere se foi ela que marcou;
;            2. abre, espera todos os produtos entrarem na tela;
;            3. confere que o pagamento é TRAY e confirma;
;            4. espera "Venda Finalizada" e volta à tela inicial;
;            5. abre a lista de novo: o pedido tem que ter saído dela.
;           Pedido que continua na lista não é fechado de novo: vai para a
;           parte "conferir à mão" do resumo.
;           Outras formas de pagamento são ignoradas. Pedido que dá aviso ao
;           abrir (ex.: cidade sem código IBGE) é pulado e listado no fim.
;
;  NO FIM   grava um resumo na pasta "Resumos" (abre no navegador, dá para
;           imprimir): hora do relatório, vendas confirmadas, o que é para
;           conferir, o que não estava no relatório e o que foi pulado.
;           A lista de itens fica na mesma pasta.
;
;  A ordem importa: depois de finalizada no PDV, a venda sai do status
;  Confirmado e some do relatório. Se o relatório falhar, o PDV não é
;  mexido (CONFIRMAR_PDV_SE_RELATORIO_FALHAR).
;
;  COMO USAR
;   1. Instale o AutoHotkey v2 (autohotkey.com).
;   2. Deixe esta pasta inteira num lugar fixo, ex.: C:\Automacao Tray
;      (automacao-tray.ahk, OCR.ahk e criar-tarefa-agendada.cmd juntos).
;   3. Preencha a CONFIGURAÇÃO abaixo (usuários e senhas).
;   4. Siga esta ordem no MODO:
;        "ENSAIO"      lê tudo e não confirma nem imprime nada. Veja o resumo.
;        "PASSO"       vale de verdade e pergunta antes de cada passo.
;        "AUTOMATICO"  vale de verdade, sozinho.
;      Cada venda confirmada emite nota fiscal e NÃO dá para desfazer.
;   5. Para rodar sozinho: MODO := "AUTOMATICO" e dê dois cliques em
;      criar-tarefa-agendada.cmd (segunda a sexta, às 05:00).
;   No horário: notebook ligado na tomada, sem suspender, sessão do
;   Windows aberta e desbloqueada, A7Pharma e PDV FECHADOS, "Não
;   incomodar" ligado e ninguém usando o notebook até terminar.
;
;  COMO O ARQUIVO ESTÁ ORGANIZADO (procure pelo título com Ctrl+F)
;   CONFIGURAÇÃO                a única parte para mexer no dia a dia
;   medidas feitas no notebook  pontos e cores da tela; mudam se a tela mudar
;   GERAL                       log, avisos, esperas, leitura da tela (OCR)
;   JANELAS                     achar, trazer para a frente e clicar
;   IMPRESSORA                  trocar a padrão, voltar e olhar a fila
;   A7PHARMA                    PARTE 1: ParteRelatorio()
;   PDV: ...                    PARTE 2: PartePDV(). EstadoPDV() diz a tela
;   RESUMO                      a lista de itens e o resumo do dia
;   INÍCIO                      a ordem em que tudo roda, no fim do arquivo
;
;  NOMES: P_ = ponto da tela; R_ = ponto dentro de uma janela; COL_ = onde
;  começa uma coluna da lista; COR_ = cor; hwnd e dlg = número da janela.
;  Datas são guardadas como aaaammddhhmmss, para comparar com < e >.
; =====================================================================

VERSAO := "3.9"
SetTitleMatchMode 2
SendMode "Event"            ; teclas com pausa entre elas: o PDV é em Java e perde teclas rápidas demais
SetKeyDelay 60, 40
SetMouseDelay 30
SetDefaultMouseSpeed 0
CoordMode "Mouse", "Screen"
CoordMode "Pixel", "Screen"

; ============================ CONFIGURAÇÃO ===========================
MODO        := "ENSAIO"              ; "ENSAIO", "PASSO" ou "AUTOMATICO" (veja COMO USAR)

A7_EXE      := "C:\Alpha7\A7Pharma\A7Pharma.exe"
A7_USUARIO  := "340"                 ; usuário do A7Pharma - troque aqui
A7_SENHA    := ""                    ; senha desse usuário
PERFIL      := "Automacao Tray"      ; perfil do relatório (Público)
IMPRESSORA  := "EPSON L3150 Series"  ; troque aqui se a impressora mudar

PDV_EXE     := "C:\Alpha7\A7Pharma-PDV\A7Pharma-PDV.exe"
PDV_USUARIO := "340"                 ; usuário do PDV - troque aqui
PDV_SENHA   := ""                    ; senha desse usuário

CONFIRMAR_PDV_SE_RELATORIO_FALHAR := false  ; false = sem relatório, não mexe no PDV
LIMITAR_PELO_RELATORIO := true              ; true = só confirma os pedidos que saíram no relatório
ABRIR_CAIXA := true                         ; true = se o caixa estiver fechado, abre com F11 (no ENSAIO nunca abre)
MAX_VENDAS  := 500                          ; trava de segurança por execução
MAX_PULADOS_SEGUIDOS := 5                   ; para se vários pedidos seguidos derem erro
                                            ; (o aviso de Código IBGE não conta)
LEITURA_MS  := 500                          ; PDV: intervalo entre leituras da tela (ms)
PDV_ABRIR_MIN := 15                         ; tempo máximo para o PDV abrir (inclui atualizar o banco)
LOG_ARQ     := A_ScriptDir "\automacao-tray.log"
PASTA_RESUMOS := A_ScriptDir "\Resumos"      ; um resumo por execução (abre no navegador)
ABRIR_RESUMO_NO_FIM := true                 ; true = deixa o resumo aberto na tela no fim
; =====================================================================

; ---------- medidas feitas no notebook (janelas maximizadas) ----------
; A7Pharma
P_MENU       := [17, 37]
P_BUSCA      := [473, 81]
P_PERFIS     := [114, 159]
P_CARREGAR   := [149, 183]
P_ATUALIZAR  := [1318, 246]
P_ICONE_IMPR := [38, 243]
P_ICONE_SALVAR := [15, 243]
FECHAR_X     := 1320          ; botão Fechar: 18 px acima do fim da área útil
R_PERFIL_FILTRO := [648, 44]  ; dentro da janela "Perfil de Filtros"
R_PERFIL_LINHA1 := [395, 83]
R_PERFIL_OK     := [696, 448]
R_LOGIN_USUARIO := [321, 68]  ; dentro da janela "Login - ..." do A7Pharma
R_LOGIN_SENHA   := [321, 96]
R_BLOQ_USUARIO  := [181, 116] ; dentro de "Bloqueio por Inatividade"
R_BLOQ_SENHA    := [181, 144]
R_IMPRIMIR_BTN  := [364, 354] ; dentro da janela "Imprimir"
R_IMPRIMIR_CANC := [435, 354]
R_SALVAR_TIPO   := [480, 295] ; dentro da janela "Salvar": seta de "Arquivos do Tipo"
R_SALVAR_CSV    := [154, 244] ; "CSV (*.csv)" na lista que abre
R_SALVAR_NOME   := [300, 272]
R_SALVAR_BTN    := [383, 332]
R_SALVAR_CANC   := [455, 332]
; PDV: tela inicial e lista "Abrir Orçamento"
PDV_ICONE    := [509, 81]     ; ícone "?" roxo da tela inicial
COR_ROXO     := 0x652178
COR_FAIXA    := 0x284A8A      ; faixa azul "Abrir Orçamento"/"Comunicados"
COR_BARRA    := 0xDCDCDC      ; barra de rolagem da lista
LISTA_X1 := 11, LISTA_X2 := 1240, LISTA_Y1 := 132
LINHA1_Y := 154, ALTURA_LINHA := 20
CABECALHO := Map("ident", 196, "usu", 348, "forma", 479, "detalhe", 637, "data", 903, "valor", 1150)
COL_USUARIO_X1 := 318, COL_PGTO_X1 := 440, COL_DETALHE_X1 := 610, COL_DATA_X1 := 766, COL_VALOR_X1 := 1120
CLIQUE_LINHA_X := 740         ; parte vazia da linha (Detalhe Pgto)
BARRA_X := 1340
; PDV: botões. Cada um só existe na própria tela, por isso a 2ª tentativa é sempre com clique
P_ENT_OK_LISTA   := [1165, 676]
P_F1_CONSUMIDOR  := [1165, 676]
P_F1_VENDA       := [100, 590]
P_ENT_FECHAMENTO := [502, 676]
P_ENT_FINALIZADA := [341, 676]
P_NAO_FECHAR     := [800, 404]   ; "Não" de "Deseja realmente fechar o PDV?"

; ---------- o que acontece durante a execução ----------
A7_HWND := 0, PDV_HWND := 0
IMPRESSORA_ANTERIOR := ""
INICIO := A_Now
HORA_CORTE := ""                         ; hora do relatório (aaaammddhhmmss)
NO_RELATORIO := Map()                    ; números dos pedidos que saíram no relatório
CAIXA_FECHADO := false                   ; true = o PDV disse que não existe sessão de caixa aberta
ABERTURAS := 0                           ; quantas vezes já tentei abrir o caixa
DATAS_ANOTADAS := 0                      ; quantas datas ilegíveis já foram para o log
TEM_LISTA := false                       ; true = o CSV do relatório foi lido
CSV_RELATORIO := ""                      ; caminho desse CSV
PERIODO_INI := ""                        ; começo do filtro "Data Hora" do relatório, lido da tela
PAUSADO_MS := 0                          ; tempo em que o passo a passo ficou esperando você
FECHADOS := []                           ; pedidos que o script fechou (no ensaio: que fecharia)
PULADOS := []                            ; fazer à mão
DEPOIS := []                             ; ficaram na lista: não estavam no relatório
FORA := []                               ; ficaram na lista: fora do período do relatório
ADIADOS := Map()                         ; os de DEPOIS e FORA, pela linha lida (não mudam de grupo)
IGNORADOS := Map()                       ; pedidos do site com outra forma de pagamento, pela linha lida
LISTA_COMPLETA := false                  ; true = a lista do PDV foi lida até o fim
TEMPO_VENDAS := 0
ERROS := [], AVISOS := []
OnExit((*) => RestaurarImpressora())

class PularPedido extends Error {        ; este pedido é para fazer à mão
}
class TentarDeNovo extends Error {       ; não abriu; tenta mais uma vez
}
class ListaRuim extends Error {          ; a lista não pôde ser lida
}

; ============================== GERAL ================================
; o que o OCR devolveu quando não deu para entender a data: serve para acertar a leitura depois
AnotarLido(oque, t) {
    Anotar("Não entendi a data (" oque "). Li: " SubStr(StrReplace(StrReplace(t, "`r", ""), "`n", " "), 1, 200))
}

; Escreve uma linha no automacao-tray.log, com data e hora.
Anotar(t) {
    FileAppend(FormatTime(, "yyyy-MM-dd HH:mm:ss") "  " t "`n", LOG_ARQ, "UTF-8")
}

; Aviso que não para a execução: vai para o log e para o alto do resumo.
Avisar(t) {
    AVISOS.Push(t)
    Anotar("AVISO: " t)
}

; Para a parte atual (relatório ou PDV). Quem recebe é Rodar(), que põe o motivo no resumo.
Falha(t) {
    throw Error(t)
}

; no modo PASSO pergunta antes de continuar
Confirma(t) {
    global PAUSADO_MS
    if MODO != "PASSO"
        return
    t0 := A_TickCount
    r := MsgBox(t "`n`nOK = continuar   |   Cancelar = parar tudo", "Automação Tray (passo a passo)", "OKCancel 4096")
    PAUSADO_MS += A_TickCount - t0
    if r = "Cancel"
        Falha("Parado por você no passo a passo.")
}

; relógio (ms) que não conta o tempo em que o passo a passo ficou esperando você
Relogio() {
    return A_TickCount - PAUSADO_MS
}

; Chama fn() a cada "passo" ms até dar true ou acabar o tempo. Devolve se deu certo.
Espera(fn, segundos, passo := 300) {
    fim := A_TickCount + segundos * 1000
    loop {
        if fn()
            return true
        if A_TickCount >= fim
            return false
        Sleep passo
    }
}

; Onde termina a área útil da tela, logo acima da barra de tarefas (720 no notebook).
AreaUtilBaixo() {
    MonitorGetWorkArea(MonitorGetPrimary(), , , , &b)
    return b
}

; Tem essa cor num quadradinho em volta do ponto? "variacao" é a diferença de tom aceita.
CorPerto(cx, cy, cor, raio, variacao) {
    try
        return PixelSearch(&px, &py, cx - raio, cy - raio, cx + raio, cy + raio, cor, variacao)
    catch
        return false
}

; claridade de um ponto da tela, de 0 (preto) a 255 (branco)
Claridade(x, y) {
    c := PixelGetColor(x, y)
    return (((c >> 16) & 0xFF) * 30 + ((c >> 8) & 0xFF) * 59 + (c & 0xFF) * 11) // 100
}

; Lê um pedaço da tela; se a leitura der erro, tenta de novo antes de desistir.
; A ampliação é sempre inteira (com 1,5 as letras saem deformadas) e o pedaço ampliado
; não pode passar de 2600 pontos, que é o limite do OCR do Windows
LerTela(x, y, w, h, escala := 2) {
    erro := ""
    loop 6 {
        try
            return OCR.FromRect(x, y, w, h, {scale: escala})
        catch as e
            erro := e.Message
        Sleep 400
    }
    Falha("Não consegui ler a tela (OCR do Windows): " erro)
}

; texto lido, uma linha por linha
TextoDe(res) {
    t := ""
    for linha in res.Lines
        t .= linha.Text "`n"
    return t
}

; Tira os acentos, para comparar texto lido pelo OCR.
SemAcento(t) {
    static de := "áàâãäéèêëíìîïóòôõöúùûüçÁÀÂÃÄÉÈÊËÍÌÎÏÓÒÔÕÖÚÙÛÜÇ"
    static pa := "aaaaaeeeeiiiiooooouuuucAAAAAEEEEIIIIOOOOOUUUUC"
    Loop Parse de
        t := StrReplace(t, A_LoopField, SubStr(pa, A_Index, 1), true)
    return t
}

; o texto tem alguma destas frases?
Tem(t, frases*) {
    for f in frases
        if InStr(t, f)
            return true
    return false
}

; letras que o OCR confunde com números viram números
ComoNumero(t) {
    static de := "OoQDIl|!iSsBZzG"
    static pa := "000011111558226"
    Loop Parse de
        t := StrReplace(t, A_LoopField, SubStr(pa, A_Index, 1), true)
    return t
}

; Só os dígitos do texto, já com as letras confundidas trocadas (O vira 0, l vira 1...).
SoDigitos(t) {
    return RegExReplace(ComoNumero(t), "\D")
}

; todas as datas do texto: "21/12/2026 07:51:26" -> "20261221075126"
LerDatas(t) {
    ; entre os números pode ter sumido a barra ou os dois-pontos, ter sobrado espaço ou ter virado 1
    sep := "(?:\s*[^\d\s]?\s*|\s?1\s?)"
    modelo := "([0-3]\d)" sep "([01]\d)" sep "(20\d\d)\D{0,4}([0-2]\d)" sep "([0-5]\d)" sep "([0-5]\d)"
    achadas := []
    t := ComoNumero(t)
    p := 1
    while RegExMatch(t, modelo, &m, p) {
        q := m[3] m[2] m[1] m[4] m[5] m[6]
        if SubStr(q, 1, 2) = "20" && IsTime(q) {
            achadas.Push(q)
            p := m.Pos + m.Len
        } else
            p := m.Pos + 1
    }
    return achadas
}

; só os dias do texto: "01/12/2026" -> "20261201". O OCR do Windows às vezes some com as horas
LerDias(t) {
    achados := []
    t := ComoNumero(t)
    p := 1
    while RegExMatch(t, "([0-3]\d)\D([01]\d)\D(20\d\d)", &m, p) {
        q := m[3] m[2] m[1]
        if IsTime(q)
            achados.Push(q)
        p := m.Pos + m.Len
    }
    return achados
}

; Primeira data com hora do texto, como aaaammddhhmmss. "" = não deu para ler.
LerDataHora(t) {
    d := LerDatas(t)
    if d.Length
        return d[1]
    d := SoDigitos(t)                    ; os separadores sumiram: 21122026075126
    if StrLen(d) != 14
        return ""
    q := SubStr(d, 5, 4) SubStr(d, 3, 2) SubStr(d, 1, 2) SubStr(d, 9, 6)
    return (SubStr(q, 1, 2) = "20" && IsTime(q)) ? q : ""
}

; "20261224004557" -> "24/12/2026 00:45:57"; "" vira "?".
DataBonita(q) {
    return q = "" ? "?" : FormatTime(q, "dd/MM/yyyy HH:mm:ss")
}

; quantos caracteres mudam de um texto para o outro, posição por posição
Diferencas(a, b) {
    n := Abs(StrLen(a) - StrLen(b))
    loop Min(StrLen(a), StrLen(b))
        if SubStr(a, A_Index, 1) != SubStr(b, A_Index, 1)
            n += 1
    return n
}

; ============================= JANELAS ===============================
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

; Espera uma janela aparecer. Devolve o número dela (hwnd) ou 0 se o tempo acabar.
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

; janela do PDV aberta por cima da tela principal (aviso, pergunta, login). 0 = nenhuma
DialogoPDV() {
    for hwnd in WinGetList() {
        try {
            titulo := WinGetTitle(hwnd)
            if hwnd = PDV_HWND || titulo = "" || InStr(titulo, "PDV - NF-e")
                continue
            if (WinGetStyle(hwnd) & 0xC00000) = 0xC00000 && InStr(WinGetProcessPath(hwnd), "\A7Pharma-PDV\")
                return hwnd
        }
    }
    return 0
}

; As duas janelas são do mesmo programa em execução?
MesmoPrograma(a, b) {
    try
        return WinGetPID(a) = WinGetPID(b)
    catch
        return false
}

; Posição e tamanho da parte visível da janela. O WinGetPos soma uma borda invisível do Windows, que
; desloca os cliques; por isso pergunta primeiro ao DWM.
VisivelPos(hwnd, &x := 0, &y := 0, &larg := 0, &alt := 0) {
    rect := Buffer(16, 0)
    if !DllCall("dwmapi\DwmGetWindowAttribute", "Ptr", hwnd, "UInt", 9, "Ptr", rect, "UInt", 16) {
        x := NumGet(rect, 0, "Int"), y := NumGet(rect, 4, "Int")
        larg := NumGet(rect, 8, "Int") - x, alt := NumGet(rect, 12, "Int") - y
        return
    }
    WinGetPos(&x, &y, &larg, &alt, hwnd)
}

; Maximiza na tela principal. Todas as posições foram medidas com a janela maximizada.
Maximizar(hwnd) {
    WinGetPos(&x, &y, , , hwnd)
    if WinGetMinMax(hwnd) != 1 || x < -20 || y < -20 || x > 100 || y > 100 {
        WinRestore(hwnd)
        Sleep 500
        if hwnd = PDV_HWND && DialogoPDV()
            return                       ; abriu uma pergunta agora: maximizar poria o PDV por cima dela
        WinMove(0, 0, , , hwnd)
        WinMaximize(hwnd)
        Sleep 1500
    }
}

; traz a janela para a frente. false = tem um aviso do PDV por cima, ou não deu
Focar(hwnd) {
    loop 4 {
        if WinActive(hwnd)
            return true
        if hwnd = PDV_HWND && DialogoPDV()
            return false
        try
            WinActivate(hwnd)
        if WinWaitActive(hwnd, , 2)
            return true
    }
    return false
}

; no A7Pharma, o menu e as janelinhas dele também contam como "na frente"
FocarA7() {
    loop 4 {
        if MesmoPrograma(WinExist("A"), A7_HWND)
            return true
        try
            WinActivate(A7_HWND)
        WinWaitActive(A7_HWND, , 2)
    }
    return false
}

; clica num ponto só se o que está embaixo do mouse é mesmo a janela certa
; (as notificações do Windows aparecem em cima do botão "ENT Ok" do PDV)
ClicarEm(hwnd, x, y) {
    ehA7 := A7_HWND && MesmoPrograma(hwnd, A7_HWND)
    loop 15 {
        if ehA7 ? FocarA7() : Focar(hwnd) {
            MouseMove(x, y)
            Sleep 80
            MouseGetPos(, , &embaixo)
            if embaixo = hwnd || (ehA7 && MesmoPrograma(embaixo, hwnd)) {
                Click()
                return true
            }
        } else if hwnd = PDV_HWND && DialogoPDV()
            return false
        if A_Index = 1
            Anotar("Tem outra janela por cima do ponto " x "," y ". Esperando ela sair.")
        Sleep 1000
    }
    return false
}

; Clica num ponto contado a partir do canto da janela (as posições R_...), esteja ela onde estiver.
ClicarNaJanela(hwnd, rel) {
    VisivelPos(hwnd, &x, &y)
    if !ClicarEm(hwnd, x + rel[1], y + rel[2])
        Falha("Não consegui clicar numa janela (tem outra por cima dela?).")
}

; ============================ IMPRESSORA =============================
; Nome da impressora padrão do Windows. "" = não tem.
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

; Troca a impressora padrão do Windows. O A7Pharma imprime sempre na padrão.
DefinirImpressora(nome) {
    return DllCall("winspool.drv\SetDefaultPrinterW", "Str", nome)
}

; Volta a impressora padrão que estava antes. Também roda se o script for fechado no meio (OnExit).
RestaurarImpressora() {
    global IMPRESSORA_ANTERIOR
    if IMPRESSORA_ANTERIOR != "" && IMPRESSORA_ANTERIOR != IMPRESSORA {
        DefinirImpressora(IMPRESSORA_ANTERIOR)
        Anotar("Impressora padrão voltou para: " IMPRESSORA_ANTERIOR)
    }
    IMPRESSORA_ANTERIOR := ""
}

; trabalhos desta impressora que ainda estão na fila do Windows (-1 = não deu para saber)
TrabalhosNaFila(nome) {
    n := 0
    try {
        for trabalho in ComObjGet("winmgmts:").ExecQuery("SELECT Name FROM Win32_PrintJob")
            if InStr(trabalho.Name, nome) = 1
                n += 1
    } catch
        return -1
    return n
}

; no fim de tudo: o relatório saiu mesmo da fila?
ConferirFila() {
    if Espera(() => TrabalhosNaFila(IMPRESSORA) <= 0, 180, 3000) {
        if TrabalhosNaFila(IMPRESSORA) < 0
            Avisar("Não consegui olhar a fila da impressora. Confira se o relatório saiu no papel.")
        return
    }
    Avisar("O relatório ainda está na fila da impressora " IMPRESSORA ". Confira se ela está ligada e com papel; ele sai quando ela voltar.")
}

; ============================= A7PHARMA ==============================
; O menu do A7Pharma está aberto? Olha o fundo branco e a borda azul dele.
MenuA7Aberto() {
    return CorPerto(175, 330, 0xFFFFFF, 3, 6) && CorPerto(200, 330, 0x0D2D76, 3, 30)
}

; A folha branca do relatório já apareceu?
RelatorioPronto() {
    return !MenuA7Aberto() && CorPerto(300, 300, 0xFFFFFF, 8, 3)
}

; Digita usuário e senha numa janela de login do A7Pharma e aperta Enter.
PreencherLogin(hwnd, posUsuario, posSenha, usuario, senha) {
    WinActivate(hwnd)
    Sleep 700
    ClicarNaJanela(hwnd, posUsuario)
    Send("^a")
    Send("{Text}" usuario)
    ClicarNaJanela(hwnd, posSenha)
    Send("^a")
    Send("{Text}" senha)
    Send("{Enter}")
}

; Se o A7Pharma estiver em "Bloqueio por Inatividade", entra de novo com o mesmo usuário.
DesbloquearA7() {
    h := JanelaDe("Bloqueio por Inatividade", "A7")
    if !h
        return
    Anotar("A7Pharma bloqueado por inatividade; desbloqueando.")
    Confirma("O A7Pharma está bloqueado por inatividade. Vou digitar usuário e senha.")
    PreencherLogin(h, R_BLOQ_USUARIO, R_BLOQ_SENHA, A7_USUARIO, A7_SENHA)
    if !WinWaitClose(h, , 20)
        Falha("Não consegui desbloquear o A7Pharma (usuário/senha certos?).")
    Sleep 1500
}

; Fecha as janelas de comunicado que o A7Pharma abre depois do login (até 5).
FecharComunicadosA7() {
    loop 5 {
        h := JanelaDe("Informação de Comunicado", "A7")
        if !h
            return
        WinClose(h)
        Sleep 800
    }
}

; Clica na janela principal do A7Pharma, tirando antes o que estiver na frente (bloqueio, comunicado).
ClicarA7(p) {
    DesbloquearA7()
    FecharComunicadosA7()
    if !ClicarEm(A7_HWND, p[1], p[2])
        Falha("Não consegui clicar no A7Pharma (tem outra janela na frente dele?).")
}

; O nome do perfil aparece na tela do relatório?
PerfilCarregado() {
    return Tem(SemAcento(TextoDe(LerTela(95, 150, 260, 20, 3))), StrSplit(PERFIL, " ")[1])
}

; repete uma leitura, com ampliações diferentes, até sair igual tantas vezes seguidas; "" = não firmou
LeituraFirme(ler, iguais) {
    anterior := "", n := 0
    for escala in [2, 3, 4, 2, 3, 4, 2, 3, 4, 2, 3, 4] {
        valor := ler(escala)
        n := (valor != "" && valor = anterior) ? n + 1 : 1
        if valor != "" && n >= iguais
            return valor
        anterior := valor
        Sleep 300
    }
    return ""
}

; o filtro "Data Hora" do relatório como está na tela: "início fim", "sem filtro" ou "" (não leu)
LerFiltroData(escala) {
    t := TextoDe(LerTela(153, 84, 142, 58, escala))
    d := LerDatas(t)
    if d.Length = 2
        return d[1] " " d[2]
    d := LerDias(t)
    if d.Length = 2                      ; sem as horas, vale o dia inteiro
        return d[1] "000000 " d[2] "235959"
    return Tem(t, "Nenhum") ? "sem filtro" : ""
}

; O período do filtro inclui agora?
IncluiHoje(filtro) {
    return filtro = "sem filtro" || (SubStr(filtro, 1, 14) <= A_Now && SubStr(filtro, 16, 14) >= A_Now)
}

; no PDV só vale o que está dentro do filtro de data do relatório
LerPeriodo() {
    global PERIODO_INI
    filtro := LeituraFirme(LerFiltroData, 2)
    if filtro != "" && !IncluiHoje(filtro)
        filtro := LeituraFirme(LerFiltroData, 4)      ; antes de parar tudo, tem que ter certeza
    if filtro = "" {
        ; as ampliações não concordam (uma lê 2026, outra 2028): vale a que inclui hoje
        for escala in [2, 3, 4] {
            lido := LerFiltroData(escala)
            if lido != "" && IncluiHoje(lido) {
                filtro := lido
                break
            }
        }
    }
    if filtro = "" {
        AnotarLido("filtro de data", TextoDe(LerTela(153, 84, 142, 58, 2)) " | " TextoDe(LerTela(153, 84, 142, 58, 3)))
        PERIODO_INI := FormatTime(A_Now, "yyyyMM") "01000000"
        Avisar("Não consegui ler o filtro de data do relatório; usei o mês atual.")
        return
    }
    if filtro = "sem filtro"
        return
    PERIODO_INI := SubStr(filtro, 1, 14)
    periodo := DataBonita(PERIODO_INI) " a " DataBonita(SubStr(filtro, 16, 14))
    Anotar("Período do relatório: " periodo)
    if !IncluiHoje(filtro)
        Falha("O filtro de data do perfil '" PERFIL "' vai de " periodo " e não inclui hoje. Ajuste a data no perfil. Nada foi impresso.")
}

; A janela de impressão está com a impressora da configuração? Compara a primeira palavra do nome.
ImpressoraCerta(h) {
    VisivelPos(h, &x, &y)
    return Tem(TextoDe(LerTela(x + 100, y + 84, 195, 24, 2)), StrSplit(IMPRESSORA, " ")[1])
}

; Data e hora da linha "Impressão:" no alto do relatório.
LerHoraImpressa(escala) {
    return LerDataHora(TextoDe(LerTela(980, 402, 370, 26, escala)))
}

; só o dia impresso no relatório, para quando a hora não sai
LerDiaImpresso(escala) {
    d := LerDias(TextoDe(LerTela(980, 402, 370, 26, escala)))
    return d.Length = 1 ? d[1] : ""
}

; confere a hora impressa no relatório e acerta o horário de corte
ConferirHoraRelatorio(tinhaOutro) {
    global HORA_CORTE
    impresso := LeituraFirme(LerHoraImpressa, 2)
    if impresso != "" && Abs(DateDiff(impresso, HORA_CORTE, "Minutes")) > 10
        impresso := LeituraFirme(LerHoraImpressa, 4)  ; antes de parar tudo, tem que ter certeza
    if impresso = "" && !tinhaOutro {
        ; sem outro relatório aberto antes, basta o dia: é o que acabou de ser gerado
        dia := LeituraFirme(LerDiaImpresso, 2)
        if dia = SubStr(HORA_CORTE, 1, 8) || dia = SubStr(A_Now, 1, 8) {
            Anotar("Relatório gerado (só li o dia impresso; corte para o PDV: " DataBonita(HORA_CORTE) ")")
            return
        }
    }
    if impresso = "" {
        AnotarLido("hora do relatório", TextoDe(LerTela(980, 402, 370, 26, 2)) " | " TextoDe(LerTela(980, 402, 370, 26, 3)))
        if tinhaOutro
            Falha("Não consegui ler a hora do relatório para saber se ele é novo. Nada foi impresso.")
        Avisar("Não consegui ler a hora impressa no relatório; usei a hora em que ele foi pedido.")
    } else if Abs(DateDiff(impresso, HORA_CORTE, "Minutes")) > 10
        Falha("O relatório na tela não é desta execução (" DataBonita(impresso) "). Nada foi impresso.")
    else if impresso < HORA_CORTE
        HORA_CORTE := impresso           ; vale a hora mais cedo das duas
    Anotar("Relatório gerado (corte para o PDV: " DataBonita(HORA_CORTE) ")")
}

; PARTE 1 inteira: abre e entra no A7Pharma, gera o relatório com o perfil, salva o CSV e imprime.
; Qualquer problema aqui chama Falha(), e sem relatório o PDV não é mexido.
ParteRelatorio() {
    global A7_HWND, IMPRESSORA_ANTERIOR, HORA_CORTE
    if A7_SENHA = ""
        Falha("Preencha A7_SENHA na configuração.")

    ; 1) abrir / entrar
    A7_HWND := JanelaDe("A7 Pharma - ", "A7")
    if !A7_HWND && !JanelaDe("Bloqueio por Inatividade", "A7") {
        if !JanelaDe("Login - ", "A7") {
            Anotar("Abrindo o A7Pharma.")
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
    DesbloquearA7()
    FecharComunicadosA7()
    if !FocarA7()
        Falha("Não consegui trazer o A7Pharma para a frente.")
    Maximizar(A7_HWND)

    ; 2) Relatório > Venda > Orçamento pela busca do menu
    Confirma("Vou abrir o menu, buscar 'rel ven orc' e abrir Relatório > Venda > Orçamento.")
    if !MenuA7Aberto() {
        ClicarA7(P_MENU)
        if !Espera(MenuA7Aberto, 6)
            Falha("O menu do A7Pharma não abriu.")
    }
    ClicarA7(P_BUSCA)
    Send("^a")
    Send("{Text}rel ven orc")
    Sleep 2000
    loop 3 {
        Send("{Enter}")
        if Espera(() => !MenuA7Aberto(), 4)
            break
    }
    if MenuA7Aberto()
        Falha("O relatório não abriu pela busca do menu.")
    Sleep 4000

    ; 3) carregar o perfil e ver o período dele
    Confirma("Vou carregar o perfil '" PERFIL "' (Perfis > Carregar).")
    ClicarA7(P_PERFIS)
    Sleep 800
    ClicarA7(P_CARREGAR)
    h := EsperarJanela("Perfil de Filtros", "A7", 10)
    if !h
        Falha("A janela 'Perfil de Filtros' não abriu.")
    Sleep 800
    ClicarNaJanela(h, R_PERFIL_FILTRO)
    Send("^a")
    Send("{Text}" PERFIL)
    Sleep 1500
    ClicarNaJanela(h, R_PERFIL_LINHA1)
    Sleep 500
    ClicarNaJanela(h, R_PERFIL_OK)
    if !WinWaitClose(h, , 10)
        Falha("Não consegui carregar o perfil '" PERFIL "'.")
    if !Espera(PerfilCarregado, 10, 700)
        Falha("O perfil '" PERFIL "' não aparece como carregado. Parei antes de gerar.")
    LerPeriodo()

    ; 4) gerar e conferir que é um relatório novo
    Confirma("Perfil carregado. Vou clicar em Atualizar para gerar o relatório.")
    tinhaOutro := RelatorioPronto()
    HORA_CORTE := A_Now                  ; o relatório traz os pedidos até este segundo
    ClicarA7(P_ATUALIZAR)
    Sleep 3000
    if !Espera(RelatorioPronto, 120)
        Falha("O relatório não apareceu em 2 minutos. Nada foi impresso.")
    Sleep 1500
    ConferirHoraRelatorio(tinhaOutro)
    SalvarPedidos()

    ; 5) imprimir na impressora escolhida
    IMPRESSORA_ANTERIOR := ImpressoraPadrao()
    if IMPRESSORA_ANTERIOR != IMPRESSORA {
        if !DefinirImpressora(IMPRESSORA) || ImpressoraPadrao() != IMPRESSORA {
            RestaurarImpressora()
            Falha("Não achei a impressora '" IMPRESSORA "'. Confira o nome na configuração.")
        }
    }
    try
        Imprimir()
    catch as e {
        RestaurarImpressora()
        throw e
    }
    RestaurarImpressora()

    ; 6) fechar só a aba do relatório
    ClicarA7([FECHAR_X, AreaUtilBaixo() - 18])
    Sleep 1000
}

; Salva o relatório em CSV e guarda os números dos pedidos dele: só esses podem ser fechados.
; (A hora sozinha não basta: em 22/12/2026 um pedido das 11:47:54 não saiu no relatório das 11:47:56.)
SalvarPedidos() {
    global TEM_LISTA, CSV_RELATORIO
    DirCreate(PASTA_RESUMOS)
    arq := PASTA_RESUMOS "\Relatorio Tray " FormatTime(INICIO, "yyyy-MM-dd HHmm") (MODO = "ENSAIO" ? " ENSAIO" : "") ".csv"
    if FileExist(arq)
        FileDelete(arq)
    ClicarA7(P_ICONE_SALVAR)
    h := EsperarJanela("Salvar", "A7", 20)
    if !h
        Falha("A janela de salvar o relatório não abriu. Nada foi impresso.")
    Sleep 1000
    loop 3 {
        ClicarNaJanela(h, R_SALVAR_TIPO)
        Sleep 900
        ClicarNaJanela(h, R_SALVAR_CSV)
        Sleep 900
        if (ehCsv := TipoCsv(h))
            break
    }
    if !ehCsv {
        ClicarNaJanela(h, R_SALVAR_CANC)
        Falha("Não consegui escolher o tipo CSV para salvar o relatório. Nada foi impresso.")
    }
    ClicarNaJanela(h, R_SALVAR_NOME)
    Send("^a")
    Send("{Text}" arq)
    Sleep 500
    ClicarNaJanela(h, R_SALVAR_BTN)
    if !WinWaitClose(h, , 15) || !Espera(() => FileExist(arq), 20, 500)
        Falha("O A7Pharma não salvou a lista de pedidos do relatório. Nada foi impresso.")
    texto := ""
    loop 10 {                            ; espera o arquivo parar de crescer
        anterior := texto
        Sleep 1000
        try
            texto := FileRead(arq, "UTF-8")
        if texto != "" && texto = anterior
            break
    }
    if !InStr(SemAcento(SubStr(texto, 1, 40)), "Identifica")
        Falha("O arquivo do relatório não veio com o número dos pedidos na primeira coluna. Nada foi impresso.")
    for linha in StrSplit(texto, "`n")
        if RegExMatch(linha, '^"?(E\d{9})\b', &m)
            NO_RELATORIO[m[1]] := true
    TEM_LISTA := true, CSV_RELATORIO := arq
    Anotar("Pedidos no relatório: " NO_RELATORIO.Count)
    if !NO_RELATORIO.Count
        Avisar("O relatório não tem nenhum pedido do site.")
}

; A janela Salvar está com o tipo CSV escolhido?
TipoCsv(h) {
    VisivelPos(h, &x, &y)
    return Tem(TextoDe(LerTela(x + 120, y + 284, 340, 24, 3)), "CSV")
}

; Abre a janela de impressão, confere a impressora e imprime. No ENSAIO, cancela nessa janela.
Imprimir() {
    ClicarA7(P_ICONE_IMPR)
    h := EsperarJanela("Imprimir", "A7", 20)
    if !h
        Falha("A janela de impressão não abriu.")
    Sleep 1000
    if !Espera(() => ImpressoraCerta(h), 6, 700) {
        ClicarNaJanela(h, R_IMPRIMIR_CANC)
        Falha("A janela de impressão não está com a impressora " IMPRESSORA ". Cancelei a impressão.")
    }
    if MODO = "ENSAIO" {
        ClicarNaJanela(h, R_IMPRIMIR_CANC)
        if !WinWaitClose(h, , 10)
            Falha("Não consegui fechar a janela de impressão no ensaio.")
        Anotar("ENSAIO: cheguei até a janela de impressão (" IMPRESSORA ") e cancelei.")
        return
    }
    Confirma("Janela de impressão aberta com a " IMPRESSORA ". Vou imprimir o relatório e, depois dele, a lista de itens.")
    if Focar(h)
        Send("{Enter}")
    if !WinWaitClose(h, , 10) {
        ClicarNaJanela(h, R_IMPRIMIR_BTN)
        if !WinWaitClose(h, , 10)
            Falha("Não consegui confirmar a impressão.")
    }
    Sleep 6000
    Anotar("Relatório enviado para " IMPRESSORA ".")
}

; ===================== PDV: EM QUE TELA ELE ESTÁ =====================
; Regras aprendidas confirmando as vendas reais em 21/12/2026:
;  - Na lista, a tecla ENT só desce a seleção: é preciso CLICAR no botão
;    "ENT Ok" para abrir o pedido. F9 ali CANCELA o orçamento.
;  - Ao abrir a lista, as colunas aparecem estreitas por um instante.
;  - A tela de venda abre VAZIA e os produtos entram um a um.
;  - Depois da venda, a tela inicial volta com "F1 Efetuar Venda" marcado:
;    um ENT sobrando ali abriria uma venda nova.
;  - Até a tela "Dados do Consumidor" dá para voltar com ESC sem perder
;    nada. Depois que a tela de venda abre (cupom já numerado), sair exige
;    senha de supervisor e cancelamento fiscal: aí o script PARA, não pula.
;  - Os avisos e perguntas são janelas separadas ("Atenção", "Confirmação",
;    "Login"): o script lê só o que está dentro delas.
NoMenuPDV() {
    return CorPerto(PDV_ICONE[1], PDV_ICONE[2], COR_ROXO, 10, 35)
}

; A faixa azul do alto só existe na lista "Abrir Orçamento" e em "Comunicados".
FaixaAzul() {
    return CorPerto(468, 51, COR_FAIXA, 6, 15)
}

; tem um número escrito em "Usuário:" na barra de baixo?
LogadoPDV() {
    b := AreaUtilBaixo()
    try
        return PixelSearch(&px, &py, 398, b - 15, 430, b - 3, 0x000000, 90)
    catch
        return false
}

; Em que tela o PDV está? É a função central da parte 2: todo o resto decide a partir dela.
; Devolve MENU, LISTA, CONSUMIDOR, VENDA, FECHAMENTO, PROCESSANDO, FINALIZADA, ABERTURA, COMUNICADOS
; ou OUTRO (trocando de tela). Se tiver uma janela por cima, devolve o que EstadoDialogo() disser.
EstadoPDV(&texto := "", &dlg := 0, &res := "") {
    texto := "", res := ""
    dlg := DialogoPDV()
    if dlg
        return EstadoDialogo(dlg, &texto, &res)
    if PDV_HWND && !MesmoPrograma(WinExist("A"), PDV_HWND) {
        Focar(PDV_HWND)                  ; outro programa entrou na frente: traz o PDV de volta
        Sleep 200
    }
    if NoMenuPDV()
        return "MENU"
    ; sem a barra de título e sem a barra de baixo (ela tem a palavra "Comunicados").
    ; Primeiro em tamanho normal, que é rápido; se não reconhecer, ampliado
    for escala in [1, 2] {
        res := LerTela(0, 28, escala = 1 ? A_ScreenWidth : 1290, AreaUtilBaixo() - 48, escala)
        texto := TextoDe(res)
        st := TelaPeloTexto(SemAcento(texto))
        if st != "OUTRO"
            return st
    }
    return "OUTRO"                       ; trocando de tela
}

; várias palavras de cada tela, para uma leitura ruim de uma delas não atrapalhar
TelaPeloTexto(t) {
    if FaixaAzul() {                     ; só a lista e os comunicados têm a faixa azul
        if Tem(t, "Remetente", "Assunto", "Nao Lido", "Marcar como")
            return "COMUNICADOS"
        if Tem(t, "processando", "favor aguarde")
            return "PROCESSANDO"
        return Tem(t, "Pgto", "Abrir Orcamento", "Ident", "Unificacao", "Data Hora") ? "LISTA" : "OUTRO"
    }
    if Tem(t, "processando", "favor aguarde")
        return "PROCESSANDO"
    if Tem(t, "Inicia Sess", "Caixa do Usu", "Data e Hora Inicial")
        return "ABERTURA"
    if Tem(t, "Finalizada", "Saldo de Cred")
        return "FINALIZADA"
    ; só o título "Fechamento da Venda" não basta: ele também está na tela Venda Finalizada
    if Tem(t, "Outro Pagto", "Modalidade de Cart", "Por Parcela", "Qtd. Parcelas")
        return "FECHAMENTO"
    if Tem(t, "Dados do Consumidor", "Informe os dados", "Dados para Desconto")
        return "CONSUMIDOR"
    if Tem(t, "Finalizar Venda", "Forma Pagamento", "Etiqueta ou Descri", "Item Anterior")
        return "VENDA"
    return "OUTRO"
}

; Põe à vista uma janela do PDV. "Ativa" não quer dizer "à vista": em 28/12/2026 a pergunta da base
; de dados abriu enquanto o script maximizava o PDV, ficou ativa mas escondida atrás dele, e o script
; leu a tela errada. false = o PDV continua por cima dela
MostrarDialogo(dlg) {
    static avisei := 0
    loop 5 {
        minimizada := WinGetMinMax(dlg) = -1
        if !minimizada && !PdvPorCima(dlg)
            return true
        if avisei != dlg {
            avisei := dlg
            Anotar("A janela '" WinGetTitle(dlg) "' do PDV ficou escondida. Trazendo para a frente.")
        }
        if minimizada
            WinRestore(dlg)
        WinSetAlwaysOnTop(1, dlg)        ; o WinActivate não adianta: para o Windows ela já é a ativa
        WinSetAlwaysOnTop(0, dlg)
        Sleep 300
    }
    return false
}

; A tela do PDV está na frente desta janela dele?
PdvPorCima(dlg) {
    for hwnd in WinGetList()             ; vem em ordem, da janela da frente para a de trás
        if hwnd = dlg || hwnd = PDV_HWND
            return hwnd = PDV_HWND
    return false
}

; Que janela está por cima do PDV? LOGIN, COMUNICADO, FECHAR_PDV, ATUALIZAR_BANCO, SEM_PEDIDOS,
; PROCESSANDO, AVISO (só tem OK) ou PERGUNTA (tem escolha e eu não conheço: não respondo).
EstadoDialogo(dlg, &texto, &res) {
    try {
        titulo := WinGetTitle(dlg)
        aVista := MostrarDialogo(dlg)
        VisivelPos(dlg, &x, &y, &larg, &alt)
    } catch
        return "OUTRO"                   ; fechou enquanto eu olhava
    if !aVista
        return "OUTRO"                   ; o texto que está na tela não é dela
    if InStr(titulo, "Login")
        return "LOGIN"
    if InStr(titulo, "Comunicado")
        return "COMUNICADO"
    if !WinActive(dlg) {
        Focar(dlg)                       ; pode estar atrás de outro programa
        Sleep 200
    }
    res := LerTela(Max(x, 0), Max(y, 0), larg, alt)
    texto := TextoDe(res)
    t := SemAcento(texto)
    if Trim(t, " `n") = ""
        return "OUTRO"                   ; ainda desenhando
    if Tem(t, "realmente fechar")
        return "FECHAR_PDV"
    ; "Atualizar a Base de Dados do PDV? Confirma a atualização da base de dados agora?"
    if Tem(t, "Confirma", "Deseja") && Tem(t, "tualizar", "tualizacao") && Tem(t, "banco", "base de dados")
        return "ATUALIZAR_BANCO"
    if Tem(t, "Nenhum Orcamento", "para ser Aberto")
        return "SEM_PEDIDOS"
    if Tem(t, "processando", "aguarde", "tualizando")
        return "PROCESSANDO"
    ; o segundo é a lista de produtos com tributação errada, que vem depois de atualizar a base: é só dar OK
    if Tem(t, "IBGE", "problemas com a Tribut", "Tributacao dos Produtos", "corrigir a tribut")
        return "AVISO"
    ; só é um aviso simples se o único botão for OK; o que tem escolha eu não respondo
    return SoTemOK(res, y + alt - 48) || SoTemOK(LerTela(Max(x, 0), y + alt - 48, larg, 48, 3), y) ? "AVISO" : "PERGUNTA"
}

; na faixa dos botões (de yBotoes para baixo) só está escrito OK?
SoTemOK(res, yBotoes) {
    achou := false
    for p in res.Words {
        palavra := StrUpper(RegExReplace(SemAcento(p.Text), "[^A-Za-z0-9]"))
        if p.y < yBotoes || StrLen(palavra) < 2
            continue
        if palavra = "OK" || palavra = "0K"
            achou := true
        else
            return false
    }
    return achou
}

; texto de um aviso, numa linha só
TextoAviso(texto) {
    t := Trim(RegExReplace(texto, "\s+", " "))
    if RegExMatch(t, "i)Cidade.*?IBGE", &m)
        return m[0]
    t := RegExReplace(t, "i)^.{0,6}Aten\S+\s*(x\s)?")
    return SubStr(RegExReplace(t, "i)\s*\bOK\W*$"), 1, 200)
}

; aperta uma tecla na tela principal do PDV, só se ela estiver mesmo na frente
TeclaPDV(tecla) {
    if !Focar(PDV_HWND)
        return false
    Send(tecla)
    return true
}

; fecha um aviso que só tem o botão OK
FecharAviso(dlg) {
    loop 3 {
        try {
            WinActivate(dlg)
            if WinWaitActive(dlg, , 2)
                Send("{Enter}")
        } catch
            return true                  ; já tinha fechado
        if WinWaitClose(dlg, , 4)
            return true
    }
    return false
}

; clica no botão Sim ou Não de uma pergunta do PDV
ClicarBotao(dlg, nome) {
    loop 4 {
        try
            VisivelPos(dlg, &x, &y, &larg, &alt)
        catch
            return false
        ; a janela inteira e depois só a faixa dos botões; o texto da pergunta não conta
        for res in [LerTela(x, y, larg, alt), LerTela(x, y + alt - 48, larg, 48, 3)]
            for p in res.Words
                if p.y >= y + alt - 48 && SemAcento(Trim(p.Text, " .,:;|()[]")) = nome
                    return ClicarEm(dlg, p.x + p.w // 2, p.y + p.h // 2)
        Sleep 600
    }
    return false
}

; "Deseja realmente fechar o PDV?" vem com Sim marcado: clica em Não.
ResponderNaoFechar(dlg) {
    Anotar("Apareceu 'Deseja realmente fechar o PDV?': respondendo Não.")
    if !ClicarBotao(dlg, "Nao")
        ClicarEm(dlg, P_NAO_FECHAR[1], P_NAO_FECHAR[2])
    WinWaitClose(dlg, , 5)
}

; pergunta de atualizar a base de dados (primeira abertura do dia): a resposta é sempre Sim
ResponderSimBanco(dlg) {
    Anotar("PDV perguntou se atualiza a base de dados: respondendo Sim.")
    if !ClicarBotao(dlg, "Sim")
        FecharAviso(dlg)                 ; o "Sim" já vem marcado: Enter
    WinWaitClose(dlg, , 5)
}

; espera o PDV sair da tela em que está
EsperarMudar(st, segundos) {
    return Espera(() => EstadoPDV() != st, segundos, 400)
}

; ====================== PDV: ENTRAR E TELA INICIAL ===================
; acha (ou reacha) a janela do PDV, por exemplo se ele reiniciar depois
; de atualizar o banco de dados
GarantirJanelaPDV() {
    global PDV_HWND
    if PDV_HWND && WinExist(PDV_HWND) {
        ; na primeira abertura do dia ele abre pequeno, e com uma pergunta por cima não maximiza
        if WinGetMinMax(PDV_HWND) != 1 && !DialogoPDV() && Focar(PDV_HWND)
            Maximizar(PDV_HWND)
        return true
    }
    PDV_HWND := JanelaDe("PDV - NF-e", "PDV")
    if !PDV_HWND
        return false
    if Focar(PDV_HWND)
        Maximizar(PDV_HWND)
    return true
}

; Faz o login no PDV. dlg = a janela de login, ou 0 para abrir com Ctrl+L. No máximo duas tentativas
; de digitar a senha por execução, para não bloquear o usuário.
LoginPDV(dlg) {
    static vezes := 0
    if PDV_SENHA = ""
        Falha("Preencha PDV_SENHA na configuração.")
    if !dlg {
        ; a pergunta da base de dados aparece uns segundos depois de o PDV abrir: ela vem primeiro
        if Espera(DialogoPDV, 8, 500) || !TeclaPDV("^l")
            return
        if !Espera(DialogoPDV, 10, 300)
            Falha("A tela de login do PDV não abriu.")
        dlg := JanelaDe("Login", "PDV")
        if !dlg
            return                       ; abriu outra coisa por cima: vê o que é
    }
    vezes += 1
    if vezes > 2
        Falha("O PDV continua pedindo login depois de duas tentativas.")
    Confirma("Vou fazer login no PDV com o usuário " PDV_USUARIO ".")
    Sleep 500
    if !Focar(dlg)
        Falha("Não consegui trazer a tela de login do PDV para a frente.")
    Send("^a")
    Send("{Text}" PDV_USUARIO)
    Send("{Tab}")
    if !WinActive(dlg)
        Falha("A tela de login do PDV saiu da frente. Não digitei a senha.")
    Send("{Text}" PDV_SENHA)
    Send("{Enter}")
    fim := A_TickCount + 40000
    while WinExist(dlg) {
        outro := DialogoPDV()
        if outro && outro != dlg {
            EstadoPDV(&texto)
            Falha("O PDV não aceitou o login: " TextoAviso(texto) ". Confira usuário e senha.")
        }
        if A_TickCount > fim
            Falha("Não consegui entrar no PDV em 40 segundos.")
        Sleep 500
    }
    if PDV_HWND && !Espera(LogadoPDV, 20)
        Falha("O login do PDV fechou, mas o usuário não aparece como logado.")
    Anotar("Login no PDV feito.")
    Sleep 3000                           ; os comunicados abrem logo depois do login
}

; Na tela "Abertura de Caixa": confirma com Enter. No ENSAIO não abre, porque é uma operação de verdade
AbrirCaixa() {
    global CAIXA_FECHADO, ABERTURAS
    if MODO = "ENSAIO" || !ABRIR_CAIXA
        Falha("O caixa do PDV está fechado e " (MODO = "ENSAIO" ? "o ENSAIO não abre o caixa" : "ABRIR_CAIXA está desligado")
            . ". Abra à mão (F11 Abertura de Caixa, ENT Ok) e rode de novo.")
    ABERTURAS += 1
    if ABERTURAS > 2
        Falha("Não consegui abrir o caixa do PDV (F11). Abra à mão e rode de novo.")
    if EstadoPDV() != "ABERTURA" {
        Confirma("O caixa está fechado. Vou apertar F11 (Abertura de Caixa).")
        if !TeclaPDV("{F11}")
            return
        fim := A_TickCount + 15000
        while (st := EstadoPDV(&texto, &dlg)) != "ABERTURA" {
            if st = "AVISO" || st = "PERGUNTA"
                Falha("O PDV não deixou abrir o caixa: " TextoAviso(texto) ". Resolva à mão e rode de novo.")
            if A_TickCount > fim
                return                   ; a tecla pode ter se perdido: tenta mais uma vez
            Sleep 400
        }
    }
    Confirma("Vou confirmar a Abertura de Caixa (ENT Ok).")
    if !TeclaPDV("{Enter}") || !EsperarMudar("ABERTURA", 20)
        return
    CAIXA_FECHADO := false
    Anotar("Caixa aberto no PDV (F11).")
}

; leva o PDV até a tela inicial (a das teclas F1, F2...), logado e sem nada por cima
ChegarNoMenuPDV(minutos := 3) {
    global CAIXA_FECHADO
    fim := Relogio() + minutos * 60000
    voltas := 0, avisosFechados := 0, perguntaDesde := 0
    while Relogio() < fim {
        temJanela := GarantirJanelaPDV()
        if !temJanela && !DialogoPDV() {
            Sleep 1500                   ; ainda abrindo
            continue
        }
        st := EstadoPDV(&texto, &dlg)
        if st != "PERGUNTA"
            perguntaDesde := 0
        switch st {
            case "MENU":
                if !Espera(LogadoPDV, 3)
                    LoginPDV(0)
                else if CAIXA_FECHADO
                    AbrirCaixa()
                else
                    return
            case "ABERTURA":
                if CAIXA_FECHADO
                    AbrirCaixa()
                else if TeclaPDV("{Esc}")    ; alguém deixou o PDV nessa tela
                    EsperarMudar(st, 6)
            case "LOGIN":
                LoginPDV(dlg)
            case "ATUALIZAR_BANCO":
                ResponderSimBanco(dlg)
                fim := Max(fim, Relogio() + PDV_ABRIR_MIN * 60000)   ; a atualização pode demorar
            case "FECHAR_PDV":
                ResponderNaoFechar(dlg)
            case "AVISO", "SEM_PEDIDOS":
                Anotar("Fechando aviso do PDV: " TextoAviso(texto))
                if Tem(SemAcento(texto), "Sessao de Caixa", "Caixa Aberta")
                    CAIXA_FECHADO := true
                avisosFechados += 1
                if avisosFechados > 6
                    Falha("O PDV não para de mostrar este aviso: " TextoAviso(texto))
                FecharAviso(dlg)
            case "PERGUNTA":
                ; pode ser uma janela que some sozinha (ex.: carregando): só desiste depois de 1 minuto
                if !perguntaDesde
                    perguntaDesde := Relogio()
                if Relogio() - perguntaDesde > 60000
                    Falha("O PDV fez uma pergunta que eu não conheço e não respondi: " TextoAviso(texto))
                Sleep 1000
            case "COMUNICADO":
                WinClose(dlg)
                WinWaitClose(dlg, , 5)
            case "COMUNICADOS", "LISTA", "CONSUMIDOR":
                ; nessas telas ESC só volta, não apaga nada
                voltas += 1
                if voltas > 8
                    Falha("Não consegui sair da tela " st " do PDV com ESC.")
                if TeclaPDV("{Esc}")
                    EsperarMudar(st, 6)
            case "FINALIZADA":
                if TeclaPDV("{Enter}")
                    EsperarMudar(st, 15)
            case "VENDA", "FECHAMENTO":
                Falha("O PDV está com uma venda aberta (tela " st "). Termine ou cancele essa venda à mão; não mexi.")
            default:
                Sleep 700                ; carregando ou trocando de tela
        }
    }
    Falha("Não consegui chegar na tela inicial do PDV (a das teclas F1, F2...).")
}

; ========================= PDV: LER A LISTA ==========================
; F2 na tela inicial. Devolve "LISTA" ou "VAZIA" (não há mais nenhum orçamento)
AbrirListaPDV() {
    global CAIXA_FECHADO
    loop 4 {
        ChegarNoMenuPDV()
        Confirma("Vou apertar F2 (Abrir Orçamento).")
        if !TeclaPDV("{F2}")
            continue
        fim := A_TickCount + 25000, olhar := A_TickCount + 4000
        while A_TickCount < fim {
            Sleep 150
            if DialogoPDV() {
                st := EstadoPDV(&texto, &dlg)
                if st = "SEM_PEDIDOS" {
                    FecharAviso(dlg)
                    return "VAZIA"
                }
                if st != "OUTRO" && st != "PROCESSANDO"
                    break                ; outro aviso: ChegarNoMenuPDV cuida dele
            } else if FaixaAzul()
                return "LISTA"
            else if A_TickCount > olhar {
                if EstadoPDV() = "ABERTURA" {
                    CAIXA_FECHADO := true ; o F2 levou para a Abertura de Caixa
                    break
                }
                olhar := A_TickCount + 4000
            }
        }
    }
    Falha("A lista de orçamentos do PDV não abriu.")
}

; barra de rolagem da lista: "" = não tem, "MEIO" = ainda tem pedido abaixo, "FIM" = está no fim
Rolagem() {
    b := AreaUtilBaixo()
    if !PixelSearch(&px, &py, BARRA_X, LINHA1_Y + 26, BARRA_X, b - 130, COR_BARRA, 10)
        return ""
    return CorPerto(BARRA_X, b - 131, COR_BARRA, 1, 10) ? "FIM" : "MEIO"
}

; Rola a lista 5 passos para baixo.
RolarLista() {
    if Focar(PDV_HWND) {
        MouseMove(CLIQUE_LINHA_X, LINHA1_Y + 220)
        Sleep 60
        Send("{WheelDown 5}")
    }
    Sleep 600
}

; Tem cara de número de pedido (E0 e mais 8 dígitos)?
IdentOk(id) {
    return RegExMatch(id, "^E0\d{8}$") > 0
}

; só as letras e os números, em maiúsculas
SoLetras(t) {
    return StrUpper(RegExReplace(SemAcento(t), "[^A-Za-z0-9]"))
}

; pagamento e detalhe da linha: TRAY, OUTRA ou "?" (não deu para ter certeza)
FormaDaLinha(p, d) {
    if p = "TRAY"
        return "TRAY"
    parecida := Diferencas(p, "TRAY") <= 1
    if parecida && Diferencas(d, "TRAY") <= 1
        return "TRAY"
    return (p = "" || parecida || d = "TRAY") ? "?" : "OUTRA"
}

; junta as palavras lidas em linhas da lista, de cima para baixo
MontarLinhas(palavras, yMin, yMax) {
    grupos := []
    for p in palavras {
        cy := p.y + p.h // 2
        if cy < yMin || cy > yMax || p.x > LISTA_X2
            continue
        alvo := ""
        for g in grupos
            if Abs(g.y - cy) <= 8 {
                alvo := g
                break
            }
        if !IsObject(alvo) {
            alvo := {y: cy, palavras: []}
            i := grupos.Length + 1
            while i > 1 && grupos[i - 1].y > cy
                i -= 1
            grupos.InsertAt(i, alvo)
        }
        i := alvo.palavras.Length + 1    ; na linha, da esquerda para a direita
        while i > 1 && alvo.palavras[i - 1].x > p.x
            i -= 1
        alvo.palavras.InsertAt(i, p)
    }
    linhas := []
    for g in grupos {
        esq := "", pgto := "", det := "", data := "", valor := ""
        for p in g.palavras {
            if p.x >= COL_VALOR_X1
                valor .= p.Text
            else if p.x >= COL_DATA_X1
                data .= " " p.Text
            else if p.x >= COL_DETALHE_X1
                det .= p.Text
            else if p.x >= COL_PGTO_X1
                pgto .= p.Text
            else if p.x < COL_USUARIO_X1
                esq .= " " p.Text
        }
        if StrLen(SoDigitos(esq)) < 2 && StrLen(SoDigitos(data)) < 6
            continue                     ; sujeira, não é uma linha da lista
        ; o número do pedido são os 9 últimos dígitos; antes dele pode vir o Código grudado
        digitos := SoDigitos(esq)
        id := (StrLen(digitos) >= 9 && SubStr(digitos, -9, 1) = "0") ? "E" SubStr(digitos, -9) : Trim(SubStr(esq, InStr(esq, " ", , -1)))
        quando := LerDataHora(data), pagamento := SoLetras(pgto)
        linhas.Push({y: g.y, id: id, numeroCerto: false, forma: FormaDaLinha(pagamento, SoLetras(det)), pagamento: pagamento, quando: quando, data: Trim(data),
            valor: RegExMatch(valor, "\d[\d.]*,\d\d", &v) ? v[0] : "", texto: Trim(esq " " pgto " " data)})
    }
    return linhas
}

; Relê uma linha só, numa ampliação: 1 e 2 = a linha inteira; 3 e 4 = só as colunas que
; decidem (número, pagamento e data), cada uma no seu pedaço por causa do limite do OCR.
; A faixa só com a linha é a que lê melhor (mesmo marcada); se a data não sair, lê com as vizinhas
RelerLinha(y, escala) {
    if escala > 2
        faixas := [[LISTA_X1, COL_USUARIO_X1], [COL_PGTO_X1, COL_DATA_X1], [COL_DATA_X1, COL_VALOR_X1]]
    else
        faixas := [[LISTA_X1, LISTA_X2]]
    achada := ""
    for margem in [9, 30] {
        palavras := []
        for f in faixas
            for p in LerTela(f[1], y - margem, f[2] - f[1], margem * 2, escala).Words
                palavras.Push(p)
        linhas := MontarLinhas(palavras, y - 9, y + 9)
        if linhas.Length && (!IsObject(achada) || linhas[1].quando != "")
            achada := linhas[1]
        if IsObject(achada) && achada.quando != ""
            break
    }
    return achada
}

; O que a linha diz numa ampliação. Cada ampliação é lida uma vez só: repetir a mesma
; erraria igual, e aí duas leituras iguais não provariam nada
Leitura(L, escala) {
    if !L.leituras.Has(escala)
        L.leituras[escala] := RelerLinha(L.y, escala)
    return L.leituras[escala]
}

; as linhas dos pedidos do site são azul-claras (E-commerce); as outras são brancas ou de outra cor
FundoAzul(y) {
    c := PixelGetColor(CLIQUE_LINHA_X, y)
    return ((c >> 8) & 0xFF) - ((c >> 16) & 0xFF) > 25
}

; linha que o OCR não viu na leitura da lista: lê só aquele pedaço
LinhaPerdida(y) {
    leituras := Map()
    for escala in [2, 1, 3, 4] {
        N := RelerLinha(y, escala)
        leituras[escala] := N
        if IsObject(N)
            return {y: y, id: N.id, numeroCerto: false, forma: N.forma, pagamento: N.pagamento, quando: N.quando, data: N.data, valor: N.valor, texto: N.texto, leituras: leituras}
    }
    return {y: y, id: "?", numeroCerto: false, forma: "?", pagamento: "", quando: "", data: "", valor: "", texto: "(linha ilegível)", leituras: leituras}
}

; Linhas inteiras que estão na tela. Lista vazia ([]) = ainda não está pronta:
; o cabeçalho não está no lugar (as colunas abrem estreitas) ou não há nada escrito
LinhasVisiveis(escala) {
    b := AreaUtilBaixo()
    fimLeitura := (Rolagem() = "MEIO") ? b - 106 : b - 99   ; sem a linha cortada de baixo
    res := LerTela(LISTA_X1, LISTA_Y1, LISTA_X2 - LISTA_X1, fimLeitura - LISTA_Y1, escala)
    noLugar := 0
    for p in res.Words
        if p.y + p.h // 2 < LINHA1_Y {
            palavra := SemAcento(p.Text)
            for nome, x in CABECALHO
                if InStr(palavra, nome) && Abs(p.x - x) <= 30
                    noLugar += 1
        }
    if noLugar < 3
        return []
    linhas := MontarLinhas(res.Words, LINHA1_Y + 6, fimLeitura - 6)
    y := linhas.Length ? linhas[1].y : LINHA1_Y + ALTURA_LINHA // 2
    if !linhas.Length && !FundoAzul(y)
        return []
    ; buraco entre duas linhas, ou fundo azul depois da última = o OCR não viu um pedido
    completas := []
    while y - ALTURA_LINHA >= LINHA1_Y + 6
        y -= ALTURA_LINHA
    for linha in linhas {
        while linha.y - y > ALTURA_LINHA // 2 {
            completas.Push(LinhaPerdida(y))
            y += ALTURA_LINHA
        }
        linha.leituras := Map(escala, {id: linha.id, forma: linha.forma, pagamento: linha.pagamento, quando: linha.quando, data: linha.data})
        completas.Push(linha)
        y := linha.y + ALTURA_LINHA
    }
    while y <= fimLeitura - 8 && FundoAzul(y) {
        completas.Push(LinhaPerdida(y))
        y += ALTURA_LINHA
    }
    return completas
}

; espera a lista ficar pronta e devolve as linhas que estão na tela
EsperarLinhas() {
    fim := A_TickCount + 25000
    while A_TickCount < fim {
        if DialogoPDV()
            throw ListaRuim("apareceu um aviso por cima da lista")
        linhas := LinhasVisiveis(Mod(A_Index, 2) ? 2 : 1)
        if linhas.Length
            return linhas
        Sleep 300
    }
    throw ListaRuim("a lista abriu, mas não consegui ler nenhum pedido nela")
}

; Relê a linha quando faltou alguma coisa. Uma linha com a cor dos pedidos do site só é de
; outra forma de pagamento quando duas leituras dizem a mesma coisa; se não, fica "?" e vai
; para as puladas: nenhum pedido some sem aparecer no resumo
CompletarLinha(L) {
    if L.forma != "TRAY" && !FundoAzul(L.y) {
        L.forma := "OUTRA"               ; não tem a cor dos pedidos do site
        return
    }
    outras := Map()
    for escala in [2, 1, 3, 4] {
        if L.forma = "TRAY" && L.quando != "" && IdentOk(L.id)
            return
        N := Leitura(L, escala)
        if !IsObject(N)
            continue
        if N.forma = "TRAY"
            L.forma := "TRAY"
        else if N.forma = "OUTRA"
            outras[N.pagamento] := outras.Get(N.pagamento, 0) + 1
        if L.quando = ""
            L.quando := N.quando
        if !IdentOk(L.id) && IdentOk(N.id)
            L.id := N.id
        if L.forma != "TRAY" && MaisLido(outras, 2) != "" {
            L.forma := "OUTRA"
            return
        }
    }
    if L.forma != "TRAY"
        L.forma := "?"
}

; Onde uma hora cai: "AGORA" (pode fechar), "DEPOIS" (chegou depois do relatório) ou
; "FORA" (é de antes do período do relatório)
LadoDaHora(quando) {
    if !LIMITAR_PELO_RELATORIO
        return "AGORA"
    if PERIODO_INI != "" && quando < PERIODO_INI
        return "FORA"
    return quando > Corte() ? "DEPOIS" : "AGORA"
}

; Um número muito longe de todos os do relatório é dígito trocado na leitura (E000113139 lido E000013139)
NumeroPossivel(id) {
    if !NO_RELATORIO.Count
        return true
    for p in NO_RELATORIO
        if Abs(Integer(SubStr(p, 2)) - Integer(SubStr(id, 2))) <= 20000
            return true
    return false
}

; O pedido saiu no relatório? "" = não deu para ler o número com certeza, ou ele diz que está
; no relatório mas a hora é de bem depois (número lido errado)
LadoDoNumero(numero, hora) {
    if numero = ""
        return ""
    if NO_RELATORIO.Has(numero)
        return (hora != "" && hora > DateAdd(Corte(), 5, "Minutes")) ? "" : "AGORA"
    return (hora != "" && LadoDaHora(hora) = "FORA") ? "FORA" : "DEPOIS"
}

; Um número trocado na hora pode mudar o pedido de lado. Por isso compara o que a linha diz
; em ampliações diferentes: 2 têm que concordar, ou 3 se o pedido for do dia do relatório.
; Acerta também o número e a hora pelo que se repetiu. "" = não deu para ter certeza.
; Com a lista do relatório, quem decide é o número do pedido (LadoDoNumero)
ConferirLinha(L) {
    global DATAS_ANOTADAS
    lados := Map(), horas := Map(), numeros := Map()
    onde := "", hora := "", numero := "", iguais := 2
    for escala in [2, 1, 3, 4] {
        N := Leitura(L, escala)
        if !IsObject(N)
            continue
        if IdentOk(N.id) && NumeroPossivel(N.id)
            numeros[N.id] := numeros.Get(N.id, 0) + 1
        if N.quando != "" {
            horas[N.quando] := horas.Get(N.quando, 0) + 1
            onde := LadoDaHora(N.quando)
            lados[onde] := lados.Get(onde, 0) + 1
            if SubStr(N.quando, 1, 8) = SubStr(Corte(), 1, 8)
                iguais := 3
        }
        onde := MaisLido(lados, iguais), hora := MaisLido(horas, 2), numero := MaisLido(numeros, 2)
        ; antes de dizer que o pedido não está no relatório, lê o número em todas as ampliações
        if (TEM_LISTA ? NO_RELATORIO.Has(numero) : onde != "" && numero != "") && hora != ""
            break
    }
    if TEM_LISTA && LIMITAR_PELO_RELATORIO
        onde := LadoDoNumero(numero, hora)
    if numero != ""
        L.id := numero, L.numeroCerto := true
    if hora = "" && onde != ""           ; nenhuma hora se repetiu: fica uma que esteja do lado certo
        for escala, N in L.leituras
            if hora = "" && IsObject(N) && N.quando != "" && (TEM_LISTA || LadoDaHora(N.quando) = onde)
                hora := N.quando
    if hora != ""
        L.quando := hora
    else if DATAS_ANOTADAS < 5 {
        lido := ""
        for escala, N in L.leituras
            if IsObject(N)
                lido .= " | " N.data
        DATAS_ANOTADAS += 1
        AnotarLido("data do pedido " L.id, lido)
    }
    return onde
}

; o valor lido mais vezes, se apareceu pelo menos "minimo" vezes e nenhum outro empatou
MaisLido(leituras, minimo) {
    melhor := "", maior := 0, empate := false
    for valor, vezes in leituras {
        if vezes > maior
            melhor := valor, maior := vezes, empate := false
        else if vezes = maior
            empate := true
    }
    return maior >= minimo && !empate ? melhor : ""
}

; É o mesmo pedido em outra leitura? A mesma hora, com no máximo um caractere trocado no
; número; ou o mesmo número, se ele foi confirmado nas duas vezes
MesmoPedido(a, b) {
    if a.numeroCerto && b.numeroCerto
        return a.id = b.id
    if a.quando != "" && a.quando = b.quando
        return !IdentOk(a.id) || !IdentOk(b.id) || Diferencas(a.id, b.id) <= 1
    return false
}

; Procura na lista o mesmo pedido da linha L. "" = não está.
AcharEm(lista, L) {
    for p in lista
        if MesmoPedido(p, L)
            return p
    return ""
}

; fica na lista: chegou depois do relatório ou é de antes do período dele
Adiar(a) {
    lista := a.antigo ? FORA : DEPOIS
    if !IsObject(AcharEm(lista, a.linha))
        lista.Push(a.linha)
}

; Põe o pedido em "Puladas – fazer à mão", com o motivo.
Pular(ped, motivo) {
    PULADOS.Push({id: ped.id, numeroCerto: ped.numeroCerto, quando: ped.quando, valor: ped.valor, motivo: motivo, texto: ped.texto})
    Anotar("PULADO (fazer à mão): " ped.id " - " motivo)
}

; Lê a lista de cima para baixo. Com tudo = false para no primeiro pedido que pode
; ser fechado e devolve só ele; com tudo = true lê até o fim e devolve todos.
; Devolve "" quando um pedido que o script já fechou ainda está na lista e é preciso
; abrir a lista de novo para ter certeza.
LerListaPDV(tudo := false) {
    global DEPOIS, FORA, LISTA_COMPLETA
    DEPOIS := [], FORA := [], LISTA_COMPLETA := false
    for f in FECHADOS
        f.visto := false
    prontos := [], vistas := Map(), semNovidade := 0
    loop 200 {
        linhas := EsperarLinhas()
        novas := 0
        for L in linhas {
            jaVista := vistas.Has(L.texto)
            vistas[L.texto] := true
            novas += jaVista ? 0 : 1
            if L.quando != "" && IdentOk(L.id) {     ; linha inteira: o texto dela já diz qual é
                if jaVista || IGNORADOS.Has(L.texto) || JaPulei(L.texto)
                    continue             ; a rolagem repete algumas linhas
                if ADIADOS.Has(L.texto) {
                    Adiar(ADIADOS[L.texto])          ; já vi nesta execução: fica para a próxima
                    continue
                }
            }
            CompletarLinha(L)
            if L.forma = "OUTRA" {
                IGNORADOS[L.texto] := L.id
                continue
            }
            onde := ConferirLinha(L)
            f := AcharEm(FECHADOS, L)
            if IsObject(f) {
                f.visto := true
                f.vezesNaLista += 1
                if f.vezesNaLista = 1
                    return ""
                if f.saiu != "nao"
                    Avisar("O pedido " f.id " foi fechado uma vez, mas continua na lista do PDV. Não fechei de novo: confira à mão.")
                f.saiu := "nao"
                continue
            }
            if IsObject(AcharEm(PULADOS, L))
                continue
            if L.forma = "?" || onde = "" {
                if !JaPulei(L.texto)
                    Pular(L, "não consegui ler " (L.forma = "?" ? "a forma de pagamento" : TEM_LISTA ? "com certeza o número" : "a data e a hora") " dele na lista")
                continue
            }
            if onde != "AGORA" {
                ADIADOS[L.texto] := {antigo: onde = "FORA", linha: L}
                Adiar(ADIADOS[L.texto])
                continue
            }
            if !tudo {
                MarcarQuemSaiu()
                return [L]
            }
            if !IsObject(AcharEm(prontos, L))
                prontos.Push(L)
        }
        semNovidade := novas ? 0 : semNovidade + 1
        rol := Rolagem()
        if (rol = "" && linhas.Length < 22) || (rol != "MEIO" && semNovidade >= 1) || semNovidade >= 4
            break
        RolarLista()
    }
    LISTA_COMPLETA := true
    MarcarQuemSaiu()
    return prontos
}

; abre a lista e lê; se a leitura falhar, abre de novo (até 4 vezes). Devolve "VAZIA"
; quando o PDV diz que não há nenhum orçamento, ou o que LerListaPDV devolver
AbrirELer(tudo := false) {
    loop {
        if AbrirListaPDV() = "VAZIA"
            return "VAZIA"
        try
            return LerListaPDV(tudo)
        catch ListaRuim as e {
            if A_Index >= 4
                Falha("Não consegui ler a lista do PDV: " e.Message ".")
            Anotar("Lista do PDV: " e.Message ". Abrindo de novo.")
        }
    }
}

; esta linha já foi pulada nesta execução?
JaPulei(texto) {
    for p in PULADOS
        if p.texto = texto
            return true
    return false
}

; os fechados que não apareceram nesta leitura saíram da lista: fecharam certo
MarcarQuemSaiu() {
    for f in FECHADOS
        if f.saiu = "" && !f.visto
            f.saiu := "sim"
}

; Hora do relatório ou, se ele não foi gerado, a do início da execução.
Corte() {
    return HORA_CORTE != "" ? HORA_CORTE : INICIO
}

; ======================= PDV: FECHAR UMA VENDA =======================
; marca a linha e clica no botão "ENT Ok". Devolve a tela que abriu.
; Aviso aqui (ex.: cidade sem código IBGE) = pula o pedido.
AbrirPedido(ped) {
    marcou := false
    loop 4 {
        antes := Claridade(CLIQUE_LINHA_X, ped.y)
        if !ClicarEm(PDV_HWND, CLIQUE_LINHA_X, ped.y)
            throw TentarDeNovo("não consegui clicar na linha dele na lista")
        ; a linha marcada fica escura: tem que ser a do pedido
        marcou := Espera(() => (c := Claridade(CLIQUE_LINHA_X, ped.y)) < 175 || antes - c > 40, 1.2, 100)
        if marcou
            break
    }
    if !marcou
        throw TentarDeNovo("a linha dele não ficou marcada na lista")
    if !ClicarEm(PDV_HWND, P_ENT_OK_LISTA[1], P_ENT_OK_LISTA[2])
        throw TentarDeNovo("não consegui clicar no botão ENT Ok")
    clicou := Relogio(), cliques := 1, perguntaDesde := 0
    loop {
        Sleep LEITURA_MS
        st := EstadoPDV(&texto, &dlg)
        switch st {
            case "CONSUMIDOR", "VENDA":
                return st
            case "AVISO":
                aviso := TextoAviso(texto)
                FecharAviso(dlg)
                throw PularPedido(aviso)
            case "PERGUNTA":
                if !perguntaDesde
                    perguntaDesde := Relogio()
                if Relogio() - perguntaDesde > 8000
                    Falha("Ao abrir o pedido " ped.id " o PDV fez uma pergunta que eu não conheço e não respondi: " TextoAviso(texto))
            case "FECHAR_PDV":
                ResponderNaoFechar(dlg)
                throw TentarDeNovo("o PDV perguntou se era para fechar")
            case "MENU":
                throw TentarDeNovo("o PDV voltou à tela inicial")
            case "LISTA":
                if cliques = 1 && Relogio() - clicou > 15000 {
                    cliques := 2         ; o clique não pegou
                    ClicarEm(PDV_HWND, P_ENT_OK_LISTA[1], P_ENT_OK_LISTA[2])
                }
        }
        if Relogio() - clicou > 45000
            throw TentarDeNovo("ele não abriu em 45 segundos")
    }
}

; só os números dos quadros Produtos / Volumes / Sub Total / Total da tela de venda
TotaisDaVenda() {
    return RegExReplace(TextoDe(LerTela(690, 600, 666, 96)), "[^\d,]")
}

; Aparece TRAY na tela? Aceita uma letra trocada na leitura.
TemTray(res) {
    for p in res.Words {
        t := StrUpper(SemAcento(Trim(p.Text, " .,:;|")))
        if StrLen(t) = 4 && Diferencas(t, "TRAY") <= 1
            return true
    }
    return false
}

; Nome do cliente na tela "Dados do Consumidor". Só serve para o resumo.
NomeDoCliente(res) {
    nome := ""
    for p in res.Words
        if p.x >= 424 && p.x < 938 && p.y >= 372 && p.y + p.h <= 408
            nome .= " " p.Text
    return Trim(RegExReplace(nome, "[^\w\sÀ-ÿ.@-]"))
}

; Com o pedido aberto: F1 (consumidor), espera os produtos, F1 (finalizar), ENT (TRAY)
; e ENT (Venda Finalizada). Cada tecla é apertada UMA vez. Se a tela ficar parada muito
; tempo é porque a tecla não pegou: aí clica no botão dela, que só existe naquela tela.
FinalizarVenda(ped) {
    st := "", inicioVenda := Relogio(), desde := inicioVenda, acao := 0
    f1Consumidor := 0, f1Venda := 0, confirmou := 0, fechou := 0
    processando := false, totais := ""
    loop {
        if A_Index > 1
            Sleep LEITURA_MS
        novo := EstadoPDV(&texto, &dlg, &res)
        if novo != "OUTRO" && novo != st {
            st := novo, desde := Relogio()
        }
        ; duas travas: 2 min na mesma tela ou 10 min na mesma venda
        parado := Relogio() - Max(desde, acao)      ; ms sem nada mudar desde a última tecla
        if parado > 120000 || Relogio() - inicioVenda > 600000
            Falha("O pedido " ped.id " parou na tela " st " do PDV e não andou mais. Confira esse pedido no PDV.")
        if novo = "OUTRO"
            continue                     ; trocando de tela: lê de novo
        switch st {
            case "CONSUMIDOR":
                if ped.cliente = ""
                    ped.cliente := NomeDoCliente(res)
                if !f1Consumidor {
                    Confirma("Dados do Consumidor do pedido " ped.id ". Vou apertar F1.")
                    if TeclaPDV("{F1}")
                        f1Consumidor := 1, acao := Relogio()
                } else if f1Consumidor = 1 && !ped.emVenda && parado > 15000 {
                    if ClicarEm(PDV_HWND, P_F1_CONSUMIDOR[1], P_F1_CONSUMIDOR[2])
                        f1Consumidor := 2, acao := Relogio()
                }
            case "VENDA":
                ped.emVenda := true
                if !f1Venda {
                    ; a tela abre vazia e os produtos entram um a um: só segue quando
                    ; duas leituras seguidas mostrarem os mesmos números
                    agora := TotaisDaVenda()
                    if agora != totais || agora = "" {
                        totais := agora
                        continue
                    }
                    if !RegExMatch(agora, "[1-9]") {
                        if parado > 30000
                            Falha("A tela de venda do pedido " ped.id " ficou sem produtos. Confira esse pedido no PDV.")
                        continue
                    }
                    Confirma("Produtos do pedido " ped.id " na tela. Vou apertar F1 (Finalizar Venda).")
                    if TeclaPDV("{F1}")
                        f1Venda := 1, acao := Relogio()
                } else if f1Venda = 1 && !confirmou && parado > 15000 {
                    if ClicarEm(PDV_HWND, P_F1_VENDA[1], P_F1_VENDA[2])
                        f1Venda := 2, acao := Relogio()
                }
            case "FECHAMENTO":
                ped.emVenda := true
                if !confirmou {
                    if !TemTray(res) {   ; pode ainda estar desenhando
                        if parado > 8000
                            Falha("O pagamento do pedido " ped.id " não aparece como TRAY. Parei sem confirmar (a venda ficou aberta no PDV).")
                        continue
                    }
                    Confirma("Fechamento do pedido " ped.id ": TRAY. Vou apertar ENT para confirmar e emitir a nota.")
                    if TeclaPDV("{Enter}")
                        confirmou := 1, acao := Relogio()
                } else if confirmou = 1 && !processando && parado > 20000 {
                    if ClicarEm(PDV_HWND, P_ENT_FECHAMENTO[1], P_ENT_FECHAMENTO[2])
                        confirmou := 2, acao := Relogio()
                }
            case "PROCESSANDO":
                if confirmou
                    processando := true
            case "FINALIZADA":
                ped.emVenda := true
                if !ped.finalizada {
                    ped.finalizada := true
                    ped.hora := FormatTime(A_Now, "HH:mm:ss")
                }
                if !fechou {
                    if TeclaPDV("{Enter}")
                        fechou := 1, acao := Relogio()
                } else if parado > 15000 && fechou < 4 {
                    if ClicarEm(PDV_HWND, P_ENT_FINALIZADA[1], P_ENT_FINALIZADA[2])
                        fechou += 1, acao := Relogio()
                }
            case "MENU":
                if !ped.emVenda
                    throw TentarDeNovo("o PDV voltou à tela inicial antes de abrir a venda")
                if ped.hora = ""
                    ped.hora := FormatTime(A_Now, "HH:mm:ss")
                return
            case "AVISO":
                ; só tem o botão OK: não há o que escolher. Anota, fecha e continua olhando
                aviso := TextoAviso(texto)
                FecharAviso(dlg)
                if !ped.emVenda
                    throw PularPedido(aviso)
                Avisar("Na venda " ped.id " o PDV avisou: " aviso)
                acao := Relogio()
            case "FECHAR_PDV":
                ResponderNaoFechar(dlg)
            case "LISTA", "COMUNICADOS":
                if ped.emVenda
                    Falha("Apareceu a tela " st " no meio da venda " ped.id ". Parei; confira o PDV.")
                throw TentarDeNovo("o PDV voltou para a tela " st)
            default:                     ; pergunta, login...: não respondo o que não conheço
                if parado > 8000
                    Falha("O PDV fez uma pergunta no meio da venda " ped.id " e eu não respondi: " TextoAviso(texto) ". Confira o PDV.")
        }
    }
}

; Guarda a venda fechada (ou parada no meio) para o resumo e anota o tempo dela.
Registrar(ped, ms) {
    global TEMPO_VENDAS
    TEMPO_VENDAS += ms
    FECHADOS.Push(ped)
    Anotar("Venda " FECHADOS.Length ": " ped.id " de " DataBonita(ped.quando) " " (ped.finalizada ? "finalizada" : "SEM ver 'Venda Finalizada'")
        . " em " Round(ms / 1000) " s")
}

; Ficha de um pedido que vai ser fechado, feita a partir da linha lida. saiu: "" = ainda não sei,
; "sim" = saiu da lista do PDV, "nao" = foi fechado e continua lá.
NovoPedido(L) {
    return {y: L.y, id: L.id, numeroCerto: L.numeroCerto, quando: L.quando, valor: L.valor, texto: L.texto, cliente: "", hora: "", emVenda: false, finalizada: false, saiu: "", visto: false, vezesNaLista: 0}
}

; abre o programa do PDV se precisar e chega na tela inicial
EntrarNoPDV() {
    if !GarantirJanelaPDV() {
        Anotar("Abrindo o PDV.")
        SplitPath(PDV_EXE, , &pasta)
        Run(PDV_EXE, pasta)
    }
    ChegarNoMenuPDV(PDV_ABRIR_MIN)       ; atualização do banco, login, comunicados...
    if LIMITAR_PELO_RELATORIO
        Anotar(TEM_LISTA ? "PDV: só vou fechar os " NO_RELATORIO.Count " pedidos que saíram no relatório."
            : "PDV: só vou fechar pedidos com Data Hora até " DataBonita(Corte())
            . (HORA_CORTE = "" ? " (relatório não gerado: usei o início da execução)" : " (hora do relatório)"))
}

; PARTE 2 inteira. Cada volta: abre a lista (F2), confere que o último fechado saiu, pega o próximo
; pedido do relatório, abre e fecha a venda. Os três tipos de erro:
;   PularPedido   o PDV recusou este pedido: fica para fazer à mão;
;   TentarDeNovo  não abriu: tenta mais uma vez e depois pula;
;   outro erro    a venda pode ter ficado aberta: para tudo.
PartePDV() {
    global LISTA_COMPLETA, DEPOIS, FORA
    EntrarNoPDV()
    if MODO = "ENSAIO" {
        EnsaioPDV()
        return
    }
    seguidos := 0, nada := 0, tentativas := Map()
    while FECHADOS.Length < MAX_VENDAS {
        lidos := AbrirELer()
        if lidos = "" {
            Anotar("O último pedido fechado ainda aparece na lista. Abrindo de novo para conferir.")
            Sleep 3000
            continue
        }
        if lidos = "VAZIA" || !lidos.Length {
            ; não achou mais nada: confere outra vez antes de dizer que acabou
            nada += 1
            if nada < 2 {
                Sleep 3000
                continue
            }
            if lidos = "VAZIA" {
                Anotar("PDV: 'Nenhum Orçamento Confirmado para ser Aberto' - acabaram os pedidos.")
                DEPOIS := [], FORA := [], LISTA_COMPLETA := true
                for f in FECHADOS
                    f.visto := false
                MarcarQuemSaiu()
            }
            break
        }
        nada := 0
        ped := NovoPedido(lidos[1])
        Confirma("Achei o pedido TRAY " ped.id " (" DataBonita(ped.quando) "). Vou marcar a linha e clicar em ENT Ok.")
        comecou := Relogio()
        try {
            AbrirPedido(ped)
            FinalizarVenda(ped)
            Registrar(ped, Relogio() - comecou)
            seguidos := 0
            continue
        } catch PularPedido as e {
            Pular(ped, e.Message)
            seguidos += InStr(e.Message, "IBGE") ? 0 : 1
        } catch TentarDeNovo as e {
            qual := ped.numeroCerto ? ped.id : ped.texto   ; a hora nem sempre é lida: conta pelo número
            vez := tentativas.Get(qual, 0) + 1
            tentativas[qual] := vez
            Anotar("Pedido " ped.id ": " e.Message " (tentativa " vez ").")
            if vez >= 2 {
                Pular(ped, "tentei duas vezes: " e.Message)
                seguidos += 1
            }
        } catch as e {
            if ped.emVenda               ; parou com esta venda no meio: vai para o resumo
                Registrar(ped, Relogio() - comecou)
            throw e
        }
        if seguidos >= MAX_PULADOS_SEGUIDOS
            Falha(seguidos " pedidos seguidos deram erro ao abrir. Parei para você conferir.")
    }
    if FECHADOS.Length >= MAX_VENDAS
        Avisar("Parei no limite de " MAX_VENDAS " vendas (MAX_VENDAS). Pode ter sobrado pedido na lista.")
    ChegarNoMenuPDV()
}

; lê a lista inteira, abre um pedido só até "Dados do Consumidor" e volta com ESC
EnsaioPDV() {
    global LISTA_COMPLETA
    fariam := AbrirELer(true)
    if !IsObject(fariam) {
        LISTA_COMPLETA := true
        Avisar("O PDV disse que não há nenhum orçamento confirmado; não deu para ensaiar um pedido.")
        return
    }
    Anotar("ENSAIO: " fariam.Length " pedidos seriam fechados.")
    abriu := false
    while !abriu && A_Index <= 4 && fariam.Length {
        lidos := AbrirELer()
        if !IsObject(lidos) || !lidos.Length
            break
        ped := NovoPedido(lidos[1])
        try {
            if AbrirPedido(ped) != "CONSUMIDOR"
                Falha("O pedido " ped.id " abriu direto na tela de venda. Cancele essa venda à mão.")
            EstadoPDV(&texto, &dlg, &res)
            if TeclaPDV("{Esc}")
                EsperarMudar("CONSUMIDOR", 8)
            Anotar("ENSAIO: abri o pedido " ped.id " (" NomeDoCliente(res) ") até Dados do Consumidor e voltei com ESC.")
            abriu := true
        } catch PularPedido as e
            Pular(ped, e.Message)
        catch TentarDeNovo as e
            Anotar("ENSAIO: pedido " ped.id ": " e.Message)
    }
    if !abriu
        Avisar("O ensaio não conseguiu abrir nenhum pedido até a tela Dados do Consumidor.")
    fariam := AbrirELer(true)            ; sem os que deram aviso
    ChegarNoMenuPDV()
    if !IsObject(fariam)
        return
    for L in fariam
        FECHADOS.Push(NovoPedido(L))
}

; pedidos que saíram no papel e o script não fechou nem pulou
ConferirPapel() {
    if !TEM_LISTA || !LISTA_COMPLETA
        return
    vistos := Map(), faltam := "", n := 0
    for lista in [FECHADOS, PULADOS]
        for p in lista
            vistos[p.id] := true
    for texto, id in IGNORADOS
        vistos[id] := true
    for id in NO_RELATORIO
        if !vistos.Has(id)
            n += 1, faltam .= (n > 1 ? ", " : "") id
    if n
        Avisar("Estavam no relatório e não apareceram na lista do PDV (" n "): " SubStr(faltam, 1, 600) ". Confira se já tinham sido fechados.")
}

; ============================== RESUMO ===============================
; Troca os sinais que quebrariam a página do resumo (&, <, >, aspas).
Esc(t) {
    return StrReplace(StrReplace(StrReplace(StrReplace(t, "&", "&amp;"), "<", "&lt;"), ">", "&gt;"), '"', "&quot;")
}

; uma parte do resumo: título, quantidade e tabela
Secao(nome, titulo, colunas, linhas, aviso := "") {
    h := '<section id="' nome '"><h2>' titulo ' (' linhas.Length ')</h2>'
    if aviso != ""
        h .= '<p class="aviso">' aviso '</p>'
    if !linhas.Length
        return h '<p>Nenhum.</p></section>'
    h .= '<table><tr>'
    for c in colunas
        h .= '<th>' c '</th>'
    h .= '</tr>'
    for campos in linhas {
        h .= '<tr>'
        for c in campos
            h .= '<td>' Esc(c) '</td>'
        h .= '</tr>'
    }
    return h '</table></section>'
}

; confirmada = viu "Venda Finalizada" ou o pedido saiu da lista; e não continua lá
Confirmada(f) {
    return MODO = "ENSAIO" || (f.saiu != "nao" && (f.finalizada || f.saiu = "sim"))
}

; começo de uma página da pasta Resumos: título da aba e estilo
Pagina(titulo) {
    return '<!DOCTYPE html><html lang="pt-BR"><head><meta charset="utf-8"><title>' titulo '</title><style>'
       . 'body{font-family:Segoe UI,Arial,sans-serif;margin:24px;color:#222}'
       . 'h1{font-size:22px;margin:0 0 4px}h2{font-size:17px;margin:26px 0 8px}'
       . '.info{color:#555;margin:2px 0}.caixas{display:flex;gap:12px;margin:16px 0;flex-wrap:wrap}'
       . '.cx{border:1px solid #ccc;border-radius:6px;padding:10px 16px;min-width:150px}'
       . '.cx b{display:block;font-size:24px}.ok b{color:#1b7a2f}.dep b{color:#b06b00}.pul b{color:#b00020}'
       . 'table{border-collapse:collapse;width:100%;font-size:14px}th,td{border:1px solid #ddd;padding:5px 8px;text-align:left}'
       . 'th{background:#f2f2f2}.aviso{background:#fff4e5;border:1px solid #f0c27b;padding:8px 12px;border-radius:6px}'
       . '.ens{background:#e8f1fd;border:1px solid #8fb8ee;padding:10px 14px;border-radius:6px;font-size:16px}'
       . '@page{margin:8mm}@media print{body{margin:1px}table{font-size:13px}th,td{padding:2px 8px}}</style></head><body>'
}

; 47.0 -> "47"; 2.5 -> "2,5"
Quantidade(n) {
    return StrReplace(RegExReplace(Format("{:.2f}", n), "\.?0+$"), ".", ",")
}

; Lista de itens: soma a quantidade de cada produto em todos os pedidos do relatório (pelo CSV dele),
; grava uma página na pasta Resumos e, com imprimir = true, manda para a impressora.
; Devolve o caminho do arquivo; "" = não houve relatório.
GerarItens(imprimir) {
    if !TEM_LISTA
        return ""
    texto := FileRead(CSV_RELATORIO, "UTF-8")
    if !InStr(texto, ",Embalagem,Cód. Barras,Itens")
        Falha("as colunas do relatório não são as de sempre")
    nomes := Map(), somas := Map(), semCodigo := Map(), pedidos := Map(), unidades := 0
    for linha in StrSplit(texto, "`n", "`r") {
        c := []                          ; pedido, produto, código de barras, quantidade
        loop parse linha, "CSV"
            c.Push(A_LoopField)
        if c.Length < 4 || !IsNumber(qtd := StrReplace(StrReplace(c[4], "."), ",", "."))
            continue                     ; cabeçalho ou linha vazia
        pedidos[c[1]] := true
        if c[3] = "" {                   ; sem código de barras não é produto: é a taxa de entrega
            semCodigo[c[2]] := semCodigo.Get(c[2], 0) + qtd
            continue
        }
        nomes[c[3]] := c[2], somas[c[3]] := somas.Get(c[3], 0) + qtd, unidades += qtd
    }
    ordem := ""                          ; o que mais saiu vem primeiro; empate, em ordem alfabética
    for cod, qtd in somas
        ordem .= Format("{:012.2f}", 1000000 - qtd) "`t" nomes[cod] "`t" cod "`n"
    produtos := []
    for linha in StrSplit(Sort(ordem), "`n") {
        c := StrSplit(linha, "`t")
        if c.Length = 3
            produtos.Push([Quantidade(somas[c[3]]), c[2], c[3]])
    }
    titulo := "Itens do relatório Tray – " FormatTime(INICIO, "dd/MM/yyyy")
    info := ["Relatório das " FormatTime(HORA_CORTE, "HH:mm:ss") " | " pedidos.Count " pedidos | " Quantidade(unidades) " unidades"
        , "Soma de todos os pedidos do relatório, inclusive os que ficarem para fazer à mão."]
    for nome, qtd in semCodigo
        info.Push("Fora da soma, por não ter código de barras: " nome ": " Quantidade(qtd))
    h := Pagina("Itens Tray " FormatTime(INICIO, "dd/MM/yyyy HH:mm")) '<h1>' titulo '</h1>'
    for t in info
        h .= '<p class="info">' Esc(t) '</p>'
    h .= Secao("itens", "Produtos", ["Quantidade", "Produto", "Cód. barras"], produtos) '</body></html>'
    arq := StrReplace(StrReplace(CSV_RELATORIO, "\Relatorio Tray ", "\Itens Tray "), ".csv", ".html")
    if FileExist(arq)
        FileDelete(arq)
    FileAppend(h, arq, "UTF-8")
    Anotar("Lista de itens salva em: " arq)
    if imprimir && produtos.Length {
        try {
            ImprimirItens(titulo, info, produtos)
            Anotar("Lista de itens enviada para " IMPRESSORA ".")
        } catch as e
            Avisar("Não consegui imprimir a lista de itens: " e.Message ". Abra pelo link acima e imprima com Ctrl+P.")
    }
    return arq
}

; Imprime a lista de itens direto na IMPRESSORA, sem abrir janela: não depende do navegador e não
; tira o PDV da frente. Quando a folha enche, continua em outra.
ImprimirItens(titulo, info, produtos) {
    dc := DllCall("gdi32\CreateDCW", "Str", "WINSPOOL", "Str", IMPRESSORA, "Ptr", 0, "Ptr", 0, "Ptr")
    if !dc
        Falha("o Windows não achou a " IMPRESSORA)
    medida := (i) => DllCall("gdi32\GetDeviceCaps", "Ptr", dc, "Int", i)
    mmX := medida(88) / 25.4, mmY := medida(90) / 25.4       ; pontos da impressora em 1 milímetro
    esq := Round(5 * mmX), dir := medida(8) - esq, fundo := medida(10) - Round(5 * mmY)
    colProduto := esq + Round(18 * mmX), colCodigo := dir - Round(30 * mmX), entre := Round(mmY / 2)
    letra := Map()                       ; 400 = normal, 700 = negrito
    for peso in [400, 700]
        letra[peso] := DllCall("gdi32\CreateFontW", "Int", -Round(3.5 * mmY), "Int", 0, "Int", 0, "Int", 0, "Int", peso
            , "UInt", 0, "UInt", 0, "UInt", 0, "UInt", 1, "UInt", 0, "UInt", 0, "UInt", 0, "UInt", 0, "Str", "Segoe UI", "Ptr")
    DllCall("gdi32\SelectObject", "Ptr", dc, "Ptr", DllCall("gdi32\CreatePen", "Int", 0, "Int", Round(mmY / 8), "UInt", 0, "Ptr"))
    trabalho := Buffer(5 * A_PtrSize, 0) ; DOCINFO: o tamanho dele e o nome que aparece na fila
    NumPut("Int", trabalho.Size, trabalho), NumPut("Ptr", StrPtr(titulo), trabalho, A_PtrSize)
    if DllCall("gdi32\StartDocW", "Ptr", dc, "Ptr", trabalho) <= 0
        Falha("a " IMPRESSORA " não aceitou a impressão")
    folha := 0, y := fundo
    for p in produtos {
        if y > fundo - Round(15 * mmY) { ; acabou a folha: sempre sobra lugar para um nome de 3 linhas
            if folha
                DllCall("gdi32\EndPage", "Ptr", dc)
            DllCall("gdi32\StartPage", "Ptr", dc)
            folha += 1, y := Round(5 * mmY)
            DllCall("gdi32\SelectObject", "Ptr", dc, "Ptr", letra[700])
            y += Escrever(dc, titulo (folha > 1 ? " – folha " folha : ""), esq, y, dir)
            DllCall("gdi32\SelectObject", "Ptr", dc, "Ptr", letra[400])
            if folha = 1
                for t in info
                    y += Escrever(dc, t, esq, y, dir)
            y += Round(3 * mmY)
            DllCall("gdi32\SelectObject", "Ptr", dc, "Ptr", letra[700])
            Escrever(dc, "Qtd.", esq, y, colProduto - Round(4 * mmX), true)
            Escrever(dc, "Produto", colProduto, y, colCodigo - Round(2 * mmX))
            y += Escrever(dc, "Cód. barras", colCodigo, y, dir) + entre
            DllCall("gdi32\SelectObject", "Ptr", dc, "Ptr", letra[400])
        }
        DllCall("gdi32\MoveToEx", "Ptr", dc, "Int", esq, "Int", y, "Ptr", 0), DllCall("gdi32\LineTo", "Ptr", dc, "Int", dir, "Int", y)
        y += entre
        Escrever(dc, p[1], esq, y, colProduto - Round(4 * mmX), true)
        altura := Escrever(dc, p[2], colProduto, y, colCodigo - Round(2 * mmX))
        Escrever(dc, p[3], colCodigo, y, dir)
        y += altura + entre
    }
    DllCall("gdi32\EndPage", "Ptr", dc)
    fim := DllCall("gdi32\EndDoc", "Ptr", dc)
    DllCall("gdi32\DeleteDC", "Ptr", dc)
    if fim <= 0
        Falha("a impressão na " IMPRESSORA " não terminou")
}

; Escreve um texto na folha entre x1 e x2, quebrando a linha se não couber. Devolve a altura que ele ocupou.
Escrever(dc, texto, x1, y, x2, aDireita := false) {
    NumPut("Int", x1, "Int", y, "Int", x2, "Int", y + 30000, caixa := Buffer(16))
    return DllCall("user32\DrawTextW", "Ptr", dc, "Str", texto, "Int", -1, "Ptr", caixa, "UInt", aDireita ? 0x812 : 0x810)
}

; Monta a página do resumo e grava na pasta Resumos. arqItens = a lista de itens, para pôr o link dela.
; Devolve o caminho do arquivo.
GerarResumo(okRelatorio, arqItens) {
    DirCreate(PASTA_RESUMOS)
    ensaio := MODO = "ENSAIO"
    arq := PASTA_RESUMOS "\Resumo Tray " FormatTime(INICIO, "yyyy-MM-dd HHmm") (ensaio ? " ENSAIO" : "") ".html"
    if FileExist(arq)
        FileDelete(arq)

    conf := [], conferir := [], dep := [], foraP := [], pul := []
    for f in FECHADOS {
        if Confirmada(f)
            conf.Push([conf.Length + 1, f.id, DataBonita(f.quando), f.cliente, f.valor, f.hora])
        else
            conferir.Push([f.id, DataBonita(f.quando), f.cliente, f.hora,
                f.saiu = "nao" ? "fechei uma vez, mas continua na lista do PDV" : "parou antes da tela Venda Finalizada: veja se a venda ficou aberta"])
    }
    for L in DEPOIS
        dep.Push([L.id, DataBonita(L.quando), L.valor])
    for L in FORA
        foraP.Push([L.id, DataBonita(L.quando), L.valor])
    for p in PULADOS
        pul.Push([p.id, DataBonita(p.quando), p.valor, p.motivo])

    h := Pagina("Resumo Tray " FormatTime(INICIO, "dd/MM/yyyy HH:mm"))
    h .= '<h1>Resumo da automação Tray – ' FormatTime(INICIO, "dd/MM/yyyy") '</h1>'
    if ensaio
        h .= '<p class="ens"><b>ENSAIO</b>: nada foi confirmado nem impresso.</p>'
    h .= '<p class="info">Início: ' FormatTime(INICIO, "HH:mm:ss") ' | Fim: ' FormatTime(A_Now, "HH:mm:ss")
       . (FECHADOS.Length && TEMPO_VENDAS ? ' | Tempo médio por venda: ' Round(TEMPO_VENDAS / FECHADOS.Length / 1000) ' s' : '') '</p>'
    h .= '<p class="info">Relatório Análise de Orçamento: '
       . (HORA_CORTE != "" ? 'gerado às <b>' FormatTime(HORA_CORTE, "HH:mm:ss") '</b>' : 'não foi gerado')
       . (!okRelatorio ? ' (falhou)' : ensaio ? ', sem imprimir' : ' e enviado para a impressora ' Esc(IMPRESSORA)) '</p>'
    if LIMITAR_PELO_RELATORIO
        h .= '<p class="info">' (TEM_LISTA ? 'Só entram os <b>' NO_RELATORIO.Count '</b> pedidos que saíram no relatório'
            : 'Só entram pedidos com Data Hora até <b>' DataBonita(Corte()) '</b>') '</p>'
    if arqItens != "" {
        SplitPath(arqItens, &nome)
        h .= '<p class="info"><a href="' StrReplace(nome, " ", "%20") '">Lista de itens: quanto saiu de cada produto (para imprimir)</a></p>'
    }

    h .= '<section id="avisos">'
    for msg in ERROS
        h .= '<p class="aviso"><b>A execução parou:</b> ' Esc(msg) '</p>'
    for msg in AVISOS
        h .= '<p class="aviso">' Esc(msg) '</p>'
    h .= '</section>'

    h .= '<div class="caixas">'
       . '<div class="cx ok">' (ensaio ? 'Seriam confirmadas' : 'Vendas confirmadas') '<b>' conf.Length '</b></div>'
       . '<div class="cx pul">Conferir à mão<b>' conferir.Length '</b></div>'
       . '<div class="cx pul">Puladas (fazer à mão)<b>' pul.Length '</b></div>'
       . '<div class="cx dep">Não estavam no relatório<b>' dep.Length '</b></div></div>'

    h .= Secao("confirmadas", ensaio ? "Seriam confirmadas" : "Vendas confirmadas",
        ["#", "Pedido", "Data/hora do pedido", "Cliente", "Valor", "Confirmada às"], conf)
    h .= Secao("conferir", "Conferir à mão no PDV", ["Pedido", "Data/hora do pedido", "Cliente", "Hora", "Motivo"], conferir)
    h .= Secao("puladas", "Puladas – fazer à mão no PDV", ["Pedido", "Data/hora do pedido", "Valor", "Motivo"], pul)
    h .= Secao("depois", "Não estavam no relatório – ficaram na lista", ["Pedido", "Data/hora do pedido", "Valor"], dep,
        LISTA_COMPLETA ? "" : "A lista do PDV não foi lida até o fim; esta parte pode estar incompleta.")
    h .= Secao("fora", "Fora do período do relatório – não saíram no papel e ficaram na lista", ["Pedido", "Data/hora do pedido", "Valor"], foraP)
    h .= '<p class="info" style="margin-top:24px">Detalhes passo a passo: ' Esc(LOG_ARQ) '</p></body></html>'
    FileAppend(h, arq, "UTF-8")
    return arq
}

; ============================== INÍCIO ===============================
; Roda uma parte e segura o erro dela: anota, põe no resumo e devolve false, sem derrubar o script.
Rodar(fn, nome) {
    try {
        fn()
        return true
    } catch as e {
        Anotar(nome ": PAROU - " e.Message)
        ERROS.Push(nome ": " e.Message)
        return false
    }
}

; Confere o MODO, acorda a tela e confere se ela é a mesma em que as posições foram medidas.
Preparar() {
    if MODO != "ENSAIO" && MODO != "PASSO" && MODO != "AUTOMATICO"
        Falha('MODO tem que ser "ENSAIO", "PASSO" ou "AUTOMATICO".')
    ; acorda a tela (pode estar apagada às 5h) e não deixa o Windows apagar
    ; a tela nem suspender enquanto a automação roda
    DllCall("SetThreadExecutionState", "UInt", 0x80000003)
    MouseMove(1, 1, 0, "R")
    MouseMove(-1, -1, 0, "R")
    Sleep 3000
    if A_ScreenDPI != 96 || A_ScreenWidth != 1366 || A_ScreenHeight != 768 || AreaUtilBaixo() != 720
        Falha("A tela está em " A_ScreenWidth "x" A_ScreenHeight " a " A_ScreenDPI " dpi, com a barra de tarefas em " AreaUtilBaixo()
            . ". As posições foram medidas em 1366x768 a 100%, com a barra em 720.")
}

; A ordem das partes. O PDV só começa se o relatório saiu: a venda fechada some do relatório
Anotar("==== início (" MODO ", versão " VERSAO ") ====")
okInicio := Rodar(Preparar, "Início")
okRelatorio := okInicio && Rodar(ParteRelatorio, "Relatório")
arqItens := ""
try                                      ; se a lista de itens falhar, as vendas são fechadas do mesmo jeito
    arqItens := GerarItens(okRelatorio && MODO != "ENSAIO")
catch as e
    Avisar("Não consegui criar a lista de itens: " e.Message)
if okRelatorio || (okInicio && CONFIRMAR_PDV_SE_RELATORIO_FALHAR)
    Rodar(PartePDV, "PDV")
else
    Anotar("O PDV não foi mexido.")
if okRelatorio && MODO != "ENSAIO"
    ConferirFila()

ConferirPapel()
qtd := 0
for f in FECHADOS
    qtd += Confirmada(f) ? 1 : 0
fimMsg := (MODO = "ENSAIO" ? "Fim do ENSAIO (nada foi confirmado). Seriam confirmadas: " : "Fim. Vendas confirmadas: ") qtd
    . " | Conferir à mão: " (FECHADOS.Length - qtd) " | Puladas: " PULADOS.Length " | Não estavam no relatório: " DEPOIS.Length
Anotar(fimMsg)
arqResumo := ""
try {
    arqResumo := GerarResumo(okRelatorio, arqItens)
    Anotar("Resumo salvo em: " arqResumo)
} catch as e
    Anotar("Não consegui salvar o resumo: " e.Message)
if MODO = "PASSO"
    MsgBox(fimMsg, "Automação Tray", "4096")
if ABRIR_RESUMO_NO_FIM && arqResumo != ""
    try Run('"' arqResumo '"')
ExitApp
