# Automação Tray

Automação em **AutoHotkey v2** que roda no notebook do caixa da farmácia e faz, sem ninguém mexer:

1. **Relatório (A7Pharma):** gera o relatório *Análise de Orçamento* com o perfil `Automacao Tray` (Status Confirmado, Depósito Central) e imprime na Epson.
2. **Confirmação (PDV - NF-e):** finaliza uma a uma as vendas com Forma Pgto **TRAY** feitas até o horário do relatório, conferindo pagamento e valor antes de emitir cada nota.
3. **Resumo:** grava uma página com as vendas confirmadas, os pedidos que chegaram depois do horário e os pedidos pulados para fazer à mão.

Agendada de segunda a sexta às 05:00. Versão rápida, de 21/12/2026.

## Como funciona

A automação controla o A7Pharma e o PDV como uma pessoa faria: lê a tela com o OCR do Windows, confere cores em pontos medidos e usa clique e teclado. Cada pedido segue este caminho no PDV:

```mermaid
flowchart TD
    A[F2: abre a lista] --> B{Pedido TRAY<br/>até o corte?}
    B -- não --> Z[Fim: grava o resumo]
    B -- sim --> C[Clica na linha e em ENT Ok]
    C --> D{Aviso ao abrir?}
    D -- sim --> P[Pula o pedido<br/>fica para fazer à mão] --> A
    D -- não --> E[Dados do Consumidor: F1]
    E --> F[Tela de venda: F1]
    F --> G{Fechamento:<br/>TRAY e valor certos?}
    G -- não --> X[Para: a venda fica aberta no PDV]
    G -- sim --> H[ENT: emite a nota]
    H --> I[Venda Finalizada: ENT] --> A
```

- **Antes da tela de venda**, um erro só pula o pedido.
- **Depois que a tela de venda abre**, o cupom já tem número: um erro para a automação, que deixa a venda como está.
- O PDV só é mexido se o relatório for impresso, porque as vendas finalizadas saem do status Confirmado e somem do relatório.

## Requisitos

