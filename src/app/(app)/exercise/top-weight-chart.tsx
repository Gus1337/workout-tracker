"use client";

import { useState } from "react";
import { kg } from "@/lib/format";

/** x is a slot index in 0..slots-1; tag prefixes the selected label (e.g. "M34 W3"). */
export type ChartPoint = { x: number; kg: number; reps: number; tag?: string };
export type ChartTick = { x: number; label: string };

// Fixed coordinate space; the SVG scales to the container width (aspect ratio kept).
const W = 340, H = 190, PAD_X = 18, TOP = 34, BOTTOM = 160;
const CHAR_W = 7.8; // mono glyph width at 13px, for keeping the label inside the frame
const MIN_TICK_GAP = 32;

/**
 * Single-series line: top weight per slot (a week). Hairline solid grid, 2px line, 8px+
 * markers with a surface-coloured ring. Only the selected point is labelled (latest by
 * default); tap a column to inspect it. Dividers mark group edges (mesocycles), placed
 * between slots. When slots get too narrow for markers, only the selected one is drawn.
 */
export function TopWeightChart({ points, slots, ticks, dividers = [], label }: {
  points: ChartPoint[];
  slots: number;
  ticks: ChartTick[];
  dividers?: number[];
  label: string;
}) {
  const [selected, setSelected] = useState(points.at(-1)?.x ?? 0);
  const min = Math.min(...points.map((p) => p.kg));
  const max = Math.max(...points.map((p) => p.kg));
  const span = max - min || Math.max(1, max * 0.1);
  const lo = min - span * 0.15, hi = max + span * 0.15;
  const step = (W - 2 * PAD_X) / Math.max(1, slots - 1);
  const x = (slot: number) => PAD_X + slot * step;
  const y = (v: number) => BOTTOM - ((v - lo) / (hi - lo)) * (BOTTOM - TOP);
  const sel = points.find((p) => p.x === selected);
  const path = points.map((p, i) => `${i ? "L" : "M"}${x(p.x)},${y(p.kg)}`).join(" ");
  const dense = step < 12;

  const selText = sel ? `${sel.tag ? `${sel.tag} · ` : ""}${kg(sel.kg)} × ${sel.reps}` : "";
  const half = (selText.length * CHAR_W) / 2;
  const anchor = sel && x(sel.x) > W - half - 4 ? "end" : sel && x(sel.x) < half + 4 ? "start" : "middle";

  // Drop tick labels that would collide with the previous one.
  const shown: ChartTick[] = [];
  for (const t of ticks) {
    const prev = shown.at(-1);
    if (!prev || x(t.x) - x(prev.x) >= MIN_TICK_GAP) shown.push(t);
  }

  return (
    <svg viewBox={`0 0 ${W} ${H}`} className="mt-6 w-full" role="img" aria-label={label}>
      {[TOP, (TOP + BOTTOM) / 2, BOTTOM].map((gy) => (
        <line key={gy} x1={0} x2={W} y1={gy} y2={gy} stroke="var(--color-line)" strokeWidth={1} />
      ))}
      {dividers.map((d) => (
        <line key={d} x1={x(d)} x2={x(d)} y1={TOP - 10} y2={BOTTOM} stroke="var(--color-line)" strokeWidth={1} />
      ))}
      <path d={path} fill="none" stroke="var(--color-prussian)" strokeWidth={2} strokeLinecap="round" strokeLinejoin="round" />
      {points.map((p) => {
        const on = p.x === selected;
        if (dense && !on) return null;
        return (
          <circle key={p.x} cx={x(p.x)} cy={y(p.kg)} r={on ? 6 : 4.5}
            fill="var(--color-prussian)" stroke="var(--color-bg)" strokeWidth={2} />
        );
      })}
      {sel && (
        <text x={Math.min(W - 4, Math.max(4, x(sel.x)))} y={y(sel.kg) - 14} textAnchor={anchor}
          className="fill-ink font-mono text-[13px]">
          {selText}
        </text>
      )}
      {shown.map((t) => (
        <text key={t.x} x={x(t.x)} y={H - 6} textAnchor="middle"
          className={`font-mono text-[12px] ${t.x === selected ? "fill-ink" : "fill-dusk"}`}>{t.label}</text>
      ))}
      {Array.from({ length: slots }, (_, s) => (
        // Hit target: the whole column, much bigger than the marker.
        <rect key={s} x={x(s) - step / 2} y={0} width={step} height={H} fill="transparent"
          className="cursor-pointer" onClick={() => setSelected(s)} />
      ))}
    </svg>
  );
}
