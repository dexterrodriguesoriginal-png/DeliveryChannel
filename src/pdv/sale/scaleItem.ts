import { normalizePlu, type parseScaleLabel } from './scaleLabel';
import { quantity } from './quantity';

type Label = NonNullable<ReturnType<typeof parseScaleLabel>>;
type Item = { scalePlu?: string | null; soldByWeight: boolean; priceCents: number };
export function scaleItem<T extends Item>(label: Label, products: T[]) {
  const matches = products.filter((p) => p.scalePlu && normalizePlu(p.scalePlu) === normalizePlu(label.plu));
  if (!matches.length) throw new Error('Nenhum produto com o código de balança ' + label.plu);
  if (matches.length > 1) throw new Error('Código de balança duplicado. Confira o cadastro dos produtos.');
  const product = matches[0];
  if (!product.soldByWeight) throw new Error('Produto não é vendido por peso');
  if (label.cents && !(product.priceCents > 0)) throw new Error('Confira o preço por kg do produto.');
  const grams = label.grams ?? Math.round((label.cents * 1000) / product.priceCents);
  const qty = quantity(String(grams / 1000), true);
  return { product, qty, subtotal: Math.round((grams * product.priceCents) / 1000) };
}
