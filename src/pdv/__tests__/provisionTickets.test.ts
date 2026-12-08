import { execFileSync } from 'node:child_process';
import { readFileSync } from 'node:fs';
import { describe, expect, it } from 'vitest';

const name = '20261208000150_auth_provision_tickets';
const sql = readFileSync(`supabase/migrations/${name}.sql`, 'utf8');
const down = readFileSync(`supabase/rollback/${name}_down.sql`, 'utf8');
const staffAdmin = readFileSync('supabase/functions/staff-admin/handler.ts', 'utf8');
const waiterAdmin = readFileSync('supabase/functions/waiter-admin/handler.ts', 'utf8');

describe('PDV E1b — tíquete de provisão (ordem real do GoTrue)', () => {
  it('contratos: transação, PRE, definers com search_path vazio, patch fechado, sem apagar usuários', () => {
    expect(sql.split('\n').find(l => l.trim() && !l.startsWith('--'))).toBe('BEGIN;');
    expect(sql.trimEnd().endsWith('COMMIT;')).toBe(true);
    expect(sql).toContain('PDV E1B PRE');
    const code = sql.split('\n').filter(l => !l.trimStart().startsWith('--')).join('\n');
    const definers = code.match(/SECURITY DEFINER/g)?.length ?? 0;
    expect(definers).toBe(2);
    expect(code.match(/SECURITY DEFINER SET search_path = ''/g)?.length).toBe(definers);
    expect(sql).toContain('REVOKE ALL ON TABLE public.auth_provision_tickets FROM PUBLIC, anon, authenticated, service_role');
    expect(sql).not.toMatch(/GRANT EXECUTE ON FUNCTION[^;]*\b(anon|authenticated)\b/);
    expect(sql).not.toMatch(/DELETE FROM (auth\.users|public\.users)/i);
    expect(down).not.toMatch(/DELETE FROM|CASCADE/);
    expect(down).toContain('_pdv_e1b_legal_restore');
  });

  it('Edge Functions emitem o tíquete antes de criar a conta e o mandam em user_metadata', () => {
    for (const src of [staffAdmin, waiterAdmin]) {
      const issue = src.indexOf("rpc('auth_provision_ticket_issue'");
      const create = src.indexOf('auth.admin.createUser(');
      expect(issue).toBeGreaterThan(0);
      expect(create).toBeGreaterThan(issue);
      expect(src.slice(create, create + 400)).toContain('provision_ticket');
    }
  });

  it('PGlite: tíquete válido/expirado/usado/loja errada, cadastro público exige termos, rollback byte a byte', () => {
    const out = execFileSync(process.execPath, ['supabase/tests/pdv_staff/run_tickets_pglite.mjs'], { encoding: 'utf8', timeout: 150000 });
    expect(out).toMatch(/\n\d+ passed, 0 failed/);
    expect(out).not.toContain('FAIL ');
  }, 180000);
});
