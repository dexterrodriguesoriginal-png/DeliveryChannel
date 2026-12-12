# Codex — PDV v2, Etapa E8: Tela de venda base (carrinho, busca/código de barras, quantidade, total gigante, teclas F, cupom, opções)

## 0. PRIMEIRO PASSO (obrigatório, antes de qualquer coisa)
```
git fetch origin feat/pdv-v2 && git checkout -B codex/pdv-e8 origin/feat/pdv-v2
```
- Trabalhe SOMENTE no branch `codex/pdv-e8`; abra o PR para `feat/pdv-v2` (NUNCA para `main`; nunca push direto em main/feat; nunca force push).
- Commits pequenos, um por etapa (acesso a dados → estado do carrinho/cálculo → busca e código de barras → tela e teclas → cupom → opções → testes → docs). Se a cota acabar, o que já foi commitado não se perde.
- Não toque produção nem staging. Nenhum segredo, chave, token ou URL de banco em arquivo algum. Nada de `console.log` de dados da venda.
- Leia antes: `docs/pdv/plano_pdv.md` (seções 3.1–3.5, 4.3–4.4 e a linha E8), `src/pdv/README.md`, `docs/pdv/codex/E7_shell.md`, `src/pdv/shell/PdvShell.tsx` (E7), `src/pdv/device/pdvDeviceApi.ts` (`pdvClient()`), `src/repositories/pdvSaleRepository.ts` (E6), `src/components/establishment/PDVModal.tsx` (PDV antigo: referência de comportamento, NÃO mexer), `src/components/client/customer/ProductOptionsSelector.tsx`, `src/lib/addons.ts`, `src/repositories/productOptionRepository.ts`, `src/repositories/productRepository.ts`, `promotionRepository.validateCouponPos`.
- **Esta etapa é SEM SQL.** Não crie migração. Se descobrir que o operador (CASHIER via `staff-login`) não consegue ler produtos, grupos de opções ou `validate_coupon_pos` por causa de RLS/permissão, PARE e escreva no PR exatamente qual tabela/função/política bloqueia (com a mensagem de erro); não invente contorno. (Já conferido na leitura do repo: a política `products_staff_select` inclui CASHIER; confirme as demais.) Se por acaso precisar alterar função existente, vale a regra CRLF: comparar `md5(replace(pg_get_functiondef(oid), E'\r',''))`, patch sobre o texto normalizado e guardar o original exato para rollback.

## 1. Objetivo
Quando o caixa está aberto (fase `ready` da E7), em vez do cartão "Tela de venda chega na próxima etapa", o operador vê a **tela de venda do PDV v2**: monta o pedido (por código/SKU/nome/código de barras ou tocando em produtos), ajusta quantidade (inclusive peso com vírgula), aplica cupom, escolhe opções/adicionais, e vê o **total sempre enorme**. **O pagamento e a gravação da venda NÃO entram aqui (E14)**: F5 aparece, mas "Fechamento" mostra aviso elegante "Pagamento chega na próxima etapa" (botão desabilitado com explicação). Nesta etapa você entrega a **ponte pronta** para a E14 (item 2.7).

## 2. Escopo

### 2.1 Isolamento de sessão (CRÍTICO)
O operador está logado no cliente Supabase **isolado** (`pdvClient()`, `storageKey` próprio), NÃO no cliente do painel. Hoje `createPdvSale`, `productRepository`, `productOptionRepository` e `promotionRepository.validateCouponPos` usam o cliente do painel (`supabase`) e **falhariam ou usariam a sessão errada** no PDV.
- Adicione um parâmetro opcional `client` (padrão: o `supabase` atual, para não quebrar chamadores/testes existentes) em `createPdvSale` e crie, em `src/pdv/sale/pdvCatalogApi.ts`, a API do PDV que SEMPRE usa `pdvClient()`: `loadCatalog(tenantId)` (produtos ativos, só as colunas necessárias — **nunca selecionar custo**), `loadOptionGroups(tenantId, productIds)`, `previewCoupon(tenantId, code, items, customerId?)`.
- Teste que prova que o cliente do PDV (e não o do painel) é o usado, e que sem sessão de operador as chamadas falham com mensagem clara em PT-BR.

