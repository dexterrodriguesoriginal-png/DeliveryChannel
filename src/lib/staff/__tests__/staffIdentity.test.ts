import { readFileSync } from 'node:fs';
import { describe, expect, it } from 'vitest';
import {
  cleanStaffPhone, generateStaffPassword, isAcceptableStaffPin, isAssignableStaffRole, isStaffSyntheticEmail,
  isValidStaffLoginPassword, isValidStaffPassword, isValidStaffUsername, normalizeStaffUsername, staffSyntheticEmail,
} from '../staffIdentity';

describe('staffIdentity', () => {
  it('normaliza usuário', () => {
    expect(normalizeStaffUsername('  Marina Souza ')).toBe('marinasouza');
    expect(normalizeStaffUsername('Caixa.01-Tarde!')).toBe('caixa.01-tarde');
    expect(normalizeStaffUsername('._joão')).toBe('joao');
    expect(normalizeStaffUsername(null)).toBe('');
    expect(normalizeStaffUsername('a'.repeat(50))).toHaveLength(32);
  });
  it('valida usuário igual ao banco', () => {
    expect(isValidStaffUsername('marina')).toBe(true);
    expect(isValidStaffUsername('caixa.01')).toBe(true);
    expect(isValidStaffUsername('ma')).toBe(false);
    expect(isValidStaffUsername('.marina')).toBe(false);
    expect(isValidStaffUsername('Marina')).toBe(false);
  });
  it('senha: cadastro 8+, login 6+ (garçons antigos)', () => {
    expect(isValidStaffPassword('12345678')).toBe(true);
    expect(isValidStaffPassword('1234567')).toBe(false);
    expect(isValidStaffLoginPassword('123456')).toBe(true);
    expect(isValidStaffLoginPassword('12345')).toBe(false);
    expect(isValidStaffPassword('x'.repeat(73))).toBe(false);
  });
  it('e-mail sintético nunca exibido', () => {
    expect(staffSyntheticEmail('Marina', 'Adega-Ze')).toBe('marina.adega-ze@staff.deliverychannel.local');
    expect(isStaffSyntheticEmail('marina.adega-ze@staff.deliverychannel.local')).toBe(true);
    expect(isStaffSyntheticEmail('marina@gmail.com')).toBe(false);
  });
  it('telefone opcional', () => {
    expect(cleanStaffPhone('')).toBeNull();
    expect(cleanStaffPhone('(11) 98888-7777')).toBe('11988887777');
    expect(cleanStaffPhone('123')).toBe(false);
  });
  it('PIN igual à regra do banco', () => {
    for (const pin of ['2580', '1357', '864201', '0101']) expect(isAcceptableStaffPin(pin)).toBe(true);
    for (const pin of ['1234', '1111', '123', '9876', '456789', 'abcd', '1234567', 1234]) expect(isAcceptableStaffPin(pin)).toBe(false);
  });
  it('funções atribuíveis', () => {
    expect(isAssignableStaffRole('CASHIER')).toBe(true);
    expect(isAssignableStaffRole('OWNER')).toBe(false);
    expect(isAssignableStaffRole('WAITER')).toBe(false);
  });
  it('gera senha legível com tamanho mínimo', () => {
    let i = 0;
    const pwd = generateStaffPassword(max => (i++ * 7) % max, 4);
    expect(pwd).toHaveLength(8);
    expect(pwd).not.toMatch(/[0O1lI]/);
  });
  it('cópia das Edge Functions é idêntica', () => {
    expect(readFileSync('supabase/functions/_shared/staffIdentity.ts', 'utf8')).toBe(readFileSync('src/lib/staff/staffIdentity.ts', 'utf8'));
  });
});
