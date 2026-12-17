# E30b · Preparar o PDV novo antes da ativação

A plataforma libera o preparo. Só o dono da loja ativa o PDV novo pelo fluxo da E30, depois de concluir os itens obrigatórios. Enquanto estiver desligado, a venda antiga continua disponível. Parear um aparelho não autoriza operar o caixa.

## Roteiro da plataforma

Use uma sessão SQL do proprietário do banco. Os exemplos usam a variável de sessão do cliente psql `tenant`. Informe o UUID da loja no prompt e confira a identificação antes de alterar a lista. Não inclua dados pessoais na nota.

```sql
\prompt 'UUID da loja: ' tenant
SELECT t.id, t.slug, t.status, m.enabled AS pos_ligado,
       private._pdv_v2_allowlisted(t.id) AS liberada,
       public._pdv_v2_enabled(t.id) AS ligado,
       EXISTS (SELECT FROM public.pdv_cash_sessions s
               WHERE s.tenant_id=t.id AND s.status='OPEN') AS caixa_aberto
FROM public.tenants t
LEFT JOIN public.tenant_modules m ON m.tenant_id=t.id AND m.module_key='pos'
WHERE t.id=:'tenant'::uuid;
```

### Liberar

```sql
SELECT private.pdv_platform_release(:'tenant'::uuid, true, 'Preparo do PDV novo');
```

A loja precisa estar ativa. A função inclui a loja ou atualiza a nota. Ela preserva o estado de ativação. Para preparar, mantenha o módulo pos ligado e recarregue o painel.

1. Em Equipe, confira operadores e permissões de venda. O dono pode ajustar as permissões.
2. Em Caixas e aparelhos, cadastre um caixa ativo, gere um código e pareie o aparelho em /pdv. Vincule-o ao caixa.
3. Salve as regras de caixa. Configure a balança se houver venda por peso. Salve e publique a aparência.
4. Confira o checklist com o dono. Caixa ativo, aparelho vinculado, operador habilitado e regras salvas são obrigatórios. O dono pode então ligar o PDV novo. No aparelho, escolha **Tentar de novo**.

Durante o preparo, dono e gerente veem o selo **Preparando o PDV novo · ainda desligado**. Cada ação mantém suas permissões. Abertura, venda, leitura da aparência para venda, histórico e conciliação continuam bloqueados.

### Retirar

Combine a interrupção de novas aberturas com a loja e conclua os fechamentos antes da retirada. A abertura existente não usa a trava de pos. Aguarde também as aberturas em andamento.

```sql
SELECT private.pdv_platform_release(:'tenant'::uuid, false);
```

Se ocorrer `CASH_SESSION_OPEN`, a transação preserva lista e configuração. Feche os caixas pelo fluxo normal e repita. A função trava a linha pos como na E30 e remove a liberação e a chave `pdv_v2` na mesma transação. Confira os dois valores falsos no resultado e repita a consulta inicial. As demais chaves, os cadastros e os vínculos permanecem. Para voltar a preparar, repita a liberação. A reativação continua a cargo do dono.

Chamadas bem-sucedidas registram `PDV_V2_RELEASE`, inclusive repetições que mantêm o mesmo estado. Não edite a lista diretamente. Os papéis de API não têm acesso às funções privadas.

## Publicação e reversão

A partir da E28, a ordem é **E29 → E24 → E30 → E31 → E30b**. Aplique `supabase/migrations/20261228000100_pdv_e30b_setup.sql` antes do frontend. Se houver `PRECONDITION_FAILED`, confira os pré-requisitos e compare as definições com `E30b_live_definitions_staging.sql` antes de prosseguir.

Para reverter, volte o frontend e execute `supabase/rollback/20261228000100_pdv_e30b_setup_down.sql`. A reversão valida os hashes e recupera as sete definições originais, incluindo finais de linha. Ela preserva os dados preparados e as decisões de liberação e ativação. Se precisar retirar uma loja, faça isso antes da reversão.

Teste local com `node supabase/tests/pdv_setup/run_e30b_pglite.mjs`.
