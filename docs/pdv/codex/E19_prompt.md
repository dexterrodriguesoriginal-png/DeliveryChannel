# Codex — PDV v2, Etapa E19: balança serial no PC (Web Serial) + modo diagnóstico

## 0. PRIMEIRO PASSO (obrigatório, antes de qualquer coisa)
```
git fetch origin feat/pdv-v2 && git checkout -B codex/pdv-e19 origin/feat/pdv-v2
```
- Trabalhe SOMENTE no branch `codex/pdv-e19`; abra o PR para `feat/pdv-v2` (NUNCA `main`; nunca push direto em main/feat; nunca force push). Não faça merge.
- Commits pequenos, um por passo: (1) tipos + parsers de quadro puros + testes → (2) máquina de estabilidade + testes → (3) serviço Web Serial com porta simulada + testes → (4) configuração local do aparelho + testes → (5) painel "Peso" com leitura ao vivo → (6) tela "Balança" (conectar, configurar, diagnóstico) → (7) chip de status + CSS (claro/escuro) + testes de tela → (8) docs `docs/pdv/codex/E19_serial_scale.md`. Se a cota acabar, o que foi commitado não se perde.
- **Sem SQL nesta etapa.** Não crie migração, não toque staging/produção, nenhum segredo/URL de banco em arquivo, nada de `console.log` de dados.
- **NUNCA** use `_store_tool_enabled(t,'pos')` nem ferramenta `pos` em `store_tools` (só existem `waiter`/`kitchen`). A trava do PDV v2 continua sendo `_pdv_v2_enabled` / `usePdvV2`.
- NÃO altere `pos_sale_v3`, migrações existentes, `public/pdv-sw.js`, o `PDVModal.tsx` antigo nem o parser de etiqueta da E18 (`scaleLabel.ts`/`scaleItem.ts`), salvo para reaproveitar. Regressão zero: sem balança configurada (ou navegador sem Web Serial), o PDV se comporta exatamente como hoje (painel "Peso" digitado da E18 e etiqueta EAN-13).
- Leia antes: `docs/pdv/plano_pdv.md` (seção **6.2** — linha "Balança conectada" e o parágrafo de viabilidade —, linha **E19**, riscos **R3/R4**), `docs/pdv/codex/E18_scale_labels.md`, `src/pdv/sale/WeightPanel.tsx`, `src/pdv/sale/SaleScreen.tsx` (painel `'Peso'`, `choose`, `submit`, `insert`), `src/pdv/sale/quantity.ts`, `src/pdv/shell/PdvShell.tsx` e `src/pdv/device/pdvDeviceApi.ts` (identidade do aparelho pareado e uso de `localStorage`).

## 1. Parsers de quadro puros — `src/pdv/scale/protocols.ts` (+ `protocols.test.ts`)
- Tipo `ScaleReading = { grams: number | null; stable: boolean | null; flags: string[]; raw: string }` (`stable=null` quando o protocolo não informa).
- Presets: **Toledo (Prix)**, **Filizola**, **Elgin (DP)** e **Genérico (texto com peso)**. Cada preset define: comando de pedido de peso (ex.: ENQ `0x05`) ou leitura contínua, delimitadores (STX/ETX, CR/LF), casas decimais e onde ficam os indicadores de estabilidade/sobrecarga/negativo quando existirem.
- **Os quadros reais variam por modelo e configuração** — o plano proíbe assumir. Implemente os presets a partir da documentação pública disponível, marque cada um como **"a homologar"** no código e na doc, e deixe tudo sobrescrevível na configuração (comando, delimitador, casas decimais, unidade kg/g). O preset Genérico extrai o primeiro número do quadro (aceita `,` ou `.`).
- Robustez: quadro parcial/fragmentado entre leituras (buffer com limite), lixo entre quadros, peso negativo, sobrecarga (`IIIII`/`OL`/similar) e zero → leitura inválida com motivo; nunca lança exceção não tratada.
- Testes com bytes (`Uint8Array`) para cada preset: quadro completo, fragmentado em 2–3 pedaços, dois quadros num pedaço só, lixo, sobrecarga, negativo, zero, 0,350 kg (zeros à esquerda).

