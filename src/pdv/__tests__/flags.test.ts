import { describe, expect, it } from 'vitest';
import { isPdvV2Enabled, PDV_V2_CONFIG_KEY, withPdvV2 } from '../flags';
import type { TenantModule } from '../../repositories/tenantModuleRepository';

const pos = (enabled: boolean, config: Record<string, unknown>): TenantModule => ({ key: 'pos', enabled, config });

describe('isPdvV2Enabled', () => {
  it('fica desligado por padrão (sem módulos, sem pos, sem config)', () => {
    expect(isPdvV2Enabled(null)).toBe(false);
    expect(isPdvV2Enabled(undefined)).toBe(false);
    expect(isPdvV2Enabled([])).toBe(false);
    expect(isPdvV2Enabled([{ key: 'delivery', enabled: true, config: { pdv_v2: true } }])).toBe(false);
    expect(isPdvV2Enabled([pos(true, {})])).toBe(false);
  });

  it('exige o módulo pos ligado', () => {
    expect(isPdvV2Enabled([pos(false, { [PDV_V2_CONFIG_KEY]: true })])).toBe(false);
    expect(isPdvV2Enabled([pos(true, { [PDV_V2_CONFIG_KEY]: true })])).toBe(true);
  });

  it('só aceita o booleano true (nada de "true", 1 ou objetos)', () => {
    for (const value of ['true', 1, {}, [], 'yes', null]) {
      expect(isPdvV2Enabled([pos(true, { [PDV_V2_CONFIG_KEY]: value })])).toBe(false);
    }
  });

  it('ignora config malformada', () => {
    expect(isPdvV2Enabled([{ key: 'pos', enabled: true, config: [] as unknown as Record<string, unknown> }])).toBe(false);
    expect(isPdvV2Enabled([{ key: 'pos', enabled: true, config: null as unknown as Record<string, unknown> }])).toBe(false);
  });
});

describe('withPdvV2', () => {
  it('liga e desliga preservando as demais chaves', () => {
    const on = withPdvV2({ other: 1 }, true);
    expect(on).toEqual({ other: 1, pdv_v2: true });
    expect(withPdvV2(on, false)).toEqual({ other: 1 });
  });

  it('não altera o objeto original e tolera config ausente', () => {
    const original = { other: 1 };
    withPdvV2(original, true);
    expect(original).toEqual({ other: 1 });
    expect(withPdvV2(null, true)).toEqual({ pdv_v2: true });
  });
});
