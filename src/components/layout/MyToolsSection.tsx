import React, { useMemo, useState } from 'react';
import {
  ArrowUpDown, Bike, Check, ChefHat, ChevronDown, ChevronUp, ConciergeBell, CreditCard, GripVertical, MonitorSmartphone,
  QrCode, Sparkles, Store, Utensils,
} from 'lucide-react';
import { cn } from '../../utils/cn';
import { moveToolNavId, reorderToolNavIds, type ToolNavItem } from '../../lib/tools/access';

const NAV_ICONS: Record<string, React.ComponentType<{ className?: string }>> = {
  Bike, ChefHat, ConciergeBell, CreditCard, MonitorSmartphone, QrCode, Utensils,
};

export interface MyToolsSectionProps {
  /** Itens já filtrados (ferramentas ligadas + permissão) e na ordem salva da loja. */
  items: readonly ToolNavItem[];
  currentTab: string;
  currentSub?: string;
  collapsed: boolean;
  /** Dono ou gerente: pode reordenar. */
  canReorder: boolean;
  /** Dono ou gerente: vê a Loja de ferramentas e o estado vazio. */
  showStore: boolean;
  onOpen: (item: ToolNavItem) => void;
  onOpenStore: () => void;
  /** Recebe a nova ordem visível. Deve rejeitar se não conseguir salvar (a ordem volta). */
  onReorder: (ids: string[]) => Promise<void> | void;
}

function isItemActive(item: ToolNavItem, tab: string, sub?: string): boolean {
  if (item.target.kind !== 'tab') return false;
  if (item.target.tab !== tab) return false;
  return item.target.sub ? item.target.sub === sub : true;
}