## 2. Estabilidade — `src/pdv/scale/stability.ts` (+ testes)
- Estável quando o protocolo diz estável **ou**, se não informar, quando N leituras seguidas (padrão 3) ficam dentro de ±tolerância (padrão 2 g) em até 1,5 s. Peso ≤ 0, sobrecarga ou leitura velha (> 2 s sem dado) = **não liberado**. Teste com relógio falso.

## 3. Serviço Web Serial — `src/pdv/scale/serialScale.ts` (+ testes com porta simulada)
- Só existe se `'serial' in navigator`. `connect()` usa `navigator.serial.requestPort()` (gesto do usuário); nas próximas aberturas reconecta sozinho por `navigator.serial.getPorts()` comparando `getInfo()` (usbVendorId/usbProductId) salvo.
- Configuração: baud (padrão 9600; opções 2400/4800/9600/19200), dataBits 7/8 (padrão 8), parity none/even/odd, stopBits 1/2, preset e intervalo de pedido (padrão 300 ms para protocolos de pedido).
- Trata: permissão negada, porta ocupada por outro programa, cabo desconectado (evento `disconnect` → status "Balança desconectada", reconecta quando a porta volta), fechar limpo (cancelar reader, liberar lock, fechar porta) ao sair do PDV/trocar de aparelho. Nenhum loop sem fim, nenhum vazamento de reader.
- Crie um `FakeSerialPort` de teste (ReadableStream/WritableStream) e cubra: conecta, recebe quadros fragmentados, envia o comando de pedido no intervalo, desconecta e reconecta, permissão negada, navegador sem Web Serial.

## 4. Configuração local do aparelho — `src/pdv/scale/scaleConfig.ts`
- Guardada em `localStorage` **por aparelho pareado** (chave com o id do aparelho, nunca o token), porque a permissão da porta é do navegador daquele PC. Padrão: **balança desligada**. Valide/normalize ao ler (JSON corrompido → padrão).

## 5. Painel "Peso" com balança — `WeightPanel` / `SaleScreen`
- Se a balança estiver ligada e conectada: mostra o peso ao vivo grande (kg, 3 casas), selo **"Estável"/"Estabilizando…"**, prévia "0,350 kg × R$ 39,90/kg = R$ 13,97". **Enter só confirma peso estável e > 0**; botão "Digitar peso" volta ao teclado da E18 a qualquer momento. Esc cancela.
- Sem balança, desconectada ou com erro: painel digitado da E18 exatamente como hoje, com aviso discreto "Balança desconectada — digite o peso".
- Etiqueta EAN-13 (E18) continua funcionando igual; a balança serial só entra no fluxo de produto vendido por peso escolhido sem etiqueta.
- O servidor continua mandando no preço (`pos_sale_v3` recalcula).

## 6. Tela "Balança" no PDV (menu do aparelho)
- Liga/desliga, **Conectar balança** (abre o seletor do Chrome), preset, baud/bits/paridade/stop, casas decimais, botão **Testar** com peso ao vivo e selo de estabilidade.
- **Modo diagnóstico:** últimos 50 quadros em texto e HEX com horário, contador de quadros válidos/inválidos e motivo, botão **Copiar diagnóstico** (para mandar ao suporte). Nada é enviado à internet.
- Navegador sem Web Serial (Safari, celular, tablet): mensagem clara "Balança conectada só funciona no Chrome ou Edge do computador. Use a etiqueta ou digite o peso." e nada quebra.
- Visual polido e moderno (nada de cara de planilha), claro/escuro, alvos grandes, consistente com o painel "Peso" e o cartão "Balança e etiquetas" da E18.

## 7. Chip de status
- Na barra de status do PDV (onde ficam caixa/operador), chip "Balança: conectada / desconectada / estabilizando" **só quando a balança estiver ligada neste aparelho**.

## 8. Verificação local antes do PR
`npx tsc --noEmit` (0 erros), build com `VITE_SUPABASE_URL=https://placeholder.supabase.co VITE_SUPABASE_PUBLISHABLE_KEY=placeholder`, Vitest do que mudou (protocolos, estabilidade, serviço com porta simulada, config, WeightPanel/SaleScreen, tela Balança) e as 23 suítes PGlite continuam passando (sem SQL novo). No PR (pt-BR): o que mudou, decisões, verificação e o que ficou fora (balança física real de cada marca, Chrome/Edge real com porta USB-serial, tara/zero remoto).
