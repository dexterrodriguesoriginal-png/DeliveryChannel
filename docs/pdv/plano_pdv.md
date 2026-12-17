# Plano do novo PDV — Delivery Channel

Documento para o David. **Só planejamento**: nada foi publicado, nenhum banco (staging ou produção) foi tocado, nenhum deploy foi feito. Leitura do código em `main` no SHA `3eaf4bc` (clone somente leitura em `/workspace/pdv/repo`) e pesquisa de mercado feita em 8 de dezembro de 2026 (horário de Brasília).

Os mockups de alta fidelidade estão em `/workspace/pdv/mockup/` (lista na seção 12). Eles são HTML estático desenhado por mim; **não são o produto funcionando**.

---

## 0. Resumo em 12 linhas

1. Hoje o PDV é só um **modal** (`PDVModal.tsx`) aberto dentro de Pedidos e Clientes. Não tem caixa aberto/fechado, não sabe quem vendeu, não tem foto de produto, nem categoria, nem balança, nem devolução. O troco do dinheiro vira só um texto na observação do pedido.
2. O novo PDV vira um **app próprio, em tela cheia, na rota `/pdv`**, instalável (PWA) no PC, tablet e celular, no estilo do Datacaixa que você mandou, mas mais moderno e com as cores/logo da loja.
3. **Um cadastro de funcionário para todas as ferramentas** (PDV, cozinha, garçom, entregador, totem): o dono cria o funcionário com função e permissões, sem e-mail. O funcionário entra com **usuário + PIN/senha** num **aparelho que o dono pareou uma vez** (igual à cozinha hoje).
4. **Caixa de verdade**: cada funcionário abre o seu caixa (fundo de troco), vende, faz sangria/suprimento, e fecha contando a gaveta (**fechamento cego por padrão**). O dono vê ao vivo quem está em cada caixa e o que cada um vendeu.
5. **Protetor de tela em tela cheia (como no Windows)**, configurável pela loja: logo (padrão), imagem(ns)/promoções, vídeo (com "Som ligado" ou "Mudo", padrão Mudo, e volume) ou desligado. Qualquer toque, mouse, tecla ou bip o faz sumir na hora, e a tecla/bip **não se perde**: entra na venda.
6. **Tela de venda**: lista de itens, item atual em letras gigantes, total sempre enorme, atalhos F1–F12 (os da sua segunda referência).
7. **Balança** (opcional por caixa/aparelho): lida por Web Serial (só Chrome/Edge no PC), pela etiqueta EAN-13 que a balança imprime (começa com 2) ou digitada à mão. Produto ganha o campo "vendido por peso (kg)".
8. **Tela do cliente** opcional em segundo monitor/tablet/TV: espelha os itens, mostra o total e o QR do PIX.
9. **Devolução/troca** com aprovação de gerente, estoque devolvido e movimento no caixa.
10. **5 relatórios** no painel do dono (Financeiro → Relatórios): Vendas, Comissão, Produtos e Estoque, Caixa, Rentabilidade. O operador nunca vê faturamento nem lucro da loja.
11. **Visual customizável pela loja** ("Aparência do PDV") com prévia ao vivo: cores, logo, grade/lista, tamanho do cartão, fotos, posição das categorias, claro/escuro e **Tela parada**.
12. Entrega em **32 etapas pequenas (E0–E31)**, cada uma um PR/commit, com testes e migrações listados (seção 11). A última (E31) traz **10 modelos de frente de caixa** com layouts e estilos diferentes. Tudo atrás de um interruptor por loja até o corte final.

---

## 1. Como o código é hoje (com caminhos)

### 1.1 O PDV atual

| O quê | Onde | Observação |
|---|---|---|
| Tela do PDV | `src/components/establishment/PDVModal.tsx` (483 linhas) | Modal "Frente de Caixa (PDV Balcão)". Esquerda: busca + grade de 2 colunas de cartões de texto (nome, estoque, preço). Direita: itens, cliente opcional, 4 botões de pagamento (PIX, Dinheiro, Crédito, Débito), cupom, `TotemPendingPayments`, total, botão "Finalizar venda no caixa". Cabeçalho tem `InstalarTotemButton`. |
| Sem foto, sem categoria | `PDVModal.tsx` linhas ~285–305 | O cartão só mostra `prod.name`, `stockQuantity` e `formatBRL(prod.price)`. `Product.imageUrl` e `categoryId` existem (`src/types/index.ts:157-183`), mas o PDV ignora. |
| Busca | `PDVModal.tsx:104-109` | Filtra por nome e `sku`. **Não existe coluna de código de barras** em `products` (só `sku`). O texto "Bipar código de barras" é só um placeholder. |
| Opções/adicionais | `PDVModal.tsx` + `ProductOptionsSelector`, `productOptionRepository`, `lib/addons.ts` | Já funciona, com preço calculado no servidor. Será reaproveitado. |
| Cupom | `promotionRepository.validateCouponPos` → RPC `validate_coupon_pos` | Prévia no servidor, não consome. Reaproveitar. |
| Quem abre o modal | `OrdersPage.tsx:31, 263-273, 621-660, 1284, 1679-1690` e `CustomersPage.tsx:47, 167-170, 344-410, 745, 1581, 2125-2140` | Atalho `?tab=pdv` (`OrdersPage.tsx:266-270`) só abre se `isModuleEnabled('pos') && isN1N6Backend()`. |
| Ferramenta/módulo | `src/lib/modules.ts:74` (`pos`), `src/lib/tools/catalog.ts:64` (`PDV / Caixa`, categoria "caixa") | Mesmo interruptor "Habilitar" das demais ferramentas (`tenant_modules`, `store_tool_entitlements`). Gatilho de banco `assert_tenant_module_enabled(...,'pos')` em `20261019002400_tenant_modules.sql:141`. |

### 1.2 Como a venda é gravada

- Front: `orderRepository.createPosSale` (`src/repositories/orderRepository.ts:315-344`) chama a RPC `process_pos_sale_atomic` (ou `_v2` quando há opções), com `idempotencyKey`. `posSaleNotes.ts` monta a observação.
- Servidor: `supabase/migrations/20261017001400_pos_sale_notes.sql` (a versão mais recente da RPC):
  - aceita só `OWNER`, `MANAGER`, `CASHIER` (`_tenant_role_of_caller`) — **não olha permissões finas** nem `store_tools`;
  - limite de 60 vendas/minuto por usuário (`_rate_limit_hit`);
  - idempotência por `(tenant_id, idempotency_key)`;
  - preço, promoção e cupom calculados no servidor (`_price_items`, `_coupon_lock_and_quote`);
  - cria o pedido com `origin='pos'`, `fulfillment_type='PICKUP'`, `status='DELIVERED'` na hora; `payment_status` fica `PAID` para dinheiro/cartão e **`PENDING` para PIX** (sem fluxo de confirmação no PDV hoje);
  - quem vendeu só aparece em texto (`order_status_history.changed_by` e no ator das linhas): **não há `operator_id`, `register_id` nem `cash_session_id` em `orders`**.
- Baixa de estoque: dentro de `_insert_order_lines` (N2, `20261006000200_n2_coupons_checkout_v2_pos_and_reversal.sql:570-575`), com movimento em `inventory_movements` (livro só-anexar, `20261020003100_stock_phase1.sql`, tipos incluem `CUSTOMER_RETURN`).
- Pagamento: **um único `orders.payment_method`** (`PIX|CREDIT_CARD|DEBIT_CARD|CASH`, `20260922000001_initial_schema.sql:244`). Sem pagamento dividido, sem valor recebido/troco estruturado (o troco é só texto em `notes`, `PDVModal.tsx:187-189`).
- **Quantidade é inteira na venda**: `order_items.quantity INT` e `_price_items` devolve `r_quantity INT` / `r_stock INT` (redefinida em 4 migrações: N2, `product_option_groups`, `dine_in`, `carousel_promotional_products`). Já `products.stock_quantity` e `inventory_movements.quantity` são `numeric(14,3)`. **Venda por peso (0,300 kg) exige mudar o caminho de venda para quantidade decimal** — isso é uma etapa própria e de risco (seção 11, E2).
- `order_items.item_kind` existe (`PRODUCT`, `OFFER`, `CARD_PRODUCT`, `CUSTOM`; `n6_public_store…sql:326-380`), mas é de campanhas. **Item avulso / serviço sem produto cadastrado (F10) não existe no PDV**: precisa de caminho novo na RPC de venda (etapa E6).
- **PIX já tem infraestrutura**: `/api/payments` (Express, `server/payments`), `src/repositories/paymentRepository.ts`, provedores `mercadopago`, `pagbank`, `infinitepay`, `manual_pix` (`store_payment_accounts`, `20261026004100_payment_primary_accounts.sql`), com `brcode` (copia-e-cola) por pagamento. O PDV atual **não usa**: marca o PIX como `PENDING` e o caixa confirma à mão (`TotemPendingPayments`). O novo PDV reaproveita o `brcode` para mostrar o QR (tela do cliente) — etapa E15.
- **O catálogo de ferramentas já prevê** `scale_labels` ("Balança e etiquetas", módulo `weight`) e `barcode` ("Código de barras", módulo `barcode`), ambos **"em breve"** e não implementados (`src/lib/modules.ts:66-67`, `src/lib/tools/catalog.ts:68-69`), e `fiscal` ("Nota fiscal", "em breve", exige `pos`). O plano ativa esses interruptores em vez de criar novos.

### 1.3 Quem entra e como (hoje)

| Perfil | Como entra | Onde está |
|---|---|---|
| Dono, gerente, caixa, operador, coordenador | Conta com e-mail (Supabase Auth) + vínculo em `tenant_users(user_id, tenant_id, role_id, status)` | `20260922000001_initial_schema.sql:105`; `roles` tem OWNER, MANAGER, OPERATOR, CASHIER, DELIVERY_MANAGER, DRIVER + `KITCHEN` e `WAITER` (`20261103000100_entrega1.sql:66`) |
| Convite de equipe | Convite por e-mail (`team_invites`, `create_team_invite`, `accept_team_invite`) | `src/repositories/teamRepository.ts`, `TeamPage.tsx` |
| **Garçom (modelo a copiar)** | **Usuário + senha, sem e-mail**: o dono cria pela Edge Function `waiter-admin`; o login é a Edge Function `waiter-login` (5 tentativas/min por usuário+IP) usando um **e-mail sintético** `<usuario>.<slug>@garcom.deliverychannel.local` | `supabase/functions/waiter-admin`, `waiter-login`, `_shared/waiterIdentity.ts`; tabela `waiter_profiles` (`20261027004900_garcom_v2_login_modes_tracking.sql:30`); no painel `WaiterTeamModals`; senha mínima 6 |
| **Cozinha (modelo de pareamento)** | Tablet lê QR/código de 8 caracteres do painel → login **anônimo** do Supabase + `kitchen_devices` (token de aparelho, "Desconectar"); PIN opcional de 4 dígitos compartilhado (`kitchen_unlock`) | `20261019002300_kitchen_screen.sql:74-110`, `src/components/kitchen/KitchenPages.tsx` (`KitchenPairPage` em `/cozinha/parear`) |
| **Totem** | Usuário/senha do totem (`totem_users`, bcrypt) **ou** dono/gerente ativa; aparelho guarda um token (só o SHA-256 vai ao banco em `totem_devices`) | `20261109000300_totem_access_and_design.sql`, `src/repositories/totemAccessRepository.ts` |
| **TV de chamada** | Código de 6 dígitos de 10 min → token de aparelho (`tv_devices`, `tv_pairing_codes`, auditoria em `tv_access_audit`) | `20261110000400_tv_device_access.sql` |
| Entregador | Convite com token (`/entregador/convite/:token`) e conta própria | `DriverInvitePage.tsx`, `drivers` |

