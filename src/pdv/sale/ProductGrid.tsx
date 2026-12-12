import { useState } from 'react';
import { Package } from 'lucide-react';
import { contrast } from '../design/contrast';
import type { Product } from './pdvCatalogApi';

export function ProductPhoto({ product }: { product: Product }) {
  const { photo, categoryImage, categoryColor, category } = product;
  const [failed, setFailed] = useState<string[]>([]);
  const source = [photo, categoryImage].find(url => url && !failed.includes(url));
  const initials = category.trim().split(/\s+/).slice(0, 2).map(word => word[0]).join('').toLocaleUpperCase('pt-BR');
  const color = categoryColor
    ? contrast(categoryColor, '#ffffff') >= 4.5 ? '#ffffff' : '#000000'
    : 'var(--pdv-accent-text)';
  return (
    <span className="sale-photo" style={{ backgroundColor: categoryColor ?? 'var(--pdv-accent)', color }} aria-hidden="true">
      <Package />
      {product.categoryId && <b>{initials}</b>}
      {source && (
        <img key={source} src={source} alt="" loading="lazy" decoding="async"
          onError={() => setFailed(previous => [...previous, source])} />
      )}
    </span>
  );
}

type Props = {
  products: Product[];
  cursor: number;
  choose: (product: Product) => void;
  money: (cents: number) => string;
};

export function ProductGrid({ products, cursor, choose, money }: Props) {
  return (
    <div className="sale-grid" id="sale-products" role="tabpanel" aria-label="Produtos">
      {products.map((p, i) => (
        <button key={p.id} className="sale-product" id={'suggestion-' + i}
          aria-pressed={cursor === i} onClick={() => choose(p)}>
          <ProductPhoto product={p} />
          <span className="sale-product-name">{p.name}</span>
          <strong>{money(p.priceCents)}<span>/{p.unit}</span></strong>
          <small>{p.sku || p.codes[0]}</small>
        </button>
      ))}
    </div>
  );
}
