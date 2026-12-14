"use client";

import Link from "next/link";
import { useRouter } from "next/navigation";
import { useState } from "react";
import { GearIcon } from "@/components/icons";
import { SyncBadge } from "@/components/sync-badge";
import { WithData } from "@/components/with-data";
import { exerciseLabel, kg, shortDate, topSet } from "@/lib/format";
import {
  activeMesocycle, currentWeek, daysOf, index, lastSets, nextSlot, openFreestyle, planOf, sessionExercises, setsIn,
  slotState, weekSessions,
} from "@/lib/selectors";
import { discardSession, startFreestyle } from "@/lib/session-actions";
import type { Session, Snapshot } from "@/lib/types";

export function Today() {
  return <WithData>{(v) => <TodayView v={v} />}</WithData>;
}

function TodayView({ v }: { v: Snapshot }) {
  const meso = activeMesocycle(v);
  const open = openFreestyle(v);
  if (!meso) {
    return (
      <Shell>
        {open && <ResumeCard v={v} session={open} />}
        <h1 className="text-4xl font-bold tracking-tight">No active mesocycle</h1>
        {!open && <StartFreestyle primary />}
        <Link href="/plan" className="mt-4 inline-block text-prussian underline">Go to Plan</Link>
      </Shell>
    );
  }
  const week = currentWeek(v, meso);
  const days = daysOf(v, meso.id);
  const next = nextSlot(v);
  const done = weekSessions(v, meso.id, week);
  // Sets include freestyle workouts that count toward this week; sessions are planned days only.
  const planned = done.filter((s) => s.workout_day_id);
  const setsThisWeek = done.reduce((n, s) => n + setsIn(v, s.id).length, 0);

  return (
    <Shell>
      {open && <ResumeCard v={v} session={open} />}
      <p className="text-sm uppercase tracking-widest text-dusk">Mesocycle {meso.number}</p>
      <h1 className="mt-1 text-5xl font-bold tracking-tight">
        Week {week} <span className="font-normal text-dusk">of {meso.weeks}</span>
      </h1>

      {/* The week's days. Tap any day to log it instead of the suggested one. */}
      <div className="mt-8 flex gap-2">
        {days.map((d) => {
          const state = slotState(v, meso, d, week);
          const bar = {
            done: "bg-prussian",
            next: "border border-dusk bg-card",
            skipped: "border border-dashed border-lavender",
            upcoming: "bg-line",
          }[state];
          return (
            <Link key={d.id} href={`/log?day=${d.id}&week=${week}`} className="flex flex-1 flex-col items-center gap-2 py-1">
              <span className={`h-2 w-full rounded-full ${bar}`} />
              <span className={`text-sm ${state === "next" ? "font-semibold text-ink" : "text-dusk"}`}>{d.name}</span>
            </Link>
          );
        })}
      </div>

      {next && next.meso.id === meso.id ? (
        <NextCard v={v} dayId={next.day.id} week={next.week} />
      ) : (
        <div className="mt-6 rounded-3xl bg-card p-6">
          <p className="text-dusk">Mesocycle complete</p>
          <h2 className="mt-1 text-2xl font-bold">Nice work.</h2>
          <Link href="/plan" className="mt-6 flex h-14 items-center justify-center rounded-2xl bg-prussian font-semibold text-white">
            Start Mesocycle {meso.number + 1}
          </Link>
        </div>
      )}

      {!open && <StartFreestyle />}

      <div className="mt-6 grid grid-cols-2 gap-3">
        <Stat value={<>{planned.length}<span className="text-dusk">/{days.length}</span></>} label="sessions this week" />
        <Stat value={setsThisWeek} label="sets logged" />
      </div>
    </Shell>
  );
}