Permissões: `store_role_permissions(tenant_id, role, permission, enabled)` com lista fechada de permissões (`view_dashboard`, `manage_orders`, `manage_cashier`, `manage_tables`, `manage_kitchen`, `view_reports`, `view_finances`…) e padrões por papel em `_store_role_defaults` (`entrega1.sql:97-110`); `has_store_permission(tenant, perm)` e `get_store_access`. Existe a permissão `manage_cashier` ("Caixa e recebimentos", `src/lib/teamAccess.ts:11`), usada hoje só para a aba Clientes (`navPermissions.ts:15`). Auditoria de mudança de acesso: `store_access_audit`.

**Conclusão:** já existem os quatro blocos de que o PDV precisa (usuário+senha sem e-mail, pareamento de aparelho, token por aparelho, permissões por papel). O que falta é **unificar** e **somar o caixa**.

### 1.4 Caixa, turno, sessão

**Não existe nada.** Nenhuma tabela de caixa, sessão, sangria, suprimento, turno ou fechamento nas migrações (busquei por `cash`, `register`, `shift`, `caixa`). `CASHIER` é só um papel com acesso a Pedidos/Salão/Clientes.

### 1.5 Relatórios e financeiro que já existem (para reaproveitar)

| Tela | Arquivos | O que entrega |
|---|---|---|
| Relatórios & Fechamento (`est-reports`, permissão `view_reports`) | `src/pages/establishment/ReportsPage.tsx` (451 linhas), `src/repositories/reportsRepository.ts`, RPC `get_tenant_reports_summary` (`20260928000017_reports_essential_summary.sql`) | Resumo do período (pedidos, receita, ticket médio, clientes ativos), top produtos, categorias, vendas por dia, canais (entrega/retirada/salão). **Exportação CSV** de pedidos (`handleExportCSV`, `getOrdersForExport`). Filtros: hoje, 7 dias, mês, 30 dias. |
| Financeiro & Taxas (`est-finance`, `view_finances`, só dono) | `FinancePage.tsx` (300), `financeRepository.ts`, RPC `get_tenant_financial_summary` (`20260928000016_finance_essential_summary.sql`) | Receita bruta, ticket, taxas de entrega, descontos, cancelamentos, **quebra por forma de pagamento**, vendas por dia. |
| Estoque (`est-inventory`) | `InventoryPage.tsx` (625), `inventoryRepository.ts` (382), `20261020003100_stock_phase1.sql` | Visão geral com `criticalStock`, `inventoryValue`, `alertCount`; movimentações; contagem; locais; lotes; reservas. `products.min_stock numeric(14,3)` (padrão 5; `stock_phase1.sql:7`). |
| Relatório por garçom | RPC `waiter_performance_report` (`garcom_v2…sql:731`) | Modelo para "por operador". |
| Custo do produto | `products.cost_price` (`initial_schema.sql`), atualizado por recebimento (custo médio, `stock_phase1.sql:915`) | Existe **um** custo atual; **não existe histórico de custo** nem custo gravado na linha do pedido. |

Lacunas dos relatórios: sem filtro por caixa/operador/turno/forma de pagamento/canal combinados; sem gráficos (o `package.json` não tem biblioteca de gráficos; só `lucide-react`, `motion`, `qrcode.react`); exportação só CSV, só de pedidos; sem comissão; sem margem.

### 1.6 Tema e aparência da loja

| O quê | Onde |
|---|---|
| Tokens do app | `tenant_themes` (cores, logo, banner, fonte, raio) + `theme_tokens jsonb` (`20261020003200_design_app.sql`), editor em `src/pages/establishment/theme/*`, `ThemePage.tsx`, `lib/theme/themeEngine.ts`, `channelThemes.ts` |
| **Design do Totem (modelo direto para o PDV)** | `src/lib/menu/totemDesign.ts` (15 cores nomeadas, `followApp`, `templateId`, `preset`, `bannerRadius`, fonte), `totemDesignRepository.ts` (RPCs `get_totem_design`/`set_totem_design`), editor `theme/totem/DesignTotemEditor.tsx`, atualização ao vivo `lib/theme/themeLiveUpdate.ts` (`announceThemeSaved`) |
| Tela de abertura da loja (vídeo/imagem) | `tenant_presentation_screens` (`20261118000100_store_presentation_screen.sql`) + mídia governada `marketing_media_assets` / `mediaRepository.uploadAndPublishCreative` (bucket privado → público) |
| PWA por tela | `src/lib/pwa/waiterManifest.ts`, `totemManifest.ts`, `driverManifest.ts` e injeção no `server.ts` (`/garcom`, `/totem`, `/entregador` já têm manifesto próprio) |

### 1.7 O que o ramo `feat/nota-fiscal` já mexe no PDV

`git diff origin/main...origin/feat/nota-fiscal` altera **`PDVModal.tsx` (+70 linhas)**: campo "CPF na nota", validação de CPF, `fiscalRepository.posState`, e o passo `PosFiscalStep` depois da venda (confirma PIX, emite NFC-e, reenvia fila). Cria `order_fiscal_documents`, `get_fiscal_pos_state`, Edge Function `fiscal-nfce`. **Consequência para este plano:** o PDV novo é escrito em arquivos novos (`src/pdv/*`), o `PDVModal` fica intacto até o corte; o passo fiscal é **portado** para o PDV novo depois que a Nota fiscal for publicada (etapa E19).

---

## 2. Pesquisa: como os concorrentes fazem

Fontes públicas abertas em 8/12/2026 (páginas de ajuda dos próprios fornecedores). Só entra aqui o que a página disse. **Linx/Bematech, Goomer e o gestor do iFood: não consegui abrir documentação pública que descreva abertura/fechamento de caixa por operador, então não afirmo nada sobre eles.**

| Tema | Consumer | Anota AI (Frente de Caixa) | Olist/Tiny (PDV) | Saipos (blog) |
|---|---|---|---|---|
| **Caixa por operador** | "o controle é feito por usuário": vendas, entradas e saídas ficam no caixa do usuário que recebeu. | Registra automaticamente data, hora e **quem abriu** o caixa. | Operador responsável aparece no comprovante de reforço e sangria. | Recomenda fechar o caixa **a cada troca de operador**. |
| **Abertura** | Informa o saldo inicial em dinheiro da gaveta. Impede abrir novo caixa se já há um aberto; **alerta se passar de 24 h aberto** (Consumer Mobile, versão 16.3). | Informa o **troco inicial** (pode ser zero). | Informa o valor disponível; opção de abrir com o último valor de fechamento. | Registrar o saldo inicial como ponto de partida. |
| **Sangria e suprimento** | Entradas/saídas com usuário, hora e motivo; permissão própria "Realizar entradas e saídas". A página comercial diz que a sangria exige usuário e senha do responsável. Dois tipos: sangria simples ou sangria que vira despesa em Contas a Pagar. | Retirada com valor e observação; entra no relatório de fechamento. | Sangria só se menor que o saldo; **não pode editar nem excluir depois de confirmada**. | Registrar valor, motivo, responsável. |
| **Fechamento** | Compara esperado × contado e **registra a divergência**. Modo simplificado: operador informa o contado **sem ver o saldo** (permissão separada para ver). Sem a permissão "fechar com saldo divergente", **pede a senha de um administrador**. **Não é possível reabrir um caixa fechado.** | **Caixa Aberto × Caixa Cego**: no cego o operador não vê os valores durante o expediente (indicado para vários operadores e redes). Depois a **conciliação** é feita por outra pessoa e **trava o caixa**; status Conciliado / Não conciliado / Rascunho; quebra positiva ou negativa. | Contado **por forma de recebimento**; divergência vira alerta; "forçar fechamento" fica registrado como quebra de caixa. | Quebra de caixa = diferença; dica de conferir também nas trocas de turno. |
| **Permissões** | Permissões por colaborador (abrir/fechar, entradas e saídas, ver histórico só dos próprios caixas, **ver caixas de todos**). **Sem a permissão, o sistema pede login e senha de alguém autorizado e libera só aquela vez.** | Define em Configurações → Equipe quem pode abrir, fechar e **consolidar**. | — | — |
| **Personalização visual da tela do PDV** | Não encontrei na documentação. | Não encontrei. | Não encontrei. | Não encontrei. |

Fontes: `ajuda.programaconsumer.com.br` (operações de caixa; permissões de usuário; fechar caixa no modo simplificado), `atualizacoes.consumer.com.br` (Consumer Mobile 16.3), `anota.ai/ajuda/frente-de-caixa` e `anota.ai/ajuda/relatorios`, `ajuda.olist.com` (controle de abertura e fechamento de caixa), `saipos.com/gestao/fluxo-de-caixa/*`.

**Leitura honesta:** não encontrei nenhum concorrente que deixe a **loja desenhar a tela do PDV** (cores, logo, tela parada, grade). É um diferencial possível, não uma exigência de mercado.

O que adotamos:
- **Consumer:** um caixa por operador; caixa fechado **não reabre**; divergência pede **senha de gerente**; "autorização de gerente só daquela vez"; histórico dos próprios caixas × "ver caixas de todos"; alerta de caixa aberto há mais de 24 h; bloqueio de segundo caixa aberto para o mesmo operador.
- **Anota AI:** **caixa cego** como padrão e **conciliação do dono** como segunda conferência que trava o caixa.
- **Olist:** contagem por forma de pagamento; sangria menor que o saldo; lançamentos de caixa imutáveis (correção só por estorno).
- **Mercado em geral:** categorias com cor e foto no PDV touch.

---

## 3. O produto: telas e comportamento

Referências do David: Datacaixa (estrutura) e "Venda (PDV)" (item atual em letras grandes e teclas F). Mockups na seção 12.

### 3.1 Estados da tela de venda (desktop)

| Estado | O que aparece | Como entra / sai |
|---|---|---|
| **Protetor de tela** (tela parada) | **Cobre a tela inteira** do PDV. Conteúdo escolhido pela loja (seção 8.2): logo, imagem(ns)/promoções ou vídeo; ou desligado. Sem botões. | Entra: após o tempo de inatividade configurado (só com carrinho vazio) e 5 s depois de finalizar/cancelar uma venda. Sai: **qualquer toque, movimento do mouse, tecla ou bip, na hora**. |
| **Venda (repouso e em andamento)** | Lista de itens à direita, **item atual** (herói) ou, em repouso, logo grande (ou grade de produtos) com busca com sugestões, "Nova venda (F2)" e "Ver produtos (F9)" à esquerda, **total sempre enorme**, teclas F, barra de status. | É o que aparece quando o protetor some. |
| **Item atual (herói)** | Foto grande do produto à esquerda; nome em letras gigantes; unidade, quantidade, preço unitário; referência/código de barras; desconto % e valor; subtotal do item; ao pé o "Subtotal do pedido". | Aparece a cada item lido/adicionado; volta ao "repouso" do painel esquerdo após ~5 s sem ação (repouso depende da tela parada configurada, 8.4). |
| **Ver produtos** | Grade com **fotos**, abas de categorias (começa em "Todos"), busca. Tocar no produto adiciona. | Botão "Ver produtos" ou **F9**. |
| **Pagamento** | Formas, valor recebido, troco, dividir pagamento, CPF na nota (depois), QR PIX. | **F5** (Fechamento). |
| **Pós-venda** | Resumo, troco em destaque, imprimir/reenviar. | Após 5 s aparece o protetor de tela (exceto se desligado). |

