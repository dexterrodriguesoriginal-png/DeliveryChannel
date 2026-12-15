# Codex — PDV v2, Etapa E7: Casca do PDV (rota `/pdv` em tela cheia, PWA, login, pareamento e bloqueio por PIN)

## 0. PRIMEIRO PASSO (obrigatório, antes de qualquer coisa)
```
git fetch origin feat/pdv-v2 && git checkout -B codex/pdv-e7 origin/feat/pdv-v2
```
- Trabalhe SOMENTE no branch `codex/pdv-e7`; abra o PR para `feat/pdv-v2` (NUNCA para `main`, nunca push direto em main/feat, nunca force push).
- Commits pequenos por etapa (manifesto/servidor → casca e estados → login/pareamento → bloqueio por PIN → Wake Lock/tela cheia → testes → docs). Se a cota acabar, o que já foi commitado não se perde.
- Não toque produção nem staging. Não coloque segredos, chaves, tokens ou URLs de banco em nenhum arquivo.
- Leia antes: `docs/pdv/plano_pdv.md` (seções 3, 4.1–4.4, 7.1–7.2 e a linha E7 da tabela de etapas), `src/pdv/README.md`, `src/pdv/device/PdvDeviceApp.tsx` e `pdvDeviceApi.ts` (E4/E5: pareamento por código de 8 letras, token do aparelho, `staff-login` em cliente Supabase com `storageKey` próprio), `src/pdv/flags.ts`/`usePdvV2.ts`, `src/repositories/pdvSaleRepository.ts` (E6), `src/lib/pwa/waiterManifest.ts` e `totemManifest.ts` + `server.ts` (padrão de injeção de manifesto) e `server/pwa/__tests__`.
- Definições VIVAS do staging (lidas hoje, após E6) de TODAS as funções/tabelas que a E7 pode usar ou ajustar: `docs/pdv/codex/E7_live_definitions_staging.sql` (43 funções: `pdv_*`, `_pdv_*`, `staff_*`, `_staff_*`, `kitchen_unlock`, `has_store_permission`, `_store_user_permission`, `_store_role_defaults`, `_tenant_role_of_caller`, `_rate_limit_hit`, `_sha256_hex`, `auth_provision_ticket_issue`, `_auth_provision_ticket_consume`, `pos_sale_v3`; e as tabelas `pdv_devices`, `pdv_registers`, `pdv_pairing_codes`, `pdv_cash_sessions`, `staff_profiles`, `staff_pins`, `store_role_permissions`, `tenant_modules`, `kitchen_devices`). Cada função traz md5 bruto e md5 normalizado (sem \r).
- **Não pare** para pedir definições de funções auxiliares somente leitura (helpers chamados, não alterados): use o arquivo acima ou as migrações do repositório. Só pare se precisar ALTERAR uma função que não está no arquivo; nesse caso, diga exatamente qual.

## 1. Objetivo
Transformar `/pdv` no app próprio do PDV v2, instalável e em tela cheia, que leva o aparelho de "não pareado" até "operador logado, caixa aberto, pronto para vender" — SEM a tela de venda (essa é a E8). O PDV antigo (`PDVModal.tsx`) não muda. Tudo atrás do interruptor `pdv_v2` da loja.

