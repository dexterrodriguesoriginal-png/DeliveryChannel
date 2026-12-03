// @vitest-environment happy-dom
import React from 'react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { cleanup, fireEvent, render, waitFor } from '@testing-library/react';
import { LogoIconFramer, iconFrameGeometry } from '../../../../components/establishment/theme/LogoIconFramer';
import { IdentityTab } from '../tabs/IdentityTab';
import { ThemeEditorContext } from '../ThemeEditorContext';
import { useThemeDraft } from '../useThemeDraft';
import { useThemeControls } from '../useThemeControls';
import { DEFAULT_DELIVERY_CHANNEL_THEME } from '../../../../lib/theme/themeEngine';
import { isDraftLogoConfirmed, logoConfirmedUrlToSave } from '../../../../lib/pwa/logoConfirmation';
import type { Tenant } from '../../../../types';

vi.mock('../../../../lib/supabase', () => ({ supabase: {} }));
afterEach(() => { cleanup(); vi.restoreAllMocks(); });

const A = 'https://cdn.example.com/logo.png';
const B = 'https://cdn.example.com/recorte.png';
const saved = { ...DEFAULT_DELIVERY_CHANNEL_THEME, logoUrl: A };

function Harness() {
  const draft = useThemeDraft(saved);
  const controls = useThemeControls(draft.draftTokens, draft.updateTokens);
  return <ThemeEditorContext.Provider value={{ ...draft, ...controls, activeTenant: { id: 'loja', slug: 'loja', theme: saved } as Tenant }}><IdentityTab /></ThemeEditorContext.Provider>;
}

describe('enquadramento do ícone', () => {
  it('mostra aviso de máscara e abre editor somente para a logo', () => {
    const ui = render(<Harness />);
    expect(ui.getByTestId('logo-maskable-notice').textContent).toContain('arredondado');
    expect(ui.getByTestId('logo-confirmed')).toBeTruthy();
    fireEvent.click(ui.getByRole('button', { name: 'Recortar e enquadrar ícone' }));
    expect(ui.getByTestId('logo-icon-framer')).toBeTruthy();
    const preview = ui.getByTestId('logo-maskable-preview');
    // Entrega 7: um único círculo, como a foto de perfil do WhatsApp: sem recorte interno nem guia tracejado.
    expect(preview.classList.contains('rounded-full')).toBe(true);
    expect(preview.classList.contains('overflow-hidden')).toBe(true);
    expect(ui.queryByTestId('logo-maskable-box')).toBeNull();
    expect(ui.queryByTestId('logo-safe-circle')).toBeNull();
    expect(preview.querySelector('.border-dashed')).toBeNull();
    expect(preview.querySelector('[class*="inset-"]')).toBeNull();
    expect(preview.querySelectorAll('.rounded-full')).toHaveLength(0);
    expect(ui.getByAltText('Prévia circular do ícone').parentElement).toBe(preview);
    expect(ui.getByTestId('logo-icon-framer').textContent).not.toMatch(/tracejad|80%/);
  });

  it('a prévia mostra o quadro inteiro do PNG no círculo e entrega PNG quadrado sem padding ao uploader', async () => {
    const drawImage = vi.fn();
    vi.spyOn(HTMLCanvasElement.prototype, 'getContext').mockReturnValue({ drawImage } as unknown as CanvasRenderingContext2D);
    vi.spyOn(HTMLCanvasElement.prototype, 'toBlob').mockImplementation(function (this: HTMLCanvasElement, callback) {
      expect(this.width).toBe(512);
      expect(this.height).toBe(512);
      callback(new Blob(['png'], { type: 'image/png' }));
    });
    const onApply = vi.fn();
    const ui = render(<LogoIconFramer source={A} onApply={onApply} />);
    const image = ui.getByAltText('Prévia circular do ícone') as HTMLImageElement;
    Object.defineProperties(image, { naturalWidth: { value: 1024 }, naturalHeight: { value: 512 } });
    fireEvent.load(image);
    fireEvent.change(ui.getByLabelText('Zoom do ícone'), { target: { value: '2' } });
    expect(image.parentElement).toBe(ui.getByTestId('logo-maskable-preview'));
    expect(image.style.left).toBe('-50%');
    expect(image.style.width).toBe('200%');
    expect(image.style.height).toBe('100%');
    fireEvent.change(ui.getByLabelText('Posição horizontal'), { target: { value: '50' } });
    expect(image.style.left).toBe('-25%');
    fireEvent.click(ui.getByRole('button', { name: 'Aplicar recorte' }));
    await waitFor(() => expect(onApply).toHaveBeenCalledTimes(1));
    expect(drawImage).toHaveBeenCalledTimes(1);
    expect(drawImage).toHaveBeenCalledWith(image, -128, 0, 1024, 512);
    const file = onApply.mock.calls[0][0] as File;
    expect(file.type).toBe('image/png');
    expect(file.name).toBe('icone-enquadrado.png');
    expect(iconFrameGeometry(1024, 512, { zoom: 1, x: 0, y: 0 })).toEqual({ x: 0, y: 128, width: 512, height: 256 });
  });

  it('nova URL não confirma automaticamente nem apaga confirmação anterior', () => {
    const draft = { ...saved, logoUrl: B };
    expect(isDraftLogoConfirmed(draft, saved)).toBe(false);
    expect(logoConfirmedUrlToSave(draft, saved)).toBe(A);
    expect(isDraftLogoConfirmed({ ...draft, tokens: { ...draft.tokens, meta: { logoConfirmedUrl: A } } } as typeof draft, saved)).toBe(false);
  });
});
