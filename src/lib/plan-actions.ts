/**
 * Plan edits. Everything goes through the outbox, so the plan can be edited offline too.
 * Ops are queued in dependency order (parents before children).
 */
import { enqueue, getState, newId } from "./local/store";
import { exerciseLabel } from "./format";
import { daysOf, index, planOf } from "./selectors";
import type { DayExercise, Exercise, Mesocycle, Snapshot } from "./types";

function view(): Snapshot {
  const v = getState().view;
  if (!v) throw new Error("No local data yet");
  return v;
}

/** Rewrite positions 1..n in the given order, only touching rows that changed. */
async function renumber(items: DayExercise[]) {
  for (const [i, item] of items.entries()) {
    if (item.position !== i + 1) await enqueue("day_exercises", "upsert", { ...item, position: i + 1 });
  }
}

export async function moveDayExercise(item: DayExercise, delta: -1 | 1) {
  const list = planOf(view(), item.workout_day_id);
  const i = list.findIndex((p) => p.id === item.id);
  const j = i + delta;
  if (i === -1 || j < 0 || j >= list.length) return;
  [list[i], list[j]] = [list[j], list[i]];
  await renumber(list);
}

export async function removeDayExercise(item: DayExercise) {
  await enqueue("day_exercises", "delete", item);
  await renumber(planOf(view(), item.workout_day_id));
}

export async function updateDayExercise(item: DayExercise, patch: Partial<Pick<DayExercise, "target_sets" | "rep_min" | "rep_max">>) {
  const next = { ...item, ...patch };
  if (next.rep_max < next.rep_min) next.rep_max = next.rep_min;
  await enqueue("day_exercises", "upsert", next);
}

export async function addDayExercise(dayId: string, exerciseId: string) {
  const plan = planOf(view(), dayId);
  await enqueue("day_exercises", "upsert", {
    id: newId(), workout_day_id: dayId, exercise_id: exerciseId,
    position: plan.length + 1, target_sets: 3, rep_min: 5, rep_max: 10,
  });
}

/**
 * Create or update a library exercise. Name + variant must be unique (the DB enforces it
 * too), so "Chest press · Hammer Strength" and "Chest press · PureGym" can coexist.
 */
export async function saveExercise(e: Exercise) {
  const name = e.name.trim();
  const variant = (e.variant ?? "").trim(); // ?? for rows queued by an older app version
  if (!name) throw new Error("Name is required");
  const same = (x: Exercise) =>
    x.id !== e.id && x.name.toLowerCase() === name.toLowerCase() && (x.variant ?? "").toLowerCase() === variant.toLowerCase();
  const clash = view().exercises.find(same);
  if (clash?.archived) throw new Error(`"${exerciseLabel(clash)}" already exists but is archived. Restore it from the exercise library`);
  if (clash) throw new Error(`"${exerciseLabel(clash)}" already exists${variant ? "" : ". Add a variant to tell them apart"}`);
  await enqueue("exercises", "upsert", { ...e, name, variant });
}

export function blankExercise(name = ""): Exercise {
  return {
    id: newId(), name, variant: "", gym_id: null, archived: false,
    primary_muscle: "Chest", secondary_muscle: null, weight_step: 2.5, rest_seconds: null,
  };
}

/** Hide an exercise from the library and pickers (or bring it back). History is kept. */
export async function setArchived(e: Exercise, archived: boolean) {
  await enqueue("exercises", "upsert", { ...e, archived });
}

export async function setDefaultRest(rest_seconds: number) {
  await enqueue("user_settings", "upsert", { id: "settings", rest_seconds });
}

/**
 * Start the next mesocycle from this one's plan: same days and exercises, no logs.
 * The old one is marked done *first*, because the DB allows only one active mesocycle.
 */
export async function startNextMesocycle(from: Mesocycle): Promise<Mesocycle> {
  const v = view();
  if (v.mesocycles.some((m) => m.number === from.number + 1)) {
    throw new Error(`Mesocycle ${from.number + 1} already exists`);
  }
  const next: Mesocycle = {
    id: newId(), number: from.number + 1, weeks: from.weeks,
    started_at: new Date().toISOString().slice(0, 10), status: "active",
  };
  await enqueue("mesocycles", "upsert", { ...from, status: "done" });
  await enqueue("mesocycles", "upsert", next);
  for (const day of daysOf(v, from.id)) {
    const newDay = { ...day, id: newId(), mesocycle_id: next.id };
    await enqueue("workout_days", "upsert", newDay);
    for (const p of planOf(v, day.id)) {
      await enqueue("day_exercises", "upsert", { ...p, id: newId(), workout_day_id: newDay.id });
    }
  }
  return next;
}

export const exerciseName = (v: Snapshot, id: string) => {
  const e = index(v).exercise.get(id);
  return e ? exerciseLabel(e) : "?";
};