### 2.2 Estado do carrinho (puro e testável)
`src/pdv/sale/cart.ts`: reducer/funções puras, sem React: adicionar item (mescla linhas idênticas: mesmo produto + mesmas opções), alterar quantidade, remover, limpar ("Nova venda"), item avulso fica para a E8b/F10 (reservar o tipo `CUSTOM` do E6, sem UI). Preços em **centavos inteiros** internamente; total = soma das linhas (preço + opções via `optionPriceCents`) × quantidade, arredondado por linha como o servidor faz (leia `pos_sale_v3` em `supabase/migrations/20261208001000_pdv_e6_sale.sql` e iguale; deixe um teste com casos de arredondamento, quantidade 0,350 kg × preço, opções com fração). O servidor continua sendo a fonte da verdade; o total da tela é prévia.
- Quantidade: produto vendido por peso (`soldByWeight`) aceita **vírgula**, 0,001 a 9999,999 com até 3 casas; demais, inteiro 1–999 (mesmas regras de `serializeItem` do E6; reutilize o helper de quantidade da E2 se existir, senão crie `src/pdv/sale/quantity.ts` com testes).

### 2.3 Busca e código de barras
- Campo "Referência + Enter" sempre focado (recupera o foco após cada ação), aceitando **código de barras, SKU ou nome**. Resolução: código exato (barcode, depois SKU) adiciona direto; texto parcial mostra **sugestões enquanto digita** (nome/SKU/código), navegáveis por setas+Enter e por toque. Produto não encontrado → mensagem clara, campo não perde o texto.
- Leitor USB = teclado rápido (<50 ms/tecla) terminando em Enter: deve funcionar sem foco manual e sem perder caracteres. Prefixo de quantidade `3*7891234567890` (3 unidades) e peso `0,350*código` para produto por peso. Produto por peso sem quantidade informada abre campo de peso (a etiqueta de balança EAN-13 e a balança serial são E18/E19: NÃO implementar).
- Catálogo carregado uma vez ao abrir a tela, índice em memória (Map por barcode/SKU), recarregável por botão discreto; falha de rede não derruba a tela (estado de erro elegante com "Tentar de novo").

### 2.4 Layout (desktop, tablet, celular)
Siga a seção 3.1/3.4/3.5 e os mockups em `docs/pdv/mockup`. Desktop/tablet paisagem: **lista de itens à direita**, painel esquerdo em repouso com logo grande da loja + busca + botões "Nova venda (F2)" e "Ver produtos (F9)"; **total em letras gigantes** sempre visível no rodapé do pedido; barra de teclas F; barra de status (operador, caixa, hora, rede). Celular/tablet retrato: uma coluna, lista + total fixo no rodapé, teclas F viram botões/menu. "Ver produtos (F9)": grade simples com fotos, abas de categoria (começa em "Todos") e busca; tocar adiciona (a grade rica/polida é E12 — aqui só o básico funcional e bonito). O painel "Item atual (herói)" completo é E13: aqui basta destacar a última linha adicionada.
- Reutilize o tema da casca E7 (`--brand`, `shell.css`, `PdvShell`): a tela de venda entra como filho da fase `ready` no `PdvShell`, sem quebrar o bloqueio por inatividade (atividade na tela de venda conta como atividade) nem a revalidação de permissão. Bloquear/desbloquear **não pode perder o carrinho** (o estado do carrinho vive acima da tela e sobrevive ao `locked`); trocar de operador/sair limpa o carrinho depois de confirmação.

### 2.5 Teclas de atalho (seção 3.3)
F2 Nova venda · F3 Editar quantidade do item selecionado · F5 Fechamento (aviso nesta etapa) · F7 Cupom · F9 Ver produtos · F11 Excluir item · ESC cancela edição/fecha painéis. F4/F6/F8/F10 aparecem desabilitados com dica "em breve" (etapas futuras). Todas têm botão clicável equivalente. `preventDefault()` nas F capturadas pelo navegador (F3, F5, F11...) **somente enquanto a tela de venda está ativa e sem modal de texto aberto**; remover listeners ao desmontar. Atalhos nunca disparam enquanto o PDV está bloqueado. Excluir item (F11) pede confirmação curta (permissão fina `pdv_cancel_item` é E16: aqui qualquer operador com `pdv_sell` pode remover item **antes** de existir pagamento).

