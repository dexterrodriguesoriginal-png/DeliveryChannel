# PDV v2 (frente de caixa)

Código do PDV novo. Plano completo, decisões aprovadas e mockups: `docs/pdv/plano_pdv.md`.

- Tudo aqui fica atrás do interruptor por loja `tenant_modules.config.pdv_v2` do módulo `pos` (`flags.ts`).
- O PDV antigo (`src/components/establishment/PDVModal.tsx`) **não é alterado** até a etapa E30 (corte).
- Funcionários (E1) usam `staff_profiles` + Edge Functions `staff-admin` / `staff-login`.
- Caixas e aparelhos (E4): `pdv_registers`, `pdv_devices`, `pdv_pairing_codes` (migration 20261208000200). Painel em
  Configurações → "Caixas e aparelhos" (`components/establishment/pdv`). O aparelho abre `/pdv` (`shell/PdvShell.tsx`),
  digita o código de 8 letras (10 min, uso único, só SHA-256 no banco) e guarda só o próprio token. A casca detecta revogação ao validar o contexto.
- Sessão de caixa (E5): `pdv_cash_sessions` + `pdv_cash_movements` só-anexar (migration 20261208000300). Uma sessão aberta
  por operador e por caixa (índices únicos parciais). `pdv_open_cash_session` cria a sessão + movimento OPENING. Novas colunas
  anuláveis em `orders` (`operator_id`, `register_id`, `cash_session_id`, `pdv_device_id`) para a venda da E6.
- O operador entra no aparelho pelo `staff-login` num cliente Supabase próprio (`storageKey` separado do painel).
- Testes de banco: `supabase/tests/pdv_registers/run_e4_pglite.mjs` e `run_e5_pglite.mjs` (base fiel ao Auth: JWT + ordem do GoTrue).
- Casca (E7) em `shell/`. A retomada exige PIN do mesmo operador ou senha. O bloqueio automático padrão é de 5 minutos.
  A troca exige novo login e mantém o caixa aberto. Consulte [fluxo, instalação e testes](../../docs/pdv/codex/E7_shell.md).

### Venda base (E8)

Na fase `ready`, use a referência ou F9 para adicionar produtos. Aceita `3*SKU` e `0,350*código`.
O pedido fica em memória no `PdvShell` durante o bloqueio. F7 consulta o desconto sem consumir o cupom.
F5 abre o [pagamento da E14](../../docs/pdv/codex/E14_payment.md) com até quatro formas, troco e comprovante de 80 mm. Após concluir, use F8 para imprimir e F2 para iniciar outra venda. Consulte [contratos, atalhos e testes da E8](../../docs/pdv/codex/E8_sale_screen.md).

## E9 · Aparência da venda

A pasta `design/` resolve o modelo Clássico e os ajustes publicados. O shell só consulta a aparência na fase de venda e espera o carrinho ficar vazio antes de trocar a versão. O painel usa as operações administrativas de `pdvDesignApi.ts`. O operador só recebe o publicado.

Consulte [o contrato da E9](../../docs/pdv/codex/E9_design_engine.md) para validação, cache, permissões, testes e reversão.

## E10 · Protetor de tela

Na fase `ready`, o protetor usa a aparência publicada e a mídia pública da loja.
Com o carrinho vazio, entra após a inatividade configurada ou 5 s depois de “Nova venda”.
“Nunca” desliga a inatividade. “Desligado” desliga também o pós-venda.
Consulte [teclas, som, cache e RPCs da E10](../../docs/pdv/codex/E10_screensaver.md).

## E11 · Aparência do PDV

Em **Ferramentas → PDV / Caixa → Aparência do PDV**, o dono ou gerente com `pdv_manage_design` e `pdv_v2` ativo pode simular o Clássico e testar o protetor. Publicar aplica o rascunho. A lista de mídia tem gravação própria e imediata. Consulte o [guia do editor](../../docs/pdv/codex/E11_appearance_editor.md).

## E12 · Ver produtos

F9 abre a grade em **Todos**. As abas acompanham o catálogo automaticamente.
A busca consulta todas as categorias e recupera a aba anterior ao limpar o campo.
Veja [fotos, navegação e limites da grade](../../docs/pdv/codex/E12_product_grid.md).

## E13 · Item atual

Ao bipar, adicionar, editar a quantidade ou selecionar outra linha, confira a foto,
o preço e o subtotal por cinco segundos. Busca e grade manual têm prioridade.
Veja as [regras do painel e da prévia](../../docs/pdv/codex/E13_current_item.md).
