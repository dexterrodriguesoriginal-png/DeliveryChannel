# Codex — PDV v2, Etapa E20: tablet e celular (layout em passos, alvos grandes, câmera como leitor)

## 0. PRIMEIRO PASSO (obrigatório, antes de qualquer coisa)
```
git fetch origin feat/pdv-v2 && git checkout -B codex/pdv-e20 origin/feat/pdv-v2
```
- Trabalhe SOMENTE no branch `codex/pdv-e20`; abra o PR para `feat/pdv-v2` (NUNCA `main`; nunca push direto em main/feat; nunca force push). Não faça merge.
- Commits pequenos, um por passo (se a cota acabar, o que foi commitado não se perde): (1) hook de modo de apresentação + testes → (2) alvos de toque e teclas F como botões (tablet) + CSS → (3) fluxo em passos no celular (Produtos → Carrinho → Pagamento, total fixo, gaveta) + testes → (4) serviço de câmera com `BarcodeDetector` + testes com detector falso → (5) fallback ZXing sob demanda + testes → (6) tela/painel "Câmera" + integração com a busca + testes → (7) ajustes claro/escuro e retrato/paisagem → (8) docs `docs/pdv/codex/E20_tablet_celular.md`.
- **Sem SQL nesta etapa.** Não crie migração, não toque staging/produção, nenhum segredo/URL de banco em arquivo, nada de `console.log` de dados.
- **NUNCA** use `_store_tool_enabled(t,'pos')` nem ferramenta `pos` em `store_tools` (só existem `waiter`/`kitchen`). A trava do PDV v2 continua sendo `_pdv_v2_enabled` / `usePdvV2`.
- NÃO altere `pos_sale_v3`, migrações existentes, `public/pdv-sw.js`, o `PDVModal.tsx` antigo, o parser de etiqueta da E18 (`scaleLabel.ts`/`scaleItem.ts`) nem a balança serial da E19 (`src/pdv/scale/*`), salvo para reaproveitar. **Regressão zero no desktop:** acima de 1300 px de largura em paisagem o PDV deve ficar exatamente como hoje (teclas F, leitor USB, balança serial).
- Leia antes: `docs/pdv/plano_pdv.md` (seção **7.1** "Layout por dispositivo" e **câmera como leitor**, linha **E20**, risco **R4**), `src/pdv/sale/SaleScreen.tsx`, `src/pdv/sale/sale.css` (já existem media queries de retrato/≤760 px e `@container` do item atual — **reaproveite e organize, não duplique**), `src/pdv/sale/ProductGrid.tsx`, `CategoryTabs.tsx`, `CurrentItem.tsx`, `src/pdv/payment/*` (tela de pagamento já tem breakpoints 740/960 px), `src/pdv/shell/shell.css`, `src/pdv/sale/saleInput.ts` e o mockup `docs/pdv/mockup/venda.html`.

## 1. Modo de apresentação — um componente, três modos (sem layouts separados)
- Hook puro `src/pdv/device/usePdvLayout.ts` (+ teste) baseado em `matchMedia`: **celular** ≤ 700 px de largura; **tablet** ≤ 1300 px; **desktop** acima. Devolve também `orientation` ('portrait'|'landscape') e `touch` (`(pointer: coarse)`). Deve reagir a rotação/redimensionamento e funcionar quando `matchMedia` não existe (jsdom/SSR → desktop).
- Marque o modo em `data-pdv-layout` no elemento raiz da venda para o CSS e os testes. O operador escolhe a orientação; **não trave a orientação**.

## 2. Tablet (paisagem e retrato)
- Mesmo layout do desktop, **alvos de toque ≥ 48×48 px** (botões, abas de categoria, linhas da lista, botões de quantidade, teclado numérico dos painéis "Quantidade/Peso/Cupom"), grade de produtos maior (cartões maiores, foto em destaque), espaçamento que evita toque errado.
- **Teclas F viram botões** sempre visíveis e clicáveis (F1 gaveta, F2…F11 conforme os rótulos existentes em `labels` da `SaleScreen`), respeitando as mesmas permissões e aprovação de gerente de hoje. Nada pode depender de teclado físico em tablet/celular.
- Retrato: lista do pedido + total embaixo, grade em cima, sem rolagem horizontal. Leitor Bluetooth (teclado) continua funcionando como no desktop.

## 3. Celular — fluxo em passos
- Passos: **Produtos → Carrinho → Pagamento**. **Total fixo** no rodapé o tempo todo (valor grande, contagem de itens e botão principal do passo: "Ver carrinho" / "Pagar"). Indicador de passo discreto no topo, voltar sem perder o carrinho.
- Menu em **gaveta** (botão no topo) com as ações que no desktop são teclas F (nova venda, gaveta, desconto, cupom, excluir item, sair, balança…) em lista de botões grandes.
- Item atual (herói da E13) vira cartão compacto; busca sempre acessível; categorias em abas roláveis; sem rolagem horizontal da página; teclado virtual não pode cobrir o botão principal (use `dvh`/`visualViewport` onde precisar).
- O fluxo de pagamento da E14/E15 (inclusive PIX) é reaproveitado — só garanta que cabe e é tocável em ≤ 700 px.
- Máquina de passos em módulo puro com testes: carrinho vazio não avança para Pagamento; adicionar item não troca de passo sozinho; voltar mantém carrinho e busca; concluir a venda volta para Produtos.
- A tela "Balança" (E19) continua mostrando a mensagem "só funciona no Chrome ou Edge do computador" no celular/tablet, sem quebrar.

