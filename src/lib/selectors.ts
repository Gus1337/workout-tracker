import { exerciseLabel } from "./format";
import type { DayExercise, Exercise, Gym, Mesocycle, Session, SessionExercise, SetLog, Snapshot, WorkoutDay } from "./types";

// Selectors are pure functions of the merged view. Indexes are memoised per view object,
// which changes identity on every write, so they never go stale.
type Index = {
  exercise: Map<string, Exercise>;
  day: Map<string, WorkoutDay>;
  meso: Map<string, Mesocycle>;
  session: Map<string, Session>;
  gym: Map<string, Gym>;
  setsBySession: Map<string, SetLog[]>;
  setsByExercise: Map<string, SetLog[]>;
  exercisesBySession: Map<string, SessionExercise[]>;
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
      gym: new Map(v.gyms.map((g) => [g.id, g])),
      setsBySession: group(v.set_logs, (s) => s.session_id),
      setsByExercise: group(v.set_logs, (s) => s.exercise_id),
      exercisesBySession: group(v.session_exercises, (s) => s.session_id),
    };
    cache.set(v, ix);
  }
  return ix;
}

/**
 * Chronological order of sessions, by start time. Imported sessions have no timestamps: they
 * sort before everything logged in the app, among themselves by mesocycle → week → day.
 */
