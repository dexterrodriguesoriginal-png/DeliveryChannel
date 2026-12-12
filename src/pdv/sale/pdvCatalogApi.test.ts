import { expect, it, vi } from 'vitest';
import { loadCatalog } from './pdvCatalogApi';
import { pdvClient } from '../device/pdvDeviceApi';

vi.mock('../device/pdvDeviceApi', () => ({ pdvClient: vi.fn() }));

it('lê categorias do operador e descarta cores e fotos inválidas', async () => {
  const image = 'https://example.org/p.jpg';
  const category = { id: 'a', name: 'Pães', color: '#Ab1234', display_order: 2, image_url: image };
  const data = [null, category, [{ ...category, color: '#fff', image_url: 'http://example.org' }]]
    .map(categories => ({ categories, price: 1, product_barcodes: [], image_url: 'inválida' }));
  const client = {
    auth: { getSession: async () => ({ data: { session: {} } }) },
    rpc: async () => ({ data: false }),
    from: vi.fn().mockReturnThis(),
    select: vi.fn().mockReturnThis(),
    eq: vi.fn().mockReturnThis(),
    order: vi.fn().mockReturnThis(),
    range: async () => ({ data }),
  };
  vi.mocked(pdvClient).mockReturnValue(client as unknown as ReturnType<typeof pdvClient>);
  expect(await loadCatalog('t')).toMatchObject([
    { category: 'Sem categoria', categoryId: null, categoryOrder: Number.MAX_SAFE_INTEGER },
    { category: 'Pães', categoryId: 'a', categoryColor: '#Ab1234', categoryImage: image, categoryOrder: 2 },
    { categoryColor: null, categoryImage: null, photo: null },
  ]);
  expect(client.select).toHaveBeenCalledWith(expect.stringContaining('categories(id,name,color,image_url,display_order)'));
});
