"use client";

import { useState } from "react";
import { ExerciseForm } from "@/components/exercise-form";
import { exerciseLabel } from "@/lib/format";
import { blankExercise } from "@/lib/plan-actions";
import { index } from "@/lib/selectors";
import type { Exercise, Snapshot } from "@/lib/types";

/**
 * Full-screen list for adding an exercise mid-workout: search, then tap; or create a new one.
 * Order: this gym's machines, then exercises with no home gym, then other gyms'; within each,
 * most recently trained first.
 */
export function ExercisePicker({
  v, gymId, exclude, onPick, onClose,
}: {
  v: Snapshot;
  gymId: string | null;
  exclude: Set<string>;
  onPick: (exerciseId: string) => void;
  onClose: () => void;
}) {
  const ix = index(v);
  const [query, setQuery] = useState("");
  const [creating, setCreating] = useState<Exercise | null>(null);

  const lastTrained = (id: string) =>
    (ix.setsByExercise.get(id) ?? []).reduce((max, s) => ((s.logged_at ?? "") > max ? s.logged_at ?? "" : max), "");
  const group = (e: Exercise) => (gymId && e.gym_id === gymId ? 0 : e.gym_id ? 2 : 1);
  const gymName = (e: Exercise) => (e.gym_id ? ix.gym.get(e.gym_id)?.name : undefined);

  const q = query.trim().toLowerCase();
  const matches = v.exercises
    .filter((e) => !e.archived && !exclude.has(e.id))
    .filter((e) => !q || [exerciseLabel(e), e.primary_muscle, gymName(e) ?? ""].some((s) => s.toLowerCase().includes(q)))
    .map((e) => ({ e, group: group(e), last: lastTrained(e.id) }))
    .sort((a, b) => a.group - b.group || b.last.localeCompare(a.last) || exerciseLabel(a.e).localeCompare(exerciseLabel(b.e)));

  if (creating) {
    return (
      <Sheet title="New exercise" onClose={() => setCreating(null)}>
        <ExerciseForm v={v} exercise={creating} onDone={(e) => onPick(e.id)} />
      </Sheet>
    );
  }

  return (
    <Sheet title="Add exercise" onClose={onClose}>
      <input
        autoFocus
        type="search"
        aria-label="Search exercises"
        placeholder="Search name, muscle or gym"
        className="h-12 w-full rounded-2xl bg-card px-4 text-ink outline-none focus:ring-2 focus:ring-lavender"
        value={query}
        onChange={(e) => setQuery(e.target.value)}
      />
      <ul className="mt-3 divide-y divide-line">
        {matches.map(({ e }) => (
          <li key={e.id}>
            <button type="button" onClick={() => onPick(e.id)} className="flex min-h-14 w-full items-center justify-between gap-3 py-2 text-left">
              <span className="min-w-0">
                <span className="block">{exerciseLabel(e)}</span>
                <span className="block text-sm text-dusk">
                  {e.primary_muscle}{gymName(e) ? ` · ${gymName(e)}` : ""}
                </span>
              </span>
              <span className="shrink-0 text-2xl text-dusk">+</span>
            </button>
          </li>
        ))}
        <li>
          <button type="button" onClick={() => setCreating(blankExercise(query.trim()))}
            className="flex min-h-14 w-full items-center py-2 text-left font-semibold text-prussian">
            {q ? `+ Create "${query.trim()}"` : "+ New exercise"}
          </button>
        </li>
      </ul>
    </Sheet>
  );
}

function Sheet({ title, onClose, children }: { title: string; onClose: () => void; children: React.ReactNode }) {
  return (
    <main className="mx-auto min-h-dvh w-full max-w-md px-4 pb-12 pt-[max(1rem,env(safe-area-inset-top))]">
      <div className="flex h-12 items-center">
        <button type="button" aria-label="Close" onClick={onClose} className="-ml-2 flex h-11 w-11 items-center justify-center text-2xl text-dusk">✕</button>
        <p className="flex-1 text-center font-semibold">{title}</p>
        <span className="w-11" />
      </div>
      <div className="mt-2">{children}</div>
    </main>
  );
}
