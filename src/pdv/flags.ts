/**
 * PDV v2 — interruptor por loja (etapa E0 do plano em docs/pdv/plano_pdv.md).
 *
 * O PDV novo fica atrás de `tenant_modules.config.pdv_v2 = true` na linha do módulo `pos`.
 * Sem migração: a coluna `config jsonb` já existe e `set_tenant_module` preserva a config
 * quando recebe `{}` (ligar/desligar a ferramenta não apaga o interruptor).
 * Enquanto o interruptor estiver desligado, o PDV antigo (PDVModal) continua exatamente igual.
 */
import type { TenantModule } from '../repositories/tenantModuleRepository';

export const PDV_V2_CONFIG_KEY = 'pdv_v2' as const;

/** true só quando o módulo `pos` está ligado E a config dele tem `pdv_v2: true` (booleano de verdade). */
export function isPdvV2Enabled(modules: readonly TenantModule[] | null | undefined): boolean {
  if (!Array.isArray(modules)) return false;
  const pos = modules.find(module => module?.key === 'pos');
  if (!pos || pos.enabled !== true) return false;
  const config = pos.config;
  if (!config || typeof config !== 'object' || Array.isArray(config)) return false;
  return (config as Record<string, unknown>)[PDV_V2_CONFIG_KEY] === true;
}

/** Config do `pos` com o interruptor aplicado, preservando as demais chaves. */
export function withPdvV2(config: Record<string, unknown> | null | undefined, enabled: boolean): Record<string, unknown> {
  const base = config && typeof config === 'object' && !Array.isArray(config) ? { ...config } : {};
  if (enabled) base[PDV_V2_CONFIG_KEY] = true;
  else delete base[PDV_V2_CONFIG_KEY];
  return base;
}
