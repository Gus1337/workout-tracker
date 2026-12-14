"use client";

import Link from "next/link";
import { useRouter } from "next/navigation";
import { useState } from "react";
import { IconBtn } from "@/components/icon-btn";
import { SyncBadge } from "@/components/sync-badge";
import { exerciseLabel, setsSummary } from "@/lib/format";
import { index, lastSets, sessionExercises, setsIn } from "@/lib/selectors";
import {
  addSessionExercise, discardSession, finishSession, moveSessionExercise, removeSessionExercise, setSessionDate, updateSession,
} from "@/lib/session-actions";
import type { Session, Snapshot } from "@/lib/types";
import { ExercisePicker } from "./exercise-picker";
import { LogFooter, LogMain, navBtn, primaryBtn, SessionMeta, SetTable, useLogState, useWakeLock } from "./log-parts";

const noSession = async () => {}; // the session row is created when the workout starts

/** A workout with no plan: exercises are added as you go, each logged like a planned one. */
export function FreestyleLogger({ view, session }: { view: Snapshot; session: Session }) {
  const router = useRouter();
  const ix = index(view);
  const list = sessionExercises(view, session.id);
  const [pos, setPos] = useState(() => Math.max(0, list.length - 1)); // resume at the latest exercise
  const [picking, setPicking] = useState(list.length === 0);
  const [editing, setEditing] = useState(false);
  const state = useLogState();
  useWakeLock();

  const totalSets = setsIn(view, session.id).length;
  const week = session.week && session.mesocycle_id ? session.week : null;

  async function finish() {
    if (!totalSets) {
      if (!confirm("Nothing logged. Discard this workout?")) return;
      router.push("/");
      await discardSession(session.id);
      return;
    }
    await finishSession(session.id);
    router.push("/");
  }

  async function discard() {
    if (!confirm(totalSets ? `Discard this workout and its ${totalSets} logged sets?` : "Discard this workout?")) return;
    router.push("/");
    await discardSession(session.id);
  }

  if (picking) {
    return (
      <ExercisePicker
        v={view}
        gymId={session.gym_id}
        exclude={new Set(list.map((x) => x.exercise_id))}
        onClose={() => setPicking(false)}
        onPick={async (exerciseId) => {
          await addSessionExercise(session.id, exerciseId);
          setPos(list.length); // the new one is appended
          setPicking(false);
        }}
      />
    );
  }

  const header = (
    <>
      <div className="flex h-12 items-center">
        <Link href="/" aria-label="Close" className="-ml-2 flex h-11 w-11 items-center justify-center text-2xl text-dusk">✕</Link>
        <div className="flex-1 text-center">
          <p className="font-semibold">Freestyle{week ? <span className="font-normal text-dusk"> · week {week}</span> : null}</p>
        </div>
        <button type="button" onClick={finish} className="-mr-1 h-11 px-1 font-semibold text-prussian">
          {session.finished_at ? "Done" : "Finish"}
        </button>
      </div>
      <SessionMeta
        v={view}
        startedAt={session.started_at}
        gymId={session.gym_id}
        onDate={(date) => void setSessionDate(session.id, date)}
        onGym={(gym_id) => void updateSession(session.id, { gym_id })}
      />
      <div className="flex h-5 justify-center"><SyncBadge /></div>
    </>
  );

  if (editing) {
    return (
      <LogMain>
        {header}
        <div className="mt-2 flex items-baseline justify-between">
          <h1 className="text-2xl font-bold">Exercises</h1>
          <button type="button" onClick={() => setEditing(false)} className="h-11 px-1 font-semibold text-prussian">Done</button>
        </div>
        <ol className="mt-3 space-y-2">
          {list.map(({ exercise_id }, i) => {
            const e = ix.exercise.get(exercise_id);
            const n = setsIn(view, session.id, exercise_id).length;
            const label = e ? exerciseLabel(e) : "?";
            return (
              <li key={exercise_id} className="flex items-center gap-1 rounded-2xl bg-card py-1 pl-4 pr-1">
                <span className="min-w-0 flex-1">
                  <span className="block truncate">{label}</span>
                  <span className="block text-sm text-dusk">{n} {n === 1 ? "set" : "sets"}</span>
                </span>
                <IconBtn label="Move up" disabled={i === 0} onClick={() => void moveSessionExercise(session.id, exercise_id, -1)}>↑</IconBtn>
                <IconBtn label="Move down" disabled={i === list.length - 1} onClick={() => void moveSessionExercise(session.id, exercise_id, 1)}>↓</IconBtn>
                <IconBtn label="Remove" onClick={() => {
                  if (!confirm(n ? `Remove ${label} and its ${n} logged ${n === 1 ? "set" : "sets"}?` : `Remove ${label}?`)) return;
                  void removeSessionExercise(session.id, exercise_id);
                  // Stay on the same exercise: removing one before it shifts it down by one.
                  setPos((p) => Math.max(0, p > i ? p - 1 : Math.min(p, list.length - 2)));
                }}>✕</IconBtn>
              </li>
            );
          })}
        </ol>
        <button type="button" onClick={discard} className="mt-10 h-12 self-center px-4 text-red-700">Discard workout</button>
      </LogMain>
    );
  }

  const i = Math.min(pos, list.length - 1);
  const current = list[i];
  const exercise = current && ix.exercise.get(current.exercise_id);

  if (!current || !exercise) {
    return (
      <LogMain>
        {header}
        <p className="mt-16 text-center text-dusk">No exercises yet.</p>
        <button type="button" onClick={() => setPicking(true)} className={`mt-6 ${primaryBtn} flex-none`}>+ Add exercise</button>
      </LogMain>
    );
  }

  const logged = setsIn(view, session.id, exercise.id);
  const last = lastSets(view, exercise.id, session.id);
  const next = list[i + 1] && ix.exercise.get(list[i + 1].exercise_id);
  const gym = exercise.gym_id ? ix.gym.get(exercise.gym_id)?.name : undefined;

  return (
    <LogMain>
      {header}

      {/* One bar per exercise (tap to jump), then + to add one and ⋯ to edit the list. */}
      <div className="mt-1 flex items-center gap-1.5">
        {list.map((x, j) => {
          const n = setsIn(view, session.id, x.exercise_id).length;
          const color = j === i ? "bg-lavender" : n > 0 ? "bg-prussian" : "bg-line";
          return (
            <button key={x.exercise_id} type="button" aria-label={`Exercise ${j + 1}`} onClick={() => setPos(j)} className="flex h-6 flex-1 items-center">
              <span className={`h-1.5 w-full rounded-full ${color}`} />
            </button>
          );
        })}
        <button type="button" aria-label="Add exercise" onClick={() => setPicking(true)}
          className="flex h-8 w-8 shrink-0 items-center justify-center rounded-full bg-card text-lg text-dusk">+</button>
        <button type="button" aria-label="Edit exercises" onClick={() => setEditing(true)}
          className="flex h-8 w-8 shrink-0 items-center justify-center rounded-full bg-card text-dusk">⋯</button>
      </div>

      <h1 className="mt-5 text-3xl font-bold leading-tight tracking-tight">{exerciseLabel(exercise)}</h1>
      <p className="mt-1 text-dusk">{exercise.primary_muscle}{gym ? ` · ${gym}` : ""}</p>
      <p className="mt-3 text-dusk">
        Last time <span className="font-mono text-ink">{last.length ? setsSummary(last) : "new"}</span>
      </p>

      <SetTable key={exercise.id} view={view} sessionId={session.id} exercise={exercise} logged={logged} last={last}
        baseRows={Math.max(1, last.length)} fallback={{ weight_kg: null, reps: null }} state={state} ensureSession={noSession} />

      <LogFooter state={state}>
        <button type="button" aria-label="Previous exercise" disabled={i === 0} onClick={() => setPos(i - 1)} className={navBtn}>‹</button>
        {next ? (
          <button type="button" onClick={() => setPos(i + 1)} className={primaryBtn}>Next · {exerciseLabel(next)}</button>
        ) : (
          <button type="button" onClick={() => setPicking(true)} className={primaryBtn}>+ Add exercise</button>
        )}
      </LogFooter>
    </LogMain>
  );
}
