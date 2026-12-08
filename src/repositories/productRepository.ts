import { supabase, isSupabaseConfigured } from '../lib/supabase';
import { Product } from '../types';
import { dataStore } from '../services/dataStore';
import { SecurityContext } from '../services/securityEngine';
import { publicStoreRepository } from './publicStoreRepository';
import { isValidUuid } from '../lib/uuid';
import { localOnly } from '../lib/backend';
import { requireBackendOrLocalDemo, toBackendError, isLocalDemoAllowed } from '../lib/backend';

const UUID_REGEX = /^[0-9a-f]{8}-[0-9a-f]{4}-[1-5][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;

function mapRowToProduct(row: any): Product {
  const stockQty = Number(row.stock_quantity ?? 0);
  const active = Boolean(row.is_active);
  return {
    id: row.id,
    tenantId: row.tenant_id,
    categoryId: row.category_id || '',
    name: row.name,
    description: row.description || '',
    price: Number(row.price),
    promotionalPrice: row.promotional_price ? Number(row.promotional_price) : undefined,
    cost: row.cost_price == null ? undefined : Number(row.cost_price),
    sku: row.sku || undefined,
    imageUrl: row.image_url || 'https://images.unsplash.com/photo-1510812431401-41d2bd2722f3?w=600&auto=format&fit=crop&q=80',
    isAvailable: stockQty > 0 && active,
    isActive: active,
    isFeatured: Boolean(row.is_featured),
    stockQuantity: stockQty,
    minStock: row.min_stock_alert ? Number(row.min_stock_alert) : undefined,
    unit: row.unit || 'un',
    soldByWeight: row.sold_by_weight,
    scalePlu: row.scale_plu,
    barcode: row.barcode,
    extraBarcodes: row.product_barcodes?.map(({ code }: { code: string }) => code).sort(),
    stockUnit: row.stock_unit || undefined,
    safetyStock: row.safety_stock === undefined ? undefined : Number(row.safety_stock),
    trackLots: Boolean(row.track_lots),
    stockIsResale: Boolean(row.stock_is_resale),
    createdAt: row.created_at,
    updatedAt: row.updated_at,
    isDemo: Boolean(row.is_demo),
  };
}

async function savePdvProduct(
  tenantId: string,
  productId: string | null,
  fields: Record<string, unknown>,
  product: Partial<Product>,
): Promise<Product> {
  const extraCodes = product.extraBarcodes ?? [];
  const { data, error } = await supabase.rpc('pdv_save_catalog_product', {
    p_tenant_id: tenantId,
    p_product_id: productId,
    p_fields: {
      ...fields,
      sold_by_weight: product.soldByWeight,
      scale_plu: product.scalePlu,
      barcode: product.barcode,
    },
    p_extra_codes: extraCodes,
  }).single();

  if (error?.code === '23505') {
    if (error.message.includes('products_tenant_scale_plu_key')) {
      throw new Error('Este PLU da balança já está cadastrado nesta loja. Informe outro PLU.');
    }
    if (/pdv_product_barcode_keys_pkey|product_barcodes_tenant_id_code_key/.test(error.message)) {
      throw new Error('Este código de barras já está cadastrado nesta loja. Confira o código principal e os adicionais.');
    }
  }
  if (error?.code === '23514' && /products_pdv_weight_check|products_pdv_plu_check/.test(error.message)) {
    throw new Error('Produto vendido por peso precisa de unidade quilograma ou grama, e o PLU só vale para produto por peso.');
  }
  if (error?.code === '23514' && error.message.includes('products_pdv_unit_check')) {
    throw new Error('Para cadastrar um código principal ou vender por peso, selecione unidade, quilograma ou grama.');
  }
  if (error) throw toBackendError(error, 'Falha ao salvar o produto.');
  return mapRowToProduct({ ...(data as object), product_barcodes: extraCodes.map(code => ({ code })) });
}

export const productRepository = {
  /**
   * Obtém lista de produtos reais do estabelecimento a partir do Supabase.
   */
  async getProducts(context: SecurityContext, tenantId: string, includeBarcodes = false): Promise<Product[]> {
    if (isSupabaseConfigured && isValidUuid(tenantId)) {
      try {
        const products = supabase.from('products');
        const selection = includeBarcodes ? products.select('*, product_barcodes(code)') : products.select('*');
        const { data, error } = await selection
          .eq('tenant_id', tenantId)
          .order('name');

        if (error) {
          console.warn('[productRepository] Erro ao buscar produtos do Supabase:', error.message);
          return localOnly('produtos', () => dataStore.getProducts(context, tenantId));
        }

        return (data || []).filter(row => !row.carousel_only).map(mapRowToProduct);
      } catch (err) {
        console.warn('[productRepository] Falha ao consultar produtos no Supabase:', err);
        return localOnly('produtos', () => dataStore.getProducts(context, tenantId));
      }
    }
    return localOnly('produtos', () => dataStore.getProducts(context, tenantId));
  },

  /**
   * Obtém produtos públicos para a vitrine através da RPC segura.
   */
  async getPublicProducts(slug: string): Promise<Product[]> {
    if (isSupabaseConfigured) {
      const store = await publicStoreRepository.getPublicStore(slug);
      if (store) {
        return store.products;
      }
      return [];
    }
    return localOnly('produtos', () => dataStore.getPublicProducts(slug));
  },

  /**
   * Valida se uma category_id é UUID legítimo e pertence ao tenant especificado.
   */
  async validateCategoryBelongsToTenant(tenantId: string, categoryId?: string | null): Promise<string | null> {
    if (!categoryId || !categoryId.trim()) return null;
    const cleanId = categoryId.trim();

    if (!isValidUuid(cleanId)) {
      console.warn(`[productRepository] Categoria "${cleanId}" não é UUID válido. Ignorando vínculo.`);
      return null;
    }

    if (isSupabaseConfigured && isValidUuid(tenantId)) {
      try {
        const { data, error } = await supabase
          .from('categories')
          .select('id')
          .eq('tenant_id', tenantId)
          .eq('id', cleanId)
          .maybeSingle();

        if (error) {
          console.warn('[productRepository] Erro ao validar categoria no banco:', error.message);
          return null;
        }

        if (!data) {
          throw new Error('A categoria selecionada não pertence a este estabelecimento comercial.');
        }
        return cleanId;
      } catch (err) {
        console.warn('[productRepository] Falha ao validar categoria no Supabase:', err);
        return null;
      }
    }

    return cleanId;
  },

  /**
   * Cria novo produto com UUID real gerado pelo PostgreSQL.
   */
  async create(
    context: SecurityContext, 
    tenantId: string, 
    data: Omit<Product, 'id' | 'tenantId' | 'createdAt' | 'updatedAt'>
  ): Promise<Product> {
    if (isSupabaseConfigured && isValidUuid(tenantId)) {
      try {
        const validatedCategoryId = await this.validateCategoryBelongsToTenant(tenantId, data.categoryId);

        const fields = {
          tenant_id: tenantId,
          category_id: validatedCategoryId,
          name: data.name.trim(),
          description: data.description ? data.description.trim() : '',
          price: data.price,
          promotional_price: data.promotionalPrice && data.promotionalPrice > 0 ? data.promotionalPrice : null,
          // Custo zero só vale com os campos do PDV; no cadastro antigo continua sendo "sem custo" (média de estoque).
          cost_price: data.extraBarcodes !== undefined ? (data.cost ?? null) : (data.cost && data.cost > 0 ? data.cost : null),
          sku: data.sku && data.sku.trim() ? data.sku.trim() : null,
          image_url: data.imageUrl || 'https://images.unsplash.com/photo-1510812431401-41d2bd2722f3?w=600&auto=format&fit=crop&q=80',
          is_active: data.isActive !== undefined ? data.isActive : true,
          is_featured: Boolean(data.isFeatured),
          stock_quantity: data.stockQuantity ?? 0,
          min_stock_alert: data.minStock ?? 5,
          unit: data.unit || 'un',
          stock_is_resale: Boolean(data.stockIsResale),
          is_demo: data.isDemo ?? false,
        };
        if (data.extraBarcodes !== undefined) return savePdvProduct(tenantId, null, fields, data);

        const { data: inserted, error } = await supabase.from('products').insert(fields).select().single();

        if (error) {
          console.warn('[productRepository] Erro ao cadastrar produto no Supabase, usando dataStore:', error.message);
          return localOnly('produtos', () => dataStore.createProduct(context, tenantId, data));
        }

        return mapRowToProduct(inserted);
      } catch (err) {
        console.warn('[productRepository] Falha ao cadastrar produto no Supabase:', err);
        return localOnly('produtos', () => dataStore.createProduct(context, tenantId, data));
      }
    }
    return localOnly('produtos', () => dataStore.createProduct(context, tenantId, data));
  },

  /**
   * Atualiza produto existente no Supabase.
   */
  async update(
    context: SecurityContext, 
    tenantId: string, 
    productId: string, 
    updates: Partial<Product>
  ): Promise<Product> {
    if (isSupabaseConfigured && isValidUuid(tenantId) && isValidUuid(productId)) {
      try {
        const dbUpdates: any = { updated_at: new Date().toISOString(), is_demo: false };
        if (updates.name !== undefined) dbUpdates.name = updates.name.trim();
        if (updates.description !== undefined) dbUpdates.description = updates.description.trim();
        if (updates.categoryId !== undefined) {
          dbUpdates.category_id = await this.validateCategoryBelongsToTenant(tenantId, updates.categoryId);
        }
        if (updates.price !== undefined) dbUpdates.price = updates.price;
        if (updates.promotionalPrice !== undefined) {
          dbUpdates.promotional_price = updates.promotionalPrice > 0 ? updates.promotionalPrice : null;
        }
        if (updates.cost !== undefined) {
          dbUpdates.cost_price = updates.extraBarcodes !== undefined
            ? updates.cost
            : (updates.cost && updates.cost > 0 ? updates.cost : null);
        }
        if (updates.sku !== undefined) {
          dbUpdates.sku = updates.sku.trim() ? updates.sku.trim() : null;
        }
        if (updates.imageUrl !== undefined) dbUpdates.image_url = updates.imageUrl;
        if (updates.isActive !== undefined) dbUpdates.is_active = updates.isActive;
        if (updates.isFeatured !== undefined) dbUpdates.is_featured = updates.isFeatured;
        if (updates.stockQuantity !== undefined) {
          const { data: current, error: stockError } = await supabase
            .from('products')
            .select('stock_quantity')
            .eq('tenant_id', tenantId)
            .eq('id', productId)
            .single();
          if (stockError) throw toBackendError(stockError, 'Falha ao validar saldo do produto.');
          if (Number(current.stock_quantity) !== updates.stockQuantity) {
            throw new Error('Altere o saldo pela tela Estoque para registrar uma movimentação auditável.');
          }
        }
        if (updates.minStock !== undefined) dbUpdates.min_stock_alert = updates.minStock;
        if (updates.unit !== undefined) dbUpdates.unit = updates.unit;
        if (updates.stockIsResale !== undefined) dbUpdates.stock_is_resale = updates.stockIsResale;

        if (updates.extraBarcodes !== undefined) return savePdvProduct(tenantId, productId, dbUpdates, updates);

        const { data: updated, error } = await supabase
          .from('products')
          .update(dbUpdates)
          .eq('tenant_id', tenantId)
          .eq('id', productId)
          .select()
          .single();

        if (error) {
          console.warn('[productRepository] Erro ao atualizar produto no Supabase, usando dataStore:', error.message);
          return localOnly('produtos', () => dataStore.updateProduct(context, tenantId, productId, { ...updates, isDemo: false }));
        }

        return mapRowToProduct(updated);
      } catch (err) {
        console.warn('[productRepository] Falha ao atualizar produto no Supabase:', err);
        return localOnly('produtos', () => dataStore.updateProduct(context, tenantId, productId, { ...updates, isDemo: false }));
      }
    }
    return localOnly('produtos', () => dataStore.updateProduct(context, tenantId, productId, { ...updates, isDemo: false }));
  },

  /**
   * Remove produto do Supabase.
   */
  async delete(context: SecurityContext, tenantId: string, productId: string): Promise<void> {
    if (isSupabaseConfigured && isValidUuid(tenantId) && isValidUuid(productId)) {
      try {
        const { error } = await supabase
          .from('products')
          .delete()
          .eq('tenant_id', tenantId)
          .eq('id', productId);

        if (error) throw toBackendError(error, 'Falha ao excluir o produto.');
      } catch (err) {
        console.warn('[productRepository] Falha ao excluir produto no Supabase:', err);
        throw err;
      }
      return;
    }
    requireBackendOrLocalDemo('produtos');
    dataStore.deleteProduct(context, tenantId, productId);
  },

  /**
   * Duplica produto diretamente no banco.
   */
  async duplicate(context: SecurityContext, tenantId: string, productId: string): Promise<Product> {
    const list = await this.getProducts(context, tenantId);
    const prod = list.find(p => p.id === productId);
    if (!prod) throw new Error('Produto a ser duplicado não foi encontrado.');

    const copyData: Omit<Product, 'id' | 'tenantId' | 'createdAt' | 'updatedAt'> = {
      categoryId: prod.categoryId,
      name: `${prod.name} (Cópia)`,
      description: prod.description,
      price: prod.price,
      promotionalPrice: prod.promotionalPrice,
      cost: prod.cost,
      sku: prod.sku ? `${prod.sku}-COPY` : undefined,
      imageUrl: prod.imageUrl,
      isAvailable: prod.isAvailable,
      isActive: prod.isActive,
      isFeatured: false,
      stockQuantity: prod.stockQuantity,
      minStock: prod.minStock,
      unit: prod.unit,
      isDemo: false,
    };

    return this.create(context, tenantId, copyData);
  },

  /**
   * Alterna disponibilidade do produto no Supabase.
   */
  async toggleStatus(context: SecurityContext, tenantId: string, productId: string): Promise<boolean> {
    const list = await this.getProducts(context, tenantId);
    const prod = list.find(p => p.id === productId);
    if (!prod) throw new Error('Produto não encontrado');
    const newStatus = !prod.isActive;
    await this.update(context, tenantId, productId, { isActive: newStatus });
    return newStatus;
  }
};
