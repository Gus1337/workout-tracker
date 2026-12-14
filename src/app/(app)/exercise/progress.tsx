"use client";

import Link from "next/link";
import { useRouter, useSearchParams } from "next/navigation";
import { useState } from "react";
import { ExerciseForm } from "@/components/exercise-form";
import { BackIcon } from "@/components/icons";
import { RangeToggle, useRange } from "@/components/range-toggle";
import { WithData } from "@/components/with-data";
import { exerciseLabel, kg, setsSummary, shortDate } from "@/lib/format";
import {
  allTimeBest, bestPerMesocycle, index, isFreestyle, lifetimeTops, progressMesocycle, weeklyTops, weightChange, type WeekTop,
} from "@/lib/selectors";
import type { Mesocycle, Snapshot } from "@/lib/types";
import { setArchived } from "@/lib/plan-actions";
import { ExerciseLibrary } from "./library";
import { TopWeightChart, type ChartTick } from "./top-weight-chart";

/** /exercise is the library; /exercise?id=<id> is one exercise's progress and settings. */
export function Progress() {
  const id = useSearchParams().get("id");
  if (!id) return <ExerciseLibrary />;
  return <WithData>{(v) => <ProgressView key={id} v={v} id={id} />}</WithData>;
}

function ProgressView({ v, id }: { v: Snapshot; id: string }) {
  const router = useRouter();
  const [range, setRange] = useRange();
  const [editing, setEditing] = useState(false);
  const ix = index(v);
  const exercise = ix.exercise.get(id);
  if (!exercise) return <main className="px-6 pt-16 text-dusk">Exercise not found.</main>;
  const meso = progressMesocycle(v, id);
  const gym = exercise.gym_id ? ix.gym.get(exercise.gym_id)?.name : undefined;

  return (
    <main className="mx-auto w-full max-w-md px-6 pb-12 pt-[max(1rem,env(safe-area-inset-top))]">
      <div className="flex h-12 items-center justify-between">
        <button type="button" aria-label="Back" onClick={() => router.back()} className="-ml-3 flex h-12 w-11 items-center justify-center text-dusk">
          <BackIcon />
        </button>
        <button type="button" onClick={() => setEditing(!editing)} className="-mr-1 h-11 px-1 font-semibold text-prussian">
          {editing ? "Close" : "Edit"}
        </button>
      </div>
      <h1 className="mt-2 text-4xl font-bold leading-tight tracking-tight">{exerciseLabel(exercise)}</h1>
      {exercise.archived && <p className="mt-1 text-sm font-medium text-dusk">Archived · hidden from the library and pickers</p>}
      {editing && (
        <div className="mt-4 rounded-3xl bg-card p-4">
          <ExerciseForm v={v} exercise={exercise} onDone={() => setEditing(false)} />
          <button type="button" className="mt-3 h-11 w-full text-sm text-dusk"
            onClick={() => {
              if (exercise.archived || confirm(`Archive ${exerciseLabel(exercise)}? It disappears from the library and pickers; its history stays.`)) {
                void setArchived(exercise, !exercise.archived);
                setEditing(false);
              }
            }}>
            {exercise.archived ? "Restore exercise" : "Archive exercise"}
          </button>
        </div>
      )}
      <p className="mt-1 text-dusk">
        {exercise.primary_muscle}{gym ? ` · ${gym}` : ""} · top set per week
        {range === "lifetime" ? " · all mesocycles" : meso ? ` · Mesocycle ${meso.number}` : ""}
      </p>
      <RangeToggle value={range} onChange={setRange} className="mt-5" />

      {range === "lifetime" ? <LifetimeView v={v} id={id} /> : <MesoView v={v} id={id} meso={meso} />}
    </main>
  );
}

const Empty = () => <p className="mt-8 text-dusk">No sets logged yet.</p>;

function Headline({ tops, suffix }: { tops: WeekTop[]; suffix: string }) {
  const latest = tops.at(-1)!;
  const delta = weightChange(tops);
  return (
    <p className="mt-6 flex items-baseline gap-3">
      <span className="font-mono text-6xl font-semibold">{kg(latest.top.weight_kg)}</span>
      <span className="text-2xl text-dusk">kg</span>
      {delta !== 0 && <span className="font-medium">{delta > 0 ? "+" : "−"}{kg(Math.abs(delta))} kg {suffix}</span>}
    </p>
  );
}

/** "Week 3" in a mesocycle, else the date of the freestyle workout. */
const when = (t: WeekTop) => (t.week ? `Week ${t.week}` : t.at ? shortDate(t.at) : "Freestyle");

