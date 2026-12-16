# Codex — PDV v2, Etapa E30b: preparar o PDV novo antes de ligar (loja liberada pela plataforma)

## 0. PRIMEIRO PASSO (obrigatório, antes de qualquer coisa)
```
git fetch origin feat/pdv-v2 && git checkout -B codex/pdv-e30b origin/feat/pdv-v2
```
- Trabalhe SOMENTE no branch codex/pdv-e30b; abra o PR para feat/pdv-v2 (NUNCA main; nunca push direto em main/feat; nunca force push). Não faça merge.
- Etapa PEQUENA. Commits por passo: (1) migração + rollback → (2) testes PGlite → (3) frontend do modo preparo + testes → (4) docs docs/pdv/codex/E30b_setup.md (inclui o roteiro da plataforma para liberar e retirar uma loja).
- Não toque produção nem staging. Nenhum segredo, token, URL de banco ou dado pessoal em arquivo.
- **NUNCA** use _store_tool_enabled(t,'pos'). Toda função nova: SECURITY DEFINER SET search_path='' , REVOKE de PUBLIC/anon/authenticated/service_role, GRANT só ao necessário; auxiliares e funções da plataforma no schema private, sem GRANT.
- **Fonte da verdade do banco vivo:** docs/pdv/codex/E30b_live_definitions_staging.sql — tem o MAPA de quem bloqueia hoje com PDV_V2_DISABLED (preparo × operação), as definições completas, md5/CRLF staging × produção e dados reais. Se precisar de algo que não está lá, PARE e diga o quê.

## 1. Problema
Depois da E30, o dono só ativa o PDV novo com o checklist verde, mas cadastrar caixas, parear aparelho, salvar as regras do caixa, configurar balança e aparência exigem o pdv_v2 JÁ ligado (PDV_V2_DISABLED). Uma loja nova liberada na lista private.pdv_v2_allowlist nunca consegue ficar pronta. E retirar uma loja da lista não desliga o pdv_v2 dela.

## 2. Escopo
1. **Migração** supabase/migrations/20261228000100_pdv_e30b_setup.sql + supabase/rollback/20261228000100_pdv_e30b_setup_down.sql. BEGIN/COMMIT, SET LOCAL lock_timeout='5s', precondição (private.pdv_e31_restore e private.pdv_v2_allowlist existem; nenhum objeto da E30b existe; md5 normalizado de cada função alterada igual ao do arquivo) → senão 'PRECONDITION_FAILED'. Texto original exato em private.pdv_e30b_restore; rollback confere o md5 do texto aplicado, restaura byte a byte, confere a igualdade e faz NOTIFY pgrst.
2. **Gate de preparo:** private._pdv_setup_allowed(t uuid) RETURNS boolean = public._pdv_v2_enabled(t) OR (loja ACTIVE AND módulo pos ligado AND private._pdv_v2_allowlisted(t)). Sem GRANT.
3. **Liberar só o PREPARO** (troca mínima de _pdv_v2_enabled pelo gate de preparo, o resto do corpo idêntico):
   - _pdv_require_manager — no mapa, usada só por caixas e aparelhos; mensagem de recusa passa a ser 'PDV_V2_NOT_RELEASED: o PDV novo ainda não foi liberado para sua loja.' quando a loja não está ligada nem liberada.
   - pdv_redeem_pairing_code — mantenha o contrato sem RAISE (PAIRING_CODE_INVALID) e o contador de tentativas.
   - pdv_get_cash_settings, pdv_save_cash_settings, pdv_get_scale_settings, pdv_save_scale_settings — troque SÓ a chamada de _pdv_e17_require por um auxiliar novo private._pdv_setup_require(t, perm) com a mesma checagem de permissão e o gate de preparo. **NÃO altere _pdv_e17_require** (é usada por histórico, detalhe, caixas ao vivo e conciliação, que continuam exigindo pdv_v2).
   - _pdv_design_require — selling=false usa o gate de preparo; selling=true continua exigindo pdv_v2 ligado.
   - **Continuam exigindo pdv_v2 ligado, sem mudança:** pdv_device_context, pdv_open_cash_session, _pdv_cash_lock e todas as RPCs do aparelho, pos_sale_v3, pdv_display_poll, pdv_pix_ready, pdv_cash_access, relatórios e conciliação.