function sessionRank(ix: Index, s: Session): [string, number, number, number] {
  const meso = s.mesocycle_id ? ix.meso.get(s.mesocycle_id)?.number : undefined;
  const day = s.workout_day_id ? ix.day.get(s.workout_day_id)?.position : undefined;
  return [s.started_at ?? "", meso ?? 0, s.week ?? 0, day ?? 0];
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

/** A session with no plan day: started from Today, exercises added on the fly. */
export const isFreestyle = (s: Session) => s.workout_day_id === null;

/**
 * Exercises of a freestyle session in order. Duplicates (two devices adding the same one
 * offline) collapse to the first; exercises with sets but no row are appended.
 */
export function sessionExercises(v: Snapshot, sessionId: string): { exercise_id: string; row: SessionExercise | null }[] {
  const ix = index(v);
  const rows = [...(ix.exercisesBySession.get(sessionId) ?? [])].sort((a, b) => a.position - b.position);
  const out: { exercise_id: string; row: SessionExercise | null }[] = [];
  const seen = new Set<string>();
  for (const r of rows) {
    if (seen.has(r.exercise_id)) continue;
    seen.add(r.exercise_id);
    out.push({ exercise_id: r.exercise_id, row: r });
  }
  for (const set of setsIn(v, sessionId)) {
    if (seen.has(set.exercise_id)) continue;
    seen.add(set.exercise_id);
    out.push({ exercise_id: set.exercise_id, row: null });
  }
  return out;
}

/** The unfinished freestyle session to resume, if any (the latest one). */
export function openFreestyle(v: Snapshot): Session | null {
  let best: Session | null = null;
  for (const s of v.sessions) {
    if (!isFreestyle(s) || s.finished_at) continue;
    if (!best || (s.started_at ?? "") > (best.started_at ?? "")) best = s;
  }
  return best;
}

/** The gym of the most recent session that had one: the default for a new workout. */
export function lastGymId(v: Snapshot): string | null {
  const ix = index(v);
  let best: Session | null = null;
  for (const s of v.sessions) {
    if (!s.gym_id || !ix.gym.has(s.gym_id)) continue;
    if (!best || (s.started_at ?? "") > (best.started_at ?? "")) best = s;
  }
  return best?.gym_id ?? null;
}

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
    // Freestyle sessions have no slot, so they never move "Next" or mark slots skipped.
    if (s.mesocycle_id !== meso.id || s.workout_day_id === null || s.week === null || !isDone(v, s)) continue;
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

/** Logged sessions of one week, including freestyle sessions that count toward it. */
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

const earliest = (a: string | null, b: string | null) => (a && b ? (a < b ? a : b) : (a ?? b));

/**
 * One point of progress. Sessions in a mesocycle are bucketed per (mesocycle, week); a
 * freestyle session outside any mesocycle is its own bucket, with meso and week null.
 */
export type WeekTop = {
  key: string;
  meso: Mesocycle | null;
  week: number | null;
  /** Earliest start time in the bucket (null for imported history). */
  at: string | null;
  top: SetLog;
  sets: SetLog[];
};

/**
 * Every week (or unattached freestyle session) the exercise was trained, oldest first: the
 * session whose top set was best in that bucket (an exercise can appear on several days),
 * with that session's sets for the history line.
 */
export function lifetimeTops(v: Snapshot, exerciseId: string): WeekTop[] {
  const ix = index(v);
  const buckets = new Map<string, WeekTop>();
  for (const set of ix.setsByExercise.get(exerciseId) ?? []) {
    const s = ix.session.get(set.session_id);
    if (!s) continue;
    const meso = s.mesocycle_id ? ix.meso.get(s.mesocycle_id) ?? null : null;
    if (s.mesocycle_id && !meso) continue; // mesocycle not downloaded yet
    const key = meso ? `${meso.id}:${s.week}` : `free:${s.id}`;
    const cur = buckets.get(key);
    const at = earliest(cur?.at ?? null, s.started_at);
    if (!cur || better(set, cur.top)) {
      buckets.set(key, { key, meso, week: meso ? s.week : null, at, top: set, sets: setsIn(v, s.id, exerciseId) });
    } else {
      cur.at = at;
    }
  }
  return [...buckets.values()].sort(
    (a, b) =>
      (a.at ?? "").localeCompare(b.at ?? "") ||
      (a.meso?.number ?? 0) - (b.meso?.number ?? 0) ||
      (a.week ?? 0) - (b.week ?? 0),
  );
}

/** The weeks of one mesocycle from lifetimeTops, in week order. */
export const weeklyTops = (v: Snapshot, exerciseId: string, mesoId: string) =>
  lifetimeTops(v, exerciseId)
    .filter((t) => t.meso?.id === mesoId)
    .sort((a, b) => (a.week ?? 0) - (b.week ?? 0));

/** Best top set ever, with the week it happened in. */
export const allTimeBest = (tops: WeekTop[]) =>
  tops.reduce<WeekTop | undefined>((best, t) => (better(t.top, best?.top) ? t : best), undefined);

/** Heaviest top set per mesocycle, oldest first. */
export function bestPerMesocycle(v: Snapshot, exerciseId: string) {
  const best = new Map<string, WeekTop>();
  for (const t of lifetimeTops(v, exerciseId)) {
    if (t.meso && better(t.top, best.get(t.meso.id)?.top)) best.set(t.meso.id, t);
  }
  return [...best.values()].map((t) => ({ meso: t.meso!, kg: t.top.weight_kg }));
}

/** The mesocycle to chart: the active one if it has data, else the latest one that does. */
export function progressMesocycle(v: Snapshot, exerciseId: string): Mesocycle | null {
  const active = activeMesocycle(v);
  const tops = lifetimeTops(v, exerciseId);
  if (active && tops.some((t) => t.meso?.id === active.id)) return active;
  return [...tops].reverse().find((t) => t.meso)?.meso ?? active;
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
 * Exercises listed on Stats: the active plan in order, then (alphabetically) anything else
 * trained in this mesocycle's freestyle sessions, or for lifetime anything ever trained.
 */
export function statsExercises(v: Snapshot, meso: Mesocycle, range: Range): Exercise[] {
  const ix = index(v);
  const planned = [...new Set(daysOf(v, meso.id).flatMap((d) => planOf(v, d.id).map((p) => p.exercise_id)))];
  const list = planned.map((id) => ix.exercise.get(id)).filter((e): e is Exercise => Boolean(e));
  const seen = new Set(planned);
  const inRange = (id: string) =>
    range === "lifetime"
      ? ix.setsByExercise.has(id)
      : (ix.setsByExercise.get(id) ?? []).some((set) => ix.session.get(set.session_id)?.mesocycle_id === meso.id);
  const extra = v.exercises
    .filter((e) => !seen.has(e.id) && inRange(e.id))
    .sort((a, b) => a.name.localeCompare(b.name) || exerciseLabel(a).localeCompare(exerciseLabel(b)));
  return [...list, ...extra];
}
