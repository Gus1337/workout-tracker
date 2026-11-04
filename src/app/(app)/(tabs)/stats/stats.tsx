"use client";

import Link from "next/link";
import { ChevronIcon } from "@/components/icons";
import { WithData } from "@/components/with-data";
import { kg } from "@/lib/format";
import { activeMesocycle, currentWeek, daysOf, index, planOf, topMover, volume, weeklyTops } from "@/lib/selectors";
import type { Snapshot } from "@/lib/types";

export function Stats() {
  return <WithData>{(v) => <StatsView v={v} />}</WithData>;
}

const num = (n: number) => String(Math.round(n * 10) / 10);

function StatsView({ v }: { v: Snapshot }) {
  const meso = activeMesocycle(v);
  if (!meso) return <main className="px-6 pt-16 text-dusk">No active mesocycle.</main>;
  const week = currentWeek(v, meso);
  const rows = volume(v, meso, week);
  const mover = topMover(v, meso);
  const ix = index(v);
  const exerciseIds = [...new Set(daysOf(v, meso.id).flatMap((d) => planOf(v, d.id).map((p) => p.exercise_id)))];

  return (
    <main className="mx-auto w-full max-w-md px-6 pt-[max(3.5rem,env(safe-area-inset-top))]">
      <p className="text-sm uppercase tracking-widest text-dusk">Week {week} so far</p>
      <h1 className="mt-1 text-5xl font-bold tracking-tight">Sets per muscle</h1>

      <ul className="mt-6 space-y-4">
        {rows.map(({ muscle, logged, planned }) => {
          const pct = planned ? Math.min(100, (logged / planned) * 100) : logged ? 100 : 0;
          const full = planned > 0 && logged >= planned;
          return (
            <li key={muscle}>
              <div className="flex items-baseline justify-between">
                <span>{muscle}</span>
                <span className="font-mono">{num(logged)} <span className="text-dusk">/ {num(planned)}</span></span>
              </div>
              <div className="mt-1.5 h-2 overflow-hidden rounded-full bg-card" role="meter"
                aria-valuemin={0} aria-valuemax={planned} aria-valuenow={logged} aria-label={`${muscle} sets`}>
                {pct > 0 && <div className={`h-full rounded-full ${full ? "bg-prussian" : "bg-lavender"}`} style={{ width: `${pct}%` }} />}
              </div>
            </li>
          );
        })}
      </ul>
      <p className="mt-4 text-sm text-dusk">Primary muscle counts 1 set, secondary 0.5.</p>

      {mover && (
        <Link href={`/exercise?id=${mover.exercise.id}`} className="mt-6 flex items-center justify-between gap-4 rounded-3xl bg-card p-5">
          <span className="min-w-0">
            <span className="block text-sm text-dusk">Top mover</span>
            <span className="block truncate font-semibold">{mover.exercise.name}</span>
          </span>
          <span className="shrink-0 font-mono">+{kg(mover.delta)} kg</span>
        </Link>
      )}

      <h2 className="mt-10 text-sm uppercase tracking-widest text-dusk">Exercises</h2>
      <ul className="mb-8 mt-2 divide-y divide-line border-y border-line">
        {exerciseIds.map((id) => {
          const e = ix.exercise.get(id);
          const top = weeklyTops(v, id, meso.id).at(-1)?.top;
          return e ? (
            <li key={id}>
              <Link href={`/exercise?id=${id}`} className="flex min-h-14 items-center justify-between gap-3 py-2">
                <span className="min-w-0">{e.name}</span>
                <span className="flex shrink-0 items-center gap-1 font-mono text-dusk">
                  {top ? `${kg(top.weight_kg)} × ${top.reps}` : "–"} <ChevronIcon />
                </span>
              </Link>
            </li>
          ) : null;
        })}
      </ul>
    </main>
  );
}
