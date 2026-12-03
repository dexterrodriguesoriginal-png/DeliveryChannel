import React, { useState } from 'react';

/** Atalhos nomeados (convenção CSS: o ângulo aponta para onde a 1ª cor “corre”). */
export const DIRECTION_PRESETS = [
  { id: 'top-bottom', label: 'De cima para baixo', angle: 180 },
  { id: 'left-right', label: 'Da esquerda para a direita', angle: 90 },
  { id: 'diagonal-right', label: 'Diagonal para a direita', angle: 135 },
  { id: 'diagonal-left', label: 'Diagonal para a esquerda', angle: 225 },
] as const;

/** Normaliza qualquer entrada para um ângulo inteiro entre 0 e 360. */
export function normalizeAngle(v: unknown, fallback = 135): number {
  const n = Math.round(Number(v));
  if (!Number.isFinite(n)) return fallback;
  return Math.min(360, Math.max(0, n));
}

/** Ângulo do gradiente linear: slider 0–360°, atalhos e campo numérico (mesmo valor nos três). */
export type DirectionPresetId = (typeof DIRECTION_PRESETS)[number]['id'];

/**
 * Entrega 7: o atalho clicado fica marcado mesmo quando o dono ajusta o ângulo pelo slider ou pelo campo
 * (o slider não “volta” para o ângulo do atalho). Sem clique, marca o atalho que coincide com o ângulo salvo.
 */
export function GradientAngleControl({ angle, onChange }: { angle: number | undefined; onChange: (angle: number) => void }) {
  const value = normalizeAngle(angle);
  const [picked, setPicked] = useState<DirectionPresetId | null>(null);
  const selectedId: DirectionPresetId | null = picked ?? DIRECTION_PRESETS.find((preset) => preset.angle === value)?.id ?? null;
  const selected = DIRECTION_PRESETS.find((preset) => preset.id === selectedId) ?? null;
  return (
    <div className="space-y-2" data-testid="gradient-angle-control">
      <div className="flex items-center justify-between gap-2">
        <label htmlFor="gradient-angle-range" className="text-[11px] font-bold text-gray-600">Direção do gradiente</label>
        <div className="flex items-center gap-1">
          <input
            data-testid="gradient-angle-input"
            type="number" min={0} max={360} step={1} inputMode="numeric"
            aria-label="Ângulo em graus"
            value={value}
            onChange={(e) => onChange(normalizeAngle(e.target.value, value))}
            className="w-16 rounded-lg border border-gray-300 px-2 py-1 text-right text-xs font-semibold tabular-nums"
          />
          <span className="text-xs text-gray-500">°</span>
        </div>
      </div>
      <input
        id="gradient-angle-range"
        data-testid="gradient-angle-range"
        type="range" min={0} max={360} step={1}
        value={value}
        onChange={(e) => onChange(normalizeAngle(e.target.value, value))}
        className="w-full accent-emerald-700"
      />
      <div className="grid grid-cols-2 gap-1.5 sm:grid-cols-4" role="group" aria-label="Atalhos de direção">
        {DIRECTION_PRESETS.map((preset) => (
          <button
            key={preset.id} type="button" data-testid={`gradient-direction-${preset.id}`}
            aria-pressed={selectedId === preset.id}
            aria-label={preset.label}
            onClick={() => { setPicked(preset.id); onChange(preset.angle); }}
            className={`flex min-h-11 items-center justify-center gap-1.5 rounded-xl border px-2 py-1.5 text-center text-[11px] font-bold leading-tight transition ${selectedId === preset.id ? 'border-emerald-700 bg-emerald-700 text-white' : 'border-gray-200 bg-white text-gray-700 hover:border-gray-400'}`}
          >
            <span aria-hidden="true" className="inline-block text-sm" style={{ transform: `rotate(${preset.angle}deg)` }}>↑</span>
            <span>{preset.label}</span>
          </button>
        ))}
      </div>
      {selected && selected.angle !== value && (
        <p data-testid="gradient-angle-adjusted" className="text-[11px] text-gray-500">{selected.label}, ajustado para {value}°</p>
      )}
      {!selected && (
        <p data-testid="gradient-angle-custom" className="text-[11px] text-gray-500">Ângulo personalizado: {value}°</p>
      )}
    </div>
  );
}
