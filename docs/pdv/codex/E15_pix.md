# E15 · PIX no PDV

## Receber no caixa

Abra **Fechamento** com F5. Escolher **PIX** substitui todas as parcelas pelo total da venda. Confirme com F5 ou **Gerar PIX**. A cobrança usa o total recalculado pelo banco e a conta da própria loja. A tela do operador mostra o QR, o valor, a loja, o número do pedido e o código para copiar. A segunda tela fica para a E22.

O caixa consulta as contas disponíveis em `/api/payments/options/:slug`. Entre as contas que aceitam PIX, prefere a principal e depois Mercado Pago, PagBank e PIX manual, nessa ordem. InfinitePay gera link de checkout e fica fora desta etapa. Sem conta disponível, conecte uma em **Configurações → Pagamentos online**. O PagBank exige CPF ou CNPJ para gerar o QR. Só nessa opção aparece o campo. O documento permanece em memória durante a tentativa e segue pelo fluxo existente da cobrança.

No PIX manual, confira o crédito e o valor no aplicativo do banco da loja. Só então escolha **Confirmar recebimento** e confirme a pergunta. A API verifica o papel e a permissão de recebimento. O comprovante de 80 mm, com identificador do pagamento, só fica disponível após a confirmação. O realce visual funciona mesmo sem áudio.

## Interrupção, expiração e troca de forma

O cliente autenticado do aparelho envia a venda idempotente por `pos_sale_v3`. O painel consulta a cobrança antes de pedir sua criação. Usa GET e POST em `/api/payments/orders/:id` e POST em `/confirm` para a confirmação manual. Consulta o status a cada três segundos, dobra o intervalo após erros até 24 segundos e pausa as consultas periódicas em aba oculta. Sem internet não gera um novo QR.

Esc e F5 preservam a cobrança aberta. Ao recarregar, `pdv_pending_pix` recupera a venda do operador no caixa aberto. A aba guarda uma cópia do carrinho em sessionStorage vinculada ao caixa e ao pedido para recuperar nomes e adicionais. A cópia não inclui documento do pagador, credenciais, QR nem token do aparelho. Se ela não existir, ainda é possível receber pelo resumo do servidor. Nesse caso, para trocar de forma depois de cancelar, registre os itens novamente.

**Cancelar PIX** cancela a venda localmente. O painel pede o mesmo cancelamento ao detectar a expiração, inclusive na retomada. Sem painel conectado, o pedido continua pendente até a retomada. O caixa recusa o fechamento com PIX pendente. **Gerar novo PIX** volta ao F5 com PIX selecionado para confirmar uma nova venda. **Trocar forma de pagamento** permite escolher outro meio. Cada nova venda usa uma nova chave de idempotência porque existe uma única cobrança por pedido.

## Conferência e auditoria

O cancelamento bloqueia sessão, pedido e cobrança nessa ordem. Só a primeira transição para CANCELLED registra o motivo e o operador em `private.pdv_pix_void`, chama `_restock_order_items` uma vez e reduz os acumulados de pedidos e valor do cliente, com piso zero. Os gatilhos existentes revertem cupom e promoções e devolvem componentes de kits. A rotina de componentes ignora o que já foi devolvido.

Os movimentos e pagamentos originais permanecem imutáveis. A visão privada `pdv_settled_movements` exclui vendas PIX pendentes e canceladas do esperado, resumo do operador, cartões, histórico e eventos de venda. Assim a anulação não aparece como saída de dinheiro. Os relatórios existentes excluem pedidos CANCELLED.

Cancelar não garante a invalidação do QR no banco. Se o provedor confirmar depois do cancelamento, o pagamento fica registrado como recebido, com data de revisão pendente, sem reabrir o pedido. **PIX recebido de venda cancelada — confira** identifica os pedidos no PDV do mesmo caixa e no detalhe do turno da E17. O responsável deve comparar o pedido com o extrato da loja antes de tratar eventual devolução. A E15 não faz devolução bancária automática nem baixa do alerta.

## Banco e verificação

Aplique `20261216000100_pdv_e15_pix.sql` depois de E6, E16 e E17. A migração confere os sete MD5 sem CR, guarda cada definição original e aplica os patches sobre texto normalizado. A guarda em `pos_sale_v3` evita criar venda dividida que não poderia ser cobrada. `pdv_pix_ready` verifica novamente as linhas antes da reserva no servidor. A alteração em `confirm_order_payment` preserva as validações do provedor e permite registrar pagamento tardio apenas para cancelamentos auditados pela E15. A reserva e as rotas de webhook continuam intactas.

O rollback `20261216000100_pdv_e15_pix_down.sql` exige catálogo compatível e ausência de cancelamentos E15. Se retornar ROLLBACK_REFUSED, preserve a auditoria e investigue a divergência. Não apague registros para forçar a reversão.

Execute `node supabase/tests/pdv_pix/run_e15_pglite.mjs` para conferir os patches, a restauração, as permissões e o ciclo de venda. A suíte usa as definições do anexo E15, gatilhos relevantes de pedido e substitutos locais para auditoria externa e transferência de mesa. Os testes de interface usam ambiente DOM simulado. A validação com provedores, webhooks reais e leitura por aplicativo bancário exige ensaio separado.
