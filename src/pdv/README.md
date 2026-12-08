# PDV v2 (frente de caixa)

Código do PDV novo. Plano completo, decisões aprovadas e mockups: `docs/pdv/plano_pdv.md`.

- Tudo aqui fica atrás do interruptor por loja `tenant_modules.config.pdv_v2` do módulo `pos` (`flags.ts`).
- O PDV antigo (`src/components/establishment/PDVModal.tsx`) **não é alterado** até a etapa E30 (corte).
- Funcionários (E1) usam `staff_profiles` + Edge Functions `staff-admin` / `staff-login`.