4. **Retirar da lista com segurança — função da plataforma:** private.pdv_platform_release(p_tenant uuid, p_allowed boolean, p_note text DEFAULT NULL) RETURNS jsonb, sem GRANT (só o dono do banco chama, por SQL da plataforma). true: insere/atualiza a loja na lista (loja precisa existir e estar ACTIVE). false: recusa com CASH_SESSION_OPEN se houver caixa aberto; senão, na mesma transação e com trava da linha pos, remove a loja da lista e remove a chave pdv_v2 do config do pos preservando as demais chaves. Idempotente. Audita com public.log_audit_event ação PDV_V2_RELEASE. Documente o SQL exato no doc.
5. **Frontend — modo preparo:** hoje Equipe (permissões do PDV), Caixas e aparelhos, Regras do caixa, Balança e Aparência do PDV ficam escondidos por usePdvV2. Passe a mostrá-los para dono/gerente também quando a loja está liberada e ainda desligada, lendo enabled/allowlisted de pdv_migration_checklist via um hook pequeno, por exemplo usePdvSetup, com selo "Preparando o PDV novo · ainda desligado" bonito e discreto. O resto do app (Pedidos, CRM, roteamento E30, venda antiga) continua usando usePdvV2 e não muda. O /pdv de um aparelho pareado com a loja ainda desligada mostra uma tela amigável "Aparelho pareado. O PDV novo ainda não foi ativado nesta loja." em vez de erro cru, com botão para tentar de novo. Texto ≥ 14px, claro/escuro, nada com cara de planilha.

## 3. Fora do escopo
Mudar a regra de ativação da E30, painel web para a plataforma gerenciar a lista, liberar a venda antes de ligar, fiscal (E25).

## 4. Testes obrigatórios
- **PGlite** supabase/tests/pdv_setup/run_e30b_pglite.mjs (a bateria passa a ter 34 suítes): loja liberada e desligada consegue cadastrar caixa, gerar e resgatar código de pareamento, vincular aparelho, salvar regras e balança, salvar e publicar aparência, e então o checklist fica verde e pdv_set_v2 liga → loja NÃO liberada recebe PDV_V2_NOT_RELEASED/PAIRING_CODE_INVALID em todas essas → com a loja liberada e desligada continuam recusados: pdv_device_context, abrir caixa, venda pos_sale_v3, histórico/detalhe/conciliação (_pdv_e17_require intacta) e get_pdv_design com selling → pdv_platform_release false recusa com caixa aberto, depois remove da lista e limpa só a chave pdv_v2 preservando as outras, idempotente, audita; true reinsere → authenticated/anon/service_role não executam as funções private → guarda md5 recusa definição alterada (LF e CRLF) → rollback byte-idêntico (md5 e ACL antes = depois) → reaplicar.
- **Vitest:** hook de preparo (ligado, liberado e desligado, não liberado, erro), telas visíveis/escondidas em cada estado, selo, /pdv com PDV_V2_DISABLED mostrando a tela amigável.
- Rode e informe no PR: npx tsc --noEmit, VITE_SUPABASE_URL=https://placeholder.supabase.co VITE_SUPABASE_PUBLISHABLE_KEY=placeholder npm run build, Vitest completo e todas as suítes PGlite.

## 5. PR
Título: "PDV v2 · Etapa E30b — preparar o PDV novo antes de ligar". No corpo: commits, decisões, o que NÃO foi testado (aparelho real, produção) e a ordem do próximo pacote em produção: **E29 → E24 → E30 → E31 → E30b** (produção está em E28).
