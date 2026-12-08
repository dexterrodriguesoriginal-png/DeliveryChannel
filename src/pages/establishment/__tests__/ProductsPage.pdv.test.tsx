// @vitest-environment happy-dom
import React from 'react';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { cleanup, fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import type { Product } from '../../../types';

const mocks = vi.hoisted(() => ({
  pdv: { on: true },
  toast: { showToast: vi.fn() },
  getProducts: vi.fn(), getCategories: vi.fn(), create: vi.fn(), update: vi.fn(),
}));
vi.mock('../../../context/AuthContext', () => ({
  useAuth: () => ({ activeTenant: { id: 'tenant-1', name: 'Loja' }, securityContext: { userId: 'u1', userRole: 'OWNER' } }),
}));
vi.mock('../../../context/ToastContext', () => ({ useToast: () => mocks.toast }));
vi.mock('../../../hooks/useModules', () => ({ useModules: () => ({ isModuleEnabled: () => false }) }));
vi.mock('../../../pdv/usePdvV2', () => ({ usePdvV2: () => mocks.pdv.on }));
vi.mock('../../../repositories/productRepository', () => ({
  productRepository: { getProducts: mocks.getProducts, create: mocks.create, update: mocks.update },
}));
vi.mock('../../../repositories/categoryRepository', () => ({ categoryRepository: { getCategories: mocks.getCategories } }));
vi.mock('../../../components/common/ImageUploader', () => ({ ImageUploader: () => null }));
vi.mock('../../../components/establishment/ProductOptionGroupsPanel', () => ({ ProductOptionGroupsPanel: () => null }));
vi.mock('../../../components/establishment/ProductUpsellPinsEditor', () => ({ ProductUpsellPinsEditor: () => null }));

import { ProductsPage } from '../ProductsPage';

const product = (over: Partial<Product> = {}): Product => ({
  id: 'p1', tenantId: 'tenant-1', categoryId: 'c1', name: 'Queijo prato', description: '', price: 40, cost: 22.5,
  imageUrl: 'https://cdn/a.webp', isAvailable: true, isActive: true, stockQuantity: 3, unit: 'kg',
  soldByWeight: true, scalePlu: '0123', barcode: '7891234567895', extraBarcodes: ['00998'], ...over,
} as Product);

beforeEach(() => {
  vi.clearAllMocks();
  mocks.pdv.on = true;
  mocks.getProducts.mockResolvedValue([product()]);
  mocks.getCategories.mockResolvedValue([{ id: 'c1', name: 'Frios' }]);
  mocks.create.mockImplementation(async (_c: unknown, _t: string, data: Partial<Product>) => product({ id: 'p2', ...data }));
  mocks.update.mockImplementation(async (_c: unknown, _t: string, id: string, data: Partial<Product>) => product({ id, ...data }));
});
afterEach(cleanup);

const openEdit = async () => {
  await screen.findByText('Queijo prato');
  fireEvent.click(screen.getByTitle(/Editar/i));
  return screen.findByText('Editar Produto');
};

describe('ProductsPage — identificação no caixa (E3)', () => {
  it('pede os códigos junto com a lista só quando o PDV novo está ligado', async () => {
    render(<ProductsPage />);
    await screen.findByText('Queijo prato');
    expect(mocks.getProducts).toHaveBeenCalledWith(expect.anything(), 'tenant-1', true);
  });

  it('não mostra campos do PDV com o interruptor desligado e mantém custo zero como "sem custo"', async () => {
    mocks.pdv.on = false;
    mocks.getProducts.mockResolvedValue([product({ extraBarcodes: undefined, soldByWeight: undefined })]);
    render(<ProductsPage />);
    expect(mocks.getProducts).toHaveBeenCalledWith(expect.anything(), 'tenant-1', false);
    await openEdit();
    expect(screen.queryByText('Identificação no caixa')).toBeNull();
    fireEvent.change(screen.getByLabelText('Custo (R$)'), { target: { value: '' } });
    fireEvent.submit(screen.getByRole('button', { name: 'Salvar Alterações' }).closest('form')!);
    await waitFor(() => expect(mocks.update).toHaveBeenCalled());
    const sent = mocks.update.mock.calls[0][3];
    expect(sent.cost).toBeUndefined();
    expect('extraBarcodes' in sent).toBe(false);
    expect('barcode' in sent).toBe(false);
  });

  it('edita códigos, PLU e custo e envia tudo junto', async () => {
    render(<ProductsPage />);
    await openEdit();
    const group = screen.getByText('Identificação no caixa').closest('fieldset')!;
    expect((within(group).getByLabelText('Código de barras') as HTMLInputElement).value).toBe('7891234567895');
    expect((within(group).getByLabelText('Código de barras adicional 1') as HTMLInputElement).value).toBe('00998');
    expect((within(group).getByLabelText('PLU da balança') as HTMLInputElement).value).toBe('0123');
    fireEvent.click(within(group).getByRole('button', { name: 'Adicionar código' }));
    fireEvent.change(within(group).getByLabelText('Código de barras adicional 2'), { target: { value: ' 00777 ' } });
    fireEvent.change(screen.getByLabelText('Custo (R$)'), { target: { value: '0' } });
    fireEvent.submit(screen.getByRole('button', { name: 'Salvar Alterações' }).closest('form')!);
    await waitFor(() => expect(mocks.update).toHaveBeenCalled());
    expect(mocks.update.mock.calls[0][3]).toMatchObject({
      barcode: '7891234567895', extraBarcodes: ['00998', '00777'], soldByWeight: true, scalePlu: '0123', unit: 'kg', cost: 0,
    });
  });

  it('recusa o mesmo código em dois campos sem chamar o servidor', async () => {
    render(<ProductsPage />);
    await openEdit();
    fireEvent.change(screen.getByLabelText('Código de barras adicional 1'), { target: { value: '7891234567895' } });
    fireEvent.submit(screen.getByRole('button', { name: 'Salvar Alterações' }).closest('form')!);
    expect(mocks.update).not.toHaveBeenCalled();
    expect(mocks.toast.showToast).toHaveBeenCalledWith(expect.objectContaining({ type: 'error', title: 'Código repetido' }));
  });

  it('produto por peso só oferece kg e g; desligar a chave limpa o PLU', async () => {
    mocks.getProducts.mockResolvedValue([product({ unit: 'un', soldByWeight: false, scalePlu: null })]);
    render(<ProductsPage />);
    await openEdit();
    const unit = screen.getByLabelText('Unidade') as HTMLSelectElement;
    expect(Array.from(unit.options).map(o => o.value)).toEqual(['un', 'kg', 'g']);
    fireEvent.click(screen.getByRole('switch', { name: /Vendido por peso/ }));
    expect((screen.getByLabelText('Unidade') as HTMLSelectElement).value).toBe('kg');
    expect(Array.from((screen.getByLabelText('Unidade') as HTMLSelectElement).options).map(o => o.value)).toEqual(['kg', 'g']);
    fireEvent.change(screen.getByLabelText('PLU da balança'), { target: { value: '4455' } });
    fireEvent.click(screen.getByRole('switch', { name: /Vendido por peso/ }));
    expect(screen.queryByLabelText('PLU da balança')).toBeNull();
    fireEvent.submit(screen.getByRole('button', { name: 'Salvar Alterações' }).closest('form')!);
    await waitFor(() => expect(mocks.update).toHaveBeenCalled());
    expect(mocks.update.mock.calls[0][3]).toMatchObject({ soldByWeight: false, scalePlu: null });
  });

  it('mostra o erro do servidor (código já usado) sem fechar o formulário', async () => {
    mocks.update.mockRejectedValueOnce(new Error('Este código de barras já está cadastrado nesta loja. Confira o código principal e os adicionais.'));
    render(<ProductsPage />);
    await openEdit();
    fireEvent.submit(screen.getByRole('button', { name: 'Salvar Alterações' }).closest('form')!);
    await waitFor(() => expect(mocks.toast.showToast).toHaveBeenCalledWith(expect.objectContaining({ type: 'error', message: expect.stringContaining('código de barras já está cadastrado') })));
    expect(screen.getByText('Editar Produto')).toBeTruthy();
  });
});
