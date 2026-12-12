import { useEffect, useState } from 'react';
import type { Cart } from './cart';
import { catalogItems } from './saleInput';
import { previewCoupon } from './pdvCatalogApi';
import { toPdvError } from '../pdvErrors';

export function useCoupon(tenant: string, { lines, couponCode }: Cart, online: boolean) {
  const [result, setResult] = useState<{
    lines: Cart['lines'];
    code: string;
    discount: number;
    message: string;
  }>();
  useEffect(() => {
    if (!couponCode || !online) {
      setResult(undefined);
      return;
    }
    let live = true;
    const timer = setTimeout(async () => {
      try {
        const preview = await previewCoupon(tenant, couponCode, catalogItems({ lines }));
        if (live)
          setResult({
            lines,
            code: couponCode,
            discount: preview.valid ? Math.round(preview.discount * 100) : 0,
            message: preview.message,
          });
      } catch (e) {
        if (live) setResult({ lines, code: couponCode, discount: 0, message: toPdvError(e).message });
      }
    }, 250);
    return () => {
      live = false;
      clearTimeout(timer);
    };
  }, [tenant, lines, couponCode, online]);
  return result?.lines === lines && result.code === couponCode
    ? result
    : { discount: 0, message: 'Validando cupom…' };
}
