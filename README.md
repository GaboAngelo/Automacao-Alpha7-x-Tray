# Automação Tray

Automação em **AutoHotkey v2** que roda no notebook do caixa da farmácia e faz, sem ninguém mexer:

1. **Relatório (A7Pharma):** gera o relatório *Análise de Orçamento* com o perfil `Automacao Tray` (Status Confirmado, Depósito Central, Mês Atual), salva a lista de pedidos dele em CSV e imprime na Epson.
2. **Confirmação (PDV - NF-e):** fecha uma a uma as vendas com Forma Pgto **TRAY**. Se o relatório tem a coluna Identificação, só as dos pedidos que saíram nele; sem essa coluna, as que já estavam na lista do PDV quando ela foi aberta. Não compara preço: cada venda é fechada uma vez só, e a prova de que fechou certo é o pedido sair da lista.
3. **Resumo:** grava uma página com as vendas confirmadas, o que precisa ser conferido ou feito à mão e os pedidos que ficaram na lista.

Agendada de segunda a sexta às 05:00. Versão 3.7.1, de 28/12/2026.

## Como funciona

A automação controla o A7Pharma e o PDV como uma pessoa faria: lê a tela com o OCR do Windows, confere cores em pontos medidos e usa clique e teclado. Cada pedido segue este caminho no PDV:

```mermaid
flowchart TD
    A[F2: abre a lista] --> S{O último pedido<br/>saiu da lista?}
    S -- não --> N[Não fecha de novo:<br/>vai para Conferir à mão] --> B
    S -- sim --> B{Tem pedido TRAY<br/>que saiu no relatório?}
    B -- não --> Z[Fim: grava o resumo]
    B -- sim --> C[Marca a linha e clica em ENT Ok]
    C --> D{Aviso ao abrir?}
    D -- sim --> P[Pula o pedido:<br/>fica para fazer à mão] --> A
    D -- não --> E[Dados do Consumidor: F1]
    E --> F[Tela de venda: espera todos<br/>os produtos entrarem e F1]
    F --> G{Fechamento:<br/>é TRAY?}
    G -- não --> X[Para: a venda fica aberta no PDV]
    G -- sim --> H[ENT uma vez: emite a nota]
    H --> I[Venda Finalizada: ENT] --> A
```

- **Antes da tela de venda**, um erro só pula o pedido (o que não abriu é tentado mais uma vez).
- **Depois que a tela de venda abre**, o cupom já tem número: um erro para a automação, que deixa a venda como está.
- O PDV só é mexido se o relatório for enviado para a impressora, porque as vendas finalizadas saem do status Confirmado e somem do relatório.

## Requisitos

