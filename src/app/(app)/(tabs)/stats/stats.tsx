"use client";

import Link from "next/link";
import { ChevronIcon } from "@/components/icons";
import { RangeToggle, useRange, withRange } from "@/components/range-toggle";
import { WithData } from "@/components/with-data";
import { exerciseLabel, kg } from "@/lib/format";
import { activeMesocycle, allTimeBest, currentWeek, rangeTops, statsExercises, topMover, volume, weightChange } from "@/lib/selectors";
import type { Snapshot } from "@/lib/types";

export function Stats() {
  return <WithData>{(v) => <StatsView v={v} />}</WithData>;
}

const num = (n: number) => String(Math.round(n * 10) / 10);

const signed = (n: number) => `${n > 0 ? "+" : "−"}${kg(Math.abs(n))}`;

function StatsView({ v }: { v: Snapshot }) {
  const [range, setRange] = useRange();
  const meso = activeMesocycle(v);
  if (!meso) {
    return (
      <main className="px-6 pt-16 text-dusk">
        No active mesocycle.
        <LibraryLink />
      </main>
    );
  }
  const week = currentWeek(v, meso);
  const rows = volume(v, meso, week);
  const exercises = statsExercises(v, meso, range);
  const mover = topMover(v, exercises.map((e) => e.id), range, meso);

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

      <h2 className="mt-10 text-sm uppercase tracking-widest text-dusk">Progress</h2>
      <RangeToggle value={range} onChange={setRange} className="mt-3" />

      {mover && (
        <Link href={withRange(`/exercise?id=${mover.exercise.id}`, range)} className="mt-4 flex items-center justify-between gap-4 rounded-3xl bg-card p-5">
          <span className="min-w-0">
            <span className="block text-sm text-dusk">Top mover {range === "lifetime" ? "all-time" : "this mesocycle"}</span>
            <span className="block truncate font-semibold">{exerciseLabel(mover.exercise)}</span>
          </span>
          <span className="shrink-0 font-mono">+{kg(mover.delta)} kg</span>
        </Link>
      )}

      {/* Mesocycle: latest top set. Lifetime: best set ever. Both with the change over the range. */}
      <ul className="mb-4 mt-4 divide-y divide-line border-y border-line">
        {exercises.map((e) => {
          const tops = rangeTops(v, e.id, range, meso);
          const top = range === "lifetime" ? allTimeBest(tops)?.top : tops.at(-1)?.top;
          const delta = weightChange(tops);
          return (
            <li key={e.id}>
              <Link href={withRange(`/exercise?id=${e.id}`, range)} className="flex min-h-14 items-center justify-between gap-3 py-2">
                <span className="min-w-0">{exerciseLabel(e)}</span>
                <span className="flex shrink-0 items-center gap-1 font-mono text-dusk">
                  {delta !== 0 && <span className="mr-1 text-sm">{signed(delta)}</span>}
                  <span className="text-ink">{top ? `${kg(top.weight_kg)} × ${top.reps}` : "–"}</span> <ChevronIcon />
                </span>
              </Link>
            </li>
          );
        })}
      </ul>
      <LibraryLink />
    </main>
  );
}

function LibraryLink() {
  return (
    <Link href="/exercise" className="mb-8 mt-2 flex h-14 items-center justify-between rounded-3xl bg-card px-5 font-semibold text-ink">
      All exercises <ChevronIcon />
    </Link>
  );
}
