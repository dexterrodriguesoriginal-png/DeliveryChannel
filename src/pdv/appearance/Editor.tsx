import { Gallery } from './Gallery';
import { switchModel } from './state';
import { useState, useEffect, useMemo } from 'react';
import { Undo2, Redo2, Palette, CloudCheck } from 'lucide-react';
import { useToast } from '../../context/ToastContext';
import { useUnsavedChanges } from '../../lib/ui/useUnsavedChanges';
import { getDesignAdmin, saveDraft, publish, discard } from '../design/pdvDesignApi';
import { listAdmin } from '../screensaver/pdvScreensaverApi';
import { toPdvError } from '../pdvErrors';
import { Controls, warnings, type Fields } from './Controls';
import { Saver, type Media } from './Saver';
import { MediaPanel, slides } from './MediaPanel';
import { PdvPreview } from './PdvPreview';
import { initial, edit, move, dirty, documentFor, type Admin } from './state';
import './appearance.css';
type Store = Pick<Fields, 'tenant'>;
export function LoadEditor({ tenant }: Store) {
  const [data, set] = useState<{ server: Admin; media: Media }>();
  const [error, fail] = useState('');
  const [attempt, retry] = useState(0);
  useEffect(() => {
    let live = true;
    fail('');
    Promise.all([getDesignAdmin(tenant.id), listAdmin(tenant.id)])
      .then(([server, { items }]) => {
        if (live) set({ server, media: items });
      })
      .catch((e) => {
        if (live) fail(toPdvError(e).message);
      });
    return () => {
      live = false;
    };
  }, [tenant.id, attempt]);
  if (error)
    return (
      <div className="ap ap-stack">
        <p role="alert">{error}</p>
        <button onClick={() => retry(attempt + 1)}>Tentar novamente</button>
      </div>
    );
  return data ? (
    <Editor tenant={tenant} {...data} />
  ) : (
    <div role="status" className="m-6 h-96 animate-pulse rounded-3xl bg-slate-200 p-8">
      Carregando aparência…
    </div>
  );
}
export function Editor({ tenant, server, media: seed }: Store & { server: Admin; media: Media }) {
  const [s, set] = useState(() => initial(server));
  const [retryAction, retry] = useState<'Publicar' | 'Descartar' | 'Salvar'>('Salvar');
  const [busy, task] = useState('');
  const [editingMedia, setEditingMedia] = useState(false);
  const [locked, lock] = useState(false);
  const [error, fail] = useState('');
  const [tab, pick] = useState('Marca');
  const [preview, view] = useState(false);
  const [media, update] = useState(seed);
  const [now, tick] = useState(Date.now);
  const { showToast } = useToast();
  const d = s.current;
  const id = tenant.id;
  const valid = !!documentFor(d);
  const pending = dirty(s);
  const idle = tab === 'Tela parada';
  const items = useMemo(() => slides(media, now), [media, now]);
  useEffect(() => {
    const timer = setInterval(() => tick(Date.now()), 30000);
    return () => clearInterval(timer);
  }, []);
  useUnsavedChanges(pending || !!busy || locked);
  async function perform(action: 'Publicar' | 'Descartar' | 'Salvar') {
    if (busy) return;
    const doc = documentFor(d);
    if (action !== 'Descartar' && !doc) return;
    if (
      action !== 'Salvar' &&
      !confirm(
        action === 'Publicar'
          ? 'Publicar esta aparência em todos os caixas?'
          : 'Descartar o rascunho e voltar à aparência publicada?',
      )
    )
      return;
    retry(action);
    task(action);
    fail('');
    try {
      if (action === 'Descartar') {
        set(initial(await discard(id)));
        showToast({ type: 'success', title: 'Rascunho descartado' });
      } else if (doc) {
        const saved = await saveDraft(id, doc);
        if (saved.version !== s.server.version && !(s.server.version === 0 && saved.version === 1)) {
          set((prev) => ({ ...prev, server: saved, saved: d }));
          fail('Outra versão foi publicada. Mantivemos seu rascunho. Confira antes de publicar.');
          return;
        }
        set((prev) => ({ ...prev, server: saved, saved: d }));
        if (action === 'Publicar') {
          const result = await publish(id, saved.version);
          set(initial(result));
          showToast({ type: 'success', title: 'Versão ' + result.version + ' publicada' });
        }
      }
    } catch (e) {
      const problem = toPdvError(e);
      fail(problem.message);
      if (problem.code === 'VERSION_CONFLICT') {
        try {
          const fresh = initial(await getDesignAdmin(id));
          set((prev) => ({ ...fresh, current: prev.current, past: prev.past, future: prev.future }));
          fail('A versão publicada mudou. Mantivemos suas alterações aqui. Revise e tente de novo.');
        } catch {
          fail('Não foi possível atualizar a versão. Suas alterações continuam aqui.');
        }
      }
    } finally {
      task('');
    }
  }
  useEffect(() => {
    if (!pending || !valid || busy || error) return;
    const timer = setTimeout(() => void perform('Salvar'), 1500);
    return () => clearTimeout(timer);
  }, [s, valid, pending, busy, error]);
  const fields = {
    tenant,
    d,
    change: (next: Fields['d']) => {
      fail('');
      set((prev) => edit(prev, next));
    },
  };
  const changed = pending || !!s.server.draft;
  const warning = warnings(d);
  return (
    <div className="ap">
      <header className="ap-row">
        <div>
          <small>Ferramentas / PDV · Versão {s.server.version}</small>
          <h1>
            <Palette /> Aparência do PDV
          </h1>
        </div>
        <div className="ap-row">
          <button
            aria-label="Desfazer"
            disabled={locked || !!busy || !s.past.length}
            onClick={() => {
              fail('');
              set(move(s, true));
            }}
          >
            <Undo2 size={18} />
          </button>
          <button
            aria-label="Refazer"
            disabled={locked || !!busy || !s.future.length}
            onClick={() => {
              fail('');
              set(move(s, false));
            }}
          >
            <Redo2 size={18} />
          </button>
        </div>
      </header>
      <Gallery tenant={tenant} d={d} disabled={locked || !!busy} choose={(model, reset) => {
        fail('');
        set(edit(s, switchModel(d, model, reset), model, reset));
      }} />
      <div className="ap-row ap-mobile">
        <button aria-pressed={!preview} onClick={() => view(false)}>
          Controles
        </button>
        <button aria-pressed={preview} onClick={() => view(true)}>
          Prévia
        </button>
      </div>
      <div className="ap-grid" data-preview={preview}>
        <fieldset className="ap-stack ap-panel" disabled={locked || (!!busy && busy !== 'Salvar')}>
          <div className="ap-row ap-tabs">
            {['Marca', 'Cores', 'Layout', 'Tela parada'].map((t) => (
              <button
                key={t}
                aria-pressed={tab === t}
                onClick={() => {
                  if (tab === t) return;
                  if (editingMedia && !confirm('Sair sem salvar as alterações desta mídia?')) return;
                  setEditingMedia(false);
                  pick(t);
                }}
              >
                {t}
              </button>
            ))}
          </div>
          {idle ? (
            <>
              <Saver {...fields} media={media} items={items} />
              <MediaPanel
                onEditing={setEditingMedia}
                tenant={id}
                media={media}
                set={update}
                seconds={d.screensaver.images.image_seconds}
                lock={lock}
              />
            </>
          ) : (
            <Controls {...fields} tab={tab} lock={lock} />
          )}
        </fieldset>
        <PdvPreview {...fields} items={items} idle={idle} />
      </div>
      <footer className="ap-row">
        {!valid ? (
          <p role="alert">
            {warning ? 'Aumente o contraste entre ' + warning + '.' : 'Confira os valores antes de salvar.'}
          </p>
        ) : error ? (
          <p role="alert">
            {error} <button onClick={() => void perform(retryAction)}>Tentar de novo</button>
          </p>
        ) : (
          <span role="status">
            <CloudCheck size={17} />
            {busy
              ? 'Salvando…'
              : pending
                ? 'Alterações pendentes'
                : changed
                  ? 'Rascunho salvo'
                  : 'Versão publicada'}
          </span>
        )}
        <button
          disabled={editingMedia || locked || !!busy || !changed}
          onClick={() => void perform('Descartar')}
        >
          Descartar
        </button>
        <button
          className="ap-main"
          disabled={editingMedia || locked || !!busy || !valid || !changed}
          onClick={() => void perform('Publicar')}
        >
          Publicar
        </button>
      </footer>
    </div>
  );
}