**Regra de abertura de venda (David):** o **primeiro bip**, ou o operador **começar a digitar** um código ou nome de produto, faz o protetor sumir e já lança na venda. **A tecla/bip que causou a troca não pode se perder**: ela já entra no campo de código. Implementação: um *listener* global de teclado na tela parada guarda os caracteres em um buffer; o leitor USB digita rápido (<50 ms entre teclas) e termina com Enter, então o buffer é entregue inteiro ao campo ao montar a tela de venda (não dependemos de foco). Vale em **qualquer** conteúdo de protetor (seção 8.2). Toque/clique só dispensa o protetor (é engolido, não aciona o botão de baixo).

**Lojas sem leitor:** a tela de venda em repouso (logo que aparece quando o protetor some) tem sempre visíveis "Nova venda (F2)" e "Ver produtos (F9)" e uma caixa de busca por teclado com **sugestões enquanto digita** (nome, código, SKU, código de barras).

### 3.2 Barra de abas (modos do PDV)

Venda (ativa) · Mesa · Comanda · Pedido · Delivery · Caixa · engrenagem. Cada aba reaproveita o que já existe: mesa/comanda (`dining_tabs`, `tables`, `20261027*`), pedidos e delivery (`OrdersPage`, `orders`). Detalhe na etapa E24. Aba "Caixa" = a gaveta do operador (seção 5.4).

### 3.3 Teclas de atalho (segunda referência do David)

| Tecla | Ação | Tecla | Ação |
|---|---|---|---|
| F2 | Novo pedido | F8 | Imprimir |
| ESC | Cancelar edição | F9 | Inserir produto / Ver produtos |
| F3 | Editar item | F10 | Inserir serviço (item avulso) |
| F4 | Salvar pedido (deixar em espera) | F11 | Excluir item |
| F5 | Fechamento (pagamento) | — | Exportar (menu) |
| F6 | Devolução / troca | F7 | Cupom |

Regras: teclas F **sempre têm botão clicável** equivalente (tablet/celular); F5, F11 e F6 respeitam permissão e aprovação de gerente (seção 4.4); o navegador captura algumas F (F5 recarrega, F11 tela cheia, F3 busca): o PDV chama `preventDefault()` e, em modo PWA/tela cheia, isso funciona; no navegador comum documentamos a limitação e mantemos botões.

### 3.4 Cabeçalho da venda

Campo "Referência + Enter" (código, SKU, nome ou etiqueta de balança), vendedor/operador, cliente (Alterar), data e hora, e o chip do modo.

### 3.5 Barra de status

Versão · servidor (online/offline) · **Caixa: CAIXA 01** · **PDV** (nome do aparelho) · **Usuário** (operador) · impressora · balança (se houver) · "Tela do cliente" (se ligada). Substitui "Backup nuvem" do Datacaixa: nosso dado já é nuvem, então mostramos "Sincronizado".

---

## 4. Funcionários, login e permissões

### 4.1 Um cadastro de funcionário para todas as ferramentas

Hoje cada ferramenta tem o seu jeito (seção 1.3). Proposta: **`staff_profiles`** — uma identidade por pessoa e loja, usada por PDV, garçom, cozinha, entregador e totem.

| Coluna | Para quê |
|---|---|
| `tenant_id`, `user_id` (PK) | Mesmo `auth.users` do vínculo em `tenant_users` |
| `username` (único por loja), `display_name`, `avatar_url` | Login e como aparece no PDV |
| `role` | OWNER, MANAGER, CASHIER, WAITER, KITCHEN, DRIVER… (os de `roles`) |
| `shift_label` (opcional) | "Manhã 08–14", só para o dono organizar |
| `pin_hash` | PIN 4–6 dígitos para desbloqueio e aprovação (bcrypt via pgcrypto, como `_totem_password_hash`) |
| `status` ACTIVE/SUSPENDED, `created_by`, `last_login_at` | Controle |

- **Garçom hoje (`waiter_profiles`)** é migrado por *backfill* (cópia) para `staff_profiles`; as duas tabelas ficam sincronizadas até o app do garçom passar a ler a nova (sem quebrar `/garcom`). Alternativa descartada: estender `waiter_profiles` — o nome e as colunas (mesas, presença) são específicos do salão.
- Criar funcionário **sem e-mail** continua pelo método do garçom (Edge Function com e-mail sintético `<usuario>.<slug>@staff.deliverychannel.local`), generalizada para `staff-admin` e `staff-login`.
- Dono e gerente com e-mail real continuam entrando por e-mail e senha normalmente.
- Painel: a tela **Equipe** ganha "Funcionários" (criar, função, permissões, redefinir senha/PIN, suspender, ver último acesso). Auditoria em `store_access_audit`.

### 4.2 Como o funcionário entra

1. **O dono pareia o aparelho uma vez** (código de 8 caracteres/QR no painel, igual à cozinha: `kitchen_pairing_codes` → `pdv_pairing_codes`; o aparelho recebe um token guardado só como SHA-256 em `pdv_devices`, como `totem_devices`). Aparelho pareado pode ser **revogado** a qualquer momento.
2. No aparelho pareado, o funcionário vê a **tela de login da loja** (logo, cores) com **usuário + senha** (login de turno, real, via Supabase Auth). Limite: 5 tentativas/min por usuário+IP (padrão do `waiter-login`).
3. **PIN (4–6 dígitos)** serve para **desbloquear a tela** (bloqueio automático por inatividade, configurável) e para **aprovação de gerente** (4.4). **Trocar de operador exige senha** (sem PIN) na V1; troca rápida por PIN fica como melhoria depois de revisão de segurança, porque exigiria o servidor emitir sessão em nome do operador.
4. Ao entrar, o PDV pede **tela cheia** (gesto do usuário), mantém a tela acordada (Wake Lock) e **abre o caixa** (seção 5) se não houver um aberto para aquele operador.
5. Sair/trocar: com caixa aberto, pede para **fechar** ou **deixar aberto e bloquear** (só o mesmo operador desbloqueia).

### 4.3 Permissões

Novas permissões na lista fechada de `store_role_permissions` (padrões em `_store_role_defaults`):

`pdv_sell`, `pdv_open_register`, `pdv_close_register`, `pdv_cash_movement`, `pdv_discount` (com limite %), `pdv_cancel_item`, `pdv_cancel_sale`, `pdv_return`, `pdv_price_override`, `pdv_view_other_registers`, `pdv_reconcile`, `pdv_manage_registers` (aparelhos, caixas), `pdv_manage_design` (Aparência), `view_commissions`.

Padrão: **CASHIER** vende, abre/fecha o próprio caixa, faz sangria/suprimento (com motivo), dá desconto até o limite; **MANAGER** tudo menos configurar assinatura; **OWNER** tudo. O servidor **revalida cada ação** (hoje a RPC só checa o papel, `pos_sale_notes.sql`); passa a chamar `has_store_permission` e `_store_tool_enabled('pos')`.

### 4.4 Aprovação de gerente "só daquela vez"

Ações sensíveis sem permissão (cancelar venda, excluir item após pagamento parcial, desconto acima do limite, devolução, sangria acima do limite, fechar com diferença) abrem um cartão "Autorização do gerente": usuário + senha ou PIN do gerente. O servidor devolve um **token de aprovação de uso único** (60 s, amarrado à ação e à sessão de caixa) consumido pela RPC sensível. **Tudo é auditado em `pdv_approvals`, inclusive tentativas erradas ou negadas.** Modelo: Consumer ("libera só daquela vez"). A auditoria das tentativas negadas é decisão nossa (não vi concorrente documentando).

---

## 5. Caixa (turno)

### 5.1 Conceitos

- **Caixa (registro)** = ponto físico/lógico: "CAIXA 01", "CAIXA 02". Tem configurações (balança, tela do cliente, impressora).
- **Sessão de caixa** = o turno de um operador num caixa: aberta com fundo de troco, fechada com contagem.
- Regras: **um operador só tem uma sessão aberta**; **um caixa só tem uma sessão aberta** (índices únicos parciais `WHERE status='OPEN'`). O David disse que cada funcionário tem o seu caixa; então a configuração padrão é "um caixa por operador" e a loja pode criar quantos caixas quiser (ex.: 2 funcionários = 2 caixas, ou 1 caixa físico com 2 turnos seguidos: o segundo só abre depois que o primeiro fecha).
- Configurações da loja: "vender só com caixa aberto" (padrão ligado), "fechamento cego" (padrão ligado), alerta de caixa aberto há mais de 24 h, limite de sangria sem aprovação, limite de desconto do operador.

### 5.2 Tabelas

| Tabela | Campos principais |
|---|---|
| `pdv_registers` | `id, tenant_id, number, name, active, scale_enabled, scale_protocol (TOLEDO_PRT|FILIZOLA|ELGIN_DP|NONE), scale_baud, customer_display_enabled, printer jsonb` |
| `pdv_devices` | `id, tenant_id, register_id (null ok), kind (POS|CUSTOMER_DISPLAY), name, token_hash, last_seen_at, revoked_at` |
| `pdv_pairing_codes` | código curto, 10 min, uso único, tipo de aparelho |
| `pdv_cash_sessions` | `id, tenant_id, register_id, operator_id, opened_at, opening_float, status (OPEN|CLOSED|RECONCILED), closed_at, counted jsonb (por forma), expected jsonb, difference jsonb, close_mode (BLIND|OPEN), closed_by, reconciled_by, reconciled_at, notes` |
| `pdv_cash_movements` | **só anexar**: `session_id, kind (OPENING|SALE|SUPPLY|WITHDRAWAL|REFUND|ADJUSTMENT), method, amount (+/−), reason, order_id, return_id, created_by, approved_by` |
| `pdv_sale_payments` | pagamentos de um pedido: `order_id, method, amount, received_amount, change_amount, reference` (permite dividir) |
| `pdv_approvals` | `action, requested_by, approver_id, result (GRANTED|DENIED|BAD_CREDENTIALS), reason, ref, created_at` |
| `orders` (colunas novas, anuláveis) | `operator_id, register_id, cash_session_id, pdv_device_id` — pedidos antigos ficam nulos |

RLS: operador lê **só a própria sessão e os próprios movimentos**; gerente com `pdv_view_other_registers` lê todas; ninguém escreve direto — só RPCs `SECURITY DEFINER` com `search_path` fixo. Movimentos e pagamentos não têm UPDATE/DELETE (correção por estorno).

### 5.3 Fluxos