| Item | Requisito |
| --- | --- |
| Sistema | Windows 10 ou 11 em português (o OCR do Windows vem com o idioma) |
| Tela | 1366×768, escala 100%, barra de tarefas embaixo e sempre visível; com outra medida o script não começa |
| Programa | [AutoHotkey v2](https://www.autohotkey.com/v2/) |
| A7Pharma | `C:\Alpha7\A7Pharma\A7Pharma.exe`, com usuário que acessa o relatório |
| PDV | `C:\Alpha7\A7Pharma-PDV\A7Pharma-PDV.exe`, com usuário do caixa |
| Perfil do relatório | Perfil público `Automacao Tray` no A7Pharma: Status = Confirmado, Unidade de Negócio = Depósito Central, Data Hora = Mês Atual. Colunas em uso: Cód. Barras, Embalagem e Itens (uma linha por produto, com o total). Com a coluna Identificação, a automação volta a conferir o número de cada pedido |
| Impressora | `EPSON L3150 Series` (configurável) |

## Arquivos

| Arquivo | Descrição |
| --- | --- |
| `automacao-tray.ahk` | Script principal; a configuração fica no começo |
| `OCR.ahk` | Leitura de texto da tela pelo OCR do Windows ([Descolada/OCR](https://github.com/Descolada/OCR), licença MIT) |
| `OCR-LICENSE.txt` | Licença do `OCR.ahk` |
| `criar-tarefa-agendada.cmd` | Cria a tarefa de segunda a sexta às 05:00 |
| `.gitignore` | Deixa fora do repositório o log e os resumos |

Gerados ao rodar (fora do git): `automacao-tray.log` e a pasta `Resumos/`.

## Instalação

1. Instale o AutoHotkey v2 com as opções padrão. O executável fica em `C:\Program Files\AutoHotkey\v2\AutoHotkey64.exe`.
2. Coloque os arquivos do repositório em `C:\Automacao Tray`:

   ```
   git clone <url-do-repositorio> "C:\Automacao Tray"
   ```

3. Abra o `automacao-tray.ahk` no Bloco de Notas e preencha `A7_SENHA` e `PDV_SENHA` (veja [Senhas](#senhas)).
4. Rode nesta ordem, trocando o `MODO` no mesmo arquivo:

   | `MODO` | O que faz | Passe para o próximo quando |
   | --- | --- | --- |
   | `"ENSAIO"` | Gera o relatório, abre a janela de impressão e cancela, lê a lista inteira do PDV, abre um pedido só até Dados do Consumidor e volta. Não imprime nem confirma nada | O resumo mostrar os mesmos pedidos que estão na lista do PDV |
   | `"PASSO"` | Vale de verdade e pergunta antes de cada passo; Cancelar para tudo | Alguns pedidos fecharem certo |
   | `"AUTOMATICO"` | Vale de verdade, sozinho | – |

   Cada venda confirmada emite nota de verdade e não dá para desfazer.
5. Com `MODO := "AUTOMATICO"`, dê dois cliques em `criar-tarefa-agendada.cmd`.

## Configuração

Bloco `CONFIGURAÇÃO` no começo do `automacao-tray.ahk`:

| Variável | Padrão | Descrição |
| --- | --- | --- |
| `MODO` | `"ENSAIO"` | `"ENSAIO"`, `"PASSO"` ou `"AUTOMATICO"` (veja [Instalação](#instalação)) |
| `A7_EXE` | `C:\Alpha7\A7Pharma\A7Pharma.exe` | Caminho do A7Pharma |
| `A7_USUARIO` / `A7_SENHA` | `vazio` / vazio | Login do A7Pharma |
| `PERFIL` | `Automacao Tray` | Perfil carregado no relatório |
| `IMPRESSORA` | `EPSON L3150 Series` | Impressora do relatório, nome exato do Windows |
| `PDV_EXE` | `C:\Alpha7\A7Pharma-PDV\A7Pharma-PDV.exe` | Caminho do PDV |
| `PDV_USUARIO` / `PDV_SENHA` | `vazio` / vazio | Login do PDV |
| `CONFIRMAR_PDV_SE_RELATORIO_FALHAR` | `false` | Sem relatório, não mexe no PDV |
| `LIMITAR_PELO_RELATORIO` | `true` | Só confirma os pedidos que saíram no relatório ou, sem a coluna Identificação, os que já estavam na lista do PDV. Deixe `true`: `false` fecha também os que chegarem durante a execução e, com a coluna Identificação, faz a automação pular quase todos |
| `ABRIR_CAIXA` | `true` | Se o PDV disser que não existe sessão de caixa aberta, abre com F11 e ENT; `false` para e avisa. No `ENSAIO` nunca abre |
| `MAX_VENDAS` | `500` | Limite de vendas por execução |
| `MAX_PULADOS_SEGUIDOS` | `5` | Para depois de tantos pedidos seguidos com erro ao abrir; o aviso de Código IBGE não conta |
| `LEITURA_MS` | `500` | Intervalo entre leituras da tela no PDV (ms); 300 é mais rápido, 800 a 1000 se o notebook ficar lento |
| `PDV_ABRIR_MIN` | `15` | Tempo máximo para o PDV abrir, incluindo a atualização do banco de dados |
| `ABRIR_RESUMO_NO_FIM` | `true` | Deixa o resumo aberto no navegador no fim |

## Agendamento

`criar-tarefa-agendada.cmd` cria a tarefa **Automacao Tray** no Agendador de Tarefas, para o usuário logado. O comando equivalente:

```
schtasks /create /tn "Automacao Tray" /sc weekly /d MON,TUE,WED,THU,FRI /st 05:00 /tr "\"C:\Program Files\AutoHotkey\v2\AutoHotkey64.exe\" \"C:\Automacao Tray\automacao-tray.ahk\"" /f
```

No horário, o notebook precisa estar ligado na tomada, sem suspender, com a sessão do Windows aberta e desbloqueada, "Não incomodar" ligado, A7Pharma e PDV fechados e ninguém usando. Se o Windows reiniciar sozinho para atualizar, a tarefa não roda naquele dia. Feriado em dia de semana conta como dia normal: desabilite a tarefa na véspera se não quiser que rode.

Remover: `schtasks /delete /tn "Automacao Tray" /f`.

## Saídas

| Arquivo | Conteúdo |
| --- | --- |
| `Resumos/Resumo Tray AAAA-MM-DD HHMM.html` | Um por execução (no ensaio, com ENSAIO no nome): avisos, hora do relatório, totais, tempo médio por venda e as partes Vendas confirmadas, Conferir à mão, Puladas, Não estavam no relatório (ou Chegaram depois, sem a coluna Identificação) e Fora do período do relatório |
| `Resumos/Relatorio Tray AAAA-MM-DD HHMM.csv` | Conteúdo do relatório impresso. Se tem o número dos pedidos, é a lista que limita o que pode ser fechado |
| `automacao-tray.log` | Cada passo com data e hora; se a automação parar, a linha `PAROU` diz o motivo |

## Regras de segurança

- Só abre pedidos com Forma Pgto TRAY e confere TRAY de novo na tela de Fechamento antes do ENT. As outras formas de pagamento são ignoradas.
- Com a coluna Identificação no relatório, só fecha pedido cujo número está no CSV dele. Se um pedido do relatório não aparecer na lista do PDV, avisa no resumo.
- Sem essa coluna, lê a lista do PDV até o fim antes de começar e só fecha os TRAY que já estão nela. Se não conseguir ler até o fim, fecha todos os TRAY e avisa no resumo.
- Se o CSV não for salvo, não imprime nem mexe no PDV.
- Só finaliza depois que todos os produtos entraram na tela de venda.
- Fecha cada pedido uma vez. Se ele continuar na lista, não fecha de novo: vai para Conferir à mão.
- Lê o número e a hora de cada pedido em ampliações diferentes da tela até as leituras concordarem. Se não concordarem, pula o pedido e lista no resumo.
- Aviso ao abrir o pedido (por exemplo, cidade sem código IBGE): aperta OK, pula o pedido e lista no resumo.
- Só aperta OK em aviso que não tem outro botão. Pergunta que não conhece fica sem resposta, e a automação para.
- "Não Existe Sessão de Caixa Aberta" (primeiro acesso do dia): dá OK, aperta F11 e confirma a Abertura de Caixa. Se o PDV recusar, para e mostra o motivo.
- "Atualizar a Base de Dados do PDV?": responde Sim e espera. O aviso de produtos com problema de tributação que vem depois recebe só OK. "Deseja realmente fechar o PDV?": responde Não. Se uma janela do PDV ficar escondida atrás dele, o script traz para a frente antes de ler.
- Nunca cancela venda, cupom ou orçamento, nunca usa F9 e nunca digita senha de supervisor.

## Senhas

As senhas ficam escritas no `automacao-tray.ahk`. No repositório, `A7_SENHA` e `PDV_SENHA` devem ficar **vazios**: preencha só na cópia do notebook do caixa e não faça commit a partir dela. Mantenha o repositório privado.

O `.gitignore` deixa fora o log e a pasta `Resumos/`, que têm nomes de clientes e números de pedidos.

## Limitações conhecidas

- A versão 3.1 rodou no notebook do caixa em 22/12/2026: `ENSAIO` completo e `PASSO` com 8 vendas fechadas, sem erro. Em 24/12/2026 a 3.3 abriu o caixa com F11 e fechou 5 vendas em `PASSO`, e a 3.4 fechou 16 em `AUTOMATICO`, sem erro. Em 28/12/2026 a 3.5 fechou 114 dos 115 pedidos do relatório em `AUTOMATICO` (1 pulado por cidade sem código IBGE). No mesmo dia, um `ENSAIO` parou na primeira abertura do PDV: a pergunta da base de dados abriu enquanto o script maximizava o PDV e ficou escondida atrás dele. A 3.7 corrige isso. A 3.7.1 aceita o relatório sem a coluna Identificação e não tem a lista de itens que existiu na 3.8 e na 3.9: em 29/12/2026 fechou 60 de 60 pedidos em `AUTOMATICO`. Ainda não há registro de uma execução às 05:00 pela tarefa agendada.
- Sem a coluna Identificação, um pedido que entra entre a geração do relatório e a leitura da lista do PDV (1 min 32 s em 29/12/2026, com os dois programas fechados no começo) é fechado sem estar no papel.
- O OCR do Windows lê as datas, mas quase sempre perde as horas. A 3.3 usa só o dia nesse caso; quem decide o que é fechado é o número do pedido.
- Posições, cores e textos medidos no notebook do caixa (1366×768, 100%) em 21 e 22/12/2026. Atualização do Alpha7, outra resolução ou outro computador podem exigir novas medidas.
- Telas desconhecidas (por exemplo, abertura de caixa) fazem a automação esperar e, se não conseguir seguir, parar com registro no log.
- Tempo medido: 30 s por pedido (confirmação de 21/12/2026). Em 28/12/2026, em `AUTOMATICO`, a automação levou 9,7 s por pedido (114 vendas em 18 min).
- Se o perfil tiver gravado datas fixas em vez de Mês Atual, o relatório para de incluir o dia quando o mês virar. Nesse caso a automação para antes de imprimir e avisa.

## Créditos

- `OCR.ahk`: [Descolada/OCR](https://github.com/Descolada/OCR), licença MIT (`OCR-LICENSE.txt`).
