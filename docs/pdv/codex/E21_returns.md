# E21 · Devolução e troca no PDV v2

## Operação

1. Abra o caixa e conclua ou descarte a venda em andamento. Pressione **F6** ou toque em **Devolução** no menu. Digite o número exato do pedido ou leia o cupom com leitor ou câmera.
2. Confira loja, data, operador e venda. Escolha as quantidades, com até três casas decimais, ou toque em **Devolver tudo**. Marque **Avariado** quando o item não puder voltar à venda.
3. Indique o motivo. Para **Outro**, escreva uma breve descrição. Para **Troca**, conclua a devolução e registre a nova venda normalmente. Não há vale-troca ou crédito em loja nesta etapa.
4. Confira o reembolso por forma. O sistema limita cada valor ao saldo pago naquela forma. Se faltar dinheiro, faça um suprimento ou redistribua entre formas com saldo. Para PIX, cartão e demais formas não monetárias, efetue o estorno manual na maquininha ou banco e confira. O PDV só grava o lançamento.
5. Confirme ou peça a outro gerente que informe usuário e PIN. Confira e imprima o comprovante de 80 mm. Para reimprimir, abra F6 no mesmo turno. Se a rede falhar, repita a confirmação no diálogo aberto para reutilizar a chave. Antes de iniciar outra operação, confira os comprovantes do turno.

O painel do dono mostra vendas brutas e devoluções separadamente. O detalhe do turno que reembolsou contém itens, motivo, aprovador e valores por forma. O resumo cego do operador permanece inalterado.

## Regras do servidor

- As três RPCs exigem aparelho válido, PDV v2 ativo, sessão aberta e `pdv_sell`. A busca aceita venda paga de qualquer turno da mesma loja com origem `pos`, sessão de origem, sem entrega, não cancelada. O prazo padrão é de 30 dias a partir da venda. Configure um inteiro de 0 a 99999 em `tenant_modules.config.pdv_return_days` no módulo da loja. O limite usa tempo corrido.
- A tela de equipe lista as permissões por **papel** a partir dos padrões do dono. `pdv_return` vem habilitada para OWNER e MANAGER. Quem a possui aprova a própria operação, com `self_authorized` e identificação. Para os demais, outra pessoa com `pdv_approve` concede aprovação RETURN por 60 segundos, vinculada à sessão, solicitante e total. O servidor consome uma única vez. Uma negativa na validação do token devolve erro estruturado para preservar a auditoria em `pdv_approvals`.
- `pdv_find_sale_for_return` calcula o saldo por item e forma. `pdv_create_return` serializa a chave e trava o pedido. Repetir o conteúdo com a mesma chave e sessão recupera o comprovante. Alterar o conteúdo gera `IDEMPOTENCY_CONFLICT`. `pdv_list_returns` limita a reimpressão ao turno atual.
- O cálculo respeita o preço efetivo e a parcela de cupom já gravada quando a soma fecha com o pedido. Para linhas sem rateio consistente, usa diferenças de subtotais acumulados proporcionais ao total cobrado. Cada parcial usa a diferença entre os valores acumulados arredondados antes e depois. Assim a última fração absorve os centavos. O cupom permanece consumido.
- Cada REFUND positivo reduz o esperado da forma na sessão atual. Dinheiro é limitado ao esperado em caixa. A venda continua no turno original. O cliente perde o valor reembolsado do LTV e uma unidade em total_orders somente ao devolver a última quantidade. Para comissão futura, vincule os itens devolvidos à venda e ao seu vendedor, distinguindo o operador que processou a devolução.
- Cada linha vendável soma quantidade ao produto e grava CUSTOMER_RETURN. Avaria grava DAMAGE com motivo e saldo inalterado. Ambos gravam o pedido e referenciam a devolução. A busca do lote usa VENDA do mesmo produto e loja, por order_id ou reference_id legado. Um único lote identificado é copiado. Sem lote inequívoco, a devolução normal usa NULL e a avaria com controle de lote gera RETURN_LOT_REQUIRED. Remova a linha bloqueada antes de confirmar as demais. Combos, carrossel, ofertas e itens sem produto identificável ficam bloqueados.
- Após uma devolução, o gatilho de pedidos recusa cancelamento integral ou marcação como REFUNDED para impedir reposição ou abatimento duplo. Use F6 para devolver o saldo. O caminho de cancelamento PIX pendente e as funções de reposição integral foram preservados.

## Implantação e reversão

Aplique `20261218000100_pdv_e21_returns.sql` após o pacote até E18. A migração valida as duas CHECKs e o MD5 sem CR das quatro funções alteradas. Em caso de PRECONDITION_FAILED, compare com as definições vivas antes de prosseguir. O backup privado preserva os bytes originais e CREATE OR REPLACE mantém as ACLs.

O arquivo `supabase/rollback/20261218000100_pdv_e21_returns_down.sql` é para reversão antes do uso. Divergência nas funções ou CHECKs guardadas, permissão personalizada, aprovação RETURN inclusive negada ou devolução registrada impedem a reversão. Preserve a auditoria e faça correção progressiva nesses casos.

Execute `node supabase/tests/pdv_returns/run_e21_pglite.mjs` localmente. O teste dispara solicitações concorrentes em PGlite, que serializa uma conexão. A disputa entre conexões independentes requer validação em PostgreSQL separado.
