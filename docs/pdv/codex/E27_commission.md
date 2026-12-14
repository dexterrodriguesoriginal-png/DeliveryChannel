# E27 · Comissão da equipe

## Uso

Em **Financeiro & Taxas → Comissões da equipe**, o proprietário seleciona o padrão, uma função ou uma pessoa. Confirme o percentual, a base, a inclusão da entrega e o início da vigência. As datas são inclusivas em America/Sao_Paulo. A vigência mínima começa hoje. Alterações para hoje também afetam as vendas de hoje anteriores à alteração. Para preservar o dia inteiro, escolha amanhã.

O salvamento serializa mudanças da loja com um bloqueio transacional. Para o mesmo alvo, encerra a regra anterior na véspera e respeita o próximo início agendado. Substituir um início de hoje ou futuro recria essa linha. Remover um agendamento não reabre a regra anterior. Confira eventuais intervalos sem regra em **Vigentes e agendadas**. O histórico mostra as últimas 50 regras encerradas.

Em **Financeiro → Relatórios → Comissão** (`?report=commission`), proprietário e gerente podem consultar até 366 dias. Os filtros da URL incluem funcionário, função, canal e caixa. A impressão traz indicadores do período e os cartões e gráficos da página atual. O CSV percorre todas as páginas, em lotes de 50. O detalhe e seu CSV mostram todos os lançamentos da pessoa no período, inclusive de outros canais e caixas, conforme a assinatura de cinco parâmetros de `report_commission_detail`.

## Conferência

- A data da venda define a regra. A pessoa tem prioridade sobre a função atual de tenant_users, que tem prioridade sobre o padrão. Mudanças de função podem alterar consultas históricas. Não há fechamento de folha. Sem regra, a comissão é zero.
- A venda válida segue report_sales. O operador prevalece sobre o garçom. Vendas sem atribuição aparecem separadamente pelo líquido sem entrega.
- Líquido usa total_amount menos delivery_fee. Bruto usa subtotal. A opção de entrega soma delivery_fee uma vez. Cada lançamento arredonda a comissão para centavos.
- Devoluções e trocas usam o total devolvido no período da devolução e o percentual da venda original. O abatimento aparece positivo em returns_commission e negativo no detalhe. A comissão líquida pode ser negativa.
- Com regras líquidas sem entrega, base mais vendas sem funcionário equivale a revenue da E23 menos entregas e devoluções atribuídas. Quando todas as devoluções têm funcionário, isso equivale a net_revenue menos entregas. Não desconte devoluções duas vezes.

## Implantação e reversão

Ordem acumulada em produção — E6 → E9 → E10 → E16 → E17 → E15 → E18 → E21 → E22 → E23 → E26 → **E27**.

Aplicar `supabase/migrations/20261222000100_pdv_e27_commission.sql` após E26. A tabela usa RLS sem políticas e sem acesso direto dos papéis da API. As três RPCs de configuração exigem view_finances. As duas de consulta exigem view_reports. A função privada e27_lines compartilha a apuração entre as duas consultas. Nenhuma função existente é substituída.

Para reverter, interrompa as gravações e use `supabase/rollback/20261222000100_pdv_e27_commission_down.sql`. A reversão confere definição e ACL das seis funções e recusa qualquer regra, inclusive encerrada. Em caso de divergência, investigue antes de prosseguir.

Se houver regras, um administrador autorizado pode exportar manualmente em psql, em diretório protegido fora do repositório, com o comando abaixo.

```sql
\copy (SELECT * FROM public.commission_rules ORDER BY tenant_id, valid_from, id) TO 'commission_rules.csv' WITH (FORMAT csv, HEADER true)
```

Confira contagem e restauração em ambiente isolado. Proteja os identificadores internos e mantenha a cópia conforme a política da loja. A exportação por si só não libera o rollback. A remoção dos dados exige decisão e procedimento separados com autorização do proprietário.

## Verificação local

`node supabase/tests/pdv_reports/run_e27_pglite.mjs` usa as definições registradas em E27_live_definitions_staging.sql. Execute também `npx vitest run src/components/reports src/repositories/commission.test.ts`, `npx tsc --noEmit` e o build com a configuração pública de teste.