## 2. Escopo
1. **PWA / servidor**: `src/lib/pwa/pdvManifest.ts` (escopo `/pdv/`, `start_url` `/pdv`, `display: "fullscreen"` com `display_override` ["fullscreen","standalone"], nome/cores/ícone da loja quando conhecida, padrão genérico do Delivery Channel quando o aparelho ainda não está pareado). `isPdvRoute` + `injectPdvHead` no `server.ts` seguindo exatamente o padrão garçom/totem (inclusive no modo dev e com `Cache-Control: no-cache`). `/pdv/cliente` fica reservado (E22) — não implemente, só não quebre.
2. **Service worker**: o PDV registra o próprio escopo reaproveitando `registerSw.ts`; cacheia só o shell. Venda NUNCA offline. Sem rede: faixa vermelha "Sem conexão — vendas pausadas".
3. **Máquina de estados da casca** (componente novo, ex.: `src/pdv/shell/PdvShell.tsx` + reducer puro testável): NÃO_PAREADO → PAREADO_SEM_OPERADOR (login usuário+senha via `staff-login`) → SEM_CAIXA (abrir caixa com `pdv_open_cash_session`/`pdv_my_cash_session`; em aparelho sem caixa fixo, escolher caixa como na E5) → PRONTO (placeholder elegante "Tela de venda chega na próxima etapa") → BLOQUEADO (PIN). Também: APARELHO_REVOGADO (token inválido → limpa token e volta ao pareamento), PDV_DESLIGADO (flag off), SEM_PERMISSÃO (sem `pdv_sell`).
4. **Login**: reaproveitar o fluxo atual do `PdvDeviceApp` (cliente Supabase com `storageKey` separado do painel). Trocar de operador exige senha (decisão D2); PIN nunca autentica sozinho.
5. **Bloqueio por PIN**: bloqueio automático por inatividade (padrão 5 min, configurável localmente: 1/5/15/Nunca) e botão "Bloquear". Desbloqueio com PIN do MESMO operador via `staff_verify_pin` (já tem limite de tentativas/bloqueio; veja definição). Sem PIN cadastrado → pede a senha. Erro/limite → mensagens claras em PT-BR. Se precisar de RPC nova ou patch para o desbloqueio, faça migração própria (próximo número livre após `20261208001000`) com rollback — ver seção 3.
6. **Tela cheia e Wake Lock**: `requestFullscreen()` no gesto de login/desbloqueio; Wake Lock (`navigator.wakeLock`) reativado em `visibilitychange`; sem travar orientação; tudo com fallback silencioso quando o navegador não suporta.
7. **Design**: prioridade máxima. Nada cru ou com cara de planilha. Telas modernas, cores/logo da loja, alvos ≥48 px, responsivo (celular ≤700 px, tablet ≤1300 px, desktop), estados de carregamento/erro bonitos, PT-BR.

## 3. Banco (só se for realmente necessário)
Prefira NÃO criar migração. Se criar: padrão E2–E6 (`BEGIN; SET LOCAL lock_timeout='5s'; SET LOCAL search_path=pg_catalog;`, pré-condições `PRECONDITION_FAILED`, `SECURITY DEFINER SET search_path=''`, `REVOKE ALL ... FROM PUBLIC, anon`, GRANT mínimo, rollback em `supabase/rollback/*_down.sql` com recusa se houver dados/alteração posterior, teste PGlite).
**Regra CRLF (obrigatória em qualquer patch guardado de função existente)**: produção pode ter a mesma função com finais de linha \r\n. Compare `md5(replace(pg_get_functiondef(oid), E'\r',''))` com o md5_norm do anexo, aplique o patch sobre o texto normalizado e guarde o texto ORIGINAL exato (com \r) em tabela privada para o rollback restaurar byte a byte.

## 4. Testes (rode só os da sua parte)
- Rota/manifesto/injeção (como `server/pwa/__tests__` e `src/lib/pwa/__tests__/waiterManifest`).
- Reducer da casca (todas as transições, inclusive revogado/flag off/sem permissão/sem rede).
- Bloqueio: temporizador de inatividade, PIN errado, limite, sem PIN → senha.
- Wake Lock/tela cheia com mocks (suportado e não suportado).
- Se houver migração: PGlite próprio + `run_e6_pglite.mjs` e `run_e5_pglite.mjs` continuam verdes.
- `npx tsc --noEmit` sem erros. Testes instáveis conhecidos (não são seus): ClientApp.upsell, TotemSalaoApp.reorder, WaiterApp.v2.

## 5. Entrega
PR `codex/pdv-e7` → `feat/pdv-v2` com: resumo, lista de arquivos, o que foi testado e o que NÃO foi (principalmente instalação real em Android/iOS/Windows, tela cheia e Wake Lock em aparelho físico). Atualize `src/pdv/README.md` e crie `docs/pdv/codex/E7_shell.md`.