- **Abrir caixa:** escolhe o caixa (ou o aparelho já está ligado a um), digita o **fundo de troco** → cria sessão + movimento `OPENING`.
- **Vender:** a RPC `pos_sale_v3` exige sessão aberta do operador (se "vender só com caixa aberto"), grava `operator_id, register_id, cash_session_id`, os pagamentos e os movimentos de caixa na **mesma transação** do pedido (idempotência por chave, como hoje).
- **Sangria / suprimento:** valor, motivo (lista + texto), acima do limite pede aprovação; vira movimento. Sangria menor que o dinheiro em caixa (regra Olist).
- **Fechar caixa (cego por padrão):** o operador **conta cédula/moeda** e informa, por forma de pagamento (dinheiro contado; cartão/PIX conferidos pelo maquininha). **Ele não vê o esperado nem o faturamento.** O sistema calcula esperado (abertura + vendas em dinheiro + suprimentos − sangrias − devoluções em dinheiro), grava a diferença e mostra ao operador só "Caixa fechado" (ou "Diferença registrada" se a loja permitir). Diferença acima do limite exige aprovação do gerente. **Caixa fechado não reabre** (Consumer).
- **Conciliação do dono (depois):** o dono/gerente revisa e **concilia** a sessão, que trava (Anota AI: Conciliado / Não conciliado). Ajustes só por movimento `ADJUSTMENT` com motivo.

### 5.4 Aba "Caixa" do operador

Só do **próprio turno**: valor de abertura, quantidade de vendas, últimas vendas, sangrias/suprimentos feitos, botão sangria/suprimento, botão fechar. **Nada de faturamento da loja, lucro, ou caixas dos outros.** Quando "caixa cego" está ligado, nem o total de vendas do turno aparece.

### 5.5 O dono monitora

Painel → **Caixas ao vivo**: cartão por caixa aberto (operador, aberto desde, vendas, total, dinheiro esperado, última venda, sangrias) e histórico. Atualiza por Supabase Realtime (assinatura em `pdv_cash_movements` do tenant) com *fallback* de atualização a cada 30 s. Clicar abre a sessão e as vendas do turno.

---

## 6. Balança e produto vendido por peso

### 6.1 Campos novos em `products`

`sold_by_weight boolean` ("Vendido por peso (kg)" — o módulo fiscal vai precisar da unidade `KG`), `unit` (`un`/`kg`/`g`), `scale_plu` (código de 4–6 dígitos que a balança conhece), `barcode` principal e tabela **`product_barcodes(tenant_id, product_id, code, kind)`** com código único por loja (um produto pode ter vários EAN). Hoje só existe `sku`.

### 6.2 Três jeitos de obter o peso (por caixa/aparelho, opcional)

| Jeito | Funciona onde | Como |
|---|---|---|
| **Balança conectada** | **Chrome/Edge no PC** (Web Serial; caminho homologado) | `navigator.serial.requestPort()` pede ao operador a porta uma vez; a permissão fica salva (`getPorts()` reconecta sozinho nas próximas vezes). Protocolos a implementar: **Toledo (Prix), Filizola e Elgin (DP)**; os comandos e o formato do quadro de resposta **devem ser conferidos no manual de cada modelo**, não os assumo aqui. Configuração: protocolo, baud (padrão 4800/9600), bits. Mostra "peso estável" e só libera ao estabilizar. Quem usa balança USB-serial (adaptador) funciona pelo mesmo caminho. |
| **Etiqueta de balança (EAN-13)** | Qualquer aparelho com leitor ou câmera | EAN-13 que começa com **2**: prefixo + código do produto (PLU) + um campo de **peso ou de preço** + dígito verificador. O nº de dígitos do PLU e do valor, e se o valor é peso ou preço, **variam por balança/configuração** (Toledo e Filizola têm padrões próprios); por isso o formato é **configurável por loja** (ex.: `2 CCCCC VVVVV D`, `2 CCCC VVVVV D`…) e validado com uma etiqueta real do cliente. O PDV valida o dígito verificador, acha o produto por `scale_plu`, e calcula peso (valor/1000) ou peso = preço da etiqueta ÷ preço do kg. |
| **Digitar** | Todos | Ao escolher o produto por peso sem balança, abre campo "Peso (kg)" com teclado numérico grande. |

**Viabilidade (pesquisa de 8/12/2026 em MDN, caniuse e notas do Chrome; não testei com hardware):** Web Serial funciona no **Chrome, Edge e Opera desktop (desde a versão 89)**. O **Firefox só passou a ter no 151 (maio/2026)** e o **Safari/iOS não tem e se opõe**. O **Chrome para Android ganhou Web Serial na versão 148 (maio/2026)**, mas só devolve portas em aparelhos que expõem porta serial cabeada (o time do Chrome fala em Android 17), então **não conto com isso**. Decisão: balança conectada **homologada só no Chrome/Edge desktop**; tablet e celular usam etiqueta e digitação (como o David pediu), e a porta Android fica como teste futuro. Cada fabricante/modelo muda o comando; **o plano exige teste com a balança real do primeiro cliente** (risco R3) e um **modo de diagnóstico** (mostra o texto cru que chega da porta) para ajustar.

Depende da etapa E2 (quantidade decimal): hoje `order_items.quantity` e `_price_items` usam inteiro.

---

## 7. Dispositivos: desktop, tablet, celular, PWA e tela do cliente

### 7.1 Layout por dispositivo

| Dispositivo | Layout | Entrada | Mockup |
|---|---|---|---|
| **Desktop/PC** | Layout completo (Datacaixa) com teclas F | Leitor USB (teclado), teclado, mouse | `venda_*.png` |
| **Tablet** (paisagem e retrato) | Mesmo layout, alvos maiores (≥48 px), teclas F viram botões, grade de produtos maior | Toque; leitor Bluetooth; câmera | `venda_tablet_*.png` |
| **Celular** | **Fluxo em passos**: Produtos → Carrinho → Pagamento, com **total fixo** no rodapé, menu em gaveta | Toque; **câmera como leitor** | `venda_celular_*.png` |

Breakpoints (mockup): celular ≤ 700 px; tablet ≤ 1300 px; desktop acima. Sem layouts separados: **um componente de venda com três modos de apresentação**.

**Câmera como leitor:** `BarcodeDetector` nativo no **Chrome para Android**; **não existe no Chrome do Windows/Linux** (só macOS/ChromeOS) **nem no Safari/iPhone** (só atrás de flag), então o *fallback* **ZXing em WebAssembly** (carregado sob demanda) é obrigatório para iPhone/iPad e PC Windows. Sempre testar `BarcodeDetector.getSupportedFormats()`, não só a existência da classe. Formatos: EAN-13 (inclui etiquetas de balança), EAN-8, Code128, QR. Câmera exige HTTPS.

### 7.2 PWA e tela cheia

- Manifesto próprio `src/lib/pwa/pdvManifest.ts`, escopo `/pdv/`, `display: "fullscreen"` (com `display_override` e *fallback* `standalone`), cores e ícone da loja (padrão do garçom/totem em `server.ts`: injeta manifesto no HTML de `/pdv`). Instalável no PC (Chrome/Edge), tablet e celular.
- Tela cheia: `requestFullscreen()` no gesto de login; Wake Lock para a tela não apagar; travar orientação **não** (o operador escolhe).
- Para PC fixo: orientar a abrir em modo quiosque (`--kiosk`) opcional.
- Já existe `public/sw.js` e `registerSw.ts`; o PDV registra o seu escopo. **Venda fica sempre dependente do servidor na V1** (sem venda offline); cache do shell, catálogo, fotos e mídia da tela parada para abrir rápido e não quebrar a apresentação sem rede. Se cair a rede: faixa vermelha "Sem conexão — vendas pausadas", itens já lançados ficam na tela e a venda retoma ao voltar (idempotência evita duplicar).

### 7.3 Tela do cliente (opcional)

- Rota `/pdv/cliente`, em **segunda janela do mesmo navegador** (comunicação por `BroadcastChannel`, sem servidor) **ou** em outro aparelho (monitor, tablet, TV) pareado por **QR/código** (aparelho `CUSTOMER_DISPLAY`) falando por **Supabase Realtime Broadcast** em canal privado do caixa. Só trafega o que o cliente pode ver (itens, valores, QR PIX); nunca dados do operador.
- Estados: **Venda** (mostra o item atual com foto grande, nome, preço e o total corrente), **Pagamento PIX** (QR grande + valor + "Aguardando pagamento" → "Pago"), **Ocioso** (o **mesmo conteúdo do protetor**: logo, imagens/promoções ou vídeo; se o PDV estiver com protetor desligado, mostra imagens/promoções se existirem, senão a logo). **Som e volume seguem a mesma configuração** do protetor (8.2).
- **Desligada por padrão em tablet e celular**; no desktop é opção da loja por caixa.
- PIX: usa o `brcode` do `/api/payments` (seção 1.2); com provedor `manual_pix` mostra a chave e o operador confirma.

---

## 8. Aparência do PDV (personalização pela loja) e Tela parada

Tela nova no painel: **Ferramentas → PDV → Aparência do PDV** (permissão `pdv_manage_design`: dono e gerente). **Lado esquerdo: controles. Lado direito: prévia ao vivo** do PDV real (o mesmo componente da venda renderizado com o rascunho, nunca uma imagem fixa), com troca **Desktop / Tablet / Celular** e botões "Simular: Parado · Venda · Item atual · Ver produtos". Nada vale para os caixas até apertar **Publicar**; "Descartar" volta ao publicado. Mockup: `aparencia_pdv.html` (seção 12).

### 8.1 O que a loja pode mexer

| Grupo | Opções |
|---|---|
| **Marca** | Logo (claro e escuro), nome exibido, frase curta (ex.: "Bebidas geladas · Lanches"), usar o tema do app (`followApp`) ou cores próprias |
| **Cores** | 15 cores nomeadas como no Totem (fundo, painel, destaque, botão primário, perigo, texto…) + modo claro/escuro + **predefinições** (Azul clássico — igual ao Datacaixa, Grafite, Claro, Cores da loja) |
| **Layout** | Posição do painel de produtos (esquerda/direita), largura do painel do pedido, densidade, tamanho dos botões (P/M/G, vale para toque), raio dos cantos, fonte |
| **Grade de produtos** | Colunas (3–6), proporção da foto, mostrar preço/estoque, ordem das categorias, **cor e imagem de cada categoria** |
| **Item atual** | Mostrar foto, referência/código, desconto; tempo até voltar ao repouso (3–15 s) |
| **Total** | Tamanho (G/GG/XG); sempre visível |
| **Modelo de frente de caixa** | 10 modelos com layouts e estilos diferentes (E31); a loja escolhe um e ajusta cores e logo (8.5) |
| **Tela parada (protetor de tela)** | Conteúdo, tempo, som e volume — ver 8.2 |
| **Tela do cliente** | Reaproveita marca e cores; liga/desliga por caixa |

Regras de qualidade: **contraste mínimo** validado (aviso quando texto/fundo ficam ilegíveis), foto ausente vira ícone da categoria (nunca quadrado cinza), todo texto do PDV acima de 14 px, alvos de toque ≥ 44 px.

### 8.2 "Tela parada" = protetor de tela em tela cheia (como no Windows) — aprovado pelo David

Quando ninguém mexe no caixa pelo tempo configurado, **um protetor de tela cobre a tela inteira do PDV** (barra de abas, pedido, total, barra de status — tudo). **Qualquer toque, movimento do mouse, tecla ou bip o faz sumir na hora.** Ele não tem botões nem busca: é só a vitrine da loja.

