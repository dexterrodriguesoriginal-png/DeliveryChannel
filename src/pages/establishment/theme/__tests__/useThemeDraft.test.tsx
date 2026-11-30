// @vitest-environment happy-dom
import { act, cleanup, renderHook } from '@testing-library/react';
import { afterEach, describe, expect, it } from 'vitest';
import { systemBarsFromTokens } from '../../../../lib/pwa/systemBars';
import { useThemeDraft } from '../useThemeDraft';
import { TEMPLATES } from '../../../../lib/theme/templates';
import { DEFAULT_DELIVERY_CHANNEL_THEME } from '../../../../lib/theme/themeEngine';
afterEach(() => { cleanup(); localStorage.removeItem('deliverychannel_theme_draft_loja-a'); localStorage.removeItem('deliverychannel_theme_draft_loja-b'); });
const legacy = {
  ...DEFAULT_DELIVERY_CHANNEL_THEME,
  storeName: 'Minha loja',
  tagline: 'Meu slogan',
  logoUrl: '/logo.png',
  bannerUrl: '/capa.png',
};
describe('rascunho do tema', () => {
  it('restaura alterações por loja e limpa ao cancelar, desfazer ou salvar', () => {
    const key = 'deliverychannel_theme_draft_loja-a';
    const first = renderHook(() => useThemeDraft(legacy, 'loja-a'));
    act(() => first.result.current.setDraftTheme(prev => ({ ...prev, tagline: 'Rascunho' })));
    expect(localStorage.getItem(key)).toBeTruthy();
    first.unmount();
    const other = renderHook(() => useThemeDraft(legacy, 'loja-b'));
    expect(other.result.current.isDirty).toBe(false);
    other.unmount();
    const restored = renderHook(() => useThemeDraft(legacy, 'loja-a'));
    expect(restored.result.current.draftTheme.tagline).toBe('Rascunho');
    expect(restored.result.current.isDirty).toBe(true);
    act(() => restored.result.current.undo());
    expect(localStorage.getItem(key)).toBeNull();
    act(() => restored.result.current.setDraftTheme(prev => ({ ...prev, tagline: 'Cancelar' })));
    act(() => restored.result.current.cancel());
    expect(localStorage.getItem(key)).toBeNull();
    act(() => restored.result.current.setDraftTheme(prev => ({ ...prev, tagline: 'Salvar' })));
    const saved = restored.result.current.draftTheme;
    act(() => restored.result.current.markSaved(saved, saved));
    expect(localStorage.getItem(key)).toBeNull();
    restored.unmount();
    const reopened = renderHook(() => useThemeDraft(saved, 'loja-a'));
    expect(reopened.result.current.isDirty).toBe(false);
    expect(reopened.result.current.draftTheme).toEqual(saved);
  });
  it('preserva o rascunho e a chave da mesma loja após refetch do tema salvo', () => {
    const key = 'deliverychannel_theme_draft_loja-a';
    const { result, rerender } = renderHook(({ saved }) => useThemeDraft(saved, 'loja-a'), {
      initialProps: { saved: legacy },
    });
    act(() => result.current.setDraftTheme(prev => ({ ...prev, tagline: 'Edição local' })));
    const dirty = result.current.draftTheme;
    const refreshed = { ...legacy, storeName: 'Nome atualizado no servidor' };
    rerender({ saved: refreshed });
    expect(result.current.draftTheme).toEqual(dirty);
    expect(result.current.isDirty).toBe(true);
    expect(JSON.parse(localStorage.getItem(key)!)).toMatchObject({ saved: refreshed, draft: dirty });
    act(() => result.current.cancel());
    expect(result.current.draftTheme).toEqual(refreshed);
    expect(localStorage.getItem(key)).toBeNull();
  });
  it('não restaura rascunho baseado em versão anterior do tema salvo', () => {
    const first = renderHook(() => useThemeDraft(legacy, 'loja-a'));
    act(() => first.result.current.setDraftTheme(prev => ({ ...prev, tagline: 'Antigo' })));
    first.unmount();
    const saved = { ...legacy, tagline: 'Novo salvo' };
    const reopened = renderHook(() => useThemeDraft(saved, 'loja-a'));
    expect(reopened.result.current.draftTheme).toEqual(saved);
    expect(reopened.result.current.isDirty).toBe(false);
  });
  it('abre temas antigos sem alterações e aplica o catálogo preservando identidade', () => {
    const { result } = renderHook(() => useThemeDraft(legacy));
    expect(result.current.isDirty).toBe(false);
    act(() => result.current.applyTemplate(TEMPLATES[12]));
    expect(result.current.isDirty).toBe(true);
    expect(result.current.draftTokens.meta?.templateId).toBe(TEMPLATES[12].id);
    for (const key of ['storeName', 'tagline', 'logoUrl', 'bannerUrl'] as const)
      expect(result.current.draftTheme[key]).toBe(legacy[key]);
    expect(result.current.draftTokens.layout).toEqual(TEMPLATES[12].tokens.layout);
    act(() => result.current.undo());
    expect(result.current.draftTheme).toEqual(legacy);
    expect(result.current.isDirty).toBe(false);
  });
  it.each([{status: false, nav: false}, {status: true, nav: false}, {status: false, nav: true}])('respeita proteção independente %j', enabled => {
    const { result } = renderHook(() => useThemeDraft(legacy));
    const old = systemBarsFromTokens(result.current.draftTokens);
    const template = TEMPLATES[12];
    const incoming = systemBarsFromTokens(template.tokens);
    act(() => result.current.applyTemplate(template, enabled));
    const bars = systemBarsFromTokens(result.current.draftTokens);
    expect(bars.status).toBe(enabled.status ? incoming.status : old.status);
    expect(bars.nav).toBe(enabled.nav ? incoming.nav : old.nav);
    expect(result.current.draftTokens.palette).toEqual(template.tokens.palette);
  });
  it('personalizar não modifica o catálogo; cancelar restaura o salvo', () => {
    const before = JSON.stringify(TEMPLATES[0]);
    const { result } = renderHook(() => useThemeDraft(legacy));
    act(() => result.current.applyTemplate(TEMPLATES[0]));
    act(() =>
      result.current.updateTokens((t) => ({ ...t, palette: { ...t.palette, primary: '#123456' } }))
    );
    expect(JSON.stringify(TEMPLATES[0])).toBe(before);
    act(() => result.current.cancel());
    expect(result.current.draftTheme).toEqual(legacy);
    expect(result.current.canUndo).toBe(false);
  });
  it('salvar atualiza a base usada para cancelar alterações posteriores', () => {
    const { result } = renderHook(() => useThemeDraft(legacy));
    act(() => result.current.applyTemplate(TEMPLATES[0]));
    const saved = result.current.draftTheme;
    act(() => result.current.markSaved(saved, saved));
    expect(result.current.isDirty).toBe(false);
    act(() => result.current.applyTemplate(TEMPLATES[1]));
    act(() => result.current.cancel());
    expect(result.current.draftTheme).toEqual(saved);
  });
});
