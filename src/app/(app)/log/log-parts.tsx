"use client";

/** Pieces shared by the planned and the freestyle logger. */
import Link from "next/link";
import { Fragment, useEffect, useState } from "react";
import { GymSelect } from "@/components/gym-select";
import { RestTimer, type Rest } from "@/components/rest-timer";
import { Stepper } from "@/components/stepper";
import { localDate, shortDate } from "@/lib/format";
import { setId } from "@/lib/ids";
import { enqueue } from "@/lib/local/store";
import { beats, restSecondsFor } from "@/lib/selectors";
import type { Exercise, SetLog, Snapshot } from "@/lib/types";

/** A set row's values. null = nothing entered yet (a new exercise has no defaults). */
export type Value = { weight_kg: number | null; reps: number | null };

/** Called from tap handlers only (reads the clock). */
const startRest = (secs: number): Rest => ({ endsAt: Date.now() + secs * 1000, total: secs });

/** Unsaved edits and extra rows per exercise, kept while moving between exercises. */
export function useLogState() {
  const [drafts, setDrafts] = useState<Record<string, Record<number, Value>>>({});
  const [extraRows, setExtraRows] = useState<Record<string, number>>({});
  const [rest, setRest] = useState<Rest>(null);
  return { drafts, setDrafts, extraRows, setExtraRows, rest, setRest };
}
export type LogState = ReturnType<typeof useLogState>;

/**
 * The set rows of one exercise, with save / remove and "+ Add set".
 * Prefill: draft → saved set → last time's matching set (else its last) → the row above → fallback.
 */
export function SetTable({
  view, exercise, logged, last, baseRows, fallback, state, ensureSession,
}: {
  view: Snapshot;
  exercise: Exercise;
  logged: SetLog[];
  last: SetLog[];
  baseRows: number;
  fallback: Value;
  state: LogState;
  /** Returns the session's id, creating the row first if it doesn't exist yet. */
  ensureSession: () => Promise<string>;
}) {
  const id = exercise.id;
  const { drafts, setDrafts, extraRows, setExtraRows, setRest } = state;
  const rowCount = Math.max(baseRows + (extraRows[id] ?? 0), logged.at(-1)?.set_number ?? 0);
  const rows = Array.from({ length: rowCount }, (_, i) => i + 1);

  const valueFor = (n: number, seen: Value[]): Value => {
    const d = drafts[id]?.[n];
    if (d) return d;
    const l = logged.find((s) => s.set_number === n);
    if (l) return { weight_kg: l.weight_kg, reps: l.reps };
    const prev = last[n - 1] ?? last.at(-1);
    if (prev) return { weight_kg: prev.weight_kg, reps: prev.reps };
    return seen[n - 2] ?? fallback;
  };
  const values = rows.reduce<Value[]>((acc, n) => [...acc, valueFor(n, acc)], []);

  const setDraft = (n: number, d: Value) => setDrafts((all) => ({ ...all, [id]: { ...all[id], [n]: d } }));
  const clearDraft = (n: number) =>
    setDrafts((all) => {
      const forExercise = { ...all[id] };
      delete forExercise[n];
      return { ...all, [id]: forExercise };
    });

  async function save(n: number) {
    const { weight_kg, reps } = values[n - 1];
    if (weight_kg === null || reps === null) return;
    const session_id = await ensureSession();
    const existing = logged.find((s) => s.set_number === n);
    const row: SetLog = {
      id: existing?.id ?? (await setId(session_id, id, n)), session_id, exercise_id: id, set_number: n,
      weight_kg, reps, logged_at: new Date().toISOString(),
    };
    await enqueue("set_logs", "upsert", row);
    clearDraft(n);
    const secs = restSecondsFor(view, exercise);
    if (secs > 0) setRest(startRest(secs));
  }

  async function remove(n: number) {
    const existing = logged.find((s) => s.set_number === n);
    if (existing && confirm(`Remove set ${n}?`)) await enqueue("set_logs", "delete", existing);
  }

  return (
    <>
      <div className="mt-6 grid grid-cols-[1.25rem_minmax(0,1.3fr)_minmax(0,1fr)_3rem] items-center gap-x-2 gap-y-3">
        <span className="text-xs tracking-widest text-dusk">SET</span>
        <span className="text-center text-xs tracking-widest text-dusk">KG</span>
        <span className="text-center text-xs tracking-widest text-dusk">REPS</span>
        <span />
        {rows.map((n) => {
          const v = values[n - 1];
          const saved = logged.find((s) => s.set_number === n);
          const done = Boolean(saved) && saved!.weight_kg === v.weight_kg && saved!.reps === v.reps;
          const ready = v.weight_kg !== null && v.reps !== null;
          const beat = saved && beats(saved, last[n - 1] ?? last.at(-1));
          return (
            <Fragment key={n}>
              <span className="text-center font-mono text-dusk">{n}</span>
              <Stepper label={`Set ${n} kg`} value={v.weight_kg} step={exercise.weight_step} decimals dim={!done}
                onChange={(w) => setDraft(n, { ...v, weight_kg: w })} />
              <Stepper label={`Set ${n} reps`} value={v.reps} step={1} dim={!done}
                onChange={(r) => setDraft(n, { ...v, reps: r })} />
              <button
                type="button"
                aria-label={done ? `Set ${n} saved, tap to remove` : `Save set ${n}`}
                disabled={!done && !ready}
                onClick={() => (done ? remove(n) : save(n))}
                className={`flex h-14 w-12 items-center justify-center rounded-2xl border text-xl disabled:opacity-40 ${
                  done ? "border-prussian bg-prussian text-white" : "border-lavender text-dusk"
                }`}
              >
                ✓
              </button>
              {beat && (
                <p className="col-span-3 col-start-2 -mt-2 text-xs font-medium text-prussian">↑ Beat last time</p>
              )}
            </Fragment>
          );
        })}
      </div>
      <button type="button" className="mt-3 h-11 self-start px-1 text-dusk"
        onClick={() => setExtraRows((x) => ({ ...x, [id]: (x[id] ?? 0) + 1 }))}>
        + Add set
      </button>
    </>
  );
}

