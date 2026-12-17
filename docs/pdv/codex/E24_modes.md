# E24 · Receber mesas, comandas e pedidos no PDV v2

## Operação

Com o caixa aberto no desktop ou tablet, escolha Mesa, Comanda, Pedido ou Delivery. A lista mostra até 100 contas, das mais antigas às mais recentes. O contador mostra 100+ ao atingir o limite. A busca consulta o servidor por número, rótulo ou primeiro nome. As listas são atualizadas a cada 15 segundos enquanto disponíveis. O modo de celular conserva a navegação anterior.

Abra o cartão e confira rodadas, itens e taxa antes de tocar em Receber. As setas navegam pelos cartões. Enter abre a seleção e Esc volta um nível. Para dividir, reduza o primeiro valor e adicione outra forma. Informe o dinheiro entregue em Valor recebido. Só o valor líquido entra na gaveta. O comprovante pode ser impresso pelo navegador e não é fiscal.

Pix online pendente aparece bloqueado. O PDV não gera cobranças para essas contas. Em geral, a confirmação do provedor já fecha a comanda. O PDV só aceita Pix integral de comanda ainda aberta com cobrança paga, validada e sem pagamento registrado. Se o total mudar, reabra a conta. Se a resposta falhar, repita na mesma tela sem mudar o pagamento. A chave é mantida enquanto a conta permanece selecionada.

## Contrato e acesso

A referência do banco é `E24_live_definitions_staging.sql`. As RPCs de aparelho usam o cliente autenticado do operador, token pareado e `_pdv_cash_lock(token,'pdv_sell')`. A trava confere a ativação do PDV v2 e a sessão aberta. As funções novas usam SECURITY DEFINER com caminho de busca vazio e execução pública revogada.

- `pdv_list_receivables` aceita TABLE, TAB, ORDER e DELIVERY. TAB corresponde a INDIVIDUAL e ORDER a PICKUP. Os dados do cliente se limitam ao primeiro nome. A lista omite observações de itens e dados de contato.
- `pdv_receive_tab` exige também manage_tables, configuração do salão e autorização do papel. Trava o salão e a comanda, usa `_tab_total_cents` e grava pagamentos, encerramento, atendimento dos chamados e evento. Não invoca close_tab.
- `pdv_receive_order` exige pagamento na entrega ou retirada e usa `update_order_payment_status` com nota da sessão, preservando guardas e auditoria.
- As duas RPCs recebem uma lista com method (CASH, CREDIT, DEBIT ou PIX), amount_cents líquido e change_given_cents. A soma em centavos precisa ser exata. CREDIT e DEBIT viram CREDIT_CARD e DEBIT_CARD no salão. A chave por loja serializa repetições. Outra conta, sessão ou composição de pagamento com a mesma chave gera CLIENT_KEY_CONFLICT.
- `pdv_receipt` recupera um comprovante da sessão atual. A tabela imutável `pdv_tab_receipts` tem RLS de leitura conforme `pdv_cash_access` do E17. Clientes não podem gravar diretamente.
- `pdv_receipt_summary` separa os dois grupos no caixa do operador e oculta valores no fechamento cego. `pdv_receipts_detail` estende a resposta de leitura do painel usando a autorização de `pdv_cash_session_detail`.

## Conferência

Cada recebimento gera um SALE por forma na sessão do operador. O vínculo de pedido fica vazio no salão. A visão private.pdv_settled_movements inclui essas linhas, logo report_cash e a gaveta contabilizam ambas as origens. O contador existente de vendas distintas inclui pedidos com ID e ignora comandas. A interface desconta os pedidos recebidos ao exibir as vendas próprias. As rodadas e os pedidos originais mantêm datas, valores e atribuição. Não há nova venda, linha de pdv_sale_payments ou alteração dos relatórios de receita e lucro.

## Publicação e reversão

Aplicar **E29 → E24** antes de publicar a interface. A migração é `20261225000100_pdv_e24_modes.sql`. O rollback correspondente verifica definições e ACL, bloqueia a tabela e recusa qualquer recebimento existente. Se houver dinheiro registrado, preservar os vínculos e tratar com uma migração corretiva.

O teste local `node supabase/tests/pdv_modes/run_e24_pglite.mjs` carrega as definições do snapshot e a E29, com dados sintéticos e substitutos para dependências externas como validação de token, configuração, limite de requisições e auditoria. Exercita o fechamento e compara report_sales e report_profitability antes e depois. A validação em aparelho, impressora e concorrência real com garçom continua pendente.
