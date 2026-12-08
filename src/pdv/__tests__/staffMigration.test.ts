import { execFileSync } from 'node:child_process';
import { readFileSync } from 'node:fs';
import { describe, expect, it } from 'vitest';

const name = '20261208000100_pdv_e1_staff_profiles';
const sql = readFileSync(`supabase/migrations/${name}.sql`, 'utf8');
const down = readFileSync(`supabase/rollback/${name}_down.sql`, 'utf8');

describe('PDV E1 — migração de funcionários', () => {
  it('contratos: transação, PRE, SECURITY DEFINER com search_path vazio, sem escrita direta, sem apagar usuários', () => {
    expect(sql.split('\n').find(l => l.trim() && !l.startsWith('--'))).toBe('BEGIN;');
    expect(sql.trimEnd().endsWith('COMMIT;')).toBe(true);
    expect(sql).toContain('PDV E1 PRE');
    const code = sql.split('\n').filter(l => !l.trimStart().startsWith('--')).join('\n');
    const definers = code.match(/SECURITY DEFINER/g)?.length ?? 0;
    expect(definers).toBeGreaterThanOrEqual(15);
    expect(code.match(/SECURITY DEFINER SET search_path = ''/g)?.length).toBe(definers);
    expect(sql).toContain('REVOKE ALL ON public.staff_pins FROM PUBLIC, anon, authenticated');
    expect(sql).not.toMatch(/GRANT [^;]*ON public\.staff_pins/);
    expect(sql).not.toMatch(/GRANT (INSERT|UPDATE|DELETE|ALL)[^;]*staff_profiles/);
    expect(sql).not.toMatch(/GRANT EXECUTE ON FUNCTION[^;]*\banon\b/);
    expect(sql).not.toMatch(/DELETE FROM (auth\.users|public\.users)/i);
    expect(sql).toContain("extensions.gen_salt('bf', 8)");
    expect(down).not.toMatch(/DELETE FROM|CASCADE/);
    expect(down).toContain('DROP TABLE IF EXISTS public.staff_profiles');
  });

  it('PGlite: 75 verificações (provisão, RLS, PIN com bloqueio, login, termos, rollback)', () => {
    const out = execFileSync(process.execPath, ['supabase/tests/pdv_staff/run_pglite.mjs'], { encoding: 'utf8', timeout: 150000 });
    expect(out).toMatch(/\n\d+ passed, 0 failed/);
    expect(out).not.toContain('FAIL ');
  }, 180000);
});