/** Date and gym of a workout. The date opens the native date picker. */
export function SessionMeta({
  v, startedAt, gymId, onDate, onGym,
}: {
  v: Snapshot;
  startedAt: string | null;
  gymId: string | null;
  onDate: (date: string) => void;
  onGym: (gymId: string | null) => void;
}) {
  const chip = "h-9 rounded-full bg-card px-3 text-sm text-ink";
  return (
    <div className="mt-1 flex justify-center gap-2">
      <label className={`relative flex items-center ${chip}`}>
        {startedAt ? shortDate(startedAt) : "Today"}
        <input type="date" aria-label="Workout date" className="absolute inset-0 opacity-0"
          value={startedAt ? localDate(startedAt) : ""}
          onChange={(e) => e.target.value && onDate(e.target.value)} />
      </label>
      <GymSelect v={v} value={gymId} onChange={onGym} className={`max-w-[60%] appearance-none text-center ${chip}`} />
    </div>
  );
}

export function LogMain({ children }: { children: React.ReactNode }) {
  return (
    <main className="mx-auto flex min-h-dvh w-full max-w-md flex-col px-4 pb-[max(1rem,env(safe-area-inset-bottom))] pt-[max(1rem,env(safe-area-inset-top))]">
      {children}
    </main>
  );
}

/** Sticky footer: rest timer above the navigation buttons. */
export function LogFooter({ state, children }: { state: LogState; children: React.ReactNode }) {
  return (
    <>
      <div className="flex-1" />
      <div className="sticky bottom-0 space-y-3 bg-bg pt-3">
        <RestTimer rest={state.rest} onChange={state.setRest} />
        <div className="flex gap-3">{children}</div>
      </div>
    </>
  );
}

export const navBtn = "h-14 w-16 rounded-2xl border border-line text-2xl text-dusk disabled:opacity-40";
export const primaryBtn = "h-14 min-w-0 flex-1 truncate rounded-2xl bg-prussian px-4 font-semibold text-white";

export function Message({ children }: { children: React.ReactNode }) {
  return (
    <main className="mx-auto w-full max-w-md px-6 pt-24">
      <p className="text-dusk">{children}</p>
      <Link href="/" className="mt-6 inline-block text-prussian underline">Back</Link>
    </main>
  );
}

/** Keep the screen on during a session (where supported). */
export function useWakeLock() {
  useEffect(() => {
    let lock: WakeLockSentinel | null = null;
    const acquire = () => navigator.wakeLock?.request("screen").then((l) => (lock = l)).catch(() => {});
    void acquire();
    const onVisible = () => document.visibilityState === "visible" && void acquire();
    document.addEventListener("visibilitychange", onVisible);
    return () => {
      document.removeEventListener("visibilitychange", onVisible);
      void lock?.release();
    };
  }, []);
}