| Item | Requisito |
| --- | --- |
| Sistema | Windows 10 ou 11 em português (o OCR do Windows vem com o idioma) |
| Tela | 1366×768, escala 100%; com outra resolução o script não começa |
| Programa | [AutoHotkey v2](https://www.autohotkey.com/v2/) |
| A7Pharma | `C:\Alpha7\A7Pharma\A7Pharma.exe`, com usuário que acessa o relatório |
| PDV | `C:\Alpha7\A7Pharma-PDV\A7Pharma-PDV.exe`, com usuário do caixa |
| Perfil do relatório | Perfil público `Automacao Tray` no A7Pharma: Status = Confirmado, Unidade de Negócio = Depósito Central |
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
4. Rode uma vez acompanhando, com `MODO_PASSO_A_PASSO := true`: dois cliques no `automacao-tray.ahk`. Antes de cada passo aparece uma janela; Cancelar para tudo. Cada venda confirmada emite nota de verdade.
5. Troque para `MODO_PASSO_A_PASSO := false` e dê dois cliques em `criar-tarefa-agendada.cmd`.

## Configuração

Bloco `CONFIGURAÇÃO` no começo do `automacao-tray.ahk`:

| Variável | Padrão | Descrição |
| --- | --- | --- |
| `A7_EXE` | `C:\Alpha7\A7Pharma\A7Pharma.exe` | Caminho do A7Pharma |
| `A7_USUARIO` / `A7_SENHA` | `340` / vazio | Login do A7Pharma |
| `PERFIL` | `Automacao Tray` | Perfil carregado no relatório |
| `IMPRESSORA` | `EPSON L3150 Series` | Impressora do relatório, nome exato do Windows |
| `PDV_EXE` | `C:\Alpha7\A7Pharma-PDV\A7Pharma-PDV.exe` | Caminho do PDV |
| `PDV_USUARIO` / `PDV_SENHA` | `340` / vazio | Login do PDV |
| `MODO_PASSO_A_PASSO` | `true` | Pergunta antes de cada passo; `false` para rodar agendado |
| `CONFIRMAR_PDV_SE_RELATORIO_FALHAR` | `false` | Sem relatório impresso, não mexe no PDV |
| `MAX_VENDAS` | `500` | Limite de vendas por execução |
| `MAX_PULADOS_SEGUIDOS` | `5` | Para depois de tantos pedidos seguidos com erro ao abrir |
| `CONFERIR_VALOR` | `true` | Confere o total do Fechamento com o Valor da lista |
| `LEITURA_MS` | `500` | Intervalo entre leituras da tela no PDV (ms); 300 é mais rápido, 800 a 1000 se errar telas |
| `PDV_ABRIR_MIN` | `15` | Tempo máximo para o PDV abrir, incluindo a atualização do banco de dados |
| `LIMITAR_PELO_RELATORIO` | `true` | Só confirma pedidos com Data Hora até o segundo em que o relatório foi gerado |
| `ABRIR_RESUMO_NO_FIM` | `true` | Deixa o resumo aberto no navegador no fim |

## Agendamento

`criar-tarefa-agendada.cmd` cria a tarefa **Automacao Tray** no Agendador de Tarefas, para o usuário logado. O comando equivalente:

```
schtasks /create /tn "Automacao Tray" /sc weekly /d MON,TUE,WED,THU,FRI /st 05:00 /tr "\"C:\Program Files\AutoHotkey\v2\AutoHotkey64.exe\" \"C:\Automacao Tray\automacao-tray.ahk\"" /f
```

No horário, o notebook precisa estar ligado na tomada, sem suspender, com a sessão do Windows aberta e desbloqueada, A7Pharma e PDV fechados e ninguém usando. Se o Windows reiniciar sozinho para atualizar, a tarefa não roda naquele dia.

Remover: `schtasks /delete /tn "Automacao Tray" /f`.

## Saídas

| Arquivo | Conteúdo |
| --- | --- |
| `Resumos/Resumo Tray AAAA-MM-DD HHMM.html` | Um por execução: horários, hora de corte, totais, vendas confirmadas (pedido, data e hora, cliente, valor, hora da confirmação), pedidos depois do horário e pedidos pulados com o motivo |
| `automacao-tray.log` | Cada passo com data e hora; se a automação parar, a linha `PAROU` diz o motivo |

## Regras de segurança

- Só abre pedidos com Forma Pgto TRAY; as outras formas de pagamento são ignoradas.
- Só confirma depois de ver TRAY e o total igual ao Valor da lista na tela de Fechamento; ENT uma vez só por pedido.
- Aviso ao abrir o pedido (por exemplo, cidade sem código IBGE): aperta OK, pula o pedido e lista no resumo.
- Nunca cancela venda, cupom ou orçamento, nunca usa F9 e nunca digita senha de supervisor.
- Nunca aperta ESC na tela inicial do PDV; se aparecer "Deseja realmente fechar o PDV?", responde Não.
- Se o PDV perguntar "Deseja atualizar o banco de dados?", responde Sim e espera.

## Senhas

As senhas ficam escritas no `automacao-tray.ahk`. No repositório, `A7_SENHA` e `PDV_SENHA` devem ficar **vazios**: preencha só na cópia do notebook do caixa e não faça commit a partir dela. Mantenha o repositório privado.

O `.gitignore` deixa fora o log e a pasta `Resumos/`, que têm nomes de clientes e números de pedidos.

## Limitações conhecidas

- Posições, cores e textos medidos no notebook do caixa (1366×768, 100%) em 21/12/2026. Atualização do Alpha7, outra resolução ou outro computador podem exigir novas medidas.
- Telas desconhecidas (por exemplo, abertura de caixa) fazem a automação esperar e, se não conseguir seguir, parar com registro no log.
- Tempo medido: 30 s por pedido (confirmação de 21/12/2026). A versão rápida tem estimativa de 12 a 15 s por pedido, ainda não medida.
- Ainda não rodaram em produção: a versão rápida, a resposta à atualização do banco de dados e o agendamento às 05:00.

## Créditos

- `OCR.ahk`: [Descolada/OCR](https://github.com/Descolada/OCR), licença MIT (`OCR-LICENSE.txt`).
