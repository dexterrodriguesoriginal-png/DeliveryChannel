import { InstalarTotemButton } from '../components/establishment/InstalarTotemButton';
import { TotemPendingPayments } from '../components/establishment/TotemPendingPayments';
import { useEffect, useRef, useState } from 'react';
import { Monitor, X, ArrowUpRight, Smartphone } from 'lucide-react';
import { migration, type Checklist } from './cutover';

export function FrontDesk({
  tenant,
  slug,
  manager,
  onClose,
}: {
  tenant: string;
  slug?: string;
  manager: boolean;
  onClose: () => void;
}) {
  const dialog = useRef<HTMLDialogElement>(null);
  const [summary, setSummary] = useState('Carregando checklist…');
  useEffect(() => {
    const el = dialog.current!;
    el.showModal();
    return () => el.close();
  }, []);
  useEffect(() => {
    if (!manager) return;
    let alive = true;
    migration(tenant).then(
      (data: Checklist) => {
        const required = data.items.filter((i) => i.required);
        if (alive)
          setSummary(
            `${required.filter((i) => i.status === 'ok').length} de ${required.length} passos obrigatórios concluídos`,
          );
      },
      () => {
        if (alive) setSummary('Checklist indisponível no momento.');
      },
    );
    return () => {
      alive = false;
    };
  }, [tenant, manager]);
  return (
    <dialog
      ref={dialog}
      aria-labelledby="desk-title"
      onCancel={onClose}
      className="m-auto w-[min(94vw,32rem)] rounded-3xl bg-white p-6 text-base text-slate-900 shadow-xl backdrop:bg-slate-950/60 dark:bg-slate-900 dark:text-white"
    >
      <div className="flex items-center justify-between">
        <Monitor size={36} className="text-emerald-600" />
        <button type="button" aria-label="Fechar" className="p-3" onClick={onClose}>
          <X />
        </button>
      </div>
      <h2 id="desk-title" className="mt-3 text-2xl font-bold">
        Frente de caixa
      </h2>
      <p className="mt-2 mb-5">Use o aparelho pareado para abrir o caixa e registrar vendas.</p>
      <a
        className="flex items-center justify-center gap-2 rounded-xl bg-emerald-700 p-4 font-semibold text-white hover:bg-emerald-800"
        href="/pdv"
        target="_blank"
        rel="noopener noreferrer"
      >
        Abrir o PDV <ArrowUpRight />
      </a>
      {manager ? (
        <>
          <a
            href="#/painel/est-settings?tab=registers"
            className="my-3 flex items-center justify-center gap-2 rounded-xl border p-4 font-semibold"
          >
            <Smartphone />
            Parear este aparelho
          </a>
          <a href="#/painel/est-settings?tab=migration" className="block py-2 text-sm underline">
            {summary}
          </a>
        </>
      ) : (
        <p className="my-3 text-sm">
          Peça ao dono ou gerente para parear este aparelho e verificar o checklist.
        </p>
      )}
      <div className="mt-4 space-y-3">
        <InstalarTotemButton slug={slug} />
        <TotemPendingPayments tenantId={tenant} />
      </div>
    </dialog>
  );
}