export const MyToolsSection: React.FC<MyToolsSectionProps> = ({
  items, currentTab, currentSub, collapsed, canReorder, showStore, onOpen, onOpenStore, onReorder,
}) => {
  const [organizing, setOrganizing] = useState(false);
  const [dragId, setDragId] = useState<string | null>(null);
  const [preview, setPreview] = useState<string[] | null>(null);
  const [announcement, setAnnouncement] = useState('');
  const ids = useMemo(() => items.map(item => item.id), [items]);
  const byId = useMemo(() => new Map(items.map(item => [item.id, item])), [items]);
  const shownIds = preview && preview.length === ids.length && preview.every(id => byId.has(id)) ? preview : ids;
  const reorderEnabled = canReorder && !collapsed && items.length > 1;
  const isOrganizing = organizing && reorderEnabled;

  if (!items.length && !showStore) return null;

  const commit = async (next: string[], movedId?: string) => {
    if (next.join('|') === ids.join('|')) return;
    if (movedId) {
      const label = byId.get(movedId)?.label || '';
      setAnnouncement(`${label} agora está na posição ${next.indexOf(movedId) + 1} de ${next.length}.`);
    }
    try { await onReorder(next); } catch { setAnnouncement('Não foi possível salvar a nova ordem.'); }
  };

  const move = (id: string, delta: -1 | 1) => { void commit(moveToolNavId(ids, id, delta), id); };

  return (
    <div className="space-y-0.5" data-testid="my-tools-section" aria-labelledby="my-tools-title">
      {!collapsed ? (
        <div className="flex items-center justify-between gap-1 px-2 pb-0.5">
          <span id="my-tools-title" className="flex min-w-0 items-center gap-1.5 overflow-hidden text-ellipsis whitespace-nowrap text-[9.5px] font-bold uppercase tracking-wider text-gray-400 select-none">
            <span className="h-1.5 w-1.5 rounded-full bg-emerald-500" aria-hidden="true" />
            Minhas ferramentas
          </span>
          {reorderEnabled && (
            <button
              type="button"
              onClick={() => setOrganizing(value => !value)}
              aria-pressed={isOrganizing}
              aria-label={isOrganizing ? 'Concluir organização' : 'Organizar Minhas ferramentas'}
              title={isOrganizing ? 'Concluir' : 'Organizar a ordem'}
              data-testid="my-tools-organize"
              className={cn(
                'inline-flex shrink-0 items-center gap-1 rounded-md py-0.5 text-[10px] font-bold transition-colors cursor-pointer',
                isOrganizing ? 'px-1.5 lg:px-1' : 'px-1',
                isOrganizing ? 'bg-emerald-600 text-white hover:bg-emerald-700' : 'text-emerald-700 hover:bg-emerald-50',
              )}
            >
              {isOrganizing ? <Check className="h-3 w-3" /> : <ArrowUpDown className="h-3 w-3" />}
              {isOrganizing && <span className="lg:hidden">Concluir</span>}
            </button>
          )}
        </div>
      ) : (
        <div id="my-tools-title" className="hidden lg:block my-1 border-t border-gray-100" aria-label="Minhas ferramentas" />
      )}

      {isOrganizing && (
        <p className="px-2 pb-1 text-[10.5px] leading-snug text-gray-500" data-testid="my-tools-organize-hint">
          Arraste pela alça ou use as setas. A ordem vale para toda a equipe.
        </p>
      )}

      {items.length === 0 && showStore && !collapsed && (
        <div className="mx-0.5 rounded-xl border border-emerald-100 bg-gradient-to-br from-emerald-50 via-white to-white p-3" data-testid="my-tools-empty">
          <span className="grid h-8 w-8 place-items-center rounded-lg bg-emerald-600 text-white shadow-sm">
            <Sparkles className="h-4 w-4" />
          </span>
          <p className="mt-2 text-[12px] font-bold leading-snug text-gray-900">Você ainda não ligou ferramentas.</p>
          <p className="mt-0.5 text-[11px] leading-snug text-gray-500">O aplicativo da loja já está no ar. Ligue PDV, cozinha, garçom e mais quando quiser.</p>
          <button
            type="button"
            onClick={onOpenStore}
            className="mt-2.5 inline-flex w-full items-center justify-center gap-1.5 rounded-lg bg-[#15803d] px-2.5 py-1.5 text-[11.5px] font-bold text-white shadow-sm transition hover:bg-emerald-800 cursor-pointer"
          >
            <Store className="h-3.5 w-3.5" /> Ver loja de ferramentas
          </button>
        </div>
      )}

      <ul className="space-y-0.5" role="list" data-testid="my-tools-list">
        {shownIds.map((id, index) => {
          const item = byId.get(id)!;
          const Icon = NAV_ICONS[item.icon] || Sparkles;
          const active = isItemActive(item, currentTab, currentSub);
          const dragging = dragId === id;
          return (
            <li
              key={id}
              className={cn('relative group transition-transform duration-150', dragging && 'z-10')}
              data-testid={`my-tool-${id}`}
              draggable={reorderEnabled}
              onDragStart={event => {
                if (!reorderEnabled) return;
                setDragId(id); setPreview(ids);
                event.dataTransfer.effectAllowed = 'move';
                try { event.dataTransfer.setData('text/plain', id); } catch { /* alguns navegadores */ }
              }}
              onDragOver={event => {
                if (!dragId) return;
                event.preventDefault();
                event.dataTransfer.dropEffect = 'move';
                if (dragId !== id) setPreview(current => reorderToolNavIds(current || ids, dragId, id));
              }}
              onDrop={event => {
                event.preventDefault();
                const next = preview || ids;
                const moved = dragId;
                setDragId(null); setPreview(null);
                if (moved) void commit(next, moved);
              }}
              onDragEnd={() => { setDragId(null); setPreview(null); }}
            >
              <div
                className={cn(
                  'flex items-center rounded-lg transition-all duration-150',
                  dragging && 'opacity-60 ring-2 ring-emerald-400 shadow-lg bg-white',
                  isOrganizing && !dragging && 'bg-gray-50/80 ring-1 ring-gray-100',
                )}
              >
                {reorderEnabled && (
                  <span
                    className={cn(
                      'flex h-7 w-4 shrink-0 cursor-grab items-center justify-center text-gray-300 active:cursor-grabbing',
                      isOrganizing ? 'text-gray-400' : 'hidden lg:group-hover:flex',
                    )}
                    aria-hidden="true"
                    data-testid={`my-tool-handle-${id}`}
                  >
                    <GripVertical className="h-3.5 w-3.5" />
                  </span>
                )}
                <button
                  type="button"
                  onClick={() => { if (!isOrganizing) onOpen(item); }}
                  aria-current={active ? 'page' : undefined}
                  title={collapsed ? item.label : undefined}
                  className={cn(
                    'flex min-w-0 flex-1 items-center gap-2 rounded-lg text-[12.5px] font-semibold tracking-tight leading-none transition-all duration-150 text-left',
                    collapsed ? 'lg:justify-center lg:px-0 lg:py-2 px-2.5 py-[7px]' : isOrganizing ? 'px-2.5 lg:px-1.5 py-[7px]' : 'px-2.5 py-[7px]',
                    reorderEnabled && !isOrganizing && 'lg:group-hover:pl-1',
                    isOrganizing ? 'cursor-grab text-gray-700' : 'cursor-pointer',
                    active && !isOrganizing ? 'bg-[#15803d] text-white shadow-sm font-bold' : !isOrganizing && 'text-gray-600 hover:text-gray-950 hover:bg-gray-100/80',
                  )}
                >
                  <span className={cn(active && !isOrganizing ? 'text-white' : 'text-emerald-600/80 group-hover:text-emerald-700', 'shrink-0', isOrganizing && 'lg:hidden')}>
                    <Icon className="w-3.5 h-3.5" />
                  </span>
                  <span className={cn('truncate', collapsed ? 'lg:hidden' : '')}>{item.label}</span>
                </button>
                {isOrganizing && (
                  <span className="flex shrink-0 items-center gap-0.5 pr-1">
                    <button
                      type="button"
                      onClick={() => move(id, -1)}
                      disabled={index === 0}
                      aria-label={`Mover ${item.label} para cima`}
                      className="grid h-6 w-6 place-items-center rounded-md text-gray-500 transition hover:bg-emerald-50 hover:text-emerald-700 disabled:opacity-30 disabled:hover:bg-transparent cursor-pointer"
                    >
                      <ChevronUp className="h-3.5 w-3.5" />
                    </button>
                    <button
                      type="button"
                      onClick={() => move(id, 1)}
                      disabled={index === shownIds.length - 1}
                      aria-label={`Mover ${item.label} para baixo`}
                      className="grid h-6 w-6 place-items-center rounded-md text-gray-500 transition hover:bg-emerald-50 hover:text-emerald-700 disabled:opacity-30 disabled:hover:bg-transparent cursor-pointer"
                    >
                      <ChevronDown className="h-3.5 w-3.5" />
                    </button>
                  </span>
                )}
              </div>
              {collapsed && (
                <div className="hidden lg:group-hover:flex absolute left-full top-1/2 -translate-y-1/2 ml-2 z-50 items-center pointer-events-none">
                  <div className="bg-slate-900 text-white text-[10.5px] font-medium px-2 py-0.5 rounded shadow-lg whitespace-nowrap">{item.label}</div>
                </div>
              )}
            </li>
          );
        })}
      </ul>

      {showStore && (items.length > 0 || collapsed) && (
        <div className="relative group pt-0.5">
          <button
            type="button"
            onClick={onOpenStore}
            data-testid="my-tools-store"
            aria-current={currentTab === 'est-modules' ? 'page' : undefined}
            title={collapsed ? 'Loja de ferramentas' : undefined}
            className={cn(
              'w-full flex items-center gap-2 rounded-lg border border-dashed text-[12px] font-bold leading-none transition-all duration-150 cursor-pointer text-left',
              collapsed ? 'lg:justify-center lg:px-0 lg:py-2 px-2.5 py-[7px]' : 'px-2.5 py-[7px]',
              currentTab === 'est-modules'
                ? 'border-[#15803d] bg-[#15803d] text-white shadow-sm'
                : 'border-emerald-300/80 bg-emerald-50/40 text-emerald-800 hover:bg-emerald-50 hover:border-emerald-400',
            )}
          >
            <Store className={cn('w-3.5 h-3.5 shrink-0', currentTab === 'est-modules' ? 'text-white' : 'text-emerald-700')} />
            <span className={cn('truncate', collapsed ? 'lg:hidden' : '')}>Loja de ferramentas</span>
          </button>
          {collapsed && (
            <div className="hidden lg:group-hover:flex absolute left-full top-1/2 -translate-y-1/2 ml-2 z-50 items-center pointer-events-none">
              <div className="bg-slate-900 text-white text-[10.5px] font-medium px-2 py-0.5 rounded shadow-lg whitespace-nowrap">Loja de ferramentas</div>
            </div>
          )}
        </div>
      )}

      <p className="sr-only" aria-live="polite" data-testid="my-tools-live">{announcement}</p>
    </div>
  );
};
