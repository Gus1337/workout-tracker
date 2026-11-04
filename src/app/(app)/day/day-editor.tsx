"use client";

import Link from "next/link";
import { useSearchParams } from "next/navigation";
import { useState } from "react";
import { BackIcon } from "@/components/icons";
import { Stepper } from "@/components/stepper";
import { SyncBadge } from "@/components/sync-badge";
import { WithData } from "@/components/with-data";
import {
  addDayExercise, blankExercise, moveDayExercise, removeDayExercise, saveExercise, updateDayExercise,
} from "@/lib/plan-actions";
import { index, KNOWN_MUSCLES, planOf } from "@/lib/selectors";
import type { DayExercise, Exercise, Snapshot } from "@/lib/types";

export function DayEditor() {
  const id = useSearchParams().get("id") ?? "";
  return <WithData>{(v) => <Editor v={v} dayId={id} />}</WithData>;
}

function Editor({ v, dayId }: { v: Snapshot; dayId: string }) {
  const ix = index(v);
  const day = ix.day.get(dayId);
  const [open, setOpen] = useState<string | null>(null);
  if (!day) return <main className="px-6 pt-16 text-dusk">Day not found.</main>;
  const plan = planOf(v, dayId);
  const meso = ix.meso.get(day.mesocycle_id);

  return (
    <main className="mx-auto w-full max-w-md px-4 pb-16 pt-[max(1rem,env(safe-area-inset-top))]">
      <div className="flex h-12 items-center justify-between">
        <Link href="/plan" aria-label="Back to plan" className="-ml-1 flex h-11 w-11 items-center justify-center text-dusk"><BackIcon /></Link>
        <SyncBadge />
      </div>
      <p className="px-2 text-sm uppercase tracking-widest text-dusk">Mesocycle {meso?.number}</p>
      <h1 className="px-2 text-4xl font-bold tracking-tight">Day {day.position} · {day.name}</h1>

      <ol className="mt-6 space-y-3">
        {plan.map((p, i) => {
          const e = ix.exercise.get(p.exercise_id);
          if (!e) return null;
          return (
            <li key={p.id} className="rounded-3xl bg-card p-4">
              <div className="flex items-start gap-2">
                <span className="mt-0.5 w-5 font-mono text-dusk">{String.fromCharCode(65 + i)}</span>
                <button type="button" className="min-w-0 flex-1 text-left font-semibold leading-snug"
                  onClick={() => setOpen(open === p.id ? null : p.id)}>
                  {e.name}
                  <span className="block text-sm font-normal text-dusk">
                    {e.primary_muscle}{e.secondary_muscle ? ` · ${e.secondary_muscle}` : ""} · {open === p.id ? "close" : "edit"}
                  </span>
                </button>
                <IconBtn label="Move up" disabled={i === 0} onClick={() => moveDayExercise(p, -1)}>↑</IconBtn>
                <IconBtn label="Move down" disabled={i === plan.length - 1} onClick={() => moveDayExercise(p, 1)}>↓</IconBtn>
                <IconBtn label="Remove" onClick={() => confirm(`Remove ${e.name} from this day?`) && removeDayExercise(p)}>✕</IconBtn>
              </div>
              <PlanFields item={p} />
              {open === p.id && <ExerciseForm v={v} exercise={e} onDone={() => setOpen(null)} />}
            </li>
          );
        })}
      </ol>

      <AddExercise v={v} dayId={dayId} plan={plan} />
    </main>
  );
}

function PlanFields({ item }: { item: DayExercise }) {
  return (
    <div className="mt-3 grid grid-cols-3 gap-2 text-center text-xs uppercase tracking-widest text-dusk">
      <span>Sets</span><span>Min reps</span><span>Max reps</span>
      <Stepper label="Target sets" value={item.target_sets} step={1} onChange={(n) => n >= 1 && updateDayExercise(item, { target_sets: n })} />
      <Stepper label="Min reps" value={item.rep_min} step={1} onChange={(n) => n >= 1 && updateDayExercise(item, { rep_min: n })} />
      <Stepper label="Max reps" value={item.rep_max} step={1} onChange={(n) => n >= item.rep_min && updateDayExercise(item, { rep_max: n })} />
    </div>
  );
}

/** Library exercise settings. Changes apply everywhere the exercise is used. */
function ExerciseForm({ v, exercise, onDone }: { v: Snapshot; exercise: Exercise; onDone: (e: Exercise) => void }) {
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
      <p className="text-xs text-dusk">Changes apply everywhere this exercise is used, including history.</p>
      {error && <p className="text-sm text-red-700">{error}</p>}
      <button type="button" onClick={save} className="h-12 w-full rounded-2xl bg-prussian font-semibold text-white">Save exercise</button>
    </div>
  );
}

function AddExercise({ v, dayId, plan }: { v: Snapshot; dayId: string; plan: DayExercise[] }) {
  const [creating, setCreating] = useState<Exercise | null>(null);
  const used = new Set(plan.map((p) => p.exercise_id));
  const options = v.exercises.filter((e) => !used.has(e.id)).sort((a, b) => a.name.localeCompare(b.name));

  return (
    <div className="mt-6 space-y-3">
      <select
        aria-label="Add exercise"
        className="h-14 w-full rounded-2xl border border-lavender bg-bg px-4 font-semibold text-prussian"
        value=""
        onChange={(x) => {
          if (x.target.value === "__new") setCreating(blankExercise());
          else if (x.target.value) void addDayExercise(dayId, x.target.value);
        }}
      >
        <option value="">+ Add exercise…</option>
        <option value="__new">New exercise…</option>
        {options.map((e) => <option key={e.id} value={e.id}>{e.name}</option>)}
      </select>
      {creating && (
        <div className="rounded-3xl bg-card p-4">
          <p className="font-semibold">New exercise</p>
          <ExerciseForm v={v} exercise={creating} onDone={(e) => { void addDayExercise(dayId, e.id); setCreating(null); }} />
        </div>
      )}
    </div>
  );
}

function IconBtn({ label, onClick, disabled, children }: { label: string; onClick: () => void; disabled?: boolean; children: React.ReactNode }) {
  return (
    <button type="button" aria-label={label} disabled={disabled} onClick={onClick}
      className="flex h-11 w-11 shrink-0 items-center justify-center rounded-xl text-dusk disabled:opacity-30">
      {children}
    </button>
  );
}
