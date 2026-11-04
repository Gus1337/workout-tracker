"use client";

import { useRouter, useSearchParams } from "next/navigation";
import { BackIcon } from "@/components/icons";
import { WithData } from "@/components/with-data";
import { kg, setsSummary } from "@/lib/format";
import { bestPerMesocycle, index, progressMesocycle, weeklyTops, weightChange } from "@/lib/selectors";
import type { Snapshot } from "@/lib/types";
import { TopWeightChart } from "./top-weight-chart";

export function Progress() {
  const id = useSearchParams().get("id") ?? "";
  return <WithData>{(v) => <ProgressView v={v} id={id} />}</WithData>;
}

function ProgressView({ v, id }: { v: Snapshot; id: string }) {
  const router = useRouter();
  const exercise = index(v).exercise.get(id);
  if (!exercise) return <main className="px-6 pt-16 text-dusk">Exercise not found.</main>;
  const meso = progressMesocycle(v, id);
  const tops = meso ? weeklyTops(v, id, meso.id) : [];
  const latest = tops.at(-1);
  const delta = weightChange(tops);
  const best = bestPerMesocycle(v, id);

  return (
    <main className="mx-auto w-full max-w-md px-6 pb-12 pt-[max(1rem,env(safe-area-inset-top))]">
      <button type="button" aria-label="Back" onClick={() => router.back()} className="-ml-3 flex h-12 w-11 items-center justify-center text-dusk">
        <BackIcon />
      </button>
      <h1 className="mt-2 text-4xl font-bold leading-tight tracking-tight">{exercise.name}</h1>
      <p className="mt-1 text-dusk">{exercise.primary_muscle} · top set per week{meso ? ` · Mesocycle ${meso.number}` : ""}</p>

      {latest ? (
        <>
          <p className="mt-6 flex items-baseline gap-3">
            <span className="font-mono text-6xl font-semibold">{kg(latest.top.weight_kg)}</span>
            <span className="text-2xl text-dusk">kg</span>
            {delta !== 0 && <span className="font-medium">{delta > 0 ? "+" : "−"}{kg(Math.abs(delta))} kg this mesocycle</span>}
          </p>
          <TopWeightChart weeks={meso!.weeks} points={tops.map((t) => ({ week: t.week, kg: t.top.weight_kg, reps: t.top.reps }))} />

          {/* History doubles as the chart's table view. */}
          <ul className="mt-6 divide-y divide-line border-y border-line">
            {[...tops].reverse().map((t) => (
              <li key={t.week} className="flex h-14 items-center justify-between">
                <span className="text-dusk">Week {t.week}</span>
                <span className="font-mono">{setsSummary(t.sets, false)}</span>
              </li>
            ))}
          </ul>
        </>
      ) : (
        <p className="mt-8 text-dusk">No sets logged yet.</p>
      )}

      {best.length > 0 && (
        <>
          <h2 className="mt-8 text-sm uppercase tracking-widest text-dusk">Best per mesocycle</h2>
          <div className="mt-3 flex flex-wrap gap-x-6 gap-y-3">
            {best.map((b) => (
              <div key={b.meso.id} className="text-center">
                <p className="font-mono text-lg">{kg(b.kg)}</p>
                <p className="text-sm text-dusk">M{b.meso.number}</p>
              </div>
            ))}
          </div>
        </>
      )}
    </main>
  );
}
