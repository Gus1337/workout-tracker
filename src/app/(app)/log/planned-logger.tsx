"use client";

import Link from "next/link";
import { useRouter } from "next/navigation";
import { useState } from "react";
import { SyncBadge } from "@/components/sync-badge";
import { exerciseLabel, setsSummary, withLocalDate } from "@/lib/format";
import { plannedSessionId } from "@/lib/ids";
import { enqueue, getState } from "@/lib/local/store";
import { index, lastGymId, lastSets, planOf, sessionFor, setsIn } from "@/lib/selectors";
import { finishSession, setSessionDate, updateSession } from "@/lib/session-actions";
import type { Session, Snapshot, WorkoutDay } from "@/lib/types";
import { LogFooter, LogMain, Message, navBtn, primaryBtn, SessionMeta, SetTable, useLogState, useWakeLock } from "./log-parts";

/** Logs one planned day slot (day + week of a mesocycle), one exercise at a time. */
export function PlannedLogger({ view, day, week }: { view: Snapshot; day: WorkoutDay; week: number }) {
  const router = useRouter();
  const ix = index(view);
  const plan = planOf(view, day.id);
  const session = sessionFor(view, day.id, week);
  // Date and gym chosen before the first set, when the session row doesn't exist yet.
  const [pending, setPending] = useState<{ gym_id: string | null; started_at: string | null }>(() => ({
    gym_id: lastGymId(view), started_at: null,
  }));

  const [pos, setPos] = useState(() => {
    // Resume at the first exercise that isn't complete yet.
    const i = plan.findIndex((p) => setsIn(view, session?.id, p.exercise_id).length < p.target_sets);
    return i === -1 ? 0 : i;
  });
  const state = useLogState();
  useWakeLock();

  const item = plan[pos];
  const exercise = item && ix.exercise.get(item.exercise_id);
  if (!item || !exercise) {
    return <Message>This day has no exercises yet. Add some under Plan.</Message>;
  }
  const logged = setsIn(view, session?.id, item.exercise_id);
  const last = lastSets(view, item.exercise_id, session?.id);

  /** The session is created lazily with the first set, so opening a day doesn't log it. */
  async function ensureSession() {
    // Read the latest state at tap time; the render-time `session` may be stale.
    const existing = () => {
      const v = getState().view;
      return v && sessionFor(v, day.id, week)?.id;
    };
    const id = existing() ?? (await plannedSessionId(day.id, week));
    if (existing()) return existing()!; // created by another tap or a sync in the meantime
    const s: Session = {
      id, mesocycle_id: day.mesocycle_id, workout_day_id: day.id, week,
      gym_id: pending.gym_id, started_at: pending.started_at ?? new Date().toISOString(), finished_at: null,
    };
    await enqueue("sessions", "upsert", s);
    return id;
  }

  async function finish() {
    if (session) await finishSession(session.id);
    router.push("/");
  }

  const next = plan[pos + 1] && ix.exercise.get(plan[pos + 1].exercise_id);

  return (
    <LogMain>
      <div className="flex h-12 items-center">
        <Link href="/" aria-label="Close" className="-ml-2 flex h-11 w-11 items-center justify-center text-2xl text-dusk">✕</Link>
        <div className="flex-1 text-center">
          <p className="font-semibold">Day {day.position} · {day.name}</p>
        </div>
        <p className="w-11 text-right font-mono text-dusk">{pos + 1}/{plan.length}</p>
      </div>
      <SessionMeta
        v={view}
        startedAt={session ? session.started_at : pending.started_at}
        gymId={session ? session.gym_id : pending.gym_id}
        onDate={(date) =>
          session
            ? void setSessionDate(session.id, date)
            : setPending((p) => ({ ...p, started_at: withLocalDate(new Date().toISOString(), date) }))
        }
        onGym={(gym_id) => (session ? void updateSession(session.id, { gym_id }) : setPending((p) => ({ ...p, gym_id })))}
      />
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

      <h1 className="mt-5 text-3xl font-bold leading-tight tracking-tight">{exerciseLabel(exercise)}</h1>
      <p className="mt-1 text-dusk">
        {exercise.primary_muscle} · {item.target_sets} sets · {item.rep_min}–{item.rep_max} reps
      </p>
      <p className="mt-3 text-dusk">
        Last time <span className="font-mono text-ink">{last.length ? setsSummary(last) : "new"}</span>
      </p>

      <SetTable view={view} exercise={exercise} logged={logged} last={last}
        baseRows={item.target_sets} fallback={{ weight_kg: 0, reps: item.rep_min }} state={state} ensureSession={ensureSession} />

      <LogFooter state={state}>
        <button type="button" aria-label="Previous exercise" disabled={pos === 0} onClick={() => setPos(pos - 1)} className={navBtn}>‹</button>
        {next ? (
          <button type="button" onClick={() => setPos(pos + 1)} className={primaryBtn}>Next · {exerciseLabel(next)}</button>
        ) : (
          <button type="button" onClick={finish} className={primaryBtn}>Finish session</button>
        )}
      </LogFooter>
    </LogMain>
  );
}
