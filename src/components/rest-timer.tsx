"use client";

import { useEffect, useState } from "react";

export type Rest = { endsAt: number; total: number } | null;

const mmss = (s: number) => `${Math.floor(s / 60)}:${String(s % 60).padStart(2, "0")}`;

/**
 * Countdown based on an absolute end time, so it stays correct if the phone
 * locks or the tab is suspended between sets.
 */
export function RestTimer({ rest, onChange }: { rest: Rest; onChange: (r: Rest) => void }) {
  const [now, setNow] = useState(() => Date.now());

  useEffect(() => {
    if (!rest) return;
    const t = setInterval(() => setNow(Date.now()), 250);
    return () => clearInterval(t);
  }, [rest]);

  const left = rest ? Math.min(rest.total, Math.max(0, Math.ceil((rest.endsAt - now) / 1000))) : 0;
  const done = Boolean(rest) && left === 0;

  useEffect(() => {
    if (!done) return;
    navigator.vibrate?.([200, 100, 200]);
    const t = setTimeout(() => onChange(null), 4000);
    return () => clearTimeout(t);
  }, [done, onChange]);

  if (!rest) return null;
  const pct = Math.min(100, ((rest.total - left) / rest.total) * 100);
  const adjust = (d: number) => onChange({ ...rest, endsAt: rest.endsAt + d * 1000, total: Math.max(1, rest.total + d) });

  return (
    <div className="rounded-2xl border border-line bg-bg p-3" role="timer" aria-live="polite">
      <div className="flex items-center gap-2">
        <div className="flex-1">
          <p className="text-xs uppercase tracking-widest text-dusk">{done ? "Rest done" : "Rest"}</p>
          <p className={`font-mono text-3xl ${done ? "text-prussian" : "text-ink"}`}>{done ? "Go" : mmss(left)}</p>
        </div>
        {!done && (
          <>
            <button type="button" className="h-11 w-14 rounded-xl bg-card font-mono text-dusk" onClick={() => adjust(-15)}>−15</button>
            <button type="button" className="h-11 w-14 rounded-xl bg-card font-mono text-dusk" onClick={() => adjust(15)}>+15</button>
          </>
        )}
        <button type="button" className="h-11 px-3 text-dusk" onClick={() => onChange(null)}>{done ? "Close" : "Skip"}</button>
      </div>
      <div className="mt-2 h-1 overflow-hidden rounded-full bg-line">
        <div className="h-full rounded-full bg-lavender transition-[width] duration-200" style={{ width: `${pct}%` }} />
      </div>
    </div>
  );
}
