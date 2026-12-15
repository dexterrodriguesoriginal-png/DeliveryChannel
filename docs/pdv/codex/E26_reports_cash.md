# E26 — Relatório de caixa

Em Financeiro → Relatórios → Caixa, use `?report=cash` para compartilhar a seleção. A barra da E23 mantém o período, o caixa, o operador e o turno. Ao alternar com Vendas, a forma de pagamento é convertida entre os códigos das duas fontes.

## Leitura dos números

A função `public.report_cash(uuid,timestamptz,timestamptz,jsonb)` exige usuário autenticado e `view_reports` na loja. O histórico continua disponível com o PDV v2 desligado. O contrato segue `E26_live_definitions_staging.sql`.

- O intervalo inclui o início e exclui o fim, com limite de 366 dias. O gráfico usa America/Sao_Paulo, com pontos nos intervalos com movimento, por hora até dois dias e por dia nos demais períodos. A variação compara o intervalo imediatamente anterior de mesma duração. Base zero gera variação nula.
- A fonte é `private.pdv_settled_movements`. O fundo entra no saldo uma vez. Vendas, suprimentos e ajustes positivos são entradas. Sangrias, devoluções e o módulo dos ajustes negativos são saídas. Dinheiro em gaveta recorta o saldo do período para CASH. Para o esperado completo, consulte a contagem do turno.
- A diferença considera a data do fechamento. Faltas e sobras separam as diferenças líquidas negativas e positivas de cada turno. Um fechamento sem movimento ou abertura no intervalo pode afetar a diferença sem gerar cartão.
- A lista inclui turnos com movimento, iniciados no intervalo ou ainda abertos. O filtro por forma exige movimento correspondente. Os valores movimentados dos cartões seguem os filtros. Fundo, esperado, contado e diferença do cartão e do CSV representam a sessão inteira. A contagem aberta usa `_pdv_cash_expected`. A fechada usa os dados gravados.
- Fechado e Pendente de conciliação selecionam CLOSED, pois a conciliação muda o estado para RECONCILED. O indicador de fechados inclui os conciliados. Os filtros usam o estado atual da sessão.
- O detalhe usa `pdv_cash_session_detail` e requer acesso aos outros caixas. Se indisponível, fica o resumo. Para conciliar, o acesso da E17 deve permitir a operação. Havendo divergência em qualquer forma, registre uma nota de pelo menos três caracteres e confirme o bloqueio do turno.

## Exportação e implantação

O CSV em UTF-8 com BOM usa ponto e vírgula, vírgula decimal e proteção contra fórmulas. Busca até três páginas de 50 por lote e verifica quantidade, saldo e IDs repetidos. As consultas não compartilham um snapshot. A impressão inclui os filtros, os indicadores e gráficos de todo o período e a página de sessões exibida.

Aplicar `supabase/migrations/20261221000100_pdv_e26_report_cash.sql` após E23. Ordem acumulada em produção —

E6 → E9 → E10 → E16 → E17 → E15 → E18 → E21 → E22 → E23 → **E26**.

Para desfazer, executar `supabase/rollback/20261221000100_pdv_e26_report_cash_down.sql` antes de reverter E23. Se houver divergência na definição ou nas permissões da RPC, o rollback aborta. Verificar a divergência antes de prosseguir.

## Verificação local

```sh
node supabase/tests/pdv_reports/run_e26_pglite.mjs
npx vitest run src/components/reports src/components/charts src/repositories/cashReport src/repositories/salesReport
npx tsc --noEmit
VITE_SUPABASE_URL=https://placeholder.supabase.co VITE_SUPABASE_PUBLISHABLE_KEY=placeholder npm run build
```
