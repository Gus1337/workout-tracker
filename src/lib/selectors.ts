import type { DayExercise, Exercise, Mesocycle, Session, SetLog, Snapshot, WorkoutDay } from "./types";

// Selectors are pure functions of the merged view. Indexes are memoised per view object,
// which changes identity on every write, so they never go stale.
type Index = {
  exercise: Map<string, Exercise>;
  day: Map<string, WorkoutDay>;
  meso: Map<string, Mesocycle>;
  session: Map<string, Session>;
  setsBySession: Map<string, SetLog[]>;
  setsByExercise: Map<string, SetLog[]>;
};
const cache = new WeakMap<Snapshot, Index>();

function group<T>(rows: T[], key: (r: T) => string) {
  const m = new Map<string, T[]>();
  for (const r of rows) {
    const k = key(r);
    const list = m.get(k);
    if (list) list.push(r);
    else m.set(k, [r]);
  }
  return m;
}

export function index(v: Snapshot): Index {
  let ix = cache.get(v);
  if (!ix) {
    ix = {
      exercise: new Map(v.exercises.map((e) => [e.id, e])),
      day: new Map(v.workout_days.map((d) => [d.id, d])),
      meso: new Map(v.mesocycles.map((m) => [m.id, m])),
      session: new Map(v.sessions.map((s) => [s.id, s])),
      setsBySession: group(v.set_logs, (s) => s.session_id),
      setsByExercise: group(v.set_logs, (s) => s.exercise_id),
    };
    cache.set(v, ix);
  }
  return ix;
}

/**
 * Chronological order of sessions. Imported sessions have no timestamps, so order is
 * mesocycle number → week → day position, with started_at only as a tie-breaker.
 */
function sessionRank(ix: Index, s: Session): [number, number, number, string] {
  return [ix.meso.get(s.mesocycle_id)?.number ?? 0, s.week, ix.day.get(s.workout_day_id)?.position ?? 0, s.started_at ?? ""];
}
function compareRank(a: ReturnType<typeof sessionRank>, b: ReturnType<typeof sessionRank>) {
  for (let i = 0; i < a.length; i++) if (a[i] !== b[i]) return a[i] < b[i] ? -1 : 1;
  return 0;
}

/** Sets from the most recent session (any day, any mesocycle) that included this exercise. */
export function lastSets(v: Snapshot, exerciseId: string, excludeSessionId?: string): SetLog[] {
  const ix = index(v);
  let best: Session | null = null;
  for (const set of ix.setsByExercise.get(exerciseId) ?? []) {
    if (set.session_id === excludeSessionId) continue;
    const s = ix.session.get(set.session_id);
    if (s && (!best || compareRank(sessionRank(ix, s), sessionRank(ix, best)) > 0)) best = s;
  }
  if (!best) return [];
  return (ix.setsBySession.get(best.id) ?? [])
    .filter((s) => s.exercise_id === exerciseId)
    .sort((a, b) => a.set_number - b.set_number);
}

export function setsIn(v: Snapshot, sessionId: string | undefined, exerciseId?: string): SetLog[] {
  if (!sessionId) return [];
  return (index(v).setsBySession.get(sessionId) ?? [])
    .filter((s) => !exerciseId || s.exercise_id === exerciseId)
    .sort((a, b) => a.set_number - b.set_number);
}

export const activeMesocycle = (v: Snapshot) => v.mesocycles.find((m) => m.status === "active") ?? null;

export const daysOf = (v: Snapshot, mesocycleId: string) =>
  v.workout_days.filter((d) => d.mesocycle_id === mesocycleId).sort((a, b) => a.position - b.position);

export const planOf = (v: Snapshot, dayId: string): DayExercise[] =>
  v.day_exercises.filter((d) => d.workout_day_id === dayId).sort((a, b) => a.position - b.position);

export const sessionFor = (v: Snapshot, dayId: string, week: number) =>
  v.sessions.find((s) => s.workout_day_id === dayId && s.week === week);

/** A session only counts once it has at least one logged set. */
export const isDone = (v: Snapshot, s: Session | undefined) => Boolean(s && setsIn(v, s.id).length);

/**
 * The next slot: the one right after the latest logged session in the active mesocycle.
 * Earlier empty slots count as skipped. Returns null when the mesocycle is complete.
 */
export function nextSlot(v: Snapshot): { meso: Mesocycle; day: WorkoutDay; week: number } | null {
  const meso = activeMesocycle(v);
  if (!meso) return null;
  const days = daysOf(v, meso.id);
  if (!days.length) return null;
  let latest: { week: number; pos: number } | null = null;
  for (const s of v.sessions) {
    if (s.mesocycle_id !== meso.id || !isDone(v, s)) continue;
    const pos = days.findIndex((d) => d.id === s.workout_day_id);
    if (!latest || s.week > latest.week || (s.week === latest.week && pos > latest.pos)) latest = { week: s.week, pos };
  }
  if (!latest) return { meso, day: days[0], week: 1 };
  if (latest.pos + 1 < days.length) return { meso, day: days[latest.pos + 1], week: latest.week };
  if (latest.week < meso.weeks) return { meso, day: days[0], week: latest.week + 1 };
  return null;
}

/** Heavier, or same weight for more reps. */
export const beats = (a: { weight_kg: number; reps: number }, b: { weight_kg: number; reps: number } | undefined) =>
  Boolean(b) && (a.weight_kg > b!.weight_kg || (a.weight_kg === b!.weight_kg && a.reps > b!.reps));

export const restSecondsFor = (v: Snapshot, e: Exercise) => e.rest_seconds ?? v.settings?.rest_seconds ?? 120;