**Conteúdo do protetor (escolha uma opção em Aparência do PDV → Tela parada):**

| # | Opção | O que mostra | Observações |
|---|---|---|---|
| 1 | **Logo da loja** (padrão) | Logo grande centralizada sobre as cores da loja, nome e frase; movimento lento (flutua/respira) para não marcar a tela | Sem envio de nada: usa a logo da Marca |
| 2 | **Imagem(ns) / promoções** | Uma imagem fixa **ou** várias em *slideshow* (pode intercalar vídeos curtos), tela cheia, selo da logo no canto opcional | 3–30 s por imagem; ordem, ativar/desativar e validade (início/fim) por slide; máx. 10 slides |
| 3 | **Vídeo** | Um vídeo da loja em tela cheia, em **loop** | mp4/webm, até 60 s |
| 4 | **Desligado (tela de venda sempre aberta)** | Não há protetor: o PDV fica sempre na tela de venda | O temporizador fica desativado |

Sem conteúdo válido (nenhum slide ativo, vídeo removido ou que não carrega), o protetor **cai para a Logo da loja**. Nunca fica tela preta.

**Tempo até aparecer** (campo separado): **15 s, 30 s, 60 s ou Nunca**.
- Conta a partir da última tecla, bip, toque ou movimento do mouse, **somente com carrinho vazio**. **Com itens na venda, o protetor nunca aparece** (D7 aprovada).
- **Depois de finalizar ou cancelar uma venda**, o protetor aparece em **5 s fixos** (o próximo cliente não vê a venda anterior), mesmo com "Nunca" escolhido, exceto na opção 4 (D7 aprovada). "Nunca" desliga só o temporizador de inatividade.
- Vale para a loja toda na V1; sobrescrever por caixa fica para depois (D9 aprovada).

**Como some (regras de implementação):**
- **Tecla ou bip:** o protetor some e **o caractere não se perde**. Um *listener* global de teclado (fase de captura) guarda as teclas num buffer; ao montar a tela de venda o buffer é entregue ao campo de código, inclusive o Enter final do leitor. O leitor USB digita rápido (<50 ms entre teclas): os caracteres chegam enquanto a tela troca e entram todos no item. Teclas F e ESC só dispensam o protetor (não viram texto); F2 e F9 também executam a ação.
- **Toque ou clique:** dispensa o protetor e **é engolido** (não aciona o botão que estava por baixo, para o cliente não "comprar sem querer").
- **Movimento do mouse:** dispensa com tolerância de ~8 px (ignora tremidinha da mesa).
- Ao sumir, o PDV mostra a **tela de venda em repouso**: painel esquerdo com logo grande (ou a grade de produtos, se a loja escolher em Layout → "Painel em repouso: Logo / Produtos"), campo de busca com sugestões, botões **Nova venda (F2)** e **Ver produtos (F9)** — é o que atende quem não tem leitor.

**Som (D8 revista pelo David):**
- Configuração por loja: **"Som ligado" ou "Mudo"** — **padrão Mudo** — e **nível de volume** (0–100 %, padrão 50 %). Vale para vídeos do protetor (opções 2 e 3) e para a **Tela do cliente**, que segue a mesma configuração.
- **Política de autoplay dos navegadores:** com "Som ligado", o PDV tenta `video.play()` **com som**; se o navegador rejeitar (`NotAllowedError`), **repete na hora mudo**, para o vídeo **nunca congelar**. Na volta seguinte do protetor tenta de novo com som.
- **O login do operador conta como gesto do usuário:** o PDV é uma página única (sem recarregar entre login e venda), então o clique/Enter do login dá ativação ao documento e o Chrome/Edge passa a aceitar som. Pela política do Chrome, PWA instalado no desktop também tende a liberar som. **Safari/iPhone e iPad podem continuar exigindo gesto** — lá o *fallback* mudo é o comportamento esperado.
- Após recarregar a página sem novo login (ex.: queda de energia), pode voltar mudo até a próxima interação: comportamento esperado, documentado.
- **Tela do cliente** em outro aparelho: o toque de pareamento conta como gesto; se recarregar, toca mudo e mostra um selo discreto "Toque para ativar o som" (lá o toque **não** dispensa nada, porque a tela do cliente não é protetor).
- Volume aplicado via `video.volume`; no iPhone o volume do vídeo é controlado pelo aparelho (limite do iOS), documentado.

### 8.3 Dados

Segue o padrão do Totem (`get_totem_design`/`set_totem_design`) e do design do app (`tenant_themes.theme_tokens`):

```
tenant_pdv_design
  tenant_id     uuid PK
  published     jsonb   -- documento PdvDesign publicado (8.5)
  draft         jsonb   -- rascunho da prévia (só o painel lê)
  version       int     -- sobe a cada publicação; PDVs abertos comparam e recarregam o design
  updated_by, updated_at

PdvDesign.screensaver (validado por RPC):
  {
    "content": "LOGO" | "IMAGES" | "VIDEO" | "OFF",   -- padrão "LOGO"
    "timeout_seconds": 15 | 30 | 60 | 0,               -- 0 = Nunca; padrão 30
    "after_sale_seconds": 5,                           -- fixo na V1 (D7)
    "sound": "MUTED" | "ON",                           -- padrão "MUTED"
    "volume": 0..100,                                  -- padrão 50
    "logo":   { "show_name": true, "show_tagline": true, "motion": "FLOAT" | "NONE" },
    "images": { "image_seconds": 6, "shuffle": false, "show_logo_corner": true },
    "video":  { "slide_id": "<uuid>" }                 -- aponta para pdv_screensaver_media
  }

pdv_screensaver_media
  id, tenant_id, position, media_type ('IMAGE'|'VIDEO'),
  asset_id -> marketing_media_assets,   -- reaproveita o fluxo N3 (bucket privado -> público)
  duration_seconds (imagem), active, starts_at, ends_at, title, created_by
```

- **Upload de mídia:** reaproveita `mediaRepository.uploadAndPublishCreative` e o fluxo governado N3 (`register_marketing_asset` → upload → `confirm_marketing_upload`, caminho definido pelo servidor, mesma estratégia de `tenant_presentation_screens`). **A conferir na E10** se os limites atuais do N3 cobrem vídeo; propostos: imagem ≤ 5 MB (1920×1080); vídeo mp4/webm H.264 ≤ 30 MB e ≤ 60 s.
- **RPCs:** `get_pdv_design()` (PDV lê só o publicado + mídia ativa e válida), `get_pdv_design_admin()`, `save_pdv_design_draft(jsonb)`, `publish_pdv_design()`, `discard_pdv_design_draft()`, `upsert_pdv_screensaver_media(...)`, `reorder_pdv_screensaver_media(uuid[])`, `delete_pdv_screensaver_media(uuid)`. Todas `SECURITY DEFINER`, `search_path` fixo, checam `pdv_manage_design` e o módulo `pos`; validam o JSON (valores permitidos, intervalos), auditam em `store_access_audit`.
- **Cache e atualização:** o PDV guarda o último design e as mídias no cache do service worker (o protetor funciona sem rede); ao publicar, `version` sobe e os PDVs abertos pegam a mudança por Realtime (com *polling* de 60 s como reserva), aplicando-a na próxima vez que o protetor aparecer — nunca no meio de uma venda.
- **Prévia ao vivo:** `PdvPreview` recebe o rascunho e roda os mesmos componentes (`Screensaver`, `SaleScreen`) com dados de exemplo; botão "Ver protetor agora" e "prévia acelerada" (o tempo corre em 3 s). Na prévia o som respeita a escolha e o volume.

### 8.4 Testes dessa parte

- Unidade: máquina de estados do protetor (carrinho vazio × cheio; 15/30/60/Nunca; pós-venda 5 s; Desligado), buffer de teclas (bip rápido com Enter, digitação lenta, F-keys não viram texto), toque engolido, tolerância do mouse, *fallback* de conteúdo para logo, validação do JSON.
- Autoplay: `play()` rejeitado com `NotAllowedError` → toca mudo; aceito → toca com o volume configurado; "Mudo" nunca tenta som.
- Banco (pglite): operador não grava design; gerente sim; PDV só lê o publicado; mídia expirada não volta; versão sobe; valores inválidos rejeitados.
- E2E: primeira tecla/bip com o protetor na tela **chega** ao campo de código nas opções 1–3; toque não clica no botão de baixo; vídeo não congela com som bloqueado.

### 8.5 Motor de design (E9) pronto para modelos inteiros de frente de caixa

Para a **E31 ("10 modelos de frente de caixa")** ser só "adicionar presets", o motor da E9 já nasce descrevendo **layout inteiro**, não só cores. O documento `PdvDesign` (versionado por `schema_version`):

```
PdvDesign {
  schema_version: 1,
  model_id: "classico" | "claro" | "mercado" | ... ,    -- modelo escolhido (E31); E9 entrega "classico"
  overrides: { ... }                                    -- só o que a loja mudou por cima do modelo
  // resolvido = merge(modelo, overrides)
  layout: {
    shell: "TOP_TABS" | "SIDE_RAIL" | "BOTTOM_BAR" | "THREE_COLUMN" | "STAGE",
    order_side: "RIGHT" | "LEFT",
    catalog: "GRID" | "LIST" | "PHOTO_WALL" | "BIG_TOUCH",
    categories: "TABS_TOP" | "RAIL_LEFT" | "CHIPS" | "NONE",
    total: "ORDER_FOOTER" | "HEADER_BAND" | "HERO" | "FLOATING",
    fkeys: "COLUMN" | "BAR" | "MENU",
    rest_panel: "LOGO" | "PRODUCTS",
    density: "COMFORT" | "COMPACT", grid_columns: 3..6
  },
  shape:  { radius, tile: "CARD" | "FLAT" | "OUTLINE" | "PHOTO_FULL", elevation, borders },
  type:   { family, scale, total_size, numeric: "TABULAR" | "MONO" },
  colors: { 15 cores nomeadas (como no Totem), mode: "DARK" | "LIGHT" },
  motion: "NONE" | "SUBTLE" | "LIVELY",
  brand:  { logo, logo_dark, name, tagline },
  screensaver: { ... 8.3 }
}
```

- A tela de venda é montada por **slots** (Cabeçalho, Abas, Catálogo, Pedido, Total, Teclas, Status, Item atual). Cada `shell` é um *template* de CSS Grid que posiciona os slots, e cada slot tem variantes (`catalog`, `total`, `fkeys`…). Assim, um modelo novo = combinação de variantes + tokens, **sem um app novo por modelo**.
- A loja escolhe o modelo e depois **ajusta cores e logo** (e os ajustes permitidos); os ajustes ficam em `overrides`, então trocar de modelo mantém a marca e um modelo corrigido por nós chega a todos que não o alteraram.
- Toda variante tem versão tablet e celular (no celular os modelos mudam cores, formas, tipografia e catálogo, mantendo o fluxo em passos, que é o que funciona numa tela pequena).
- Teste visual por *snapshot* de cada modelo × dispositivo × estado (venda, item atual, produtos, protetor) para nada quebrar ao evoluir.

## 9. Relatórios (cinco)

