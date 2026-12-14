"use client";

import { useState } from "react";
import { GymSelect } from "@/components/gym-select";
import { Stepper } from "@/components/stepper";
import { saveExercise } from "@/lib/plan-actions";
import { KNOWN_MUSCLES } from "@/lib/selectors";
import type { Exercise, Snapshot } from "@/lib/types";

/** Library exercise settings. Changes apply everywhere the exercise is used. */
export function ExerciseForm({ v, exercise, onDone }: { v: Snapshot; exercise: Exercise; onDone: (e: Exercise) => void }) {
  const [e, setE] = useState(exercise);
  const [error, setError] = useState("");
  const muscles = [...new Set([...KNOWN_MUSCLES, ...v.exercises.flatMap((x) => [x.primary_muscle, x.secondary_muscle ?? ""])])].filter(Boolean);
  const defaultRest = v.settings?.rest_seconds ?? 120;
  const field = "h-12 w-full rounded-2xl bg-bg px-3 text-ink outline-none focus:ring-2 focus:ring-lavender";

  async function save() {
    try {
      await saveExercise(e);
      onDone(e);
    } catch (err) {
      setError((err as Error).message);
    }
  }

  return (
    <div className="mt-4 space-y-3 border-t border-line pt-4">
      <label className="block text-sm text-dusk">Name
        <input className={field} value={e.name} onChange={(x) => setE({ ...e, name: x.target.value })} />
      </label>
      <div className="grid grid-cols-2 gap-2">
        <label className="block text-sm text-dusk">Variant / brand
          <input className={field} placeholder="e.g. Hammer Strength" value={e.variant}
            onChange={(x) => setE({ ...e, variant: x.target.value })} />
        </label>
        <label className="block text-sm text-dusk">Home gym
          <GymSelect v={v} value={e.gym_id} noneLabel="Any gym" label="Home gym" className={field}
            onChange={(gym_id) => setE({ ...e, gym_id })} />
        </label>
      </div>
      <div className="grid grid-cols-2 gap-2">
        <label className="block text-sm text-dusk">Primary
          <select className={field} value={e.primary_muscle} onChange={(x) => setE({ ...e, primary_muscle: x.target.value })}>
            {muscles.map((m) => <option key={m}>{m}</option>)}
          </select>
        </label>
        <label className="block text-sm text-dusk">Secondary
          <select className={field} value={e.secondary_muscle ?? ""} onChange={(x) => setE({ ...e, secondary_muscle: x.target.value || null })}>
            <option value="">None</option>
            {muscles.map((m) => <option key={m}>{m}</option>)}
          </select>
        </label>
      </div>
      <div className="grid grid-cols-2 gap-2 text-sm text-dusk">
        <div>Weight step (kg)
          <Stepper label="Weight step" decimals value={e.weight_step} step={0.25}
            onChange={(n) => n > 0 && setE({ ...e, weight_step: n })} />
        </div>
        <div>Rest (s){e.rest_seconds === null && <span> · default</span>}
          <Stepper label="Rest seconds" value={e.rest_seconds ?? defaultRest} step={15}
            onChange={(n) => setE({ ...e, rest_seconds: n })} />
        </div>
      </div>
      {e.rest_seconds !== null && (
        <button type="button" className="h-11 text-sm text-dusk underline" onClick={() => setE({ ...e, rest_seconds: null })}>
          Use default rest ({defaultRest} s)
        </button>
      )}
      <p className="text-xs text-dusk">
        Changes apply everywhere this exercise is used, including history. A different machine is a different
        exercise: give it a variant so its progress is tracked separately.
      </p>
      {error && <p className="text-sm text-red-700">{error}</p>}
      <button type="button" onClick={save} className="h-12 w-full rounded-2xl bg-prussian font-semibold text-white">Save exercise</button>
    </div>
  );
}