### 2.6 Desconto, cupom e opções
- **Cupom (F7)**: campo de código → `previewCoupon` (`validate_coupon_pos`, apenas prévia, NÃO consome) → mostra desconto, mensagem de erro do servidor traduzida, botão remover. Recalcular a prévia quando o carrinho muda. O desconto exibido é o do servidor.
- **Desconto manual %/valor**: a RPC `pos_sale_v3` (E6) **não tem parâmetro de desconto manual** e a permissão `pdv_discount` + aprovação de gerente são da E16. Decisão: nesta etapa NÃO há desconto manual; mostre o botão "Desconto" desabilitado com dica "Chega com a aprovação do gerente". Não invente campo de desconto no payload.
- **Opções/adicionais**: ao adicionar produto com grupos ativos, abra o seletor reaproveitando `ProductOptionsSelector`/`validateOptionSelection` (mesmas regras mínimo/máximo/fração do cliente), com visual adaptado ao PDV (alvos ≥48 px). Respeitar o módulo/ferramenta de adicionais da loja como o PDV antigo faz.

### 2.7 Ponte para a E14 (sem UI de pagamento)
`src/pdv/sale/saleInput.ts`: função pura `buildSaleInput(cart, { deviceToken, idempotencyKey, couponCode? })` → `PdvSaleInput` do E6 (`PdvCatalogItem` com `soldByWeight`, `options` no formato `{groupId, optionId, qty, fraction}`), e gerador de `idempotencyKey` (uuid) **estável por venda**: criado ao primeiro item, mantido enquanto o carrinho existir (retentativas reaproveitam), renovado em "Nova venda". Testes: o payload gerado passa pela validação `serializeItem` e bate com os contratos do E6. **Não chame `pos_sale_v3` na UI nesta etapa.**

### 2.8 Design (prioridade máxima)
Nada cru ou com cara de planilha. Cartões com cantos arredondados, tipografia forte com números tabulares (`tabular-nums`), total gigante (≥ 3.5rem desktop) com animação sutil ao mudar (respeite `prefers-reduced-motion`), cores/logo da loja via `--brand`, estados vazios bonitos ("Bipe um produto ou digite para buscar"), skeleton no carregamento, foco visível, alvos ≥48 px, contraste AA. Tudo em **português do Brasil**, moeda `formatBRL`, quantidades com vírgula. Sem dependências novas.

## 3. Testes (rode só os da sua parte)
- Carrinho/cálculo (mescla, arredondamento, peso 0,350, opções, total) e `buildSaleInput`/idempotência.
- Busca: barcode exato, SKU, nome parcial, prefixo `3*`/`0,350*`, não encontrado, leitor rápido (simule teclas em sequência e Enter).
- Teclas F: ação + botão equivalente, `preventDefault` só com a tela ativa, nada quando bloqueado, limpeza de listeners.
- Carrinho sobrevive a bloquear/desbloquear; "Nova venda" e trocar operador limpam e renovam a chave.
- Cliente do PDV usado (não o do painel); falha de catálogo → estado de erro com retry.
- `npx tsc --noEmit` sem erros. Instáveis conhecidos (não são seus): ClientApp.upsell, TotemSalaoApp.reorder, WaiterApp.v2. Não rode a suíte inteira nem build.

## 4. Entrega
PR `codex/pdv-e8` → `feat/pdv-v2` com: resumo, arquivos, o que foi testado e o que NÃO foi (principalmente leitor de código de barras físico, tela cheia/teclas F em aparelho real, Android/iOS/Windows). Atualize `src/pdv/README.md` e crie `docs/pdv/codex/E8_sale_screen.md` (contratos, decisões, limitações: sem pagamento, sem desconto manual, sem balança/etiqueta).
