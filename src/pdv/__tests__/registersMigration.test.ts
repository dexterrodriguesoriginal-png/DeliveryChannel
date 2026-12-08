import { execFileSync } from 'node:child_process';
import { readFileSync } from 'node:fs';
import { describe, expect, it } from 'vitest';

const name = '20261208000200_pdv_e4_registers_devices';
const sql = readFileSync(`supabase/migrations/${name}.sql`, 'utf8');
const down = readFileSync(`supabase/rollback/${name}_down.sql`, 'utf8');
const code = sql.split('\n').filter(l => !l.trimStart().startsWith('--')).join('\n');

describe('PDV E4 — caixas, aparelhos e pareamento', () => {
  it('contratos: transação, PRE contra funções vivas, definers com search_path vazio, nada apaga', () => {
    expect(sql.split('\n').find(l => l.trim() && !l.startsWith('--'))).toBe('BEGIN;');
    expect(sql.trimEnd().endsWith('COMMIT;')).toBe(true);
    expect(sql).toContain('PDV E4 PRE');
    expect(code).not.toMatch(/CREATE OR REPLACE FUNCTION/);
    const definers = code.match(/SECURITY DEFINER/g)?.length ?? 0;
    expect(definers).toBe(15);
    expect(code.match(/SECURITY DEFINER SET search_path = ''/g)?.length).toBe(definers);
    expect(code).not.toMatch(/DELETE FROM/i);
    expect(code).toContain('REVOKE ALL ON TABLE public.pdv_registers, public.pdv_devices, public.pdv_pairing_codes FROM PUBLIC, anon, authenticated');
    expect(down).not.toMatch(/DELETE FROM|CASCADE/);
  });

  it('pareamento anônimo não usa RAISE depois do contador de tentativas', () => {
    const fn = code.slice(code.indexOf('CREATE FUNCTION public.pdv_redeem_pairing_code'), code.indexOf('CREATE FUNCTION public.pdv_device_context'));
    const afterHit = fn.slice(fn.indexOf('_rate_limit_hit'));
    expect(afterHit).not.toMatch(/RAISE/);
  });

  it('PGlite: código expira/uso único, só hash, revogado não entra, limite por IP persiste, rollback limpo', () => {
    const out = execFileSync(process.execPath, ['supabase/tests/pdv_registers/run_e4_pglite.mjs'], { encoding: 'utf8', timeout: 150000 });
    expect(out).toMatch(/\n\d+ passed, 0 failed/);
    expect(out).not.toContain('FAIL ');
  }, 180000);
});
