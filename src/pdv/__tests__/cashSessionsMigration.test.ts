import { execFileSync } from 'node:child_process';
import { readFileSync } from 'node:fs';
import { describe, expect, it } from 'vitest';

const name = '20261208000300_pdv_e5_cash_sessions';
const sql = readFileSync(`supabase/migrations/${name}.sql`, 'utf8');
const down = readFileSync(`supabase/rollback/${name}_down.sql`, 'utf8');
const code = sql.split('\n').filter(l => !l.trimStart().startsWith('--')).join('\n');

describe('PDV E5 — sessão de caixa', () => {
  it('contratos: transação, PRE, sem redefinir funções, definers com search_path vazio, colunas anuláveis em orders', () => {
    expect(sql.split('\n').find(l => l.trim() && !l.startsWith('--'))).toBe('BEGIN;');
    expect(sql.trimEnd().endsWith('COMMIT;')).toBe(true);
    expect(sql).toContain('PDV E5 PRE');
    expect(code).toContain("SET LOCAL lock_timeout = '5s'");
    expect(code).not.toMatch(/CREATE OR REPLACE FUNCTION/);
    const definers = code.match(/SECURITY DEFINER/g)?.length ?? 0;
    expect(definers).toBe(7);
    expect(code.match(/SECURITY DEFINER SET search_path = ''/g)?.length).toBe(definers);
    expect(code).not.toMatch(/ADD COLUMN \w+ uuid NOT NULL|ADD COLUMN \w+ \w+ DEFAULT/);
    expect(code.match(/NOT VALID/g)?.length).toBe(3);
    expect(code).toMatch(/WHERE status = 'OPEN'[\s\S]*WHERE status = 'OPEN'/);
    expect(code).toMatch(/BEFORE UPDATE OR DELETE ON public\.pdv_cash_movements/);
    expect(code).toMatch(/BEFORE TRUNCATE ON public\.pdv_cash_movements/);
    expect(code).not.toMatch(/GRANT (INSERT|UPDATE|DELETE|ALL)[^;]*TO authenticated/);
    expect(code).not.toMatch(/DELETE FROM/i);
  });

  it('rollback recusa quando há dado de caixa', () => {
    expect(down).toContain('rollback recusado para não apagar dados');
    expect(down).not.toMatch(/DELETE FROM|TRUNCATE|CASCADE/);
  });

  it('PGlite: abrir caixa + OPENING, duplicidades recusadas, movimentos imutáveis, RLS por operador, rollback limpo', () => {
    const out = execFileSync(process.execPath, ['supabase/tests/pdv_registers/run_e5_pglite.mjs'], { encoding: 'utf8', timeout: 170000 });
    expect(out).toMatch(/\n\d+ passed, 0 failed/);
    expect(out).not.toContain('FAIL ');
  }, 200000);
});
