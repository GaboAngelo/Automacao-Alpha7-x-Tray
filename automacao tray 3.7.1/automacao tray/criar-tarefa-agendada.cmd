@echo off
rem Cria a tarefa "Automacao Tray" no Agendador de Tarefas do Windows:
rem segunda a sexta, as 05:00, para o usuario que esta usando o Windows agora.
rem A tarefa so roda com a sessao do Windows aberta (ela usa a tela).
setlocal
set "AHK=%ProgramFiles%\AutoHotkey\v2\AutoHotkey64.exe"
set "SCRIPT=%~dp0automacao-tray.ahk"
if not exist "%AHK%" goto semahk
if not exist "%SCRIPT%" goto semscript
schtasks /create /tn "Automacao Tray" /sc weekly /d MON,TUE,WED,THU,FRI /st 05:00 /tr "\"%AHK%\" \"%SCRIPT%\"" /f
if errorlevel 1 goto erro
echo.
echo Pronto: a tarefa "Automacao Tray" vai rodar de segunda a sexta, as 05:00.
echo Para testar agora: abra o Agendador de Tarefas, clique com o botao direito
echo em "Automacao Tray" e escolha Executar.
findstr /r /b /c:"MODO *:= *.AUTOMATICO" "%SCRIPT%" >nul
if errorlevel 1 goto ensaio
goto fim
:ensaio
echo.
echo ATENCAO: no automacao-tray.ahk o MODO ainda nao esta em "AUTOMATICO".
echo Assim a tarefa nao confirma as vendas sozinha. Troque o MODO depois dos testes.
goto fim
:semahk
echo Nao achei o AutoHotkey v2 em "%AHK%".
echo Instale o AutoHotkey v2 pelo site autohotkey.com e rode este arquivo de novo.
goto fim
:semscript
echo Nao achei o automacao-tray.ahk na mesma pasta deste arquivo.
goto fim
:erro
echo.
echo Nao consegui criar a tarefa. Veja a mensagem acima.
:fim
echo.
pause
