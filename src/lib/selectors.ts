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

// ───────────────────────── Weeks & slots ─────────────────────────

/** The week the user is in: the next slot's week, or the last week once the mesocycle is complete. */
export function currentWeek(v: Snapshot, meso: Mesocycle) {
  const next = nextSlot(v);
  return next && next.meso.id === meso.id ? next.week : meso.weeks;
}

export type SlotState = "done" | "next" | "skipped" | "upcoming";

/** State of one grid cell. Empty slots before the next slot count as skipped. */
export function slotState(v: Snapshot, meso: Mesocycle, day: WorkoutDay, week: number): SlotState {
  if (isDone(v, sessionFor(v, day.id, week))) return "done";
  const next = nextSlot(v);
  if (!next || next.meso.id !== meso.id) return "skipped";
  if (next.day.id === day.id && next.week === week) return "next";
  const before = week < next.week || (week === next.week && day.position < next.day.position);
  return before ? "skipped" : "upcoming";
}

export function weekSessions(v: Snapshot, mesoId: string, week: number) {
  return v.sessions.filter((s) => s.mesocycle_id === mesoId && s.week === week && isDone(v, s));
}

// ───────────────────────── Volume ─────────────────────────

const MUSCLE_ORDER = ["Back", "Biceps", "Triceps", "Chest", "Shoulders", "Quads", "Hamstrings", "Glutes", "Calves", "Core"];
export const KNOWN_MUSCLES = MUSCLE_ORDER;

/** Sets per muscle for one week: primary muscle counts 1 set, secondary 0.5. */
export function volume(v: Snapshot, meso: Mesocycle, week: number) {
  const ix = index(v);
  const tally = new Map<string, { logged: number; planned: number }>();
  const add = (muscle: string | null, field: "logged" | "planned", n: number) => {
    if (!muscle) return;
    const t = tally.get(muscle) ?? { logged: 0, planned: 0 };
    t[field] += n;
    tally.set(muscle, t);
  };
  for (const d of daysOf(v, meso.id)) {
    for (const p of planOf(v, d.id)) {
      const e = ix.exercise.get(p.exercise_id);
      add(e?.primary_muscle ?? null, "planned", p.target_sets);
      add(e?.secondary_muscle ?? null, "planned", p.target_sets * 0.5);
    }
  }
  for (const s of weekSessions(v, meso.id, week)) {
    for (const set of setsIn(v, s.id)) {
      const e = ix.exercise.get(set.exercise_id);
      add(e?.primary_muscle ?? null, "logged", 1);
      add(e?.secondary_muscle ?? null, "logged", 0.5);
    }
  }
  const rank = (m: string) => (MUSCLE_ORDER.indexOf(m) + 1 || 99);
  return [...tally.entries()]
    .map(([muscle, t]) => ({ muscle, ...t }))
    .sort((a, b) => rank(a.muscle) - rank(b.muscle) || a.muscle.localeCompare(b.muscle));
}

// ───────────────────────── Progress ─────────────────────────

/** Which span progress is measured over: the mesocycle being charted, or all of history. */
export type Range = "meso" | "lifetime";
export const parseRange = (s: string | null): Range => (s === "lifetime" ? "lifetime" : "meso");

const better = (a: SetLog, b: SetLog | undefined) =>
  !b || a.weight_kg > b.weight_kg || (a.weight_kg === b.weight_kg && a.reps > b.reps);

export type WeekTop = { meso: Mesocycle; week: number; top: SetLog; sets: SetLog[] };

/**
 * Every (mesocycle, week) the exercise was trained, oldest first: the session whose top
 * set was best that week (an exercise can appear on several days), with that session's
 * sets for the history line.
 */
export function lifetimeTops(v: Snapshot, exerciseId: string): WeekTop[] {
  const ix = index(v);
  const byWeek = new Map<string, WeekTop>();
  for (const set of ix.setsByExercise.get(exerciseId) ?? []) {
    const s = ix.session.get(set.session_id);
    const meso = s && ix.meso.get(s.mesocycle_id);
    if (!s || !meso) continue;
    const key = `${meso.id}:${s.week}`;
    const cur = byWeek.get(key);
    if (!cur || better(set, cur.top)) {
      byWeek.set(key, { meso, week: s.week, top: set, sets: setsIn(v, s.id, exerciseId) });
    }
  }
  return [...byWeek.values()].sort((a, b) => a.meso.number - b.meso.number || a.week - b.week);
}

/** The weeks of one mesocycle from lifetimeTops. */
export const weeklyTops = (v: Snapshot, exerciseId: string, mesoId: string) =>
  lifetimeTops(v, exerciseId).filter((t) => t.meso.id === mesoId);

/** Best top set ever, with the week it happened in. */
export const allTimeBest = (tops: WeekTop[]) =>
  tops.reduce<WeekTop | undefined>((best, t) => (better(t.top, best?.top) ? t : best), undefined);

/** Heaviest top set per mesocycle, oldest first. */
export function bestPerMesocycle(v: Snapshot, exerciseId: string) {
  const best = new Map<string, WeekTop>();
  for (const t of lifetimeTops(v, exerciseId)) {
    if (better(t.top, best.get(t.meso.id)?.top)) best.set(t.meso.id, t);
  }
  return [...best.values()].map((t) => ({ meso: t.meso, kg: t.top.weight_kg }));
}

/** The mesocycle to chart: the active one if it has data, else the latest one that does. */
export function progressMesocycle(v: Snapshot, exerciseId: string): Mesocycle | null {
  const active = activeMesocycle(v);
  const tops = lifetimeTops(v, exerciseId);
  if (active && tops.some((t) => t.meso.id === active.id)) return active;
  return tops.at(-1)?.meso ?? active;
}

/** The weeks progress is measured over for a range. */
export const rangeTops = (v: Snapshot, exerciseId: string, range: Range, meso: Mesocycle) =>
  range === "lifetime" ? lifetimeTops(v, exerciseId) : weeklyTops(v, exerciseId, meso.id);

/** Change in top weight from the first to the last logged week. */
export function weightChange(tops: WeekTop[]) {
  return tops.length > 1 ? tops.at(-1)!.top.weight_kg - tops[0].top.weight_kg : 0;
}

/** Of the given exercises, the one with the biggest top-weight gain over the range. */
export function topMover(v: Snapshot, exerciseIds: string[], range: Range, meso: Mesocycle) {
  let best: { exercise: Exercise; delta: number } | null = null;
  for (const id of exerciseIds) {
    const delta = weightChange(rangeTops(v, id, range, meso));
    const exercise = index(v).exercise.get(id);
    if (exercise && delta > 0 && (!best || delta > best.delta)) best = { exercise, delta };
  }
  return best;
}

/**
 * Exercises listed on Stats: the active plan in order, and for lifetime also anything
 * trained in earlier mesocycles, alphabetically after the plan.
 */
export function statsExercises(v: Snapshot, meso: Mesocycle, range: Range): Exercise[] {
  const ix = index(v);
  const planned = [...new Set(daysOf(v, meso.id).flatMap((d) => planOf(v, d.id).map((p) => p.exercise_id)))];
  const list = planned.map((id) => ix.exercise.get(id)).filter((e): e is Exercise => Boolean(e));
  if (range === "meso") return list;
  const seen = new Set(planned);
  const past = v.exercises
    .filter((e) => !seen.has(e.id) && ix.setsByExercise.has(e.id))
    .sort((a, b) => a.name.localeCompare(b.name));
  return [...list, ...past];
}
