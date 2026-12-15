import { useRef, useState } from 'react';
import { ArrowUp, ArrowDown, Trash2, UploadCloud, Images, GripVertical } from 'lucide-react';
import { supabase } from '../../lib/supabase';
import { classifyMediaFile, readMediaDimensions, mediaRepository } from '../../repositories/mediaRepository';
import { useUnsavedChanges } from '../../lib/ui/useUnsavedChanges';
import { toPdvError } from '../pdvErrors';
import { upsertItem, reorder, deleteItem, type Item } from '../screensaver/pdvScreensaverApi';
import type { Media } from './Saver';
type Row = Media[number];
const url = (m: Row) =>
  m.public_path ? supabase.storage.from('marketing-public').getPublicUrl(m.public_path).data.publicUrl : '';
export function slides(media: Media, now: number): Item[] {
  return media
    .filter(
      (m) =>
        m.active &&
        m.asset_status === 'PUBLISHED' &&
        m.public_path &&
        (!m.starts_at || Date.parse(m.starts_at) <= now) &&
        (!m.ends_at || Date.parse(m.ends_at) > now),
    )
    .map((m) => ({ ...m, url: url(m), width_px: null, height_px: null, video_seconds: null }));
}
export function local(iso: string | null) {
  if (!iso) return '';
  const date = new Date(iso);
  return new Date(date.getTime() - date.getTimezoneOffset() * 60000).toISOString().slice(0, 16);
}
export async function validateFile(file: File) {
  const invalid = 'Use JPG, PNG, WebP, MP4 ou WebM.';
  let kind;
  try {
    kind = classifyMediaFile(file);
  } catch {
    return invalid;
  }
  const video = kind.mediaType === 'VIDEO';
  if (file.type !== (video ? 'video/' : 'image/') + (kind.extension === 'jpg' ? 'jpeg' : kind.extension))
    return invalid;
  if (!file.size) return 'Este arquivo está vazio.';
  if (file.size > (video ? 30 : 5) * 1048576)
    return video ? 'O vídeo deve ter até 30 MB.' : 'A imagem deve ter até 5 MB.';
  if (video) {
    const { durationSeconds: s } = await readMediaDimensions(file, 'VIDEO');
    if (!s || s <= 0 || !Number.isFinite(s) || s > 60) return 'Escolha um vídeo válido de até 60 segundos.';
  }
  return null;
}
export function MediaPanel({
  onEditing,
  tenant,
  media,
  set,
  seconds,
  lock,
}: {
  onEditing: (active: boolean) => void;
  tenant: string;
  media: Media;
  set: (m: Media) => void;
  seconds: number;
  lock: (v: boolean) => void;
}) {
  const [editing, setRow] = useState<Row>();
  function edit(row: Row | undefined) {
    setRow(row);
    onEditing(!!row);
  }
  const [error, fail] = useState('');
  const [progress, step] = useState('');
  const drag = useRef('');
  useUnsavedChanges(!!editing || !!progress);
  async function run(action: () => Promise<{ items: Media }>) {
    if (progress) return;
    lock(true);
    fail('');
    step('Atualizando lista…');
    try {
      set((await action()).items);
      edit(undefined);
    } catch (e) {
      fail(toPdvError(e).message);
    } finally {
      step('');
      lock(false);
    }
  }
  function upload(file: File) {
    void run(async () => {
      step('Verificando arquivo…');
      const problem = await validateFile(file);
      if (problem) throw { code: 'INVALID_INPUT', ok: false, message: problem };
      step('Enviando arquivo…');
      const asset = await mediaRepository.uploadAndPublishCreative(tenant, file);
      step('Adicionando à lista…');
      return upsertItem(tenant, {
        p_id: null,
        p_asset: asset.assetId,
        p_duration_seconds: asset.mediaType === 'IMAGE' ? Math.max(3, Math.min(30, seconds)) : null,
        p_title: file.name.slice(0, 60),
        p_active: true,
        p_starts_at: null,
        p_ends_at: null,
      });
    });
  }
  function sort(id: string, index: number) {
    const ids = media.map((m) => m.id);
    const from = ids.indexOf(id);
    if (from < 0 || index === from || editing) return;
    ids.splice(from, 1);
    ids.splice(index, 0, id);
    void run(() => reorder(tenant, ids));
  }
  function save(m: Row) {
    if (m.starts_at && m.ends_at && Date.parse(m.starts_at) >= Date.parse(m.ends_at)) {
      fail('O fim precisa ser depois do início.');
      return;
    }
    void run(() =>
      upsertItem(tenant, {
        p_id: m.id,
        p_asset: m.asset_id,
        p_title: m.title,
        p_duration_seconds: m.duration_seconds,
        p_active: m.active,
        p_starts_at: m.starts_at,
        p_ends_at: m.ends_at,
      }),
    );
  }
  return (
    <section className="ap-stack">
      <strong>Mídia do protetor · {media.length} de 10</strong>
      <p>As mudanças na lista entram em vigor imediatamente, mesmo se você descartar o rascunho.</p>
      {!media.length && (
        <div className="ap-empty">
          <Images size={36} />
          Adicione sua primeira promoção
        </div>
      )}
      {media.length < 10 && !editing && (
        <label className="ap-upload">
          <UploadCloud />
          Enviar imagem ou vídeo
          <input
            type="file"
            accept="image/jpeg,image/png,image/webp,video/mp4,video/webm"
            onChange={(e) => {
              const f = e.target.files?.[0];
              if (f) upload(f);
              e.target.value = '';
            }}
          />
        </label>
      )}
      {progress && (
        <p role="status">
          {progress}
          <progress />
        </p>
      )}
      {media.map((m, i) => (
        <article
          className="ap-media"
          key={m.id}
          draggable={!editing}
          onDragStart={() => (drag.current = m.id)}
          onDragOver={(e) => e.preventDefault()}
          onDrop={(e) => {
            e.preventDefault();
            sort(drag.current, i);
          }}
          onDragEnd={() => (drag.current = '')}
        >
          <div className="ap-row">
            <GripVertical size={16} />
            {m.public_path &&
              (m.media_type === 'IMAGE' ? (
                <img src={url(m)} alt="" />
              ) : (
                <video muted preload="metadata" src={url(m)} />
              ))}
            <strong>{m.title || 'Mídia ' + (i + 1)}</strong>
          </div>
          <small>
            {m.active ? 'Ativo' : 'Inativo'} · {m.duration_seconds ? m.duration_seconds + ' s' : 'Vídeo'}{' '}
            {m.starts_at && ' · De ' + new Date(m.starts_at).toLocaleString('pt-BR')}{' '}
            {m.ends_at && ' · Até ' + new Date(m.ends_at).toLocaleString('pt-BR')}
          </small>
          {!editing && (
            <div className="ap-row">
              <button onClick={() => edit(m)}>Editar</button>
              <button aria-label="Subir" disabled={!i} onClick={() => sort(m.id, i - 1)}>
                <ArrowUp size={17} />
              </button>
              <button aria-label="Descer" disabled={i === media.length - 1} onClick={() => sort(m.id, i + 1)}>
                <ArrowDown size={17} />
              </button>
              <button
                aria-label="Excluir mídia"
                onClick={() => {
                  if (confirm('Excluir esta mídia do protetor?')) void run(() => deleteItem(tenant, m.id));
                }}
              >
                <Trash2 size={17} />
              </button>
            </div>
          )}
          {editing?.id === m.id && (
            <form
              className="ap-stack"
              onSubmit={(e) => {
                e.preventDefault();
                save(editing);
              }}
            >
              <label>
                Título
                <input
                  maxLength={60}
                  value={editing.title ?? ''}
                  onChange={(e) => edit({ ...editing, title: e.target.value })}
                />
              </label>
              {m.media_type === 'IMAGE' && (
                <label>
                  Duração · {editing.duration_seconds} s
                  <input
                    type="range"
                    min={3}
                    max={30}
                    value={editing.duration_seconds ?? 6}
                    onChange={(e) => edit({ ...editing, duration_seconds: +e.target.value })}
                  />
                </label>
              )}
              <label className="ap-inline">
                <input
                  type="checkbox"
                  checked={editing.active}
                  onChange={(e) => edit({ ...editing, active: e.target.checked })}
                />
                Ativo
              </label>
              {(['starts_at', 'ends_at'] as const).map((k) => (
                <label key={k}>
                  {k === 'starts_at' ? 'Início' : 'Fim'} · horário local
                  <input
                    type="datetime-local"
                    value={local(editing[k])}
                    onChange={(e) =>
                      edit({
                        ...editing,
                        [k]: e.target.value ? new Date(e.target.value).toISOString() : null,
                      })
                    }
                  />
                </label>
              ))}
              <div className="ap-row">
                <button
                  type="button"
                  onClick={() => {
                    edit(undefined);
                    fail('');
                  }}
                >
                  Cancelar
                </button>
                <button className="ap-main">Salvar mídia</button>
              </div>
            </form>
          )}
        </article>
      ))}
      {error && <p role="alert">{error}</p>}
    </section>
  );
}
