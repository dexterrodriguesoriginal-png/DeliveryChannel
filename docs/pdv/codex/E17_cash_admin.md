# E17 · Gestão de caixas

Em **Configurações**, com o PDV v2 ativo, a gestão aparece junto de **Caixas e aparelhos**. A RPC `pdv_cash_access` consulta as permissões efetivas de quem está conectado. Donos e gerentes têm as duas por padrão. As RPCs conferem o acesso de novo a cada chamada.

## Conferência do turno

- **Ao vivo** requer `pdv_view_other_registers`. O cartão separa vendas do saldo em dinheiro. O saldo inclui fundo, entradas e saídas conforme a E16. O canal acompanha sessões e movimentos da loja com RLS, agrupa eventos por 350 ms e consulta novamente a cada 30 s, inclusive durante a reconexão.
- **Histórico** começa pelos últimos sete dias de abertura, em São Paulo. Os extremos são inclusivos, com até 92 dias. A lista inicial reúne fechados e conciliados. Use a situação Aberto para consultar turnos em andamento. A paginação usa o instante de abertura original, sem perder a precisão do PostgreSQL. Empates ficam na mesma página.
- **Detalhe** reúne contado, esperado e diferença por forma, observação, vendas, movimentos e decisões de aprovação. Escolha 80 mm ou A4, selecione o papel correspondente no navegador e imprima ou salve como PDF.
- **Conciliar** exige `pdv_reconcile` e um turno fechado. Explique qualquer diferença por forma com pelo menos três caracteres, mesmo se a diferença geral for zero. A confirmação trava a sessão. Só o dono pode conciliar o próprio turno. A coluna `reconcile_note` guarda até 1.000 caracteres ao lado de quem conciliou e quando. Como o evento é único e definitivo, uma única atualização sob bloqueio de linha preserva o registro completo. O gatilho recusa alterações posteriores.
- **Regras do caixa** exige também `pdv_reconcile`. A máscara usa centavos. Cada limite aceita de R$ 0,00 a R$ 100.000,00. A autorização é exigida acima do limite. As mudanças entram nas próximas consultas da E16 e preservam as demais opções da loja.

## Banco e reversão

A migração `20261215000100_pdv_e17_cash_reconcile.sql` compara o MD5 da função de padrões sem CR e o CHECK completo com o anexo E17. O original permanece intacto em `private.pdv_e17_restore`. A política de cada tabela passa pela função de acesso porque a função interna de permissões tem execução restrita. O operador sem acesso de gestão continua usando as RPCs do aparelho.

O script correspondente em `supabase/rollback` restaura as expressões anteriores das políticas, o CHECK e a função original. Retira da publicação apenas as tabelas incluídas nesta etapa. Recusa a reversão diante de sessão conciliada, nota persistida, permissão explícita de conciliação ou divergência nos objetos monitorados. Nesse caso, preserve a auditoria e planeje uma migração corretiva.

## Verificação local

- `npx tsc --noEmit`
- `npx vitest run CashAdmin PdvRegistersPanel`
- `for f in supabase/tests/*/run*.mjs; do node "$f" || exit 1; done`

A suíte da E17 usa o bootstrap da E16 com uma tabela já publicada para verificar a reversão seletiva. A sessão fechada do dono é preparada diretamente na base descartável porque o dono do bootstrap não tem perfil de operador ativo. O fechamento do caixa e o do gerente usam a RPC real.