/** A history line; a freestyle workout's line opens it, so it can be reviewed or corrected. */
function HistoryRow({ v, t }: { v: Snapshot; t: WeekTop }) {
  const session = index(v).session.get(t.top.session_id);
  const body = (
    <>
      <span className="text-dusk">{when(t)}{t.week && session && isFreestyle(session) ? " · freestyle" : ""}</span>
      <span className="font-mono">{setsSummary(t.sets, false)}</span>
    </>
  );
  return (
    <li>
      {session && isFreestyle(session) ? (
        <Link href={`/log?session=${session.id}`} className="flex h-14 items-center justify-between">{body}</Link>
      ) : (
        <div className="flex h-14 items-center justify-between">{body}</div>
      )}
    </li>
  );
}

function MesoView({ v, id, meso }: { v: Snapshot; id: string; meso: Mesocycle | null }) {
  const tops = meso ? weeklyTops(v, id, meso.id) : [];
  if (!meso || !tops.length) return <Empty />;
  const weeks = Array.from({ length: meso.weeks }, (_, i) => ({ x: i, label: `W${i + 1}` }));

  return (
    <>
      <Headline tops={tops} suffix="this mesocycle" />
      <TopWeightChart slots={meso.weeks} ticks={weeks}
        points={tops.map((t) => ({ x: (t.week ?? 1) - 1, kg: t.top.weight_kg, reps: t.top.reps }))}
        label={`Top weight per week: ${tops.map((t) => `week ${t.week} ${kg(t.top.weight_kg)} kg`).join(", ")}`} />

      {/* History doubles as the chart's table view. */}
      <ul className="mt-6 divide-y divide-line border-y border-line">
        {[...tops].reverse().map((t) => <HistoryRow key={t.key} v={v} t={t} />)}
      </ul>
    </>
  );
}

function LifetimeView({ v, id }: { v: Snapshot; id: string }) {
  const tops = lifetimeTops(v, id);
  const pr = allTimeBest(tops);
  if (!tops.length || !pr) return <Empty />;

  // One slot per trained week (or freestyle workout outside a mesocycle); a tick and a divider
  // where each run of a mesocycle, or of freestyle workouts ("F"), starts.
  const groupKey = (t: WeekTop) => t.meso?.id ?? "free";
  const ticks: ChartTick[] = [];
  const dividers: number[] = [];
  tops.forEach((t, i) => {
    if (i > 0 && groupKey(tops[i - 1]) === groupKey(t)) return;
    ticks.push({ x: i, label: t.meso ? `M${t.meso.number}` : "F" });
    if (i > 0) dividers.push(i - 0.5);
  });
  const tag = (t: WeekTop) => (t.meso ? `M${t.meso.number} W${t.week}` : when(t));

  // History grouped by mesocycle (or run of freestyle workouts), newest first.
  const groups: { key: string; meso: Mesocycle | null; weeks: WeekTop[] }[] = [];
  for (const t of [...tops].reverse()) {
    const g = groups.at(-1);
    if (g && g.key === groupKey(t)) g.weeks.push(t);
    else groups.push({ key: groupKey(t), meso: t.meso, weeks: [t] });
  }
  const best = bestPerMesocycle(v, id);

  return (
    <>
      <Headline tops={tops} suffix="all-time" />
      <p className="mt-2 text-dusk">
        Best ever <span className="font-mono text-ink">{kg(pr.top.weight_kg)} × {pr.top.reps}</span> · {pr.meso ? `M${pr.meso.number} week ${pr.week}` : when(pr)}
      </p>
      <TopWeightChart slots={tops.length} ticks={ticks} dividers={dividers}
        points={tops.map((t, i) => ({ x: i, kg: t.top.weight_kg, reps: t.top.reps, tag: tag(t) }))}
        label={`Top weight per week across all mesocycles: ${tops.map((t) => `${t.meso ? `mesocycle ${t.meso.number} week ${t.week}` : `freestyle ${when(t)}`} ${kg(t.top.weight_kg)} kg`).join(", ")}`} />

      {best.length > 1 && (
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

      {groups.map((g, i) => (
        <section key={`${g.key}:${i}`}>
          <h2 className="mt-8 text-sm uppercase tracking-widest text-dusk">{g.meso ? `Mesocycle ${g.meso.number}` : "Freestyle"}</h2>
          <ul className="mt-2 divide-y divide-line border-y border-line">
            {g.weeks.map((t) => <HistoryRow key={t.key} v={v} t={t} />)}
          </ul>
        </section>
      ))}
    </>
  );
}
