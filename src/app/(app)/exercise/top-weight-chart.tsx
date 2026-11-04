"use client";

import { useState } from "react";
import { kg } from "@/lib/format";

type Point = { week: number; kg: number; reps: number };

// Fixed coordinate space; the SVG scales to the container width (aspect ratio kept).
const W = 340, H = 190, PAD_X = 18, TOP = 34, BOTTOM = 160;

/**
 * Single-series line: top weight per week. Hairline solid grid, 2px line, 8px+ markers
 * with a surface-coloured ring. Only the selected point is labelled (latest by default);
 * tap a week to inspect it.
 */
export function TopWeightChart({ points, weeks }: { points: Point[]; weeks: number }) {
  const [selected, setSelected] = useState(points.at(-1)?.week ?? 1);
  const min = Math.min(...points.map((p) => p.kg));
  const max = Math.max(...points.map((p) => p.kg));
  const span = max - min || Math.max(1, max * 0.1);
  const lo = min - span * 0.15, hi = max + span * 0.15;
  const x = (week: number) => PAD_X + ((week - 1) / Math.max(1, weeks - 1)) * (W - 2 * PAD_X);
  const y = (v: number) => BOTTOM - ((v - lo) / (hi - lo)) * (BOTTOM - TOP);
  const sel = points.find((p) => p.week === selected);
  const path = points.map((p, i) => `${i ? "L" : "M"}${x(p.week)},${y(p.kg)}`).join(" ");
  const colW = (W - 2 * PAD_X) / Math.max(1, weeks - 1);

  return (
    <svg viewBox={`0 0 ${W} ${H}`} className="mt-6 w-full" role="img"
      aria-label={`Top weight per week: ${points.map((p) => `week ${p.week} ${kg(p.kg)} kg`).join(", ")}`}>
      {[TOP, (TOP + BOTTOM) / 2, BOTTOM].map((gy) => (
        <line key={gy} x1={0} x2={W} y1={gy} y2={gy} stroke="var(--color-line)" strokeWidth={1} />
      ))}
      <path d={path} fill="none" stroke="var(--color-prussian)" strokeWidth={2} strokeLinecap="round" strokeLinejoin="round" />
      {points.map((p) => {
        const on = p.week === selected;
        return (
          <circle key={p.week} cx={x(p.week)} cy={y(p.kg)} r={on ? 6 : 4.5}
            fill="var(--color-prussian)" stroke="var(--color-bg)" strokeWidth={2} />
        );
      })}
      {sel && (
        <text x={Math.min(W - 4, Math.max(4, x(sel.week)))} y={y(sel.kg) - 14}
          textAnchor={x(sel.week) > W - 50 ? "end" : x(sel.week) < 50 ? "start" : "middle"}
          className="fill-ink font-mono text-[13px]">
          {kg(sel.kg)} × {sel.reps}
        </text>
      )}
      {Array.from({ length: weeks }, (_, i) => i + 1).map((w) => (
        <g key={w} onClick={() => setSelected(w)} className="cursor-pointer">
          {/* Hit target: the whole column, much bigger than the marker. */}
          <rect x={x(w) - colW / 2} y={0} width={colW} height={H} fill="transparent" />
          <text x={x(w)} y={H - 6} textAnchor="middle"
            className={`font-mono text-[12px] ${w === selected ? "fill-ink" : "fill-dusk"}`}>W{w}</text>
        </g>
      ))}
    </svg>
  );
}
