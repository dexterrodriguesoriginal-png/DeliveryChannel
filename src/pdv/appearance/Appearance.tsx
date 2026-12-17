import { SetupBadge } from '../usePdvSetup';
import { LoadEditor } from './Editor';
import { LockKeyhole } from 'lucide-react';
import type { Tenant } from '../../types';
import { useAppearanceState } from './access';
export function Appearance({ tenant, role }: { tenant: Tenant; role?: string | null }) {
  const { allowed, mode } = useAppearanceState(tenant.id, role);
  if (allowed === null)
    return (
      <div role="status" className="m-6 h-96 animate-pulse rounded-3xl bg-slate-200 p-8">
        Verificando acesso…
      </div>
    );
  if (!allowed)
    return (
      <section className="mx-auto mt-16 max-w-md rounded-3xl bg-white p-10 text-center shadow-sm">
        <LockKeyhole className="mx-auto mb-4 text-slate-500" />
        <h1 className="text-xl font-bold">Aparência do PDV indisponível</h1>
        <p className="mt-3 text-slate-600">
          Confira se o novo PDV foi liberado e se você tem permissão para editar a aparência da loja.
        </p>
      </section>
    );
  return (
    <>
      {mode === 'preparing' && <SetupBadge />}
      <LoadEditor tenant={tenant} />
    </>
  );
}
