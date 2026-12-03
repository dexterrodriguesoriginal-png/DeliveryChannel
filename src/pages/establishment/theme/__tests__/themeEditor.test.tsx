// @vitest-environment happy-dom
import React from 'react';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { cleanup, fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import { ThemeEditorShell } from '../ThemeEditorShell';
import { TEMPLATES } from '../../../../lib/theme/templates';
import { DEFAULT_DELIVERY_CHANNEL_THEME, themeToTokens } from '../../../../lib/theme/themeEngine';
import { Tenant } from '../../../../types';

const mocks = vi.hoisted(() => ({
  save: vi.fn(),
  reset: vi.fn(),
  setTenant: vi.fn(),
  toast: vi.fn(),
  context: { tenantId: 'tenant-1', userRole: 'OWNER', userId: 'owner-1' },
}));
vi.mock('../../../../context/AuthContext', () => ({
  useAuth: () => ({ securityContext: mocks.context, setActiveTenant: mocks.setTenant }),
}));
vi.mock('../../../../context/ToastContext', () => ({
  useToast: () => ({ showToast: mocks.toast }),
}));
vi.mock('../../../../services/themeService', () => ({ themeService: { updateTheme: mocks.save, resetToDeliveryChannelDefault: mocks.reset } }));
vi.mock('../../../../repositories/productRepository', () => ({
  productRepository: {
    getProducts: async () => [
      { id: 'real-product', name: 'Meu produto real', price: 12, isActive: true },
    ],
  },
}));
vi.mock('../../../../components/establishment/theme/ThemeImageUploader', () => ({
  ThemeImageUploader: () => null,
}));
const identity = {
  storeName: 'Minha loja',
  tagline: 'Meu slogan',
  logoUrl: '/logo.png',
  bannerUrl: '/capa.png',
};
const tenant = {
  id: 'tenant-1',
  category: 'ADEGA',
  slug: 'minha-loja',
  name: 'Minha loja',
  theme: { ...DEFAULT_DELIVERY_CHANNEL_THEME, ...identity },
  settings: { isOpen: true },
} as Tenant;
async function applySecondModel() {
  fireEvent.click(screen.getAllByRole('button', { name: /Ver na minha loja/ })[1]);
  fireEvent.click(screen.getByRole('button', { name: 'Usar este tema' }));
}
beforeEach(() => {
  vi.clearAllMocks();
  localStorage.clear();
  mocks.save.mockImplementation(async (_context, _tenantId, theme) => theme);
});
afterEach(cleanup);

describe('editor e salvamento', () => {
  it('aplica apenas no rascunho e salva tokens/layout/templateId com identidade preservada', async () => {
    const user = userEvent.setup();
    render(<ThemeEditorShell tenant={tenant} />);
    expect((screen.getByRole('button', { name: 'Salvar' }) as HTMLButtonElement).disabled).toBe(
      true
    );
    const savedId = themeToTokens(tenant.theme).meta?.templateId;
    await applySecondModel();
    expect(mocks.save).not.toHaveBeenCalled();
    expect(tenant.theme.tokens?.meta?.templateId).toBe(savedId);
    expect(screen.getByText('Alterações não salvas')).toBeTruthy();
    await user.click(screen.getByRole('button', { name: 'Salvar' }));
    await waitFor(() => expect(mocks.save).toHaveBeenCalledTimes(1));
    const [context, tenantId, saved] = mocks.save.mock.calls[0];
    expect(context).toBe(mocks.context);
    expect(tenantId).toBe(tenant.id);
    expect(TEMPLATES.some((model) => model.id === saved.tokens.meta.templateId)).toBe(true);
    expect(saved.tokens.layout).toEqual(
      TEMPLATES.find((model) => model.id === saved.tokens.meta.templateId)!.tokens.layout
    );
    for (const key of Object.keys(identity) as Array<keyof typeof identity>)
      expect(saved[key]).toBe(identity[key]);
    // loja antiga: a logo que já estava fica gravada como definitiva (theme_tokens.meta, sem migração)
    expect(saved.tokens.meta.logoConfirmedUrl).toBe(identity.logoUrl);
    // logo não mudou: não entra no fluxo de versão (nada muda para quem já instalou)
    expect('appBaseLogoUrl' in saved.tokens.meta).toBe(false);
    expect(mocks.setTenant).toHaveBeenCalledWith(
      expect.objectContaining({ id: tenant.id, theme: saved })
    );
    await waitFor(() => expect(screen.getByText('Design do App salvo')).toBeTruthy());
  });
  it('desfaz e cancela sem gravar no backend; mantém linguagem de lojista nas abas', async () => {
    render(<ThemeEditorShell tenant={tenant} />);
    await applySecondModel();
    fireEvent.click(screen.getByRole('button', { name: 'Desfazer' }));
    expect(screen.getByText('Design do App salvo')).toBeTruthy();
    const input = screen.getByDisplayValue(identity.storeName);
    fireEvent.change(input, { target: { value: 'Outro nome' } });
    fireEvent.click(screen.getByRole('button', { name: 'Cancelar alterações' }));
    expect(screen.getByDisplayValue(identity.storeName)).toBeTruthy();
    const nav = screen.getByRole('navigation', { name: 'Seções do editor' });
    for (const name of ['Modelos', 'Logotipo e identidade', 'Cores', 'Fundos', 'Fontes', 'Estilo', 'Prévia']) {
      fireEvent.click(within(nav).getByRole('button', { name }));
      expect(document.body.textContent).not.toMatch(/tokens CSS|homologad|semântica/i);
    }
    const mobileNav = screen.getByRole('navigation', { name: 'Seções do editor no celular' });
    expect(within(mobileNav).getByRole('button', { name: 'Logotipo' })).toBeTruthy();
    expect(within(mobileNav).queryByRole('button', { name: 'Marca' })).toBeNull();
    expect(mocks.save).not.toHaveBeenCalled();
  });
  it('mantém o rascunho se o salvamento falhar', async () => {
    mocks.save.mockRejectedValueOnce(new Error('Falha temporária'));
    render(<ThemeEditorShell tenant={tenant} />);
    await applySecondModel();
    fireEvent.click(screen.getByRole('button', { name: 'Salvar' }));
    await waitFor(() =>
      expect(mocks.toast).toHaveBeenCalledWith(
        expect.objectContaining({ title: 'Não foi possível salvar' })
      )
    );
    expect(screen.getByText('Alterações não salvas')).toBeTruthy();
    expect((screen.getByRole('button', { name: 'Salvar' }) as HTMLButtonElement).disabled).toBe(
      false
    );
    expect(mocks.setTenant).not.toHaveBeenCalled();
  });
});

describe('restaurar padrão Delivery Channel', () => {
  it('pede confirmação e restaura mantendo nome, slogan, logo, capa e a logo definitiva confirmada', async () => {
    mocks.reset.mockImplementation(async (_c, _t, id) => ({ ...DEFAULT_DELIVERY_CHANNEL_THEME, ...id }));
    render(<ThemeEditorShell tenant={tenant} />);
    fireEvent.click(screen.getAllByRole('button', { name: /Estilo/ })[0]);
    fireEvent.click(screen.getByTestId('restore-dc-default'));
    expect(mocks.reset).not.toHaveBeenCalled();
    fireEvent.click(screen.getByTestId('confirm-restore-dc-default'));
    await waitFor(() => expect(mocks.reset).toHaveBeenCalledTimes(1));
    expect(mocks.reset.mock.calls[0][2]).toEqual({ ...identity, logoConfirmedUrl: identity.logoUrl });
    await waitFor(() => expect(mocks.setTenant).toHaveBeenCalled());
  });
});
