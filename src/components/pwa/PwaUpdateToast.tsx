import React, { useSyncExternalStore } from 'react';
import { RefreshCw, X } from 'lucide-react';
import { getIconNoticeVisible, subscribeIconNotice } from '../client/IconUpdateNotice';
import { isInstallSession, isVisualUpdateSession } from '../../lib/pwa/installSession';
import {
  PWA_UPDATE_TOAST_TEXT,
  applySwUpdate,
  dismissSwUpdate,
  isSwUpdateAvailable,
  isSwUpdateBlockedByThemeDraft,
  subscribeSwUpdate,
} from '../../lib/pwa/registerSw';

export const PwaUpdateToast: React.FC = () => {
  const visible = useSyncExternalStore(subscribeSwUpdate, isSwUpdateAvailable, () => false);
  const blocked = useSyncExternalStore(subscribeSwUpdate, isSwUpdateBlockedByThemeDraft, () => false);
  const iconNoticeVisible = useSyncExternalStore(subscribeIconNotice, getIconNoticeVisible, () => false);
  if (!visible || iconNoticeVisible || isInstallSession(window.location.search) || isVisualUpdateSession(window.location.search)) return null;

  return (
    <div
      data-testid="pwa-update-toast"
      role="status"
      aria-live="polite"
      className="fixed inset-x-0 top-[calc(0.75rem+env(safe-area-inset-top,0px))] z-[140] flex justify-center px-3 pointer-events-none"
    >
      <div className="pointer-events-auto inline-flex items-center rounded-full bg-slate-900 text-white shadow-xl ring-1 ring-white/15">
      <button
        type="button"
        onClick={() => applySwUpdate()}
        disabled={blocked}
        data-testid="pwa-update-action"
        className="inline-flex items-center gap-2 rounded-full px-4 py-2.5 text-xs sm:text-sm font-bold text-white hover:bg-slate-800 active:scale-95 transition cursor-pointer disabled:cursor-not-allowed disabled:opacity-70"
      >
        <RefreshCw className="h-4 w-4 text-emerald-400 shrink-0" />
        <span>{blocked ? 'Salve ou descarte as alterações antes de atualizar' : PWA_UPDATE_TOAST_TEXT}</span>
      </button>
      <button type="button" aria-label="Dispensar aviso de atualização" data-testid="pwa-update-dismiss" onClick={dismissSwUpdate}
        className="rounded-full p-2 mr-1 text-slate-300 hover:text-white hover:bg-slate-800">
        <X className="h-4 w-4" />
      </button>
      </div>
    </div>
  );
};

