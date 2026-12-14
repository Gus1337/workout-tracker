/**
 * Session and gym edits. Like plan edits, everything goes through the outbox (works offline),
 * queued parents before children. Deletes remove children explicitly: the outbox collapses a
 * delete into the queue position of an earlier upsert of the same row, so a child upsert left
 * queued behind its session's delete would fail the foreign key and stay stuck.
 */
import { withLocalDate } from "./format";
import { enqueue, getState, newId } from "./local/store";
import { activeMesocycle, currentWeek, lastGymId, sessionExercises, setsIn } from "./selectors";
import type { Gym, Session, Snapshot } from "./types";

function view(): Snapshot {
  const v = getState().view;
  if (!v) throw new Error("No local data yet");
  return v;
}

const latest = (id: string) => view().sessions.find((s) => s.id === id);

// ───────────────────────── Sessions ─────────────────────────

/**
 * Start a freestyle workout and return its id. It counts toward the active mesocycle's
 * current week when there is one. Created up front (not on the first set, unlike a planned
 * session) so it syncs before its exercises and can be resumed straight away.
 */
export async function startFreestyle(): Promise<string> {
  const v = view();
  const meso = activeMesocycle(v);
  const session: Session = {
    id: newId(),
    mesocycle_id: meso?.id ?? null,
    week: meso ? currentWeek(v, meso) : null,
    workout_day_id: null,
    gym_id: lastGymId(v),
    started_at: new Date().toISOString(),
    finished_at: null,
  };
  await enqueue("sessions", "upsert", session);
  return session.id;
}

export async function updateSession(id: string, patch: Partial<Pick<Session, "gym_id" | "started_at" | "finished_at">>) {
  const s = latest(id);
  if (s) await enqueue("sessions", "upsert", { ...s, ...patch });
}

/** Move a session to another day ("2026-12-13"), keeping its time of day. */
export async function setSessionDate(id: string, date: string) {
  const s = latest(id);
  if (s) await updateSession(id, { started_at: withLocalDate(s.started_at ?? new Date().toISOString(), date) });
}

export async function finishSession(id: string) {
  const s = latest(id);
  // Editing a finished workout later keeps its original finish time.
  if (s && !s.finished_at) await updateSession(id, { finished_at: new Date().toISOString() });
}

/** Delete a session with all its sets and exercises. */
export async function discardSession(id: string) {
  const v = view();
  for (const set of setsIn(v, id)) await enqueue("set_logs", "delete", set);
  for (const row of v.session_exercises.filter((r) => r.session_id === id)) {
    await enqueue("session_exercises", "delete", row);
  }
  const s = latest(id);
  if (s) await enqueue("sessions", "delete", s);
}

// ───────────────────────── Session exercises ─────────────────────────

/** Rewrite positions 1..n in the given order, creating rows for exercises that only have sets. */
async function renumber(sessionId: string, exerciseIds: string[]) {
  const rows = new Map(sessionExercises(view(), sessionId).map((x) => [x.exercise_id, x.row]));
  for (const [i, exercise_id] of exerciseIds.entries()) {
    const row = rows.get(exercise_id);
    if (row?.position === i + 1) continue;
    await enqueue("session_exercises", "upsert", { id: row?.id ?? newId(), session_id: sessionId, exercise_id, position: i + 1 });
  }
}

export async function addSessionExercise(sessionId: string, exerciseId: string) {
  const list = sessionExercises(view(), sessionId);
  if (list.some((x) => x.exercise_id === exerciseId)) return;
  await renumber(sessionId, [...list.map((x) => x.exercise_id), exerciseId]);
}

export async function moveSessionExercise(sessionId: string, exerciseId: string, delta: -1 | 1) {
  const ids = sessionExercises(view(), sessionId).map((x) => x.exercise_id);
  const i = ids.indexOf(exerciseId);
  const j = i + delta;
  if (i === -1 || j < 0 || j >= ids.length) return;
  [ids[i], ids[j]] = [ids[j], ids[i]];
  await renumber(sessionId, ids);
}

/** Remove an exercise from a session, with its logged sets. */
export async function removeSessionExercise(sessionId: string, exerciseId: string) {
  const v = view();
  for (const set of setsIn(v, sessionId, exerciseId)) await enqueue("set_logs", "delete", set);
  // All rows: duplicates from two devices are hidden but would otherwise reappear.
  for (const row of v.session_exercises.filter((r) => r.session_id === sessionId && r.exercise_id === exerciseId)) {
    await enqueue("session_exercises", "delete", row);
  }
  await renumber(sessionId, sessionExercises(view(), sessionId).map((x) => x.exercise_id));
}

// ───────────────────────── Gyms ─────────────────────────

export async function saveGym(gym: Gym) {
  const name = gym.name.trim();
  if (!name) throw new Error("Name is required");
  const clash = view().gyms.find((g) => g.id !== gym.id && g.name.toLowerCase() === name.toLowerCase());
  if (clash) throw new Error(`"${clash.name}" already exists`);
  await enqueue("gyms", "upsert", { ...gym, name });
}

/** Add a gym by name and return it. */
export async function addGym(name: string): Promise<Gym> {
  const gym = { id: newId(), name };
  await saveGym(gym);
  return { ...gym, name: name.trim() };
}

/**
 * Delete a gym. Sessions and exercises pointing at it are cleared first (the DB would do it
 * too), so a later local edit of one of them can't resend the deleted gym's id.
 */
export async function deleteGym(gym: Gym) {
  const v = view();
  for (const s of v.sessions.filter((s) => s.gym_id === gym.id)) await enqueue("sessions", "upsert", { ...s, gym_id: null });
  for (const e of v.exercises.filter((e) => e.gym_id === gym.id)) await enqueue("exercises", "upsert", { ...e, gym_id: null });
  await enqueue("gyms", "delete", gym);
}
