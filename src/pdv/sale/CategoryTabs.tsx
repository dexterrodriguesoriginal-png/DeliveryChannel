import { useEffect, useRef } from 'react';
import type { buildTabs } from './categories';

type Props = {
  tabs: ReturnType<typeof buildTabs>;
  active: string;
  onSelect: (key: string) => void;
};

export function CategoryTabs({ tabs, active, onSelect }: Props) {
  const list = useRef<HTMLDivElement>(null);
  useEffect(() => {
    list.current?.querySelector('[aria-selected=true]')?.scrollIntoView?.({
      block: 'nearest', inline: 'nearest',
    });
  }, [active, tabs]);

  return (
    <div ref={list} role="tablist" aria-label="Categorias" className="sale-tabs sale-categories">
      {tabs.map(({ key, label, count, color }, i) => (
        <button
          key={key}
          className="tile"
          role="tab"
          aria-selected={active === key}
          tabIndex={active === key ? 0 : -1}
          aria-controls="sale-products"
          onMouseDown={e => e.preventDefault()}
          onClick={() => onSelect(key)}
          onKeyDown={e => {
            let next: number;
            switch (e.key) {
              case 'Home': next = 0; break;
              case 'End': next = tabs.length - 1; break;
              case 'ArrowLeft': next = (i + tabs.length - 1) % tabs.length; break;
              case 'ArrowRight': next = (i + 1) % tabs.length; break;
              default: return;
            }
            e.preventDefault();
            onSelect(tabs[next].key);
            list.current?.querySelectorAll('button')[next].focus({ preventScroll: true });
          }}
        >
          {key && <span className="sale-dot" style={{ backgroundColor: color ?? 'var(--pdv-accent)' }} />}
          <span>{label}</span>
          <span className="sale-count">{count}</span>
        </button>
      ))}
    </div>
  );
}