Vão no **painel do dono**, dentro de **Financeiro → Relatórios** (permissão `view_reports`; os que mostram custo/lucro exigem `view_finances`). **O operador vê só o resumo do próprio turno** (fechamento cego). Visual: **cartões de indicador, gráficos (barras, linhas, rosca, mini-gráficos) e listas com avatar/foto**, nada de planilha na tela (a tabela só aparece no "ver detalhes" e na exportação).

### 9.1 O que reaproveitamos

`ReportsPage`/`reportsRepository` (período, KPIs, top produtos, canais, exportação CSV), `FinancePage`/`financeRepository` (formas de pagamento, taxas, descontos), `InventoryPage`/`inventoryRepository` (críticos, valor de estoque, movimentos) e `waiter_performance_report` (modelo por funcionário). A página atual de Relatórios **vira a aba "Visão geral"**; ganha as cinco novas ao lado.

### 9.2 Filtros comuns (uma barra só)

Período (hoje, ontem, 7 dias, mês, mês passado, personalizado) · loja · **caixa** · **operador** · **turno** (sessão de caixa) · **forma de pagamento** · **canal** (balcão, delivery, mesa, totem — derivado de `orders.origin`, `fulfillment_type`, `waiter_id`, `totem_device_id`; mapeamento exato a fechar na E23) · produto/categoria quando faz sentido. Filtros viram parâmetros de URL (link compartilhável).

### 9.3 Os cinco

| # | Relatório | Cartões / gráficos | Detalhe |
|---|---|---|---|
| 1 | **Vendas** | Receita, pedidos, ticket médio, itens/venda; linha por dia/hora; barras por canal; rosca por pagamento; top produtos com foto; ranking de operadores | Histórico de pedidos com itens; produtos vendidos; desempenho por período |
| 2 | **Comissão** | Comissão total, por funcionário (cartões com avatar), % efetivo | Venda base × % × comissão; descontos e devoluções abatem |
| 3 | **Produtos e Estoque** | Valor em estoque, itens abaixo do mínimo (alerta vermelho), giro; barras de produtos críticos | Quantidade atual × mínimo, **movimentações** (entrada, venda, perda, devolução, ajuste) |
| 4 | **Caixa** | Entradas, saídas, **saldo do dia**, diferença de fechamento; linha de saldo; cartão por sessão (operador, abertura, fechamento, diferença) | Movimentos por sessão; sangrias/suprimentos; **conciliar** (E17) |
| 5 | **Rentabilidade** | Lucro, margem %, custo; barras de lucro por produto, por cliente, por período; "produtos com margem baixa" | Receita − custo da época. Ver 9.5 |

### 9.4 Comissão

- Tabela `commission_rules(tenant_id, scope ('DEFAULT'|'ROLE'|'STAFF'), scope_ref, percent numeric(5,2), base ('NET_SALES'|'GROSS'), include_delivery_fee bool default false, valid_from, valid_to)`.
- Precedência: **funcionário > função > padrão da loja**; vigência por data (mudar % não altera o passado).
- **Atribuição:** `orders.operator_id` (PDV) ou `orders.waiter_id` (mesa/comanda); vendas do totem/delivery sem funcionário não geram comissão (configurável).
- Base padrão: **valor líquido** (sem taxa de entrega, com desconto abatido); **devoluções** reduzem a comissão do mesmo funcionário no período da devolução.
- Cálculo na hora da consulta (função `report_commission`), com opção futura de **fechar o mês** (congelar um extrato).
- Dono configura em Financeiro → Comissão (tela simples: % padrão, por função, por pessoa). O funcionário **não vê** comissão no PDV.

### 9.5 Rentabilidade e custo

- `products.cost_price` já existe e é atualizado por recebimento (custo médio). **Falta histórico e custo na linha do pedido.**
- Novo: **`product_cost_history(tenant_id, product_id, cost, effective_from, source, created_by)`** alimentada por gatilho quando `cost_price` muda (e retroativamente com o valor atual como ponto inicial); e **`order_items.unit_cost`** (custo gravado no momento da venda, preenchido pelo ponto único `_insert_order_lines`).
- Pedidos antigos sem `unit_cost`: usa o custo vigente na data pelo histórico, ou, se não houver, entram como **"sem custo"** — o relatório mostra a **cobertura de custo (%)** e **não inventa margem**. 
- Lucro = receita líquida − (`unit_cost` × quantidade); por produto, por cliente e por período. Itens com custo zero/ausente são sinalizados.
- Produto com preço ou custo alterado em massa: mesma regra; nada reescreve o passado.

### 9.6 Exportação e desempenho

- **CSV** com separador `;`, vírgula decimal e BOM (abre direto no Excel pt-BR), **respeitando os filtros**; amplia o `handleExportCSV` atual.
- **PDF**: V1 usa **folha de impressão** própria (cabeçalho com logo, filtros aplicados, KPIs e gráficos em SVG) via "Salvar como PDF" do navegador — sem dependência nova. PDF no servidor fica para depois, se pedirem.
- **Gráficos:** o projeto não tem biblioteca (só `lucide-react`, `motion`, `qrcode.react`). Recomendo **componentes SVG próprios e leves** (barra, linha, rosca, mini-gráfico), carregados sob demanda, para controle visual total e bundle pequeno. Alternativa: `recharts` carregado sob demanda.
- Cada relatório = **uma RPC agregada** (`report_sales`, `report_cash`, `report_commission`, `report_stock`, `report_profitability`) que recebe `p_from, p_to, p_filters jsonb`, devolve JSON já agregado, limita o período (≤ 366 dias) e exige a permissão no servidor. Índices: `orders(tenant_id, created_at)`, `(tenant_id, cash_session_id)`, `(tenant_id, operator_id, created_at)`, `inventory_movements(tenant_id, created_at)`.

### 9.7 Estoque: alerta de mínimo

Reaproveita `products.min_stock` (hoje já editável e usado em `criticalStock`). Novo: cartão "Abaixo do mínimo" no relatório, selo no produto dentro do PDV ("últimas unidades") e **aviso no painel** (sino) e, opcional, resumo diário por e-mail/WhatsApp **se** a loja ligar (usa a infraestrutura de notificações existente; não envia nada sem a loja ligar).

---

## 10. Devolução/troca, modos, fiscal, offline, segurança

### 10.1 Devolução / troca (F6)

Permissão `pdv_return`; **sempre com aprovação de gerente** por padrão. Fluxo: localizar a venda (nº, leitura do cupom, busca) → marcar itens e quantidades (inclusive fracionadas) → motivo → escolher **reembolso** (dinheiro vira movimento `REFUND` na sessão atual; PIX/cartão: registro para estorno manual) **ou troca** (vira crédito aplicado na nova venda). Estoque volta como `CUSTOMER_RETURN` em `inventory_movements`. Tabelas: `pdv_returns`, `pdv_return_items`. A devolução reduz receita, comissão e entra no relatório de Caixa. Parcial e total, no mesmo dia ou depois (limite de dias configurável).

### 10.2 Mesa, Comanda, Pedido, Delivery

Reaproveita o que existe: salão (`dining_tabs`, `tables`, garçom), pedidos e entregas (`OrdersPage`). No PDV novo as abas listam e permitem **receber** esses pedidos pelo caixa (fechamento da comanda com pagamento no caixa do operador, associando `cash_session_id`). Criar comanda nova no PDV usa os mesmos RPCs do garçom. Detalhe e permissões na E24; V1 entrega Venda + Caixa e **receber comanda/mesa/pedido**.

### 10.3 Fiscal (CPF na nota e NFC-e)

O ramo `feat/nota-fiscal` **não entra no `main` ainda** e altera `PDVModal.tsx`. Por isso: o PDV novo nasce sem fiscal, mas com **gancho** (campo "CPF na nota" no pagamento, desligado, e um ponto de extensão "passo fiscal pós-venda"). Depois da Nota fiscal publicada, a E25 porta `PosFiscalStep` e `get_fiscal_pos_state` para o PDV novo, usando a unidade **KG** vinda de `sold_by_weight`.

### 10.4 Offline

**V1 sem venda offline.** Motivos: estoque, cupom, idempotência, caixa e fiscal dependem do servidor; vender offline exige fila local, conflito de estoque e numeração fiscal. O que funciona sem rede: abrir o PDV, ver catálogo/fotos e a tela parada (cache). Se cair: vendas pausadas com aviso claro. Offline de verdade é uma fase própria (fila IndexedDB + reenvio idempotente), depois.

### 10.5 Segurança (resumo)

- Toda ação de dinheiro passa por RPC `SECURITY DEFINER` com `search_path` fixo, tenant derivado do usuário (nunca do cliente), permissão revalidada.
- Aparelhos pareados guardam token; só o hash vai ao banco; revogação imediata; códigos de pareamento de 10 min e uso único.
- PIN e senha: bcrypt, limite de tentativas, bloqueio temporário, auditoria.
- Mídia da loja só passa pelo fluxo governado (tipo e tamanho checados no servidor).
- Realtime da tela do cliente em canal privado do caixa; payload sem dados do operador.
- **Nada de papel de serviço no navegador**; Edge Functions só para criar/entrar funcionário (como `waiter-*`).
- RLS e testes de isolamento entre lojas por tabela nova (padrão dos testes pglite existentes).

---

## 11. Etapas (cada uma = um PR pequeno; migrações em `supabase/migrations`, aditivas)

Legenda de risco: 🟢 baixo · 🟡 médio · 🔴 alto. **Nada vai para staging/produção sem o David mandar.** Cada migração aditiva tem arquivo de *rollback* no padrão atual (`*_rollback.sql`/bloco no cabeçalho) e teste em pglite. Tudo atrás do interruptor `pdv_v2` por loja; o PDV antigo segue funcionando até a E30.

