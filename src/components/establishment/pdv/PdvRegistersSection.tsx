import { OperationMode } from './OperationMode';
import { CashAdmin } from './CashAdmin';
import React from 'react';
import { SetupBadge, usePdvSetup } from '../../../pdv/usePdvSetup';
import { CashRulesPanel } from './CashRulesPanel';
import { ScalePanel } from './ScalePanel';
import { useToast } from '../../../context/ToastContext';
import { PdvRegistersPanel } from './PdvRegistersPanel';

/** Configurações → "Caixas e aparelhos" (PDV v2 — E4/E5). */
export function PdvRegistersSection({
  tenantId,
  role,
}: {
  tenantId: string;
  role: string | null | undefined;
}) {
  const mode = usePdvSetup(tenantId, role);
  const { showToast } = useToast();
  if (!mode || mode === 'hidden') return null;
  return (
    <>
      {mode === 'enabled' ? (
        <>{role === "OWNER" && <OperationMode key={tenantId} tenant={tenantId} />}
        <CashAdmin key={tenantId + role} tenant={tenantId} /></>
      ) : (
        <section key={tenantId} className="ca" id="pdv-rules" aria-label="Regras do caixa">
          <SetupBadge />
          <h2 className="text-lg font-semibold">Regras do caixa</h2>
          <CashRulesPanel tenant={tenantId} />
          <ScalePanel tenant={tenantId} />
        </section>
      )}
      {(role === 'OWNER' || role === 'MANAGER') && (
        <PdvRegistersPanel key={tenantId} tenantId={tenantId} canManage notify={(t) => showToast(t)} />
      )}
    </>
  );
}
