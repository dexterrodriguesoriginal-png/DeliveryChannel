import React from 'react';
import { usePdvV2 } from '../../../pdv/usePdvV2';
import { useToast } from '../../../context/ToastContext';
import { PdvRegistersPanel } from './PdvRegistersPanel';

/** Configurações → "Caixas e aparelhos" (PDV v2 — E4/E5). Só com o interruptor pdv_v2 ligado e para dono/gerente. */
export function PdvRegistersSection({ tenantId, role }: { tenantId: string; role: string | null | undefined }) {
  const enabled = usePdvV2(tenantId);
  const { showToast } = useToast();
  if (!enabled || (role !== 'OWNER' && role !== 'MANAGER')) return null;
  return <PdvRegistersPanel key={tenantId} tenantId={tenantId} canManage notify={t => showToast(t)} />;
}
