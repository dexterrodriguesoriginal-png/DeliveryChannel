import { useEffect, useState, useMemo } from 'react';
import { getPublishedDesign, type Published } from './pdvDesignApi';
import { validateDesign } from './validate';
import { resolveDesign } from './resolve';
const prefix = (tenant: string) => 'pdv:design:' + tenant + ':';
function cached(tenant: string): Published | null {
  try {
    const key = prefix(tenant);
    const version = localStorage.getItem(key + 'version');
    if (version === null || !/^\d+$/.test(version)) return null;
    const design = JSON.parse(localStorage.getItem(key + version) ?? 'null');
    if (validateDesign(design)) return { version: Number(version), design };
  } catch {
    /* armazenamento indisponível ou corrompido */
  }
  return null;
}
function store(tenant: string, { version, design }: Published) {
  try {
    const key = prefix(tenant);
    const old = localStorage.getItem(key + 'version');
    localStorage.setItem(key + version, JSON.stringify(design));
    localStorage.setItem(key + 'version', String(version));
    if (old !== null && /^\d+$/.test(old) && old !== String(version)) localStorage.removeItem(key + old);
  } catch {
    /* A venda continua mesmo sem espaço local. */
  }
}
export function usePdvDesign(tenant: string, empty: boolean) {
  const [active, setActive] = useState(() => ({ tenant, value: tenant ? cached(tenant) : null }));
  const [latest, setLatest] = useState(active);
  useEffect(() => {
    if (!tenant) return;
    let request = 0;
    setLatest({ tenant, value: cached(tenant) });
    async function refresh() {
      const id = ++request;
      try {
        const value = await getPublishedDesign(tenant);
        if (
          id !== request ||
          !Number.isInteger(value.version) ||
          value.version < 0 ||
          !validateDesign(value.design)
        )
          return;
        store(tenant, value);
        setLatest({ tenant, value });
      } catch {
        /* Mantém a última publicação válida. */
      }
    }
    void refresh();
    const interval = setInterval(refresh, 60000);
    window.addEventListener('online', refresh);
    return () => {
      request++;
      clearInterval(interval);
      window.removeEventListener('online', refresh);
    };
  }, [tenant]);
  useEffect(() => {
    if (empty && tenant === latest.tenant)
      setActive((prev) =>
        prev.tenant === tenant && prev.value?.version === latest.value?.version ? prev : latest,
      );
  }, [empty, latest, tenant]);
  return useMemo(
    () => resolveDesign(active.tenant === tenant ? active.value?.design : null),
    [active, tenant],
  );
}
