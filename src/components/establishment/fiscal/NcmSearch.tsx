import React, { useEffect, useId, useRef, useState } from 'react';
import { Search, Sparkles, Loader2 } from 'lucide-react';
import { fiscalRepository } from '../../../lib/fiscal/fiscalRepository';
import { quickNcmGuess, searchNcm, type NcmHit, type NcmTable } from '../../../../supabase/functions/_shared/fiscal/ncm';
import { formatNcm, onlyDigits } from '../../../../supabase/functions/_shared/fiscal/validation';

/** Busca de NCM pelo nome ou pelo código: lista curada primeiro, depois a tabela oficial do Siscomex (carregada sob demanda). */
export const NcmSearch: React.FC<{ value: string; onChange: (code: string) => void; productName?: string; invalid?: boolean }> = ({ value, onChange, productName, invalid }) => {
  const [query, setQuery] = useState(value ? formatNcm(value) : '');
  const [open, setOpen] = useState(false);
  const [table, setTable] = useState<NcmTable | null>(null);
  const [loading, setLoading] = useState(false);
  const [active, setActive] = useState(0);
  const [hits, setHits] = useState<NcmHit[]>([]);
  const listId = useId();
  const box = useRef<HTMLDivElement>(null);
  const guess = !value && productName ? quickNcmGuess(productName) : null;

  useEffect(() => { setQuery(value ? formatNcm(value) : ''); }, [value]);
  useEffect(() => {
    if (!open || table || loading) return;
    setLoading(true);
    void fiscalRepository.loadNcmTable().then(t => { setTable(t); setLoading(false); });
  }, [open, table, loading]);
  useEffect(() => { setHits(query.trim().length >= 2 ? searchNcm(table, query, 8) : []); setActive(0); }, [query, table]);
  useEffect(() => {
    const close = (e: MouseEvent) => { if (box.current && !box.current.contains(e.target as Node)) setOpen(false); };
    document.addEventListener('mousedown', close);
    return () => document.removeEventListener('mousedown', close);
  }, []);

  const pick = (code: string) => { onChange(code); setQuery(formatNcm(code)); setOpen(false); };

  return (
    <div ref={box} className="relative">
      <div className="relative">
        <Search className="w-4 h-4 absolute left-3.5 top-1/2 -translate-y-1/2 text-slate-400" />
        <input className="nf-input pl-10" role="combobox" aria-expanded={open && hits.length > 0} aria-controls={listId} aria-autocomplete="list" aria-label="NCM"
          aria-invalid={invalid} placeholder="Busque por nome (ex.: cerveja) ou código" value={query}
          onFocus={() => setOpen(true)}
          onChange={e => { setQuery(e.target.value); setOpen(true); const d = onlyDigits(e.target.value); if (d.length === 8) onChange(d); else if (value) onChange(''); }}
          onKeyDown={e => {
            if (e.key === 'ArrowDown') { e.preventDefault(); setActive(a => Math.min(a + 1, hits.length - 1)); }
            if (e.key === 'ArrowUp') { e.preventDefault(); setActive(a => Math.max(a - 1, 0)); }
            if (e.key === 'Enter' && hits[active]) { e.preventDefault(); pick(hits[active].code); }
            if (e.key === 'Escape') setOpen(false);
          }} />
        {loading && open && <Loader2 className="w-4 h-4 absolute right-3.5 top-1/2 -translate-y-1/2 text-slate-400 nf-spin" />}
      </div>
      {guess && (
        <button type="button" className="mt-2 inline-flex items-center gap-1.5 text-[12.5px] font-bold text-green-800 bg-green-50 border border-green-100 rounded-full px-3 py-1.5 hover:bg-green-100" onClick={() => pick(guess.code)}>
          <Sparkles className="w-3.5 h-3.5" />Sugestão: {formatNcm(guess.code)} · {guess.label}
        </button>
      )}
      {open && hits.length > 0 && (
        <div className="nf-suggest" id={listId} role="listbox">
          {hits.map((h, i) => (
            <button key={h.code} type="button" role="option" aria-selected={i === active} data-active={i === active} onMouseEnter={() => setActive(i)} onClick={() => pick(h.code)}>
              <span className="flex items-center gap-2"><span className="nf-mono font-bold text-[13.5px]">{formatNcm(h.code)}</span>{h.curated && <span className="nf-chip" data-ok="true">mais usado</span>}</span>
              <span className="text-[12.5px] text-slate-500 leading-snug line-clamp-2">{h.description}</span>
            </button>
          ))}
          <div className="px-2.5 pt-2 pb-1 text-[11px] text-slate-400">{table ? `Tabela NCM oficial · ${table.meta.vigencia}` : 'Lista dos mais usados · carregando a tabela oficial…'}</div>
        </div>
      )}
    </div>
  );
};
