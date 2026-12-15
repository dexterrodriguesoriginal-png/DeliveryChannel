import React, { useState } from 'react';
import {
  money,
  decimal,
  metrics,
  type Metric,
} from '../../repositories/salesReport';
type Props = {
  format?: (v: number) => string;
  overlays?: { name: string; values: number[] }[];
  label: string;
  points: { name: string; value: number }[];
};
const palette = [
  '#0d9488',
  '#6366f1',
  '#d97706',
  '#db2777',
  '#0284c7',
  '#9333ea',
];
function Plot({
  format = money,
  overlays = [],
  label,
  points,
  kind,
}: Props & { kind: 'bar' | 'line' | 'donut' | 'spark' }) {
  const [focus, setFocus] = useState<number | null>(null);
  if (!points.length) return <p>Sem movimento</p>;
  const values = points.map((p) => p.value);
  const scale = values.concat(...overlays.map((o) => o.values));
  const min = Math.min(0, ...scale),
    max = Math.max(0, ...scale),
    range = max - min || 1;
  const sum = values.reduce((a, b) => a + Math.max(0, b), 0);
  const x = (i: number) =>
    points.length === 1 ? 160 : 8 + (304 * i) / (points.length - 1);
  const y = (n: number) => 116 - ((n - min) * 106) / range;
  const describe = (i: number) =>
    points[i].name +
    ' · ' +
    format(values[i]) +
    overlays.map((o) => ' · ' + o.name + ' ' + format(o.values[i])).join('');
  const active = focus === null ? null : Math.min(focus, points.length - 1);
  const donut = kind === 'donut',
    bar = kind === 'bar',
    spark = kind === 'spark';
  const height = bar ? points.length * 32 : 128;
  const summary =
    points.length <= 6
      ? points.map((_, i) => describe(i)).join(', ')
      : points.length +
        ' períodos, pico em ' +
        describe(values.indexOf(Math.max(...values)));
  return (
    <figure className="relative min-w-0">
      <svg
        role="img"
        aria-label={label + ' — ' + summary + '. Use as setas para navegar.'}
        tabIndex={0}
        className={
          donut
            ? 'mx-auto h-40 w-40'
            : 'w-full ' + (spark ? 'h-12' : 'max-h-64')
        }
        viewBox={donut ? '0 0 128 128' : '0 0 320 ' + height}
        onFocus={() => setFocus(0)}
        onBlur={() => setFocus(null)}
        onMouseLeave={() => setFocus(null)}
        onKeyDown={(e) => {
          if (['ArrowLeft', 'ArrowRight'].includes(e.key)) {
            e.preventDefault();
            setFocus(
              ((active ?? 0) +
                (e.key === 'ArrowRight' ? 1 : -1) +
                points.length) %
                points.length,
            );
          }
        }}
      >
        {donut ? (
          <circle
            cx="64"
            cy="64"
            r="48"
            fill="none"
            stroke="currentColor"
            opacity=".1"
            strokeWidth="20"
          />
        ) : (
          !bar && (
            <>
              {!spark &&
                [0, 0.5, 1].map((t) => (
                  <path
                    key={t}
                    d={'M8 ' + y(min + t * range) + 'h304'}
                    stroke="currentColor"
                    strokeDasharray="3 4"
                    opacity=".16"
                  />
                ))}
              {overlays.map((o, j) => (
                <g key={o.name}>
                  <polyline
                    fill="none"
                    stroke={palette[j + 1]}
                    strokeWidth="2"
                    points={o.values.map((v, i) => x(i) + ',' + y(v)).join(' ')}
                  />
                  {o.values.length === 1 && (
                    <circle
                      cx={160}
                      cy={y(o.values[0])}
                      r={3}
                      fill={palette[j + 1]}
                    />
                  )}
                </g>
              ))}
              <polyline
                fill="none"
                stroke="#0d9488"
                strokeWidth="2.5"
                points={values.map((v, i) => x(i) + ',' + y(v)).join(' ')}
              />
            </>
          )
        )}
        {values.map((v, i) => (
          <g
            key={i}
            onMouseEnter={() => setFocus(i)}
            onClick={() => setFocus(i)}
            opacity={active !== null && active !== i ? 0.7 : 1}
          >
            {donut ? (
              <circle
                cx="64"
                cy="64"
                r="48"
                fill="none"
                stroke={palette[i]}
                strokeWidth={active === i ? 24 : 20}
                pathLength="100"
                transform="rotate(-90 64 64)"
                strokeDasharray={(100 * Math.max(v, 0)) / (sum || 1) + ' 100'}
                strokeDashoffset={
                  (-100 *
                    values
                      .slice(0, i)
                      .reduce((a, b) => a + Math.max(b, 0), 0)) /
                  (sum || 1)
                }
              />
            ) : bar ? (
              <g
                transform={'translate(0 ' + i * 32 + ')'}
                fill="currentColor"
                fontSize="12"
              >
                <text y="12">{points[i].name}</text>
                <text x="318" y="12" textAnchor="end">
                  {format(v)}
                </text>
                <rect y="18" width="320" height="7" rx="3" opacity=".08" />
                <rect
                  y="18"
                  x={(320 * (Math.min(v, 0) - min)) / range}
                  width={(320 * Math.abs(v)) / range}
                  height="7"
                  rx="3"
                  fill="#0d9488"
                />
              </g>
            ) : (
              <>
                <circle
                  cx={x(i)}
                  cy={y(v)}
                  r={active === i ? 5 : points.length < 32 ? 3 : 0}
                  fill="#0d9488"
                />
                <rect
                  x={x(i) - 152 / Math.max(1, points.length - 1)}
                  width={304 / Math.max(1, points.length - 1)}
                  height="128"
                  fill="transparent"
                />
              </>
            )}
          </g>
        ))}
      </svg>
      {active !== null && (
        <output className="absolute top-0 left-0 rounded-lg bg-slate-900 p-2 text-xs text-white print:hidden">
          {describe(active)}
        </output>
      )}
      {donut &&
        points.map((p, i) => (
          <figcaption
            className="flex items-center gap-2 py-1 text-sm"
            key={p.name}
          >
            <span
              className="size-3 rounded-full"
              style={{ background: palette[i] }}
            />
            {p.name}
            <b className="ml-auto">{format(p.value)}</b>
          </figcaption>
        ))}
      {kind === 'line' && (
        <figcaption className="flex justify-between text-xs">
          <span>{points[0].name}</span>
          <span>{points.at(-1)?.name}</span>
        </figcaption>
      )}
    </figure>
  );
}
export const Line = (p: Props) => <Plot {...p} kind="line" />;
export const Bar = (p: Props) => <Plot {...p} kind="bar" />;
export const Donut = (p: Props) => <Plot {...p} kind="donut" />;
export const Sparkline = (p: Props) => <Plot {...p} kind="spark" />;
export function Indicator({
  display,
  metric,
  title,
  tone,
  count,
  inverse,
  value,
  delta,
  children,
}: {
  display?: string;
  metric?: Metric;
  title?: string;
  tone?: string;
  count?: boolean;
  inverse?: boolean;
  value: number;
  delta?: number | null;
  children?: React.ReactNode;
}) {
  return (
    <article className="rounded-2xl border border-slate-200 bg-white p-4 shadow-sm dark:border-slate-700 dark:bg-slate-900">
      <h3 className="text-sm font-medium">
        {title ?? (metric && metrics[metric])}
      </h3>
      <strong
        className={
          'my-2 block break-words text-2xl tracking-tight tabular-nums ' +
          (tone ?? '')
        }
      >
        {display ??
          (count ||
          ['orders', 'customers', 'items_per_sale'].includes(metric ?? '')
            ? decimal(value)
            : money(value))}
      </strong>
      {delta !== undefined && (
        <span
          className={
            delta == null || delta === 0
              ? 'text-xs'
              : delta > 0 !== (inverse || metric === 'returns')
                ? 'text-sm text-emerald-700 dark:text-emerald-400'
                : 'text-sm text-rose-700 dark:text-rose-400'
          }
        >
          {delta == null
            ? 'Sem base anterior'
            : (delta > 0 ? '+' : '') + decimal(delta) + '%'}
        </span>
      )}
      {children}
    </article>
  );
}
