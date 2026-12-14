"use client";

import Link from "next/link";
import { useState } from "react";
import { ExerciseForm } from "@/components/exercise-form";
import { BackIcon, ChevronIcon } from "@/components/icons";
import { SyncBadge } from "@/components/sync-badge";
import { WithData } from "@/components/with-data";
import { exerciseLabel, kg } from "@/lib/format";
import { blankExercise } from "@/lib/plan-actions";
import { allTimeBest, index, KNOWN_MUSCLES, lifetimeTops } from "@/lib/selectors";
import type { Exercise, Snapshot } from "@/lib/types";

export function ExerciseLibrary() {
  return <WithData>{(v) => <Library v={v} />}</WithData>;
}

const muscleRank = (m: string) => KNOWN_MUSCLES.indexOf(m) + 1 || 99;
const byMuscle = (a: string, b: string) => muscleRank(a) - muscleRank(b) || a.localeCompare(b);

/** Every exercise, searchable and grouped by primary muscle. Tap one for its progress and settings. */
function Library({ v }: { v: Snapshot }) {
  const ix = index(v);
  const [query, setQuery] = useState("");
  const [muscle, setMuscle] = useState<string | null>(null);
  const [showArchived, setShowArchived] = useState(false);
  const [creating, setCreating] = useState<Exercise | null>(null);

  const gymName = (e: Exercise) => (e.gym_id ? ix.gym.get(e.gym_id)?.name : undefined);
  const q = query.trim().toLowerCase();
  const archivedCount = v.exercises.filter((e) => e.archived).length;
  const muscles = [...new Set(v.exercises.filter((e) => !e.archived).map((e) => e.primary_muscle))].sort(byMuscle);

  const shown = v.exercises
    .filter((e) => showArchived || !e.archived)
    .filter((e) => !muscle || e.primary_muscle === muscle)
    .filter((e) => !q || [exerciseLabel(e), e.primary_muscle, e.secondary_muscle ?? "", gymName(e) ?? ""].some((s) => s.toLowerCase().includes(q)))
    .sort((a, b) => byMuscle(a.primary_muscle, b.primary_muscle) || exerciseLabel(a).localeCompare(exerciseLabel(b)));

  const groups: { muscle: string; exercises: Exercise[] }[] = [];
  for (const e of shown) {
    const g = groups.at(-1);
    if (g?.muscle === e.primary_muscle) g.exercises.push(e);
    else groups.push({ muscle: e.primary_muscle, exercises: [e] });
  }

  const chip = (on: boolean) => `h-9 shrink-0 rounded-full px-4 text-sm ${on ? "bg-prussian text-bg" : "bg-card text-dusk"}`;

  return (
    <main className="mx-auto w-full max-w-md px-6 pb-12 pt-[max(1rem,env(safe-area-inset-top))]">
      <div className="flex h-12 items-center justify-between">
        <Link href="/stats" aria-label="Back to stats" className="-ml-3 flex h-11 w-11 items-center justify-center text-dusk"><BackIcon /></Link>
        <SyncBadge />
      </div>
      <h1 className="mt-2 text-4xl font-bold tracking-tight">Exercises</h1>
      <p className="mt-1 text-dusk">{v.exercises.length - archivedCount} in your library</p>

      {creating ? (
        <div className="mt-6 rounded-3xl bg-card p-4">
          <div className="flex items-center justify-between">
            <p className="font-semibold">New exercise</p>
            <button type="button" className="h-11 px-1 text-dusk" onClick={() => setCreating(null)}>Cancel</button>
          </div>
          <ExerciseForm v={v} exercise={creating} onDone={() => setCreating(null)} />
        </div>
      ) : (
        <button type="button" onClick={() => setCreating(blankExercise(query.trim()))}
          className="mt-6 flex h-14 w-full items-center justify-center rounded-2xl bg-prussian font-semibold text-white">
          + New exercise
        </button>
      )}

      <input
        type="search"
        aria-label="Search exercises"
        placeholder="Search name, muscle or gym"
        className="mt-4 h-12 w-full rounded-2xl bg-card px-4 text-ink outline-none focus:ring-2 focus:ring-lavender"
        value={query}
        onChange={(e) => setQuery(e.target.value)}
      />
      <div className="-mx-6 mt-3 flex gap-2 overflow-x-auto px-6 pb-1" role="group" aria-label="Filter by muscle">
        <button type="button" aria-pressed={!muscle} className={chip(!muscle)} onClick={() => setMuscle(null)}>All</button>
        {muscles.map((m) => (
          <button key={m} type="button" aria-pressed={muscle === m} className={chip(muscle === m)}
            onClick={() => setMuscle(muscle === m ? null : m)}>{m}</button>
        ))}
      </div>

      {groups.map((g) => (
        <section key={g.muscle}>
          <h2 className="mt-8 text-sm uppercase tracking-widest text-dusk">{g.muscle}</h2>
          <ul className="mt-2 divide-y divide-line border-y border-line">
            {g.exercises.map((e) => {
              const best = allTimeBest(lifetimeTops(v, e.id))?.top;
              const gym = gymName(e);
              return (
                <li key={e.id}>
                  <Link href={`/exercise?id=${e.id}`} className={`flex min-h-14 items-center justify-between gap-3 py-2 ${e.archived ? "opacity-50" : ""}`}>
                    <span className="min-w-0">
                      <span className="block">{exerciseLabel(e)}</span>
                      {(gym || e.secondary_muscle || e.archived) && (
                        <span className="block text-sm text-dusk">
                          {[e.secondary_muscle && `+ ${e.secondary_muscle}`, gym, e.archived && "Archived"].filter(Boolean).join(" · ")}
                        </span>
                      )}
                    </span>
                    <span className="flex shrink-0 items-center gap-1 font-mono text-dusk">
                      <span className="text-ink">{best ? `${kg(best.weight_kg)} × ${best.reps}` : "–"}</span> <ChevronIcon />
                    </span>
                  </Link>
                </li>
              );
            })}
          </ul>
        </section>
      ))}
      {!groups.length && <p className="mt-8 text-dusk">No exercises match.</p>}

      {archivedCount > 0 && (
        <button type="button" className="mt-6 h-11 px-1 text-sm text-dusk underline" onClick={() => setShowArchived(!showArchived)}>
          {showArchived ? "Hide archived" : `Show archived (${archivedCount})`}
        </button>
      )}
    </main>
  );
}
