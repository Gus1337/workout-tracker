"use client";

import Link from "next/link";
import { useRouter, useSearchParams } from "next/navigation";
import { Fragment, useEffect, useRef, useState } from "react";
import { RestTimer, type Rest } from "@/components/rest-timer";
import { Stepper } from "@/components/stepper";
import { SyncBadge } from "@/components/sync-badge";
import { setsSummary } from "@/lib/format";
import { enqueue, getState, newId } from "@/lib/local/store";
import { useStore } from "@/lib/local/use-store";
import { beats, index, lastSets, planOf, restSecondsFor, sessionFor, setsIn } from "@/lib/selectors";
import type { Session, SetLog, Snapshot, WorkoutDay } from "@/lib/types";

type Draft = { weight_kg: number; reps: number };

/** Called from tap handlers only (reads the clock). */
const startRest = (secs: number): Rest => ({ endsAt: Date.now() + secs * 1000, total: secs });

export function LogSession() {
  const params = useSearchParams();
  const dayId = params.get("day") ?? "";
  const week = Number(params.get("week"));
  const { loaded, view } = useStore();

  if (!loaded) return <Message>Loading…</Message>;
  if (!view) return <Message>No data on this phone yet. Open the app once with signal to download your plan.</Message>;
  const day = index(view).day.get(dayId);
  if (!day || !Number.isInteger(week) || week < 1) return <Message>Session not found.</Message>;
  return <Logger key={`${dayId}:${week}`} view={view} day={day} week={week} />;
}