| # | Etapa | O que entrega | Migração | Testes | Risco |
|---|---|---|---|---|---|
| **E0** | Preparação | Pasta `src/pdv/`, interruptor `pdv_v2` por loja (em `tenant_modules.settings`), tipos e este plano aprovado | — | Teste de que PDV antigo não muda | 🟢 |
| **E1** | **Funcionário unificado** | `staff_profiles`, backfill de `waiter_profiles`, Edge Functions `staff-admin` e `staff-login`, tela Equipe → Funcionários, PIN | `staff_profiles`, `staff_pins`, sincronização com `waiter_profiles` | Login errado/limite de tentativas; isolamento entre lojas; garçom continua entrando | 🟡 |
| **E2** | **Quantidade decimal** | `order_items.quantity` passa a `numeric(14,3)`. Checkout, PDV e salão aceitam frações só para produtos vendidos por peso. Totem recusa produtos vendidos por peso. Campanhas, kits e o checkout promocional usam quantidades inteiras. | Três migrações com guardas e *rollback* em ordem inversa. A mudança de coluna reescreve a tabela sob `ACCESS EXCLUSIVE`, com `lock_timeout` de 5 s. | PGlite compara vendas inteiras antes e depois, testa 0,300 kg, arredondamento por linha, estoque, cupom e reversão. Aplicação em staging pendente. | 🔴 |
| **E3** | **Produto: código, peso, custo** ✅ **concluída** (PR #89, squash-merged em `feat/pdv-v2` como `5c450fd`; aplicada e verificada em staging) | `barcode`/`product_barcodes`, `sold_by_weight`, `unit`, `scale_plu`, categoria com cor/imagem, `product_cost_history` + gatilho | Colunas e tabelas novas, backfill do custo atual | Código único por loja; histórico grava a cada mudança de custo | 🟡 |
| **E4** | **Aparelhos e caixas** | `pdv_registers`, `pdv_devices`, `pdv_pairing_codes`, telas "Caixas e aparelhos" no painel, pareamento/revogação | 3 tabelas + RPCs | Código expira/uso único; token só hash; revogado não entra | 🟡 |
| **E5** | **Sessão de caixa** | `pdv_cash_sessions`, `pdv_cash_movements`, índices únicos parciais, colunas em `orders` | Tabelas + RPC `open_cash_session` | Dois caixas abertos para o mesmo operador/registro falham; movimentos imutáveis | 🟡 |
| **E6** | **`pos_sale_v3`** ✅ **concluída** (PR #91, squash-merged em `feat/pdv-v2` como `d27715e`; aplicada e verificada em staging) | Nova RPC de venda: exige sessão, grava operador/caixa/sessão, **`pdv_sale_payments`** (dividido, troco), `unit_cost` na linha, item avulso (F10), quantidade decimal, permissões finas | `pdv_sale_payments`, `order_items.unit_cost`, RPC nova (a antiga fica) | Idempotência; concorrência de estoque; venda sem sessão rejeitada; soma dos pagamentos = total; permissão por papel | 🔴 |
| **E7** | **Casca do PDV** ✅ **concluída** (PR #92, squash-merged em `feat/pdv-v2` como `05f7a22`; sem SQL) | Rota `/pdv`, manifesto PWA, injeção no `server.ts`, tela cheia, Wake Lock, login, pareamento, bloqueio por PIN | — | Teste de rota/manifesto (como `server/pwa/__tests__`); login E2E | 🟡 |
| **E8** | **Tela de venda base** ✅ **concluída** (PR #93, squash-merged em `feat/pdv-v2` como `e4b7456`; sem SQL) | Lista, código de barras, quantidade, total gigante, teclas F, desconto, cupom (reuso `validate_coupon_pos`), opções/adicionais (reuso) | — | Componentes; atalhos; total correto | 🟡 |
| **E9** | **Design do PDV (motor)** ✅ **concluída** (PR #94, squash-merged em `feat/pdv-v2` como `c2770ee`; staging ensaiado; revisão removeu a exigência da ferramenta `pos`, que não existe em `store_tools`) | `tenant_pdv_design`, documento `PdvDesign` com **layout inteiro** (shell, slots e variantes; 8.5) + `model_id`/`overrides`, RPCs de rascunho/publicação, modelo "Clássico", validação de contraste | `tenant_pdv_design` + RPCs | Só `pdv_manage_design` grava; publicar sobe `version`; JSON inválido rejeitado; merge modelo+overrides | 🟡 |
| **E10** | **Protetor de tela** ✅ **concluída** (PR #95, squash-merged em `feat/pdv-v2` como `9558f4e`) | `Screensaver` em tela cheia (logo, imagens/promoções, vídeo, desligado), temporizador 15/30/60/Nunca, some com toque/mouse/tecla/bip sem perder a tecla, **som ligado/mudo + volume com fallback de autoplay**, `pdv_screensaver_media` (fluxo N3), cache do SW | `pdv_screensaver_media` + RPCs (campo `screensaver` já em E9) | Máquina de estados; buffer de teclas; toque engolido; autoplay rejeitado → mudo; mídia expirada; sem conteúdo cai no logo | 🟡 |
| **E11** | **Editor "Aparência do PDV"** ✅ **concluída** (PR #96, squash-merged em `feat/pdv-v2` como `8b14c9f`; sem SQL) | Tela de personalização com **prévia ao vivo** Desktop/Tablet/Celular, "Simular" estados, aba **Tela parada** (conteúdo, tempo, som, volume, "Ver protetor agora"), publicar/descartar | — | Prévia reflete rascunho; descartar volta; permissão | 🟡 |
| **E12** | **Ver produtos (grade)** ✅ **concluída** (PR #97, squash-merged em `feat/pdv-v2` como `fb5e121`; sem SQL) | Grade com fotos, abas de categorias (começa em "Todos"), todo produto aparece na sua categoria automaticamente, busca com sugestões | — | Produto novo aparece sem configurar; sem foto vira ícone | 🟢 |
| **E13** | **Item atual (herói)** ✅ **concluída** (PR #98, squash-merged em `feat/pdv-v2` como `9651186`; sem SQL) | Painel grande com foto, nome, unidade, qtd, preço, referência, desconto, subtotal; volta ao repouso | — | Aparece a cada item; volta após o tempo configurado | 🟢 |
| **E14** | **Pagamento** ✅ **concluída** (PR #99, squash-merged em `feat/pdv-v2` como `bdc5e43`; sem SQL; PIX desabilitado até a E15) | Formas, dividir, valor recebido e troco, comprovante/impressão | — | Troco; dividido; arredondamento de centavos | 🟡 |
| **E15** | **PIX no PDV** ✅ **concluída** (PR #102, squash-merged em `feat/pdv-v2` como `3516ed6`; migração `20261216000100` ensaiada em staging: aplicar → rollback idêntico → reaplicar + e2e) | QR a partir do `brcode` do `/api/payments`; "aguardando → pago"; `manual_pix` com confirmação do operador | Pode precisar ligar pagamento ao pedido do PDV | Pago/expirado/cancelado; não finaliza sem confirmar | 🟡 |
| **E16** | **Fechamento e movimentos** ✅ **concluída** (PR #100, squash-merged em `feat/pdv-v2` como `353f4f4`; migração `20261214000100` ensaiada em staging: aplicar → rollback idêntico → reaplicar + e2e) | Fechamento **cego**, sangria/suprimento, motivos, **aprovação de gerente** (`pdv_approvals`, token único) | `pdv_approvals` + RPCs `close_cash_session`, `cash_movement`, `grant_approval` | Cego não vaza esperado; aprovação expira e é de uso único; tentativas negadas auditadas; fechado não reabre | 🟡 |
| **E17** | **Dono: caixas ao vivo e conciliação** ✅ **concluída** (PR #101, squash-merged em `feat/pdv-v2` como `1546ae5`; migração `20261215000100` ensaiada em staging: aplicar → rollback idêntico → reaplicar + e2e) | Painel "Caixas ao vivo" (Realtime), histórico, conciliar/travar | RPC `reconcile_cash_session` | Operador não vê outros; conciliado trava | 🟢 |
| **E18** | **Etiqueta EAN-13 + peso digitado** ✅ **concluída** (PR #103, squash-merged em `feat/pdv-v2` como `6e1d4e0`; migração `20261217000100` ensaiada em staging: aplicar → rollback sem resíduo → reaplicar + e2e; revisão liberou valor de 7 dígitos para o layout 2 + 4 + 7 + D) | Parser puro de etiqueta (configurável), cálculo peso/preço, campo de peso manual | Config de formato por loja | Tabela de etiquetas reais; dígito verificador; produto sem PLU | 🟡 |
| **E19** | **Balança serial (desktop)** ✅ **concluída** (PR #104, squash-merged em `feat/pdv-v2` como `a64be7d`; sem SQL; **não homologada com balança física**: presets Toledo/Filizola/Elgin marcados "a homologar") | Web Serial, protocolos Toledo/Filizola/Elgin, estabilidade, modo diagnóstico | — | Simulador de porta; teste com balança real do cliente | 🔴 (hardware) |
| **E20** | **Tablet e celular** ✅ **concluída** (PR #105, squash-merged em `feat/pdv-v2` como `af209c3`; sem SQL; **não testada em celular/tablet/câmera físicos**: ZXing-wasm local sem CDN, `BarcodeDetector` só com formatos confirmados) | Layout em passos, alvos grandes, câmera (`BarcodeDetector` + ZXing) | — | Visual por breakpoint; câmera com e sem `BarcodeDetector` | 🟡 |
| **E21** | **Devolução / troca** ✅ **concluída** (PR #106, squash-merged em `feat/pdv-v2` como `e359439`; migração `20261218000100` ensaiada em staging: aplicar → rollback byte-idêntico → reaplicar + e2e) | F6, `pdv_returns`, estoque volta, movimento no caixa, aprovação | `pdv_returns`, `pdv_return_items` + RPC | Parcial/total; estoque; caixa; comissão abatida | 🟡 |
| **E22** | **Tela do cliente** ✅ **concluída** (PR #107, squash-merged em `feat/pdv-v2` como `d7e19a6`; migração `20261219000100` ensaiada em staging: aplicar → rollback sem resíduo → reaplicar + e2e; polling seguro por token de aparelho em vez de Realtime privado, pois a tela pareada não tem JWT) | `/pdv/cliente`, espelho de itens, PIX, ocioso com promoções; pareamento por QR | Canal Realtime privado + policy | Só dados do cliente; segundo aparelho revogável | 🟡 |
| **E23** | **Relatórios: base + Vendas** ✅ **concluída** (PR #108, squash-merged em `feat/pdv-v2` como `4a40c39`; migração `20261220000100` ensaiada em staging: aplicar → rollback byte-idêntico → reaplicar + e2e; totais batem com `get_tenant_reports_summary`) | Barra de filtros, componentes de gráfico/cartão, exportação CSV/PDF, mapeamento de canais, relatório de **Vendas** | RPC `report_sales` + índices | Filtros combinados; totais batem com `get_tenant_reports_summary`; CSV pt-BR | 🟡 |
| **E24** | **Modos Mesa/Comanda/Pedido/Delivery** ✅ concluída (PR #113, squash `48532e6`, migração `20261225000100` ensaiada no staging) | Abas que listam e **recebem** pedidos pelo caixa | RPCs de recebimento | Pagamento da comanda cai na sessão certa | 🟡 |
| **E25** | **Fiscal (depois da Nota fiscal)** | Porta o CPF na nota e `PosFiscalStep` | — (usa `order_fiscal_documents`) | Reaproveita testes do ramo | 🟡 (depende de outro ramo) |
| **E26** | **Relatório de Caixa** ✅ **concluída** (PR #109, squash-merged em `feat/pdv-v2` como `d390b9d`; migração `20261221000100` ensaiada em staging: aplicar → rollback byte-idêntico → reaplicar + e2e) | Entradas, saídas, saldo do dia, diferenças, sessões | RPC `report_cash` | Bate com `pdv_cash_movements` | 🟢 |
| **E27** | **Comissão** ✅ **concluída** (PR #110, squash-merged em `feat/pdv-v2` como `a649a0e`; migração `20261222000100` ensaiada em staging: aplicar → rollback byte-idêntico → reaplicar + e2e) | `commission_rules`, tela de configuração, relatório | tabela + RPC `report_commission` | Precedência; vigência; devolução abate | 🟡 |
| **E28** | **Produtos e Estoque** ✅ concluída (PR #111, squash `25ee028`, migração `20261223000100`; E6–E28 em produção em 15/12/2026, main `54e4095`, tag `pdve628`) | Relatório com mínimo, movimentos, alerta no painel e selo no PDV | RPC `report_stock` | Alerta no limite; movimentos batem com o livro | 🟢 |
| **E29** | **Rentabilidade** ✅ concluída (PR #112, squash `3b6262e`, migração `20261224000100` ensaiada no staging) | Lucro/margem por produto, cliente e período, cobertura de custo | RPC `report_profitability` | Custo da época; sem custo não inventa | 🟡 |
| **E30** | **Corte** ✅ concluída (PR #114, squash `e29fdd7`, migração `20261226000100` ensaiada no staging; pdv_v2 liberado só pela plataforma) | PDV antigo abre o novo; remove `PDVModal` e atalhos; checklist de migração por loja | — | Regressão completa; ensaio em loja piloto | 🟡 |
| **E31** | **10 modelos de frente de caixa** ✅ concluída (PR #115, squash `6d1826d`, migração `20261227000100` ensaiada no staging) | Galeria "Escolha o modelo" em Aparência do PDV com miniaturas ao vivo; 9 modelos novos além do Clássico (lista abaixo), cada um com layout e estilo próprios, versões tablet/celular; a loja escolhe e ajusta cores e logo | — (modelos são presets no código; a loja grava só `model_id` + `overrides`) | Snapshot visual de cada modelo × dispositivo × estado; contraste; teclas F e buffer funcionam em todos | 🟡 |
| **E30b** | **Preparar o PDV novo antes de ligar** ✅ concluída (PR #116, squash `c3b0d69`, migração `20261228000100` ensaiada no staging; E25 segue adiada até a nota fiscal estar na main) | Loja liberada na lista da plataforma cadastra caixas, pareia aparelho, salva regras, balança e aparência antes de ligar; operação segue bloqueada; função da plataforma retira a loja da lista e limpa o pdv_v2 | Gate `private._pdv_setup_allowed`, `private.pdv_platform_release` | Preparo liberado só para loja da lista; venda/caixa seguem recusados; retirada segura | ✅ |

**Os 10 modelos (E31)** — cada um muda estrutura, não só cor:

| # | Modelo | Estrutura e estilo | Para quem |
|---|---|---|---|
| 1 | **Clássico** (vem na E9) | Abas no topo, grade de fotos à esquerda, pedido à direita, total no rodapé do pedido; azul-marinho e laranja (referência Datacaixa) | Uso geral |
| 2 | **Claro Minimal** | Fundo claro, muito respiro, trilho de ícones à esquerda, cartões com contorno fino, tipografia leve | Lojas que querem algo limpo |
| 3 | **Mercado** | Foco em leitor: campo de código enorme, lista de itens larga, **total em faixa no topo**, teclas F em barra no rodapé, alta densidade | Mercearia, adega com leitor |
| 4 | **Toque Grande** | Botões gigantes, 3 colunas, categorias em trilho lateral, pedido em gaveta | Tablet, food truck |
| 5 | **Lanchonete** | Mural de fotos de ponta a ponta (foto cheia no cartão), categorias em *chips*, tons quentes | Lanches, açaí, pizzaria |
| 6 | **Boutique** | Preto e dourado, fonte serifada, cartões planos, logo grande no repouso | Empório, vinhos, presentes |
| 7 | **Neon** | Escuro com brilho neon, animações vivas, números grandes | Bar, tabacaria, adega noturna |
| 8 | **Três Colunas** | Categorias \| produtos \| pedido lado a lado, compacto | Monitor largo, muitos produtos |
| 9 | **Palco** | Item atual e total ocupam o centro em tamanho de vitrine, produtos numa gaveta inferior | Balcão virado para o cliente |
| 10 | **Teclado** | Pensado para quem não usa mouse: fonte monoespaçada, alto contraste, coluna fixa de teclas F, listas em vez de fotos | Caixa rápido, operador experiente |

Ordem sugerida de entrega para **ver valor cedo**: E0 → E1 → E4 → E5 → (E2 e E3 em paralelo) → E6 → E7 → E8 → E9 → E10 → E11 → E12 → E13 → E14 → E16 → E17, e aí já existe um PDV completo com caixa. Depois E15, E18–E22, E23 e relatórios, E24–E25, E30 e, por fim, E31 (modelos).

Estimativa: não dou prazo em dias porque não conheço o ritmo da equipe; o tamanho relativo é **E2, E6 e E19 os mais delicados**; E9–E13 e E31 (visual) são os maiores em tela.

---

## 12. Decisões, riscos e mockups

### 12.1 Decisões já tomadas (pelo David)

1. PDV em app próprio, tela cheia, para funcionários, com usuário e senha.
2. Cada funcionário tem o seu caixa; o dono monitora cada caixa.
3. Visual é prioridade; estrutura do Datacaixa, mais moderna e personalizável pela loja, com prévia.
4. Logo grande por padrão no painel esquerdo; "Ver produtos" abre a grade; produtos entram sozinhos nas categorias.
5. Bip ou digitar abre a venda sem perder a tecla; "Nova venda/Ver produtos" e busca com sugestões para lojas sem leitor.
6. **Tela parada = protetor de tela em tela cheia, como no Windows**: cobre o PDV inteiro; conteúdo logo (padrão), imagem(ns)/promoções, vídeo, ou desligado; tempo 15/30/60 s ou nunca; qualquer toque, mouse, tecla ou bip o faz sumir na hora, sem perder a tecla. Som ligado/mudo (padrão mudo) e volume, também na tela do cliente.
7. Item atual em letras grandes; total sempre enorme; teclas F do David.
8. Balança opcional por caixa: serial, etiqueta EAN-13 (prefixo 2) ou digitação; produto "vendido por peso (kg)".
9. Tela do cliente opcional (desligada por padrão em tablet/celular).
10. Relatórios no painel do dono, em Financeiro; operador só vê o próprio turno (fechamento cego).
11. Responsivo: desktop, tablet, celular (câmera como leitor); PWA instalável.
12. **10 modelos de frente de caixa** com designs e estilos diferentes, escolhidos em Aparência do PDV e depois ajustados em cores e logo (E31).

### 12.2 Decisões D1–D12 — **aprovadas pelo David em 8/12/2026** (D8 alterada por ele)

| # | Decisão | Situação |
|---|---|---|
| D1 | Unificar funcionários numa tabela nova (`staff_profiles`) em vez de estender `waiter_profiles`? | Aprovado (Sim, com backfill e sincronização) |
| D2 | Trocar de operador exige senha (sem PIN) na V1? | Aprovado (Sim; PIN só desbloqueia e aprova) |
| D3 | Fechamento **cego** como padrão? | Aprovado (Sim, com opção "aberto" por loja) |
| D4 | "Vender só com caixa aberto" ligado por padrão? | Aprovado (Sim) |
| D5 | Sem venda offline na V1? | Aprovado (Sim) |
| D6 | Mudar quantidade de venda para decimal (E2) antes de tudo que depende de peso? | Aprovado (Sim; é a etapa mais arriscada, vai sozinha) |
| **D7** | **Protetor:** aparece 5 s depois de finalizar/cancelar, mesmo com "Nunca"; com itens no carrinho, nunca aparece | Aprovado |
| **D8** | **Som (alterada pelo David):** por loja, "Som ligado" ou "Mudo" (padrão Mudo) + volume; tenta tocar com som e, se o navegador bloquear, toca mudo; login do operador conta como gesto; tela do cliente segue a mesma configuração. Máx. 10 slides; a mesma galeria alimenta a tela do cliente | Aprovado com a mudança |
| **D9** | Protetor só da loja inteira na V1; por caixa depois | Aprovado |
| D10 | Gráficos: componentes SVG próprios em vez de biblioteca? | Aprovado (Sim) |
| D11 | Comissão: base = valor líquido sem taxa de entrega; devolução abate? | Aprovado (Sim) |
| D12 | PDF dos relatórios via "imprimir/salvar como PDF" na V1? | Aprovado (Sim) |

### 12.3 Riscos

| # | Risco | Mitigação |
|---|---|---|
| R1 | **E2 (quantidade decimal)** mexe em RPC de checkout usada por toda a loja (4 versões de `_price_items`) | Etapa isolada, testes de regressão, migração aditiva e *rollback*, ensaio em staging **só com aprovação** |
| R2 | PDV novo e ramo `feat/nota-fiscal` mexem no PDV | PDV novo em arquivos novos; fiscal portado na E25 |
| R3 | Protocolos de balança variam por modelo; só teste real prova | Modo diagnóstico, formato configurável, balança do cliente piloto; homologar só Chrome/Edge desktop |
| R4 | Web Serial/`BarcodeDetector` não existem em todo lugar | Fallbacks (etiqueta, digitação, ZXing); documentar navegadores suportados |
| R5 | Teclas F capturadas pelo navegador | PWA/tela cheia + `preventDefault` + botões equivalentes |
| R6 | Perda de tecla ou clique acidental ao dispensar o protetor | Buffer global em captura; toque engolido; testado em todos os conteúdos |
| R13 | Autoplay com som bloqueado (Safari/iOS, página recarregada) | Fallback mudo automático; login como gesto; documentado |
| R14 | 10 modelos multiplicam a superfície visual | Slots + variantes num só motor (8.5); snapshot por modelo × dispositivo × estado |
| R7 | Mídia de promoções pesada em rede ruim | Cache do SW, limites de tamanho, `preload` do próximo slide, queda para logo |
| R8 | Custo histórico incompleto distorce a margem | Cobertura de custo visível; "sem custo" nunca vira margem |
| R9 | Diferença de caixa por erro de operador gera conflito | Cego + conciliação + auditoria + movimentos imutáveis |
| R10 | PIX no balcão depende de provedor configurado | `manual_pix` como padrão seguro, confirmação do operador |
| R11 | Segurança do PIN (4 dígitos é fraco) | Bcrypt, limite, bloqueio, PIN só desbloqueia/aprova, nunca autentica sozinho |
| R12 | Nunca vi o banco real nem rodei nada em staging | Tudo aqui vem do código do `main`; divergências do banco real aparecem na E2/E5 |

### 12.4 Mockups (`/workspace/pdv/mockup/`)

HTML estático desenhado por mim, **não é o produto**; geramos as imagens com Chromium sem interface.

| Arquivo | O que mostra |
|---|---|
| `venda.html` | Tela de venda interativa: Apresentação (tela parada), Ver produtos, Item atual; F2/F9 funcionam; responsivo |
| `protetor.html` + `protetor_logo.png`, `protetor_promo.png` | **Protetor de tela** cobrindo o PDV inteiro: variante logo e variante promoção |
| `venda_apresentacao.png` (= `venda_logo.png`) | Versão anterior da tela parada (com busca e botões); hoje esse conteúdo vira a **tela de venda em repouso** que aparece quando o protetor some |
| `venda_apresentacao_busca.png` | Busca com sugestões (mesmo componente da venda em repouso) |
| `venda_products.png` | "Ver produtos": grade com fotos e categorias |
| `venda_item.png` | **Item atual** (herói) após bipar |
| `venda_tablet_produtos.png`, `venda_tablet_item_retrato.png` | Tablet paisagem e retrato |
| `venda_celular_apresentacao.png`, `_produtos.png`, `_carrinho.png`, `_pagar.png` | Celular, fluxo em passos |
| `cliente.html` + `cliente_venda.png`, `cliente_pix.png`, `cliente_idle.png` | Tela do cliente: venda, PIX, ocioso |
| `aparencia_pdv.html` + `aparencia_pdv_*.png` | **Aparência do PDV → Tela parada (protetor)** com prévia ao vivo: logo, imagens/promoções, vídeo, desligado; som e volume |

Os produtos, preços e a loja "Adega do Zé" dos mockups são **exemplos inventados**.