function NextCard({ v, dayId, week }: { v: Snapshot; dayId: string; week: number }) {
  const ix = index(v);
  const day = ix.day.get(dayId)!;
  return (
    <section className="mt-6 rounded-3xl bg-card p-6">
      <p className="text-dusk">Up next</p>
      <h2 className="mt-1 text-3xl font-bold tracking-tight">Day {day.position} · {day.name}</h2>
      <ul className="mt-4 space-y-2.5">
        {planOf(v, dayId).map((p) => {
          const top = topSet(lastSets(v, p.exercise_id));
          return (
            <li key={p.id} className="flex items-baseline justify-between gap-4">
              <span className="min-w-0 truncate">{exerciseLabel(ix.exercise.get(p.exercise_id) ?? { name: "?", variant: "" })}</span>
              <span className="shrink-0 font-mono text-dusk">{top ? `${kg(top.weight_kg)} × ${top.reps}` : "new"}</span>
            </li>
          );
        })}
      </ul>
      <Link href={`/log?day=${dayId}&week=${week}`}
        className="mt-6 flex h-14 items-center justify-center rounded-2xl bg-prussian text-lg font-semibold text-white">
        Start session
      </Link>
    </section>
  );
}

/** Starts a workout with no plan and opens it. */
function StartFreestyle({ primary = false }: { primary?: boolean }) {
  const router = useRouter();
  const [busy, setBusy] = useState(false);
  async function start() {
    setBusy(true); // a double tap must not start two workouts
    try {
      router.push(`/log?session=${await startFreestyle()}`);
    } finally {
      setBusy(false);
    }
  }
  return (
    <button type="button" disabled={busy} onClick={start}
      className={`mt-4 flex h-14 w-full items-center justify-center rounded-2xl font-semibold disabled:opacity-60 ${
        primary ? "bg-prussian text-lg text-white" : "border border-lavender text-prussian"
      }`}>
      Freestyle workout
    </button>
  );
}

/** An unfinished freestyle workout: resume or throw away. */
function ResumeCard({ v, session }: { v: Snapshot; session: Session }) {
  const ix = index(v);
  const exercises = sessionExercises(v, session.id).length;
  const sets = setsIn(v, session.id).length;
  const gym = session.gym_id ? ix.gym.get(session.gym_id)?.name : undefined;
  const discard = () => {
    if (confirm(sets ? `Discard this workout and its ${sets} logged sets?` : "Discard this workout?")) void discardSession(session.id);
  };
  return (
    <section className="mb-6 rounded-3xl bg-card p-6">
      <p className="text-dusk">Freestyle in progress</p>
      <h2 className="mt-1 text-2xl font-bold tracking-tight">
        {session.started_at ? shortDate(session.started_at) : "Workout"}{gym ? ` · ${gym}` : ""}
      </h2>
      <p className="mt-1 text-dusk">{exercises} {exercises === 1 ? "exercise" : "exercises"} · {sets} {sets === 1 ? "set" : "sets"}</p>
      <Link href={`/log?session=${session.id}`}
        className="mt-5 flex h-14 items-center justify-center rounded-2xl bg-prussian text-lg font-semibold text-white">
        Resume
      </Link>
      <button type="button" onClick={discard} className="mt-2 h-11 w-full text-sm text-dusk">Discard</button>
    </section>
  );
}

function Stat({ value, label }: { value: React.ReactNode; label: string }) {
  return (
    <div className="rounded-3xl border border-line p-5">
      <p className="font-mono text-3xl">{value}</p>
      <p className="mt-1 text-sm text-dusk">{label}</p>
    </div>
  );
}

function Shell({ children }: { children: React.ReactNode }) {
  return (
    <main className="mx-auto w-full max-w-md px-6 pt-[max(2.5rem,env(safe-area-inset-top))]">
      <div className="flex h-11 items-center justify-between">
        <SyncBadge />
        <Link href="/settings" aria-label="Settings" className="-mr-2 ml-auto flex h-11 w-11 items-center justify-center text-dusk">
          <GearIcon />
        </Link>
      </div>
      {children}
    </main>
  );
}