function Logger({ view, day, week }: { view: Snapshot; day: WorkoutDay; week: number }) {
  const router = useRouter();
  const ix = index(view);
  const plan = planOf(view, day.id);
  const session = sessionFor(view, day.id, week);
  // Stable id for this slot's session, so fast double taps can't create two sessions.
  const sessionId = useRef(session?.id ?? newId());

  const [pos, setPos] = useState(() => {
    // Resume at the first exercise that isn't complete yet.
    const i = plan.findIndex((p) => setsIn(view, session?.id, p.exercise_id).length < p.target_sets);
    return i === -1 ? 0 : i;
  });
  const [drafts, setDrafts] = useState<Record<string, Record<number, Draft>>>({});
  const [extraRows, setExtraRows] = useState<Record<string, number>>({});
  const [rest, setRest] = useState<Rest>(null);
  useWakeLock();

  const item = plan[pos];
  const exercise = item && ix.exercise.get(item.exercise_id);
  const logged = setsIn(view, session?.id, item?.exercise_id);
  const last = item ? lastSets(view, item.exercise_id, session?.id) : [];

  if (!item || !exercise) {
    return <Message>This day has no exercises yet. Add some under Plan.</Message>;
  }

  const rowCount = Math.max(item.target_sets + (extraRows[item.exercise_id] ?? 0), logged.at(-1)?.set_number ?? 0);
  const rows = Array.from({ length: rowCount }, (_, i) => i + 1);

  /** Prefill: last time's matching set, else its last set; with no history, copy the row above. */
  const valueFor = (n: number, seen: Draft[]): Draft => {
    const d = drafts[item.exercise_id]?.[n];
    if (d) return d;
    const l = logged.find((s) => s.set_number === n);
    if (l) return { weight_kg: l.weight_kg, reps: l.reps };
    const prev = last[n - 1] ?? last.at(-1);
    if (prev) return { weight_kg: prev.weight_kg, reps: prev.reps };
    return seen[n - 2] ?? { weight_kg: 0, reps: item.rep_min };
  };
  const values = rows.reduce<Draft[]>((acc, n) => [...acc, valueFor(n, acc)], []);

  const setDraft = (n: number, d: Draft) =>
    setDrafts((all) => ({ ...all, [item.exercise_id]: { ...all[item.exercise_id], [n]: d } }));
  const clearDraft = (n: number) =>
    setDrafts((all) => {
      const forExercise = { ...all[item.exercise_id] };
      delete forExercise[n];
      return { ...all, [item.exercise_id]: forExercise };
    });

  async function save(n: number) {
    const now = new Date().toISOString();
    // Read the latest state at tap time; the render-time `session` may be stale.
    const current = getState().view;
    if (!current?.sessions.some((s) => s.id === sessionId.current)) {
      const s: Session = {
        id: sessionId.current, mesocycle_id: day.mesocycle_id, workout_day_id: day.id,
        week, started_at: now, finished_at: null,
      };
      await enqueue("sessions", "upsert", s);
    }
    const existing = logged.find((s) => s.set_number === n);
    const row: SetLog = {
      id: existing?.id ?? newId(),
      session_id: sessionId.current,
      exercise_id: item.exercise_id,
      set_number: n,
      ...values[n - 1],
      logged_at: now,
    };
    await enqueue("set_logs", "upsert", row);
    clearDraft(n);
    const secs = restSecondsFor(view, exercise!);
    if (secs > 0) setRest(startRest(secs));
  }

  async function remove(n: number) {
    const existing = logged.find((s) => s.set_number === n);
    if (existing && confirm(`Remove set ${n}?`)) await enqueue("set_logs", "delete", existing);
  }

  async function finish() {
    const s = getState().view?.sessions.find((x) => x.id === sessionId.current);
    if (s) await enqueue("sessions", "upsert", { ...s, finished_at: new Date().toISOString() });
    router.push("/");
  }

  const next = plan[pos + 1] && ix.exercise.get(plan[pos + 1].exercise_id);

  return (
    <main className="mx-auto flex min-h-dvh w-full max-w-md flex-col px-4 pb-[max(1rem,env(safe-area-inset-bottom))] pt-[max(1rem,env(safe-area-inset-top))]">
      {/* Header */}
      <div className="flex h-12 items-center">
        <Link href="/" aria-label="Close" className="-ml-2 flex h-11 w-11 items-center justify-center text-2xl text-dusk">✕</Link>
        <div className="flex-1 text-center">
          <p className="font-semibold">Day {day.position} · {day.name}</p>
        </div>
        <p className="w-11 text-right font-mono text-dusk">{pos + 1}/{plan.length}</p>
      </div>
      <div className="flex h-5 justify-center"><SyncBadge /></div>

      {/* Progress bars: tap to jump */}
      <div className="mt-1 flex gap-1.5">
        {plan.map((p, i) => {
          const n = setsIn(view, session?.id, p.exercise_id).length;
          const color = n >= p.target_sets ? "bg-prussian" : i === pos ? "bg-lavender" : n > 0 ? "bg-lavender/50" : "bg-line";
          return (
            <button key={p.id} type="button" aria-label={`Exercise ${i + 1}`} onClick={() => setPos(i)} className="flex h-6 flex-1 items-center">
              <span className={`h-1.5 w-full rounded-full ${color}`} />
            </button>
          );
        })}
      </div>

      {/* Exercise */}
      <h1 className="mt-5 text-3xl font-bold leading-tight tracking-tight">{exercise.name}</h1>
      <p className="mt-1 text-dusk">
        {exercise.primary_muscle} · {item.target_sets} sets · {item.rep_min}–{item.rep_max} reps
      </p>
      <p className="mt-3 text-dusk">
        Last time{" "}
        <span className="font-mono text-ink">{last.length ? setsSummary(last) : "new"}</span>
      </p>

      {/* Set rows */}
      <div className="mt-6 grid grid-cols-[1.25rem_minmax(0,1.3fr)_minmax(0,1fr)_3rem] items-center gap-x-2 gap-y-3">
        <span className="text-xs tracking-widest text-dusk">SET</span>
        <span className="text-center text-xs tracking-widest text-dusk">KG</span>
        <span className="text-center text-xs tracking-widest text-dusk">REPS</span>
        <span />
        {rows.map((n) => {
          const v = values[n - 1];
          const saved = logged.find((s) => s.set_number === n);
          const done = Boolean(saved) && saved!.weight_kg === v.weight_kg && saved!.reps === v.reps;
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
                onClick={() => (done ? remove(n) : save(n))}
                className={`flex h-14 w-12 items-center justify-center rounded-2xl border text-xl ${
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
        onClick={() => setExtraRows((x) => ({ ...x, [item.exercise_id]: (x[item.exercise_id] ?? 0) + 1 }))}>
        + Add set
      </button>

      <div className="flex-1" />

      {/* Footer: rest timer + navigation */}
      <div className="sticky bottom-0 space-y-3 bg-bg pt-3">
        <RestTimer rest={rest} onChange={setRest} />
        <div className="flex gap-3">
          <button type="button" aria-label="Previous exercise" disabled={pos === 0} onClick={() => setPos(pos - 1)}
            className="h-14 w-16 rounded-2xl border border-line text-2xl text-dusk disabled:opacity-40">
            ‹
          </button>
          {next ? (
            <button type="button" onClick={() => setPos(pos + 1)}
              className="h-14 min-w-0 flex-1 truncate rounded-2xl bg-prussian px-4 font-semibold text-white">
              Next · {next.name}
            </button>
          ) : (
            <button type="button" onClick={finish}
              className="h-14 flex-1 rounded-2xl bg-prussian font-semibold text-white">
              Finish session
            </button>
          )}
        </div>
      </div>
    </main>
  );
}

function Message({ children }: { children: React.ReactNode }) {
  return (
    <main className="mx-auto w-full max-w-md px-6 pt-24">
      <p className="text-dusk">{children}</p>
      <Link href="/" className="mt-6 inline-block text-prussian underline">Back</Link>
    </main>
  );
}

/** Keep the screen on during a session (where supported). */
function useWakeLock() {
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