## 4. Câmera como leitor
- Serviço `src/pdv/camera/cameraScanner.ts` (+ testes com `getUserMedia` e detector falsos). **Só abre com gesto do usuário** (botão "Câmera" ao lado da busca, **só em celular/tablet ou quando há câmera**). Exige HTTPS/contexto seguro: sem `navigator.mediaDevices` → mensagem clara e nada quebra.
- Detecção: use `BarcodeDetector` nativo **somente se** `BarcodeDetector.getSupportedFormats()` incluir os formatos necessários (não basta a classe existir). Senão, **fallback ZXing carregado sob demanda** (import dinâmico; não entra no bundle inicial do PDV). Preferência: `zxing-wasm` (leitor) com o arquivo `.wasm` **empacotado pelo Vite** (`?url`), **sem CDN externa**; se isso não for viável no build, use `@zxing/browser` (JS puro) e explique no PR. Fixe a versão exata e rode o `npm audit` do pacote novo.
- Formatos: **EAN-13 (inclui etiquetas de balança da E18), EAN-8, Code128, QR**. O texto lido entra **exatamente no mesmo caminho do leitor USB/busca digitada** (`submit` da busca), para que EAN-13 de balança (E18), SKU e código de barras cadastrado funcionem sem código duplicado.
- Modo contínuo com **debounce**: o mesmo código não é lido de novo por 2 s; feedback ao ler (vibração `navigator.vibrate` quando existir e aviso visual curto); botão "Fechar". Sem tentativa de ler quando a aba está oculta.
- **Limpeza obrigatória:** parar todas as trilhas do `MediaStream`, cancelar o laço de leitura (`requestAnimationFrame`/timers) e liberar o vídeo ao fechar, ao desmontar, ao trocar de passo e quando a aba vai para segundo plano. Nenhum vazamento de câmera aberta, nenhum laço sem fim. Permissão negada, câmera ocupada, nenhuma câmera e erro do ZXing → mensagens em pt-BR; o operador sempre consegue digitar.
- Escolha a câmera traseira por padrão (`facingMode: 'environment'`) com opção de alternar; sem lanterna/zoom nesta etapa.

## 5. Design e UX (prioridade máxima)
- Nada com cara de planilha: cartões, hierarquia visual clara, tipografia grande para valores, transições curtas respeitando `prefers-reduced-motion`, tudo usando os tokens `--pdv-*` do tema da loja (claro/escuro, cores e logo da loja, modelo Clássico).
- Verifique retrato e paisagem em 360×800 (celular), 768×1024 e 1024×768 (tablet) e 1366×768 (desktop, sem mudança).

## 6. Testes obrigatórios
- Hook de layout (três modos, rotação, sem `matchMedia`); máquina de passos; câmera com detector nativo falso, com ZXing falso (mock do import dinâmico), com `getUserMedia` negado/ausente, debounce, limpeza das trilhas ao fechar/desmontar; SaleScreen nos três modos (botões F visíveis em tablet; gaveta no celular; total fixo; câmera alimenta a busca e uma etiqueta EAN-13 da E18 vira item com peso); regressão: desktop sem diferença (testes atuais da SaleScreen passam sem alteração de expectativa).
- Se houver ferramenta de captura de tela instalada (ex.: Playwright), anexe capturas nos três tamanhos ao PR; se não houver, diga que **não foram feitas**.

## 7. Verificação local antes do PR
`npx tsc --noEmit` (0 erros), build com `VITE_SUPABASE_URL=https://placeholder.supabase.co VITE_SUPABASE_PUBLISHABLE_KEY=placeholder npm run build` (confirme que o ZXing virou chunk separado e que o chunk inicial do PDV não cresceu de forma relevante), Vitest completo (`npx vitest run`) e as suítes PGlite continuam passando (sem SQL novo). No PR (pt-BR): o que mudou, decisões, verificação e o que ficou fora (celular/tablet físico, câmera real, iOS Safari, Chrome Android real, câmera em PC Windows, leitor Bluetooth real).

## 8. Decisões padrão desta etapa (o David pode barrar)
- Breakpoints 700/1300 px do plano; sem trava de orientação; câmera só abre por botão; leitura contínua com debounce de 2 s; câmera traseira por padrão; sem lanterna/zoom; sem tela do cliente (fica para a E22); balança serial continua só no desktop.
