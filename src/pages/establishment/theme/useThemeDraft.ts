import { useCallback, useEffect, useMemo, useReducer } from 'react';
import { TenantTheme } from '../../../types';
import { StoreTemplate, ThemeTokens } from '../../../types/theme';
import { themeToTokens, tokensToTheme } from '../../../lib/theme/themeEngine';

import { systemBarsFromTokens } from '../../../lib/pwa/systemBars';

export type BarLocks = { status: boolean; nav: boolean };
export function templateTokens(template: StoreTemplate, previous: ThemeTokens, enabled: BarLocks = { status: false, nav: false }): ThemeTokens {
  const next = copy(template.tokens);
  const old = systemBarsFromTokens(previous);
  const incoming = systemBarsFromTokens(next);
  return { ...next, meta: { ...next.meta, logoConfirmedUrl: previous.meta?.logoConfirmedUrl, templateId: template.id, appTabBarColor: next.meta?.appTabBarColor ?? null,
    systemBars: { ...next.meta?.systemBars, statusBarColor: enabled.status ? incoming.status : old.status, navBarColor: enabled.nav ? incoming.nav : old.nav } } };
}

const copy = <T>(value: T): T => JSON.parse(JSON.stringify(value));
const equal = (a: TenantTheme, b: TenantTheme) => JSON.stringify(a) === JSON.stringify(b);
interface DraftState {
  storeId?: string;
  saved: TenantTheme;
  draft: TenantTheme;
  history: TenantTheme[];
}
const storageKey = (storeId: string) => `deliverychannel_theme_draft_${storeId}`;

function initialDraft(saved: TenantTheme, storeId?: string): DraftState {
  const initial = { storeId, saved: copy(saved), draft: copy(saved), history: [] as TenantTheme[] };
  if (!storeId) return initial;
  try {
    const raw = localStorage.getItem(storageKey(storeId));
    if (raw) {
      const cached = JSON.parse(raw) as Pick<DraftState, 'saved' | 'draft' | 'history'>;
      if (cached.saved && cached.draft && equal(cached.saved, saved) && !equal(cached.draft, saved)) {
        return { ...initial, draft: cached.draft, history: Array.isArray(cached.history) ? cached.history.slice(-50) : [] };
      }
    }
  } catch { /* armazenamento indisponível ou inválido */ }
  return initial;
}

type Action =
  | { type: 'switch'; value: DraftState }
  | { type: 'edit'; value: React.SetStateAction<TenantTheme> }
  | { type: 'undo' | 'cancel' }
  | { type: 'saved'; value: TenantTheme; submitted: TenantTheme }
  | { type: 'external'; value: TenantTheme };
function reducer(state: DraftState, action: Action): DraftState {
  switch (action.type) {
    case 'switch': return action.value;
    case 'edit': {
      const next = typeof action.value === 'function' ? action.value(state.draft) : action.value;
      if (equal(next, state.draft)) return state;
      return { ...state, draft: copy(next), history: [...state.history.slice(-49), state.draft] };
    }
    case 'undo':
      return state.history.length
        ? { ...state, draft: state.history.at(-1)!, history: state.history.slice(0, -1) }
        : state;
    case 'cancel':
      return { ...state, draft: copy(state.saved), history: [] };
    case 'saved':
      return {
        storeId: state.storeId,
        saved: copy(action.value),
        draft: equal(state.draft, action.submitted) ? copy(action.value) : state.draft,
        history: [],
      };
    case 'external': {
      if (equal(state.saved, action.value)) return state;
      return {
        storeId: state.storeId,
        saved: copy(action.value),
        draft: equal(state.draft, state.saved) ? copy(action.value) : state.draft,
        history: [],
      };
    }
  }
}

/** A tenant-scoped draft. Applying a model never writes to the backend. */
export function useThemeDraft(savedTheme: TenantTheme, storeId?: string) {
  const [state, dispatch] = useReducer(reducer, savedTheme, saved => initialDraft(saved, storeId));
  if (state.storeId !== storeId) {
    dispatch({ type: 'switch', value: initialDraft(savedTheme, storeId) });
  }
  useEffect(() => {
    if (!storeId || state.storeId !== storeId) return;
    try {
      if (equal(state.draft, state.saved)) localStorage.removeItem(storageKey(storeId));
      else localStorage.setItem(storageKey(storeId), JSON.stringify({ saved: state.saved, draft: state.draft, history: state.history }));
    } catch { /* mantém o rascunho em memória */ }
  }, [state, storeId]);
  useEffect(() => {
    dispatch({ type: 'external', value: savedTheme });
  }, [savedTheme, storeId]);
  const setDraftTheme = useCallback(
    (value: React.SetStateAction<TenantTheme>) => dispatch({ type: 'edit', value }),
    []
  );
  const draftTokens = useMemo(() => themeToTokens(state.draft), [state.draft]);
  const updateTokens = useCallback(
    (fn: (tokens: ThemeTokens) => ThemeTokens) => {
      setDraftTheme((prev) => tokensToTheme(fn(themeToTokens(prev)), prev));
    },
    [setDraftTheme]
  );
  const applyTemplate = useCallback(
    (template: StoreTemplate, enabled?: BarLocks) => {
      updateTokens(previous => templateTokens(template, previous, enabled));
    },
    [updateTokens]
  );
  return {
    draftTheme: state.draft,
    draftTokens,
    setDraftTheme,
    updateTokens,
    applyTemplate,
    isDirty: !equal(state.draft, state.saved),
    canUndo: state.history.length > 0,
    undo: () => dispatch({ type: 'undo' }),
    cancel: () => dispatch({ type: 'cancel' }),
    markSaved: (value: TenantTheme, submitted: TenantTheme) =>
      dispatch({ type: 'saved', value, submitted }),
  };
}
